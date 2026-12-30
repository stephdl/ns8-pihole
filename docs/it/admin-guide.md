# Guida per l'amministratore

[English](../admin-guide.md) · [Français](../fr/admin-guide.md) · [Español](../es/admin-guide.md) · **Italiano** · [Deutsch](../de/admin-guide.md)

Questa guida è per l'amministratore NS8 che gestisce il modulo. La configurazione dei
dispositivi è nella [guida per i client](client-guide.md). Il funzionamento interno del modulo è
descritto in [architettura](architecture.md).

Gli esempi usano l'istanza `pihole1`.

## Prima di installare

Pi-hole richiede la porta 53, TCP e UDP, sul nodo. Scegliere un nodo dove non sia in esecuzione
nessun altro server DNS. Un domain controller Samba, dnsmasq o un altro Pi-hole sullo stesso
nodo la occupano già. La pagina Impostazioni mostra allora **Un server DNS è in esecuzione** e
non permette di salvare.

Su un nodo può funzionare una sola istanza.

L'indirizzo del nodo deve restare invariato: ogni dispositivo interroga Pi-hole a questo
indirizzo. Assegnare al nodo un indirizzo fisso, o una prenotazione DHCP sul router.

## Installazione

```sh
add-module ghcr.io/stephdl/pihole:latest 1
```

L'output del comando restituisce il nome dell'istanza, per esempio `pihole1`.

## Impostazioni

Compilare la pagina Impostazioni, oppure eseguire `configure-module`:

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

`host`, `http2https` e `lets_encrypt` sono obbligatori. Gli altri campi sono facoltativi.

- `host`: nome host dell'amministrazione web, con almeno un punto. Non deve essere usato da
  un'altra route di Traefik.
- `http2https`: reindirizza HTTP verso HTTPS (true/false).
- `lets_encrypt`: richiede un certificato Let's Encrypt (true/false). Serve un nome pubblico che
  punti al nodo.
- `webpassword`: password dell'amministrazione web di Pi-hole. Obbligatoria la prima volta. In
  seguito ometterla per conservare quella attuale. La pagina Impostazioni richiede almeno 8
  caratteri, con lettere minuscole e maiuscole, un numero e un simbolo, e la chiede due volte.
  Dopo la prima volta, attivare **Cambia la password dell'amministrazione web** per impostarne
  una nuova.
- `recursive_resolution`: risolve i nomi con il resolver Unbound del modulo (true/false).
  Ometterlo per conservare la scelta attuale. Vedere [Server DNS upstream](#server-dns-upstream).
- `dot_enabled`: risponde al DNS su TLS sulla porta 853 (true/false). Richiede `lets_encrypt`
  a true, o un certificato caricato in Traefik per `host`. Ometterlo per conservare la scelta
  attuale. Vedere [DNS su TLS](#dns-su-tls).
- `dns_any_network`: risponde al DNS sulla porta 53 da qualsiasi rete, come resolver pubblico
  (true/false). Disattivato per impostazione predefinita: solo le reti private possono
  interrogare la porta 53. Ometterlo per conservare la scelta attuale. Vedere
  [Sicurezza della porta 53](#sicurezza-della-porta-53).

Il salvataggio riavvia Pi-hole. Le risposte DNS si interrompono per alcuni secondi.

Leggere le impostazioni con:

```sh
api-cli run module/pihole1/get-configuration
```

La password web non viene mai restituita.

## Pagina di stato

La scheda dello stato di salute nella pagina Stato mostra lo stato di Pi-hole, Unbound e del
pod, la modalità upstream e se la porta 53 è in ascolto. Un avviso compare in alto quando Unbound
non è in esecuzione o non è integro. Integro significa che Unbound risponde, non che Internet sia
raggiungibile.

**DNS in uscita (porta 53)** indica se Unbound può raggiungere Internet. **Internet bloccato**
significa che nessun root server risponde sulla porta 53, né in UDP né in TCP. La pagina impiega
allora circa 12 secondi per mostrare lo stato di salute, e nulla viene riavviato. Ricaricare la
pagina dopo l'interruzione.

Con la risoluzione ricorsiva disattivata, Unbound non è in esecuzione e risulta disabilitato, e la
porta 53 in uscita non viene controllata. Leggere gli stessi dati con:

```sh
api-cli run module/pihole1/get-health --data '{}'
```

## L'amministrazione web

Aprire `https://pihole.example.org/admin`, oppure il pulsante **Apri pihole** della pagina Stato,
e accedere con la password. Lì si imposta tutto ciò che riguarda il filtraggio: le liste di
blocco, i domini consentiti e negati, i server DNS upstream, i record DNS locali e il registro
delle query.

## Server DNS upstream

Pi-hole inoltra i nomi consentiti ai server DNS upstream. L'opzione **Risoluzione ricorsiva**
della pagina Impostazioni li sceglie. I dettagli sono in [DNS ricorsivo](recursive-dns.md).

### Risoluzione ricorsiva attivata

Il modulo esegue Unbound, un resolver ricorsivo, nello stesso pod di Pi-hole. Unbound interroga
direttamente i root server e i server di ciascun dominio. Nessun resolver pubblico vede le query,
e non c'è alcun ripiego su uno di essi. Unbound è in ascolto solo su `127.0.0.1:5335` all'interno
del pod. Nessuna nuova porta viene aperta sul nodo.

Quando si salva la pagina Impostazioni con l'opzione attiva, il modulo imposta l'upstream di
Pi-hole a `127.0.0.1#5335` e disattiva il controllo DNSSEC di Pi-hole. Unbound controlla già
DNSSEC.

**Ogni salvataggio con l'opzione attiva sovrascrive i server upstream.** Se sono stati modificati
nell'amministrazione web, **Settings > DNS** (Impostazioni > DNS), il salvataggio successivo
della pagina Impostazioni ripristina `127.0.0.1#5335`. Per conservare i propri server upstream,
disattivare l'opzione, poi impostarli nell'amministrazione web.

In una nuova installazione l'opzione è attiva.

Unbound deve raggiungere Internet sulla porta 53, UDP e TCP. Se il nodo si avvia senza Internet,
Unbound registra un avviso e parte con il trust anchor di cui già dispone. Resta in esecuzione
durante l'interruzione, e la risoluzione riprende da sola, di solito entro 30 secondi dal
ripristino del collegamento.

Durante un'interruzione, i nomi ancora in cache continuano a ricevere risposta fino a un giorno.
Una risposta vecchia può anche nascondere un dominio con DNSSEC non funzionante:
[svuotare il suo nome](recursive-dns.md#verificare) per vedere l'errore.

Verificare con:

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 . SOA @127.0.0.1
```

La risposta mostra `rcode: NOERROR` quando Unbound risolve.

### Risoluzione ricorsiva disattivata

Unbound non è in esecuzione. Quando si passa l'opzione da attiva a disattiva, il modulo arresta
Unbound, attiva il controllo DNSSEC di Pi-hole e riporta i server upstream al valore predefinito
di Pi-hole, i server Google `8.8.8.8` e `8.8.4.4`.
Dopo il salvataggio, impostare i propri server nell'amministrazione web, **Settings > DNS**.

Un salvataggio con l'opzione già disattivata non cambia nulla. I server upstream e la scelta
DNSSEC impostati nell'amministrazione web vengono conservati anche dopo salvataggi, riavvii e
aggiornamenti.

I server Google sono il ripiego dell'immagine upstream, `docker-pi-hole`. Al passaggio il modulo
scrive la stessa lista, così Pi-hole continua a rispondere.

Un'installazione aggiornata da una versione senza questa opzione conserva i propri server
upstream, e l'opzione è disattivata. Attivarla nella pagina Impostazioni quando lo si desidera.

## DNS su TLS

L'opzione **DNS su TLS** della pagina Impostazioni risponde alle query DNS cifrate sulla porta
853, TCP. La possono usare Android Private DNS e altri client DoT. In una nuova installazione
l'opzione è disattivata, e la porta 853 resta chiusa.

I client DoT controllano il certificato, che quindi deve essere attendibile. Attivare **Let's
Encrypt**, oppure caricare un certificato per il nome host in **Impostazioni > Certificati TLS**
del cluster admin.
Un certificato caricato copre il nome host quando uno dei suoi nomi è il nome host stesso, o il
wildcard del dominio padre: `*.example.org` copre
`pihole.example.org`. In mancanza di entrambi, il modulo rifiuta `dot_enabled` a true con
l'errore di validazione `dot_requires_certificate`. `get-configuration` restituisce
`custom_certificate: true` quando un certificato caricato copre il nome host salvato.

La porta 853 presenta il certificato del nome host della pagina Impostazioni, lo stesso
dell'amministrazione web. Puntare i client DoT a questo nome. Quando Traefik rinnova o
sostituisce il certificato, la porta 853 si adegua.

Quando l'opzione è attiva, il modulo apre 853/tcp nel firewall del nodo a tutte le reti.
Disattivarla per chiuderla. L'opzione della porta 53 descritta in
[Sicurezza della porta 53](#sicurezza-della-porta-53) non modifica la porta 853.

### Chi può raggiungere la porta 853

La porta 853 è aperta a qualsiasi origine per scelta progettuale. DoT funziona su TCP e TLS,
quindi l'indirizzo di origine non può essere falsificato e non c'è amplificazione, a differenza
del DNS in chiaro sulla porta 53. Ma chiunque raggiunga la porta 853 può interrogare Pi-hole.
Inoltre tutti i client DoT condividono un unico limite di frequenza, perché risultano tutti come
`127.0.0.1` (`dns.rateLimit`, 1000 query ogni 60 secondi per impostazione predefinita). Un solo
client molto attivo o ostile può far rifiutare tutti i dispositivi DoT. Se il DoT serve solo a
reti note, limitare gli indirizzi di origine nel firewall del provider o del router. Un limite
per IP è previsto separatamente.

Un piccolo proxy TLS nel pod riceve le query DoT e le passa a Pi-hole, quindi le liste di blocco
continuano a valere. Pi-hole vede ogni query DoT arrivare da `127.0.0.1`:

- Il registro delle query mostra `127.0.0.1` come client per ogni query DoT.
- I gruppi per client non si applicano ai client DoT. Ricevono il gruppo predefinito.
- Tutte le query DoT condividono un unico contatore del limite di frequenza. Per impostazione
  predefinita Pi-hole consente 1000 query ogni 60 secondi per client (`dns.rateLimit`). Con molti
  dispositivi DoT, aumentarlo nell'amministrazione web,
  **Settings > All settings > DNS** (Impostazioni > Tutte le impostazioni > DNS).

Se un altro processo occupa già la porta 853 sul nodo, la pagina Impostazioni mostra un avviso e
il salvataggio fallisce con l'errore di validazione `dot_port_in_use`. In questo caso
`get-configuration` restituisce `dot_port_bound: true`. Individuare il processo con
`ss -ltnp 'sport = :853'`, arrestarlo, poi salvare di nuovo. Nel frattempo Pi-hole continua a
funzionare sulla porta 53.

## Nessun DHCP da Pi-hole

Il modulo non permette a Pi-hole di assegnare indirizzi. Il suo server DHCP richiede diritti che
un container rootless non ha, e il modulo non pubblica alcuna porta DHCP. Mantenere il server
DHCP del router, e fargli indicare l'indirizzo del nodo come server DNS. I passaggi sono nella
[guida per i client](client-guide.md#il-router).

## Sicurezza della porta 53

```mermaid
flowchart LR
    L["Private networks"] -- "53" --> N["NS8 node<br/>port 53"]
    I["Internet"] -- "53" --> F{"Answer DNS on port 53<br/>from any network"}
    F -- "off (default)" --> X["dropped by the<br/>node firewall"]
    F -. "on" .-> N
```

Per impostazione predefinita il firewall del nodo accetta la porta 53, TCP e UDP, solo dalle
reti private:

- IPv4: `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16` e `100.64.0.0/10` (carrier-grade NAT,
  Tailscale).
- IPv6: `fc00::/7` (unique local) e `fe80::/10` (link local).

Il modulo aggiunge una rich rule del firewall per ogni rete e protocollo, 12 regole in tutto,
nella zona predefinita. Controllarle con `firewall-cmd --list-rich-rules`. Una query da
qualsiasi altro indirizzo non riceve risposta, quindi un nodo con indirizzo pubblico non è un
resolver aperto.

L'opzione **Rispondi al DNS sulla porta 53 da qualsiasi rete** della pagina Impostazioni,
`dns_any_network` in `configure-module`, apre la porta 53 a ogni indirizzo. Il modulo inserisce
allora 53/tcp e 53/udp nel proprio servizio pubblico, che ha il nome dell'istanza, e rimuove le
rich rule. Pi-hole diventa un resolver pubblico. Un resolver aperto viene sfruttato per attacchi
contro altre persone. Attivarla solo quando i client sono al di fuori di queste reti, per esempio
una LAN con indirizzi pubblici, e bloccare la porta 53 da Internet nel firewall del provider.
Queste regole non coprono la porta 853, che ha una propria opzione e una propria esposizione.
Vedere [Chi può raggiungere la porta 853](#chi-può-raggiungere-la-porta-853).

Ogni salvataggio della pagina Impostazioni applica di nuovo le regole. Quando l'opzione è
disattivata e il DNS su TLS è disattivato, al servizio pubblico del modulo non resta alcuna
porta e il modulo lo elimina: `firewall-cmd --info-service=pihole1` allora fallisce. Le regole
esistono solo nella zona predefinita. Un'interfaccia in un'altra zona personalizzata non le
riceve.

## Backup, ripristino e clonazione

Il backup contiene il volume `etc`, con l'intera configurazione di Pi-hole e il suo database, e
la password web. Le impostazioni del modulo sono incluse. Il volume `unbound` non è nel backup:
contiene solo il trust anchor DNSSEC, che Unbound ricostruisce.

Un ripristino esegue di nuovo `configure-module` con le scelte salvate di host,
reindirizzamento, risoluzione ricorsiva, DNS su TLS e porta 53, e la password salvata. Un
backup eseguito prima dell'opzione di risoluzione ricorsiva viene ripristinato con l'opzione
disattivata. Un backup eseguito prima dell'opzione della porta 53 viene ripristinato con la
porta 53 limitata alle reti private. Un clone conserva le scelte di host, reindirizzamento, DNS
su TLS e porta 53 dell'origine, e la sua password. Il nodo di destinazione deve avere la porta
53 libera.

Un ripristino, una clonazione e uno spostamento disattivano Let's Encrypt, perché il DNS
potrebbe puntare ancora al vecchio nodo. Riattivarlo nelle Impostazioni quando il nome host
punta a quello nuovo. Anche DNS su TLS viene disattivato se usava quel certificato.

## Aggiornamento

Un aggiornamento riavvia Pi-hole e Unbound con le nuove immagini. Il tag dell'immagine di
Pi-hole, la base Alpine e la versione di Unbound sono fissati in `build-images.sh` e Renovate li
segue.

L'aggiornamento alla versione con l'opzione della porta 53 limita la porta 53 alle reti private,
senza salvare la pagina Impostazioni. Un Pi-hole che rispondeva a client al di fuori di queste
reti smette di rispondere loro. Attivare **Rispondi al DNS sulla porta 53 da qualsiasi rete**
per riaprirla.

Se le liste di blocco sono abilitate ma a Pi-hole non resta alcun dominio bloccato,
l'aggiornamento scarica di nuovo le liste. Questo può aggiungere alcuni minuti
all'aggiornamento. In caso di errore, l'aggiornamento riesce comunque e il journal del nodo
riporta un avviso. Scaricare allora le liste a mano:

```sh
runagent -m pihole1 podman exec pihole-app pihole -g
```

## Disinstallazione

```sh
remove-module --no-preserve pihole1
```

Il modulo chiude la porta 53, rimuove le proprie regole del firewall e la propria route. Puntare
prima i dispositivi a un altro server DNS, altrimenti perdono la risoluzione dei nomi.

## Risoluzione dei problemi

Verificare che Pi-hole risponda, da un computer della LAN. Sostituire `192.168.1.10` con
l'indirizzo del nodo:

```sh
nslookup example.org 192.168.1.10
nslookup adservice.google.com 192.168.1.10
```

Il primo comando restituisce un indirizzo reale. Il secondo restituisce `0.0.0.0` se il nome è
in una lista di blocco.

Mostrare l'ambiente del modulo:

```sh
runagent -m pihole1 env
```

Mostrare i container, poi aprire una shell in Pi-hole:

```sh
runagent -m pihole1 podman ps
runagent -m pihole1 podman exec -ti pihole-app sh
```

Seguire tutti i log dell'istanza come root:

```sh
journalctl _UID=$(id -u pihole1) -f
```

Ogni container scrive i log con il proprio nome. Per esempio, solo i log di Unbound:

```sh
journalctl -t pihole-unbound -f
```

La pagina Impostazioni mostra **Un server DNS è in esecuzione**: un altro servizio occupa la
porta 53 sul nodo. Rimuoverlo, oppure installare Pi-hole su un altro nodo.

I dispositivi vedono ancora la pubblicità: non usano Pi-hole. Controllare il loro server DNS con
la [guida per i client](client-guide.md#verificare-che-funzioni).
