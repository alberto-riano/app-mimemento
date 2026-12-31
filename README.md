# MiMemento

App de iPhone para uso propio que lleva la cuenta de las películas, series, libros y obras de teatro o musicales: qué tienes pendiente, qué estás viendo o leyendo, qué has terminado, tu nota del 1 al 10 y tu reseña. Una mezcla de Filmaffinity y Goodreads. SwiftUI, SwiftData y Swift Charts, sin dependencias externas. La biblioteca se guarda solo en el iPhone; lo que se comparte en «Nosotros» va por iCloud.

## Clave de TMDB

Las películas y series se buscan en [TMDB](https://www.themoviedb.org), que pide una clave gratuita: créala en <https://www.themoviedb.org/settings/api> (vale la **API Key** o el **token de lectura**). Hay dos formas de dársela a la app:

- **En la compilación**: copia `Config/Secrets.example.xcconfig` como `Config/Secrets.xcconfig` y pon la clave. Ese archivo no se sube a git.
- **En la app**: escríbela en **Estadísticas > Ajustes > Películas y series**. Manda sobre la de la compilación.

Los libros se buscan en [Open Library](https://openlibrary.org), que no pide clave. El teatro y los musicales se apuntan a mano.

## Instalar en el iPhone

1. Abre `MiMemento.xcodeproj` en Xcode.
2. En el target **MiMemento > Signing & Capabilities**, comprueba el equipo de desarrollador.
3. Conecta el iPhone, selecciónalo como destino y pulsa **Run**. Requiere iOS 18 o posterior.

O por TestFlight, sin cable:

```bash
./testflight.sh
```

Compila, firma y sube la app. La primera vez hay que crear la app en App Store Connect con el identificador `com.albertoriano.mimemento` y añadirse a un grupo de pruebas internas (el certificado **Apple Distribution** es el mismo que el de Gastos). El equipo se puede cambiar con `TEAM_ID=XXXX ./testflight.sh`. Cada versión de TestFlight caduca a los 90 días.

## Cómo funciona

- **Libros** y **Pelis y series**: dos pestañas separadas (el teatro y los musicales van con las pelis), en secciones En curso, Pendientes, Terminados y Abandonados. Se busca por título, autor, sala o género y se ordena por fecha, nota o título, y en los estantes también por el color del lomo. En la lista, deslizando a la derecha se marca como visto o leído. Encima, los años y los meses filtran lo terminado en esas fechas.
- **Estantes**: con el botón de los estantes, los libros se ven de canto, con el grosor según las páginas y el color de la portada, y las pelis y series como cajas de DVD, según los minutos o las temporadas. Al tocar uno sale del estante, gira y enseña la portada, tu nota y cuándo lo leíste o viste. Al pasar el dedo de lado por los lomos, van asomando con un toque de vibración, más fuerte cuanto más gordo es el tomo. En el menú de ordenar se elige la librería: madera clara, nogal, blanca o automática (clara de día y nogal de noche).
- **Al terminar**: cuando algo pasa a «Leído» o «Visto», el libro o la caja se cierra y vuelve a su hueco en el estante. Se salta con un toque.
- **Recomendadas**: las pelis y series que te recomiendan, con quién fue y en qué plataformas están. Se ordenan por la nota media de TMDB, y el icono de la película abre el título en Filmaffinity.
- **Dónde verla**: en la ficha de una peli o serie, las plataformas de España donde está incluida y donde se alquila o se compra. Son datos de JustWatch que llegan por TMDB, y hay que citar la fuente: está en Ajustes > Acerca de.
- **Añadir**: con el botón + eliges el tipo, buscas en el catálogo y completas estado, nota y reseña antes de guardarla. Si no aparece, se puede añadir a mano.
- **Ficha**: de cuándo a cuándo lo leíste en un calendario (se toca para cambiar la fecha), estado, nota, favorita, por dónde vas (página o temporada), fechas, reseña y la ficha editable.
- **Estadísticas**: por separado para libros y para pelis y series, lo terminado por año, por mes y tipo, el reparto de notas y lo mejor puntuado.
- **Resumen del año**: en Estadísticas, con un año elegido. Junta lo mejor puntuado, algunas curiosidades y lo terminado mes a mes, de todo o solo de libros o de pelis y series, y prepara una imagen vertical con las portadas para compartir.
- **Portadas de los libros**: se buscan por título y autor en Apple Books España, que tiene las de la editorial. Si no están, en Open Library, descartando las imágenes que no parecen portadas (capturas de pantalla). Con «Cambiar portada», en la ficha, se elige otra a mano.
- **Nosotros**: un espacio para dos, con invitación por enlace. Tiene una lista de pendientes común, «La vimos juntos» (se apunta en las dos bibliotecas y cada uno pone su nota) y los libros: qué está leyendo el otro y, cuando lo habéis acabado los dos, las dos notas. Cada uno sigue con su biblioteca. Las reseñas, las fechas, los pendientes y los abandonados no se comparten.
- **Ajustes**: en el engranaje de Estadísticas.
- **Importar de Goodreads**: en Ajustes. Abre la exportación de Goodreads dentro de la app y recoge el CSV al tocar su enlace; también se puede hacer pegando el CSV de <https://www.goodreads.com/review/import> (el archivo con Compartir > Copiar, su contenido, o la tabla copiada de Numbers o Excel) o eligiendo el archivo. Trae estado, nota (las estrellas por dos), reseña, páginas y fechas, y busca las portadas. Repetirla no duplica libros.
- **Copia de seguridad**: en Ajustes se exporta toda la biblioteca a un JSON y se importa sin duplicar.
- Al pasar a «Viendo» o «Leyendo» se apunta la fecha de inicio, y al pasar a «Visto» o «Leído» la de fin. Se pueden cambiar. Al puntuar algo pendiente o en curso se marca como visto o leído.

Las obras guardan el tipo y el estado como texto, así que se pueden añadir tipos nuevos (conciertos, videojuegos…) sin migrar la base de datos.

## iCloud para «Nosotros»

SwiftData no comparte entre cuentas de iCloud distintas, así que `MiMemento/Pair` usa CloudKit directamente: una zona en el iCloud de quien crea el espacio, un `CKShare` con enlaces de un solo uso y `CKSyncEngine`. La copia local está en `Nosotros.json`, aparte de la biblioteca. La biblioteca lleva `cloudKitDatabase: .none` a propósito: con el permiso de iCloud, SwiftData intentaría subirla y la app no abriría.

Hay que prepararlo una vez, antes de la primera versión de TestFlight:

1. En Xcode, target **MiMemento > Signing & Capabilities > iCloud**, comprobar que está marcado el contenedor `iCloud.com.albertoriano.mimemento` (si sale en rojo, crearlo con **+**) y que no hay errores de firma.
2. Ejecutar la app desde Xcode en un simulador o iPhone con iCloud iniciado y tocar **Nosotros > Crear nuestro espacio**. Eso crea el tipo de registro `PairRecord` en el entorno de desarrollo.
3. En [CloudKit Console](https://icloud.developer.apple.com), en ese contenedor, **Deploy Schema Changes** para pasarlo a producción, que es el entorno que usa TestFlight.

Desarrollo y producción no comparten datos: el espacio creado desde Xcode no sale en TestFlight.

## Tests

```bash
xcodebuild test -project MiMemento.xcodeproj -scheme MiMemento -destination 'platform=iOS Simulator,name=iPhone 17'
```

Esta app usa la API de TMDB, pero TMDB no la avala ni la certifica.
