# Arquitectura

[English](../architecture.md) · [Français](../fr/architecture.md) · **Español** · [Italiano](../it/architecture.md) · [Deutsch](../de/architecture.md)

Cómo funciona ns8-pihole por dentro. Para el uso diario del módulo, consulte la
[guía del administrador](admin-guide.md).

## Red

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

El pod publica el puerto 53, TCP y UDP, en todas las direcciones del nodo. El cortafuegos
limita quién llega a él. `bin/apply-dns-firewall` gestiona todo el estado del cortafuegos del
módulo, y lo ejecutan `create-module`, `configure-module` y el hook de actualización
`18dns_any_network`:

- `DNS_ANY_NETWORK=False`, el valor predeterminado: 12 reglas ricas en la zona predeterminada
  aceptan 53/tcp y 53/udp desde `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`,
  `100.64.0.0/10`, `fc00::/7` y `fe80::/10`. El servicio público con el nombre de la instancia
  contiene solo `853/tcp` cuando DNS sobre TLS está activado. En caso contrario se elimina.
- `DNS_ANY_NETWORK=True`: el servicio público contiene 53/tcp y 53/udp, más `853/tcp` con DNS
  sobre TLS, y las reglas ricas se eliminan.

El script añade las reglas nuevas antes de eliminar las antiguas, así que la LAN conserva el
puerto 53 durante un cambio. Guarda los puertos de servicio aplicados en `DNS_FW_PORTS`:
`remove-public-service` falla con un servicio ya desaparecido, así que solo se ejecuta cuando
el servicio aún existe. Pi-hole se ejecuta con `FTLCONF_dns_listeningMode=all`. El reenvío de
puertos rootless oculta la dirección del cliente al contenedor, así que el filtro debe estar en
el cortafuegos del nodo.

El core asigna un puerto TCP. El pod publica en `127.0.0.1` el servidor web de Pi-hole con ese
puerto, detrás de Traefik. `configure-module` define la ruta de Traefik para `host`.

Unbound escucha en `127.0.0.1:5335`. Los contenedores del pod comparten un mismo espacio de
nombres de red, así que Pi-hole llega a él ahí, y el pod no publica ningún puerto para él.

El puerto 53 es la razón de `org.nethserver.max-per-node=1`.

## Componentes

| Contenedor | Imagen | Función |
| --- | --- | --- |
| `pihole-app` | `docker.io/pihole/pihole`, etiqueta fijada en `build-images.sh` | servidor DNS, listas de bloqueo, administración web |
| `pihole-unbound` | `ghcr.io/stephdl/pihole-unbound`, construida a partir de Alpine en `build-images.sh` | resolvedor recursivo para Pi-hole |

### Unidades de systemd

`pihole.service` crea el pod e inicia `pihole-unbound.service` y después `pihole-app.service`.
`pihole-unbound.service` solo arranca mientras la resolución recursiva está activada:
`configure-module` la habilita, o la deshabilita y la detiene.
El contenedor `pihole-app` recibe:

| Ajuste | Valor |
| --- | --- |
| `FTLCONF_webserver_api_password` | la contraseña web, desde `state/password.env` |
| `FTLCONF_dns_listeningMode` | `all` |
| `TZ` | `UTC` |
| `VIRTUAL_HOST` | el nombre de host |
| `IPv6` | `true` |

Los servidores upstream no se definen con una variable. Una variable `FTLCONF_dns_upstreams`
haría que el campo fuera de solo lectura en la administración web.

### Unbound

La imagen `pihole-unbound` es Alpine con los paquetes `unbound` y `drill`.
`unbound/unbound.conf` y `unbound/entrypoint.sh` proceden del repositorio. Antes de que Unbound
arranque, el entrypoint:

1. copia el ancla de confianza raíz DNSSEC de la imagen al volumen `unbound`, solo cuando el
   volumen no tiene ninguna,
2. la actualiza con `unbound-anchor`, con un límite de 20 segundos. Un fallo imprime
   `WARNING: trust anchor refresh failed, Unbound keeps the stored anchor` y el arranque
   continúa.

Unbound mantiene el ancla actualizada en el volumen con `auto-trust-anchor-file`. Unos
temporizadores de reintento cortos (`infra-host-ttl: 60`, `infra-keep-probing: yes`,
`val-bogus-ttl: 30`) le permiten recuperarse tras un arranque sin Internet.

`serve-expired: yes` mantiene utilizable una respuesta durante 86400 segundos después de su
TTL. Unbound intenta primero obtener una nueva durante 1800 ms y después envía la antigua con
un TTL de 30 como máximo. Estos tres valores son los predeterminados de Unbound, y una prueba
unitaria los comprueba. Pi-hole tiene su propia caché por delante: durante una hora después del
TTL (`dns.cache.optimizer`), entrega su copia antigua de inmediato y consulta a Unbound en
segundo plano.

Una comprobación de salud de podman pide a Unbound su versión, `version.bind`, cada 30
segundos. Unbound responde con un rechazo, sin Internet, y cualquier respuesta vale. Tras 3
fallos, podman reinicia el contenedor (`--health-on-failure restart`). Esto es para un Unbound
bloqueado. Un corte no lo reinicia. `unbound-anchor` solo se ejecuta al arrancar, así que un
ancla de confianza antigua puede requerir un reinicio a mano.

### Resolución recursiva

El campo `recursive_resolution` se almacena como `RECURSIVE_RESOLUTION` (`True` o `False`) en
el entorno del módulo. `create-module` lo pone en `True`.
`update-module.d/10recursive_resolution` lo pone en `False` cuando falta, así que una
instalación actualizada conserva sus servidores upstream.

Cuando es `True`, `configure-module/85recursive_resolution` espera a `pihole-FTL` y después
ejecuta:

```sh
pihole-FTL --config dns.upstreams '["127.0.0.1#5335"]'
pihole-FTL --config dns.dnssec false
```

Vuelve a leer ambos valores y falla si difieren. Cuando es `False` y el último valor aplicado
también era `False`, el paso no cambia nada. Cuando pasa de `True` a `False`, ejecuta:

```sh
pihole-FTL --config dns.upstreams '["8.8.8.8", "8.8.4.4"]'
pihole-FTL --config dns.dnssec true
```

Estos son los valores predeterminados de Pi-hole. El paso vuelve a leer ambos valores y falla
si difieren.

`RECURSIVE_RESOLUTION_PREVIOUS` contiene el último valor que el paso aplicó con éxito. El paso
lo escribe al final, en todas las ramas. `configure-module/10configure_environment_vars` lo
crea a partir de `RECURSIVE_RESOLUTION` cuando falta, así que una restauración, un clon y una
instalación antigua no ven ningún cambio. Un cambio fallido se reintenta en el siguiente
guardado. Los diagramas de una resolución, del arranque y de este paso están en
[DNS recursivo](recursive-dns.md).

La contraseña web pasa por `state/password.env`, no por el entorno del módulo, así que no acaba
en Redis. Las pruebas lo comprueban.

## Archivos y volúmenes

| Ruta | Contenido |
| --- | --- |
| volumen `etc` | todo el `/etc` del contenedor: ajustes de Pi-hole, listas, base de datos de consultas |
| volumen `unbound` | el ancla de confianza raíz DNSSEC de Unbound, no incluida en la copia de seguridad |
| `state/password.env` | la contraseña web |
| `state/environment` | host, Let's Encrypt, redirección, resolución recursiva, puertos |

`pihole-app` monta el volumen `etc` con `:z`. En un nodo con SELinux, un archivo de lista
descargado por Pi-hole puede conservar la etiqueta privada de su contenedor. El contenedor
siguiente no puede leerlo, y `pihole -g` deja entonces una base de datos vacía. Con `:z`,
podman devuelve la etiqueta compartida a todos los archivos en cada arranque.

## Smarthost

Antes de cada arranque, `discover-smarthost` escribe los ajustes del smarthost del clúster en
`state/smarthost.env`, y el evento `smarthost-changed` recarga el servicio. Ningún contenedor
lee este archivo: Pi-hole no envía correo. Esta parte viene de la plantilla de módulo.

## Copia de seguridad y restauración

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

`etc/state-include.conf` incluye el volumen `etc` y `state/password.env`. El volumen `unbound`
queda fuera. `restore-module` vuelve a copiar los ajustes de host, Let's Encrypt, redirección y
resolución recursiva, y después ejecuta `configure-module` con la contraseña restaurada.
`clone-module` hace lo mismo con los ajustes del origen. Lee `DOT_ENABLED` y `DNS_ANY_NETWORK`
de `environment.clone-module`, porque el core solo copia las variables que `create-module` no
había definido ya en el destino.

## Actualización

`update-module.d/10recursive_resolution` pone `RECURSIVE_RESOLUTION` en `False` cuando falta.
Después habilita `pihole-unbound.service` cuando la opción está activada, y lo deshabilita
cuando está desactivada. `update-module.d/18dns_any_network` pone `DNS_ANY_NETWORK` en `False`
cuando falta y ejecuta `bin/apply-dns-firewall`, así que el puerto 53 queda limitado a las
redes privadas sin necesidad de volver a configurar. El core solo registra un hook fallido y la
actualización continúa. En ese caso, el cortafuegos queda como lo dejó el script, hasta que el
siguiente guardado de la página Configuraciones lo vuelva a aplicar. Después,
`update-module.d/20restart` reinicia el pod con las nuevas imágenes. El reinicio solo arranca
Unbound cuando está habilitado.

`update-module.d/30refill_gravity` se ejecuta después del reinicio. Ejecuta `pihole -g` cuando
la base de datos gravity no tiene ningún dominio y hay al menos una lista de bloqueo
habilitada. No toca una instancia detenida. Espera 120 segundos como máximo al contenedor y al
DNS, y `pihole -g` dispone de 300 segundos como máximo. `pihole -g` termina con 0 incluso
cuando fallan todas las descargas, así que el hook vuelve a leer la base de datos para conocer
el resultado. Un fallo es solo una advertencia en el journal, y la actualización continúa.

## Acciones

| Acción | Qué hace |
| --- | --- |
| `create-module` | activa la resolución recursiva, abre 53/tcp y 53/udp a las redes privadas |
| `configure-module` | comprueba el host, escribe la contraseña y la elección de resolución recursiva, define la ruta, reinicia el pod, define el upstream de Pi-hole cuando la resolución recursiva está activada, restablece el upstream y activa la comprobación DNSSEC cuando pasa de activada a desactivada |
| `get-configuration` | host, redirección, Let's Encrypt, resolución recursiva, si el puerto 53 está ocupado, nunca la contraseña |
| `clone-module`, `restore-module` | vuelven a configurar con los ajustes guardados |
| `destroy-module` | elimina la ruta, las reglas ricas del 53 y el servicio público |
