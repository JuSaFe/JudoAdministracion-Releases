<#
.SYNOPSIS
    Deja el servidor de competición de JudoAdministración funcionando de una sola vez, en Windows.

.DESCRIPTION
    Equivalente de preparar-servidor.sh: PostgreSQL, base de datos, roles, extensiones, certificado
    HTTPS, la configuración del servicio, el esquema con sus datos básicos, la configuración de la
    aplicación de escritorio de este mismo equipo, el nombre en el archivo hosts, el cortafuegos y
    la tarea programada que lo arranca al encender el equipo.

        powershell -ExecutionPolicy Bypass -File .\preparar-servidor.ps1

    Sin ningún parámetro. Ésa es la idea: en un servidor recién formateado, esta línea es toda la
    instalación. Los parámetros que hay sirven para NO hacer algo, no para pedirlo.

    Es el equivalente ejecutable de la Documentación/01-Guía-de-Instalación.md, §3. Se lanza UNA vez,
    en el equipo servidor, antes de instalar los puestos.

    Antes de ejecutarlo hay que haber descomprimido el paquete del servicio (el api-win-x64 de la
    Documentación/00) en C:\Program Files\JudoAdministracionServidor. Este guion, el SQL de roles y
    los guiones de los puestos vienen DENTRO de ese paquete, así que lo normal es ejecutarlo desde
    ahí y no indicar -Dir.

    PostgreSQL, si falta, lo pone el paso 2 por dos vías: primero winget y, si winget no consigue
    descargarlo —EDB le devuelve un 403 y ahí se queda—, bajando el instalador de EDB directamente.
    Son 375 MB y se guardan para no repetir la descarga. En un servidor sin salida a Internet, deja
    el instalador junto a este guion o pásalo con -InstaladorPostgresql.

    Windows no ejecuta guiones .ps1 con la directiva por defecto (Restricted / RemoteSigned + marca
    de Internet), así que hay que lanzarlo con -ExecutionPolicy Bypass, en PowerShell abierto como
    administrador. Bypass afecta sólo a esa invocación: no cambia la directiva del equipo. Lo que NO
    hay que hacer es Set-ExecutionPolicy, que cambia la directiva del equipo entero.

    Es idempotente: se puede volver a ejecutar sobre un servidor ya preparado. Lo que ya existe se
    respeta —la configuración y el certificado no se rehacen salvo que se pida— y lo que falta se
    crea. En particular, si ya hay configuración, las contraseñas de los roles NO se cambian: la
    configuración existente lleva la de judo_api y rotarla dejaría al servicio sin poder entrar.

    ATENCIÓN: a diferencia de la versión de macOS y Linux, este guion NO se ha podido probar en un
    Windows real. La lógica es la misma y los comandos son los estándar del sistema, pero la primera
    ejecución conviene hacerla con calma, leyendo lo que dice cada paso.

    DESINSTALAR (-Deshacer)

        powershell -ExecutionPolicy Bypass -File .\preparar-servidor.ps1 -Deshacer -Simular
        powershell -ExecutionPolicy Bypass -File .\preparar-servidor.ps1 -Deshacer

    -Deshacer BORRA LA BASE DE DATOS. Quita de este equipo, por este orden: la tarea programada, la
    base de datos y sus roles, PostgreSQL, el certificado de los almacenes del equipo, la línea del
    hosts, las reglas del cortafuegos y la carpeta del servicio con sus copias. Antes de borrar la
    base de datos saca un volcado al perfil del usuario, que es lo único que queda al terminar:
    cifrado para este equipo si hay licencia (-Licencia, o la que tenga instalada la aplicación), y
    en claro si no.

    La contraseña del superusuario de PostgreSQL (la de la licencia en un servidor ya cerrado) se
    pregunta si hace falta. Desde otro programa, mejor en la variable de entorno
    JUDO_CLAVE_SUPERUSUARIO que con -ClavePostgres: en la línea de órdenes se ve en la lista de
    procesos.

    Pruébalo SIEMPRE primero con -Simular, que enseña lo que haría sin tocar nada. Con
    -SinBaseDatos se conservan la base de datos, los roles y PostgreSQL.

    PostgreSQL solo se desinstala si en el clúster NO hay más bases de datos que las de esta
    aplicación: en un equipo que ya lo tenía puesto de antes, desinstalarlo se llevaría datos que no
    son de aquí. Si las hay, se dice y se deja el gestor donde está.

    La aplicación de escritorio no la toca: ésa se desinstala desde «Aplicaciones instaladas».

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\preparar-servidor.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\preparar-servidor.ps1 -SinCortafuegos -Si
#>

[CmdletBinding()]
param(
    [string]   $Dir             = "C:\Program Files\JudoAdministracionServidor",
    [string]   $DirAplicacion   = "C:\Program Files\JudoAdministracion",
    [string]   $Bd              = "JudoAdministracion",
    [string]   $Nombre          = "judo-server",
    [string]   $Ip              = "192.168.2.3",
    [int]      $Puerto          = 8443,
    [string]   $Superusuario    = "postgres",
    # La contraseña del superusuario de PostgreSQL. Mejor en la variable de entorno
    # JUDO_CLAVE_SUPERUSUARIO: un parámetro se ve en la lista de procesos (el Administrador de tareas
    # enseña la línea de órdenes entera) y se queda en el historial. Se acepta por compatibilidad. Si
    # no viene por ninguna de las dos vías y hace falta, se pregunta sin eco.
    [string]   $ClavePostgres,
    [string]   $InstaladorPostgresql,                # .exe de EDB ya descargado, si hay que traerlo
    # La licencia de este equipo, OBLIGATORIA: trae las contraseñas de PostgreSQL del servidor. El
    # guion no las ve; se las pide ya preparadas al binario del servicio (ver preparar-servidor.sh).
    # Con -Deshacer es opcional: sirve para cifrar el volcado, y si no se da se usa la que tenga
    # instalada la aplicación de escritorio.
    [string]   $Licencia,
    [string]   $ClavePfx,

    # Todo lo de abajo es para NO hacer algo. Por defecto se hace todo.
    [switch]   $SinPostgresql,
    [switch]   $SinTarea,
    [switch]   $SinAplicacion,
    [switch]   $SinConfianza,
    [switch]   $SinHosts,
    [switch]   $SinCortafuegos,
    [switch]   $SinEsquema,

    [switch]   $RegenerarCertificado,
    [switch]   $ForzarConfiguracion,
    [switch]   $Si,

    # Desinstalar. Ver el bloque DESHACER, mas abajo: -Deshacer BORRA LA BASE DE DATOS.
    [switch]   $Deshacer,
    [switch]   $Simular,
    [switch]   $SinBaseDatos,

    # Nombres de la versión anterior, cuando había que pedir cada cosa. Ahora son el comportamiento
    # por defecto; se aceptan para no romper notas ni guiones de nadie.
    [switch]   $InstalarPostgresql,
    [switch]   $InstalarTarea,
    [switch]   $ConfiarCertificado
)

$ErrorActionPreference = "Stop"

# La contraseña del superusuario por la variable de entorno, que es la forma buena de pasarla (ver el
# parámetro -ClavePostgres). Y se quita del entorno en cuanto se ha leído: la heredaría todo lo que
# arranca este guion, incluido el servicio que el paso 7 lanza para inicializar el esquema.
if (-not $ClavePostgres -and $env:JUDO_CLAVE_SUPERUSUARIO) { $ClavePostgres = $env:JUDO_CLAVE_SUPERUSUARIO }
Remove-Item Env:JUDO_CLAVE_SUPERUSUARIO -ErrorAction SilentlyContinue

# La consola de Windows abre en la pagina de codigos del sistema (850 o 437 en un equipo espanol) y
# psql devuelve los datos del servidor en UTF-8. Sin igualar las dos, cualquier acento que venga de
# la base de datos se ve como dos simbolos raros de dibujo por pantalla. El ajuste solo afecta a
# esta ventana mientras dura el guion.
try {
    [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
    $OutputEncoding           = New-Object Text.UTF8Encoding($false)
    $env:PGCLIENTENCODING     = "UTF8"
}
catch {
    # Salida redirigida a un archivo o sin consola: no poder ajustarla no es motivo para no seguir.
}

# ── Utilidades ────────────────────────────────────────────────────────────────────────────────────

function Paso  ($t) { Write-Host ""; Write-Host "-- $t" -ForegroundColor Cyan }
function Bien  ($t) { Write-Host "   [ok] $t"    -ForegroundColor Green }
function Aviso ($t) { Write-Host "   [!]  $t"    -ForegroundColor Yellow }
function Igual ($t) { Write-Host "   [=]  $t"    -ForegroundColor Green }
function Fallo ($t) { Write-Host "   [x]  $t"    -ForegroundColor Red; exit 1 }

# Contraseñas solo con letras y números: acaban dentro de una cadena de conexión y de un JSON, y así
# no hay que preocuparse por comillas ni puntos y comas.
function GenerarClave {
    $bytes = New-Object byte[] 16
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    ($bytes | ForEach-Object { $_.ToString("x2") }) -join ""
}

# Sin BOM: el lector de configuración de .NET lo admite, pero un JSON con BOM da problemas en otras
# herramientas y no cuesta nada evitarlo.
function EscribirTexto ($ruta, $contenido) {
    [IO.File]::WriteAllText($ruta, $contenido, (New-Object Text.UTF8Encoding($false)))
}

# Leer un valor de un appsettings.Local.json ya escrito. No hace falta un analizador de JSON: los
# archivos que lee esto son los que escribe este mismo guion, con una propiedad por línea.
function LeerJson ($ruta, $propiedad) {
    if (-not (Test-Path $ruta)) { return $null }
    $m = [regex]::Match((Get-Content $ruta -Raw), "`"$propiedad`"\s*:\s*`"([^`"]*)`"")
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

# Cifrar la contrasena de la base de datos para ESTE equipo antes de escribirla en un
# appsettings.Local.json. Lo hace el propio servicio (JudoAdministracion.Api.exe --proteger), que es
# quien la va a descifrar, para que el formato lo decida un solo sitio (Seguridad/SecretoLocal). En
# Windows es DPAPI con ambito de equipo. La contrasena va por la entrada estandar y no como
# argumento, para que no se vea en la lista de procesos.
#
# Lo que ya viene cifrado pasa sin tocar: una segunda ejecucion recupera la contrasena de la
# configuracion anterior, y cifrarla otra vez la dejaria ilegible. Y si no se puede cifrar, se
# devuelve tal cual: el servicio cifra su propia configuracion al arrancar, asi que eso solo retrasa
# el cifrado un arranque. Quien llama decide si merece un aviso.
function Proteger ([string]$Texto) {
    if ($Texto -like 'cifrado:*') { return $Texto }
    if (-not (Test-Path $binario)) { return $Texto }
    try {
        $cifrado = (($Texto | & $binario --proteger 2>$null) -join '').Trim()
        if ($LASTEXITCODE -eq 0 -and $cifrado -like 'cifrado:*') { return $cifrado }
    }
    catch { }
    return $Texto
}

# Lo que se le pide al binario del servicio: su salida estandar SOLA, sus errores aparte, y su codigo.
#
# Antes iban mezclados (2>&1) en el mismo valor, y cualquier cosa que el binario escribiera en la
# salida de error -un aviso de .NET, una linea del registro- acababa DENTRO del SQL del cierre que
# luego se le pasaba a psql. Y con & y 2> no hay forma limpia de separarlos en Windows PowerShell
# 5.1: cada linea de error llega convertida en un registro de error de PowerShell, con su "En linea:1
# caracter:..." pegado. Por eso va con Process, que da las dos salidas por separado.
#
# CreateNoWindow en falso a proposito: asi el binario comparte ESTA consola, que arriba se ha puesto
# en UTF-8, y escribe en UTF-8 lo que aqui se lee como UTF-8. Con una consola propia escribiria en la
# pagina de codigos del sistema y las tildes del SQL llegarian rotas.
#
# Quien llama mira Codigo y decide; aqui no se juzga nada, porque para --cifrar-copia una salida
# vacia es lo correcto y para --sql-cierre es un fallo.
function DelBinario ([string[]]$Argumentos) {
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName  = $binario
    # Cada argumento entre comillas: la ruta de la licencia puede llevar espacios.
    $info.Arguments = (($Argumentos | ForEach-Object { '"' + ($_ -replace '"', '\"') + '"' }) -join ' ')
    $info.UseShellExecute        = $false
    $info.CreateNoWindow         = $false
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError  = $true
    $info.StandardOutputEncoding = New-Object Text.UTF8Encoding($false)
    $info.StandardErrorEncoding  = New-Object Text.UTF8Encoding($false)

    try {
        $proceso = [Diagnostics.Process]::Start($info)
        # Las dos a la vez: leyendo una detras de otra, un binario que llene el bufer de la salida de
        # error mientras aqui se espera a la estandar se quedaria bloqueado para siempre.
        $errores = $proceso.StandardError.ReadToEndAsync()
        $salida  = $proceso.StandardOutput.ReadToEnd()
        $proceso.WaitForExit()
        return @{ Codigo = $proceso.ExitCode; Salida = $salida.TrimEnd(); Error = $errores.Result.Trim() }
    }
    catch {
        return @{ Codigo = -1; Salida = ''; Error = $_.Exception.Message }
    }
}

# La contrasena provisional del superusuario, cuando es este guion el que instala PostgreSQL.
#
# El instalador de EDB necesita una contrasena para el superusuario y este guion se la inventa
# (GenerarClave): el cierre del final la cambia por la de la licencia, asi que nadie tiene por que
# conocerla. Pero si algo falla ENTRE la instalacion y el cierre -una descarga a medias, el esquema
# que no arranca, un corte de luz-, la que queda puesta es esa, y si no se ha guardado en ninguna
# parte el PostgreSQL recien instalado queda sin que nadie pueda entrar en el: ni este guion al
# relanzarlo, ni la aplicacion, ni el tecnico. La unica salida era desinstalarlo a mano.
#
# Asi que se guarda en cuanto se genera, en ProgramData y legible SOLO por Administradores y SYSTEM
# (sin herencia: ProgramData deja leer a los usuarios normales). Un relanzamiento sin -ClavePostgres
# la usa sola, y se borra en cuanto el cierre sale bien (y con -Deshacer), que es cuando deja de
# valer. La aplicacion (InstaladorServidor) tampoco la pide si este archivo existe.
$archivoProvisional = Join-Path $env:ProgramData 'JudoAdministracion\postgres-provisional.txt'

function GuardarClaveProvisional ([string]$Clave) {
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path $archivoProvisional) | Out-Null
        # Primero el archivo vacio y sus permisos, y despues el contenido: asi la contrasena no esta
        # ni un instante en un archivo con los permisos heredados de ProgramData.
        [IO.File]::WriteAllText($archivoProvisional, '')
        $acl = New-Object Security.AccessControl.FileSecurity
        $acl.SetAccessRuleProtection($true, $false)
        # Por SID y no por nombre: "Administradores" se llama "Administrators" en un Windows en ingles.
        foreach ($sid in @('S-1-5-32-544', 'S-1-5-18')) {
            $regla = New-Object Security.AccessControl.FileSystemAccessRule(
                (New-Object Security.Principal.SecurityIdentifier($sid)), 'FullControl', 'Allow')
            $acl.AddAccessRule($regla)
        }
        Set-Acl -Path $archivoProvisional -AclObject $acl
        [IO.File]::WriteAllText($archivoProvisional, $Clave, (New-Object Text.UTF8Encoding($false)))
        Bien "contrasena provisional del superusuario guardada (solo administradores) hasta el cierre:"
        Bien "  $archivoProvisional"
    }
    catch {
        # Sin ella guardada, un fallo antes del cierre deja un PostgreSQL en el que no entra nadie.
        # Se sigue -lo normal es que no falle nada-, pero se dice. Y no se deja a medias: un archivo
        # sin sus permisos propios lo podria leer cualquier usuario del equipo.
        Remove-Item $archivoProvisional -Force -ErrorAction SilentlyContinue
        Aviso "no he podido guardar la contrasena provisional del superusuario ($($_.Exception.Message))."
        Aviso "  Si la instalacion se para antes del cierre, habra que reinstalar PostgreSQL."
    }
}

function LeerClaveProvisional {
    if (-not (Test-Path $archivoProvisional)) { return $null }
    try { return ([IO.File]::ReadAllText($archivoProvisional)).Trim() } catch { return $null }
}

function BorrarClaveProvisional {
    if (-not (Test-Path $archivoProvisional)) { return }
    Remove-Item $archivoProvisional -Force -ErrorAction SilentlyContinue
    if (Test-Path $archivoProvisional) {
        Aviso "no he podido borrar $archivoProvisional; ya no vale para nada, borralo a mano"
    } else {
        Bien "borrada la contrasena provisional del superusuario (ya no vale: la cambio el cierre)"
    }
}

# El archivo de credenciales que dejaban las instalaciones de antes de la 1.0.0.57 en el perfil de
# quien las lanzo: la contrasena del .pfx y las de PostgreSQL de entonces, en claro. Ya no se escribe,
# pero ninguna version lo quitaba. Se borra en cuanto el servidor esta cerrado y con -Deshacer.
$credencialesAntiguas = Join-Path $env:USERPROFILE 'judo-credenciales-servidor.txt'

function BorrarCredencialesAntiguas {
    if (-not (Test-Path $credencialesAntiguas)) { return }
    if ($Simular) {
        Write-Host "   [simulado] borraria $credencialesAntiguas (contrasenas en claro de una instalacion antigua)" -ForegroundColor Yellow
        return
    }
    Remove-Item $credencialesAntiguas -Force -ErrorAction SilentlyContinue
    if (Test-Path $credencialesAntiguas) {
        Aviso "no he podido borrar $credencialesAntiguas`: lleva contrasenas en claro, borralo a mano"
    } else {
        Bien "borrado $credencialesAntiguas (contrasenas en claro de una instalacion antigua)"
    }
}

# Se instala en Program Files y se registra una tarea del sistema: hace falta elevación.
$identidad = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identidad)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Fallo "Abre PowerShell como administrador y vuelve a ejecutarlo."
}

# Este guion se ejecuta en dos sitios distintos y las rutas no son las mismas en uno y en otro:
#
#   - Desde el paquete descomprimido en el servidor, que es el caso normal. Ahí el guion, el .exe,
#     Despliegue\01_roles.sql y Puestos\ están todos en la misma carpeta.
#   - Desde el repositorio, que es lo que hace quien desarrolla. Ahí el SQL está en
#     JudoAdministracion.Api\Despliegue\ y el servicio, donde diga -Dir.
#
# Si no se indica -Dir y al lado del guion está el ejecutable, la carpeta del servicio es ésa.
if (-not $PSBoundParameters.ContainsKey('Dir')) {
    if (Test-Path (Join-Path $PSScriptRoot 'JudoAdministracion.Api.exe')) { $Dir = $PSScriptRoot }
}

$raiz     = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$sqlRoles = @(
    (Join-Path $PSScriptRoot 'Despliegue\01_roles.sql'),                        # dentro del paquete
    (Join-Path $Dir          'Despliegue\01_roles.sql'),                        # paquete, con -Dir
    (Join-Path $raiz         'JudoAdministracion.Api\Despliegue\01_roles.sql')  # repositorio
) | Where-Object { Test-Path $_ } | Select-Object -First 1

$binario      = Join-Path $Dir "JudoAdministracion.Api.exe"
$config       = Join-Path $Dir "appsettings.Local.json"
$pfx          = Join-Path $Dir "$Nombre.pfx"
$crt          = Join-Path $Dir "$Nombre.crt"
$configApp    = Join-Path $DirAplicacion "appsettings.Local.json"
$hosts        = "$env:SystemRoot\System32\drivers\etc\hosts"
$marcaHosts   = "# JudoAdministracion"
$subred       = ($Ip -replace '\.\d+$', '.0') + "/24"
$paraPuestos  = Join-Path $env:USERPROFILE "judo-puestos"

# ══════════════════════════════════════════════════════════════════════════════════════════════════
#  DESHACER
# ══════════════════════════════════════════════════════════════════════════════════════════════════
#
# Quita de este equipo todo lo que puso la instalacion, en el orden inverso al que lo puso. El orden
# no es cosmetico: el volcado de la base de datos tiene que salir ANTES de borrarla, y borrarla antes
# de desinstalar PostgreSQL, porque despues ya no habria con que hacer ninguna de las dos cosas.
#
# Esto BORRA LA BASE DE DATOS sin volver a preguntar. Es deliberado: -Deshacer es lo que se ejecuta
# al retirar un servidor o al devolver un equipo prestado, y dejar la base de datos ahi "por si
# acaso" convertia la desinstalacion en algo que nunca terminaba de estar hecho. El volcado del paso
# 2 es la red de seguridad, y -Simular es la forma de ver que va a pasar antes de que pase.
#
# Es un bloque autocontenido: no usa PsqlSuper ni BuscarPsql, que se definen mas abajo y ademas
# abortan al primer fallo. Un desinstalador que aborta a mitad deja el equipo peor que como estaba,
# con una tarea programada apuntando a una carpeta que ya no existe.

if ($Deshacer) {

    $script:VolcadoFinal = $null

    # ── Utilidades propias del bloque ─────────────────────────────────────────────────────────────

    # En simulacion no ejecuta nada y no imprime nada: la linea que se lee la pone ResultadoD, que es
    # la que sabe explicar que se ha hecho.
    function HacerD {
        param([scriptblock]$Orden)
        if ($Simular) { return $true }
        try { & $Orden | Out-Null; return $true } catch { return $false }
    }

    # "[ok] hecho" cuando se ha hecho, "[simulado] hecho" cuando solo se ha simulado. Un [ok] en modo
    # simulacion es una mentira, y es justo el modo en el que hay que poder confiar en lo que se lee.
    function ResultadoD ($t) {
        if ($Simular) { Write-Host "   [simulado] $t" -ForegroundColor Yellow }
        else          { Bien $t }
    }

    # Borrar una carpeta insistiendo, y decidiendo por lo que hay en disco y no por si Remove-Item
    # ha dado error.
    #
    # En Windows, un archivo cuyo proceso acaba de morir sigue "en uso" un instante: el proceso ya no
    # esta, pero el sistema no ha soltado todavia sus identificadores. Y aqui eso pasa justo en el
    # peor momento: entre parar el servicio (paso 1) y borrar su carpeta (paso 8) puede haber ido
    # todo muy rapido, y ademas por medio se ha lanzado la desinstalacion de PostgreSQL, que sigue
    # trabajando por su cuenta y deja el equipo ocupado. Con un solo intento, la carpeta del servicio
    # se quedaba puesta y el aviso no daba nada que hacer.
    #
    # Son cinco intentos con dos segundos de espera, y solo espera la carpeta que se resiste: la que
    # se borra a la primera no cuesta nada.
    function BorrarCarpetaD ($carpeta) {
        if ($Simular) { return $true }

        foreach ($intento in 1..5) {
            Remove-Item $carpeta -Recurse -Force -ErrorAction SilentlyContinue
            if (-not (Test-Path $carpeta)) { return $true }
            if ($intento -lt 5) { Start-Sleep -Seconds 2 }
        }

        return (-not (Test-Path $carpeta))
    }

    # Los mismos sitios que mira BuscarPsql, que esta definida mas abajo en el guion.
    function BuscarHerramientaD ($nombre) {
        $enPath = Get-Command $nombre -ErrorAction SilentlyContinue
        if ($enPath) { return $enPath.Source }
        Get-ChildItem "C:\Program Files\PostgreSQL\*\bin\$nombre" -ErrorAction SilentlyContinue |
            Sort-Object { [int]($_.Directory.Parent.Name) } -Descending |
            Select-Object -First 1 -ExpandProperty FullName
    }

    # Las ordenes NATIVAS -psql.exe, pg_dump.exe, winget- hay que llamarlas SIEMPRE por aqui.
    #
    # El guion corre con $ErrorActionPreference = "Stop", y con ese ajuste todo lo que un programa
    # externo escriba en la salida de error se convierte en un error TERMINANTE de PowerShell. psql
    # escribe ahi hasta los avisos, asi que un "no se puede eliminar el rol judo_api porque otros
    # objetos dependen de el" -que es informacion, no una averia- se llevaba el guion por delante y
    # dejaba la desinstalacion hecha a medias, con la base ya borrada y el resto sin tocar.
    #
    # Es el equivalente del "set +e" de la version de macOS y Linux, y esta por el mismo motivo:
    # instalar a medias es peor que no instalar, pero DESINSTALAR es lo contrario. Si un rol no se
    # puede borrar, lo que hay que hacer es decirlo y seguir quitando el resto.
    #
    # Se acota a la llamada nativa y no se pone para todo el bloque a proposito: HacerD necesita que
    # los errores de los cmdlets sigan siendo terminantes para poder cazarlos con try/catch.
    function EjecutarNativoD {
        param([scriptblock]$Orden)
        $anterior = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            & $Orden 2>&1 | Out-Null
            return ($LASTEXITCODE -eq 0)
        }
        finally { $ErrorActionPreference = $anterior }
    }

    # Como EjecutarNativoD pero devolviendo lo que haya escrito, para las consultas.
    function LeerNativoD {
        param([scriptblock]$Orden)
        $anterior = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $salida = & $Orden 2>$null
            if ($LASTEXITCODE -ne 0) { return $null }
            return ($salida | Out-String).Trim()
        }
        finally { $ErrorActionPreference = $anterior }
    }

    # psql tolerante: devuelve la salida y NO aborta el guion si falla, al contrario que PsqlValor.
    function PsqlD ($consulta) {
        if (-not $psqlD) { return $null }
        return (LeerNativoD { & $psqlD -U $Superusuario -d postgres -tAc $consulta })
    }

    function EjecutarSqlEnD ($base, $sql) {
        if ($Simular) { return $true }
        return (EjecutarNativoD { & $psqlD -U $Superusuario -d $base -v ON_ERROR_STOP=1 -c $sql })
    }

    function EjecutarSqlD ($sql) { return (EjecutarSqlEnD "postgres" $sql) }

    # Un volcado en claro lleva el esquema entero -tablas, funciones, disparadores- y los datos de
    # todos los deportistas, y se queda en el perfil. Si hay licencia, se cifra para este equipo con
    # el mismo formato que las copias del actualizador (--cifrar-copia, que deja <volcado>.judocopia
    # y borra el original; ver CopiaCifrada). La licencia es la de -Licencia o, si no, la que tiene
    # instalada la aplicacion de escritorio (ServicioLicencia.Ruta: %APPDATA%\JudoAdministracion).
    #
    # Si no se puede, se deja en claro y se dice bien alto. Son los datos del propio cliente, y entre
    # un volcado en claro y ninguno, mejor en claro: la base se borra justo despues.
    function CifrarVolcadoD ($volcado) {
        $licenciaD = if ($Licencia) { $Licencia } else { Join-Path $env:APPDATA 'JudoAdministracion\licencia.json' }
        $cifrado   = [IO.Path]::ChangeExtension($volcado, '.judocopia')

        if (-not (Test-Path $licenciaD)) {
            Aviso "NO hay licencia con la que cifrarlo: el volcado queda EN CLARO"
            Aviso "  lleva el esquema y los datos de todos los deportistas; guardalo en sitio seguro"
            Aviso "  (para que salga cifrado, pasa a -Deshacer la licencia: -Licencia <archivo>)"
            return
        }
        if (-not (Test-Path $binario)) {
            Aviso "NO esta el binario del servicio para cifrarlo: el volcado queda EN CLARO"
            return
        }

        $r = DelBinario @('--licencia', $licenciaD, '--cifrar-copia', $volcado)
        if ($r.Codigo -eq 0 -and (Test-Path $cifrado)) {
            # Por si el binario no hubiera llegado a borrar el original: dejarlo al lado del cifrado
            # seria no haber cifrado nada.
            Remove-Item $volcado -Force -ErrorAction SilentlyContinue
            Bien "volcado cifrado para este equipo: $cifrado"
            $script:VolcadoFinal = $cifrado
        } else {
            Aviso "NO he podido cifrar el volcado: queda EN CLARO"
            if ($r.Error) { Aviso "  $($r.Error)" }
            Aviso "  lleva el esquema y los datos de todos los deportistas; guardalo en sitio seguro"
        }
    }

    # Quitar un rol de PostgreSQL no es solo DROP ROLE: mientras queden objetos suyos, o permisos
    # concedidos a el, en CUALQUIER base del cluster, PostgreSQL se niega. Y hace bien.
    #
    # La receta es la documentada, y en este orden, en cada base:
    #
    #   REASSIGN OWNED  no borra nada: pasa al superusuario lo que fuera del rol.
    #   DROP OWNED      despues del anterior el rol ya no es dueno de nada, asi que esto solo
    #                   retira los permisos que tuviera concedidos.
    #
    # Con REASSIGN antes que DROP OWNED, un DROP OWNED nunca llega a borrar datos de nadie.
    function LimpiarDependenciasDeRol ($rol) {
        $bases = PsqlD "SELECT datname FROM pg_database WHERE NOT datistemplate AND datallowconn;"
        if (-not $bases) { return }

        foreach ($linea in ($bases -split "`n")) {
            $base = $linea.Trim()
            if (-not $base) { continue }
            EjecutarSqlEnD $base "REASSIGN OWNED BY $rol TO ""$Superusuario"";" | Out-Null
            EjecutarSqlEnD $base "DROP OWNED BY $rol;" | Out-Null
        }
    }

    # ── Cabecera ──────────────────────────────────────────────────────────────────────────────────

    Write-Host ""
    Write-Host "Desinstalar el servidor de JudoAdministracion de este equipo" -ForegroundColor Cyan
    Write-Host "   base       $Bd"
    Write-Host "   carpeta    $Dir"
    Write-Host "   servidor   $Nombre, puerto $Puerto"
    Write-Host ""
    if ($SinBaseDatos) {
        Aviso "se conservan la base de datos, los roles y PostgreSQL (-SinBaseDatos)"
    } else {
        Write-Host "   Se va a BORRAR la base de datos `"$Bd`", sus roles y PostgreSQL." -ForegroundColor Red
        Write-Host "   Antes se saca un volcado al perfil, y es lo unico que quedara." -ForegroundColor Red
    }
    if ($Simular) { Aviso "modo simulacion: no se cambia nada" }
    Write-Host ""

    if (-not $Si) {
        $r = Read-Host "   Sigo? [s/N]"
        if ($r -notmatch '^[sSyY]$') { Write-Host "   Cancelado."; exit 0 }
    }

    # Fuera de la carpeta que se va a borrar, por si el guion se esta ejecutando desde dentro (es lo
    # normal: viene dentro del paquete del servicio).
    Set-Location "$env:SystemDrive\"

    # ── 1. La tarea programada ────────────────────────────────────────────────────────────────────

    Paso "1/8  El servicio"

    if (Get-ScheduledTask -TaskName "JudoAdministracionApi" -ErrorAction SilentlyContinue) {
        HacerD { Stop-ScheduledTask -TaskName "JudoAdministracionApi" -ErrorAction SilentlyContinue } | Out-Null
        if (HacerD { Unregister-ScheduledTask -TaskName "JudoAdministracionApi" -Confirm:$false }) {
            ResultadoD "tarea JudoAdministracionApi quitada"
        } else {
            Aviso "no he podido quitar la tarea JudoAdministracionApi"
        }
    } else {
        Igual "no habia tarea JudoAdministracionApi"
    }

    # Lo que quede escuchando aunque no fuera la tarea: la API se puede haber lanzado desde el boton
    # de la aplicacion de escritorio, y entonces es un proceso suelto.
    $escuchando = @(Get-NetTCPConnection -LocalPort $Puerto -State Listen -ErrorAction SilentlyContinue |
                    Select-Object -ExpandProperty OwningProcess -Unique)
    if ($escuchando.Count -gt 0) {
        # $pid NO se puede usar como variable de bucle: es una variable automatica de PowerShell
        # -el identificador de este proceso- y es de solo lectura.
        foreach ($proceso in $escuchando) {
            HacerD { Stop-Process -Id $proceso -Force -ErrorAction SilentlyContinue } | Out-Null
        }
        ResultadoD "parado lo que quedaba escuchando en el puerto $Puerto"
    }

    # Y cualquier proceso que se este ejecutando DESDE la carpeta del servicio, escuche o no.
    #
    # Esto es lo que de verdad impide borrar la carpeta en el paso 8, y no por tener un archivo
    # abierto: un proceso cuyo directorio de trabajo es $Dir la mantiene ocupada aunque no toque nada
    # de dentro, y el servicio se lanza SIEMPRE con -WorkingDirectory $Dir (lo hacen la tarea
    # programada, la prueba de arranque de este guion y el boton de la aplicacion). El sondeo por
    # puerto de arriba no lo ve si arranco mal y no llego a escuchar, que es justo el caso en el que
    # alguien desinstala.
    #
    # Se pregunta por Win32_Process y no con Get-Process: ExecutablePath se lee sin abrir el proceso,
    # asi que un proceso del sistema al que no se tiene acceso no interrumpe el recorrido.
    $dentroDe = $Dir.TrimEnd('\') + '\'
    $desdeLaCarpeta = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
                        Where-Object { $_.ExecutablePath -and
                                       $_.ExecutablePath.StartsWith($dentroDe, "OrdinalIgnoreCase") })

    if ($desdeLaCarpeta.Count -eq 0) {
        Igual "no habia nada ejecutandose desde $Dir"
    } else {
        foreach ($proceso in $desdeLaCarpeta) {
            HacerD { Stop-Process -Id $proceso.ProcessId -Force -ErrorAction SilentlyContinue } | Out-Null
        }
        ResultadoD "parado lo que se ejecutaba desde la carpeta del servicio ($($desdeLaCarpeta.Count))"
    }

    # ── 2 y 3. Base de datos y PostgreSQL ─────────────────────────────────────────────────────────

    $psqlD = BuscarHerramientaD "psql.exe"

    if ($SinBaseDatos) {
        Paso "2/8  Base de datos"
        Igual "se conserva (-SinBaseDatos)"
        Paso "3/8  PostgreSQL"
        Igual "se conserva (-SinBaseDatos)"
    }
    elseif (-not $psqlD) {
        Paso "2/8  Base de datos"
        Aviso "no encuentro psql.exe, asi que no puedo volcarla ni borrarla."
        Aviso "  Si PostgreSQL sigue instalado, la base `"$Bd`" seguira ahi."
        Paso "3/8  PostgreSQL"
        Igual "no encuentro psql.exe: no lo toco"
    }
    else {
        # La contrasena del superusuario hace falta para todo esto y en Windows no hay camino sin
        # ella. Se pide aqui y no al principio para no molestar cuando -SinBaseDatos.
        #
        # En un servidor cerrado con la licencia es la que viaja en ella: la tiene quien la emite. En
        # uno que este guion instalo y que no llego al cierre, la provisional que dejo guardada.
        if (-not $ClavePostgres) { $ClavePostgres = LeerClaveProvisional }
        if (-not $ClavePostgres) {
            $segura = Read-Host "   Contrasena del superusuario '$Superusuario' de PostgreSQL (si esta cerrado con la licencia, la de la licencia)" -AsSecureString
            $ClavePostgres = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
                [Runtime.InteropServices.Marshal]::SecureStringToBSTR($segura))
        }
        $env:PGPASSWORD = $ClavePostgres

        Paso "2/8  Volcado y borrado de la base de datos"

        $existeBd = (PsqlD "SELECT 1 FROM pg_database WHERE datname = '$Bd';") -eq "1"

        if (-not $existeBd) {
            Igual "la base de datos `"$Bd`" no existe: no hay nada que volcar"
        } else {
            $pgDumpD = BuscarHerramientaD "pg_dump.exe"
            $sello   = Get-Date -Format "yyyyMMdd-HHmmss"
            $volcado = Join-Path $env:USERPROFILE "judo-volcado-antes-de-desinstalar-$sello.dump"

            if (-not $pgDumpD) {
                Aviso "no encuentro pg_dump.exe: NO hay volcado, y la base se va a borrar igual"
            } elseif ($Simular) {
                Write-Host "   [simulado] volcaria `"$Bd`" en $volcado" -ForegroundColor Yellow
            } else {
                if (EjecutarNativoD { & $pgDumpD -U $Superusuario -Fc -f $volcado $Bd }) {
                    Bien "volcado en $volcado"
                    $script:VolcadoFinal = $volcado
                    CifrarVolcadoD $volcado
                } else {
                    Aviso "el volcado ha fallado. La base se va a borrar de todos modos (-Deshacer)"
                }
            }

            # Las sesiones abiertas impiden el DROP DATABASE, y en un servidor que se retira siempre
            # queda alguna: la API acaba de morir pero PostgreSQL tarda en enterarse.
            EjecutarSqlD ("SELECT pg_terminate_backend(pid) FROM pg_stat_activity " +
                          "WHERE datname = '$Bd' AND pid <> pg_backend_pid();") | Out-Null

            if (EjecutarSqlD "DROP DATABASE IF EXISTS ""$Bd"";") {
                ResultadoD "base de datos `"$Bd`" borrada"
            } else {
                Aviso "no he podido borrar la base de datos `"$Bd`""
            }
        }

        # Los roles, despues de la base: mientras son duenos de algo, PostgreSQL no los deja caer.
        foreach ($rol in @("judo_api", "judo_owner")) {
            if ((PsqlD "SELECT 1 FROM pg_roles WHERE rolname = '$rol';") -eq "1") {
                LimpiarDependenciasDeRol $rol

                if (EjecutarSqlD "DROP ROLE IF EXISTS $rol;") {
                    ResultadoD "rol $rol borrado"
                } else {
                    # Un rol que se queda no estorba: no es dueno de nada, no tiene permisos y nadie
                    # se conecta con el. Se dice y se sigue, que es lo que toca en una desinstalacion.
                    Aviso "no he podido borrar el rol ${rol}; se queda, sin permisos y sin uso"
                    Aviso "  para quitarlo a mano:  DROP ROLE $rol;"
                }
            } else {
                Igual "el rol $rol no existia"
            }
        }

        Paso "3/8  PostgreSQL"

        # Cuantas bases quedan que NO sean de PostgreSQL ni de esta aplicacion. Es lo que decide si se
        # puede desinstalar el gestor: en un equipo que ya lo tenia puesto -un portatil de trabajo,
        # por ejemplo-, desinstalarlo se llevaria datos que no son de aqui.
        #
        # Se pregunta ANTES de devolver el cierre (justo debajo): despues, el superusuario ya no
        # entraria con la contrasena con la que ha entrado este guion.
        $otras = PsqlD ("SELECT count(*) FROM pg_database WHERE NOT datistemplate " +
                        "AND datname NOT IN ('postgres', '$Bd');")
        $lista = PsqlD ("SELECT datname FROM pg_database WHERE NOT datistemplate " +
                        "AND datname NOT IN ('postgres', '$Bd');")

        # El pg_hba.conf y las contrasenas de los superusuarios de antes del cierre, si se guardaron,
        # y sin el rol "postgres" si lo creo el cierre: si PostgreSQL se queda (porque tiene otras
        # bases), que se quede como estaba. Sin esto el superusuario seguiria entrando SOLO con la
        # contrasena de la licencia -la conserva aunque se borren judo_owner y judo_api-, que en ese
        # equipo no conoce nadie. El SQL lo da el binario (--sql-restaurar, ver
        # CierrePostgres.SqlRestaurar), que es quien sabe donde dejo el cierre lo que habia.
        #
        # Es lo ULTIMO que se hace como superusuario: en cuanto se aplica, el superusuario vuelve a
        # su contrasena de antes, y PGPASSWORD -la de la licencia- ya no le vale. En una sola
        # transaccion (-1), como el cierre: o vuelve todo o no vuelve nada. Por archivo y no con -c,
        # por las comillas (ver el paso 3 de la instalacion).
        if ($Simular) {
            Write-Host "   [simulado] devolveria el pg_hba.conf y las contrasenas de antes del cierre" -ForegroundColor Yellow
        }
        elseif (-not (Test-Path $binario)) {
            Aviso "no esta el binario del servicio: no puedo devolver el pg_hba.conf ni las contrasenas"
            Aviso "  de antes del cierre (estan al lado de pg_hba.conf, .judo-original y .judo-roles)"
        }
        else {
            $r = DelBinario @('--sql-restaurar')
            $hecho = $false
            if ($r.Codigo -eq 0 -and $r.Salida) {
                $temporalRestaurar = Join-Path $env:TEMP ("judo-restaurar-" + [guid]::NewGuid().ToString('N') + ".sql")
                [IO.File]::WriteAllText($temporalRestaurar, $r.Salida, (New-Object Text.UTF8Encoding($false)))
                try {
                    $hecho = EjecutarNativoD { & $psqlD -X -q -1 -U $Superusuario -d postgres -v ON_ERROR_STOP=1 -f $temporalRestaurar }
                }
                finally { Remove-Item $temporalRestaurar -Force -ErrorAction SilentlyContinue }
            }
            if ($hecho) { Bien "pg_hba.conf y contrasenas de los superusuarios de antes del cierre devueltos" }
            else {
                Aviso "no he podido devolver lo de antes del cierre (esta al lado de pg_hba.conf,"
                Aviso "  .judo-original y .judo-roles); el superusuario sigue con la contrasena de la licencia"
            }
        }

        if ($otras -notmatch '^\d+$') {
            Aviso "no he podido comprobar si hay otras bases de datos: NO desinstalo PostgreSQL"
        }
        elseif ([int]$otras -gt 0) {
            Aviso "en este cluster quedan $otras bases de datos que no son de esta aplicacion:"
            foreach ($n in ($lista -split "`n")) { if ($n.Trim()) { Write-Host "     - $($n.Trim())" } }
            Aviso "PostgreSQL se queda instalado. Desinstalarlo se llevaria esos datos por delante."
        }
        else {
            # Dos vias, y las dos hacen falta porque tambien son dos las de instalar (paso 2): winget
            # si fue winget quien lo puso, y el desinstalador que deja EDB en su propia carpeta si el
            # paquete se bajo directamente porque winget no pudo.
            $id = $null
            if (Get-Command winget -ErrorAction SilentlyContinue) {
                # El identificador exacto que hay puesto, y no uno fijo: la version instalada puede no
                # ser la 18 que instala este mismo guion.
                $listado = LeerNativoD { winget list --source winget }
                $id = ($listado | Select-String 'PostgreSQL\.PostgreSQL\S*' |
                       ForEach-Object { $_.Matches[0].Value } | Select-Object -First 1)
            }

            # El de EDB: C:\Program Files\PostgreSQL\18\uninstall-postgresql.exe, y admite el mismo
            # modo desatendido que el instalador.
            # Con TryParse y no con [int] a secas: aqui un nombre de carpeta que no sea un numero no
            # puede llevarse por delante una desinstalacion hecha a medias.
            $suyo = Get-ChildItem "C:\Program Files\PostgreSQL\*\uninstall-postgresql.exe" `
                                  -ErrorAction SilentlyContinue |
                    Sort-Object { $v = 0; [void][int]::TryParse($_.Directory.Name, [ref]$v); $v } -Descending |
                    Select-Object -First 1 -ExpandProperty FullName

            if ($id -and ($Simular -or (EjecutarNativoD { winget uninstall --id $id --silent --disable-interactivity }))) {
                ResultadoD "PostgreSQL desinstalado ($id)"
            }
            elseif ($suyo -and ($Simular -or (EjecutarNativoD { & $suyo --mode unattended --unattendedmodeui none }))) {
                ResultadoD "PostgreSQL desinstalado con su propio desinstalador"
            }
            elseif ($id -or $suyo) {
                Aviso "no he podido desinstalar PostgreSQL. Hazlo desde 'Aplicaciones instaladas'"
            }
            else {
                Aviso "no encuentro como desinstalar PostgreSQL: hazlo desde 'Aplicaciones instaladas'"
            }
        }

        $env:PGPASSWORD = $null
    }

    # La provisional ya no tiene a que servir: o el cierre la cambio, o PostgreSQL se acaba de ir.
    if (-not $Simular) { BorrarClaveProvisional }

    # ── 4. Certificado del almacen de confianza ───────────────────────────────────────────────────

    Paso "4/8  Certificado del almacen de confianza"

    $certs = @(Get-ChildItem "Cert:\LocalMachine\Root" -ErrorAction SilentlyContinue |
               Where-Object { $_.Subject -match [regex]::Escape($Nombre) })

    if ($certs.Count -eq 0) {
        Igual "el certificado de $Nombre no estaba en el almacen de confianza"
    } else {
        foreach ($c in $certs) {
            HacerD { Remove-Item "Cert:\LocalMachine\Root\$($c.Thumbprint)" -Force } | Out-Null
        }
        ResultadoD "certificado de $Nombre retirado del almacen de confianza ($($certs.Count))"
    }

    # El de LocalMachine\My, que es donde New-SelfSignedCertificate lo dejo al crearlo.
    $propios = @(Get-ChildItem "Cert:\LocalMachine\My" -ErrorAction SilentlyContinue |
                 Where-Object { $_.Subject -match [regex]::Escape($Nombre) })
    if ($propios.Count -gt 0) {
        foreach ($c in $propios) {
            HacerD { Remove-Item "Cert:\LocalMachine\My\$($c.Thumbprint)" -Force } | Out-Null
        }
        ResultadoD "certificado de $Nombre retirado del almacen personal del equipo"
    }

    # ── 5. Archivo hosts ──────────────────────────────────────────────────────────────────────────

    Paso "5/8  Archivo hosts"

    # El archivo se lee UNA vez y entero: asi no queda ningun lector abierto sobre el hosts cuando
    # llega el momento de escribirlo.
    $lineasHosts = if (Test-Path $hosts) { @(Get-Content -Path $hosts -ErrorAction SilentlyContinue) }
                   else                  { @() }

    if (-not ($lineasHosts | Where-Object { $_ -like "*$marcaHosts*" })) {
        Igual "no habia ninguna linea de JudoAdministracion en el hosts"
    } elseif ($Simular) {
        Write-Host "   [simulado] quitaria del hosts las lineas marcadas con $marcaHosts" -ForegroundColor Yellow
    } else {
        # Aqui NO vale Set-Content. El proveedor de archivos de PowerShell 5.1 abre el hosts en modo
        # solo escritura y aun asi intenta leerlo para escribirlo, y en el hosts -que es un archivo
        # del sistema- eso acaba en "No se puede leer la secuencia" (GetContentWriterArgumentError)
        # sin haber escrito nada. WriteAllLines escribe el archivo de una vez, con .NET, sin pasar
        # por el proveedor.
        $limpio = [string[]]@($lineasHosts | Where-Object { $_ -notlike "*$marcaHosts*" })

        if (HacerD { [System.IO.File]::WriteAllLines($hosts, $limpio, [System.Text.Encoding]::ASCII) }) {
            Bien "linea de $Nombre quitada del hosts"
        } else {
            # Una linea de sobra en el hosts no deja nada roto -apunta a un nombre que ya no
            # responde-, y desde luego no es motivo para dejar la desinstalacion a medias. Se dice
            # como quitarla y se sigue con el cortafuegos y la carpeta del servicio.
            Aviso "no he podido escribir en $hosts. Abrelo como administrador y quita la linea"
            Aviso "  que termina en `"$marcaHosts`""
        }
    }

    # ── 6. Cortafuegos ────────────────────────────────────────────────────────────────────────────

    Paso "6/8  Cortafuegos"

    # Las del ping y la del programa las pone la pantalla de red de la aplicacion al configurar el
    # servidor.
    $reglas = @('JudoAdministracion-Api', 'JudoAdministracion-PostgreSQL-Bloqueado', 'JudoAdministracion-Entrenadores',
                'JudoAdministracion-Ping', 'JudoAdministracion-Api-Programa',
                'JudoAdministracion-Entrenadores-Programa', 'JudoAdministracion-Entrenadores-Dns',
                'JudoAdministracion-Pesaje', 'JudoAdministracion-Pesaje-Programa')
    $quitadas = 0
    foreach ($nombreRegla in $reglas) {
        if (Get-NetFirewallRule -Name $nombreRegla -ErrorAction SilentlyContinue) {
            if (HacerD { Remove-NetFirewallRule -Name $nombreRegla }) { $quitadas++ }
        }
    }
    if ($quitadas -gt 0) { ResultadoD "reglas del cortafuegos quitadas ($quitadas)" }
    else                 { Igual "no habia reglas de JudoAdministracion en el cortafuegos" }

    # ── 7. Configuracion de la aplicacion de escritorio ───────────────────────────────────────────
    #
    # Apunta a un servicio que ya no existe. Se quita solo si la escribio la instalacion: si alguien
    # la ha tocado a mano, es suya.

    Paso "7/8  Configuracion de la aplicacion de escritorio"

    if (-not (Test-Path $configApp)) {
        Igual "no hay configuracion de la aplicacion de escritorio que quitar"
    } elseif ((Get-Content $configApp -Raw) -match 'preparar-servidor') {
        if (HacerD { Remove-Item $configApp -Force }) {
            ResultadoD "appsettings.Local.json de la aplicacion eliminado"
        } else {
            Aviso "no he podido borrar $configApp"
        }
    } else {
        Aviso "hay un appsettings.Local.json que no escribio este guion: no lo toco"
        Aviso "  $configApp"
    }

    # ── 8. Carpetas ───────────────────────────────────────────────────────────────────────────────

    Paso "8/8  Carpetas"

    $carpetas = @($Dir, "$Dir.anterior", "$Dir.nuevo",
                  (Join-Path $env:ProgramData "JudoAdministracion\Copias"),
                  (Join-Path $env:ProgramData "JudoAdministracion\Assets"),
                  # El permiso del canal de YouTube (ver CuentaYouTube.cs)
                  (Join-Path $env:ProgramData "JudoAdministracion\Servidor"))

    foreach ($carpeta in $carpetas) {
        if (-not (Test-Path $carpeta)) { Igual "no existe $carpeta"; continue }

        if (BorrarCarpetaD $carpeta) { ResultadoD "borrada $carpeta"; continue }

        Aviso "no he podido borrar ${carpeta}: algo la tiene abierta todavia."

        # Que la carpeta se quede es un resto; que se quede el EJECUTABLE no lo es.
        #
        # Es lo unico que mira la aplicacion para saber si este equipo es un servidor
        # (InstaladorServidor.YaEstaInstalado y ServicioApiLocal.LocalizarBinario, doc 00 §8.1), asi
        # que dejarlo ahi convierte un equipo sin base de datos en un equipo al que la aplicacion
        # sigue tratando como el servidor de la competicion: le ofrece arrancar el servicio, le
        # esconde la instalacion y se niega a reinstalarla. Y es justo el archivo que suele estar en
        # uso, porque el motivo de que la carpeta no se borre es casi siempre que el propio servicio
        # todavia esta vivo.
        #
        # Un ejecutable en marcha no se puede borrar, pero SI se puede renombrar: lo permite NTFS, y
        # es el mismo camino por el que la aplicacion se sustituye a si misma al actualizarse.
        # Renombrado deja de ser el servicio para todo el mundo, y se va con la carpeta el dia que se
        # pueda borrar.
        $exe = Join-Path $carpeta "JudoAdministracion.Api.exe"

        if (Test-Path $exe) {
            Remove-Item "$exe.desinstalado" -Force -ErrorAction SilentlyContinue

            if (HacerD { Rename-Item -LiteralPath $exe -NewName "JudoAdministracion.Api.exe.desinstalado" }) {
                ResultadoD "ejecutable apartado: para la aplicacion, este equipo ya no es un servidor"
            } else {
                Aviso "  y tampoco he podido apartar el ejecutable, asi que la aplicacion seguira"
                Aviso "  tratando este equipo como el servidor hasta que la carpeta desaparezca."
            }
        }

        Aviso "  Reinicia el equipo cuando puedas y borra la carpeta a mano; nada mas depende de ella."
    }

    BorrarCredencialesAntiguas

    # ── Resumen ───────────────────────────────────────────────────────────────────────────────────

    Write-Host ""
    if ($Simular) {
        Write-Host "Simulacion terminada. No se ha cambiado nada." -ForegroundColor Yellow
        Write-Host "   Quita -Simular para hacerlo de verdad."
    } else {
        Write-Host "Este equipo ya no es el servidor de JudoAdministracion." -ForegroundColor Green
        if ($script:VolcadoFinal) {
            Write-Host "   El volcado de la base de datos esta en:  $($script:VolcadoFinal)"
        }
        Write-Host ""
        Write-Host "   La aplicacion de escritorio sigue instalada; se desinstala desde"
        Write-Host "   'Aplicaciones instaladas' como cualquier otro programa."
        Write-Host ""
        Write-Host "   Falta devolver la red, que es lo que le importa a quien use este equipo:" -ForegroundColor Yellow
        Write-Host "     powershell -ExecutionPolicy Bypass -File .\configurar-red.ps1 -Deshacer"
    }
    Write-Host ""
    exit 0
}

Write-Host ""
Write-Host "Preparacion del servidor de JudoAdministracion" -ForegroundColor Cyan
Write-Host "   servidor   $Nombre ($Ip), puerto $Puerto"
Write-Host "   base       $Bd"
Write-Host "   carpeta    $Dir"

# ── 1. Comprobaciones previas ─────────────────────────────────────────────────────────────────────

Paso "1/10  Comprobaciones previas"

if (-not $sqlRoles) {
    Fallo ("No encuentro Despliegue\01_roles.sql.`n" +
           "        Deberia estar junto a este guion (viene en el paquete api-win-x64) o en`n" +
           "        JudoAdministracion.Api\Despliegue\ si lo ejecutas desde el repositorio.")
}
Bien "guion de roles localizado en $sqlRoles"

if (-not (Test-Path $binario)) {
    Fallo "No encuentro el servicio en $Dir.`n        Descomprime ahi el paquete api-win-x64 (Documentacion/00) o indica otra carpeta con -Dir."
}
Bien "servicio encontrado en $Dir"

# La aplicacion de escritorio busca el servicio en Program Files por defecto para arrancarlo ella
# sola (Services/Servidor/ServicioApiLocal.LocalizarBinario; ver doc 00, §8.1). Si el paquete se ha
# descomprimido en otro sitio -Descargas es el caso tipico, de abrir el .zip a doble clic sin
# fijarse en el destino-, mejor pararse aqui que descubrirlo el dia del campeonato, cuando la
# aplicacion no encuentre el servicio sola.
$rutaRecomendada = Join-Path $env:ProgramFiles 'JudoAdministracionServidor'
if (([IO.Path]::GetFullPath($Dir)).TrimEnd('\') -ine $rutaRecomendada.TrimEnd('\')) {
    Fallo ("Esta carpeta es $Dir y deberia ser $rutaRecomendada (doc 00, apartado 8.1).`n" +
           "        Mueve ahi el paquete descomprimido y vuelve a ejecutar el guion.")
}

# ¿Servidor nuevo o ya configurado? Se decide antes de tocar la base de datos, porque de ello depende
# si las contraseñas de los roles se pueden cambiar o no.
$conservarConfig = (Test-Path $config) -and (-not $ForzarConfiguracion)

# La contrasena del certificado no se guarda en ningun otro sitio que la propia configuracion, asi
# que se recupera SIEMPRE que haya una: sin ella, reescribir la configuracion obligaria a rehacer el
# certificado y a repartirlo otra vez por los puestos, que es un precio absurdo por un archivo que
# esta ahi al lado.
if (Test-Path $config) {
    $cadenaExistente = LeerJson $config 'ConnectionString'
    if (-not $ClavePfx) { $ClavePfx = LeerJson $config 'CertificadoPassword' }
}

# Una configuracion que todavia apunta a judo_owner es una instalacion a medias, no una instalacion
# hecha. La que escribe el paso 6 lleva ese rol y la inicializacion puesta, y dura solo lo que tarda
# el paso 7 en crear el esquema: al terminar bien, el propio paso 7 la reescribe con judo_api. Si
# sigue ahi es que una ejecucion anterior se quedo por el camino.
#
# Conservarla seria lo peor de los dos mundos: el paso 7 se saltaria -o sea, el esquema seguiria sin
# crearse- y el servicio quedaria corriendo de forma permanente con el rol que puede alterarlo, que
# es justo lo que la separacion de roles existe para evitar. Asi que se rehace.
if ($conservarConfig -and $cadenaExistente -match 'Username=judo_owner') {
    $conservarConfig = $false
    $script:claveTokens = LeerJson $config 'ClaveFirmaTokens'
    Aviso "la configuracion anterior se quedo a medias: todavia apunta a judo_owner"
    Aviso "se rehace la inicializacion (paso 7); el certificado y la clave de tokens se conservan"
}

if ($conservarConfig) {
    Igual "hay configuracion previa: se conservara (la contrasena de la base, de la licencia)"
}
else { Bien "servidor nuevo: se generara la configuracion" }

# La licencia de este equipo, con las contraseñas de PostgreSQL del servidor. El guion no las ve: al
# binario se le piden el SQL del cierre (verificadores SCRAM, no contraseñas) y las de judo_owner y
# judo_api ya cifradas para este equipo. Ver preparar-servidor.sh, que explica el porqué. DelBinario
# esta definida arriba, antes de -Deshacer, que tambien la usa.
if (-not $Licencia) {
    $huella = (DelBinario @('--huella')).Salida
    if (-not $huella) { $huella = "(no he podido calcularlo)" }
    Fallo ("Falta la licencia de este equipo (-Licencia <archivo>).`n" +
           "        Pidela con el codigo de este equipo: $huella")
}
if (-not (Test-Path $Licencia)) { Fallo "No encuentro la licencia en $Licencia." }

# Cada llamada se comprueba por su codigo Y por su salida: un SQL vacio "se aplica" sin error y no
# hace nada, y eso no se puede descubrir despues.
function DelBinarioObligatorio ([string[]]$Argumentos, [string]$QueFalla) {
    $r = DelBinario $Argumentos
    if ($r.Codigo -ne 0 -or -not $r.Salida) {
        $porque = if ($r.Error) { $r.Error } else { "el binario ha terminado con codigo $($r.Codigo) y sin respuesta" }
        Fallo "${QueFalla}: $porque"
    }
    return $r.Salida
}

$sqlCierre        = DelBinarioObligatorio @('--licencia', $Licencia, '--sql-cierre') "La licencia no sirve para este servidor"
$sqlRolesLicencia = DelBinarioObligatorio @('--licencia', $Licencia, '--sql-contrasenas') "No he podido sacar de la licencia las contrasenas de los roles"
$ClaveOwner = DelBinarioObligatorio @('--licencia', $Licencia, '--clave-cifrada', 'judo_owner') "No he podido cifrar para este equipo la contrasena de judo_owner"
$ClaveApi   = DelBinarioObligatorio @('--licencia', $Licencia, '--clave-cifrada', 'judo_api') "No he podido cifrar para este equipo la contrasena de judo_api"
if ($ClaveOwner -notlike 'cifrado:*' -or $ClaveApi -notlike 'cifrado:*') {
    Fallo "No he podido preparar las contrasenas de la licencia para este equipo."
}
Bien "licencia de este equipo con las contrasenas del servidor"
$cerrado = $false

# ── 2. PostgreSQL ─────────────────────────────────────────────────────────────────────────────────

Paso "2/10  PostgreSQL"

function BuscarPsql {
    $enPath = Get-Command psql.exe -ErrorAction SilentlyContinue
    if ($enPath) { return $enPath.Source }
    # El instalador de EDB no toca el PATH: se busca la versión más alta instalada.
    Get-ChildItem "C:\Program Files\PostgreSQL\*\bin\psql.exe" -ErrorAction SilentlyContinue |
        Sort-Object { [int]($_.Directory.Parent.Name) } -Descending |
        Select-Object -First 1 -ExpandProperty FullName
}

$psql = BuscarPsql

# Si el PostgreSQL de este equipo ya esta cerrado con ESTA licencia. Lo dice el binario
# (--probar-cierre), que entra con las contrasenas de la licencia y mira las reglas de pg_hba.conf sin
# ensenar nada; ver preparar-servidor.sh, probar_cierre:
#
#   0   cerrado con esta licencia: la base de datos no se toca y no hace falta ninguna contrasena.
#   10  la licencia todavia no esta aplicada (un servidor de antes de la 1.0.0.57, o uno que nunca
#       llego al cierre): el camino normal, con la contrasena del superusuario y el cierre al final.
#   11  cerrado con esta licencia pero manipulado: se trata como uno sin cerrar -hace falta la
#       contrasena del superusuario- y el cierre del final lo deja otra vez como debe.
#   12  no responde, o no se sabe.
#
# Antes esto se DEDUCIA de "hay configuracion, responde y no me deja entrar", que es exactamente lo
# que se ve en un servidor antiguo sin cerrar con una contrasena del superusuario equivocada: el
# guion se saltaba la base de datos, los roles, el esquema y el cierre, dejaba una configuracion con
# una contrasena de judo_api que el rol no tenia y acababa en "Servidor preparado".
#
# Va ANTES de resolver la contrasena del superusuario: en un servidor cerrado no hace falta, y no hay
# por que preguntarla.
$script:estadoCierre  = 12
$script:detalleCierre = ""
function ProbarCierre {
    $r = DelBinario @('--licencia', $Licencia, '--probar-cierre', '5432', $Bd)
    $script:detalleCierre = $r.Error
    $script:estadoCierre  = if (@(0, 10, 11, 12) -contains $r.Codigo) { $r.Codigo } else { 12 }
}

if ($psql) {
    ProbarCierre
    if ($script:estadoCierre -eq 0) { $cerrado = $true }
    elseif ($script:estadoCierre -eq 11) {
        Aviso "PostgreSQL esta cerrado con esta licencia, pero lo han tocado:"
        if ($script:detalleCierre) { Aviso "  $($script:detalleCierre)" }
        Aviso "se vuelve a preparar y a cerrar; para eso hace falta la contrasena del superusuario"
    }
}

# La contrasena del superusuario se resuelve AQUI, antes de instalar nada, y el orden importa:
#
#   - Si PostgreSQL ya esta en este equipo, es la que se decidio el dia que se instalo.
#   - Si NO esta, este guion lo instala, y entonces esta contrasena no es la que "ya tiene" el
#     cluster sino LA QUE SE LE VA A PONER. Tiene que estar decidida antes de lanzar el instalador,
#     porque se le pasa a el.
#
# Antes se pedia despues de instalar, y ahi no habia forma de acertar: el instalador la habia
# preguntado por su cuenta, en su propio asistente.
#
# Si una ejecucion anterior instalo PostgreSQL y se quedo antes del cierre, la contrasena es la
# provisional que dejo guardada (ver GuardarClaveProvisional): se usa sola.
if (-not $cerrado -and -not $ClavePostgres) {
    $ClavePostgres = LeerClaveProvisional
    if ($ClavePostgres) { Bien "uso la contrasena provisional del superusuario de una instalacion anterior" }
}

# Si PostgreSQL se va a instalar ahora, la contraseña que se le pone al superusuario es provisional:
# el cierre del final la cambia por la de la licencia. Así que no se pregunta, se genera, y se guarda
# hasta el cierre por si algo se para antes.
if (-not $ClavePostgres -and -not $psql) {
    $ClavePostgres = GenerarClave
    GuardarClaveProvisional $ClavePostgres
}

# Si ya estaba, hace falta la suya, salvo en un servidor que el binario ha confirmado cerrado con esta
# licencia: ahi no se entra sin la de la licencia, y tampoco hace falta.
if (-not $cerrado -and -not $ClavePostgres -and -not $Si) {
    $segura = Read-Host "   Contrasena del superusuario '$Superusuario' de PostgreSQL" -AsSecureString
    $ClavePostgres = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($segura))
}

# Y sin ella no se sigue. Antes valia vacia con una configuracion previa, y eso era justo el camino
# por el que un servidor sin cerrar acababa "preparado" sin base de datos, sin roles y sin cierre.
# Solo se deja pasar cuando PostgreSQL no respondia (12): ahi no hay nada que decidir todavia, y la
# comprobacion de mas abajo dira si responde o no.
if (-not $cerrado -and -not $ClavePostgres -and $script:estadoCierre -ne 12) {
    Fallo ("Hace falta la contrasena del superusuario '$Superusuario' de PostgreSQL.`n" +
           "        Pasala en la variable de entorno JUDO_CLAVE_SUPERUSUARIO si lanzas este guion`n" +
           "        desde otro programa (o con -ClavePostgres, que se ve en la lista de procesos).")
}

# El instalador de EDB que se descarga cuando winget no puede, con su huella. La version va fijada
# a proposito y la huella es la que comprueba el propio manifiesto de winget: un instalador de 375
# MB que llega a medias, o cambiado, no se distingue de uno bueno hasta que la instalacion falla
# mucho mas adelante y por otro motivo. Al subir de version se cambian las tres lineas juntas, y el
# identificador de winget de mas abajo si cambia la version mayor.
$PgVersion = "18.6-3"
$PgUrl     = "https://get.enterprisedb.com/postgresql/postgresql-$PgVersion-windows-x64.exe"
$PgHuella  = "3BB55A421849FA5749FE807E45B05A9A7758A16389591EE0A41B7FCABF724B90"

function HuellaCoincide ($ruta, $huella) {
    if (-not (Test-Path $ruta)) { return $false }
    return ((Get-FileHash $ruta -Algorithm SHA256).Hash -eq $huella)
}

# Deja el instalador de EDB en disco y devuelve su ruta.
#
# Antes de descargar mira si ya esta: lo que diga -InstaladorPostgresql, una copia al lado de este
# guion, y la que dejo una ejecucion anterior en el temporal. Son 375 MB, y una instalacion que se
# prueba varias veces en el mismo equipo -o varios servidores en la misma sala- no tiene por que
# traerlos cada vez.
function ObtenerInstaladorPostgresql {
    $nombre = "postgresql-$PgVersion-windows-x64.exe"

    # Indicado a mano: se usa tal cual y sin comprobar la huella. Quien lo pasa sabe lo que pasa, y
    # puede ser a proposito otra version.
    if ($InstaladorPostgresql) {
        if (-not (Test-Path $InstaladorPostgresql)) {
            Fallo "No existe el instalador indicado en -InstaladorPostgresql: $InstaladorPostgresql"
        }
        Bien "instalador indicado a mano: $InstaladorPostgresql"
        return $InstaladorPostgresql
    }

    $cache = Join-Path $env:TEMP "judo-postgresql"
    foreach ($sitio in @((Join-Path $PSScriptRoot $nombre), (Join-Path $cache $nombre))) {
        if (HuellaCoincide $sitio $PgHuella) {
            Bien "instalador de PostgreSQL $PgVersion ya descargado ($sitio)"
            return $sitio
        }
    }

    New-Item -ItemType Directory -Path $cache -Force | Out-Null
    $destino = Join-Path $cache $nombre
    Remove-Item $destino -Force -ErrorAction SilentlyContinue

    Aviso "descargando PostgreSQL $PgVersion de EDB (unos 375 MB; tarda y no dice nada mientras)"

    # curl.exe viene con Windows desde la 1803, sigue redirecciones y sabe reintentar. Se llama por
    # su nombre completo a proposito: en PowerShell, "curl" a secas es un alias de Invoke-WebRequest.
    #
    # La llamada va con la preferencia de errores en Continue por el mismo motivo que las de psql:
    # con "Stop", cualquier cosa que curl escriba en la salida de error seria un error terminante en
    # vez de una descarga que no ha salido y de la que hay algo que contar.
    $curl   = Join-Path $env:SystemRoot "System32\curl.exe"
    $bajado = $false
    $queja  = ""

    if (Test-Path $curl) {
        $anterior = $ErrorActionPreference
        try {
            $ErrorActionPreference = "Continue"
            $queja  = (& $curl -L --fail --retry 3 --retry-delay 5 -s -S -o $destino $PgUrl 2>&1 |
                       Out-String).Trim()
            $bajado = ($LASTEXITCODE -eq 0)
        }
        finally { $ErrorActionPreference = $anterior }
    }
    else {
        # Sin curl.exe. Invoke-WebRequest sirve, pero su barra de progreso sobre una descarga de este
        # tamano la hace mucho mas lenta en PowerShell 5, asi que se apaga.
        $progreso = $ProgressPreference
        try {
            $ProgressPreference = "SilentlyContinue"
            Invoke-WebRequest -Uri $PgUrl -OutFile $destino -UseBasicParsing
            $bajado = $true
        }
        catch { $queja = $_.Exception.Message }
        finally { $ProgressPreference = $progreso }
    }

    if (-not $bajado) {
        Remove-Item $destino -Force -ErrorAction SilentlyContinue
        Fallo ("No he podido descargar PostgreSQL de $PgUrl.`n" +
               "        $queja`n" +
               "        Este equipo no llega a EDB. Descargalo en otro, dejalo aqui con este`n" +
               "        nombre exacto y vuelve a ejecutar el guion:`n" +
               "          $(Join-Path $PSScriptRoot $nombre)`n" +
               "        Si esta en otro sitio o es otra version, pasalo con -InstaladorPostgresql.`n" +
               "        O instalalo a mano (guia 01, 3.1).")
    }

    if (-not (HuellaCoincide $destino $PgHuella)) {
        Remove-Item $destino -Force -ErrorAction SilentlyContinue
        Fallo ("El instalador descargado no es el que se esperaba (la huella no coincide).`n" +
               "        No lo ejecuto. Vuelve a intentarlo, y si se repite instala PostgreSQL a`n" +
               "        mano (guia 01, 3.1).")
    }

    Bien "instalador descargado y comprobado"
    return $destino
}

if (-not $psql) {
    if ($SinPostgresql) {
        Fallo "PostgreSQL no esta instalado y se ha pedido -SinPostgresql. Instalalo a mano (guia 01, 3.1)."
    }

    # La contrasena viaja en la linea de ordenes del instalador, entre comillas dobles. Una comilla
    # doble dentro de ella la partiria en dos, asi que se dice ahora y no se descubre despues con un
    # cluster ya instalado y una contrasena que no es la que se penso.
    if ($ClavePostgres -match [char]34) {
        Fallo ("La contrasena del superusuario no puede llevar comillas dobles: hay que pasarsela al`n" +
               "        instalador de PostgreSQL en su linea de ordenes. Elige otra y vuelve a empezar.")
    }

    Aviso "PostgreSQL no esta instalado; se instala ahora SIN asistente (tarda unos minutos)"

    # Desatendido de verdad, y con la contrasena puesta desde aqui.
    #
    # Esto es lo que hace que la instalacion se pueda lanzar desde la aplicacion de escritorio, que
    # ejecuta este guion en una ventana oculta: con el asistente de EDB por delante no habia nadie
    # que lo rellenara, y la contrasena que se decidiera ahi no habria forma de saberla despues.
    #
    # Estos son los conmutadores del instalador de EDB (InstallBuilder). Van explicitos en vez de
    # dejarlos al manifiesto de winget, y son los mismos por las dos vias -winget se los pasa dentro
    # de --custom, y la descarga directa en su linea de ordenes-, para que el cluster salga igual sin
    # importar de donde haya venido el paquete:
    #
    #   --mode unattended --unattendedmodeui none   sin ventanas y sin preguntas
    #   --superpassword                             la contrasena del usuario postgres
    #   --serverport 5432                           el puerto que espera el resto del guion y la
    #                                               cadena de conexion que escribe el paso 6. Sin
    #                                               esto, un cluster anterior ocupando el 5432 haria
    #                                               que el instalador eligiera otro sin decir nada.
    #   --disable-components stackbuilder           Stack Builder no hace falta aqui y abre ventanas
    $comilla = [char]34
    $conmutadores = "--mode unattended --unattendedmodeui none --serverport 5432 " +
                    "--disable-components stackbuilder " +
                    "--superpassword $comilla$ClavePostgres$comilla"

    # Hay dos formas de conseguir el paquete y se prueban en este orden: winget, y si winget no
    # puede, descargarlo de EDB y ejecutarlo aqui.
    #
    # winget primero porque es lo que deja PostgreSQL registrado como paquete suyo, y de eso se
    # aprovecha la desinstalacion (-Deshacer).
    #
    # La descarga directa esta porque winget se queda sin poder bajarlo: su descargador recibe un
    # 403 de get.enterprisedb.com -"0x80190193 : Prohibido"- y se para ahi. El paquete SI esta en esa
    # direccion, y curl lo trae sin problema; es el descargador de winget el que se queda fuera. Sin
    # esta segunda via, una instalacion lanzada desde la aplicacion no tenia por donde seguir.
    $instalado = $false

    if (Get-Command winget -ErrorAction SilentlyContinue) {
        # Con la preferencia de errores en Continue, como las llamadas a psql y por lo mismo: si
        # winget escribe una sola linea en la salida de error, con "Stop" eso es un error terminante
        # y el guion se muere AQUI, sin llegar a la descarga directa que hay debajo. La salida sigue
        # yendo a la pantalla; lo unico que cambia es que no aborta.
        $anterior = $ErrorActionPreference
        try {
            $ErrorActionPreference = "Continue"
            winget install --id PostgreSQL.PostgreSQL.18 --silent `
                           --accept-package-agreements --accept-source-agreements `
                           --custom $conmutadores
            $codigoWinget = $LASTEXITCODE
        }
        finally { $ErrorActionPreference = $anterior }

        if ($codigoWinget -eq 0) { $instalado = $true }
        elseif (BuscarPsql) {
            # winget ha dado error PERO PostgreSQL ha quedado puesto: entonces el paquete se
            # descargo y lo que fallo vino despues. Descargarlo otra vez y ejecutarlo encima no
            # arregla eso, asi que no se hace. Si lo que hay sirve o no lo dice la comprobacion de
            # conexion que viene justo debajo, que es la que de verdad lo sabe.
            Aviso ("winget ha dado error (codigo $codigoWinget) pero PostgreSQL ha quedado puesto:" +
                   "`n        sigo y compruebo si responde.")
            $instalado = $true
        }
        else {
            Aviso ("winget no ha podido instalar PostgreSQL (codigo $codigoWinget).`n" +
                   "        No ha quedado nada puesto: se descarga el instalador de EDB y se sigue.")
        }
    }
    else { Aviso "no hay winget en este equipo; se descarga el instalador de EDB" }

    if (-not $instalado) {
        $instaladorEdb = ObtenerInstaladorPostgresql

        # Start-Process -Wait y no la llamada directa: al instalador hay que pasarle sus conmutadores
        # tal cual, en una sola cadena, y con el operador de llamada PowerShell partiria la contrasena
        # entrecomillada por su cuenta.
        #
        # El codigo puede volver vacio si el proceso ya no esta para preguntarle. Eso no es un fallo:
        # lo que decide es si ha aparecido psql, que se comprueba a continuacion.
        $proceso = Start-Process -FilePath $instaladorEdb -ArgumentList $conmutadores -Wait -PassThru
        $codigo  = $proceso.ExitCode

        if ($null -ne $codigo -and $codigo -ne 0) {
            Fallo ("El instalador de PostgreSQL ha terminado con error $codigo.`n" +
                   "        Lo que ha pasado esta en $env:TEMP\install-postgresql.log.`n" +
                   "        Instalalo a mano (guia 01, 3.1) y vuelve a ejecutar este guion.")
        }
    }

    $psql = BuscarPsql
    if (-not $psql) { Fallo "La instalacion no ha dejado psql.exe donde se esperaba." }

    $acabaDeInstalarse = $true
    Bien "PostgreSQL instalado"
}
Bien "psql en $psql"

# PGPASSWORD evita que psql pida la contraseña en cada llamada. Solo vive en este proceso.
$env:PGPASSWORD = $ClavePostgres

# Que responda, y que la contrasena valga, antes de seguir.
#
# Son dos cosas y las dos hacen falta aqui. El instalador vuelve cuando el servicio esta REGISTRADO,
# no cuando acepta conexiones, asi que recien instalado hay unos segundos en los que todo falla. Y
# una contrasena que no vale, si no se comprueba ahora, salta a mitad del paso 4 con un mensaje de
# psql que no dice que el problema era la contrasena.
#
# La llamada va con la preferencia de errores en Continue porque psql escribe en la salida de error
# hasta los avisos, y con "Stop" eso seria un error terminante en vez de un "todavia no".
function SuperusuarioResponde {
    $anterior = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & $psql -w -U $Superusuario -d postgres -tAc "SELECT 1" 2>&1 | Out-Null
        return ($LASTEXITCODE -eq 0)
    }
    finally { $ErrorActionPreference = $anterior }
}

$responde = $false
# En un servidor cerrado (confirmado arriba) no hay nada que esperar: ni se entra ni hace falta. Y sin
# contraseña tampoco: no va a entrar.
foreach ($intento in $(if ($ClavePostgres -and -not $cerrado) { 1..12 } else { @() })) {
    if (SuperusuarioResponde) { $responde = $true; break }
    Start-Sleep -Seconds 5
}

# No respondia al principio y puede que ahora si: un servidor ya cerrado que estaba arrancando. Se le
# vuelve a preguntar al binario antes de dar por perdida la entrada del superusuario.
if (-not $responde -and -not $cerrado -and -not $acabaDeInstalarse -and $script:estadoCierre -eq 12) {
    ProbarCierre
    if ($script:estadoCierre -eq 0) { $cerrado = $true }
}

if (-not $responde -and -not $cerrado) {
    if ($script:estadoCierre -eq 11) {
        Fallo ("PostgreSQL esta cerrado con esta licencia pero manipulado, y no entro como superusuario`n" +
               "        para volver a cerrarlo. Hace falta su contrasena (la de la licencia, que tiene`n" +
               "        quien la emite), en la variable de entorno JUDO_CLAVE_SUPERUSUARIO.")
    }
    if (-not $ClavePostgres) {
        Fallo ("PostgreSQL no responde, o no deja entrar sin contrasena.`n" +
               "        Comprueba que el servicio de PostgreSQL esta arrancado (services.msc) y vuelve a`n" +
               "        lanzar el guion; si pide contrasena, pasala en JUDO_CLAVE_SUPERUSUARIO.")
    }
    if ($acabaDeInstalarse) {
        Fallo ("PostgreSQL se acaba de instalar pero no acepta la contrasena que se le ha dado.`n" +
               "        Quitalo desde 'Aplicaciones instaladas' e instalalo a mano con su asistente`n" +
               "        (guia 01, 3.1): ahi eliges la contrasena, y despues la escribes en la`n" +
               "        pantalla de la aplicacion.")
    }

    Fallo ("PostgreSQL no deja entrar con esa contrasena de '$Superusuario' (o no responde).`n" +
           "        Es la que se decidio al instalar PostgreSQL en este equipo, no ninguna de la`n" +
           "        aplicacion." + $(if ($script:detalleCierre) { "`n        Comprobacion del cierre: $($script:detalleCierre)" } else { "" }))
}

function PsqlSuper {
    param([string]$Base = "postgres", [string[]]$Argumentos)
    & $psql -U $Superusuario -d $Base -v ON_ERROR_STOP=1 @Argumentos
    if ($LASTEXITCODE -ne 0) { Fallo "psql ha fallado (codigo $LASTEXITCODE)." }
}
function PsqlValor {
    param([string]$Base = "postgres", [string]$Consulta)
    $v = & $psql -U $Superusuario -d $Base -tAc $Consulta
    if ($LASTEXITCODE -ne 0) { Fallo "psql ha fallado (codigo $LASTEXITCODE)." }
    return ($v | Out-String).Trim()
}

$escuchaPg = "?"
if ($cerrado) {
    Igual "PostgreSQL en marcha y ya cerrado con esta licencia (comprobado): la base de datos no se toca"
    Paso "3/10  Base de datos `"$Bd`""
    Igual "servidor cerrado con la licencia: ya existe, no se toca"
    Paso "4/10  Roles y extensiones"
    Igual "servidor cerrado con la licencia: ya estan, no se tocan"
}
else {
$version = (PsqlValor -Consulta "SHOW server_version;").Split(".")[0]
Bien "PostgreSQL $version responde"

# ── 3. Base de datos ──────────────────────────────────────────────────────────────────────────────

Paso "3/10  Base de datos `"$Bd`""

if ((PsqlValor -Consulta "SELECT 1 FROM pg_database WHERE datname = '$Bd';") -eq "1") {
    Igual "ya existe, no se toca"
}
else {
    # Las comillas dobles alrededor del nombre son imprescindibles: sin ellas PostgreSQL pasa el
    # nombre a minusculas y la cadena de conexion de la aplicacion, que pide "JudoAdministracion",
    # no la encontraria. Pero NO pueden ir en un argumento -c: Windows PowerShell reconstruye la
    # linea de comandos para el ejecutable nativo, y una comilla doble incrustada dentro de ese
    # argumento se pierde por el camino. El sintoma es silencioso: psql no da ningun error, crea la
    # base de datos igual, solo que sin comillas y por tanto en minusculas ("judoadministracion"),
    # y el fallo no salta hasta la comprobacion de la codificacion de aqui abajo, que ya no
    # encuentra ninguna fila con el nombre exacto que busca.
    #
    # La solucion es la misma que ya usa 01_roles.sql: pasar el nombre por -v y dejar que sea psql,
    # leyendo un archivo con -f, quien interprete :"bd" como identificador entrecomillado. Dentro
    # de un archivo no hay linea de comandos de por medio, asi que el problema no se puede dar.
    #
    # La ordenacion, en castellano SIEMPRE, y no la que traiga el cluster: el instalador de EDB la
    # toma del Windows, y en uno en ingles la enye queda mezclada con la N en todos los listados. Se
    # prueba primero la de ICU, que no depende del sistema (PostgreSQL 15 o posterior), y despues
    # la de Windows por sus dos nombres. Una que no exista es un error limpio que no crea nada, asi
    # que se pasa a la siguiente; la ultima es la de siempre, sin ordenacion propia, y si esa falla
    # es por otra cosa y PsqlSuper lo dice.
    $sqlCrear = Join-Path $env:TEMP "judo-crear-bd.sql"
    $ordenaciones = @(
        @{ Clausula = "LOCALE_PROVIDER icu ICU_LOCALE 'es-ES' ";  Nombre = "ICU es-ES" },
        @{ Clausula = "LOCALE 'es-ES' ";                          Nombre = "es-ES de Windows" },
        @{ Clausula = "LOCALE 'Spanish_Spain.1252' ";             Nombre = "Spanish_Spain de Windows" })
    $creadaCon = $null
    try {
        foreach ($ordenacion in $ordenaciones) {
            Set-Content -Path $sqlCrear -Encoding ascii -Value ('CREATE DATABASE :"bd" ENCODING ''UTF8'' ' + $ordenacion.Clausula + 'TEMPLATE template0;')
            $anterior = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            & $psql -U $Superusuario -d postgres -v ON_ERROR_STOP=1 -v "bd=$Bd" -f $sqlCrear 2>&1 | Out-Null
            $codigoCrear = $LASTEXITCODE
            $ErrorActionPreference = $anterior
            if ($codigoCrear -eq 0) { $creadaCon = $ordenacion.Nombre; break }
        }
        if (-not $creadaCon) {
            Aviso "no hay ordenacion castellana en este PostgreSQL: se crea con la del sistema"
            Set-Content -Path $sqlCrear -Encoding ascii -Value 'CREATE DATABASE :"bd" ENCODING ''UTF8'' TEMPLATE template0;'
            PsqlSuper -Argumentos @("-v", "bd=$Bd", "-f", $sqlCrear)
            $creadaCon = "la del sistema"
        }
    }
    finally {
        Remove-Item $sqlCrear -Force -ErrorAction SilentlyContinue
    }
    Bien "creada con codificacion UTF8 y ordenacion $creadaCon"
}

$codificacion = PsqlValor -Consulta "SELECT pg_encoding_to_char(encoding) FROM pg_database WHERE datname = '$Bd';"
if ($codificacion -ne "UTF8") { Fallo "La base de datos esta en $codificacion y debe estar en UTF8." }
Bien "codificacion UTF8"

# La ordenacion decide como se listan los apellidos. Con "C", los acentuados se van todos al final.
#
# La comparacion se hace DENTRO de PostgreSQL y solo vuelve "ok" o "no": ni la consulta que va ni el
# resultado que viene llevan una sola letra acentuada. Entre psql y PowerShell hay dos conversiones
# de codificacion -la pagina de codigos de la consola al leer la salida, y la del propio guion al
# leerse a si mismo si se guardo sin BOM- y cualquiera de las dos basta para que "Avila" con tilde
# deje de coincidir consigo mismo y el aviso salte con una ordenacion que en realidad era correcta.
# Las mayusculas y minusculas acentuadas van escritas con escapes U&'\00C1' de SQL, que son ASCII.
# Nuria y Ozores estan para pillar la ordenacion inglesa: ahi la enye va con la N y Nunyo sale antes
# que Nuria; sin ellas la lista daba "ok" tambien en ingles.
$sqlOrden = "SELECT CASE WHEN (SELECT string_agg(x, '|' ORDER BY x) FROM (VALUES " +
            "(U&'\00C1vila'),('Alicante'),('Zamora'),(U&'\00D1u\00F1o'),('Nuria'),('Ozores')) t(x)) = " +
            "U&'Alicante|\00C1vila|Nuria|\00D1u\00F1o|Ozores|Zamora' THEN 'ok' ELSE 'no' END;"

if ((PsqlValor -Base $Bd -Consulta $sqlOrden) -eq "ok") { Bien "ordenacion correcta para castellano" }
else {
    $intercalacion = PsqlValor -Consulta "SELECT datcollate FROM pg_database WHERE datname = '$Bd';"
    Aviso "ordenacion dudosa: la base esta creada con la intercalacion $intercalacion"
    Aviso "los listados saldran con los acentos fuera de sitio (guia 01, 3.2)"
}

# ── 4. Roles y extensiones ────────────────────────────────────────────────────────────────────────

Paso "4/10  Roles y extensiones"

# Roles y permisos, sin contraseñas (rotar_claves=off), y enseguida las de la licencia para judo_owner
# y judo_api. La del superusuario va con el cierre del final: el guion entra con él por contraseña.
PsqlSuper -Base $Bd -Argumentos @("-q", "-v", "rotar_claves=off", "-v", "bd=$Bd", "-f", $sqlRoles)
$temporalRoles = Join-Path $env:TEMP ("judo-roles-" + [guid]::NewGuid().ToString('N') + ".sql")
[IO.File]::WriteAllText($temporalRoles, $sqlRolesLicencia, (New-Object System.Text.UTF8Encoding($false)))
try { PsqlSuper -Argumentos @("-q", "-f", $temporalRoles) | Out-Null }
finally { Remove-Item $temporalRoles -Force -ErrorAction SilentlyContinue }
Bien "judo_owner y judo_api listos, con las contrasenas de la licencia"

# Objetos que ya estaban ahi y no son de judo_owner.
#
# Pasa siempre que se reutiliza una base de datos anterior: las tablas las creo otra cuenta -la
# personal, o el propio postgres de una instalacion vieja- y, aunque el paso 3 ponga la BASE a
# nombre de judo_owner, los objetos de dentro siguen siendo del otro. El primer arranque del paso 7
# se cae entonces con un error que no dice de donde viene:
#
#     SqlState: 42501   MessageText: must be owner of table paises
#
# Reasignarlos NO toca los datos, solo quien consta como dueno. Y se hace objeto a objeto y no con
# REASSIGN OWNED, que ademas de la base actual arrastra los objetos COMPARTIDOS del cluster: si la
# cuenta que los creo es superusuario, se llevaria por delante la propiedad de postgres, template0 y
# template1.
$consultaAjenos = "SELECT count(*) FROM (" +
    "SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace " +
     "WHERE n.nspname = 'public' AND c.relkind IN ('r','p','S','v','m','f') " +
       "AND c.relowner <> 'judo_owner'::regrole " +
    "UNION ALL " +
    "SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace " +
     "WHERE n.nspname = 'public' AND p.proowner <> 'judo_owner'::regrole) t;"

$ajenos = [int](PsqlValor -Base $Bd -Consulta $consultaAjenos)

if ($ajenos -gt 0) {
    # Por archivo y no con -c: lleva bloques DO $$ ... $$ y comillas simples a varios niveles, y la
    # linea de comandos de Windows no es sitio para eso (ver el comentario del paso 3).
    $sqlDuenos = Join-Path $env:TEMP "judo-duenos.sql"
    Set-Content -Path $sqlDuenos -Encoding ascii -Value @'
BEGIN;
ALTER SCHEMA public OWNER TO judo_owner;

DO $$
DECLARE r record;
BEGIN
    -- Tablas y vistas primero: las secuencias de columnas serial cambian de dueno con su tabla y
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
'@
    try {
        PsqlSuper -Base $Bd -Argumentos @("-q", "-f", $sqlDuenos)
    }
    finally {
        Remove-Item $sqlDuenos -Force -ErrorAction SilentlyContinue
    }
    Bien "$ajenos objetos que eran de otra cuenta pasan a judo_owner (los datos no se tocan)"
}
else {
    Bien "todo el esquema es de judo_owner"
}

$extensiones = PsqlValor -Base $Bd -Consulta "SELECT string_agg(extname, ', ' ORDER BY extname) FROM pg_extension WHERE extname IN ('unaccent','pgcrypto');"
if ($extensiones -ne "pgcrypto, unaccent") { Fallo "Faltan extensiones ($extensiones). Reinstala PostgreSQL incluyendo los modulos contrib." }
Bien "extensiones unaccent y pgcrypto instaladas"

# Se mira ahora, que todavia se puede entrar; se comprueba en el paso 9.
$escuchaPg = PsqlValor -Consulta "SHOW listen_addresses;"
}

# ── 5. Certificado HTTPS ──────────────────────────────────────────────────────────────────────────

Paso "5/10  Certificado HTTPS"

if ($RegenerarCertificado -and $conservarConfig) {
    Fallo "-RegenerarCertificado cambia la contrasena del .pfx y la configuracion existente se`n        quedaria con la vieja. Anade -ForzarConfiguracion (cierra las sesiones abiertas) o`n        pasa -ClavePfx con la contrasena actual."
}

if ((Test-Path $pfx) -and (-not $RegenerarCertificado)) {
    Igual "$Nombre.pfx ya existe, no se regenera (-RegenerarCertificado para rehacerlo)"
    if (-not $ClavePfx) { Aviso "no conozco su contrasena: la configuracion conservara la que ya tenga" }
}
else {
    if (-not $ClavePfx) { $ClavePfx = GenerarClave }

    # New-SelfSignedCertificate en lugar de openssl: es nativo de Windows y no obliga a instalar Git
    # solo para esto. Todos los nombres por los que se puede llegar al servidor van en el SAN; si
    # falta uno, el cliente que use ese nombre rechaza la conexion. localhost es el del anfitrion.
    $certificado = New-SelfSignedCertificate `
        -Subject "CN=$Nombre" `
        -CertStoreLocation "Cert:\LocalMachine\My" `
        -NotAfter (Get-Date).AddYears(5) `
        -KeyExportPolicy Exportable `
        -KeyLength 2048 `
        -KeyAlgorithm RSA `
        -HashAlgorithm SHA256 `
        -KeyUsage DigitalSignature, KeyEncipherment `
        -TextExtension @(
            "2.5.29.37={text}1.3.6.1.5.5.7.3.1",
            "2.5.29.17={text}DNS=$Nombre&DNS=localhost&IPAddress=$Ip&IPAddress=127.0.0.1")

    Export-PfxCertificate -Cert $certificado -FilePath $pfx `
        -Password (ConvertTo-SecureString -String $ClavePfx -Force -AsPlainText) | Out-Null

    # El .crt se reparte a los puestos y ahi lo consumen tambien Linux y macOS, asi que se exporta en
    # PEM (base 64) y no en DER: certutil -encode es lo que hace la conversion.
    $temporalDer = Join-Path $env:TEMP "$Nombre.der"
    Export-Certificate -Cert $certificado -FilePath $temporalDer -Type CERT | Out-Null
    & certutil -encode $temporalDer $crt | Out-Null
    Remove-Item $temporalDer -Force

    Bien "certificado emitido para $Nombre, localhost, $Ip y 127.0.0.1"
    Bien "valido 5 anos"
}

# Este equipo confia en su propio certificado salvo que se diga lo contrario. Hace falta siempre que
# aqui vaya a correr tambien la aplicacion de escritorio -el caso normal, el anfitrion- y no estorba
# cuando no: es un certificado emitido en esta misma maquina hace un momento.
if ($SinConfianza) {
    Aviso "certificado sin instalar como raiz de confianza (-SinConfianza)"
    Aviso "si este equipo ejecuta la aplicacion, no podra conectarse a su propio servidor"
}
else {
    Import-Certificate -FilePath $crt -CertStoreLocation "Cert:\LocalMachine\Root" | Out-Null
    Bien "certificado instalado como raiz de confianza de este equipo"
}

# ── 6. Configuración del servicio ─────────────────────────────────────────────────────────────────

Paso "6/10  Configuracion del servicio"

function EscribirConfiguracion {
    param([string]$Usuario, [string]$Clave, [bool]$Inicializar)

    EscribirTexto $config @"
{
    "//": [
        "Generado por preparar-servidor.ps1.",
        "Configuracion REAL de este equipo: contrasena de la base de datos y clave de firma de",
        "tokens. No se sube a git y no la incluye ningun instalador.",
        "Ver Documentacion/01-Guia-de-Instalacion.md, 3.5."
    ],
    "Servidor": {
        "Url": "https://0.0.0.0:$Puerto",
        "CertificadoPfx": "$Nombre.pfx",
        "CertificadoPassword": "$ClavePfx",
        "ConnectionString": "Host=localhost;Port=5432;Database=$Bd;Username=$Usuario;Password=$(Proteger $Clave)",
        "ClaveFirmaTokens": "$script:claveTokens",
        "HorasValidezToken": 16,
        "IpsAnfitrion": [],
        "InicializarBaseDeDatos": $($Inicializar.ToString().ToLower())
    }
}
"@
}

if ($conservarConfig) {
    Igual "appsettings.Local.json ya existe, se conserva (-ForzarConfiguracion para reescribirlo)"

    # Salvo la contraseña de la base, que pasa a ser la de la licencia: un servidor de antes de la
    # 1.0.0.57 tenía otra, y después del cierre solo vale esta.
    # ReadAllText y no Get-Content: Windows PowerShell 5.1 lee un UTF-8 sin BOM como ANSI, y al
    # reescribirlo en UTF-8 las tildes que hubiera quedarian codificadas dos veces.
    $textoConfig = [IO.File]::ReadAllText($config)
    if ($textoConfig -match '"ConnectionString"[^"]*"[^"]*Username=judo_api;') {
        $textoConfig = [regex]::Replace($textoConfig,
            '("ConnectionString"[^"]*"[^"]*Password=)[^"]*', { param($m) $m.Groups[1].Value + $ClaveApi })
        [IO.File]::WriteAllText($config, $textoConfig, (New-Object System.Text.UTF8Encoding($false)))
        Bien "contrasena de la base de datos tomada de la licencia"
    }
    else { Aviso "la configuracion existente no usa judo_api; relanza con -ForzarConfiguracion" }
    Aviso "la clave de firma de tokens NO se toca: cambiarla cerraria todas las sesiones abiertas"
}
else {
    if (-not $ClavePfx) {
        Fallo "No puedo escribir la configuracion sin la contrasena del certificado.`n        Usa -ClavePfx <contrasena> o -RegenerarCertificado."
    }
    # Larga y estable: si cambia entre reinicios, todas las sesiones abiertas dejan de valer y hay
    # que volver a entrar en los cinco puestos. Por eso, si se ha podido recuperar de la
    # configuracion anterior, se reutiliza en vez de generar otra.
    if (-not $script:claveTokens) {
        $bytes = New-Object byte[] 48
        [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
        $script:claveTokens = [Convert]::ToBase64String($bytes)
    }

    if ($cerrado) {
        # En un servidor ya cerrado el paso 7 no se ejecuta -el esquema ya esta, y el superusuario no
        # se puede usar-, asi que nadie pasaria despues la configuracion de judo_owner a judo_api: el
        # servicio se quedaria para siempre con el rol que puede alterar el esquema y la inicializacion
        # puesta. Se escribe directamente la definitiva. La contrasena de judo_api es la de la
        # licencia, que es la que tiene el rol: el binario acaba de confirmar que el servidor esta
        # cerrado con ESTA licencia.
        EscribirConfiguracion -Usuario "judo_api" -Clave $ClaveApi -Inicializar $false
        Bien "escrita con el rol judo_api, sin inicializacion (servidor ya cerrado: el esquema ya esta)"
    }
    else {
        EscribirConfiguracion -Usuario "judo_owner" -Clave $ClaveOwner -Inicializar $true
        Bien "escrita con el rol judo_owner, para crear el esquema en el primer arranque"
    }
}

# La carpeta de imagenes que se puede tocar en este equipo: el logo de la federacion, el pie de
# patrocinadores de los informes y las banderas de clubes, comunidades y paises. La aplicacion la
# siembra sola con lo que trae dentro la primera vez que genera un informe; aqui solo se crea, para
# que este a la vista desde el primer momento y no aparezca a mitad de competicion.
#
# Va FUERA de la carpeta del programa a proposito. Al actualizar, el instalador sobrescribe esa
# carpeta entera y se llevaria por delante el logo que haya puesto la federacion.
$carpetaAssets = Join-Path $env:ProgramData "JudoAdministracion\Assets"

if (Test-Path $carpetaAssets) {
    Igual "la carpeta de imagenes ya existe: $carpetaAssets"
} else {
    try {
        New-Item -ItemType Directory -Path $carpetaAssets -Force | Out-Null
        Bien "creada la carpeta de imagenes: $carpetaAssets"
        Bien "  ahi se dejan logo.png y sponsors.png para cambiarlos sin reinstalar nada"
    } catch {
        # No es motivo para parar la instalacion: sin carpeta, los informes usan las imagenes que la
        # aplicacion lleva dentro, que es como se ha comportado siempre.
        Aviso "no he podido crear $carpetaAssets; los informes usaran las imagenes de fabrica"
    }
}

# Permiso de modificacion para los usuarios normales, y esto NO es opcional.
#
# En esta carpeta escriben dos procesos con identidades distintas: el servicio, que corre como SYSTEM
# y es quien la siembra al arrancar, y la aplicacion de escritorio, que corre como el usuario que ha
# iniciado sesion y es la que actualiza las banderas y guarda el logo. Con los permisos que trae
# ProgramData por omision, un usuario normal puede crear archivos suyos pero NO sobrescribir los que
# dejo SYSTEM, asi que "Actualizar banderas" fallaria archivo por archivo sin que se vea por que.
#
# Se aplica exista o no la carpeta: una instalacion anterior a esto la tiene sin el permiso.
# S-1-5-32-545 es el grupo "Usuarios" por su SID, que es el mismo en cualquier idioma de Windows;
# por su nombre fallaria en un Windows en ingles.
if (Test-Path $carpetaAssets) {
    try {
        & icacls $carpetaAssets /grant '*S-1-5-32-545:(OI)(CI)M' /T /C | Out-Null
        if ($LASTEXITCODE -eq 0) { Bien "permiso de escritura para los usuarios en la carpeta de imagenes" }
        else { Aviso "icacls ha devuelto $LASTEXITCODE al dar permisos sobre $carpetaAssets" }
    } catch {
        Aviso "no he podido dar permiso de escritura sobre $carpetaAssets; actualizar banderas desde la aplicacion podria fallar"
    }
}

# ── 7. Esquema, datos básicos y disparadores ───────────────────────────────────────────────────────

Paso "7/10  Esquema y datos basicos"

function EsperarServicio {
    param([int]$Segundos = 40)
    for ($i = 0; $i -lt $Segundos; $i++) {
        try {
            $r = Invoke-RestMethod "https://localhost:$Puerto/api/estado" -TimeoutSec 3
            if ($r.estado -eq "ok") { return $true }
        } catch { Start-Sleep -Seconds 1 }
    }
    return $false
}

if ($SinEsquema) {
    Aviso "omitido por -SinEsquema"
}
elseif ($cerrado) {
    Igual "servidor cerrado con la licencia: el esquema ya esta"
}
elseif ($conservarConfig) {
    Igual "se conserva la configuracion existente: no se relanza la inicializacion"
    Aviso "si esta es una actualizacion con cambios de esquema, sigue la guia 01, 7"
}
else {
    # El primer arranque es el que crea las tablas, las funciones de sorteo y propagacion, los
    # disparadores de tiempo real y siembra los datos basicos. Se lanza aqui, se espera a que
    # responda y se para: asi el tecnico no tiene que hacer el baile a mano.
    Write-Host "   arrancando el servicio para inicializar (puede tardar unos segundos)..."

    $registro = Join-Path $env:TEMP "judo-inicializacion.log"
    # WorkingDirectory es imprescindible: el servicio busca su configuracion y el .pfx por ruta
    # relativa, y arrancado desde otro sitio no encuentra ninguno de los dos.
    $proceso = Start-Process -FilePath $binario -WorkingDirectory $Dir -PassThru `
                             -RedirectStandardOutput $registro -RedirectStandardError "$registro.err" `
                             -WindowStyle Hidden

    # Para que Invoke-RestMethod valide el certificado hace falta confiar en el. Con el paso 5 por
    # defecto ya se confia; solo cuando se ha pedido -SinConfianza hay que confiar durante esta
    # comprobacion y deshacerlo al terminar.
    $confianzaTemporal = $false
    if ($SinConfianza) {
        $importado = Import-Certificate -FilePath $crt -CertStoreLocation "Cert:\LocalMachine\Root"
        $confianzaTemporal = $true
    }

    $listo = EsperarServicio

    if (-not $proceso.HasExited) { Stop-Process -Id $proceso.Id -Force }
    if ($confianzaTemporal) {
        Remove-Item "Cert:\LocalMachine\Root\$($importado.Thumbprint)" -Force -ErrorAction SilentlyContinue
    }

    if (-not $listo) {
        Write-Host ""
        Write-Host "El servicio no llego a responder. Sus ultimas lineas:" -ForegroundColor Red
        if (Test-Path $registro)       { Get-Content $registro       -Tail 20 }
        if (Test-Path "$registro.err") { Get-Content "$registro.err" -Tail 20 }
        Fallo "Inicializacion fallida. Los fallos frecuentes estan en la guia 01, 9."
    }

    $tablas   = [int](PsqlValor -Base $Bd -Consulta "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public';")
    $paises   = [int](PsqlValor -Base $Bd -Consulta "SELECT count(*) FROM paises;")
    $usuarios = [int](PsqlValor -Base $Bd -Consulta "SELECT count(*) FROM usuarios;")

    if ($tablas -lt 14) { Fallo "Solo hay $tablas tablas; se esperaban 14 o mas." }
    if ($paises -eq 0)  { Fallo "La siembra de datos basicos no ha dejado paises." }
    Bien "esquema listo: $tablas tablas, $paises paises, $usuarios usuario(s)"

    # Y ahora la configuracion definitiva: el rol que solo lee y escribe datos, sin inicializacion.
    # Los dos cambios van juntos; con judo_api e inicializacion activada, el arranque falla con
    # permiso denegado (guia 01, 3.6).
    EscribirConfiguracion -Usuario "judo_api" -Clave $ClaveApi -Inicializar $false
    Bien "configuracion cambiada al rol judo_api, sin inicializacion"

    # Que judo_api pueda leer y NO tocar el esquema es la comprobacion que justifica los dos roles.
    # Con SET ROLE desde el superusuario: la contraseña de judo_api viene en la licencia y este guion
    # no la conoce. Lo que se comprueba son los permisos, y SET ROLE pasa a tener los de judo_api.
    & $psql -U $Superusuario -d $Bd -v ON_ERROR_STOP=1 -tAc "SET ROLE judo_api; SELECT count(*) FROM eventos;" | Out-Null
    if ($LASTEXITCODE -eq 0) { Bien "judo_api puede leer los datos" }
    else                     { Fallo "judo_api no puede leer. Revisa el paso 4." }

    # Esta comprobacion tiene que poder FALLAR sin matar el guion: lo correcto es que psql termine
    # con "permiso denegado" en su stderr, y con $ErrorActionPreference = Stop (arriba del todo),
    # un 2>&1 convierte cada linea de stderr en un registro de error que se propaga como excepcion
    # terminante en el momento en que se crea -antes incluso de llegar al Out-Null que deberia
    # tragarsela-. Por eso se baja a Continue solo para estas dos llamadas: aqui SI queremos leer
    # $LASTEXITCODE en vez de que una excepcion decida por nosotros.
    $eapAnterior = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $psql -U $Superusuario -d $Bd -v ON_ERROR_STOP=1 -c "SET ROLE judo_api; CREATE TABLE comprobacion_permisos (x int);" 2>&1 | Out-Null
        $judoApiPuedeCrear = ($LASTEXITCODE -eq 0)
        if ($judoApiPuedeCrear) {
            & $psql -U $Superusuario -d $Bd -c "DROP TABLE IF EXISTS comprobacion_permisos;" 2>&1 | Out-Null
        }
    }
    finally {
        $ErrorActionPreference = $eapAnterior
    }
    if ($judoApiPuedeCrear) { Aviso "judo_api PUEDE crear tablas y no deberia. Revisa los permisos del paso 4." }
    else                    { Bien "judo_api no puede alterar el esquema (correcto)" }
}

# ── El cierre de PostgreSQL ───────────────────────────────────────────────────────────────────────
#
# Lo último que toca la base de datos: a partir de aquí ya no se entra sin la contraseña de la
# licencia, tampoco este guion. Ver preparar-servidor.sh y CierrePostgres.
#
# En UNA transaccion (-1): si algo falla a mitad no queda nada a medias -ni las contrasenas cambiadas
# con pg_hba.conf abierto, ni pg_hba.conf cerrado con contrasenas que no son las de la licencia-. -X
# para que un psqlrc de quien sea no se meta por medio.
if (-not $cerrado) {
    $temporalCierre = Join-Path $env:TEMP ("judo-cierre-" + [guid]::NewGuid().ToString('N') + ".sql")
    [IO.File]::WriteAllText($temporalCierre, $sqlCierre, (New-Object System.Text.UTF8Encoding($false)))
    try { PsqlSuper -Argumentos @("-X", "-q", "-1", "-f", $temporalCierre) | Out-Null }
    finally { Remove-Item $temporalCierre -Force -ErrorAction SilentlyContinue }
    $cerrado = $true
    $env:PGPASSWORD = $null
    Bien "PostgreSQL cerrado con la licencia: solo se entra con contrasena y desde este equipo"

    # La provisional ya no vale: el cierre acaba de poner al superusuario la de la licencia.
    BorrarClaveProvisional
}

# ── 8. La aplicación de escritorio de este equipo ─────────────────────────────────────────────────
#
# Lo normal es que el equipo servidor ejecute tambien la aplicacion: es el ANFITRION, el unico desde
# el que se pueden activar eventos (guia 01, 5). Ese papel no se declara en ninguna parte: se lo gana
# conectandose por localhost, asi que todo lo que hace falta es que su appsettings.Local.json apunte
# ahi. Escribirlo aqui es lo que evita el paso manual que antes habia que recordar.

Paso "8/10  Aplicacion de escritorio de este equipo"

if ($SinAplicacion) {
    Aviso "omitido por -SinAplicacion"
}
elseif (-not (Test-Path (Join-Path $DirAplicacion "JudoAdministracion.exe"))) {
    Aviso "la aplicacion de escritorio no esta instalada en $DirAplicacion"
    Aviso "si va a estarlo, instalala (guia 01, 4.1) y vuelve a lanzar este guion: se configurara sola"
}
elseif (-not $ClaveApi) {
    Aviso "no conozco la contrasena de judo_api, asi que no puedo escribir su configuracion"
    Aviso "vuelve a lanzar el guion sobre este mismo servidor y la recuperara de $config"
}
else {
    # ApiBaseUrl con localhost y no con el nombre del servidor: es exactamente lo que le identifica
    # como anfitrion. Y la cadena de conexion va con judo_api, el mismo rol con el que corre el
    # servicio: las pantallas que todavia no han pasado por la API solo hacen consultas y altas, y
    # ninguna toca el esquema, asi que no hay motivo para darle judo_owner a un programa de escritorio.
    #
    # Cifrada aqui si o si importa: la aplicacion no tiene permiso para reescribir este archivo, asi
    # que no podra cifrarlo por su cuenta como hace el servicio con el suyo.
    $claveApiApp = Proteger $ClaveApi
    if ($claveApiApp -notlike 'cifrado:*') {
        Aviso "no he podido cifrar la contrasena de judo_api: queda en claro en $configApp"
    }
    EscribirTexto $configApp @"
{
    "//": [
        "Generado por preparar-servidor.ps1.",
        "Este equipo es el SERVIDOR y a la vez el ANFITRION de la competicion.",
        "",
        "ApiBaseUrl con localhost -y no con $Nombre- es lo que le identifica como anfitrion",
        "y le habilita las operaciones que afectan a toda la red, como activar un evento.",
        "",
        "ConnectionString: la usan las pantallas que todavia no han pasado por la API. Va con el rol",
        "judo_api, el mismo con el que corre el servicio. En los puestos de la red va vacia.",
        "",
        "Ver Documentacion/01-Guia-de-Instalacion.md, 5."
    ],
    "ApiBaseUrl": "https://localhost:$Puerto",
    "ConnectionString": "Host=localhost;Port=5432;Database=$Bd;Username=judo_api;Password=$claveApiApp",
    "RutaApi": "$($Dir -replace '\\','\\')"
}
"@
    Bien "configurada como anfitrion en $DirAplicacion"
    Bien "apunta a https://localhost:$Puerto, con acceso directo a la base de datos"
}

# ── 9. Red de este equipo ─────────────────────────────────────────────────────────────────────────

Paso "9/10  Nombre del servidor y cortafuegos"

if ($SinHosts) {
    Igual "archivo hosts sin tocar (-SinHosts)"
}
elseif ((Test-Path $hosts) -and (Get-Content $hosts | Where-Object { $_ -like "*$marcaHosts*" })) {
    Igual "la linea de $Nombre ya esta en $hosts"
}
else {
    Add-Content -Path $hosts -Value "$Ip`t$Nombre`t$marcaHosts" -Encoding ASCII
    Bien "$Nombre -> $Ip en $hosts"
}

if ($SinCortafuegos) {
    Igual "cortafuegos sin tocar (-SinCortafuegos)"
}
else {
    # Las reglas llevan -Name propio para poder rehacerlas sin duplicarlas en cada ejecucion.
    foreach ($regla in @(
        @{ Nombre = 'JudoAdministracion-Api'
           Titulo = "JudoAdministracion API ($Puerto/tcp desde $subred)"
           Puerto = $Puerto; Accion = 'Allow'; Remoto = $subred; Protocolo = 'TCP' },
        @{ Nombre = 'JudoAdministracion-PostgreSQL-Bloqueado'
           Titulo = 'JudoAdministracion PostgreSQL (5432/tcp bloqueado desde la red)'
           Puerto = 5432;    Accion = 'Block'; Remoto = 'Any'; Protocolo = 'TCP' },
        # El servicio de entrenadores, que arranca la API y escucha en la segunda tarjeta, la del
        # router de los entrenadores (ver Servidor:UrlEntrenadores y la documentacion 04).
        @{ Nombre = 'JudoAdministracion-Entrenadores'
           Titulo = 'JudoAdministracion entrenadores (80/tcp desde 192.168.0.0/24)'
           Puerto = 80;      Accion = 'Allow'; Remoto = '192.168.0.0/24'; Protocolo = 'TCP' },
        # Y su DNS, para entrar por nombre (entrenadores.com; ver Servidor:NombreEntrenadores).
        @{ Nombre = 'JudoAdministracion-Entrenadores-Dns'
           Titulo = 'JudoAdministracion entrenadores DNS (53/udp desde 192.168.0.0/24)'
           Puerto = 53;      Accion = 'Allow'; Remoto = '192.168.0.0/24'; Protocolo = 'UDP' },
        # La web de pesaje: otro hijo de la API, en la red de la competicion y en su propio puerto
        # (ver Servidor:UrlPesaje y la documentacion 13). Desde que direcciones se abre lo limita el
        # propio servicio (Servidor:RangoPesaje); aqui solo se le abre el puerto a la subred.
        @{ Nombre = 'JudoAdministracion-Pesaje'
           Titulo = "JudoAdministracion pesaje (8444/tcp desde $subred)"
           Puerto = 8444;    Accion = 'Allow'; Remoto = $subred; Protocolo = 'TCP' }))
    {
        Remove-NetFirewallRule -Name $regla.Nombre -ErrorAction SilentlyContinue
        New-NetFirewallRule -Name $regla.Nombre -DisplayName $regla.Titulo `
            -Direction Inbound -Protocol $regla.Protocolo -LocalPort $regla.Puerto `
            -RemoteAddress $regla.Remoto -Action $regla.Accion -Profile Any | Out-Null
    }
    Bien "cortafuegos: $Puerto/tcp y 8444/tcp (pesaje) abiertos a $subred, 80/tcp y 53/udp a 192.168.0.0/24 (entrenadores), 5432/tcp cerrado desde la red"
}

# Que PostgreSQL no escuche en la red es la mitad importante del asunto, y no depende del
# cortafuegos sino de listen_addresses. De fabrica esta bien; se comprueba porque una instalacion
# heredada puede venir abierta.
if ($escuchaPg -eq "?") { Igual "listen_addresses no se ha podido mirar (servidor cerrado); se comprobo al instalar" }
elseif ($escuchaPg -eq "localhost" -or $escuchaPg -eq "127.0.0.1") { Bien "PostgreSQL escucha solo en local" }
else { Aviso "PostgreSQL escucha en `"$escuchaPg`" y deberia hacerlo solo en local (doc 02, 3.4)" }

# ── 10. Arranque automático y comprobación ────────────────────────────────────────────────────────

Paso "10/10  Arranque automatico"

# Se pone a falso solo si la comprobacion de aqui abajo se hace y no pasa. Con -SinTarea o
# -SinConfianza no se comprueba nada, y entonces no hay nada que declarar roto.
$script:servicioResponde = $true

if ($SinTarea) {
    Aviso "no se instala el arranque automatico (-SinTarea)"
    Aviso "la API habra que arrancarla a mano, o desde el boton de la propia aplicacion"
}
else {
    # Tarea programada y no servicio de Windows: el proyecto de la API es una aplicacion de consola
    # que no llama a UseWindowsService(), asi que registrada con sc.exe el Administrador de servicios
    # da error de tiempo de espera. Ver Documentacion/00, 5.1: ahi esta el cambio de una linea que
    # permitiria convertirla en servicio de verdad.
    $accion    = New-ScheduledTaskAction -Execute $binario -WorkingDirectory $Dir
    $disparador = New-ScheduledTaskTrigger -AtStartup
    $ajustes   = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries `
                    -DontStopIfGoingOnBatteries -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
    # SYSTEM para que arranque sin que nadie inicie sesion.
    $identidadTarea = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest

    Register-ScheduledTask -TaskName "JudoAdministracionApi" -Action $accion -Trigger $disparador `
        -Settings $ajustes -Principal $identidadTarea `
        -Description "API de JudoAdministracion" -Force | Out-Null
    Start-ScheduledTask -TaskName "JudoAdministracionApi"
    Bien "tarea JudoAdministracionApi registrada y arrancada"

    # Invoke-RestMethod valida el certificado, asi que esto comprueba las dos cosas a la vez: que el
    # servicio responde y que su certificado es de confianza en este equipo. Es la misma prueba de
    # fuego que hace preparar-puesto en los puestos.
    if ($SinConfianza) {
        Aviso "con -SinConfianza no se puede comprobar por HTTPS desde aqui; hazlo desde un puesto"
    }
    elseif (EsperarServicio -Segundos 20) {
        Bien "el servicio responde en https://localhost:$Puerto/api/estado y su certificado es de confianza"
    }
    else {
        $script:servicioResponde = $false

        $info = Get-ScheduledTaskInfo -TaskName "JudoAdministracionApi" -ErrorAction SilentlyContinue
        if ($info) { Aviso ("el servicio no responde (ultimo resultado de la tarea: 0x{0:X8})" -f $info.LastTaskResult) }
        else       { Aviso "el servicio no responde" }

        # 0x800710E0 no es un fallo del servicio: es la tarea negandose a arrancar OTRA copia porque
        # ya habia una en marcha (la politica por defecto de las tareas programadas). Pasa cuando la
        # API la habia lanzado ya la aplicacion de escritorio desde su boton, o cuando quedo suelta
        # de un intento anterior. Conviene decirlo, porque el numero por si solo lleva a buscar en el
        # sitio equivocado.
        if ($info -and $info.LastTaskResult -eq 0x800710E0) {
            Aviso "  ese codigo significa que ya habia otra copia del servicio en marcha"
        }

        # La tarea programada no guarda por ningun lado lo que el servicio escribe al arrancar, asi
        # que ese codigo es TODO lo que queda, y un numero no dice que hay que arreglar. La unica
        # forma de ver el mensaje es lanzar el binario a mano un momento; hay que dejar antes el
        # puerto libre -tarea parada y copias sueltas incluidas-, porque si no el que arranca a mano
        # se lo encuentra cogido y lo que se lee es "address already in use" en vez del fallo de
        # verdad. La tarea se vuelve a arrancar al final del bloque.
        Stop-ScheduledTask -TaskName "JudoAdministracionApi" -ErrorAction SilentlyContinue
        Get-Process -Name "JudoAdministracion.Api" -ErrorAction SilentlyContinue |
            Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2

        $registroPrueba = Join-Path $env:TEMP "judo-servicio.log"
        Remove-Item $registroPrueba, "$registroPrueba.err" -Force -ErrorAction SilentlyContinue

        $prueba = Start-Process -FilePath $binario -WorkingDirectory $Dir -PassThru `
                                -RedirectStandardOutput $registroPrueba `
                                -RedirectStandardError "$registroPrueba.err" -WindowStyle Hidden
        Start-Sleep -Seconds 10
        if (-not $prueba.HasExited) { Stop-Process -Id $prueba.Id -Force }

        Write-Host ""
        Write-Host "Lo que dice el servicio al arrancar:" -ForegroundColor Red
        if (Test-Path $registroPrueba)       { Get-Content $registroPrueba       -Tail 20 }
        if (Test-Path "$registroPrueba.err") { Get-Content "$registroPrueba.err" -Tail 20 }
        Write-Host ""

        # Y se vuelve a dejar la tarea como estaba: si el fallo se arregla por fuera, el servicio
        # tiene que levantarse solo sin volver a ejecutar este guion.
        Start-ScheduledTask -TaskName "JudoAdministracionApi" -ErrorAction SilentlyContinue
    }
}

# ── Resumen ───────────────────────────────────────────────────────────────────────────────────────

# Todo lo que hay que llevarse a los puestos, en una sola carpeta del perfil: el certificado publico
# y los guiones de preparacion, para los dos sistemas. Se copia a un USB y se va de puesto en puesto
# sin volver a pensar que archivo hacia falta.
if (Test-Path $crt) {
    New-Item -ItemType Directory -Force -Path $paraPuestos | Out-Null
    Copy-Item $crt -Destination $paraPuestos -Force

    # Los guiones vienen dentro del paquete del servicio (doc 00, 8.1). Si este guion se esta
    # ejecutando desde el repositorio no estan ahi, y se cogen de su sitio de siempre.
    foreach ($origen in @((Join-Path $Dir 'Puestos'),
                          (Join-Path $raiz 'Empaquetado\puesto'),
                          (Join-Path $raiz 'Empaquetado\red'))) {
        if (-not (Test-Path $origen)) { continue }
        # El comodin en la ruta es obligatorio: -Include sobre una carpeta a secas no filtra nada
        # si no se anade -Recurse, y aqui no queremos recorrer subcarpetas.
        Get-ChildItem (Join-Path $origen '*') -File -Include 'preparar-puesto.*', 'configurar-red.*' `
                      -ErrorAction SilentlyContinue |
            Copy-Item -Destination $paraPuestos -Force
    }

    EscribirTexto (Join-Path $paraPuestos 'LEEME.txt') @"
Preparacion de un puesto de administracion de JudoAdministracion

Copia esta carpeta a un USB y llevala a cada puesto. En cada uno, con la aplicacion ya
instalada (Documentacion/01-Guia-de-Instalacion.md, 4.1):

  1. Direccion IP fija            Windows         powershell -ExecutionPolicy Bypass -File .\configurar-red.ps1
                                  macOS y Linux   sudo ./configurar-red.sh

  2. Certificado, nombre y        Windows         powershell -ExecutionPolicy Bypass -File .\preparar-puesto.ps1
     configuracion                macOS y Linux   sudo ./preparar-puesto.sh

El segundo termina comprobando que el puesto llega al servidor. Si las cuatro comprobaciones
salen en verde, el puesto esta listo.

Al acabar la competicion, los dos con -Deshacer (--deshacer en macOS y Linux) devuelven el
equipo a como estaba.

Servidor: $Nombre ($Ip), puerto $Puerto
Certificado: $Nombre.crt   (el .pfx NO sale del servidor)
"@
}

# Ya no se deja ningun archivo con contraseñas: las de PostgreSQL viajan en la licencia y las recupera
# quien la emite, y la del certificado esta en appsettings.Local.json. Antes quedaba
# judo-credenciales-servidor.txt con todo en claro, y ese se borra aqui en cuanto el servidor esta
# cerrado (ver BorrarCredencialesAntiguas).
if ($cerrado) { BorrarCredencialesAntiguas }

$env:PGPASSWORD = $null

Write-Host ""
if ($script:servicioResponde) {
    Write-Host "Servidor preparado." -ForegroundColor Green
}
else {
    # Nada de "preparado": el servicio no responde, o sea que este servidor NO sirve todavia. Decir
    # lo contrario es peor que no decir nada, porque lo siguiente que se hace es irse a los puestos.
    Write-Host "Servidor SIN TERMINAR: el servicio no llega a responder." -ForegroundColor Red
    Write-Host "Arriba esta lo que dice al arrancar. Los fallos frecuentes, en la guia 01, 9." -ForegroundColor Red
}
Write-Host ""
Write-Host "   PostgreSQL queda cerrado con la licencia: solo se entra con contrasena y desde este"
Write-Host "   equipo. Las contrasenas no estan escritas en ningun sitio legible; viajan en la licencia."
Write-Host ""
Write-Host "   Queda por hacer:" -ForegroundColor Cyan
Write-Host "     1. Abrir la aplicacion en este equipo y entrar con admin@judo.com / admin123"
Write-Host "     2. Cambiarle la contrasena y dar de alta los usuarios de los puestos    -> guia 3.9"
Write-Host "     3. En cada puesto, con la carpeta de abajo en un USB                    -> guia 4"
Write-Host ""
Write-Host "   Lo que hay que llevarse a los puestos, en una sola carpeta:"
Write-Host "     $paraPuestos"
Write-Host "     (el certificado y los guiones de preparacion, con su LEEME.txt)"
Write-Host ""

# El resumen se imprime igual aunque el servicio no responda -las contrasenas y la carpeta de los
# puestos hacen falta de todas formas-, pero el codigo de salida tiene que decir la verdad: hay
# guiones y personas que se fian de el para saber si pueden seguir.
if (-not $script:servicioResponde) { exit 1 }
