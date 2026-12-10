# CAOBA

**CAOBA** es una aplicación nativa para macOS con utilidades rápidas para fotógrafos, organizadas por **sesiones**: descarga de tarjetas, slideshows en vídeo, collages, hojas de contacto, procesado por lotes, marca de agua, metadatos, renombrado, códigos QR, lectura del contador de disparos, recuperación de fotos borradas de tarjetas y comprobación de tarjetas. Pensada para trabajar por sesiones (o por carpetas sueltas) y por lotes, sin complicaciones. Disponible en **español** e **inglés**.

[![Buy Me A Coffee](https://img.shields.io/badge/Buy%20Me%20A%20Coffee-ffdd00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/marcosesperon)
[![Descargar](https://img.shields.io/badge/Descargar-macOS%2014%2B-D71921?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/marcosesperon/caoba/releases/latest)

[![CAOBA: módulo Slideshow de la sesión «Un paseo con Sam», con el timeline de fotos, un título y la música](assets/screenshots/slideshow.png)](https://marcosesperon.github.io/caoba/)

<sub>Slideshow en modo oscuro: la sesión activa arriba y el montaje en el timeline. Más capturas, módulo a módulo, en la [web de CAOBA](https://marcosesperon.github.io/caoba/).</sub>

## 👥 Acerca de

CAOBA es un proyecto del estudio de fotografía **[CAOBA](https://caobafoto.com/)**, especializado en fotografía profesional y herramientas para fotógrafos. Visita [caobafoto.com](https://caobafoto.com/) para conocer más sobre nuestro trabajo.

---

## ✨ Funcionalidades

La aplicación se organiza en **13 módulos** agrupados en tres secciones, como en su barra lateral. Casi todos trabajan sobre la **sesión activa** (o una carpeta de fotos cualquiera): la eliges una vez, marcas qué fotos entran y cambias de módulo sin volver a empezar.

### Creadores

1. **Slideshow** — Vídeos MP4 a partir de fotos o collages, con nombre y su propia lista, con música, fundidos y efectos Ken Burns
2. **Collage** — Collages y carruseles de Instagram con nombre, montados como el álbum, con 1049 plantillas
3. **Álbum** — Maqueta de álbumes de fotos por pliegos, con reparto automático y exportación para el laboratorio
4. **Contact Sheet** — Hojas de contacto con las miniaturas de tus fotos

### Utilidades

5. **Descargar tarjeta** — De la tarjeta al RAW de la sesión, por sesiones, sin repetir nada y con cada copia comprobada
6. **Procesador** — Procesado por lotes: rotar, recortar, redimensionar, calidad y formato
7. **Marca de agua** — Tu logo sobre todas las fotos de una carpeta
8. **Metadatos** — Lee y escribe EXIF, incluido GPS, sin recomprimir la imagen
9. **Renombrador** — Renombrado masivo con patrones (también con el nombre y la fecha de la sesión), y con deshacer

### Otras herramientas

10. **Código QR** — QR a partir de texto, URL, WiFi, contacto, email, teléfono, SMS, ubicación o evento
11. **Shutter Count** — Disparos del obturador y vida útil estimada de la cámara
12. **Recuperar fotos** — Recupera fotos y vídeos borrados de tarjetas de memoria
13. **Comprobar tarjeta** — Comprueba que una tarjeta graba y lee bien: sectores defectuosos, capacidad falsa y velocidad real

---

### 🗂️ Sesiones

Todo gira alrededor de la **sesión** con la que trabajas, que se elige en el sitio del título de la ventana (nombre y fecha; «CAOBA» si no hay ninguna):

- **Lista de sesiones** de la carpeta raíz, con buscador, **Nueva sesión…** (crea la carpeta con su fecha y sus subcarpetas) y **Sin sesión** (vuelve a carpetas sueltas y vacía los módulos).
- Al elegirla, cada módulo sabe de dónde salen las fotos (su `JPG`) y dónde deja lo que hace: las descargas en su `RAW`, y el vídeo, los collages, la hoja de contacto o las copias dentro de la misma sesión, con su nombre. Los diálogos de abrir y guardar empiezan en ella.
- **Ajustes › Sesiones**: carpeta raíz, una carpeta por año, 16 formatos de fecha delante o detrás del nombre, subcarpetas (`RAW`, `JPG`, `Lightroom`… las que quieras), dónde van las descargas y las fotos finales, y el nombre de la salida de cada módulo con `{sesion}` y `{fecha_sesion}`.
- Por defecto para cada sesión: una **plantilla del Slideshow** (se aplica sola si aún no hay montaje), un **preset del Contact Sheet** y uno del **Renombrador** (si no, `{fecha_sesion} {sesion} {n}`).
- Las herramientas que no van con una sesión (Código QR, Shutter Count, Recuperar fotos, Comprobar tarjeta) no la tocan: allí el título dice solo «CAOBA».
- **Varias ventanas, cada una con su sesión**: con ⌘N (Archivo › Nueva ventana) o «Abrir en ventana nueva» en la lista abres otra ventana y cada una va a lo suyo, por ejemplo generando el vídeo de una boda mientras haces los collages de otra. Una sesión (o una carpeta suelta) no se abre en dos ventanas: en la lista sale en gris. Al volver a abrir CAOBA vuelven todas, cada una con su sesión y su módulo.
- **Trabajos en paralelo**: los vídeos se generan de uno en uno (el siguiente espera «En cola» y empieza solo); al terminar un trabajo que no estás viendo (CAOBA detrás u otra ventana delante) sale una **notificación** que, al pulsarla, trae su ventana. Cerrar una ventana o salir de CAOBA con trabajos en marcha pide confirmación, con la lista de lo que se cancelaría.

---

### 🎬 Slideshow

Convierte una colección de fotos en un vídeo con música: la lista de fotos a la izquierda, cada frame en grande y un **timeline** debajo, como en un editor de vídeo:

- **Varios por sesión, con nombre** (`Slideshows/<nombre>/`), cada uno con su lista de fotos (los JPG de la sesión, una carpeta o una etiqueta de Finder) y su vídeo en su carpeta. Al crearlo se eligen el tipo (Fotos o Collages), la plantilla y el formato.
- **Seis formatos**: 16:9 (TV, YouTube), 9:16 (Historias, Reels, TikTok), 4:5 (feed de Instagram), 5:4, 2:3 y 3:2.
- **Timeline**: cada foto es una tarjeta con la anchura de su duración. Se reordena arrastrando (una barra marca el hueco), se estira para darle más tiempo y la × la saca del vídeo (en la lista queda en rojo para volver a meterla). Las fotos de la lista se sueltan en el timeline o sobre el frame.
- **Frame**: el elegido en grande a la izquierda y sus ajustes a la derecha (efecto, duración, transición y pie), con ‹ N de M › para ir de uno a otro.
- **Recomponer**: ordena por fecha sin dejar seguidas dos fotos casi iguales y alternando horizontales y verticales. **⌘Z** deshace cualquier cambio.
- **Efectos Ken Burns**: zoom y barridos en diez direcciones, con velocidad, curva y porcentaje de duración. Un editor de encuadre con puntos de inicio y fin, zoom hasta 2x, retardo, modo entera o rellenar y previsualización animada. Asignación automática por saliencia o por **detección de caras** (Vision de Apple, sin descargar modelos).
- **Portada y créditos** con duración propia.
- **Marca de agua** PNG con posición, tamaño y opacidad.
- **Música**: varias pistas con crossfade de 3 s, arrastrables sobre el timeline y con recorte Desde/Hasta estirando los bordes; repetición de la lista si el vídeo es más largo; fundido de salida; **normalización EBU R128** a -16 LUFS.
- **Slideshow de collages**: cada collage se edita con el editor del Collage (encuadre en su sitio, otras composiciones, plantillas del formato del vídeo, modo libre) y aparece foto a foto, con tiempos de aparición y mantenimiento.
- **Vista previa** del vídeo entero, en pequeño, en una ventana de la app.
- Codificación H.264 por **hardware** (VideoToolbox), sin fotogramas temporales en disco. Cada slideshow se guarda en su fichero (`Slideshows/<nombre>/<nombre>.caobaslideshow`); el de antes, guardado en la carpeta (`.caoba`), se pasa solo a uno llamado «Slideshow».
- **Plantillas**: guardan todo menos las fotos (formato, transiciones, música, portada, créditos y los textos del principio y del final) para usarlo en otra sesión. Los textos con `{sesion}` y `{fecha_sesion}` se rellenan solos al aplicarla.

### 🧩 Collage

- **Collages y carruseles con nombre**, como los álbumes: varios por sesión, cada uno en `Collages/<nombre>/` con su propia **lista de fotos** (de la carpeta de la sesión, de una carpeta o de una etiqueta de Finder, o arrastradas desde Finder). Al crear uno eliges si son **collages** o un **carrusel de Instagram** (4:5, 1:1 o 3:4, hasta 10 diapositivas).
- **1049 plantillas** para 1 a 9 fotos en seis proporciones (16:9, 5:4, 3:2, 9:16, 4:5, 2:3) y 1:1, y 30 tramos de carrusel.
- **Componer** al azar o según el contenido (caras y sujeto), con las plantillas que elijas; los collages **con candado** no se tocan.
- **Montado como el álbum**: la lista a la izquierda, el collage (o tramo) en grande y la fila abajo. Suelta fotos en las casillas, intercambia casillas (también entre collages), encuadra y amplía cada foto, cambia la plantilla, **− N +** fotos y **otras composiciones ‹ ›** o al azar con las mismas fotos. Se deshace con ⌘Z.
- **Collage o tramo libre**: cada foto en un marco suelto que mueves y estiras a mano, con imán a bordes, centro, otros marcos y cortes de diapositiva; delante/detrás y marco con sombra.
- **Mantener las proporciones de las fotos** (activa por defecto): en las plantillas de rejilla, cada casilla con la proporción de copia de su foto y solo una recortada, como mucho un 30 %; si no llena, queda centrado con borde. Con «Estirar», llena siempre. En el carrusel, además, **respetar los cortes** entre diapositivas. También en el Slideshow en modo collages.
- Lado mayor, separación, esquinas, fondo, **sombra en las fotos**, título, calidad y logo con posición y opacidad.
- **Generar** abajo, como en el álbum: «Nombre 01.jpg», «02»… (o el carrusel cortado en diapositivas y su panorámica) en la carpeta del collage, sustituyendo lo de la vez anterior.

### 📖 Álbum

- **Tipos de álbum** en Ajustes › Álbumes con las medidas de tu laboratorio: página, sangrado, margen de seguridad, franja del lomo, separación entre fotos, número de pliegos (opcional, y si no caben las fotos se quedan fuera), máximo de fotos por pliego, resolución, primer y último pliego de una página y portada.
- **Varios álbumes por sesión** (por personas, localizaciones o versiones), cada uno guardado solo en `ALBUMES/<nombre>` (la carpeta se cambia en Ajustes › Sesiones). Se pueden duplicar, renombrar o restablecer como recién creados.
- **Reparto automático** según el formato de cada foto, sus caras y el momento en que se hizo: las verticales en casillas verticales, nada importante en el lomo y caras que no queden diminutas. Se ve el álbum según eliges las fotos; desmarcando «Reparto automático», nada se mueve hasta pulsar «Repartir». Una foto o está colocada en un pliego o no está en el álbum.
- **Todas las fotos en una lista**, siempre ordenada por nombre o por fecha: las del álbum llevan un check verde y las de fuera, fondo rojo. Pulsar una foto de fuera la mete (en una casilla vacía o en el pliego que ves); pulsar una del álbum lleva a su pliego y elige su casilla; Borrar la saca. Para ponerla en una casilla concreta, se arrastra hasta ella (si ya estaba en otra, se intercambian). Un control como el de Finder cambia el tamaño de las miniaturas.
- **Cada álbum con su lista de fotos**: nace con los JPG de la sesión y se puede cargar con las fotos de una etiqueta de Finder (también las de color) o de una carpeta, como la subcarpeta de la selección, o arrastrando fotos desde Finder (las de fuera de la sesión se copian o se enlazan). Las que no se encuentran se marcan.
- **Retoque a mano**: guías que se arrastran con imán, encuadre con zoom, fotos que cruzan las dos hojas, otras composiciones, plantillas y todas las rejillas de columnas o filas, dividir, fusionar o quitar casillas como en una tabla, mover columnas y filas enteras, intercambiar fotos y candados de pliego y de foto (los pone y los quita solo el usuario). Todo se deshace con ⌘Z.
- **Fila del pliego**: debajo de cada página (o parte), sus acciones: cuántas fotos lleva, otras composiciones solo de esa página (‹ › y al azar), ajustar y plantilla; o, si el pliego va entero, las del pliego. Además, añadir texto, la **división** (hoja entera, por defecto en los pliegos nuevos; dos páginas, ⅓-⅔ o ⅔-⅓) y la plantilla del pliego entero. Una foto se pasa a la otra página arrastrándola, y un pliego se vacía desde su clic derecho. Las opciones del pliego van en su botón «Pliego» y las de la casilla, junto a ella.
- **Forma de la foto**: con el ratón encima de una casilla, o con la casilla elegida, un rectángulo pequeño en su esquina dice si la foto original es apaisada, vertical o cuadrada.
- **Atajos de teclado**: + / − (una foto más o menos), [ / ] (otra composición), R (al azar), A (ajustar), T (plantillas), Borrar (saca la foto de la casilla elegida) y ← → para cambiar de pliego.
- **Textos en el pliego**: cajas de texto sueltas con su fuente, tamaño en puntos, color, alineación, giro y estilos guardados, con `{sesion}` y `{fecha_sesion}`. Se exportan igual que se ven.
- **Plantillas propias**: la composición de una página o de un pliego, o el álbum entero, para usarla en otros álbumes (también al crear uno nuevo). Se gestionan, exportan e importan en Ajustes › Álbumes.
- **Todo el álbum** en cuadrícula para revisar el ritmo, con los pliegos que se mueven arrastrándolos y se duplican.
- **Fotos a sangre** hasta el filo (opción del tipo, y cada pliego se puede cambiar): el margen de seguridad pasa a ser la zona sin caras, y CAOBA avisa si una cara queda en el corte o en el lomo.
- **Pliego libre**: sin rejilla, cada foto en un marco que se mueve, se estira desde las esquinas (con imán) y puede salirse del pliego.
- **Mantener las proporciones de las fotos** (opción): cada casilla con la proporción de copia de su foto (2:3, 3:4, 4:5, 5:7 o 1:1) y solo una recortada, como mucho un 30 %, para llenar el pliego; si no cabe, la composición queda centrada con blanco. Con **«Estirar»** (por página o pliego) llena el 100 % siempre. Vale para el reparto, «Ajustar a las fotos» y las plantillas, y se ajusta solo al cambiar de composición.
- **Otra distribución**: reparte de nuevo con algo de azar (cortes, composiciones o también el orden), siempre entre opciones que encajan.
- **Cortes alineados**: lo que genera CAOBA no deja separaciones entre fotos casi alineadas (con una medida del tipo de álbum que se puede cambiar).
- **Editor como el de los laboratorios**: sangrado rayado, reglas en cm y líneas de seguridad, que se enseñan u ocultan (sin la zona de corte, el pliego se ve recortado como quedará).
- **Exportación** a JPEG sRGB a calidad máxima, a la medida real con sangrado y a la resolución del álbum (300 a 600 ppp): `00.jpg` (portada), `01.jpg`, `02.jpg`… Antes, una **revisión** con las fotos que faltan o se amplían demasiado, las caras en peligro, los textos fuera del margen y las casillas vacías, que lleva a cada pliego.

### 📇 Contact Sheet

- Rejilla o **masonry**, columnas y tamaño de miniatura configurables, con estimación del tamaño final.
- Título, nombres de archivo, numeración, borde con grosor, fondo blanco, negro o gris, recorte entero o rellenar.
- Logo con posición, tamaño y opacidad.
- Título con `{sesion}` y `{fecha_sesion}`, y **presets** con nombre (uno puede ser el de las sesiones).

### 📥 Descargar tarjeta

- Reconoce la tarjeta al meterla (lector SD o cámara) y enseña sus **sesiones**: las fotos agrupadas por hora (huecos de 15 min a 8 h, o por día), con miniaturas, para marcar solo las que quieres.
- **JPG, RAW, HEIC o vídeo**, cada uno con sus acompañantes (`.XMP`, `.WAV`, `.THM`, `.LRF`); todo junto o por fecha (`AAAA/MM-DD`).
- Cada copia se **relee y se compara** (SHA-256) con la de la tarjeta antes de darla por buena. Lo ya descargado se salta, nada se sobrescribe (los nombres repetidos de otra cámara van con `_2`) y la tarjeta solo se lee.
- Destino en el `RAW` de la sesión de la ventana de delante (sin sesión, la carpeta elegida en esa ventana), o **Crear sesión…** en el momento; avisa si las fotos no son del día de la sesión. Durante una descarga el destino no cambia.
- Pausa, vigilancia del espacio libre, expulsar al terminar y **siguiente tarjeta** con los mismos ajustes.

### 🖼️ Procesador

- **Autorrotar** según EXIF, **recortar** a 1:1, 4:5, 5:4, 3:2, 2:3, 16:9, 9:16 o proporción personalizada con anclaje, **redimensionar** por lado mayor sin ampliar, **calidad** y **formato** de salida (JPEG, PNG, HEIC, TIFF).
- Entrada: JPG, PNG, TIFF, HEIC, WebP, AVIF y RAW.
- **Comparador antes/después** con divisor arrastrable.
- Conserva EXIF, GPS y perfil de color. Copias nuevas o sobrescribir.

### 💧 Marca de agua

- PNG propio, modo **suelto** (cinco posiciones, tamaño como porcentaje del lado corto) o **mosaico** (separación en px o %, giro).
- Opacidad ajustable y **vista previa** sobre cualquier foto de la carpeta.
- Respeta el formato original de cada foto.

### 📋 Metadatos

- Ficha por foto: artista, copyright, descripción, fecha, cámara, objetivo, ISO, apertura, exposición, focal, software y **mapa** si hay GPS.
- Edita por foto o aplica a todas las marcadas. Puede escribir y borrar **coordenadas GPS**.
- La imagen **no se recomprime**: solo cambian los metadatos.

### ✏️ Renombrador

- **Patrón** con `{nombre}`, `{n}`, `{camara}`, `{objetivo}`, `{ancho}`, `{alto}`, `{orientacion}` y fecha de captura `{YYYY} {MM} {DD} {hh} {mm} {ss}` (entre llaves, para que un texto fijo como «EMMA» no se confunda con el mes); dígitos e inicio del contador, mayúsculas, acentos, espacios y caracteres especiales.
- Variables de la sesión `{sesion}` y `{fecha_sesion}` (con el formato de fecha de Ajustes); con fotos de una sesión empieza con `{fecha_sesion} {sesion} {n}` o el preset elegido en Ajustes. Presets con nombre.
- **Corregir numeración** (`Foto-1` → `Foto-001`), **buscar y reemplazar**, **prefijo y sufijo**.
- Vista previa en vivo y **deshacer**: cada renombrado en sitio queda registrado en la carpeta y se puede revertir, incluso varias operaciones hacia atrás.

### 📱 Código QR

- Nueve tipos: texto, URL, WiFi, contacto (vCard), email, teléfono, SMS, ubicación y evento.
- Tamaño de 256 a 2048 px, colores, nivel de corrección L/M/Q/H, margen y logo central (sube la corrección automáticamente).
- Vista previa en tiempo real y exportación a PNG.

### 📷 Shutter Count

- Lee el **contador de disparos** y muestra la vida útil estimada por modelo (Nikon, Canon, Sony, Pentax), número de serie, firmware, objetivo y datos de la foto. Acepta JPG y RAW.
- Usa **exiftool** empaquetado para leer todas las marcas; sin él, el contador de Nikon se lee de forma nativa.

### 💾 Recuperar fotos

- Recupera **fotos y vídeos borrados** de tarjetas SD y discos externos: JPG, RAW de todas las marcas (CR2, CR3, NEF, ARW, DNG, RAF, ORF, RW2…), HEIC y vídeo (MOV, MP4, MTS…), y opcionalmente cualquier otro tipo de fichero.
- Solo **lee** la tarjeta: nunca escribe en ella. Busca en el espacio libre (lo normal tras borrar) o en toda la tarjeta (formateadas o dañadas).
- Lo encontrado va saliendo mientras busca, en **bloques** (carpetas de hasta 500 ficheros de PhotoRec): se puede ir eliminando lo que no interesa, suelto o por bloques, para no llenar el disco.
- Cuadrícula con miniaturas y vista previa de lo recuperado, filtros por tipo y **ordenar por fecha** de captura en `AAAA/MM-DD/AAAA-MM-DD_HHMMSS`, copiando sin tocar los originales.
- Pide la contraseña de administrador al empezar: leer la tarjeta en bruto lo exige. Solo se usa para abrirla; la búsqueda corre con tu usuario.
- Usa **[PhotoRec](https://www.cgsecurity.org/wiki/PhotoRec)** de TestDisk (GPL), empaquetado dentro de la app.

### ✅ Comprobar tarjeta

- Comprueba que una tarjeta **graba y lee bien** antes de confiarle una sesión: sectores defectuosos, **capacidad falsa** (tarjetas falsificadas que dicen tener más de lo que tienen) y velocidad real de escritura y lectura.
- **Completa** (llena todo el espacio libre de ficheros de prueba y los relee) o **rápida** (los primeros 4 GB, en un par de minutos).
- Si la tarjeta tiene fotos, ofrece **borrarla** antes (con confirmación) o comprobar solo el espacio libre sin tocarlas. Los ficheros de prueba se borran siempre al acabar o al cancelar.
- Resultado con el veredicto (correcta, con fallos o capacidad falsa), el detalle de sectores, las velocidades y el informe de F3, e **historial** de cada tarjeta.
- Solo ofrece tarjetas en un lector (nunca discos o SSD externos) y el Mac no se duerme mientras comprueba.
- Usa **[F3](https://github.com/AltraMayor/f3)** (Fight Flash Fraud, GPL v3), empaquetado dentro de la app.

---

## 🎨 Interfaz

- **Nativa de macOS** con los controles del sistema, modo claro y oscuro, tipografía Doto en los títulos y el acento rojo de CAOBA.
- **Origen compartido**: la sesión activa (con sesión, el origen es siempre su `JPG`; si aún no existe, «Crear carpeta JPG» la crea), o «Elegir sesión…» / «Elegir carpeta…»; sin sesión, historial de recientes con la sesión o la carpeta de encima delante del nombre. Arrastrar y soltar, y la lista de fotos con casillas, orden por nombre o fecha y filtro de orientación. Botón «Recargar», y aviso antes de lanzar un proceso si alguien ha borrado, renombrado o añadido fotos en la carpeta desde que se leyó.
- **Barra de destino compartida**: copias nuevas o sobrescribir y carpeta de salida. Las copias necesitan una carpeta de destino, que nunca puede ser la de las fotos (una subcarpeta sí). Con una sesión, cada módulo rellena el destino dentro de ella; sin sesión, el destino se vacía al cambiar de carpeta de origen y al cambiar de sección, que además vuelve a «Copias nuevas».
- Lo que no se puede usar todavía porque depende de otra cosa (sin tarjeta, sin PNG, sin música…) sale **atenuado**.
- **Progreso** con fase y fichero actual, cancelable, y aviso de macOS al terminar si no lo estás viendo.
- **Español e inglés**, con selector en Preferencias.
- **Aviso de nueva versión** comprobando las releases de GitHub. Sin cuentas, sin telemetría: la app no envía nada; solo consulta esa página y, en Metadatos, el mapa.

---

## ⬇️ Instalación

1. Descarga el DMG de la [última release](https://github.com/marcosesperon/caoba/releases/latest).
2. Arrastra **CAOBA** a Aplicaciones.
3. Requiere **macOS 14 Sonoma** o posterior.

Si macOS avisa de que no puede comprobar el desarrollador, abre la app con clic derecho → **Abrir** la primera vez.

---

## 🛠️ Tecnologías

- **Swift 6 y SwiftUI**: app nativa de macOS.
- **ImageIO y Core Image**: decodificación (JPG, PNG, TIFF, HEIC, WebP, AVIF, RAW), escalado, composición y escritura con metadatos.
- **AVFoundation y VideoToolbox**: codificación de vídeo por hardware, composición de audio y mezcla.
- **Vision**: detección de caras y saliencia para encuadres automáticos.
- **Core Text y MapKit**: textos en collages y mapa de metadatos.
- **exiftool** (Perl, distribución oficial) empaquetado solo para Shutter Count.
- **PhotoRec 7.2** (TestDisk, GPL v2+) compilado desde el código fuente como programa aparte para Recuperar fotos, con **DiskArbitration** para las tarjetas y **QuickLook** para las miniaturas.
- **XcodeGen** para el proyecto y **GitHub Actions** para la integración continua.

El motor (`CaobaCore`) es un paquete Swift sin interfaz, con más de 180 tests, independiente de la app.

---

## 🚀 Desarrollo

```bash
brew install xcodegen
Tools/fetch-exiftool.sh      # descarga exiftool para Shutter Count (opcional)
Tools/build-photorec.sh      # compila PhotoRec para Recuperar fotos (obligatorio para publicar)
xcodegen generate            # crea CAOBA.xcodeproj (no se versiona)
open CAOBA.xcodeproj         # ⌘R para ejecutar
cd CaobaCore && swift test   # tests del motor sin abrir Xcode
Tools/make-release.sh        # binario universal (Silicon + Intel) y DMG en dist/
Tools/make-release.sh --publish   # además etiqueta la versión y crea la release en GitHub
```

Requiere Xcode 16 o superior. En `docs/` están la bitácora de decisiones y la documentación del motor.

## 📄 Licencias de terceros

- **PhotoRec** (TestDisk), © Christophe Grenier, con licencia [GNU GPL v2 o posterior](https://www.gnu.org/licenses/old-licenses/gpl-2.0.html). Va dentro de la app como programa aparte (`CAOBA.app/Contents/Resources/photorec`, con su licencia y versión). El código fuente exacto que se usó, con el script de compilación, está adjunto a cada [release](https://github.com/marcosesperon/caoba/releases).
- **F3** (Fight Flash Fraud), © 2010 Digirati Internet LTDA, con licencia [GNU GPL v3](https://www.gnu.org/licenses/gpl-3.0.html), y **argp-standalone** (de la GNU C Library), con licencia [GNU Library GPL v2 o posterior](https://www.gnu.org/licenses/old-licenses/lgpl-2.0.html), enlazada dentro. `f3write` y `f3read` van dentro de la app como programas aparte (`CAOBA.app/Contents/Resources/f3`, con sus licencias y versión). El código fuente exacto, con el script de compilación, está adjunto a cada [release](https://github.com/marcosesperon/caoba/releases).
- **libjpeg** del Independent JPEG Group, enlazada dentro de PhotoRec: «This software is based in part on the work of the Independent JPEG Group».
- **ExifTool**, © Phil Harvey, con la licencia de Perl.
