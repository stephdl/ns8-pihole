# Guide de l'administrateur

[English](../admin-guide.md) · **Français** · [Español](../es/admin-guide.md) · [Italiano](../it/admin-guide.md) · [Deutsch](../de/admin-guide.md)

Ce guide s'adresse à l'administrateur NS8 qui exploite le module. La configuration des appareils
est décrite dans le [guide des clients](client-guide.md). Le fonctionnement interne du module est
décrit dans [architecture](architecture.md).

Les exemples utilisent l'instance `pihole1`.

## Avant d'installer

Pi-hole a besoin du port 53, TCP et UDP, sur le nœud. Choisissez un nœud où aucun autre serveur
DNS ne fonctionne. Un contrôleur de domaine Samba, dnsmasq ou un autre Pi-hole sur le même nœud
l'occupent déjà. La page Paramètres affiche alors **Un serveur DNS fonctionne** et ne vous laisse
pas sauvegarder.

Une seule instance peut fonctionner sur un nœud.

L'adresse du nœud doit rester la même : chaque appareil interroge Pi-hole à cette adresse. Donnez
au nœud une adresse fixe, ou une réservation DHCP sur votre routeur.

## Installation

```sh
add-module ghcr.io/stephdl/pihole:latest 1
```

La commande renvoie le nom de l'instance, par exemple `pihole1`.

## Paramètres

Remplissez la page Paramètres, ou exécutez `configure-module` :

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

`host`, `http2https` et `lets_encrypt` sont obligatoires. Les autres champs sont facultatifs.

- `host` : nom d'hôte de l'administration web, avec au moins un point. Il ne doit pas être
  utilisé par une autre route de Traefik.
- `http2https` : rediriger HTTP vers HTTPS (true/false).
- `lets_encrypt` : demander un certificat Let's Encrypt (true/false). Nécessite un nom public qui
  pointe vers le nœud.
- `webpassword` : mot de passe de l'administration web de Pi-hole. Obligatoire la première fois.
  Omettez-le ensuite pour conserver le mot de passe actuel. La page Paramètres demande au moins
  8 caractères, avec des minuscules et des majuscules, un chiffre et un symbole, et le demande
  deux fois. Après la première fois, activez
  **Changer le mot de passe de l'administration web** pour en définir un nouveau.
- `recursive_resolution` : résoudre les noms avec le résolveur Unbound du module (true/false).
  Omettez-le pour conserver le choix actuel. Voir
  [Serveurs DNS amont](#serveurs-dns-amont).
- `dot_enabled` : répondre au DNS sur TLS sur le port 853 (true/false). Nécessite `lets_encrypt`
  à true, ou un certificat téléversé dans Traefik pour `host`. Omettez-le pour conserver le choix
  actuel. Voir [DNS sur TLS](#dns-sur-tls).
- `dns_any_network` : répondre au DNS sur le port 53 depuis tout réseau, comme un résolveur public
  (true/false). Désactivé par défaut : seuls les réseaux privés peuvent interroger le port 53.
  Omettez-le pour conserver le choix actuel. Voir
  [Sécurité du port 53](#sécurité-du-port-53).

L'enregistrement redémarre Pi-hole. Les réponses DNS s'interrompent pendant quelques secondes.

Lisez les paramètres avec :

```sh
api-cli run module/pihole1/get-configuration
```

Cette commande ne renvoie jamais le mot de passe web.

## Page Statut

La carte Santé de la page Statut affiche l'état de Pi-hole, d'Unbound et du pod, le mode amont et
si le port 53 est à l'écoute. Un avertissement apparaît en haut quand Unbound n'est pas en cours
d'exécution ou n'est pas sain. Sain signifie qu'Unbound répond, pas qu'Internet est joignable.

**DNS sortant (port 53)** indique si Unbound peut atteindre Internet. **Internet bloqué** signifie
qu'aucun serveur racine ne répond sur le port 53, en UDP ou en TCP. La page met alors environ
12 secondes à afficher la santé, et rien n'est redémarré. Rechargez la page après la panne.

Quand la résolution récursive est désactivée, Unbound ne fonctionne pas et apparaît comme
désactivé, et le port 53 sortant n'est pas vérifié. Lisez les mêmes données avec :

```sh
api-cli run module/pihole1/get-health --data '{}'
```

## L'administration web

Ouvrez `https://pihole.example.org/admin`, ou le bouton **Ouvrir pihole** de la page Statut, et
connectez-vous avec le mot de passe. Tout ce qui concerne le filtrage se règle là : les listes de
blocage, les domaines autorisés et refusés, les serveurs DNS amont, les enregistrements DNS
locaux et le journal des requêtes.

## Serveurs DNS amont

Pi-hole envoie les noms autorisés à des serveurs DNS amont. L'option **Résolution récursive** de
la page Paramètres les choisit. Les détails sont dans [DNS récursif](recursive-dns.md).

### Résolution récursive activée

Le module exécute Unbound, un résolveur récursif, dans le même pod que Pi-hole. Unbound interroge
lui-même les serveurs racine et les serveurs de chaque domaine. Aucun résolveur public ne voit vos
requêtes, et il n'y a pas de repli vers un tel résolveur. Unbound écoute uniquement sur
`127.0.0.1:5335` à l'intérieur du pod. Aucun nouveau port n'est ouvert sur le nœud.

Quand vous enregistrez la page Paramètres avec l'option activée, le module définit le serveur
amont de Pi-hole à `127.0.0.1#5335` et désactive la vérification DNSSEC de Pi-hole. Unbound
vérifie déjà le DNSSEC.

**Chaque enregistrement avec l'option activée écrase les serveurs amont.** Si vous les avez
modifiés dans l'administration web, **Settings > DNS** (Paramètres > DNS), le prochain
enregistrement de la page Paramètres remet `127.0.0.1#5335`. Pour conserver vos propres serveurs
amont, désactivez l'option, puis définissez-les dans l'administration web.

Une nouvelle installation a l'option activée.

Unbound doit pouvoir atteindre Internet sur le port 53, UDP et TCP. Si le nœud démarre sans
Internet, Unbound journalise un avertissement et démarre avec l'ancre de confiance qu'il possède
déjà. Il continue de fonctionner pendant la panne, et la résolution revient toute seule,
généralement dans les 30 secondes après le retour de la connexion.

Pendant une panne, les noms encore en cache continuent de répondre pendant un jour au maximum. Une
ancienne réponse peut aussi masquer un domaine dont le DNSSEC est cassé :
[retirez son nom du cache](recursive-dns.md#le-vérifier) pour voir l'échec.

Vérifiez-le avec :

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 . SOA @127.0.0.1
```

La réponse affiche `rcode: NOERROR` quand Unbound résout.

### Résolution récursive désactivée

Unbound ne fonctionne pas. Quand vous faites passer l'option d'activée à désactivée, le module
arrête Unbound, active la vérification DNSSEC de Pi-hole et réinitialise les serveurs amont à la
valeur par défaut de Pi-hole, les serveurs Google `8.8.8.8` et `8.8.4.4`. Définissez vos propres
serveurs dans l'administration web, **Settings > DNS**, après l'enregistrement.

Un enregistrement avec l'option déjà désactivée ne change rien. Les serveurs amont et le choix
DNSSEC que vous avez définis dans l'administration web sont conservés à travers les
enregistrements, les redémarrages et les mises à jour.

Les serveurs Google sont le repli de l'image amont, `docker-pi-hole`. Le module écrit la même
liste lors du changement, de sorte que Pi-hole continue de répondre.

Une installation mise à jour depuis une version sans cette option conserve ses serveurs amont, et
l'option est désactivée. Activez-la dans la page Paramètres quand vous le souhaitez.

## DNS sur TLS

L'option **DNS sur TLS** de la page Paramètres répond aux requêtes DNS chiffrées sur le port 853,
TCP. Le DNS privé d'Android et les autres clients DoT peuvent l'utiliser. Une nouvelle
installation a l'option désactivée, et le port 853 reste fermé.

Les clients DoT vérifient le certificat, il doit donc être de confiance. Activez
**Let's Encrypt**, ou téléversez un certificat pour le nom d'hôte dans
**Settings > TLS certificates** (Paramètres > Certificats TLS) de l'administration du cluster.
Un certificat téléversé couvre le nom d'hôte quand l'un de ses noms est le nom d'hôte lui-même,
ou le caractère générique de son domaine parent : `*.example.org` couvre `pihole.example.org`.
Sans l'un ni l'autre, le module refuse `dot_enabled` à true avec l'erreur de validation
`dot_requires_certificate`. `get-configuration` renvoie `custom_certificate: true` quand un
certificat téléversé couvre le nom d'hôte enregistré.

Le port 853 présente le certificat du nom d'hôte de la page Paramètres, le même que
l'administration web. Dirigez les clients DoT vers ce nom. Quand Traefik renouvelle ou remplace
le certificat, le port 853 le suit.

Quand l'option est activée, le module ouvre 853/tcp dans le pare-feu du nœud à tous les réseaux.
Désactivez-la pour le fermer. L'option du port 53 décrite dans
[Sécurité du port 53](#sécurité-du-port-53) ne change rien au port 853.

### Qui peut atteindre le port 853

Le port 853 est volontairement ouvert à toutes les sources. Le DoT fonctionne sur TCP et TLS,
l'adresse source ne peut donc pas être falsifiée et il n'y a pas d'amplification, contrairement au
DNS en clair sur le port 53. Mais toute personne qui atteint le port 853 peut interroger Pi-hole.
Tous les clients DoT partagent aussi une seule limite de débit, car ils apparaissent tous comme
`127.0.0.1` (`dns.rateLimit`, 1000 requêtes par 60 secondes par défaut). Un seul client très actif
ou malveillant peut faire refuser tous les appareils DoT. Si seuls des réseaux connus ont besoin
du DoT, limitez les adresses sources dans le pare-feu de votre fournisseur ou de votre routeur.
Une limite par adresse IP est prévue séparément.

Un petit proxy TLS dans le pod reçoit les requêtes DoT et les transmet à Pi-hole, les listes de
blocage s'appliquent donc toujours. Pi-hole voit chaque requête DoT venir de `127.0.0.1` :

- Le journal des requêtes affiche `127.0.0.1` comme client pour chaque requête DoT.
- Les groupes par client ne s'appliquent pas aux clients DoT. Ceux-ci reçoivent le groupe par
  défaut.
- Toutes les requêtes DoT partagent un seul quota de limite de débit. Pi-hole autorise par défaut
  1000 requêtes par 60 secondes et par client (`dns.rateLimit`). Avec de nombreux appareils DoT,
  augmentez cette valeur dans l'administration web,
  **Settings > All settings > DNS** (Paramètres > Tous les paramètres > DNS).

Si un autre processus occupe déjà le port 853 sur le nœud, la page Paramètres affiche un
avertissement et l'enregistrement échoue avec l'erreur de validation `dot_port_in_use`.
`get-configuration` renvoie `dot_port_bound: true` dans ce cas. Trouvez le processus avec
`ss -ltnp 'sport = :853'`, arrêtez-le, puis enregistrez à nouveau. Pendant ce temps, Pi-hole
continue de fonctionner sur le port 53.

## Pas de DHCP par Pi-hole

Le module ne laisse pas Pi-hole distribuer des adresses. Son serveur DHCP a besoin de droits qu'un
conteneur rootless n'a pas, et le module ne publie aucun port DHCP. Conservez le serveur DHCP de
votre routeur, et faites-lui donner l'adresse du nœud comme serveur DNS. Les étapes sont dans le
[guide des clients](client-guide.md#le-routeur).

## Sécurité du port 53

```mermaid
flowchart LR
    L["Private networks"] -- "53" --> N["NS8 node<br/>port 53"]
    I["Internet"] -- "53" --> F{"Answer DNS on port 53<br/>from any network"}
    F -- "off (default)" --> X["dropped by the<br/>node firewall"]
    F -. "on" .-> N
```

Par défaut, le pare-feu du nœud n'accepte le port 53, TCP et UDP, que depuis les réseaux privés :

- IPv4 : `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, et `100.64.0.0/10` (NAT de niveau
  opérateur, Tailscale).
- IPv6 : `fc00::/7` (unique local) et `fe80::/10` (lien local).

Le module ajoute une règle enrichie (rich rule) de pare-feu par réseau et par protocole, soit
12 règles en tout, dans la zone par défaut. Vérifiez-les avec `firewall-cmd --list-rich-rules`.
Une requête venant de toute autre adresse n'obtient aucune réponse. Un nœud avec une adresse
publique n'est donc pas un résolveur ouvert.

L'option **Répondre au DNS sur le port 53 depuis tout réseau** de la page Paramètres,
`dns_any_network` dans `configure-module`, ouvre le port 53 à toutes les adresses. Le module place
alors 53/tcp et 53/udp dans son service public, nommé d'après l'instance, et supprime les règles
enrichies. Pi-hole devient un résolveur public. Un résolveur ouvert est détourné pour attaquer des
tiers. Activez-la uniquement quand les clients sont en dehors de ces réseaux, par exemple un LAN
sur des adresses publiques, et bloquez le port 53 depuis Internet dans le pare-feu de votre
fournisseur. Ces règles ne couvrent pas le port 853, qui a sa propre option et sa propre
exposition. Voir [Qui peut atteindre le port 853](#qui-peut-atteindre-le-port-853).

Chaque enregistrement de la page Paramètres applique à nouveau les règles. Quand l'option est
désactivée et que le DNS sur TLS est désactivé, le service public du module n'a plus aucun port et
le module le supprime : `firewall-cmd --info-service=pihole1` échoue alors. Les règles se trouvent
uniquement dans la zone par défaut. Une interface placée dans une autre zone personnalisée ne les
reçoit pas.

## Sauvegarde, restauration et clonage

La sauvegarde contient le volume `etc`, avec toute la configuration de Pi-hole et sa base de
données, ainsi que le mot de passe web. Les paramètres du module sont inclus. Le volume `unbound`
ne fait pas partie de la sauvegarde : il ne contient que l'ancre de confiance DNSSEC, qu'Unbound
reconstruit.

Une restauration exécute à nouveau `configure-module` avec les valeurs enregistrées : l'hôte,
les choix concernant la redirection, la résolution récursive, le DNS sur TLS et le port 53,
ainsi que le mot de passe. Une sauvegarde faite avant l'apparition de l'option de résolution
récursive se restaure avec l'option désactivée. Une sauvegarde faite avant l'apparition de
l'option du port 53 se restaure avec le port 53 limité aux réseaux privés. Un clone conserve
l'hôte de la source, ses choix concernant la redirection, le DNS sur TLS et le port 53, ainsi
que son mot de passe. Le port 53 du nœud de destination doit être libre.

Une restauration, un clonage et un déplacement désactivent Let's Encrypt, parce que le DNS peut
encore pointer vers l'ancien nœud. Réactivez-le dans les Paramètres quand le nom d'hôte pointe
vers le nouveau. Le DNS sur TLS s'éteint aussi quand il utilisait ce certificat.

## Mise à jour

Une mise à jour redémarre Pi-hole et Unbound sur les nouvelles images. Le tag de l'image Pi-hole,
la base Alpine et la version d'Unbound sont figés dans `build-images.sh` et Renovate les suit.

La mise à jour vers la version dotée de l'option du port 53 limite le port 53 aux réseaux privés,
sans enregistrement de la page Paramètres. Un Pi-hole qui répondait à des clients en dehors de ces
réseaux cesse de leur répondre. Activez
**Répondre au DNS sur le port 53 depuis tout réseau** pour l'ouvrir à nouveau.

Si des listes de blocage sont activées mais que Pi-hole n'a plus aucun domaine bloqué, la mise à
jour télécharge à nouveau les listes. Cela peut ajouter quelques minutes à la mise à jour. En cas
d'échec, la mise à jour réussit quand même et le journal du nœud contient un avertissement.
Téléchargez alors les listes à la main :

```sh
runagent -m pihole1 podman exec pihole-app pihole -g
```

## Désinstallation

```sh
remove-module --no-preserve pihole1
```

Le module ferme le port 53, supprime ses règles de pare-feu et sa route. Dirigez d'abord vos
appareils vers un autre serveur DNS, sinon ils perdent la résolution des noms.

## Dépannage

Vérifiez que Pi-hole répond, depuis un ordinateur du LAN. Remplacez `192.168.1.10` par l'adresse
du nœud :

```sh
nslookup example.org 192.168.1.10
nslookup adservice.google.com 192.168.1.10
```

La première commande donne une adresse réelle. La seconde donne `0.0.0.0` si le nom figure dans
une liste de blocage.

Affichez l'environnement du module :

```sh
runagent -m pihole1 env
```

Affichez les conteneurs, puis ouvrez un shell dans Pi-hole :

```sh
runagent -m pihole1 podman ps
runagent -m pihole1 podman exec -ti pihole-app sh
```

Suivez tous les journaux de l'instance en tant que root :

```sh
journalctl _UID=$(id -u pihole1) -f
```

Chaque conteneur journalise sous son propre nom. Par exemple, pour les seuls journaux d'Unbound :

```sh
journalctl -t pihole-unbound -f
```

La page Paramètres affiche **Un serveur DNS fonctionne** : un autre service occupe le port 53 sur
le nœud. Supprimez-le, ou installez Pi-hole sur un autre nœud.

Les appareils voient toujours les publicités : ils n'utilisent pas Pi-hole. Vérifiez leur serveur
DNS avec le [guide des clients](client-guide.md#vérifier-que-cela-fonctionne).
