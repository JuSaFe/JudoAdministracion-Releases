# Guía de instalación — servidor y puestos

Cómo se pone en marcha JudoAdministración en equipos reales, desde una máquina recién formateada
hasta poder iniciar sesión desde un puesto de la red. Cubre Windows, macOS y Linux.

Los paquetes de instalación se generan según la
documentación interna de empaquetado. El direccionamiento IP, los
puertos y el cortafuegos están en la
[02-Red-y-Direccionamiento-IP.md](02-Red-y-Direccionamiento-IP.md); aquí se dan por hechos y solo se
referencian.

Los comandos de PostgreSQL, del certificado y de verificación de este documento están probados; los
específicos de un sistema operativo concreto están marcados.

---

## 1. Qué se instala y en qué orden

| Equipo | PostgreSQL | Servicio (API) | Aplicación de escritorio |
|---|---|---|---|
| **Servidor** `192.168.2.3` | Sí | Sí | Solo si además es el anfitrión (§5) |
| **Puestos** `192.168.2.5`–`.9` | No | No | Sí |
| **Marcadores y pantallas** | No | No | Aplicaciones pendientes de desarrollo |

El orden **no** es negociable, porque cada paso necesita el anterior:

```
 1. Red y direcciones IP  ────────────▶ doc 02          configurar-red
                                                        ╷
 2. PostgreSQL en el servidor  ───────▶ §3.1            │
 3. Base de datos y roles  ───────────▶ §3.2, §3.3      │
 4. Certificado HTTPS  ───────────────▶ §3.4            │
 5. Servicio: primer arranque  ───────▶ §3.5, §3.6      ├─ preparar-servidor
 6. Aplicación de este equipo  ───────▶ §5              │   (una sola orden,
 7. Cortafuegos  ─────────────────────▶ §3.8            │    sin parámetros)
 8. Arranque automático  ─────────────▶ §3.7            ╵

 9. Usuarios  ────────────────────────▶ §3.9            ← lo único manual

10. Puestos  ─────────────────────────▶ §4              preparar-puesto
```

De los diez pasos, **uno solo requiere criterio humano**: dar de alta los usuarios (§3.9). Todo lo
demás lo hacen dos guiones, uno en el servidor y otro en cada puesto, sin parámetros. Ver §3 y §4.

Instalar un puesto antes de tener el servidor en pie no adelanta nada: no hay forma de comprobar que
funciona.

---

## 2. Requisitos previos

### 2.1 En el servidor

| Requisito | Versión | Notas |
|---|---|---|
| **PostgreSQL** | 18 recomendada | Lo instala el script |
| **Módulos `contrib`** | La del servidor | Aportan `unaccent` y `pgcrypto`. En Windows y macOS vienen incluidos; en Linux es un paquete aparte |
| **OpenSSL** | Cualquiera | Solo para generar el certificado (§3.4). Windows lo trae con Git para Windows |
| **.NET Runtime** | — | **No hace falta** con los paquetes autocontenidos de la doc 00. Ver §2.3 |

El servidor **no** necesita salida a Internet para funcionar, solo para descargar los instaladores.

### 2.2 En los puestos

Nada, con los paquetes autocontenidos. Sí se necesita:

- El **certificado del servidor** (`judo-server.crt`) instalado como raíz de confianza (§4.2).
- La línea del archivo *hosts* apuntando `judo-server` al `192.168.2.3` (doc 02, §2.2).

### 2.3 Si se usan paquetes **no** autocontenidos

La doc 00 recomienda publicar autocontenido precisamente para no tener esta conversación en el
pabellón. Si por tamaño de descarga se opta por lo contrario, entonces hay que instalar el runtime en
cada equipo, y no es el mismo en el servidor que en los puestos:

| Equipo | Runtime | Descarga |
|---|---|---|
| Servidor (API) | **ASP.NET Core Runtime 9** | `dotnet-runtime` + `aspnetcore-runtime` |
| Puestos (escritorio) | **.NET Runtime 9** | `dotnet-runtime` a secas |

La aplicación de escritorio usa Avalonia, no WPF, así que **no** necesita el *Desktop Runtime* de
Windows: le basta el runtime normal. En Linux, además, harían falta las bibliotecas del sistema que
el `.deb` declara como dependencias (doc 00, §7.2): `libx11-6`, `libice6`, `libsm6`,
`libfontconfig1`, `libicu*`.

---

## 3. Instalación del servidor

Ejemplo a lo largo de toda la sección: el servidor es el `192.168.2.3` y responde al nombre
`judo-server`.

> ### Hace falta licencia de servidor
>
> El servidor es la única parte del programa que la necesita: **los puestos no llevan ninguna** y su
> uso es ilimitado. Puede ser de pago, y se solicita escribiendo a
> **jcotolisanfelix@gmail.com**; sus condiciones se acuerdan en cada caso
> ([`LICENSE`](../LICENSE), cláusulas 2.3 a 2.8).
>
> Lo único que hace falta para pedirla es el **código de equipo** que la aplicación enseña en la
> pantalla de licencia de ese equipo (`JA-XXXXX-XXXXX-XXXXX-XXXXX`): un valor derivado de la máquina
> que no dice quién la usa. Llega un archivo firmado que se carga desde esa misma pantalla, y no
> hace falta que el servidor tenga Internet en ningún momento.
>
> Se puede instalar y preparar el servidor antes de tener la licencia —esta sección entera funciona
> igual—; lo que pide la licencia es **abrir la aplicación en ese equipo**. Conviene pedirla con
> margen y no la mañana del campeonato.

### Una sola orden

Toda esta sección —de §3.1 a §3.8, más el §5— está automatizada, y **el guion viene dentro del propio
paquete del servicio**, junto al ejecutable, la carpeta `Despliegue` con el SQL de roles y la carpeta
`Puestos` con los guiones que después se llevan a los puestos. No hay que descargar nada más ni
clonar el repositorio. En un servidor recién formateado, con el paquete descomprimido en su sitio:

```bash
# macOS y Linux
cd /opt/judoadministracion-api
sudo ./preparar-servidor.sh --licencia ~/licencia-JA-....json
```

```powershell
# Windows, en PowerShell abierto COMO ADMINISTRADOR
cd "C:\Program Files\JudoAdministracionServidor"
powershell -ExecutionPolicy Bypass -File .\preparar-servidor.ps1 -Licencia C:\...\licencia-JA-....json
```

**La licencia de este equipo es obligatoria.** Trae las contraseñas de PostgreSQL del servidor,
cifradas, y el guion no las ve: se las pide ya preparadas al propio binario del servicio. Se pide con
el código del equipo —`JudoAdministracion.Api --huella`, o la pantalla de licencia de la aplicación—
y la emite el Titular. Si se prepara el servidor desde la propia aplicación (botón «Instalar el
servidor en este equipo»), la licencia se carga ahí y no hay que pasar este parámetro.

**Sin parámetros.** Ésa es la idea: un servidor de competición necesita las diez cosas de la lista de
§1, y tener que acordarse de pedirlas una a una era la principal fuente de instalaciones a medias. En
diez pasos el guion:

| | Qué hace | Detalle |
|---|---|---|
| 1 | Comprueba que el paquete está donde debe y si el servidor es nuevo o ya estaba montado | §3.5 |
| 2 | Instala PostgreSQL si falta y comprueba que responde | §3.1 |
| 3 | Crea la base de datos con la codificación y la ordenación correctas | §3.2 |
| 4 | Crea `judo_owner` y `judo_api` con las contraseñas de la **licencia**, las extensiones, y reasigna los objetos que fueran de otra cuenta | §3.3, §10.1 |
| 5 | Emite el certificado con todos los nombres que hacen falta **y lo instala como raíz de confianza de este equipo** | §3.4 |
| 6 | Escribe el `appsettings.Local.json` del servicio | §3.5 |
| 7 | Arranca el servicio, crea el esquema, siembra los datos básicos y **hace el cambio de rol** | §3.6 |
| 8 | Escribe el `appsettings.Local.json` de **la aplicación de escritorio de este equipo**, como anfitrión | §5 |
| 9 | Pone la línea de *hosts* y abre el 8443 a la subred cerrando el 5432 | §3.8, doc 02 §3.3 |
| 10 | Registra el servicio del sistema, lo arranca y comprueba que responde por HTTPS de confianza | §3.7 |

Entre los pasos 7 y 8, uno más que no se numera porque no hay nada que decidir: **cierra PostgreSQL
con la licencia**. Fija sus contraseñas a los roles y al superusuario y deja `pg_hba.conf` admitiendo
solo conexiones con contraseña y desde el propio equipo. A partir de ahí nadie —tampoco el técnico—
entra sin contraseña, y las contraseñas no quedan escritas en ningún archivo: viajan en la licencia,
y el Titular las recupera de ella con la aplicación de licencias si hace falta entrar a un servidor.
Un servidor ya cerrado se reconoce al relanzar el guion —lo confirma el binario con la licencia
(`--probar-cierre`), no se deduce de que no se pueda entrar— y no se vuelve a tocar. Si está cerrado
pero lo han manipulado (otra contraseña del superusuario, `pg_hba.conf` tocado), el guion lo vuelve a
preparar y a cerrar, y para eso necesita la contraseña del superusuario.

**La contraseña del superusuario de PostgreSQL**, cuando hace falta —un PostgreSQL que ya la pedía
antes de esta instalación, un servidor cerrado y manipulado, o `--deshacer` en uno cerrado—, se
pregunta sin eco si el guion se lanza desde un terminal. Desde otro programa va en la variable de
entorno **`JUDO_CLAVE_SUPERUSUARIO`**; `--clave-superusuario` / `-ClavePostgres` siguen valiendo, pero
una contraseña en la línea de órdenes se ve en la lista de procesos y se queda en el historial. Con
`sudo`, la variable hay que dejarla pasar: `sudo --preserve-env=JUDO_CLAVE_SUPERUSUARIO ./preparar-servidor.sh …`.
En Windows, cuando es el guion el que instala PostgreSQL, la contraseña provisional que le pone hasta
el cierre se guarda en `%ProgramData%\JudoAdministracion\postgres-provisional.txt` (solo
Administradores y SYSTEM) para poder relanzarlo si algo se para antes del cierre, y se borra al
cerrar.

Al terminar deja en el *home* de quien lo ejecutó:

- **`judo-puestos/`** — el certificado público y los guiones de preparación de puestos, con un
  `LEEME.txt`. Es la carpeta que se copia a un USB y se lleva de puesto en puesto (§4).

Y deja escrito lo único que queda: cambiar la contraseña de `admin@judo.com` y dar de alta los
usuarios (§3.9).

**La carpeta donde se descomprime el paquete es obligatoria**: `/opt/judoadministracion-api` en macOS
y Linux, `C:\Program Files\JudoAdministracionServidor` en Windows. Es la ruta en la que la propia
aplicación de escritorio busca el servicio para arrancarlo ella sola (doc 00, §8.1). Si el paquete se
descomprime en otro sitio —Descargas es el caso típico, de abrir el archivo a doble clic sin fijarse
en el destino— el guion **para en el primer paso con un error** y no continúa.

En Windows, `-ExecutionPolicy Bypass` **no es opcional**: sin él sale *«la ejecución de scripts está
deshabilitada en este sistema»*, porque ésa es la directiva de fábrica y además un `.ps1` recién
descomprimido de un `.zip` descargado lleva la marca de Internet. Afecta sólo a esa ejecución, no al
equipo — lo que **no** hay que hacer es `Set-ExecutionPolicy`, que cambia la directiva del equipo
entero y luego nadie la deja como estaba.

#### Cuando hace falta hacer menos

Todos los parámetros del guion sirven para **no** hacer algo, no para pedirlo. Los que se usan de
verdad:

| Parámetro | Cuándo |
|---|---|
| `--sin-postgresql` / `-SinPostgresql` | PostgreSQL ya está instalado y no se quiere que lo toque |
| `--sin-aplicacion` / `-SinAplicacion` | El servidor **no** va a ejecutar la aplicación: el anfitrión es otro equipo (§5) |
| `--sin-cortafuegos` / `-SinCortafuegos` | El cortafuegos lo gestiona otra persona o una directiva de dominio |
| `--sin-servicio` / `-SinTarea` | No se quiere que la API arranque sola al encender el equipo |
| `--sin-confianza` / `-SinConfianza` | El servidor no ejecuta la aplicación y no debe confiar en su propio certificado |

Y los que cambian valores: `--nombre`, `--ip`, `--puerto`, `--bd`, `--dir`. `--ayuda` los lista
todos. El cortafuegos, además, **sólo se toca si ya había uno activo**: activar uno que estaba
apagado cambiaría el comportamiento del equipo mucho más allá de esta aplicación.

#### Se puede volver a ejecutar

Es idempotente, y eso es lo que lo hace útil más allá de la primera vez. Lo que ya está hecho lo
respeta —en concreto **no toca la configuración ni las contraseñas de un servidor ya montado**:
cambiarlas dejaría al servicio sin poder entrar en la base de datos y cerraría las sesiones
abiertas—. Y lo que falta, lo completa: si la aplicación de escritorio se instala *después* del
servicio, basta con volver a lanzarlo y la configurará, recuperando la contraseña de `judo_api` del
`appsettings.Local.json` que ya escribió.

> **Estado de las pruebas.** Los pasos 1 a 7 y el 10 del guion de macOS y Linux están probados de
> principio a fin contra un servidor real. Los pasos 8 y 9 —la configuración de la aplicación de
> escritorio y el cortafuegos— son nuevos y **todavía no se han ejecutado en una instalación real**;
> el 9 no toca nada si no hay un cortafuegos activo. El guion de Windows sigue la misma lógica y usa
> comandos estándar del sistema, pero **no se ha podido probar en un Windows real**. La primera vez,
> ejecútalo leyendo lo que dice cada paso.

**El resto de la sección sigue siendo útil**, y por eso está: explica *qué* hace cada paso y *por
qué*, que es lo que se necesita cuando algo falla, cuando hay que hacerlo a mano, o cuando toca
entender un servidor que montó otra persona.

### 3.1 PostgreSQL

> **Esto lo hace el guion solo** (paso 2), también en Windows y también cuando se lanza desde la
> aplicación: instala PostgreSQL en modo desatendido —sin asistente— y le pone al usuario `postgres`
> la contraseña que se le haya dado. Por eso esa contraseña se pide **antes** de instalar nada:
> cuando PostgreSQL ya está es la que hay que recordar, y cuando no está es la que se elige para el
> clúster nuevo. Después comprueba que responde y que la contraseña vale antes de seguir, que es
> donde se veía el fallo tarde y mal.
>
> Lo intenta por dos vías, en este orden:
>
> 1. **`winget`**, que además deja PostgreSQL registrado como paquete suyo y así `-Deshacer` puede
>    desinstalarlo con `winget uninstall`.
> 2. **El instalador de EDB descargado directamente**, cuando winget no consigue traerlo. Pasa: el
>    descargador de winget recibe un `0x80190193 : Prohibido (403)` de `get.enterprisedb.com` y se
>    para ahí, aunque el paquete esté en esa misma dirección y se descargue sin problema por otro
>    medio. El guion lo baja con `curl`, **comprueba su huella SHA-256** antes de ejecutarlo y lo
>    guarda en el temporal para no repetir los 375 MB en la siguiente ejecución. La versión y la
>    huella están fijadas en el guion (`$PgVersion`, `$PgHuella`); al subirlas hay que cambiar las
>    dos juntas.
>
> **Servidor sin salida a Internet.** Descarga el instalador en otro equipo y déjalo junto al guion
> con su nombre original (`postgresql-18.6-3-windows-x64.exe`), o pásalo con
> `-InstaladorPostgresql C:\ruta\al\instalador.exe`. Con `-InstaladorPostgresql` no se comprueba la
> huella: lo indicado a mano se usa tal cual, y puede ser otra versión a propósito.
>
> Lo que sigue es para instalarlo **a mano**: un PostgreSQL que ya estaba con otros datos dentro, o
> simplemente querer verlo paso a paso.

**Windows.** Instalador de EDB desde
[postgresql.org/download/windows](https://www.postgresql.org/download/windows/). Durante el
asistente:

- Componentes: **PostgreSQL Server** y **Command Line Tools** (contiene `psql`). *Stack Builder* no
  hace falta.
- Contraseña del superusuario `postgres`: apuntarla; se usa en §3.2 y §3.3.
- Puerto **5432**, el de por defecto.
- *Locale*: **`Spanish, Spain`** o `Default locale`; lo que no debe quedarse es `C`.

Después, añadir `psql` al PATH para no escribir la ruta completa cada vez, en PowerShell **como
administrador**:

```powershell
$env:Path += ";C:\Program Files\PostgreSQL\18\bin"
# Permanente:
[Environment]::SetEnvironmentVariable("Path",
    [Environment]::GetEnvironmentVariable("Path","Machine") + ";C:\Program Files\PostgreSQL\18\bin",
    "Machine")
```

**macOS.** Con Homebrew:

```bash
brew install postgresql@18
brew services start postgresql@18           # arranque al iniciar sesión este usuario
echo 'export PATH="/opt/homebrew/opt/postgresql@18/bin:$PATH"' >> ~/.zprofile
```

> **Homebrew se instala SIN `sudo`**, con el usuario normal, tal como dice
> [brew.sh](https://brew.sh) (el instalador pide la contraseña de administrador él solo cuando la
> necesita; eso es lo esperado). `sudo brew …` no funciona: Homebrew se niega con *«Running Homebrew
> as root is extremely dangerous»* porque no baja privilegios y las fórmulas acabarían compilando
> con acceso total al equipo. Si ya se instaló como root, se desinstala y se vuelve a instalar
> normal.
>
> `preparar-servidor.sh` sí se lanza con `sudo` —lo necesita para `/opt`, `/etc/hosts` y el
> LaunchDaemon—, y las órdenes de `brew` las ejecuta él solo con la identidad del usuario que
> inició la sesión.
>
> Como el clúster de Homebrew arranca con el `launchd` de ese usuario y no con el del sistema,
> PostgreSQL no sube hasta que ese usuario inicia sesión. En el servidor de competición conviene
> dejar activado el inicio de sesión automático (Ajustes del Sistema → Usuarios y grupos).

(Alternativa sin terminal: [Postgres.app](https://postgresapp.com/), que trae `contrib` incluido.)

**Linux (Debian / Ubuntu).**

```bash
sudo apt update
sudo apt install postgresql postgresql-contrib
sudo systemctl enable --now postgresql
```

`postgresql-contrib` **no es opcional**: sin él no existen `unaccent` ni `pgcrypto`, y la
inicialización del esquema falla (§3.6). En Fedora/RHEL el paquete es `postgresql-contrib` también, y
el clúster hay que inicializarlo a mano con `postgresql-setup --initdb`.

**En los tres sistemas:** PostgreSQL se queda escuchando **solo en local**, que es su configuración
de fábrica. No hay que tocar `listen_addresses` ni `pg_hba.conf`; la razón está explicada en la doc
02, §3.4.

Comprobación:

```bash
psql -U postgres -c "SELECT version();"
```

**Si ya había una versión anterior instalada.** Un salto de versión mayor (de la 14 a la 18, por
ejemplo) **no** conserva los datos por sí solo: cada versión mayor tiene su propia carpeta de datos y
la nueva arranca vacía. El camino seguro es volcar antes y restaurar después, con la versión vieja
todavía en marcha:

```bash
# 1. Con la versión ANTIGUA arrancada
pg_dumpall -U postgres > ~/copia-postgresql-antes-de-actualizar.sql

# 2. Instalar la nueva y dejar solo la nueva escuchando en el 5432
#    macOS:   brew services stop postgresql@14 && brew install postgresql@18 && brew services start postgresql@18
#    Linux:   sudo apt install postgresql-18   (y pg_upgradecluster / pg_dropcluster para la vieja)
#    Windows: instalador de EDB de la 18; el asistente NO migra, hay que restaurar el volcado

# 3. Restaurar
psql -U postgres -f ~/copia-postgresql-antes-de-actualizar.sql

# 4. Comprobar antes de borrar nada de la versión vieja
psql -U postgres -c "SELECT version();"
psql -U postgres -d JudoAdministracion -c "SELECT count(*) FROM eventos;"
```

`pg_dumpall` se lleva también los roles (`judo_owner`, `judo_api`) con sus contraseñas, así que
`appsettings.Local.json` del servidor sigue valiendo tal cual y no hay que volver a ejecutar
`preparar-servidor` con `--forzar-configuracion`. **Nunca hagas esto el día de la competición**: es la
única operación de toda esta guía que deja la base de datos inaccesible mientras dura.

### 3.2 Crear la base de datos

```bash
psql -U postgres -c "CREATE DATABASE \"JudoAdministracion\" ENCODING 'UTF8' LOCALE_PROVIDER icu ICU_LOCALE 'es-ES' TEMPLATE template0;"
```

**La ordenación va siempre en castellano**, y no la que traiga PostgreSQL: el instalador la toma
del sistema, y en un Windows o un Linux en inglés la Ñ queda mezclada con la N en todos los
listados. `ICU_LOCALE 'es-ES'` no depende del idioma del equipo (PostgreSQL 15 o posterior). Si ese
PostgreSQL no trae ICU, se usa la española del sistema: `LOCALE 'Spanish_Spain.1252'` en Windows,
`LOCALE 'es_ES.UTF-8'` en macOS y Linux. `preparar-servidor` prueba las tres en ese orden.

**Las comillas dobles alrededor del nombre son obligatorias.** PostgreSQL pasa a minúsculas todo
identificador sin comillar, así que `CREATE DATABASE JudoAdministracion` crea
`judoadministracion` —en minúsculas— y la cadena de conexión de la aplicación, que pide
`Database=JudoAdministracion`, no la encuentra. Es un fallo que se manifiesta mucho más tarde y
cuesta relacionar con su causa.

Comprobar la codificación y la ordenación:

```bash
psql -U postgres -l
```

Debe mostrar `UTF8` y una ordenación española: *Locale Provider* `icu` con `es-ES`, o un
*Collate* `es_ES.UTF-8` (macOS y Linux) o `Spanish_Spain.1252` / `es-ES` (Windows; ahí la
ordenación no depende de la página de códigos que aparece en el nombre). Con `C` o `POSIX` los
apellidos acentuados salen todos al final, y con una inglesa (`en_US.UTF-8`,
`English_United States.1252`) la Ñ va mezclada con la N.
Verificación directa:

```bash
psql -U postgres -d JudoAdministracion -tAc \
  "SELECT CASE WHEN (SELECT string_agg(x, '|' ORDER BY x) FROM (VALUES (U&'\00C1vila'),('Alicante'),('Zamora'),(U&'\00D1u\00F1o'),('Nuria'),('Ozores')) t(x)) = U&'Alicante|\00C1vila|Nuria|\00D1u\00F1o|Ozores|Zamora' THEN 'ok' ELSE 'no' END;"
```

Correcto: `ok`. Si sale `no`, la ordenación no es la española y hay que recrear la base de datos
con la orden de arriba (se hace ahora sin coste; después obligaría a volcar y restaurar).

La consulta va escrita con escapes `U&'\00C1'`, que son las mismas letras acentuadas pero en ASCII,
y responde `ok`/`no` en lugar del listado. No es un capricho: la consola de Windows trabaja en su
página de códigos (850 o 437) mientras que PostgreSQL devuelve UTF-8, así que un `Ávila` que
viaje entero por ahí se ve como `├üvila` y una comparación hecha fuera del servidor falla aunque la
ordenación sea perfecta. Preguntando dentro del servidor y respondiendo en ASCII no hay nada que
se pueda estropear por el camino. Si aun así se quiere ver el listado, primero `chcp 65001`.

### 3.3 Roles de PostgreSQL

El repositorio trae el guion listo en `JudoAdministracion.Api/Despliegue/01_roles.sql`. Crea dos
roles con propósitos distintos, y esa separación es la que hace que una contraseña filtrada no
permita alterar el esquema:

| Rol | Para qué | Puede |
|---|---|---|
| `judo_owner` | Dueño del esquema | Crear y modificar tablas, funciones y disparadores |
| `judo_api` | Con el que corre el servicio en competición | Leer y escribir datos. **No** puede tocar el esquema |

Las contraseñas se le pasan como parámetros; no están escritas dentro del archivo, que está en git:

```bash
psql -U postgres -d JudoAdministracion \
     -v clave_owner="$(openssl rand -hex 16)" \
     -v clave_api="$(openssl rand -hex 16)" \
     -f JudoAdministracion.Api/Despliegue/01_roles.sql
```

Así generadas no se pueden leer después, claro: para saberlas hay que ponerlas a mano en lugar del
`openssl rand`, o dejar que el guion de preparación las genere y las anote por ti, que es la razón
de ser de la licencia del equipo (el Titular las ve con la aplicación de licencias).

Hay que lanzarlo **con la base de datos ya creada** (§3.2), porque hace
`ALTER DATABASE … OWNER TO judo_owner`. Es idempotente: volver a ejecutarlo repone los permisos. Y
si se pasa `-v rotar_claves=off`, deja las contraseñas que ya haya y se limita a los permisos —que es
lo que interesa en un servidor ya en marcha, donde cambiar la de `judo_api` dejaría al servicio sin
poder entrar—.

Además de los roles, el guion instala las dos extensiones que hacen falta (`unaccent`, que usa la
búsqueda de nombres sin acentos, y `pgcrypto`, que hará falta en §3.9 para dar de alta usuarios). Se
crean aquí, con superusuario, para no depender de que el dueño de la base de datos pueda hacerlo.

Comprobación, tal como indica el propio guion:

```bash
psql -U judo_api -d JudoAdministracion -c "CREATE TABLE prueba (x int);"   # debe dar permiso denegado
```

Que ese comando **falle** es la señal de que los permisos están bien puestos, y merece la pena
insistir en la comprobación porque **durante mucho tiempo no falló**. En PostgreSQL 14 y anteriores,
el esquema `public` concede `CREATE` a `PUBLIC` —es decir, a cualquier rol— de fábrica, así que
`judo_api` podía crear tablas pese a no tener ningún permiso que se lo permitiera y la separación de
los dos roles era decorativa. El guion lo corrige con un `REVOKE CREATE ON SCHEMA public FROM
PUBLIC`; en la 15 y posteriores viene revocado de serie. Si has preparado un servidor con una versión
anterior de este archivo, vuelve a ejecutarlo (`-v rotar_claves=off`) y comprueba la línea de arriba.

> **Sobre la versión mínima de PostgreSQL.** El esquema declara
> `CREATE EXTENSION IF NOT EXISTS unaccent`, y quien lo ejecuta al arrancar es `judo_owner`, que no
> es superusuario. Desde PostgreSQL 13 `unaccent` y `pgcrypto` son extensiones *de confianza* y el
> dueño de la base de datos puede instalarlas; en versiones anteriores hace falta superusuario. Por
> eso las crea este guion y no el arranque del servicio: así funciona en cualquier versión. Sueltas,
> si hiciera falta:
>
> ```bash
> psql -U postgres -d JudoAdministracion -c "CREATE EXTENSION IF NOT EXISTS unaccent;"
> psql -U postgres -d JudoAdministracion -c "CREATE EXTENSION IF NOT EXISTS pgcrypto;"
> ```

### 3.4 Certificado HTTPS

> **Lo hace el guion** (paso 5), y además lo instala como raíz de confianza de este equipo, que es
> lo que necesita el anfitrión para conectarse a su propio servidor.

La API habla HTTPS incluso dentro de la red local, porque por ella viajan credenciales y resultados
de combate (doc 02, §4). Como no hay dominio público, el certificado es autofirmado y se genera **una
sola vez** en el servidor.

**`dotnet dev-certs https` no sirve aquí:** solo emite certificados para `localhost`, y los puestos
conectan a `judo-server`. La validación fallaría en los cinco. Con OpenSSL, en cambio, se controla la
lista de nombres del certificado.

Crear `san.cnf`:

```ini
[req]
distinguished_name = dn
x509_extensions    = ext
prompt             = no

[dn]
CN = judo-server

[ext]
# Todos los nombres y direcciones por los que se puede llegar al servidor. Si falta uno, el cliente
# que use ese nombre rechaza la conexión.
subjectAltName   = DNS:judo-server, DNS:localhost, IP:192.168.2.3, IP:127.0.0.1
basicConstraints = critical, CA:FALSE
keyUsage         = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
```

Generar el certificado y el `.pfx` que lee el servicio:

```bash
# Cinco años: cubre de sobra la vida útil de esta instalación
openssl req -x509 -newkey rsa:2048 -sha256 -days 1825 -nodes \
    -keyout judo-server.key -out judo-server.crt -config san.cnf

openssl pkcs12 -export -out judo-server.pfx \
    -inkey judo-server.key -in judo-server.crt \
    -passout pass:LA_CONTRASEÑA_DEL_PFX
```

Comprobar que los nombres han quedado dentro:

```bash
openssl x509 -in judo-server.crt -noout -subject -ext subjectAltName
```

```
subject=CN=judo-server
X509v3 Subject Alternative Name:
    DNS:judo-server, DNS:localhost, IP Address:192.168.2.3, IP Address:127.0.0.1
```

Quedan tres archivos con destinos distintos:

| Archivo | Dónde va | Advertencia |
|---|---|---|
| `judo-server.pfx` | Solo el servidor, junto al servicio | Lleva la clave privada. **No sale del servidor** |
| `judo-server.key` | Se guarda con las copias de seguridad | Clave privada suelta |
| `judo-server.crt` | Se copia a **todos** los puestos (§4.2) | Es la parte pública; se puede repartir sin problema |

`*.pfx` está en el `.gitignore` del repositorio, así que no hay riesgo de subirlo por descuido.

### 3.5 Instalar el servicio y configurarlo

> **Lo hace el guion** (pasos 1 y 6). Esto explica qué escribe y por qué, que es lo que hace falta
> cuando algo falla o cuando hay que tocar la configuración a mano.

Descomprimir el paquete `api-<sistema>` de la doc 00 en su sitio definitivo:

| Sistema | Ruta recomendada |
|---|---|
| Windows | `C:\Program Files\JudoAdministracionServidor\` |
| macOS | `/opt/judoadministracion-api/` |
| Linux | `/opt/judoadministracion-api/` |

Copiar `judo-server.pfx` a esa misma carpeta y crear ahí `appsettings.Local.json`.

**Para el primer arranque, la cadena de conexión usa `judo_owner`**, porque es lo que va a crear el
esquema:

```json
{
    "Servidor": {
        "Url": "https://0.0.0.0:8443",
        "CertificadoPfx": "judo-server.pfx",
        "CertificadoPassword": "LA_CONTRASEÑA_DEL_PFX",
        "ConnectionString": "Host=localhost;Port=5432;Database=JudoAdministracion;Username=judo_owner;Password=LA_DE_OWNER",
        "ClaveFirmaTokens": "una-cadena-larga-y-aleatoria-de-al-menos-32-caracteres",
        "HorasValidezToken": 16,
        "IpsAnfitrion": [],
        "InicializarBaseDeDatos": true
    }
}
```

Cuatro valores que merecen atención:

- **`Url`**: `0.0.0.0` significa «todas las interfaces». Con `localhost` el servicio solo se vería a
  sí mismo y ningún puesto llegaría.
- **`ClaveFirmaTokens`**: con la que se firman las sesiones. Mínimo 32 caracteres —el servicio se
  niega a arrancar con menos— y **estable entre reinicios**: si cambia, todas las sesiones abiertas
  dejan de valer y hay que volver a iniciar sesión en los cinco puestos. En mitad de una competición
  no interesa. Una forma cómoda de generarla:
  ```bash
  openssl rand -base64 48
  ```
- **`Host=localhost`** en la cadena de conexión, nunca la IP de red. La base de datos no se expone.
- **`InicializarBaseDeDatos`**: `true` ahora; en §3.6 pasa a `false`.

`Windows`: cuidado con el editor de texto. El archivo debe quedar en UTF-8 sin BOM; el Bloc de notas
moderno lo hace bien, pero conviene comprobarlo si el servicio se queja de la configuración.

### 3.6 Primer arranque: crear el esquema

> **Lo hace el guion** (paso 7), incluido el cambio de rol del final, que es donde más fácil es
> equivocarse. Esto explica el baile completo, que hay que repetir a mano en cada actualización con
> cambios de esquema (§7).

Ejecutar el servicio **a mano**, en primer plano, para ver lo que hace:

```bash
cd /opt/judoadministracion-api        # o la carpeta correspondiente
./JudoAdministracion.Api             # Windows: .\JudoAdministracion.Api.exe
```

En este arranque el servicio crea las tablas, las funciones de sorteo y propagación, los
disparadores de tiempo real y los datos básicos (continentes, países, comunidades, ciudades, clubes,
categorías con sus pesos, funciones y sistemas de competición), además del usuario administrador
inicial. Debe terminar mostrando:

```
info: JudoAdministracion.Api.TiempoReal.EscuchaCambiosPostgres[0]
      Escuchando avisos de cambio en el canal judo_cambios.
info: Microsoft.Hosting.Lifetime[14]
      Now listening on: https://0.0.0.0:8443
info: Microsoft.Hosting.Lifetime[0]
      Application started. Press Ctrl+C to shut down.
```

Sin cerrarlo, desde otra terminal del mismo equipo:

```bash
curl --cacert judo-server.crt https://localhost:8443/api/estado
```

```json
{"estado":"ok"}
```

Y comprobar que el esquema está:

```bash
psql -U judo_owner -d JudoAdministracion -c "\dt"        # 14 tablas
psql -U judo_owner -d JudoAdministracion -c "SELECT count(*) FROM paises;"
```

Ahora se para el servicio (`Ctrl+C`) y **se cambian dos valores** de
`appsettings.Local.json` para la configuración definitiva:

```json
"ConnectionString": "Host=localhost;Port=5432;Database=JudoAdministracion;Username=judo_api;Password=LA_DE_API",
"InicializarBaseDeDatos": false
```

Este paso no es opcional y conviene entender por qué:

- Con `judo_api` **y** `InicializarBaseDeDatos: true`, el servicio intenta redefinir funciones y
  disparadores en cada arranque y **falla con permiso denegado**, porque ese rol precisamente no
  puede. Los dos cambios van juntos.
- Durante la competición el servicio corre con el rol que solo puede leer y escribir datos. Si
  alguien se hiciera con esa contraseña, no podría alterar el esquema ni la lógica de sorteo que vive
  dentro de la base de datos.

Vuelve a arrancarse a mano una vez para confirmar que sigue en pie con el rol nuevo, y se comprueba
otra vez `/api/estado`.

> **La contraseña se escribe en claro y el servicio la cifra.** Al arrancar, si la contraseña de
> `ConnectionString` está en claro, el servicio la cifra para ESTE equipo y reescribe el archivo:
> queda como `Password=cifrado:…` (DPAPI de equipo en Windows; AES con una clave derivada del
> identificador del equipo en macOS y Linux). Así no se puede leer ni usar en una copia del archivo
> que salga de aquí. Para cambiarla basta con volver a escribirla en claro: se cifra en el siguiente
> arranque. Los guiones de preparación ya la escriben cifrada, también en el `appsettings.Local.json`
> de la aplicación de escritorio del servidor, que ella no puede reescribir. Un archivo cifrado en
> otro equipo no se puede descifrar aquí: el servicio no arranca y lo dice, y la solución es la misma,
> escribir la contraseña en claro.

> Cuando una versión futura cambie el esquema, se repite este baile: `judo_owner` +
> `InicializarBaseDeDatos: true` para el arranque de la actualización, y vuelta a `judo_api` +
> `false`. Está en §7.

### 3.7 Dejarlo como servicio del sistema

> **Lo hace el guion** (paso 10): `systemd` en Linux, `launchd` en macOS y una tarea programada al
> inicio en Windows.

Para que arranque solo al encender el equipo, aunque nadie inicie sesión. Las unidades y los
comandos completos están en la doc 00:

| Sistema | Mecanismo | Dónde |
|---|---|---|
| Linux | `systemd` | doc 00, §7.3 |
| macOS | `launchd` | doc 00, §6.2 |
| Windows | Tarea programada al inicio (o servicio, con el cambio de código que se indica) | doc 00, §5.1 |

En los tres casos hay un detalle que se paga caro si se olvida: **el directorio de trabajo debe ser
la carpeta del servicio**. Tanto `judo-server.pfx` como `appsettings.Local.json` se buscan por ruta
relativa, así que un servicio que arranque en `/` no encuentra su configuración y muere al instante.

Después de configurarlo, **reiniciar el servidor** y comprobar que el servicio ha subido solo:

```bash
curl --cacert judo-server.crt https://localhost:8443/api/estado
sudo systemctl status judo-api           # Linux
sudo launchctl list | grep es.judo.api   # macOS
```

### 3.8 Cortafuegos

**Lo hace el guion** (paso 9), así que normalmente no hay nada que hacer aquí. Lo que deja:

- El **8443** abierto solo a la subred de la competición (`192.168.2.0/24`).
- El **5432** cerrado a todo lo que no sea `localhost`.

Con un matiz deliberado: **solo toca el cortafuegos si ya había uno activo**. Activar uno que estaba
apagado cambiaría el comportamiento del equipo mucho más allá de esta aplicación, y no es lo que
nadie espera de un guion de instalación. Reconoce `ufw` y `firewalld` en Linux y el cortafuegos de
Windows; en macOS no hay regla que poner, porque filtra por aplicación y no por puerto.

El guion comprueba además que PostgreSQL escuche solo en local (`listen_addresses`), que es la mitad
importante del asunto y no depende del cortafuegos. Si avisa de lo contrario, la configuración está
en la doc 02, §3.4.

Los comandos por sistema, para hacerlo a mano, están en la doc 02, §3.3, y la comprobación de que
PostgreSQL *no* responde desde fuera —que debe fallar— en la doc 02, §5.3.

### 3.9 Usuarios

**Esto es lo único que el guion no hace**, porque es lo único que requiere criterio: quién entra, con
qué contraseña y con qué papel.

La inicialización deja un solo usuario:

| Correo | Contraseña | Rol |
|---|---|---|
| `admin@judo.com` | `admin123` | `admin` |

**La aplicación obliga a cambiar esa contraseña en el primer inicio de sesión**: quien entra con
`admin123` —ese usuario o cualquier otro al que se le haya puesto— ve un aviso y no pasa del login
sin poner una nueva. No es solo la pantalla: el servidor rechaza cualquier otra operación con esa
sesión (responde `428`), así que tampoco se puede usar desde otro programa.

Las altas, los cambios y los desbloqueos se hacen desde el icono de la persona de la pantalla de
login, en el equipo servidor (**Usuarios**). Ahí mismo están las reglas de bloqueo:

- **Un usuario** que falla la contraseña **5 veces seguidas** queda bloqueado **un día**, o hasta que
  se le desbloquee desde Usuarios (también se desbloquea al ponerle una contraseña nueva).
- **Un equipo** desde el que se falla **10 veces seguidas**, con el usuario que sea, queda bloqueado
  hasta que se quite a mano en **Usuarios → Equipos bloqueados**. Ahí también se puede bloquear una
  MAC a mano. El servidor reconoce el equipo por la MAC de su tarjeta de red, que saca de su propia
  tabla ARP, así que solo ve los equipos de su misma red; el propio servidor no se bloquea nunca.

Los fallos se olvidan pasado un día sin fallar. Si hiciera falta hacerlo por SQL, la contraseña se
guarda como hash bcrypt y `pgcrypto` genera hashes que la aplicación acepta (comprobado:
`crypt(…, gen_salt('bf', 11))` produce hashes `$2a$` que valida `BCrypt.Verify`):

```sql
-- Cambiar la contraseña del administrador
UPDATE usuarios
   SET password_hash = crypt('LA_NUEVA_CONTRASEÑA', gen_salt('bf', 11)),
       fecha_update  = NOW()
 WHERE email = 'admin@judo.com';
```

Los tres roles que entiende el servidor, y a quién corresponde cada uno:

| Rol | Quién | Qué puede hacer |
|---|---|---|
| `admin` | Responsable de la competición | Todo, incluida la configuración del evento y los datos maestros |
| `operador` | Compañeros en los puestos `.5`–`.9` | Participantes, pesaje, sorteo, orden de combates y resultados |
| `marcador` | Marcadores de tatami `.11`–`.20` | Solo anotar el resultado de los combates |

Un usuario por persona, no uno compartido: las tablas guardan quién insertó y quién modificó cada
fila (`usuario_insert` / `usuario_update`), y con una cuenta común esa traza no vale para nada.

```sql
INSERT INTO usuarios (nombre, email, password_hash, rol)
VALUES ('María López', 'maria@ejemplo.es',
        crypt('su-contraseña', gen_salt('bf', 11)), 'operador');
```

Comprobar que la contraseña funciona, desde el propio servidor:

```bash
curl --cacert judo-server.crt -X POST https://localhost:8443/api/auth/login \
     -H "Content-Type: application/json" \
     -d '{"Email":"maria@ejemplo.es","Password":"su-contraseña"}'
```

Devuelve un token y los datos del usuario. Una contraseña equivocada devuelve **401** y el mismo
mensaje que un correo inexistente, a propósito: no interesa decir qué cuentas están dadas de alta.

Hay una precaución que no se ve venir: **el nombre del sistema donde se escriben las contraseñas
importa**. Si se dan de alta usuarios desde una terminal, la contraseña queda en el historial del
intérprete de comandos y en el registro de sentencias de PostgreSQL. Para un club es aceptable;
conviene al menos borrar el historial (`history -c`) al terminar.

---

### 3.10 Imágenes de los informes: logo, patrocinadores y banderas

Los PDF llevan tres cosas que cambian de una federación a otra y que **no hace falta recompilar para
cambiar**: el logo de la cabecera, la tira de patrocinadores del pie y las banderas de clubes,
comunidades y países. Todas salen de una carpeta del servidor:

| Sistema | Carpeta |
|---|---|
| Linux y macOS | `/opt/judoadministracion-assets` |
| Windows | `C:\ProgramData\JudoAdministracion\Assets` |

La crea `preparar-servidor` (paso 6) y **la aplicación la rellena sola** con lo que trae dentro la
primera vez que genera un informe: `Images/logo.png` y todas las banderas conocidas en `Flags/`,
más un `LEEME.txt` que explica lo mismo que esta sección. La variable de entorno `JUDO_ASSETS` la
lleva a otro sitio, si hiciera falta.

| Archivo | Qué es |
|---|---|
| `Images/logo.png` | El logo que encabeza **todos** los informes, los cuadros de combates y la pantalla de inicio de sesión |
| `Images/sponsors.png` | La tira de patrocinadores del pie. **No viene ninguna**: mientras no se deje ahí, los informes se imprimen sin pie |
| `Flags/ESP.png`, `Flags/ESP_VAL.png`, `Flags/ESP_VAL_ALC.png`… | Banderas por código, de lo más general a lo más concreto. Se usa la más concreta que exista, así que un club sin escudo propio sale con la bandera de su comunidad. Se actualizan solas y aparte de la aplicación (§7.6) |

Todo son **PNG**. Lo que hay en la carpeta manda sobre lo que la aplicación trae dentro, y **borrar
un archivo devuelve el de fábrica**: no hay forma de dejar la instalación sin logo por equivocarse
de archivo. El cambio se ve en el siguiente informe que se genere, sin reiniciar el servicio.

La tira de patrocinadores conviene guardarla a **1280 × 75 píxeles**. Cualquier otro tamaño vale —se
ajusta al ancho de la hoja sin deformarse, y nunca pasa de 75 puntos de alto—, pero con esas medidas
sale nítida al imprimir y ocupa el ancho entero sin márgenes a los lados.

La carpeta va **fuera** de la del servicio a propósito: al actualizar, esa se sustituye entera por la
versión nueva y se llevaría por delante lo que hubiera puesto la federación. Al desinstalar con
`--deshacer` sí se borra, como el resto de lo que crea la instalación.

> **Un evento puede llevar los suyos.** En el formulario del evento (*Eventos → Editar → Imágenes de
> los informes*) se cargan un logo y un pie **propios de esa competición**, que mandan sobre los de
> esta carpeta y se guardan en la base de datos, así que los ven todos los puestos a la vez. Se
> quitan desde el mismo sitio, y entonces el evento vuelve a usar los de aquí.

---

## 4. Instalación de un puesto de administración

Repetir en cada equipo `192.168.2.5`–`.9`. Son tres pasos y hay que hacer los tres, en este orden:

1. **Instalar la aplicación** con su instalador (§4.1).
2. **Poner la IP fija** con `configurar-red` (doc 02, §2.2).
3. **Preparar el puesto** con `preparar-puesto`: certificado, nombre, configuración y comprobación.

Los dos últimos son dos órdenes sin parámetros, y están descritos justo aquí debajo.

### Los dos guiones

En el servidor, `preparar-servidor` dejó en el *home* una carpeta **`judo-puestos/`** con todo lo que
hace falta aquí: el certificado público (`judo-server.crt`), los cuatro guiones de preparación —los
de los dos sistemas, porque el servidor puede ser un Linux y los puestos, portátiles con Windows— y
un `LEEME.txt`. Se copia a un USB y se lleva de puesto en puesto.

En cada puesto, con la aplicación ya instalada (§4.1) y desde esa carpeta:

```bash
# macOS y Linux
sudo ./configurar-red.sh          # 1. dirección IP fija y puerta de enlace
sudo ./preparar-puesto.sh         # 2. certificado, nombre, configuración y comprobación
```

```powershell
# Windows, en PowerShell como administrador. -ExecutionPolicy Bypass es imprescindible: sin él,
# «la ejecución de scripts está deshabilitada en este sistema». Vale sólo para esa ejecución.
powershell -ExecutionPolicy Bypass -File .\configurar-red.ps1
powershell -ExecutionPolicy Bypass -File .\preparar-puesto.ps1
```

**Ninguno de los dos necesita parámetros.** `configurar-red` enseña las interfaces de red del equipo
para elegir cuál se toca, propone la IP libre que le corresponde al rol —del `.5` al `.9` si es un
puesto— y avisa si esa dirección ya responde. `preparar-puesto` encuentra el certificado solo (a su
lado, en la carpeta desde la que se lanza, o en el *home*), comprueba **antes** que sirve para el
nombre `judo-server` y no está caducado, lo instala, pone la línea de *hosts*, escribe la
configuración de la aplicación y termina probando la cadena entera:

```
✓ 1. llego al servidor 192.168.2.3
✓ 2. el nombre judo-server resuelve
✓ 3. el puerto 8443 está abierto
✓ 4. HTTPS de confianza: el servidor responde {"estado":"ok"}

  Este puesto está listo.
```

Cada comprobación que falla dice en qué capa está el problema, en lugar de dejar un «no conecta»
genérico.

**Y los dos se deshacen**, que es lo que importa cuando el portátil es de alguien y esa tarde se lo
lleva a su casa:

```bash
sudo ./preparar-puesto.sh --deshacer      # quita el certificado y la configuración
sudo ./configurar-red.sh --deshacer       # devuelve la red a como estaba
```

El guion de red guarda la configuración anterior antes de tocar nada (en
`/etc/judo-red-anterior.conf`, o `C:\ProgramData\JudoAdministracion\red-anterior.json`), así que el
`--deshacer` no deja el equipo «en automático» a lo bruto: si tenía su propia IP fija y sus propios
DNS, se los devuelve tal cual. Y de `/etc/hosts` quita solo las líneas que puso él, reconocibles por
la marca `# JudoAdministracion`.

Los dos aceptan `--simular` (`-Simular`), que dice lo que harían sin cambiar nada. En
`preparar-puesto` la simulación **sí ejecuta las comprobaciones**, porque no modifican nada: es la
forma de diagnosticar un puesto ya montado sin tocarle un pelo.

> Las versiones de macOS y Linux están probadas. Las de Windows siguen la misma lógica pero **no se
> han podido probar en un Windows real**: la primera vez, `-Simular`.

### La otra vía: desde la propia aplicación

Lo mismo, sin tocar una terminal, y sirve cuando no se tiene el USB delante: en la pantalla de inicio
de sesión, la rueda dentada de arriba a la derecha → **Red de la competición**.

Esa pantalla está antes del *login* a propósito, y es la única que puede estarlo: si la red está mal
no se puede iniciar sesión, así que es el único momento en que sirve de algo. Es **intercambiable con
los guiones** —comparten el archivo donde guardan la configuración anterior y la marca de las líneas
del archivo *hosts*, así que se puede configurar por una vía y deshacer por la otra— y trae tres
cosas que merece la pena conocer:

- **Diagnostica al entrar, sin pedir permisos.** Enseña en qué punto de la cadena está el problema:
  si este equipo tiene la IP que le toca, si llega al servidor, si el nombre resuelve, si el puerto
  está abierto y si el certificado es de confianza. Comprobar no cambia nada, así que la pantalla se
  puede abrir solo para mirar.
- **La comprobación del HTTPS la hace con el mismo `HttpClient` que usa la aplicación para conectar.**
  Lo que dice ahí es exactamente lo que la aplicación se va a encontrar, no una aproximación con otra
  herramienta que tiene sus propios almacenes de certificados.
- **Enseña qué direcciones del rango están libres.** Al elegir la IP, las que ya responden salen en
  rojo y marcadas «EN USO», y con una de esas seleccionada no deja aplicar. Es la defensa contra el
  duplicado de la doc 02, §5.2, que es el fallo más difícil de diagnosticar de la competición. Solo
  puede saberlo si el equipo ya está en esa red; si no, las deja en gris en vez de darlas por libres.

La pantalla **cambia según el papel del equipo**, porque lo que necesita un puesto y lo que necesita
el servidor no es lo mismo:

| | Puesto | Servidor |
|---|---|---|
| Dirección IP fija | Sí, del `.5` al `.9` | Sí, la `.3` |
| Nombre `judo-server` en *hosts* | Sí | No: se conecta a sí mismo por `localhost` |
| Certificado | Lo **instala**, traído del servidor | Lo **emite**, y lo instala también aquí |

En el servidor, la sección 2 pasa a ser **«Generar certificado»**: emite los tres archivos de §3.4
sin salir de la aplicación y sin pedir permisos de administrador —emitir no los necesita; instalarlo
después, sí—. Es la vía para reemitir un certificado en un servidor ya montado; en uno nuevo esto ya
lo ha hecho `preparar-servidor`. Al terminar enseña la contraseña del `.pfx`, que hay que copiar al
`appsettings.Local.json` del servicio (`Servidor:CertificadoPassword`) y **no se puede volver a
averiguar**, y la ruta del `.crt`, que es el único de los tres que se reparte a los puestos.

Aplicar la configuración y deshacerla sí cambian el sistema, así que piden permisos de administrador
—uno por operación, no uno por cada cosa que se toca—. En el apartado 3 de esa misma pantalla está el
botón de **deshacer**, que devuelve el equipo a como estaba.

> La rueda dentada tiene ahora dos entradas y con condiciones distintas: **Red** aparece en todos los
> equipos, y **Datos básicos** solo en el servidor, porque va directa a la base de datos.

El resto de la sección explica lo que hacen esos guiones, que es lo que se necesita cuando algo falla
o cuando hay que hacerlo a mano.

### 4.1 Instalar la aplicación

**Windows.** Ejecutar el `.exe` generado en la doc 00, §5. Para los cinco puestos, en modo
desatendido:

```powershell
.\JudoAdministracion-1.0.0.1-win-x64.exe /SILENT /TASKS="desktopicon"
```

Queda en `C:\Program Files\JudoAdministracion\`.

**macOS.** Abrir el `.dmg` y arrastrar la aplicación a *Aplicaciones*. Si al abrirla aparece «no se
puede comprobar si contiene malware» (Gatekeeper, doc 00, §10):

```bash
xattr -dr com.apple.quarantine /Applications/JudoAdministracion.app
```

**Linux.** Con el paquete `.deb`:

```bash
sudo apt install ./judoadministracion_1.0.0.1_amd64.deb
```

Con `apt` y no con `dpkg -i`, para que resuelva las dependencias. Queda en
`/opt/judoadministracion/` y aparece en el menú de aplicaciones. Si se usa el AppImage, basta con
`chmod +x` y ejecutarlo.

### 4.2 Instalar el certificado del servidor

> **Lo hace el guion** (paso 2), y antes comprueba que el certificado sirve para el nombre
> `judo-server` y que no está caducado.

Sin este paso la aplicación **no conecta**: rechaza el certificado del servidor por no conocer quién
lo emitió. Copiar `judo-server.crt` (solo el `.crt`, nunca el `.pfx`) al puesto y:

**Windows**, en PowerShell **como administrador**:

```powershell
certutil -addstore -f Root judo-server.crt
# Comprobar:
Get-ChildItem Cert:\LocalMachine\Root | Where-Object { $_.Subject -like "*judo-server*" }
```

**macOS**:

```bash
sudo security add-trusted-cert -d -r trustRoot \
     -k /Library/Keychains/System.keychain judo-server.crt
```

**Linux (Debian / Ubuntu)**:

```bash
sudo cp judo-server.crt /usr/local/share/ca-certificates/judo-server.crt
sudo update-ca-certificates
```

En los tres casos se instala **para todo el equipo**, no para el usuario: la aplicación puede acabar
ejecutándose con otra cuenta. En los tres, además, .NET usa el almacén del sistema, así que con esto
la aplicación ya confía en el servidor sin más configuración.

Comprobación, sin abrir la aplicación:

```bash
curl https://judo-server:8443/api/estado          # sin --cacert: si responde, la confianza está puesta
```

```powershell
# Windows
Invoke-RestMethod https://judo-server:8443/api/estado
```

### 4.3 El archivo *hosts*

> **Lo hacen los dos guiones** (`configurar-red` y `preparar-puesto`, paso 3). Los dos marcan la
> línea con `# JudoAdministracion`, así que da igual cuál la ponga y cuál la quite.

La aplicación busca el servidor por **nombre**, no por IP, para que el plan de contingencia de la doc
02 (§7) funcione sin tocar los cinco puestos. Añadir la línea:

- Windows: `C:\Windows\System32\drivers\etc\hosts` (editar como administrador)
- macOS / Linux: `/etc/hosts`

```
192.168.2.3    judo-server
```

### 4.4 Configuración de la aplicación

**La escribe `preparar-puesto`** (paso 4), y se reduce a dos líneas:

```json
{
    "ApiBaseUrl": "https://judo-server:8443",
    "ConnectionString": ""
}
```

Es exactamente lo que necesita un puesto de la red: el nombre del servidor y **ninguna** credencial
de base de datos. Todo va por la API.

El archivo se escribe **siempre**, aunque coincida con el `appsettings.json` que ya trae el paquete.
Cuesta un archivo y a cambio el estado del puesto es explícito: se puede leer qué tiene configurado
sin deducirlo de la ausencia de nada, y `--deshacer` sabe qué quitar. Las rutas donde queda:

| Sistema | Carpeta |
|---|---|
| Windows | `C:\Program Files\JudoAdministracion\` |
| macOS | `/Applications/JudoAdministracion.app/Contents/MacOS/` |
| Linux | `/opt/judoadministracion/` |

Las tres exigen permisos de administrador para escribir en ellas, lo cual es conveniente: la
configuración de un puesto no debe poder cambiarla quien lo esté usando.

Si el guion se encuentra un `appsettings.Local.json` que **no** escribió él, no lo toca y avisa: es
la señal de que ese equipo se configuró a mano y borrarlo sería tirar la decisión de alguien.

> Existen también las variables de entorno `JUDO_API_URL` y `JUDO_DB_CONNECTION`, pero **solo se
> aplican si el JSON no define ese valor** (ver `ConfiguracionApp.Cargar()`). Como el archivo sí
> define `ApiBaseUrl`, en la práctica la vía para cambiarlo es el archivo. Conviene saberlo para no
> perder el tiempo exportando una variable que no va a tener efecto.

---

## 5. El equipo anfitrión

Hay operaciones que afectan a toda la competición a la vez —señaladamente **activar un evento**, que
le cambia bajo los pies la pantalla a los demás puestos— y están reservadas al equipo que *hostea* la
aplicación: el **anfitrión**. Quien decide si una petición viene del anfitrión es el servidor,
mirando por dónde ha entrado; no es un rol ni una marca que mande el cliente.

Lo normal es que el anfitrión sea el propio servidor, con la aplicación de escritorio instalada
además del servicio. **Ese caso lo resuelve `preparar-servidor` solo** (paso 8): si encuentra la
aplicación instalada en este equipo, le escribe su `appsettings.Local.json`:

```json
{
    "ApiBaseUrl": "https://localhost:8443",
    "ConnectionString": "Host=localhost;Port=5432;Database=JudoAdministracion;Username=judo_api;Password=…",
    "RutaApi": "/opt/judoadministracion-api"
}
```

Tres cosas concretas:

- **`localhost`, no `judo-server`.** Entrando por *loopback*, el servidor reconoce la conexión como
  propia y habilita las operaciones reservadas. Por eso el certificado de §3.4 incluye `localhost` en
  su lista de nombres: sin él, esta URL daría error de certificado.
- **Aquí sí va la cadena de conexión**, y con el rol **`judo_api`**, el mismo con el que corre el
  servicio. Mientras quede alguna pantalla sin migrar a la API, esas áreas siguen yendo directas a
  PostgreSQL y solo funcionan en este equipo; en un puesto de la red dan el aviso «Esta pantalla
  todavía no funciona en red». Ninguna de ellas toca el esquema —solo consultan, insertan y
  actualizan—, así que no hay motivo para darle `judo_owner` a un programa de escritorio.
- **`RutaApi`** le dice a la aplicación dónde está el servicio, para poder arrancarlo y pararlo desde
  la propia pantalla de inicio de sesión sin abrir una terminal.

Si la aplicación se instala **después** del servicio, basta con volver a lanzar `preparar-servidor`:
recupera la contraseña de `judo_api` de la configuración que ya escribió y completa este paso.

**Si el anfitrión tuviera que ser otro equipo** distinto del servidor, hay dos cosas que hacer, y
ninguna es automática porque las dos son decisiones deliberadas:

1. En el servidor, declarar la dirección de ese equipo en `IpsAnfitrion` dentro del
   `appsettings.Local.json` del **servicio**.
2. En ese equipo, `preparar-puesto --anfitrion`. Escribirá `ApiBaseUrl` apuntando a `localhost`, pero
   **no** puede poner cadena de conexión: PostgreSQL no está ahí. Las pantallas sin migrar seguirán
   sin funcionar en ese equipo.

Por eso, mientras quede algo sin migrar, lo razonable es que el anfitrión sea el servidor.

---

## 6. Verificación de extremo a extremo

Con el servidor y al menos un puesto instalados, **el día antes del evento** (la lista completa de
comprobaciones de red está en la doc 02, §5).

Desde un puesto:

```bash
ping 192.168.2.3                                  # 1. llego al servidor
ping judo-server                                  # 2. resuelve el nombre  → si falla, §4.3
nc -vz judo-server 8443                           # 3. el puerto está abierto → si falla, §3.8
curl https://judo-server:8443/api/estado          # 4. HTTPS de confianza  → si falla, §4.2
```

```powershell
# Equivalentes en Windows
Test-NetConnection judo-server -Port 8443
Invoke-RestMethod https://judo-server:8443/api/estado
```

Los cuatro deben salir bien **antes** de abrir la aplicación; así, si algo falla, se sabe en qué capa
está el problema en lugar de mirar un mensaje de error genérico.

Después, con la aplicación:

1. **Inicio de sesión** con un usuario `operador` desde un puesto.
2. **Los datos maestros están ahí**: al crear un participante se ven países, comunidades, clubes y
   categorías. Si están vacíos, la siembra no llegó a completarse (§3.6).
3. **Un cambio se ve en el otro puesto.** Con dos puestos abiertos en el mismo evento, dar de alta un
   participante en uno debe aparecer en el otro **sin recargar**: es lo que confirma que el
   WebSocket y los disparadores de PostgreSQL funcionan, que es la parte que no se puede probar con
   un solo equipo.
4. **Generar un informe** (un listado de participantes) y verlo en pantalla. Ejercita la generación
   de PDF en el servidor y su rasterizado en el cliente, que es donde viven las bibliotecas nativas
   de la doc 00, §4.2.
5. **Reiniciar el servidor** y repetir el punto 1 sin tocar nada: es la prueba de que el servicio
   arranca solo (§3.7).

---

## 7. Actualizar a una versión nueva

Lo hace la propia aplicación. El procedimiento a mano de §7.2 sigue aquí porque hace falta cuando no
hay Internet o cuando la actualización falla, pero no es el camino normal.

### 7.1 Desde la aplicación

En la pantalla de inicio de sesión, **rueda dentada ▸ Actualización**. Está antes de la sesión a
propósito, igual que la configuración de red: es donde hay que poder entrar cuando la aplicación
*no* puede entrar.

```
1. Empezar por el SERVIDOR. Los puestos no podrán entrar hasta estar en su misma versión.
2. Rueda dentada ▸ Actualización ▸ Comprobar si hay una versión nueva.
3. Leer las novedades: lo que trae cada versión desde la instalada. La más reciente sale abierta y las anteriores, plegadas. Es donde se dice si algo cambia y hay que saberlo.
4. Si la licencia lo pide (servidor de antes de la 1.0.0.57), cargarla; se aplica sola. ─▶ 7.4
5. Actualizar ahora. Pedirá permisos de administrador UNA vez.
6. Apuntar lo que enseña al terminar: la ruta de la copia de seguridad cifrada.
7. Volver a abrir la aplicación (no se abre sola, a propósito).
8. Repetir en cada puesto — allí solo hay aplicación, así que no pide contraseña ninguna.
9. Verificación de §6.
```

Qué hace por dentro, en este orden, y todo con un único diálogo de permisos:

1. **Copia de seguridad** de la base de datos con `pg_dump -Fc`, antes de tocar nada. Se guarda en
   `/opt/judoadministracion-copias` (`C:\ProgramData\JudoAdministracion\Copias` en Windows) y se
   conservan las cinco últimas.
2. Descomprime la versión nueva **al lado**, sin tocar la que está funcionando.
3. Lleva a la carpeta nueva el certificado y la configuración de este equipo. La configuración **no
   se copia: se reescribe** con solo lo que es de este servidor, para que las claves nuevas de la
   versión salgan del paquete y no queden tapadas por el archivo viejo (doc 03, §2.2).
4. Para el servicio y cambia las dos carpetas de sitio. **Aquí empieza la parada.**
5. Aplica los cambios de esquema con el binario nuevo.
6. Arranca y comprueba que responde en su puerto. **Aquí termina la parada.**

Y si algo falla en cualquier punto, **devuelve la carpeta anterior a su sitio y vuelve a arrancar por
su cuenta**, sin depender de que la aplicación siga abierta. La base de datos NO se restaura sola: se
dice dónde está el volcado y se restaura a mano si de verdad hace falta (§8), porque restaurar por un
falso negativo haría más daño que el fallo que evita.

La versión anterior del servicio se conserva como `judoadministracion-api.anterior`, con su
`appsettings.Local.json` intacto dentro. Para volver atrás a mano: parar el servicio, cambiar las dos
carpetas de nombre y arrancar.

**Si el servidor se quedó a medias.** La aplicación y el servicio de un mismo equipo pueden acabar en
versiones distintas: si la actualización falla en el servicio, la aplicación se queda en la nueva y el
servicio revierte a la vieja. La pantalla mira **cada mitad por separado**, así que en ese caso vuelve
a ofrecer la actualización del servicio aunque la aplicación ya esté en la última: se actualiza solo
el servicio, la aplicación no se cierra, y al terminar los puestos ya pueden entrar. Lo mismo al
revés: si lo atrasado es solo la aplicación, el servicio no se toca ni se para.

### 7.2 A mano (sin Internet, o si la actualización falla)

```
1. Avisar y esperar a que nadie esté trabajando (una actualización corta las sesiones).
2. Copia de seguridad de la base de datos  ─────────▶ §8
3. Parar el servicio.
4. Reemplazar los archivos del servicio, CONSERVANDO appsettings.Local.json y judo-server.pfx.
5. Si la versión cambia el esquema: judo_owner + InicializarBaseDeDatos true, arrancar,
   comprobar, y volver a judo_api + false.                             ─────▶ §3.6
6. Actualizar la aplicación de los puestos (el instalador respeta la configuración local).
7. Verificación de §6.
```

Los paquetes se descargan de la
[última release](https://github.com/JuSaFe/JudoAdministracion-Releases/releases/latest), y conviene
comprobarlos con el `SHA256SUMS.txt` que va al lado: `sha256sum -c SHA256SUMS.txt`.

**En macOS, ojo con arrastrar el .app desde el Finder.** La configuración de ese equipo vive DENTRO
del paquete, en `Contents/MacOS/appsettings.Local.json`, y sustituirlo desde el Finder la borra: el
equipo pierde la dirección del servidor y, si es el anfitrión, la contraseña de `judo_api`. La forma
correcta es la misma que usa la aplicación al actualizarse sola, que excluye ese archivo:

```bash
DMG=~/Downloads/JudoAdministracion-<versión>-osx-arm64.dmg
MONTAJE="$(mktemp -d /tmp/judo-dmg-XXXXXX)"
hdiutil attach -nobrowse -readonly -mountpoint "$MONTAJE" "$DMG"
sudo rsync -a --delete --exclude appsettings.Local.json \
    "$MONTAJE/JudoAdministracion.app/" /Applications/JudoAdministracion.app/
hdiutil detach "$MONTAJE" && rmdir "$MONTAJE"
sudo codesign --force --deep --sign - /Applications/JudoAdministracion.app
sudo xattr -dr com.apple.quarantine /Applications/JudoAdministracion.app
```

Las dos últimas líneas no son opcionales en Apple Silicon: sin firma el sistema no ejecuta el
binario, y con la cuarentena puesta pide confirmación al abrirlo.

### 7.3 Cuando la aplicación se cierra y sigue en la misma versión

La sustitución de la aplicación no la hace la aplicación —no puede: se está ejecutando—, sino un
guion que se queda esperando a que se cierre. Ese guion corre sin ventana, así que deja lo que hace
por escrito:

| | Dónde |
|---|---|
| macOS | `~/Library/Logs/JudoAdministracion/actualizacion.log` (se abre con la Consola del sistema) |
| Linux | `~/.judoadministracion-actualizacion.log` |

Ahí están las tres versiones que importan: la que había instalada, la que trae el paquete descargado
y la que queda al terminar. Si el guion no llega al final, además sale un diálogo del sistema
diciéndolo; la aplicación se queda entera en la versión anterior y se puede seguir usando.

Si el archivo **ni siquiera existe** después de un intento, es que el guion no ha llegado a
ejecutarse, y entonces lo que toca es la sustitución a mano de §7.2.

### 7.4 La licencia del servidor

Los cambios de esquema los aplica `judo_owner`, y su contraseña **ya no se teclea**: sale de la
licencia de este equipo, que la trae cifrada (§3). El diálogo de actualización no pide ninguna
contraseña; si la licencia instalada sirve, actualiza sin más.

Un servidor montado **antes de la 1.0.0.57** tiene una licencia sin contraseñas (o ninguna), y su
PostgreSQL las contraseñas que se inventó entonces `preparar-servidor`. La primera vez que se
actualice:

1. El diálogo enseña el código del equipo y pide **cargar una licencia nueva**, la que emita el
   Titular con ese código.
2. Esa licencia trae contraseñas que el servidor todavía no tiene: queda **pendiente de aplicar**
   (aviso en ámbar, y también al arrancar la aplicación). No es una manipulación y no bloquea nada;
   el servidor sigue funcionando con las suyas.
3. Se aplica sola **al principio de la actualización del servicio**, en el mismo guion y con un solo
   permiso de administrador, o antes, con el botón **«Aplicar la licencia a este servidor»**. Entra
   como el superusuario local —el usuario de la sesión en Homebrew, el usuario `postgres` en Linux— y,
   en una sola transacción, cierra PostgreSQL con las contraseñas de la licencia y pone la nueva de
   `judo_api` en el `appsettings.Local.json` del servicio y en el de la aplicación. **En Windows**
   pide la contraseña del superusuario `postgres`, la que se puso al instalar PostgreSQL: es lo único
   con lo que se entra antes del cierre, y solo se usa esa vez.
4. Al terminar, si la aplicación no se ha cerrado sola, hay que **cerrarla y volver a abrirla**: tiene
   en memoria la contraseña vieja.

A partir de ahí no vuelve a pedir nada. Volver a pasar `preparar-servidor --licencia` sobre ese
servidor hace lo mismo.

Una **renovación** tiene que llevar las mismas contraseñas que la licencia anterior: la aplicación de
licencias las conserva sola si encuentra la anterior en la carpeta de salida o en `emitidas/`, y la
aplicación rechaza instalar una con otras si el servidor ya está cerrado con las de la instalada.

**Servidor bloqueado.** Si al arrancar se detecta que alguien ha cambiado `pg_hba.conf` o la contraseña
de un superusuario, la aplicación hace una copia cifrada, bloquea la API (los puestos ven el motivo) y
aparta la licencia. Para desbloquearlo hace falta una licencia **nueva** del Titular: se carga en la
pantalla de licencia y se aplica con el mismo botón de arriba, que vuelve a cerrar PostgreSQL y quita el
bloqueo. Volver a poner la licencia apartada no sirve: queda anotada como invalidada.

La copia de seguridad que hace el actualizador antes de tocar nada queda **cifrada** (`.judocopia`),
porque un volcado en claro lleva el esquema entero; solo la abre la aplicación de licencias del
Titular. Se conservan las cinco últimas.

### 7.5 Tres cosas que conviene tener claras

- **El servidor se actualiza primero.** Una aplicación nueva contra un servidor viejo puede pedir
  endpoints que no existen. Ya no depende de que alguien se acuerde: el servidor **rechaza el inicio
  de sesión** de cualquier puesto que no sea de su misma versión, y le dice cuál le falta. El
  engranaje sigue funcionando en ese puesto, que es por donde se arregla.
- **Los cambios de esquema no borran nada.** Los guiones de `Scripts/Tablas` son
  `CREATE TABLE IF NOT EXISTS` y los `Funciones/00_alter_*` son `ADD COLUMN IF NOT EXISTS`: añaden lo
  que falta y no tocan lo que hay. Antes de actualizar, leer las notas de la versión.
- **Nunca se actualiza el día de la competición.** Con una semana de margen y una prueba real entre
  medias. Si hay un evento activo o la API está dando servicio a la red, la aplicación avisa antes de
  empezar.

### 7.6 Las banderas se actualizan aparte

Una bandera nueva —un club que estrena escudo, un país que compite aquí por primera vez— **no es una
versión del programa**, y no espera a que salga una. Se publican como archivos sueltos en el
repositorio de descargas y la aplicación se las trae cuando se le pide:

```
Rueda dentada ▸ Actualización ▸ Banderas ▸ Comprobar banderas
```

Se hace **en el servidor**, y solo ahí sale la opción: es el equipo que monta los PDF y el que sirve
las banderas a los marcadores de tatami. Las de un puesto de la red no las mira nadie.

Al comprobar, cada bandera cae en uno de estos casos:

| | Qué pasa al actualizar |
|---|---|
| **Nuevas** | Se añaden |
| **Con una versión más reciente** | Se sustituyen. Son las que están tal cual las instaló la aplicación |
| **Personalizadas en este equipo** | **No se tocan**, salvo que se desmarque la casilla — ver abajo |
| **Sin cambios** | No se descargan siquiera |
| **Solo en este equipo** | No se tocan nunca: no hay nada publicado con lo que sustituirlas |

> ⚠ **Las banderas que hayas cambiado a mano.** La aplicación distingue las que has tocado de las
> que están como venían —compara con la copia que lleva dentro—, las enumera por su nombre y ofrece
> la casilla **«Conservar las que he cambiado a mano en este equipo»**, marcada de entrada. Con ella
> marcada se quedan como están y el resto se actualiza igual.
>
> Si la desmarcas, se sustituyen por las publicadas, y entonces **pide confirmación** enseñando cuáles
> son: guárdalas aparte antes de aceptar. Se hace además una copia automática de cada una en
> `Banderas-sustituidas/<fecha>`, junto a la carpeta de imágenes (§3.10), y al terminar se dice dónde
> ha quedado — pero eso es la red de seguridad: un escudo que ha dibujado alguien no se puede volver
> a bajar de ningún sitio.
>
> Una bandera **que solo está aquí** —un escudo de club con un nombre que no existe en el
> repositorio— no corre ningún riesgo en ningún caso: no se toca nunca.

No hay que reiniciar nada. Los informes leen las banderas del disco cada vez que se genera uno, así
que el cambio sale en el siguiente. Los marcadores de tatami se quedan con las suyas en memoria
mientras están abiertos: las cogen al volver a abrirlos.

Hace falta salida a Internet, como el resto de esta sección, así que también esto se hace con margen
y no en el pabellón.

---

## 8. Copias de seguridad

Durante el evento, cada 15 minutos y a un disco distinto del principal (doc 02, §7):

```bash
pg_dump -U judo_owner -F c -f "backup_$(date +%H%M).dump" JudoAdministracion
```

Restauración:

```bash
pg_restore -U judo_owner -d JudoAdministracion --clean --if-exists backup_1230.dump
```

Junto a los volcados hay que guardar también, porque sin ellos una restauración no deja el servidor
funcionando:

- `appsettings.Local.json` del servicio (cadena de conexión y clave de firma de tokens).
- `judo-server.pfx`, `judo-server.key` y `judo-server.crt`.
- Las contraseñas de `judo_owner` y `judo_api` no hay que guardarlas: viajan en la licencia del
  equipo, y el Titular las recupera de ella con la aplicación de licencias. Para restaurar a mano un
  volcado con `pg_restore`, pídeselas al Titular con el código del equipo.

Que no estén en el mismo disco que la base de datos, ni en el mismo equipo.

---

## 9. Desinstalar

La aplicación de escritorio se desinstala como cualquier otro programa. El **servicio** no: no es un
programa instalado, sino una carpeta más un servicio del sistema, un certificado en el almacén de
confianza, una línea en el `hosts`, unas reglas de cortafuegos y una base de datos. Todo eso lo pone
`preparar-servidor`, y lo quita el mismo guion con `--deshacer`.

### 9.1 El servidor

```bash
# Primero SIEMPRE en seco, para ver qué se va a llevar:
sudo ./preparar-servidor.sh --deshacer --simular

# Y cuando lo de arriba cuadre:
sudo ./preparar-servidor.sh --deshacer
```

En Windows, desde PowerShell **como administrador**:

```powershell
powershell -ExecutionPolicy Bypass -File .\preparar-servidor.ps1 -Deshacer -Simular
powershell -ExecutionPolicy Bypass -File .\preparar-servidor.ps1 -Deshacer
```

> **`--deshacer` BORRA LA BASE DE DATOS.** Sin preguntar otra vez y sin vuelta atrás. Antes de
> borrarla saca un volcado al home, y **ése es lo único que queda**: cópialo fuera del equipo antes de
> dar el equipo por limpio. Para conservar los datos, `--sin-base-datos`.
>
> El volcado sale **cifrado para este equipo** (`judo-volcado-antes-de-desinstalar-<fecha>.judocopia`,
> el mismo formato que las copias del actualizador, §7.4) si hay licencia: la de `--licencia` /
> `-Licencia` o, si no se pasa, la que tenga instalada la aplicación de escritorio de quien lanza el
> guion. Sin licencia, o si el cifrado falla, queda **en claro** (`.dump`) y el guion lo avisa: lleva
> el esquema y los datos de todos los deportistas.

En un servidor cerrado con la licencia, borrar la base de datos pide la contraseña del superusuario
(la de la licencia, que tiene el Titular): se pregunta si el guion va en un terminal, o se pasa en
`JUDO_CLAVE_SUPERUSUARIO` (ver §3). Lo último que hace con ella es devolver PostgreSQL a como estaba
antes del cierre: el `pg_hba.conf` original y las contraseñas que tenían los superusuarios, y sin el
rol `postgres` si lo creó el cierre. También borra el `judo-credenciales-servidor.txt` que dejaban
en el home las instalaciones anteriores a la 1.0.0.57.

Lo que quita, en este orden — el orden importa, porque el volcado tiene que salir antes de borrar la
base y la base antes de desinstalar PostgreSQL:

| # | Qué |
|---|---|
| 1 | El servicio del sistema (launchd, systemd o la tarea programada) y lo que quede escuchando en el puerto |
| 2 | Volcado y borrado de la base de datos y de los roles `judo_owner` y `judo_api` |
| 3 | PostgreSQL — **con una salvaguarda**, ver abajo |
| 4 | El certificado del almacén de confianza del equipo |
| 5 | La línea de `judo-server` del `hosts` |
| 6 | Las reglas de cortafuegos de la aplicación |
| 7 | El `appsettings.Local.json` de la aplicación de escritorio, si lo escribió la instalación |
| 8 | La carpeta del servicio, la de copias y la de la versión anterior |

**PostgreSQL solo se desinstala si en el clúster no queda ninguna otra base de datos** que no sea la
de esta aplicación. Un anfitrión puede ser un portátil que ya tenía PostgreSQL con otras cosas
dentro, y desinstalarlo ahí se llevaría datos que no son de aquí. Si las hay, el guion las lista, lo
dice y deja el gestor donde está.

Si alguna cosa no se puede quitar, el guion **sigue con el resto** y lo dice al final. Desinstalar a
medias y en silencio es lo único que no puede pasar: un servicio que sigue arrancando al encender el
equipo y buscando una carpeta que ya no existe es más difícil de diagnosticar que no haber empezado.

**En Windows, la carpeta del paso 8 se puede resistir.** Es el único paso que depende de que el
sistema haya soltado los archivos, y cuando llega acaba de lanzarse la desinstalación de PostgreSQL,
que sigue trabajando por su cuenta. El guion insiste unos segundos y, si aun así no puede, hace dos
cosas antes de rendirse: **aparta el ejecutable** del servicio renombrándolo —es lo único que mira la
aplicación para saber si este equipo es el servidor, así que sin él el equipo ya no lo es para nadie—
y dice que la carpeta se puede borrar a mano después de reiniciar. Nada depende de ella: si algún día
se vuelve a instalar el servidor aquí, la propia aplicación la quita antes de descomprimir la versión
nueva.

### 9.2 Un puesto

```bash
sudo ./preparar-puesto.sh --deshacer
sudo ./configurar-red.sh --deshacer      # y después la red, que es lo que nota quien use el equipo
```

Eso quita el certificado y la configuración; la aplicación se desinstala aparte. El orden importa:
`configurar-red --deshacer` es el que devuelve la IP y el DNS a como estaban, y es lo que hay que
hacer sí o sí si el equipo se va a seguir usando para otra cosa.

### 9.3 Lo que no se lleva ningún guion

- **La aplicación de escritorio.** En Windows, desde «Aplicaciones instaladas»; en macOS,
  arrastrando `JudoAdministracion.app` a la papelera; en Linux, borrando el AppImage.
- **El `appsettings.Local.json` de un puesto que se tocó a mano.** Si no lo escribió el guion, el
  guion no lo borra: puede llevar algo que alguien puso a propósito. Se dice y se deja.
- **La carpeta `judo-puestos/`** que la instalación dejó en el home (el certificado público y los
  guiones de preparación de puestos). No lleva contraseñas, pero ya no hace falta: bórrala cuando
  quieras.

---

## 10. Problemas frecuentes de la instalación

| Síntoma | Causa probable | Comprobación |
|---|---|---|
| El servicio no arranca: «Falta Servidor:ConnectionString» | `appsettings.Local.json` no se está leyendo — el servicio arrancó en otro directorio | El directorio de trabajo del servicio (§3.7) |
| El servicio no arranca: «ClaveFirmaTokens debe tener al menos 32 caracteres» | La clave es corta | §3.5 |
| El servicio no arranca: «Url es HTTPS pero falta CertificadoPfx» | Falta la ruta al `.pfx`, o el archivo no está junto al ejecutable | §3.4, §3.5 |
| El servicio no arranca y en el registro pone «address already in use» | Ya hay otra copia escuchando en el 8443 (el servicio del sistema, o uno lanzado a mano) | `sudo systemctl stop judo-api`, o `pkill -f JudoAdministracion.Api` |
| Al arrancar: `password authentication failed for user "judo_api"` | Contraseña distinta de la que se puso en `01_roles.sql` | §3.3 |
| Al arrancar: `permission denied for schema public` o al crear un disparador | `judo_api` con `InicializarBaseDeDatos: true` | §3.6 — los dos valores van juntos |
| Al arrancar: `permission denied to create extension "unaccent"` | Falta `postgresql-contrib`, o PostgreSQL anterior a la 13 | §3.1, §3.3 |
| `database "JudoAdministracion" does not exist` y en `psql -l` aparece en minúsculas | Se creó sin comillas dobles | §3.2 |
| La aplicación no conecta: error de certificado | El `.crt` no está instalado en ese puesto, o el certificado no incluye el nombre por el que se conecta | §4.2, §3.4 |
| La aplicación no conecta y no hay error de certificado | El nombre no resuelve o el 8443 está cerrado | §6, pasos 2 y 3 |
| «Esta pantalla todavía no funciona en red» | Área sin migrar, abierta desde un puesto en vez del anfitrión | §5 |
| La aplicación arranca pero se cierra al abrir un informe | Publicado sin `-r <RID>`: faltan las bibliotecas nativas | doc 00, §4.2 |
| Los listados salen ordenados de forma extraña, con los acentos al final | Ordenación `C` en la base de datos | §3.2 |
| Los cambios de un puesto no se ven en otro | Capa de aplicación, no instalación | [03-Arquitectura-Cliente-Servidor.md](03-Arquitectura-Cliente-Servidor.md) |
| Al arrancar: `must be owner of table paises` | La base de datos venía de otra cuenta | §10.1 |
| Windows: la actualización falla con «El instalador ha terminado con el código 5» | El antivirus (McAfee, visto el 18-10-2026) bloquea los archivos que se sustituyen en `Program Files`, y el instalador silencioso contesta «Anular» | §10.2 |

### 10.1 Si la base de datos ya existía: «must be owner of table»

Reutilizar una base de datos que ya se venía usando —la del equipo de desarrollo, típicamente— tiene
una trampa. El guion pone la **base** a nombre de `judo_owner`, pero las **tablas de dentro** siguen
siendo de la cuenta que las creó. El primer arranque intenta ajustar el esquema y se cae con un error
que no dice de dónde viene:

```
La API se ha cerrado nada más arrancar.

MessageText: must be owner of table paises
File: aclchk.c
```

Desde la versión actual **el guion lo detecta y lo arregla solo** en el paso 4, y avisa de ello:

```
✓ 47 objetos que eran de otra cuenta pasan a judo_owner (los datos no se tocan)
```

Sólo cambia quién consta como dueño; los datos se quedan donde estaban. Si hay que hacerlo a mano,
lo importante es **no usar `REASSIGN OWNED`**: además de la base actual arrastra los objetos
compartidos del clúster, así que con una cuenta personal que sea superusuario se llevaría por
delante la propiedad de `postgres`, `template0` y `template1`. Hay que ir objeto a objeto, tablas y
vistas primero —las secuencias de columnas `serial` cambian con su tabla y no se pueden cambiar
sueltas— y después las rutinas.

### 10.2 Windows: la actualización termina con el código 5

El código 5 de Inno Setup es «instalación anulada». La actualización lanza el instalador en
silencio, y si un archivo de `C:\Program Files\JudoAdministracion` no se puede sustituir, el
instalador contesta «Anular» él solo. La versión instalada se queda como estaba: no se rompe nada.

La causa vista hasta ahora es **el antivirus**: McAfee bloqueaba la sustitución de los archivos.
Instalando a mano, el aviso de McAfee aparece en pantalla y hubo que abrirlo como administrador
para dejar pasar la instalación.

1. Ejecuta el instalador de la versión nueva con doble clic, con la aplicación cerrada. Si el
   antivirus o un archivo bloqueado lo paran, se verá el aviso y se podrá reintentar.
2. Para que la próxima actualización no tropiece otra vez, añade en el antivirus una exclusión
   para `C:\Program Files\JudoAdministracion` y `C:\Program Files\JudoAdministracionServidor`.

Desde la 1.0.0.65, la actualización deja el registro del propio instalador en
`%LOCALAPPDATA%\JudoAdministracion\instalador.log` y copia sus últimas líneas a
`actualizacion.log`: ahí sale qué archivo no pudo sustituir.
