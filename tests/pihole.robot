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
# install tests the image on a clean node, update upgrades the forge release to it.
${SCENARIO}         install
# A query for nethserver.org A, sent to the port the pod publishes on the node
${DNS_QUERY}        q=b"\\x12\\x34\\x01\\x00\\x00\\x01"+b"\\x00"*6+b"\\x0anethserver\\x03org\\x00\\x00\\x01\\x00\\x01"
${UNBOUND_UPSTREAM}    [ 127.0.0.1#5335 ]
${CUSTOM_UPSTREAM}     [ 9.9.9.9 ]
${DEFAULT_UPSTREAM}    [ 8.8.8.8, 8.8.4.4 ]
${DOT_DENIED}          dot-denied.ns8-ci.test
${OFFLINE_DENIED}    offline-denied.ns8-ci.test
# The rules that open 53 to private networks, as firewall-cmd --list-rich-rules prints them
@{DNS_RICH_RULES}
...    rule family="ipv4" source address="10.0.0.0/8" port port="53" protocol="tcp" accept
...    rule family="ipv4" source address="10.0.0.0/8" port port="53" protocol="udp" accept
...    rule family="ipv4" source address="172.16.0.0/12" port port="53" protocol="tcp" accept
...    rule family="ipv4" source address="172.16.0.0/12" port port="53" protocol="udp" accept
...    rule family="ipv4" source address="192.168.0.0/16" port port="53" protocol="tcp" accept
...    rule family="ipv4" source address="192.168.0.0/16" port port="53" protocol="udp" accept
...    rule family="ipv4" source address="100.64.0.0/10" port port="53" protocol="tcp" accept
...    rule family="ipv4" source address="100.64.0.0/10" port port="53" protocol="udp" accept
...    rule family="ipv6" source address="fc00::/7" port port="53" protocol="tcp" accept
...    rule family="ipv6" source address="fc00::/7" port port="53" protocol="udp" accept
...    rule family="ipv6" source address="fe80::/10" port port="53" protocol="tcp" accept
...    rule family="ipv6" source address="fe80::/10" port port="53" protocol="udp" accept

*** Test Cases ***
Check if pihole is installed correctly
    # The update scenario starts from the release published in the stephdl forge,
    # then upgrades it below
    IF    '${SCENARIO}' == 'update'
        Enable the stephdl forge
        ${image} =    Set Variable    pihole
    ELSE
        ${image} =    Set Variable    ${IMAGE_URL}
    END
    ${output}  ${rc} =    Execute Command    add-module ${image} 1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{output} =    Evaluate    ${output}
    Set Suite Variable    ${module_id}    ${output.module_id}
    # The forge may publish a tag before its release run ends: the update would then test nothing
    IF    '${SCENARIO}' == 'update'
        Should Not Be Equal    ${output.image_url}    ${IMAGE_URL}
        ...    msg=the stephdl forge already installs ${IMAGE_URL}, there is nothing to update
        ...    values=False
    END

Check if pihole can be configured
    # The forge release still requires http2https, and the image under test must ignore it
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
    # The forge release may predate recursive resolution or have it on: the update keeps either value
    ${before} =    Recursive resolution setting
    Set Suite Variable    ${RECURSIVE_BEFORE_UPDATE}    ${before}
    ${rc} =    Execute Command
    ...    api-cli run update-module --data '{"force":true,"module_url":"${IMAGE_URL}","instances":["${module_id}"]}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    120s    5s    Services are active
    Wait Until Keyword Succeeds    120s    5s    DNS server answers    udp

Check if the update restricts port 53
    Skip If    '${SCENARIO}' != 'update'    scenario is ${SCENARIO}, nothing to update
    # The forge release may open 53 to any network, the update hook restricts it without a configure
    ${config} =    Read configuration
    Should Be Equal    ${config}[dns_any_network]    ${FALSE}
    Port 53 is limited to private networks

Check if HTTP is redirected to HTTPS
    # Also after an update of an instance that had the redirect off
    ${output}  ${rc} =    Execute Command
    ...    curl -s -o /dev/null -w '\%{redirect_url}' -H 'Host: ${TEST_HOST}' http://127.0.0.1/admin/login
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Start With    ${output}    https://${TEST_HOST}/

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

Check if a restart keeps the block lists
    # Without SELinux enforcing, this case passes even if the volume labels are wrong
    ${selinux} =    Execute Command    getenforce 2>/dev/null || echo absent
    Log    SELinux: ${selinux}    console=True
    # On a new instance, the first download may still run
    Wait Until Keyword Succeeds    120s    5s    Block lists are filled
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user restart pihole.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    120s    5s    DNS server answers    udp
    ${log} =    Pi-hole container log
    Should Not Contain    ${log}    Permission denied
    # The restart alone keeps the database: the next list update is what empties it
    Update the block lists
    Block lists are filled
    ${domain} =    Query the block list database
    ...    select domain from gravity where domain like '%.%' limit 1 offset 500
    Should Not Be Empty    ${domain}
    # FTL loads the new database a moment after the command returns
    Wait Until Keyword Succeeds    30s    2s    Domain is blocked    ${domain}
    [Teardown]    Refill the block lists if empty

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
        # An update keeps the option and the upstream, it does not run configure-module
        Should Be Equal    ${enabled}    ${RECURSIVE_BEFORE_UPDATE}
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

Check if Unbound runs with recursive resolution on
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user is-enabled pihole-unbound.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    60s    5s    Unbound is active

Check if get-health reports the containers
    Wait Until Keyword Succeeds    120s    5s    Unbound is healthy in get-health
    ${health} =    Read get-health
    Should Be True    $health['pihole_app']['running']
    Should Be True    $health['infra']['running']
    Should Be Equal    ${health}[dns][outgoing_53]    ok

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

Check if the DNS server recovers after an offline start
    Cut the Internet access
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

Check if a start without Internet does not restart Unbound
    Cut the Internet access
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user restart pihole.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    60s    5s    Unbound answers its health question
    Wait Until Keyword Succeeds    60s    5s    Pi-hole answers its own name
    ${started} =    Unbound start time
    # The old health check restarted Unbound after about 165 s offline: a shorter watch proves nothing
    ${age} =    Set Variable    0
    WHILE    ${age} < 200
        Sleep    5s
        ${current} =    Unbound start time
        Should Be Equal    ${current}    ${started}    msg=Unbound was restarted while offline
        Pi-hole answers its own name
        ${age} =    Execute Command    echo $(( $(date +%s) - ${started} ))
    END
    ${health} =    Unbound is healthy in get-health
    Should Be Equal    ${health}[dns][outgoing_53]    blocked
    ${rc} =    Execute Command    nft delete table inet robot_offline
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    30s    5s    Unbound validates a signed name
    Wait Until Keyword Succeeds    30s    5s    DNS server answers    udp
    ${health} =    Read get-health
    Should Be Equal    ${health}[dns][outgoing_53]    ok
    ${current} =    Unbound start time
    Should Be Equal    ${current}    ${started}    msg=Unbound was restarted after the outage
    # The next cases need a working resolver, even when this one fails
    [Teardown]    Run Keywords
    ...    Execute Command    nft delete table inet robot_offline
    ...    AND    Wait Until Keyword Succeeds    120s    5s    DNS server answers    udp
    ...    AND    Wait Until Keyword Succeeds    120s    5s    Unbound is healthy in get-health

Check if expired and denied names answer during an outage
    # A short TTL lets the name expire. Only names cached from now on get it, so flush first.
    Unbound control    set_option cache-max-ttl: 5
    Unbound control    flush nethserver.org
    Empty the Pi-hole DNS cache
    ${output} =    Pi-hole lookup    +short nethserver.org
    ${address} =    Set Variable    ${output.splitlines()}[-1]
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec pihole-app pihole deny ${OFFLINE_DENIED}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Sleep    6s
    Cut the Internet access
    # Pi-hole keeps its own old copy for an hour, which would answer even without serve-expired
    Empty the Pi-hole DNS cache
    ${before} =    Expired answers count
    # dig fails after 3 s without an answer
    ${output} =    Pi-hole lookup    nethserver.org
    Should Contain    ${output}    status: NOERROR
    Should Contain    ${output}    ${address}
    # Pi-hole marks an answer from its own copy this way
    Should Not Contain    ${output}    Stale Answer
    ${after} =    Expired answers count
    Should Be True    ${after} > ${before}    msg=the answer did not come from the expired cache of Unbound
    ${output} =    Pi-hole lookup    +short ${OFFLINE_DENIED}
    Should Be Equal    ${output}    0.0.0.0
    # The restart resets the TTL option and drops the old answers
    [Teardown]    Run Keywords
    ...    Execute Command    nft delete table inet robot_offline
    ...    AND    Execute Command    runagent -m ${module_id} podman exec pihole-app pihole deny remove ${OFFLINE_DENIED}
    ...    AND    Execute Command    runagent -m ${module_id} systemctl --user restart pihole-unbound.service
    ...    AND    Empty the Pi-hole DNS cache
    ...    AND    Wait Until Keyword Succeeds    120s    5s    DNS server answers    udp

Check if disabling recursive resolution restores the Pi-hole defaults
    Set Pi-hole setting    dns.upstreams    '["9.9.9.9"]'
    Configure recursive resolution    false
    ${enabled} =    Recursive resolution setting
    Should Be Equal    ${enabled}    ${FALSE}
    ${dnssec} =    Pi-hole setting    dns.dnssec
    Should Be Equal    ${dnssec}    true
    ${upstreams} =    Pi-hole setting    dns.upstreams
    Should Be Equal    ${upstreams}    ${DEFAULT_UPSTREAM}

Check if Unbound stops with recursive resolution off
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user is-enabled pihole-unbound.service
    ...    return_rc=True  return_stdout=False
    Should Not Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user is-active pihole-unbound.service
    ...    return_rc=True  return_stdout=False
    Should Not Be Equal As Integers    ${rc}  0
    ${health} =    Read get-health
    Should Be Equal    ${health}[pihole_unbound]    ${None}
    Should Be Equal    ${health}[dns][outgoing_53]    ${None}
    Should Be True    $health['pihole_app']['running']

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
    ...    api-cli run module/${module_id}/configure-module --data '{"host":"${TEST_HOST}","lets_encrypt":false}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} cat password.env
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    WEBPASSWORD=${TEST_PASSWORD}

Check if port 53 is limited to private networks by default
    ${config} =    Read configuration
    Should Be Equal    ${config}[dns_any_network]    ${FALSE}
    Port 53 is limited to private networks
    Wait Until Keyword Succeeds    30s    5s    DNS server answers    udp
    Wait Until Keyword Succeeds    30s    5s    DNS server answers    tcp

Check if DNS over TLS is off by default
    # Runs after the update case too, so it covers both scenarios
    ${config} =    Read configuration
    Should Be Equal    ${config}[dot_enabled]    ${FALSE}
    Should Be Equal    ${config}[dot_port_bound]    ${FALSE}
    Port 853 is closed
    ${health} =    Read get-health
    Should Be Equal    ${health}[pihole_dot]    ${None}

Check if DNS over TLS is refused while 853 is busy
    # Root may bind 853. The redirects let the SSH command return at once.
    ${pid} =    Execute Command
    ...    nohup python3 -c 'import socket,time; s=socket.socket(); s.bind(("0.0.0.0",853)); s.listen(); time.sleep(600)' >/dev/null 2>&1 & echo $!
    Wait Until Keyword Succeeds    30s    2s    Port 853 is listening
    ${config} =    Read configuration
    Should Be Equal    ${config}[dot_port_bound]    ${TRUE}
    ${output}  ${rc} =    Configure module    "lets_encrypt":true,"dot_enabled":true
    Should Not Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    dot_port_in_use
    ${config} =    Read configuration
    Should Be Equal    ${config}[dot_enabled]    ${FALSE}
    Wait Until Keyword Succeeds    30s    5s    DNS server answers    udp
    Wait Until Keyword Succeeds    30s    5s    DNS server answers    tcp
    [Teardown]    Stop the 853 listener    ${pid}

Check if DNS over TLS needs a trusted certificate
    # No certificate is uploaded for the test host yet
    ${config} =    Read configuration
    Should Be Equal    ${config}[custom_certificate]    ${FALSE}
    ${output}  ${rc} =    Configure module    "lets_encrypt":false,"dot_enabled":true
    Should Not Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    dot_requires_certificate
    ${config} =    Read configuration
    Should Be Equal    ${config}[dot_enabled]    ${FALSE}

Check if DNS over TLS can be enabled
    # The route has no lets_encrypt_check: on CI Traefik keeps its default certificate
    ${output}  ${rc} =    Configure module    "lets_encrypt":true,"dot_enabled":true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${config} =    Read configuration
    Should Be Equal    ${config}[dot_enabled]    ${TRUE}
    ${ports} =    Pod port bindings
    Should Contain    ${ports}    853/tcp
    ${ports} =    Firewall service ports
    Should Be Equal    ${ports}    ${{ ['853/tcp'] }}
    Wait Until Keyword Succeeds    60s    5s    DoT container is active
    Wait Until Keyword Succeeds    60s    5s    DoT is running in get-health

Check if omitting dot_enabled keeps it
    ${output}  ${rc} =    Configure module    "lets_encrypt":true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${config} =    Read configuration
    Should Be Equal    ${config}[dot_enabled]    ${TRUE}
    Wait Until Keyword Succeeds    60s    5s    DoT container is active

Check if a query over DNS over TLS gets an answer
    Wait Until Keyword Succeeds    60s    5s    DoT server answers    nethserver.org

Check if a denied domain is blocked over DNS over TLS
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec pihole-app pihole deny ${DOT_DENIED}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    60s    5s    DoT answer is    ${DOT_DENIED}    0.0.0.0
    [Teardown]    Execute Command    runagent -m ${module_id} podman exec pihole-app pihole deny remove ${DOT_DENIED}

Check if 853 serves the Traefik certificate
    ${output}  ${rc} =    Execute Command
    ...    redis-cli SMEMBERS cluster/authorizations/module/${module_id}
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output.split()}    traefik@node:fulladm
    # A temp path keeps the files that pihole-dot reads untouched
    ${expected}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} bash -c 'd=$(mktemp -d) && get-certificate --cert-file=$d/server.pem --key-file=$d/server.key ${TEST_HOST} >&2; openssl x509 -in $d/server.pem -noout -fingerprint -sha256; rc=$?; rm -rf $d; exit $rc'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Not Be Empty    ${expected}
    Wait Until Keyword Succeeds    60s    5s    DoT certificate fingerprint is    ${expected}

Check if the TLS key is private and not backed up
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} stat -c %a tls-certs/server.key
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Be Equal    ${output.strip()}    600
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} bash -c 'cat $AGENT_INSTALL_DIR/etc/state-include.conf'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Not Contain    ${output}    tls-certs

Check if the certificate follows a certificate-changed event
    ${traefik} =    Default Traefik
    ${cert_dir} =    Execute Command    mktemp -d
    ${expected} =    Upload a certificate for the test host    ${traefik}    ${cert_dir}
    Wait Until Keyword Succeeds    120s    5s    DoT certificate fingerprint is    ${expected}
    [Teardown]    Remove the uploaded certificate    ${traefik}    ${cert_dir}

Check if pihole-dot does not loop without a certificate
    # A file named tls-certs makes get-certificate.service fail to write the
    # certificate, so the unit start hits its missing file conditions
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} bash -c 'mv tls-certs tls-certs.robot && touch tls-certs && systemctl --user restart pihole-dot.service' 2>&1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Sleep    15s
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user show -p ActiveState -p NRestarts pihole-dot.service
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    ActiveState=inactive
    Should Contain    ${output}    NRestarts=0
    [Teardown]    Restore the TLS certificate directory

Check if DNS over TLS can be disabled
    ${output}  ${rc} =    Configure module    "lets_encrypt":true,"dot_enabled":false
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${config} =    Read configuration
    Should Be Equal    ${config}[dot_enabled]    ${FALSE}
    Port 853 is closed
    Wait Until Keyword Succeeds    60s    5s    DNS server answers    udp
    Wait Until Keyword Succeeds    60s    5s    DNS server answers    tcp
    # The following cases expect the configuration of the earlier ones
    ${output}  ${rc} =    Configure module    "lets_encrypt":false
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Wait Until Keyword Succeeds    60s    5s    DNS server answers    udp

Check if an uploaded certificate allows DNS over TLS without Let's Encrypt
    ${traefik} =    Default Traefik
    ${cert_dir} =    Execute Command    mktemp -d
    ${expected} =    Upload a certificate for the test host    ${traefik}    ${cert_dir}
    Wait Until Keyword Succeeds    60s    5s    Custom certificate is reported
    ${output}  ${rc} =    Configure module    "lets_encrypt":false,"dot_enabled":true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${config} =    Read configuration
    Should Be Equal    ${config}[dot_enabled]    ${TRUE}
    Wait Until Keyword Succeeds    60s    5s    DoT container is active
    Wait Until Keyword Succeeds    120s    5s    DoT certificate fingerprint is    ${expected}
    [Teardown]    Turn off DoT and remove the certificate    ${traefik}    ${cert_dir}

Check if port 53 can be opened to any network
    Configure port 53 for any network    true
    ${config} =    Read configuration
    Should Be Equal    ${config}[dns_any_network]    ${TRUE}
    Port 53 is open to any network
    Wait Until Keyword Succeeds    30s    5s    DNS server answers    udp
    Wait Until Keyword Succeeds    30s    5s    DNS server answers    tcp

Check if omitting dns_any_network keeps it
    ${output}  ${rc} =    Configure module    "lets_encrypt":false
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${config} =    Read configuration
    Should Be Equal    ${config}[dns_any_network]    ${TRUE}
    Port 53 is open to any network

Check if DNS over TLS ignores the port 53 setting
    ${output}  ${rc} =    Configure module    "lets_encrypt":true,"dot_enabled":true,"dns_any_network":true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${ports} =    Firewall service ports
    Should Be Equal    ${ports}    ${{ ['53/tcp', '53/udp', '853/tcp'] }}
    ${rules} =    DNS rich rules
    Should Be Empty    ${rules}
    ${output}  ${rc} =    Configure module    "lets_encrypt":true,"dot_enabled":false,"dns_any_network":true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Port 53 is open to any network
    [Teardown]    Configure module    "lets_encrypt":false,"dot_enabled":false

Check if toggling port 53 leaves no stale rule
    FOR    ${value}    IN    false    true    false    true    false
        Configure port 53 for any network    ${value}
        IF    '${value}' == 'true'
            Port 53 is open to any network
        ELSE
            Port 53 is limited to private networks
        END
    END
    Wait Until Keyword Succeeds    30s    5s    DNS server answers    udp

Check if the update refills an empty block list database
    ${enabled} =    Query the block list database
    ...    select count(*) from adlist where enabled=1 and type=0
    Should Be True    ${enabled} > 0    msg=no block list is enabled, the update has nothing to refill
    # As the FTL user, so the database keeps its owner. FTL may hold a lock for a moment.
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec --user pihole pihole-app pihole-FTL sqlite3 -cmd '.timeout 10000' /etc/pihole/gravity.db 'delete from gravity'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${count} =    Blocked domain count
    Should Be Equal As Integers    ${count}  0
    ${rc} =    Execute Command
    ...    api-cli run update-module --data '{"force":true,"module_url":"${IMAGE_URL}","instances":["${module_id}"]}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    # No wait: the update must end with the lists in place
    Block lists are filled
    [Teardown]    Refill the block lists if empty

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
    ${rules} =    DNS rich rules
    Should Be Empty    ${rules}
    ${rc} =    Execute Command    firewall-cmd --info-service=${module_id}
    ...    return_rc=True  return_stdout=False
    Should Not Be Equal As Integers    ${rc}  0

*** Keywords ***
Enable the stephdl forge
    # The module is published there, not in the default NS8 repositories
    ${rc} =    Execute Command
    ...    api-cli run add-repository --data '{"name":"stephdl","url":"https://forge.de-labrusse.fr/ns8/updates/","status":true}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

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
    ...    curl -fsSkL --resolve ${TEST_HOST}:80:127.0.0.1 --resolve ${TEST_HOST}:443:127.0.0.1 http://${TEST_HOST}/admin/login
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    ${PIHOLE_TITLE}
    Should Contain    ${output}    ${LOGIN_FORM}

Services are active
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user is-active pihole.service pihole-app.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Unbound is active
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user is-active pihole-unbound.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Cut the Internet access
    # Loopback stays open, so the node can still query the pod while
    # the pod cannot reach the root servers. SSH is inbound and stays up.
    ${output}  ${rc} =    Execute Command
    ...    nft 'add table inet robot_offline { chain out { type filter hook output priority 0; oifname "lo" accept; tcp dport { 53, 80, 443 } drop; udp dport { 53, 443 } drop; }; }' 2>&1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}

Unbound start time
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman inspect pihole-unbound --format '{{.State.StartedAt.Unix}}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    RETURN    ${output.strip()}

Unbound answers its health question
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec pihole-unbound drill -p 5335 version.bind CH TXT @127.0.0.1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    rcode:

Unbound validates a signed name
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec pihole-unbound drill -D -p 5335 www.nic.cz @127.0.0.1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    rcode: NOERROR
    Should Match Regexp    ${output}    ;; flags:[^;]* ad[ ;]

Pi-hole answers its own name
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec pihole-app dig +short +time=5 +tries=1 pi.hole @127.0.0.1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Not Be Empty    ${output}

Unbound control
    [Arguments]    ${command}
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec pihole-unbound unbound-control ${command}
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    RETURN    ${output}

Expired answers count
    ${output} =    Unbound control    stats_noreset
    ${count} =    Evaluate    re.search(r'^total\\.num\\.expired=(\\d+)', $output, re.M).group(1)    modules=re
    RETURN    ${count}

Empty the Pi-hole DNS cache
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec pihole-app pihole reloaddns
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    # FTL empties its cache a moment after the command returns
    Sleep    2s

Pi-hole lookup
    [Arguments]    ${query}
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec pihole-app dig +time=3 +tries=1 ${query} @127.0.0.1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    RETURN    ${output.strip()}

Pi-hole container log
    # The node sends the container logs to the journal, podman logs returns nothing
    ${id}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman inspect pihole-app --format '{{.Id}}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${output}  ${rc} =    Execute Command
    ...    journalctl CONTAINER_ID_FULL=${id.strip()} -o cat --no-pager
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Not Be Empty    ${output}
    RETURN    ${output}

Query the block list database
    [Arguments]    ${sql}
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec pihole-app pihole-FTL sqlite3 -readonly /etc/pihole/gravity.db "${sql}"
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    RETURN    ${output.strip()}

Blocked domain count
    ${count} =    Query the block list database    select count(*) from gravity
    RETURN    ${count}

Block lists are filled
    ${count} =    Blocked domain count
    Should Be True    ${count} > 0    msg=the block list database is empty

Update the block lists
    # A list server that never answers would block pihole -g for ever
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec pihole-app timeout -s INT -k 10 300 pihole -g 2>&1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}

Domain is blocked
    [Arguments]    ${domain}
    ${output} =    Pi-hole lookup    +short ${domain}
    Should Be Equal    ${output}    0.0.0.0

Refill the block lists if empty
    Wait Until Keyword Succeeds    120s    5s    DNS server answers    udp
    ${count} =    Blocked domain count
    IF    ${count} == 0
        # The container may be unable to replace a cached list with a wrong SELinux label
        Execute Command
        ...    runagent -m ${module_id} bash -c 'podman unshare find "$(podman volume inspect etc --format "{{.Mountpoint}}")/pihole/listsCache" -name "list.*" -delete'
        Update the block lists
        Block lists are filled
    END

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
    RETURN    ${health}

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
    # A release older than the option has no such field, and resolves with its own upstream
    RETURN    ${{ $config.get('recursive_resolution', False) }}

Configure recursive resolution
    [Arguments]    ${value}
    ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/configure-module --data '{"host":"${TEST_HOST}","lets_encrypt":false,"recursive_resolution":${value}}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Read configuration
    ${output}  ${rc} =    Execute Command    api-cli run module/${module_id}/get-configuration --data '{}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${config} =    Evaluate    json.loads($output)    modules=json
    RETURN    ${config}

Configure module
    [Arguments]    ${fields}
    # Validation errors may come on either stream
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/configure-module --data '{"host":"${TEST_HOST}",${fields}}'
    ...    return_rc=True  return_stderr=True
    RETURN    ${output}${error}    ${rc}

Pod port bindings
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman pod inspect pihole
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${pod} =    Evaluate    json.loads($output)    modules=json
    # podman 4 returns an object, podman 5 a list of one
    ${pod} =    Evaluate    $pod[0] if isinstance($pod, list) else $pod
    ${ports} =    Evaluate    sorted($pod['InfraConfig']['PortBindings'])
    RETURN    ${ports}

Firewall service ports
    ${output}  ${rc} =    Execute Command    firewall-cmd --info-service=${module_id}
    ...    return_rc=True
    # 101 is INVALID_SERVICE: the service is deleted when it has no port left
    IF    ${rc} == 101    RETURN    ${{ [] }}
    Should Be Equal As Integers    ${rc}  0
    ${ports} =    Evaluate    sorted(next(l.split()[1:] for l in $output.splitlines() if l.strip().startswith('ports:')))
    RETURN    ${ports}

Port 853 is closed
    ${output} =    Execute Command    ss -Hltn 'sport = :853'
    Should Be Empty    ${output}
    ${output}  ${rc} =    Execute Command
    ...    python3 -c 'import socket; socket.create_connection(("127.0.0.1",853),5)' 2>&1
    ...    return_rc=True
    Should Not Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    ConnectionRefusedError
    ${ports} =    Pod port bindings
    Should Not Contain    ${ports}    853/tcp
    # The cases that call it run with port 53 limited to private networks
    ${ports} =    Firewall service ports
    Should Be Empty    ${ports}
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user is-active pihole-dot.service
    ...    return_rc=True  return_stdout=False
    Should Not Be Equal As Integers    ${rc}  0

DNS rich rules
    ${output}  ${rc} =    Execute Command    firewall-cmd --list-rich-rules
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${rules} =    Evaluate    sorted(l.strip() for l in $output.splitlines() if 'port="53"' in l)
    RETURN    ${rules}

Port 53 is limited to private networks
    ${ports} =    Firewall service ports
    Should Not Contain    ${ports}    53/tcp
    Should Not Contain    ${ports}    53/udp
    ${rules} =    DNS rich rules
    Should Be Equal    ${rules}    ${{ sorted($DNS_RICH_RULES) }}

Port 53 is open to any network
    ${ports} =    Firewall service ports
    Should Be Equal    ${ports}    ${{ ['53/tcp', '53/udp'] }}
    ${rules} =    DNS rich rules
    Should Be Empty    ${rules}

Configure port 53 for any network
    [Arguments]    ${value}
    ${output}  ${rc} =    Configure module    "lets_encrypt":false,"dns_any_network":${value}
    Should Be Equal As Integers    ${rc}  0    msg=${output}

DoT container is active
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user is-active pihole-dot.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

DoT answer
    [Arguments]    ${domain}
    # Same message as over TCP, inside TLS. The certificate is not verified:
    # the fingerprint cases check it. Without EDNS the reply ends with the
    # address of the last A record.
    ${output}  ${rc} =    Execute Command
    ...    python3 -c 'import socket,ssl,struct; n=b"".join(bytes([len(p)])+p.encode() for p in "${domain}".split(".")); q=b"\\x12\\x34\\x01\\x00\\x00\\x01"+b"\\x00"*6+n+b"\\x00\\x00\\x01\\x00\\x01"; c=ssl.create_default_context(); c.check_hostname=False; c.verify_mode=ssl.CERT_NONE; s=c.wrap_socket(socket.create_connection(("127.0.0.1",853),10)); s.sendall(struct.pack("!H",len(q))+q); f=s.makefile("rb"); d=f.read(struct.unpack("!H",f.read(2))[0]); print(struct.unpack("!H",d[6:8])[0], socket.inet_ntoa(d[-4:]))'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${count}  ${address} =    Evaluate    $output.split()
    RETURN    ${count}    ${address}

DoT server answers
    [Arguments]    ${domain}
    ${count}  ${address} =    DoT answer    ${domain}
    Should Not Be Equal    ${count}    0

DoT answer is
    [Arguments]    ${domain}    ${expected}
    ${count}  ${address} =    DoT answer    ${domain}
    Should Not Be Equal    ${count}    0
    Should Be Equal    ${address}    ${expected}

DoT certificate fingerprint is
    [Arguments]    ${expected}
    ${output} =    Execute Command
    ...    openssl s_client -connect 127.0.0.1:853 -servername ${TEST_HOST} </dev/null 2>/dev/null | openssl x509 -noout -fingerprint -sha256
    Should Be Equal    ${output.strip()}    ${expected.strip()}

Remove the uploaded certificate
    [Arguments]    ${traefik}    ${cert_dir}
    Execute Command
    ...    api-cli run module/${traefik}/delete-certificate --data '{"path":"custom_certificates/${TEST_HOST}.crt","type":"custom"}'
    Execute Command
    ...    runagent -m ${traefik} python3 -c 'import agent; agent.set_env("UPLOAD_CERTIFICATE_VERIFY_TYPE", "chain")'
    Execute Command    rm -rf ${cert_dir}

Restore the TLS certificate directory
    Execute Command
    ...    runagent -m ${module_id} bash -c 'if [ -f tls-certs ]; then rm tls-certs; fi; if [ -d tls-certs.robot ]; then mv tls-certs.robot tls-certs; fi; systemctl --user restart pihole-dot.service'
    Wait Until Keyword Succeeds    60s    5s    DoT container is active

Port 853 is listening
    ${output} =    Execute Command    ss -Hltn 'sport = :853'
    Should Not Be Empty    ${output}

Stop the 853 listener
    [Arguments]    ${pid}
    Execute Command    kill ${pid}
    Wait Until Keyword Succeeds    30s    2s    Port 853 is free

Port 853 is free
    ${output} =    Execute Command    ss -Hltn 'sport = :853'
    Should Be Empty    ${output}

DoT is running in get-health
    ${health} =    Read get-health
    ${dot} =    Set Variable    ${health}[pihole_dot]
    Should Not Be Equal    ${dot}    ${None}
    Should Be True    $dot['running']

Default Traefik
    ${traefik}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} python3 -c 'import agent; print(agent.resolve_agent_id("traefik@node").removeprefix("module/"))'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    RETURN    ${traefik.strip()}

Upload a certificate for the test host
    [Arguments]    ${traefik}    ${cert_dir}
    # As the ns8-traefik tests do: a self-signed upload is refused otherwise
    ${rc} =    Execute Command
    ...    runagent -m ${traefik} python3 -c 'import agent; agent.set_env("UPLOAD_CERTIFICATE_VERIFY_TYPE", "selfsign")'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${output}  ${rc} =    Execute Command
    ...    openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj /CN=${TEST_HOST} -addext subjectAltName=DNS:${TEST_HOST} -keyout ${cert_dir}/server.key -out ${cert_dir}/server.pem 2>&1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${fingerprint} =    Execute Command    openssl x509 -in ${cert_dir}/server.pem -noout -fingerprint -sha256
    Should Not Be Empty    ${fingerprint}
    ${output}  ${rc} =    Execute Command
    ...    api-cli run module/${traefik}/upload-certificate --data '{"keyFile":"'$(base64 -w0 ${cert_dir}/server.key)'","certFile":"'$(base64 -w0 ${cert_dir}/server.pem)'"}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    RETURN    ${fingerprint}

Custom certificate is reported
    ${config} =    Read configuration
    Should Be Equal    ${config}[custom_certificate]    ${TRUE}

Turn off DoT and remove the certificate
    [Arguments]    ${traefik}    ${cert_dir}
    Configure module    "lets_encrypt":false,"dot_enabled":false
    Remove the uploaded certificate    ${traefik}    ${cert_dir}
    Wait Until Keyword Succeeds    60s    5s    Port 853 is closed
