# ns8-pihole

**English** · [Français](README.fr.md) · [Español](README.es.md) · [Italiano](README.it.md) · [Deutsch](README.de.md)

[Pi-hole](https://pi-hole.net) for [NethServer 8](https://github.com/NethServer/ns8-core).
Pi-hole answers the DNS queries of your network and blocks the names of known ad and tracking
servers. Every device that uses it as DNS server is protected, with nothing to install on it.

```mermaid
flowchart LR
    C["Devices of the LAN<br/>DNS server = node"] -- "DNS, port 53<br/>TCP and UDP" --> P
    A["Administrator<br/>browser"] -- "https://host/admin" --> T["Traefik :443"]
    subgraph NS8["NS8 node"]
        T --> P["Pi-hole<br/>DNS and web admin"]
    end
    P -- "allowed names" --> U["Upstream DNS servers"]
    P -. "blocked names<br/>answered 0.0.0.0" .-> C
```

The module does not hand out addresses. Your router, or the DHCP server of your network, must
give the address of the NS8 node as DNS server to the devices. Without this, nothing uses
Pi-hole.

## Documentation

- [Admin guide](docs/admin-guide.md): for the NS8 administrator. Install, settings, upstream DNS,
  DNS over TLS, security of port 53, backup, troubleshooting.
- [Client guide](docs/client-guide.md): for whoever sets up the devices. Point the router or a
  computer to Pi-hole, use DNS over TLS on phones and laptops, check it works, and what to do
  when a site is blocked.
- [Architecture](docs/architecture.md): containers, ports, files, backup and actions.
- [Recursive DNS](docs/recursive-dns.md): what Pi-hole does with Unbound, for the devices, the
  administrator and the code.

## Quick start

The module needs NethServer 8 core 3.20.1 or later.

```sh
add-module ghcr.io/stephdl/pihole:latest 1
```

The output of the command returns the instance name, for example `pihole1`. Then fill in the
Settings page, or:

```sh
api-cli run module/pihole1/configure-module --data '{"host": "pihole.example.org", "http2https": true, "lets_encrypt": false, "webpassword": "Choose,a-Pass1"}'
```

Open `https://pihole.example.org/admin` and log in with the password. Then set the address of
the node as DNS server in your router, see the [client guide](docs/client-guide.md).

## Known limits

- One instance per node: it takes port 53.
- It cannot start on a node where another DNS server already uses port 53, like Samba.
- The Pi-hole DHCP server cannot run. Another DHCP server must give Pi-hole as DNS server.
- Port 53 answers only private networks by default (10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16,
  100.64.0.0/10, fc00::/7, fe80::/10). The option **Answer DNS on port 53 from any network** makes
  Pi-hole a public resolver: then block port 53 on the router or the provider firewall.

## Testing

The Robot Framework tests in [tests/](tests/) install the module, configure it, check the login
page, the DNS answer on port 53, the services, that the password is never read back, and that a
configuration without password keeps it. The CI runs them in a QEMU virtual machine after each image build. The UI cases run on
demand, or when Renovate changes the UI.

The runner lives in `ns8-github-actions`. Install it once:

```sh
curl -o /tmp/run-ns8-tests https://raw.githubusercontent.com/NethServer/ns8-github-actions/v1/scripts/test-module.sh
install -m 0755 -Z /tmp/run-ns8-tests ~/.local/bin
```

Then, from this directory:

```sh
run-ns8-tests <leader address> ghcr.io/stephdl/pihole:latest
```

Add `RUN_UI_TESTS=true` to also run the cases tagged `ui`.

The unit tests of the module code live in [tests/unit/](tests/unit/). They need only podman and run
on Python 3.11 and 3.13, the versions of the NS8 core. The CI runs them before each image build.
`tests/unit/run.sh unbound` checks `unbound/unbound.conf` with the Unbound version of the image.

```sh
tests/unit/run.sh
```

## Translations

The UI is translated into English, French, Italian, German, Spanish, Portuguese, Brazilian
Portuguese, Basque and Arabic, in `ui/public/i18n/<lang>/translation.json`. This README and the
pages of `docs/` are translated into French, Spanish, Italian and German, in `README.<lang>.md`
and `docs/<lang>/`.
