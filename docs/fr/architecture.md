# Architecture

[English](../architecture.md) · **Français** · [Español](../es/architecture.md) · [Italiano](../it/architecture.md) · [Deutsch](../de/architecture.md)

Le fonctionnement interne de ns8-pihole. Pour l'utilisation courante du module, voir le
[guide de l'administrateur](admin-guide.md).

## Réseau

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

Le pod publie le port 53, TCP et UDP, sur toutes les adresses du nœud. Le pare-feu limite qui peut
l'atteindre. `bin/apply-dns-firewall` gère tout l'état du pare-feu du module, et `create-module`,
`configure-module` et le script de mise à jour `18dns_any_network` l'exécutent :

- `DNS_ANY_NETWORK=False`, la valeur par défaut : 12 règles enrichies (rich rules) dans la zone par
  défaut acceptent 53/tcp et 53/udp depuis `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`,
  `100.64.0.0/10`, `fc00::/7` et `fe80::/10`. Le service public nommé d'après l'instance ne
  contient que `853/tcp` quand le DNS sur TLS est activé. Sinon, il est supprimé.
- `DNS_ANY_NETWORK=True` : le service public contient 53/tcp et 53/udp, plus `853/tcp` avec le DNS
  sur TLS, et les règles enrichies sont supprimées.

Le script ajoute les nouvelles règles avant de supprimer les anciennes, le LAN conserve donc le
port 53 pendant un changement. Il enregistre les ports de service appliqués dans `DNS_FW_PORTS` :
`remove-public-service` échoue sur un service déjà disparu, il n'est donc exécuté que si le
service existe encore. Pi-hole fonctionne avec `FTLCONF_dns_listeningMode=all`. La redirection de
ports rootless masque l'adresse du client au conteneur, le filtre doit donc se trouver dans le
pare-feu du nœud.

Le core fournit un port TCP. Le pod publie avec lui le serveur web de Pi-hole sur `127.0.0.1`,
derrière Traefik. `configure-module` définit la route Traefik pour `host`.

Unbound écoute sur `127.0.0.1:5335`. Les conteneurs du pod partagent un même espace de noms
réseau, Pi-hole l'atteint donc à cette adresse, et le pod ne publie aucun port pour lui.

Le port 53 est la raison de `org.nethserver.max-per-node=1`.

## Composants

| Conteneur | Image | Rôle |
| --- | --- | --- |
| `pihole-app` | `docker.io/pihole/pihole`, tag figé dans `build-images.sh` | serveur DNS, listes de blocage, administration web |
| `pihole-unbound` | `ghcr.io/stephdl/pihole-unbound`, construite à partir d'Alpine dans `build-images.sh` | résolveur récursif pour Pi-hole |

### Unités systemd

`pihole.service` crée le pod et démarre `pihole-unbound.service`, puis `pihole-app.service`.
`pihole-unbound.service` ne démarre que lorsque la résolution récursive est activée :
`configure-module` l'active, ou la désactive et l'arrête.
Le conteneur `pihole-app` reçoit :

| Paramètre | Valeur |
| --- | --- |
| `FTLCONF_webserver_api_password` | le mot de passe web, lu dans `state/password.env` |
| `FTLCONF_dns_listeningMode` | `all` |
| `TZ` | `UTC` |
| `VIRTUAL_HOST` | le nom d'hôte |
| `IPv6` | `true` |

Les serveurs amont ne sont pas définis par une variable. Une variable `FTLCONF_dns_upstreams`
rendrait le champ en lecture seule dans l'administration web.

### Unbound

L'image `pihole-unbound` est une Alpine avec les paquets `unbound` et `drill`.
`unbound/unbound.conf` et `unbound/entrypoint.sh` viennent du dépôt. Avant le démarrage d'Unbound,
le point d'entrée :

1. copie l'ancre de confiance DNSSEC racine de l'image dans le volume `unbound`, uniquement quand
   le volume n'en a pas,
2. l'actualise avec `unbound-anchor`, avec une limite de 20 secondes. Un échec affiche
   `WARNING: trust anchor refresh failed, Unbound keeps the stored anchor` et le démarrage
   continue.

Unbound tient l'ancre à jour dans le volume avec `auto-trust-anchor-file`. Des temporisations de
nouvel essai courtes (`infra-host-ttl: 60`, `infra-keep-probing: yes`, `val-bogus-ttl: 30`) lui
permettent de se rétablir après un démarrage sans Internet.

`serve-expired: yes` garde une réponse utilisable pendant 86400 secondes après son TTL. Unbound
essaie d'abord d'en obtenir une fraîche pendant 1800 ms, puis envoie l'ancienne avec un TTL de 30
au maximum. Ces trois valeurs sont les valeurs par défaut d'Unbound, et un test unitaire les
vérifie. Pi-hole a son propre cache devant : pendant une heure après le TTL
(`dns.cache.optimizer`), il donne immédiatement son ancienne copie et interroge Unbound en
arrière-plan.

Un contrôle de santé podman demande à Unbound sa version, `version.bind`, toutes les 30 secondes.
Unbound répond par un refus, sans Internet, et toute réponse est acceptée. Après 3 échecs, podman
redémarre le conteneur (`--health-on-failure restart`). Ce mécanisme vise un Unbound figé, une
panne ne le redémarre pas. `unbound-anchor` ne s'exécute qu'au démarrage, une ancre de confiance
ancienne peut donc nécessiter un redémarrage à la main.

### Résolution récursive

Le champ `recursive_resolution` est enregistré sous `RECURSIVE_RESOLUTION` (`True` ou `False`)
dans l'environnement du module. `create-module` le met à `True`.
`update-module.d/10recursive_resolution` le met à `False` quand il est absent, une installation
mise à jour conserve donc ses serveurs amont.

Quand il vaut `True`, `configure-module/85recursive_resolution` attend `pihole-FTL`, puis
exécute :

```sh
pihole-FTL --config dns.upstreams '["127.0.0.1#5335"]'
pihole-FTL --config dns.dnssec false
```

Il relit les deux valeurs et échoue si elles diffèrent. Quand il vaut `False` et que la dernière
valeur appliquée valait `False` elle aussi, l'étape ne change rien. Quand il passe de `True` à
`False`, elle exécute :

```sh
pihole-FTL --config dns.upstreams '["8.8.8.8", "8.8.4.4"]'
pihole-FTL --config dns.dnssec true
```

Ce sont les valeurs par défaut de Pi-hole. L'étape relit les deux valeurs et échoue si elles
diffèrent.

`RECURSIVE_RESOLUTION_PREVIOUS` contient la dernière valeur que l'étape a appliquée avec succès.
L'étape l'écrit à sa fin, sur chaque branche.
`configure-module/10configure_environment_vars` la crée à partir de `RECURSIVE_RESOLUTION` quand
elle est absente, une restauration, un clonage et une ancienne installation ne voient donc aucun
changement. Un changement en échec est retenté à l'enregistrement suivant.
Les diagrammes d'une résolution, du démarrage et de cette étape sont dans
[DNS récursif](recursive-dns.md).

Le mot de passe web passe par `state/password.env`, pas par l'environnement du module, il
n'arrive donc pas dans Redis. Les tests le vérifient.

## Fichiers et volumes

| Chemin | Contient |
| --- | --- |
| volume `etc` | tout le `/etc` du conteneur : paramètres de Pi-hole, listes, base de données des requêtes |
| volume `unbound` | l'ancre de confiance DNSSEC racine d'Unbound, absente de la sauvegarde |
| `state/password.env` | le mot de passe web |
| `state/environment` | hôte, Let's Encrypt, redirection, résolution récursive, ports |

`pihole-app` monte le volume `etc` avec `:z`. Sur un nœud SELinux, un fichier de liste téléchargé
par Pi-hole peut conserver l'étiquette privée de son conteneur. Le conteneur suivant ne peut pas
le lire, et `pihole -g` laisse alors une base de données vide. Avec `:z`, podman redonne
l'étiquette partagée à chaque fichier à chaque démarrage.

## Smarthost

Avant chaque démarrage, `discover-smarthost` écrit les paramètres du smarthost du cluster dans
`state/smarthost.env`, et l'événement `smarthost-changed` recharge le service. Aucun conteneur ne
lit ce fichier : Pi-hole n'envoie pas d'email. Cette partie vient du modèle de module.

## Sauvegarde et restauration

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

`etc/state-include.conf` liste le volume `etc` et `state/password.env`. Le volume `unbound` est
laissé de côté. `restore-module` recopie les paramètres d'hôte, Let's Encrypt, de redirection et
de résolution récursive, puis exécute `configure-module` avec le mot de passe restauré.
`clone-module` fait de même avec les paramètres de la source. Il lit `DOT_ENABLED` et
`DNS_ANY_NETWORK` dans `environment.clone-module`, car le core ne copie que les variables que
`create-module` n'a pas déjà définies sur la destination.

## Mise à jour

`update-module.d/10recursive_resolution` met `RECURSIVE_RESOLUTION` à `False` quand elle est
absente. Il active ensuite `pihole-unbound.service` quand l'option est activée, et le désactive
quand elle est désactivée. `update-module.d/18dns_any_network` met `DNS_ANY_NETWORK` à `False`
quand elle est absente, puis exécute `bin/apply-dns-firewall`, le port 53 est donc limité aux
réseaux privés sans qu'il faille reconfigurer le module. Le core se contente de journaliser un script en échec et la
mise à jour continue. Le pare-feu reste alors dans l'état où le script l'a laissé, jusqu'à ce que
le prochain enregistrement de la page Paramètres l'applique à nouveau.
Ensuite, `update-module.d/20restart` redémarre le pod sur les nouvelles images. Le redémarrage ne
démarre Unbound que lorsqu'il est activé.

`update-module.d/30refill_gravity` s'exécute après le redémarrage. Il exécute `pihole -g` quand la
base de données gravity n'a aucun domaine et qu'au moins une liste de blocage est activée. Il
laisse tranquille une instance arrêtée. Il attend 120 secondes au maximum le conteneur et le DNS,
et `pihole -g` dispose de 300 secondes au maximum. `pihole -g` se termine avec le code 0 même
quand tous les téléchargements échouent, le script relit donc la base de données pour connaître le
résultat. Un échec n'est qu'un avertissement dans le journal, et la mise à jour continue.

## Actions

| Action | Effet |
| --- | --- |
| `create-module` | active la résolution récursive, ouvre 53/tcp et 53/udp aux réseaux privés |
| `configure-module` | vérifie l'hôte, écrit le mot de passe et le choix de résolution récursive, définit la route, redémarre le pod, définit le serveur amont de Pi-hole quand la résolution récursive est activée, réinitialise le serveur amont et active la vérification DNSSEC quand elle passe d'activée à désactivée |
| `get-configuration` | hôte, redirection, Let's Encrypt, résolution récursive, si le port 53 est pris, jamais le mot de passe |
| `clone-module`, `restore-module` | configurent à nouveau avec les paramètres enregistrés |
| `destroy-module` | supprime la route, les règles enrichies du port 53 et le service public |
