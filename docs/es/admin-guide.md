# Guía del administrador

[English](../admin-guide.md) · [Français](../fr/admin-guide.md) · **Español** · [Italiano](../it/admin-guide.md) · [Deutsch](../de/admin-guide.md)

Esta guía es para el administrador de NS8 que gestiona el módulo. La configuración de los
dispositivos está en la [guía del cliente](client-guide.md). El funcionamiento interno del
módulo está en [arquitectura](architecture.md).

Los ejemplos usan la instancia `pihole1`.

## Antes de instalar

Pi-hole necesita el puerto 53, TCP y UDP, en el nodo. Elija un nodo donde no se ejecute ningún
otro servidor DNS. Un controlador de dominio Samba, dnsmasq u otro Pi-hole en el mismo nodo ya
lo ocupa. La página Configuraciones muestra entonces **Un servidor DNS está en ejecución** y no
le permite guardar.

Solo puede ejecutarse una instancia por nodo.

La dirección del nodo no debe cambiar: todos los dispositivos consultan a Pi-hole en esta
dirección. Asigne al nodo una dirección fija, o una reserva DHCP en su router.

## Instalación

```sh
add-module ghcr.io/stephdl/pihole:latest 1
```

La salida del comando devuelve el nombre de la instancia, por ejemplo `pihole1`.

## Configuración

Rellene la página Configuraciones, o ejecute `configure-module`:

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

`host`, `http2https` y `lets_encrypt` son obligatorios. Los demás campos son opcionales.

- `host`: nombre de host de la administración web, con al menos un punto. No debe estar usado
  por otra ruta de Traefik.
- `http2https`: redirigir HTTP a HTTPS (true/false).
- `lets_encrypt`: solicitar un certificado Let's Encrypt (true/false). Necesita un nombre
  público que apunte al nodo.
- `webpassword`: contraseña de la administración web de Pi-hole. Obligatoria la primera vez.
  Omítala más adelante para conservar la actual. La página Configuraciones pide al menos 8
  caracteres, con minúsculas y mayúsculas, un número y un símbolo, y la pide dos veces. Después
  de la primera vez, active **Cambiar la contraseña de la administración web** para definir una
  nueva.
- `recursive_resolution`: resolver los nombres con el resolvedor Unbound del módulo
  (true/false). Omítalo para conservar la elección actual. Consulte
  [Servidores DNS upstream](#servidores-dns-upstream).
- `dot_enabled`: responder DNS sobre TLS en el puerto 853 (true/false). Necesita `lets_encrypt`
  a true, o un certificado subido a Traefik para `host`. Omítalo para conservar la elección
  actual. Consulte [DNS sobre TLS](#dns-sobre-tls).
- `dns_any_network`: responder DNS en el puerto 53 desde cualquier red, como resolvedor público
  (true/false). Desactivado por defecto: solo las redes privadas pueden consultar el puerto 53.
  Omítalo para conservar la elección actual. Consulte
  [Seguridad del puerto 53](#seguridad-del-puerto-53).

Al guardar se reinicia Pi-hole. Las respuestas DNS se detienen durante unos segundos.

Lea la configuración con:

```sh
api-cli run module/pihole1/get-configuration
```

Nunca devuelve la contraseña web.

## Página Estado

La tarjeta de estado de salud de la página Estado muestra el estado de Pi-hole, Unbound y el
pod, el modo upstream y si el puerto 53 está a la escucha. Una advertencia aparece arriba
cuando Unbound no se está ejecutando o no está saludable. Saludable significa que Unbound
responde, no que Internet sea accesible.

**DNS saliente (puerto 53)** indica si Unbound puede llegar a Internet. **Internet bloqueado**
significa que ningún servidor raíz responde en el puerto 53, ni por UDP ni por TCP. La página
tarda entonces unos 12 segundos en mostrar el estado de salud, y no se reinicia nada. Vuelva a
cargar la página después del corte.

Con la resolución recursiva desactivada, Unbound no se ejecuta y aparece como desactivado, y
el puerto 53 saliente no se comprueba. Lea los mismos datos con:

```sh
api-cli run module/pihole1/get-health --data '{}'
```

## La administración web

Abra `https://pihole.example.org/admin`, o el botón **Abrir pihole** de la página Estado, e
inicie sesión con la contraseña. Todo lo relativo al filtrado se configura allí: las listas de
bloqueo, los dominios permitidos y denegados, los servidores DNS upstream, los registros DNS
locales y el registro de consultas.

## Servidores DNS upstream

Pi-hole envía los nombres permitidos a servidores DNS upstream. La opción **Resolución
recursiva** de la página Configuraciones los elige. Los detalles están en
[DNS recursivo](recursive-dns.md).

### Resolución recursiva activada

El módulo ejecuta Unbound, un resolvedor recursivo, en el mismo pod que Pi-hole. Unbound
consulta él mismo a los servidores raíz y a los servidores de cada dominio. Ningún resolvedor
público ve sus consultas, y no se recurre a ninguno como alternativa. Unbound solo escucha en
`127.0.0.1:5335` dentro del pod. No se abre ningún puerto nuevo en el nodo.

Cuando guarda la página Configuraciones con la opción activada, el módulo establece el upstream
de Pi-hole en `127.0.0.1#5335` y desactiva la comprobación DNSSEC de Pi-hole. Unbound ya
comprueba DNSSEC.

**Cada guardado con la opción activada sobrescribe los servidores upstream.** Si los cambió en
la administración web, **Settings > DNS** (Configuración > DNS), el siguiente guardado de la
página Configuraciones vuelve a poner `127.0.0.1#5335`. Para conservar sus propios servidores
upstream, desactive la opción y después defínalos en la administración web.

Una instalación nueva tiene la opción activada.

Unbound necesita llegar a Internet por el puerto 53, UDP y TCP. Si el nodo arranca sin
Internet, Unbound registra una advertencia y arranca con el ancla de confianza que ya tiene.
Sigue ejecutándose durante el corte, y la resolución vuelve sola, normalmente en los 30
segundos posteriores al restablecimiento del enlace.

Durante un corte, los nombres que aún están en la caché siguen respondiendo durante un día como
máximo. Una respuesta antigua también puede ocultar un dominio cuyo DNSSEC está roto:
[vacíe su nombre](recursive-dns.md#comprobarlo) para ver el fallo.

Compruébelo con:

```sh
runagent -m pihole1 podman exec pihole-unbound drill -D -p 5335 . SOA @127.0.0.1
```

La respuesta muestra `rcode: NOERROR` cuando Unbound resuelve.

### Resolución recursiva desactivada

Unbound no se ejecuta. Cuando cambia la opción de activada a desactivada, el módulo detiene
Unbound, activa la comprobación DNSSEC de Pi-hole y restablece los servidores upstream al valor
predeterminado de Pi-hole, los servidores de Google `8.8.8.8` y `8.8.4.4`. Defina sus propios
servidores en la administración web, **Settings > DNS**, después de guardar.

Un guardado con la opción ya desactivada no cambia nada. Los servidores upstream y la elección
de DNSSEC que usted defina en la administración web se conservan tras guardar, reiniciar y
actualizar.

Los servidores de Google son los de reserva de la imagen original, `docker-pi-hole`. El módulo
escribe la misma lista al hacer el cambio, para que Pi-hole siga respondiendo.

Una instalación actualizada desde una versión sin esta opción conserva sus servidores
upstream, y la opción queda desactivada. Actívela en la página Configuraciones cuando quiera
usarla.

## DNS sobre TLS

La opción **DNS sobre TLS** de la página Configuraciones responde a consultas DNS cifradas en
el puerto 853, TCP. El DNS privado de Android y otros clientes DoT pueden usarla. Una
instalación nueva tiene la opción desactivada, y el puerto 853 permanece cerrado.

Los clientes DoT comprueban el certificado, así que debe ser de confianza. Active **Let's
Encrypt**, o suba un certificado para el nombre de host en **Configuración > Certificados TLS**
de la administración del clúster. Un certificado subido cubre el nombre de host cuando uno de
sus nombres es el propio nombre de host, o el comodín de su dominio padre: `*.example.org`
cubre `pihole.example.org`. Sin ninguno de los dos, el módulo rechaza `dot_enabled` a true con
el error de validación `dot_requires_certificate`. `get-configuration` devuelve
`custom_certificate: true` cuando un certificado subido cubre el nombre de host guardado.

El puerto 853 sirve el certificado del nombre de host de la página Configuraciones, el mismo
que la administración web. Apunte los clientes DoT a este nombre. Cuando Traefik renueva o
sustituye el certificado, el puerto 853 lo sigue.

Cuando la opción está activada, el módulo abre 853/tcp en el cortafuegos del nodo a todas las
redes. Desactívela para cerrarlo. La opción del puerto 53 de
[Seguridad del puerto 53](#seguridad-del-puerto-53) no cambia el 853.

### Quién puede llegar al puerto 853

El puerto 853 está abierto a cualquier origen por diseño. DoT funciona sobre TCP y TLS, así que
la dirección de origen no se puede falsificar y no hay amplificación, a diferencia del DNS sin
cifrar en el puerto 53. Pero cualquiera que llegue al puerto 853 puede consultar a Pi-hole.
Además, todos los clientes DoT comparten un único límite de tasa, porque todos aparecen como
`127.0.0.1` (`dns.rateLimit`, 1000 consultas cada 60 segundos por defecto). Un solo cliente muy
activo u hostil puede hacer que se rechacen todos los dispositivos DoT. Si solo redes conocidas
necesitan DoT, restrinja las direcciones de origen en el cortafuegos de su proveedor o en su
router. Un límite por IP está previsto por separado.

Un pequeño proxy TLS en el pod recibe las consultas DoT y las pasa a Pi-hole, así que las
listas de bloqueo se siguen aplicando. Pi-hole ve que todas las consultas DoT proceden de
`127.0.0.1`:

- El registro de consultas muestra `127.0.0.1` como cliente en todas las consultas DoT.
- Los grupos por cliente no se aplican a los clientes DoT. Reciben el grupo predeterminado.
- Todas las consultas DoT comparten un mismo cupo del límite de tasa. Pi-hole permite 1000
  consultas cada 60 segundos por cliente por defecto (`dns.rateLimit`). Con muchos
  dispositivos DoT, auméntelo en la administración web,
  **Settings > All settings > DNS** (Configuración > Todos los ajustes > DNS).

Si otro proceso ya ocupa el puerto 853 en el nodo, la página Configuraciones muestra una
advertencia y el guardado falla con el error de validación `dot_port_in_use`.
`get-configuration` devuelve `dot_port_bound: true` en ese caso. Localice el proceso con
`ss -ltnp 'sport = :853'`, deténgalo y vuelva a guardar. Mientras tanto, Pi-hole sigue
ejecutándose en el puerto 53.

## Sin DHCP de Pi-hole

El módulo no permite que Pi-hole reparta direcciones. Su servidor DHCP necesita permisos que un
contenedor rootless no tiene, y el módulo no publica ningún puerto DHCP. Mantenga el servidor
DHCP de su router y haga que entregue la dirección del nodo como servidor DNS. Los pasos están
en la [guía del cliente](client-guide.md#el-router).

## Seguridad del puerto 53

```mermaid
flowchart LR
    L["Private networks"] -- "53" --> N["NS8 node<br/>port 53"]
    I["Internet"] -- "53" --> F{"Answer DNS on port 53<br/>from any network"}
    F -- "off (default)" --> X["dropped by the<br/>node firewall"]
    F -. "on" .-> N
```

Por defecto, el cortafuegos del nodo acepta el puerto 53, TCP y UDP, solo desde redes
privadas:

- IPv4: `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16` y `100.64.0.0/10` (NAT de operador,
  Tailscale).
- IPv6: `fc00::/7` (local única) y `fe80::/10` (enlace local).

El módulo añade una regla rica de cortafuegos por red y protocolo, 12 reglas en total, en la
zona predeterminada. Compruébelas con `firewall-cmd --list-rich-rules`. Una consulta desde
cualquier otra dirección no obtiene respuesta, así que un nodo con dirección pública no es un
resolvedor abierto.

La opción **Responder DNS en el puerto 53 desde cualquier red** de la página Configuraciones,
`dns_any_network` en `configure-module`, abre el puerto 53 a todas las direcciones. El módulo
pone entonces 53/tcp y 53/udp en su servicio público, con el nombre de la instancia, y elimina
las reglas ricas. Pi-hole se convierte en un resolvedor público. Un resolvedor abierto se usa
de forma abusiva para atacar a terceros. Actívela solo cuando los clientes estén fuera de estas
redes, por ejemplo una LAN con direcciones públicas, y bloquee el puerto 53 desde Internet en
el cortafuegos de su proveedor. Estas reglas no cubren el puerto 853, que tiene su propia
opción y su propia exposición. Consulte
[Quién puede llegar al puerto 853](#quién-puede-llegar-al-puerto-853).

Cada guardado de la página Configuraciones vuelve a aplicar las reglas. Cuando la opción está
desactivada y DNS sobre TLS también, al servicio público del módulo no le queda ningún puerto y
el módulo lo elimina: `firewall-cmd --info-service=pihole1` falla entonces. Las reglas solo
existen en la zona predeterminada. Una interfaz en otra zona personalizada no las recibe.

## Copia de seguridad, restauración y clonación

La copia de seguridad contiene el volumen `etc`, con toda la configuración de Pi-hole y su base
de datos, y la contraseña web. Los ajustes del módulo se incluyen con ella. El volumen
`unbound` no está en la copia de seguridad: solo contiene el ancla de confianza DNSSEC, que
Unbound reconstruye.

Una restauración vuelve a ejecutar `configure-module` con el host, la redirección y las
elecciones de resolución recursiva, DNS sobre TLS y puerto 53 guardados, y la contraseña
guardada. Una copia de seguridad hecha antes de la opción de resolución recursiva se restaura
con la opción desactivada. Una copia hecha antes de la opción del puerto 53 se restaura con el
puerto 53 limitado a las redes privadas. Un clon conserva el host, la redirección y las
elecciones de DNS sobre TLS y puerto 53 del origen, y su contraseña. El nodo de destino debe
tener libre el puerto 53.

Una restauración, una clonación y un traslado desactivan Let's Encrypt, porque el DNS puede
seguir apuntando al nodo antiguo. Actívelo de nuevo en Configuraciones cuando el nombre de host
apunte al nuevo. DNS sobre TLS también se desactiva si usaba ese certificado.

## Actualización

Una actualización reinicia Pi-hole y Unbound con las nuevas imágenes. La etiqueta de la imagen
de Pi-hole, la base Alpine y la versión de Unbound están fijadas en `build-images.sh` y
Renovate las sigue.

La actualización a la versión con la opción del puerto 53 limita el puerto 53 a las redes
privadas, sin necesidad de guardar la página Configuraciones. Un Pi-hole que respondía a
clientes fuera de estas redes deja de responderles. Active **Responder DNS en el puerto 53
desde cualquier red** para volver a abrirlo.

Si hay listas de bloqueo habilitadas pero a Pi-hole no le queda ningún dominio bloqueado, la
actualización vuelve a descargar las listas. Esto puede añadir unos minutos a la
actualización. Si falla, la actualización se completa igualmente y el journal del nodo
contiene una advertencia. Descargue entonces las listas a mano:

```sh
runagent -m pihole1 podman exec pihole-app pihole -g
```

## Desinstalación

```sh
remove-module --no-preserve pihole1
```

El módulo cierra el puerto 53, elimina sus reglas de cortafuegos y elimina su ruta. Apunte
antes sus dispositivos a otro servidor DNS, o perderán la resolución de nombres.

## Resolución de problemas

Compruebe que Pi-hole responde, desde un ordenador de la LAN. Sustituya `192.168.1.10` por la
dirección del nodo:

```sh
nslookup example.org 192.168.1.10
nslookup adservice.google.com 192.168.1.10
```

El primero da una dirección real. El segundo da `0.0.0.0` si el nombre está en una lista de
bloqueo.

Muestre el entorno del módulo:

```sh
runagent -m pihole1 env
```

Muestre los contenedores y después abra una shell en Pi-hole:

```sh
runagent -m pihole1 podman ps
runagent -m pihole1 podman exec -ti pihole-app sh
```

Siga todos los registros de la instancia como root:

```sh
journalctl _UID=$(id -u pihole1) -f
```

Cada contenedor registra con su propio nombre. Por ejemplo, solo los registros de Unbound:

```sh
journalctl -t pihole-unbound -f
```

La página Configuraciones muestra **Un servidor DNS está en ejecución**: otro servicio ocupa el
puerto 53 en el nodo. Elimínelo, o instale Pi-hole en otro nodo.

Los dispositivos siguen viendo la publicidad: no usan Pi-hole. Compruebe su servidor DNS con la
[guía del cliente](client-guide.md#compruebe-que-funciona).
