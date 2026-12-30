# DNS récursif

[English](../recursive-dns.md) · **Français** · [Español](../es/recursive-dns.md) · [Italiano](../it/recursive-dns.md) · [Deutsch](../de/recursive-dns.md)

Ce que Pi-hole fait avec l'option **Résolution récursive**. La page comporte trois parties, une
par lecteur :

- [Pour les appareils](#pour-les-appareils) : la personne qui configure le réseau et l'utilise.
- [Pour l'administrateur](#pour-ladministrateur) : la personne qui exploite le module sur NS8.
- [À l'intérieur du module](#à-lintérieur-du-module) : la personne qui lit ou modifie le code.

Les exemples utilisent l'instance `pihole1` et l'adresse de nœud `192.168.1.10`.

## Pour les appareils

Pi-hole ne connaît pas l'adresse de tous les noms d'Internet. Pour chaque nom qu'il ne bloque pas,
il interroge un autre serveur. Quand la résolution récursive est activée, ce serveur est Unbound,
un résolveur qui fonctionne à côté de Pi-hole sur le même nœud. Unbound trouve lui-même la
réponse, auprès des serveurs qui détiennent chaque domaine. Aucun résolveur public, comme Google
ou Cloudflare, ne voit les noms que vos appareils demandent.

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

Rien ne change sur les appareils. Ils gardent `192.168.1.10` comme serveur DNS, et les noms
bloqués répondent toujours `0.0.0.0`. La configuration du routeur et des appareils est décrite
dans le [guide des clients](client-guide.md).

Vous pouvez remarquer deux choses :

- La première visite d'un site que personne sur le réseau n'a visité peut prendre une fraction de
  seconde de plus. Unbound doit interroger plusieurs serveurs. Les visites suivantes viennent de
  son cache.
- Unbound vérifie les signatures des domaines qui signent leur DNS, un mécanisme appelé DNSSEC. Quand une
  signature est fausse, le nom n'est pas résolu, alors qu'il peut fonctionner sur un autre réseau.
  L'appareil affiche une erreur du type « serveur introuvable ». Indiquez à l'administrateur le
  nom et l'heure. Une ancienne réponse peut masquer le problème pendant un jour au maximum.

## Pour l'administrateur

### Ce que change l'option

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

Quand l'option est activée, Pi-hole envoie à Unbound, et uniquement à Unbound, chaque nom qu'il ne
bloque pas et ne connaît pas. Il n'y a pas de repli vers un résolveur public. Si Unbound ne peut
pas résoudre, les appareils reçoivent la dernière réponse connue pendant un jour au maximum, ou
aucune réponse.

Quand l'option est désactivée, Pi-hole utilise les serveurs amont définis dans l'administration
web, **Settings > DNS** (Paramètres > DNS). Le passage d'activée à désactivée les réinitialise et
active la vérification DNSSEC de Pi-hole, voir ci-dessous. Un enregistrement ultérieur avec
l'option désactivée n'y touche pas.

Une nouvelle installation a l'option activée. Une installation mise à jour depuis une version sans
l'option l'a désactivée, elle conserve donc ses serveurs amont.

### L'activer ou la désactiver

Dans la page Paramètres, basculez **Résolution récursive** et enregistrez. Ou :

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

L'enregistrement redémarre Pi-hole et Unbound. Les réponses DNS s'interrompent pendant quelques
secondes.

```mermaid
flowchart TD
    S["Save the Settings page"] --> Q{"Recursive resolution?"}
    Q -- "on" --> W["upstream set to 127.0.0.1#35;5335<br/>Pi-hole DNSSEC check off"]
    Q -- "off, was on" --> B["upstream reset to 8.8.8.8, 8.8.4.4<br/>Pi-hole DNSSEC check on"]
    Q -- "off, was off" --> K["upstream servers and DNSSEC<br/>left as set in the web admin"]
    W --> E["an upstream changed in the web admin<br/>is replaced at the next save"]
```

**Chaque enregistrement avec l'option activée remplace les serveurs amont.** Si vous définissez
vos propres serveurs dans l'administration web pendant que l'option est activée, le prochain
enregistrement de la page Paramètres remet Unbound. Pour conserver vos propres serveurs,
désactivez l'option, puis définissez-les dans l'administration web.

Quand il active l'option, le module désactive la vérification DNSSEC de Pi-hole. Unbound s'en
charge, et une seconde vérification ne ferait que coûter du temps.

Quand il fait passer l'option d'activée à désactivée, le module réactive la vérification DNSSEC de
Pi-hole, car Unbound ne la fait plus pour Pi-hole. Il réinitialise aussi les serveurs amont à la
valeur par défaut de Pi-hole, `8.8.8.8` et `8.8.4.4`. Le module arrête Unbound, un serveur amont
laissé à `127.0.0.1#5335` n'obtiendrait donc aucune réponse.

**Désactiver l'option remplace vos serveurs amont par la valeur par défaut de Pi-hole.**
Définissez vos propres serveurs dans l'administration web, **Settings > DNS**, après
l'enregistrement. Un enregistrement avec l'option déjà désactivée ne change rien.

### Ce dont le nœud a besoin

Unbound communique avec les serveurs DNS d'Internet depuis le nœud. Le nœud doit atteindre
n'importe quelle adresse sur le port 53, UDP et TCP, en IPv4. Unbound n'utilise pas IPv6 pour les
atteindre. TCP est nécessaire pour les grandes réponses, qu'Unbound n'envoie pas en UDP pour
éviter les paquets fragmentés.

Aucun nouveau port n'est ouvert sur le nœud. Unbound écoute uniquement sur `127.0.0.1:5335`, à
l'intérieur du pod de Pi-hole.

### Vie privée, et ce que cela ne cache pas

Aucune entreprise ne voit plus à elle seule toutes vos requêtes. Mais Unbound les envoie en clair
sur le port 53. Votre fournisseur d'accès à Internet peut toujours les lire, et chaque serveur
voit la partie du nom qui lui appartient. Unbound n'envoie que la partie dont chaque serveur a
besoin : les serveurs racine voient `.org`, pas `www.example.org`.

### Noms qui pointent vers des adresses privées

Unbound écarte les réponses de domaines Internet qui pointent vers une adresse des plages LAN
`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `169.254.0.0/16`, `fd00::/8` et `fe80::/10`. Cela
protège contre une attaque appelée DNS rebinding. Les autres plages, comme `127.0.0.0/8` ou
`100.64.0.0/10`, ne sont pas dans la liste et passent. Si l'un de vos domaines publics pointe
volontairement vers une adresse du LAN, définissez-le comme enregistrement DNS local dans
l'administration web de Pi-hole, **Settings > Local DNS Records** (Paramètres > Enregistrements
DNS locaux). Pi-hole répond lui-même à ses enregistrements locaux, avant d'interroger Unbound.

### Démarrage sans Internet

Quand le nœud démarre sans Internet, Unbound journalise
`WARNING: trust anchor refresh failed, Unbound keeps the stored anchor` et démarre quand même. Il
continue de fonctionner pendant la panne. Pi-hole répond toujours aux noms bloqués et à ses
enregistrements locaux. La résolution revient toute seule, généralement dans les 30 secondes après
le retour de la connexion.

Un contrôle de santé demande à Unbound sa version toutes les 30 secondes, ce qui ne nécessite pas
Internet. Il ne redémarre Unbound que lorsque celui-ci est figé.

`unbound-anchor` ne s'exécute qu'au démarrage. Si des noms échouent encore longtemps après le
retour de la connexion, redémarrez Unbound :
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

### Panne d'Internet

Quand Internet tombe, les noms encore en cache continuent de répondre pendant un jour au maximum
après leur TTL. La première réponse peut prendre 2 secondes. Les noms que personne n'avait
demandés auparavant ne sont pas résolus. Les noms bloqués restent bloqués. Un redémarrage vide le
cache. Quand la connexion revient, il peut falloir environ 30 secondes pour qu'une réponse fraîche
remplace l'ancienne. La page Statut affiche **Internet bloqué** pendant la panne.

### Le vérifier

Interrogez Unbound directement :

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 . SOA @127.0.0.1
```

La réponse affiche `rcode: NOERROR`. Vérifiez le serveur amont de Pi-hole :

```sh
runagent -m pihole1 podman exec --user pihole pihole-app pihole-FTL --config dns.upstreams
```

La réponse est `[ 127.0.0.1#5335 ]` tant que l'option est activée.

Affichez la santé d'Unbound et ses journaux :

```sh
runagent -m pihole1 podman ps
journalctl -t pihole-unbound -f
```

Une ancienne réponse peut masquer un DNSSEC cassé pendant un jour au maximum. Retirez d'abord le nom
du cache, voir ci-dessous.

Un nom échoue sur Pi-hole mais fonctionne sur un résolveur public : vérifiez si son DNSSEC est
cassé.

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 example.org @127.0.0.1
```

`rcode: SERVFAIL` ici, et une réponse d'un résolveur public, signifient qu'Unbound rejette la
signature. Le propriétaire du domaine doit la corriger. En attendant, désactivez l'option si le
nom est nécessaire.

Unbound journalise chaque échec avec sa raison. Cherchez le nom dans le journal :

```sh
journalctl -t pihole-unbound | grep -E 'SERVFAIL|validation failure' | grep example.org
```

Unbound et Pi-hole conservent tous deux d'anciennes réponses, par exemple après que le
propriétaire d'un domaine a corrigé le problème. Retirez le nom d'Unbound, puis videz le cache de
Pi-hole, dans cet ordre :

```sh
runagent -m pihole1 podman exec pihole-unbound unbound-control flush example.org
runagent -m pihole1 podman exec pihole-app pihole reloaddns
```

`flush` retire uniquement ce nom exact. N'utilisez pas `flush_zone` : il conserve les réponses
déjà expirées. Pendant une panne, un nom retiré du cache cesse de répondre.

### Sauvegarde, restauration et mise à jour

Le choix est enregistré avec les paramètres du module et revient avec une restauration ou un
clonage. Une sauvegarde faite avant l'existence de l'option se restaure avec l'option désactivée.
Le volume `unbound` ne fait pas partie de la sauvegarde : il ne contient que l'ancre de confiance
DNSSEC, qu'Unbound reconstruit.

## À l'intérieur du module

### Conteneurs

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

`pihole-unbound` est construite dans `build-images.sh` à partir d'Alpine, avec les paquets
`unbound` et `drill`. `unbound/unbound.conf` et `unbound/entrypoint.sh` viennent du dépôt. Les
versions d'Alpine et d'Unbound y sont figées, et Renovate les suit.

Les deux conteneurs partagent l'espace de noms réseau du pod. Pi-hole atteint Unbound sur
`127.0.0.1`, et le pod ne publie aucun port pour lui.

### Une résolution

Pi-hole répond lui-même aux noms bloqués et à ses enregistrements locaux. Pour le reste, il
interroge son cache, puis Unbound. Unbound interroge son propre cache, puis parcourt l'arbre
depuis la racine.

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

Les paramètres de `unbound.conf` qui sont derrière :

| Paramètre | Raison |
| --- | --- |
| `interface: 127.0.0.1@5335`, `access-control: 127.0.0.0/8 allow` | seul Pi-hole, dans le pod, peut interroger |
| aucune `forward-zone` | Unbound résout seul, sans résolveur public derrière lui |
| `do-ip6: no` | le nœud peut ne pas avoir de route IPv6 vers Internet |
| `qname-minimisation: yes` | chaque serveur ne voit que les labels dont il a besoin |
| `harden-glue`, `harden-dnssec-stripped` | écarter les enregistrements glue hors zone, et les réponses dont les signatures ont été retirées |
| `edns-buffer-size: 1232` | pas d'UDP fragmenté, les grandes réponses passent en TCP |
| `prefetch: yes` | les noms populaires sont actualisés avant l'expiration de leur entrée de cache |
| `serve-expired: yes` | quand aucune réponse fraîche n'arrive en 1,8 seconde, la dernière connue est servie, pendant un jour au maximum après son TTL |
| `private-address: ...` | les réponses pointant vers les plages LAN listées sont écartées, contre le DNS rebinding. Le loopback et `100.64.0.0/10` ne sont pas listés |
| `auto-trust-anchor-file` | la clé racine est tenue à jour dans le volume `unbound` (RFC 5011) |
| `infra-host-ttl: 60`, `infra-keep-probing: yes`, `val-bogus-ttl: 30` | temporisations courtes, pour qu'Unbound se rétablisse vite après un démarrage sans Internet |

### Démarrage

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

`pihole.service` démarre les deux unités de conteneur. `pihole-unbound.service` démarre avant
`pihole-app.service`, mais c'est une unité `Type=forking` autour de `podman run -d` : systemd
poursuit dès que le conteneur existe, pas quand Unbound écoute. Le point d'entrée exécute d'abord
`unbound-anchor`, pendant 20 secondes au maximum. Tant qu'Unbound n'écoute pas sur 5335, les
requêtes transmises par Pi-hole échouent.

`unbound-anchor` se termine avec le code 1 quand il a mis à jour l'ancre, ce qui est un succès. Un
échec peut se terminer avec le code 0 et n'apparaît que dans la sortie détaillée, le point
d'entrée y cherche donc aussi `fail` ou `error`.

Le contrôle de santé exécute `drill -p 5335 version.bind CH TXT @127.0.0.1` et accepte n'importe
quel `rcode`. Il commence après 60 secondes, s'exécute toutes les 30 secondes avec un délai
maximal de 10 secondes, et redémarre le conteneur après 3 échecs
(`--health-on-failure restart`).

### Définir le serveur amont de Pi-hole

Le choix est conservé dans l'environnement du module sous `RECURSIVE_RESOLUTION`, `True` ou
`False`.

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

`RECURSIVE_RESOLUTION_PREVIOUS` est la dernière valeur que l'étape 85 a appliquée avec succès.
L'étape 85 l'écrit à sa fin, sur chaque branche. Une exécution en échec n'y touche pas,
l'enregistrement suivant retente donc le changement.
`configure-module/10configure_environment_vars` la crée à partir de `RECURSIVE_RESOLUTION` quand
elle est absente. Une restauration, un clonage, une ancienne installation et un enregistrement
sans le champ donnent des valeurs égales, aucun d'eux n'est donc un changement.

`configure-module/85recursive_resolution` s'exécute après le redémarrage du pod. Quand aucune des
deux valeurs n'est `True`, il se termine sans rien changer. Sinon :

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

La liste par défaut est celle que le `start.sh` de l'image Pi-hole écrit quand `dns.upstreams` est
vide. `pihole-FTL` n'a pas de commande pour réinitialiser une clé, l'étape écrit donc la liste
elle-même.

L'étape attend une réponse DNS, pas le processus. Le `start.sh` de l'image Pi-hole écrit ses
propres valeurs par défaut avec de courts appels à `pihole-FTL` avant de démarrer le démon. Quand
`dns.upstreams` est vide, l'un d'eux définit les serveurs Google. Une écriture trop précoce
pourrait être écrasée.

Le serveur amont est écrit avec `pihole-FTL --config`, pas avec une variable
`FTLCONF_dns_upstreams`. Une variable rendrait le champ en lecture seule dans l'administration
web, même avec l'option désactivée. La valeur est enregistrée dans `pihole.toml`, dans le volume
`etc`, elle survit donc aux redémarrages et aux mises à jour sans l'étape.

### Tests

`tests/pihole.robot` vérifie que :

- le port 5335 n'est pas publié sur le nœud,
- une nouvelle installation a l'option activée, avec `[ 127.0.0.1#5335 ]` comme serveur amont et
  `dns.dnssec` à false,
- une installation mise à jour a l'option désactivée et conserve son serveur amont,
- le DNS répond à nouveau dans les 120 secondes après un démarrage sans Internet, avec le DNS et
  le HTTPS sortants bloqués,
- une panne de plus de 3 minutes ne redémarre pas Unbound,
- `get-health` indique que le port 53 sortant est `ok`, `blocked` pendant une panne, et null avec
  l'option désactivée,
- pendant une panne, un nom dont le TTL est dépassé répond encore depuis Unbound, et un nom refusé
  reste bloqué,
- désactiver l'option active `dns.dnssec` et réinitialise le serveur amont à
  `[ 8.8.8.8, 8.8.4.4 ]`,
- enregistrer à nouveau avec l'option désactivée conserve `dns.dnssec` et un serveur amont défini
  à la main,
- le volume `unbound` ne fait pas partie de la sauvegarde.
