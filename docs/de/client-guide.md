# Client-Anleitung

[English](../client-guide.md) · [Français](../fr/client-guide.md) · [Español](../es/client-guide.md) · [Italiano](../it/client-guide.md) · **Deutsch**

Diese Anleitung ist für alle, die das Netzwerk und die Geräte einrichten: den Router, die
Computer und die Telefone. Der NS8-Administrator gibt Ihnen die Adresse des Knotens, auf dem
Pi-hole läuft. Die Beispiele verwenden `192.168.1.10`.

## Wie ein Gerät Pi-hole nutzt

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

Ein Gerät fragt seinen DNS-Server nach der Adresse jedes Namens. Ist dieser Server Pi-hole,
antwortet er für die Namen in seinen Blocklisten mit `0.0.0.0`. Die Werbung wird nie geladen.

## Der Router

Am besten tragen Sie Pi-hole einmal im Router ein. Jedes Gerät erhält es dann zusammen mit seiner
Adresse, ohne dass am Gerät etwas geändert werden muss.

1. Öffnen Sie die Verwaltungsseite Ihres Routers, oft unter `http://192.168.1.1`.
2. Suchen Sie die DHCP- oder LAN-Einstellungen.
3. Setzen Sie den ersten DNS-Server auf `192.168.1.10`. Lassen Sie den zweiten leer. Ein Gerät
   kann jeden der beiden verwenden, und ein zweiter, öffentlicher Server würde die Werbung wieder
   hereinlassen.
4. Speichern Sie. Die Geräte erhalten den neuen DNS-Server, wenn sie ihre Adresse erneuern.
   Trennen Sie sie und verbinden Sie sie neu, oder starten Sie sie neu, um ihn sofort anzuwenden.

Bei manchen Routern von Internetanbietern lässt sich der verteilte DNS-Server nicht ändern.
Tragen Sie ihn dann auf jedem Gerät ein, wie unten beschrieben, oder fragen Sie Ihren Anbieter.

## Ein einzelnes Gerät von Hand

Verwenden Sie diesen Weg für ein einzelnes Gerät oder wenn der Router nicht geändert werden
kann.

### Windows

1. Öffnen Sie **Settings > Network & Internet** (Einstellungen > Netzwerk und Internet) und dann
   Ihre WLAN- oder Ethernet-Verbindung.
2. Wählen Sie neben **DNS server assignment** (DNS-Serverzuweisung) die Schaltfläche **Edit**
   (Bearbeiten) und dann **Manual** (Manuell).
3. Schalten Sie **IPv4** ein, setzen Sie **Preferred DNS** (Bevorzugter DNS) auf `192.168.1.10`
   und speichern Sie.

In einer PowerShell mit Administratorrechten geht dasselbe für den Adapter `Ethernet` so:

```powershell
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses 192.168.1.10
```

### Linux mit NetworkManager

Ersetzen Sie `"Wired connection 1"` durch den Namen Ihrer Verbindung aus `nmcli connection show`:

```sh
nmcli connection modify "Wired connection 1" ipv4.dns 192.168.1.10 ipv4.ignore-auto-dns yes
nmcli connection up "Wired connection 1"
```

In den grafischen Einstellungen finden Sie dasselbe auf dem Reiter IPv4: schalten Sie
**Automatic** (Automatisch) neben DNS aus und geben Sie die Adresse ein.

### Linux mit systemd-resolved, ohne NetworkManager

Tragen Sie den Server in `/etc/systemd/resolved.conf` ein:

```ini
[Resolve]
DNS=192.168.1.10
```

Starten Sie dann den Resolver neu:

```sh
sudo systemctl restart systemd-resolved
```

### macOS

1. Öffnen Sie **System Settings > Network** (Systemeinstellungen > Netzwerk), dann Ihre
   Verbindung und dann **Details**.
2. Öffnen Sie **DNS**, entfernen Sie die aufgeführten Server, fügen Sie `192.168.1.10` hinzu und
   klicken Sie auf **OK**.

### IPv6

Wenn Ihr Netzwerk IPv6-Adressen vergibt, verteilt der Router möglicherweise auch einen
IPv6-DNS-Server. Die Geräte können dann diesen statt Pi-hole fragen. Schalten Sie den
IPv6-DNS-Server des Routers aus, oder setzen Sie ihn auf die IPv6-Adresse des Knotens.

## DNS über TLS

Verwenden Sie DNS über TLS (DoT) für Geräte, die das lokale Netzwerk verlassen, etwa Telefone im
Mobilfunknetz oder Laptops in anderen Netzwerken. Die Anfragen sind verschlüsselt und erreichen
Pi-hole auf Port 853. Der Administrator muss es zuerst einschalten. Siehe
[DNS über TLS](admin-guide.md#dns-über-tls) im Administratorhandbuch.

Der Client muss den Hostnamen des Moduls verwenden, zum Beispiel `pihole.example.org`. Das ist
der Name, den das Gerät gegen das Zertifikat prüft. Unter Linux benötigt `resolved.conf` die
IP-Adresse, gefolgt von `#` und dem Hostnamen, weil `DNS=` nur Adressen akzeptiert.

Port 853 ist für jede Quelle offen, und alle DoT-Geräte teilen sich ein Ratenlimit. Ein einziger
sehr aktiver oder feindlicher Client kann dafür sorgen, dass jedes DoT-Gerät abgewiesen wird.
Siehe [Wer Port 853 erreichen kann](admin-guide.md#wer-port-853-erreichen-kann).

### Android

Android 9 und neuer bietet Private DNS (Privates DNS). Öffnen Sie die Netzwerkeinstellungen,
suchen Sie **Private DNS** (Privates DNS), wählen Sie **Private DNS provider hostname** (Hostname
des Anbieters für privates DNS) und geben Sie den Hostnamen ein. Die Menünamen unterscheiden sich
von Hersteller zu Hersteller. Auf vielen Telefonen finden Sie es unter
**Settings > Network and internet** (Einstellungen > Netzwerk und Internet).

Der Modus mit Hostnamen ist strikt. Wenn der Server nicht erreichbar ist oder die
Zertifikatsprüfung fehlschlägt, hat das Telefon in keinem Netzwerk DNS. Der Hostname benötigt
einen öffentlichen DNS-Eintrag, damit er über mobile Daten aufgelöst wird. Wenn keine Namen mehr
aufgelöst werden, stellen Sie Private DNS wieder auf **Automatic** (Automatisch).

### iOS und macOS

Dafür ist iOS 14 oder macOS 11 oder neuer nötig. Es gibt keine einfache Einstellung für DoT.
Verwenden Sie ein Konfigurationsprofil mit einer Nutzlast für DNS-Einstellungen. Speichern Sie
Folgendes als `pihole.mobileconfig` und ersetzen Sie den Hostnamen und die UUIDs:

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

Senden Sie die Datei an das Gerät. Schließen Sie unter iOS nach dem Download die Installation in
**Settings > General > VPN & Device Management** (Einstellungen > Allgemein > VPN und
Geräteverwaltung) ab. Schalten Sie dann die DNS-Einstellung unter
**Settings > General > VPN & Device Management > DNS** ein. Öffnen Sie unter macOS die Datei und
installieren Sie sie dann in den Profileinstellungen der **System Settings**
(Systemeinstellungen).

### Linux mit systemd-resolved

Setzen Sie in `/etc/systemd/resolved.conf` oder in einer Drop-in-Datei die Adresse und nach dem
`#` den Hostnamen:

```ini
[Resolve]
DNS=203.0.113.10#pihole.example.org
DNSOverTLS=yes
```

Starten Sie dann den Resolver neu:

```sh
sudo systemctl restart systemd-resolved
```

Außerhalb des lokalen Netzwerks muss die Adresse die öffentliche Adresse des Knotens sein. Ein
Laptop, der mit eingetragener öffentlicher Adresse zwischen dem LAN und draußen wechselt,
benötigt im LAN einen Router mit NAT-Loopback (Hairpin-NAT), sonst schlägt DNS im Büro fehl. Eine
andere Möglichkeit ist, DoT pro Verbindung einzustellen, zum Beispiel in den
Verbindungseinstellungen von NetworkManager, statt in der globalen `resolved.conf`.

### Windows

Windows 11 unterstützt DoT nur in neueren Builds, und die Unterstützung ist nicht über alle
Versionen hinweg stabil. Verlassen Sie sich nicht darauf. Verwenden Sie für Windows-Computer ein
anderes Gerät oder den Router.

### DNS über TLS prüfen

Fragen Sie einen Namen mit einem Werkzeug ab, das DoT spricht. `kdig` ist im Paket
`knot-dnsutils` enthalten:

```sh
kdig +tls-ca +tls-hostname=pihole.example.org @pihole.example.org example.com
```

Sie erhalten eine Antwort. Der Befehl schlägt fehl, wenn das Zertifikat selbstsigniert ist oder
nicht zum Namen passt, und genau das prüfen auch die Telefone. Die Anfrage erscheint im
**Query Log** (Abfrageprotokoll) der Pi-hole-Weboberfläche, bei jedem DoT-Gerät mit dem Client
`127.0.0.1`, und alle teilen sich ein Ratenlimit. Siehe
[Wer Port 853 erreichen kann](admin-guide.md#wer-port-853-erreichen-kann) im Administratorhandbuch.

## Funktion prüfen

Fragen Sie vom Gerät aus einen Namen ab, den Pi-hole blockiert:

```sh
nslookup adservice.google.com
```

Die Antwort muss von `192.168.1.10` kommen, der Server-Zeile oben, und `0.0.0.0` liefern. Eine
echte Adresse bedeutet, dass das Gerät Pi-hole nicht verwendet oder dass der Name in keiner
Blockliste steht.

Die Anfrage erscheint auch im **Query Log** der Pi-hole-Weboberfläche, mit der Adresse des
Geräts.

Browser können Pi-hole mit ihrem eigenen sicheren DNS umgehen, oft DNS über HTTPS genannt.
Schalten Sie es in den Datenschutzeinstellungen des Browsers aus, sonst kommt die Werbung nur in
diesem Browser zurück.

## Eine Website wird fälschlich blockiert

Manchmal enthält eine Blockliste einen Namen, den eine Website braucht, und die Website
funktioniert nicht mehr.

1. Öffnen Sie in der Pi-hole-Weboberfläche das **Query Log**.
2. Suchen Sie die blockierten Namen Ihres Geräts zum Zeitpunkt des Problems.
3. Klicken Sie beim Namen auf **Allow** (Erlauben). Die Website funktioniert bei der nächsten
   Anfrage wieder.

Das kann nur ein Administrator von Pi-hole tun. Benutzer ohne das Passwort bitten ihn darum und
nennen den Namen der Website und die Uhrzeit.

Um zu prüfen, ob das Gerät noch die alte Antwort im Cache hat, leeren Sie ihn:

```sh
ipconfig /flushdns                  # Windows
resolvectl flush-caches             # Linux
sudo dscacheutil -flushcache        # macOS
```
