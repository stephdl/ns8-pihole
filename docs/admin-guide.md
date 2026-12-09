# Admin guide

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
  "webpassword": "Choose-a-password"
}
EOF
```

All four fields are required.

- `host`: host name of the web admin, with at least one dot. It must not be used by another route
  of Traefik.
- `http2https`: redirect HTTP to HTTPS (true/false).
- `lets_encrypt`: request a Let's Encrypt certificate (true/false). Needs a public name pointing
  to the node.
- `webpassword`: password of the Pi-hole web admin. It is required at each configuration: send
  the current one to keep it. The Settings page fills it in for you.

Saving restarts Pi-hole. DNS answers stop for a few seconds.

Read the settings with:

```sh
api-cli run module/pihole1/get-configuration
```

It returns the web password in plain text. Anyone with the reader role on the module can read it.

## The web admin

Open `https://pihole.example.org/admin`, or the **Open pihole** button of the Status page, and log
in with the password. Everything about filtering is set there: the block lists, the allowed and
denied domains, the upstream DNS servers, the local DNS records and the query log.

## Upstream DNS servers

Pi-hole sends the allowed names to upstream DNS servers. The module sets none. When no upstream
server is set, the Pi-hole image falls back to the Google servers, `8.8.8.8` and `8.8.4.4`.
Choose your own in the web admin, **Settings > DNS**. The choice is kept across restarts and
updates.

This fallback comes from the upstream image, `docker-pi-hole`, not from the module.

## No DHCP from Pi-hole

The module does not let Pi-hole hand out addresses. Its DHCP server needs rights a rootless
container does not have, and the module publishes no DHCP port. Keep the DHCP server of your
router, and make it give the node address as DNS server. The steps are in the
[client guide](client-guide.md#the-router).

## Security of port 53

```mermaid
flowchart LR
    L["Private networks<br/>LAN, VPN"] -- "53" --> F{"node firewall"}
    I["Internet"] -- "53" --> F
    F -- "accepted" --> N["Pi-hole"]
    F -- "dropped" --> X["no answer"]
```

The module opens port 53, TCP and UDP, only to the private networks: `10.0.0.0/8`,
`172.16.0.0/12`, `192.168.0.0/16`, the carrier-grade NAT range `100.64.0.0/10`, and in IPv6
`fc00::/7` and `fe80::/10`. Queries from any other address are dropped. A resolver open to the
Internet gets abused for attacks on other people.

Devices that reach the node from a public address, like a phone on a mobile network, cannot use
Pi-hole. Give them access through a VPN, for example with ns8-roadwarrior.

## Backup, restore and clone

The backup holds the `etc` volume, with the whole Pi-hole configuration and its database, and
the web password. The settings of the module come with it.

A restore runs `configure-module` again with the saved host, Let's Encrypt and redirection, and
the saved password. A clone does the same on the target node, which must have port 53 free.

## Update

An update restarts Pi-hole on the new image. The image tag is pinned in `build-images.sh` and
Renovate follows it.

## Uninstall

```sh
remove-module --no-preserve pihole1
```

The module closes port 53 and removes its route. Point your devices to another DNS server first,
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

Follow the logs as root. The tag is the instance name:

```sh
journalctl -t pihole1 -f
```

The Settings page shows **A DNS server is running**: another service holds port 53 on the node.
Remove it, or install Pi-hole on another node.

Devices still see the ads: they do not use Pi-hole. Check their DNS server with the
[client guide](client-guide.md#check-it-works).
