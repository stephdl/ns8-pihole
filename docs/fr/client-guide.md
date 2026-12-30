# Guide des clients

[English](../client-guide.md) · **Français** · [Español](../es/client-guide.md) · [Italiano](../it/client-guide.md) · [Deutsch](../de/client-guide.md)

Ce guide s'adresse à la personne qui configure le réseau et les appareils : le routeur, les
ordinateurs et les téléphones. L'administrateur de NS8 vous donne l'adresse du nœud qui exécute
Pi-hole. Les exemples utilisent `192.168.1.10`.

## Comment un appareil utilise Pi-hole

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

Un appareil demande à son serveur DNS l'adresse de chaque nom. Si ce serveur est Pi-hole, il
répond `0.0.0.0` pour les noms de ses listes de blocage. La publicité ne se charge jamais.

## Le routeur

Le mieux est de configurer Pi-hole une seule fois dans le routeur. Chaque appareil le reçoit alors
avec son adresse, sans rien à changer sur l'appareil.

1. Ouvrez la page d'administration de votre routeur, souvent à `http://192.168.1.1`.
2. Trouvez les paramètres DHCP ou LAN.
3. Définissez le premier serveur DNS à `192.168.1.10`. Laissez le second vide. Un appareil peut
   utiliser n'importe lequel des deux, et un second serveur public laisserait revenir les
   publicités.
4. Enregistrez. Les appareils reçoivent le nouveau serveur DNS quand ils renouvellent leur
   adresse. Déconnectez-les puis reconnectez-les, ou redémarrez-les, pour l'appliquer tout de
   suite.

Certains routeurs de fournisseurs d'accès à Internet ne vous laissent pas changer le serveur DNS
qu'ils distribuent. Configurez-le alors sur chaque appareil, comme ci-dessous, ou demandez à votre
fournisseur.

## Un appareil à la main

Utilisez cette méthode pour un seul appareil, ou quand le routeur ne peut pas être modifié.

### Windows

1. Ouvrez **Settings > Network & Internet** (Paramètres > Réseau et Internet), puis votre
   connexion Wi-Fi ou Ethernet.
2. À côté de **DNS server assignment** (Attribution du serveur DNS), choisissez **Edit**
   (Modifier), puis **Manual** (Manuel).
3. Activez **IPv4**, définissez **Preferred DNS** (DNS préféré) à `192.168.1.10`, et
   enregistrez.

Depuis un PowerShell administrateur, la même chose pour la carte `Ethernet` :

```powershell
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses 192.168.1.10
```

### Linux avec NetworkManager

Remplacez `"Wired connection 1"` par le nom de votre connexion, donné par
`nmcli connection show` :

```sh
nmcli connection modify "Wired connection 1" ipv4.dns 192.168.1.10 ipv4.ignore-auto-dns yes
nmcli connection up "Wired connection 1"
```

Dans les paramètres graphiques, le même réglage se trouve dans l'onglet IPv4 : désactivez
**Automatic** (Automatique) à côté de DNS, et saisissez l'adresse.

### Linux avec systemd-resolved, sans NetworkManager

Définissez le serveur dans `/etc/systemd/resolved.conf` :

```ini
[Resolve]
DNS=192.168.1.10
```

Puis redémarrez le résolveur :

```sh
sudo systemctl restart systemd-resolved
```

### macOS

1. Ouvrez **System Settings > Network** (Réglages Système > Réseau), puis votre connexion, puis
   **Details** (Détails).
2. Ouvrez **DNS**, retirez les serveurs de la liste, ajoutez `192.168.1.10`, et cliquez sur
   **OK**.

### IPv6

Si votre réseau fournit des adresses IPv6, le routeur peut aussi distribuer un serveur DNS IPv6.
Les appareils peuvent alors l'interroger au lieu de Pi-hole. Désactivez le serveur DNS IPv6 du
routeur, ou définissez-le sur l'adresse IPv6 du nœud.

## DNS sur TLS

Utilisez le DNS sur TLS (DoT) pour les appareils qui quittent le réseau local, comme les
téléphones en données mobiles ou les portables sur d'autres réseaux. Les requêtes sont chiffrées
et atteignent Pi-hole sur le port 853. L'administrateur doit d'abord l'activer. Voir
[DNS sur TLS](admin-guide.md#dns-sur-tls) dans le guide de l'administrateur.

Le client doit utiliser le nom d'hôte du module, par exemple `pihole.example.org`. C'est le nom
que l'appareil vérifie dans le certificat. Sous Linux, `resolved.conf` a besoin de l'adresse IP
suivie de `#` et du nom d'hôte, car `DNS=` n'accepte que des adresses.

Le port 853 est ouvert à toutes les sources, et tous les appareils DoT partagent une seule limite
de débit. Un seul client très actif ou malveillant peut faire refuser tous les appareils DoT. Voir
[Qui peut atteindre le port 853](admin-guide.md#qui-peut-atteindre-le-port-853).

### Android

Android 9 et les versions suivantes ont un DNS privé. Ouvrez les paramètres réseau, trouvez
**Private DNS** (DNS privé), choisissez **Private DNS provider hostname** (nom d'hôte du
fournisseur DNS privé), et saisissez le nom d'hôte. Les noms des menus changent d'un fabricant à
l'autre. Sur beaucoup de téléphones, le réglage se trouve sous
**Settings > Network and internet** (Paramètres > Réseau et Internet).

Le mode par nom d'hôte est strict. Si le serveur est injoignable ou si le certificat est refusé,
le téléphone n'a de DNS sur aucun réseau. Le nom d'hôte a besoin d'un enregistrement DNS public,
pour être résolu en données mobiles. Si les noms ne sont plus résolus, remettez Private DNS sur
**Automatic** (Automatique).

### iOS et macOS

Il faut iOS 14 ou macOS 11, ou une version plus récente. Il n'existe pas de réglage simple pour le
DoT. Utilisez un profil de configuration avec une charge utile de réglages DNS. Enregistrez ceci
sous le nom `pihole.mobileconfig`, et remplacez le nom d'hôte et les UUID :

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

Envoyez le fichier à l'appareil. Sous iOS, après le téléchargement, terminez l'installation dans
**Settings > General > VPN & Device Management** (Réglages > Général > VPN et gestion de
l'appareil). Activez ensuite le réglage DNS sous
**Settings > General > VPN & Device Management > DNS**. Sous macOS, ouvrez le fichier, puis
installez-le depuis les réglages des profils de **System Settings** (Réglages Système).

### Linux avec systemd-resolved

Dans `/etc/systemd/resolved.conf`, ou dans un fichier complémentaire (drop-in), définissez
l'adresse et le nom d'hôte après le `#` :

```ini
[Resolve]
DNS=203.0.113.10#pihole.example.org
DNSOverTLS=yes
```

Puis redémarrez le résolveur :

```sh
sudo systemctl restart systemd-resolved
```

En dehors du réseau local, l'adresse doit être l'adresse publique du nœud. Un portable qui passe
du LAN à l'extérieur avec l'adresse publique configurée a besoin d'un routeur avec NAT loopback
(hairpin NAT) sur le LAN, sinon le DNS échoue au bureau. Une autre solution est de configurer le
DoT par lien, par exemple dans les paramètres de connexion de NetworkManager, au lieu du
`resolved.conf` global.

### Windows

Windows 11 ne gère le DoT que dans les versions récentes, et cette prise en charge n'est pas
stable d'une version à l'autre. Ne vous y fiez pas. Utilisez un autre appareil ou le routeur pour
les ordinateurs Windows.

### Vérifier le DNS sur TLS

Demandez un nom avec un outil qui parle DoT. `kdig` est fourni par le paquet `knot-dnsutils` :

```sh
kdig +tls-ca +tls-hostname=pihole.example.org @pihole.example.org example.com
```

Vous obtenez une réponse. La commande échoue si le certificat est autosigné ou ne correspond pas
au nom, ce que les téléphones vérifient aussi. La requête apparaît dans le **Query Log** (journal
des requêtes) de l'administration web de Pi-hole, avec le client `127.0.0.1` pour chaque appareil
DoT, et tous partagent une seule limite de débit. Voir
[Qui peut atteindre le port 853](admin-guide.md#qui-peut-atteindre-le-port-853) dans le guide de
l'administrateur.

## Vérifier que cela fonctionne

Depuis l'appareil, demandez un nom que Pi-hole bloque :

```sh
nslookup adservice.google.com
```

La réponse doit venir de `192.168.1.10`, la ligne du serveur en haut, et donner `0.0.0.0`. Une
adresse réelle signifie que l'appareil n'utilise pas Pi-hole, ou que le nom n'est dans aucune
liste de blocage.

La requête apparaît aussi dans le **Query Log** de l'administration web de Pi-hole, avec
l'adresse de l'appareil.

Les navigateurs peuvent contourner Pi-hole avec leur propre DNS sécurisé, souvent appelé DNS sur
HTTPS. Désactivez-le dans les paramètres de confidentialité du navigateur, sinon les publicités
reviennent dans ce navigateur uniquement.

## Un site est bloqué par erreur

Parfois, une liste de blocage contient un nom dont un site a besoin, et le site ne fonctionne
plus.

1. Dans l'administration web de Pi-hole, ouvrez le **Query Log**.
2. Trouvez les noms bloqués de votre appareil au moment du problème.
3. Cliquez sur **Allow** (Autoriser) à côté du nom. Le site fonctionne à nouveau à la requête
   suivante.

Seul un administrateur de Pi-hole peut le faire. Les utilisateurs sans le mot de passe le lui
demandent, avec le nom du site et l'heure.

Pour vérifier si l'appareil a encore l'ancienne réponse dans son cache, videz-le :

```sh
ipconfig /flushdns                  # Windows
resolvectl flush-caches             # Linux
sudo dscacheutil -flushcache        # macOS
```
