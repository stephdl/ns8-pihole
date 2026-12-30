# Admin guide

**English** · [Français](fr/admin-guide.md) · [Español](es/admin-guide.md) · [Italiano](it/admin-guide.md) · [Deutsch](de/admin-guide.md)

This guide is for the NS8 administrator who runs the module. Setting up the devices is in the
[client guide](client-guide.md). How the module works inside is in
[architecture](architecture.md).

The examples use the instance `pihole1`.

## Before you install

Pi-hole needs port 53, TCP and UDP, on the node. Pick a node where no other DNS server runs. A
Samba domain controller, dnsmasq or another Pi-hole on the same node already holds it. The
Settings page then shows **A DNS server is running** and does not let you save.

Only one instance can run on a node.

The node address must stay the same: every device asks Pi-hole at this address. Give the node a
fixed address, or a DHCP reservation on your router.

## Install

```sh
add-module ghcr.io/stephdl/pihole:latest 1
```

The output of the command returns the instance name, for example `pihole1`.

## Settings

Fill in the Settings page, or run `configure-module`:

```sh
api-cli run module/pihole1/configure-module --data - <<EOF
{
  "host": "pihole.example.org",
  "http2https": true,
  "lets_encrypt": false,
  "webpassword": "Choose,a-Pass1",
  "recursive_resolution": true,
  "dot_enabled": false,
  "dns_any_network": false
}
EOF
```

`host`, `http2https` and `lets_encrypt` are required. The other fields are optional.

- `host`: host name of the web admin, with at least one dot. It must not be used by another route
  of Traefik.
- `http2https`: redirect HTTP to HTTPS (true/false).
- `lets_encrypt`: request a Let's Encrypt certificate (true/false). Needs a public name pointing
  to the node.
- `webpassword`: password of the Pi-hole web admin. Required the first time. Leave it out
  later to keep the current one. The Settings page asks for at least 8 characters, with lowercase
  and uppercase letters, a digit and a symbol, and asks for it twice. After the first time, turn on
  **Change web admin password** to set a new one.
- `recursive_resolution`: resolve names with the Unbound resolver of the module (true/false). Leave
  it out to keep the current choice. See [Upstream DNS servers](#upstream-dns-servers).
- `dot_enabled`: answer DNS over TLS on port 853 (true/false). Needs `lets_encrypt` true, or a
  certificate uploaded to Traefik for `host`. Leave it out to keep the current choice. See
  [DNS over TLS](#dns-over-tls).
- `dns_any_network`: answer DNS on port 53 from any network, as a public resolver (true/false).
  Off by default: only private networks can query port 53. Leave it out to keep the current
  choice. See [Security of port 53](#security-of-port-53).

Saving restarts Pi-hole. DNS answers stop for a few seconds.

Read the settings with:

```sh
api-cli run module/pihole1/get-configuration
```

It never returns the web password.

## Status page

The health card of the Status page shows the state of Pi-hole, Unbound and the pod, the upstream
mode and whether port 53 is listening. A warning shows on top when Unbound is not running or not
healthy. Healthy means that Unbound answers, not that the Internet is reachable.

**Outgoing DNS (port 53)** tells whether Unbound can reach the Internet. **Internet blocked** means
that no root server answers on port 53, over UDP or TCP. The page then takes about 12 seconds to
show the health, and nothing is restarted. Load the page again after the outage.

With recursive resolution off, Unbound does not run and shows as disabled, and the outgoing port 53
is not checked. Read the same data with:

```sh
api-cli run module/pihole1/get-health --data '{}'
```

## The web admin

Open `https://pihole.example.org/admin`, or the **Open pihole** button of the Status page, and log
in with the password. Everything about filtering is set there: the block lists, the allowed and
denied domains, the upstream DNS servers, the local DNS records and the query log.

## Upstream DNS servers

Pi-hole sends the allowed names to upstream DNS servers. The **Recursive resolution** option of
the Settings page chooses them. The details are in [recursive DNS](recursive-dns.md).

### Recursive resolution on

The module runs Unbound, a recursive resolver, in the same pod as Pi-hole. Unbound asks the root
servers and the servers of each domain itself. No public resolver sees your queries, and there is
no fallback to one. Unbound listens only on `127.0.0.1:5335` inside the pod. No new port is open
on the node.

When you save the Settings page with the option on, the module sets the Pi-hole upstream to
`127.0.0.1#5335` and turns off the Pi-hole DNSSEC check. Unbound already checks DNSSEC.

**Each save with the option on overwrites the upstream servers.** If you changed them in the web
admin, **Settings > DNS**, the next save of the Settings page puts `127.0.0.1#5335` back. To keep
your own upstream servers, turn the option off, then set them in the web admin.

A new install has the option on.

Unbound needs to reach the Internet on port 53, UDP and TCP. If the node starts without Internet,
Unbound logs a warning and starts with the trust anchor it already has. It keeps running during
the outage, and resolution comes back alone, usually within 30 seconds after the link is back.

During an outage, the names still in the cache keep answering for up to one day. An old answer can
also hide a domain whose DNSSEC is broken: [flush its name](recursive-dns.md#check-it) to see the
failure.

Check it with:

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 . SOA @127.0.0.1
```

The answer shows `rcode: NOERROR` when Unbound resolves.

### Recursive resolution off

Unbound does not run. When you switch the option from on to off, the module stops Unbound, turns
the Pi-hole DNSSEC check on and resets the upstream servers to the Pi-hole default, the Google servers `8.8.8.8` and `8.8.4.4`.
Set your own servers in the web admin, **Settings > DNS**, after the save.

A save with the option already off changes nothing. The upstream servers and the DNSSEC choice you
set in the web admin are kept across saves, restarts and updates.

The Google servers are the fallback of the upstream image, `docker-pi-hole`. The module writes the
same list on the switch, so Pi-hole keeps answering.

An install updated from a version without this option keeps its upstream servers, and the option
is off. Turn it on in the Settings page when you want it.

## DNS over TLS

The **DNS over TLS** option of the Settings page answers encrypted DNS queries on port 853, TCP.
Android Private DNS and other DoT clients can use it. A new install has the option off, and port
853 stays closed.

DoT clients check the certificate, so it must be trusted. Turn on **Let's Encrypt**, or upload a
certificate for the host name in **Settings > TLS certificates** of the cluster admin.
An uploaded certificate covers the host name when one of its names is the host
name itself, or the wildcard of its parent domain: `*.example.org` covers
`pihole.example.org`. Without either, the module refuses `dot_enabled` true with the validation
error `dot_requires_certificate`. `get-configuration` returns `custom_certificate: true` when an
uploaded certificate covers the saved host name.

Port 853 serves the certificate of the host name of the Settings page, the same one as the web
admin. Point the DoT clients to this name. When Traefik renews or replaces the certificate, port
853 follows it.

When the option is on, the module opens 853/tcp in the node firewall to every network. Turn it
off to close it. The port 53 option of [Security of port 53](#security-of-port-53) does not
change 853.

### Who can reach port 853

Port 853 is open to every source by design. DoT runs over TCP and TLS, so the source address
cannot be forged and there is no amplification, unlike plain DNS on port 53. But anyone who
reaches port 853 can query Pi-hole. All DoT clients also share one rate limit, because they all
look like `127.0.0.1` (`dns.rateLimit`, 1000 queries per 60 seconds by default). One busy or
hostile client can get every DoT device refused. If only known networks need DoT, restrict the
source addresses in the firewall of your provider or your router. A per-IP limit is planned
separately.

A small TLS proxy in the pod receives the DoT queries and passes them to Pi-hole, so the block
lists still apply. Pi-hole sees every DoT query coming from `127.0.0.1`:

- The query log shows `127.0.0.1` as client for every DoT query.
- Per-client groups do not apply to DoT clients. They get the default group.
- All DoT queries share one rate limit bucket. Pi-hole allows 1000 queries per 60 seconds per
  client by default (`dns.rateLimit`). With many DoT devices, raise it in the web admin,
  **Settings > All settings > DNS**.

If another process already holds port 853 on the node, the Settings page shows a warning and
the save fails with the validation error `dot_port_in_use`. `get-configuration` returns
`dot_port_bound: true` in that case. Find the process with `ss -ltnp 'sport = :853'`, stop it,
then save again. Pi-hole keeps running on port 53 meanwhile.

## No DHCP from Pi-hole

The module does not let Pi-hole hand out addresses. Its DHCP server needs rights a rootless
container does not have, and the module publishes no DHCP port. Keep the DHCP server of your
router, and make it give the node address as DNS server. The steps are in the
[client guide](client-guide.md#the-router).

## Security of port 53

```mermaid
flowchart LR
    L["Private networks"] -- "53" --> N["NS8 node<br/>port 53"]
    I["Internet"] -- "53" --> F{"Answer DNS on port 53<br/>from any network"}
    F -- "off (default)" --> X["dropped by the<br/>node firewall"]
    F -. "on" .-> N
```

By default the node firewall accepts port 53, TCP and UDP, only from private networks:

- IPv4: `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, and `100.64.0.0/10` (carrier-grade NAT,
  Tailscale).
- IPv6: `fc00::/7` (unique local) and `fe80::/10` (link local).

The module adds one firewall rich rule per network and protocol, 12 rules in all, in the default
zone. Check them with `firewall-cmd --list-rich-rules`. A query from any other address gets no
answer, so a node with a public address is not an open resolver.

The **Answer DNS on port 53 from any network** option of the Settings page, `dns_any_network` in
`configure-module`, opens port 53 to every address. The module then puts 53/tcp and 53/udp in its
public service, named after the instance, and removes the rich rules. Pi-hole becomes a public
resolver. An open resolver gets abused for attacks on other people. Turn it on only when the
clients are outside these networks, for example a LAN on public addresses, and block port 53 from
the Internet in the firewall of your provider. These rules do not cover port 853, which has its
own option and its own exposure. See [Who can reach port 853](#who-can-reach-port-853).

Each save of the Settings page applies the rules again. When the option is off and DNS over TLS
is off, the module public service has no port left and the module deletes it:
`firewall-cmd --info-service=pihole1` then fails. The rules live in the default zone only. An
interface in another custom zone does not get them.

## Backup, restore and clone

The backup holds the `etc` volume, with the whole Pi-hole configuration and its database, and
the web password. The settings of the module come with it. The `unbound` volume is not in the
backup: it holds only the DNSSEC trust anchor, which Unbound rebuilds.

A restore runs `configure-module` again with the saved host, redirection and recursive
resolution, DNS over TLS and port 53 choices, and the saved password. A backup taken before the
recursive resolution option restores with the option off. A backup taken before the port 53
option restores with port 53 limited to private networks. A clone keeps the host, redirection,
DNS over TLS and port 53 choices of the source, and its password. The target node must have
port 53 free.

A restore, a clone and a move turn Let's Encrypt off, because the DNS may still point to the
old node. Turn it on again in Settings when the host name points to the new one. DNS over TLS
goes off with it when it used that certificate.

## Update

An update restarts Pi-hole and Unbound on the new images. The Pi-hole image tag, the Alpine base
and the Unbound version are pinned in `build-images.sh` and Renovate follows them.

The update to the version with the port 53 option limits port 53 to private networks, without a
save of the Settings page. A Pi-hole that answered clients outside these networks stops answering
them. Turn on **Answer DNS on port 53 from any network** to open it again.

If block lists are enabled but Pi-hole has no blocked domain left, the update downloads the lists
again. This can add a few minutes to the update. If it fails, the update still succeeds and the
journal of the node has a warning. Then download the lists by hand:

```sh
runagent -m pihole1 podman exec pihole-app pihole -g
```

## Uninstall

```sh
remove-module --no-preserve pihole1
```

The module closes port 53, removes its firewall rules and removes its route. Point your devices to another DNS server first,
or they lose name resolution.

## Troubleshooting

Check that Pi-hole answers, from a computer of the LAN. Replace `192.168.1.10` with the address of
the node:

```sh
nslookup example.org 192.168.1.10
nslookup adservice.google.com 192.168.1.10
```

The first gives a real address. The second gives `0.0.0.0` if the name is in a block list.

Show the module environment:

```sh
runagent -m pihole1 env
```

Show the containers, then open a shell in Pi-hole:

```sh
runagent -m pihole1 podman ps
runagent -m pihole1 podman exec -ti pihole-app sh
```

Follow all the logs of the instance as root:

```sh
journalctl _UID=$(id -u pihole1) -f
```

Each container logs under its own name. For example, only the logs of Unbound:

```sh
journalctl -t pihole-unbound -f
```

The Settings page shows **A DNS server is running**: another service holds port 53 on the node.
Remove it, or install Pi-hole on another node.

Devices still see the ads: they do not use Pi-hole. Check their DNS server with the
[client guide](client-guide.md#check-it-works).
