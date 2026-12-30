# ns8-pihole

[English](README.md) · **Français** · [Español](README.es.md) · [Italiano](README.it.md) · [Deutsch](README.de.md)

[Pi-hole](https://pi-hole.net) pour [NethServer 8](https://github.com/NethServer/ns8-core).
Pi-hole répond aux requêtes DNS de votre réseau et bloque les noms des serveurs de publicité et
de pistage connus. Chaque appareil qui l'utilise comme serveur DNS est protégé, sans rien à
installer dessus.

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

Le module ne distribue pas d'adresses. Votre routeur, ou le serveur DHCP de votre réseau, doit
donner aux appareils l'adresse du nœud NS8 comme serveur DNS. Sans cela, rien n'utilise
Pi-hole.

## Documentation

- [Guide de l'administrateur](docs/fr/admin-guide.md) : pour l'administrateur NS8. Installation,
  paramètres, DNS amont, DNS sur TLS, sécurité du port 53, sauvegarde, dépannage.
- [Guide des clients](docs/fr/client-guide.md) : pour la personne qui configure les appareils.
  Diriger le routeur ou un ordinateur vers Pi-hole, utiliser le DNS sur TLS sur les téléphones
  et les portables, vérifier que cela fonctionne, et que faire quand un site est bloqué.
- [Architecture](docs/fr/architecture.md) : conteneurs, ports, fichiers, sauvegarde et actions.
- [DNS récursif](docs/fr/recursive-dns.md) : ce que Pi-hole fait avec Unbound, pour les appareils,
  l'administrateur et le code.

## Démarrage rapide

Le module nécessite NethServer 8 core 3.20.1 ou plus récent.

```sh
add-module ghcr.io/stephdl/pihole:latest 1
```

La commande renvoie le nom de l'instance, par exemple `pihole1`. Remplissez ensuite la page
Paramètres, ou exécutez :

```sh
api-cli run module/pihole1/configure-module --data '{"host": "pihole.example.org", "http2https": true, "lets_encrypt": false, "webpassword": "Choose,a-Pass1"}'
```

Ouvrez `https://pihole.example.org/admin` et connectez-vous avec le mot de passe. Définissez
ensuite l'adresse du nœud comme serveur DNS dans votre routeur, voir le
[guide des clients](docs/fr/client-guide.md).

## Limites connues

- Une seule instance par nœud : elle prend le port 53.
- Le module ne peut pas démarrer sur un nœud où un autre serveur DNS utilise déjà le port 53, comme
  Samba.
- Le serveur DHCP de Pi-hole ne peut pas fonctionner. Un autre serveur DHCP doit donner Pi-hole
  comme serveur DNS.
- Par défaut, le port 53 ne répond qu'aux réseaux privés (10.0.0.0/8, 172.16.0.0/12,
  192.168.0.0/16, 100.64.0.0/10, fc00::/7, fe80::/10). L'option
  **Répondre au DNS sur le port 53 depuis tout réseau** fait de Pi-hole un résolveur public :
  bloquez alors le port 53 sur le routeur ou dans le pare-feu du fournisseur.

## Tests

Les tests Robot Framework de [tests/](tests/) installent le module, le configurent, vérifient la
page de connexion, la réponse DNS sur le port 53, les services, que le mot de passe n'est jamais
relu, et qu'une configuration sans mot de passe le conserve. La CI les exécute dans une machine
virtuelle QEMU après chaque construction d'image. Les cas de l'interface graphique s'exécutent à
la demande, ou quand Renovate modifie l'interface.

Le programme de lancement des tests se trouve dans `ns8-github-actions`. Installez-le une fois :

```sh
curl -o /tmp/run-ns8-tests https://raw.githubusercontent.com/NethServer/ns8-github-actions/v1/scripts/test-module.sh
install -m 0755 -Z /tmp/run-ns8-tests ~/.local/bin
```

Puis, depuis ce répertoire :

```sh
run-ns8-tests <leader address> ghcr.io/stephdl/pihole:latest
```

Ajoutez `RUN_UI_TESTS=true` pour exécuter aussi les cas marqués `ui`.

Les tests unitaires du code du module se trouvent dans [tests/unit/](tests/unit/). Ils ne
nécessitent que podman et s'exécutent sur Python 3.11 et 3.13, les versions du core NS8. La CI
les exécute avant chaque construction d'image. `tests/unit/run.sh unbound` vérifie
`unbound/unbound.conf` avec la version d'Unbound de l'image.

```sh
tests/unit/run.sh
```

## Traductions

L'interface est traduite en anglais, français, italien, allemand, espagnol, portugais, portugais
du Brésil, basque et arabe, dans `ui/public/i18n/<lang>/translation.json`. Ce README et les
pages de `docs/` sont traduits en français, espagnol, italien et allemand, dans
`README.<lang>.md` et `docs/<lang>/`.
