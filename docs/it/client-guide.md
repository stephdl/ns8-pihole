# Guida per i client

[English](../client-guide.md) · [Français](../fr/client-guide.md) · [Español](../es/client-guide.md) · **Italiano** · [Deutsch](../de/client-guide.md)

Questa guida è per chi configura la rete e i dispositivi: il router, i computer e i telefoni.
L'amministratore di NS8 fornisce l'indirizzo del nodo che esegue Pi-hole. Gli esempi usano
`192.168.1.10`.

## Come un dispositivo usa Pi-hole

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

Un dispositivo chiede al proprio server DNS l'indirizzo di ogni nome. Se quel server è Pi-hole,
risponde `0.0.0.0` per i nomi nelle sue liste di blocco. La pubblicità non viene mai caricata.

## Il router

Il modo migliore è impostare Pi-hole una sola volta nel router. Ogni dispositivo lo riceve
allora insieme al proprio indirizzo, senza nulla da modificare sul dispositivo.

1. Aprire la pagina di amministrazione del router, spesso a `http://192.168.1.1`.
2. Trovare le impostazioni DHCP o LAN.
3. Impostare il primo server DNS a `192.168.1.10`. Lasciare vuoto il secondo. Un dispositivo può
   usare uno qualsiasi dei due, e un secondo server pubblico farebbe rientrare la pubblicità.
4. Salvare. I dispositivi ricevono il nuovo server DNS quando rinnovano l'indirizzo. Per
   applicarlo subito, disconnetterli e riconnetterli, oppure riavviarli.

Alcuni router dei provider Internet non permettono di cambiare il server DNS che distribuiscono.
In tal caso impostarlo su ogni dispositivo, come indicato sotto, oppure chiedere al provider.

## Un singolo dispositivo a mano

Usare questo metodo per un solo dispositivo, o quando il router non può essere modificato.

### Windows

1. Aprire **Settings > Network & Internet** (Impostazioni > Rete e Internet), poi la connessione
   Wi-Fi o Ethernet.
2. Accanto a **DNS server assignment** (assegnazione server DNS), scegliere **Edit** (Modifica),
   poi **Manual** (Manuale).
3. Attivare **IPv4**, impostare **Preferred DNS** (DNS preferito) a `192.168.1.10` e salvare.

Da PowerShell come amministratore, la stessa operazione per la scheda `Ethernet`:

```powershell
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses 192.168.1.10
```

### Linux con NetworkManager

Sostituire `"Wired connection 1"` con il nome della propria connessione, ricavato da
`nmcli connection show`:

```sh
nmcli connection modify "Wired connection 1" ipv4.dns 192.168.1.10 ipv4.ignore-auto-dns yes
nmcli connection up "Wired connection 1"
```

Nelle impostazioni grafiche, la stessa opzione è nella scheda IPv4: disattivare **Automatic**
(Automatico) accanto a DNS e digitare l'indirizzo.

### Linux con systemd-resolved, senza NetworkManager

Impostare il server in `/etc/systemd/resolved.conf`:

```ini
[Resolve]
DNS=192.168.1.10
```

Riavviare poi il resolver:

```sh
sudo systemctl restart systemd-resolved
```

### macOS

1. Aprire **System Settings > Network** (Impostazioni di Sistema > Rete), poi la connessione,
   quindi **Details** (Dettagli).
2. Aprire **DNS**, rimuovere i server elencati, aggiungere `192.168.1.10` e fare clic su **OK**.

### IPv6

Se la rete assegna indirizzi IPv6, il router può distribuire anche un server DNS IPv6. I
dispositivi possono allora interrogare quello invece di Pi-hole. Disattivare il server DNS IPv6
del router, oppure impostarlo all'indirizzo IPv6 del nodo.

## DNS su TLS

Usare il DNS su TLS (DoT) per i dispositivi che escono dalla rete locale, come i telefoni con i
dati mobili o i portatili su altre reti. Le query sono cifrate e raggiungono Pi-hole sulla
porta 853. L'amministratore deve prima attivarlo. Vedere
[DNS su TLS](admin-guide.md#dns-su-tls) nella guida per l'amministratore.

Il client deve usare il nome host del modulo, per esempio `pihole.example.org`. È il nome che il
dispositivo confronta con il certificato. Su Linux, `resolved.conf` richiede l'indirizzo IP
seguito da `#` e dal nome host, perché `DNS=` accetta solo indirizzi.

La porta 853 è aperta a qualsiasi origine, e tutti i dispositivi DoT condividono un unico limite
di frequenza. Un solo client molto attivo o ostile può far rifiutare tutti i dispositivi DoT.
Vedere [Chi può raggiungere la porta 853](admin-guide.md#chi-può-raggiungere-la-porta-853).

### Android

Android 9 e successivi hanno il DNS privato. Aprire le impostazioni di rete, trovare
**Private DNS** (DNS privato), scegliere **Private DNS provider hostname** (nome host del
provider DNS privato) e digitare il nome host. I nomi dei menu cambiano da un produttore
all'altro. Su molti telefoni si trova in **Settings > Network and internet** (Impostazioni >
Rete e Internet).

La modalità con nome host è rigida. Se il server non è raggiungibile o il certificato non è
valido, il telefono resta senza DNS su qualsiasi rete. Il nome host richiede un record DNS
pubblico, in modo da essere risolto con i dati mobili. Se i nomi non vengono più risolti,
riportare Private DNS su **Automatic** (Automatico).

### iOS e macOS

Serve iOS 14 o macOS 11 o successivi. Non esiste una semplice impostazione per DoT. Usare un
profilo di configurazione con un payload di impostazioni DNS. Salvare il seguente contenuto come
`pihole.mobileconfig`, e sostituire il nome host e gli UUID:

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

Inviare il file al dispositivo. Su iOS, dopo il download, completare l'installazione in
**Settings > General > VPN & Device Management** (Impostazioni > Generali > VPN e gestione
dispositivi). Attivare poi l'impostazione DNS in
**Settings > General > VPN & Device Management > DNS**. Su macOS, aprire il file, poi
installarlo dalle impostazioni dei profili in **System Settings** (Impostazioni di Sistema).

### Linux con systemd-resolved

In `/etc/systemd/resolved.conf`, o in un file drop-in, impostare l'indirizzo e, dopo il `#`, il
nome host:

```ini
[Resolve]
DNS=203.0.113.10#pihole.example.org
DNSOverTLS=yes
```

Riavviare poi il resolver:

```sh
sudo systemctl restart systemd-resolved
```

Al di fuori della rete locale, l'indirizzo deve essere quello pubblico del nodo. Un portatile
che si sposta tra la LAN e l'esterno con l'indirizzo pubblico impostato richiede sulla LAN un
router con NAT loopback (hairpin NAT), altrimenti il DNS non funziona in ufficio. Un'altra
possibilità è impostare DoT per singolo collegamento, per esempio nelle impostazioni della
connessione di NetworkManager, invece che nel `resolved.conf` globale.

### Windows

Windows 11 supporta DoT solo nelle build recenti, e il supporto non è stabile tra le versioni.
Non farvi affidamento. Per i computer Windows usare un altro dispositivo o il router.

### Verificare il DNS su TLS

Interrogare un nome con uno strumento che parli DoT. `kdig` è incluso nel pacchetto
`knot-dnsutils`:

```sh
kdig +tls-ca +tls-hostname=pihole.example.org @pihole.example.org example.com
```

Si ottiene una risposta. Il comando fallisce se il certificato è autofirmato o non corrisponde
al nome, che è ciò che controllano anche i telefoni. La query compare nel **Query Log** (registro
delle query) dell'amministrazione web di Pi-hole, con il client
`127.0.0.1` per ogni dispositivo DoT, e tutti condividono un unico limite di frequenza. Vedere
[Chi può raggiungere la porta 853](admin-guide.md#chi-può-raggiungere-la-porta-853) nella guida per
l'amministratore.

## Verificare che funzioni

Dal dispositivo, interrogare un nome che Pi-hole blocca:

```sh
nslookup adservice.google.com
```

La risposta deve arrivare da `192.168.1.10`, la riga del server in alto, e restituire
`0.0.0.0`. Un indirizzo reale significa che il dispositivo non usa Pi-hole, o che il nome non è
in una lista di blocco.

La query compare anche nel **Query Log** dell'amministrazione web di Pi-hole, con l'indirizzo
del dispositivo.

I browser possono aggirare Pi-hole con un proprio DNS sicuro, spesso chiamato DNS over HTTPS.
Disattivarlo nelle impostazioni sulla privacy del browser, altrimenti la pubblicità ricompare
solo in quel browser.

## Un sito è bloccato per errore

A volte una lista di blocco contiene un nome che serve a un sito, e il sito non funziona più.

1. Nell'amministrazione web di Pi-hole, aprire il **Query Log**.
2. Trovare i nomi bloccati del proprio dispositivo nel momento del problema.
3. Fare clic su **Allow** (Consenti) accanto al nome. Il sito funziona di nuovo alla query
   successiva.

Solo un amministratore di Pi-hole può farlo. Gli utenti senza password si rivolgono a lui,
indicando il nome del sito e l'orario.

Per verificare se il dispositivo ha ancora la vecchia risposta in cache, svuotarla:

```sh
ipconfig /flushdns                  # Windows
resolvectl flush-caches             # Linux
sudo dscacheutil -flushcache        # macOS
```
