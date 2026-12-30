# ns8-pihole

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md) · **Italiano** · [Deutsch](README.de.md)

[Pi-hole](https://pi-hole.net) per [NethServer 8](https://github.com/NethServer/ns8-core).
Pi-hole risponde alle query DNS della rete e blocca i nomi dei server noti di pubblicità e
tracciamento. Ogni dispositivo che lo usa come server DNS è protetto, senza installare nulla
sul dispositivo.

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

Il modulo non assegna indirizzi. Il router, o il server DHCP della rete, deve indicare ai
dispositivi l'indirizzo del nodo NS8 come server DNS. Senza questo, nessun dispositivo usa Pi-hole.

## Documentazione

- [Guida per l'amministratore](docs/it/admin-guide.md): per l'amministratore NS8. Installazione,
  impostazioni, DNS upstream, DNS su TLS, sicurezza della porta 53, backup, risoluzione dei
  problemi.
- [Guida per i client](docs/it/client-guide.md): per chi configura i dispositivi. Puntare il
  router o un computer a Pi-hole, usare il DNS su TLS su telefoni e portatili, verificare che
  funzioni, e cosa fare quando un sito è bloccato.
- [Architettura](docs/it/architecture.md): container, porte, file, backup e azioni.
- [DNS ricorsivo](docs/it/recursive-dns.md): cosa fa Pi-hole con Unbound, per i dispositivi,
  l'amministratore e il codice.

## Avvio rapido

Il modulo richiede NethServer 8 con core 3.20.1 o successivo.

```sh
add-module ghcr.io/stephdl/pihole:latest 1
```

L'output del comando restituisce il nome dell'istanza, per esempio `pihole1`. Compilare poi la
pagina Impostazioni, oppure:

```sh
api-cli run module/pihole1/configure-module --data '{"host": "pihole.example.org", "http2https": true, "lets_encrypt": false, "webpassword": "Choose,a-Pass1"}'
```

Aprire `https://pihole.example.org/admin` e accedere con la password. Impostare poi nel router
l'indirizzo del nodo come server DNS. Vedere la [guida per i client](docs/it/client-guide.md).

## Limiti noti

- Un'istanza per nodo: occupa la porta 53.
- Non può avviarsi su un nodo dove un altro server DNS usa già la porta 53, come Samba.
- Il server DHCP di Pi-hole non può funzionare. Un altro server DHCP deve indicare Pi-hole come
  server DNS.
- Per impostazione predefinita la porta 53 risponde solo alle reti private (10.0.0.0/8,
  172.16.0.0/12, 192.168.0.0/16, 100.64.0.0/10, fc00::/7, fe80::/10). L'opzione **Rispondi al
  DNS sulla porta 53 da qualsiasi rete** rende Pi-hole un resolver pubblico: in questo caso
  bloccare la porta 53 sul router o sul firewall del provider.

## Test

I test Robot Framework in [tests/](tests/) installano il modulo, lo configurano, controllano la
pagina di accesso, la risposta DNS sulla porta 53, i servizi, che la password non venga mai
riletta e che una configurazione senza password la conservi. La CI li esegue in una macchina
virtuale QEMU dopo ogni build dell'immagine. I casi UI vengono eseguiti su richiesta, o quando
Renovate modifica la UI.

Il runner si trova in `ns8-github-actions`. Installarlo una volta:

```sh
curl -o /tmp/run-ns8-tests https://raw.githubusercontent.com/NethServer/ns8-github-actions/v1/scripts/test-module.sh
install -m 0755 -Z /tmp/run-ns8-tests ~/.local/bin
```

Poi, da questa directory:

```sh
run-ns8-tests <leader address> ghcr.io/stephdl/pihole:latest
```

Aggiungere `RUN_UI_TESTS=true` per eseguire anche i casi con tag `ui`.

I test unitari del codice del modulo si trovano in [tests/unit/](tests/unit/). Richiedono solo
podman e girano su Python 3.11 e 3.13, le versioni del core NS8. La CI li esegue prima di ogni
build dell'immagine. `tests/unit/run.sh unbound` controlla `unbound/unbound.conf` con la
versione di Unbound dell'immagine.

```sh
tests/unit/run.sh
```

## Traduzioni

La UI è tradotta in inglese, francese, italiano, tedesco, spagnolo, portoghese, portoghese
brasiliano, basco e arabo, in `ui/public/i18n/<lang>/translation.json`. Questo README e le
pagine di `docs/` sono tradotti in francese, spagnolo, italiano e tedesco, in
`README.<lang>.md` e `docs/<lang>/`.
