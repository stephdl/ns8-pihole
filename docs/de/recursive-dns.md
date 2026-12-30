# Rekursives DNS

[English](../recursive-dns.md) · [Français](../fr/recursive-dns.md) · [Español](../es/recursive-dns.md) · [Italiano](../it/recursive-dns.md) · **Deutsch**

Was Pi-hole mit der Option **Rekursive Auflösung** macht. Die Seite hat drei Teile, einen pro
Leserkreis:

- [Für die Geräte](#für-die-geräte): für alle, die das Netzwerk einrichten und nutzen.
- [Für den Administrator](#für-den-administrator): für alle, die das Modul auf NS8 betreiben.
- [Im Inneren des Moduls](#im-inneren-des-moduls): für alle, die den Code lesen oder ändern.

Die Beispiele verwenden die Instanz `pihole1` und die Knotenadresse `192.168.1.10`.

## Für die Geräte

Pi-hole kennt nicht die Adresse jedes Namens im Internet. Für jeden Namen, den es nicht
blockiert, fragt es einen anderen Server. Bei eingeschalteter rekursiver Auflösung ist dieser
Server Unbound, ein Resolver, der neben Pi-hole auf demselben Knoten läuft. Unbound findet die
Antwort selbst, bei den Servern, denen die jeweilige Domäne gehört. Kein öffentlicher Resolver
wie Google oder Cloudflare sieht die Namen, die Ihre Geräte abfragen.

```mermaid
sequenceDiagram
    participant D as Device
    participant P as Pi-hole 192.168.1.10
    participant U as Unbound, on the same node
    participant I as DNS servers of the Internet
    D->>P: what is ads.example.net?
    P-->>D: 0.0.0.0, blocked
    D->>P: what is example.org?
    P->>U: what is example.org?
    U->>I: asks the servers that own example.org
    I-->>U: 93.184.215.14
    U-->>P: 93.184.215.14
    P-->>D: 93.184.215.14
```

An den Geräten ändert sich nichts. Sie behalten `192.168.1.10` als DNS-Server, und die
blockierten Namen antworten weiterhin mit `0.0.0.0`. Die Einrichtung des Routers und der Geräte
beschreibt die [Client-Anleitung](client-guide.md).

Zwei Dinge können Ihnen auffallen:

- Der erste Besuch einer Website, die noch niemand im Netzwerk besucht hat, kann einen
  Sekundenbruchteil länger dauern. Unbound muss mehrere Server fragen. Die nächsten Besuche
  kommen aus seinem Cache.
- Unbound prüft die Signaturen der Domänen, die ihr DNS signieren, DNSSEC genannt. Wenn eine
  Signatur falsch ist, wird der Name nicht aufgelöst, während er in einem anderen Netzwerk
  funktionieren kann. Das Gerät zeigt einen Fehler wie "server not found" (Server nicht
  gefunden). Nennen Sie dem Administrator den Namen und die Uhrzeit. Eine alte Antwort kann das
  Problem bis zu einen Tag lang verdecken.

## Für den Administrator

### Was die Option ändert

```mermaid
flowchart LR
    P["Pi-hole"]
    subgraph On["Recursive resolution on"]
        UB["Unbound<br/>127.0.0.1 port 5335"] --> RT["root servers"] --> TLD["servers of .org, .com..."] --> AU["servers of the domain"]
    end
    subgraph Off["Recursive resolution off"]
        UP["upstream servers set<br/>in the web admin"]
    end
    P -- "on" --> UB
    P -- "off" --> UP
```

Bei eingeschalteter Option sendet Pi-hole jeden Namen, den es weder blockiert noch kennt, an
Unbound, und nur an Unbound. Es gibt keinen Rückgriff auf einen öffentlichen Resolver. Wenn
Unbound nicht auflösen kann, erhalten die Geräte bis zu einen Tag lang die letzte bekannte
Antwort oder keine Antwort.

Bei ausgeschalteter Option verwendet Pi-hole die Upstream-Server, die in der Weboberfläche unter
**Settings > DNS** (Einstellungen > DNS) eingetragen sind. Das Umschalten von ein auf aus setzt
sie zurück und schaltet die DNSSEC-Prüfung von Pi-hole ein, siehe unten. Ein späteres Speichern
bei ausgeschalteter Option rührt sie nicht an.

Bei einer neuen Installation ist die Option eingeschaltet. Bei einer Installation, die von einer
Version ohne die Option aktualisiert wurde, ist sie aus, sodass die Upstream-Server erhalten
bleiben.

### Ein- und ausschalten

Schalten Sie auf der Seite Einstellungen **Rekursive Auflösung** um und speichern Sie. Oder:

```sh
api-cli run module/pihole1/configure-module --data - <<EOF
{
  "host": "pihole.example.org",
  "http2https": true,
  "lets_encrypt": false,
  "recursive_resolution": true
}
EOF
```

Beim Speichern werden Pi-hole und Unbound neu gestartet. Die DNS-Antworten setzen für einige
Sekunden aus.

```mermaid
flowchart TD
    S["Save the Settings page"] --> Q{"Recursive resolution?"}
    Q -- "on" --> W["upstream set to 127.0.0.1#35;5335<br/>Pi-hole DNSSEC check off"]
    Q -- "off, was on" --> B["upstream reset to 8.8.8.8, 8.8.4.4<br/>Pi-hole DNSSEC check on"]
    Q -- "off, was off" --> K["upstream servers and DNSSEC<br/>left as set in the web admin"]
    W --> E["an upstream changed in the web admin<br/>is replaced at the next save"]
```

**Jedes Speichern mit eingeschalteter Option ersetzt die Upstream-Server.** Wenn Sie bei
eingeschalteter Option eigene Server in der Weboberfläche eintragen, setzt das nächste Speichern
der Seite Einstellungen wieder Unbound. Um eigene Server zu behalten, schalten Sie die Option aus
und tragen Sie die Server dann in der Weboberfläche ein.

Wenn das Modul die Option einschaltet, schaltet es die DNSSEC-Prüfung von Pi-hole aus. Unbound
übernimmt sie, und eine zweite Prüfung würde nur Zeit kosten.

Wenn das Modul die Option von ein auf aus umschaltet, schaltet es die DNSSEC-Prüfung von Pi-hole
wieder ein, weil Unbound sie nicht mehr für Pi-hole übernimmt. Außerdem setzt es die
Upstream-Server auf den Standard von Pi-hole zurück, `8.8.8.8` und `8.8.4.4`. Das Modul stoppt
Unbound, daher bekäme ein auf `127.0.0.1#5335` belassener Upstream keine Antwort.

**Das Ausschalten der Option ersetzt Ihre Upstream-Server durch den Standard von Pi-hole.**
Tragen Sie nach dem Speichern Ihre eigenen Server in der Weboberfläche unter **Settings > DNS**
ein. Ein Speichern bei bereits ausgeschalteter Option ändert nichts.

### Was der Knoten benötigt

Unbound spricht vom Knoten aus mit den DNS-Servern des Internets. Der Knoten muss jede Adresse
auf Port 53 erreichen, UDP und TCP, über IPv4. Unbound verwendet kein IPv6, um sie zu erreichen.
TCP wird für die großen Antworten benötigt, die Unbound nicht über UDP sendet, um fragmentierte
Pakete zu vermeiden.

Auf dem Knoten wird kein neuer Port geöffnet. Unbound lauscht nur auf `127.0.0.1:5335`, innerhalb
des Pods von Pi-hole.

### Datenschutz, und was nicht verborgen wird

Kein einzelnes Unternehmen sieht mehr alle Ihre Anfragen. Unbound sendet sie jedoch
unverschlüsselt auf Port 53. Ihr Internetanbieter kann sie weiterhin lesen, und jeder Server
sieht den Teil des Namens, der ihm gehört. Unbound sendet nur den Teil, den der jeweilige Server
braucht: die Root-Server sehen `.org`, nicht `www.example.org`.

### Namen, die zu privaten Adressen aufgelöst werden

Unbound verwirft Antworten von Internet-Domänen, die auf eine Adresse der LAN-Bereiche
`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `169.254.0.0/16`, `fd00::/8` und `fe80::/10`
zeigen. Das hilft gegen einen Angriff namens DNS-Rebinding. Andere Bereiche, wie `127.0.0.0/8`
oder `100.64.0.0/10`, stehen nicht in der Liste und werden durchgelassen. Wenn eine Ihrer
öffentlichen Domänen absichtlich auf eine LAN-Adresse zeigt, legen Sie sie in der
Pi-hole-Weboberfläche unter **Settings > Local DNS Records** (Einstellungen > Lokale
DNS-Einträge) als lokalen DNS-Eintrag an. Pi-hole beantwortet seine lokalen Einträge selbst,
bevor es Unbound fragt.

### Start ohne Internet

Wenn der Knoten ohne Internet startet, protokolliert Unbound
`WARNING: trust anchor refresh failed, Unbound keeps the stored anchor` und startet trotzdem. Es
läuft während des Ausfalls weiter. Pi-hole beantwortet weiterhin die blockierten Namen und seine
lokalen Einträge. Die Auflösung kehrt von selbst zurück, üblicherweise innerhalb von 30 Sekunden,
nachdem die Verbindung wieder da ist.

Eine Zustandsprüfung fragt Unbound alle 30 Sekunden nach seiner Version, wofür kein Internet
nötig ist. Sie startet Unbound nur neu, wenn es eingefroren ist.

`unbound-anchor` läuft nur beim Start. Wenn Namen noch lange nach Rückkehr der Verbindung
fehlschlagen, starten Sie Unbound neu:
`runagent -m pihole1 systemctl --user restart pihole-unbound.service`.

```mermaid
sequenceDiagram
    participant H as podman health check
    participant U as Unbound
    Note over H,U: node starts, no Internet
    U->>U: keeps the stored trust anchor
    loop every 30 seconds, after a 60 seconds grace time
        H->>U: version.bind
        U-->>H: refused, healthy
    end
    Note over H,U: Internet is back
    Note over U: resolves again, no restart
```

### Internetausfall

Wenn das Internet ausfällt, antworten die noch im Cache vorhandenen Namen bis zu einen Tag nach
Ablauf ihrer TTL weiter. Die erste Antwort kann 2 Sekunden dauern. Namen, die vorher niemand
abgefragt hat, werden nicht aufgelöst. Die blockierten Namen bleiben blockiert. Ein Neustart
leert den Cache. Wenn die Verbindung wieder da ist, kann es etwa 30 Sekunden dauern, bis eine
frische Antwort die alte ersetzt. Die Seite Status zeigt während des Ausfalls **Internet
blockiert** an.

### Prüfen

Fragen Sie Unbound direkt ab:

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 . SOA @127.0.0.1
```

Die Antwort zeigt `rcode: NOERROR`. Prüfen Sie den Upstream von Pi-hole:

```sh
runagent -m pihole1 podman exec --user pihole pihole-app pihole-FTL --config dns.upstreams
```

Die Antwort lautet `[ 127.0.0.1#5335 ]`, solange die Option eingeschaltet ist.

Zeigen Sie den Zustand von Unbound und seine Protokolle an:

```sh
runagent -m pihole1 podman ps
journalctl -t pihole-unbound -f
```

Eine alte Antwort kann ein fehlerhaftes DNSSEC bis zu einen Tag lang verdecken. Leeren Sie zuerst
den Cache für den Namen, siehe unten.

Ein Name schlägt bei Pi-hole fehl, funktioniert aber bei einem öffentlichen Resolver: prüfen Sie,
ob sein DNSSEC fehlerhaft ist.

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 example.org @127.0.0.1
```

`rcode: SERVFAIL` hier und eine Antwort von einem öffentlichen Resolver bedeuten, dass Unbound
die Signatur ablehnt. Der Inhaber der Domäne muss das beheben. Schalten Sie bis dahin die Option
aus, wenn der Name gebraucht wird.

Unbound protokolliert jeden Fehlschlag mit seinem Grund. Suchen Sie den Namen im Journal:

```sh
journalctl -t pihole-unbound | grep -E 'SERVFAIL|validation failure' | grep example.org
```

Unbound und Pi-hole behalten beide alte Antworten, zum Beispiel nachdem der Inhaber einer Domäne
sie korrigiert hat. Entfernen Sie den Namen in Unbound und leeren Sie dann den Cache von Pi-hole,
in dieser Reihenfolge:

```sh
runagent -m pihole1 podman exec pihole-unbound unbound-control flush example.org
runagent -m pihole1 podman exec pihole-app pihole reloaddns
```

`flush` entfernt nur genau diesen Namen. Verwenden Sie nicht `flush_zone`: es behält die bereits
abgelaufenen Antworten. Während eines Ausfalls antwortet ein so entfernter Name nicht mehr.

### Backup, Wiederherstellung und Update

Die Wahl wird mit den Moduleinstellungen gespeichert und kommt bei einer Wiederherstellung oder
einem Klon zurück. Ein Backup, das erstellt wurde, bevor es die Option gab, wird mit
ausgeschalteter Option wiederhergestellt. Das Volume `unbound` ist nicht im Backup: es enthält
nur den DNSSEC-Vertrauensanker, den Unbound neu erstellt.

## Im Inneren des Moduls

### Container

```mermaid
flowchart LR
    subgraph Pod["pod pihole, one network namespace"]
        P["pihole-app<br/>pihole-FTL :53"]
        U["pihole-unbound<br/>Unbound 127.0.0.1:5335"]
    end
    V1[("volume etc<br/>pihole.toml")]
    V2[("volume unbound<br/>root.key")]
    P -- "dns.upstreams" --> U
    P --- V1
    U --- V2
    U -- "53 UDP and TCP, IPv4" --> I["root, TLD and<br/>authoritative servers"]
```

`pihole-unbound` wird in `build-images.sh` aus Alpine gebaut, mit den Paketen `unbound` und
`drill`. `unbound/unbound.conf` und `unbound/entrypoint.sh` stammen aus dem Repository. Die
Versionen von Alpine und Unbound sind dort festgelegt, und Renovate aktualisiert sie.

Beide Container teilen sich den Netzwerk-Namespace des Pods. Pi-hole erreicht Unbound auf
`127.0.0.1`, und der Pod veröffentlicht keinen Port dafür.

### Eine Auflösung

Pi-hole beantwortet die blockierten Namen und seine lokalen Einträge selbst. Für den Rest fragt
es seinen Cache, dann Unbound. Unbound fragt seinen eigenen Cache und durchläuft dann den Baum ab
der Wurzel.

```mermaid
sequenceDiagram
    participant P as pihole-FTL
    participant U as Unbound
    participant R as root server
    participant T as .org server
    participant A as example.org server
    P->>U: www.example.org A
    Note over U: cache miss
    U->>R: org NS, QNAME minimised
    R-->>U: .org servers + DS of org, signed
    U->>T: example.org NS
    T-->>U: example.org servers + DS of example.org, signed
    U->>A: www.example.org A
    A-->>U: 93.184.215.14 + RRSIG
    Note over U: checks the chain of signatures up to root.key
    U-->>P: 93.184.215.14, AD bit set
    Note over U: a bad signature gives SERVFAIL, or the old answer if there is one
```

Die zugehörigen Einstellungen in `unbound.conf`:

| Einstellung | Warum |
| --- | --- |
| `interface: 127.0.0.1@5335`, `access-control: 127.0.0.0/8 allow` | nur Pi-hole, im Pod, kann anfragen |
| no `forward-zone` | Unbound löst allein auf, ohne öffentlichen Resolver dahinter |
| `do-ip6: no` | der Knoten hat möglicherweise keine IPv6-Route ins Internet |
| `qname-minimisation: yes` | jeder Server sieht nur die Labels, die er braucht |
| `harden-glue`, `harden-dnssec-stripped` | verwirft Glue außerhalb der Zone und Antworten, deren Signaturen entfernt wurden |
| `edns-buffer-size: 1232` | kein fragmentiertes UDP, große Antworten gehen über TCP |
| `prefetch: yes` | häufig gefragte Namen werden erneuert, bevor ihr Cache-Eintrag abläuft |
| `serve-expired: yes` | wenn innerhalb von 1.8 Sekunden keine frische Antwort kommt, wird die letzte bekannte geliefert, bis zu einen Tag nach Ablauf ihrer TTL |
| `private-address: ...` | Antworten, die auf die aufgeführten LAN-Bereiche zeigen, werden verworfen, gegen DNS-Rebinding. Loopback und `100.64.0.0/10` sind nicht aufgeführt |
| `auto-trust-anchor-file` | der Root-Schlüssel wird im Volume `unbound` aktuell gehalten (RFC 5011) |
| `infra-host-ttl: 60`, `infra-keep-probing: yes`, `val-bogus-ttl: 30` | kurze Timer, damit sich Unbound nach einem Start ohne Internet schnell erholt |

### Start

```mermaid
sequenceDiagram
    participant S as pihole.service
    participant UB as pihole-unbound.service
    participant E as entrypoint.sh
    participant APP as pihole-app.service
    S->>S: podman pod create, publish 53 and TCP_PORT
    S->>UB: start
    UB->>E: podman run, health check set
    E->>E: copy the image anchor to the volume, if empty
    E->>E: unbound-anchor, 20 seconds limit
    Note over E: on failure, prints the WARNING and goes on
    E->>E: exec unbound -d
    S->>APP: start, after pihole-unbound
```

`pihole.service` startet beide Container-Units. `pihole-unbound.service` startet vor
`pihole-app.service`, ist aber `Type=forking` um `podman run -d`: systemd macht weiter, sobald
der Container existiert, nicht erst wenn Unbound lauscht. Der Entrypoint führt zuerst
`unbound-anchor` aus, bis zu 20 Sekunden lang. Solange Unbound nicht auf 5335 lauscht, schlagen
die von Pi-hole weitergeleiteten Anfragen fehl.

`unbound-anchor` endet mit 1, wenn es den Anker aktualisiert hat, was ein Erfolg ist. Ein
Fehlschlag kann mit 0 enden und zeigt sich nur in der ausführlichen Ausgabe, daher durchsucht der
Entrypoint diese auch nach `fail` oder `error`.

Die Zustandsprüfung führt `drill -p 5335 version.bind CH TXT @127.0.0.1` aus und akzeptiert jeden
`rcode`. Sie beginnt nach 60 Sekunden, läuft alle 30 Sekunden mit einem Zeitlimit von 10
Sekunden und startet den Container nach 3 Fehlschlägen neu (`--health-on-failure restart`).

### Den Pi-hole-Upstream setzen

Die Wahl steht in der Umgebung des Moduls als `RECURSIVE_RESOLUTION`, `True` oder `False`.

```mermaid
flowchart TD
    C["create-module/20recursive_resolution"] -- "True" --> ENV[("RECURSIVE_RESOLUTION")]
    UPD["update-module.d/10recursive_resolution<br/>only when missing"] -- "False" --> ENV
    CFG["configure-module/10configure_environment_vars<br/>only when recursive_resolution is sent"] -- "True or False" --> ENV
    R85 -- "applied value, at its end" --> PREV[("RECURSIVE_RESOLUTION_PREVIOUS")]
    RST["restore-module/06copyenv"] -- "saved value, else False" --> ENV
    CL["clone-module/50Traefik"] -- "value of the source" --> CFG
    ENV --> R85["configure-module/85recursive_resolution"]
    PREV --> R85
    CFG -- "only when missing" --> PREV
    ENV --> GC["get-configuration"]
```

`RECURSIVE_RESOLUTION_PREVIOUS` ist der letzte Wert, den Schritt 85 erfolgreich angewendet hat.
Schritt 85 schreibt ihn an seinem Ende, in jedem Zweig. Ein fehlgeschlagener Lauf lässt ihn
unverändert, sodass das nächste Speichern das Umschalten erneut versucht.
`configure-module/10configure_environment_vars` legt ihn aus `RECURSIVE_RESOLUTION` an, wenn er
fehlt. Eine Wiederherstellung, ein Klon, eine alte Installation und ein Speichern ohne das Feld
ergeben gleiche Werte, daher ist keiner dieser Fälle ein Umschalten.

`configure-module/85recursive_resolution` läuft nach dem Neustart des Pods. Wenn keiner der
beiden Werte `True` ist, beendet es sich und ändert nichts. Andernfalls:

```mermaid
flowchart TD
    A["RECURSIVE_RESOLUTION or<br/>RECURSIVE_RESOLUTION_PREVIOUS is True"] --> W{"dig @127.0.0.1 pi.hole<br/>answers within 120 s?"}
    W -- "no" --> F1["step fails"]
    W -- "yes" --> N{"RECURSIVE_RESOLUTION<br/>is True?"}
    N -- "yes" --> S["dns.upstreams 127.0.0.1#35;5335<br/>dns.dnssec false"]
    N -- "no, switch on to off" --> S2["dns.upstreams 8.8.8.8, 8.8.4.4<br/>dns.dnssec true"]
    S --> R{"read back<br/>as written?"}
    S2 --> R
    R -- "no" --> F2["step fails"]
    R -- "yes" --> OK["done"]
```

Die Standardliste ist die, die `start.sh` des Pi-hole-Images schreibt, wenn `dns.upstreams` leer
ist. `pihole-FTL` hat keinen Befehl zum Zurücksetzen eines Schlüssels, daher schreibt der Schritt
die Liste selbst.

Der Schritt wartet auf eine DNS-Antwort, nicht auf den Prozess. Das `start.sh` des Pi-hole-Images
schreibt seine eigenen Standardwerte mit kurzen `pihole-FTL`-Aufrufen, bevor es den Daemon
startet. Wenn `dns.upstreams` leer ist, setzt einer davon die Google-Server. Ein zu frühes
Schreiben könnte überschrieben werden.

Der Upstream wird mit `pihole-FTL --config` geschrieben, nicht mit einer Variable
`FTLCONF_dns_upstreams`. Eine Variable würde das Feld in der Weboberfläche schreibgeschützt
machen, auch bei ausgeschalteter Option. Der Wert wird in `pihole.toml` im Volume `etc`
gespeichert, daher übersteht er Neustarts und Updates ohne den Schritt.

### Tests

`tests/pihole.robot` prüft, dass:

- Port 5335 nicht auf dem Knoten veröffentlicht ist,
- bei einer neuen Installation die Option eingeschaltet ist, mit `[ 127.0.0.1#5335 ]` als
  Upstream und `dns.dnssec` false,
- bei einer aktualisierten Installation die Option aus ist und der Upstream erhalten bleibt,
- DNS nach einem Start ohne Internet, mit blockiertem ausgehendem DNS und HTTPS, innerhalb von
  120 Sekunden wieder antwortet,
- ein Ausfall von mehr als 3 Minuten Unbound nicht neu startet,
- `get-health` den ausgehenden Port 53 als `ok` meldet, als `blocked` während eines Ausfalls, und
  als null bei ausgeschalteter Option,
- während eines Ausfalls ein Name mit abgelaufener TTL weiterhin von Unbound beantwortet wird und
  ein gesperrter Name blockiert bleibt,
- das Ausschalten der Option `dns.dnssec` einschaltet und den Upstream auf
  `[ 8.8.8.8, 8.8.4.4 ]` zurücksetzt,
- erneutes Speichern bei ausgeschalteter Option `dns.dnssec` und einen von Hand gesetzten
  Upstream beibehält,
- das Volume `unbound` nicht im Backup ist.
