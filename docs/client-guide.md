# Client guide

**English** · [Français](fr/client-guide.md) · [Español](es/client-guide.md) · [Italiano](it/client-guide.md) · [Deutsch](de/client-guide.md)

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
3. Set the first DNS server to `192.168.1.10`. Leave the second one empty. A device may use either
   of them, and a second public server would let the ads back in.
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

## DNS over TLS

Use DNS over TLS (DoT) for devices that leave the local network, such as phones on mobile data or
laptops on other networks. The queries are encrypted and reach Pi-hole on port 853. The
administrator must turn it on first. See
[DNS over TLS](admin-guide.md#dns-over-tls) in the admin guide.

The client must use the host name of the module, for example `pihole.example.org`. That is the
name the device checks against the certificate. On Linux, `resolved.conf` needs the IP address
followed by `#` and the host name, because `DNS=` accepts only addresses.

Port 853 is open to every source, and all DoT devices share one rate limit. One busy or hostile
client can get every DoT device refused. See
[Who can reach port 853](admin-guide.md#who-can-reach-port-853).

### Android

Android 9 and later has Private DNS. Open the network settings, find **Private DNS**, choose
**Private DNS provider hostname**, and type the host name. The menu names change from one vendor
to another. On many phones it is under **Settings > Network and internet**.

The hostname mode is strict. If the server cannot be reached or the certificate fails, the phone
has no DNS on any network. The host name needs a public DNS record, so that it resolves on mobile
data. If names stop resolving, switch Private DNS back to **Automatic**.

### iOS and macOS

This needs iOS 14 or macOS 11 or later. There is no plain setting for DoT. Use a configuration profile with a DNS settings payload. Save
this as `pihole.mobileconfig`, and replace the host name and the UUIDs:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadType</key><string>Configuration</string>
  <key>PayloadVersion</key><integer>1</integer>
  <key>PayloadIdentifier</key><string>org.example.pihole.dot</string>
  <key>PayloadUUID</key><string>11111111-1111-4111-8111-111111111111</string>
  <key>PayloadDisplayName</key><string>Pi-hole DNS over TLS</string>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>PayloadType</key><string>com.apple.dnsSettings.managed</string>
      <key>PayloadVersion</key><integer>1</integer>
      <key>PayloadIdentifier</key><string>org.example.pihole.dot.settings</string>
      <key>PayloadUUID</key><string>22222222-2222-4222-8222-222222222222</string>
      <key>PayloadDisplayName</key><string>Pi-hole</string>
      <key>DNSSettings</key>
      <dict>
        <key>DNSProtocol</key><string>TLS</string>
        <key>ServerName</key><string>pihole.example.org</string>
      </dict>
    </dict>
  </array>
</dict>
</plist>
```

Send the file to the device. On iOS, after the download, finish the install in
**Settings > General > VPN & Device Management**. Then turn on the DNS setting under
**Settings > General > VPN & Device Management > DNS**. On macOS, open the file, then install it
from the profile settings of **System Settings**.

### Linux with systemd-resolved

In `/etc/systemd/resolved.conf`, or in a drop-in file, set the address and the host name
after the `#`:

```ini
[Resolve]
DNS=203.0.113.10#pihole.example.org
DNSOverTLS=yes
```

Then restart the resolver:

```sh
sudo systemctl restart systemd-resolved
```

Outside the local network, the address must be the public address of the node. A laptop that
moves between the LAN and outside with the public address set needs a router with NAT loopback
(hairpin NAT) on the LAN, or DNS fails at the office. Another way is to set DoT per link, for
example in the NetworkManager connection settings, instead of the global `resolved.conf`.

### Windows

Windows 11 has DoT support only in recent builds, and it is not stable across versions. Do not
rely on it. Use another device or the router for Windows computers.

### Check DNS over TLS

Ask a name with a tool that speaks DoT. `kdig` comes with the `knot-dnsutils` package:

```sh
kdig +tls-ca +tls-hostname=pihole.example.org @pihole.example.org example.com
```

You get an answer. The command fails if the certificate is self-signed or does not match the
name, which is what phones check too. The query shows in the **Query Log** of the Pi-hole web admin, with the client
`127.0.0.1` for every DoT device, and all of them share one rate limit. See
[Who can reach port 853](admin-guide.md#who-can-reach-port-853) in the admin guide.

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
