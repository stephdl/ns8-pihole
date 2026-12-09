# Architecture

How ns8-pihole works inside. For the daily use of the module, see the
[admin guide](admin-guide.md).

## Network

```mermaid
flowchart LR
    D["LAN devices"]
    B["Browser"]
    subgraph NS8["NS8 node"]
        FW["firewall rich rules<br/>53 from private networks"]
        T["Traefik :443<br/>route pihole1"]
        subgraph Pod["rootless pod pihole"]
            P["pihole-app<br/>DNS :53, web :80"]
        end
    end
    U["Upstream DNS"]
    D -- "DNS" --> FW -- "0.0.0.0:53" --> P
    B -- "https://host/admin" --> T -- "127.0.0.1:TCP_PORT" --> P
    P --> U
```

The pod publishes port 53, TCP and UDP, on every address of the node. `create-module` adds firewall
rich rules that accept them from the private networks only. The list is in
`imageroot/pypkg/pihole_firewall.py`. An update moves older instances from the public service to
these rules. Pi-hole runs with `FTLCONF_dns_listeningMode=all`: the firewall, not Pi-hole, keeps
the Internet out.

The core gives one TCP port. The pod publishes the Pi-hole web server on `127.0.0.1` with it,
behind Traefik. `configure-module` sets the Traefik route for `host`.

Port 53 is the reason of `org.nethserver.max-per-node=1`.

## Components

| Container | Image | Role |
| --- | --- | --- |
| `pihole-app` | `docker.io/pihole/pihole`, tag pinned in `build-images.sh` | DNS server, block lists, web admin |

### Systemd units

`pihole.service` creates the pod and starts `pihole-app.service`. The container gets:

| Setting | Value |
| --- | --- |
| `FTLCONF_webserver_api_password` | the web password, from `state/password.env` |
| `FTLCONF_dns_listeningMode` | `all` |
| `TZ` | `UTC` |
| `VIRTUAL_HOST` | the host name |
| `IPv6` | `true` |

The unit also sets `dns=1.1.1.1`. The Pi-hole image does not read this variable, so it has no
effect: the upstream servers come from the web admin, or the image default.

The web password goes through `state/password.env`, not through the module environment, so it
does not land in Redis. The tests check it.

## Files and volumes

| Path | Holds |
| --- | --- |
| volume `etc` | the whole `/etc` of the container: Pi-hole settings, lists, query database |
| `state/password.env` | the web password |
| `state/environment` | host, Let's Encrypt, redirection, ports |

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
    R --> C["06copyenv<br/>host, LE, redirection"]
    C --> CM["configure-module<br/>with the saved password"]
    CM --> S["route, pod, port 53"]
```

`etc/state-include.conf` lists the `etc` volume and `state/password.env`. `restore-module` copies
the host, Let's Encrypt and redirection settings back, then runs `configure-module` with the
restored password. `clone-module` does the same with the settings of the source.

## Update

`update-module.d/20restart` restarts the pod on the new image.

## Actions

| Action | Does |
| --- | --- |
| `create-module` | opens 53/tcp and 53/udp |
| `configure-module` | checks the host, writes the password, sets the route, restarts the pod |
| `get-configuration` | host, redirection, Let's Encrypt, web password, whether port 53 is taken |
| `clone-module`, `restore-module` | configure again with the saved settings |
| `destroy-module` | removes the route, removes the rich rules of port 53 |
