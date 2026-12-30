# Architettura

[English](../architecture.md) · [Français](../fr/architecture.md) · [Español](../es/architecture.md) · **Italiano** · [Deutsch](../de/architecture.md)

Come funziona ns8-pihole al suo interno. Per l'uso quotidiano del modulo, vedere la
[guida per l'amministratore](admin-guide.md).

## Rete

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

Il pod pubblica la porta 53, TCP e UDP, su ogni indirizzo del nodo. Il firewall limita chi può
raggiungerla. `bin/apply-dns-firewall` gestisce l'intero stato del firewall del modulo, e
viene eseguito da `create-module`, `configure-module` e dall'hook di aggiornamento
`18dns_any_network`:

- `DNS_ANY_NETWORK=False`, il valore predefinito: 12 rich rule nella zona predefinita accettano
  53/tcp e 53/udp da `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `100.64.0.0/10`,
  `fc00::/7` e `fe80::/10`. Il servizio pubblico con il nome dell'istanza contiene solo
  `853/tcp` quando il DNS su TLS è attivo. Altrimenti viene eliminato.
- `DNS_ANY_NETWORK=True`: il servizio pubblico contiene 53/tcp e 53/udp, più `853/tcp` con il
  DNS su TLS, e le rich rule vengono rimosse.

Lo script aggiunge le nuove regole prima di rimuovere le vecchie, così la LAN conserva la porta
53 durante un passaggio. Memorizza le porte del servizio applicate in `DNS_FW_PORTS`:
`remove-public-service` fallisce su un servizio già rimosso, quindi viene eseguito solo quando il
servizio esiste ancora. Pi-hole funziona con
`FTLCONF_dns_listeningMode=all`. L'inoltro delle porte rootless nasconde l'indirizzo del client al
container, quindi il filtro deve risiedere nel firewall del nodo.

Il core assegna una porta TCP. Il pod vi pubblica il server web di Pi-hole su `127.0.0.1`,
dietro Traefik. `configure-module` imposta la route di Traefik per `host`.

Unbound è in ascolto su `127.0.0.1:5335`. I container del pod condividono un unico network
namespace, quindi Pi-hole lo raggiunge lì, e il pod non pubblica alcuna porta per esso.

La porta 53 è il motivo di `org.nethserver.max-per-node=1`.

## Componenti

| Container | Immagine | Ruolo |
| --- | --- | --- |
| `pihole-app` | `docker.io/pihole/pihole`, tag fissato in `build-images.sh` | server DNS, liste di blocco, amministrazione web |
| `pihole-unbound` | `ghcr.io/stephdl/pihole-unbound`, costruita da Alpine in `build-images.sh` | resolver ricorsivo per Pi-hole |

### Unità systemd

`pihole.service` crea il pod e avvia `pihole-unbound.service`, poi `pihole-app.service`.
`pihole-unbound.service` si avvia solo quando la risoluzione ricorsiva è attiva:
`configure-module` lo abilita, oppure lo disabilita e lo arresta.
Il container `pihole-app` riceve:

| Impostazione | Valore |
| --- | --- |
| `FTLCONF_webserver_api_password` | la password web, da `state/password.env` |
| `FTLCONF_dns_listeningMode` | `all` |
| `TZ` | `UTC` |
| `VIRTUAL_HOST` | il nome host |
| `IPv6` | `true` |

I server upstream non sono impostati tramite una variabile. Una variabile
`FTLCONF_dns_upstreams` renderebbe il campo di sola lettura nell'amministrazione web.

### Unbound

L'immagine `pihole-unbound` è Alpine con i pacchetti `unbound` e `drill`.
`unbound/unbound.conf` e `unbound/entrypoint.sh` provengono dal repository. Prima che Unbound si
avvii, l'entrypoint:

1. copia il trust anchor DNSSEC root dell'immagine nel volume `unbound`, solo quando il volume
   non ne ha,
2. lo aggiorna con `unbound-anchor`, con un limite di 20 secondi. In caso di errore stampa
   `WARNING: trust anchor refresh failed, Unbound keeps the stored anchor` e l'avvio prosegue.

Unbound mantiene aggiornato l'anchor nel volume con `auto-trust-anchor-file`. Timer di
ritentativo brevi (`infra-host-ttl: 60`, `infra-keep-probing: yes`, `val-bogus-ttl: 30`) gli
permettono di riprendersi dopo un avvio senza Internet.

`serve-expired: yes` mantiene utilizzabile una risposta per 86400 secondi dopo il suo TTL.
Unbound prima prova a ottenerne una fresca per 1800 ms, poi invia quella vecchia con un TTL di
30 al massimo. Questi tre valori sono predefiniti di Unbound, e un test unitario li controlla.
Pi-hole ha davanti una propria cache: per un'ora dopo il TTL (`dns.cache.optimizer`),
restituisce subito la propria vecchia copia e interroga Unbound in background.

Un health check di podman chiede a Unbound la sua versione, `version.bind`, ogni 30 secondi.
Unbound risponde con un rifiuto, senza bisogno di Internet, e qualsiasi risposta è valida. Dopo 3
fallimenti podman riavvia il container (`--health-on-failure restart`). Serve per un Unbound
bloccato. Un'interruzione di rete non lo riavvia. `unbound-anchor` viene eseguito solo
all'avvio, quindi un trust anchor vecchio può richiedere un riavvio manuale.

### Risoluzione ricorsiva

Il campo `recursive_resolution` è memorizzato come `RECURSIVE_RESOLUTION` (`True` o `False`)
nell'ambiente del modulo. `create-module` lo imposta a `True`.
`update-module.d/10recursive_resolution` lo imposta a `False` quando manca, così
un'installazione aggiornata conserva i propri server upstream.

Quando è `True`, `configure-module/85recursive_resolution` attende `pihole-FTL`, poi esegue:

```sh
pihole-FTL --config dns.upstreams '["127.0.0.1#5335"]'
pihole-FTL --config dns.dnssec false
```

Rilegge entrambi i valori e fallisce se differiscono. Quando è `False` e anche l'ultimo valore
applicato era `False`, il passaggio non cambia nulla. Quando si passa da `True` a `False`,
esegue:

```sh
pihole-FTL --config dns.upstreams '["8.8.8.8", "8.8.4.4"]'
pihole-FTL --config dns.dnssec true
```

Sono i valori predefiniti di Pi-hole. Il passaggio rilegge entrambi i valori e fallisce se
differiscono.

`RECURSIVE_RESOLUTION_PREVIOUS` contiene l'ultimo valore che il passaggio ha applicato con
successo. Il passaggio lo scrive alla fine, in ogni ramo.
`configure-module/10configure_environment_vars` lo crea da `RECURSIVE_RESOLUTION` quando manca,
quindi un ripristino, un clone e una vecchia installazione non vedono alcun cambio. Un cambio
fallito viene ritentato al salvataggio successivo.
I diagrammi di una risoluzione, dell'avvio e di questo passaggio sono in
[DNS ricorsivo](recursive-dns.md).

La password web passa per `state/password.env`, non per l'ambiente del modulo, quindi non
finisce in Redis. I test lo controllano.

## File e volumi

| Percorso | Contiene |
| --- | --- |
| volume `etc` | l'intero `/etc` del container: impostazioni di Pi-hole, liste, database delle query |
| volume `unbound` | il trust anchor DNSSEC root di Unbound, non incluso nel backup |
| `state/password.env` | la password web |
| `state/environment` | host, Let's Encrypt, reindirizzamento, risoluzione ricorsiva, porte |

`pihole-app` monta il volume `etc` con `:z`. Su un nodo con SELinux, un file di lista scaricato
da Pi-hole può conservare l'etichetta privata del suo container. Il container successivo non può
leggerlo, e `pihole -g` lascia allora un database vuoto. Con `:z`, podman restituisce
l'etichetta condivisa a ogni file a ogni avvio.

## Smarthost

Prima di ogni avvio, `discover-smarthost` scrive le impostazioni dello smarthost del cluster in
`state/smarthost.env`, e l'evento `smarthost-changed` ricarica il servizio. Nessun container
legge questo file: Pi-hole non invia email. Questa parte deriva dal template del modulo.

## Backup e ripristino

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

`etc/state-include.conf` elenca il volume `etc` e `state/password.env`. Il volume `unbound` è
escluso. `restore-module` ricopia le impostazioni di host, Let's Encrypt, reindirizzamento e
risoluzione ricorsiva, poi esegue `configure-module` con la password ripristinata.
`clone-module` fa lo stesso con le impostazioni dell'origine. Legge
`DOT_ENABLED` e `DNS_ANY_NETWORK` da `environment.clone-module`, perché il core copia solo le
variabili che `create-module` non aveva già impostato sulla destinazione.

## Aggiornamento

`update-module.d/10recursive_resolution` imposta `RECURSIVE_RESOLUTION` a `False` quando manca.
Abilita poi `pihole-unbound.service` quando l'opzione è attiva, e lo disabilita quando è
disattivata. `update-module.d/18dns_any_network` imposta `DNS_ANY_NETWORK` a `False` quando
manca, poi esegue `bin/apply-dns-firewall`, quindi la porta 53 viene limitata alle reti private
senza un configure. Il core si limita a registrare nel log un hook fallito e l'aggiornamento
prosegue. Il firewall resta allora come lo ha lasciato lo script, finché il salvataggio
successivo della pagina Impostazioni non lo applica di nuovo.
Poi `update-module.d/20restart` riavvia il pod con le nuove immagini. Il riavvio avvia Unbound
solo quando è abilitato.

`update-module.d/30refill_gravity` viene eseguito dopo il riavvio. Esegue `pihole -g` quando il
database gravity non ha alcun dominio e almeno una lista di blocco è abilitata. Non tocca
un'istanza arrestata. Attende al massimo 120 secondi il container e il DNS, e `pihole -g` ha al
massimo 300 secondi. `pihole -g` esce con 0 anche quando tutti i download falliscono, quindi
l'hook rilegge il database per conoscere il risultato. Un fallimento è solo un avviso nel
journal, e l'aggiornamento prosegue.

## Azioni

| Azione | Cosa fa |
| --- | --- |
| `create-module` | attiva la risoluzione ricorsiva, apre 53/tcp e 53/udp alle reti private |
| `configure-module` | controlla l'host, scrive la password e la scelta della risoluzione ricorsiva, imposta la route, riavvia il pod, imposta l'upstream di Pi-hole quando la risoluzione ricorsiva è attiva, ripristina l'upstream e attiva il controllo DNSSEC quando si passa da attiva a disattiva |
| `get-configuration` | host, reindirizzamento, Let's Encrypt, risoluzione ricorsiva, se la porta 53 è occupata, mai la password |
| `clone-module`, `restore-module` | configurano di nuovo con le impostazioni salvate |
| `destroy-module` | rimuove la route, le rich rule della porta 53 e il servizio pubblico |
