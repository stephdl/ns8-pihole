# Architecture

How ns8-pihole works inside. For the daily use of the module, see the
[admin guide](admin-guide.md).

## Network

```mermaid
flowchart LR
    D["LAN devices"]
    B["Browser"]
    subgraph NS8["NS8 node"]
        FW["firewall, public zone<br/>53/tcp, 53/udp"]
        T["Traefik :443<br/>route pihole1"]
        subgraph Pod["rootless pod pihole"]
            P["pihole-app<br/>DNS :53, web :80"]
            UB["pihole-unbound<br/>127.0.0.1:5335"]
        end
    end
    R["Root and authoritative<br/>DNS servers"]
    U["Upstream DNS<br/>set in the web admin"]
    D -- "DNS" --> FW -- "0.0.0.0:53" --> P
    B -- "https://host/admin" --> T -- "127.0.0.1:TCP_PORT" --> P
    P -- "recursive resolution on" --> UB --> R
    P -- "recursive resolution off" --> U
```

The pod publishes port 53, TCP and UDP, on every address of the node. `create-module` opens both
in the public zone of the firewall, as the service named after the instance. Pi-hole runs with
`FTLCONF_dns_listeningMode=all`, so it answers queries from any network.

The core gives one TCP port. The pod publishes the Pi-hole web server on `127.0.0.1` with it,
behind Traefik. `configure-module` sets the Traefik route for `host`.

Unbound listens on `127.0.0.1:5335`. The containers of the pod share one network namespace, so
Pi-hole reaches it there, and the pod publishes no port for it.

Port 53 is the reason of `org.nethserver.max-per-node=1`.

## Components

| Container | Image | Role |
| --- | --- | --- |
| `pihole-app` | `docker.io/pihole/pihole`, tag pinned in `build-images.sh` | DNS server, block lists, web admin |
| `pihole-unbound` | `ghcr.io/stephdl/pihole-unbound`, built from Alpine in `build-images.sh` | recursive resolver for Pi-hole |

### Systemd units

`pihole.service` creates the pod and starts `pihole-unbound.service`, then `pihole-app.service`.
The `pihole-app` container gets:

| Setting | Value |
| --- | --- |
| `FTLCONF_webserver_api_password` | the web password, from `state/password.env` |
| `FTLCONF_dns_listeningMode` | `all` |
| `TZ` | `UTC` |
| `VIRTUAL_HOST` | the host name |
| `IPv6` | `true` |

The upstream servers are not set by a variable. A `FTLCONF_dns_upstreams` variable would make the
field read-only in the web admin.

### Unbound

The `pihole-unbound` image is Alpine with the `unbound` and `drill` packages. `unbound/unbound.conf`
and `unbound/entrypoint.sh` come from the repository. Before Unbound starts, the entrypoint:

1. copies the DNSSEC root trust anchor of the image to the `unbound` volume, only when the volume
   has none,
2. refreshes it with `unbound-anchor`, with a 20 seconds limit. A failure prints
   `WARNING: trust anchor refresh failed, Unbound keeps the stored anchor` and the start goes on.

Unbound keeps the anchor up to date in the volume with `auto-trust-anchor-file`. Short retry
timers (`infra-host-ttl: 60`, `infra-keep-probing: yes`, `val-bogus-ttl: 30`) let it recover after
a start without Internet. A podman health check queries the root zone with DNSSEC every 30
seconds. After 3 failures podman restarts the container (`--health-on-failure restart`).

### Recursive resolution

The `recursive_resolution` field is stored as `RECURSIVE_RESOLUTION` (`True` or `False`) in the
module environment. `create-module` sets it to `True`. `update-module.d/10recursive_resolution`
sets it to `False` when it is missing, so an updated install keeps its upstream servers.

When it is `True`, `configure-module/85recursive_resolution` waits for `pihole-FTL`, then runs:

```sh
pihole-FTL --config dns.upstreams '["127.0.0.1#5335"]'
pihole-FTL --config dns.dnssec false
```

It reads both values back and fails if they differ. When it is `False` and the last applied value
was `False` too, the step changes nothing. When it switches from `True` to `False`, it runs:

```sh
pihole-FTL --config dns.upstreams '["8.8.8.8", "8.8.4.4"]'
pihole-FTL --config dns.dnssec true
```

These are the Pi-hole defaults. The step reads both values back and fails if they differ.

`RECURSIVE_RESOLUTION_PREVIOUS` holds the last value the step applied with success. The step writes
it at its end, on every branch. `configure-module/10configure_environment_vars` creates it from
`RECURSIVE_RESOLUTION` when it is missing, so a restore, a clone and an old install see no switch.
A failed switch is retried at the next save.
The diagrams of a resolution, of the start and of this step are in [recursive DNS](recursive-dns.md).

The web password goes through `state/password.env`, not through the module environment, so it
does not land in Redis. The tests check it.

## Files and volumes

| Path | Holds |
| --- | --- |
| volume `etc` | the whole `/etc` of the container: Pi-hole settings, lists, query database |
| volume `unbound` | the DNSSEC root trust anchor of Unbound, not in the backup |
| `state/password.env` | the web password |
| `state/environment` | host, Let's Encrypt, redirection, recursive resolution, ports |

## Smarthost

Before each start, `discover-smarthost` writes the cluster smarthost settings to
`state/smarthost.env`, and the `smarthost-changed` event reloads the service. No container reads
this file: Pi-hole sends no mail. This part comes from the module template.

## Backup and restore

```mermaid
flowchart LR
    subgraph B["Backup"]
        V[("volume etc")]
        PW["state/password.env"]
        E["module environment"]
    end
    B --> R["restore-module"]
    R --> C["06copyenv<br/>host, LE, redirection,<br/>recursive resolution"]
    C --> CM["configure-module<br/>with the saved password"]
    CM --> S["route, pod, port 53"]
```

`etc/state-include.conf` lists the `etc` volume and `state/password.env`. The `unbound` volume is
left out. `restore-module` copies the host, Let's Encrypt, redirection and recursive resolution
settings back, then runs `configure-module` with the
restored password. `clone-module` does the same with the settings of the source.

## Update

`update-module.d/10recursive_resolution` sets `RECURSIVE_RESOLUTION` to `False` when it is missing.
Then `update-module.d/20restart` restarts the pod on the new images. The pod now requires
`pihole-unbound.service`, so the restart starts it too.

## Actions

| Action | Does |
| --- | --- |
| `create-module` | turns recursive resolution on, opens 53/tcp and 53/udp |
| `configure-module` | checks the host, writes the password and the recursive resolution choice, sets the route, restarts the pod, sets the Pi-hole upstream when recursive resolution is on, resets the upstream and turns the DNSSEC check on when it switches from on to off |
| `get-configuration` | host, redirection, Let's Encrypt, recursive resolution, whether port 53 is taken, never the password |
| `clone-module`, `restore-module` | configure again with the saved settings |
| `destroy-module` | removes the route, closes port 53 |
