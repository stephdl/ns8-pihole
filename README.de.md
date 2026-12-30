# ns8-pihole

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md) · [Italiano](README.it.md) · **Deutsch**

[Pi-hole](https://pi-hole.net) für [NethServer 8](https://github.com/NethServer/ns8-core).
Pi-hole beantwortet die DNS-Anfragen Ihres Netzwerks und blockiert die Namen bekannter Werbe-
und Tracking-Server. Jedes Gerät, das Pi-hole als DNS-Server verwendet, ist geschützt, ohne dass
darauf etwas installiert werden muss.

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

Das Modul verteilt keine Adressen. Ihr Router oder der DHCP-Server Ihres Netzwerks muss den
Geräten die Adresse des NS8-Knotens als DNS-Server mitgeben. Ohne das verwendet niemand Pi-hole.

## Dokumentation

- [Administratorhandbuch](docs/de/admin-guide.md): für den NS8-Administrator. Installation,
  Einstellungen, Upstream-DNS, DNS über TLS, Sicherheit von Port 53, Backup, Fehlerbehebung.
- [Client-Anleitung](docs/de/client-guide.md): für alle, die die Geräte einrichten. Den Router oder
  einen Computer auf Pi-hole zeigen lassen, DNS über TLS auf Telefonen und Laptops nutzen, die
  Funktion prüfen, und was zu tun ist, wenn eine Website blockiert wird.
- [Architektur](docs/de/architecture.md): Container, Ports, Dateien, Backup und Aktionen.
- [Rekursives DNS](docs/de/recursive-dns.md): was Pi-hole mit Unbound macht, für die Geräte, den
  Administrator und den Code.

## Schnellstart

Das Modul benötigt NethServer 8 Core 3.20.1 oder neuer.

```sh
add-module ghcr.io/stephdl/pihole:latest 1
```

Die Ausgabe des Befehls liefert den Namen der Instanz, zum Beispiel `pihole1`. Füllen Sie dann
die Seite Einstellungen aus, oder:

```sh
api-cli run module/pihole1/configure-module --data '{"host": "pihole.example.org", "http2https": true, "lets_encrypt": false, "webpassword": "Choose,a-Pass1"}'
```

Öffnen Sie `https://pihole.example.org/admin` und melden Sie sich mit dem Passwort an. Tragen Sie
dann die Adresse des Knotens in Ihrem Router als DNS-Server ein, siehe die
[Client-Anleitung](docs/de/client-guide.md).

## Bekannte Einschränkungen

- Eine Instanz pro Knoten: sie belegt Port 53.
- Pi-hole kann auf einem Knoten nicht starten, auf dem bereits ein anderer DNS-Server Port 53
  verwendet, wie Samba.
- Der DHCP-Server von Pi-hole kann nicht laufen. Ein anderer DHCP-Server muss Pi-hole als
  DNS-Server mitgeben.
- Port 53 antwortet standardmäßig nur privaten Netzwerken (10.0.0.0/8, 172.16.0.0/12,
  192.168.0.0/16, 100.64.0.0/10, fc00::/7, fe80::/10). Die Option **DNS auf Port 53 aus jedem
  Netzwerk beantworten** macht Pi-hole zu einem öffentlichen Resolver: blockieren Sie dann Port 53
  auf dem Router oder in der Firewall des Providers.

## Tests

Die Robot-Framework-Tests in [tests/](tests/) installieren das Modul, konfigurieren es und prüfen
die Anmeldeseite, die DNS-Antwort auf Port 53, die Dienste, dass das Passwort nie zurückgelesen
wird, und dass eine Konfiguration ohne Passwort es beibehält. Die CI führt sie nach jedem
Image-Build in einer virtuellen QEMU-Maschine aus. Die UI-Testfälle laufen auf Anforderung oder
wenn Renovate die UI ändert.

Der Runner liegt in `ns8-github-actions`. Installieren Sie ihn einmal:

```sh
curl -o /tmp/run-ns8-tests https://raw.githubusercontent.com/NethServer/ns8-github-actions/v1/scripts/test-module.sh
install -m 0755 -Z /tmp/run-ns8-tests ~/.local/bin
```

Führen Sie dann aus diesem Verzeichnis aus:

```sh
run-ns8-tests <leader address> ghcr.io/stephdl/pihole:latest
```

Fügen Sie `RUN_UI_TESTS=true` hinzu, um auch die mit `ui` markierten Testfälle auszuführen.

Die Unit-Tests des Modulcodes liegen in [tests/unit/](tests/unit/). Sie benötigen nur podman und
laufen mit Python 3.11 und 3.13, den Versionen des NS8 Core. Die CI führt sie vor jedem
Image-Build aus. `tests/unit/run.sh unbound` prüft `unbound/unbound.conf` mit der
Unbound-Version des Images.

```sh
tests/unit/run.sh
```

## Übersetzungen

Die UI ist in `ui/public/i18n/<lang>/translation.json` auf Englisch, Französisch, Italienisch,
Deutsch, Spanisch, Portugiesisch, brasilianisches Portugiesisch, Baskisch und Arabisch übersetzt.
Dieses README und die Seiten in `docs/` sind auf Französisch, Spanisch, Italienisch und Deutsch
übersetzt, in `README.<lang>.md` und `docs/<lang>/`.
