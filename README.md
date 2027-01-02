# MiMemento

App de iPhone para uso propio que lleva la cuenta de las películas, series, libros y obras de teatro o musicales: qué tienes pendiente, qué estás viendo o leyendo, qué has terminado, tu nota del 1 al 10 y tu reseña. Una mezcla de Filmaffinity y Goodreads. SwiftUI, SwiftData y Swift Charts, sin dependencias externas. La biblioteca se guarda solo en el iPhone. La cuenta es opcional y sirve para vincularte con tu pareja: lo que compartís en «Nosotros» va por un servidor propio, en `server/`.

## Clave de TMDB

Las películas y series se buscan en [TMDB](https://www.themoviedb.org), que pide una clave gratuita: créala en <https://www.themoviedb.org/settings/api> (vale la **API Key** o el **token de lectura**). Hay dos formas de dársela a la app:

- **En la compilación**: copia `Config/Secrets.example.xcconfig` como `Config/Secrets.xcconfig` y pon la clave. Ese archivo no se sube a git.
- **En la app**: escríbela en **Perfil > Ajustes > Películas y series**. Manda sobre la de la compilación.

Los libros se buscan en [Open Library](https://openlibrary.org), que no pide clave. El teatro y los musicales se apuntan a mano.

## Instalar en el iPhone

1. Abre `MiMemento.xcodeproj` en Xcode.
2. En el target **MiMemento > Signing & Capabilities**, comprueba el equipo de desarrollador.
3. Conecta el iPhone, selecciónalo como destino y pulsa **Run**. Requiere iOS 18 o posterior.

O por TestFlight, sin cable:

```bash
./testflight.sh
```

Compila, firma y sube la app. Entra en App Store Connect con una clave de API: sus identificadores van en `Config/AppStoreConnect.env` (`ASC_KEY_ID` y `ASC_ISSUER_ID`) y el `.p8`, en `~/.appstoreconnect/private_keys`, los dos fuera de git. Sin ese archivo usa la sesión de Xcode. La primera vez hay que crear la app en App Store Connect con el identificador `com.albertoriano.mimemento` y añadirse a un grupo de pruebas internas (el certificado **Apple Distribution** es el mismo que el de Gastos). El equipo se puede cambiar con `TEAM_ID=XXXX ./testflight.sh`. Cada versión de TestFlight caduca a los 90 días.

## Cómo funciona

- **Libros** y **Pelis y series**: dos pestañas separadas (el teatro y los musicales van con las pelis), en secciones En curso, Pendientes, Terminados y Abandonados. Se busca por título, autor, sala o género y se ordena por fecha, nota o título, y en los estantes también por el color del lomo. En la lista, deslizando a la derecha se marca como visto o leído. Encima, los años y los meses filtran lo terminado en esas fechas.
- **Estantes**: con el botón de los estantes, los libros se ven de canto, con el grosor según las páginas y el color de la portada, y las pelis y series como cajas de DVD, según los minutos o las temporadas. Al tocar uno sale del estante, gira y enseña la portada, tu nota y cuándo lo leíste o viste. Al pasar el dedo de lado por los lomos, van asomando con un toque de vibración, más fuerte cuanto más gordo es el tomo. En el menú de ordenar se elige la librería: madera clara, nogal, blanca o automática (clara de día y nogal de noche).
- **Al terminar**: cuando algo pasa a «Leído» o «Visto», el libro o la caja se cierra y vuelve a su hueco en el estante. Se salta con un toque.
- **Recomendadas**: las pelis y series que te recomiendan, con quién fue y en qué plataformas están. Se ordenan por la nota media de TMDB, y el icono de la película abre el título en Filmaffinity.
- **Dónde verla**: en la ficha de una peli o serie, las plataformas de España donde está incluida y donde se alquila o se compra. Son datos de JustWatch que llegan por TMDB, y hay que citar la fuente: está en Ajustes > Acerca de.
- **Añadir**: con el botón + eliges el tipo, buscas en el catálogo y completas estado, nota y reseña antes de guardarla. Si no aparece, se puede añadir a mano.
- **Ficha**: de cuándo a cuándo lo leíste en un calendario (se toca para cambiar la fecha), estado, nota, favorita, por dónde vas (página o temporada), fechas, reseña y la ficha editable.
- **Perfil**: la última pestaña. Junta la cuenta, la pareja, los amigos, las estadísticas y los ajustes, y lleva el número de solicitudes sin contestar. Sin cuenta, lo primero es el botón para entrar.
- **Guía**: la primera vez sin cuenta sale una bienvenida para entrar con Apple o seguir sin cuenta. Después guía por el @usuario, la pareja y los amigos, y cada paso se puede saltar. Lo que falte se recuerda en Perfil, y se puede ocultar. Al llegar al final deja de recordarse.
- **Estadísticas**: en Perfil. Por separado para libros y para pelis y series, lo terminado por año, por mes y tipo, el reparto de notas y lo mejor puntuado.
- **Resumen del año**: en Estadísticas, con un año elegido. Junta lo mejor puntuado, algunas curiosidades y lo terminado mes a mes, de todo o solo de libros o de pelis y series, y prepara una imagen vertical con las portadas para compartir.
- **Portadas de los libros**: se buscan por título y autor en Apple Books España, que tiene las de la editorial. Si no están, en Open Library, descartando las imágenes que no parecen portadas (capturas de pantalla). Con «Cambiar portada», en la ficha, se elige otra a mano.
- **Nosotros**: una pestaña que solo aparece con una pareja vinculada. Tiene una lista de pendientes común, «La vimos juntos» (se apunta en las dos bibliotecas y cada uno pone su nota) y los libros: qué está leyendo el otro y, cuando lo habéis acabado los dos, las dos notas. Cada uno sigue con su biblioteca. Las reseñas, las fechas, los pendientes y los abandonados no se comparten.
- **Cuenta y pareja**: en Perfil. Se entra con Apple, y a la pareja se la invita con un enlace o un código de 8 caracteres. Desvincular borra «Nosotros» para los dos y deja las bibliotecas como están. También se puede cerrar sesión o eliminar la cuenta.
- **Amigos**: en Perfil. Es opcional y va aparte de la pareja: eliges un @usuario, buscas a gente por su @usuario o su nombre y pides seguirla. Cada uno acepta o rechaza a quien le quiere seguir, y se puede quitar o bloquear. De quien te acepta ves lo que ha terminado y su nota, al lado de la tuya si también lo tienes. Cada uno elige si enseña los libros, las pelis y series, o nada; las reseñas, las fechas, los pendientes, lo que está a medias y lo abandonado no se enseñan. No hay avisos: el número de solicitudes sale en la pestaña Perfil al abrir la app.
- **Ajustes**: en Perfil. Importar de Goodreads, copia de seguridad, portadas, clave de TMDB y «Acerca de».
- **Importar de Goodreads**: en Ajustes. Abre la exportación de Goodreads dentro de la app y recoge el CSV al tocar su enlace; también se puede hacer pegando el CSV de <https://www.goodreads.com/review/import> (el archivo con Compartir > Copiar, su contenido, o la tabla copiada de Numbers o Excel) o eligiendo el archivo. Trae estado, nota (las estrellas por dos), reseña, páginas y fechas, y busca las portadas. Repetirla no duplica libros.
- **Copia de seguridad**: en Ajustes se exporta toda la biblioteca a un JSON y se importa sin duplicar.
- Al pasar a «Viendo» o «Leyendo» se apunta la fecha de inicio, y al pasar a «Visto» o «Leído» la de fin. Se pueden cambiar. Al puntuar algo pendiente o en curso se marca como visto o leído.

Las obras guardan el tipo y el estado como texto, así que se pueden añadir tipos nuevos (conciertos, videojuegos…) sin migrar la base de datos.

## Servidor

Está en <https://mimemento.trackaria.com>, en la EC2 de trackaria.com, que también sirve otras webs. Es Node 22 sin dependencias, con SQLite, detrás de nginx.

- **Desplegar**: `server/deploy.sh`. Pasa los tests, hace una copia de los datos, sube el código y, si no arranca, vuelve a la versión anterior. Usa la clave `trackaria.pem` de la carpeta `trackaria`; se puede cambiar con `KEY=…`.
- **En la máquina**: código en `/opt/mimemento`, datos en `/var/lib/mimemento`, nginx en `/etc/nginx/conf.d/mimemento.conf`, y servicios `mimemento` y `mimemento-backup.timer`. Los registros se ven con `journalctl -u mimemento`.
- **Copias**: una al día en `/var/lib/mimemento/backups`, y se guardan 14. Están en el mismo disco. Para recuperar una: parar `mimemento`, borrar `mimemento.sqlite-wal` y `-shm`, descomprimir la copia sobre `mimemento.sqlite`, ponerla a nombre de `mimemento` y arrancar.
- **Ajustes privados**, fuera de git, en `/etc/mimemento/env`:
  - `CONTACT_EMAIL`: el correo que sale en la política de privacidad.
  - `APPLE_KEY_ID` y `APPLE_KEY_FILE`: la clave de «Sign in with Apple» (.p8) para revocar el permiso al eliminar una cuenta. Apple lo exige para publicar en la App Store. Sin ella se puede entrar y eliminar la cuenta igualmente.

El servidor guarda la cuenta (el identificador que da Apple y el nombre), las parejas y lo que comparten, y los @usuarios con a quién siguen y lo que enseñan. No mira dentro de cada elemento: comprueba de quién es, y en la lista común gana el último cambio. En la app, `MiMemento/Account` habla con él y `MiMemento/Pair` guarda la copia local en `Nosotros.json`, aparte de la biblioteca. 

Los amigos van en `server/src/social.js`, con sus propias tablas (`profiles`, `follows`, `blocks` y `shelf`), y en la app, en `MiMemento/Friends`. Lo que se enseña solo se guarda en el servidor mientras haya algún seguidor aceptado: al quedarse sin ninguno, al dejar de compartir una parte o al quitar el perfil se borra. Cada subida lleva la versión anterior; si no coincide (otro iPhone, o se ha borrado), la app lo manda todo de nuevo. Las portadas de los amigos solo se cargan si son de TMDB, Open Library o Apple.

## Tests

```bash
xcodebuild test -project MiMemento.xcodeproj -scheme MiMemento -destination 'platform=iOS Simulator,name=iPhone 17'
cd server && npm test
```

Con `server/test/app.sh` delante de `xcodebuild test`, la app se prueba también contra el servidor, en marcha en el Mac con cuatro cuentas de prueba.

Esta app usa la API de TMDB, pero TMDB no la avala ni la certifica.
