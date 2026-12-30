# Guía del cliente

[English](../client-guide.md) · [Français](../fr/client-guide.md) · **Español** · [Italiano](../it/client-guide.md) · [Deutsch](../de/client-guide.md)

Esta guía es para quien configura la red y los dispositivos: el router, los ordenadores y los
teléfonos. El administrador de NS8 le da la dirección del nodo que ejecuta Pi-hole. Los
ejemplos usan `192.168.1.10`.

## Cómo usa Pi-hole un dispositivo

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

Un dispositivo pide a su servidor DNS la dirección de cada nombre. Si ese servidor es Pi-hole,
responde `0.0.0.0` para los nombres de sus listas de bloqueo. El anuncio nunca se carga.

## El router

Lo mejor es configurar Pi-hole una sola vez en el router. Todos los dispositivos lo reciben
entonces junto con su dirección, sin cambiar nada en ellos.

1. Abra la página de administración de su router, a menudo en `http://192.168.1.1`.
2. Busque los ajustes de DHCP o de LAN.
3. Ponga `192.168.1.10` como primer servidor DNS. Deje vacío el segundo. Un dispositivo puede
   usar cualquiera de los dos, y un segundo servidor público dejaría volver la publicidad.
4. Guarde. Los dispositivos reciben el nuevo servidor DNS cuando renuevan su dirección.
   Desconéctelos y vuelva a conectarlos, o reinícielos, para aplicarlo de inmediato.

Algunos routers de proveedores de Internet no permiten cambiar el servidor DNS que reparten. En
ese caso, configúrelo en cada dispositivo, como se indica más abajo, o consulte a su
proveedor.

## Un dispositivo a mano

Use este método para un solo dispositivo, o cuando no se pueda cambiar el router.

### Windows

1. Abra **Configuración > Red e Internet** y después su conexión Wi-Fi o Ethernet.
2. Junto a **DNS server assignment** (asignación del servidor DNS), elija **Editar** y luego
   **Manual**.
3. Active **IPv4**, ponga **DNS preferido** en `192.168.1.10` y guarde.

Desde un PowerShell de administrador, lo mismo para el adaptador `Ethernet`:

```powershell
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses 192.168.1.10
```

### Linux con NetworkManager

Sustituya `"Wired connection 1"` por el nombre de su conexión, que muestra
`nmcli connection show`:

```sh
nmcli connection modify "Wired connection 1" ipv4.dns 192.168.1.10 ipv4.ignore-auto-dns yes
nmcli connection up "Wired connection 1"
```

En la configuración gráfica, lo mismo está en la pestaña IPv4: desactive **Automatic**
(Automático) junto a DNS y escriba la dirección.

### Linux con systemd-resolved, sin NetworkManager

Defina el servidor en `/etc/systemd/resolved.conf`:

```ini
[Resolve]
DNS=192.168.1.10
```

Después reinicie el resolvedor:

```sh
sudo systemctl restart systemd-resolved
```

### macOS

1. Abra **Ajustes del Sistema > Red**, después su conexión y luego **Detalles**.
2. Abra **DNS**, elimine los servidores de la lista, añada `192.168.1.10` y haga clic en **OK**
   (Aceptar).

### IPv6

Si su red reparte direcciones IPv6, el router también puede repartir un servidor DNS IPv6. Los
dispositivos pueden entonces consultarlo en lugar de a Pi-hole. Desactive el servidor DNS IPv6
del router, o ponga en él la dirección IPv6 del nodo.

## DNS sobre TLS

Use DNS sobre TLS (DoT) en los dispositivos que salen de la red local, como teléfonos con datos
móviles o portátiles en otras redes. Las consultas van cifradas y llegan a Pi-hole por el
puerto 853. El administrador debe activarlo antes. Consulte
[DNS sobre TLS](admin-guide.md#dns-sobre-tls) en la guía del administrador.

El cliente debe usar el nombre de host del módulo, por ejemplo `pihole.example.org`. Es el
nombre que el dispositivo contrasta con el certificado. En Linux, `resolved.conf` necesita la
dirección IP seguida de `#` y el nombre de host, porque `DNS=` solo admite direcciones.

El puerto 853 está abierto a cualquier origen, y todos los dispositivos DoT comparten un único
límite de tasa. Un solo cliente muy activo u hostil puede hacer que se rechacen todos los
dispositivos DoT. Consulte
[Quién puede llegar al puerto 853](admin-guide.md#quién-puede-llegar-al-puerto-853).

### Android

Android 9 y posteriores tienen DNS privado. Abra los ajustes de red, busque **DNS privado**,
elija **Nombre de host del proveedor de DNS privado** y escriba el nombre de host. Los nombres
de los menús cambian de un fabricante a otro. En muchos teléfonos está en
**Ajustes > Redes e Internet**.

El modo de nombre de host es estricto. Si no se puede llegar al servidor o el certificado
falla, el teléfono se queda sin DNS en cualquier red. El nombre de host necesita un registro
DNS público, para que se resuelva con datos móviles. Si los nombres dejan de resolverse, vuelva
a poner DNS privado en **Automático**.

### iOS y macOS

Se necesita iOS 14 o macOS 11 o posterior. No existe un ajuste sencillo para DoT. Use un perfil
de configuración con una carga útil de ajustes DNS. Guarde esto como `pihole.mobileconfig` y
sustituya el nombre de host y los UUID:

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

Envíe el archivo al dispositivo. En iOS, tras la descarga, termine la instalación en
**Ajustes > General > VPN & Device Management** (VPN y gestión de dispositivos). Después active
el ajuste DNS en **Ajustes > General > VPN & Device Management > DNS**. En macOS, abra el
archivo y después instálelo desde los ajustes de perfiles de **Ajustes del Sistema**.

### Linux con systemd-resolved

En `/etc/systemd/resolved.conf`, o en un archivo drop-in, indique la dirección y, después de
`#`, el nombre de host:

```ini
[Resolve]
DNS=203.0.113.10#pihole.example.org
DNSOverTLS=yes
```

Después reinicie el resolvedor:

```sh
sudo systemctl restart systemd-resolved
```

Fuera de la red local, la dirección debe ser la dirección pública del nodo. Un portátil que se
mueve entre la LAN y el exterior con la dirección pública configurada necesita un router con
NAT loopback (hairpin NAT) en la LAN, o el DNS falla en la oficina. Otra opción es configurar
DoT por enlace, por ejemplo en los ajustes de conexión de NetworkManager, en lugar de en el
`resolved.conf` global.

### Windows

Windows 11 solo admite DoT en compilaciones recientes, y no es estable entre versiones. No
confíe en ello. Use otro dispositivo o el router para los ordenadores con Windows.

### Comprobar DNS sobre TLS

Consulte un nombre con una herramienta que hable DoT. `kdig` viene con el paquete
`knot-dnsutils`:

```sh
kdig +tls-ca +tls-hostname=pihole.example.org @pihole.example.org example.com
```

Obtendrá una respuesta. El comando falla si el certificado es autofirmado o no coincide con el
nombre, que es lo mismo que comprueban los teléfonos. La consulta aparece en el **Query Log**
(registro de consultas) de la administración web de Pi-hole, con el cliente `127.0.0.1` para
todos los dispositivos DoT, y todos comparten un único límite de tasa. Consulte
[Quién puede llegar al puerto 853](admin-guide.md#quién-puede-llegar-al-puerto-853) en la guía del
administrador.

## Compruebe que funciona

Desde el dispositivo, consulte un nombre que Pi-hole bloquee:

```sh
nslookup adservice.google.com
```

La respuesta debe venir de `192.168.1.10`, la línea del servidor en la parte superior, y dar
`0.0.0.0`. Una dirección real significa que el dispositivo no usa Pi-hole, o que el nombre no
está en una lista de bloqueo.

La consulta también aparece en el **Query Log** de la administración web de Pi-hole, con la
dirección del dispositivo.

Los navegadores pueden saltarse Pi-hole con su propio DNS seguro, a menudo llamado DNS sobre
HTTPS. Desactívelo en los ajustes de privacidad del navegador, o la publicidad volverá solo en
ese navegador.

## Un sitio está bloqueado por error

A veces una lista de bloqueo contiene un nombre que un sitio necesita, y el sitio deja de
funcionar.

1. En la administración web de Pi-hole, abra el **Query Log**.
2. Busque los nombres bloqueados de su dispositivo en el momento del problema.
3. Haga clic en **Allow** (permitir) sobre el nombre. El sitio vuelve a funcionar en la
   siguiente consulta.

Solo un administrador de Pi-hole puede hacerlo. Los usuarios sin la contraseña se lo piden, con
el nombre del sitio y la hora.

Para comprobar si el dispositivo aún tiene la respuesta antigua en su caché, vacíela:

```sh
ipconfig /flushdns                  # Windows
resolvectl flush-caches             # Linux
sudo dscacheutil -flushcache        # macOS
```
