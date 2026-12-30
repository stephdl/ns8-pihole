# DNS recursivo

[English](../recursive-dns.md) · [Français](../fr/recursive-dns.md) · **Español** · [Italiano](../it/recursive-dns.md) · [Deutsch](../de/recursive-dns.md)

Qué hace Pi-hole con la opción **Resolución recursiva**. La página tiene tres partes, una por
tipo de lector:

- [Para los dispositivos](#para-los-dispositivos): quien configura la red y la usa.
- [Para el administrador](#para-el-administrador): quien gestiona el módulo en NS8.
- [Dentro del módulo](#dentro-del-módulo): quien lee o modifica el código.

Los ejemplos usan la instancia `pihole1` y la dirección de nodo `192.168.1.10`.

## Para los dispositivos

Pi-hole no conoce la dirección de todos los nombres de Internet. Para cada nombre que no
bloquea, pregunta a otro servidor. Con la resolución recursiva activada, ese servidor es
Unbound, un resolvedor que se ejecuta junto a Pi-hole en el mismo nodo. Unbound busca la
respuesta él mismo, en los servidores propietarios de cada dominio. Ningún resolvedor público,
como Google o Cloudflare, ve los nombres que consultan sus dispositivos.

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

Nada cambia en los dispositivos. Siguen teniendo `192.168.1.10` como servidor DNS, y los
nombres bloqueados siguen respondiendo `0.0.0.0`. La configuración del router y de los
dispositivos está en la [guía del cliente](client-guide.md).

Puede que note dos cosas:

- La primera visita a un sitio que nadie de la red ha visitado puede tardar una fracción de
  segundo más. Unbound debe preguntar a varios servidores. Las visitas siguientes salen de su
  caché.
- Unbound comprueba las firmas de los dominios que firman su DNS, lo que se llama DNSSEC.
  Cuando una firma es incorrecta, el nombre no se resuelve, aunque puede que funcione en otra
  red. El dispositivo muestra un error como "no se ha encontrado el servidor". Indique al
  administrador el nombre y la hora. Una respuesta antigua puede ocultar el problema durante un
  día como máximo.

## Para el administrador

### Qué cambia la opción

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

Con la opción activada, Pi-hole envía a Unbound, y solo a Unbound, todos los nombres que no
bloquea y no conoce. No se recurre a ningún resolvedor público como alternativa. Si Unbound no
puede resolver, los dispositivos reciben la última respuesta conocida durante un día como
máximo, o ninguna respuesta.

Con la opción desactivada, Pi-hole usa los servidores upstream definidos en la administración
web, **Settings > DNS** (Configuración > DNS). El paso de activada a desactivada los restablece
y activa la comprobación DNSSEC de Pi-hole, como se explica más abajo. Un guardado posterior
con la opción desactivada no los toca.

Una instalación nueva tiene la opción activada. Una instalación actualizada desde una versión
sin la opción la tiene desactivada, así que conserva sus servidores upstream.

### Activarla o desactivarla

En la página Configuraciones, cambie **Resolución recursiva** y guarde. O bien:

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

Al guardar se reinician Pi-hole y Unbound. Las respuestas DNS se detienen durante unos
segundos.

```mermaid
flowchart TD
    S["Save the Settings page"] --> Q{"Recursive resolution?"}
    Q -- "on" --> W["upstream set to 127.0.0.1#35;5335<br/>Pi-hole DNSSEC check off"]
    Q -- "off, was on" --> B["upstream reset to 8.8.8.8, 8.8.4.4<br/>Pi-hole DNSSEC check on"]
    Q -- "off, was off" --> K["upstream servers and DNSSEC<br/>left as set in the web admin"]
    W --> E["an upstream changed in the web admin<br/>is replaced at the next save"]
```

**Cada guardado con la opción activada sustituye los servidores upstream.** Si define sus
propios servidores en la administración web mientras la opción está activada, el siguiente
guardado de la página Configuraciones vuelve a poner Unbound. Para conservar sus propios
servidores, desactive la opción y después defínalos en la administración web.

Cuando activa la opción, el módulo desactiva la comprobación DNSSEC de Pi-hole. La hace
Unbound, y una segunda comprobación solo costaría tiempo.

Cuando cambia la opción de activada a desactivada, el módulo vuelve a activar la comprobación
DNSSEC de Pi-hole, porque Unbound ya no la hace para Pi-hole. También restablece los servidores
upstream al valor predeterminado de Pi-hole, `8.8.8.8` y `8.8.4.4`. El módulo detiene
Unbound, así que un upstream que se quedara en `127.0.0.1#5335` no obtendría ninguna
respuesta.

**Desactivar la opción sustituye sus servidores upstream por el valor predeterminado de
Pi-hole.** Defina sus propios servidores en la administración web, **Settings > DNS**, después
de guardar. Un guardado con la opción ya desactivada no cambia nada.

### Qué necesita el nodo

Unbound habla con los servidores DNS de Internet desde el nodo. El nodo debe poder llegar a
cualquier dirección en el puerto 53, UDP y TCP, por IPv4. Unbound no usa IPv6 para llegar a
ellos. TCP es necesario para las respuestas grandes, que Unbound no envía por UDP para evitar
paquetes fragmentados.

No se abre ningún puerto nuevo en el nodo. Unbound solo escucha en `127.0.0.1:5335`, dentro
del pod de Pi-hole.

### Privacidad, y lo que no oculta

Ninguna empresa en particular ve ya todas sus consultas. Pero Unbound las envía sin cifrar por
el puerto 53. Su proveedor de Internet todavía puede leerlas, y cada servidor ve la parte del
nombre que le pertenece. Unbound envía solo la parte que cada servidor necesita: los servidores
raíz ven `.org`, no `www.example.org`.

### Nombres que se resuelven a direcciones privadas

Unbound descarta las respuestas de dominios de Internet que apuntan a una dirección de los
rangos de LAN `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `169.254.0.0/16`, `fd00::/8` y
`fe80::/10`. Esto ayuda contra un ataque llamado DNS rebinding. Otros rangos, como
`127.0.0.0/8` o `100.64.0.0/10`, no están en la lista y pasan. Si uno de sus dominios públicos
apunta a propósito a una dirección de la LAN, defínalo como registro DNS local en la
administración web de Pi-hole, **Settings > Local DNS Records** (Configuración > Registros DNS
locales). Pi-hole responde él mismo a sus registros locales, antes de preguntar a Unbound.

### Arranque sin Internet

Cuando el nodo arranca sin Internet, Unbound registra
`WARNING: trust anchor refresh failed, Unbound keeps the stored anchor` y arranca de todos
modos. Sigue ejecutándose durante el corte. Pi-hole sigue respondiendo a los nombres
bloqueados y a sus registros locales. La resolución vuelve sola, normalmente en los 30
segundos posteriores al restablecimiento del enlace.

Una comprobación de salud pide a Unbound su versión cada 30 segundos, lo que no requiere
Internet. Reinicia Unbound solo cuando está bloqueado.

`unbound-anchor` solo se ejecuta al arrancar. Si los nombres siguen fallando mucho después de
que el enlace haya vuelto, reinicie Unbound:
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

### Corte de Internet

Cuando Internet se cae, los nombres que aún están en la caché siguen respondiendo durante un
día como máximo después de su TTL. La primera respuesta puede tardar 2 segundos. Los nombres
que nadie había consultado antes no se resuelven. Los nombres bloqueados siguen bloqueados. Un
reinicio vacía la caché. Cuando el enlace vuelve, una respuesta nueva puede tardar unos 30
segundos en sustituir a la antigua. La página Estado muestra **Internet bloqueado** durante el
corte.

### Comprobarlo

Pregunte directamente a Unbound:

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 . SOA @127.0.0.1
```

La respuesta muestra `rcode: NOERROR`. Compruebe el upstream de Pi-hole:

```sh
runagent -m pihole1 podman exec --user pihole pihole-app pihole-FTL --config dns.upstreams
```

La respuesta es `[ 127.0.0.1#5335 ]` mientras la opción está activada.

Muestre el estado de salud de Unbound y sus registros:

```sh
runagent -m pihole1 podman ps
journalctl -t pihole-unbound -f
```

Una respuesta antigua puede ocultar un DNSSEC roto durante un día como máximo. Vacíe primero el
nombre, como se indica más abajo.

Un nombre falla en Pi-hole pero funciona en un resolvedor público: compruebe si su DNSSEC está
roto.

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 example.org @127.0.0.1
```

`rcode: SERVFAIL` aquí, junto con una respuesta de un resolvedor público, significa que Unbound
rechaza la firma. El propietario del dominio debe corregirlo. Mientras tanto, desactive la
opción si el nombre es necesario.

Unbound registra cada fallo con su motivo. Busque el nombre en el journal:

```sh
journalctl -t pihole-unbound | grep -E 'SERVFAIL|validation failure' | grep example.org
```

Tanto Unbound como Pi-hole conservan respuestas antiguas, por ejemplo después de que el propietario de
un dominio lo corrija. Elimine el nombre en Unbound y después vacíe la caché de Pi-hole, en
este orden:

```sh
runagent -m pihole1 podman exec pihole-unbound unbound-control flush example.org
runagent -m pihole1 podman exec pihole-app pihole reloaddns
```

`flush` elimina solo este nombre exacto. No use `flush_zone`: conserva las respuestas que ya
han caducado. Durante un corte, un nombre vaciado deja de responder.

### Copia de seguridad, restauración y actualización

La elección se guarda con los ajustes del módulo y vuelve con una restauración o un clon. Una
copia de seguridad hecha antes de que existiera la opción se restaura con la opción
desactivada. El volumen `unbound` no está en la copia de seguridad: solo contiene el ancla de
confianza DNSSEC, que Unbound reconstruye.

## Dentro del módulo

### Contenedores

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

`pihole-unbound` se construye en `build-images.sh` a partir de Alpine, con los paquetes
`unbound` y `drill`. `unbound/unbound.conf` y `unbound/entrypoint.sh` proceden del
repositorio. Las versiones de Alpine y Unbound están fijadas allí, y Renovate las sigue.

Ambos contenedores comparten el espacio de nombres de red del pod. Pi-hole llega a Unbound en
`127.0.0.1`, y el pod no publica ningún puerto para él.

### Una resolución

Pi-hole responde él mismo a los nombres bloqueados y a sus registros locales. Para el resto,
consulta su caché y después a Unbound. Unbound consulta su propia caché y luego recorre el
árbol desde la raíz.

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

Los ajustes de `unbound.conf` que hay detrás:

| Ajuste | Por qué |
| --- | --- |
| `interface: 127.0.0.1@5335`, `access-control: 127.0.0.0/8 allow` | solo Pi-hole, en el pod, puede preguntar |
| sin `forward-zone` | Unbound resuelve solo, sin ningún resolvedor público detrás |
| `do-ip6: no` | puede que el nodo no tenga ruta IPv6 a Internet |
| `qname-minimisation: yes` | cada servidor ve solo las etiquetas que necesita |
| `harden-glue`, `harden-dnssec-stripped` | descartan el glue fuera de zona y las respuestas a las que les han quitado las firmas |
| `edns-buffer-size: 1232` | sin UDP fragmentado, las respuestas grandes van por TCP |
| `prefetch: yes` | los nombres populares se actualizan antes de que caduque su entrada de caché |
| `serve-expired: yes` | cuando no llega una respuesta nueva en 1.8 segundos, se sirve la última conocida, durante un día como máximo después de su TTL |
| `private-address: ...` | las respuestas que apuntan a los rangos de LAN indicados se descartan, contra el DNS rebinding. Loopback y `100.64.0.0/10` no están en la lista |
| `auto-trust-anchor-file` | la clave raíz se mantiene actualizada en el volumen `unbound` (RFC 5011) |
| `infra-host-ttl: 60`, `infra-keep-probing: yes`, `val-bogus-ttl: 30` | temporizadores cortos, para que Unbound se recupere rápido tras un arranque sin Internet |

### Arranque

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

`pihole.service` inicia las dos unidades de contenedor. `pihole-unbound.service` arranca
antes que `pihole-app.service`, pero es `Type=forking` en torno a `podman run -d`: systemd
continúa cuando el contenedor existe, no cuando Unbound está a la escucha. El entrypoint
ejecuta primero `unbound-anchor`, hasta 20 segundos. Hasta que Unbound escuche en 5335, las
consultas que Pi-hole reenvía fallan.

`unbound-anchor` sale con 1 cuando ha actualizado el ancla, lo que es un éxito. Un fallo puede
salir con 0 y solo se ve en la salida detallada, así que el entrypoint también busca en ella
`fail` o `error`.

La comprobación de salud ejecuta `drill -p 5335 version.bind CH TXT @127.0.0.1` y acepta
cualquier `rcode`. Empieza a los 60 segundos, se ejecuta cada 30 segundos con un tiempo de
espera de 10 segundos, y reinicia el contenedor tras 3 fallos
(`--health-on-failure restart`).

### Cómo se define el upstream de Pi-hole

La elección se guarda en el entorno del módulo como `RECURSIVE_RESOLUTION`, `True` o `False`.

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

`RECURSIVE_RESOLUTION_PREVIOUS` es el último valor que el paso 85 aplicó con éxito. El paso 85
lo escribe al final, en todas las ramas. Una ejecución fallida no lo modifica, así que el
siguiente guardado reintenta el cambio.
`configure-module/10configure_environment_vars` lo crea a partir de `RECURSIVE_RESOLUTION`
cuando falta. Una restauración, un clon, una instalación antigua y un guardado sin el campo dan
valores iguales, así que ninguno de ellos es un cambio.

`configure-module/85recursive_resolution` se ejecuta después del reinicio del pod. Cuando
ninguno de los dos valores es `True`, termina y no cambia nada. En caso contrario:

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

La lista predeterminada es la que escribe `start.sh` de la imagen de Pi-hole cuando
`dns.upstreams` está vacío. `pihole-FTL` no tiene ningún comando para restablecer una clave,
así que el paso escribe él mismo la lista.

El paso espera una respuesta DNS, no al proceso. El `start.sh` de la imagen de Pi-hole escribe
sus propios valores predeterminados con llamadas cortas a `pihole-FTL` antes de arrancar el
daemon. Cuando `dns.upstreams` está vacío, una de ellas pone los servidores de Google. Lo que
se escribiera demasiado pronto podría sobrescribirse.

El upstream se escribe con `pihole-FTL --config`, no con una variable
`FTLCONF_dns_upstreams`. Una variable haría que el campo fuera de solo lectura en la
administración web, también con la opción desactivada. El valor se almacena en `pihole.toml`,
en el volumen `etc`, así que sobrevive a reinicios y actualizaciones sin necesidad del paso.

### Pruebas

`tests/pihole.robot` comprueba que:

- el puerto 5335 no está publicado en el nodo,
- una instalación nueva tiene la opción activada, con `[ 127.0.0.1#5335 ]` como upstream y
  `dns.dnssec` en false,
- una instalación actualizada tiene la opción desactivada y conserva su upstream,
- el DNS vuelve a responder en menos de 120 segundos tras un arranque sin Internet, con el DNS
  y HTTPS salientes bloqueados,
- un corte de más de 3 minutos no reinicia Unbound,
- `get-health` informa del puerto 53 saliente como `ok`, `blocked` durante un corte, y null
  con la opción desactivada,
- en un corte, un nombre cuyo TTL ha vencido sigue respondiendo desde Unbound, y un nombre
  denegado sigue bloqueado,
- desactivar la opción activa `dns.dnssec` y restablece el upstream a `[ 8.8.8.8, 8.8.4.4 ]`,
- volver a guardar con la opción desactivada conserva `dns.dnssec` y un upstream definido a
  mano,
- el volumen `unbound` no está en la copia de seguridad.
