# Red de competición — Direccionamiento IP y configuración

Documento de referencia para montar la red local en una competición. Describe el plan de
direcciones, cómo se configura cada tipo de dispositivo, qué puertos deben estar abiertos y cómo
verificar que todo funciona antes de que empiece el evento.

El modelo de conexión entre las aplicaciones (API central, PostgreSQL, tiempo real) está en
[03-Arquitectura-Cliente-Servidor.md](03-Arquitectura-Cliente-Servidor.md). Aquí solo se trata la
capa de red. La instalación del servidor y de los puestos —PostgreSQL, roles, certificado,
servicio— está en la [01-Guía-de-Instalación.md](01-Guía-de-Instalación.md).

---

## 1. Resumen del plan de direcciones

Red: **192.168.2.0/24** · Máscara: **255.255.255.0** · Puerta de enlace: **192.168.2.1**

| Rango | Nº | Rol | Asignación |
|---|---|---|---|
| `192.168.2.1` | 1 | **Router** | Puerta de enlace de la red |
| `192.168.2.2` | 1 | *Libre / reserva* | Sin asignar (ver §1.1) |
| `192.168.2.3` | 1 | **Servidor** | PostgreSQL + API de JudoAdministración |
| `192.168.2.4` | 1 | *Servidor de respaldo* | Reservada (ver §7) |
| `192.168.2.5` – `192.168.2.9` | 5 | **Puestos de administración** | La aplicación de escritorio |
| `192.168.2.11` – `192.168.2.20` | 10 | **Marcadores de tatami** | Leen combates, anotan puntos, envían resultado |
| `192.168.2.21` – `192.168.2.30` | 10 | **Pantallas de visualización** | Muestran tatamis y sus 4 próximos combates |
| `192.168.2.31` – `192.168.2.40` | 10 | **CARE (JudoReplay)** | Graban la cámara de su tatami y tienen el reproductor de los árbitros |
| `192.168.2.41` – `192.168.2.45` | 5 | **Comisionados (JudoReplay)** | Ven el vídeo de todos los tatamis; se usan dos y quedan tres de reserva |
| `192.168.2.46` – `192.168.2.50` | 5 | **Comentaristas (JudoReplay)** | Ven el directo de un tatami con su marcador, para grabarlo y comentarlo |
| `192.168.2.51` – `192.168.2.60` | 10 | **Pesaje** | Móviles, tabletas u ordenadores de la báscula: abren la web de pesaje, y solo ellos pueden |
| `192.168.2.61` – `192.168.2.99` | 39 | *Libre* | Ampliación futura |
| `192.168.2.100` – `192.168.2.199` | 100 | **Pool DHCP** | Dispositivos no planificados (ver §1.2) |
| `192.168.2.200` – `192.168.2.254` | 55 | *Libre* | Pruebas y diagnóstico |

**Y una segunda red, la de los entrenadores**: `192.168.0.0/24`, en su propio router y sin internet.
El servidor está en las dos: en esta con la `192.168.2.3` y en la de entrenadores con la
`192.168.0.3`, por un adaptador USB-RJ45 **sin puerta de enlace**. Desde esa red solo se llega a la
web de entrenadores, nunca a la API de competición. El router de esa red reparte la `192.168.0.3`
como servidor DNS, para que los entrenadores entren escribiendo `entrenadores.com`. Está entera en la
[04-Acceso-Entrenadores.md](04-Acceso-Entrenadores.md).

**Y, si se quiere, una red mínima por tatami, la del vídeo**: un cable de red directo entre el CARE y el
crono, para que el vídeo que va a OBS no pase por la Wi-Fi. En el tatami N, el crono es la `10.77.N.1` y el
CARE la `10.77.N.2`, con máscara `255.255.255.0` y **sin puerta de enlace ni DNS**. Se pone en cada uno
desde su propia aplicación (rueda dentada → Red y servidor → **Red de envío de vídeo**), no con los
guiones, y no toca este plan: lo demás sigue por la `192.168.2.x`.

### 1.1 Por qué se deja libre la `.2`

Muchos routers domésticos y de operador se asignan a sí mismos una segunda dirección, o la usan
para un punto de acceso Wi-Fi integrado. Dejarla vacía evita un conflicto que solo aparecería el
día de la competición.

### 1.2 El pool DHCP debe quedar FUERA de los rangos fijos

Esta es la configuración **más importante y la que más se olvida**. Como todos los dispositivos
del evento llevan IP estática configurada a mano, el router no sabe que esas direcciones están
ocupadas: si su pool DHCP empieza en `192.168.2.2`, en cuanto alguien conecte un móvil al Wi-Fi el
router le puede entregar la `.7` y tumbar un puesto de administración en mitad del sorteo.

En la configuración del router (`http://192.168.2.1`), en el apartado *LAN* / *DHCP*, deja el pool
en:

```
Inicio del pool DHCP:  192.168.2.100
Fin del pool DHCP:     192.168.2.199
```

Cualquier equipo ajeno al evento que se conecte caerá en el rango `.100`–`.199` y no podrá
colisionar con nada.

### 1.3 Inventario de dispositivos

Rellena y guarda esta tabla en cada evento; es lo primero que se consulta cuando algo no responde.

| IP | Dispositivo | MAC | Ubicación | Responsable |
|---|---|---|---|---|
| 192.168.2.3 | Servidor | | Mesa de control | |
| 192.168.2.5 | Puesto administración 1 | | Mesa de control | |
| 192.168.2.6 | Puesto administración 2 | | | |
| 192.168.2.7 | Puesto administración 3 | | | |
| 192.168.2.8 | Puesto administración 4 | | | |
| 192.168.2.9 | Puesto administración 5 | | | |
| 192.168.2.11 | Marcador tatami 1 | | Tatami 1 | |
| 192.168.2.12 | Marcador tatami 2 | | Tatami 2 | |
| … | | | | |
| 192.168.2.21 | Pantalla 1 | | | |
| … | | | | |
| 192.168.2.31 | CARE tatami 1 | | Tatami 1 | |
| 192.168.2.32 | CARE tatami 2 | | Tatami 2 | |
| … | | | | |
| 192.168.2.41 | Comisionado 1 | | Mesa de comisionado | |
| 192.168.2.42 | Comisionado 2 | | | |

> **Convención:** el último dígito coincide con el número del equipo: el marcador del tatami N es
> la `.(10 + N)` —tatami 1 → `.11`, tatami 2 → `.12`, tatami 5 → `.15`— y la pantalla N, la
> `.(20 + N)` —pantalla 1 → `.21`—, y el CARE del tatami N, la `.(30 + N)` —tatami 1 → `.31`—. Se empieza en la `.11` y la `.21`, y no en la `.10` y la `.20`,
> para que el primero acabe en 1 y no en 0. Cuando un marcador falla, saber su IP de memoria ahorra
> minutos.

---

## 2. Configuración de cada dispositivo

### La vía rápida, y cómo deshacerla

Todo lo de esta sección —IP fija, máscara, puerta de enlace, DNS y la línea del archivo *hosts*— está
automatizado, y de dos maneras que hacen lo mismo y son intercambiables.

**En los equipos que llevan la aplicación**, desde ella misma: rueda dentada de la pantalla de inicio
de sesión → **Red de la competición**. Ahí se elige la interfaz, el papel del equipo y su dirección, y
hay un botón para deshacerlo al acabar. Ver la
[01-Guía-de-Instalación.md](01-Guía-de-Instalación.md), §4. En el servidor, esa pantalla configura
también su segunda interfaz, la de la red de los entrenadores (ver la
[04](04-Acceso-Entrenadores.md), §2.1); el guion no.

**En cualquier equipo, con o sin aplicación**, con el guion. Viene en la carpeta `judo-puestos` que
`preparar-servidor` deja en el servidor y que se lleva a los puestos en un USB (guía 01, §4); en el
repositorio está en `Empaquetado/red/`:

```bash
sudo ./configurar-red.sh          # macOS y Linux
```

```powershell
# Windows, como administrador. Sin -ExecutionPolicy Bypass: «la ejecución de scripts está
# deshabilitada en este sistema». Afecta sólo a esta ejecución, no al equipo.
powershell -ExecutionPolicy Bypass -File .\configurar-red.ps1
```

Pregunta lo justo: enseña las interfaces de red del equipo para elegir cuál se configura —que no es
un detalle menor, porque «Ethernet» se llama distinto en cada máquina y muchos puestos van por un
adaptador USB—, pregunta qué va a ser el equipo, y ofrece la dirección que le toca según el rango de
§1. Si ya está conectado a la red de la competición, además **comprueba qué direcciones del rango
responden** y propone una libre, que es la forma de no caer en el duplicado de §5.2.

**Lo importante es que se deshace:**

```bash
sudo ./configurar-red.sh --deshacer
```

Antes de tocar nada, el guion guarda la configuración anterior de esa interfaz en
`/etc/judo-red-anterior.conf` (`C:\ProgramData\JudoAdministracion\red-anterior.json` en Windows). La
pantalla de la aplicación escribe **ese mismo archivo con ese mismo formato**, y por eso las dos vías
son intercambiables: se puede configurar con una y deshacer con la otra. El `--deshacer` devuelve la
configuración tal cual: si el equipo estaba en DHCP, vuelve a DHCP; si tenía su propia IP
fija y sus propios DNS, se los repone. Y del archivo *hosts* quita **solo** las líneas que puso él,
que van marcadas con `# JudoAdministracion`.

Se puede aplicar las veces que haga falta: lo guardado es lo de antes de la **primera** vez y no se
pisa mientras la interfaz siga con una dirección de la competición. Si alguien la cambia a mano entre
medias, se guarda lo que haya puesto. Y como solo se guarda una interfaz, al aplicar en otra la
primera vuelve antes a como estaba.

**Por Wi-Fi, la dirección es solo de esa red, no de la tarjeta.** Así el portátil navega en su casa
aunque nadie haya pulsado «Deshacer»:

- **Windows:** la pantalla pregunta en qué Wi-Fi, y la dirección se guarda en el perfil de esa red, como
  en *Configuración → Wi-Fi → (la red) → Asignación de IP*. Windows no documenta cómo hacerlo desde un
  programa; está explicado en `Services/Red/WifiWindows.cs`. Si un Windows no lo permite, se pone en la
  tarjeta. El guion `configurar-red.ps1` la pone siempre en la tarjeta, y no deshace lo que la aplicación
  haya puesto en una Wi-Fi: avisa y hay que hacerlo desde la aplicación.
- **Linux:** ya es así: NetworkManager guarda un perfil por cada Wi-Fi.
- **macOS:** no se puede; la dirección va con la interfaz y vale para todas las Wi-Fi. En un Mac hay que
  pulsar «Deshacer» al acabar.

Esto es lo que permite montar la red el día antes y devolver los portátiles prestados como estaban al
acabar, sin que nadie se lleve un equipo que ya no navega en su casa.

Con `--simular` (`-Simular`) dice exactamente lo que haría, sin cambiar nada. El de macOS y Linux
está probado; el de Windows sigue la misma lógica pero no se ha podido probar en un Windows real.

El resto de la sección es lo que hace el guion, paso a paso, para cuando haya que hacerlo a mano o
entender por qué algo no funciona.

### 2.1 Servidor — 192.168.2.3

Es el único equipo que **debe** llevar IP estática configurada en el sistema operativo, sin
depender del router: si el router se reinicia o falla, el servidor tiene que seguir accesible para
el resto de la red.

**Windows** (`Panel de control → Redes → Cambiar configuración del adaptador → Propiedades →
Protocolo de Internet versión 4`):

```
Dirección IP:        192.168.2.3
Máscara de subred:   255.255.255.0
Puerta de enlace:    192.168.2.1
DNS preferido:       192.168.2.1
DNS alternativo:     8.8.8.8
```

O por línea de comandos, en PowerShell **como administrador**:

```powershell
# Sustituye "Ethernet" por el nombre real del adaptador (Get-NetAdapter para verlo)
New-NetIPAddress -InterfaceAlias "Ethernet" -IPAddress 192.168.2.3 `
                 -PrefixLength 24 -DefaultGateway 192.168.2.1
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses 192.168.2.1,8.8.8.8
```

**macOS** (`Ajustes del Sistema → Red → Ethernet → Detalles → TCP/IP → Configurar IPv4:
Manualmente`), o por terminal:

```bash
sudo networksetup -setmanual "Ethernet" 192.168.2.3 255.255.255.0 192.168.2.1
sudo networksetup -setdnsservers "Ethernet" 192.168.2.1 8.8.8.8
```

### 2.2 Puestos de administración — 192.168.2.5 a 192.168.2.9

Misma configuración, cambiando el último octeto. Cada puesto ejecuta su propia copia de
JudoAdministración y todos apuntan al mismo servidor.

**Usa un nombre, no la IP, en la configuración de la aplicación.** En cada puesto añade esta línea
al archivo de *hosts*:

- Windows: `C:\Windows\System32\drivers\etc\hosts` (editar como administrador)
- macOS / Linux: `/etc/hosts`

```
192.168.2.3    judo-server
```

Esa línea la pone y la quita `Empaquetado/red/configurar-red.sh` (y también
`Empaquetado/puesto/preparar-puesto.sh`, para el caso de que la red ya estuviera montada); van
marcadas con `# JudoAdministracion` para poder retirarlas sin tocar el resto del archivo.

Así, si algún día el servidor cambia de dirección, se toca una línea por equipo en lugar de
reconfigurar la aplicación. La configuración de la app queda:

```json
{
    "ApiBaseUrl": "https://judo-server:8443"
}
```

> Durante la fase de transición descrita en
> [03-Arquitectura-Cliente-Servidor.md](03-Arquitectura-Cliente-Servidor.md), los puestos todavía
> apuntan directamente a PostgreSQL. En ese caso el archivo `appsettings.Local.json` lleva:
>
> ```json
> {
>     "ConnectionString": "Host=judo-server;Port=5432;Database=JudoAdministracion;Username=…;Password=…"
> }
> ```

### 2.3 Marcadores — 192.168.2.11 a 192.168.2.20

Aplicación pendiente de desarrollo. Requisitos de red:

- IP estática en su rango.
- Solo necesitan alcanzar el puerto **8443** del servidor. **No** deben poder abrir el 5432.
- Se recomienda **cable** siempre que la instalación del pabellón lo permita: un marcador que
  pierde el resultado de un combate por un corte de Wi-Fi es un incidente arbitral.

### 2.4 Pantallas de visualización — 192.168.2.21 a 192.168.2.30

Misma configuración de red que los marcadores. Son de **solo lectura**: reciben la información de
combates por WebSocket desde el servidor y nunca escriben. Aquí el Wi-Fi es aceptable, porque una
reconexión solo produce un parpadeo en la pantalla.

### 2.5 Pesaje — 192.168.2.51 a 192.168.2.60

Los equipos con los que se anota el pesaje junto a la báscula: móviles, tabletas u ordenadores, hasta
tres por pesaje (masculino y femenino) y cuatro de reserva. No llevan la aplicación: abren en el
navegador la **web de pesaje**, `http://192.168.2.3:8444`, que es otro servicio del servidor (ver la
[13](13-Pesaje-Web.md)).

- La web **solo se abre desde este bloque**. Desde cualquier otra dirección de la red contesta
  «Equipo no autorizado», así que el equipo tiene que tener la IP **fija** (en los ajustes de la wifi,
  o con una reserva en el router) y no una del pool DHCP.
- En iPhone y Android, desactivar la «dirección privada» de la wifi de la competición si la IP se
  reserva en el router.
- Suelen ir por **Wi-Fi** y lejos del router (el vestuario de la báscula). La web aguanta los cortes:
  guarda los pesos en el equipo y los envía al recuperar la conexión.
- Solo necesitan alcanzar el puerto **8444** del servidor. No usan el 8443.

### 2.6 JudoReplay: CARE (.31 a .40) y comisionados (.41 a .45)

El vídeo de los tatamis (ver `JudoReplay/Documentación/01-Plan.md`). Inician sesión en la API como
el resto, con los roles `replay` (el CARE de un tatami) y `comisionado`, y la IP se pone desde la
propia aplicación (rueda dentada → «Red de la competición») con la misma convención: el CARE del
tatami N es la `.(30 + N)`.

Lo distinto es que **el vídeo no pasa por el servidor**: va directo de cada CARE a quien lo mira (el
comisionado y, con OBS, el crono de su tatami), por HTTP en el puerto **8450** del CARE y con tickets
firmados por la API. Es el único tráfico entre dos equipos que no son el servidor, y es a propósito:
pasar el vídeo de diez tatamis por el `.3` lo convertiría en el cuello de botella.

- **Cable** para los comisionados y para los cronos que emitan con OBS, si se puede: es donde va el
  vídeo.
- Con todo por Wi-Fi, un cable directo entre el CARE y el crono de cada tatami saca de ella el vídeo de
  OBS (§1, red del vídeo).
- El instalador de JudoReplay abre el **8450** en el cortafuegos de Windows, solo para la subred.

---

## 3. Puertos y flujos permitidos

### 3.1 Puertos del servidor (192.168.2.3)

| Puerto | Protocolo | Servicio | Quién puede acceder |
|---|---|---|---|
| **8443** | TCP / HTTPS + WebSocket | API de JudoAdministración | `.5`–`.9`, `.11`–`.20`, `.21`–`.30`, `.31`–`.45` |
| **8444** | TCP / HTTP | Web de pesaje (ver la 13) | Solo `.51`–`.60`: lo limita el propio servicio (`Servidor:RangoPesaje`); el cortafuegos lo abre a la subred |
| **5432** | TCP | PostgreSQL | **Solo el propio servidor** (`127.0.0.1`) |
| **80** en `192.168.0.3` | TCP / HTTP | Web de entrenadores (ver la 04) | Solo la red de entrenadores, `192.168.0.0/24` |
| **53** en `192.168.0.3` | UDP / DNS | El nombre `entrenadores.com` (ver la 04, §2.4) | Solo la red de entrenadores, `192.168.0.0/24` |
| 3389 / 22 | TCP | Escritorio remoto / SSH | Solo `.5` (opcional, para mantenimiento) |

**PostgreSQL no se expone a la red.** Ésta es una de las principales ventajas de centralizar todo
en la API: la base de datos solo escucha en local, la contraseña vive únicamente en el servidor y
ningún dispositivo del pabellón puede conectarse a ella aunque alguien enchufe un portátil ajeno al
switch.

### 3.2 Matriz de comunicación

```
                          ┌──────────────────────────────┐
                          │  192.168.2.3   SERVIDOR      │
  Puestos admin  ──8443──▶│                              │
  .5 – .9                 │   API  :8443 ──▶ PostgreSQL  │
                          │                     :5432    │
  Marcadores     ──8443──▶│                  (solo local)│
  .11 – .20               │                              │
                          │                              │
  Pantallas      ──8443──▶│                              │
  .21 – .30        (WS)   │                              │
                          │                              │
  CARE           ──8443──▶│                              │
  .31 – .40        (WS)   │                              │
  Comisionados   ──8443──▶│                              │
  .41 – .45        (WS)   │                              │
                          │                              │
  Pesaje         ──8444──▶│   Web de pesaje :8444        │
  .51 – .60       (HTTP)  └──────────────────────────────┘

  Vídeo (JudoReplay):  CARE :8450  ──▶  comisionados y crono de su tatami (OBS)
```

Con los datos, ningún dispositivo necesita hablar con otro: **todo ese tráfico es radial hacia el
`.3`**. Si observas tráfico entre dos marcadores, algo está mal configurado. La única excepción es
el vídeo de JudoReplay, que va directo del CARE a quien lo mira (§2.6).

### 3.3 Firewall del servidor

> **Lo hace `preparar-servidor`** (paso 9), con un matiz deliberado: **solo si ya había un
> cortafuegos activo**. Activar uno que estaba apagado cambiaría el comportamiento del equipo mucho
> más allá de esta aplicación. Reconoce `ufw` y `firewalld` en Linux y el cortafuegos de Windows; en
> macOS no hay regla que poner, porque filtra por aplicación y no por puerto. Con
> `--sin-cortafuegos` (`-SinCortafuegos`) no lo toca.

El criterio, para hacerlo a mano o para revisar lo que dejó: **8443 y 8444 abiertos solo a
`192.168.2.0/24`, 5432 cerrado a todo lo que no sea `localhost`**. El 8444 es la web de pesaje: el
cortafuegos lo abre a toda la subred y es el propio servicio el que solo atiende al bloque
`.51`–`.60`.

**Windows**, en PowerShell como administrador:

```powershell
# Permitir la API únicamente desde la subred de la competición
New-NetFirewallRule -DisplayName "JudoAdmin API" -Direction Inbound `
    -Protocol TCP -LocalPort 8443 -RemoteAddress 192.168.2.0/24 -Action Allow

# Y la web de pesaje
New-NetFirewallRule -DisplayName "JudoAdmin Pesaje" -Direction Inbound `
    -Protocol TCP -LocalPort 8444 -RemoteAddress 192.168.2.0/24 -Action Allow

# Bloquear explícitamente PostgreSQL desde la red (solo debe usarse en local)
New-NetFirewallRule -DisplayName "PostgreSQL bloqueado en LAN" -Direction Inbound `
    -Protocol TCP -LocalPort 5432 -RemoteAddress 192.168.2.0/24 -Action Block
```

**Linux** con `ufw`:

```bash
sudo ufw allow proto tcp from 192.168.2.0/24 to any port 8443
sudo ufw allow proto tcp from 192.168.2.0/24 to any port 8444
sudo ufw deny 5432/tcp
```

o con `firewalld`:

```bash
sudo firewall-cmd --permanent --add-rich-rule \
    'rule family=ipv4 source address=192.168.2.0/24 port port=8443 protocol=tcp accept'
sudo firewall-cmd --permanent --add-rich-rule \
    'rule family=ipv4 source address=192.168.2.0/24 port port=8444 protocol=tcp accept'
sudo firewall-cmd --permanent --add-rich-rule \
    'rule family=ipv4 port port=5432 protocol=tcp drop'
sudo firewall-cmd --reload
```

**macOS** no necesita nada: su cortafuegos filtra por aplicación y no por puerto, y lo que importa
—que PostgreSQL no salga a la red— lo decide `listen_addresses`, no el cortafuegos (§3.4).

### 3.4 Configuración de PostgreSQL

Con la arquitectura de API central, PostgreSQL se queda **como está**, escuchando solo en local. No
hay que tocar `listen_addresses` ni `pg_hba.conf`. `preparar-servidor` lo comprueba y avisa si esa
instalación viene abierta, cosa que pasa cuando se hereda un servidor de otra cosa:

```bash
psql -U postgres -c 'SHOW listen_addresses;'      # debe decir localhost
```

Si durante la transición necesitas que los puestos de administración conecten directamente,
entonces sí:

En `postgresql.conf`:

```conf
listen_addresses = 'localhost,192.168.2.3'
max_connections = 100
```

En `pg_hba.conf` — nótese que se autoriza **solo el rango de administración**, no la subred
completa:

```conf
# TYPE  DATABASE              USER          ADDRESS              METHOD
host    JudoAdministracion    judo_app      192.168.2.5/32       scram-sha-256
host    JudoAdministracion    judo_app      192.168.2.6/32       scram-sha-256
host    JudoAdministracion    judo_app      192.168.2.7/32       scram-sha-256
host    JudoAdministracion    judo_app      192.168.2.8/32       scram-sha-256
host    JudoAdministracion    judo_app      192.168.2.9/32       scram-sha-256
```

Tras editar cualquiera de los dos archivos hay que recargar PostgreSQL (`pg_ctl reload`, o reiniciar
el servicio). Y cuando la migración a la API se complete, **estas líneas deben eliminarse**.

---

## 4. Certificado HTTPS

La API usa HTTPS incluso dentro de la red local, porque por ella viajan credenciales de usuario y
resultados de combate. Como no hay un dominio público, se emplea un certificado autofirmado
generado una sola vez en el servidor. **Lo emite `preparar-servidor` (paso 5)**, que además lo
instala como raíz de confianza de ese mismo equipo y deja el `.crt` en la carpeta `judo-puestos` que
se lleva a los puestos. El procedimiento a mano, con el archivo de configuración de los nombres, está
en la [01-Guía-de-Instalación.md](01-Guía-de-Instalación.md), §3.4.

Ese certificado (la parte pública, `.crt`) se instala en cada puesto, marcador y pantalla como
entidad de confianza. Sin ese paso, los clientes rechazarán la conexión.

> El certificado debe incluir **todos** los nombres y direcciones por los que se pueda llegar al
> servidor: `judo-server` (el del archivo *hosts*), `localhost` (por el que conecta el anfitrión) y
> la IP `192.168.2.3`. Si un cliente conecta por un nombre que no está en el certificado, la
> validación falla.
>
> Por esta razón **`dotnet dev-certs https` no sirve** para esto: solo emite certificados para
> `localhost`, y los cinco puestos conectan por `judo-server`.

---

## 5. Verificación previa al evento

Ejecuta esta lista **el día antes**, no la mañana de la competición.

> En los puestos, estas cinco comprobaciones las hace de una vez `preparar-puesto` (paso 5), y las
> hace incluso con `--simular`, que no cambia nada. Sigue mereciendo la pena saber qué se comprueba y en qué orden, porque es lo que dice en qué
> capa está el problema.

### 5.1 En cada dispositivo

```powershell
# 1. ¿Tengo la IP que me corresponde?
ipconfig                     # Windows
ifconfig | grep "inet "      # macOS / Linux

# 2. ¿Llego al router?
ping 192.168.2.1

# 3. ¿Llego al servidor?
ping 192.168.2.3

# 4. ¿Resuelve el nombre?
ping judo-server

# 5. ¿Está abierto el puerto de la API?
Test-NetConnection judo-server -Port 8443        # Windows
nc -vz judo-server 8443                          # macOS / Linux
```

Los cinco pasos deben salir bien. Si el 3 funciona y el 4 no, falta la línea en el archivo *hosts*.
Si el 4 funciona y el 5 no, es el firewall del servidor o la API no está arrancada.

### 5.2 Buscar direcciones duplicadas

Con IP estáticas, un duplicado es el fallo más probable y el más confuso de diagnosticar: los dos
equipos funcionan a ratos.

Lo primero es no provocarlos: tanto la pantalla de Red de la aplicación como `configurar-red.sh`
comprueban el rango antes de asignar una dirección y marcan las que ya responden —la pantalla las
enseña en rojo y no deja aplicar—. Para buscar los que ya existan, desde el servidor y con todos los
dispositivos encendidos:

```bash
# Instalar nmap si hace falta. Debe listar exactamente los dispositivos previstos.
nmap -sn 192.168.2.0/24
```

```powershell
# Alternativa en Windows: la tabla ARP tras hacer ping a toda la red
arp -a
```

Compara el resultado con el inventario de §1.3. Cualquier dirección que aparezca y no esté en la
tabla, o cualquier equipo previsto que no aparezca, hay que investigarlo antes de empezar.

### 5.3 En el servidor

```bash
# PostgreSQL activo y escuchando SOLO en local
psql -h localhost -U judo_app -d JudoAdministracion -c "SELECT 1;"

# Que NO responda desde fuera: esto debe FALLAR (es la comprobación correcta)
psql -h 192.168.2.3 -U judo_app -d JudoAdministracion -c "SELECT 1;"
```

---

## 6. Hardware y buenas prácticas de montaje

- **Switch, no solo el router.** Los router de operador traen 4 puertos; aquí hacen falta hasta 26
  dispositivos. Un switch gigabit no gestionado de 24 puertos es suficiente y cuesta poco.
- **Cable para lo crítico.** Servidor, los 5 puestos de administración y los marcadores por cable.
  Las pantallas de visualización pueden ir por Wi-Fi.
- **SAI en el servidor.** Un corte de corriente en el `.3` para la competición entera. Un SAI
  pequeño da los minutos necesarios para cerrar en condiciones.
- **Wi-Fi separado.** Si el pabellón ofrece Wi-Fi al público, que no sea la misma red. Si no hay
  más remedio, el pool DHCP de §1.2 es la única protección.
- **Sin salida a Internet no pasa nada.** La competición funciona íntegramente en la red local. La
  puerta de enlace solo sirve para actualizaciones o consultas puntuales.
- **Hora sincronizada.** Todos los dispositivos deben tener la misma hora, porque las marcas de
  tiempo de los combates y de la auditoría (`fecha_insert` / `fecha_update`) se comparan entre sí.
  Configura el servidor como fuente NTP de la red, o al menos verifica que todos los equipos
  sincronizan con el mismo servidor de hora.
- **Etiqueta físicamente cada dispositivo** con su IP. Una pegatina en el marcador del tatami 3 que
  ponga `192.168.2.13` resuelve una incidencia en segundos.

---

## 7. Contingencia

El servidor `192.168.2.3` es un punto único de fallo: si cae, la competición se detiene. Medidas:

1. **Copia de seguridad automática cada 15 minutos** durante el evento, a un disco distinto del
   principal:

   ```bash
   pg_dump -U judo_app -F c -f "backup_$(date +%H%M).dump" JudoAdministracion
   ```

2. **Equipo de respaldo preparado en la `192.168.2.4`**, con PostgreSQL y la API ya instalados y una
   restauración probada. El procedimiento de conmutación es:

   - Restaurar la última copia en el equipo de respaldo.
   - Cambiar su IP de `192.168.2.4` a `192.168.2.3` (con el servidor original apagado, para no
     duplicar la dirección).
   - Arrancar la API.

   Al usar el nombre `judo-server` en la configuración y no la IP, **ningún cliente necesita
   reconfigurarse**: todos siguen apuntando al mismo nombre, que ahora resuelve al equipo nuevo.

3. **Prueba la conmutación antes del evento**, al menos una vez. Un plan de contingencia sin
   ensayar no es un plan.

---

## 8. Resolución de problemas frecuentes

| Síntoma | Causa probable | Comprobación |
|---|---|---|
| Un puesto no conecta, el resto sí | IP mal escrita o duplicada | `ipconfig` en ese puesto; `arp -a` en el servidor |
| Todos pierden la conexión a la vez | Servidor caído, cable del switch, o corte eléctrico | `ping 192.168.2.3` desde cualquier puesto |
| Un puesto funciona de forma intermitente | Dirección IP duplicada con otro dispositivo | `nmap -sn 192.168.2.0/24` (§5.2) |
| `ping 192.168.2.3` va pero la app no conecta | Firewall del servidor, o la API no está arrancada | `Test-NetConnection judo-server -Port 8443` |
| Un móvil tumba un puesto al conectarse al Wi-Fi | Pool DHCP solapado con el rango estático | Revisar §1.2 en el router |
| Error de certificado al abrir la app | El certificado no está instalado en ese cliente, o se emitió para la IP en vez del nombre | Revisar §4 |
| La app conecta pero no ve los cambios de otros | Problema de la capa de aplicación, no de red | Ver `03-Arquitectura-Cliente-Servidor.md` |
