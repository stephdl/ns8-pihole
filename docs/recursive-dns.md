# Recursive DNS

**English** · [Français](fr/recursive-dns.md) · [Español](es/recursive-dns.md) · [Italiano](it/recursive-dns.md) · [Deutsch](de/recursive-dns.md)

What Pi-hole does with the **Recursive resolution** option. The page has three parts, one per
reader:

- [For the devices](#for-the-devices): whoever sets up the network and uses it.
- [For the administrator](#for-the-administrator): whoever runs the module on NS8.
- [Inside the module](#inside-the-module): whoever reads or changes the code.

The examples use the instance `pihole1` and the node address `192.168.1.10`.

## For the devices

Pi-hole does not know the address of every name on the Internet. For each name it does not block,
it asks another server. With recursive resolution on, that server is Unbound, a resolver that runs
next to Pi-hole on the same node. Unbound finds the answer itself, from the servers that own each
domain. No public resolver, like Google or Cloudflare, sees the names your devices ask.

```mermaid
sequenceDiagram
    participant D as Device
    participant P as Pi-hole 192.168.1.10
    participant U as Unbound, on the same node
    participant I as DNS servers of the Internet
    D->>P: what is ads.example.net?
    P-->>D: 0.0.0.0, blocked
    D->>P: what is example.org?
    P->>U: what is example.org?
    U->>I: asks the servers that own example.org
    I-->>U: 93.184.215.14
    U-->>P: 93.184.215.14
    P-->>D: 93.184.215.14
```

Nothing changes on the devices. They keep `192.168.1.10` as DNS server, and the blocked names
still answer `0.0.0.0`. The setup of the router and the devices is in the
[client guide](client-guide.md).

You may notice two things:

- The first visit to a site nobody on the network has visited can take a fraction of a second
  more. Unbound must ask several servers. The next visits come from its cache.
- Unbound checks the signatures of the domains that sign their DNS, called DNSSEC. When a
  signature is wrong, the name does not resolve, while it may work on another network. The device
  shows an error like "server not found". Tell the administrator the name and the time. An old
  answer can hide the problem for up to one day.

## For the administrator

### What the option changes

```mermaid
flowchart LR
    P["Pi-hole"]
    subgraph On["Recursive resolution on"]
        UB["Unbound<br/>127.0.0.1 port 5335"] --> RT["root servers"] --> TLD["servers of .org, .com..."] --> AU["servers of the domain"]
    end
    subgraph Off["Recursive resolution off"]
        UP["upstream servers set<br/>in the web admin"]
    end
    P -- "on" --> UB
    P -- "off" --> UP
```

With the option on, Pi-hole sends every name it does not block and does not know to Unbound, and
only to Unbound. There is no fallback to a public resolver. If Unbound cannot resolve, the devices
get the last known answer for up to one day, or no answer.

With the option off, Pi-hole uses the upstream servers set in the web admin,
**Settings > DNS**. The switch from on to off resets them and turns the Pi-hole DNSSEC check on,
see below. A later save with the option off does not touch them.

A new install has the option on. An install updated from a version without the option has it off,
so it keeps its upstream servers.

### Turn it on or off

In the Settings page, switch **Recursive resolution** and save. Or:

```sh
api-cli run module/pihole1/configure-module --data - <<EOF
{
  "host": "pihole.example.org",
  "http2https": true,
  "lets_encrypt": false,
  "recursive_resolution": true
}
EOF
```

Saving restarts Pi-hole and Unbound. DNS answers stop for a few seconds.

```mermaid
flowchart TD
    S["Save the Settings page"] --> Q{"Recursive resolution?"}
    Q -- "on" --> W["upstream set to 127.0.0.1#35;5335<br/>Pi-hole DNSSEC check off"]
    Q -- "off, was on" --> B["upstream reset to 8.8.8.8, 8.8.4.4<br/>Pi-hole DNSSEC check on"]
    Q -- "off, was off" --> K["upstream servers and DNSSEC<br/>left as set in the web admin"]
    W --> E["an upstream changed in the web admin<br/>is replaced at the next save"]
```

**Each save with the option on replaces the upstream servers.** If you set your own servers in the
web admin while the option is on, the next save of the Settings page puts Unbound back. To keep
your own servers, turn the option off, then set them in the web admin.

When it turns the option on, the module turns off the DNSSEC check of Pi-hole. Unbound does it,
and a second check would only cost time.

When it switches the option from on to off, the module turns the Pi-hole DNSSEC check back on,
because Unbound no longer does it for Pi-hole. It also resets the upstream servers to the Pi-hole
default, `8.8.8.8` and `8.8.4.4`. The module stops Unbound, so an upstream left at
`127.0.0.1#5335` would get no answer.

**Turning the option off replaces your upstream servers with the Pi-hole default.** Set your own
servers in the web admin, **Settings > DNS**, after the save. A save with the option already off
changes nothing.

### What the node needs

Unbound talks to the DNS servers of the Internet from the node. The node must reach any address
on port 53, UDP and TCP, over IPv4. Unbound does not use IPv6 to reach them. TCP is needed for the
large answers, which Unbound does not send over UDP to avoid fragmented packets.

No new port is open on the node. Unbound listens only on `127.0.0.1:5335`, inside the pod of
Pi-hole.

### Privacy, and what it does not hide

No single company sees all your queries any more. But Unbound sends them in clear on port 53. Your
Internet provider can still read them, and each server sees the part of the name it owns. Unbound
sends only the part each server needs: the root servers see `.org`, not `www.example.org`.

### Names that resolve to private addresses

Unbound drops the answers of Internet domains that point to an address of the LAN ranges
`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `169.254.0.0/16`, `fd00::/8` and `fe80::/10`. This
helps against an attack called DNS rebinding. Other ranges, like `127.0.0.0/8` or `100.64.0.0/10`,
are not in the list and pass through. If one
of your public domains points to a LAN address on purpose, set it as a local DNS record in the
Pi-hole web admin, **Settings > Local DNS Records**. Pi-hole answers its local records itself,
before it asks Unbound.

### Start without Internet

When the node starts without Internet, Unbound logs
`WARNING: trust anchor refresh failed, Unbound keeps the stored anchor` and starts anyway. It
keeps running during the outage. Pi-hole still answers the blocked names and its local records.
Resolution comes back alone, usually within 30 seconds after the link is back.

A health check asks Unbound for its version every 30 seconds, which needs no Internet. It restarts
Unbound only when it is frozen.

`unbound-anchor` runs only at start. If names still fail long after the link is back,
restart Unbound: `runagent -m pihole1 systemctl --user restart pihole-unbound.service`.

```mermaid
sequenceDiagram
    participant H as podman health check
    participant U as Unbound
    Note over H,U: node starts, no Internet
    U->>U: keeps the stored trust anchor
    loop every 30 seconds, after a 60 seconds grace time
        H->>U: version.bind
        U-->>H: refused, healthy
    end
    Note over H,U: Internet is back
    Note over U: resolves again, no restart
```

### Internet outage

When the Internet goes down, the names still in the cache keep answering for up to one day after
their TTL. The first answer can take 2 seconds. Names nobody asked before do not resolve. The
blocked names stay blocked. A restart empties the cache. When the link is back, a fresh answer can
take about 30 seconds to replace the old one. The Status page shows **Internet blocked** during
the outage.

### Check it

Ask Unbound directly:

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 . SOA @127.0.0.1
```

The answer shows `rcode: NOERROR`. Check the upstream of Pi-hole:

```sh
runagent -m pihole1 podman exec --user pihole pihole-app pihole-FTL --config dns.upstreams
```

The answer is `[ 127.0.0.1#5335 ]` while the option is on.

Show the health of Unbound and its logs:

```sh
runagent -m pihole1 podman ps
journalctl -t pihole-unbound -f
```

An old answer can hide a broken DNSSEC for up to one day. Flush the name first, see below.

A name fails on Pi-hole but works on a public resolver: check whether its DNSSEC is broken.

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 example.org @127.0.0.1
```

`rcode: SERVFAIL` here, and an answer from a public resolver, mean Unbound rejects the signature.
The owner of the domain must fix it. Until then, turn the option off if the name is needed.

Unbound logs each failure with its reason. Look for the name in the journal:

```sh
journalctl -t pihole-unbound | grep -E 'SERVFAIL|validation failure' | grep example.org
```

Unbound and Pi-hole both keep old answers, for example after the owner of a domain fixes it. Drop
the name in Unbound, then empty the cache of Pi-hole, in this order:

```sh
runagent -m pihole1 podman exec pihole-unbound unbound-control flush example.org
runagent -m pihole1 podman exec pihole-app pihole reloaddns
```

`flush` drops this exact name only. Do not use `flush_zone`: it keeps the answers that have already
expired. During an outage, a flushed name stops answering.

### Backup, restore and update

The choice is saved with the module settings and comes back with a restore or a clone. A backup
taken before the option existed restores with the option off. The `unbound` volume is not in the
backup: it holds only the DNSSEC trust anchor, which Unbound rebuilds.

## Inside the module

### Containers

```mermaid
flowchart LR
    subgraph Pod["pod pihole, one network namespace"]
        P["pihole-app<br/>pihole-FTL :53"]
        U["pihole-unbound<br/>Unbound 127.0.0.1:5335"]
    end
    V1[("volume etc<br/>pihole.toml")]
    V2[("volume unbound<br/>root.key")]
    P -- "dns.upstreams" --> U
    P --- V1
    U --- V2
    U -- "53 UDP and TCP, IPv4" --> I["root, TLD and<br/>authoritative servers"]
```

`pihole-unbound` is built in `build-images.sh` from Alpine, with the `unbound` and `drill`
packages. `unbound/unbound.conf` and `unbound/entrypoint.sh` come from the repository. The Alpine
and Unbound versions are pinned there, and Renovate follows them.

Both containers share the network namespace of the pod. Pi-hole reaches Unbound on `127.0.0.1`,
and the pod publishes no port for it.

### One resolution

Pi-hole answers the blocked names and its local records itself. For the rest, it asks its cache,
then Unbound. Unbound asks its own cache, then walks the tree from the root.

```mermaid
sequenceDiagram
    participant P as pihole-FTL
    participant U as Unbound
    participant R as root server
    participant T as .org server
    participant A as example.org server
    P->>U: www.example.org A
    Note over U: cache miss
    U->>R: org NS, QNAME minimised
    R-->>U: .org servers + DS of org, signed
    U->>T: example.org NS
    T-->>U: example.org servers + DS of example.org, signed
    U->>A: www.example.org A
    A-->>U: 93.184.215.14 + RRSIG
    Note over U: checks the chain of signatures up to root.key
    U-->>P: 93.184.215.14, AD bit set
    Note over U: a bad signature gives SERVFAIL, or the old answer if there is one
```

The settings of `unbound.conf` behind it:

| Setting | Why |
| --- | --- |
| `interface: 127.0.0.1@5335`, `access-control: 127.0.0.0/8 allow` | only Pi-hole, in the pod, can ask |
| no `forward-zone` | Unbound resolves alone, with no public resolver behind it |
| `do-ip6: no` | the node may have no IPv6 route to the Internet |
| `qname-minimisation: yes` | each server sees only the labels it needs |
| `harden-glue`, `harden-dnssec-stripped` | drop out-of-zone glue, and answers whose signatures were removed |
| `edns-buffer-size: 1232` | no fragmented UDP, large answers go over TCP |
| `prefetch: yes` | popular names are refreshed before their cache entry expires |
| `serve-expired: yes` | when no fresh answer comes in 1.8 seconds, the last known one is served, for up to one day after its TTL |
| `private-address: ...` | answers pointing to the listed LAN ranges are dropped, against DNS rebinding. Loopback and `100.64.0.0/10` are not listed |
| `auto-trust-anchor-file` | the root key is kept up to date in the `unbound` volume (RFC 5011) |
| `infra-host-ttl: 60`, `infra-keep-probing: yes`, `val-bogus-ttl: 30` | short timers, so Unbound recovers fast after a start without Internet |

### Start

```mermaid
sequenceDiagram
    participant S as pihole.service
    participant UB as pihole-unbound.service
    participant E as entrypoint.sh
    participant APP as pihole-app.service
    S->>S: podman pod create, publish 53 and TCP_PORT
    S->>UB: start
    UB->>E: podman run, health check set
    E->>E: copy the image anchor to the volume, if empty
    E->>E: unbound-anchor, 20 seconds limit
    Note over E: on failure, prints the WARNING and goes on
    E->>E: exec unbound -d
    S->>APP: start, after pihole-unbound
```

`pihole.service` starts both container units. `pihole-unbound.service` starts before
`pihole-app.service`, but it is `Type=forking` around `podman run -d`: systemd goes on when the
container exists, not when Unbound listens. The entrypoint first runs `unbound-anchor`, up to 20
seconds. Until Unbound listens on 5335, the queries Pi-hole forwards fail.

`unbound-anchor` exits 1 when it updated the anchor, which is a success. A failure can exit 0 and
shows only in the verbose output, so the entrypoint also greps it for `fail` or `error`.

The health check runs `drill -p 5335 version.bind CH TXT @127.0.0.1` and accepts any `rcode`. It
starts after 60 seconds, runs every 30 seconds with a 10 seconds timeout, and restarts the
container after 3 failures (`--health-on-failure restart`).

### Setting the Pi-hole upstream

The choice lives in the module environment as `RECURSIVE_RESOLUTION`, `True` or `False`.

```mermaid
flowchart TD
    C["create-module/20recursive_resolution"] -- "True" --> ENV[("RECURSIVE_RESOLUTION")]
    UPD["update-module.d/10recursive_resolution<br/>only when missing"] -- "False" --> ENV
    CFG["configure-module/10configure_environment_vars<br/>only when recursive_resolution is sent"] -- "True or False" --> ENV
    R85 -- "applied value, at its end" --> PREV[("RECURSIVE_RESOLUTION_PREVIOUS")]
    RST["restore-module/06copyenv"] -- "saved value, else False" --> ENV
    CL["clone-module/50Traefik"] -- "value of the source" --> CFG
    ENV --> R85["configure-module/85recursive_resolution"]
    PREV --> R85
    CFG -- "only when missing" --> PREV
    ENV --> GC["get-configuration"]
```

`RECURSIVE_RESOLUTION_PREVIOUS` is the last value step 85 applied with success. Step 85 writes it
at its end, on every branch. A failed run leaves it alone, so the next save retries the switch.
`configure-module/10configure_environment_vars` creates it from `RECURSIVE_RESOLUTION` when it is
missing. A restore, a clone, an old install and a save without the field give equal values, so
none of them is a switch.

`configure-module/85recursive_resolution` runs after the restart of the pod. When neither value is
`True`, it exits and changes nothing. Otherwise:

```mermaid
flowchart TD
    A["RECURSIVE_RESOLUTION or<br/>RECURSIVE_RESOLUTION_PREVIOUS is True"] --> W{"dig @127.0.0.1 pi.hole<br/>answers within 120 s?"}
    W -- "no" --> F1["step fails"]
    W -- "yes" --> N{"RECURSIVE_RESOLUTION<br/>is True?"}
    N -- "yes" --> S["dns.upstreams 127.0.0.1#35;5335<br/>dns.dnssec false"]
    N -- "no, switch on to off" --> S2["dns.upstreams 8.8.8.8, 8.8.4.4<br/>dns.dnssec true"]
    S --> R{"read back<br/>as written?"}
    S2 --> R
    R -- "no" --> F2["step fails"]
    R -- "yes" --> OK["done"]
```

The default list is the one `start.sh` of the Pi-hole image writes when `dns.upstreams` is empty.
`pihole-FTL` has no command to reset a key, so the step writes the list itself.

The step waits for a DNS answer, not for the process. The `start.sh` of the Pi-hole image writes
its own defaults with short `pihole-FTL` calls before it starts the daemon. When `dns.upstreams`
is empty, one of them sets the Google servers. Writing too early could be overwritten.

The upstream is written with `pihole-FTL --config`, not with a `FTLCONF_dns_upstreams` variable.
A variable would make the field read-only in the web admin, also with the option off. The value is
stored in `pihole.toml`, in the `etc` volume, so it survives restarts and updates without the
step.

### Tests

`tests/pihole.robot` checks that:

- port 5335 is not published on the node,
- a new install has the option on, with `[ 127.0.0.1#5335 ]` as upstream and `dns.dnssec` false,
- an updated install has the option off and keeps its upstream,
- DNS answers again within 120 seconds after a start without Internet, with outbound DNS and
  HTTPS blocked,
- an outage of more than 3 minutes does not restart Unbound,
- `get-health` reports the outgoing port 53 as `ok`, `blocked` during an outage, and null with the
  option off,
- in an outage, a name whose TTL is over still answers from Unbound, and a denied name stays blocked,
- turning the option off turns `dns.dnssec` on and resets the upstream to `[ 8.8.8.8, 8.8.4.4 ]`,
- saving again with the option off keeps `dns.dnssec` and an upstream set by hand,
- the `unbound` volume is not in the backup.
