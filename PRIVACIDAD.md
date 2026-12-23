# Política de privacidad: conexión de Judo Administración con YouTube

Última actualización: 23 de diciembre de 2026.

Esta política explica qué hace Judo Administración con la cuenta de YouTube que conecta una federación o un
organizador. La conexión es opcional: el resto del programa funciona sin ella.

**Responsable y contacto:** Juan Cotolí San Félix, jcotolisanfelix@gmail.com.

## Para qué se usa

Solo para publicar el podio de cada peso en el chat de los directos de la competición. Con el permiso
`https://www.googleapis.com/auth/youtube`, el programa:

- lee el nombre y el identificador del canal conectado, para enseñar qué cuenta está puesta;
- lee la lista de directos del canal, y los datos del directo elegido, para saber en qué chat escribir;
- escribe mensajes en ese chat, y borra los suyos si el resultado se corrige;
- si se corta la conexión al enviar, lee el chat para comprobar si su mensaje ya había llegado. De los
  mensajes de otras personas no guarda nada.

No sube, cambia ni borra vídeos, ni toca otros ajustes del canal.

## Qué se guarda y dónde

Todo se guarda en el ordenador servidor de la propia federación u organizador:

- el permiso que da Google, cifrado y fuera de la base de datos, junto al nombre y el identificador del
  canal;
- en cada evento, el identificador y el título de los directos elegidos, y los mensajes enviados con su
  identificador;
- un registro técnico de los envíos y de los fallos.

El programa nunca ve la contraseña de Google: la cuenta se conecta en la página de Google, con un código.

## Con quién se comparte

Con nadie. El programa habla directamente con Google desde el ordenador de la federación. El responsable de
Judo Administración no recibe el permiso ni los datos del canal. Los datos no se venden, no se usan para
publicidad y no se usan para entrenar modelos de inteligencia artificial.

Los mensajes del podio llevan el nombre abreviado, el club y el puesto de los competidores, y son visibles
para quien pueda ver el chat. Quien organiza la competición decide si activa este envío y responde de esos
datos.

El uso que Judo Administración hace de la información recibida de las API de Google cumple la
[Política de Datos del Usuario de los Servicios de las API de Google](https://developers.google.com/terms/api-services-user-data-policy),
incluidos los requisitos de uso limitado.

## Cómo quitar el permiso y borrar los datos

- En el servidor, rueda dentada del inicio de sesión › YouTube › **Desconectar**: borra el permiso guardado y
  lo retira en Google.
- También se puede retirar desde la cuenta de Google, en <https://myaccount.google.com/permissions>.
- Al eliminar un evento se borran sus directos y sus mensajes guardados. Los que ya están en el chat de
  YouTube se borran desde YouTube.

## Servicios de YouTube

Esta función usa los servicios de las API de YouTube. Al conectar una cuenta se aplican también las
[Condiciones del Servicio de YouTube](https://www.youtube.com/t/terms) y la
[Política de Privacidad de Google](https://policies.google.com/privacy).

## Cambios

Si esta política cambia, se publicará aquí con su nueva fecha.
