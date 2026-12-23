#!/usr/bin/env bash
#
# Deja el servidor de competición funcionando de una sola vez: PostgreSQL, base de datos, roles,
# extensiones, certificado HTTPS, la configuración del servicio, el esquema con sus datos básicos,
# la configuración de la aplicación de escritorio de este mismo equipo, el nombre en el archivo
# hosts, el cortafuegos y el arranque automático.
#
#     sudo ./preparar-servidor.sh
#
# Sin ningún parámetro. Ésa es la idea: en un servidor recién formateado, esta línea es toda la
# instalación. Todo lo que hace falta lo hace, y lo que no se puede decidir por nadie —la contraseña
# del administrador y el alta de los usuarios— queda listado al final.
#
# Es el equivalente ejecutable de la Documentación/01-Guía-de-Instalación.md, §3. Para macOS y
# Linux; el de Windows es preparar-servidor.ps1.
#
# Antes de ejecutarlo hay que haber descomprimido el paquete del servicio en /opt/judoadministracion-api
# (el api-<sistema> de la Documentación/00). El guion, el SQL de roles y el ejecutable vienen todos
# dentro de ese paquete, así que lo normal es lanzarlo desde ahí.
#
# Es idempotente: se puede volver a ejecutar sobre un servidor ya preparado. Lo que ya existe se
# respeta —en particular la configuración y el certificado, que no se regeneran salvo que se pida
# expresamente— y lo que falta se crea.
#
set -euo pipefail

# ── Parámetros ────────────────────────────────────────────────────────────────────────────────────
#
# Todas las opciones son para NO hacer algo. Por defecto se hace todo: un servidor de competición
# necesita las diez cosas, y tener que acordarse de pedirlas una a una era la principal fuente de
# instalaciones a medias.

BD="JudoAdministracion"
NOMBRE_SERVIDOR="judo-server"
IP_SERVIDOR="192.168.2.3"
DIR_SERVICIO="/opt/judoadministracion-api"
# Imágenes que se pueden sustituir sin recompilar (logo, pie de patrocinadores, banderas).
# La misma ruta que resuelve CarpetaAssets en el código.
CARPETA_ASSETS="/opt/judoadministracion-assets"
DIR_APP=""
SUPERUSUARIO="postgres"
PUERTO=8443
# La red de los entrenadores: la segunda tarjeta del servidor, la que va a su router. El servicio de
# entrenadores escucha ahí, en el 80 (ver Servidor:UrlEntrenadores y la documentación 04).
SUBRED_ENTRENADORES="192.168.0.0/24"
PUERTO_ENTRENADORES=80
# La web de pesaje: otro hijo de la API, en la red de la competición y en su propio puerto (ver
# Servidor:UrlPesaje y la documentación 13). Desde qué direcciones se abre lo limita el propio
# servicio (Servidor:RangoPesaje); aquí solo se le abre el puerto a la subred.
PUERTO_PESAJE=8444

CLAVE_OWNER=""
CLAVE_API=""
# La licencia de este equipo: trae las contraseñas de PostgreSQL del servidor, cifradas. El guion no
# llega a verlas; se las pide ya preparadas al binario del servicio (--sql-cierre, --clave-cifrada).
LICENCIA=""
# La contraseña del superusuario, cuando hace falta: la de un servidor ya cerrado (la que viaja en la
# licencia, que solo tiene quien la emite) para --deshacer, o la de un PostgreSQL que ya pedía
# contraseña antes de esta instalación.
#
# Se toma de la variable de entorno JUDO_CLAVE_SUPERUSUARIO, y es la forma buena de pasarla. La opción
# --clave-superusuario sigue valiendo para no romper notas ni guiones de nadie, pero una contraseña en
# la línea de órdenes se ve en la lista de procesos («ps» la enseña a cualquier usuario del equipo),
# se queda en el historial del terminal y, con sudo, en su registro. Si no viene por ninguna de las
# dos vías y hace falta, se pregunta sin eco (ver pedir_clave_superusuario). Nunca se escribe.
CLAVE_SUPER="${JUDO_CLAVE_SUPERUSUARIO:-}"
# Y se quita del entorno en cuanto se ha leído: lo heredaría todo lo que arranca este guion, incluido
# el servicio que el paso 7 lanza para inicializar el esquema. CLAVE_SUPER no se exporta; a psql le
# llega solo en el PGPASSWORD de cada llamada que la necesita.
unset JUDO_CLAVE_SUPERUSUARIO
# Lo que dice --probar-cierre del PostgreSQL de este equipo: 0 cerrado con ESTA licencia, 10 la
# licencia todavía no está aplicada, 11 cerrado pero manipulado, 12 no responde. Ver probar_cierre.
ESTADO_CIERRE=12
CERRADO=0
CLAVE_PFX=""
CLAVE_TOKENS=""

SIN_POSTGRESQL=0
SIN_SERVICIO=0
SIN_APLICACION=0
SIN_CONFIANZA=0
SIN_HOSTS=0
SIN_CORTAFUEGOS=0
SIN_ESQUEMA=0

REGENERAR_CERTIFICADO=0
FORZAR_CONFIGURACION=0
SIN_PREGUNTAS=0

DESHACER=0
SIMULAR=0
SIN_BASE_DATOS=0

ayuda() {
    cat <<'AYUDA'
Prepara el servidor de competición de JudoAdministración. Sin parámetros hace TODO lo que hace
falta; las opciones sirven para quitar partes.

  sudo ./preparar-servidor.sh

Qué se puede NO hacer:

  --sin-postgresql         No instalar PostgreSQL aunque falte (falla si no está)
  --sin-servicio           No dejar la API arrancando sola al encender el equipo
  --sin-aplicacion         No configurar la aplicación de escritorio de este equipo
  --sin-confianza          No instalar el certificado como raíz de confianza de este equipo
  --sin-hosts              No tocar el archivo hosts
  --sin-cortafuegos        No tocar el cortafuegos
  --sin-esquema            No inicializar el esquema (solo prepara la base de datos)

Qué se puede cambiar:

  --dir RUTA               Carpeta del servicio (por defecto /opt/judoadministracion-api)
  --dir-aplicacion RUTA    Carpeta de la aplicación de escritorio (si no, se busca)
  --bd NOMBRE              Base de datos (por defecto JudoAdministracion)
  --nombre NOMBRE          Nombre de red del servidor (por defecto judo-server)
  --ip DIRECCIÓN           IP del servidor (por defecto 192.168.2.3)
  --puerto N               Puerto de la API (por defecto 8443)
  --superusuario USUARIO   Superusuario de PostgreSQL (por defecto postgres)

  --licencia ARCHIVO       La licencia de este equipo (OBLIGATORIA). Trae las contraseñas de
                           PostgreSQL del servidor; nadie las ve, solo el programa. Con
                           --deshacer es opcional y sirve para cifrar el volcado (si no se da,
                           se usa la que tenga instalada la aplicación de este equipo).
  --clave-superusuario C   Contraseña del superusuario de PostgreSQL. MEJOR por la variable de
                           entorno JUDO_CLAVE_SUPERUSUARIO: en la línea de órdenes se ve en la
                           lista de procesos y queda en el historial. Si hace falta y no se da,
                           se pregunta. En un servidor ya cerrado es la de la licencia, que solo
                           tiene quien la emite, y solo hace falta para --deshacer.
  --clave-pfx CLAVE        Contraseña del certificado (por defecto, se genera)

  --regenerar-certificado  Rehacer el certificado aunque ya exista
  --forzar-configuracion   Reescribir appsettings.Local.json aunque ya exista
  --si                     No preguntar nada
  --ayuda                  Esto

Desinstalar:

  --deshacer               Quitar de este equipo TODO lo que puso este guion, incluidas la
                           base de datos, los roles y PostgreSQL. Ver abajo.
  --simular                Con --deshacer: enseñar lo que haría, sin tocar nada
  --sin-base-datos         Con --deshacer: conservar la base de datos, los roles y PostgreSQL

--deshacer BORRA LA BASE DE DATOS. Se lleva, por este orden: el servicio del sistema, la base de
datos y sus roles, PostgreSQL, el certificado del almacén de confianza, la línea del hosts, las
reglas del cortafuegos y la carpeta del servicio con sus copias. Antes de borrar la base de datos
saca un volcado al home, que es lo único que queda al terminar: cifrado para este equipo si hay
licencia (--licencia, o la de la aplicación), y en claro si no. Pruébalo con --simular primero.

En un servidor ya cerrado con la licencia, borrar la base de datos pide la contraseña del
superusuario (la de la licencia). Pásala así, para que no se vea en la lista de procesos:

  read -rs JUDO_CLAVE_SUPERUSUARIO; export JUDO_CLAVE_SUPERUSUARIO
  sudo --preserve-env=JUDO_CLAVE_SUPERUSUARIO ./preparar-servidor.sh --deshacer

o lanza el guion desde un terminal y la preguntará.

PostgreSQL solo se desinstala si en el clúster NO hay más bases de datos que las de esta
aplicación: en un equipo que ya lo tenía puesto de antes, desinstalarlo se llevaría datos que no
son de aquí. Si las hay, se dice y se deja el gestor donde está.

Las contraseñas de PostgreSQL vienen en la licencia y no se escriben en ningún archivo legible: al
terminar, PostgreSQL solo admite conexiones con contraseña y desde este mismo equipo. En
~/judo-puestos/ queda todo lo que hay que llevarse a los puestos: el certificado público y los
guiones de preparación.
AYUDA
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dir)                    DIR_SERVICIO="$2"; shift 2 ;;
        --dir-aplicacion)         DIR_APP="$2"; shift 2 ;;
        --bd)                     BD="$2"; shift 2 ;;
        --nombre)                 NOMBRE_SERVIDOR="$2"; shift 2 ;;
        --ip)                     IP_SERVIDOR="$2"; shift 2 ;;
        --puerto)                 PUERTO="$2"; shift 2 ;;
        --superusuario)           SUPERUSUARIO="$2"; shift 2 ;;
        --licencia)               LICENCIA="$2"; shift 2 ;;
        --clave-superusuario)     CLAVE_SUPER="$2"; shift 2 ;;
        --clave-pfx)              CLAVE_PFX="$2"; shift 2 ;;
        --sin-postgresql)         SIN_POSTGRESQL=1; shift ;;
        --sin-servicio)           SIN_SERVICIO=1; shift ;;
        --sin-aplicacion)         SIN_APLICACION=1; shift ;;
        --sin-confianza)          SIN_CONFIANZA=1; shift ;;
        --sin-hosts)              SIN_HOSTS=1; shift ;;
        --sin-cortafuegos)        SIN_CORTAFUEGOS=1; shift ;;
        --sin-esquema)            SIN_ESQUEMA=1; shift ;;
        --regenerar-certificado)  REGENERAR_CERTIFICADO=1; shift ;;
        --forzar-configuracion)   FORZAR_CONFIGURACION=1; shift ;;
        --si)                     SIN_PREGUNTAS=1; shift ;;
        --deshacer)               DESHACER=1; shift ;;
        --simular)                SIMULAR=1; shift ;;
        --sin-base-datos)         SIN_BASE_DATOS=1; shift ;;
        --ayuda|-h)               ayuda; exit 0 ;;

        # Nombres de la versión anterior, cuando había que pedir cada cosa. Ahora son el
        # comportamiento por defecto; se aceptan para no romper notas ni guiones de nadie.
        --instalar-postgresql|--instalar-servicio|--confiar-certificado) shift ;;

        *) echo "Parámetro desconocido: $1"; echo; ayuda; exit 1 ;;
    esac
done

AQUI="$(cd "$(dirname "$0")" && pwd)"
RAIZ="$(cd "$AQUI/../.." && pwd)"

# Este guion se ejecuta en dos sitios distintos y las rutas no son las mismas en uno y en otro:
# desde el paquete descomprimido en el servidor —donde el guion, el binario y Despliegue/ están en
# la misma carpeta— y desde el repositorio, donde el SQL vive en JudoAdministracion.Api/Despliegue/.
# Si no se ha indicado --dir y al lado del guion está el binario, la carpeta del servicio es ésa.
if [[ "$DIR_SERVICIO" == "/opt/judoadministracion-api" && -x "$AQUI/JudoAdministracion.Api" ]]; then
    DIR_SERVICIO="$AQUI"
fi

SQL_ROLES=""
for candidato in \
    "$AQUI/Despliegue/01_roles.sql" \
    "$DIR_SERVICIO/Despliegue/01_roles.sql" \
    "$RAIZ/JudoAdministracion.Api/Despliegue/01_roles.sql"
do
    [[ -f "$candidato" ]] && { SQL_ROLES="$candidato"; break; }
done

BINARIO="$DIR_SERVICIO/JudoAdministracion.Api"
CONFIG="$DIR_SERVICIO/appsettings.Local.json"
PFX="$DIR_SERVICIO/$NOMBRE_SERVIDOR.pfx"
CRT="$DIR_SERVICIO/$NOMBRE_SERVIDOR.crt"
KEY="$DIR_SERVICIO/$NOMBRE_SERVIDOR.key"
SISTEMA="$(uname)"
HOSTS="/etc/hosts"
MARCA_HOSTS="# JudoAdministracion"
SUBRED="${IP_SERVIDOR%.*}.0/24"

# Los archivos que el técnico se lleva del servidor van al home de quien ejecuta el guion, no al de
# root: con sudo, HOME sigue siendo el suyo en Linux pero no siempre en macOS, así que se resuelve
# desde SUDO_USER cuando lo hay.
if [[ -n "${SUDO_USER:-}" ]]; then
    HOGAR="$(eval echo "~$SUDO_USER")"
else
    HOGAR="$HOME"
fi
PARA_PUESTOS="$HOGAR/judo-puestos"

# ── Utilidades ────────────────────────────────────────────────────────────────────────────────────

AZUL=$'\033[1;34m'; VERDE=$'\033[0;32m'; AMARILLO=$'\033[0;33m'; ROJO=$'\033[0;31m'; FIN=$'\033[0m'

# El paso por el que va el guion. Lo guarda paso() para que la trampa de error de abajo pueda
# decir DÓNDE se ha parado: un "línea 1174" no le sirve de nada a quien está instalando un servidor.
PASO_ACTUAL="arranque"

paso()    { PASO_ACTUAL="$*"; echo; echo "${AZUL}── $*${FIN}"; }
bien()    { echo "   ${VERDE}✓${FIN} $*"; }
aviso()   { echo "   ${AMARILLO}!${FIN} $*"; }
fallo()   { echo "   ${ROJO}✗${FIN} $*" >&2; exit 1; }
igual()   { echo "   ${VERDE}=${FIN} $*"; }          # ya estaba hecho, no se toca

confirmar() {
    [[ $SIN_PREGUNTAS -eq 1 ]] && return 0
    read -r -p "   $1 [s/N] " respuesta
    [[ "$respuesta" =~ ^[sSyY]$ ]]
}

# Qué se dice cuando el guion se para por algo que no estaba previsto.
#
# Con set -e cualquier orden que devuelva error corta la ejecución ahí mismo, y hasta ahora eso
# dejaba la pantalla en silencio: el usuario veía los pasos hasta el 5 y nada más, sin saber si el
# servidor había quedado a medias o si podía volver a intentarlo. Puede: el guion es idempotente y
# lo que ya está hecho se respeta, así que la respuesta correcta casi siempre es relanzarlo.
#
# En macOS se añade la causa más habitual, que es una autorización denegada: los pasos que tocan el
# llavero del sistema o los demonios de arranque abren un diálogo del sistema pidiendo la contraseña
# de administrador, y cancelarlo devuelve error.
al_fallar() {
    # Desde dentro de una subshell, callada.
    #
    # Un $(orden) o un <(orden) abren una subshell que HEREDA esta trampa, y ahí un fallo previsto
    # —un curl que no conecta porque el certificado aún no es de confianza, un ls que no encuentra
    # nada porque todavía no está instalado— acababa imprimiendo "el guion se ha parado en…" sin
    # que el guion se hubiera parado en nada: seguía hasta el final, pero quien lo leía ya había
    # dado la instalación por rota.
    #
    # BASH_SUBSHELL y no BASHPID: el bash que trae macOS es el 3.2, y ahí BASHPID no existe —con
    # set -u, la propia trampa reventaría justo cuando hace falta—. BASH_SUBSHELL está desde el 3.0
    # y vale para los $(...) y los (...), que es donde pasa. Las sustituciones de procesos <(...)
    # no lo incrementan, así que ésas llevan su propio "|| true" allí donde están.
    [[ "${BASH_SUBSHELL:-0}" -gt 0 ]] && return 0

    echo >&2
    echo "${ROJO}El guion se ha parado en: $PASO_ACTUAL${FIN}" >&2
    if [[ "$SISTEMA" == "Darwin" ]]; then
        echo "   Si ha salido un diálogo del sistema pidiendo autorización y se ha cancelado," >&2
        echo "   eso es lo que ha pasado. Vuelve a lanzarlo y acéptalo:" >&2
    else
        echo "   Vuelve a lanzarlo cuando esté resuelto:" >&2
    fi
    echo "     sudo ./preparar-servidor.sh" >&2
    echo >&2
    echo "   Es idempotente: lo que ya esté hecho se respeta y solo se completa lo que falte." >&2
    echo >&2
}
# ERR y no EXIT: fallo() ya explica por su cuenta lo que no cuadra y termina con exit 1, y un exit
# explícito NO dispara ERR, así que los errores previstos siguen contándose una sola vez. errtrace
# para que también salte cuando lo que falla está dentro de una función.
set -o errtrace
trap al_fallar ERR

# Un bloque al que se le PERMITE fallar. Con "set +e" no basta: la trampa de ERR no depende de
# errexit y salta igual, así que un fallo previsto y tratado —el llavero que dice que no, una regla
# del cortafuegos que no estaba— acababa escribiendo el mensajón de "el guion se ha parado en…" y
# mandando a quien instala a repetirlo todo, cuando el guion no se había parado en nada y seguía
# hasta el final. Estas dos apagan y vuelven a encender las dos cosas a la vez.
permitir_fallo()   { set +e; trap - ERR; }
volver_a_vigilar() { set -e; trap al_fallar ERR; }

# Contraseñas solo con letras y números: van dentro de una cadena de conexión y de un JSON, y así no
# hay que preocuparse por comillas, punto y coma o barras.
#
# Con openssl y no con "tr -dc … < /dev/urandom | head -c": ahí head cierra la tubería en cuanto tiene
# lo que quería, tr muere con SIGPIPE y, con pipefail activado, el guion entero se va al suelo.
generar_clave() { openssl rand -hex 16; }           # 32 caracteres, 128 bits

# Escribe donde haga falta, con sudo solo si el destino no es escribible. Así el guion sirve tanto
# lanzado con sudo (lo normal, porque /opt y /etc/hosts lo piden) como sin él en un equipo donde la
# carpeta del servicio ya sea del usuario. Lo que en macOS NO puede ir como root —Homebrew y el psql
# que instala— baja de identidad por su cuenta; ver "Homebrew y el usuario que ha iniciado sesión".
escribir() {                                        # escribir <ruta> < contenido por la entrada
    local destino="$1" carpeta
    carpeta="$(dirname "$destino")"

    if [[ -w "$carpeta" ]] && { [[ ! -e "$destino" ]] || [[ -w "$destino" ]]; }; then
        cat > "$destino"
    else
        sudo tee "$destino" >/dev/null
    fi
}

permisos() { chmod "$@" 2>/dev/null || sudo chmod "$@"; }

NECESITA_ROOT=0
como_root() { if [[ $NECESITA_ROOT -eq 1 ]]; then sudo "$@"; else "$@"; fi; }

# Con permisos de administrador siempre, sea cual sea la forma en que se haya lanzado el guion.
#
# como_root de aquí arriba mira NECESITA_ROOT, que solo se pone en la instalación; --deshacer se
# lanza muchas veces sin sudo y ahí valía cualquier cosa. Y hay dos operaciones que SIN root no dan
# error sino algo peor: mienten. lsof, sin root, no ve los sockets de procesos de otros usuarios —o
# sea que un "no hay nada escuchando en el 8443" puede querer decir "lo hay, pero es de root y no
# te lo enseño"—, y kill contra un proceso ajeno devuelve "Operation not permitted".
como_admin() { if [[ $SOY_ROOT -eq 1 ]]; then "$@"; else sudo "$@"; fi; }

# Quién escucha en el puerto. Con permisos, por lo dicho arriba.
quien_escucha() {                                   # quien_escucha [puerto]
    como_admin lsof -ti "tcp:${1:-$PUERTO}" -sTCP:LISTEN 2>/dev/null || true
}

sigue_vivo() {                                      # sigue_vivo <pid>...
    local pid
    for pid in "$@"; do
        # ps y no "kill -0": kill -0 contra un proceso de otro usuario falla por permisos, y eso se
        # lee igual que "ya no está". Justo al revés de lo que hace falta saber.
        ps -p "$pid" -o pid= >/dev/null 2>&1 && return 0
    done
    return 1
}

# Un TERM, y si no se muere, un KILL.
#
# No es paranoia. La API es un servicio .NET y su cierre ordenado espera a soltar lo que tenga
# abierto; cuando lo que había al otro lado ya no está —porque este mismo guion acaba de desinstalar
# PostgreSQL, por ejemplo—, ese cierre no termina NUNCA. El proceso se queda vivo ignorando el TERM,
# agarrado al puerto 8443, sin ningún launchd detrás al que pedirle cuentas, y aguantando tanto un
# "pkill -f" como un "launchctl bootout" que responde "No such process". Un proceso del que no hay
# manera de deshacerse si no es con un -9.
matar_de_verdad() {                                 # matar_de_verdad <pid>...
    local pid intento

    [[ $# -eq 0 ]] && return 0

    for pid in "$@"; do
        como_admin kill -TERM "$pid" 2>/dev/null || true
    done

    for intento in $(seq 1 8); do
        sigue_vivo "$@" || return 0
        sleep 1
    done

    for pid in "$@"; do
        como_admin kill -KILL "$pid" 2>/dev/null || true
    done

    sleep 1
    sigue_vivo "$@" && return 1
    return 0
}

# Ejecuta una orden con un plazo, y si se pasa la mata. Devuelve 124 en ese caso, como hace timeout
# de coreutils, que en macOS no viene.
#
# Hace falta porque este guion no siempre se lanza desde una terminal: la pantalla de instalación de
# la aplicación lo arranca como root con «do shell script … with administrator privileges», sin
# entrada, sin salida a la vista y sin nadie delante. Una orden que en ese contexto se quede
# esperando una respuesta que nadie va a dar no falla: se queda ahí, y con ella la pantalla de la
# aplicación, para siempre y sin decir en qué paso. Un plazo convierte eso en un aviso.
con_limite() {                                      # con_limite <segundos> <orden> [argumentos...]
    local limite="$1"; shift
    local pid pasados=0

    "$@" &
    pid=$!

    while kill -0 "$pid" 2>/dev/null; do
        if (( pasados >= limite )); then
            # El "Terminated: 15" lo escribe el propio shell al recoger el proceso, no la orden.
            # Dentro de este bloque su stderr va a /dev/null y no ensucia el registro.
            { kill -TERM "$pid" 2>/dev/null || true
              sleep 1
              kill -KILL "$pid" 2>/dev/null || true
              wait "$pid" 2>/dev/null || true
            } 2>/dev/null
            return 124
        fi
        sleep 1
        pasados=$(( pasados + 1 ))
    done

    wait "$pid"
}

# ── Homebrew y el usuario que ha iniciado sesión ──────────────────────────────────────────────────
#
# El guion se lanza con sudo porque hace falta para /opt, /etc/hosts y el LaunchDaemon. Pero hay dos
# cosas que NO se pueden hacer como root en macOS:
#
#   · Homebrew se niega en seco ("Running Homebrew as root is extremely dangerous"): no baja
#     privilegios, así que los guiones de compilación de las fórmulas acabarían con acceso total al
#     equipo. No es un aviso que se pueda saltar.
#   · El PostgreSQL de Homebrew responde al usuario que ha iniciado sesión —el superusuario del
#     clúster es él, no "postgres" ni "root"—, y sus servicios viven en el launchd de ese usuario.
#
# Así que todo lo que sea brew, y el psql que instala, va con la identidad de ese usuario.
USUARIO_SESION="${SUDO_USER:-$(id -un)}"
SOY_ROOT=0; [[ "$(id -u)" -eq 0 ]] && SOY_ROOT=1

como_usuario() {                                    # como_usuario <orden> [argumentos...]
    if [[ $SOY_ROOT -eq 1 && "$USUARIO_SESION" != "root" ]]; then
        sudo -u "$USUARIO_SESION" -H "$@"
    else
        "$@"
    fi
}

# "brew services" tiene que hablar con el launchd del usuario, y a ése no se llega con un simple
# "sudo -u" desde una sesión de root: hay que entrar en su contexto con "launchctl asuser".
en_sesion() {                                       # en_sesion <orden> [argumentos...]
    if [[ $SOY_ROOT -eq 1 && "$USUARIO_SESION" != "root" && "$SISTEMA" == "Darwin" ]]; then
        launchctl asuser "$(id -u "$USUARIO_SESION")" sudo -u "$USUARIO_SESION" -H "$@"
    else
        como_usuario "$@"
    fi
}

# brew no está en el PATH de root, así que se busca donde lo deja el instalador oficial: Apple
# Silicon primero, Intel después.
BREW=""
localizar_brew() {
    [[ -n "$BREW" ]] && return 0
    local candidato
    for candidato in "$(command -v brew 2>/dev/null || true)" \
                     "/opt/homebrew/bin/brew" \
                     "/usr/local/bin/brew" \
                     "$(eval echo "~$USUARIO_SESION")/homebrew/bin/brew"; do
        [[ -n "$candidato" && -x "$candidato" ]] || continue
        BREW="$candidato"
        return 0
    done
    return 1
}

# "brew services" es el único que necesita el launchd del usuario; el resto de órdenes de brew van
# con un sudo -u normal, que tiene menos cosas que puedan salir mal.
# Las dos variables son solo para que el registro de la instalación se lea: sin ellas, brew suelta
# en cada orden el aviso de "running through sudo, using user/* instead of gui/* domain" y la
# cantinela de las pistas de entorno, y quien está instalando el servidor lo lee como si algo
# hubiera ido mal. No va mal: el servicio queda igual en el launchd del usuario.
brew_usuario() {
    localizar_brew || return 1
    # NONINTERACTIVE porque brew pregunta "¿quieres continuar? [y/n]" y aquí no siempre hay quien
    # conteste: lanzado desde la aplicación no hay terminal, y una pregunta sin respuesta es un
    # cuelgue con toda la instalación detrás.
    local entorno=(/usr/bin/env HOMEBREW_NO_ENV_HINTS=1 HOMEBREW_SERVICES_NO_DOMAIN_WARNING=1
                   NONINTERACTIVE=1)
    if [[ "${1:-}" == "services" ]]; then
        en_sesion "${entorno[@]}" "$BREW" "$@"
    else
        como_usuario "${entorno[@]}" "$BREW" "$@"
    fi
}

# La fórmula postgresql@N de Homebrew es "keg-only": psql no queda enlazado ni en el PATH del
# usuario, y menos en el de root. Se busca en las carpetas donde lo deja Homebrew, de la versión más
# alta a la más baja, y se añade al PATH del guion.
BIN_PG=""
localizar_pg() {
    [[ -n "$BIN_PG" ]] && return 0
    command -v psql >/dev/null && return 0
    [[ "$SISTEMA" == "Darwin" ]] || return 1

    local prefijo carpeta
    prefijo="$(brew_usuario --prefix 2>/dev/null || true)"
    [[ -n "$prefijo" ]] || return 1

    while read -r carpeta; do
        [[ -x "$carpeta/psql" ]] || continue
        BIN_PG="$carpeta"
        export PATH="$BIN_PG:$PATH"
        return 0
    # El "|| true" no sobra: cuando todavía no hay ninguna carpeta postgresql@N, ls falla, y la
    # sustitución de procesos es una subshell que hereda errtrace y la trampa de ERR. Sin él, un
    # "aún no está instalado" —que aquí es lo normal— imprimía el mensajón de "el guion se ha
    # parado en…" sin que el guion se hubiera parado en nada.
    done < <(ls -d "$prefijo"/opt/postgresql@*/bin 2>/dev/null | sort -t@ -k2 -rn || true)
    return 1
}

# Leer un valor de un appsettings.Local.json ya escrito. No hace falta un analizador de JSON: los
# archivos que lee esto son los que escribe este mismo guion, con una propiedad por línea.
#
# Con sudo cuando no se puede leer directamente: la configuración del servicio es de root y con
# permisos 600, así que lanzado sin sudo —en un equipo donde la carpeta del servicio es del usuario,
# por ejemplo— un grep sobre ella no ve nada. Y no ver nada no daba error, que es lo peor: se tomaba
# por «la configuración no usa judo_api», solo se avisaba y la contraseña vieja se quedaba puesta,
# con lo que el servicio ya no podía entrar en cuanto el cierre del final cambiaba la de judo_api.
leer_archivo() {                                    # leer_archivo <archivo>
    [[ -f "$1" ]] || return 1
    if [[ -r "$1" ]]; then cat "$1"; else sudo cat "$1"; fi
}

leer_json() {                                       # leer_json <archivo> <propiedad>
    [[ -f "$1" ]] || return 1
    leer_archivo "$1" | sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -1
}

# Cifrar la contraseña de la base de datos para ESTE equipo antes de escribirla en un
# appsettings.Local.json. Lo hace el propio servicio (JudoAdministracion.Api --proteger), que es
# quien la va a descifrar, para que el formato lo decida un solo sitio (Seguridad/SecretoLocal). La
# contraseña va por la entrada estándar y no como argumento, para que no se vea en la lista de
# procesos.
#
# Lo que ya viene cifrado pasa sin tocar: una segunda ejecución recupera la contraseña de la
# configuración anterior, y cifrarla otra vez la dejaría ilegible. Y si no se puede cifrar, se
# devuelve tal cual: el servicio cifra su propia configuración al arrancar, así que eso solo retrasa
# el cifrado un arranque. Quien llama decide si merece un aviso.
proteger() {                                        # proteger <texto>
    local cifrado
    if [[ "$1" == cifrado:* ]]; then printf '%s' "$1"; return 0; fi
    if [[ -x "$BINARIO" ]] \
       && cifrado="$(printf '%s' "$1" | "$BINARIO" --proteger 2>/dev/null)" \
       && [[ "$cifrado" == cifrado:* ]]; then
        printf '%s' "$cifrado"
    else
        printf '%s' "$1"
    fi
}

# ── psql con superusuario ─────────────────────────────────────────────────────────────────────────
# Tres formas según el sistema, resueltas una vez:
#   · psql -U postgres          instalador de EDB, Postgres.app, o un clúster con ese rol
#   · sudo -u postgres psql     Linux con autenticación "peer", que es lo habitual en apt
#   · psql                      Homebrew en macOS cuando el guion NO va con sudo: el superusuario
#                               es el propio usuario
#   · como el usuario de la sesión   Homebrew en macOS con el guion lanzado con sudo: root no es
#                               ningún rol del clúster, así que se pregunta con la identidad de quien
#                               instaló PostgreSQL
MODO_PSQL=""
resolver_psql() {
    localizar_pg || true
    # Con la contraseña de la licencia (--clave-superusuario), en un servidor ya cerrado: el único
    # modo que queda, porque el cierre quita la entrada sin contraseña.
    #
    # Todas las pruebas llevan -w («no preguntes nunca la contraseña»). Sin él, contra un PostgreSQL
    # que la pide —uno ya cerrado, o uno que ya la pedía— psql la pregunta por /dev/tty y no por la
    # entrada estándar, así que el >/dev/null de aquí no la calla: la pregunta aparecía en medio de la
    # instalación, y lanzado desde la aplicación, sin terminal delante, se quedaba esperando para
    # siempre. Una prueba solo tiene que saber si se entra; si hace falta contraseña, la respuesta es
    # «no», y quien llama decide si la pide (pedir_clave_superusuario).
    if [[ -n "$CLAVE_SUPER" ]] \
       && PGPASSWORD="$CLAVE_SUPER" psql -h 127.0.0.1 -U "$SUPERUSUARIO" -w -d postgres -tAc 'SELECT 1' >/dev/null 2>&1; then
        MODO_PSQL="clave"
    elif psql -U "$SUPERUSUARIO" -w -d postgres -tAc 'SELECT 1' >/dev/null 2>&1; then
        MODO_PSQL="usuario"
    elif sudo -n -u "$SUPERUSUARIO" psql -w -d postgres -tAc 'SELECT 1' >/dev/null 2>&1 \
      || sudo    -u "$SUPERUSUARIO" psql -w -d postgres -tAc 'SELECT 1' >/dev/null 2>&1; then
        MODO_PSQL="sudo"
    elif psql -w -d postgres -tAc 'SELECT 1' >/dev/null 2>&1; then
        MODO_PSQL="local"
    elif [[ $SOY_ROOT -eq 1 ]] \
      && como_usuario "${BIN_PG:+$BIN_PG/}psql" -w -d postgres -tAc 'SELECT 1' >/dev/null 2>&1; then
        MODO_PSQL="sesion"
    else
        return 1
    fi
}

psql_super() {
    case "$MODO_PSQL" in
        usuario) psql -U "$SUPERUSUARIO" "$@" ;;
        sudo)    sudo -u "$SUPERUSUARIO" psql "$@" ;;
        local)   psql "$@" ;;
        sesion)  como_usuario "${BIN_PG:+$BIN_PG/}psql" "$@" ;;
        clave)   PGPASSWORD="$CLAVE_SUPER" psql -h 127.0.0.1 -U "$SUPERUSUARIO" -w "$@" ;;
    esac
}

# La contraseña del superusuario, preguntada sin eco, cuando no ha venido por la variable de entorno
# (ni por --clave-superusuario) y no se ha podido entrar sin ella. Devuelve error si no hay a quién
# preguntar —lanzado desde la aplicación, o con --si— o si ya se tenía una y es ésa la que no vale:
# volver a preguntar lo mismo no arregla nada, y quien llama ya sabe explicar qué ha pasado.
#
# read -s y no un argumento: lo que se teclea no sale en pantalla, ni en la lista de procesos, ni en
# el historial del terminal.
pedir_clave_superusuario() {
    [[ -z "$CLAVE_SUPER" ]] || return 1
    [[ $SIN_PREGUNTAS -eq 0 && -t 0 ]] || return 1
    read -rs -p "   Contraseña del superusuario \"$SUPERUSUARIO\" de PostgreSQL: " CLAVE_SUPER || true
    echo
    [[ -n "$CLAVE_SUPER" ]]
}

# Si el PostgreSQL de este equipo está cerrado con ESTA licencia. Lo dice el binario del servicio
# (--probar-cierre), que entra con las contraseñas de la licencia y mira las reglas de pg_hba.conf
# sin enseñar nada; deja el código en ESTADO_CIERRE y la explicación en DETALLE_CIERRE.
#
# Antes esto se DEDUCÍA: «responde pero no consigo entrar» se tomaba por «cerrado». Y eso es lo mismo
# que se ve en un servidor de antes de la 1.0.0.57, sin cerrar, en el que simplemente no se acierta
# con la contraseña del superusuario: el guion se saltaba la base de datos, los roles, el esquema y
# el cierre, escribía una configuración con una contraseña de judo_api que el rol no tenía y
# terminaba en «Servidor preparado». Ahora solo cuenta como cerrado lo que el binario CONFIRMA.
DETALLE_CIERRE=""
probar_cierre() {
    local codigo=0
    DETALLE_CIERRE="$("$BINARIO" --licencia "$LICENCIA" --probar-cierre 5432 "$BD" 2>&1 >/dev/null)" \
        || codigo=$?
    case "$codigo" in
        0|10|11|12) ESTADO_CIERRE=$codigo ;;
        *)          ESTADO_CIERRE=12 ;;                 # cualquier otra cosa: no se sabe
    esac
}

# Si PostgreSQL acepta conexiones, sin entrar: es lo que distingue un servidor parado de uno CERRADO
# con su licencia, que responde pero no deja entrar sin contraseña.
pg_listo() {
    localizar_pg || true
    "${BIN_PG:+$BIN_PG/}pg_isready" -h 127.0.0.1 -q >/dev/null 2>&1
}

# Arrancar el servicio y aceptar conexiones no son la misma cosa. Entre una y otra hay un arranque
# del servidor —y, la primerísima vez, la creación del clúster y la recuperación del último cierre—
# que tarda unos segundos. Sin esperar, el guion preguntaba en el mismo instante en que "brew
# services start" volvía, no le contestaba nadie y se rendía con un "está instalado pero no
# responde" que era falso: bastaba con relanzarlo para que fuera bien.
esperar_postgresql() {                              # esperar_postgresql <segundos>
    local limite="${1:-30}" pasados=0
    while :; do
        if resolver_psql; then
            (( pasados > 0 )) && bien "PostgreSQL ha tardado ${pasados}s en aceptar conexiones"
            return 0
        fi
        (( pasados >= limite )) && return 1
        sleep 1
        pasados=$(( pasados + 1 ))
    done
}

# Lo que hay que mirar cuando PostgreSQL está instalado y aun así no contesta. Se imprime antes de
# rendirse porque quien instala el servidor no está delante de un terminal para ir probando: esto es
# lo que hay que poder leer del registro de la instalación.
diagnostico_postgresql() {
    aviso "diagnóstico de PostgreSQL:"
    if command -v "${BIN_PG:+$BIN_PG/}pg_isready" >/dev/null 2>&1; then
        echo "     $(como_usuario "${BIN_PG:+$BIN_PG/}pg_isready" 2>&1 | head -2)"
    fi
    if [[ "$SISTEMA" == "Darwin" ]] && localizar_brew; then
        brew_usuario services list 2>&1 | sed -n '1,6p' | sed 's/^/     /' || true
        local registro
        for registro in "$(brew_usuario --prefix 2>/dev/null)"/var/log/postgresql@*.log; do
            [[ -f "$registro" ]] || continue
            echo "     últimas líneas de $registro:"
            tail -5 "$registro" 2>/dev/null | sed 's/^/       /' || true
        done
    elif command -v systemctl >/dev/null; then
        systemctl status postgresql --no-pager 2>&1 | sed -n '1,8p' | sed 's/^/     /' || true
    fi
}

# ══════════════════════════════════════════════════════════════════════════════════════════════════
#  DESHACER
# ══════════════════════════════════════════════════════════════════════════════════════════════════
#
# Quita de este equipo todo lo que puso la instalación, en el orden inverso al que lo puso. El orden
# no es cosmético: el volcado de la base de datos tiene que salir ANTES de borrarla, y borrarla antes
# de desinstalar PostgreSQL, porque después ya no habría con qué hacer ninguna de las dos cosas.
#
# Esto BORRA LA BASE DE DATOS sin volver a preguntar. Es una decisión deliberada: --deshacer es lo
# que se ejecuta al retirar un servidor o al devolver un equipo prestado, y dejar la base de datos
# ahí «por si acaso» convertía la desinstalación en algo que nunca terminaba de estar hecho. El
# volcado del paso 2 es la red de seguridad, y --simular es la forma de ver qué va a pasar antes de
# que pase.

# Las órdenes que borran o desinstalan pasan por aquí, y así --simular sale gratis en todas.
#
# En simulación no ejecuta nada y no imprime nada: la línea que se lee la pone el llamante con
# «resultado», que es la que sabe explicar qué se ha hecho. Que «hacer» imprimiera la orden en crudo
# tenía un problema peor que ser ilegible: los llamantes que redirigían su salida a /dev/null se
# comían ese aviso y dejaban un «✓ borrado» que no era verdad.
hacer() {
    [[ $SIMULAR -eq 1 ]] && return 0
    "$@"
}

# Igual, pero sin dejar salir lo que escriba la orden. psql contesta "DROP ROLE" a cada cosa y aquí
# el resultado ya se cuenta con «resultado».
hacer_callado() {
    [[ $SIMULAR -eq 1 ]] && return 0
    "$@" >/dev/null 2>&1
}

# Callar la salida sin mirar --simular: para los sitios de la INSTALACIÓN, donde esa opción no
# pinta nada —solo existe para --deshacer— y saltarse la orden dejaría el trabajo a medias.
hacer_callado_siempre() {
    "$@" >/dev/null 2>&1
}

# «✓ hecho» cuando se ha hecho, «[simulado] hecho» cuando solo se ha simulado. Un ✓ en modo
# simulación es una mentira, y es justo el modo en el que hay que poder confiar en lo que se lee.
resultado() {
    if [[ $SIMULAR -eq 1 ]]; then
        echo "   ${AMARILLO}[simulado]${FIN} $*"
    else
        bien "$*"
    fi
}

PLIST_LAUNCHD="/Library/LaunchDaemons/es.judo.api.plist"
UNIDAD_SYSTEMD="/etc/systemd/system/judo-api.service"

# Si launchd tiene cargado el trabajo, independientemente de que su .plist siga en el disco.
servicio_launchd_cargado() {
    sudo -n launchctl print system/es.judo.api >/dev/null 2>&1 \
        || launchctl print system/es.judo.api >/dev/null 2>&1
}

quitar_servicio() {
    if [[ "$SISTEMA" == "Darwin" ]]; then
        # Se mira si está CARGADO, no si existe el archivo.
        #
        # launchd y el .plist son dos cosas distintas: una vez cargado, el trabajo sigue cargado
        # aunque el archivo desaparezca. Si un --deshacer anterior llegó a borrar el archivo pero no
        # a descargar el trabajo, a partir de ahí este bloque decía «no había servicio launchd
        # instalado» y se iba tan tranquilo — dejando una API corriendo como root y con KeepAlive,
        # que vuelve a levantarse cada vez que la matas. La instalación siguiente se la encuentra
        # ocupando el puerto 8443 y no hay forma de adivinar de dónde ha salido.
        if servicio_launchd_cargado || [[ -f "$PLIST_LAUNCHD" ]]; then
            hacer_callado sudo launchctl bootout system/es.judo.api
            hacer sudo rm -f "$PLIST_LAUNCHD"

            if [[ $SIMULAR -eq 0 ]] && servicio_launchd_cargado; then
                aviso "launchd NO ha soltado es.judo.api. Hazlo a mano o quedará escuchando:"
                aviso "  sudo launchctl bootout system/es.judo.api"
            else
                resultado "servicio launchd es.judo.api quitado"
            fi
        else
            igual "no había servicio launchd instalado"
        fi
        return
    fi

    if [[ -f "$UNIDAD_SYSTEMD" ]]; then
        # disable además de stop: sin él el servicio volvería a arrancar al encender el equipo,
        # buscando una carpeta que este mismo guion está a punto de borrar.
        hacer_callado sudo systemctl stop judo-api
        hacer_callado sudo systemctl disable judo-api
        hacer sudo rm -f "$UNIDAD_SYSTEMD"
        hacer_callado sudo systemctl daemon-reload
        resultado "servicio systemd judo-api quitado"
    else
        igual "no había servicio systemd instalado"
    fi
}

# Lo que queda escuchando aunque no fuera un servicio del sistema: la API se puede haber lanzado
# desde el botón de la aplicación de escritorio, y entonces es un proceso suelto.
parar_lo_que_escuche() {
    local pids
    pids="$(quien_escucha)"

    [[ -z "$pids" ]] && return 0
    [[ $SIMULAR -eq 1 ]] && { resultado "pararía lo que escucha en el puerto $PUERTO ($pids)"; return 0; }

    if matar_de_verdad $pids; then
        resultado "parado lo que quedaba escuchando en el puerto $PUERTO"
    else
        aviso "NO he podido parar lo que escucha en el puerto $PUERTO (pid $pids)"
        aviso "  sudo kill -9 $pids"
    fi
}

volcar_base_datos() {
    local destino="$HOGAR/judo-volcado-antes-de-desinstalar-$(date +%Y%m%d-%H%M%S).dump"

    localizar_pg || true
    if ! command -v pg_dump >/dev/null && [[ ! -x "${BIN_PG:-/dev/null}/pg_dump" ]]; then
        aviso "no encuentro pg_dump: NO hay volcado, y la base de datos se va a borrar igual"
        return 0
    fi

    if [[ "$EXISTE_BD" != "1" ]]; then
        igual "la base de datos \"$BD\" no existe: no hay nada que volcar"
        return 0
    fi

    if [[ $SIMULAR -eq 1 ]]; then
        echo "   ${AMARILLO}[simulado]${FIN} volcaría \"$BD\" en $destino"
        return 0
    fi

    # Con el superusuario y no con judo_owner: su contraseña no está escrita en ninguna parte, y
    # aquí ya da igual quién sea el dueño porque el siguiente paso borra la base entera.
    if psql_super -d postgres -tAc 'SELECT 1' >/dev/null 2>&1 \
       && pg_dump_super "$BD" "$destino"; then
        [[ -n "${SUDO_USER:-}" ]] && sudo chown "$SUDO_USER" "$destino" 2>/dev/null || true
        chmod 600 "$destino" 2>/dev/null || true
        bien "volcado en $destino"
        VOLCADO="$destino"
        cifrar_volcado
    else
        aviso "el volcado ha fallado. La base de datos se va a borrar de todos modos (--deshacer)"
    fi
}

# La licencia con la que cifrar el volcado: la que se haya pasado con --licencia o, si no, la que
# tiene instalada la aplicación de escritorio de quien lanza el guion. Las mismas carpetas que usa
# ella (ServicioLicencia.Ruta, que es la ApplicationData de .NET): en macOS la de Application
# Support y en Linux la de ~/.config. Del home de SUDO_USER, no del de root.
licencia_para_volcado() {
    if [[ -n "$LICENCIA" ]]; then
        [[ -f "$LICENCIA" ]] && { printf '%s' "$LICENCIA"; return 0; }
        return 1
    fi

    local candidata
    if [[ "$SISTEMA" == "Darwin" ]]; then
        candidata="$HOGAR/Library/Application Support/JudoAdministracion/licencia.json"
    else
        candidata="$HOGAR/.config/JudoAdministracion/licencia.json"
    fi
    [[ -f "$candidata" ]] && { printf '%s' "$candidata"; return 0; }
    return 1
}

# Un volcado en claro lleva el esquema entero —tablas, funciones, disparadores— y los datos de todos
# los deportistas, y se queda en el home. Así que, si hay licencia, se cifra para este equipo con el
# mismo formato que las copias del actualizador (--cifrar-copia, que deja <volcado>.judocopia y
# borra el original; ver CopiaCifrada).
#
# Si no se puede —no hay licencia, o el binario falla—, se deja en claro y se dice bien alto. Son los
# datos del propio cliente, y entre un volcado en claro y ninguno, mejor en claro: la base de datos
# se borra justo después y no hay otra copia.
cifrar_volcado() {
    local licencia cifrado="${VOLCADO%.dump}.judocopia" error

    if ! licencia="$(licencia_para_volcado)"; then
        aviso "${AMARILLO}NO hay licencia con la que cifrarlo: el volcado queda EN CLARO${FIN}"
        aviso "  lleva el esquema y los datos de todos los deportistas; guárdalo en sitio seguro"
        aviso "  (para que salga cifrado, pasa a --deshacer la licencia: --licencia <archivo>)"
        return 0
    fi

    if [[ -x "$BINARIO" ]] \
       && error="$("$BINARIO" --licencia "$licencia" --cifrar-copia "$VOLCADO" 2>&1 >/dev/null)" \
       && [[ -f "$cifrado" ]]; then
        [[ -n "${SUDO_USER:-}" ]] && sudo chown "$SUDO_USER" "$cifrado" 2>/dev/null || true
        chmod 600 "$cifrado" 2>/dev/null || true
        # Por si el binario no hubiera llegado a borrar el original: dejarlo al lado del cifrado
        # sería no haber cifrado nada.
        rm -f "$VOLCADO" 2>/dev/null || sudo rm -f "$VOLCADO" 2>/dev/null || true
        bien "volcado cifrado para este equipo: $cifrado"
        VOLCADO="$cifrado"
    else
        aviso "${AMARILLO}NO he podido cifrar el volcado: queda EN CLARO${FIN}"
        [[ -n "${error:-}" ]] && aviso "  $error"
        aviso "  lleva el esquema y los datos de todos los deportistas; guárdalo en sitio seguro"
    fi
}

# pg_dump por la misma vía que psql: en Linux con autenticación peer hay que ir como el usuario del
# sistema, y en Homebrew basta el usuario que ha iniciado sesión.
pg_dump_super() {
    case "$MODO_PSQL" in
        usuario) pg_dump -U "$SUPERUSUARIO" -Fc -f "$2" "$1" ;;
        sudo)    sudo -u "$SUPERUSUARIO" pg_dump -Fc -f "$2" "$1" ;;
        local)   pg_dump -Fc -f "$2" "$1" ;;
        sesion)  como_usuario "${BIN_PG:+$BIN_PG/}pg_dump" -Fc -f "$2" "$1" ;;
        clave)   PGPASSWORD="$CLAVE_SUPER" pg_dump -h 127.0.0.1 -U "$SUPERUSUARIO" -w -Fc -f "$2" "$1" ;;
    esac
}

borrar_base_datos() {
    if [[ "$EXISTE_BD" == "1" ]]; then
        # Las sesiones abiertas impiden el DROP DATABASE, y en un servidor que se retira siempre
        # queda alguna: la propia API acaba de morir pero PostgreSQL tarda en enterarse.
        hacer_callado psql_super -d postgres -c \
            "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '$BD' AND pid <> pg_backend_pid();"
        hacer_callado psql_super -d postgres -c "DROP DATABASE IF EXISTS \"$BD\";"
        resultado "base de datos \"$BD\" borrada"
    else
        igual "la base de datos \"$BD\" no existía"
    fi

    # Los roles, después de la base: mientras son dueños de algo, PostgreSQL no los deja caer.
    local rol
    for rol in judo_api judo_owner; do
        if [[ "$(psql_super -d postgres -tAc "SELECT 1 FROM pg_roles WHERE rolname = '$rol';")" == "1" ]]; then
            limpiar_dependencias_de_rol "$rol"

            if hacer_callado psql_super -d postgres -c "DROP ROLE IF EXISTS $rol;"; then
                resultado "rol $rol borrado"
            else
                # Un rol que se queda no estorba: no es dueño de nada, no tiene permisos y nadie se
                # conecta con él. Se dice y se sigue, que es lo que toca en una desinstalación.
                aviso "no he podido borrar el rol $rol; se queda, sin permisos y sin uso"
                aviso "  para quitarlo a mano:  DROP ROLE $rol;"
            fi
        else
            igual "el rol $rol no existía"
        fi
    done
}

# Quitar un rol de PostgreSQL no es solo DROP ROLE: mientras queden objetos suyos, o permisos
# concedidos a él, en CUALQUIER base del clúster, PostgreSQL se niega. Y hace bien.
#
# La receta es la documentada, y en este orden, en cada base:
#
#   REASSIGN OWNED  no borra nada: pasa al superusuario lo que fuera del rol.
#   DROP OWNED      después del anterior el rol ya no es dueño de nada, así que esto solo retira los
#                   permisos que tuviera concedidos.
#
# Con REASSIGN antes que DROP OWNED, un DROP OWNED nunca llega a borrar datos de nadie.
limpiar_dependencias_de_rol() {
    local rol="$1" base

    for base in $(psql_super -d postgres -tAc \
        "SELECT datname FROM pg_database WHERE NOT datistemplate AND datallowconn;" 2>/dev/null)
    do
        hacer_callado psql_super -d "$base" -c \
            "REASSIGN OWNED BY $rol TO \"$SUPERUSUARIO\";"
        hacer_callado psql_super -d "$base" -c "DROP OWNED BY $rol;"
    done
}

# Cuántas bases de datos quedan que NO sean de PostgreSQL ni de esta aplicación. Es lo que decide si
# se puede desinstalar el gestor: en un equipo que ya lo tenía puesto —un portátil de trabajo, por
# ejemplo—, desinstalarlo se llevaría datos que no son de aquí.
otras_bases_de_datos() {
    local cuenta
    cuenta="$(psql_super -d postgres -tAc \
        "SELECT count(*) FROM pg_database WHERE NOT datistemplate AND datname NOT IN ('postgres', '$BD');" \
        2>/dev/null)"

    # Una respuesta vacía es "no lo sé", no "ninguna": ante la duda no se desinstala nada.
    [[ "$cuenta" =~ ^[0-9]+$ ]] && echo "$cuenta" || echo "desconocido"
}

# Recibe la cuenta de otras_bases_de_datos ya hecha, y no la pregunta: cuando se llama, el cierre ya
# se ha devuelto (restaurar_cierre) y el superusuario puede haber dejado de tener la contraseña con
# la que ha entrado este guion.
desinstalar_postgresql() {                          # desinstalar_postgresql <otras bases>
    local otras="$1"

    if [[ "$otras" == "desconocido" ]]; then
        aviso "no he podido comprobar si hay otras bases de datos: NO desinstalo PostgreSQL"
        return 0
    fi

    if [[ "$otras" -gt 0 ]]; then
        aviso "en este clúster quedan $otras bases de datos que no son de esta aplicación:"
        [[ -n "${LISTA_OTRAS:-}" ]] && printf '%s\n' "$LISTA_OTRAS"
        aviso "PostgreSQL se queda instalado. Desinstalarlo se llevaría esos datos por delante."
        return 0
    fi

    if [[ "$SISTEMA" == "Darwin" ]]; then
        localizar_brew || { aviso "no hay Homebrew: desinstala PostgreSQL a mano"; return 0; }

        local formula
        formula="$(brew_usuario list --formula 2>/dev/null | grep '^postgresql@' | sort -t@ -k2 -n | tail -1 || true)"

        if [[ -z "$formula" ]]; then
            aviso "PostgreSQL no lo puso Homebrew: desinstálalo por donde lo instalaste"
            return 0
        fi

        hacer_callado brew_usuario services stop "$formula"
        hacer brew_usuario uninstall "$formula"
        resultado "$formula desinstalado"

    elif command -v apt-get >/dev/null; then
        # Los paquetes concretos que hay puestos, y no un comodín: "apt-get purge postgresql*" en un
        # equipo con otras cosas instaladas es exactamente el tipo de orden que se lleva lo que no
        # debe.
        local paquetes
        paquetes="$(dpkg-query -W -f='${Package} ${Status}\n' 'postgresql*' 2>/dev/null \
                    | awk '$NF == "installed" { print $1 }' | tr '\n' ' ' || true)"

        if [[ -z "${paquetes// /}" ]]; then
            aviso "no hay paquetes de PostgreSQL instalados con apt: desinstálalo por donde lo instalaste"
            return 0
        fi

        hacer_callado sudo systemctl stop postgresql
        # purge y no remove: remove deja la configuración y el clúster, o sea justo lo que se quiere
        # quitar. Los datos ya están volcados en el paso 2.
        hacer sudo apt-get purge -y $paquetes
        hacer sudo apt-get autoremove -y
        resultado "PostgreSQL desinstalado ($paquetes)"

    elif command -v dnf >/dev/null; then
        hacer_callado sudo systemctl stop postgresql
        hacer sudo dnf remove -y postgresql-server postgresql-contrib
        resultado "PostgreSQL desinstalado"
    else
        aviso "no sé desinstalar PostgreSQL en este sistema: hazlo a mano"
    fi
}

quitar_certificado() {
    if [[ "$SISTEMA" == "Darwin" ]]; then
        if security find-certificate -c "$NOMBRE_SERVIDOR" /Library/Keychains/System.keychain \
           >/dev/null 2>&1; then
            hacer_callado sudo security delete-certificate -c "$NOMBRE_SERVIDOR" \
                 /Library/Keychains/System.keychain
            resultado "certificado de $NOMBRE_SERVIDOR retirado del llavero del sistema"
        else
            igual "el certificado de $NOMBRE_SERVIDOR no estaba en el llavero"
        fi
        return
    fi

    local instalado=""
    [[ -f "/usr/local/share/ca-certificates/$NOMBRE_SERVIDOR.crt" ]] \
        && instalado="/usr/local/share/ca-certificates/$NOMBRE_SERVIDOR.crt"
    [[ -f "/etc/pki/ca-trust/source/anchors/$NOMBRE_SERVIDOR.crt" ]] \
        && instalado="/etc/pki/ca-trust/source/anchors/$NOMBRE_SERVIDOR.crt"

    if [[ -z "$instalado" ]]; then
        igual "el certificado de $NOMBRE_SERVIDOR no estaba en el almacén del sistema"
        return
    fi

    hacer sudo rm -f "$instalado"

    if command -v update-ca-certificates >/dev/null; then
        # --fresh: sin él, update-ca-certificates añade pero no retira, y el certificado seguiría
        # siendo de confianza aunque su archivo ya no esté.
        hacer_callado sudo update-ca-certificates --fresh
    elif command -v update-ca-trust >/dev/null; then
        hacer_callado sudo update-ca-trust
    fi

    resultado "certificado de $NOMBRE_SERVIDOR retirado del almacén del sistema"
}

quitar_hosts() {
    if ! grep -q "$MARCA_HOSTS" "$HOSTS" 2>/dev/null; then
        igual "no había ninguna línea de JudoAdministración en $HOSTS"
        return
    fi

    if [[ $SIMULAR -eq 1 ]]; then
        echo "   ${AMARILLO}[simulado]${FIN} quitaría de $HOSTS las líneas marcadas con $MARCA_HOSTS"
        return
    fi

    local temporal; temporal="$(mktemp)"
    grep -v "$MARCA_HOSTS" "$HOSTS" > "$temporal" || true
    # cat y no mv, igual que en preparar-puesto: así /etc/hosts conserva su dueño y sus permisos.
    sudo cp "$temporal" "$HOSTS.judo-anterior" 2>/dev/null || true
    cat "$temporal" | sudo tee "$HOSTS" >/dev/null
    rm -f "$temporal"
    sudo rm -f "$HOSTS.judo-anterior" 2>/dev/null || true
    bien "línea de $NOMBRE_SERVIDOR quitada de $HOSTS"
}

quitar_cortafuegos() {
    if command -v ufw >/dev/null && sudo ufw status 2>/dev/null | grep -q '^Status: active'; then
        hacer_callado sudo ufw delete allow proto tcp from "$SUBRED" to any port "$PUERTO"
        hacer_callado sudo ufw delete deny 5432/tcp
        hacer_callado sudo ufw delete allow proto tcp from "$SUBRED_ENTRENADORES" to any port "$PUERTO_ENTRENADORES"
        hacer_callado sudo ufw delete allow proto udp from "$SUBRED_ENTRENADORES" to any port 53
        hacer_callado sudo ufw delete allow proto tcp from "$SUBRED" to any port "$PUERTO_PESAJE"
        resultado "reglas de ufw quitadas"
        return
    fi

    if command -v firewall-cmd >/dev/null && sudo firewall-cmd --state >/dev/null 2>&1; then
        hacer_callado sudo firewall-cmd --permanent --remove-rich-rule \
            "rule family=ipv4 source address=$SUBRED port port=$PUERTO protocol=tcp accept"
        hacer_callado sudo firewall-cmd --permanent --remove-rich-rule \
            "rule family=ipv4 port port=5432 protocol=tcp drop"
        hacer_callado sudo firewall-cmd --permanent --remove-rich-rule \
            "rule family=ipv4 source address=$SUBRED_ENTRENADORES port port=$PUERTO_ENTRENADORES protocol=tcp accept"
        hacer_callado sudo firewall-cmd --permanent --remove-rich-rule \
            "rule family=ipv4 source address=$SUBRED_ENTRENADORES port port=53 protocol=udp accept"
        hacer_callado sudo firewall-cmd --permanent --remove-rich-rule \
            "rule family=ipv4 source address=$SUBRED port port=$PUERTO_PESAJE protocol=tcp accept"
        hacer_callado sudo firewall-cmd --reload
        resultado "reglas de firewalld quitadas"
        return
    fi

    igual "no hay cortafuegos activo que tocar"
}

borrar_carpetas() {
    # Las dos últimas guardan el permiso del canal de YouTube (ver CuentaYouTube.cs): en /opt si el
    # servicio corre como root, y en la del usuario si corre como él (systemd).
    local carpeta
    for carpeta in "$DIR_SERVICIO" "$DIR_SERVICIO.anterior" "$DIR_SERVICIO.nuevo" \
                   "/opt/judoadministracion-copias" "$CARPETA_ASSETS" \
                   "/opt/judoadministracion-datos" "$HOGAR/.local/share/JudoAdministracion/Servidor"
    do
        if [[ -d "$carpeta" ]]; then
            hacer sudo rm -rf "$carpeta"
            resultado "borrada $carpeta"
        else
            igual "no existe $carpeta"
        fi
    done
}

# La configuración de la aplicación de escritorio de ESTE equipo apunta a un servicio que ya no
# existe. Se quita solo si la escribió la instalación: si alguien la ha tocado a mano, es suya.
# Los mismos sitios que mira buscar_aplicacion, que está definida más abajo en el guion y por tanto
# no existe todavía cuando corre este bloque.
localizar_aplicacion() {
    [[ -n "$DIR_APP" ]] && return 0
    local candidata
    for candidata in \
        "/Applications/JudoAdministracion.app/Contents/MacOS" \
        "/opt/judoadministracion" \
        "$HOGAR/Applications/JudoAdministracion.app/Contents/MacOS"
    do
        if [[ -x "$candidata/JudoAdministracion" ]]; then DIR_APP="$candidata"; return 0; fi
    done
    return 1
}

quitar_config_aplicacion() {
    if [[ -z "$DIR_APP" ]] || [[ ! -f "$DIR_APP/appsettings.Local.json" ]]; then
        igual "no hay configuración de la aplicación de escritorio que quitar"
        return
    fi

    if grep -q 'preparar-servidor' "$DIR_APP/appsettings.Local.json" 2>/dev/null; then
        hacer sudo rm -f "$DIR_APP/appsettings.Local.json"
        resultado "appsettings.Local.json de la aplicación eliminado"
    else
        aviso "hay un appsettings.Local.json que no escribió este guion: no lo toco"
        aviso "  $DIR_APP/appsettings.Local.json"
    fi
}

# Devolver el PostgreSQL a como estaba antes del cierre: el pg_hba.conf original y las contraseñas que
# tenían los superusuarios, y sin el rol «postgres» si lo creó el cierre. El SQL lo da el binario
# (--sql-restaurar, ver CierrePostgres.SqlRestaurar), que es quien sabe dónde dejó el cierre lo que
# había; antes había aquí una copia que solo devolvía pg_hba.conf, y un equipo que ya tenía su
# PostgreSQL para otras cosas se quedaba con su superusuario entrando con la contraseña de la licencia.
#
# Tiene que ser lo ÚLTIMO que se hace como superusuario: en cuanto se aplica, ese superusuario vuelve
# a su contraseña de antes y a su pg_hba.conf de antes, y la siguiente llamada a psql —que entraría
# con la de la licencia— ya no pasaría. Por eso la cuenta de otras bases de datos se hace antes.
#
# En una sola transacción (-1), por lo mismo que el cierre: o vuelve todo, o no vuelve nada.
restaurar_cierre() {
    local sql

    if [[ ! -x "$BINARIO" ]]; then
        aviso "no está el binario del servicio ($BINARIO): no puedo devolver el pg_hba.conf ni las"
        aviso "  contraseñas de antes del cierre (están al lado de pg_hba.conf, .judo-original y .judo-roles)"
        return 0
    fi

    if [[ $SIMULAR -eq 1 ]]; then
        echo "   ${AMARILLO}[simulado]${FIN} devolvería el pg_hba.conf y las contraseñas de antes del cierre"
        return 0
    fi

    if sql="$("$BINARIO" --sql-restaurar 2>/dev/null)" && [[ -n "$sql" ]] \
       && printf '%s\n' "$sql" | psql_super -X -q -1 -v ON_ERROR_STOP=1 -d postgres -f - >/dev/null 2>&1; then
        resultado "pg_hba.conf y contraseñas de los superusuarios de antes del cierre devueltos"
    else
        aviso "no he podido devolver lo de antes del cierre (está al lado de pg_hba.conf,"
        aviso "  .judo-original y .judo-roles); el superusuario sigue con la contraseña de la licencia"
    fi
}

# El archivo de credenciales que dejaban las instalaciones de antes de la 1.0.0.57, en el home de quien
# las lanzó: la contraseña del .pfx y las de PostgreSQL de entonces, en claro. Desde que las
# contraseñas viajan en la licencia ya no se escribe, pero las instalaciones antiguas lo dejaron ahí
# y ninguna versión lo quitaba. Se borra en cuanto el servidor queda cerrado (sus contraseñas de
# PostgreSQL ya no valen, pero la del certificado sí) y al desinstalar.
CREDENCIALES_ANTIGUAS="$HOGAR/judo-credenciales-servidor.txt"
borrar_credenciales_antiguas() {
    [[ -e "$CREDENCIALES_ANTIGUAS" ]] || return 0
    if [[ $SIMULAR -eq 1 ]]; then
        resultado "borraría $CREDENCIALES_ANTIGUAS (contraseñas en claro de una instalación antigua)"
        return 0
    fi
    if rm -f "$CREDENCIALES_ANTIGUAS" 2>/dev/null || sudo rm -f "$CREDENCIALES_ANTIGUAS" 2>/dev/null; then
        bien "borrado $CREDENCIALES_ANTIGUAS (contraseñas en claro de una instalación antigua)"
    else
        aviso "no he podido borrar $CREDENCIALES_ANTIGUAS: lleva contraseñas en claro, bórralo a mano"
    fi
}

if [[ $DESHACER -eq 1 ]]; then
    # set +e para todo el bloque, al contrario que el resto del guion.
    #
    # Instalar a medias es peor que no instalar, y de ahí el set -e de arriba. Desinstalar es lo
    # contrario: si no se puede quitar una regla del cortafuegos, lo que hay que hacer es seguir
    # quitando el resto y decir qué ha quedado, no abortar y dejar el equipo a mitad de camino con
    # un servicio apuntando a una carpeta que ya no existe.
    permitir_fallo

    echo
    echo "${AZUL}Desinstalar el servidor de JudoAdministración de este equipo${FIN}"
    echo "   base       $BD"
    echo "   carpeta    $DIR_SERVICIO"
    echo "   servidor   $NOMBRE_SERVIDOR, puerto $PUERTO"
    echo
    if [[ $SIN_BASE_DATOS -eq 1 ]]; then
        aviso "se conservan la base de datos, los roles y PostgreSQL (--sin-base-datos)"
    else
        echo "   ${ROJO}Se va a BORRAR la base de datos \"$BD\", sus roles y PostgreSQL.${FIN}"
        echo "   ${ROJO}Antes se saca un volcado al home, y es lo único que quedará.${FIN}"
    fi
    [[ $SIMULAR -eq 1 ]] && aviso "modo simulación: no se cambia nada"
    echo

    confirmar "¿Sigo?" || { echo "   Cancelado."; exit 0; }

    # Fuera de la carpeta que se va a borrar, por si el guion se está ejecutando desde dentro (es lo
    # normal: viene dentro del paquete del servicio).
    cd / || true

    paso "1/8  El servicio"
    quitar_servicio
    parar_lo_que_escuche

    if [[ $SIN_BASE_DATOS -eq 1 ]]; then
        paso "2/8  Base de datos"
        igual "se conserva (--sin-base-datos)"
        paso "3/8  PostgreSQL"
        igual "se conserva (--sin-base-datos)"
    else
        # Sin contraseña primero; si PostgreSQL responde pero no deja entrar (un servidor cerrado con
        # la licencia), se pregunta la del superusuario, si hay a quién.
        if ! resolver_psql && pg_listo && pedir_clave_superusuario; then
            resolver_psql
        fi

        if [[ -n "$MODO_PSQL" ]]; then
            EXISTE_BD="$(psql_super -d postgres -tAc \
                "SELECT 1 FROM pg_database WHERE datname = '$BD';" 2>/dev/null || true)"

            paso "2/8  Volcado y borrado de la base de datos"
            volcar_base_datos
            borrar_base_datos

            paso "3/8  PostgreSQL"
            # Lo que haya que preguntarle al superusuario, antes de devolver el cierre: después ya
            # no se entraría con la contraseña de la licencia (ver restaurar_cierre).
            OTRAS="$(otras_bases_de_datos)"
            LISTA_OTRAS="$(psql_super -d postgres -tAc \
                "SELECT '     · ' || datname FROM pg_database WHERE NOT datistemplate AND datname NOT IN ('postgres', '$BD');" \
                2>/dev/null || true)"

            # El pg_hba.conf y las contraseñas de los superusuarios de antes del cierre, si se
            # guardaron: si PostgreSQL se queda (porque tiene otras bases), que se quede como estaba.
            # Sin esto el superusuario seguiría entrando SOLO con la contraseña de la licencia —la
            # conserva aunque se borren judo_owner y judo_api—, que en ese equipo no conoce nadie.
            restaurar_cierre
            desinstalar_postgresql "$OTRAS"
        elif pg_listo; then
            # Responde, pero cerrado con la licencia: sin su contraseña no se puede ni volcar ni
            # borrar. Se dice cómo, y lo demás se desinstala igual.
            paso "2/8  Base de datos"
            aviso "PostgreSQL está cerrado con la licencia de este servidor: no puedo volcar ni borrar"
            aviso "  la base \"$BD\" sin la contraseña del superusuario. La tiene quien emite las"
            aviso "  licencias: relanza --deshacer desde un terminal (la preguntará) o pásala en la"
            aviso "  variable de entorno JUDO_CLAVE_SUPERUSUARIO (sudo --preserve-env=JUDO_CLAVE_SUPERUSUARIO)."
            paso "3/8  PostgreSQL"
            igual "cerrado con la licencia: no lo toco"
        else
            paso "2/8  Base de datos"
            aviso "PostgreSQL no responde, así que no puedo volcarla ni borrarla."
            aviso "  Si el gestor vuelve a arrancar, la base \"$BD\" seguirá ahí."
            paso "3/8  PostgreSQL"
            igual "no responde: no lo toco"
        fi
    fi

    paso "4/8  Certificado del almacén de confianza"
    quitar_certificado

    paso "5/8  Archivo hosts"
    quitar_hosts

    paso "6/8  Cortafuegos"
    quitar_cortafuegos

    paso "7/8  Configuración de la aplicación de escritorio"
    localizar_aplicacion >/dev/null 2>&1
    quitar_config_aplicacion

    paso "8/8  Carpetas"
    borrar_carpetas
    borrar_credenciales_antiguas

    echo
    if [[ $SIMULAR -eq 1 ]]; then
        echo "${AMARILLO}Simulación terminada. No se ha cambiado nada.${FIN}"
        echo "   Quita --simular para hacerlo de verdad."
    else
        echo "${VERDE}Este equipo ya no es el servidor de JudoAdministración.${FIN}"
        [[ -n "${VOLCADO:-}" ]] && echo "   El volcado de la base de datos está en:  $VOLCADO"
        echo
        echo "   La aplicación de escritorio sigue instalada; se desinstala como cualquier"
        echo "   otro programa."
        echo
        echo "   ${AMARILLO}Falta devolver la red, que es lo que le importa a quien use este equipo:${FIN}"
        echo "     sudo configurar-red.sh --deshacer"
    fi
    echo
    exit 0
fi


echo
echo "${AZUL}Preparación del servidor de JudoAdministración${FIN}"
echo "   servidor   $NOMBRE_SERVIDOR ($IP_SERVIDOR), puerto $PUERTO"
echo "   base       $BD"
echo "   carpeta    $DIR_SERVICIO"

# ── 1. Comprobaciones previas ─────────────────────────────────────────────────────────────────────

paso "1/10  Comprobaciones previas"

for herramienta in openssl curl; do
    command -v "$herramienta" >/dev/null || fallo "Falta $herramienta."
done
bien "openssl y curl disponibles"

[[ -n "$SQL_ROLES" ]] || fallo "No encuentro Despliegue/01_roles.sql.
     Debería estar junto a este guion (viene en el paquete api-<sistema>) o en
     JudoAdministracion.Api/Despliegue/ si lo ejecutas desde el repositorio."
bien "guion de roles localizado en $SQL_ROLES"

if [[ ! -e "$BINARIO" ]]; then
    fallo "No encuentro el servicio en $DIR_SERVICIO.
     Descomprime ahí el paquete api-<sistema> (Documentación/00) y vuelve a ejecutar,
     o indica otra carpeta con --dir."
fi

# El archivo está, pero puede no tener el bit de ejecución: descomprimir un .zip con el Finder o con
# unzip lo pierde, y antes eso se contaba como "no encuentro el servicio" —un mensaje que manda a
# buscar un archivo que estaba ahí delante—.
if [[ ! -x "$BINARIO" ]]; then
    permisos +x "$BINARIO"
    [[ -x "$BINARIO" ]] || fallo "El servicio está en $BINARIO pero no puedo hacerlo ejecutable.
     Prueba:  sudo chmod +x \"$BINARIO\""
    bien "marcado como ejecutable (venía sin el permiso, cosa de descomprimir el paquete)"
fi
bien "servicio encontrado en $DIR_SERVICIO"

# macOS: quitar la cuarentena de Gatekeeper a la carpeta del servicio.
#
# Todo lo que se descarga de internet llega con el atributo com.apple.quarantine, y el paquete del
# servicio no está firmado con un certificado de Apple (doc 00, §10). Con la marca puesta, launchd
# NO arranca el binario: el paso 10 acaba en "el servicio no responde todavía" y en el registro
# aparece un error de permisos que no tiene nada que ver con los permisos de archivo. Es el bloqueo
# de Gatekeeper, y se quita una vez, aquí, para toda la carpeta.
# Se quita sin preguntar si estaba puesta: "xattr -pr" sobre una carpeta devuelve error en cuanto UN
# archivo no lo tiene, así que preguntar antes decía "no está en cuarentena" en una carpeta que lo
# estaba a medias. Quitarla donde no está no hace nada.
if [[ "$SISTEMA" == "Darwin" ]] && command -v xattr >/dev/null; then
    if sudo xattr -dr com.apple.quarantine "$DIR_SERVICIO" 2>/dev/null; then
        bien "sin la cuarentena de Gatekeeper: launchd podrá arrancar el servicio"
    else
        aviso "no he podido quitar la cuarentena de Gatekeeper; si el servicio no arranca:"
        aviso "  sudo xattr -dr com.apple.quarantine $DIR_SERVICIO"
    fi
fi

# La aplicación de escritorio busca el servicio en /opt/judoadministracion-api por defecto para
# arrancarlo ella sola (Services/Servidor/ServicioApiLocal.LocalizarBinario; ver doc 00, §8.1). Si
# el paquete se ha descomprimido en otro sitio, mejor pararse aquí que descubrirlo el día del
# campeonato, cuando la aplicación no encuentre el servicio sola.
RUTA_RECOMENDADA="/opt/judoadministracion-api"
RUTA_ACTUAL="$(cd "$DIR_SERVICIO" && pwd)"
if [[ "$RUTA_ACTUAL" != "$RUTA_RECOMENDADA" ]]; then
    fallo "Esta carpeta es $RUTA_ACTUAL y debería ser $RUTA_RECOMENDADA (doc 00, §8.1).
     Mueve ahí el paquete descomprimido y vuelve a ejecutar el guion."
fi

# ¿Podemos escribir en la carpeta del servicio, o hará falta sudo para cada archivo?
if [[ -w "$DIR_SERVICIO" ]]; then
    bien "la carpeta es escribible sin sudo"
else
    NECESITA_ROOT=1
    aviso "la carpeta necesita sudo; se pedirá la contraseña"
    sudo -v
fi

# ¿Es un servidor nuevo o uno ya configurado? Se decide aquí, antes de tocar la base de datos, porque
# de ello depende algo que no se puede deshacer a medias: si ya hay un appsettings.Local.json escrito,
# las contraseñas de los roles NO se pueden cambiar. Ese archivo lleva la de judo_api, y rotarla
# dejaría al servicio sin poder autenticarse —con el añadido de que la de judo_owner no está escrita
# en ninguna parte, así que tampoco habría con qué recomponerlo—.
CONSERVAR_CONFIG=0
if [[ -f "$CONFIG" && $FORZAR_CONFIGURACION -eq 0 ]]; then
    CONSERVAR_CONFIG=1
fi

# La contraseña del certificado no se guarda en ningún otro sitio que la propia configuración, así que
# se recupera SIEMPRE que haya una: sin ella, reescribir la configuración (--forzar-configuracion, o
# la de un servidor ya cerrado; ver el paso 6) obligaría a rehacer el certificado y a repartirlo otra
# vez por los puestos. Es lo mismo que hace el guion de Windows.
if [[ -f "$CONFIG" && -z "$CLAVE_PFX" ]]; then
    CLAVE_PFX="$(leer_json "$CONFIG" CertificadoPassword || true)"
fi

# Una configuración que todavía apunta a judo_owner es una instalación a medias, no una instalación
# hecha. La que escribe el paso 6 lleva ese rol y la inicialización puesta, y dura solo lo que tarda
# el paso 7 en crear el esquema: al terminar bien, el propio paso 7 la reescribe con judo_api. Si
# sigue ahí es que una ejecución anterior se quedó por el camino.
#
# Conservarla sería lo peor de los dos mundos: el paso 7 se saltaría —o sea, el esquema seguiría sin
# crearse— y el servicio quedaría corriendo de forma permanente con el rol que puede alterarlo, que
# es justo lo que la separación de roles existe para evitar. Así que no se conserva: en un servidor
# sin cerrar se rehace el paso 7, y en uno ya cerrado se reescribe directamente con judo_api (paso
# 6). El certificado y la clave de firma de tokens sí se conservan. Igual que en el guion de Windows.
if [[ $CONSERVAR_CONFIG -eq 1 ]] \
   && [[ "$(leer_json "$CONFIG" ConnectionString 2>/dev/null || true)" == *Username=judo_owner\;* ]]; then
    CONSERVAR_CONFIG=0
    CLAVE_TOKENS="$(leer_json "$CONFIG" ClaveFirmaTokens || true)"
    aviso "la configuración anterior se quedó a medias: todavía apunta a judo_owner"
    aviso "se rehace (el certificado y la clave de firma de tokens se conservan)"
fi

if [[ $CONSERVAR_CONFIG -eq 1 ]]; then
    igual "hay configuración previa: se conservará (la contraseña de la base, de la licencia)"
elif [[ -f "$CONFIG" ]]; then
    bien "la configuración se reescribirá"
else
    bien "servidor nuevo: se generará la configuración"
fi

# La licencia de este equipo, que trae las contraseñas de PostgreSQL del servidor. Sin ella no se
# sigue: este guion ya no inventa contraseñas, porque las que valen son las que viajan en la licencia
# y las que quien la emite puede recuperar.
#
# El guion NO las ve. Al binario del servicio se le piden dos cosas que no las enseñan: el SQL del
# cierre, que lleva verificadores SCRAM y no contraseñas, y las de judo_owner y judo_api ya cifradas
# para este equipo, que es como van en appsettings.Local.json (ver CierrePostgres y SecretoLocal).
[[ -n "$LICENCIA" ]] || fallo "Falta la licencia de este equipo (--licencia <archivo>).
     Pídela con el código de este equipo: $("$BINARIO" --huella 2>/dev/null || echo '(no he podido calcularlo)')"
[[ -f "$LICENCIA" ]] || fallo "No encuentro la licencia en $LICENCIA."

# Lo que se le pide al binario se recoge SOLO de su salida estándar, y sus errores aparte.
#
# Antes iban mezclados (2>&1) en la misma variable, y cualquier cosa que el binario escribiera en la
# salida de error —un aviso de .NET, una advertencia del registro— acababa DENTRO del SQL que luego
# se le pasaba a psql. Y se mira el código de salida de todas las llamadas, no solo de la primera:
# una salida vacía también es un fallo, porque un SQL vacío «se aplica» sin error y no hace nada.
ERROR_BINARIO=""
del_binario() {                                     # del_binario <variable> <argumentos...>
    local destino="$1" salida errores codigo=0
    shift
    errores="$(mktemp)"
    salida="$("$BINARIO" "$@" 2>"$errores")" || codigo=$?
    ERROR_BINARIO="$(cat "$errores" 2>/dev/null || true)"
    rm -f "$errores"
    printf -v "$destino" '%s' "$salida"
    if [[ $codigo -ne 0 || -z "$salida" ]]; then
        [[ -n "$ERROR_BINARIO" ]] || ERROR_BINARIO="(el binario ha terminado con código $codigo y sin respuesta)"
        return 1
    fi
}

del_binario SQL_CIERRE --licencia "$LICENCIA" --sql-cierre \
    || fallo "La licencia no sirve para este servidor: $ERROR_BINARIO"
del_binario SQL_CONTRASENAS --licencia "$LICENCIA" --sql-contrasenas \
    || fallo "No he podido sacar de la licencia las contraseñas de los roles: $ERROR_BINARIO"
del_binario CLAVE_OWNER --licencia "$LICENCIA" --clave-cifrada judo_owner \
    || fallo "No he podido cifrar para este equipo la contraseña de judo_owner: $ERROR_BINARIO"
del_binario CLAVE_API --licencia "$LICENCIA" --clave-cifrada judo_api \
    || fallo "No he podido cifrar para este equipo la contraseña de judo_api: $ERROR_BINARIO"
[[ "$CLAVE_OWNER" == cifrado:* && "$CLAVE_API" == cifrado:* ]] \
    || fallo "No he podido preparar las contraseñas de la licencia para este equipo."
bien "licencia de este equipo con las contraseñas del servidor"

# ── 2. PostgreSQL ─────────────────────────────────────────────────────────────────────────────────

paso "2/10  PostgreSQL"

instalar_postgresql() {
    if [[ "$SISTEMA" == "Darwin" ]]; then
        localizar_brew || fallo "No hay Homebrew. Instálalo desde https://brew.sh SIN sudo (como tu
     usuario normal) y vuelve a lanzar el guion, o pon PostgreSQL a mano (guía §3.1)."

        # Como el usuario de la sesión, no como root: brew se niega a trabajar como root, y además el
        # clúster tiene que pertenecer a quien lo va a usar.
        [[ $SOY_ROOT -eq 1 ]] && aviso "brew se ejecutará como $USUARIO_SESION (no admite root)"
        brew_usuario install postgresql@18
        brew_usuario services start postgresql@18

        local prefijo
        prefijo="$(brew_usuario --prefix)"
        aviso "añade al perfil de $USUARIO_SESION: export PATH=\"$prefijo/opt/postgresql@18/bin:\$PATH\""
        BIN_PG="$prefijo/opt/postgresql@18/bin"
        export PATH="$BIN_PG:$PATH"
    elif command -v apt-get >/dev/null; then
        sudo apt-get update
        # postgresql-contrib NO es opcional: trae unaccent y pgcrypto.
        sudo apt-get install -y postgresql postgresql-contrib
        sudo systemctl enable --now postgresql
    elif command -v dnf >/dev/null; then
        sudo dnf install -y postgresql-server postgresql-contrib
        sudo postgresql-setup --initdb || true
        sudo systemctl enable --now postgresql
    else
        fallo "No sé instalar PostgreSQL en este sistema. Hazlo a mano (guía §3.1)."
    fi
}

# En macOS con Homebrew, psql no está en el PATH (fórmula keg-only) y menos en el de root: antes de
# darlo por no instalado, se busca donde lo deja Homebrew.
localizar_pg || true

RECIEN_INSTALADO=0
if ! command -v psql >/dev/null; then
    if [[ $SIN_POSTGRESQL -eq 1 ]]; then
        fallo "PostgreSQL no está instalado y se ha pedido --sin-postgresql. Instálalo a mano (guía §3.1)."
    fi
    aviso "PostgreSQL no está instalado; instalando"
    instalar_postgresql
    RECIEN_INSTALADO=1
fi

# Recién instalado se le da un minuto: además de arrancar, la primera vez crea el clúster. Si ya
# estaba, con diez segundos sobra —o está levantado, o lo que le pasa no se arregla esperando.
if [[ $RECIEN_INSTALADO -eq 1 ]]; then
    aviso "esperando a que PostgreSQL acepte conexiones…"
    ESPERA_PG=60
else
    ESPERA_PG=10
fi

# Un servidor ya cerrado con su licencia responde pero no deja entrar sin contraseña. Se reconoce
# aquí, ANTES de intentar entrar como superusuario —y de esperar, y de reintentar arranques que no
# van a cambiar nada—, y se reconoce porque el binario lo CONFIRMA (probar_cierre), no porque no se
# consiga entrar. Lo que dice:
#
#   0   cerrado con esta licencia: la base de datos no se toca y no hace falta ninguna contraseña.
#   10  la licencia todavía no está aplicada (un servidor de antes de la 1.0.0.57, o uno que nunca
#       llegó al cierre): el camino normal, que necesita entrar como superusuario y cierra al final.
#   11  cerrado con esta licencia pero manipulado (la contraseña del superusuario cambiada, o
#       pg_hba.conf tocado a mano): se trata como uno sin cerrar —hace falta entrar como
#       superusuario— y el cierre del final lo deja otra vez como debe.
#   12  no responde, o no se sabe: el camino normal; si luego arranca, se vuelve a preguntar.
if [[ $RECIEN_INSTALADO -eq 0 ]]; then
    probar_cierre
    if [[ $ESTADO_CIERRE -eq 0 ]]; then
        CERRADO=1
    elif [[ $ESTADO_CIERRE -eq 11 ]]; then
        aviso "PostgreSQL está cerrado con esta licencia, pero lo han tocado:"
        [[ -n "$DETALLE_CIERRE" ]] && aviso "  $DETALLE_CIERRE"
        aviso "se vuelve a preparar y a cerrar; para eso hace falta entrar como superusuario"
    fi
fi

if [[ $CERRADO -eq 0 ]] && ! esperar_postgresql "$ESPERA_PG" && ! pg_listo; then
    # Un segundo intento de arranque antes de darlo por perdido: en macOS "brew services start" a
    # veces vuelve bien sin que launchd haya llegado a levantar el servicio.
    #
    # Solo si de verdad no responde: si responde y lo que falla es la entrada del superusuario,
    # reiniciarlo no cambia nada (eso se resuelve abajo).
    if [[ "$SISTEMA" == "Darwin" ]] && localizar_brew; then
        aviso "no responde; reintentando el arranque del servicio"
        # La fórmula que toca, que no tiene por qué ser la 18: si el equipo ya traía un
        # postgresql@15 parado, es a ése al que hay que darle al botón.
        FORMULA_PG="postgresql@18"
        [[ "$BIN_PG" =~ (postgresql@[0-9]+) ]] && FORMULA_PG="${BASH_REMATCH[1]}"
        brew_usuario services restart "$FORMULA_PG" >/dev/null 2>&1 \
            || brew_usuario services start "$FORMULA_PG" >/dev/null 2>&1 || true
        esperar_postgresql 45 || true
    elif command -v systemctl >/dev/null; then
        aviso "no responde; reintentando el arranque del servicio"
        sudo systemctl start postgresql >/dev/null 2>&1 || true
        esperar_postgresql 30 || true
    fi
fi

# No respondía al principio y ahora sí: puede ser un servidor ya cerrado que estaba parado. Se le
# vuelve a preguntar al binario antes de dar por perdida la entrada del superusuario.
if [[ -z "$MODO_PSQL" && $CERRADO -eq 0 && $ESTADO_CIERRE -eq 12 && $RECIEN_INSTALADO -eq 0 ]] && pg_listo; then
    probar_cierre
    [[ $ESTADO_CIERRE -eq 0 ]] && CERRADO=1
fi

# Responde pero no deja entrar sin contraseña: la del superusuario, si hay a quién preguntarla.
if [[ -z "$MODO_PSQL" && $CERRADO -eq 0 ]] && pg_listo && pedir_clave_superusuario; then
    resolver_psql || true
fi

# Y si aun así no se entra, se para aquí. Nunca se sigue en silencio: sin el superusuario no hay
# base de datos, ni roles, ni esquema, ni cierre, y lo que se escribiera a continuación sería una
# configuración que no puede funcionar.
if [[ -z "$MODO_PSQL" && $CERRADO -eq 0 ]] && pg_listo; then
    if [[ $ESTADO_CIERRE -eq 11 ]]; then
        fallo "PostgreSQL está cerrado con esta licencia pero manipulado, y no consigo entrar como
     superusuario para volver a cerrarlo. Hace falta su contraseña (la de la licencia, que tiene
     quien la emite): lanza el guion desde un terminal y la preguntará, o pásala en la variable de
     entorno JUDO_CLAVE_SUPERUSUARIO (con sudo: sudo --preserve-env=JUDO_CLAVE_SUPERUSUARIO …)."
    fi
    fallo "PostgreSQL responde, pero no consigo entrar como su superusuario (\"$SUPERUSUARIO\").
     ${DETALLE_CIERRE:+Comprobación del cierre: $DETALLE_CIERRE
     }Si este PostgreSQL ya pedía contraseña, lanza el guion desde un terminal y la preguntará, o
     pásala en la variable de entorno JUDO_CLAVE_SUPERUSUARIO (con sudo:
     sudo --preserve-env=JUDO_CLAVE_SUPERUSUARIO …). Si el superusuario no se llama así, indícalo
     con --superusuario."
fi

if [[ -z "$MODO_PSQL" && $CERRADO -eq 0 ]]; then
    diagnostico_postgresql
    fallo "PostgreSQL está instalado pero no responde.
     Comprueba que el servicio está arrancado:
       Linux  → sudo systemctl status postgresql
       macOS  → brew services list
     Y vuelve a lanzar el guion: lo ya hecho se respeta."
fi

if [[ $CERRADO -eq 1 ]]; then
    igual "PostgreSQL en marcha y ya cerrado con esta licencia (comprobado): la base de datos no se toca"
    VERSION_PG=99
else
VERSION_PG="$(psql_super -d postgres -tAc 'SHOW server_version;' | cut -d. -f1)"
bien "PostgreSQL $VERSION_PG en marcha (psql: modo $MODO_PSQL)"
fi

# El PostgreSQL de Homebrew arranca con el launchd del usuario, no con el del sistema: al encender el
# equipo no sube hasta que ese usuario inicia sesión. El servicio de la API sí arranca antes, así que
# la primera conexión puede fallar y reintentar. En un servidor de competición conviene dejar el
# inicio de sesión automático de ese usuario, o pasar PostgreSQL a demonio del sistema.
if [[ "$MODO_PSQL" == "sesion" ]]; then
    aviso "PostgreSQL pertenece a $USUARIO_SESION y arranca al iniciar SU sesión"
    aviso "en el servidor, deja el inicio de sesión automático de $USUARIO_SESION (Ajustes → Usuarios)"
fi

if [[ "$VERSION_PG" -lt 13 ]]; then
    aviso "versión anterior a la 13: las extensiones las creará el superusuario (ya se hace así)"
fi

# ── 3. Base de datos ──────────────────────────────────────────────────────────────────────────────
#
# Los pasos 3 y 4 necesitan el superusuario. En un servidor ya cerrado con su licencia no se puede
# entrar sin contraseña, y tampoco hace falta: la base, los roles y las extensiones están desde la
# primera vez.

ESCUCHA_PG="?"
if [[ $CERRADO -eq 1 ]]; then
    paso "3/10  Base de datos \"$BD\""
    igual "servidor cerrado con la licencia: ya existe, no se toca"
    paso "4/10  Roles y extensiones"
    igual "servidor cerrado con la licencia: ya están, no se tocan"
else

paso "3/10  Base de datos \"$BD\""

EXISTE_BD="$(psql_super -d postgres -tAc \
    "SELECT 1 FROM pg_database WHERE datname = '$BD';")"

if [[ "$EXISTE_BD" == "1" ]]; then
    igual "ya existe, no se toca"
else
    # Las comillas dobles son imprescindibles: sin ellas PostgreSQL pasa el nombre a minúsculas y la
    # cadena de conexión de la aplicación, que pide "JudoAdministracion", no la encontraría.
    #
    # La ordenación, en castellano siempre y no la que traiga el clúster, que sale del sistema: en
    # uno en inglés la Ñ queda mezclada con la N. Primero la de ICU, que no depende del sistema
    # (PostgreSQL 15 o posterior), y después la de libc. Una que no existe es un error limpio que no
    # crea nada; la última es la de siempre, y si falla es por otra cosa y lo dice. Igual que en Windows.
    CREADA_CON=""
    if psql_super -q -d postgres -c "CREATE DATABASE \"$BD\" ENCODING 'UTF8' LOCALE_PROVIDER icu ICU_LOCALE 'es-ES' TEMPLATE template0;" >/dev/null 2>&1; then
        CREADA_CON="ICU es-ES"
    elif psql_super -q -d postgres -c "CREATE DATABASE \"$BD\" ENCODING 'UTF8' LOCALE 'es_ES.UTF-8' TEMPLATE template0;" >/dev/null 2>&1; then
        CREADA_CON="es_ES.UTF-8 del sistema"
    else
        aviso "no hay ordenación castellana en este PostgreSQL: se crea con la del sistema"
        psql_super -d postgres -c "CREATE DATABASE \"$BD\" ENCODING 'UTF8' TEMPLATE template0;"
        CREADA_CON="la del sistema"
    fi
    bien "creada con codificación UTF8 y ordenación $CREADA_CON"
fi

CODIFICACION="$(psql_super -d postgres -tAc \
    "SELECT pg_encoding_to_char(encoding) FROM pg_database WHERE datname = '$BD';")"
[[ "$CODIFICACION" == "UTF8" ]] || fallo "La base de datos está en $CODIFICACION y debe estar en UTF8."
bien "codificación UTF8"

# La ordenación decide cómo se listan los apellidos. Con "C", los acentuados se van todos al final.
#
# La comparación se hace DENTRO de PostgreSQL y sólo vuelve "ok" o "no": ni la consulta que va ni el
# resultado que viene llevan una sola letra acentuada, así que ninguna conversión de codificación por
# el camino puede hacer que "Ávila" deje de coincidir consigo mismo y salte el aviso con una
# ordenación que en realidad era correcta. Las acentuadas van con escapes U&'\00C1' de SQL, en ASCII.
# Nuria y Ozores pillan la ordenación inglesa, donde Ñuño sale antes que Nuria.
# El guion de Windows hace exactamente esta misma comprobación.
SQL_ORDEN="SELECT CASE WHEN (SELECT string_agg(x, '|' ORDER BY x) FROM (VALUES"
SQL_ORDEN="$SQL_ORDEN (U&'\\00C1vila'),('Alicante'),('Zamora'),(U&'\\00D1u\\00F1o'),('Nuria'),('Ozores')) t(x)) ="
SQL_ORDEN="$SQL_ORDEN U&'Alicante|\\00C1vila|Nuria|\\00D1u\\00F1o|Ozores|Zamora' THEN 'ok' ELSE 'no' END;"

if [[ "$(psql_super -d "$BD" -tAc "$SQL_ORDEN")" == "ok" ]]; then
    bien "ordenación correcta para castellano"
else
    INTERCALACION="$(psql_super -d postgres -tAc \
        "SELECT datcollate FROM pg_database WHERE datname = '$BD';")"
    aviso "ordenación dudosa: la base está creada con la intercalación $INTERCALACION"
    aviso "los listados saldrán con los acentos fuera de sitio (guía §3.2)"
fi

# ── 4. Roles y extensiones ────────────────────────────────────────────────────────────────────────

paso "4/10  Roles y extensiones"

YA_HABIA_ROLES="$(psql_super -d postgres -tAc \
    "SELECT count(*) FROM pg_roles WHERE rolname IN ('judo_owner','judo_api');")"

# Roles y permisos, sin contraseñas (rotar_claves=off): las de la licencia van justo después.
psql_super -q -d "$BD" -v rotar_claves=off -v bd="$BD" -f "$SQL_ROLES"
if [[ "$YA_HABIA_ROLES" == "2" ]]; then
    bien "judo_owner y judo_api ya existían: permisos repuestos"
else
    bien "judo_owner y judo_api creados"
fi

# Y sus contraseñas, las de la licencia (las de judo_owner y judo_api; la del superusuario va con el
# cierre del final). Ya, y no al final: en Linux PostgreSQL pide contraseña por TCP de fábrica, y el
# paso 7 entra así con judo_owner.
printf '%s\n' "$SQL_CONTRASENAS" | psql_super -q -d postgres -v ON_ERROR_STOP=1 -f - >/dev/null \
    || fallo "No he podido poner a los roles las contraseñas de la licencia."
bien "contraseñas de la licencia puestas (sin pasar por este guion)"

# Objetos que ya estaban ahí y no son de judo_owner.
#
# Pasa siempre que se reutiliza una base de datos de desarrollo: las tablas las creó la cuenta
# personal, y aunque el paso 3 ponga la BASE a nombre de judo_owner, los objetos de dentro siguen
# siendo del otro. El primer arranque del paso 7 se cae entonces con un error que no dice de dónde
# viene:
#
#     SqlState: 42501   MessageText: must be owner of table paises
#
# Reasignarlos NO toca los datos, sólo quién consta como dueño. Y se hace objeto a objeto y no con
# REASSIGN OWNED, que además de la base actual arrastra los objetos COMPARTIDOS del clúster: si la
# cuenta personal es superusuario, se llevaría por delante la propiedad de postgres, template0 y
# template1.
AJENOS="$(psql_super -d "$BD" -tAc "
    SELECT count(*) FROM (
        SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
         WHERE n.nspname = 'public' AND c.relkind IN ('r','p','S','v','m','f')
           AND c.relowner <> 'judo_owner'::regrole
        UNION ALL
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
         WHERE n.nspname = 'public' AND p.proowner <> 'judo_owner'::regrole
    ) t;")"

if [[ "${AJENOS:-0}" -gt 0 ]]; then
    psql_super -q -d "$BD" <<'SQL'
BEGIN;
ALTER SCHEMA public OWNER TO judo_owner;

DO $$
DECLARE r record;
BEGIN
    -- Tablas y vistas primero: las secuencias de columnas serial cambian de dueño con su tabla y
    -- no se pueden cambiar por separado ("cannot change owner of sequence ... is linked to table").
    FOR r IN SELECT c.oid::regclass AS obj, c.relkind AS k
             FROM pg_class c JOIN pg_namespace ns ON ns.oid = c.relnamespace
             WHERE ns.nspname = 'public' AND c.relowner <> 'judo_owner'::regrole
               AND c.relkind IN ('r','p','v','m','f')
    LOOP
        EXECUTE format(CASE r.k
            WHEN 'v' THEN 'ALTER VIEW %s OWNER TO judo_owner'
            WHEN 'm' THEN 'ALTER MATERIALIZED VIEW %s OWNER TO judo_owner'
            ELSE            'ALTER TABLE %s OWNER TO judo_owner' END, r.obj);
    END LOOP;

    -- Y ahora las secuencias que hayan quedado sueltas, sin tabla que las arrastre.
    FOR r IN SELECT c.oid::regclass AS obj
             FROM pg_class c JOIN pg_namespace ns ON ns.oid = c.relnamespace
             WHERE ns.nspname = 'public' AND c.relkind = 'S'
               AND c.relowner <> 'judo_owner'::regrole
               AND NOT EXISTS (SELECT 1 FROM pg_depend d
                               WHERE d.objid = c.oid AND d.deptype IN ('a','i'))
    LOOP
        EXECUTE format('ALTER SEQUENCE %s OWNER TO judo_owner', r.obj);
    END LOOP;

    FOR r IN SELECT p.oid::regprocedure AS obj, p.prokind AS k
             FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
             WHERE ns.nspname = 'public' AND p.proowner <> 'judo_owner'::regrole
    LOOP
        EXECUTE format(CASE r.k
            WHEN 'p' THEN 'ALTER PROCEDURE %s OWNER TO judo_owner'
            WHEN 'a' THEN 'ALTER AGGREGATE %s OWNER TO judo_owner'
            ELSE            'ALTER FUNCTION %s OWNER TO judo_owner' END, r.obj);
    END LOOP;
END $$;
COMMIT;
SQL
    bien "$AJENOS objetos que eran de otra cuenta pasan a judo_owner (los datos no se tocan)"
else
    bien "todo el esquema es de judo_owner"
fi

EXTENSIONES="$(psql_super -d "$BD" -tAc \
    "SELECT string_agg(extname, ', ' ORDER BY extname) FROM pg_extension WHERE extname IN ('unaccent','pgcrypto');")"
[[ "$EXTENSIONES" == "pgcrypto, unaccent" ]] || fallo "Faltan extensiones ($EXTENSIONES).
     En Linux suele ser que falta el paquete postgresql-contrib (guía §3.1)."
bien "extensiones unaccent y pgcrypto instaladas"

# Se mira ahora, que todavía se puede entrar; se comprueba en el paso 9.
ESCUCHA_PG="$(psql_super -d postgres -tAc 'SHOW listen_addresses;' 2>/dev/null || echo '?')"
fi

# ── 5. Certificado HTTPS ──────────────────────────────────────────────────────────────────────────

paso "5/10  Certificado HTTPS"

if [[ $REGENERAR_CERTIFICADO -eq 1 && $CONSERVAR_CONFIG -eq 1 ]]; then
    fallo "--regenerar-certificado cambia la contraseña del .pfx, y la configuración existente
     se quedaría con la vieja. Añade --forzar-configuracion para reescribir las dos cosas
     (ojo: eso cierra las sesiones abiertas), o pasa --clave-pfx con la contraseña actual."
fi

if [[ -f "$PFX" && $REGENERAR_CERTIFICADO -eq 0 ]]; then
    igual "$(basename "$PFX") ya existe, no se regenera (--regenerar-certificado para rehacerlo)"
    if [[ -z "$CLAVE_PFX" ]]; then
        # La contraseña del .pfx existente no se puede deducir; sin ella no se puede reescribir la
        # configuración, así que se conserva la que ya hubiera.
        aviso "no conozco su contraseña: la configuración conservará la que ya tenga"
    fi
else
    [[ -n "$CLAVE_PFX" ]] || CLAVE_PFX="$(generar_clave)"

    TEMPORAL="$(mktemp -d)"
    # Todos los nombres por los que se puede llegar al servidor. Si falta uno, el cliente que use
    # ese nombre rechaza la conexión: judo-server para los puestos, localhost para el anfitrión.
    cat > "$TEMPORAL/san.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions    = ext
prompt             = no
[dn]
CN = $NOMBRE_SERVIDOR
[ext]
subjectAltName   = DNS:$NOMBRE_SERVIDOR, DNS:localhost, IP:$IP_SERVIDOR, IP:127.0.0.1
basicConstraints = critical, CA:FALSE
keyUsage         = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
CNF

    openssl req -x509 -newkey rsa:2048 -sha256 -days 1825 -nodes \
        -keyout "$TEMPORAL/servidor.key" -out "$TEMPORAL/servidor.crt" \
        -config "$TEMPORAL/san.cnf" 2>/dev/null

    openssl pkcs12 -export -out "$TEMPORAL/servidor.pfx" \
        -inkey "$TEMPORAL/servidor.key" -in "$TEMPORAL/servidor.crt" \
        -passout pass:"$CLAVE_PFX" 2>/dev/null

    escribir "$KEY" < "$TEMPORAL/servidor.key"
    escribir "$CRT" < "$TEMPORAL/servidor.crt"
    escribir "$PFX" < "$TEMPORAL/servidor.pfx"
    # La clave privada y el .pfx no los debe leer nadie más que el servicio.
    permisos 600 "$KEY" "$PFX"
    permisos 644 "$CRT"
    rm -rf "$TEMPORAL"

    bien "certificado emitido para $NOMBRE_SERVIDOR, localhost, $IP_SERVIDOR y 127.0.0.1"
    bien "válido 5 años"
fi

# Este equipo confía en su propio certificado salvo que se diga lo contrario. Hace falta siempre que
# aquí vaya a correr también la aplicación de escritorio —el caso normal, el anfitrión—, y no
# estorba cuando no: es un certificado emitido en esta misma máquina hace un momento.
#
# Y ninguna de las tres ramas puede tumbar la instalación, que es lo importante de este bloque.
#
# En macOS, meter un certificado en el llavero del SISTEMA es una operación autorizada: aunque el
# guion vaya con sudo, el sistema abre su propio diálogo pidiendo la contraseña de administrador.
# Cancelarlo —o que el diálogo no llegue a aparecer, por ejemplo por SSH— devuelve error, y con
# set -e eso paraba el guion AQUÍ, en el paso 5. Justo antes del 6, que es el que escribe
# appsettings.Local.json con la contraseña de la base de datos y la clave de firma de tokens: el
# servidor se quedaba sin su archivo de claves por no haber podido tocar el llavero, que son dos
# cosas que no tienen nada que ver.
#
# Así que aquí se avisa y se sigue. Lo que se pierde si esto no sale es una sola cosa, y está dicha:
# la aplicación de escritorio DE ESTE equipo no se fiará del certificado. Los puestos no dependen de
# esto —ellos instalan el .crt con preparar-puesto— y el servicio arranca igual.
# Meter el certificado en el llavero del sistema de macOS pide DOS cosas a la vez, y ahí está todo
# el problema:
#
#   · Permisos de root, porque /Library/Keychains/System.keychain es un archivo del sistema y hay
#     que escribir en él. Sin ellos: «SecCertificateAddToKeychain: Write permissions error», y ahí
#     no hay diálogo que valga: no pregunta, falla.
#   · Una sesión gráfica, porque marcarlo como DE CONFIANZA es una operación autorizada y el sistema
#     la pregunta con su propio diálogo, que tiene que poder dibujarse en algún sitio. Sin ella:
#     «SecTrustSettingsSetTrustSettings: the authorization was denied since no user interaction was
#     possible».
#
# Con sudo desde una terminal se tienen las dos y funciona. Lanzado desde la aplicación se es root
# pero sin sesión, y falla lo segundo. Bajando a la sesión del usuario con sudo -u se tiene sesión
# pero se deja de ser root, y entonces falla lo PRIMERO — que es lo que pasaba al cambiar una cosa
# por la otra.
#
# «launchctl asuser» es lo que pone la sesión sin quitar los permisos: adopta el contexto del
# usuario conservando las credenciales de quien llama. Por eso aquí NO lleva el «sudo -u» que sí
# lleva en_sesion, que existe para brew, y brew necesita justo lo contrario.
confiar_en_certificado() {
    if [[ "$SISTEMA" == "Darwin" ]]; then
        local orden=(security add-trusted-cert -d -r trustRoot
                     -k /Library/Keychains/System.keychain "$CRT")

        # Si va a hacer falta sudo, que pida la contraseña AQUÍ. Dentro de con_limite la orden va a
        # segundo plano, y un proceso en segundo plano que intenta leer del terminal se queda
        # parado (SIGTTIN) hasta que se agote el plazo: noventa segundos de nada.
        [[ $SOY_ROOT -eq 1 ]] || sudo -v 2>/dev/null || true

        if [[ $SOY_ROOT -eq 1 && "$USUARIO_SESION" != "root" ]]; then
            con_limite 90 launchctl asuser "$(id -u "$USUARIO_SESION")" "${orden[@]}" && return 0
            aviso "por la sesión de $USUARIO_SESION no ha podido ser; lo intento directamente"
        fi

        # Y con plazo también: si el diálogo no llega a aparecer, "security" no falla, se queda
        # esperando para siempre. Minuto y medio es de sobra para teclear una contraseña.
        con_limite 90 como_admin "${orden[@]}"
        return
    fi

    if [[ -d /usr/local/share/ca-certificates ]]; then
        sudo cp "$CRT" "/usr/local/share/ca-certificates/$NOMBRE_SERVIDOR.crt"
        sudo update-ca-certificates >/dev/null
        return
    fi

    if [[ -d /etc/pki/ca-trust/source/anchors ]]; then
        sudo cp "$CRT" "/etc/pki/ca-trust/source/anchors/$NOMBRE_SERVIDOR.crt"
        sudo update-ca-trust
        return
    fi

    return 2                                        # no sé dónde va en este sistema
}

# Cómo se instala a mano lo que acaba de fallar, para poder copiarlo de la pantalla.
orden_confianza_manual() {
    if [[ "$SISTEMA" == "Darwin" ]]; then
        echo "sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain $CRT"
    else
        echo "ver Documentación/01-Guía-de-Instalación.md, §4.2"
    fi
}

if [[ $SIN_CONFIANZA -eq 1 ]]; then
    aviso "certificado sin instalar como raíz de confianza (--sin-confianza)"
    aviso "si este equipo ejecuta la aplicación, no podrá conectarse a su propio servidor"
else
    [[ "$SISTEMA" == "Darwin" ]] && \
        echo "   el sistema va a pedir la contraseña de administrador para el llavero," \
             "en la sesión de $USUARIO_SESION"

    # Se le permite fallar sin parar nada: ver permitir_fallo.
    permitir_fallo
    confiar_en_certificado
    RESULTADO_CONFIANZA=$?
    volver_a_vigilar

    if [[ $RESULTADO_CONFIANZA -eq 0 ]]; then
        bien "certificado instalado en el almacén de confianza del sistema"
    elif [[ $RESULTADO_CONFIANZA -eq 2 ]]; then
        aviso "no sé dónde instalar certificados en este sistema; hazlo a mano (guía §4.2)"
    elif [[ $RESULTADO_CONFIANZA -eq 124 ]]; then
        aviso "el llavero del sistema no ha contestado en 90 segundos y he dejado de esperarlo"
        aviso "pasa cuando el diálogo de autorización no puede salir (sin sesión gráfica delante)"
        aviso "la instalación SIGUE: esto solo afecta a la aplicación de escritorio de este equipo"
        aviso "para arreglarlo después, desde una terminal de este equipo:"
        aviso "  $(orden_confianza_manual)"
    else
        aviso "no he podido instalarlo en el almacén de confianza (autorización denegada)"
        aviso "la instalación SIGUE: esto solo afecta a la aplicación de escritorio de este equipo"
        aviso "para arreglarlo después:"
        aviso "  $(orden_confianza_manual)"
    fi
fi

# ── 6. Configuración del servicio ─────────────────────────────────────────────────────────────────

paso "6/10  Configuración del servicio"

escribir_configuracion() {                          # escribir_configuracion <usuario> <clave> <inicializar>
    escribir "$CONFIG" <<JSON
{
    "//": [
        "Generado por preparar-servidor.sh.",
        "Configuración REAL de este equipo: contraseña de la base de datos y clave de firma de",
        "tokens. No se sube a git y no la incluye ningún instalador.",
        "Ver Documentación/01-Guía-de-Instalación.md, §3.5."
    ],
    "Servidor": {
        "Url": "https://0.0.0.0:$PUERTO",
        "CertificadoPfx": "$(basename "$PFX")",
        "CertificadoPassword": "$CLAVE_PFX",
        "ConnectionString": "Host=localhost;Port=5432;Database=$BD;Username=$1;Password=$(proteger "$2")",
        "ClaveFirmaTokens": "$CLAVE_TOKENS",
        "HorasValidezToken": 16,
        "IpsAnfitrion": [],
        "InicializarBaseDeDatos": $3
    }
}
JSON
    permisos 600 "$CONFIG"
}

if [[ $CONSERVAR_CONFIG -eq 1 ]]; then
    igual "appsettings.Local.json ya existe, se conserva (--forzar-configuracion para reescribirlo)"

    # Salvo la contraseña de la base, que pasa a ser la de la licencia: un servidor de antes de la
    # 1.0.0.57 tenía otra, y después del cierre solo vale esta.
    #
    # Se lee con leer_archivo (con sudo si hace falta: es de root y 600) y se reescribe por una
    # tubería, sin temporales: el temporal de antes se quedaba en /tmp, con la configuración dentro,
    # cada vez que la escritura fallaba y set -e cortaba el guion antes de su rm.
    TEXTO_CONFIG="$(leer_archivo "$CONFIG")" \
        || fallo "No puedo leer $CONFIG para ponerle la contraseña de la licencia.
     Lanza el guion con sudo."
    PATRON_API='"ConnectionString"[^"]*"[^"]*Username=judo_api;'
    if [[ "$TEXTO_CONFIG" =~ $PATRON_API ]]; then
        printf '%s\n' "$TEXTO_CONFIG" \
            | sed "s|\(\"ConnectionString\"[^\"]*\"[^\"]*Password=\)[^\"]*|\1$CLAVE_API|" \
            | escribir "$CONFIG"
        permisos 600 "$CONFIG"
        bien "contraseña de la base de datos tomada de la licencia"
    else
        aviso "la configuración existente no usa judo_api; relanza con --forzar-configuracion"
    fi
    TEXTO_CONFIG=""
    aviso "la clave de firma de tokens NO se toca: cambiarla cerraría todas las sesiones abiertas"
else
    if [[ -z "${CLAVE_PFX:-}" ]]; then
        fallo "No puedo escribir la configuración sin la contraseña del certificado.
     Usa --clave-pfx <contraseña> o --regenerar-certificado."
    fi
    # Larga y estable: si cambia entre reinicios, todas las sesiones abiertas dejan de valer y hay
    # que volver a entrar en los cinco puestos. Por eso, si se ha podido recuperar de una
    # configuración a medias, se reutiliza en vez de generar otra.
    [[ -n "$CLAVE_TOKENS" ]] || CLAVE_TOKENS="$(openssl rand -base64 48 | tr -d '\n')"

    if [[ $CERRADO -eq 1 ]]; then
        # En un servidor ya cerrado el paso 7 no se ejecuta —el esquema ya está, y el superusuario no
        # se puede usar—, así que no habría nadie que pasara después la configuración de judo_owner
        # a judo_api: el servicio se quedaría para siempre con el rol que puede alterar el esquema y
        # la inicialización puesta. Se escribe directamente la definitiva. La contraseña de judo_api
        # es la de la licencia, que es la que tiene el rol: el binario acaba de confirmar que el
        # servidor está cerrado con ESTA licencia.
        escribir_configuracion judo_api "$CLAVE_API" false
        bien "escrita con el rol judo_api, sin inicialización (servidor ya cerrado: el esquema ya está)"
    else
        escribir_configuracion judo_owner "$CLAVE_OWNER" true
        bien "escrita con el rol judo_owner, para crear el esquema en el primer arranque"
    fi
fi

# La carpeta de imágenes que se puede tocar en este equipo: el logo de la federación, el pie de
# patrocinadores de los informes y las banderas de clubes, comunidades y países. La aplicación la
# siembra sola con lo que trae dentro la primera vez que genera un informe, pero solo puede hacerlo si
# existe y puede escribir en ella: el servicio corre como un usuario normal y /opt es de root.
#
# Va FUERA de la carpeta del servicio a propósito. Al actualizar, esa se sustituye entera por la
# versión nueva (ver Services/Actualizacion/ActualizadorApi), y con las imágenes dentro se llevaría por
# delante el logo que haya puesto la federación.
if [[ -d "$CARPETA_ASSETS" ]]; then
    igual "la carpeta de imágenes ya existe: $CARPETA_ASSETS"
else
    if sudo mkdir -p "$CARPETA_ASSETS" 2>/dev/null; then
        sudo chown "${SUDO_USER:-$(id -un)}" "$CARPETA_ASSETS"
        bien "creada la carpeta de imágenes: $CARPETA_ASSETS"
        bien "  ahí se dejan logo.png y sponsors.png para cambiarlos sin reinstalar nada"
    else
        # No es motivo para parar la instalación: sin carpeta, los informes usan las imágenes que la
        # aplicación lleva dentro, que es como se ha comportado siempre.
        aviso "no he podido crear $CARPETA_ASSETS; los informes usarán las imágenes de fábrica"
    fi
fi

# Libera el puerto SI lo que lo ocupa es el servicio de esta aplicación, y devuelve error si no.
#
# Antes, encontrarse el puerto ocupado paraba la instalación y mandaba al técnico a teclear un
# bootout. Eso ya era incómodo en una terminal; lanzado desde la pantalla de instalación de la
# aplicación es directamente un callejón sin salida, porque no hay terminal donde teclear nada. Y el
# caso que se da de verdad no es un programa ajeno: es el es.judo.api de este mismo equipo, que se
# quedó cargado en launchd de una instalación anterior. Ése es nuestro y lo paramos nosotros.
#
# Lo que NO se toca es lo que no sea nuestro: si en el 8443 hay otra cosa, se dice y se para aquí.
liberar_puerto_propio() {
    local pids pid duenio orden

    if [[ "$SISTEMA" == "Darwin" ]]; then
        hacer_callado_siempre como_root launchctl bootout system/es.judo.api || true
    elif command -v systemctl >/dev/null; then
        hacer_callado_siempre como_root systemctl stop judo-api || true
    fi

    # Y lo que quede suelto: la API se puede haber lanzado desde el botón de la aplicación, o
    # haberla dejado atrás el paso 7 de una instalación anterior que no llegó al final. Entonces no
    # es un servicio del sistema sino un proceso normal, y de nadie.
    pids="$(quien_escucha)"

    for pid in $pids; do
        # comm= da la ruta del ejecutable y args= la línea de órdenes entera. Se miran las dos: la
        # API es un ejecutable propio y basta con la primera, pero si algún día se lanzara como
        # "dotnet JudoAdministracion.Api.dll", comm= diría "dotnet" y sólo args= lo delataría.
        duenio="$(ps -p "$pid" -o comm= 2>/dev/null || true)"
        orden="$(ps -p "$pid" -o args= 2>/dev/null || true)"

        if [[ "$duenio" == *JudoAdministracion* || "$orden" == *JudoAdministracion* ]]; then
            matar_de_verdad "$pid" || true
        else
            aviso "el puerto lo tiene ${duenio:-un proceso desconocido} (pid $pid), que no es de esta aplicación"
        fi
    done

    # launchd tarda un momento en soltar el socket después del bootout, y un proceso al que se le
    # acaba de mandar un TERM tarda otro en cerrarlo. Preguntar en el acto diría que sigue ocupado.
    local intento
    for intento in $(seq 1 10); do
        [[ -z "$(quien_escucha)" ]] && return 0
        sleep 1
    done

    return 1
}

# ── 7. Esquema, datos básicos y disparadores ───────────────────────────────────────────────────────

paso "7/10  Esquema y datos básicos"

if [[ $SIN_ESQUEMA -eq 1 ]]; then
    aviso "omitido por --sin-esquema"
elif [[ $CERRADO -eq 1 ]]; then
    igual "servidor cerrado con la licencia: el esquema ya está"
elif [[ $CONSERVAR_CONFIG -eq 1 ]]; then
    igual "se conserva la configuración existente: no se relanza la inicialización"
    aviso "si esta es una actualización con cambios de esquema, sigue la guía §7"
else
    # Si algo ocupa ya el puerto, el servicio que vamos a lanzar no podrá escuchar y la espera de
    # abajo acabaría en un "no llegó a responder" que no dice cuál es el problema. El caso típico es
    # tener el servicio ya instalado y en marcha de una ejecución anterior.
    if command -v lsof >/dev/null && [[ -n "$(quien_escucha)" ]]; then
        aviso "el puerto $PUERTO está ocupado; compruebo si es el servicio de esta aplicación"

        if liberar_puerto_propio; then
            bien "era el servicio de esta aplicación, de una instalación anterior: parado"
        else
            fallo "Hay algo escuchando en el puerto $PUERTO que no es el servicio de esta
     aplicación, o no he conseguido pararlo. Míralo con:
       macOS  → sudo lsof -nP -iTCP:$PUERTO -sTCP:LISTEN
       Linux  → sudo ss -lptn 'sport = :$PUERTO'
     Y párala antes de volver a lanzar esto:
       Linux  → sudo systemctl stop judo-api
       macOS  → sudo launchctl bootout system/es.judo.api
     Y si es un proceso lanzado a mano:
       pkill -f JudoAdministracion.Api"
        fi
    fi

    TABLAS_ANTES="$(psql_super -d "$BD" -tAc \
        "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public';")"

    # El primer arranque es el que crea las tablas, las funciones de sorteo y propagación, los
    # disparadores de tiempo real y siembra los datos básicos. Se lanza aquí, se espera a que
    # responda y se para: así el técnico no tiene que hacer el baile a mano.
    echo "   arrancando el servicio para inicializar (puede tardar unos segundos)…"
    REGISTRO="$(mktemp)"

    # Con la ruta absoluta y exec: absoluta para que pkill -f lo encuentre después, y exec para que
    # $! sea el proceso del servicio y no el del subshell que lo lanza.
    if [[ $NECESITA_ROOT -eq 1 ]]; then
        sudo bash -c "cd '$DIR_SERVICIO' && exec '$BINARIO'" > "$REGISTRO" 2>&1 &
    else
        ( cd "$DIR_SERVICIO" && exec "$BINARIO" ) > "$REGISTRO" 2>&1 &
    fi
    PID_LANZADO=$!

    # Si el guion aborta a partir de aquí, el servicio no debe quedarse suelto en segundo plano.
    # El TERM solo no basta, y es exactamente aquí donde nace el proceso del que luego no hay
    # manera de deshacerse: si este guion se para a partir de esta línea y la API se queda
    # ignorando el TERM, lo que queda es un JudoAdministracion.Api de root, sin launchd detrás,
    # ocupando el 8443 hasta que alguien lo mate con un -9 — y la instalación siguiente no puede
    # ni empezar el paso 7.
    detener_inicializacion() {
        como_root pkill -f "$BINARIO" 2>/dev/null || true
        matar_de_verdad "$PID_LANZADO" $(quien_escucha) >/dev/null 2>&1 || true
        wait "$PID_LANZADO" 2>/dev/null || true
    }
    trap detener_inicializacion EXIT

    LISTO=0
    for _ in $(seq 1 40); do
        if curl -sf --cacert "$CRT" "https://localhost:$PUERTO/api/estado" >/dev/null 2>&1; then
            LISTO=1; break
        fi
        # Si el proceso ya ha muerto, no tiene sentido seguir esperando.
        kill -0 "$PID_LANZADO" 2>/dev/null || break
        sleep 1
    done

    detener_inicializacion
    trap - EXIT

    if [[ $LISTO -eq 0 ]]; then
        echo
        echo "${ROJO}El servicio no llegó a responder. Sus últimas líneas:${FIN}"
        tail -20 "$REGISTRO" >&2
        rm -f "$REGISTRO"
        fallo "Inicialización fallida. Los fallos frecuentes están en la guía §10."
    fi
    rm -f "$REGISTRO"

    TABLAS="$(psql_super -d "$BD" -tAc \
        "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public';")"
    PAISES="$(psql_super -d "$BD" -tAc "SELECT count(*) FROM paises;")"
    USUARIOS="$(psql_super -d "$BD" -tAc "SELECT count(*) FROM usuarios;")"

    [[ "$TABLAS" -ge 14 ]] || fallo "Solo hay $TABLAS tablas; se esperaban 14 o más."
    [[ "$PAISES" -gt 0  ]] || fallo "La siembra de datos básicos no ha dejado países."

    if [[ "$TABLAS_ANTES" -eq 0 ]]; then
        bien "esquema creado: $TABLAS tablas, $PAISES países, $USUARIOS usuario(s)"
    else
        bien "esquema comprobado: $TABLAS tablas, $PAISES países, $USUARIOS usuario(s)"
    fi

    # Y ahora la configuración definitiva: el rol que solo lee y escribe datos, sin inicialización.
    # Los dos cambios van juntos; con judo_api e inicialización activada, el arranque falla con
    # permiso denegado (guía §3.6).
    escribir_configuracion judo_api "$CLAVE_API" false
    bien "configuración cambiada al rol judo_api, sin inicialización"

    # Que judo_api sea capaz de leer y NO de tocar el esquema es la comprobación que justifica los
    # dos roles; si esto no se cumple, algo se ha concedido de más.
    #
    # Con SET ROLE desde el superusuario y no entrando como judo_api: su contraseña viene en la
    # licencia y este guion no la conoce. Lo que se comprueba son los permisos, y SET ROLE pasa a
    # tener exactamente los de judo_api.
    if psql_super -d "$BD" -v ON_ERROR_STOP=1 \
         -tAc "SET ROLE judo_api; SELECT count(*) FROM eventos;" >/dev/null 2>&1; then
        bien "judo_api puede leer los datos"
    else
        fallo "judo_api no puede leer. Revisa el paso 4."
    fi

    if psql_super -d "$BD" -v ON_ERROR_STOP=1 \
         -c "SET ROLE judo_api; CREATE TABLE comprobacion_permisos (x int);" >/dev/null 2>&1; then
        psql_super -d "$BD" -c "DROP TABLE IF EXISTS comprobacion_permisos;" >/dev/null 2>&1 || true
        aviso "judo_api PUEDE crear tablas y no debería. Revisa los permisos del paso 4."
    else
        bien "judo_api no puede alterar el esquema (correcto)"
    fi
fi

# ── El cierre de PostgreSQL ───────────────────────────────────────────────────────────────────────
#
# Lo último que toca la base de datos, y a propósito: a partir de aquí ya no se entra sin contraseña,
# tampoco este guion. Fija las contraseñas de la licencia (verificadores SCRAM) a los superusuarios,
# judo_owner y judo_api, y deja pg_hba.conf con tres líneas: desde este equipo y con contraseña. La
# original queda al lado, para --deshacer (ver CierrePostgres).
#
# En UNA transacción (-1): si algo falla a mitad, no se queda nada a medias —ni las contraseñas
# cambiadas con pg_hba.conf todavía abierto, ni pg_hba.conf cerrado con contraseñas que no son las de
# la licencia—. -X para que un ~/.psqlrc de quien sea no se meta por medio.
if [[ $CERRADO -eq 0 ]]; then
    if printf '%s\n' "$SQL_CIERRE" | psql_super -X -q -1 -d postgres -v ON_ERROR_STOP=1 -f - >/dev/null; then
        CERRADO=1
        bien "PostgreSQL cerrado con la licencia: solo se entra con contraseña y desde este equipo"
    else
        fallo "No he podido cerrar PostgreSQL con la licencia. Lo que se ha hecho hasta aquí vale:
     arregla lo que diga arriba y vuelve a lanzar el guion."
    fi
fi

# ── 8. La aplicación de escritorio de este equipo ─────────────────────────────────────────────────
#
# Lo normal es que el equipo servidor ejecute también la aplicación: es el ANFITRIÓN, el único desde
# el que se pueden activar eventos (guía §5). Ese papel no se declara en ninguna parte: se lo gana
# conectándose por localhost, así que todo lo que hace falta es que su appsettings.Local.json apunte
# ahí. Escribirlo aquí es lo que evita el paso manual que antes había que recordar.

paso "8/10  Aplicación de escritorio de este equipo"

buscar_aplicacion() {
    [[ -n "$DIR_APP" ]] && return 0
    local candidata
    for candidata in \
        "/Applications/JudoAdministracion.app/Contents/MacOS" \
        "/opt/judoadministracion" \
        "$HOGAR/Applications/JudoAdministracion.app/Contents/MacOS"
    do
        if [[ -x "$candidata/JudoAdministracion" ]]; then DIR_APP="$candidata"; return 0; fi
    done
    return 1
}

CONFIG_APP=""
if [[ $SIN_APLICACION -eq 1 ]]; then
    aviso "omitido por --sin-aplicacion"
elif ! buscar_aplicacion; then
    aviso "la aplicación de escritorio no está instalada en este equipo"
    aviso "si va a estarlo, instálala (guía §4.1) y vuelve a lanzar este guion: se configurará sola"
elif [[ -z "$CLAVE_API" ]]; then
    aviso "no conozco la contraseña de judo_api, así que no puedo escribir su configuración"
    aviso "vuelve a lanzar el guion sobre este mismo servidor y la recuperará de $CONFIG"
else
    CONFIG_APP="$DIR_APP/appsettings.Local.json"

    # Cifrada aquí sí o sí importa: este archivo queda de solo lectura para la aplicación (ver abajo),
    # así que ella no podrá cifrarlo por su cuenta como hace el servicio con el suyo.
    CLAVE_API_APP="$(proteger "$CLAVE_API")"
    [[ "$CLAVE_API_APP" == cifrado:* ]] \
        || aviso "no he podido cifrar la contraseña de judo_api: queda en claro en $CONFIG_APP"

    # ApiBaseUrl con localhost y no con el nombre del servidor: es exactamente lo que le identifica
    # como anfitrión. Y la cadena de conexión va con judo_api, el mismo rol con el que corre el
    # servicio: las pantallas que todavía no han pasado por la API solo hacen consultas y altas, y
    # ninguna toca el esquema, así que no hay motivo para darle judo_owner a un programa de escritorio.
    escribir "$CONFIG_APP" <<JSON
{
    "//": [
        "Generado por preparar-servidor.sh.",
        "Este equipo es el SERVIDOR y a la vez el ANFITRIÓN de la competición.",
        "",
        "ApiBaseUrl con localhost, y no con ${NOMBRE_SERVIDOR}, es lo que le identifica como anfitrión",
        "y le habilita las operaciones que afectan a toda la red, como activar un evento.",
        "",
        "ConnectionString: la usan las pantallas que todavía no han pasado por la API. Va con el rol",
        "judo_api, el mismo con el que corre el servicio. En los puestos de la red va vacía.",
        "",
        "Ver Documentación/01-Guía-de-Instalación.md, §5."
    ],
    "ApiBaseUrl": "https://localhost:$PUERTO",
    "ConnectionString": "Host=localhost;Port=5432;Database=$BD;Username=judo_api;Password=$CLAVE_API_APP",
    "RutaApi": "$DIR_SERVICIO"
}
JSON
    # Legible por la aplicación —que corre con la cuenta de quien la abre— pero no escribible por
    # ella: la configuración de un equipo de competición no debe poder cambiarla quien lo usa.
    permisos 644 "$CONFIG_APP"
    bien "configurada como anfitrión en $DIR_APP"
    bien "apunta a https://localhost:$PUERTO, con acceso directo a la base de datos"
fi

# ── 9. Red de este equipo ─────────────────────────────────────────────────────────────────────────

paso "9/10  Nombre del servidor y cortafuegos"

poner_hosts() {
    if grep -q "$MARCA_HOSTS" "$HOSTS" 2>/dev/null; then
        igual "la línea de $NOMBRE_SERVIDOR ya está en $HOSTS"
        return
    fi
    printf '%s\t%s\t%s\n' "$IP_SERVIDOR" "$NOMBRE_SERVIDOR" "$MARCA_HOSTS" | sudo tee -a "$HOSTS" >/dev/null
    bien "$NOMBRE_SERVIDOR → $IP_SERVIDOR en $HOSTS"
}

# El cortafuegos solo se toca si ya hay uno activo. Activar uno que estaba apagado cambiaría el
# comportamiento del equipo mucho más allá de esta aplicación, y no es lo que nadie espera de un
# guion de instalación.
configurar_cortafuegos() {
    if command -v ufw >/dev/null && sudo ufw status 2>/dev/null | grep -q '^Status: active'; then
        sudo ufw allow proto tcp from "$SUBRED" to any port "$PUERTO" >/dev/null
        # PostgreSQL solo se usa desde el propio servidor. Un DENY explícito para que quede escrito,
        # aunque de fábrica ya escuche solo en localhost.
        sudo ufw deny 5432/tcp >/dev/null
        sudo ufw allow proto tcp from "$SUBRED_ENTRENADORES" to any port "$PUERTO_ENTRENADORES" >/dev/null
        # El DNS del servicio de entrenadores, para entrar por nombre (Servidor:NombreEntrenadores).
        sudo ufw allow proto udp from "$SUBRED_ENTRENADORES" to any port 53 >/dev/null
        # La web de pesaje, por la red de la competición.
        sudo ufw allow proto tcp from "$SUBRED" to any port "$PUERTO_PESAJE" >/dev/null
        bien "ufw: $PUERTO/tcp y $PUERTO_PESAJE/tcp (pesaje) abiertos a $SUBRED, $PUERTO_ENTRENADORES/tcp y 53/udp a $SUBRED_ENTRENADORES (entrenadores), 5432/tcp cerrado"
        return
    fi

    if command -v firewall-cmd >/dev/null && sudo firewall-cmd --state >/dev/null 2>&1; then
        sudo firewall-cmd --permanent --add-rich-rule \
            "rule family=ipv4 source address=$SUBRED port port=$PUERTO protocol=tcp accept" >/dev/null
        sudo firewall-cmd --permanent --add-rich-rule \
            "rule family=ipv4 port port=5432 protocol=tcp drop" >/dev/null
        sudo firewall-cmd --permanent --add-rich-rule \
            "rule family=ipv4 source address=$SUBRED_ENTRENADORES port port=$PUERTO_ENTRENADORES protocol=tcp accept" >/dev/null
        sudo firewall-cmd --permanent --add-rich-rule \
            "rule family=ipv4 source address=$SUBRED_ENTRENADORES port port=53 protocol=udp accept" >/dev/null
        sudo firewall-cmd --permanent --add-rich-rule \
            "rule family=ipv4 source address=$SUBRED port port=$PUERTO_PESAJE protocol=tcp accept" >/dev/null
        sudo firewall-cmd --reload >/dev/null
        bien "firewalld: $PUERTO/tcp y $PUERTO_PESAJE/tcp (pesaje) abiertos a $SUBRED, $PUERTO_ENTRENADORES/tcp y 53/udp a $SUBRED_ENTRENADORES (entrenadores), 5432/tcp cerrado"
        return
    fi

    if [[ "$SISTEMA" == "Darwin" ]]; then
        # El cortafuegos de macOS filtra por aplicación y no por puerto, así que no hay regla que
        # poner. Lo que importa —que PostgreSQL no salga a la red— se comprueba aquí abajo.
        igual "macOS filtra por aplicación, no por puerto: no hay regla que añadir"
        return
    fi

    igual "no hay ningún cortafuegos activo en este equipo"
}

if [[ $SIN_HOSTS -eq 1 ]]; then
    igual "archivo hosts sin tocar (--sin-hosts)"
else
    poner_hosts
fi

if [[ $SIN_CORTAFUEGOS -eq 1 ]]; then
    igual "cortafuegos sin tocar (--sin-cortafuegos)"
else
    configurar_cortafuegos
fi

# Que PostgreSQL no escuche en la red es la mitad importante del asunto, y no depende del
# cortafuegos sino de listen_addresses. De fábrica está bien; se comprueba porque una instalación
# heredada puede venir abierta.
if [[ "$ESCUCHA_PG" == "?" ]]; then
    igual "listen_addresses no se ha podido mirar (servidor cerrado); se comprobó al instalar"
elif [[ "$ESCUCHA_PG" == "localhost" || "$ESCUCHA_PG" == "127.0.0.1" ]]; then
    bien "PostgreSQL escucha solo en local"
else
    aviso "PostgreSQL escucha en \"$ESCUCHA_PG\" y debería hacerlo solo en local (doc 02, §3.4)"
fi

# ── 10. Servicio del sistema y comprobación ───────────────────────────────────────────────────────

paso "10/10  Arranque automático"

instalar_systemd() {
    local usuario="${SUDO_USER:-$(id -un)}"
    sudo tee /etc/systemd/system/judo-api.service >/dev/null <<UNIDAD
[Unit]
Description=API de JudoAdministración
After=network-online.target postgresql.service
Wants=network-online.target

[Service]
Type=simple
User=$usuario
WorkingDirectory=$DIR_SERVICIO
ExecStart=$BINARIO
# Si el proceso se cae en mitad de una competición, vuelve solo en cinco segundos y los puestos se
# reconectan sin que nadie tenga que darse cuenta.
Restart=always
RestartSec=5
NoNewPrivileges=true
PrivateTmp=true
# El servicio de entrenadores, que arranca la API como hijo suyo, escucha en el puerto 80, y en Linux
# un usuario normal no puede abrir un puerto por debajo del 1024. Este permiso, y solo este, lo hereda
# el hijo (ver Api/Entrenadores/SupervisorEntrenadores).
AmbientCapabilities=CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
UNIDAD
    sudo systemctl daemon-reload
    sudo systemctl enable --now judo-api
}

instalar_launchd() {
    sudo tee /Library/LaunchDaemons/es.judo.api.plist >/dev/null <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>es.judo.api</string>
    <key>ProgramArguments</key>
    <array><string>$BINARIO</string></array>
    <!-- El servicio busca el certificado y su configuración por ruta relativa: sin esto arrancaría
         en / y no encontraría ninguno de los dos. -->
    <key>WorkingDirectory</key><string>$DIR_SERVICIO</string>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>StandardOutPath</key><string>/var/log/judo-api.log</string>
    <key>StandardErrorPath</key><string>/var/log/judo-api.error.log</string>
</dict>
</plist>
PLIST
    sudo chown root:wheel /Library/LaunchDaemons/es.judo.api.plist
    sudo launchctl bootout system/es.judo.api 2>/dev/null || true
    sudo launchctl bootstrap system /Library/LaunchDaemons/es.judo.api.plist
}

# Igual que la confianza del certificado: dejar el arranque automático puesto es lo último que hace
# el guion, y si el sistema lo rechaza no tiene sentido tirar por tierra los nueve pasos anteriores.
# El servidor funciona sin esto —la propia aplicación tiene un botón para arrancar el servicio—, así
# que se avisa, se dice cómo hacerlo a mano y se sigue hasta el resumen.
instalar_arranque() {
    permitir_fallo
    if [[ "$SISTEMA" == "Darwin" ]]; then
        instalar_launchd
    else
        instalar_systemd
    fi
    local codigo=$?
    volver_a_vigilar

    if [[ $codigo -eq 0 ]]; then
        [[ "$SISTEMA" == "Darwin" ]] && bien "launchd: es.judo.api instalado y arrancado" \
                                     || bien "systemd: judo-api instalado y arrancado"
        return 0
    fi

    aviso "no he podido dejar el arranque automático puesto"
    if [[ "$SISTEMA" == "Darwin" ]]; then
        aviso "  sudo launchctl bootstrap system /Library/LaunchDaemons/es.judo.api.plist"
        aviso "  y si dice que ya está cargado:  sudo launchctl bootout system/es.judo.api"
    else
        aviso "  sudo systemctl enable --now judo-api"
    fi
    aviso "mientras tanto, el servicio se arranca desde la propia aplicación"
    SIN_SERVICIO=1
    return 0
}

if [[ $SIN_SERVICIO -eq 1 ]]; then
    aviso "no se instala el arranque automático (--sin-servicio)"
    aviso "la API habrá que arrancarla a mano, o desde el botón de la propia aplicación"
elif [[ "$SISTEMA" == "Darwin" ]] || command -v systemctl >/dev/null; then
    instalar_arranque
else
    aviso "no hay systemd; configura el arranque a mano (doc 00, §7.3)"
    SIN_SERVICIO=1
fi

if [[ $SIN_SERVICIO -eq 0 ]]; then
    for _ in $(seq 1 20); do
        curl -sf "https://localhost:$PUERTO/api/estado" >/dev/null 2>&1 && break
        sleep 1
    done
    # Sin --cacert a propósito: si esto responde, es que el certificado del paso 5 está bien
    # instalado en el almacén del sistema y la aplicación de escritorio va a poder conectar. Es la
    # misma prueba de fuego que hace preparar-puesto en los puestos.
    # El "|| true" va DENTRO de la sustitución y la comprobación se hace sobre el texto: curl -sf
    # no escribe nada cuando falla, así que una respuesta vacía es exactamente "no ha contestado".
    RESPUESTA="$(curl -sf "https://localhost:$PUERTO/api/estado" 2>/dev/null || true)"

    if [[ -n "$RESPUESTA" ]]; then
        bien "el servicio responde y su certificado es de confianza aquí: $RESPUESTA"
    elif curl -sfk "https://localhost:$PUERTO/api/estado" >/dev/null 2>&1; then
        aviso "el servicio responde, pero su certificado no es de confianza en este equipo"
        aviso "la aplicación de escritorio de aquí no podrá conectar; revisa el paso 5"
    else
        aviso "el servicio no responde todavía; mira el registro:"
        [[ "$SISTEMA" == "Darwin" ]] && aviso "  tail -f /var/log/judo-api.error.log" \
                                     || aviso "  journalctl -u judo-api -f"
    fi
fi

# ── Resumen ───────────────────────────────────────────────────────────────────────────────────────

# Todo lo que hay que llevarse a los puestos, en una sola carpeta del home: el certificado público
# y los guiones de preparación, para los dos sistemas. Se copia a un USB y se va de puesto en puesto
# sin volver a pensar qué archivo hacía falta ni sacarlo de una carpeta del sistema con sudo.
if [[ -f "$CRT" ]]; then
    mkdir -p "$PARA_PUESTOS"
    cp "$CRT" "$PARA_PUESTOS/" 2>/dev/null || sudo cp "$CRT" "$PARA_PUESTOS/"

    # Los guiones vienen dentro del paquete del servicio (doc 00, §8.1). Si este guion se está
    # ejecutando desde el repositorio no están ahí, y se cogen de su sitio de siempre.
    for origen in "$DIR_SERVICIO/Puestos" "$RAIZ/Empaquetado/puesto" "$RAIZ/Empaquetado/red"; do
        [[ -d "$origen" ]] || continue
        cp "$origen"/preparar-puesto.* "$PARA_PUESTOS/" 2>/dev/null || true
        cp "$origen"/configurar-red.*  "$PARA_PUESTOS/" 2>/dev/null || true
    done

    cat > "$PARA_PUESTOS/LEEME.txt" <<TEXTO
Preparación de un puesto de administración de JudoAdministración

Copia esta carpeta a un USB y llévala a cada puesto. En cada uno, con la aplicación ya
instalada (Documentación/01-Guía-de-Instalación.md, §4.1):

  1. Dirección IP fija            macOS y Linux   sudo ./configurar-red.sh
                                  Windows         powershell -ExecutionPolicy Bypass -File .\configurar-red.ps1

  2. Certificado, nombre y        macOS y Linux   sudo ./preparar-puesto.sh
     configuración                Windows         powershell -ExecutionPolicy Bypass -File .\preparar-puesto.ps1

El segundo termina comprobando que el puesto llega al servidor. Si las cuatro comprobaciones
salen en verde, el puesto está listo.

Al acabar la competición, los dos con --deshacer (-Deshacer en Windows) devuelven el equipo a
como estaba.

Servidor: $NOMBRE_SERVIDOR ($IP_SERVIDOR), puerto $PUERTO
Certificado: $NOMBRE_SERVIDOR.crt   (el .pfx y el .key NO salen del servidor)
TEXTO

    chmod -R u+rwX,go+rX "$PARA_PUESTOS" 2>/dev/null || true
    chmod +x "$PARA_PUESTOS"/*.sh 2>/dev/null || true
    [[ -n "${SUDO_USER:-}" ]] && sudo chown -R "$SUDO_USER" "$PARA_PUESTOS" 2>/dev/null || true
fi

# Ya no se deja ningún archivo con contraseñas: las de PostgreSQL viajan en la licencia y las recupera
# quien la emite, y la del certificado está en appsettings.Local.json, que es de solo lectura para
# root. Antes quedaba ~/judo-credenciales-servidor.txt con todo en claro, y ése se borra aquí en cuanto
# el servidor está cerrado (ver borrar_credenciales_antiguas): con el cierre, sus contraseñas de
# PostgreSQL ya no valen, y la del certificado no tiene por qué seguir a la vista.
if [[ $CERRADO -eq 1 ]]; then
    borrar_credenciales_antiguas
fi

# Antes de dar el servidor por preparado, lo que no puede no tener: su configuración.
#
# Está aquí, al final y por separado, porque se echa de menos MÁS TARDE —cuando ya no hay nadie
# delante del terminal—: sin appsettings.Local.json el servicio no arranca. Si falta, se dice aquí en
# rojo y no en una línea perdida veinte pasos atrás.
FALTA_ALGO=0

if [[ ! -f "$CONFIG" ]]; then
    FALTA_ALGO=1
    echo
    echo "${ROJO}NO se ha escrito la configuración del servicio:${FIN}" >&2
    echo "   $CONFIG" >&2
    echo "   Sin ella el servicio no puede arrancar. Vuelve a lanzar el guion." >&2
fi


echo
if [[ $FALTA_ALGO -eq 1 ]]; then
    echo "${AMARILLO}Servidor preparado a medias: mira los avisos de arriba.${FIN}"
else
    echo "${VERDE}Servidor preparado.${FIN}"
fi
echo
echo "   PostgreSQL queda cerrado con la licencia: solo se entra con contraseña y desde este"
echo "   equipo. Las contraseñas no están escritas en ningún sitio legible; viajan en la licencia."
echo
echo "   ${AZUL}Queda por hacer:${FIN}"
echo "     1. Abrir la aplicación en este equipo y entrar con admin@judo.com / admin123"
echo "     2. Cambiarle la contraseña y dar de alta los usuarios de los puestos    → guía §3.9"
echo "     3. En cada puesto, con la carpeta de abajo en un USB:"
echo "          sudo ./configurar-red.sh  y  sudo ./preparar-puesto.sh             → guía §4"
echo
echo "   Lo que hay que llevarse a los puestos, en una sola carpeta:"
echo "     $PARA_PUESTOS"
echo "     (el certificado y los guiones de preparación, con su LEEME.txt)"
echo
