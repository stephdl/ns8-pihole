# Administratorhandbuch

[English](../admin-guide.md) · [Français](../fr/admin-guide.md) · [Español](../es/admin-guide.md) · [Italiano](../it/admin-guide.md) · **Deutsch**

Dieses Handbuch ist für den NS8-Administrator, der das Modul betreibt. Die Einrichtung der Geräte
beschreibt die [Client-Anleitung](client-guide.md). Wie das Modul intern funktioniert, steht in
der [Architektur](architecture.md).

Die Beispiele verwenden die Instanz `pihole1`.

## Vor der Installation

Pi-hole benötigt Port 53, TCP und UDP, auf dem Knoten. Wählen Sie einen Knoten, auf dem kein
anderer DNS-Server läuft. Ein Samba-Domänencontroller, dnsmasq oder ein weiteres Pi-hole auf
demselben Knoten belegt ihn bereits. Die Seite Einstellungen zeigt dann **Ein DNS-Server läuft**
und lässt Sie nicht speichern.

Auf einem Knoten kann nur eine Instanz laufen.

Die Adresse des Knotens muss gleich bleiben: jedes Gerät fragt Pi-hole unter dieser Adresse.
Geben Sie dem Knoten eine feste Adresse oder eine DHCP-Reservierung auf Ihrem Router.

## Installation

```sh
add-module ghcr.io/stephdl/pihole:latest 1
```

Die Ausgabe des Befehls liefert den Namen der Instanz, zum Beispiel `pihole1`.

## Einstellungen

Füllen Sie die Seite Einstellungen aus, oder starten Sie `configure-module`:

```sh
api-cli run module/pihole1/configure-module --data - <<EOF
{
  "host": "pihole.example.org",
  "http2https": true,
  "lets_encrypt": false,
  "webpassword": "Choose,a-Pass1",
  "recursive_resolution": true,
  "dot_enabled": false,
  "dns_any_network": false
}
EOF
```

`host`, `http2https` und `lets_encrypt` sind erforderlich. Die anderen Felder sind optional.

- `host`: Hostname der Weboberfläche, mit mindestens einem Punkt. Er darf nicht von einer anderen
  Traefik-Route verwendet werden.
- `http2https`: HTTP auf HTTPS umleiten (true/false).
- `lets_encrypt`: ein Let's-Encrypt-Zertifikat anfordern (true/false). Benötigt einen
  öffentlichen Namen, der auf den Knoten zeigt.
- `webpassword`: Passwort der Pi-hole-Weboberfläche. Beim ersten Mal erforderlich. Lassen Sie es
  später weg, um das aktuelle beizubehalten. Die Seite Einstellungen verlangt mindestens 8
  Zeichen mit Klein- und Großbuchstaben, einer Zahl und einem Symbol, und fragt zweimal danach.
  Schalten Sie nach dem ersten Mal **Passwort der Weboberfläche ändern** ein, um ein neues zu
  setzen.
- `recursive_resolution`: Namen mit dem Unbound-Resolver des Moduls auflösen (true/false). Lassen
  Sie es weg, um die aktuelle Wahl beizubehalten. Siehe
  [Upstream-DNS-Server](#upstream-dns-server).
- `dot_enabled`: DNS über TLS auf Port 853 beantworten (true/false). Benötigt `lets_encrypt`
  true, oder ein für `host` in Traefik hochgeladenes Zertifikat. Lassen Sie es weg, um die
  aktuelle Wahl beizubehalten. Siehe [DNS über TLS](#dns-über-tls).
- `dns_any_network`: DNS auf Port 53 aus jedem Netzwerk beantworten, als öffentlicher Resolver
  (true/false). Standardmäßig aus: nur private Netzwerke können Port 53 abfragen. Lassen Sie es
  weg, um die aktuelle Wahl beizubehalten. Siehe [Sicherheit von Port 53](#sicherheit-von-port-53).

Beim Speichern wird Pi-hole neu gestartet. Die DNS-Antworten setzen für einige Sekunden aus.

Lesen Sie die Einstellungen mit:

```sh
api-cli run module/pihole1/get-configuration
```

Das Passwort der Weboberfläche wird dabei nie zurückgegeben.

## Die Seite Status

Die Zustandskarte der Seite Status zeigt den Zustand von Pi-hole, Unbound und dem Pod, den
Upstream-Modus und ob auf Port 53 gelauscht wird. Oben erscheint eine Warnung, wenn Unbound nicht
läuft oder nicht gesund ist. Gesund heißt, dass Unbound antwortet, nicht dass das Internet
erreichbar ist.

**Ausgehendes DNS (Port 53)** sagt aus, ob Unbound das Internet erreichen kann. **Internet
blockiert** bedeutet, dass kein Root-Server auf Port 53 antwortet, weder über UDP noch über TCP.
Die Seite braucht dann etwa 12 Sekunden, um den Zustand anzuzeigen, und nichts wird neu
gestartet. Laden Sie die Seite nach dem Ausfall erneut.

Bei ausgeschalteter rekursiver Auflösung läuft Unbound nicht und wird als deaktiviert angezeigt,
und der ausgehende Port 53 wird nicht geprüft. Lesen Sie dieselben Daten mit:

```sh
api-cli run module/pihole1/get-health --data '{}'
```

## Die Weboberfläche

Öffnen Sie `https://pihole.example.org/admin` oder die Schaltfläche **Pihole öffnen** der Seite
Status, und melden Sie sich mit dem Passwort an. Alles rund um das Filtern wird dort eingestellt:
die Blocklisten, die erlaubten und gesperrten Domänen, die Upstream-DNS-Server, die lokalen
DNS-Einträge und das Abfrageprotokoll.

## Upstream-DNS-Server

Pi-hole sendet die erlaubten Namen an Upstream-DNS-Server. Die Option **Rekursive Auflösung** der
Seite Einstellungen wählt diese aus. Die Details stehen in [Rekursives DNS](recursive-dns.md).

### Rekursive Auflösung eingeschaltet

Das Modul führt Unbound, einen rekursiven Resolver, im selben Pod wie Pi-hole aus. Unbound fragt
die Root-Server und die Server jeder Domäne selbst. Kein öffentlicher Resolver sieht Ihre
Anfragen, und es gibt keinen Rückgriff auf einen solchen. Unbound lauscht nur auf
`127.0.0.1:5335` innerhalb des Pods. Auf dem Knoten wird kein neuer Port geöffnet.

Wenn Sie die Seite Einstellungen mit eingeschalteter Option speichern, setzt das Modul den
Upstream von Pi-hole auf `127.0.0.1#5335` und schaltet die DNSSEC-Prüfung von Pi-hole aus.
Unbound prüft DNSSEC bereits.

**Jedes Speichern mit eingeschalteter Option überschreibt die Upstream-Server.** Wenn Sie diese
in der Weboberfläche unter **Settings > DNS** (Einstellungen > DNS) geändert haben, setzt das
nächste Speichern der Seite Einstellungen wieder `127.0.0.1#5335`. Um eigene Upstream-Server zu
behalten, schalten Sie die Option aus und tragen Sie die Server dann in der Weboberfläche ein.

Bei einer neuen Installation ist die Option eingeschaltet.

Unbound muss das Internet auf Port 53 erreichen, UDP und TCP. Wenn der Knoten ohne Internet
startet, protokolliert Unbound eine Warnung und startet mit dem Vertrauensanker, den es bereits
hat. Es läuft während des Ausfalls weiter, und die Auflösung kehrt von selbst zurück,
üblicherweise innerhalb von 30 Sekunden, nachdem die Verbindung wieder da ist.

Während eines Ausfalls antworten die noch im Cache vorhandenen Namen bis zu einen Tag lang
weiter. Eine alte Antwort kann auch eine Domäne verdecken, deren DNSSEC fehlerhaft ist:
[leeren Sie den Cache für ihren Namen](recursive-dns.md#prüfen), um den Fehler zu sehen.

Prüfen Sie es mit:

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 . SOA @127.0.0.1
```

Die Antwort zeigt `rcode: NOERROR`, wenn Unbound auflöst.

### Rekursive Auflösung ausgeschaltet

Unbound läuft nicht. Wenn Sie die Option von ein auf aus umschalten, stoppt das Modul Unbound,
schaltet die DNSSEC-Prüfung von Pi-hole ein und setzt die Upstream-Server auf den Standard von
Pi-hole zurück, die Google-Server `8.8.8.8` und `8.8.4.4`. Tragen Sie nach dem Speichern Ihre
eigenen Server in der Weboberfläche unter **Settings > DNS** ein.

Ein Speichern bei bereits ausgeschalteter Option ändert nichts. Die Upstream-Server und die
DNSSEC-Wahl, die Sie in der Weboberfläche eingestellt haben, bleiben über Speichern, Neustarts
und Updates hinweg erhalten.

Die Google-Server sind der Rückfallwert des Upstream-Images, `docker-pi-hole`. Das Modul schreibt
beim Umschalten dieselbe Liste, damit Pi-hole weiter antwortet.

Eine Installation, die von einer Version ohne diese Option aktualisiert wurde, behält ihre
Upstream-Server, und die Option ist aus. Schalten Sie sie auf der Seite Einstellungen ein, wenn
Sie sie nutzen möchten.

## DNS über TLS

Die Option **DNS über TLS** der Seite Einstellungen beantwortet verschlüsselte DNS-Anfragen auf
Port 853, TCP. Privates DNS von Android und andere DoT-Clients können sie nutzen. Bei einer neuen
Installation ist die Option aus, und Port 853 bleibt geschlossen.

DoT-Clients prüfen das Zertifikat, daher muss es vertrauenswürdig sein. Schalten Sie **Let's
Encrypt** ein, oder laden Sie in der
Cluster-Verwaltung unter **Einstellungen > TLS-Zertifikate** ein Zertifikat für den Hostnamen hoch. Ein hochgeladenes
Zertifikat deckt den Hostnamen ab, wenn einer seiner Namen der Hostname selbst ist oder die Wildcard seiner übergeordneten Domäne: `*.example.org` deckt `pihole.example.org` ab. Ohne
eines von beiden lehnt das Modul `dot_enabled` true mit dem Validierungsfehler
`dot_requires_certificate` ab. `get-configuration` liefert `custom_certificate: true`, wenn ein
hochgeladenes Zertifikat den gespeicherten Hostnamen abdeckt.

Port 853 liefert das Zertifikat des Hostnamens der Seite Einstellungen aus, dasselbe wie die
Weboberfläche. Richten Sie die DoT-Clients auf diesen Namen aus. Wenn Traefik das Zertifikat
erneuert oder ersetzt, folgt Port 853.

Wenn die Option eingeschaltet ist, öffnet das Modul 853/tcp in der Firewall des Knotens für jedes
Netzwerk. Schalten Sie sie aus, um den Port zu schließen. Die Option für Port 53 aus
[Sicherheit von Port 53](#sicherheit-von-port-53) ändert nichts an 853.

### Wer Port 853 erreichen kann

Port 853 ist bewusst für jede Quelle offen. DoT läuft über TCP und TLS, daher kann die
Quelladresse nicht gefälscht werden und es gibt keine Verstärkung, anders als bei unverschlüsseltem
DNS auf Port 53. Aber jeder, der Port 853 erreicht, kann Pi-hole abfragen. Alle DoT-Clients
teilen sich außerdem ein Ratenlimit, weil sie alle wie `127.0.0.1` aussehen (`dns.rateLimit`,
standardmäßig 1000 Anfragen pro 60 Sekunden). Ein einziger sehr aktiver oder feindlicher Client
kann dafür sorgen, dass jedes DoT-Gerät abgewiesen wird. Wenn nur bekannte Netzwerke DoT
benötigen, schränken Sie die Quelladressen in der Firewall Ihres Providers oder Ihres Routers
ein. Ein Limit pro IP ist separat geplant.

Ein kleiner TLS-Proxy im Pod empfängt die DoT-Anfragen und gibt sie an Pi-hole weiter, sodass die
Blocklisten weiterhin gelten. Pi-hole sieht jede DoT-Anfrage als von `127.0.0.1` kommend:

- Das Abfrageprotokoll zeigt bei jeder DoT-Anfrage `127.0.0.1` als Client.
- Gruppen pro Client gelten nicht für DoT-Clients. Sie erhalten die Standardgruppe.
- Alle DoT-Anfragen teilen sich ein Ratenlimit-Kontingent. Pi-hole erlaubt standardmäßig 1000
  Anfragen pro 60 Sekunden pro Client (`dns.rateLimit`). Bei vielen DoT-Geräten erhöhen Sie es
  in der Weboberfläche unter **Settings > All settings > DNS** (Einstellungen > Alle
  Einstellungen > DNS).

Wenn bereits ein anderer Prozess Port 853 auf dem Knoten belegt, zeigt die Seite Einstellungen
eine Warnung, und das Speichern schlägt mit dem Validierungsfehler `dot_port_in_use` fehl.
`get-configuration` liefert in diesem Fall `dot_port_bound: true`. Finden Sie den Prozess mit
`ss -ltnp 'sport = :853'`, stoppen Sie ihn und speichern Sie dann erneut. Pi-hole läuft in der
Zwischenzeit weiter auf Port 53.

## Kein DHCP durch Pi-hole

Das Modul lässt Pi-hole keine Adressen verteilen. Sein DHCP-Server benötigt Rechte, die ein
rootless Container nicht hat, und das Modul veröffentlicht keinen DHCP-Port. Behalten Sie den
DHCP-Server Ihres Routers, und lassen Sie ihn die Adresse des Knotens als DNS-Server mitgeben.
Die Schritte stehen in der [Client-Anleitung](client-guide.md#der-router).

## Sicherheit von Port 53

```mermaid
flowchart LR
    L["Private networks"] -- "53" --> N["NS8 node<br/>port 53"]
    I["Internet"] -- "53" --> F{"Answer DNS on port 53<br/>from any network"}
    F -- "off (default)" --> X["dropped by the<br/>node firewall"]
    F -. "on" .-> N
```

Standardmäßig nimmt die Firewall des Knotens Port 53, TCP und UDP, nur aus privaten Netzwerken
an:

- IPv4: `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16` und `100.64.0.0/10` (Carrier-Grade-NAT,
  Tailscale).
- IPv6: `fc00::/7` (Unique Local) und `fe80::/10` (Link Local).

Das Modul fügt in der Standardzone eine Firewall-Rich-Rule pro Netzwerk und Protokoll hinzu,
insgesamt 12 Regeln. Prüfen Sie sie mit `firewall-cmd --list-rich-rules`. Eine Anfrage von jeder
anderen Adresse erhält keine Antwort, daher ist ein Knoten mit öffentlicher Adresse kein offener
Resolver.

Die Option **DNS auf Port 53 aus jedem Netzwerk beantworten** der Seite Einstellungen,
`dns_any_network` in `configure-module`, öffnet Port 53 für jede Adresse. Das Modul trägt dann
53/tcp und 53/udp in seinen öffentlichen Dienst ein, der nach der Instanz benannt ist, und
entfernt die Rich Rules. Pi-hole wird zu einem öffentlichen Resolver. Ein offener Resolver wird
für Angriffe auf andere missbraucht. Schalten Sie die Option nur ein, wenn die Clients außerhalb
dieser Netzwerke liegen, zum Beispiel in einem LAN mit öffentlichen Adressen, und blockieren Sie
Port 53 aus dem Internet in der Firewall Ihres Providers. Diese Regeln decken Port 853 nicht ab,
der eine eigene Option und ein eigenes Risiko hat. Siehe
[Wer Port 853 erreichen kann](#wer-port-853-erreichen-kann).

Jedes Speichern der Seite Einstellungen wendet die Regeln erneut an. Wenn die Option aus ist und
DNS über TLS aus ist, hat der öffentliche Dienst des Moduls keinen Port mehr, und das Modul
löscht ihn: `firewall-cmd --info-service=pihole1` schlägt dann fehl. Die Regeln liegen nur in der
Standardzone. Eine Schnittstelle in einer anderen, eigenen Zone erhält sie nicht.

## Backup, Wiederherstellung und Klonen

Das Backup enthält das Volume `etc` mit der gesamten Pi-hole-Konfiguration und ihrer Datenbank,
sowie das Passwort der Weboberfläche. Die Einstellungen des Moduls kommen mit. Das Volume
`unbound` ist nicht im Backup: es enthält nur den DNSSEC-Vertrauensanker, den Unbound neu
erstellt.

Eine Wiederherstellung führt `configure-module` erneut aus, mit dem gespeicherten Host, den
Entscheidungen zu Umleitung, rekursiver Auflösung, DNS über TLS und Port 53 und dem
gespeicherten Passwort. Ein Backup, das vor der Option für rekursive Auflösung erstellt wurde,
wird mit ausgeschalteter Option wiederhergestellt. Ein Backup, das vor der Option für Port 53
erstellt wurde, wird mit auf private Netzwerke beschränktem Port 53 wiederhergestellt. Ein Klon
übernimmt von der Quelle den Host, die Entscheidungen zu Umleitung, DNS über TLS und Port 53
sowie das Passwort. Auf dem Zielknoten muss Port 53 frei sein.

Eine Wiederherstellung, ein Klon und eine Verschiebung deaktivieren Let's Encrypt, weil das DNS
möglicherweise noch auf den alten Knoten zeigt. Aktivieren Sie es in den Einstellungen wieder,
wenn der Hostname auf den neuen Knoten zeigt. DNS über TLS wird ebenfalls ausgeschaltet, wenn
es dieses Zertifikat verwendet hat.

## Update

Ein Update startet Pi-hole und Unbound mit den neuen Images neu. Der Tag des Pi-hole-Images, die
Alpine-Basis und die Unbound-Version sind in `build-images.sh` festgelegt, und Renovate
aktualisiert sie.

Das Update auf die Version mit der Option für Port 53 beschränkt Port 53 auf private Netzwerke,
ohne dass die Seite Einstellungen gespeichert wird. Ein Pi-hole, das Clients außerhalb dieser
Netzwerke beantwortet hat, beantwortet sie nicht mehr. Schalten Sie **DNS auf Port 53 aus jedem
Netzwerk beantworten** ein, um den Port wieder zu öffnen.

Wenn Blocklisten aktiviert sind, Pi-hole aber keine blockierte Domäne mehr hat, lädt das Update
die Listen erneut herunter. Das kann das Update um einige Minuten verlängern. Wenn es
fehlschlägt, ist das Update trotzdem erfolgreich, und das Journal des Knotens enthält eine
Warnung. Laden Sie die Listen dann von Hand herunter:

```sh
runagent -m pihole1 podman exec pihole-app pihole -g
```

## Deinstallation

```sh
remove-module --no-preserve pihole1
```

Das Modul schließt Port 53, entfernt seine Firewall-Regeln und entfernt seine Route. Richten Sie
Ihre Geräte zuerst auf einen anderen DNS-Server aus, sonst verlieren sie die Namensauflösung.

## Fehlerbehebung

Prüfen Sie von einem Computer im LAN aus, dass Pi-hole antwortet. Ersetzen Sie `192.168.1.10`
durch die Adresse des Knotens:

```sh
nslookup example.org 192.168.1.10
nslookup adservice.google.com 192.168.1.10
```

Der erste Befehl liefert eine echte Adresse. Der zweite liefert `0.0.0.0`, wenn der Name in einer
Blockliste steht.

Zeigen Sie die Umgebung des Moduls an:

```sh
runagent -m pihole1 env
```

Zeigen Sie die Container an und öffnen Sie dann eine Shell in Pi-hole:

```sh
runagent -m pihole1 podman ps
runagent -m pihole1 podman exec -ti pihole-app sh
```

Verfolgen Sie als root alle Protokolle der Instanz:

```sh
journalctl _UID=$(id -u pihole1) -f
```

Jeder Container protokolliert unter eigenem Namen. Zum Beispiel nur die Protokolle von Unbound:

```sh
journalctl -t pihole-unbound -f
```

Die Seite Einstellungen zeigt **Ein DNS-Server läuft**: ein anderer Dienst belegt Port 53 auf dem
Knoten. Entfernen Sie ihn, oder installieren Sie Pi-hole auf einem anderen Knoten.

Die Geräte sehen weiterhin Werbung: sie verwenden Pi-hole nicht. Prüfen Sie ihren DNS-Server mit
der [Client-Anleitung](client-guide.md#funktion-prüfen).
