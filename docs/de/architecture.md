# Architektur

[English](../architecture.md) · [Français](../fr/architecture.md) · [Español](../es/architecture.md) · [Italiano](../it/architecture.md) · **Deutsch**

Wie ns8-pihole intern funktioniert. Zur täglichen Nutzung des Moduls siehe das
[Administratorhandbuch](admin-guide.md).

## Netzwerk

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

Der Pod veröffentlicht Port 53, TCP und UDP, auf jeder Adresse des Knotens. Die Firewall begrenzt,
wer ihn erreicht. `bin/apply-dns-firewall` verwaltet den gesamten Firewall-Zustand des Moduls,
und `create-module`, `configure-module` und der Update-Hook `18dns_any_network` führen es aus:

- `DNS_ANY_NETWORK=False`, der Standard: 12 Rich Rules in der Standardzone akzeptieren 53/tcp und
  53/udp aus `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `100.64.0.0/10`, `fc00::/7` und
  `fe80::/10`. Der nach der Instanz benannte öffentliche Dienst enthält nur `853/tcp`, wenn DNS
  über TLS eingeschaltet ist. Andernfalls wird er gelöscht.
- `DNS_ANY_NETWORK=True`: der öffentliche Dienst enthält 53/tcp und 53/udp, bei DNS über TLS
  zusätzlich `853/tcp`, und die Rich Rules werden entfernt.

Das Skript fügt die neuen Regeln hinzu, bevor es die alten entfernt, sodass das LAN Port 53 beim
Umschalten behält. Es speichert die angewendeten Dienstports in `DNS_FW_PORTS`:
`remove-public-service` schlägt bei einem bereits entfernten Dienst fehl, daher läuft es nur, wenn
der Dienst noch existiert. Pi-hole läuft mit `FTLCONF_dns_listeningMode=all`. Die
Rootless-Portweiterleitung verbirgt die Client-Adresse vor dem Container, daher muss der Filter
in der Firewall des Knotens liegen.

Der Core vergibt einen TCP-Port. Der Pod veröffentlicht damit den Pi-hole-Webserver auf
`127.0.0.1`, hinter Traefik. `configure-module` setzt die Traefik-Route für `host`.

Unbound lauscht auf `127.0.0.1:5335`. Die Container des Pods teilen sich einen Netzwerk-Namespace,
daher erreicht Pi-hole es dort, und der Pod veröffentlicht keinen Port dafür.

Port 53 ist der Grund für `org.nethserver.max-per-node=1`.

## Komponenten

| Container | Image | Aufgabe |
| --- | --- | --- |
| `pihole-app` | `docker.io/pihole/pihole`, Tag in `build-images.sh` festgelegt | DNS-Server, Blocklisten, Weboberfläche |
| `pihole-unbound` | `ghcr.io/stephdl/pihole-unbound`, in `build-images.sh` aus Alpine gebaut | rekursiver Resolver für Pi-hole |

### Systemd-Units

`pihole.service` erstellt den Pod und startet `pihole-unbound.service`, dann `pihole-app.service`.
`pihole-unbound.service` startet nur, solange die rekursive Auflösung eingeschaltet ist:
`configure-module` aktiviert die Unit oder deaktiviert und stoppt sie.
Der Container `pihole-app` erhält:

| Einstellung | Wert |
| --- | --- |
| `FTLCONF_webserver_api_password` | das Web-Passwort, aus `state/password.env` |
| `FTLCONF_dns_listeningMode` | `all` |
| `TZ` | `UTC` |
| `VIRTUAL_HOST` | der Hostname |
| `IPv6` | `true` |

Die Upstream-Server werden nicht über eine Variable gesetzt. Eine Variable
`FTLCONF_dns_upstreams` würde das Feld in der Weboberfläche schreibgeschützt machen.

### Unbound

Das Image `pihole-unbound` ist Alpine mit den Paketen `unbound` und `drill`.
`unbound/unbound.conf` und `unbound/entrypoint.sh` stammen aus dem Repository. Bevor Unbound
startet, führt der Entrypoint folgende Schritte aus:

1. Er kopiert den DNSSEC-Root-Vertrauensanker des Images in das Volume `unbound`, nur wenn das
   Volume keinen hat.
2. Er aktualisiert ihn mit `unbound-anchor`, mit einem Zeitlimit von 20 Sekunden. Ein Fehlschlag
   gibt `WARNING: trust anchor refresh failed, Unbound keeps the stored anchor` aus, und der
   Start geht weiter.

Unbound hält den Anker im Volume mit `auto-trust-anchor-file` aktuell. Kurze Wiederholungs-Timer
(`infra-host-ttl: 60`, `infra-keep-probing: yes`, `val-bogus-ttl: 30`) lassen es sich nach einem
Start ohne Internet erholen.

`serve-expired: yes` hält eine Antwort noch 86400 Sekunden nach Ablauf ihrer TTL nutzbar. Unbound
versucht zuerst 1800 ms lang, eine frische zu bekommen, und sendet dann die alte mit einer TTL von
höchstens 30. Diese drei Werte sind Unbound-Standardwerte, und ein Unit-Test prüft sie. Pi-hole
hat davor seinen eigenen Cache: eine Stunde lang nach Ablauf der TTL (`dns.cache.optimizer`)
liefert es sofort seine alte Kopie und fragt im Hintergrund bei Unbound nach.

Eine Zustandsprüfung von podman fragt Unbound alle 30 Sekunden nach seiner Version,
`version.bind`. Unbound antwortet mit einer Ablehnung, auch ohne Internet, und jede Antwort gilt
als bestanden. Nach 3 Fehlschlägen startet podman den Container neu (`--health-on-failure
restart`). Das ist für ein eingefrorenes Unbound gedacht, ein Ausfall startet es nicht neu.
`unbound-anchor` läuft nur beim Start, daher kann bei einem alten Vertrauensanker ein Neustart
von Hand nötig sein.

### Rekursive Auflösung

Das Feld `recursive_resolution` wird als `RECURSIVE_RESOLUTION` (`True` oder `False`) in der
Umgebung des Moduls gespeichert. `create-module` setzt es auf `True`.
`update-module.d/10recursive_resolution` setzt es auf `False`, wenn es fehlt, sodass eine
aktualisierte Installation ihre Upstream-Server behält.

Wenn es `True` ist, wartet `configure-module/85recursive_resolution` auf `pihole-FTL` und führt
dann aus:

```sh
pihole-FTL --config dns.upstreams '["127.0.0.1#5335"]'
pihole-FTL --config dns.dnssec false
```

Es liest beide Werte zurück und schlägt fehl, wenn sie abweichen. Wenn es `False` ist und der
zuletzt angewendete Wert ebenfalls `False` war, ändert der Schritt nichts. Beim Umschalten von
`True` auf `False` führt er aus:

```sh
pihole-FTL --config dns.upstreams '["8.8.8.8", "8.8.4.4"]'
pihole-FTL --config dns.dnssec true
```

Das sind die Standardwerte von Pi-hole. Der Schritt liest beide Werte zurück und schlägt fehl,
wenn sie abweichen.

`RECURSIVE_RESOLUTION_PREVIOUS` enthält den letzten Wert, den der Schritt erfolgreich angewendet
hat. Der Schritt schreibt ihn an seinem Ende, in jedem Zweig.
`configure-module/10configure_environment_vars` legt ihn aus `RECURSIVE_RESOLUTION` an, wenn er
fehlt, sodass eine Wiederherstellung, ein Klon und eine alte Installation kein Umschalten sehen.
Ein fehlgeschlagenes Umschalten wird beim nächsten Speichern erneut versucht.
Die Diagramme zu einer Auflösung, zum Start und zu diesem Schritt stehen in
[Rekursives DNS](recursive-dns.md).

Das Web-Passwort läuft über `state/password.env`, nicht über die Umgebung des Moduls, damit es
nicht in Redis landet. Die Tests prüfen das.

## Dateien und Volumes

| Pfad | Enthält |
| --- | --- |
| Volume `etc` | das gesamte `/etc` des Containers: Pi-hole-Einstellungen, Listen, Abfragedatenbank |
| Volume `unbound` | den DNSSEC-Root-Vertrauensanker von Unbound, nicht im Backup |
| `state/password.env` | das Web-Passwort |
| `state/environment` | Host, Let's Encrypt, Umleitung, rekursive Auflösung, Ports |

`pihole-app` bindet das Volume `etc` mit `:z` ein. Auf einem SELinux-Knoten kann eine von Pi-hole
heruntergeladene Listendatei das private Label seines Containers behalten. Der nächste Container
kann sie nicht lesen, und `pihole -g` hinterlässt dann eine leere Datenbank. Mit `:z` gibt podman
jeder Datei bei jedem Start wieder das gemeinsame Label.

## Smarthost

Vor jedem Start schreibt `discover-smarthost` die Smarthost-Einstellungen des Clusters nach
`state/smarthost.env`, und das Ereignis `smarthost-changed` lädt den Dienst neu. Kein Container
liest diese Datei: Pi-hole versendet keine E-Mails. Dieser Teil stammt aus der Modulvorlage.

## Backup und Wiederherstellung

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

`etc/state-include.conf` listet das Volume `etc` und `state/password.env` auf. Das Volume
`unbound` wird ausgelassen. `restore-module` kopiert die Einstellungen für Host, Let's Encrypt,
Umleitung und rekursive Auflösung zurück und führt dann `configure-module` mit dem
wiederhergestellten Passwort aus. `clone-module` macht dasselbe mit den Einstellungen der Quelle.
Es liest `DOT_ENABLED` und `DNS_ANY_NETWORK` aus `environment.clone-module`, weil der Core nur
die Variablen kopiert, die `create-module` auf dem Ziel nicht bereits gesetzt hat.

## Update

`update-module.d/10recursive_resolution` setzt `RECURSIVE_RESOLUTION` auf `False`, wenn es fehlt.
Danach aktiviert es `pihole-unbound.service`, wenn die Option eingeschaltet ist, und deaktiviert
die Unit, wenn sie ausgeschaltet ist. `update-module.d/18dns_any_network` setzt `DNS_ANY_NETWORK`
auf `False`, wenn es fehlt, und führt dann `bin/apply-dns-firewall` aus, sodass Port 53 ohne
Konfiguration auf private Netzwerke beschränkt wird. Der Core protokolliert einen
fehlgeschlagenen Hook nur, und das Update läuft weiter. Dann bleibt die Firewall so, wie das
Skript sie hinterlassen hat, bis das nächste Speichern der Seite Einstellungen sie erneut
anwendet.
Anschließend startet `update-module.d/20restart` den Pod mit den neuen Images neu. Der Neustart
startet Unbound nur, wenn es aktiviert ist.

`update-module.d/30refill_gravity` läuft nach dem Neustart. Es führt `pihole -g` aus, wenn die
Gravity-Datenbank keine Domäne enthält und mindestens eine Blockliste aktiviert ist. Eine
gestoppte Instanz lässt es unberührt. Es wartet höchstens 120 Sekunden auf den Container und auf
DNS, und `pihole -g` erhält höchstens 300 Sekunden. `pihole -g` endet auch dann mit 0, wenn jeder
Download fehlschlägt, daher liest der Hook die Datenbank erneut, um das Ergebnis zu kennen. Ein
Fehlschlag ist nur eine Warnung im Journal, und das Update läuft weiter.

## Aktionen

| Aktion | Wirkung |
| --- | --- |
| `create-module` | schaltet die rekursive Auflösung ein, öffnet 53/tcp und 53/udp für private Netzwerke |
| `configure-module` | prüft den Host, schreibt das Passwort und die Wahl zur rekursiven Auflösung, setzt die Route, startet den Pod neu, setzt den Pi-hole-Upstream, wenn die rekursive Auflösung eingeschaltet ist, setzt den Upstream zurück und schaltet die DNSSEC-Prüfung ein, wenn von ein auf aus umgeschaltet wird |
| `get-configuration` | Host, Umleitung, Let's Encrypt, rekursive Auflösung, ob Port 53 belegt ist, nie das Passwort |
| `clone-module`, `restore-module` | konfigurieren erneut mit den gespeicherten Einstellungen |
| `destroy-module` | entfernt die Route, die Rich Rules für Port 53 und den öffentlichen Dienst |
