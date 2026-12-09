# Client guide

This guide is for whoever sets up the network and the devices: the router, the computers and
the phones. The administrator of NS8 gives you the address of the node that runs Pi-hole. The
examples use `192.168.1.10`.

## How a device uses Pi-hole

```mermaid
sequenceDiagram
    participant D as Device
    participant R as Router DHCP
    participant P as Pi-hole 192.168.1.10
    participant U as Upstream DNS
    D->>R: I need an address
    R-->>D: address + DNS server 192.168.1.10
    D->>P: what is example.org?
    P->>U: what is example.org?
    U-->>P: 93.184.215.14
    P-->>D: 93.184.215.14
    D->>P: what is ads.example.net?
    P-->>D: 0.0.0.0, blocked
```

A device asks its DNS server the address of each name. If that server is Pi-hole, it answers
`0.0.0.0` for the names in its block lists. The ad never loads.

## The router

The best way is to set Pi-hole once in the router. Every device then gets it with its address,
with nothing to change on the device.

1. Open the admin page of your router, often at `http://192.168.1.1`.
2. Find the DHCP or LAN settings.
3. Set the first DNS server to `192.168.1.10`. Leave the second one empty. A device may use any of
   both, and a second public server would let the ads back in.
4. Save. Devices get the new DNS server when they renew their address. Disconnect and reconnect
   them, or restart them, to apply it at once.

Some routers of Internet providers do not let you change the DNS server they hand out. Then set
it on each device, as below, or ask your provider.

## One device by hand

Use this for a single device, or when the router cannot be changed.

### Windows

1. Open **Settings > Network & Internet**, then your Wi-Fi or Ethernet connection.
2. Next to **DNS server assignment**, choose **Edit**, then **Manual**.
3. Turn on **IPv4**, set **Preferred DNS** to `192.168.1.10`, and save.

From an administrator PowerShell, the same for the adapter `Ethernet`:

```powershell
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses 192.168.1.10
```

### Linux with NetworkManager

Replace `"Wired connection 1"` with the name of your connection, from `nmcli connection show`:

```sh
nmcli connection modify "Wired connection 1" ipv4.dns 192.168.1.10 ipv4.ignore-auto-dns yes
nmcli connection up "Wired connection 1"
```

In the graphical settings, the same is in the IPv4 tab: turn off **Automatic** next to DNS, and
type the address.

### Linux with systemd-resolved, without NetworkManager

Set the server in `/etc/systemd/resolved.conf`:

```ini
[Resolve]
DNS=192.168.1.10
```

Then restart the resolver:

```sh
sudo systemctl restart systemd-resolved
```

### macOS

1. Open **System Settings > Network**, then your connection, then **Details**.
2. Open **DNS**, remove the servers listed, add `192.168.1.10`, and click **OK**.

### IPv6

If your network gives IPv6 addresses, the router may also hand out an IPv6 DNS server. Devices
can then ask it instead of Pi-hole. Turn off the IPv6 DNS server of the router, or set it to the
IPv6 address of the node.

## Check it works

From the device, ask a name that Pi-hole blocks:

```sh
nslookup adservice.google.com
```

The answer must come from `192.168.1.10`, the server line at the top, and give `0.0.0.0`. A real
address means the device does not use Pi-hole, or the name is not in a block list.

The query also shows in the **Query Log** of the Pi-hole web admin, with the address of the
device.

Browsers can bypass Pi-hole with their own secure DNS, often called DNS over HTTPS. Turn it off in
the privacy settings of the browser, or the ads come back in that browser only.

## A site is blocked by mistake

Sometimes a block list holds a name that a site needs, and the site breaks.

1. In the Pi-hole web admin, open the **Query Log**.
2. Find the blocked names of your device at the time of the problem.
3. Click **Allow** on the name. The site works again at the next query.

Only an administrator of Pi-hole can do this. Users without the password ask them, with the name
of the site and the time.

To check if the device still has the old answer in its cache, flush it:

```sh
ipconfig /flushdns                  # Windows
resolvectl flush-caches             # Linux
sudo dscacheutil -flushcache        # macOS
```
