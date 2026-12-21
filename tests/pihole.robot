*** Settings ***
Library    SSHLibrary

*** Variables ***
${CLUSTER_USER}     admin
${CLUSTER_PASSWORD}    Nethesis,1234
${TEST_HOST}        pihole.ns8-ci.test
${TEST_PASSWORD}    Nethesis,1234
# Prefix only: the title ends with the container hostname.
${PIHOLE_TITLE}     <title>Pi-hole${SPACE}
${LOGIN_FORM}       <form id="loginform">
# install tests the image on a clean node, update upgrades the last release to it.
${SCENARIO}         install
# A query for nethserver.org A, sent to the port the pod publishes on the node
${DNS_QUERY}        q=b"\\x12\\x34\\x01\\x00\\x00\\x01"+b"\\x00"*6+b"\\x0anethserver\\x03org\\x00\\x00\\x01\\x00\\x01"
${UNBOUND_UPSTREAM}    [ 127.0.0.1#5335 ]
${CUSTOM_UPSTREAM}     [ 9.9.9.9 ]
${DEFAULT_UPSTREAM}    [ 8.8.8.8, 8.8.4.4 ]

*** Test Cases ***
Check if pihole is installed correctly
    # The update scenario starts from the last release, then upgrades it below
    IF    '${SCENARIO}' == 'update'
        ${image} =    Last released image
    ELSE
        ${image} =    Set Variable    ${IMAGE_URL}
    END
    ${output}  ${rc} =    Execute Command    add-module ${image} 1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{output} =    Evaluate    ${output}
    Set Suite Variable    ${module_id}    ${output.module_id}

Check if pihole can be configured
    # http2https false keeps the next case on plain HTTP.
    ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/configure-module --data '{"host":"${TEST_HOST}","http2https":false,"lets_encrypt":false,"webpassword":"${TEST_PASSWORD}"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if the pihole virtualhost serves the login page
    Wait Until Keyword Succeeds    120s    5s    Pihole login page is served

Check if pihole configuration reads back
    ${output}  ${rc} =    Execute Command    api-cli run module/${module_id}/get-configuration --data '{}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${config} =    Evaluate    json.loads('''${output}''')    modules=json
    Should Be Equal    ${config}[host]    ${TEST_HOST}
    Should Be Equal    ${config}[http2https]    ${FALSE}

Check if the web password stays out of the environment
    # 10configure_environment_vars writes it to password.env, which the unit
    # passes to the container: it must not land in state/environment
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} bash -c 'cat $AGENT_STATE_DIR/environment'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Not Contain    ${output}    ${TEST_PASSWORD}

Check if pihole is updated
    Skip If    '${SCENARIO}' != 'update'    scenario is ${SCENARIO}, nothing to update
    # An upstream set by the admin before the update must survive it
    Set Pi-hole setting    dns.upstreams    '["9.9.9.9"]'
    ${rc} =    Execute Command
    ...    api-cli run update-module --data '{"force":true,"module_url":"${IMAGE_URL}","instances":["${module_id}"]}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    120s    5s    Services are active
    Wait Until Keyword Succeeds    120s    5s    DNS server answers    udp

Check if the DNS server answers
    # The pod publishes 53 on the node: resolving through it is what the module
    # exists for, and the web interface says nothing about it. dig is not
    # installed on a bare node, so the query is built by hand and the answer
    # count of the reply header is what gets asserted.
    # FTL restarts itself about a second after configure-module changes
    # dns.upstreams, and a query sent in that window gets no reply.
    Wait Until Keyword Succeeds    30s    5s    DNS server answers    udp

Check if the DNS server answers over TCP
    Wait Until Keyword Succeeds    30s    5s    DNS server answers    tcp

Check if port 53 is bound by the pihole pod on TCP and UDP
    Port 53 is bound by the module    tcp
    Port 53 is bound by the module    udp

Check if the services are running
    Services are active

Check if get-health reports the containers
    Wait Until Keyword Succeeds    120s    5s    Unbound is healthy in get-health
    ${health} =    Read get-health
    Should Be True    $health['pihole_app']['running']
    Should Be True    $health['infra']['running']

Check if get-health survives a stopped Unbound
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman stop pihole-unbound
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    # systemd restarts Unbound at once: null, not running and starting all count
    ${health} =    Read get-health
    ${unbound} =    Set Variable    ${health}[pihole_unbound]
    Should Be True    $unbound is None or not $unbound['running'] or $unbound['health'] != 'healthy'
    Wait Until Keyword Succeeds    120s    5s    Unbound is healthy in get-health

Check if Unbound is not published on the node
    ${output} =    Execute Command    ss -Hlntu
    Should Not Contain    ${output}    :5335
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman pod inspect pihole
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${pod} =    Evaluate    json.loads($output)    modules=json
    # podman 4 returns an object, podman 5 a list of one
    ${pod} =    Evaluate    $pod[0] if isinstance($pod, list) else $pod
    ${ports} =    Evaluate    $pod['InfraConfig']['PortBindings']
    ${published} =    Evaluate    sorted($ports)
    Should Be Equal    ${published}    ${{ ['53/tcp', '53/udp', '80/tcp'] }}
    ${web_ip} =    Evaluate    $ports['80/tcp'][0]['HostIp']
    Should Be Equal    ${web_ip}    127.0.0.1

Check if recursive resolution has the default of the scenario
    ${enabled} =    Recursive resolution setting
    IF    '${SCENARIO}' == 'update'
        # An updated install keeps its upstream until the admin turns the option on
        Should Be Equal    ${enabled}    ${FALSE}
        ${upstreams} =    Pi-hole setting    dns.upstreams
        Should Be Equal    ${upstreams}    ${CUSTOM_UPSTREAM}
    ELSE
        Should Be Equal    ${enabled}    ${TRUE}
        ${upstreams} =    Pi-hole setting    dns.upstreams
        Should Be Equal    ${upstreams}    ${UNBOUND_UPSTREAM}
        ${dnssec} =    Pi-hole setting    dns.dnssec
        Should Be Equal    ${dnssec}    false
    END

Check if enabling recursive resolution sets the upstream
    Configure recursive resolution    true
    ${enabled} =    Recursive resolution setting
    Should Be Equal    ${enabled}    ${TRUE}
    ${upstreams} =    Pi-hole setting    dns.upstreams
    Should Be Equal    ${upstreams}    ${UNBOUND_UPSTREAM}
    ${dnssec} =    Pi-hole setting    dns.dnssec
    Should Be Equal    ${dnssec}    false
    Wait Until Keyword Succeeds    60s    5s    DNS server answers    udp

Check if the DNS server recovers after an offline start
    # Loopback stays open, so the node can still query the pod while
    # the pod cannot reach the root servers. SSH is inbound and stays up.
    ${output}  ${rc} =    Execute Command
    ...    nft 'add table inet robot_offline { chain out { type filter hook output priority 0; oifname "lo" accept; tcp dport { 53, 80, 443 } drop; udp dport { 53, 443 } drop; }; }' 2>&1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user restart pihole.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Sleep    30s
    ${count}  ${rc} =    DNS answer count    udp
    Should Be True    ${rc} != 0 or '${count}' == '0'    msg=the DNS server answered while offline
    ${rc} =    Execute Command    nft delete table inet robot_offline
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    # No manual action: Unbound must find the root servers again by itself
    Wait Until Keyword Succeeds    120s    5s    DNS server answers    udp
    [Teardown]    Execute Command    nft delete table inet robot_offline

Check if disabling recursive resolution restores the Pi-hole defaults
    Set Pi-hole setting    dns.upstreams    '["9.9.9.9"]'
    Configure recursive resolution    false
    ${enabled} =    Recursive resolution setting
    Should Be Equal    ${enabled}    ${FALSE}
    ${dnssec} =    Pi-hole setting    dns.dnssec
    Should Be Equal    ${dnssec}    true
    ${upstreams} =    Pi-hole setting    dns.upstreams
    Should Be Equal    ${upstreams}    ${DEFAULT_UPSTREAM}

Check if saving with the option off keeps the Pi-hole settings
    Set Pi-hole setting    dns.dnssec    false
    Set Pi-hole setting    dns.upstreams    '["9.9.9.9"]'
    Configure recursive resolution    false
    ${dnssec} =    Pi-hole setting    dns.dnssec
    Should Be Equal    ${dnssec}    false
    ${upstreams} =    Pi-hole setting    dns.upstreams
    Should Be Equal    ${upstreams}    ${CUSTOM_UPSTREAM}

Check if the Unbound volume is not backed up
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} bash -c 'cat $AGENT_INSTALL_DIR/etc/state-include.conf'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Not Contain    ${output}    unbound

Check if the configuration does not return the password
    # Every reader of the module can run get-configuration
    ${output}  ${rc} =    Execute Command    api-cli run module/${module_id}/get-configuration --data '{}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Not Contain    ${output}    ${TEST_PASSWORD}
    Should Not Contain    ${output}    webpassword

Check if a configuration without the password keeps the current one
    ${output}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/configure-module --data '{"host":"${TEST_HOST}","http2https":false,"lets_encrypt":false}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} cat password.env
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    WEBPASSWORD=${TEST_PASSWORD}

Take screenshots of the module pages
    [Documentation]    Capture what cluster-admin shows, for the software center
    ...                entry. Tagged ui: the shared runner skips it unless
    ...                RUN_UI_TESTS is true, since it needs a browser.
    [Tags]    ui
    Import Library    Browser
    New Browser    chromium    headless=True
    New Context    ignoreHTTPSErrors=True    viewport={'width': 1280, 'height': 900}
    Login to cluster-admin
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}
    Wait For Elements State    iframe >>> h2 >> text="Status"    visible    timeout=10s
    # The page fills itself from several tasks: let them land
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/1._Status.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=settings
    Wait For Elements State    iframe >>> h2 >> text="Settings"    visible    timeout=10s
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/2._Settings.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=about
    Wait For Elements State    iframe >>> h2 >> text="About"    visible    timeout=10s
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/3._About.png
    Close Browser

Check if pihole is removed correctly
    ${rc} =    Execute Command    remove-module --no-preserve ${module_id}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

*** Keywords ***
Login to cluster-admin
    New Page    https://${NODE_ADDR}/cluster-admin/
    Fill Text    text="Username"    ${CLUSTER_USER}
    Click    button >> text="Continue"
    Fill Text    text="Password"    ${CLUSTER_PASSWORD}
    Click    button >> text="Log in"
    Wait For Elements State    css=#main-content    visible    timeout=10s

Pihole login page is served
    # /admin/login, not /admin/: that one is a 302 with an empty body, which
    # curl -f accepts without reaching the application.
    ${output}  ${rc} =    Execute Command
    ...    curl -fsS -H 'Host: ${TEST_HOST}' http://127.0.0.1/admin/login
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    ${PIHOLE_TITLE}
    Should Contain    ${output}    ${LOGIN_FORM}

Last released image
    # IMAGE_URL names the branch build: the release is the highest x.y.z tag of the same repository
    ${repository} =    Evaluate    $IMAGE_URL.rsplit(':', 1)[0]
    ${tag} =    Execute Command
    ...    podman search --list-tags --limit 1000 --format '{{.Tag}}' ${repository} | grep -E '^[0-9]+\\.[0-9]+\\.[0-9]+$' | sort -V | tail -n 1
    Should Not Be Empty    ${tag}
    RETURN    ${repository}:${tag}

Services are active
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user is-active pihole.service pihole-unbound.service pihole-app.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Read get-health
    ${output}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/get-health --data '{}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${health} =    Evaluate    json.loads('''${output}''')    modules=json
    RETURN    ${health}

Unbound is healthy in get-health
    ${health} =    Read get-health
    ${unbound} =    Set Variable    ${health}[pihole_unbound]
    Should Not Be Equal    ${unbound}    ${None}
    Should Be True    $unbound['running']
    Should Be Equal    ${unbound}[health]    healthy

DNS answer count
    [Arguments]    ${protocol}
    # TCP carries the message behind a two byte length
    IF    '${protocol}' == 'tcp'
        ${exchange} =    Set Variable    s=socket.create_connection(("127.0.0.1",53),10); s.sendall(struct.pack("!H",len(q))+q); f=s.makefile("rb"); d=f.read(struct.unpack("!H",f.read(2))[0])
    ELSE
        ${exchange} =    Set Variable    s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.settimeout(10); s.sendto(q,("127.0.0.1",53)); d=s.recvfrom(512)[0]
    END
    ${output}  ${rc} =    Execute Command
    ...    python3 -c 'import socket,struct; ${DNS_QUERY}; ${exchange}; print(struct.unpack("!H",d[6:8])[0])'
    ...    return_rc=True
    RETURN    ${output.strip()}    ${rc}

DNS server answers
    [Arguments]    ${protocol}
    ${count}  ${rc} =    DNS answer count    ${protocol}
    Should Be Equal As Integers    ${rc}  0
    Should Not Be Equal    ${count}    0

Port 53 is bound by the module
    [Arguments]    ${protocol}
    # Rootless podman listens with a process of the module user, so its uid
    # tells the pod apart from any other DNS server on the node
    ${uid} =    Execute Command    id -u ${module_id}
    ${flag} =    Set Variable If    '${protocol}' == 'tcp'    t    u
    ${output} =    Execute Command    ss -Hln${flag}e 'sport = :53'
    Should Not Be Empty    ${output}
    ${owned} =    Evaluate    $output.count(' uid:' + $uid.strip() + ' ') == len($output.splitlines())
    Should Be True    ${owned}    msg=port 53/${protocol} is not bound only by the pihole pod: ${output}

Pi-hole setting
    [Arguments]    ${key}
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec pihole-app pihole-FTL --config ${key}
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    RETURN    ${output.strip()}

Set Pi-hole setting
    [Arguments]    ${key}    ${value}
    # As the FTL user, so pihole.toml keeps its owner
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec --user pihole pihole-app pihole-FTL --config ${key} ${value}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Recursive resolution setting
    ${output}  ${rc} =    Execute Command    api-cli run module/${module_id}/get-configuration --data '{}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${config} =    Evaluate    json.loads($output)    modules=json
    RETURN    ${config}[recursive_resolution]

Configure recursive resolution
    [Arguments]    ${value}
    ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/configure-module --data '{"host":"${TEST_HOST}","http2https":false,"lets_encrypt":false,"recursive_resolution":${value}}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
