# DNS ricorsivo

[English](../recursive-dns.md) · [Français](../fr/recursive-dns.md) · [Español](../es/recursive-dns.md) · **Italiano** · [Deutsch](../de/recursive-dns.md)

Cosa fa Pi-hole con l'opzione **Risoluzione ricorsiva**. La pagina ha tre parti, una per tipo di
lettore:

- [Per i dispositivi](#per-i-dispositivi): chi configura la rete e la usa.
- [Per l'amministratore](#per-lamministratore): chi gestisce il modulo su NS8.
- [All'interno del modulo](#allinterno-del-modulo): chi legge o modifica il codice.

Gli esempi usano l'istanza `pihole1` e l'indirizzo del nodo `192.168.1.10`.

## Per i dispositivi

Pi-hole non conosce l'indirizzo di tutti i nomi di Internet. Per ogni nome che non blocca,
interroga un altro server. Con la risoluzione ricorsiva attiva, quel server è Unbound, un
resolver che gira accanto a Pi-hole sullo stesso nodo. Unbound trova la risposta da sé, dai
server che gestiscono ciascun dominio. Nessun resolver pubblico, come Google o Cloudflare, vede
i nomi richiesti dai dispositivi.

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

Sui dispositivi non cambia nulla. Mantengono `192.168.1.10` come server DNS, e i nomi bloccati
continuano a rispondere `0.0.0.0`. La configurazione del router e dei dispositivi è nella
[guida per i client](client-guide.md).

Si possono notare due cose:

- La prima visita a un sito che nessuno nella rete ha mai visitato può richiedere una frazione
  di secondo in più. Unbound deve interrogare diversi server. Le visite successive arrivano
  dalla sua cache.
- Unbound controlla le firme dei domini che firmano il proprio DNS, meccanismo chiamato DNSSEC.
  Quando una firma è errata, il nome non viene risolto, mentre su un'altra rete potrebbe
  funzionare. Il dispositivo mostra un errore del tipo "server non trovato". Comunicare
  all'amministratore il nome e l'orario. Una risposta vecchia può nascondere il problema fino a
  un giorno.

## Per l'amministratore

### Cosa cambia l'opzione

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

Con l'opzione attiva, Pi-hole invia a Unbound, e solo a Unbound, ogni nome che non blocca e non
conosce. Non c'è alcun ripiego su un resolver pubblico. Se Unbound non riesce a risolvere, i
dispositivi ricevono l'ultima risposta nota per un massimo di un giorno, oppure nessuna
risposta.

Con l'opzione disattivata, Pi-hole usa i server upstream impostati nell'amministrazione web,
**Settings > DNS** (Impostazioni > DNS). Il passaggio da attiva a disattiva li ripristina e
attiva il controllo DNSSEC di Pi-hole (vedere sotto). Un salvataggio successivo con l'opzione
disattivata non li tocca.

In una nuova installazione l'opzione è attiva. In un'installazione aggiornata da una versione
senza l'opzione è disattivata, quindi conserva i propri server upstream.

### Attivarla o disattivarla

Nella pagina Impostazioni, cambiare **Risoluzione ricorsiva** e salvare. Oppure:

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

Il salvataggio riavvia Pi-hole e Unbound. Le risposte DNS si interrompono per alcuni secondi.

```mermaid
flowchart TD
    S["Save the Settings page"] --> Q{"Recursive resolution?"}
    Q -- "on" --> W["upstream set to 127.0.0.1#35;5335<br/>Pi-hole DNSSEC check off"]
    Q -- "off, was on" --> B["upstream reset to 8.8.8.8, 8.8.4.4<br/>Pi-hole DNSSEC check on"]
    Q -- "off, was off" --> K["upstream servers and DNSSEC<br/>left as set in the web admin"]
    W --> E["an upstream changed in the web admin<br/>is replaced at the next save"]
```

**Ogni salvataggio con l'opzione attiva sostituisce i server upstream.** Se si impostano server
propri nell'amministrazione web mentre l'opzione è attiva, il salvataggio successivo della
pagina Impostazioni ripristina Unbound. Per conservare i propri server, disattivare l'opzione,
poi impostarli nell'amministrazione web.

Quando attiva l'opzione, il modulo disattiva il controllo DNSSEC di Pi-hole. Lo esegue Unbound,
e un secondo controllo costerebbe solo tempo.

Quando passa l'opzione da attiva a disattiva, il modulo riattiva il controllo DNSSEC di Pi-hole,
perché Unbound non lo esegue più per Pi-hole. Riporta anche i server upstream al valore
predefinito di Pi-hole, `8.8.8.8` e `8.8.4.4`. Il modulo arresta Unbound, quindi un upstream
rimasto a `127.0.0.1#5335` non riceverebbe risposta.

**Disattivare l'opzione sostituisce i server upstream con il valore predefinito di Pi-hole.**
Dopo il salvataggio, impostare i propri server nell'amministrazione web, **Settings > DNS**. Un
salvataggio con l'opzione già disattivata non cambia nulla.

### Cosa serve al nodo

Unbound comunica dal nodo con i server DNS di Internet. Il nodo deve raggiungere qualsiasi
indirizzo sulla porta 53, UDP e TCP, tramite IPv4. Unbound non usa IPv6 per raggiungerli. TCP è
necessario per le risposte di grandi dimensioni, che Unbound non invia su UDP per evitare
pacchetti frammentati.

Nessuna nuova porta viene aperta sul nodo. Unbound è in ascolto solo su `127.0.0.1:5335`,
all'interno del pod di Pi-hole.

### Privacy, e ciò che non nasconde

Nessuna singola azienda vede più tutte le query. Ma Unbound le invia in chiaro sulla porta 53.
Il provider Internet può comunque leggerle, e ogni server vede la parte del nome che gestisce.
Unbound invia solo la parte che serve a ciascun server: i root server vedono `.org`, non
`www.example.org`.

### Nomi che risolvono in indirizzi privati

Unbound scarta le risposte di domini Internet che puntano a un indirizzo degli intervalli LAN
`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `169.254.0.0/16`, `fd00::/8` e `fe80::/10`.
Questo aiuta contro un attacco chiamato DNS rebinding. Altri intervalli, come `127.0.0.0/8` o
`100.64.0.0/10`, non sono nell'elenco e vengono lasciati passare. Se uno
dei propri domini pubblici punta volutamente a un indirizzo LAN, impostarlo come record DNS
locale nell'amministrazione web di Pi-hole, **Settings > Local DNS Records** (Impostazioni >
Record DNS locali). Pi-hole risponde da sé ai propri record locali, prima di interrogare
Unbound.

### Avvio senza Internet

Quando il nodo si avvia senza Internet, Unbound registra
`WARNING: trust anchor refresh failed, Unbound keeps the stored anchor` e si avvia comunque.
Resta in esecuzione durante l'interruzione. Pi-hole risponde ancora per i nomi bloccati e per i
propri record locali. La risoluzione riprende da sola, di solito entro 30 secondi dal ripristino
del collegamento.

Un health check chiede a Unbound la sua versione ogni 30 secondi, cosa che non richiede
Internet. Riavvia Unbound solo quando è bloccato.

`unbound-anchor` viene eseguito solo all'avvio. Se i nomi continuano a non risolversi molto dopo
il ripristino del collegamento, riavviare Unbound:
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

### Interruzione di Internet

Quando Internet non è disponibile, i nomi ancora in cache continuano a ricevere risposta fino a
un giorno dopo il loro TTL. La prima risposta può richiedere 2 secondi. I nomi mai richiesti
prima non vengono risolti. I nomi bloccati restano bloccati. Un riavvio svuota la cache. Quando
il collegamento torna, una risposta fresca può impiegare circa 30 secondi a sostituire quella
vecchia. La pagina Stato mostra **Internet bloccato** durante l'interruzione.

### Verificare

Interrogare direttamente Unbound:

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 . SOA @127.0.0.1
```

La risposta mostra `rcode: NOERROR`. Controllare l'upstream di Pi-hole:

```sh
runagent -m pihole1 podman exec --user pihole pihole-app pihole-FTL --config dns.upstreams
```

La risposta è `[ 127.0.0.1#5335 ]` finché l'opzione è attiva.

Mostrare lo stato di salute di Unbound e i suoi log:

```sh
runagent -m pihole1 podman ps
journalctl -t pihole-unbound -f
```

Una risposta vecchia può nascondere un DNSSEC non funzionante fino a un giorno. Svuotare prima
il nome (vedere sotto).

Un nome non si risolve con Pi-hole ma funziona con un resolver pubblico: controllare se il suo
DNSSEC è guasto.

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 example.org @127.0.0.1
```

`rcode: SERVFAIL` qui, insieme a una risposta da un resolver pubblico, significa che Unbound
rifiuta la firma. Deve correggerla il proprietario del dominio. Nel frattempo, se il nome è
necessario, disattivare l'opzione.

Unbound registra ogni errore con il relativo motivo. Cercare il nome nel journal:

```sh
journalctl -t pihole-unbound | grep -E 'SERVFAIL|validation failure' | grep example.org
```

Sia Unbound sia Pi-hole conservano le risposte vecchie, per esempio dopo che il proprietario di
un dominio ha risolto il problema. Eliminare il nome in Unbound, poi svuotare la cache di
Pi-hole, in quest'ordine:

```sh
runagent -m pihole1 podman exec pihole-unbound unbound-control flush example.org
runagent -m pihole1 podman exec pihole-app pihole reloaddns
```

`flush` elimina solo questo nome esatto. Non usare `flush_zone`: conserva le risposte già
scadute. Durante un'interruzione, un nome svuotato smette di ricevere risposta.

### Backup, ripristino e aggiornamento

La scelta viene salvata con le impostazioni del modulo e ritorna con un ripristino o un clone.
Un backup eseguito prima dell'esistenza dell'opzione viene ripristinato con l'opzione
disattivata. Il volume `unbound` non è nel backup: contiene solo il trust anchor DNSSEC, che
Unbound ricostruisce.

## All'interno del modulo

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

`pihole-unbound` viene costruita in `build-images.sh` da Alpine, con i pacchetti `unbound` e
`drill`. `unbound/unbound.conf` e `unbound/entrypoint.sh` provengono dal repository. Le versioni
di Alpine e Unbound sono fissate lì, e Renovate le segue.

Entrambi i container condividono il network namespace del pod. Pi-hole raggiunge Unbound su
`127.0.0.1`, e il pod non pubblica alcuna porta per esso.

### Una risoluzione

Pi-hole risponde da sé per i nomi bloccati e i propri record locali. Per il resto consulta la
propria cache, poi Unbound. Unbound consulta la propria cache, poi percorre l'albero a partire
dalla radice.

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

Le impostazioni di `unbound.conf` alla base di questo comportamento:

| Impostazione | Motivo |
| --- | --- |
| `interface: 127.0.0.1@5335`, `access-control: 127.0.0.0/8 allow` | solo Pi-hole, nel pod, può interrogare |
| nessuna `forward-zone` | Unbound risolve da solo, senza un resolver pubblico alle spalle |
| `do-ip6: no` | il nodo potrebbe non avere una route IPv6 verso Internet |
| `qname-minimisation: yes` | ogni server vede solo le label che gli servono |
| `harden-glue`, `harden-dnssec-stripped` | scarta il glue fuori zona e le risposte a cui sono state rimosse le firme |
| `edns-buffer-size: 1232` | nessun UDP frammentato, le risposte grandi passano su TCP |
| `prefetch: yes` | i nomi più richiesti vengono aggiornati prima che la loro voce in cache scada |
| `serve-expired: yes` | quando non arriva una risposta fresca entro 1.8 secondi, viene servita l'ultima nota, fino a un giorno dopo il suo TTL |
| `private-address: ...` | le risposte che puntano agli intervalli LAN elencati vengono scartate, contro il DNS rebinding. Loopback e `100.64.0.0/10` non sono elencati |
| `auto-trust-anchor-file` | la chiave root viene mantenuta aggiornata nel volume `unbound` (RFC 5011) |
| `infra-host-ttl: 60`, `infra-keep-probing: yes`, `val-bogus-ttl: 30` | timer brevi, così Unbound si riprende in fretta dopo un avvio senza Internet |

### Avvio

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

`pihole.service` avvia le unità di entrambi i container. `pihole-unbound.service` si avvia
prima di `pihole-app.service`, ma è un'unità `Type=forking` che avvolge `podman run -d`: systemd
prosegue quando il container esiste, non quando Unbound è in ascolto. L'entrypoint esegue prima
`unbound-anchor`, fino a 20 secondi. Finché Unbound non è in ascolto su 5335, le query inoltrate
da Pi-hole falliscono.

`unbound-anchor` esce con 1 quando ha aggiornato l'anchor, il che è un successo. Un errore può
uscire con 0 e compare solo nell'output dettagliato, quindi l'entrypoint vi cerca anche `fail` o
`error`.

L'health check esegue `drill -p 5335 version.bind CH TXT @127.0.0.1` e accetta qualsiasi
`rcode`. Parte dopo 60 secondi, viene eseguito ogni 30 secondi con un timeout di 10 secondi, e
riavvia il container dopo 3 fallimenti (`--health-on-failure restart`).

### Impostare l'upstream di Pi-hole

La scelta risiede nell'ambiente del modulo come `RECURSIVE_RESOLUTION`, `True` o `False`.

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

`RECURSIVE_RESOLUTION_PREVIOUS` è l'ultimo valore che il passaggio 85 ha applicato con successo.
Il passaggio 85 lo scrive alla fine, in ogni ramo. Un'esecuzione fallita non lo modifica, quindi
il salvataggio successivo ritenta il cambio.
`configure-module/10configure_environment_vars` lo crea da `RECURSIVE_RESOLUTION` quando manca.
Un ripristino, un clone, una vecchia installazione e un salvataggio senza il campo danno valori
uguali, quindi nessuno di questi è un cambio.

`configure-module/85recursive_resolution` viene eseguito dopo il riavvio del pod. Quando nessuno
dei due valori è `True`, termina senza cambiare nulla. Altrimenti:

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

La lista predefinita è quella che lo `start.sh` dell'immagine di Pi-hole scrive quando
`dns.upstreams` è vuoto. `pihole-FTL` non ha un comando per ripristinare una chiave, quindi il
passaggio scrive la lista direttamente.

Il passaggio attende una risposta DNS, non il processo. Lo `start.sh` dell'immagine di Pi-hole
scrive i propri valori predefiniti con brevi chiamate a `pihole-FTL` prima di avviare il demone.
Quando `dns.upstreams` è vuoto, una di queste imposta i server Google. Una scrittura troppo
precoce potrebbe essere sovrascritta.

L'upstream viene scritto con `pihole-FTL --config`, non con una variabile
`FTLCONF_dns_upstreams`. Una variabile renderebbe il campo di sola lettura nell'amministrazione
web, anche con l'opzione disattivata. Il valore è memorizzato in `pihole.toml`, nel volume
`etc`, quindi sopravvive a riavvii e aggiornamenti anche senza il passaggio.

### Test

`tests/pihole.robot` verifica che:

- la porta 5335 non sia pubblicata sul nodo,
- una nuova installazione abbia l'opzione attiva, con `[ 127.0.0.1#5335 ]` come upstream e
  `dns.dnssec` a false,
- un'installazione aggiornata abbia l'opzione disattivata e conservi il proprio upstream,
- il DNS risponda di nuovo entro 120 secondi dopo un avvio senza Internet, con DNS e HTTPS in
  uscita bloccati,
- un'interruzione di oltre 3 minuti non riavvii Unbound,
- `get-health` riporti la porta 53 in uscita come `ok`, `blocked` durante un'interruzione, e
  null con l'opzione disattivata,
- durante un'interruzione, un nome con TTL scaduto risponda ancora da Unbound, e un nome negato
  resti bloccato,
- la disattivazione dell'opzione attivi `dns.dnssec` e ripristini l'upstream a
  `[ 8.8.8.8, 8.8.4.4 ]`,
- un nuovo salvataggio con l'opzione disattivata conservi `dns.dnssec` e un upstream impostato a
  mano,
- il volume `unbound` non sia nel backup.
