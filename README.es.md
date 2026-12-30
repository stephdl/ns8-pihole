# ns8-pihole

[English](README.md) · [Français](README.fr.md) · **Español** · [Italiano](README.it.md) · [Deutsch](README.de.md)

[Pi-hole](https://pi-hole.net) para [NethServer 8](https://github.com/NethServer/ns8-core).
Pi-hole responde a las consultas DNS de su red y bloquea los nombres de los servidores
conocidos de publicidad y rastreo. Todo dispositivo que lo use como servidor DNS queda
protegido, sin instalar nada en él.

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

El módulo no reparte direcciones. Su router, o el servidor DHCP de su red, debe entregar a los
dispositivos la dirección del nodo NS8 como servidor DNS. Sin esto, nada usa Pi-hole.

## Documentación

- [Guía del administrador](docs/es/admin-guide.md): para el administrador de NS8. Instalación,
  ajustes, DNS upstream, DNS sobre TLS, seguridad del puerto 53, copia de seguridad,
  resolución de problemas.
- [Guía del cliente](docs/es/client-guide.md): para quien configura los dispositivos. Apuntar el
  router o un ordenador a Pi-hole, usar DNS sobre TLS en teléfonos y portátiles, comprobar que
  funciona y qué hacer cuando un sitio está bloqueado.
- [Arquitectura](docs/es/architecture.md): contenedores, puertos, archivos, copia de seguridad y
  acciones.
- [DNS recursivo](docs/es/recursive-dns.md): qué hace Pi-hole con Unbound, para los dispositivos,
  el administrador y el código.

## Inicio rápido

El módulo necesita NethServer 8 core 3.20.1 o posterior.

```sh
add-module ghcr.io/stephdl/pihole:latest 1
```

La salida del comando devuelve el nombre de la instancia, por ejemplo `pihole1`. Después,
rellene la página Configuraciones, o bien:

```sh
api-cli run module/pihole1/configure-module --data '{"host": "pihole.example.org", "http2https": true, "lets_encrypt": false, "webpassword": "Choose,a-Pass1"}'
```

Abra `https://pihole.example.org/admin` e inicie sesión con la contraseña. Luego configure la
dirección del nodo como servidor DNS en su router. Consulte la
[guía del cliente](docs/es/client-guide.md).

## Limitaciones conocidas

- Una instancia por nodo: ocupa el puerto 53.
- No puede iniciarse en un nodo donde otro servidor DNS ya use el puerto 53, como Samba.
- El servidor DHCP de Pi-hole no puede ejecutarse. Otro servidor DHCP debe indicar Pi-hole como
  servidor DNS.
- El puerto 53 solo responde a las redes privadas por defecto (10.0.0.0/8, 172.16.0.0/12,
  192.168.0.0/16, 100.64.0.0/10, fc00::/7, fe80::/10). La opción **Responder DNS en el puerto 53
  desde cualquier red** convierte a Pi-hole en un resolvedor público: bloquee entonces el puerto
  53 en el router o en el cortafuegos del proveedor.

## Pruebas

Las pruebas de Robot Framework de [tests/](tests/) instalan el módulo, lo configuran y
comprueban la página de inicio de sesión, la respuesta DNS en el puerto 53, los servicios, que
la contraseña nunca se devuelve y que una configuración sin contraseña la conserva. La CI las
ejecuta en una máquina virtual QEMU después de cada construcción de imagen. Los casos de la
interfaz se ejecutan bajo demanda, o cuando Renovate cambia la interfaz.

El ejecutor está en `ns8-github-actions`. Instálelo una vez:

```sh
curl -o /tmp/run-ns8-tests https://raw.githubusercontent.com/NethServer/ns8-github-actions/v1/scripts/test-module.sh
install -m 0755 -Z /tmp/run-ns8-tests ~/.local/bin
```

Después, desde este directorio:

```sh
run-ns8-tests <leader address> ghcr.io/stephdl/pihole:latest
```

Añada `RUN_UI_TESTS=true` para ejecutar también los casos con la etiqueta `ui`.

Las pruebas unitarias del código del módulo están en [tests/unit/](tests/unit/). Solo necesitan
podman y se ejecutan con Python 3.11 y 3.13, las versiones del core de NS8. La CI las ejecuta
antes de cada construcción de imagen. `tests/unit/run.sh unbound` comprueba
`unbound/unbound.conf` con la versión de Unbound de la imagen.

```sh
tests/unit/run.sh
```

## Traducciones

La interfaz está traducida al inglés, francés, italiano, alemán, español, portugués, portugués
de Brasil, euskera y árabe, en `ui/public/i18n/<lang>/translation.json`. Este README y las
páginas de `docs/` están traducidos al francés, español, italiano y alemán, en
`README.<lang>.md` y `docs/<lang>/`.
