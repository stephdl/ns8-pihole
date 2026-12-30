# Architecture

**English** · [Français](fr/architecture.md) · [Español](es/architecture.md) · [Italiano](it/architecture.md) · [Deutsch](de/architecture.md)

How ns8-pihole works inside. For the daily use of the module, see the
[admin guide](admin-guide.md).

## Network

```mermaid
flowchart LR
    D["LAN devices"]
    B["Browser"]
    subgraph NS8["NS8 node"]
        FW["firewall, default zone<br/>53 from private networks"]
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

The pod publishes port 53, TCP and UDP, on every address of the node. The firewall limits who
reaches it. `bin/apply-dns-firewall` owns the whole firewall state of the module, and
`create-module`, `configure-module` and the update hook `18dns_any_network` run it:

- `DNS_ANY_NETWORK=False`, the default: 12 rich rules in the default zone accept 53/tcp and
  53/udp from `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `100.64.0.0/10`, `fc00::/7` and
  `fe80::/10`. The public service named after the instance holds only `853/tcp` when DNS over TLS
  is on. It is deleted otherwise.
- `DNS_ANY_NETWORK=True`: the public service holds 53/tcp and 53/udp, plus `853/tcp` with DNS over
  TLS, and the rich rules are removed.

The script adds the new rules before it removes the old ones, so the LAN keeps port 53 during a
switch. It stores the applied service ports in `DNS_FW_PORTS`: `remove-public-service` fails on a
service already gone, so it runs only when the service still exists. Pi-hole runs with
`FTLCONF_dns_listeningMode=all`. Rootless port forwarding hides the client address from the
container, so the filter must live in the node firewall.

The core gives one TCP port. The pod publishes the Pi-hole web server on `127.0.0.1` with it,
behind Traefik. `configure-module` sets the Traefik route for `host`.

Unbound listens on `127.0.0.1:5335`. The containers of the pod share one network namespace, so
Pi-hole reaches it there, and the pod publishes no port for it.

Port 53 is the reason for `org.nethserver.max-per-node=1`.

## Components

| Container | Image | Role |
| --- | --- | --- |
| `pihole-app` | `docker.io/pihole/pihole`, tag pinned in `build-images.sh` | DNS server, block lists, web admin |
| `pihole-unbound` | `ghcr.io/stephdl/pihole-unbound`, built from Alpine in `build-images.sh` | recursive resolver for Pi-hole |

### Systemd units

`pihole.service` creates the pod and starts `pihole-unbound.service`, then `pihole-app.service`.
`pihole-unbound.service` starts only while recursive resolution is on: `configure-module` enables
it, or disables and stops it.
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
a start without Internet.

`serve-expired: yes` keeps an answer usable for 86400 seconds after its TTL. Unbound first tries
for a fresh one for 1800 ms, then sends the old one with a TTL of 30 at most. These three values
are Unbound defaults, and a unit test checks them. Pi-hole has its own cache in front: for one hour
after the TTL (`dns.cache.optimizer`), it gives its old copy at once and asks Unbound behind.

A podman health check asks Unbound for its version, `version.bind`, every 30 seconds. Unbound
answers with a refusal, without Internet, and any answer passes. After 3 failures podman restarts
the container (`--health-on-failure restart`). This is for a frozen Unbound, an outage does not
restart it. `unbound-anchor` runs only at start, so an old trust anchor may need a restart by hand.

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

`pihole-app` mounts the `etc` volume with `:z`. On an SELinux node, a list file downloaded by
Pi-hole can keep the private label of its container. The next container cannot read it, and
`pihole -g` then leaves an empty database. With `:z`, podman gives the shared label back to every
file at each start.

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
restored password. `clone-module` does the same with the settings of the source. It reads
`DOT_ENABLED` and `DNS_ANY_NETWORK` from `environment.clone-module`, because core copies only the
variables that `create-module` did not already set on the target.

## Update

`update-module.d/10recursive_resolution` sets `RECURSIVE_RESOLUTION` to `False` when it is missing.
It then enables `pihole-unbound.service` when the option is on, and disables it when it is off.
`update-module.d/18dns_any_network` sets `DNS_ANY_NETWORK` to `False` when it is missing, then runs
`bin/apply-dns-firewall`, so port 53 is limited to private networks without a configure. Core only logs a
failed hook and the update goes on. Then the firewall stays as the script left it, until the next
save of the Settings page applies it again.
Then `update-module.d/20restart` restarts the pod on the new images. The restart starts Unbound
only when it is enabled.

`update-module.d/30refill_gravity` runs after the restart. It runs `pihole -g` when the gravity
database has no domain and at least one block list is enabled. It leaves a stopped instance alone.
It waits 120 seconds at most for the container and for DNS, and `pihole -g` gets 300 seconds at
most. `pihole -g` exits 0 even when every download fails, so the hook reads the database again to
know the result. A failure is only a warning in the journal, and the update goes on.

## Actions

| Action | Does |
| --- | --- |
| `create-module` | turns recursive resolution on, opens 53/tcp and 53/udp to private networks |
| `configure-module` | checks the host, writes the password and the recursive resolution choice, sets the route, restarts the pod, sets the Pi-hole upstream when recursive resolution is on, resets the upstream and turns the DNSSEC check on when it switches from on to off |
| `get-configuration` | host, redirection, Let's Encrypt, recursive resolution, whether port 53 is taken, never the password |
| `clone-module`, `restore-module` | configure again with the saved settings |
| `destroy-module` | removes the route, the 53 rich rules and the public service |
