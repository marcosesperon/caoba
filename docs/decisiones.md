# Decisiones del proyecto

Bitácora de peticiones, preguntas, decisiones y alternativas descartadas. Cada petición añade su bloque al final; lo anterior no se toca.

## 2026-10-15 — Migración de CAOBA Foto Utils (Electron) a Tauri + Rust

### 1. La petición tal como se ha entendido
**Confirmada por el usuario el 15-10-2026**, con un cambio: el nombre del producto pasa a ser **"CAOBA"** a secas (ver P13).

**Qué se hace**: reescribir CAOBA Foto Utils (hoy Electron v2.9.0 en `caoba-foto-utils`) como **app nativa en Swift** en este repositorio (`caoba-photo-utils`), primero para **macOS** y después para **iOS/iPadOS**, abandonando Windows. Se conservan las funcionalidades principales y se aprovecha la migración para eliminar las dependencias pesadas (Electron, ffmpeg, exiftool salvo Shutter Count, TensorFlow) y los fallos conocidos documentados en `analisis-app-actual.md`.

**Prioridades**: tamaño del instalable y rendimiento primero; mantenibilidad después; estética nativa, no réplica del diseño Nothing.

**Arquitectura**:
- Un paquete Swift **`CaobaCore`** sin dependencias de UI (ImageIO, Core Image, vImage, AVFoundation, Vision, Core Text) con el motor: escaneo y orden, thumbnails, plantillas de collage (JSON), composición de collage y contact sheet, procesador, marca de agua, metadatos, renombrador, QR, slideshow (AVAssetWriter + VideoToolbox, Ken Burns en GPU, audio con crossfade, fade-out y normalización BS.1770 propia), shutter count, configuración `.caoba`. Con tests (Swift Testing).
- Una app **macOS** en SwiftUI con los controles del sistema, Doto en títulos, acento rojo, modo claro/oscuro, i18n ES/EN con String Catalogs. Mínimo macOS 14. Distribución fuera del App Store (DMG en GitHub Releases, Developer ID + notarización, sin sandbox). exiftool empaquetado solo para Shutter Count.
- Una app **iOS/iPadOS** posterior sobre el mismo motor (mínimo iOS 17, App Store/TestFlight, security-scoped URLs), que se tratará como petición aparte.

**Alcance funcional en macOS (paridad con la app actual más lo que sale gratis)**:
- Slideshow: fotos, 6 formatos, fundido, marca de agua, portada/créditos, N pistas MP3 (auto/manual, crossfade, fade-out, normalización R128), Ken Burns completo con editor y timeline, collage slideshow, vista previa integrada.
- Collage estático y Contact Sheet con editor de enfoque, smart crop por saliencia (Vision) y detección de caras (Vision).
- Procesador (absorbe el Conversor): rotar, recortar, redimensionar, calidad, formato de salida JPEG/PNG/HEIC/TIFF; entrada incluye HEIC y RAW. EXIF/ICC preservados.
- Marca de agua single/tiled.
- Metadatos: lectura completa, escritura sin recomprimir (ImageIO), GPS editable, mapa con MapKit.
- Renombrador 4 modos. QR 9 tipos con logo.
- Shutter Count: todas las marcas en macOS vía exiftool; Nikon nativo.
- Transversales: carpeta compartida con recientes, checkboxes y orden manual, barra de destino, `.caoba` compatible con el formato v1 actual (al menos lectura), aviso de versión con semver, tema, idioma.

**Entrega por fases**, con app usable en cada una: (a) esqueleto + motor de imagen con Procesador, Marca de agua, Renombrador, QR y Metadatos; (b) Collage y Contact Sheet; (c) Slideshow; (d) Shutter Count y extras; (e) iOS. La app Electron sigue publicada hasta la paridad.

**Supuestos que fijo yo (corregir si no encajan)**:
- Nombre del producto **"CAOBA"** (cambiado en la confirmación), bundle id `com.marcosesperon.caoba`, numeración continúa en 3.0.0.
- Estructura del repo: `Package/CaobaCore` (SPM) + proyecto Xcode `CaobaFotoUtils` con targets macOS e iOS. CI en GitHub Actions con runner macOS.
- Antes de la fase (a) se necesita Xcode instalado y una cuenta de desarrollador de Apple para firmar; sin cuenta se puede desarrollar y probar en local igualmente.
- Temporales siempre en el directorio temporal del sistema, nunca en la carpeta de fotos.
- Comentarios de código en español, nombres de tipos y funciones en inglés (convención Swift).

**Fuera de alcance de esta petición**: Windows, App Store de macOS, WebP/AVIF de salida, descifrado Sony/Pentax en Swift.

### 2. Preguntas y respuestas
*(Se van añadiendo de una en una conforme se formulan.)*

**P1. ¿Cuál es la motivación principal de la migración?**
R: Tamaño y rendimiento primero, mantenibilidad después. Los sidecars (binarios externos como ffmpeg o exiftool empaquetados con la app) son aceptables.

**P2. ¿Qué hacemos con la interfaz actual?** (1: reutilizar HTML/JS/CSS tal cual; 2: reescribir con framework; 3: intermedio, reutilizar HTML y CSS y reescribir el JS módulo a módulo extrayendo lo común)
R: Opción 3.

**P3. ¿Qué hacemos con la detección de caras y el smart crop?** (1: solo centro + `attention` reimplementado en Rust, caras más adelante; 2: caras ahora con `rustface`; 3: caras ahora con ONNX Runtime; 4: eliminar smart crop)
R: Opción 1. Las caras quedan para una fase posterior; el editor manual de enfoque se mantiene.

**P4. ¿Confirmas la clasificación propuesta por funcionalidad (ahora / simplificar / más adelante)?**
Propuesta: Slideshow básico, Ken Burns (frames por tubería a ffmpeg), Collage estático, Contact Sheet, Procesador absorbiendo el Conversor, Marca de agua, Metadatos con exiftool para leer y escribir, Renombrador, QR, Shutter Count, aviso de versión con semver, `.caoba` solo en Slideshow, transversales y meBlip tal cual → **ahora**. Collage slideshow, HEIC/HEIF y detección de caras → **más adelante**.
R: Confirmada. **Pero antes de bajar a cada funcionalidad el usuario pide un segundo análisis**: viabilidad y conveniencia de una app nativa en Swift para macOS e iOS, aceptando perder Windows. La decisión de la tecnología de migración se tomará en base a ese segundo análisis. Resultado en `docs/analisis-swift-vs-tauri.md`.

**P5. ¿Swift nativo (macOS primero, iOS después) o Tauri + Rust con la tabla de P4?**
R: **Swift nativo.** Consecuencias: P2 (reutilizar HTML/CSS) y P3 (caras más adelante) quedan sin efecto; la tabla de P4 se revisa según §3 del análisis Swift. Windows se abandona.

**P6. ¿Cómo se distribuye la app de macOS?** (1: fuera del App Store, DMG en GitHub con Developer ID + notarización, sin sandbox; 2: App Store con sandbox; 3: ambas)
R: Opción 1. Sin sandbox en macOS; exiftool empaquetable. iOS irá por App Store/TestFlight y el motor compartido soportará security-scoped URLs de todos modos.

**P7. ¿Normalización de volumen?** (1: implementar BS.1770/R128 en Swift; 2: RMS simplificado; 3: quitar)
R: Opción 1. Medición al añadir la pista, ganancia aplicada en el mix; test de equivalencia frente a ffmpeg `loudnorm`.

**P8. ¿Alcance de Shutter Count?** (1: macOS con exiftool empaquetado + iOS solo Nikon; 2: solo Nikon en ambas; 3: portar descifrado Sony/Pentax a Swift)
R: Opción 1. Portar Sony/Pentax (3) queda como posible fase posterior.

**P9. ¿Formatos de salida del Procesador?** (1: JPEG, PNG, HEIC, TIFF nativos de ImageIO; 2: + WebP con libwebp; 3: + AVIF)
R: Opción 1. WebP y AVIF se leen pero no se escriben.

**P10. ¿Aspecto de la app en SwiftUI?** (1: reproducir diseño Nothing; 2: aspecto nativo de macOS/iOS conservando Doto en títulos, acento rojo y modo oscuro/claro; 3: híbrido con capa de tema)
R: Opción 2. Controles del sistema; identidad reducida a tipografía de títulos, acento y temas.

**P11. ¿Versiones mínimas de sistema?** (1: macOS 14 / iOS 17; 2: macOS 15 / iOS 18; 3: macOS 13 / iOS 16)
R: Opción 1. macOS 14 Sonoma e iOS 17, Swift 6 con `@Observable`.

**P12. ¿Cómo se entrega la migración?** (1: por fases con app usable en cada una; 2: un release 3.0 con paridad completa; 3: Slideshow primero)
R: Opción 1. Fases: (a) esqueleto macOS + motor de imagen con Procesador, Marca de agua, Renombrador, QR y Metadatos; (b) Collage y Contact Sheet con editor de enfoque y Vision; (c) Slideshow con Ken Burns, audio y collage slideshow; (d) Shutter Count y extras; (e) iOS como petición aparte en la bitácora. La app Electron sigue viva hasta la paridad.

**P13. ¿Nombre del producto: "CAOBA Foto Utils" o "CAOBA" a secas?** (propuesto por el usuario al confirmar)
R: **"CAOBA"**. Si el nombre está cogido en el App Store cuando llegue iOS, la ficha usará "CAOBA Foto Utils" o similar sin cambiar la app. Bundle id `com.marcosesperon.caoba`.

### 3. Fuentes analizadas
- `/Users/marcosesperon/Documents/GITs/caoba-foto-utils` en commit `51fc210` (v2.9.0, 29-07-2026): `main.js`, `preload.js`, `src/*.js`, `index.html`, `assets/js/*.js`, `assets/css/*`, `locales/*`, `package.json`, `CLAUDE.md`, `README.md`, `CHANGELOG.md`, workflow de release.
- Release v2.9.0 en GitHub (tamaño de instaladores).
- Para el análisis Swift: documentación de Apple (ImageIO claves Nikon, QA1895 metadatos sin recomprimir), documentación de Tauri 2 (sidecars), README de ffmpeg-kit (retirada). Enlaces en `analisis-swift-vs-tauri.md` §8.
- Entorno local: cargo/rustc 1.94, Node 26, exiftool de Homebrew; sin Tauri CLI, ffmpeg ni libvips instalados.

### 4. Decisiones
- **Tecnología**: Swift nativo (SwiftUI + ImageIO/Core Image/AVFoundation/Vision), macOS primero e iOS después. Por qué: elimina todas las dependencias pesadas, da codificación de vídeo por hardware, caras y saliencia de serie, HEIC/RAW nativos y metadatos sin recomprimir. Windows era prescindible.
- **Motor separado de la UI** en un paquete Swift `CaobaCore` con tests. Por qué: se comparte entre macOS e iOS y se puede compilar y probar con `swift test` sin abrir Xcode.
- **Proyecto Xcode generado con XcodeGen** desde `project.yml` versionado. Por qué: evita editar el `.xcodeproj` a mano y los conflictos de merge en ese fichero.
- **Distribución macOS fuera del App Store**, sin sandbox (P6). **Shutter Count** con exiftool empaquetado en Mac (P8). **R128 propio** (P7). **Formatos nativos** de ImageIO (P9). **Aspecto nativo** (P10). **macOS 14 / iOS 17** (P11). **Entrega por fases** (P12). **Nombre "CAOBA"** (P13).
- **Plan de la fase (a) aprobado el 15-10-2026**: estructura del repo, `CaobaCore` con FolderScanner, ThumbnailProvider, ImageProcessor, Watermarker, MetadataService, Renamer, QRGenerator, CaobaConfig y JobRunner; app macOS con barra de carpeta, destino, lista de ficheros, progreso y las vistas de Procesador, Marca de agua, Renombrador, QR y Metadatos; CI en GitHub Actions; documentación.
- **Plan de la fase (b) aprobado el 15-10-2026**: plantillas exportadas del módulo original a `templates.json`; `FocusDetector` con Vision (centro / saliencia / caras); `CollageRenderer` y `ContactSheetRenderer`; vistas de Collage (secuencia, Componer, editor de enfoque, Ajustar foco) y Contact Sheet; barra de destino en modo fichero. Supuestos: Collage guarda siempre en carpeta con nombres automáticos; plantillas overlap excluidas del Collage estático; orden manual por arrastre en la lista.
- **Fase (b), decisiones de implementación (15-10-2026)**: las 570 plantillas van en un JSON exportado con Node desde el módulo original (fidelidad exacta, sin transcribir); el modo de foco automático usa Vision *objectness* con la saliencia por atención de respaldo, porque un experimento con imágenes sintéticas mostró que la atención tiene sesgo al centro y localiza mal el sujeto; el título del collage escala con el ancho del lienzo (5 %, mínimo 50 px) en vez de los 50 px fijos de la app antigua; las fotos se decodifican reducidas al tamaño de celda para ahorrar memoria; el editor de enfoque marca las celdas ajustadas a mano para que "Ajustar foco" no las pise.
- **Plan de la fase (d) aprobado el 16-10-2026**: exiftool descargado por script con versión fijada y suma comprobada a una carpeta ignorada por git que el proyecto copia como recurso (opcional: sin ella la app usa ImageIO); `ShutterCountReader` con exiftool primero (empaquetado o de Homebrew) e ImageIO de respaldo (Nikon nativo); tabla de vida útil portada de la app antigua; vista con ficha de cámara, obturador y foto.
- **Plan de la fase (c) aprobado el 15-10-2026** (el usuario pidió preparar las tres entregas seguidas): (c1) motor de vídeo con AVAssetWriter + Core Image, audio con AVMutableComposition, R128 propio y vista Slideshow con preview en ventana; (c2) Ken Burns completo con timeline y editor; (c3) collage slideshow, persistencia `.caoba` compatible con v1 y documentación. Supuestos: preview dentro de la app; H.264 con bitrate alto fijo por formato; color sRGB etiquetado BT.709, a validar con fotos reales.
- **Fase (c), decisiones de implementación (15-10-2026)**: vídeo con `AVAssetWriter` y composición por fotograma en Core Image (sin fotogramas en disco ni troceado); audio con `AVMutableComposition` y mezcla a AAC con el vídeo en passthrough; R128 propio (BS.1770-4) verificado con el tono de EBU Tech 3341; las rampas de volumen se acortan en pistas cortas para que nunca se solapen (AVFoundation lo prohíbe); la cancelación de AVFoundation (`CancellationError`) se traduce a `CaobaError.cancelled`; efectos y puntos Ken Burns guardados por nombre de fichero (nuevo `byFile`) con lectura del formato v1 por índice; el editor de secuencia de collages se extrajo a un componente compartido por Collage y Slideshow; la preview se reproduce en una ventana con `AVPlayer`.
- Temporales siempre en el directorio temporal del sistema. Salida por defecto `<origen>/caoba`; sufijos `_processed` y `_watermarked` si se guarda en la misma carpeta (como hoy).
- **Escritura de metadatos (fase a)**: se usa `CGImageDestinationCopyImageSource`, que no recomprime la imagen. Cuatro experimentos (15-10-2026) demostraron que ImageIO solo acepta `CGImageMetadata` (XMP): artista = `dc:creator`, descripción = `dc:description`, copyright = `dc:rights`, fecha = `photoshop:DateCreated`, GPS = `exif:GPSLatitude/Longitude` en formato "DD,MM.mmmmN". Los tags EXIF/TIFF clásicos **se actualizan si ya existían pero no se crean**. Decisión: el XMP es la fuente de verdad (es lo que escriben Lightroom y compañía y lo que lee exiftool como `Creator`/`Rights`), la lectura mira EXIF primero y XMP de respaldo, y la escritura va en dos pasadas (sin mezcla para borrar, con mezcla para fijar valores). Alternativa descartada por ahora: escribir el IFD EXIF a mano para JPEG (unas 400 líneas), que se reconsiderará si algún programa relevante no lee el XMP.
- **Carga de imágenes con orientación**: se delega en ImageIO (`CGImageSourceCreateThumbnailAtIndex` a tamaño completo con transformación) en vez de aplicar la orientación a mano; la rotación en memoria propia se mantiene, testeada píxel a píxel para las ocho orientaciones, para imágenes ya cargadas.

### 5. Alternativas descartadas
- **Tauri + Rust** (el plan original, con tabla por funcionalidad confirmada en P4): válido y más barato en UI, pero 80-120 MB con ffmpeg sidecar, vídeo por software, y caras/HEIC/collage slideshow aplazados. Descartado al priorizar tamaño, rendimiento e iOS sobre Windows.
- **Motor Rust + UI Swift (UniFFI)**: núcleo portable, pero dos toolchains y puente FFI; el vídeo seguiría necesitando AVFoundation. No aporta a los objetivos.
- **Tauri 2 en iOS**: sin sidecars en móvil, ffmpeg-kit retirado en 2025, Vision solo vía plugin Swift. Se acabaría escribiendo lo mismo con peor resultado.
- **Reproducir el diseño Nothing en SwiftUI**: demasiado coste de estilizar cada control; mantenibilidad va antes que estética (P10).
- **App Store de macOS** o ambas vías: sandbox y sin exiftool; innecesario para la distribución actual por GitHub (P6).
- **Normalización RMS o quitarla**: menor fidelidad; se prefiere BS.1770 real (P7).
- **WebP/AVIF de salida**: requieren librerías externas por SPM; ImageIO solo los lee (P9).
- **macOS 15 o macOS 13 como mínimo**: 15 deja fuera Macs Intel de 2017-2018; 13 renuncia a `@Observable` (P11).
- **Un único release 3.0 o Slideshow primero**: demasiado tiempo sin nada publicable, o vídeo sin motor de imagen probado debajo (P12).
- **Editar el `.xcodeproj` a mano** o crear la app como paquete SPM ejecutable: lo primero es frágil, lo segundo no genera un bundle `.app` correcto.

### 6. Pendiente de comprobar
- Fallo de la prueba manual de la fase (c) corregido el 16-10-2026: en el editor Ken Burns no respondían los botones ni los selectores porque la imagen escalada de cada celda, aunque recortada visualmente, seguía capturando los clics fuera del recuadro (`clipped` no limita la zona interactiva). Arreglado con `contentShape` y gesto en el contenedor; afectaba también a las celdas del editor de enfoque del collage.
- Mejoras pedidas por el usuario el 16-10-2026 tras la prueba de la fase (c): botón "Enfocar caras" en el editor Ken Burns (foco de inicio y fin en las caras de esa foto, con saliencia de respaldo) y plantillas superpuestas (84, con marco y sombra) disponibles solo en el modo Collages del Slideshow, como en la app antigua; el Collage estático las sigue excluyendo.
- **Recorte por pista (16-10-2026)**: el usuario planteó poder omitir silencios al principio o final de una canción. Decisión: campos **Desde** y **Hasta** por pista en tiempo de la canción (`AudioTrack.trimStart/trimEnd`); el crossfade a la siguiente se hace en el "Hasta" y la última pista repite el tramo recortado hasta el final del vídeo. Descartado indicar el minuto del vídeo en el que salta, porque deja de coincidir al cambiar duraciones o quitar fotos; el inicio por foto ya cubre ese caso. Guardado en `.caoba` (`musicTracks[].trimStart/trimEnd`, nuevo).
- **Repetir la lista de pistas (16-10-2026)**: opción "Repetir la lista si el vídeo es más largo" (`AudioOptions.loopPlaylist`), activada por defecto y visible solo con más de una pista. Al agotarse la lista se vuelve a la primera encadenando en automático con crossfade; las repeticiones ignoran los inicios por foto. Con una sola pista o la opción apagada, la última se repite sola como hasta ahora. El timeline dibuja los carriles con el mismo plan que el motor.
- **Estado de la fase (d) a 16-10-2026**: `ShutterCountReader` (exiftool primero, ImageIO de respaldo), tabla de vida útil, script de descarga de exiftool 13.59 con suma comprobada (exiftool.org solo sirve la última versión; se usa el espejo de SourceForge), carpeta vendor opcional en el proyecto, paso en la CI, vista Shutter Count con arrastre de fichero. 95 tests en verde (incluido uno con el exiftool de Homebrew). App compilando con exiftool dentro (unos 20 MB más). **Pendiente la prueba manual** con un RAW de Nikon, Sony o Pentax reales.
- **Estado de la fase (c) a 15-10-2026**: motor de vídeo, audio, R128, Ken Burns, collage slideshow y preset (`.caoba`) con 83 tests en verde, incluido un render real con audio; vista Slideshow completa (modos fotos y collages, portada/créditos, marca de agua, pistas con inicio automático o por foto, timeline Ken Burns con carriles de audio, editor Ken Burns con previsualización animada, vista previa en ventana, persistencia `.caoba`). App compilando sin avisos y arrancando. **Pendiente la prueba manual** del usuario con fotos y música reales: fidelidad de color frente al pipeline ffmpeg, calidad del H.264 por hardware, sincronía de los fundidos de audio, comportamiento del editor Ken Burns y lectura de un `.caoba` antiguo.
- **Estado de la fase (b) a 15-10-2026**: motor con plantillas, foco (Vision), collage y contact sheet (64 tests en verde); vistas de Collage (secuencia, Componer, Añadir, Ajustar foco, editor de enfoque con cambio de plantilla, modo aleatorio) y Contact Sheet; barra de destino en modo fichero. App compilando y arrancando. **Pendiente la prueba manual** del usuario, en especial el editor de enfoque (arrastre de fotos) y la reordenación de la secuencia por arrastre.
- Fallos de la prueba manual de la fase (b) corregidos el 15-10-2026: falta de botón "Ninguna" en el selector de plantillas; destino del Collage en modo fichero (ahora solo carpeta); fotos con miniatura EXIF embebida (160 px) salían pixeladas en el editor y en el collage generado porque ImageIO devuelve la embebida aunque se pida un tamaño mayor (ahora se fuerza la decodificación real cuando la embebida no llega al tamaño pedido; test añadido).
- Comprobar con fotos reales que el foco automático (objectness) recorta como se espera en retratos y paisajes; si no convence, alternativa: ponderar objectness y atención.
- **Estado de la fase (a) a 15-10-2026**: motor `CaobaCore` completo para los cinco módulos (49 tests en verde con `swift test`), app macOS compilando y arrancando con `xcodebuild` (Xcode 27 vía `DEVELOPER_DIR`), CI definida, documentación escrita. Prueba manual inicial del usuario (15-10-2026): "de momento todo bien". Queda pendiente una prueba más a fondo con carpetas grandes.
- Verificar en la app real: que la fuente Doto se carga en los títulos, que el cambio de idioma en Preferencias se aplica a todas las vistas, que arrastrar una carpeta al selector funciona, y que la lista de ficheros rinde bien con cientos de fotos (miniaturas).
- La CI usa `macos-15` y un Xcode 16; el proyecto se ha compilado localmente con Xcode 27. Ajustar el runner si GitHub ofrece una imagen con Xcode más reciente.
- Firma y notarización (Developer ID) y generación del DMG: pendientes de la cuenta de desarrollador.
- Confirmar con el usuario si la preview de vídeo del slideshow (muerta en v2.9.0) se quiere recuperar.
- Confirmar si el arrastre de carpeta al selector está realmente roto en la build publicada (no se ha ejecutado la app).
- Comprobar con Lightroom, Fotos de Apple y Finder que ven el artista/copyright escritos en XMP cuando la foto no traía tag EXIF previo (exiftool sí los lee).
- Si se elige Swift: validar con fotos reales la gestión de color sRGB → BT.709 en `AVAssetWriter`; comprobar que `CGImageDestinationCopyImageSource` escribe metadatos correctamente en macOS 26 (hay avisos de fallos silenciosos desde macOS 12); decidir R128 propio o simplificado; decidir Shutter Count en iOS (solo Nikon o portar descifrado Sony/Pentax).

## 2026-10-16 — Rediseño de la pantalla de Slideshow

### 1. La petición tal como se ha entendido
**Confirmada por el usuario el 16-10-2026.**

**Qué se hace**: rediseñar la pantalla del módulo Slideshow de la app macOS, sin cambiar el motor, para que el timeline sea el centro de la pantalla y todo lo que afecta a una foto o a una pista se edite sobre ella.

**Disposición**
- **Barra de carpeta** arriba, como hasta ahora.
- **Barra del timeline**: selector Fotos / Collages, botón para abrir el panel de fotos, "Asignar efectos", (en Collages) Componer y Añadir, zoom del timeline y duración total.
- **Timeline a toda la anchura** con regla de tiempo: tarjetas de portada, fotos (o collages) y créditos, con anchura proporcional a su duración; miniatura, duración y etiqueta del efecto. Arrastrar reordena; estirar el borde cambia la duración de esa foto; una casilla al pasar el ratón (o el menú contextual) la excluye; clic la selecciona.
- **Carriles de música** bajo las fotos, en la misma escala: un bloque por pista que se arrastra para fijar el inicio (con imán a los bordes de las fotos y al final de la pista anterior) y se estira por los bordes para el recorte Desde/Hasta. Las repeticiones de la lista se dibujan atenuadas. "Añadir pista" en el carril.
- **Inspector a la derecha**, según la selección:
  - nada seleccionado: formato, segundos por foto (con "Igualar duraciones"), fundido, marca de agua, ajustes globales de Ken Burns con lo avanzado plegado, y los conmutadores de música (repetir lista, fundido de salida, normalizar);
  - foto: efecto, "Enfocar caras", duración propia, encuadre de inicio y fin editable en el propio inspector con previsualización animada y **botón de ampliar** que abre el mismo contenido a pantalla grande;
  - pista: nombre y duración, inicio (`m:ss` del vídeo), Desde / Hasta, quitar;
  - collage (modo Collages): editor de enfoque y cambio de plantilla, aparición y mantenimiento.
- **Panel de fotos plegable** a la izquierda, cerrado por defecto: orden por nombre o fecha, filtro de orientación, Todas / Ninguna y casillas.
- **Barra de acción al pie**: destino del vídeo con Elegir, duración estimada, Vista previa y Generar vídeo.

**Modelo de datos (cambios)**
- El inicio de una pista pasa a guardarse como **tiempo del vídeo** (`startTime`); desaparece el modo "en la foto X". Al añadir una pista se coloca tras la anterior (crossfade incluido). Los `.caoba` que traigan `startPhoto` se convierten a tiempo al cargarlos.
- Cada foto puede tener **duración propia** (`durations` por nombre de fichero en el preset); si no la tiene, usa el valor global.
- Todo lo demás (efectos y puntos por fichero, recortes, repetición de lista, collage) se mantiene.

**Supuestos que fijo yo**
- Anchura de las tarjetas: entre 60 y 400 píxeles según zoom, con un control deslizante de zoom del timeline; con muchas fotos se desplaza horizontalmente.
- Teclado: Suprimir excluye la foto seleccionada o quita la pista; flechas cambian la selección.
- La vista previa sigue en ventana propia; el editor de encuadre ampliado reutiliza el componente del inspector.
- Collage y Contact Sheet no cambian en esta petición.

### 2. Preguntas y respuestas
*(Se van añadiendo de una en una.)*

**P1. ¿El inspector sustituye al editor Ken Burns modal o conviven?** (1: sustituye; 2: conviven con botón "Editar encuadre…"; 3: inspector con botón de ampliar a pantalla grande)
R: Opción 3. El encuadre se edita en el inspector y un botón lo abre a tamaño grande cuando se quiere precisión.

**P2. ¿Cómo se fija el inicio de una pista en el timeline?** (1: arrastre libre con imán, inicio como tiempo del vídeo; 2: arrastre que se engancha a una foto; 3: sin arrastre, solo inspector)
R: Opción 1. El usuario señala que así sobra el campo "Inicio en la foto X": desaparece. El inicio se guarda como segundos del vídeo; "tras la anterior" sigue siendo el modo por defecto al añadir una pista. El recorte Desde/Hasta se hace estirando los bordes del bloque y con campos en el inspector. Asumido el riesgo de que al cambiar duraciones la música no se desplace con las fotos.

**P3. ¿Qué hacemos con la lista de ficheros?** (1: panel lateral plegable, cerrado por defecto; 2: hoja modal; 3: fija debajo del timeline)
R: Opción 1. Excluir fotos también desde la tarjeta del timeline; orden manual arrastrando tarjetas.

**P4. ¿Las fotos pueden tener duración propia?** (1: sí, estirando el borde de la tarjeta, con anchura proporcional al tiempo; 2: solo valor global)
R: Opción 1. El valor global ajusta las fotos sin duración propia; botón "Igualar duraciones".

### 3. Fuentes analizadas
- Captura de la pantalla actual del Slideshow (16-10-2026) y el código de `SlideshowView`, `KenBurnsViews`, `CollageSequenceEditor` y `FileListView`.

### 4. Decisiones
- **Plan aprobado el 16-10-2026**: motor con `StartMode.atTime` (y `.atPhoto` solo para leer ficheros antiguos); `SlideshowDocument` como modelo de pantalla; `SlideshowTimelineView` con regla, zoom, tarjetas proporcionales, estirado, exclusión y reordenación; carriles de música con arrastre e imán y asas de recorte; `SlideshowInspector` con contenidos vídeo / foto / pista / collage; `KenBurnsFramingView` compartido entre inspector y modal grande; panel de fotos plegable; barra de acción al pie; modo Collages sobre el mismo timeline; teclado; preset con `startTime` y duraciones por foto.

### 5. Alternativas descartadas
- Inspector que sustituye del todo al modal o que convive con él sin ampliar (P1): se eligió inspector con botón de ampliar.
- Inicio de pista enganchado a una foto o solo desde el inspector (P2): se eligió arrastre libre con imán; el usuario prefirió quitar el "Inicio en la foto X".
- Lista de ficheros como hoja modal o fija bajo el timeline (P3): panel plegable.
- Solo duración global (P4): el timeline pierde la escala real.

### 6. Pendiente de comprobar
- **Ajuste tras la primera prueba (16-10-2026)**: el usuario pidió el timeline a toda la anchura en la parte inferior, las secciones como pestañas arriba (Fotos/Collages, Vídeo, Portada y marca, Música) y que lo seleccionado abra una pestaña contextual; el zoom pasa a la cabecera del timeline. Fallo corregido: con el timeline más ancho que la ventana, el `ScrollView` se quedaba los arrastres de los bloques de música; ahora los gestos de bloques, asas y estirado van con `highPriorityGesture` y el scroll es solo horizontal.
- Segundo ajuste (16-10-2026): el bloque de una pista medía todo el segmento del plan de audio (hasta el final del vídeo en la última pista), con lo que al arrastrarlo parecía anclado por la derecha; ahora el bloque mide la canción recortada y el relleno (vueltas de la misma canción o repetición de la lista) se dibuja atenuado. Las asas de recorte no respondían porque el gesto de mover tenía prioridad alta en el contenedor; ahora va en el cuerpo del bloque y las asas son hermanas por encima.
- Tercer ajuste (16-10-2026): la pestaña contextual con el nombre completo del fichero hacía crecer el control de pestañas más que la ventana y empujaba fuera la barra lateral (título acotado a 18 caracteres). El timeline terminaba en el fin del vídeo y cortaba las pistas más largas: ahora se extiende hasta donde acabe el audio, con una marca "Fin del vídeo" y el tramo de pista que no sonará atenuado.
- Duración propia por collage (16-10-2026): cada collage del slideshow puede tener su propio "mantener" (`CollageRow.hold`, `SequenceItem.hold`), ajustable estirando la tarjeta o con el deslizador de su pestaña, con vuelta al valor global; se guarda en `collage.holdByRow`. Las fotos ya lo tenían (`durations`).
- **Estado a 16-10-2026**: rediseño implementado (modelo `SlideshowDocument`, timeline, inspector, encuadre compartido, panel de fotos, barra de acción, modo Collages, teclado, preset con `startTime` y duraciones por foto). Motor con 87 tests en verde; app compilando sin avisos y arrancando. **Pendiente la prueba manual** del usuario.
- Prueba manual del arrastre de bloques de música y del estirado de tarjetas con muchas fotos (rendimiento del timeline con cientos de tarjetas).
- Cuarto ajuste (16-10-2026): la pestaña contextual ya no va en un `ScrollView`; el collage se encaja a la altura disponible con los controles a la derecha y los paneles de encuadre Ken Burns se dimensionan desde la altura real (ya no hay altura aproximada).

## 2026-10-16 — Deshacer renombrados en sitio

### 1. La petición tal como se ha entendido
Al renombrar sobrescribiendo los originales, la app guarda un registro de cada operación (fecha, modo y lista de nombre viejo → nombre nuevo) para poder volver atrás. En el Renombrador aparece un botón "Deshacer último renombrado" cuando la carpeta tiene historial; deshace la última operación completa, comprobando antes que los ficheros siguen con los nombres nuevos (si alguno falta, se avisa y se deshacen solo los posibles), y permite seguir deshaciendo hacia atrás en orden. Con "copias nuevas" no se registra nada porque los originales se conservan. Confirmada por el usuario al elegir la opción 1 de la única pregunta.

### 2. Preguntas y respuestas
**P1. ¿Dónde se guarda el registro?** (1: fichero oculto `.caoba-renames.json` en la carpeta; 2: sección del `.caoba`; 3: Application Support por carpeta)
R: Opción 1.

### 3. Fuentes analizadas
- `Renamer` (`CaobaCore`) y `RenamerView`.

### 4. Decisiones
- Primera versión: registro en `.caoba-renames.json`. **Cambiado el mismo día a petición del usuario**: el historial pasa a ser la sección `renameHistory` del `.caoba`, declarada como sección protegida; "Reiniciar" borra el resto de secciones y la conserva (`CaobaConfig.resetSettings`), el indicador "Configuración restaurada" no la cuenta (`hasSettings`) y todas las escrituras del `.caoba` pasan por un cerrojo para que el guardado automático del Slideshow y el historial no se pisen. Un solo fichero oculto por carpeta.
- `Renamer.execute` registra la operación automáticamente al sobrescribir (solo las entradas que se renombraron de verdad); `RenameHistory.undoLast` invierte el plan con la misma lógica de dos pasadas y elimina la operación del registro.

### 5. Alternativas descartadas
- Fichero aparte `.caoba-renames.json` (implementado primero y retirado: dos ficheros ocultos por carpeta) y Application Support (se pierde al mover la carpeta).

### 6. Pendiente de comprobar
- Prueba manual: renombrar en sitio, deshacer, y deshacer dos operaciones seguidas.

## 2026-10-16 — README y landing (GitHub Pages)

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo: la petición venía con la referencia y el alcance claros)*
Reescribir `README.md` como explicación de la app tomando como referencia el README de CAOBA Foto Utils (Electron) y adaptándolo a la versión Swift, y crear `index.html` en la raíz como landing para GitHub Pages.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `README.md` de `caoba-foto-utils` (estructura, módulos, enlaces a caobafoto.com y Buy Me a Coffee, logo).

### 4. Decisiones
- README en español con la misma estructura que el antiguo (acerca de, 9 módulos, interfaz, tecnologías, uso) más instalación, diferencias con la versión Electron y nota sobre exiftool.
- Landing en `index.html` en la raíz (GitHub Pages desde `main` / raíz), estática, sin dependencias salvo Google Fonts: estética de la app (OLED negro o papel claro, trama de puntos, Doto en titulares, rojo CAOBA), español e inglés con conmutador, tema claro/oscuro, y botón de descarga que consulta la última release en GitHub para enlazar el DMG directamente.
- Logo e icono copiados a `assets/` para la landing y el README.

### 5. Alternativas descartadas
- Publicar Pages desde `docs/`: expondría la bitácora y la documentación interna como parte del sitio.
- Capturas de pantalla en la landing: no hay capturas limpias todavía; se añadirán cuando haya una release.

### 6. Pendiente de comprobar
- Activar GitHub Pages (rama `main`, carpeta raíz) tras publicar el commit, y revisar la landing en móvil.

## 2026-10-16 — Releases en local

### 1. La petición tal como se ha entendido
*(modo directo)* Revisar si se generaban releases para Apple Silicon e Intel y, al comprobar que no había ninguna, crear un script local que compile el binario universal, cree el DMG y lo publique como release en GitHub. El usuario prefirió el script en local a un workflow de Actions, de momento.

### 2. Preguntas y respuestas
**P1. ¿Script local, o script más workflow?** R: Solo el script en local por ahora.

### 3. Fuentes analizadas
- `ci.yml` (compilaba solo la arquitectura del runner y sin releases) y el `release.yml` de la app Electron (dos DMG, uno por arquitectura).

### 4. Decisiones
- Un único DMG **universal** (`ARCHS="arm64 x86_64"`): en Swift no hay módulos nativos por arquitectura, así que no hacen falta dos instaladores como en Electron.
- Firma ad hoc hasta tener Developer ID; el usuario abre con clic derecho → Abrir la primera vez (documentado en README y landing).
- `Tools/make-release.sh` con `--publish` opcional: etiqueta `v<versión>`, `gh release create` con notas generadas. Verificado en local: 95 tests, binario `x86_64 arm64`, DMG de 12 MB que monta y arranca.

### 5. Alternativas descartadas
- Workflow de Actions para releases: aplazado; cuando se quiera, debe ejecutar este mismo script.
- Dos DMG por arquitectura: innecesario con un binario universal.

### 6. Pendiente de comprobar
- Probar el DMG en un Mac Intel real.
- ~~Publicar la primera release `v3.0.0` cuando el usuario lo indique~~ Publicada el 16-10-2026 (`CAOBA-3.0.0.dmg`, 12 MB, binario universal); la API de GitHub ya la devuelve como última release, así que la landing enlaza el DMG.

## 2026-10-16 — Landing sin referencias a la versión anterior y con capturas de la app

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* Quitar del README y de `index.html` cualquier referencia a la reescritura en Swift o a la versión anterior (Electron), y usar capturas de pantalla reales de la app en la landing, cargando la carpeta `~/Downloads/A&S` como carpeta de ejemplo.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `README.md` e `index.html` actuales; `AppState` (arranque de la app) y las vistas de los módulos para dejarlas con contenido.

### 4. Decisiones
- Las capturas las hace **la propia app** con argumentos de arranque (`--folder`, `--module`, `--window`, `--state`, `--screenshot`, `--delay`): `screencapture -l` necesita permiso de grabación de pantalla y fallaba; la app captura su propia ventana con `CGWindowListCreateImage` (resuelto por `dlsym` para no arrastrar el aviso de obsolescencia). Antes de capturar activa la app, pone el foco en una vista invisible (si no, el primer botón salía con el anillo rojo) y fija 1440×900, que en Retina da 2880×1800.
- `--state clave=valor` deja módulos con contenido en pantalla (Collage en «Aleatorias» con plantillas de 3 fotos, QR con una URL, marca de agua con el logo de CAOBA, renombrador con un patrón de fecha). Son enganches de una línea en `onAppear` de cada vista.
- En la landing: captura grande del Slideshow bajo el hero (con enlace a la imagen completa), y una captura al principio de cada tarjeta de módulo. En las tarjetas estrechas la imagen se amplía al 200 % y se desplaza con `--x`/`--y` a la zona interesante (formulario o vista previa). La imagen social (`og:image`) es también la captura del Slideshow.
- Capturas guardadas en `assets/screenshots/` en JPEG a 1600 px (unos 200 KB cada una) para no cargar el repo con PNG de 2880 px.
- Shutter Count no lleva captura: no hay ningún RAW con contador de disparos a mano y la pantalla vacía no aporta nada.

### 5. Alternativas descartadas
- `screencapture` o ScreenCaptureKit: requieren permiso de grabación de pantalla que no se puede conceder desde la terminal.
- `cacheDisplay` de la vista raíz: dejaba la barra lateral en blanco (no pinta los fondos translúcidos); queda solo como respaldo.
- Persistir el contenido de los módulos en `.caoba` para las capturas: solo el Slideshow guarda su estado por carpeta; añadir persistencia a los demás solo para esto era desproporcionado.

### 6. Pendiente de comprobar
- Revisar la landing publicada en Pages (móvil y tema claro) y repetir las capturas cuando cambie la interfaz; conseguir un RAW con contador para la captura de Shutter Count.

## 2026-10-16 — Titular de la landing en degradado

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* En el titular «CAOBA» de la landing, todas las letras claras y el rojo entrando en degradado desde abajo en todas ellas, en lugar de «CAO» blanco y «BA» rojo.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `index.html` (CSS del hero).

### 4. Decisiones
- Degradado vertical recortado al texto (`background-clip: text`): rojo CAOBA en el 22 % inferior, fundiendo al color de tinta a partir del 68 %. En tema claro la «tinta» es negra, así que las letras van de negro a rojo; en oscuro, de blanco a rojo.

### 5. Alternativas descartadas
- Mantener el `em` rojo en «BA»: era justo lo que se quería cambiar.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Botón de donativo en la landing

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* Añadir un botón de donativo en la barra superior y entre los botones principales del hero de `index.html`.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `index.html` (ya tenía el enlace a Buy Me a Coffee en la sección de descarga).

### 4. Decisiones
- Mismo enlace en los tres sitios (`buymeacoffee.com/marcosesperon`), abre en pestaña nueva. En la barra va como chip junto a idioma y tema; en el hero como tercer botón tras «Descargar» y «Ver el código»; el de la sección de descarga se mantiene.
- Icono de taza en SVG en línea en lugar del emoji: el emoji depende de la fuente del navegador y salía diminuto con la fuente monoespaciada.
- En móvil el chip de la barra se queda solo con la taza para que quepa; la regla necesita más especificidad que las de idioma (`html[data-lang] ...`), si no estas ganan y el texto vuelve a aparecer.

### 5. Alternativas descartadas
- Un botón rojo (primario) para el donativo: el primario debe seguir siendo la descarga.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Donativo en la app y banda de versión nueva

### 1. La petición tal como se ha entendido
Tres cosas en la app de macOS, tomando como referencia la versión anterior:

1. **Botón de donativo en el pie de la barra lateral**, bajo «caobafoto.com», que abre `buymeacoffee.com/marcosesperon` en el navegador. Texto «Hacer donación» con icono de taza, estilo nativo (enlace o botón discreto, no el amarillo de Buy Me a Coffee).
2. **Diálogo de donativo al arrancar**, un segundo después de abrir la app, con la misma cadencia que la versión anterior: se muestra en el primer arranque y después como máximo **cada 7 días**. Textos adaptados de los antiguos («CAOBA es gratuito», «si te ha resultado útil… considera una pequeña donación», firma y enlace a caobafoto.com) en español e inglés; botones «Hacer donación» y «Ahora no». La fecha del último aviso se guarda en la preferencia ya reservada (`caoba.donation.lastShown`). No se muestra cuando la app arranca en modo captura (`--screenshot`).
3. **Banda de versión nueva al arrancar**: la comprobación contra las releases de GitHub ya existe y deja un enlace en el pie de la barra lateral. Se añade además una banda fina sobre el contenido, «Nueva versión X.Y.Z disponible», con botón «Descargar» (abre la página de la release) y botón de cerrar. Una vez cerrada no vuelve a aparecer para esa misma versión (se guarda la versión descartada); el enlace del pie se mantiene siempre.

*Confirmación: «confirmo, adelante con el plan pero aprovecha para quitar el botón principal de ver el código y poner el de donativo con fondo amarillo» (16-10-2026). Se añade por tanto, en la landing: quitar «Ver el código» del hero y poner el botón de donativo en amarillo Buy Me a Coffee.*

### 2. Preguntas y respuestas
**P1. ¿Cadencia del diálogo de donativo?** R: «manten» (la de la versión anterior: primer arranque y luego cada 7 días).
**P2. ¿Basta el enlace del pie para la versión nueva o también aviso al arrancar?** R: también, con la banda al arrancar.

### 3. Fuentes analizadas
- App anterior: `assets/js/caoba.js` (diálogo cada 7 días guardando la fecha en `localStorage`, aviso flotante de versión durante 15 s) e `index.html` (botón en el pie de la barra lateral y textos del diálogo).
- App nueva: `AppState` (ya existía `VersionCheck` con comparación semver y el enlace del pie), `Preferences` (clave del donativo ya reservada), `ContentView`.

### 4. Decisiones
- **Pie de la barra lateral**: botón enlace «Hacer donación» con icono de taza bajo «caobafoto.com», mismo estilo que ese enlace. Las URL de la web y del donativo son constantes de `AppState` para que pie y hoja compartan enlace.
- **Hoja de donativo** (`DonationSheet`): hoja nativa con icono de la app, título en Doto, los dos párrafos adaptados de la antigua, firma, enlace a caobafoto.com y botones «Ahora no» / «Hacer donación» (principal, abre el navegador y cierra). La fecha se guarda **al mostrarla**, igual que antes, así «Ahora no» y cerrar cuentan igual. El enlace no es enfocable para que el foco inicial de la hoja no caiga en él con un anillo rojo.
- **Banda de versión** (`UpdateBanner`): fila fina encima de la barra de carpeta con icono, «Nueva versión X disponible», «Descargar» y cierre; entra y sale con animación. Al cerrar se guarda la versión en `caoba.update.dismissedVersion`; la banda solo vuelve con una versión distinta. El enlace del pie se mantiene siempre.
- Orden de arranque: argumentos de línea de comandos → hoja de donativo (espera 1 s) → comprobación de versión. En modo captura (`--screenshot`) no se enseña nada salvo que se pida con `demo.donation` / `demo.update`, que sirven para revisar las pantallas.
- Para capturar la hoja hubo que pedir también las ventanas por encima de la principal (`optionOnScreenAboveWindow` dentro del marco de la ventana), porque una hoja es una ventana aparte.
- Traducciones añadidas al final del catálogo sin reordenarlo (Xcode ordena con su propio criterio y regenerar el JSON producía un diff de todo el fichero).
- **Landing**: el hero queda con «Descargar para macOS» (rojo) e «Invítame a un café» (amarillo `#FFDD00`, texto oscuro); «Ver el código» desaparece del hero pero GitHub sigue en la barra superior y en la sección de descarga.

### 5. Alternativas descartadas
- Aviso de versión flotante de 15 s como el antiguo: desaparece solo y se pierde; la banda se queda hasta que el usuario decide, y se recuerda por versión para no molestar.
- Guardar la fecha del donativo solo al pulsar «Hacer donación»: la hoja saldría en cada arranque a quien no quiera donar.
- Botón amarillo de Buy Me a Coffee dentro de la app: en la app se mantiene el aspecto nativo; el amarillo se usa solo en la web.

### 6. Pendiente de comprobar
- Ver la banda con una release real más nueva: publicada `v3.0.1` el 16-10-2026 con estos cambios (`CAOBA-3.0.1.dmg`, 11 MB); un CAOBA 3.0.0 instalado debería mostrarla al arrancar. Nota para el futuro: la compilación en Release reordena `Localizable.xcstrings`, así que conviene compilar y commitear antes de lanzar `--publish`, que exige el árbol limpio.

## 2026-10-16 — Repositorio renombrado a `caoba`

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* Cambiar el repositorio de `marcosesperon/caoba-photo-utils` a `marcosesperon/caoba`, y que la app actualice sus enlaces y la comprobación de versiones.

### 2. Preguntas y respuestas
**P1. ¿Lo renombro yo con `gh` y cambio las referencias?** R: «dale».

### 3. Fuentes analizadas
- Referencias al nombre antiguo: `AppState` (API de releases y enlace de la banda), `index.html` (enlaces, consulta de la release, `og:image`), `README.md` (insignia y enlace a la release).

### 4. Decisiones
- Renombrado con `gh repo rename caoba`; `gh` actualizó el remoto local. GitHub redirige el nombre antiguo en web, git y API, así que CAOBA 3.0.0 y 3.0.1 siguen encontrando las releases.
- Todas las referencias pasan al nombre nuevo. La landing cambia de URL a `https://marcosesperon.github.io/caoba/` (Pages no redirige); se actualiza también la URL de inicio del repositorio.
- La carpeta local sigue llamándose `caoba-photo-utils`: renombrarla no afecta a nada del proyecto y se puede hacer en cualquier momento desde Finder.
- Las entradas anteriores de esta bitácora conservan el nombre antiguo: es un registro histórico.

### 5. Alternativas descartadas
- Dejar las URL antiguas confiando en la redirección: funciona, pero deja el nombre viejo en la app y la web para siempre.

### 6. Pendiente de comprobar
- Que Pages sirva la landing en la URL nueva tras el push; publicar 3.0.2 cuando convenga para que la app lleve las URL nuevas.

## 2026-10-16 — Texto de uso en las proporciones

### 1. La petición tal como se ha entendido
En todos los sitios donde se presentan proporciones (16:9, 9:16, 4:5, 5:4, 3:2, 2:3…) añadir un texto de ejemplo de uso (TV, Reels, Stories, publicación de Instagram…). Confirmada con la tabla de textos propuesta: «me valen, adelante».

### 2. Preguntas y respuestas
**P1. ¿Valen estos textos? (16:9 TV, YouTube · 9:16 Reels, Shorts, TikTok, Stories · 4:5 Publicación de Instagram · 5:4 Publicación apaisada · 3:2 / 2:3 Foto clásica horizontal/vertical · 1:1 Cuadrado, Instagram · 3:1, 2:1 Panorámica · 1:3 Tira vertical)** R: sí.

### 3. Fuentes analizadas
- `ProcessorView` (recorte), `TemplateViews` (filtro de plantillas y tarjetas), `SlideshowDocument` (formato de vídeo, que ya tenía texto de uso), `templates.json` (proporciones existentes: 16:9, 9:16, 4:5, 5:4, 3:2, 2:3, 1:1, 3:1, 2:1, 1:3).

### 4. Decisiones
- Un único sitio para los textos (`AspectUsage`): `hint(for:)` da el texto y `text(for:)` compone «16:9 · TV, YouTube». Lo usan el recorte del Procesador y el filtro «Proporción» de plantillas (Collage, Slideshow y editor de secuencia).
- En las tarjetas de plantilla se mantiene «3 · 16:9» y el uso va en el tooltip, para no ensanchar la cuadrícula.
- El formato de vídeo del Slideshow ya tenía texto; se unifican los términos con la tabla (Reels, Shorts, TikTok, Stories / Publicación de Instagram / Publicación apaisada).
- Argumento de captura `collage.aspect=<etiqueta>` para ver el filtro con una proporción elegida.

### 5. Alternativas descartadas
- Texto de uso también en las tarjetas de plantilla: no cabe a 90 puntos sin partir en dos líneas.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Composición de collages según el contenido de las fotos

### 1. La petición tal como se ha entendido
Al componer secuencias de collages (en Collage y en los collages del Slideshow, que comparten editor), añadir un reparto **según el contenido** de las fotos, además del aleatorio actual:

- En la hoja de «Componer» aparece un selector «Reparto: Aleatorio / Según el contenido» y, con el segundo, una casilla «Permitir reordenar fotos» (desactivada por defecto). Se respetan las plantillas permitidas marcadas en esa misma hoja.
- Al pulsar Componer con «Según el contenido», la app analiza cada foto marcada (caras y sujeto principal con Vision, sobre miniatura, con progreso y cancelable; el resultado se guarda en memoria para no repetirlo).
- De cada foto se obtiene: orientación, caja del sujeto (unión de caras o, si no hay, de objetos salientes), tamaño del sujeto respecto al encuadre y número de caras.
- Para cada grupo de fotos consecutivas (orden de la lista), el algoritmo elige entre las plantillas permitidas la que mejor puntúa, decidiendo también cuántas fotos van en el grupo (1 a 9, lo que permitan las plantillas) y qué foto va en cada celda. Puntúa: cuánto del sujeto sobrevive al recorte de la celda, si la orientación casa, caras y sujetos grandes en celdas grandes, y penaliza fotos de grupo en celdas pequeñas. Si una foto no tiene nada detectable, cuenta solo la orientación (como ahora).
- Con «Permitir reordenar fotos», el algoritmo puede intercambiar fotos entre collages cercanos para mejorar el encaje.
- El resultado es la misma secuencia editable de siempre, con los puntos de foco ya puestos a partir del análisis (no hace falta «Ajustar foco» después), y se puede retocar celda a celda como hasta ahora.
- El reparto aleatorio sigue igual.

*Confirmación: «dale» (16-10-2026). Plan aprobado: «adelante».*

### 2. Preguntas y respuestas

**P1. ¿Dónde vive la función: selector «Reparto: Aleatorio / Según el contenido» en la hoja de Componer, o botón nuevo?** R: 1, el selector en la hoja de Componer.
**P2. ¿Mantener el orden de las fotos o permitir reordenar?** R: mantener el orden por defecto, con una casilla «Permitir reordenar fotos» en la hoja.
**P3. ¿Decide el algoritmo cuántas fotos van en cada collage o se fija un tamaño?** R: 1, lo decide el algoritmo entre las plantillas permitidas (el filtro «Fotos» acota si hace falta).

### 3. Fuentes analizadas
- `FocusDetector` (caras y saliencia con Vision; solo devolvía un punto), `CropGeometry.rect(in:ratio:focus:)` (el recorte real del render), `CollageRenderer.group` y `assignByAspect` (esta última existía pero no la usaba la app), `CollageSequenceEditor`, `TemplatePickerSheet` y `SlideshowDocument.compose` (los dos sitios donde se compone), `AppState` (orden de ficheros).

### 4. Decisiones
- **Modelo sin cambios**: la secuencia sigue siendo «plantillas en orden, fotos consumidas en orden de la lista». El reparto por contenido decide un **nuevo orden de las fotos marcadas** (dentro de cada grupo, y entre grupos si se permite reordenar) y la app lo aplica a la lista con `reorderCheckedFiles`, dejando las no marcadas donde estaban. Así las tarjetas, el arrastre y el editor de foco funcionan igual que antes.
- **Detector**: `FocusResult` lleva ahora la caja del sujeto (unión de caras o de objetos salientes); el punto sigue igual, así que nada de lo existente cambia. El análisis usa el modo «Caras» (caras y, si no hay, saliencia) y comparte caché con «Ajustar foco».
- **Puntuación foto‑celda** (`ContentComposer.score`): con sujeto, 70 % cuánto sujeto sobrevive al recorte de la celda (mismo cálculo que el render) y 30 % orientación; sin sujeto, solo orientación. Más 0,3 × importancia × tamaño relativo de la celda; −0,4 × (1 − tamaño) si hay 3 o más caras; −0,15 × (1 − importancia) × tamaño para no regalar la celda grande a una foto sin interés. La proporción real de una celda es la de la celda por la del lienzo.
- **Reparto**: programación dinámica sobre la posición en la lista, maximizando la suma de puntuaciones; así el tamaño de cada grupo lo decide el contenido y el óptimo es exacto manteniendo el orden. Asignación foto‑celda exhaustiva hasta 5 fotos y voraz (celdas grandes primero) de 6 a 9. Las fotos que no quepan quedan fuera al final, penalizadas para que solo pase si no hay otra.
- **Reordenar**: búsqueda local de intercambios de una foto entre collages vecinos (siguiente y el de después) mientras suba la puntuación, máximo 6 pasadas, y al final cada grupo vuelve a elegir plantilla de su tamaño.
- **Interfaz**: `ComposeModeControls` (selector «Reparto» y casilla) compartido por las dos hojas; progreso «Analizando X de N fotos…» con Cancelar en la fila de botones del editor; cancelar deja todo como estaba. Las hojas crecen 60 puntos para los controles.
- Ganchos de captura/prueba: `collage.compose=content` abre la hoja en ese modo, `collage.autocompose=content` (+ `collage.reorder=1`) compone con todas las plantillas de 2 a 4 fotos, y `capture.sheets=1` incluye las hojas en la captura.

### 5. Alternativas descartadas
- Guardar el orden de fotos dentro de cada `SequenceItem`: obligaba a cambiar `rows(from:)`, el arrastre de tarjetas y el editor de foco; reordenar la lista es más simple y el usuario ve lo que ha pasado.
- Asignación foto‑celda con el método húngaro: exacto para cualquier tamaño, pero con 5 fotos las permutaciones son 120 y de 6 a 9 el voraz por celdas grandes es suficiente.
- Búsqueda global con reordenación libre entre todas las fotos: coste combinatorio y el usuario pidió respetar el orden por defecto; el intercambio entre vecinos mejora lo que importa sin desordenar el reportaje.
- Usar `assignByAspect` existente: solo mira proporción; se deja como está por si se usa en otro sitio.

### 6. Pendiente de comprobar
- Afinar pesos con reportajes reales (paisajes, detalles) y ver si el análisis sobre RAW resulta lento en carpetas grandes.

## 2026-10-16 — Ajustes de Componer guardados por carpeta y filtro por tipo de plantilla

### 1. La petición tal como se ha entendido
Dos mejoras en la hoja «Componer secuencia» (Collage y Slideshow):

1. **Guardar los ajustes de la hoja por carpeta**, en el `.caoba`, para que al volver a entrar (en la misma sesión o en otra) aparezca como se dejó: reparto (aleatorio / según el contenido), «Permitir reordenar fotos», filtros de fotos, proporción y tipo, y las plantillas marcadas. Un juego para Collage (sección nueva `collage` del `.caoba`) y otro para Slideshow (dentro de su sección `slideshow`, que ya guarda la secuencia). Se guardan al pulsar Componer y también al cambiar la selección, y «Reiniciar» los borra como al resto de ajustes de la carpeta.
2. **Filtro «Tipo»** en los filtros de plantillas del Slideshow (hojas Componer y Añadir): «Todas / Básicas / Superpuestas», para poder marcar «Todas las visibles» de un tipo concreto. En Collage no aparece porque ahí no se ofrecen las superpuestas.

*Confirmación: «si» (16-10-2026). Plan aprobado: «adelante».*

### 2. Preguntas y respuestas
**P1. ¿Ajustes globales de la app o por carpeta en el `.caoba`?** R: 2, por carpeta.

### 3. Fuentes analizadas
- `SlideshowPreset` y `SlideshowDocument.makePreset/loadPresetIfNeeded` (el Slideshow ya guardaba la secuencia por carpeta con autoguardado), `CaobaConfig` (secciones del `.caoba`, `resetSettings` respeta solo `renameHistory`), `CollageView` (no guardaba nada por carpeta), `TemplateFilters` y `TemplatePickerSheet`.

### 4. Decisiones
- Un único tipo `ComposeSettings` (reparto, reordenar, filtros y plantillas marcadas, todo opcional) que el Slideshow guarda dentro de su sección `slideshow.collage.compose` y Collage en una sección nueva `collage.compose` del `.caoba` (`CollageFolderSettings`). Los `.caoba` antiguos siguen leyéndose.
- En la app, el estado de la hoja (`ComposeSheetState`) vive en el padre (Collage: `CollageView`; Slideshow: `SlideshowDocument`) y la hoja lo recibe por binding; así se puede guardar y restaurar. En Collage las plantillas marcadas son las mismas de la pestaña «Aleatorias», como ya ocurría.
- Guardado: Collage escribe la sección en cuanto cambia cualquier ajuste o la selección (con guarda para no escribir mientras se restaura o si la carpeta aún no es la cargada); Slideshow usa su autoguardado de 2 s con `didSet`. Al cambiar de carpeta se restaura lo de esa carpeta; «Reiniciar» (`configResetToken`) vuelve a los valores por defecto en pantalla además de borrar la sección.
- Filtro «Tipo» (`CollageTemplates.TemplateType`: básicas / superpuestas) en `TemplateFilters`, solo donde se ofrecen las superpuestas (las dos hojas del Slideshow). El filtro de la hoja de Añadir del Slideshow tiene su propio estado y no se guarda.
- Ganchos de captura: `collage.compose=open` y `slideshow.compose=open` abren la hoja tal como esté guardada.
- Verificado con BOOK: componer por contenido con reordenar, cerrar la app, volver a abrir la hoja y aparece «Según el contenido», reordenar marcado y las 332 plantillas de 2 a 4 fotos seleccionadas; el `.caoba` tiene las dos secciones.

### 5. Alternativas descartadas
- Guardar en preferencias globales: el usuario prefirió por carpeta (P1).
- Un selector de tipo también en Collage: allí no se ofrecen superpuestas, sería un filtro sin efecto.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Variedad en el reparto según el contenido

### 1. La petición tal como se ha entendido
«El componer según el contenido está funcionando, pero repite mucho»: en el Slideshow, con 16:9, salían «Single» y «60/40» una y otra vez. Plan aprobado («dale»): penalizar repetir plantilla, singles solo para fotos que destaquen y una pasada de variedad.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `ContentComposer.compose` (reparto por programación dinámica) y la captura del timeline del usuario.

### 4. Decisiones
- **Causa**: el reparto maximizaba la puntuación por grupo y, con fotos parecidas, la plantilla ganadora es siempre la misma; las de una foto salían muy favorecidas (todo el sujeto se conserva y se llevan la bonificación de celda grande). Nada penalizaba repetir.
- **Memoria del grupo anterior**: la programación dinámica pasa a tener como estado (posición, plantilla del grupo anterior). Repetir la misma plantilla resta 0,3 por foto del grupo; repetir solo el número de fotos resta 0,08 por foto, para que varíe también el tamaño.
- **Singles**: una plantilla de una foto resta 0,25 salvo que la foto tenga importancia ≥ 0,85 (grupo de gente o sujeto que llene el encuadre).
- **Pasada de variedad** al final: si la plantilla de un grupo ya salió en los tres anteriores, se prueba la mejor del mismo número de fotos que no haya salido en los tres anteriores ni en los tres siguientes, y se cambia si pierde como mucho 0,12 por foto. Cubre el «single, 60/40, single, 60/40» que la memoria de un solo grupo no ve.
- Las puntuaciones de cada (posición, plantilla) se calculan una sola vez; el estado extra multiplica por el número de plantillas, pero con 300 plantillas y 100 fotos sigue siendo inmediato.
- Tests: con 24 fotos iguales y seis plantillas 16:9, ninguna se repite más de dos veces seguidas, salen al menos tres distintas y los singles no pasan de un tercio; un single sí se elige para una foto que destaca.

### 5. Alternativas descartadas
- Estado con las dos plantillas anteriores en la programación dinámica: exacto, pero el coste crece con el cuadrado del número de plantillas (con 300 permitidas, cientos de millones de operaciones). La pasada de variedad consigue casi lo mismo.
- Quitar las plantillas de una foto del reparto automático: el usuario las permite a propósito; mejor reservarlas a fotos que destacan.

### 6. Pendiente de comprobar
- Si en reportajes reales sigue pareciendo repetitivo, subir `repeatPenalty` o ampliar `varietyWindow`.

## 2026-10-16 — Marca «Fin del vídeo» solo cuando hay vídeo

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* En el timeline del Slideshow, sin fotos ni collages (duración 0:00) no tiene sentido mostrar la marca «Fin del vídeo» pegada al 0:00.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `SlideshowTimelineView.videoEndMarker`.

### 4. Decisiones
- La marca solo se dibuja cuando la duración total del vídeo es mayor que cero. Con pistas de música pero sin fotos tampoco aparece: no hay vídeo que termine.

### 5. Alternativas descartadas
- Mostrarla cuando haya pistas aunque no haya fotos: seguiría pegada al 0:00 sin aportar nada.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Proporción por defecto igual al formato del vídeo

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* En el Slideshow, al abrir «Añadir collage» o «Componer secuencia», el filtro «Proporción» debe partir de la proporción del formato de vídeo elegido (16:9, 9:16…), no de «Todas».

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `SlideshowDocument` (formato, filtros de las hojas, carga del preset y valores por defecto).

### 4. Decisiones
- Al cargar una carpeta sin ajustes de Componer guardados, y al reiniciar, los filtros de las dos hojas parten de la etiqueta del formato (`format.label`). Si hay ajustes guardados por carpeta, mandan ellos.
- Si el usuario cambia el formato de vídeo y el filtro seguía siendo el del formato anterior, pasa al nuevo; si lo había cambiado a mano («Todas» u otra), se respeta.

### 5. Alternativas descartadas
- Forzar la proporción del vídeo cada vez que se abre la hoja: pisaría lo que el usuario eligió y lo guardado por carpeta.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Vista previa en grande de los collages

### 1. La petición tal como se ha entendido
En el editor de foco de los collages (Collage y Slideshow), añadir una vista «Resultado» que muestre el collage **renderizado con las opciones reales de salida** (separación, fondo, esquinas, sombra, título y logo en Collage; las de los collages del vídeo en Slideshow), a tamaño de pantalla, antes de generar nada:

- Un conmutador «Encuadre / Resultado» en la cabecera del editor; las flechas de anterior y siguiente siguen funcionando en los dos modos.
- El resultado se renderiza con el motor real pero a resolución de pantalla (lado mayor en torno a 1600 px), en segundo plano y con indicador mientras tarda; se vuelve a renderizar al cambiar de collage o al volver de «Encuadre» tras mover un encuadre o cambiar la plantilla.
- Al volver a «Encuadre» se puede corregir sin cerrar nada. No hay edición directa sobre el resultado.
- En el Slideshow, el editor recibe las opciones de collage del vídeo (fondo, separación, esquinas, sombra), que son las que se usan al generar.

*Confirmación: «dale» (16-10-2026). Plan aprobado: «si».*

### 2. Preguntas y respuestas

**P1. ¿Dentro del editor de foco (pestaña «Resultado») o en una hoja aparte?** R: 1, dentro del editor de foco.

### 3. Fuentes analizadas
- `FocusEditorSheet` (editor de foco de Collage), `CollageInspector` (el Slideshow no usa la hoja: edita el enfoque en su inspector), `CollageRenderer.render`, `CollageOptions` de cada módulo.

### 4. Decisiones
- Una vista reutilizable `CollageResultView(row:options:)` que renderiza con el motor real, en segundo plano, con el lado mayor limitado a 1600 px; se recalcula sola cuando cambian la fila (encuadres, plantilla, fotos) o las opciones, gracias a `.task(id:)` con esa clave, y mientras llega el nuevo se deja el anterior a la vista.
- Conmutador «Encuadre / Resultado» (`CollageViewModePicker`) en la cabecera del editor de foco de Collage **y** en el inspector de collage del Slideshow, que es donde allí se edita el enfoque. En «Resultado» se ocultan los controles de edición (cambiar plantilla, centrar) y cambia el texto de ayuda.
- Cada sitio pasa sus opciones reales: Collage las de su panel de salida (título y logo incluidos); Slideshow las de collage del vídeo (`collageOptions.collage`), que son las que se usan al generar.
- Gancho de captura `collage.editor=result`: tras componer, abre el editor del primer collage en «Resultado».

### 5. Alternativas descartadas
- Hoja aparte de vista previa: descartada en P1.
- Renderizar al tamaño final: innecesario para juzgar el resultado y mucho más lento con fotos de 6000 px.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Sincronizar los cortes del Slideshow con la música

### 1. La petición tal como se ha entendido
En el Slideshow, sincronizar los cambios de foto o collage con la música:

- **Detección de golpes**: el motor analiza cada pista (sobre el mismo audio que ya decodifica para la sonoridad) y obtiene los golpes y el tempo. Los golpes se sitúan en el tiempo del vídeo teniendo en cuenta el inicio de cada pista, su recorte y el bucle de la lista.
- **Ajuste**: un botón «Ajustar al ritmo» en la pestaña Música. Las fotos se adaptan a la música (P1): cada foto o collage dura hasta el siguiente golpe elegido, dentro de un mínimo y un máximo razonables (1 y 15 s, los límites actuales del control). Las duraciones propias fijadas a mano se respetan (P3) y los cortes siguientes se recalculan a partir de ellas.
- **Densidad** (P2): automática por defecto, eligiendo los golpes por foto que dejen la duración media más cerca de los «segundos por foto» configurados; con un selector visible «Golpes por foto: Auto / 1 / 2 / 4 / 8 / 16» para afinar y volver a aplicar.
- **Timeline**: los golpes se dibujan como marcas finas en la regla cuando hay pistas analizadas, para ver dónde caen.
- **Resultado editable**: las duraciones calculadas se aplican a cada foto y collage y se ven en el timeline como ahora; si luego se cambia una a mano pasa a ser propia y «Ajustar al ritmo» la respeta en adelante. Se guardan con el resto del proyecto en el `.caoba`.
- Sin pistas, o si no se detecta un ritmo claro, el botón avisa y no cambia nada.
- **Es opcional y bajo demanda**: por defecto el Slideshow funciona exactamente como ahora (duración global por foto y duraciones propias). Nada se analiza ni se cambia hasta que el usuario pulsa «Ajustar al ritmo»; las marcas de golpes en la regla solo aparecen después de ese análisis.

*Confirmación: «sí, pero esto es opcional bajo un botón… por defecto tiene que funcionar como ahora» (16-10-2026); incorporado al punto anterior.*

### 2. Preguntas y respuestas

**P1. ¿Las fotos se adaptan a la música (duración hasta el siguiente golpe elegido) o solo se desplazan los cortes cercanos?** R: 1, las fotos se adaptan a la música.
**P2. ¿Densidad de cortes automática, manual (golpes por foto) o las dos?** R: 3, automática por defecto con el selector visible para afinar.
**P3. ¿Qué pasa con las duraciones propias fijadas a mano?** R: 1, se respetan; solo se ajustan las demás.
**P4 (del usuario). ¿Se tiene en cuenta que puede haber varias pistas, cada una con su ritmo, y que el cálculo debe ser según el audio que suene en cada momento?** R: sí; cada pista se analiza por separado, los golpes se pasan al tiempo del vídeo con los segmentos que ya calcula el motor para la mezcla (inicio, recorte, repetición), en el crossfade mandan los golpes de la pista que entra, la densidad automática se decide por tramo y el resumen muestra el tempo de cada pista. Donde no suena nada, duración global. Plan aprobado: «dale».

### 3. Fuentes analizadas
- `LoudnessMeter.measure` (lectura PCM con `AVAssetReader`), `AudioPlan.build` (segmentos de la mezcla: inicio, recorte, crossfade de 3 s, repetición), `SlideshowTimeline` (la foto siguiente empieza a entrar cuando a la actual le queda la transición), `SlideshowDocument` (duraciones por foto, «mantener» por collage, preset), `MusicTab` y la regla del timeline.
- Prueba con las dos canciones reales del proyecto BOOK: 100 ppm y 70 ppm detectados (coinciden con el tempo conocido de ambas), 8 s de análisis por canción de 3 minutos.

### 4. Decisiones
- **`AudioDecoder`** común: el bucle de lectura PCM sale del medidor de sonoridad para que lo use también el detector.
- **`BeatDetector`** sin dependencias: envolvente de ataques por tramos de 512 muestras (subida de energía logarítmica respecto a los 4 tramos anteriores, en banda completa y con más peso en graves por debajo de 150 Hz), tempo por autocorrelación entre 60 y 200 ppm con preferencia suave por 120 ppm para no saltar de octava, afinado del periodo por parábola, fase por máxima energía sobre la rejilla y seguimiento golpe a golpe pegándose al ataque más fuerte (±12 % del periodo) con periodo adaptativo. Confianza = (pico − mediana) de la autocorrelación; fiable a partir de 0,12 (las canciones reales dan 0,15–0,17; el ruido blanco, no).
- **Golpes en tiempo de vídeo** (`RhythmPlanner.videoBeats`): con los mismos segmentos de `AudioPlan`; cada segmento aporta sus golpes solo hasta que empieza el siguiente, así en el crossfade manda la pista que entra y cada tramo lleva su periodo.
- **`RhythmPlanner.plan`**: recorre los elementos; el centro de la transición debe caer en un golpe (`d = golpe − transición/2 − t`). Densidad automática por tramo: la potencia de dos (1–16) que más acerque `golpes × periodo` a los segundos por foto. Si el golpe elegido se sale de 1–15 s, el golpe dentro de límites más cercano a lo pedido; sin golpes (no suena nada), el objetivo. Los fijos se respetan y el siguiente se resincroniza.
- **Aplicación en el documento**: `adjustToRhythm` analiza las pistas que falten (en paralelo, caché por ruta), hace **dos pasadas** (las pistas que empiezan en una foto se mueven con las duraciones nuevas), escribe las duraciones en `photoDurations` y en el «mantener» de los collages (para un collage, objetivo y mínimo cuentan su aparición de fotos), y apunta en `rhythmItems` qué elementos fijó. `setDuration` a mano quita el elemento de esa lista, así pasa a propio. `beatsPerCut` y `rhythmItems` se guardan en el preset.
- **Interfaz**: grupo «Ritmo» en Música (selector Auto/1/2/4/8/16, botón con progreso, aviso en rojo CAOBA si no hay pistas o ritmo claro, texto que deja claro que es opcional), tempo de cada pista en su fila, marcas finas de golpe bajo la regla solo cuando hay análisis.
- Por defecto nada cambia: sin pulsar el botón no se analiza ni se toca ninguna duración.
- Gancho de prueba `--state slideshow.rhythm=1`. El `.caoba` de BOOK se restauró tras la prueba.

### 5. Alternativas descartadas
- FFT y flujo espectral multibanda: más preciso en teoría, pero la envolvente por energía con banda de graves acierta con las canciones probadas y evita dependencias y código.
- Analizar en el arranque o al añadir pistas: el usuario quiere que sea opcional; además son 8 s por canción.
- Mezclar golpes de las dos pistas en el crossfade: los cortes saltarían entre dos ritmos.

### 6. Pendiente de comprobar
- Más canciones (tempos lentos, música sin percusión) para afinar el umbral de confianza y la preferencia por 120 ppm.

## 2026-10-16 — Presets con nombre en Procesador, Marca de agua y Collage

### 1. La petición tal como se ha entendido
En Procesador, Marca de agua y Collage:

- **Presets con nombre, globales de la app** (P1): un control «Preset» en la cabecera del módulo con un menú que lista los guardados, los aplica con un clic y ofrece «Guardar como…» (pide nombre; si ya existe, lo sustituye), «Actualizar con los ajustes actuales» y «Eliminar». Al tocar cualquier ajuste tras aplicar uno, el menú vuelve a mostrar «Sin preset» para dejar claro que lo actual ya no coincide.
- **Qué guarda cada preset**: todos los ajustes del módulo. Procesador: autorrotar, recorte (proporción, personalizada, anclaje), redimensionado (lado mayor), calidad, formato. Marca de agua: ruta del PNG, modo, posición, tamaño, opacidad, espaciado. Collage: lado mayor, separación, fondo, esquinas, sombra, título, calidad y logo (ruta, posición, tamaño, opacidad). Si al aplicar un preset falta el fichero del PNG o del logo, se aplica el resto y se avisa.
- **Última configuración recordada** (P2): cada uno de los tres módulos arranca con los ajustes con los que se cerró la última vez, aunque no sean un preset. Un botón «Valores por defecto» en el mismo menú permite volver a los de fábrica.
- Todo se guarda en las preferencias de la app (globales, no en el `.caoba`).

- **Exportar e importar** (añadido en la confirmación): en la ventana de Ajustes de la app, una sección «Presets» con «Exportar…» (guarda todos los presets de los tres módulos en un fichero JSON) e «Importar…» (lee un fichero y añade sus presets; si un nombre ya existe, se sustituye). Sirve para llevarlos a otro Mac o compartirlos.

*Confirmación: «sí, en ajustes opciones para exportar e importar» (16-10-2026); incorporado. Plan aprobado: «adelante».*

### 2. Preguntas y respuestas

**P1. ¿Presets globales de la app o por carpeta?** R: globales.
**P2. ¿Solo presets con nombre o también recordar la última configuración de cada módulo?** R: 1, las dos cosas.

### 3. Fuentes analizadas
- Estado de `ProcessorView`, `WatermarkView` y `CollageView` (todo en `@State`, sin persistencia), `WatermarkOptions` (no era codificable), `SettingsView` (solo idioma y apariencia).

### 4. Decisiones
- **Ajustes como estructura** (`ProcessorSettings`, `WatermarkSettings`, `CollageSettings`, codificables): cada vista conserva sus `@State` y expone `settings` (calculado) y `apply(_:)`; así no se tocan los controles. Un `onChange(of: settings)` guarda la última configuración y `onAppear` la restaura, lo que también cubre el cambio de módulo (la vista se recrea).
- **`PresetStore`** (`@Observable`, hilo principal): presets por módulo y última configuración en `UserDefaults` como JSON (`caoba.presets.<módulo>`, `caoba.lastSettings.<módulo>`); `version` cambia con cada escritura para que el menú se refresque. `Bundle` con los tres módulos para exportar e importar; al importar, los nombres repetidos se sustituyen.
- **`PresetBar`** genérico: el nombre que muestra es el del preset cuyos ajustes **coinciden** con los actuales (si no coincide ninguno, «Sin preset»); «Actualizar» y «Eliminar» actúan sobre el último preset aplicado o guardado en la sesión. Guardar pide nombre con una alerta.
- Rutas de PNG y logo dentro del preset; si faltan al aplicar, se aplica el resto y se avisa bajo el título en rojo CAOBA.
- `CropPreset` del Procesador pasa a ser codificable; `WatermarkOptions` del motor también (todos sus campos ya lo eran).
- Ajustes de la app: sección «Presets» con recuento, «Exportar…» (JSON ordenado y legible) e «Importar…», con mensaje de resultado. Ganchos de prueba `processor.demo=1`, `presets.export=`, `presets.import=`.
- Probado: crear preset «Web 2048», reabrir la app y el Procesador arranca con él aplicado y marcado; exportar, borrar las preferencias e importar lo recupera.

### 5. Alternativas descartadas
- Reescribir las vistas para que tengan un único `@State` con la estructura: más limpio, pero obligaba a tocar todos los controles de tres módulos.
- Mostrar en el menú el nombre del último aplicado aunque los ajustes hayan cambiado: el usuario pidió que se vea claro cuando ya no coincide.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Transiciones en el Slideshow

### 1. La petición tal como se ha entendido
Transiciones entre fotos en el Slideshow, además del fundido cruzado actual:

- **Juego** (P1): fundido cruzado, fundido a negro, corte seco, deslizar (izquierda, derecha, arriba, abajo), zoom cruzado y barrido (izquierda, derecha). Más «Aleatorio», que elige una distinta en cada cambio, como en los efectos Ken Burns.
- **Por defecto y por foto**: en la pestaña Vídeo se elige la transición y la duración por defecto; en el inspector de cada foto (y de cada collage) se puede fijar otra transición y otra duración para la entrada de ese elemento. El actual interruptor «Fundido entre fotos (1 s)» se sustituye por el selector; «Corte seco» equivale a apagarlo.
- **Duración** (P2): global de 0,25 a 2 s, y por foto. «Corte seco» no tiene duración.
- **Collages** (P3): la transición elegida se aplica entre collages; la aparición de cada foto dentro de un collage sigue siendo un fundido suave.
- La transición se refiere a cómo **entra** cada elemento; la primera foto entra desde negro con su transición (o con corte). La sincronización con la música ya centra el cambio en la mitad de la transición y seguirá haciéndolo con la duración de cada una.
- Todo se guarda en el `.caoba` con el resto del proyecto; los proyectos antiguos siguen igual (fundido 1 s si tenían el interruptor activo, corte seco si no).

*Confirmación: «si» (16-10-2026). Plan aprobado: «adelante».*

### 2. Preguntas y respuestas

**P1. ¿Juego de transiciones: fundido cruzado, fundido a negro, corte seco, deslizar (4 direcciones), zoom cruzado y barrido (2 direcciones)?** R: «me vale».
**P2. ¿Duración de la transición ajustable global, o global y además por foto?** R: 2, global y por foto.
**P3. ¿La transición elegida solo entre collages (aparición de fotos con fundido suave) o también entre los pasos de un collage?** R: 1, solo entre collages.

### 3. Fuentes analizadas
- `VideoWriter.composeFrame` (un `CIDissolveTransition` fijo), `SlideshowTimeline` (transición uniforme), `SlideshowSpec`/`SlideshowPhoto`, `CollageSlideshow.makePhotos` (pasos de aparición como fotos), `RhythmPlanner`, `SlideshowDocument` (interruptor `transition`, `makePhotos`, preset) y los inspectores.

### 4. Decisiones
- **`TransitionKind`** en el motor con diez casos; `SlideshowPhoto` lleva transición y duración de entrada opcionales y `SlideshowSpec` las de por defecto; `resolvedTransition(for:)` las combina. El `transition: Bool` antiguo se mantiene como atajo (false = corte), así los tests y llamadas previas siguen valiendo.
- **Timeline por elemento**: `SlideshowTimeline(durations:transitions:)`; la foto i sigue visible mientras entra la i+1 durante la transición de la i+1; la duración total añade la de la última como antes. `entry(at:)` añade «desde negro» para la primera foto; `frame(at:)` conserva su forma.
- **`Transitions.compose`** con Core Image: disolución; fundido a negro en dos mitades con `CIColorMatrix` sobre negro; deslizar como empuje (la nueva empuja a la anterior) con aceleración suave; zoom cruzado = la que sale crece un 25 % mientras se disuelve; barrido = recorte progresivo de la nueva sobre la anterior.
- **Collages**: el primer paso (lienzo vacío) entra con la transición del collage; los pasos de aparición llevan siempre fundido de `min(1, reveal)` s, igual que antes.
- **Ritmo**: `plan(…entryTransitions:)`: el centro del cambio i→i+1 es la mitad de la transición del i+1.
- **App**: `TransitionChoice` (concreta o «Aleatorio») por defecto y por elemento (`itemTransitions`, `itemTransitionDurations` por nombre de foto, id de collage, «cover», «credits»); el aleatorio se resuelve al generar con el generador del sistema. Pestaña Vídeo: selector «Transición» y «Duración transición» (0,25–2 s, oculta con corte). `TransitionOverrideRow` compartido en los inspectores de foto, collage, portada y créditos. Preset con migración del interruptor antiguo (activo → fundido 1 s, apagado → corte); el encuadre Ken Burns usa la transición de la foto siguiente para su duración de segmento.
- Tests: timeline por elemento, resolución del spec, cada transición en 0 / 0,5 / 1 con comprobación de píxeles, ritmo con entrada por elemento y un vídeo real generado con deslizamiento comprobado fotograma a fotograma con `AVAssetImageGenerator`.

### 5. Alternativas descartadas
- Filtros de transición de Core Image (`CISwipeTransition`, `CIPageCurl`…): menos control del aspecto y algunos requieren máscaras; con transformaciones y disolución se cubren las diez con el mismo aspecto en todas las plataformas.
- Transición entre los pasos de un collage: descartada en P3.

### 6. Pendiente de comprobar
- Ver en un vídeo real largo si el zoom cruzado necesita más o menos crecimiento (25 %).

## 2026-10-16 — Actualización dentro de la app y firma Developer ID

### 1. La petición tal como se ha entendido
Actualización dentro de la app y preparación de la firma:

- **«Actualizar ahora»** en la banda de versión nueva (y en el enlace del pie): descarga el DMG de la release con progreso y cancelable, lo monta, sustituye la app donde está instalada, lo desmonta y relanza la app ya actualizada. Si la carpeta de la app no se puede escribir, o la app corre desde el propio DMG o desde la carpeta de compilación, se descarga el DMG, se abre y se indica que se arrastre a Aplicaciones (respaldo manual, P2).
- **Cuarentena**: como la firma sigue siendo ad hoc (P1), la app quita el atributo de cuarentena del DMG descargado y de la app copiada, para que la versión nueva abra sin el aviso de «no se puede comprobar el desarrollador». Al instalar a mano desde el navegador el aviso seguirá existiendo hasta que haya Developer ID.
- **Comprobación mínima** antes de instalar: el DMG monta, contiene `CAOBA.app`, su versión es la anunciada y la firma del paquete verifica (`codesign --verify`).
- **Script de release preparado para Developer ID**: si existen las variables `CAOBA_SIGN_IDENTITY` (y las de notarización, `CAOBA_NOTARY_PROFILE`), firma con ese certificado, notariza y grapa el DMG; si no, sigue en ad hoc como ahora. Documentado para el día que haya cuenta.
- Nada cambia para quien no pulse el botón: la banda y el enlace siguen igual.

*Confirmación: «si» (16-10-2026). Plan aprobado: «adelante, esta vez al finalizar genera release y publica».*

### 2. Preguntas y respuestas

**P1. ¿Hay cuenta de desarrollador de Apple con Developer ID?** R: 2, no de momento: actualización dentro de la app con firma ad hoc; Developer ID preparado en el script pero desactivado.
**P2. ¿Instalación automática (descargar, sustituir y relanzar) o semiautomática (abrir el DMG)?** R: 1, automática con respaldo manual.

### 3. Fuentes analizadas
- `VersionCheck` (solo leía la página de la release), `UpdateBanner`, `Tools/make-release.sh` (firma ad hoc) y la API de releases de GitHub (`assets[].browser_download_url`).

### 4. Decisiones
- `VersionCheck.Release` incluye la URL del DMG adjunto; `fetchLatest()` separado de la comparación de versiones.
- **`Updater`** (`@Observable`, hilo principal) con fases: descargando (progreso), comprobando, instalando, reiniciando, manual o error. Descarga con `URLSession` y delegado (la lectura byte a byte de `AsyncBytes` resultó demasiado lenta: un 15 % de 12 MB en 20 s), a un temporal al que se quita la cuarentena.
- Montaje con `hdiutil attach` en un punto propio, `-nobrowse`; se desmonta siempre al terminar (con `-force` por si queda algo abierto).
- Comprobación antes de instalar: existe `CAOBA.app`, `CFBundleShortVersionString` coincide con la versión anunciada y `codesign --verify --deep --strict` pasa.
- Sustitución segura: se copia la nueva junto a la actual con nombre oculto, se renombra la actual, se mueve la nueva a su sitio y se borra la antigua; si el movimiento falla, se restaura la antigua. Se quita la cuarentena a la copia.
- Solo se sustituye si la carpeta es escribible, la app no está en `/Volumes/` (DMG montado) ni en `DerivedData`/`build/`; si no, se abre el DMG descargado y se indica arrastrar a Aplicaciones.
- Relanzado con un `sh` que espera a que muera el proceso actual y hace `open -n` de la app.
- Banda: «Actualizar ahora» (o «Descargar» si la release no trae DMG), progreso con «Cancelar», mensajes de fase y, en error o modo manual, «Abrir en el navegador».
- Script: `CAOBA_SIGN_IDENTITY` firma con Developer ID (hardened runtime y timestamp); con `CAOBA_NOTARY_PROFILE` además notariza y grapa el DMG. Sin variables, ad hoc como hasta ahora.
- Ganchos de prueba: `update.force=1` (banda con la última release aunque no sea más nueva), `update.auto=1` (lanza la actualización) y `update.target=/ruta/CAOBA.app` (sustituye esa copia y no relanza). Probado sustituyendo una copia del build de desarrollo (arm64) por la release 3.0.3 (universal), sin cuarentena y con firma verificada, DMG desmontado.

### 5. Alternativas descartadas
- Sparkle: resuelve esto muy bien, pero añade un framework, un feed XML y claves EdDSA; con un solo DMG en GitHub, el instalador propio son 200 líneas.
- Sustituir la app en caliente sin pasos intermedios: si el movimiento fallara a medias, el usuario se quedaría sin app.

### 6. Pendiente de comprobar
- Cuando haya cuenta de desarrollador: crear el certificado Developer ID Application, el perfil de `notarytool` y probar una release firmada y notarizada de principio a fin.

## 2026-10-16 — Changelog y aviso de novedades tras actualizar

### 1. La petición tal como se ha entendido
- **`CHANGELOG.md`** en la raíz del repo, en español (P1), con una sección por versión («## 3.1.0 — 2026-10-16») y viñetas cortas en lenguaje de usuario. Se rellena en cada release (lo escribo yo al preparar cada versión y se revisa antes de publicar) y arranca con las versiones ya publicadas: 3.0.0, 3.0.1, 3.0.2, 3.0.3 y 3.1.0.
- **Notas de la release en GitHub**: el script toma la sección de la versión del changelog como cuerpo de la release, en lugar de las notas generadas; si no hay sección, se niega a publicar.
- **Aviso de novedades en la app**: el changelog va dentro de la app como recurso. Al arrancar, si la versión guardada como «última vista» existe y es menor que la actual, se abre una hoja «Novedades» con las secciones de todas las versiones entre esa y la actual (P2), y se guarda la actual. En una instalación nueva no sale nada: solo se guarda la versión. En el menú Ayuda, «Novedades de CAOBA» abre la misma hoja con todo el historial.
- La hoja no interfiere con la de donativo ni con la banda de versión: si coinciden en el mismo arranque, primero las novedades y el donativo espera al siguiente.

*Confirmación: «dale» (16-10-2026).*

### 2. Preguntas y respuestas

**P1. ¿Changelog solo en español o en español e inglés?** R: 1, solo en español.
**P2. ¿Solo tras actualizar (con las versiones saltadas) y en el menú Ayuda, o también en la primera instalación?** R: 1, solo tras actualizar y en el menú Ayuda.

### 3. Fuentes analizadas
- Historial de commits (para redactar las secciones de 3.0.0 a 3.1.0), `Tools/make-release.sh` (notas generadas por `gh`, que salían vacías), `project.yml` (recursos), arranque de la app (`CaobaApp.swift`).

### 4. Decisiones
- `CHANGELOG.md` en la raíz, formato fijo: `## versión — fecha` y viñetas `- …` con negritas Markdown; cualquier otra línea se ignora al parsear. Incluido en la app como recurso vía `project.yml`.
- `Changelog` (parser) y `WhatsNewSheet` (hoja con icono, título en Doto, secciones y viñetas con negritas). `AppState.checkWhatsNew()` compara `caoba.lastSeenVersion` con la versión actual y enseña las secciones intermedias; en instalación nueva solo guarda la versión. Si hay novedades, el donativo espera al siguiente arranque. «Novedades de CAOBA» en el menú Ayuda enseña todo.
- Script: cuerpo de la release = sección de la versión en el changelog (con `awk`); sin sección no publica. Las notas de la 3.1.0 ya publicada se han sustituido a mano por las del changelog.
- Gancho de prueba `demo.lastSeen=3.0.1`.

### 5. Alternativas descartadas
- Generar el changelog de los commits: los mensajes de commit hablan de código, no de lo que ve el usuario.
- Mostrar las novedades también en la primera instalación: descartado en P2.

### 6. Pendiente de comprobar
Nada. Recordatorio: en cada release, escribir la sección nueva del changelog antes de lanzar el script.

## 2026-10-16 — Landing: más explicación de cada módulo

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* Ampliar en `index.html` la explicación de cada una de las nueve funcionalidades.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `index.html` (tarjetas de módulos, solo Slideshow tenía viñetas) y el changelog de la 3.1.0 para no dejar fuera lo nuevo.

### 4. Decisiones
- Cada tarjeta lleva ahora una frase de presentación y entre dos y seis viñetas en español e inglés, con las novedades recientes (transiciones, ajuste al ritmo, composición por contenido, vista «Resultado», presets, deshacer del renombrador, estimación de vida útil…). Mismo CSS: la cuadrícula aguanta porque las tarjetas crecen en alto.

### 5. Alternativas descartadas
- Una página aparte por módulo: más texto que mantener y la landing es de un vistazo.

### 6. Pendiente de comprobar
- Las capturas de la landing son anteriores a la 3.1.0 (en Vídeo aún sale el interruptor de fundido); conviene repetirlas cuando se publique la próxima versión.

## 2026-10-16 — Landing: la historia de CAOBA con enlaces al estudio

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* Inventar en `index.html` una historia de por qué se desarrolló la app, con muchas referencias y enlaces a los servicios de caobafoto.com.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `sitemap.xml` de caobafoto.com (la portada bloquea a curl y a Chrome sin ventana con el reto de Cloudflare) y el título y la descripción de cada página de servicio: bodas, comuniones, colección Esencia (familias), colección Raíces (embarazo), colección Nido (recién nacidos en casa), seguimiento del primer año, mini colección Senda (cumpleaños), fotografía corporativa y de producto, inmuebles y alquiler vacacional, sesiones de Navidad, bonos regalo y contacto. Estudio en Biar, Alicante.

### 4. Decisiones
- Sección «La historia» entre el hero y los módulos, enlazada en la barra. Texto editorial a dos columnas en pantallas anchas, capitular en Doto rojo y enlaces subrayados en rojo CAOBA. Español e inglés con las reglas de idioma existentes (`<p lang-es>` / `<p lang-en>`).
- El relato (inventado, como se pidió) ata cada módulo a un servicio real: slideshow a bodas y recién nacidos, collages a las familias de Esencia, hojas de contacto al seguimiento del primer año, Reels a los cumpleaños de Senda, lotes, marca de agua, renombrado y metadatos a corporativa e inmuebles, QR a comuniones, Navidad y bonos regalo, y Shutter Count a las temporadas de bodas. Sin nombres de personas.

### 5. Alternativas descartadas
- Resumir los servicios en una lista: se pidió una historia; la lista ya está en caobafoto.com.

### 6. Pendiente de comprobar
- Que el estudio dé el visto bueno al relato antes de difundirlo.

## 2026-10-16 — Historia de la landing más genérica

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* «No personalices tanto la historia»: casos que le podrían pasar a cualquier estudio de fotografía, manteniendo los enlaces a los servicios.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- La sección «La historia» recién escrita.

### 4. Decisiones
- Se quitan el lugar (Biar), la «noche de agosto», el «nosotros» y la invitación a visitar el estudio. El relato pasa a escenas en tercera persona que «le pasan a cualquier estudio», cada una enlazada al servicio correspondiente; el estudio aparece solo al final como autor («el que la hizo está en caobafoto.com»).

### 5. Alternativas descartadas
- Mantener la anécdota en primera persona: era justo lo que se pidió suavizar.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Texto sobre las fotos del Slideshow

### 1. La petición tal como se ha entendido
Texto en el vídeo del Slideshow, en dos piezas:

- **Título** (P1, las dos opciones): un título y un subtítulo opcional que pueden ir **como pantalla propia** (tarjeta con fondo de color, duración y transición propias, como la portada de imagen; opcionalmente repetida al final como cierre con su propio texto, p. ej. «Gracias») o **sobre la primera foto o la portada**, superpuestos durante unos segundos y desapareciendo con un fundido. Un selector elige el modo.
- **Pie por foto** (P2): un patrón global con texto libre y variables como las del renombrador (`{nombre}`, `{n}`, `{total}`, `{fecha}`, `{camara}`, `{objetivo}`…), que se aplica a todas las fotos; desde el inspector de cada foto se puede escribir un texto propio que sustituye al patrón, o dejarla sin pie. En modo Collages, el pie se aplica a cada collage con `{n}` y `{total}` de collages.
- **Estilo** (P3, dos estilos): uno para el título y el cierre, otro para los pies. Cada uno con fuente (Doto, la del sistema o cualquiera instalada), tamaño relativo al alto del vídeo, color, posición (nueve posiciones), y sombra o banda semitransparente de fondo para que se lea sobre cualquier foto.
- Los textos se dibujan en el render con Core Text y Core Image, sin ficheros intermedios; el timeline marca las tarjetas de título y cierre como el resto. Todo se guarda en el `.caoba`; los proyectos antiguos siguen igual (sin textos).

*Confirmación: «si» (16-10-2026). Plan aprobado: «adelante».*

### 2. Preguntas y respuestas

**P1. ¿Título como pantalla propia o sobre la primera foto?** R: las dos opciones.
**P2. ¿Pie por foto con patrón y variables más texto propio, o solo texto propio?** R: 1, patrón global con variables y texto propio por foto.
**P3. ¿Dos estilos (título y pies) o uno común?** R: 1, dos estilos.

### 3. Fuentes analizadas
- `VideoWriter` (marca de agua como capa compuesta), `Drawing.drawText` (Core Text en hojas de contacto), `Renamer.expand` y `gatherInfo` (variables y datos de cada foto), `OverlayPosition` (solo cinco posiciones), modelo del timeline y preset.

### 4. Decisiones
- **Motor**: `TextAnchor` (nueve posiciones), `TextBackdrop` (nada, sombra, banda), `TextStyle` (familia o sistema, negrita, tamaño en % del alto, color, posición, fondo) y `TextOverlay` (líneas, estilo, segundos y fundido de 0,6 s). `TextRenderer.layer` dibuja una capa transparente con Core Text (primera línea al tamaño pedido, las demás al 55 %, márgenes del 5 % y 6 %, recorte con puntos suspensivos; banda negra al 45 % con esquinas, o sombra); `TextRenderer.card` la tarjeta con fondo. La fuente se usa solo si la familia existe de verdad (Core Text daría otra a escondidas); si no, la del sistema.
- `SlideshowPhoto.caption` (pie fijo) y `.overlay` (título sobre la foto); `SlideshowSpec.captionStyle`. El escritor compone pie y título **dentro del fotograma de cada foto**, así las transiciones los arrastran; las capas se cachean por foto y se liberan con la foto.
- **App**: título con tres modos; en «pantalla propia» y el cierre se renderizan a JPEG temporal con `TextRenderer.card` y entran como fotos del vídeo (tarjetas «Título» y «Cierre» en el timeline con inspector propio: texto, fondo, duración y transición); en «sobre la primera foto» el título se adjunta como `overlay` al primer elemento. Pies: patrón global con `{nombre} {n} {total} {fecha} {camara} {objetivo}` (reutiliza `Renamer.expand` y añade `{total}` y `{fecha}` en dd/MM/yyyy) y por elemento «Patrón / Propio / Sin pie» (cadena vacía = sin pie). En Collages el pie va en todos los pasos del collage con `{n}` y `{total}` de collages.
- Dos estilos editables en «Portada y texto» (antes «Portada y marca»): fuente entre las instaladas más Doto, negrita, tamaño, color, posición y fondo. `CanvasBackground.fill/text` pasan a públicos para la tarjeta del timeline.
- Preset: sección `text` con todo; proyectos antiguos sin textos. Ganchos de prueba `text.demo=card|overlay` y `slideshow.generate=/ruta.mp4`.
- Tests: posiciones, banda, tarjeta, opacidad del título y un vídeo real con pie comprobado por fotogramas.
- Tras la primera prueba con BOOK (vídeo de collages): el título superpuesto caía solo en el primer paso del collage (el lienzo vacío, 0,5 s). `TextOverlay` gana `offset` y el título se reparte entre todos los pasos del primer collage con su desfase, hasta `titleOverlaySeconds` o lo que dure el collage. Y los pies con variables vacías dejaban separadores colgando («1 de 10 ·»): en collages `{nombre}` es el nombre de la plantilla y se recortan los separadores sueltos.

### 5. Alternativas descartadas
- Dibujar los textos como capa global por encima de las transiciones: el pie saltaría de golpe en lugar de deslizarse o fundirse con su foto.
- Usar `CIFilter` de texto (`CIAttributedTextImageGenerator`): no da control de truncado ni de banda; Core Text sí.

### 6. Pendiente de comprobar
- ~~Una vista previa en vivo del estilo~~ Hecha a continuación (petición del usuario).

## 2026-10-16 — Vista previa de los textos a la derecha

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* «Necesitaría un previsualizador a la derecha para ir viendo cómo va a quedar»: en la pestaña «Portada y texto», un panel a la derecha que enseñe en vivo cómo quedan título, cierre y pie sobre el vídeo.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `SlideshowView` (la pestaña iba en un `ScrollView` a toda la anchura), `TextRenderer`, `ThumbnailProvider`.

### 4. Decisiones
- `TextPreviewPanel` a la derecha (380 pt): controles a la izquierda en su scroll y a la derecha hasta tres previsualizaciones: título (pantalla propia renderizada con `TextRenderer.card`, o la primera foto con la capa del título encima), cierre y pie (primera foto con el pie real calculado con el patrón y los datos de esa foto). Se renderiza en segundo plano a 720 px de ancho con el motor de verdad, y se recalcula solo cuando cambia algo que afecte (una clave `Equatable` con todos los campos). Sin nada activo, un texto explica qué activar.
- `CGContext.rgba` del motor pasa a público para componer foto y capa.

### 5. Alternativas descartadas
- Botón «Ver muestra» que renderice un fotograma: el usuario quiere verlo mientras ajusta, no a demanda.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Selector de fuente usable

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* El selector de fuente no servía para probar: el menú no enseñaba cada nombre con su tipografía, no se podía ir con las flechas viendo la vista previa y la única forma era pulsar el menú y elegir a ciegas.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `TextStyleEditor` (un `Picker` de menú con ~250 familias) y `TextPreviewPanel`.

### 4. Decisiones
- `FontField`: el nombre de la fuente actual en su propia tipografía, con flechas a los lados para pasar a la anterior o la siguiente (cíclico) mientras la vista previa de la derecha se actualiza. Al pulsarlo, un popover (`FontListPopover`) con buscador y una lista en la que cada familia va con su tipografía; la lista toma el foco, las flechas ↑↓ cambian la selección (y la vista previa) e Intro cierra. «Sistema» es la primera entrada.
- La lista de familias (`NSFontManager` más Doto) se calcula una vez.

### 5. Alternativas descartadas
- `NSFontPanel` del sistema: elige fuente y tamaño a la vez y no se integra con el estilo propio; además no enseña la vista previa de la app.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Animaciones de los textos del vídeo

### 1. La petición tal como se ha entendido
Animación de entrada y salida para los textos del vídeo:

- **Juego** (P1): fundido, deslizar desde abajo, arriba, izquierda o derecha, zoom (crece desde pequeño), máquina de escribir (las letras una a una) y ninguna (de golpe); más «Aleatorio». La salida es la inversa de la entrada (el deslizamiento vuelve por donde vino; la máquina de escribir se borra letra a letra).
- **Dónde se elige**: en cada estilo de texto (título y pies) hay «Animación» y «Duración» (0,25–2 s). El cierre usa la del título.
- **Cuándo**: el pie entra al empezar su foto y sale justo antes de que empiece la transición a la siguiente, así el cambio queda limpio. El título superpuesto entra al empezar y sale al cumplir sus segundos (sustituye al fundido fijo de ahora). En la pantalla propia del título y en el cierre, el texto se anima sobre el fondo de color: entra cuando la tarjeta ya está en pantalla y sale antes de que la tarjeta se vaya.
- La vista previa de la derecha sigue mostrando el texto en su posición final (la animación se ve al generar).
- Se guarda en el `.caoba` con el estilo; los proyectos de hoy quedan con fundido para el título superpuesto y ninguna animación para los pies, que es como se comportan ahora.

*Confirmación: «adelante» (16-10-2026), tomado también como aprobación para hacerlo.*

### 2. Preguntas y respuestas

**P1. ¿Juego: fundido, deslizar (4 direcciones), zoom, máquina de escribir, ninguna, más aleatorio; duración 0,25–2 s por estilo?** R: sí.

### 3. Fuentes analizadas
- `TextRenderer` (capa estática), `VideoWriter` (composición del pie y del título con opacidad fija), `SlideshowDocument.applyText` (las tarjetas llevaban el texto horneado en la imagen).

### 4. Decisiones
- **`TextAnimation`** en el estilo (`animation`, `animationDuration`), con decodificación tolerante a estilos guardados sin esos campos. `TextPhase.at(t:total:animation:duration:)` da el punto de la animación: entrada en los primeros `duration` s, salida en los últimos, acortada a la mitad del total si no cabe.
- **`TextRenderer.render`** devuelve la capa con el rectángulo del bloque y el número de caracteres; con `visibleCharacters` dibuja solo un prefijo manteniendo la posición del bloque completo (así la máquina de escribir no baila). **`TextRenderer.animated`** desplaza (20 % del lienzo), escala sobre el centro del bloque (30 % → 100 %) o atenúa la capa según la animación y el progreso; la salida reutiliza la misma fase al revés.
- Escritor: el pie entra al empezar la foto y sale antes de `photo.duration` (justo antes de la transición al siguiente); el título superpuesto usa `TextOverlay.phase` con desfase (collages) y **retardo** (`delay`). La máquina de escribir se cachea por número de caracteres.
- **Tarjetas** de título y cierre: ahora el fondo es una imagen lisa y el texto va como texto superpuesto con retardo igual a la transición de entrada de la tarjeta y duración hasta el final de la tarjeta; así entra cuando la tarjeta ya está y sale antes de que se vaya.
- «Aleatorio» se resuelve al generar: una animación por tarjeta y por título, y para los pies una distinta por foto (`SlideshowPhoto.captionAnimation`).
- Editor de estilo: «Animación» y «Duración animación» (0,25–2 s). La vista previa de la derecha sigue en reposo.
- Gancho de prueba `text.animation=<tipo>` junto a `text.demo`.
- Tras la prueba con BOOK (collages): el pie volvía a animarse en cada paso de aparición del collage. `SlideshowPhoto.captionEntry/captionExit` y `TextPhase.at(entry:exit:)`: en los pasos de un collage el pie entra solo en el primero y sale solo en el último; con «Aleatorio», todos los pasos de un collage comparten la animación.

### 5. Alternativas descartadas
- Animación distinta para entrada y salida: dobla los controles; la inversa queda natural y es lo habitual.
- Hornear la animación en imágenes por fotograma: inviable en tiempo y memoria; se compone con Core Image al vuelo como las transiciones.

### 6. Pendiente de comprobar
- Ver si la máquina de escribir conviene que sea por palabras en títulos largos.

## 2026-10-16 — Entrada, tiempo mostrándose y salida de los textos por separado

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* La animación del texto debe poder indicarse en varios tiempos (lo que tarda en entrar, lo que se muestra y lo que tarda en salir), y la salida ha de poder ser distinta de la entrada: que la máquina de escribir se quede escrita (sin salida) o se vaya difuminada.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `TextStyle`, `TextPhase`, `VideoWriter` y `TextStyleEditor` tal como quedaron en la petición anterior.

### 4. Decisiones
- `TextStyle` gana `exitAnimation` (`mirror` = la inversa de la entrada, por defecto; `none` = el texto se queda; o cualquiera de las demás, incluida «Aleatorio») y `exitDuration`, y `holdSeconds` (`nil` = hasta el final de la foto o tarjeta). Decodificación tolerante: estilos guardados sin estos campos quedan como antes (salida inversa con la misma duración).
- `TextPhase.at(_:total:style:entry:exit:)` calcula entrada y salida con sus duraciones propias; si no caben en el total se acortan a partes iguales. `TextPhase.totalDuration(style:hold:)` = entrada + muestra + salida.
- Escritor: en la salida se usa `resolvedExit`; la máquina de escribir como salida borra letra a letra. El pie con «Unos segundos» se va antes de que acabe la foto; con «Toda la foto», al final como hasta ahora. El título superpuesto: «Segundos mostrándose» es el tiempo entre entrada y salida (antes era el total).
- Editor de estilo: filas «Entrada» (animación y segundos), «Mostrar» (solo en pies: toda la foto o unos segundos) y «Salida» (igual que la entrada, ninguna, fundido, hacia abajo/arriba/derecha/izquierda, zoom, máquina de escribir que se borra, aleatorio, y segundos).

### 5. Alternativas descartadas
- Un único tiempo para todo: era justo la limitación señalada.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Título y cierre empalmados con la foto contigua

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* Que el título en pantalla propia se quede quieto mientras la tarjeta se funde con la primera foto (y salga después sobre ella), y que el cierre aparezca sobre la última foto y se mantenga mientras esta se funde a su pantalla de texto. Confirmado: «si».

### 2. Preguntas y respuestas
Ninguna (la propuesta iba en la respuesta a la pregunta del usuario).

### 3. Fuentes analizadas
- `applyText`, `textCard` y `TextOverlay` (desfase y retardo).

### 4. Decisiones
- Dos interruptores en «Portada y texto»: «Mantener el título quieto mientras la tarjeta se funde con la primera foto» (con «Segundos sobre la foto», que reutiliza los segundos mostrándose) y «Empezar el cierre sobre la última foto y mantenerlo al fundir a su pantalla» (con sus «Segundos sobre la foto»).
- Por dentro: el mismo texto va en la tarjeta y en la foto contigua, y en el empalme no hay animación (la tarjeta sin salida y la foto sin entrada, o la foto sin salida y la tarjeta sin entrada), así durante el fundido las dos capas tienen el texto en el mismo sitio y no se mueve. En collages, el texto se reparte por los pasos del primer o último collage con el desfase encadenado; el cierre calcula su retardo para empezar «segundos» antes del final del último elemento.
- Preset: `titleCarryOver`, `closingCarryOver`, `closingOverlaySeconds`. Gancho `text.carry=1`.
- Primera prueba: durante el fundido el texto de la tarjeta se veía atenuado, porque el texto superpuesto acababa justo donde acababa la foto y el elemento que se va sigue visible toda la transición. Un texto sin salida se alarga 5 s de margen (`carryOverExtra`), más que cualquier transición, así sigue nítido hasta que la tarjeta desaparece del todo. Comprobado fotograma a fotograma en los dos empalmes.

### 5. Alternativas descartadas
- Hacer que el texto sea una capa global fuera de las fotos: rompería que las transiciones arrastren el pie con su foto.

### 6. Pendiente de comprobar
Nada.

## 2026-10-16 — Tarjetas de texto en cualquier punto del timeline

### 1. La petición tal como se ha entendido
**Tarjetas de texto** como elemento del timeline del Slideshow, en sustitución del título y el cierre fijos (P1):

- Un botón «Añadir texto» (en la pestaña «Portada y texto» y en el menú contextual del timeline) crea una tarjeta **antes del elemento seleccionado** o al final; las tarjetas se reordenan arrastrando como las fotos y los collages, y se quitan desde su inspector o el menú contextual.
- Cada tarjeta tiene: texto y subtítulo; **fondo** (negro, blanco, gris, o **ninguno**: entonces no es pantalla propia sino texto superpuesto a la foto siguiente, lo que hoy es «sobre la primera foto»); duración; transición de entrada propia o por defecto; **estilo** propio partiendo del global de títulos (P2), con «Volver al estilo de títulos»; animaciones de entrada y salida con sus tiempos (del estilo); y los dos **empalmes**: «mantener el texto quieto mientras se funde con el elemento siguiente» (y segundos sobre él) y «empezar sobre el elemento anterior» (y segundos sobre él).
- Pestaña «Portada y texto»: el grupo «Título» pasa a «Textos», con la lista de tarjetas (texto, posición en el timeline, duración) y «Añadir texto»; el estilo de títulos se queda como estilo por defecto de las tarjetas nuevas. Los pies de foto no cambian.
- Inspector de la tarjeta (al seleccionarla en el timeline): todo lo anterior en un sitio, con el editor de estilo completo.
- La vista previa de la derecha enseña la tarjeta seleccionada (o la primera) y el pie.
- **Migración** de los proyectos guardados: el título en pantalla propia o sobre la primera foto se convierte en una tarjeta al principio (fondo de color o ninguno), y el cierre en una tarjeta al final, con sus empalmes y el estilo de títulos; nada se pierde.
- El pie de foto no se aplica a las tarjetas de texto. Las tarjetas cuentan en el timeline, en el ritmo (como duración fija) y en la duración total como cualquier elemento.

*Confirmación: «si» (16-10-2026). Plan aprobado: «dale».*

### 2. Preguntas y respuestas

**P1. ¿Sustituir título y cierre por tarjetas de texto normales (con migración) o añadir las tarjetas manteniendo los fijos?** R: 1, sustituir.
**P2. ¿Estilo por tarjeta partiendo del global, o un único estilo para todas?** R: 1, estilo por tarjeta partiendo del global de títulos.

### 3. Fuentes analizadas
- Todo lo de texto en `SlideshowDocument` (título y cierre fijos, `applyText`), `TimelineItem.Kind`, `TimelineSelection`, `ReorderModifier`, `ExtrasTab`, `TextCardInspector`, `TextPreviewPanel`, `SlideshowPreset.TextSection`.

### 4. Decisiones
- **`TextCard`** en el motor (codificable): texto, subtítulo, fondo opcional (`nil` = superpuesta al elemento siguiente), duración (con fondo, la de la tarjeta; sin fondo, segundos mostrándose), estilo propio opcional, empalmes `carryNext`/`carryPrevious` con sus segundos, y **ancla**: `start`, `end` o el id del elemento ante el que va. Las tarjetas cuyo ancla ya no existe van al final. Un timeline puede tener varias ante el mismo elemento (en el orden de la lista).
- `orderedKinds` intercala las tarjetas; `TimelineItem.Kind.text(TextCard)` y `TimelineSelection.text(UUID)`. Duración, borrado, ritmo (fijo) y pestaña contextual las tratan como cualquier elemento. Arrastrar una tarjeta sobre un elemento la coloca ante él; sobre otra tarjeta, delante de ella. Menú contextual: «Quitar texto» y «Añadir texto antes».
- **Generación**: `makePhotos` devuelve también el dueño (id de elemento) de cada foto, y en collages los pasos comparten dueño. `applyText(to:owners:)` localiza, para cada tarjeta, el rango de fotos del elemento siguiente y del anterior; con fondo emite la tarjeta (fondo liso y texto superpuesto con retardo) y aplica los empalmes sobre esos rangos; sin fondo pone el texto sobre el siguiente (o el anterior si es la última). Luego monta la lista final recorriendo el timeline. En la vista previa solo entran las tarjetas pegadas a algún elemento incluido.
- **Interfaz**: grupo «Textos» en «Portada y texto» con la lista (texto, instante, tipo, duración), «Editar», quitar, «Añadir texto…» (ante lo seleccionado o al final) y el estilo de títulos como estilo por defecto; `TextCardInspector` con contenido, fondo (incluido «Ninguno · sobre el siguiente»), duración o segundos, transición, empalmes y «Estilo propio» con editor completo y «Volver al estilo de títulos». Tarjeta del timeline con su fondo, o rayada con icono si es superpuesta. Vista previa de la tarjeta seleccionada (o la primera) sobre la foto que le sigue.
- **Migración**: al cargar un `.caoba` sin `cards`, el título fijo pasa a una tarjeta con ancla `start` (fondo o superpuesta según el modo, con su empalme) y el cierre a otra con ancla `end`; al guardar ya solo se escriben las tarjetas. `TitleMode` desaparece.
- Probado con BOOK: título al inicio con empalme, «Segunda parte» superpuesto ante el tercer collage (entra deslizando desde la derecha abajo a la derecha) y cierre con empalme; `.caoba` con las tres tarjetas. Restaurado el `.caoba` de BOOK tras la prueba.

### 5. Alternativas descartadas
- Mantener título y cierre fijos además de las tarjetas: descartado en P1.
- Guardar la posición como índice: se desordena al reordenar o quitar fotos; el ancla por id aguanta.

- Añadido a petición del usuario («faltaría la opción de crear el texto después»): «Añadir texto después» en la pestaña y en el menú contextual; se ancla al siguiente elemento que no sea tarjeta (o al final) y, tras otra tarjeta, se coloca justo detrás de ella (`moveTextCard(_:afterCard:)`).

### 6. Pendiente de comprobar
- Las tarjetas superpuestas ocupan 0 s en el timeline y se ven como una tira estrecha; valorar darles un ancho mínimo mayor o un marcador.

## 2026-10-17 — Sección de descarga de la landing

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* En la parte inferior de `index.html`: el botón de descarga directo al DMG como el de arriba, ocultar el botón de GitHub, el botón de donativo igual que el de arriba, y en el tercer paso explicar el aviso de seguridad de macOS (sin certificado porque, al ser gratuita, no compensa pagar la licencia de desarrollador) y que la app es 100 % segura.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `index.html` (sección de descarga y el script que consulta la última release).

### 4. Decisiones
- Los dos botones de descarga llevan la clase `download-link` y el script apunta todos al DMG de la última release (comprobado: ambos enlazan `CAOBA-3.2.0.dmg`). Sin release, quedan en la página de releases.
- Botón de GitHub quitado de la sección (sigue en la barra superior y en el pie). Botón de donativo amarillo con el mismo texto e icono que el del hero.
- Paso 3 reescrito en los dos idiomas: por qué sale el aviso (sin certificado de Apple; gratuita, no compensa la licencia) y por qué es segura (código público, sin cuentas, nada sale del Mac, solo consulta si hay versión nueva).

### 5. Alternativas descartadas
- Ninguna.

### 6. Pendiente de comprobar
Nada.

## 2026-10-17 — Landing: sección «Por qué CAOBA»

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo)* La sección «Por qué nativa» no decía mucho; rediseñarla. Propuesta aceptada («vale»): «Por qué CAOBA» con cuatro razones en lenguaje de usuario y una nota final que conecta con la historia.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- La sección existente (hablaba de Core Image, VideoToolbox, ImageIO).

### 4. Decisiones
- Cuatro bloques con el mismo CSS: «0 € · Gratis. De verdad», «100 % · Tus fotos no salen de tu Mac», «↩ · Pensada para no perder nada» y «14 MB · Rápida y ligera», cada uno con una frase sobre lo que gana el usuario; sin nombres de frameworks. Nota final en cursiva: hecha por un estudio para su propio trabajo. Enlace de la barra: «Por qué CAOBA». El dato de tamaño pasa de 30 a 14 MB (el DMG real).

### 5. Alternativas descartadas
- Mantener los datos técnicos (GPU, frameworks): es lo que no decía nada al fotógrafo.

### 6. Pendiente de comprobar
Nada.


## 2026-10-17 — Slideshow: metadatos de CAOBA y URL en el vídeo exportado

### 1. La petición tal como se ha entendido
Confirmada por el usuario («sí») el 2026-10-17.

Todo MP4 que exporta el slideshow, tenga música o no, lleva estas etiquetas fijas:
- **Software/Encoder**: `CAOBA <versión>` (por ejemplo, `CAOBA 3.2.0`).
- **Comentario/Descripción**: «Creado con CAOBA — https://caobafoto.com» (o «Made with CAOBA — https://caobafoto.com» si la app está en inglés).
- **Fecha de creación**: el momento de la exportación.
- **Autor**: el nombre que el usuario ponga en un nuevo campo «Autor» de los Ajustes. Si lo deja vacío, el vídeo sale sin autor. Desaparece el autor fijo «CAOBA» que se escribía hasta ahora.

El slideshow no cambia: no hay casillas para quitar las etiquetas ni campos para editarlas.

En el módulo Metadatos, el campo «Artista» propone el autor de los Ajustes solo cuando la foto no trae uno; si la foto ya tiene artista, se muestra el suyo. Junto al campo hay un botón «Usar mi autor» que pone el de los Ajustes aunque la foto tenga otro (desactivado si el campo de Ajustes está vacío). Nada se escribe hasta pulsar «Escribir metadatos».

Queda fuera: el collage, la hoja de contactos y el resto de imágenes que genera CAOBA.

### 2. Preguntas y respuestas
- **¿Etiquetas fijas, desactivables o editables por el usuario?** → Fijas, sin cambios en la interfaz.
- **El campo «Autor» (hoy «CAOBA»): ¿quitarlo o mantenerlo?** → Ni una cosa ni otra: el autor se configura en un campo de los ajustes de la app.
- **Si el campo «Autor» de los ajustes está vacío, ¿qué se escribe?** → Nada: el vídeo sale sin autor. CAOBA sigue figurando como software y en el comentario.
- **¿El campo «Autor» de los ajustes se usa solo en el vídeo o en más sitios?** → En el vídeo del slideshow y, además, como valor que propone el módulo Metadatos para el campo «Artista».
- **En Metadatos, ¿cuándo se propone el autor de los ajustes?** → Solo si la foto no trae artista; si ya tiene uno, se muestra el suyo. Se escribe únicamente al pulsar «Escribir metadatos», como ahora.
- **¿En qué idioma va el comentario con la web?** → En el de la app: «Creado con CAOBA — https://caobafoto.com» o «Made with CAOBA — https://caobafoto.com».
- **¿Se añade también un botón «Usar mi autor» para forzarlo aunque la foto ya tenga artista?** (en la pregunta anterior era una opción excluyente; se retomó a petición del usuario) → Sí, las dos cosas: se propone si la foto no tiene artista y el botón lo fuerza. El botón se desactiva si el autor de los Ajustes está vacío.

### 3. Fuentes analizadas
- `CaobaCore/Slideshow/VideoWriter.swift`, `SlideshowRenderer.swift`, `SlideshowSpec.swift` y `Audio/AudioMuxer.swift` (CAOBA 3.2.0): solo `AudioMuxer` escribía un metadato, autor «CAOBA», así que los vídeos sin música salían sin etiquetas.
- `CaobaApp/Views/ContentView.swift` (`SettingsView`), `Model/Preferences.swift`, `Views/Modules/MetadataView.swift`, `Model/SlideshowDocument.swift`.
- `Tools/make-release.sh` y `CHANGELOG.md` para la release.
- Ficheros MP4 generados en las pruebas, revisados con el exiftool que va dentro de la app (`CaobaApp/Vendor/exiftool`).

### 4. Decisiones
- `VideoMetadata` (nuevo, en `SlideshowSpec.metadata`) monta las etiquetas, y la usan `VideoWriter` y `AudioMuxer`. Así todos los vídeos las llevan, tengan música o no.
- La app envía el texto del comentario ya traducido con `L(…)`, porque el motor no sabe en qué idioma está la app.
- **El campo «Software» (`CAOBA 3.3.0`) se quita del plan.** Probado con exiftool: en un `.mp4`, AVAssetWriter solo guarda las etiquetas 3GPP (`dscp`, `auth`, `perf`, `date`). Las de software se descartan en silencio en las cuatro variantes probadas: comunes (salen como `swre`, que nadie lee), iTunes (`©too`), datos de usuario de QuickTime (`©swr`) y `mdta`. Lo pedido se cumple igual, porque el nombre de CAOBA y la web van en la descripción.
- Se escriben los identificadores 3GPP directamente, no los «comunes», porque el artista común no llegaba al fichero. El autor va como `auth` y como `perf` (intérprete), que es lo que muchos reproductores muestran como artista.
- En Metadatos, el botón observa el autor con `@AppStorage`, para que se active nada más rellenarlo en Ajustes sin tener que reabrir el módulo.
- Versión 3.3.0 (función nueva → sube el número menor).

### 5. Alternativas descartadas
- Editar las etiquetas desde el slideshow o poder desactivarlas: el usuario prefirió etiquetas fijas.
- Mantener «CAOBA» como autor: CAOBA es la herramienta, no la autora de las fotos.
- Escribir el software con exiftool después de generar el vídeo: el motor dependería del exiftool de la app y habría que reescribir un fichero grande solo por una etiqueta.
- Exportar como `.mov` o `.m4v` para que entren las etiquetas de QuickTime/iTunes: cambia el tipo de fichero que el usuario espera y que admiten las redes.
- Llevar el autor también a collage y hoja de contactos: fuera del alcance pedido.

### 6. Pendiente de comprobar
- Qué enseña el Finder (Obtener información) con un vídeo exportado de verdad: Spotlight no indexa la carpeta temporal de las pruebas.
- Las redes sociales (YouTube, Instagram, WhatsApp) borran casi todas las etiquetas al subir el vídeo; solo se conservan en el fichero original.

## 2026-10-17 — Aviso de versión nueva: sin enlace en la barra lateral y banda en rojo

### 1. La petición tal como se ha entendido
Confirmada por el usuario («sí») el 2026-10-17.

Cuando hay una versión nueva:
- Desaparece de la barra lateral el enlace «Nueva versión X». El pie queda siempre igual: CAOBA, la versión, caobafoto.com y «Hacer donación».
- La banda de arriba pasa a tener fondo rojo sólido #D71921 (el color de acento), con el texto y los iconos en blanco. El botón «Actualizar ahora» o «Descargar» va en blanco con el texto en rojo. También cambian de color los estados de descarga, comprobación, instalación y error.
- La × oculta la banda solo mientras la app sigue abierta. Al volver a arrancar sale otra vez, hasta que se actualice. Ya no se recuerda la versión cerrada (`caoba.update.dismissedVersion` deja de usarse).

### 2. Preguntas y respuestas
- **Sin el enlace lateral, ¿qué pasa al cerrar la banda con la ×?** → Se oculta solo mientras la app sigue abierta; al volver a arrancar sale otra vez, hasta que se actualice.
- **¿Rojo sólido o suave?** → Sólido: fondo #D71921 (el color de acento), texto e iconos en blanco y el botón «Actualizar ahora» en blanco con el texto en rojo.

### 3. Fuentes analizadas
- `CaobaApp/Views/ContentView.swift` (pie de la barra lateral), `Model/AppState.swift` (`checkForUpdates`, `dismissUpdateBanner`), `Model/Preferences.swift`, `Views/Shared/DonationSheet.swift` (`UpdateBanner`), `Assets.xcassets/AccentColor` (#D71921), todo en CAOBA 3.3.0.

### 4. Decisiones
- La banda usa `Color.accentColor`, no un rojo escrito a mano: si algún día cambia el acento, la banda cambia con él.
- `BannerButtonStyle` (privado) para los botones de la banda: blanco con el texto en el color de acento. Se usa en «Actualizar ahora/Descargar», «Cancelar» y «Abrir en el navegador».
- La banda fuerza `colorScheme = .dark` para que los controles del sistema (spinner, barra de progreso) salgan claros sobre el rojo.
- Se quita `Preferences.updateDismissedVersionKey`. El valor que quede guardado en los Macs no molesta porque nadie lo lee.
- Comprobado con una captura (`--state demo.update=9.9.9 --screenshot`).
- Versión 3.3.1 (cambio pequeño de interfaz).

### 5. Alternativas descartadas
- Rojo suave (semitransparente con borde): destaca menos, y lo que se pedía era resaltar.
- Mantener la × «hasta la siguiente versión»: sin el enlace lateral, esa versión no se volvería a avisar nunca.
- Banda sin ×: demasiado insistente.

### 6. Pendiente de comprobar
- Cómo se ven en rojo los estados de descarga, instalación y error (solo se capturó el estado inicial).

## 2026-10-17 — Landing: la historia al final, después de la descarga

### 1. La petición tal como se ha entendido
Confirmada por el usuario («sí») el 2026-10-17.

En `index.html`, la sección «La historia» (`#historia`), con el mismo contenido, pasa de estar detrás del hero a ir la última, después de «Descarga» y antes del pie. En la barra de arriba, el enlace «Historia» pasa también al final: Módulos · Por qué CAOBA · Descarga · Historia.

### 2. Preguntas y respuestas
- **¿El enlace «Historia» del menú también va al final?** → Sí, para que el menú siga el orden de la página.

### 3. Fuentes analizadas
- `index.html`: el orden de las secciones, el `<nav>` y el CSS de `.story` (no depende de la posición de la sección).

### 4. Decisiones
- Se mueve el bloque entero tal cual, sin tocar el texto ni las clases. Comprobado con una captura de Chrome sin interfaz: la historia queda entre «Descarga» y el pie.
- El menú sigue el orden de la página.

### 5. Alternativas descartadas
- Dejar «Historia» la primera en el menú: el menú quedaría desordenado respecto a la página.

### 6. Pendiente de comprobar
Nada.

## 2026-10-17 — Pie de la barra lateral en una fila, recordar el último módulo y Shutter Count con CR3

### 1. La petición tal como se ha entendido
Confirmada por el usuario («sí») el 2026-10-17.

1. **Pie de la barra lateral.** La fila «CAOBA · vX» no cambia. Debajo, en una sola fila, «caobafoto.com» a la izquierda y el icono del café con «Donación» a la derecha. Los dos enlaces en el rojo de la app (#D71921, el color de acento) en lugar del azul de enlace.
2. **Recordar el último módulo.** Al abrir la app se entra en el último módulo de la barra lateral que se usó. La primera vez, el Procesador, como ahora. Las pestañas interiores no se recuerdan.
3. **Shutter Count con CR3 de Canon.** Se lee el contador que guardan los CR3 (en el fichero de prueba, una Canon EOS R6 Mark II con 11.768 disparos, igual que en la app de Electron). Además, el firmware sale bien (1.6.0) y los modelos que Canon guarda con nombre corto («EOS R6m2», «R5m2»…) encuentran su vida útil en la tabla (R6 Mark II → 400.000) en lugar de la estimación genérica.
4. Al terminar: versión 3.3.2, commit, push y release publicada.

### 2. Preguntas y respuestas
- **Además del contador, ¿se arreglan en el CR3 el firmware vacío y la vida útil «genérica» (la cámara se llama «EOS R6m2» y en la tabla figura «EOS R6 Mark II»)?** → Sí, los dos.
- **¿Qué es «la última sección»: solo el módulo de la barra lateral o también la pestaña interior del Slideshow?** → Solo el módulo.
- **Al terminar, ¿versión y release?** → Sí: 3.3.2, commit, push y release publicada en GitHub.

### 3. Fuentes analizadas
- `CaobaCore/ShutterCount/ShutterCountReader.swift` (CAOBA 3.3.1) y exiftool 13.59 (el que va en la app) sobre `R6V29159.CR3` (Canon EOS R6 Mark II, fichero local del usuario). Con `-fast2` no sale `ShutterCount`; sin esa opción o con `-fast` sale `[Track4] ShutterCount: 11768`.
- `CaobaApp/Model/AppState.swift` (`currentModule`), `Model/Preferences.swift`, `Views/ContentView.swift` (`sidebarFooter`).

### 4. Decisiones
- `-fast` en lugar de `-fast2`: lee las pistas CTMD de los CR3 y tarda lo mismo (0,12 s frente a 0,15 s sin ninguna opción).
- Firmware: se pide `CanonFirmwareVersion` y se quita el prefijo «Firmware Version».
- Nombres cortos de Canon (`…m2` → `… mark ii`) solo en `ShutterLife`. En pantalla se sigue mostrando el nombre que guarda la cámara. Al revisarlo se vio que antes «canon eos r6m2» caía en la coincidencia parcial con un resultado que dependía del orden del diccionario (R6 con 300.000 o R con 200.000); ahora coincide exactamente con «canon eos r6 mark ii» (400.000).
- Último módulo: `didSet` en `currentModule` sobre `caoba.lastModule`; no se guarda en modo captura. Comprobado: con `qr` guardado, la app arranca en Código QR.
- Pie: `HStack` con `Spacer`, botones `.plain` y `Color.accentColor`. Comprobado con captura.
- Prueba con el CR3 real en un test temporal que se borró después (fichero real del usuario, no se añade al repositorio): 11.768 disparos, firmware 1.6.0, 400.000 de vida útil y 2,94 % usado.

### 5. Alternativas descartadas
- Quitar `-fast` del todo: no aporta nada frente a `-fast` con estos ficheros y lee más.
- Recordar también la pestaña interior del Slideshow: el usuario prefirió solo el módulo.
- Añadir «canon eos r6m2» como clave más en la tabla: habría que duplicar cada modelo; la conversión cubre todos los «mN».

### 6. Pendiente de comprobar
- El texto de la pantalla vacía de Shutter Count dice que Canon «en la mayoría de modelos» no guarda el contador; con los CR3 sí lo guarda. Se deja como está (fuera de esta petición), avisado al usuario.

## 2026-10-17 — Shutter Count: texto sobre Canon

### 1. La petición tal como se ha entendido
Confirmada por el usuario («sí, con release y publica») el 2026-10-17.

La frase sobre Canon («Canon, en la mayoría de modelos, no») cambia a «Canon, en los RAW CR3 (los JPG y los CR2 antiguos no lo traen)», en español y en inglés, en dos sitios: la pantalla vacía de Shutter Count de la app y la tarjeta de Shutter Count de la landing (`index.html`).

### 2. Preguntas y respuestas
- **¿Qué texto se pone para Canon y dónde?** → «Nikon, Sony y Pentax lo guardan; Canon, en los RAW CR3 (los JPG y los CR2 antiguos no lo traen).» En la app y en la landing.
- **¿Release o solo commit y push?** → Release 3.3.3 y publicar.

### 3. Fuentes analizadas
- `CaobaApp/Views/Modules/ShutterCountView.swift`, `Localizable.xcstrings` e `index.html` (tarjeta de Shutter Count).
- JPG de Canon EOS 60D y 5D Mark II en el Mac del usuario: ninguno trae contador con exiftool.

### 4. Decisiones
- En el `.xcstrings`, la clave es el texto en español: se sustituye la entrada (clave y traducción) en lugar de añadir una nueva y dejar la vieja huérfana.
- Versión 3.3.3.

### 5. Alternativas descartadas
- Texto corto sin mencionar los JPG: no explica por qué un JPG de Canon sale sin contador.

### 6. Pendiente de comprobar
- Si los JPG de la serie R de Canon traen contador (solo se comprobaron JPG de réflex antiguas).

## 2026-10-17 — Ajustes descolocados desde la 3.3.0

### 1. La petición tal como se ha entendido
*(sin preguntas: arreglo de un fallo)* El usuario pregunta qué le ha pasado a la ventana de Ajustes: filas desplazadas a la derecha, menús cortados y un campo de texto diminuto. Se le explicó la causa y el arreglo, y lo aprobó con release («sí, con release y publica»).

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `CaobaApp/Views/ContentView.swift` (`SettingsView`, cambiado en la 3.3.0) y `Views/Shared/Theme.swift` (`LabeledRow`).

### 4. Decisiones
- Causa: dentro de un `Form` de macOS, el título de un `TextField` se va a la columna de etiquetas. «Tu nombre o el de tu estudio» ensanchó esa columna y desplazó todas las filas. Arreglo: `TextField("", text:, prompt:)` + `.labelsHidden()` y ancho fijo de 220.
- Las notas de Autor y Presets llevan `.fixedSize(horizontal: false, vertical: true)` para que bajen de línea en vez de cortarse con «…».
- Nueva opción de captura `--state demo.settings=1`. En macOS 14, `showSettingsWindow:` no hace nada, así que se pulsa el elemento con atajo «,» del menú de la app. Se comprobó antes (reproduce el fallo) y después del arreglo.
- Versión 3.3.4.

### 5. Alternativas descartadas
- Sustituir el `Form` por un `VStack`: el arreglo es de una línea y el `Form` funciona bien con controles sin etiqueta.

### 6. Pendiente de comprobar
Nada.

## 2026-10-17 — El fondo «Negro» no es negro del todo

### 1. La petición tal como se ha entendido
En las tarjetas de texto del timeline, al elegir el fondo «Negro» el frame sale gris muy oscuro en lugar de negro. La causa es que `CanvasBackground.black` vale RGB 30/30/30 (#1E1E1E). Se quiere que «Negro» sea negro puro (0,0,0) en **todos** los sitios que lo usan: tarjetas de texto y fondo del pase, Collage y Contact Sheet. El color del texto por defecto sobre negro y el del borde no cambian.
Confirmada por el usuario («sí, confirmado»).

### 2. Preguntas y respuestas
- **¿Dónde debe pasar a ser negro puro: en todos, solo en el pase o solo en las tarjetas de texto?** → En todos.

### 3. Fuentes analizadas
- `CaobaCore/Sources/CaobaCore/Drawing/Drawing.swift` (`CanvasBackground.fill`).
- Usos de `.fill`: `TextOverlay.swift` (`TextRenderer.card`), `SlideshowDocument.swift` (`renderCardBackground`), `TextPreviewPanel.swift`, `SlideshowTimelineView.swift`, `CollageRenderer.swift`, `ContactSheetRenderer.swift`.

### 4. Decisiones
- Plan aprobado; release y publicación aprobadas («sí, con release y publica»).
- `CanvasBackground.black.fill` pasa de RGB 30/30/30 a 0,0,0. El color del texto por defecto sobre negro y el del borde no cambian.
- Test nuevo en `TextOverlayTests` («El fondo «Negro» es negro puro»): el color y la esquina de una tarjeta dibujada valen 0,0,0. Pasan los 127 tests del motor.
- Comprobado en la app: vídeo generado con una tarjeta negra al principio; a los 2 s, el fondo de la tarjeta da 0,0,0.
- Versión 3.3.5.

### 5. Alternativas descartadas
- Negro puro solo en el pase o solo en las tarjetas: descartado por el usuario; mejor que «Negro» signifique lo mismo en toda la app.
- Oscurecer solo la previsualización: el gris salía también en el vídeo exportado, así que el fallo estaba en el color, no en la vista.

### 6. Pendiente de comprobar
- Con `--folder` en una carpeta nueva, `--state text.demo=card` no deja las tarjetas en el timeline: al cargar la carpeta se aplica el preset (o los valores por defecto) y las borra. Para comprobar el arreglo se metió la tarjeta a mano en el `.caoba` de la carpeta de prueba.

## 2026-10-17 — Sin nombres de ficheros temporales en el progreso del vídeo

### 1. La petición tal como se ha entendido
Mientras se codifica el vídeo del Slideshow, el mensaje de progreso enseña bajo el porcentaje el nombre del fichero del elemento en curso. En los collages y en las tarjetas de texto con fondo, ese fichero es una imagen temporal (`page007_frame03.jpg` o un identificador largo), y no le dice nada a quien usa la app. En esos casos tiene que salir una descripción legible: «Collage 7 · <nombre de la plantilla>», el mismo nombre que enseña el timeline, y «Texto · <primera línea de la tarjeta>». Las fotos normales, la portada y los créditos siguen mostrando su nombre de fichero, que sí es del usuario.
Confirmada por el usuario («así»).

### 2. Preguntas y respuestas
- **Al codificar un collage o una tarjeta de texto, ¿qué sale bajo el porcentaje: una descripción legible, nada, o nada en ningún caso (tampoco en fotos)?** → Descripción legible.

### 3. Fuentes analizadas
- `CaobaCore/Sources/CaobaCore/Slideshow/VideoWriter.swift` (progreso con `url.lastPathComponent`).
- `CaobaCore/Sources/CaobaCore/Slideshow/CollageSlideshow.swift` (`page%03d_frame%02d.jpg`).
- `CaobaApp/Sources/Model/SlideshowDocument.swift` (`textCardPhoto`, `renderCardBackground`, `launch`).
- `CaobaApp/Sources/Views/Shared/ProgressSheet.swift` y `SlideshowTimelineView.swift` (etiquetas del timeline).

### 4. Decisiones
- Plan aprobado («si»), con release y publicación como la 3.3.5.
- `SlideshowPhoto.label` (opcional) y `displayName` (`label` o el nombre del fichero) en el motor; `VideoWriter` usa `displayName` en el progreso de codificación. Así el motor no tiene que saber qué ficheros son temporales: lo decide quien monta el vídeo.
- La app pone la etiqueta en `textCardPhoto` («Texto · <primera línea>», o «Texto» si no hay texto) y en cada paso de collage («Collage n · <plantilla>», el nombre que enseña el timeline). Cadenas nuevas en `Localizable.xcstrings` con su versión en inglés.
- Test nuevo en `SlideshowRenderTests`: el progreso enseña la etiqueta o, sin ella, el nombre del fichero. Pasan los 128 tests del motor.
- Comprobado en la app con un `print` temporal en `JobRunner` (ya quitado), con dos collages y una tarjeta: salen «Collage 1 · Single 16:9», «Collage 2 · Single centrado 16:9» y «Texto · Alex & Sofi».
- Versión 3.3.6.

### 5. Alternativas descartadas
- Detectar en el motor si la URL está en la carpeta temporal y ocultarla: no da un texto legible y ata el motor a dónde guarda la app sus temporales.
- No enseñar nada en collages y tarjetas, o quitar la línea también en las fotos: descartadas por el usuario; se pierde la pista de por dónde va el vídeo.

### 6. Pendiente de comprobar
- La hoja de progreso no sale en las capturas de `--screenshot` (es una ventana aparte); por eso se comprobó con el `print`.

## 2026-10-17 — Agrupar formularios y listas de fotos

### 1. La petición tal como se ha entendido
En varias pantallas los controles y las listas de fotos van sueltos por la ventana y parece todo desperdigado. Se quiere un único estilo de bloque en toda la app: **fondo tenue + borde fino de 1 px con esquinas redondeadas**, aplicado a:
- Los grupos de opciones que ya existen (`OptionGroup`: Operaciones, Salida, Patrón, Textos…), que hoy solo tienen un fondo casi invisible.
- La lista de fotos con su cabecera («3 de 3», Orden, Orientación), en todos los módulos que la usan.
- La pestaña Fotos/Collages del Slideshow (fila Modo, botones Componer/Añadir/Ajustar foco/Vaciar y la lista).
- La ficha de la foto en Metadatos (miniatura y datos EXIF).
- La barra de carpeta de arriba, la de destino/acciones de abajo y el panel del Timeline, que ya tienen fondo y ganan el borde.

Los bloques nuevos (lista, ficha) van sin título de cabecera. No cambia ningún comportamiento, solo el aspecto.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Hasta dónde llega la agrupación: toda la app, solo el Slideshow o solo las listas de fotos?** → Toda la app: la lista de fotos en todos los módulos, la pestaña Fotos/Collages del Slideshow y la ficha de Metadatos.
- **¿Qué aspecto tienen los grupos: fondo tenue + borde fino, solo el fondo actual o solo borde?** → Fondo tenue + borde fino de 1 px con esquinas redondeadas, también en los grupos de opciones que ya existen.
- **¿Los grupos nuevos (lista de fotos, ficha de Metadatos) llevan título de cabecera?** → Sin título: la lista ya tiene su cabecera y la ficha el nombre de la foto.
- **¿La barra de carpeta, la de destino/acciones y el panel del Timeline llevan también el borde?** → Sí, a juego.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Shared/Theme.swift` (`OptionGroup`), `FileListView.swift`, `SourceFolderBar.swift`, `DestinationBar.swift`.
- `CaobaApp/Sources/Views/Modules/Slideshow/SlideshowView.swift` (pestaña Fotos/Collages, `SlideshowActionBar`), `SlideshowTimelineView.swift`, `MetadataView.swift`, `RenamerView.swift`.
- Capturas de todos los módulos antes del cambio (`--screenshot`).

### 4. Decisiones
- Plan aprobado («dale»), incluida la tabla de vista previa del Renombrador.
- Un solo modificador `.caobaPanel()` en `Theme.swift` (fondo `controlBackgroundColor`, borde `separatorColor` de 1 px, radio 8). Los colores del sistema se adaptan solos a claro y oscuro, sin mantener dos juegos. `OptionGroup` deja el `GroupBox` y usa el panel con el título encima, así cambian de golpe todos los grupos de opciones.
- `FileListView` va en su propio bloque y quita el fondo de la `List` (`scrollContentBackground(.hidden)`) para no dejar un recuadro dentro de otro. Con `framed: false` va sin bloque: lo usa la pestaña Fotos/Collages del Slideshow, que es un solo bloque.
- Ficha de Metadatos (miniatura, EXIF y mapa), tabla de vista previa y barra «Deshacer» del Renombrador, barras de carpeta y destino, barra de acciones del Slideshow y Timeline: todos con `.caobaPanel()`.
- Fuera del plan, por coherencia: la barra «Elige o arrastra una foto» de Shutter Count, que es la misma pieza que la de carpeta. Las dos usan ahora `.caobaDropPanel(isTargeted:)` (al arrastrar: fondo rojo tenue y borde rojo de 2 px), así ese resaltado no está repetido.
- Comprobado con capturas de los 9 módulos en oscuro y en claro (`-caoba.appearance light|dark` al arrancar, sin tocar las preferencias de la app instalada).
- Versión 3.4.0: cambio visual en toda la app.
- Cuenta de GitHub: el usuario pidió que figure su cuenta personal y no quede rastro de la de EDISA. Revisado: los 52 commits (autor y committer) son de `marcosesperon@gmail.com`, las 14 releases las publicó `marcosesperon` y es el único contribuidor; no hubo que reescribir nada.

### 5. Alternativas descartadas
- Mantener `GroupBox` y añadirle el borde con un `GroupBoxStyle`: el fondo y el relleno del `GroupBox` de macOS no se controlan bien y los bloques que no son `GroupBox` (lista, barras) no casarían al píxel. Un modificador propio sirve para todo.
- Dejar la lista de fotos con su bloque dentro del bloque de la pestaña del Slideshow: un bloque dentro de otro recarga la vista.
- Solo el Slideshow o solo las listas: descartado por el usuario.

### 6. Pendiente de comprobar
- Riesgo de que se cuele la cuenta de EDISA en el futuro: el email global de git es el de EDISA (este repo usa el personal en local) y `gh` tiene las dos cuentas iniciadas; el script de release publica con la activa.

## 2026-10-17 — La release solo se publica con la cuenta personal

### 1. La petición tal como se ha entendido
*(sin preguntas: propuesta concreta aceptada)* Al revisar la cuenta de GitHub en la petición anterior quedaron dos riesgos: el email global de git es el de EDISA y `gh` tiene también la cuenta de EDISA iniciada. Se propuso que `Tools/make-release.sh --publish` compruebe antes de nada que el email de git del repo es `marcosesperon@gmail.com` y que la cuenta activa de `gh` es `marcosesperon`, y que pare si no. El usuario lo aceptó («si»).

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `Tools/make-release.sh` (ASCII, LF).

### 4. Decisiones
- La comprobación solo corre con `--publish` (compilar el DMG en local no publica nada) y va antes de los tests y la compilación, para fallar rápido.
- Si `gh` falla (sin sesión o token caducado), la cuenta se da por vacía y la release para igual.
- Probado con una copia del script cortada tras la comprobación: pasa con la configuración actual, para con el email de EDISA (forzado con `GIT_CONFIG_*`) y con `gh` sin sesión válida (`GH_TOKEN` inválido), y sin `--publish` no comprueba nada.
- Sin versión nueva: la app no cambia.

### 5. Alternativas descartadas
- Cambiar el email global de git o cerrar la sesión de EDISA en `gh`: afecta al trabajo de EDISA en otros repos.
- Un hook de git que valide el email en cada commit: el email ya está fijado en el repo; el riesgo real es la release con `gh`, y esto lo cubre sin añadir piezas.

### 6. Pendiente de comprobar
Nada.

## 2026-10-18 — Reorganizar los inspectores de Collage y Foto del Slideshow

### 1. La petición tal como se ha entendido
El inspector del collage seleccionado en el Slideshow tiene los controles apretados en una fila de arriba y en filas sueltas, con el collage pegado a la izquierda y mucho hueco vacío. El de Foto tiene el mismo problema. Se reorganizan los dos con el mismo esquema, para aprovechar el espacio y que se entienda qué hace cada control:
- **Cabecera:** nombre (plantilla o fichero) y, a la derecha, las acciones. Collage: Encuadre/Resultado, Centrar, Cambiar y Quitar. Foto: Ampliar.
- **Izquierda, a todo lo que dé:** la vista. Collage: encuadre o resultado, con la ayuda «arrastra cada foto para encuadrarla» debajo. Foto: los paneles de inicio y fin del Ken Burns.
- **Derecha, columna de ancho fijo con grupos con título** (el estilo de bloque de la 3.4.0):
  - Collage: **Tiempo** (Mantener, con su vuelta al valor global), **Transición** (tipo y duración, con su vuelta al valor global) y **Pie** (Patrón/Propio/Sin pie y, si es propio, el campo debajo).
  - Foto: **Efecto**, **Tiempo** (Duración), **Transición**, **Pie** y **Encuadre**, con los controles del Ken Burns que hoy van en una columna propia (Rellenar/Entera, Enfocar caras, Inicio → Fin, Intercambiar, Restablecer, Retardo). Así queda una sola columna de ajustes.
- **«Cambiar» del collage:** las plantillas salen en un popover del botón, que se cierra al elegir una.

No cambia lo que hace ningún control, solo dónde está. La hoja de encuadre ampliado de Foto y los demás inspectores (Texto, Portada/Créditos, Pista) se quedan como están.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Qué inspectores se reorganizan: Collage y Foto, solo Collage o todos?** → Collage y Foto, con el mismo esquema.
- **¿Qué distribución: vista + columna de ajustes a la derecha, o ajustes arriba y vista debajo?** → Vista grande a la izquierda y columna fija a la derecha con los ajustes en grupos con título.
- **Al pulsar «Cambiar», ¿dónde salen las plantillas: popover del botón, en lugar de los ajustes o en un grupo fijo de la columna?** → Popover del botón, que se cierra al elegir.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Slideshow/SlideshowInspector.swift` (`CollageInspector`, `PhotoInspector`, `TransitionOverrideRow`, `CaptionOverrideRow`), `KenBurnsFramingView.swift`, `SlideshowView.swift`.
- `CaobaApp/Sources/Views/Shared/Theme.swift` y `TemplateViews.swift`.
- `CaobaCore/Sources/CaobaCore/Slideshow/CollageSlideshow.swift` (qué significa «Mantener»: segundos extra con el collage completo).

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.4.1).
- `InspectorColumn` (300 puntos, con desplazamiento) para la columna de los dos inspectores, y `StackedSlider` (etiqueta arriba) porque en 300 puntos la fila de `LabeledSlider` (etiqueta de 130) deja el deslizador en nada.
- `TransitionOverrideRow` y `CaptionOverrideRow` con `stacked`: misma lógica, solo cambia la disposición; Texto y Portada/Créditos siguen en horizontal.
- `KenBurnsFramingView` con huecos `leading`/`trailing`: el estado del Ken Burns (reproducción, detección de caras) sigue en la vista y no hace falta partirla. La hoja ampliada usa el inicializador sin huecos y queda igual.
- **Cambio sobre lo confirmado:** en Foto, el grupo Encuadre va justo después de Efecto (no al final). En la primera captura quedaba abajo del todo, casi fuera de la vista, y es lo que se toca junto con los paneles de inicio y fin. Tiempo, Transición y Pie van después.
- El selector de transición va alineado a la izquierda en su bloque (centrado quedaba raro).
- Nueva opción de prueba `--state slideshow.select=collage|photo` para capturar los inspectores. Comprobado en oscuro y claro a 1440×900 y en oscuro a 1100×720: nada se corta; con la ventana pequeña la columna se desplaza.
- Versión 3.4.1.

### 5. Alternativas descartadas
- Ajustes arriba en franja y vista debajo: descartado por el usuario; la vista pierde alto.
- Plantillas en lugar de los ajustes o en un grupo fijo: descartado por el usuario; el popover no quita sitio.
- Controles del Ken Burns debajo de los paneles, a la izquierda: con la ventana pequeña los paneles se quedaban diminutos.
- Partir `KenBurnsFramingView` en dos vistas (paneles y controles): habría que sacar su estado a otro sitio; los huecos lo resuelven sin moverlo.

### 6. Pendiente de comprobar
- El popover de plantillas no sale en las capturas (es una ventana aparte); se comprobó que compila y usa el mismo `TemplatePicker`, pero no se vio en pantalla.

## 2026-10-19 — Slideshow › Portada y texto: orden de secciones y fuera la lista de textos

### 1. La petición tal como se ha entendido
En la pestaña «Portada y texto» del Slideshow:
- **Orden nuevo de los bloques:** Portada y créditos, Marca de agua, Estilo de títulos y Pies de foto.
- **Fuera la sección «Textos»:** su lista de tarjetas (con Editar y quitar) y los botones «Añadir texto antes/después». Las tarjetas se gestionan pulsándolas en el timeline.
- **Se queda el estilo de títulos** como bloque propio, «Estilo de títulos». Sigue siendo el estilo por defecto de las tarjetas que no tienen uno propio, y funciona igual que ahora.
- **Botón nuevo «Añadir texto»** en el Timeline, junto a «Añadir pista». Pone la tarjeta tras el elemento seleccionado, o al final si no hay selección, y la deja seleccionada para editarla en su inspector, como hacía el botón de la sección. El clic derecho del timeline sigue igual.

La vista previa de la derecha de la pestaña se queda como está.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Qué se hace con el «Estilo de títulos» (estilo por defecto de las tarjetas), que hoy solo se edita en la sección Textos: bloque propio en la pestaña, al inspector de la tarjeta o quitarlo?** → Bloque propio «Estilo de títulos» en la pestaña, como «Pies de foto» tiene el suyo.
- **Sin la sección, «Añadir texto» solo quedaría en el clic derecho del timeline: ¿botón a la vista o solo el clic derecho?** → Botón «Añadir texto» en el Timeline, junto a «Añadir pista», tras el elemento seleccionado o al final si no hay selección. El clic derecho sigue igual.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Slideshow/SlideshowInspector.swift` (`ExtrasTab`, `TextStyleEditor`, `TextCardInspector`).
- `SlideshowTimelineView.swift` (botón «Añadir pista» y menú contextual con «Añadir texto antes/después»).
- `CaobaApp/Sources/Model/SlideshowDocument.swift` (`addTextCard(after:)`: coloca la tarjeta y la deja seleccionada).

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.4.2).
- `ExtrasTab` queda en Portada y créditos → Marca de agua → Estilo de títulos → Pies de foto. Fuera la sección Textos (lista, Editar/quitar y los dos botones de añadir).
- El estilo de títulos va en su bloque con una línea que explica que es el de las tarjetas sin estilo propio. `TextStyleEditor` pasa a tener el título opcional (`nil` = sin subtítulo), porque dentro de un bloque con título sobraba; el inspector de la tarjeta, que le pasaba `""`, deja de dejar una línea vacía.
- «Añadir texto» bajo el Timeline llama a `addTextCard(after: true)`, la misma función que el clic derecho «Añadir texto después», así que no hay lógica nueva. Se desactiva con el timeline vacío.
- Cadenas nuevas en `Localizable.xcstrings` con su versión en inglés.
- Comprobado: capturas de la pestaña en oscuro y claro; y, con un gancho temporal (ya quitado) que selecciona la segunda foto y hace lo mismo que el botón, la tarjeta queda entre la foto 2 y la 3 y se abre su inspector.
- Versión 3.4.2.

### 5. Alternativas descartadas
- Llevar el estilo de títulos al inspector de cada tarjeta: editar algo que afecta a todas desde una sola tarjeta confunde; descartado por el usuario.
- Quitar el estilo común: cambia el funcionamiento (cada tarjeta con el suyo), no solo la pantalla; descartado por el usuario.
- Dejar «Añadir texto» solo en el clic derecho: cuesta de descubrir; descartado por el usuario.

### 6. Pendiente de comprobar
Nada.

## 2026-10-19 — Desplegables desalineados

### 1. La petición tal como se ha entendido
*(sin preguntas: arreglo de un fallo)* El usuario pregunta por qué hay campos sin alinear (Transición en Vídeo; Posición, Entrada y Salida en los estilos de títulos y pies). Se le explicó la causa y el arreglo, y lo aprobó con release («si»).

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Slideshow/SlideshowInspector.swift` (`VideoTab`, `TextStyleEditor`, `TextCardInspector`, `TransitionOverrideRow`), `KenBurnsFramingView.swift` (hoja ampliada) y `RenamerView.swift`.

### 4. Decisiones
- Causa: un `Picker` de menú con `.frame(maxWidth: N)` sin alineación. En macOS el desplegable no se estira hasta ese ancho y SwiftUI lo centra en el hueco, así que cuanto más corto es su texto, más a la derecha queda. Deslizadores, segmentados y campos de texto sí llenan el hueco y salían bien.
- Arreglo: `alignment: .leading` en los 7 desplegables con ancho máximo (Vídeo › Transición; Posición, Entrada y Salida del editor de estilo; Fondo de la tarjeta; Transición en horizontal; Efecto de la hoja ampliada; Modo del Renombrador). Regla anotada en `documentacion.md`.
- Comprobado con capturas de Vídeo, Portada y texto (con pies) y Renombrador en oscuro y claro. La tarjeta de texto con estilo propio usa el mismo `TextStyleEditor` y el Fondo tiene el mismo arreglo; no se capturó aparte.
- Versión 3.4.3.

### 5. Alternativas descartadas
- `.fixedSize()` en los desplegables: también los alinea, pero pierden el ancho máximo y los textos largos podrían empujar lo que va detrás.

### 6. Pendiente de comprobar
Nada.

## 2026-10-19 — Cada tarjeta de texto con su estilo y rediseño de su inspector

### 1. La petición tal como se ha entendido
**Sin estilo común de títulos:**
- Desaparece el bloque «Estilo de títulos» de la pestaña «Portada y texto», que queda con Portada y créditos, Marca de agua y Pies de foto.
- Cada tarjeta de texto lleva siempre su propio estilo. Ya no existe «Estilo propio para esta tarjeta» ni «Volver al estilo de títulos».
- Las tarjetas que ya existen y no tenían estilo propio se quedan con una copia del estilo de títulos guardado en el proyecto, así que se ven igual que antes.
- Una tarjeta nueva copia el estilo de la tarjeta de texto anterior en el timeline, o el de la siguiente si es la primera. Si no hay ninguna, usa el estilo por defecto de la app.
- **«Aplicar estilo a todas»:** copia el estilo de esta tarjeta (letra, colocación y animaciones) a todas las tarjetas de texto del proyecto, pidiendo confirmación antes.

**Inspector de la tarjeta, con el mismo esquema que Collage y Foto:**
- **Cabecera:** «Texto · <primera línea>» y, a la derecha, «Aplicar estilo a todas».
- **Izquierda:** vista previa en vivo de la tarjeta, con su fondo o sobre el elemento siguiente.
- **Derecha, columna de grupos con título:**
  1. **Contenido:** texto y subtítulo.
  2. **Pantalla y tiempo:** dónde se ve (pantalla propia con fondo negro, blanco o gris, o sobre el elemento siguiente) y cuánto dura. Con pantalla propia, también su transición.
  3. **Letra:** fuente, negrita, tamaño y color.
  4. **Colocación:** posición y realce del texto (nada, sombra o banda). Se llama «Realce» para no confundirlo con el fondo de la pantalla.
  5. **Animación:** entrada y salida, cada una con su duración.
  6. **Empalmes**, solo con pantalla propia: empezar el texto sobre el elemento anterior y mantenerlo al fundirse con el siguiente, cada uno con sus segundos y con textos más cortos.

El estilo de los pies de foto no cambia.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Con qué estilo nace una tarjeta nueva: copia de la anterior o siempre el de la app?** → Copia del estilo de la tarjeta de texto anterior en el timeline (o de la siguiente si es la primera); si no hay ninguna, el estilo por defecto de la app.
- **Sin estilo común, ¿acción para copiar el estilo de una tarjeta a las demás?** → Sí: «Aplicar a todas» en el grupo de estilo, con confirmación; copia el estilo (fuente, tamaño, color, posición, animaciones) a todas las tarjetas de texto del proyecto.
- **¿Distribución del inspector: vista previa + columna de grupos, o dos columnas de grupos sin vista previa?** → Vista previa en vivo de la tarjeta a la izquierda y columna de grupos a la derecha, como Collage y Foto.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Model/SlideshowDocument.swift` (`titleStyle`, `addTextCard`, carga y guardado del preset, `applyText`).
- `CaobaApp/Sources/Views/Modules/Slideshow/SlideshowInspector.swift` (`ExtrasTab`, `TextStyleEditor`, `TextCardInspector`), `TextPreviewPanel.swift`, `SlideshowView.swift` (demo `text.demo`).
- `CaobaCore/Sources/CaobaCore/Slideshow/TextOverlay.swift` (`TextCard`, `TextStyle`) y `SlideshowPreset.swift` (`text.titleStyle`).

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.5.0).
- `TextCard.style` sigue siendo opcional en el formato del fichero, para leer los `.caoba` antiguos sin tocar el motor. Al cargar, toda tarjeta con `style == nil` recibe una copia de `text.titleStyle` (o `.title`); al guardar ya no se escribe `titleStyle`. Comprobado con una carpeta de prueba: las tarjetas heredan Georgia y el fichero deja de llevar `titleStyle`.
- `titleStyle` sale del documento. El fondo liso de las tarjetas y el render usan `.title` como reserva (`card.style ?? .title`), que solo se usaría si algo creara una tarjeta sin estilo.
- Tarjeta nueva: `inheritedStyle(for:)` toma el de la tarjeta de texto anterior en el timeline, si no el de la siguiente, si no `.title`. «Aplicar estilo a todas» (`applyStyleToAllCards(from:)`) con confirmación que explica qué cambia y qué no. Comprobado con un gancho temporal (ya quitado): la nueva hereda Georgia y al aplicar Menlo a todas, las tres pasan a Menlo.
- `TextStyleEditor` con `parts` y `stacked`: un solo editor para los pies (completo, en filas) y para la tarjeta (cada parte en su grupo, en columna). «Fondo» del texto pasa a «Realce» en todos los sitios para no confundirlo con el fondo de la pantalla.
- `StackedRow` en `Theme.swift` (etiqueta encima), compartido por el editor y el inspector.
- En «Pantalla y tiempo», la duración de la transición en columna se llama «Duración de la transición»: había dos «Duración» seguidas. Afecta también a Collage y Foto, donde se lee igual de bien.
- `TextPreviewPanel(content:)`: `.card` en el inspector, `.caption` en «Portada y texto» (la tarjeta ya se ve en su inspector).
- `slideshow.select` acepta `text`. Test nuevo en el motor: una tarjeta guardada sin `style` se sigue leyendo junto con el `titleStyle` antiguo. Pasan los 129 tests.
- Versión 3.5.0: cambia el funcionamiento (no hay estilo común).

### 5. Alternativas descartadas
- Toda tarjeta nueva con el estilo de la app: obliga a repetir los ajustes en cada tarjeta; descartado por el usuario.
- Sin «Aplicar estilo a todas»: cambiar la fuente del proyecto sería ir tarjeta por tarjeta; descartado por el usuario.
- Dos columnas de grupos sin vista previa: descartado por el usuario.
- Hacer `TextCard.style` obligatorio en el motor: rompería la lectura de los `.caoba` antiguos o necesitaría un decodificador propio; la migración en la app basta.

### 6. Pendiente de comprobar
- El grupo Empalmes queda en la parte de la columna que hay que desplazar y no salió en las capturas; usa las mismas piezas (casillas, ayuda y `StackedSlider`) que se ven en el resto.
- La confirmación de «Aplicar estilo a todas» (ventana aparte) no se vio en pantalla; la acción se comprobó con el gancho temporal.

## 2026-10-19 — Los ajustes de la tarjeta de texto ocupan el ancho que sobra

### 1. La petición tal como se ha entendido
En los inspectores de **Texto, Collage y Foto**, la columna de ajustes mide 300 puntos fijos. La vista, que ocupa el resto, queda limitada por la altura disponible y deja un hueco vacío entre las dos. Se invierte el reparto:
- **La vista toma solo el ancho que necesita** para llenar el alto disponible con su proporción: la tarjeta en el formato del vídeo, el collage en el de su plantilla y, en Foto, los dos paneles de Inicio y Fin.
- **Los ajustes se quedan con todo lo demás**, creciendo hacia la izquierda. Nunca bajan de una columna de unos 300 puntos; si no cabe, es la vista la que encoge.
- **Con el ancho extra, los grupos se reparten en 2 o 3 columnas**, de unos 280 puntos como mínimo cada una. Se leen en orden, de arriba abajo y de izquierda a derecha, y el reparto busca columnas de alto parecido. Si aun así no cabe en alto, la zona se desplaza como ahora.

No cambia ningún control, solo el reparto del espacio.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **Con la zona de ajustes más ancha, ¿grupos en varias columnas o una columna más ancha?** → Grupos repartidos en 2 o 3 columnas según quepan (mínimo unos 280 puntos cada una).
- **¿Se aplica también a Collage y Foto, que usan la misma columna fija?** → Sí, a los tres inspectores.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Slideshow/SlideshowInspector.swift` (`InspectorColumn`, `TextCardInspector`, `CollageInspector`) y `KenBurnsFramingView.swift`.

### 4. Decisiones
- Plan aprobado («si»), con release y publicación (versión 3.5.1).
- `InspectorSplit` sustituye a `InspectorColumn`. Cada inspector pasa la cuenta alto → ancho de su vista: tarjeta `(alto − 56) × proporción del vídeo` (título y etiqueta de la vista previa), collage `(alto − 24) × proporción de la plantilla` (línea de ayuda), foto `2 × (alto − 44) × proporción + 10` (dos paneles con su etiqueta y zoom). Ajustes con un mínimo de 300 puntos.
- `BalancedColumns` (un `Layout` de SwiftUI): 1–3 columnas de al menos 280 puntos; reparte en orden y en tramos seguidos probando todos los cortes (son pocos grupos), y se queda con el que deja la columna más alta más baja.
- Error encontrado al probar: SwiftUI pregunta a veces el tamaño con un ancho infinito y la cuenta de columnas hacía caer la app (`Double` infinito a `Int`). Se mide como una columna cuando el ancho no es finito.
- La previsualización animada del grupo Encuadre se ajusta al ancho de su columna (antes, 270 puntos fijos); la hoja ampliada no cambia.
- Comprobado con capturas de los tres inspectores a 1440×900, 1100×720 y 2000×1300, y Texto y Foto a 2000×900. A 1440×900 la tarjeta tiene unos 430 puntos de ajustes (una columna más ancha); a 2000×900, tres columnas. En Foto los dos paneles necesitan mucho ancho para llenar el alto y los ajustes se quedan en su mínimo.
- Versión 3.5.1.

### 5. Alternativas descartadas
- Una sola columna más ancha: sigue habiendo que desplazar; descartado por el usuario.
- Repartir los grupos a la columna más baja (tipo «masonry»): rompe el orden de lectura.
- Encoger la vista para forzar dos columnas a 1440×900: el usuario pidió que la vista tome lo que necesita y los ajustes el resto.

### 6. Pendiente de comprobar
- En Foto, con ventanas anchas y bajas, los paneles se llevan casi todo el ancho y los ajustes quedan en 300 puntos. Es lo acordado; si se ve estrecho, se podría limitar el ancho de los paneles.

## 2026-10-20 — Inspector de Foto: encuadre solo con «Personalizado», controles antes que la previsualización

*(La petición anterior, «limita el ancho de los paneles en Foto», la interrumpió el usuario para pasar a esta, que la sustituye.)*

### 1. La petición tal como se ha entendido
Se reorganiza el inspector de Foto del Slideshow:
- **Cabecera:** nombre del fichero y «Ampliar», igual que ahora.
- **Izquierda, los controles,** en grupos repartidos en columnas si caben: Efecto, Encuadre, Tiempo, Transición y Pie.
- **Encuadre solo con el efecto «Personalizado».** Con cualquier otro efecto (Ninguno, Aleatorio, acercar, alejar, barridos) no aparece nada del encuadre: ni paneles ni sus controles.
- **Inicio y Fin pequeños, dentro del grupo Encuadre:** uno encima del otro, al ancho de su columna, cada uno con su zoom. Debajo, Ajuste, Enfocar caras, Inicio → Fin, Intercambiar, Restablecer y Retardo. Para encuadrar con detalle sigue estando «Ampliar».
- **Derecha, la previsualización animada** con «Reproducir» y la duración. Toma el ancho que necesita para llenar el alto, como mucho más o menos el 45 % del inspector, para que los controles no se queden sin sitio.

No cambia lo que hace ningún control. La hoja «Ampliar» se queda como está.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **Con un efecto que no es «Personalizado», ¿qué se ve del encuadre: nada o solo el foco?** → Nada del encuadre: solo Efecto, Tiempo, Transición, Pie y la previsualización. Para encuadrar a mano se elige «Personalizado» (o «Ampliar»).
- **¿Distribución: controles a la izquierda y previsualización a la derecha, o controles arriba y previsualización debajo?** → Controles a la izquierda (en columnas si caben) y previsualización animada a la derecha.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Slideshow/KenBurnsFramingView.swift` y `SlideshowInspector.swift` (`InspectorSplit`, `PhotoInspector`).
- `CaobaCore/Sources/CaobaCore/Slideshow/KenBurns.swift` (`cropRect(for:…)`): Inicio y Fin solo los usa el efecto `custom`; los automáticos usan el foco de inicio, el retardo y el ajuste. En la app, tocar cualquier control del encuadre pasa la foto a «Personalizado».

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.5.2).
- `InspectorSplit` con `previewOnTrailingSide` y `maxPreviewFraction` (Texto y Collage siguen igual).
- En el inspector, `KenBurnsFramingView` pone la previsualización animada a la derecha (como mucho el 45 % del ancho) y el grupo Encuadre solo con «Personalizado». La hoja «Ampliar» no cambia.
- Paneles en pequeño: la imagen del panel y su zoom se separan (`panelImage`, `zoomRow`) para usarlos a tamaño fijo (hoja) o flexible (inspector) sin repetir código.
- Ajuste tras la primera captura: con la ventana pequeña la zona de controles es una sola columna ancha y Inicio y Fin volvían a salir enormes. Ahora van uno al lado del otro de 210 puntos si caben y, si no, uno encima del otro de hasta 260 (`ViewThatFits`).
- Comprobado con capturas con efecto «Ninguno» y «Personalizado» a 1440×900, 1100×720 y 2000×900 (oscuro) y 1440×900 (claro).
- Versión 3.5.2.

### 5. Alternativas descartadas
- Enseñar solo el foco (y «Enfocar caras») con los efectos automáticos: hoy tocarlo pasa la foto a «Personalizado»; descartado por el usuario.
- Controles arriba y previsualización debajo: descartado por el usuario.
- Paneles al ancho completo de la columna: con una sola columna ancha volvían a ocupar demasiado.

### 6. Pendiente de comprobar
- Con los efectos automáticos ya no hay forma de ver ni cambiar el foco que usan (el de Inicio) sin pasar a «Personalizado»; si hiciera falta, sería otra petición.

## 2026-10-20 — Inspector de Foto: columnas fijas (ajustes, encuadre, previsualización)

### 1. La petición tal como se ha entendido
*(sin preguntas: la petición y la captura marcan el reparto)* En el inspector de Foto los grupos dejan de repartirse solos en columnas. Pasan a tres zonas fijas:
- **Izquierda:** Efecto, Tiempo, Transición y Pie, uno debajo de otro (ahora Transición y Pie se iban a una segunda columna).
- **Centro, solo con «Personalizado»:** el grupo Encuadre (Inicio y Fin en pequeño, uno encima del otro, con sus controles).
- **Derecha:** la previsualización animada, como ahora (como mucho el 45 % del ancho).

Sin «Personalizado» solo hay columna de ajustes y previsualización. Si la ventana es estrecha, las dos columnas de controles mantienen un mínimo (unos 280 puntos cada una) y es la previsualización la que encoge. Cada columna se desplaza por su cuenta si no cabe en alto.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
Ninguna.

### 4. Decisiones
- Plan aprobado («si»), con release y publicación (versión 3.5.3).
- `InspectorSplit` con `minSettingsWidth` (antes fijo a 300) y `balancesSettings`: con `false` los ajustes se colocan tal cual y quien llama monta sus columnas. Texto y Collage siguen con el reparto automático.
- Foto: dos columnas fijas del mismo ancho, cada una con `InspectorScroll` (el `ScrollView` que ya usaba el reparto, sacado a una pieza para no repetirlo). Mínimo de controles: 280 con una columna, 2 × 280 + 16 con dos.
- Inicio y Fin siempre uno encima del otro (hasta 260 puntos): en la columna central ya no hace falta ponerlos uno al lado del otro.
- Comprobado con capturas con «Ninguno» y «Personalizado» a 1440×900, 1100×720 y 2000×900 (oscuro) y 1440×900 (claro).
- Versión 3.5.3.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Slideshow/KenBurnsFramingView.swift` y `SlideshowInspector.swift` (`InspectorSplit`).

### 5. Alternativas descartadas
- Mantener el reparto automático (`BalancedColumns`) en Foto: mandaba Transición y Pie a otra columna, que es lo que el usuario quería evitar.

### 6. Pendiente de comprobar
Nada.

## 2026-10-20 — Editar elementos del timeline en un modal

*(El título se queda como se abrió el bloque; durante las preguntas el usuario redefinió la petición: no es un modal.)*

### 1. La petición tal como se ha entendido
Al editar un elemento del timeline (foto, collage, texto, portada, créditos o pista) deja de aparecer una pestaña más. En su lugar:
- **Se abre con un clic** en el elemento, como ahora.
- **El editor tapa la parte de arriba del módulo:** el título SLIDESHOW, las pestañas y su contenido. Se ven igual que antes la barra de carpeta, el timeline y la barra inferior.
- **Para que se note que se está editando,** lleva un borde rojo y una cabecera «Editando · <tipo> · <nombre>». A la derecha de la cabecera van las acciones de ese elemento (Ampliar, Aplicar estilo a todas, Encuadre/Resultado, Centrar, Cambiar, Quitar…) y el botón **Cerrar**, que también responde a Esc. Las cabeceras propias de cada editor desaparecen para no repetir el nombre.
- **Debajo, el editor de ese elemento** con todo el espacio. Es el mismo contenido de hoy (Foto, Collage, Texto, Portada/Créditos, Pista).
- **Si se pulsa otro elemento del timeline** con el editor abierto, pasa a editar ese otro.
- **Al cerrar se deselecciona el elemento** y vuelve a verse lo que había: el título, las pestañas y la pestaña que estaba abierta. Pulsar en un hueco vacío del timeline, que ya deselecciona, también lo cierra.
- **La pestaña contextual** («Foto», «Texto», «Collage 1»…) desaparece de la barra de pestañas.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Cómo se abre el editor modal: doble clic (un clic solo selecciona) o un clic?** → Un clic. Para mover o borrar se usa arrastrar directamente o el clic derecho.
- **¿Qué tapa el modal: todo el módulo o todo menos el timeline?** → El usuario redefine la petición: **no es un modal**. El editor usa el mismo espacio de arriba, tapando lo que hay (no como una pestaña más); hay que cerrarlo para volver a ver lo anterior, y al cerrarlo se deselecciona el elemento en el timeline. El timeline sigue visible debajo.
- **¿Desde dónde tapa el editor: título y pestañas, o solo las pestañas?** → Título SLIDESHOW, pestañas y su contenido. La barra de carpeta, el timeline y la barra inferior siguen visibles.

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.6.0).
- Con selección, `SlideshowView` cambia título, pestañas y contenido por `SelectionEditor` dentro de `.caobaPanel(padding: 12, border: .accentColor, borderWidth: 2)`; sin selección, lo de siempre. Fuera `SlideshowTab.inspector`, la pestaña contextual, `selectionTitle` y la lógica de «pestaña anterior»: como ya no se cambia de pestaña al seleccionar, al cerrar se ve la que estaba.
- `EditorHeader` común (nombre en una sola línea «Editando · tipo · nombre», acciones del editor y «Cerrar» con `.keyboardShortcut(.cancelAction)`, es decir, Esc). Sustituye a las cabeceras propias de Foto, Collage, Texto, Portada/Créditos y Pista.
- `slideshow.select` acepta `track` (primera pista).
- Comprobado con capturas de Foto (oscuro y claro), Collage, Texto, Pista y sin selección; y con un gancho temporal (ya quitado): con «Portada y texto» abierta y una foto seleccionada, al hacer lo mismo que «Cerrar» la selección queda vacía y vuelve «Portada y texto».
- Versión 3.6.0: cambia cómo se edita.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Slideshow/SlideshowView.swift` (barra de pestañas, pestaña contextual y cambio de pestaña al seleccionar) y `SlideshowInspector.swift` (`SelectionTab` y cabeceras de cada editor).

### 5. Alternativas descartadas
- Modal sobre la ventana con fondo oscurecido: el usuario redefinió la petición; tapaba el timeline y obligaba a cerrar para cambiar de elemento.
- Doble clic para editar (un clic solo selecciona): descartado por el usuario; se edita con un clic.
- Dejar el título SLIDESHOW visible y tapar solo las pestañas: descartado por el usuario.

### 6. Pendiente de comprobar
- Esc cierra el editor desde el botón «Cerrar» (`cancelAction`); si el foco está en un campo de texto, ese campo puede quedarse el Esc. No se probó con el teclado de verdad, solo la acción de cerrar.

## 2026-10-20 — Foto: previsualización más pequeña y sin «Ampliar»

### 1. La petición tal como se ha entendido
En el editor de Foto del Slideshow:
- **La previsualización animada** de la derecha ocupa como mucho **un tercio del ancho** del editor (ahora, el 45 %). Sigue sin pasar de lo que necesita para llenar el alto, y los ajustes ganan el espacio.
- **Fuera la opción «Ampliar»:** el botón de la cabecera y la hoja de encuadre a pantalla grande, con sus flechas para pasar de foto. El encuadre se hace solo en el grupo Encuadre del editor, con «Personalizado».
- Como la hoja era lo único que usaba la vista de encuadre «sin columnas» (paneles grandes uno al lado del otro), ese modo desaparece del código.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Qué paneles se limitan: la previsualización, Inicio y Fin, o los dos?** → La previsualización.
- **¿Qué tope: 480 puntos, un tercio del ancho o 360 puntos?** → Un tercio del ancho del editor.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Slideshow/KenBurnsFramingView.swift` (vista de encuadre y `KenBurnsFramingSheet`), `SlideshowInspector.swift` (`SelectionEditor`, `PhotoInspector`) y `SlideshowView.swift`.

### 4. Decisiones
- Plan aprobado («si»), con release y publicación (versión 3.6.1).
- `maxPreviewFraction` de Foto: de 0,45 a 1/3.
- Fuera el botón «Ampliar», `KenBurnsFramingSheet` y el estado `expandedFraming` (en `SlideshowView`, `SelectionEditor` y `PhotoInspector`).
- `KenBurnsFramingView` queda con un solo camino (el del editor): fuera el inicializador sin huecos, `compact`, `hasLeading`, los paneles grandes uno al lado del otro y `panel(title:size:)` de tamaño fijo.
- La cadena «Ampliar» se queda en `Localizable.xcstrings` sin uso: Xcode la marca como obsoleta al compilar el catálogo; no se borra a mano.
- Comprobado con capturas con «Personalizado» y «Ninguno» a 1440×900 y 2000×900 (oscuro) y 1440×900 (claro), y con `grep` de que no queda «Ampliar», `expandedFraming`, `KenBurnsFramingSheet` ni `compact:` en el código.
- Versión 3.6.1.

### 5. Alternativas descartadas
- Tope fijo de 480 o 360 puntos para la previsualización: descartado por el usuario; prefiere que crezca con la ventana (un tercio).
- Mantener la hoja «Ampliar» para encuadrar con más detalle: el usuario pidió quitarla.

### 6. Pendiente de comprobar
Nada.

## 2026-10-20 — Foto: la columna de Encuadre, del ancho justo de Inicio y Fin

### 1. La petición tal como se ha entendido
*(sin preguntas: la captura marca el problema)* En el editor de Foto, con «Personalizado», la columna del Encuadre crece igual que la de la izquierda y deja un hueco vacío a la derecha de Inicio y Fin. Pasa a tener **ancho fijo, el justo para Inicio y Fin** (sus 260 puntos más el margen del bloque). El espacio que sobre se lo queda la columna de la izquierda (Efecto, Tiempo, Transición y Pie); la previsualización no cambia.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
Ninguna.

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.6.2).
- Columna del Encuadre con `.frame(width: framingColumnWidth)`: `panelMaxWidth` (260) + 2 × 10 del margen del bloque + 2 del hueco de la barra de desplazamiento. El 260 pasa a ser una constante compartida con el tope de los paneles. Mínimo de controles: 280 + 16 + ese ancho.
- Comprobado con capturas con «Personalizado» a 1440×900 y 2000×900 (oscuro) y 1440×900 (claro).
- Versión 3.6.2.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Slideshow/KenBurnsFramingView.swift`.

### 5. Alternativas descartadas
- Repartir el ancho entre las dos columnas a partes iguales (lo que había): dejaba el hueco vacío junto a los paneles.

### 6. Pendiente de comprobar
Nada.

## 2026-10-20 — Revisión: «Desde» de una pista no parece aplicarse al exportar

### 1. La petición tal como se ha entendido
*(revisión, sin cambios de código)* El usuario cree que el «Desde» de una pista (segundo del MP3 desde el que empieza a sonar, para saltarse silencio o voces del principio) no se aplica al exportar cuando se escribe a mano. Se pide revisar si hay un fallo.

### 2. Preguntas y respuestas
Ninguna (se investigó primero; las dudas quedan en el apartado 6).

### 3. Fuentes analizadas
- `CaobaCore/Sources/CaobaCore/Audio/AudioMuxer.swift`, `AudioPlan.swift`, `Slideshow/SlideshowRenderer.swift` (camino del audio al exportar).
- `CaobaApp/Sources/Model/SlideshowDocument.swift` (guardado y carga de las pistas en el preset) y `TimecodeField` en `SlideshowView.swift`.
- `.caoba` del proyecto real del usuario (solo lectura): la primera pista tiene `trimStart: 5`.

### 4. Decisiones
- Pruebas hechas (todas correctas):
  - Motor con un tono de 440 Hz los primeros 5 s y 1000 Hz después, en MP3 y M4A, «Desde» = 5: el vídeo empieza en 1000 Hz.
  - App de punta a punta (preset → documento → vídeo) con el mismo tono en MP3, y con un MP3 de bitrate variable de 3 minutos: empieza en 1000 Hz.
  - App con el MP3 real del usuario («Desde» = 5): el audio del vídeo coincide con el MP3 a partir del segundo 4,9 (dentro del margen de la medición).
- Mismo camino de audio en «Vista previa» y «Generar vídeo»; «Normalizar» solo cambia el volumen.
- Hallazgo: `TimecodeField` solo guarda el valor al pulsar Intro. Si se escribe y se sale del campo de otra forma (clic en otro sitio, «Cerrar», Esc, «Generar vídeo»), el valor no se guarda aunque el campo lo siga mostrando. Encaja con «asignando a mano el valor no funciona». No se ha cambiado nada: se propone como arreglo.
- Observación: esa canción suena con el mismo volumen desde el segundo 0, sin silencio ni voces al principio; saltarse 5 s de música continua puede pasar desapercibido al oírlo.

### 5. Alternativas descartadas
Ninguna.

### 6. Pendiente de comprobar
- Si el usuario pulsaba Intro al escribir el valor, y qué oye exactamente al principio del vídeo exportado.
- En el mismo proyecto, la segunda pista tiene `startTime` 24,09 y `trimStart` 17,09 (justo 7 s menos); puede venir de estirar su borde en el timeline. No se ha revisado.

## 2026-10-20 — Preescuchar una pista en su editor

### 1. La petición tal como se ha entendido
En el editor de una pista del Slideshow se añade un **reproductor** para oír cómo queda el recorte:
- **Botón play/pausa y barra de posición** del tramo entre Desde y Hasta. La barra se puede arrastrar para saltar, y al lado se ve el tiempo de la canción.
- Suena **la pista tal cual**, sin fundidos ni normalización: sirve para oír dónde empieza y dónde acaba.
- **Al cambiar Desde** mientras suena, salta al nuevo Desde y sigue sonando. **Al cambiar Hasta**, sigue y para al llegar al nuevo Hasta. Lo mismo si se cambian estirando los bordes del bloque en el timeline.
- **Al llegar a Hasta** se para y vuelve a Desde. También se para al cerrar el editor o al pasar a editar otro elemento.
- **Arreglo incluido:** Inicio en el vídeo, Desde y Hasta se guardan también al pulsar Tab, hacer clic fuera o cerrar el editor, no solo con Intro.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Qué tipo de preescucha: reproductor con atajos de inicio y final, solo los atajos o solo un reproductor?** → Solo un reproductor (play/pausa y barra de posición) del tramo Desde → Hasta.
- **Al cambiar Desde o Hasta mientras suena, ¿vuelve a empezar o se para?** → Si cambia Desde, salta al nuevo Desde y sigue sonando; si cambia Hasta, sigue y para al llegar al nuevo Hasta.
- **¿Se arregla también aquí que Desde y Hasta solo se guarden con Intro?** → Sí: los campos de tiempo guardan también al pulsar Tab, hacer clic fuera o cerrar el editor.

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.7.0).
- `TrackPreviewPlayer` (`@Observable`, en `Model/`) sobre `AVAudioPlayer`: reproduce el fichero tal cual, con un temporizador de 20 Hz que sigue la posición y para en Hasta. `setRange(start:end:)` salta a Desde si cambia y para si la posición queda por detrás de Hasta.
- Vista `TrackPreview` en un grupo «Preescucha» del editor de pista, solo cuando ya se conoce la duración del fichero. El editor de pista lleva `.id(track.id)` para que al pasar a otra pista la vista se rehaga y el reproductor anterior se pare (`onDisappear`).
- `TimecodeField` guarda también al perder el foco (`@FocusState`) y al desaparecer, pero **solo si el texto ha cambiado**: guardar lo mismo redondearía a segundos enteros (un Hasta de 182,01 pasaría a 182) y en «Inicio en el vídeo» cambiaría «tras la anterior» por un tiempo fijo. Comprobado: tras abrir y cerrar el editor, el `.caoba` conserva `trimEnd` 182,0137.
- Comprobado el reproductor compilándolo aparte con un programa de prueba (tono de 440/1000 Hz, Desde 5, Hasta 7): empieza en 5 y avanza; al cambiar Desde a 6 salta allí y sigue; al llegar a Hasta para y vuelve a Desde. El sonido no se ha podido oír, solo la posición.
- Captura del editor de pista en oscuro y claro. Cadenas nuevas en `Localizable.xcstrings` con su inglés.
- Versión 3.7.0: función nueva.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Slideshow/SlideshowInspector.swift` (`TrackInspector`) y `SlideshowView.swift` (`TimecodeField`).

### 5. Alternativas descartadas
- Reproductor con atajos «Oír el inicio» y «Oír el final», o solo los atajos: descartado por el usuario.
- Pararse al cambiar Desde o Hasta: descartado por el usuario.
- Reproducir con la mezcla real (fundidos, normalización) a través de `AudioMuxer`: más lento y no hace falta para oír dónde empieza y acaba.

### 6. Pendiente de comprobar
- El guardado al perder el foco (Tab o clic fuera) se ha revisado en el código, pero no con el teclado de verdad.

## 2026-10-20 — Que se vea que la lista de fotos se puede reordenar

### 1. La petición tal como se ha entendido
En las listas de fotos que se pueden reordenar arrastrando (Slideshow, Collage y Contact Sheet) no se nota que se puede hacer. Se añade:
- **Un asa ≡ al final de cada fila**, **cursor de mano abierta** al pasar por encima de la fila y **«Arrastra para cambiar el orden»** junto al contador («24 de 24»). En las listas que no se pueden reordenar (Procesador, Marca de agua, Metadatos, Renombrador) no sale nada de esto.
- **Opción «Manual» en el selector «Orden»** (junto a Nombre y Fecha). Se elige sola al arrastrar una foto. Con «Manual», la carpeta no se vuelve a ordenar por su cuenta.
- **Pasar de «Manual» a Nombre o Fecha pide confirmación**, porque se pierde el orden hecho a mano.
- El orden manual se guarda y se recupera con el proyecto, como ahora. Al abrir otra carpeta, si no tiene orden manual guardado, «Orden» vuelve a «Nombre».
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Cómo se indica que se pueden arrastrar las fotos: asa + cursor + aviso, solo el asa o solo el aviso?** → Asa ≡ al final de cada fila, cursor de mano abierta al pasar por encima y «Arrastra para cambiar el orden» junto al contador.
- **Tras reordenar a mano, «Orden» sigue diciendo «Nombre» y tocarlo pierde el orden: ¿se arregla aquí?** → Sí: opción «Manual» en «Orden», que se elige sola al arrastrar; volver a Nombre o Fecha pide confirmación si había orden manual.

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.7.1).
- «Manual» va como marca de la app (`AppState.isManualOrder`) y no en el `SortMode` del motor: ese tipo también lo usa «Ordenar por» del Renombrador, donde «Manual» no tiene sentido.
- Indicadores solo con `allowsReorder`: asa `line.3.horizontal` (en gris secundario: en terciario casi no se veía), cursor `openHand` con `onHover` y «· Arrastra para cambiar el orden» junto al contador.
- Selector «Orden» con Nombre, Fecha y Manual. Manual guarda el orden actual (`keepCurrentOrderAsManual`); de Manual a Nombre o Fecha, `confirmationDialog` y `sortAutomatically(by:)`.
- Fallo encontrado al probar (y que ya pasaba antes de este cambio): al reabrir la carpeta, el Slideshow aplicaba su `fileOrder` antes de que terminase la lectura de la carpeta y esta lo pisaba, así que el orden manual se perdía. Arreglo: `AppState` recuerda el orden manual (`manualNames`) y lo vuelve a aplicar al final de cada lectura mientras esté en Manual (también al cambiar el filtro de orientación).
- Preset del Slideshow: `sortMode: "manual"` cuando hay orden manual (el orden ya iba en `fileOrder`); al abrir, `"manual"` enciende la marca (también en proyectos de la app antigua).
- Comprobado con un gancho temporal (ya quitado), en tres arranques: mover la foto 3 al principio → Manual y guardado `"manual"` con ese orden; reabrir → Manual y el mismo orden; cambiar el filtro de orientación y volver → se mantiene. Capturas de la lista del Slideshow con Manual (oscuro y claro) y del Procesador (sin indicadores).
- Versión 3.7.1.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Shared/FileListView.swift`, `CaobaApp/Sources/Model/AppState.swift` (lectura de la carpeta, `moveFiles`, `applyOrder`), `SlideshowDocument.swift` (guardado y carga del orden) y `CaobaCore/Sources/CaobaCore/Scanning/FolderScanner.swift` (`SortMode`).

### 5. Alternativas descartadas
- Solo el asa o solo el aviso: descartado por el usuario.
- Dejar el selector «Orden» como estaba: descartado por el usuario (decía «Nombre» con un orden manual y tocarlo lo perdía).
- Añadir `manual` al `SortMode` del motor: aparecería en «Ordenar por» del Renombrador.

### 6. Pendiente de comprobar
- El cursor de mano abierta no sale en las capturas; se ha revisado en el código, no con el ratón.
- Collage y Contact Sheet no guardan el orden en su preset; durante la sesión se mantiene, pero al reabrir la carpeta en esos módulos vuelve al orden por nombre si el Slideshow no tenía orden manual guardado.

## 2026-10-20 — Arrastrar desde cualquier sitio de la fila y orden manual en Collage y Contact Sheet

### 1. La petición tal como se ha entendido
Dos cosas en las listas de fotos reordenables (Slideshow, Collage y Contact Sheet):
- **Arrastrar desde cualquier sitio de la fila.** Ahora solo funciona en el hueco junto a la casilla, porque un clic de la fila (el que usa la ficha de Metadatos para elegir foto) está puesto siempre, y el de la miniatura (abre la foto en grande) también se come el arrastre.
  - El clic de selección solo se pone donde hace falta (Metadatos).
  - La foto en grande se abre con un **botón de lupa** que aparece al pasar el ratón por la fila. La miniatura deja de abrirla. Esto vale en todas las listas, también en las que no se reordenan, para que funcione igual en toda la app.
- **El orden manual se guarda también para Collage y Contact Sheet**, con un único orden por carpeta común a los tres módulos: si reordenas en Collage, el Slideshow lo ve igual. Se recupera al volver a abrir la carpeta desde cualquiera de ellos. Los proyectos que solo tenían el orden manual guardado en el Slideshow lo siguen recuperando. «Reiniciar» lo quita, como el resto de la configuración de la carpeta.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **Un clic en la miniatura abre la foto en grande y bloquea el arrastre: ¿doble clic, botón de lupa o dejarlo así?** → Botón de lupa al pasar el ratón por la fila; el resto de la fila se arrastra.
- **¿El orden manual se guarda uno por carpeta común a los tres módulos o uno por módulo?** → Uno por carpeta, común a Slideshow, Collage y Contact Sheet (como ya se comparte mientras la app está abierta).

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.7.2).
- Causa del arrastre: `FileListView` ponía `.onTapGesture` (elegir foto para la ficha de Metadatos) en todas las filas, aunque la lista no lo usara, y la miniatura tenía otro `onTapGesture` (foto en grande); los dos se comían el arrastre de `List.onMove`. Ahora el de la fila solo se pone con `selection` (`SelectOnTap`), la miniatura no tiene clic y la foto en grande se abre con un botón de lupa que solo se ve (y responde) al pasar el ratón por la fila.
- Motor: `FileOrderSettings`, sección `fileOrder` del `.caoba` (no protegida, así que «Reiniciar» la borra). Test: guardar, leer, quitar y que «Reiniciar» la borra sin tocar `renameHistory`. Pasan los 130 tests.
- `AppState` lee `fileOrder` al abrir la carpeta (enciende Manual y aplica el orden al terminar la lectura), lo guarda al arrastrar o elegir Manual, lo quita con Nombre o Fecha y apaga Manual con «Reiniciar».
- Slideshow: antes aplicaba siempre su `fileOrder`, lo que pisaría un orden hecho en Collage. Ahora manda el orden común; el del Slideshow solo se usa sin él, y si era manual pasa a ser el común (`adoptManualOrder(names:)`, que no depende de que la carpeta ya esté leída: si no, se guardaría una lista vacía).
- Comprobado con un gancho temporal en `ContentView` (ya quitado), en arranques separados sobre la misma carpeta: mover en Collage → sección `fileOrder` con ese orden → Contact Sheet y Slideshow lo recuperan con Manual. Proyecto de antes con el orden manual solo en el Slideshow → al abrirlo se crea la sección común con ese orden y Collage lo ve igual. Captura de Collage con Manual.
- Versión 3.7.2.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Shared/FileListView.swift` (gestos de la fila y de la miniatura), `CaobaApp/Sources/Model/AppState.swift`, `SlideshowDocument.swift` (carga del orden) y `CaobaCore/Sources/CaobaCore/Config/` (`CaobaConfig`, `ComposeSettings`).

### 5. Alternativas descartadas
- Doble clic para ver la foto en grande, o dejar el clic en la miniatura: descartado por el usuario.
- Un orden por módulo: descartado por el usuario; mientras la app está abierta el orden ya es uno solo para todos.

### 6. Pendiente de comprobar
- El arrastre con el ratón de verdad: no se puede simular desde aquí sin permiso de Accesibilidad. Se ha quitado lo que lo bloqueaba (comprobado en el código); falta que el usuario lo pruebe.
- La lupa aparece al pasar el ratón: no sale en las capturas.
- Confirmado por el usuario («correcto»): el arrastre funciona desde cualquier sitio de la fila.

## 2026-10-20 — Ficheros del proyecto que ya no están en su sitio

### 1. La petición tal como se ha entendido
Al abrir un Slideshow guardado, los ficheros de fuera de la carpeta que recuerda el proyecto (**pistas de audio, imagen de portada, de créditos y PNG de marca de agua**) pueden no estar ya donde estaban. Hoy se descartan sin avisar y se pierden sus ajustes. En su lugar:
- **Se conservan con todos sus ajustes**: inicio en el vídeo, Desde y Hasta de una pista; duración y transición de la portada y los créditos; posición, tamaño y opacidad de la marca. También se siguen guardando en el proyecto mientras falten.
- **Se marcan:**
  - En el timeline, el bloque de la pista o la tarjeta de portada o créditos sale en rojo y rayado, con un aviso y el nombre del fichero. Una pista que falta ocupa desde su inicio hasta su Hasta, o hasta el final del vídeo si no tiene Hasta, porque no se sabe lo que dura.
  - En su editor, «No se encuentra: <ruta>» y un botón **«Localizar…»**.
  - La marca de agua, igual en su bloque de «Portada y texto».
- **«Localizar…»** abre el selector de ficheros para elegir el nuevo sitio (puede tener otro nombre) y cambia solo la ruta, sin tocar el resto de los ajustes. Después **busca en esa misma carpeta los demás ficheros que falten con el mismo nombre**, los recoloca solos y avisa de cuántos ha encontrado.
- **Al pulsar Generar vídeo o Vista previa con ficheros sin encontrar**, avisa: «Faltan N ficheros: se generará sin ellos», con «Generar igualmente» o «Cancelar». Si se genera, esos ficheros simplemente no entran.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Solo las pistas de audio o también el resto de ficheros externos (portada, créditos, marca de agua)?** → Todos: pistas, imagen de portada, de créditos y PNG de marca de agua.
- **Con ficheros sin encontrar, al pulsar Generar vídeo o Vista previa: ¿avisa y deja seguir, no deja generar o sigue sin avisar?** → Avisa («Faltan N ficheros: se generará sin ellos») con «Generar igualmente» o «Cancelar».
- **Al localizar un fichero en otra carpeta, ¿se buscan ahí los demás que faltan?** → Sí: los que tengan el mismo nombre se recolocan solos y se avisa de cuántos.

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.8.0).
- Carga del preset: pistas, portada, créditos y marca se cargan aunque el fichero no exista (antes se descartaban y se perdían sus ajustes) y se siguen guardando tal cual.
- `SlideshowDocument`: `isMissing(_:)`, `missingFiles`, `available(_:)` (el fichero si está) y `relocate(_:to:)`. Lo que falta no entra en el vídeo (audio, portada, créditos, marca) ni en el análisis de ritmo. `timelineDuration(of:)`: una pista que falta (o aún sin leer) se dibuja hasta su Hasta o, sin él, lo que dure el vídeo desde su Desde.
- Interfaz: `MissingStripes` (rayado rojo) en el bloque de la pista y en la tarjeta de portada o créditos; `MissingFileNotice` («No se encuentra el fichero», ruta y «Localizar…», que abre el selector en la carpeta antigua con el nombre puesto) en los editores de Pista y Portada/Créditos y en el bloque de la marca; ⚠︎ y nombre en rojo en la fila de portada/créditos de «Portada y texto». La Preescucha no sale mientras la pista falte (no hay duración).
- Barra de acciones: «Vista previa» y «Generar vídeo» piden confirmación si faltan ficheros, con la lista de nombres.
- Comprobado: proyecto con dos pistas, portada y marca en una carpeta externa que luego se mueve. Capturas del timeline, del editor de pista (oscuro) y de «Portada y texto» (claro) con las marcas; el `.caoba` sigue con los cuatro ficheros. Gancho temporal (ya quitado): al recolocar solo la primera pista se encuentran los otros 3, se conservan Desde, Hasta, inicio, tamaño y opacidad, y el vídeo suena desde el Desde (1000 Hz con el tono de prueba). Con todo sin encontrar, el vídeo se genera (25 s, sin audio ni portada) sin fallar.
- Versión 3.8.0.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Model/SlideshowDocument.swift` (carga y guardado del preset, `makeSpec`, montaje de fotos, banda sonora del timeline, ritmo), `SlideshowInspector.swift`, `SlideshowTimelineView.swift` (`TrackBlock`, tarjetas), `SlideshowView.swift` (`SlideshowActionBar`) y `Theme.swift`.

### 5. Alternativas descartadas
- Solo las pistas: descartado por el usuario.
- No dejar generar hasta resolverlos, o generar sin avisar: descartado por el usuario.
- Localizar uno a uno sin buscar el resto: descartado por el usuario.

### 6. Pendiente de comprobar
- La ventana de «Faltan N ficheros» y el aviso de «Se han encontrado N más» no salen en las capturas (ventanas aparte); se comprobó la acción, no la ventana.
- Collage y Contact Sheet tienen su propia marca de agua o logo; no se han tocado (no estaban en la petición, que era del Slideshow).

## 2026-10-20 — Sin carpeta de origen, todo deshabilitado salvo elegirla

### 1. La petición tal como se ha entendido
En los módulos que trabajan sobre una carpeta de fotos (Slideshow, Collage, Contact Sheet, Procesador, Marca de agua, Metadatos y Renombrador), mientras no haya carpeta elegida:
- **Todo el módulo y la barra de destino de abajo se ven apagados y no responden**: presets, opciones, listas, destino y botones de acción.
- **Solo quedan activas la barra de carpeta** (Elegir carpeta…, Recientes y arrastrar una carpeta encima) **y la barra lateral** para cambiar de módulo.
- **La barra de carpeta se resalta** con el borde rojo de la app y el texto «Empieza eligiendo o arrastrando una carpeta de fotos».
- En cuanto se elige carpeta, todo vuelve a la normalidad. Código QR y Shutter Count no usan carpeta y no cambian.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **Además de deshabilitar el resto, ¿se resalta la barra de carpeta?** → Sí: borde rojo de la app y el texto «Empieza eligiendo o arrastrando una carpeta de fotos»; el resto de la pantalla, apagado y sin responder.
- **¿Qué se queda activo sin carpeta, además de la barra de carpeta y la lateral?** → Nada más: presets, opciones, destino y botones de acción, todo apagado hasta elegir carpeta.

### 4. Decisiones
- Plan aprobado («si»), con release y publicación (versión 3.8.1).
- Un solo sitio: `ContentView` calcula «falta la carpeta» (`usesSourceFolder` y sin `sourceFolder`) y pone `.disabled` y opacidad 0,45 al módulo y a la barra de destino. No hace falta tocar cada módulo.
- `caobaDropPanel(isTargeted:highlighted:)`: con `highlighted`, borde rojo de 2 puntos sin estar arrastrando. `SourceFolderBar` lo usa sin carpeta, con el texto en rojo «Empieza eligiendo o arrastrando una carpeta de fotos».
- Comprobado con capturas sin carpeta de Collage (oscuro y claro), Slideshow, Procesador y Metadatos; Código QR sin cambios; y Collage con carpeta, de vuelta a la normalidad.
- Versión 3.8.1.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/ContentView.swift`, `CaobaApp/Sources/Views/Shared/SourceFolderBar.swift`, `Theme.swift` y `CaobaApp/Sources/Model/Module.swift` (`usesSourceFolder`).

### 5. Alternativas descartadas
- Solo deshabilitar, sin resaltar la barra de carpeta: descartado por el usuario.
- Dejar activos los presets sin carpeta: descartado por el usuario.

### 6. Pendiente de comprobar
- Los botones principales en rojo («Generar vídeo», «Escribir metadatos») siguen viéndose algo vivos aunque estén apagados, por su color de fondo; no responden.

## 2026-10-20 — Confirmación antes de «Reiniciar»

### 1. La petición tal como se ha entendido
*(sin preguntas: el código dice qué se borra)* El botón «Reiniciar» de la barra de carpeta borra sin preguntar lo guardado para la carpeta en su `.caoba`. Pasa a pedir confirmación con un mensaje que explique qué hace:
- **Título:** «¿Reiniciar la configuración de esta carpeta?».
- **Qué se borra:** todo el montaje del Slideshow (orden y selección de fotos, collages, encuadres, tarjetas de texto, pies, portada y créditos, música, marca de agua y ajustes del vídeo), los ajustes de «Componer» del Collage y el orden manual de las fotos.
- **Qué no se toca:** las fotos de la carpeta, los presets guardados de cada módulo y el historial del Renombrador (se puede seguir deshaciendo).
- **Botones:** «Reiniciar» (en rojo, porque no se puede deshacer) y «Cancelar».
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
Ninguna.

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.8.2).
- `SourceFolderBar`: «Reiniciar» abre un `confirmationDialog` («Reiniciar» con `role: .destructive` y «Cancelar»); solo al confirmar se llama a `resetFolderConfig()`, que no cambia. Comprobado en el código que es el único sitio que la llama.
- El mensaje sale de lo que de verdad borra `CaobaConfig.resetSettings`: las secciones `slideshow`, `collage` y `fileOrder`; conserva `renameHistory`. Los presets de cada módulo no van en el `.caoba` de la carpeta, así que no se tocan.
- Traducciones al inglés del título y el mensaje. Corregida de paso en `documentacion.md` la lista de secciones del `.caoba` (decía solo `slideshow` y `renameHistory`).
- Versión 3.8.2.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Shared/SourceFolderBar.swift`, `AppState.resetFolderConfig`, `CaobaCore/Sources/CaobaCore/Config/CaobaConfig.swift` (`resetSettings`, `protectedSections`) y las secciones que escribe la app.

### 5. Alternativas descartadas
Ninguna.

### 6. Pendiente de comprobar
- La ventana de confirmación no sale en las capturas (ventana aparte); se comprobó en el código.

## 2026-10-20 — Landing: capturas nuevas y novedades

### 1. La petición tal como se ha entendido
El usuario ha cambiado las capturas de `assets/screenshots/` (mismos nombres, así que la página ya las usa). Falta contar en `index.html` lo que ha entrado desde la última vez que se tocó la landing (3.3.3), integrado en cada módulo y en «Por qué CAOBA», en español y en inglés y sin hablar de versiones:
- **Slideshow:**
  - Tarjetas de texto en cualquier punto del timeline, a pantalla propia o sobre la foto siguiente, cada una con su letra, posición, realce y animación de entrada y salida, y «Aplicar estilo a todas».
  - Pies de foto con patrón ({nombre}, {fecha}, {camara}…).
  - Editor de cada elemento al pulsarlo en el timeline.
  - Preescucha del tramo de cada pista.
  - Ficheros movidos (música, portada, créditos, marca) que se marcan y se localizan sin perder ajustes.
  - El vídeo guarda tu autor y una descripción.
- **Introducción de «Lo que hace»:** las fotos se ordenan arrastrando, y ese orden es el mismo en Slideshow, Collage y Contact Sheet.
- **Metadatos:** «Usar mi autor», con el autor puesto en Ajustes.
- **«Por qué CAOBA»:** en «Pensada para no perder nada», que «Reiniciar» avisa antes y que los ficheros movidos se recuperan; en «Rápida y ligera», que se actualiza desde la propia app.
- **Pie de la captura grande:** que diga lo que se ve ahora (un título, collages y dos pistas de música en el timeline).
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Cómo se incluyen las novedades: dentro de cada módulo, una sección «Novedades» además, o solo la sección?** → Dentro de cada módulo (sobre todo Slideshow) y en «Por qué CAOBA», como funciones de la app y sin hablar de versiones.

### 4. Decisiones
- Plan aprobado («si»), con commit y push a `main` (que publica la landing en GitHub Pages); sin versión de la app.
- `index.html`, en español e inglés (79 textos de cada idioma, HTML bien formado):
  - Slideshow: viñeta nueva de títulos y textos (con estilo para todos y pies con patrón); la de Ken Burns pasa a «un clic abre su editor»; la de música suma la preescucha; viñeta nueva de ficheros movidos y autor del vídeo.
  - Introducción de «Lo que hace»: ordenar arrastrando, con el mismo orden en Slideshow, Collage y Contact Sheet.
  - Metadatos: autor de Ajustes con un clic.
  - «Por qué CAOBA»: «Reiniciar» avisa y los ficheros movidos se recuperan; se actualiza desde la propia app.
  - Pie y `alt` de la captura grande: un título, collages y dos pistas.
- Las capturas nuevas del usuario (mismos nombres, PNG y WebP, también `og`) entran en el mismo commit.
- Comprobado con una captura de la página hecha con WebKit (programa temporal, sin abrir el navegador): la tarjeta del Slideshow crece y deja algo de hueco bajo el texto del Collage, sin descuadrar nada; los recortes de las capturas nuevas encajan.
- Sin versión de la app: la landing se publica con el push a `main` (GitHub Pages).

### 3. Fuentes analizadas
- `index.html` (secciones Slideshow, «Lo que hace», Metadatos, «Por qué CAOBA» y pie de la captura grande) y `CHANGELOG.md` de la 3.3.0 a la 3.8.2.

### 5. Alternativas descartadas
- Sección «Novedades» aparte (con o sin actualizar los módulos): descartado por el usuario; la landing describe lo que hace la app, no su historial.

### 6. Pendiente de comprobar
- Cómo se ve en móvil (no se ha capturado a ese ancho).

## 2026-10-20 — Revisión: capturas de otras apps de collage (`collages/`)

### 1. La petición tal como se ha entendido
*(revisión, sin cambios de código)* Revisar las 46 capturas de `collages/` (tres apps de collage de iPhone) y hacer la lista de los diseños que no tiene CAOBA y lo que costaría añadir cada uno.

### 2. Preguntas y respuestas
- **¿Qué se hace con la revisión: lista de lo que falta, propuesta de qué añadir u otra cosa?** → La lista de lo que falta y lo que costaría.

### 3. Fuentes analizadas
- Capturas `collages/IMG_1057`–`IMG_1102`.
- `CaobaCore/Sources/CaobaCore/Collage/templates.json` (570 plantillas: 1–9 fotos, 84 superpuestas, 10 proporciones; tiras solo hasta 4 bandas; 9 fotos solo `grid_3x3`), `CollageTemplate.swift` (la celda es un rectángulo x, y, w, h), `CollageRenderer.swift` y los sitios que dibujan plantillas (`TemplateViews`, `CollageResultView`, editor de secuencia, timeline e inspector del Slideshow, `CollageSlideshow`).

### 4. Decisiones
- Lista entregada en el chat, en tres niveles de coste: solo catálogo (añadir plantillas al JSON), cambio pequeño del motor (círculo o elipse, giro, color de fondo) y cambio grande (polígonos y diagonales, curvas, formas, carrusel troceado, stickers).

### 5. Alternativas descartadas
Ninguna.

### 6. Pendiente de comprobar
- Qué se hace con la lista (el usuario decide).
- Aclaración del usuario: IMG_1073–IMG_1079 son carruseles para Instagram (N fotos que se suben juntas). Le gusta que las fotos de fondo ocupen más de una diapositiva y sigan en la siguiente. Visto en las capturas: un lienzo ancho con cortes marcados (3–6 diapositivas verticales), fotos de fondo que cruzan cortes y fotos encima con margen, algunas también a caballo de un corte. En CAOBA encajaría como plantillas superpuestas muy anchas, más proporciones de carrusel, guías de corte, exportación troceada en N JPG numerados y saber en «Componer» qué fotos van de fondo. Sin cambiar la forma de las celdas: coste medio-alto.
- El usuario descarta de la lista: bordes en onda o zigzag, formas (corazones, flores, puzle, nubes) y stickers y texto libre sobre el collage. Quedan: grupo 1 (tiras de 5–9 bandas, rejillas de 7–9 fotos, columna de tiras + foto grande, escalonadas, más superpuestas), grupo 2 (celda redonda u ovalada, fotos giradas, fondo de cualquier color) y del grupo 3 los cortes en diagonal y polígonos y el carrusel panorámico.
- Aclaración del usuario sobre la celda redonda: solo interesan las plantillas que **combinan un círculo con celdas de otro tipo** (por ejemplo, un círculo encima de una rejilla rectangular). Las ovaladas, no.
- Y el collage de un solo círculo también se queda. Celda redonda: plantillas de un solo círculo y plantillas que mezclan un círculo con celdas rectangulares; ovaladas, no.

## 2026-10-20 — Collage: plantillas nuevas (grupo de coste bajo)

### 1. La petición tal como se ha entendido
Se añaden al catálogo de plantillas (`templates.json`) los diseños del grupo de coste bajo de la revisión de `collages/`. Todos son rectángulos, así que no se toca el motor:
- **Tiras** de 5, 6, 7, 8 y 9 bandas, verticales y horizontales.
- **Rejillas de 7, 8 y 9 fotos** con celdas de varios tamaños (hoy 9 fotos solo tiene la 3×3).
- **Columna de 4 a 6 tiras finas junto a una foto grande**.
- **Celdas escalonadas** (filas o columnas desplazadas, tipo ladrillo).
- **Más variantes superpuestas** con marco (tarjetas sobre un fondo).

Cada diseño en 16:9, 9:16, 3:2, 2:3, 4:5, 5:4 y 1:1, salvo donde las celdas quedarían demasiado finas. Antes de añadir nada, el usuario ve una **hoja de muestras** con todos los diseños propuestos dibujados y elige cuáles entran. Los que entren aparecen solos en Collage, en el Slideshow, en Componer (que ya admite grupos de 7 a 9 fotos) y en los filtros por número de fotos y proporción.
Confirmada por el usuario («ok»).

### 2. Preguntas y respuestas
- **¿En qué proporciones se crea cada diseño nuevo?** → Las 6 principales (16:9, 9:16, 3:2, 2:3, 4:5, 5:4) y 1:1, como el resto del catálogo, salvo donde no tenga sentido (por ejemplo, tiras demasiado finas).
- **¿Se aprueban los diseños antes de entrar en el catálogo?** → Sí: hoja de muestras con todos los propuestos dibujados; el usuario elige cuáles entran.

### 4. Decisiones
- Plan aprobado («si»), con release y publicación (versión 3.9.0).
- Diseños generados con un script temporal (fuera del repo): 36 diseños en las 7 proporciones, descartando las variantes con celdas de menos del 8 % del lado o 8 veces más largas que anchas y las que ya existían en el catálogo. En 9:16, 4:5 y 2:3, «tiras + grande» pasa a foto grande arriba o abajo con las tiras al lado contrario. Identificadores y nombres en el estilo del catálogo (`16_9_strips_v9`, «Tiras 9 verticales 16:9»).
- Hoja de muestras HTML con cada diseño numerado y dibujado en sus proporciones; aprobados todos («todas ok»). Corregido antes de enseñarla: las superpuestas se dibujaban sin margen ni sombra.
- `templates.json`: 570 + 220 = 790 (112 superpuestas). Cada nueva va tras la última de su mismo número de fotos. Se mantiene el formato compacto en una sola línea (comprobado: reescribir el original daba los mismos bytes).
- Test `CollageTemplatesTests.catalog` actualizado (790 y 112) y ampliado: sin identificadores repetidos, tantas celdas como fotos, al menos 40 plantillas de 7, 8 y 9 fotos. Pasan los 130 tests.
- Comprobado: 10 plantillas nuevas dibujadas con el motor real (tiras, rejillas, ladrillo, escalera y superpuestas con marco y sombra) y captura del selector de Collage con «Fotos: 9». Nueva opción de prueba `collage.photos`.
- Número de plantillas actualizado en `documentacion.md`, `README.md` y la landing (la landing se publica con el push).
- Versión 3.9.0.

### 3. Fuentes analizadas
- `CaobaCore/Sources/CaobaCore/Collage/templates.json`, `CollageTemplate.swift`, `ContentComposer.swift` (forma grupos según las plantillas que haya, sin tope propio de tamaño), `CaobaCore/Tests/CaobaCoreTests/CollageTests.swift` y `CollageView.swift`.

### 5. Alternativas descartadas
- Solo 6 proporciones, o solo 1:1 y 4:5: descartado por el usuario.
- Añadirlas sin revisar: descartado por el usuario.

### 6. Pendiente de comprobar
- Con 9 fotos por grupo, «Componer según el contenido» reparte las fotos con el método rápido (a partir de 6 fotos no prueba todas las combinaciones); no se ha medido cuánto tarda con carpetas grandes.
- La carpeta `collages/` (capturas de otras apps, solo de referencia) se ignora en git a petición del usuario, para no publicarla; el script de release exige el árbol limpio.

## 2026-10-20 — Fondo de cualquier color (grupo de coste medio, 1 de 3)

*(El grupo de coste medio se hace en tres peticiones seguidas, a elección del usuario: fondo de color, celda redonda y fotos giradas.)*

### 1. La petición tal como se ha entendido
En **Collage**, en los **collages del Slideshow** (pestaña Vídeo, modo collages) y en **Contact Sheet**, el selector de fondo pasa a ofrecer **Blanco, Negro, Gris y «Personalizado»**:
- Con «Personalizado», al lado aparece el selector de color de macOS, sin transparencia.
- El color del texto (título, nombres de archivo, numeración) y el del borde se eligen solos según lo claro u oscuro que sea el fondo, como hoy con los tres de siempre.
- El color se guarda donde ya se guarda el fondo: presets de Collage y Contact Sheet y proyecto del Slideshow. Los presets y proyectos antiguos se siguen leyendo igual.
- Las tarjetas de texto del Slideshow siguen con Negro, Blanco y Gris.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Las tres cosas del grupo una a una o juntas?** → Una a una, cada una con su versión: primero el fondo de color, luego la celda redonda y por último las fotos giradas.
- **¿Dónde se elige el color libre: Collage, collages del Slideshow y Contact Sheet; también tarjetas de texto; o solo Collage y Slideshow?** → Collage, collages del Slideshow y Contact Sheet. Las tarjetas de texto siguen con Negro, Blanco y Gris.
- **¿Cómo se elige: Blanco/Negro/Gris + «Personalizado», o solo un selector de color?** → Se quedan Blanco, Negro y Gris y se añade «Personalizado», con el selector de color de macOS al lado. Texto y borde se ajustan solos al color (claros sobre fondo oscuro, oscuros sobre claro).

### 4. Decisiones
- Plan aprobado («si»), con release y publicación (versión 3.9.1). Contact Sheet no tiene presets: su color dura lo que el resto de sus ajustes (la sesión).
- Motor: `CanvasColor` (`.preset(CanvasBackground)` o `.custom(RGBColor)`), con `fill`, `text`, `border`, `isDark` (luminancia relativa < 0,5) y `rawValue` («white» o «#RRGGBB»); se codifica como una cadena, así los presets de Collage (`CollageSettings.background`) y los proyectos del Slideshow (`collage.bgColor`) antiguos se leen igual. `CollageOptions` y `ContactSheetOptions` pasan a `CanvasColor`; las tarjetas de texto siguen con `CanvasBackground`. `RGBColor` pasa a `Hashable`.
- Fallo encontrado al probar: el color propio salía más claro (0,5 daba 145 en vez de 128) porque `CGColor(red:green:blue:)` es RGB genérico y se convierte a sRGB al dibujar; el selector de macOS trabaja en sRGB. Se crea con `CGColor(srgbRed:…)`. El «Gris» de siempre tiene el mismo efecto (sale 146) y no se ha tocado para no cambiar los collages existentes.
- App: `BackgroundPicker` (desplegable + `ColorPicker` sin transparencia; al pasar a «Personalizado» parte del color que hubiera) en Collage, Contact Sheet y la pestaña Vídeo del Slideshow en modo collages.
- Tests nuevos (suite `CanvasColor`): leer y guardar «white» y «#336699», rechazar valores no válidos, contraste del texto, y collage y hoja de contacto con fondo `#008080` que sale tal cual (±1). Pasan los 133 tests.
- Comprobado en la app: proyecto del Slideshow con `#1E3A5F`; la pestaña Vídeo enseña «Personalizado» con el color, el proyecto lo conserva y el vídeo generado tiene el fondo (29, 57, 95), dentro del redondeo del vídeo.
- Versión 3.9.1.

### 3. Fuentes analizadas
- `CaobaCore/Sources/CaobaCore/Drawing/Drawing.swift` (`CanvasBackground`), `CollageRenderer.swift`, `ContactSheetRenderer.swift`, `QR/QRGenerator.swift` (`RGBColor`), `CaobaApp/Sources/Model/ModulePresets.swift`, `SlideshowDocument.swift`, `CollageView.swift`, `ContactSheetView.swift` y `SlideshowInspector.swift`.

### 5. Alternativas descartadas
- Solo el selector de color (sin Blanco, Negro y Gris): descartado por el usuario.
- Color libre también en las tarjetas de texto: descartado por el usuario.
- Corregir de paso el «Gris» a sRGB: cambiaría los collages ya hechos; no estaba en la petición.

### 6. Pendiente de comprobar
- Contact Sheet no tiene presets: su color dura lo que el resto de sus ajustes (la sesión).
- El selector de color y el desplegable de Collage y Contact Sheet se han revisado en el código; la captura es de la pestaña Vídeo del Slideshow.

## 2026-10-20 — Celda redonda (grupo de coste medio, 2 de 3)

### 1. La petición tal como se ha entendido
Las plantillas de collage pueden tener **celdas redondas**:
- **Plantilla de un solo círculo:** una foto recortada en redondo sobre el fondo.
- **Círculo encima de una rejilla de rectángulos** (en el centro o en otra posición), tapando parte de las fotos de debajo, con un **aro del color del fondo** alrededor para separarlo. El aro sigue la «Separación» del collage.
- **Círculo perfecto** en cualquier proporción del collage. Nada de óvalos.
- Las redondas son un **tipo propio, «Redondas»**, que sale en **Collage y en el Slideshow** (no como las superpuestas, que solo salen en el Slideshow), con su opción en el filtro de tipo.
- En todos los sitios que dibujan plantillas (selector, resultado, editor de encuadre, timeline, collages del vídeo), la foto del círculo se recorta en redondo y su encuadre se sigue arrastrando igual.
- **Antes de añadir nada,** el usuario ve una hoja de muestras con los diseños propuestos y elige cuáles entran.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Cómo es el círculo combinado con rectángulos: encima con aro, en su propio hueco o los dos?** → Encima de la rejilla (por ejemplo, en el centro de una 2×2), tapando parte de las fotos, con un aro del color del fondo alrededor.
- **Las superpuestas solo salen en el Slideshow: ¿dónde salen las redondas?** → En Collage y en el Slideshow, como un tipo propio («Redondas») con su filtro, aunque el círculo vaya encima de otras fotos.
- **¿Hoja de muestras antes de añadir los diseños redondos?** → Sí: unos 10–15 diseños dibujados en sus proporciones; el usuario elige.

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.10.0).
- Modelo: `CollageCell.shape` opcional (`circle`), `isCircle`, `CollageTemplate.isRound`, `TemplateType.round` y `CollageTemplates.type(of:)`. `filter` saca las redondas aunque no se pidan superpuestas (van en Collage) y `.basic` ya no las incluye. Las 860 plantillas se leen; las antiguas no llevan `shape`.
- Motor: el círculo va en el cuadrado centrado dentro de su celda (perfecto aunque el título cambie el alto), con un aro del color del fondo (`ringWidth`: la separación, mínimo 4 px o 0,6 % del lado menor) y la foto recortada en elipse. Se dibuja el último (en el catálogo, la celda redonda va al final).
- App: `TemplateView` recorta en círculo con aro (`ringColor`, por defecto el fondo de los controles); el selector «Tipo» sale siempre (Básicas, Superpuestas solo en el Slideshow, Redondas), también en «Aleatorias» de Collage (`typeFilter`). Arreglado el filtro de «Añadir collage» del Slideshow, que comparaba solo superpuestas sí o no. Nueva prueba `collage.type`.
- Diseños: 10 diseños × 7 proporciones = 70, propuestos con un script temporal y enseñados en una hoja de muestras dibujada con el motor real (esta vez no con un dibujo aproximado). Aprobados todos («ok»). En vertical, los diseños de columnas pasan a filas.
- Tests: suite «Collage redondo» (el centro del círculo es la foto del círculo, la esquina de su cuadro la de debajo y justo fuera el aro blanco) y en `CollageTemplatesTests`: las antiguas sin forma, el círculo cuadrado en píxeles (±2) en las 70 y el último de su plantilla, y las cuentas (860; 70 redondas). Pasan los 135 tests.
- Comprobado en la app: selector de Collage con «Redondas», editor de un collage redondo del Slideshow (círculo con aro en el editor y en el timeline) y vídeo generado con la foto central en redondo.
- Número de plantillas actualizado en `documentacion.md`, `README.md` y la landing.
- Versión 3.10.0.

### 3. Fuentes analizadas
- `CaobaCore/Sources/CaobaCore/Collage/CollageTemplate.swift`, `CollageRenderer.swift` (`cellRect`, dibujo de celdas), `Drawing.swift`, `templates.json`; `CaobaApp/Sources/Views/Shared/TemplateViews.swift` (`TemplateView`, `TemplateFilters`), `CollageView.swift`, `CollageSequenceEditor.swift`, `SlideshowView.swift` (hoja «Añadir collage»).

### 5. Alternativas descartadas
- Círculo en su propio hueco (sin tapar nada), o los dos tipos: descartado por el usuario.
- Redondas solo en el Slideshow, como las superpuestas: descartado por el usuario.
- Óvalos: descartados por el usuario.

### 6. Pendiente de comprobar
- En el selector y el editor, el aro usa el color de fondo de los controles (no el del collage); en el resultado y el vídeo usa el del fondo del collage. Con fondos de collage muy distintos al de la ventana, el aro del editor no coincide con el final.

## 2026-10-21 — Fotos giradas (grupo de coste medio, 3 de 3)

### 1. La petición tal como se ha entendido
Las plantillas de collage podrán tener **fotos giradas**, en dos estilos:
- **Tarjetas:** fotos sueltas con marco blanco y sombra, algo giradas (de unos 3 a 12 grados) y montadas unas sobre otras sobre el fondo, como fotos impresas.
- **Rejilla girada:** celdas de una rejilla normal, sin marco, cada una algo girada, dejando huecos del color del fondo.

Además:
- Serán un **tipo propio, «Giradas»**, en el filtro «Tipo», que sale **en Collage y en el Slideshow** (también las de marco y sombra).
- **En el editor de encuadre**, la celda se ve girada como en el resultado, y al arrastrar la foto se mueve en la dirección de la propia foto. Lo mismo en el selector, el timeline y el resultado, y en el vídeo la foto sale girada igual.
- **Antes de añadir nada,** el usuario ve una hoja de muestras dibujada con el motor real y elige cuáles entran.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Qué estilo: tarjetas con marco y sombra, rejilla con celdas giradas sin marco o las dos?** → Las dos.
- **¿Dónde salen: Collage y Slideshow como tipo «Giradas», o como las superpuestas?** → Tipo propio «Giradas» en el filtro «Tipo», en Collage y en el Slideshow (también las de marco y sombra).
- **En el editor de encuadre, ¿la foto girada se arrastra siguiendo la foto o se ve recta?** → Se ve girada, como en el resultado, y arrastrar la mueve en la dirección de la propia foto.
- **¿Hoja de muestras antes de añadirlas?** → Sí, dibujada con el motor real: unos 10–12 diseños en sus proporciones; el usuario elige.

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.11.0).
- Modelo: `CollageCell.rotation` (grados) y `angle`; `CollageTemplate.isRotated`; `TemplateType.rotated`, que manda en `type(of:)`; `filter` saca las giradas siempre, aunque sean `overlap`. El estilo lo decide `overlap`: tarjetas con marco y sombra o rejilla girada sin marco.
- Motor: el contexto se gira alrededor del centro de la celda antes de dibujarla (marco, sombra y foto); el encuadre se calcula sobre la celda sin girar.
- App: `TemplateView` aplica `rotationEffect`. El arrastre del encuadre se mide en coordenadas de la ventana y se gira al revés que la celda (`CellPhotoView(rotation:)`), en vez de fiarse de cómo pasa SwiftUI los gestos por un `rotationEffect`. Filtro «Tipo» con «Giradas».
- Diseños: 11 × 7 = 77 (49 tarjetas, 28 rejilla girada), propuestos con un script temporal que encoge cada diseño lo justo para que ninguna celda girada se salga del lienzo, y enseñados en una hoja dibujada con el motor. Aprobados todos («todo»).
- Tests: suite «Collage girado» (centro con la foto, hueco del giro con el fondo, y un punto que solo cae dentro si el giro es a la derecha) y en `CollageTemplatesTests`: antiguas sin giro, ninguna celda girada fuera del lienzo y cuentas (937; 77 giradas; 161 con marco). Corregido el test que suponía que sin superpuestas no salía ninguna plantilla con marco. Pasan los 137 tests.
- Comprobado en la app: selector de Collage con «Giradas», editor del Slideshow con tarjetas giradas (también en el timeline) y vídeo generado con las tarjetas giradas.
- Número de plantillas actualizado en `documentacion.md`, `README.md` y la landing.
- Versión 3.11.0. Con esto se cierra el grupo de coste medio.

### 3. Fuentes analizadas
- `CaobaCore/Sources/CaobaCore/Collage/CollageTemplate.swift`, `CollageRenderer.swift` (`drawFramedPhoto`, dibujo de celdas), `templates.json` («Disperso» y «Pila», rectos); `CaobaApp/Sources/Views/Shared/TemplateViews.swift` (`TemplateView`, `CellPhotoView`, `TemplateFilters`).

### 5. Alternativas descartadas
- Solo tarjetas o solo rejilla girada: el usuario quiso las dos.
- Giradas como las superpuestas (solo en el Slideshow): descartado por el usuario.
- Celdas rectas en el editor y giro solo en el resultado: descartado por el usuario.

### 6. Pendiente de comprobar
- El arrastre del encuadre en una celda girada con el ratón de verdad (no se puede simular desde aquí); la cuenta del giro se revisó en el código.
- La sombra de las tarjetas gira con la tarjeta (en una foto real la sombra iría siempre hacia el mismo lado); con giros pequeños apenas se nota.

## 2026-10-21 — Carrusel de Instagram

### 1. La petición tal como se ha entendido
Una forma nueva de hacer collages para **publicaciones en carrusel de Instagram**: un collage muy ancho que se corta en N diapositivas y se sube junto.
- **Dónde:** dentro de **Collage**, como tercera opción de «Plantillas» (Secuencia, Aleatorias, **Carrusel**). Reutiliza la lista de fotos, el editor de encuadre, el fondo (también el personalizado), la separación, las esquinas, la sombra y la salida.
- **Formato de diapositiva,** a elegir: **4:5** (1080×1350), **1:1** (1080×1080) o **3:4** (1080×1440).
- **Montaje:** el carrusel se forma **encadenando tramos** de un catálogo propio. Cada tramo ocupa 1, 2 o 3 diapositivas y puede tener **fotos de fondo que cruzan los cortes** y fotos encima, alguna también a caballo de un corte. Los tramos se añaden, se cambian, se quitan y se reordenan, hasta **10 diapositivas** (el máximo de Instagram). Además, **«Componer»** lo monta solo con las fotos marcadas.
- **Vista:** la tira completa con las **líneas de corte** marcadas y el número de cada diapositiva; el encuadre de cada foto se arrastra como en las demás plantillas.
- **Exportar:** una carpeta con **una imagen por diapositiva** numerada en el orden de subida (01.jpg, 02.jpg…) y además **la panorámica completa**.
- **Antes de añadir los tramos,** el usuario ve una **hoja de muestras** dibujada con el motor, con los cortes marcados, y elige cuáles entran.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Con cuál de los dos de coste alto se empieza: carrusel o diagonales y polígonos?** → Carrusel de Instagram.
- **¿Dónde va: dentro de Collage o como módulo nuevo?** → Dentro de Collage, como tercera opción de «Plantillas» (Secuencia, Aleatorias, Carrusel), reutilizando lista de fotos, editor de encuadre, fondo, separación y salida.
- **¿Formato de cada diapositiva?** → A elegir entre 4:5 (1080×1350), 1:1 (1080×1080) y 3:4 (1080×1440).
- **¿Cómo se monta: encadenando tramos o con plantillas completas cerradas?** → Encadenando tramos de un catálogo de diseños de carrusel (de 1 a 3 diapositivas de ancho, con fotos de fondo que cruzan los cortes y fotos encima) hasta 10 diapositivas, y «Componer» para que lo monte solo con las fotos marcadas.
- **¿Qué se exporta?** → Una carpeta con una imagen por diapositiva numerada en el orden de subida (01.jpg, 02.jpg…) y además la panorámica completa.
- **¿Hoja de muestras de los tramos antes de añadirlos?** → Sí, dibujada con el motor, con las líneas de corte marcadas; el usuario elige.
- Tramos de carrusel: 15 primeros aprobados («esas estan bien»); el usuario pidió además diseños como los de IMG_1073–1078 y franjas verticales. Se propusieron 11 más (16–26, fotos encima sin marco como en las capturas); descartados el 22 y el 23 («se pueden generar como diapositivas sueltas»: las franjas caen justo en los cortes). Catálogo final: 24 tramos × 3 formatos.
- Petición añadida a mitad de trabajo: más combinaciones de franjas y bloques de al menos 4 o 5 diapositivas, incluidas franjas horizontales que ocupen todo el ancho de la diapositiva. Se proponen 6 tramos más (27–32) en otra hoja.

### 4. Decisiones
- Plan aprobado («dale»), todo seguido; con release y publicación (versión 3.12.0). Tramos 25–30 aprobados («todo ok»): catálogo final de 30 tramos × 3 formatos.
- Motor (`Collage/Carousel.swift`): `CarouselFormat`, `CarouselTemplates` (catálogo `carousel_templates.json` sin formato, ofrecido en los tres; ids `carousel_<formato>_<id>`, fuera de los selectores de collage pero encontrables con `CollageTemplates.template(id:)`), `Carousel.combine`, `renderPanorama`, `slices`, `limited` y `generate` (subcarpeta `carrusel`, `carrusel_2`…; `01…NN.jpg` y `panoramica.jpg`). Nuevos `CollageCell.framed` (marco por celda, para mezclar fondo sin marco y fotos encima con marco) y `CollageTemplate.slides`.
- Cada tramo es una plantilla normal: se reutilizan la secuencia (`SequenceItem`), Componer (`CollageRenderer.group` y `ContentComposition`, recortados a 10 diapositivas) y el motor de dibujo. La panorámica se dibuja entera y se corta, así las fotos que cruzan un corte siguen sin salto.
- App: `CollageMode` (secuencia, aleatorias, carrusel) y `CarouselEditor`. Ajustes del carrusel guardados por carpeta en `CollageFolderSettings.carousel` (`CarouselSettings`); la secuencia no se guarda, como la del Collage.
- Fallo encontrado al probar: «Resultado» salía desplazado respecto a los cortes por el margen y la sombra de `CollageResultView`; nuevo parámetro `framed` (a sangre en el carrusel).
- Tests nuevos (suite «Carrusel»): catálogo (30 × 3, celdas dentro, ids encontrables y separados de las plantillas de collage), tamaños exactos en los tres formatos, continuidad de una foto al cruzar un corte (degradado), tope de 10 y escritura de `01…NN` + panorámica sin pisar una carpeta anterior. Pasan los 141 tests.
- Comprobado en la app: modo Carrusel con Componer (tira con cortes y números; «Resultado» alineado) y «Generar» de punta a punta: 8 diapositivas de 1080×1350 y panorámica de 8640×1350.
- Opciones de prueba nuevas: `collage.tab=carousel`, `carousel.compose=1`, `carousel.result=1`, `collage.run=1`.

### 3. Fuentes analizadas
- Capturas `collages/IMG_1073`–`IMG_1078`; `CaobaApp/Sources/Views/Modules/CollageView.swift`, `CollageSequenceEditor.swift`, `CollageResultView.swift`, `ContentComposition.swift`; `CaobaCore/Sources/CaobaCore/Collage/CollageRenderer.swift`, `CollageTemplate.swift`, `Config/ComposeSettings.swift`.

### 5. Alternativas descartadas
- Módulo nuevo «Carrusel»: descartado por el usuario (va dentro de Collage).
- Plantillas de carrusel completas y cerradas: descartado por el usuario (se encadenan tramos).
- Solo las diapositivas sin la panorámica: descartado por el usuario.
- Los tramos 22 y 23 (franjas que caen justo en los cortes): descartados por el usuario.
- Meter los tramos en `templates.json`: se mezclarían con las plantillas de collage en todos los selectores.

### 6. Pendiente de comprobar
- El arrastre del encuadre sobre la tira con el ratón de verdad.
- «Componer según el contenido» con tramos anchos: puntúa igual que con collages (proporción de celda y sujeto); no se ha evaluado con fotos reales.

## 2026-10-21 — Cortes en diagonal y polígonos

### 1. La petición tal como se ha entendido
Las plantillas de collage podrán tener **celdas con forma de polígono** (cada una definida por sus esquinas), en tres familias:
- **Cortes inclinados:** rejillas de 2 a 5 fotos con líneas que no son horizontales ni verticales (diagonal completa, cortes en ángulo, «Y» de tres piezas…).
- **Abanicos:** triángulos que salen de una esquina o del centro (3 a 6 fotos).
- **Figura central:** un rombo o un hexágono en el centro, con 4 o 6 piezas alrededor.

Además:
- **Separación real:** cada pieza se encoge hacia dentro, de modo que el hueco entre fotos mide lo mismo que la «Separación» en todas las direcciones y deja ver el fondo, también el de color. En los bordes del lienzo, igual que en las demás plantillas.
- Serán un **tipo propio, «Diagonales»**, en el filtro «Tipo», en **Collage y en el Slideshow**.
- La foto se recorta con la forma de su pieza en todos los sitios: selector, editor de encuadre, timeline, resultado y vídeo. El encuadre se sigue arrastrando igual.
- **Antes de añadir nada,** el usuario ve una hoja de muestras dibujada con el motor y elige cuáles entran.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Qué familias: cortes inclinados, abanicos, figura central?** → Las tres.
- **¿Separación real (cada pieza encoge hacia dentro) o líneas pintadas encima?** → Separación real: el hueco mide la «Separación» en todas las direcciones y deja ver el fondo.
- **¿Dónde salen?** → En Collage y en el Slideshow, como tipo propio «Diagonales» en el filtro «Tipo».
- **¿Hoja de muestras antes de añadirlas?** → Sí, dibujada con el motor: unos 15–18 diseños de las tres familias en sus proporciones.

### 4. Decisiones
- Plan aprobado («dale»), con release y publicación (versión 3.13.0).
- Modelo: `CollageCell.points` y `polygon`; la caja (`x, y, w, h`) contiene la pieza, así el resto del código no cambia. `CollageTemplate.isPolygon`, `TemplateType.polygon`.
- Motor: `polygonInPixels` e `insetPolygon` (cada lado desplazado la mitad de la separación, o entera por el borde; esquinas = cruce de lados desplazados) y `drawPolygonPhoto` (encuadre sobre la caja encogida, recorte con la forma). Solo piezas convexas, para que la cuenta sea exacta.
- App: `PolygonShape` en `TemplateView` y «Diagonales» en el filtro «Tipo».
- Diseños: 16 × 7 = 112 (8 cortes inclinados, 5 abanicos, 3 figura central), propuestos con un script que comprueba que cada pieza es convexa y que cubren el lienzo sin huecos ni solapes, y enseñados en una hoja dibujada con el motor. Aprobados todos («todas ok»), también en las proporciones verticales.
- Tests: suite «Collage en polígonos» (en `poly_diag_2` con separación 40, el blanco a lo largo de la perpendicular a la diagonal mide 40 ± 3 px; cada triángulo con su foto; encoger un cuadrado da el cuadrado centrado) y en `CollageTemplatesTests`: antiguas sin polígono, cada pieza convexa y dentro de su caja, y que entre todas cubren el lienzo (área 1). Pasan los 144 tests.
- Comprobado en la app: selector de Collage con «Diagonales», editor del Slideshow con «Hexágono + 6» (también en el timeline) y vídeo generado.
- Número de plantillas actualizado en `documentacion.md`, `README.md` y la landing.
- Versión 3.13.0. Con esto se cierra la lista de la revisión de `collages/`.

### 3. Fuentes analizadas
- Capturas `collages/IMG_1066`, `IMG_1081`, `IMG_1083`, `IMG_1085`; `CaobaCore/Sources/CaobaCore/Collage/CollageTemplate.swift`, `CollageRenderer.swift`; `CaobaApp/Sources/Views/Shared/TemplateViews.swift`.

### 5. Alternativas descartadas
- Líneas del color del fondo pintadas encima (fotos tocándose): descartado por el usuario; las esquinas donde se cruzan las líneas quedan peor y no deja ver un fondo de color de forma limpia.
- Mezclarlas con las Básicas: descartado por el usuario.
- Piezas no convexas: el encogido por lados ya no es exacto; ninguno de los diseños las necesita.

### 6. Pendiente de comprobar
- Las esquinas redondeadas («Esquinas») no se aplican a las piezas en polígono.
- En vertical, los cortes verticales dejan piezas estrechas (el usuario las aceptó así).

## 2026-10-21 — Componer usaba plantillas marcadas que no se ven

### 1. La petición tal como se ha entendido
*(arreglo de un fallo)* El usuario marca una sola plantilla en «Componer secuencia» (filtros: 3 fotos, Diagonales) y salen collages que no tienen que ver. Causa: el proyecto guardaba 225 plantillas marcadas de otras veces; la hoja solo enseña las que pasan los filtros, pero Componer usa todas las marcadas, también las ocultas. Arreglo elegido: seguir usando todas las marcadas (así se pueden elegir de varios filtros), pero **avisar** de cuántas hay ocultas por los filtros y poder **desmarcarlas** de un clic. Vale para las tres listas con filtros y casillas: Componer del Collage, «Aleatorias» del Collage y Componer del Slideshow. El Componer del carrusel no tiene filtros y no lo necesita.
Confirmada por el usuario al elegir el arreglo.

### 2. Preguntas y respuestas
- **¿Componer solo con las visibles, o avisar de las ocultas y poder quitarlas?** → Avisar de las ocultas y poder desmarcarlas; se siguen usando todas las marcadas.

### 3. Fuentes analizadas
- `.caoba` de la carpeta del usuario (solo lectura): 225 plantillas en `collage.compose.selectedTemplates`, filtros 3 fotos y `polygon`.
- `CaobaApp/Sources/Views/Shared/CollageSequenceEditor.swift` (hoja Componer), `CollageView.swift` («Aleatorias»), `Slideshow/SlideshowView.swift` (`TemplatePickerSheet`).

### 4. Decisiones
- Plan aprobado («si»), con release y publicación (versión 3.13.1).
- `HiddenSelectionNotice` en `TemplateViews.swift`, junto a «Todas las visibles» en las tres listas (sustituye al «N plantillas elegidas» de «Aleatorias»). «Desmarcar las ocultas» quita solo las marcadas que no pasan los filtros.
- Comprobado con una carpeta de prueba con 8 plantillas marcadas de varios tipos y los filtros «3 fotos · Diagonales»: la hoja de Componer muestra «8 elegidas · 6 ocultas por los filtros» y el botón. El botón es una resta de conjuntos y no se ha pulsado en la prueba.
- Versión 3.13.1.

### 5. Alternativas descartadas
- Componer solo con las visibles: descartado por el usuario; impediría elegir plantillas de varios filtros para un mismo Componer.

### 6. Pendiente de comprobar
- La carpeta del usuario sigue con sus 225 marcadas: verá el aviso y podrá desmarcar las ocultas.

## 2026-10-21 — La hoja «Componer secuencia» se sale por los lados

### 1. La petición tal como se ha entendido
*(arreglo de un fallo)* En el Slideshow, la hoja «Componer secuencia» se ve cortada: las etiquetas de la izquierda («rto», «rción»…) y la opción «Diagonales» de la derecha no caben. Causa: el filtro «Tipo» son seis botones seguidos que, sumados a la columna de etiquetas, miden más que los 720 pt de la hoja; SwiftUI centra el contenido y lo recorta por los dos lados. Arreglo: «Tipo» pasa a ser un desplegable, como «Fotos» y «Proporción».
Confirmada por el usuario al aprobar el plan.

### 2. Preguntas y respuestas
- Ninguna: el usuario aprobó directamente el plan propuesto («si»). Además pidió no hacer commit hasta que lo indique.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Shared/TemplateViews.swift` (`TemplateFilters`).
- Hojas que lo usan: `Slideshow/SlideshowView.swift` (`TemplatePickerSheet`), `Shared/CollageSequenceEditor.swift` (Componer y Añadir), `CollageView.swift` («Aleatorias»).

### 4. Decisiones
- «Tipo» como desplegable de hasta 220 pt, alineado a la izquierda. Al estar en `TemplateFilters`, el arreglo llega a todas las hojas de elegir plantillas.
- Comprobado con capturas: Componer del Slideshow en oscuro y Componer del Collage en claro (con «Diagonales» elegido); todo cabe y queda alineado.
- Sin commit ni versión nueva: el cambio queda en el árbol de trabajo y en el CHANGELOG bajo «Sin publicar».

### 5. Alternativas descartadas
- Ensanchar la hoja: con cada tipo nuevo volvería a pasar, y en pantallas pequeñas no hay sitio.
- Botones en dos filas o con textos más cortos: más frágil y se lee peor que un desplegable, que ya es lo que usan los otros filtros.

### 6. Pendiente de comprobar
- Nada.

## 2026-10-21 — Previsualización en la pantalla de Collage

### 1. La petición tal como se ha entendido
En la pantalla de Collage, la columna derecha se divide en dos: arriba la lista de fotos y abajo una **previsualización de toda la secuencia**, con un divisor que se arrastra (empieza mitad y mitad).
- **Qué se ve**: los collages dibujados con el motor real y las opciones de Salida y Logo (fondo, separación, esquinas, título, logo), en una **tira horizontal** con scroll y numerados. Se vuelven a dibujar al cambiar esas opciones o la secuencia.
- **Secuencia**: los collages de la secuencia. Pulsar uno abre el editor de enfoque.
- **Aleatorias**: se sortea un reparto con las plantillas marcadas y ese reparto es **el que usa Generar** (ya no sortea por su cuenta). Hay un botón «Otro reparto» para volver a sortear; también se vuelve a sortear solo al cambiar las fotos o las plantillas marcadas (perdiendo los encuadres retocados). El «Enfoque» (Centro / Automático / Caras) se aplica al sortear. Pulsar un collage abre el editor de enfoque. Como la secuencia, no se guarda en el `.caoba`.
- **Carrusel**: la tira con las diapositivas y sus cortes, con el resultado real. Se quita el conmutador «Encuadre / Resultado» de su panel, que queda solo para encuadrar.
- **Además**: la columna izquierda deja de cortarse por la derecha (valores de los deslizadores y botón «Generar» siempre visibles).
Confirmada por el usuario («dale»).

### 2. Preguntas y respuestas
- **¿Qué enseña la previsualización bajo la lista de fotos: el collage seleccionado, la secuencia completa o la foto seleccionada?** → La secuencia completa.
- **En «Aleatorias» (sin secuencia fija), ¿qué enseña: un reparto de muestra orientativo, el reparto que luego se usa al generar, o nada?** → Usar el reparto que se ve: Generar usa exactamente el reparto mostrado.
- **¿Render real con las opciones de Salida y Logo, o esquema rápido de plantillas?** → Render real.
- **¿Cómo se reparte la columna derecha: divisor ajustable, mitad fija o plegable?** → Divisor ajustable, empezando mitad y mitad.
- **¿Rejilla con scroll vertical, uno debajo de otro o tira horizontal?** → Tira horizontal.
- **En el carrusel, ¿quitar el conmutador «Encuadre / Resultado» o dejarlo?** → Quitar «Resultado»: el panel del carrusel queda para encuadrar y el resultado se ve en la previsualización.
- **¿Pulsar un collage de la previsualización abre el editor de enfoque o es solo para mirar?** → Abre el editor de enfoque (también en Aleatorias; en el carrusel se encuadra en su panel).
- **La columna izquierda se corta por la derecha («10 px», «90», «Generar»): ¿se arregla en este cambio?** → Sí, en este cambio.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/CollageView.swift` (`HSplitView` con opciones a la izquierda y `FileListView` a la derecha).
- `CaobaApp/Sources/Views/Modules/CarouselEditor.swift` y `Shared/CollageResultView.swift` (vista «Resultado» ya existente).
- `CaobaCore/Sources/CaobaCore/Collage/CollageRenderer.swift` (`CollageOptions`, `group`: las fotos de cada collage van seguidas, así que el reparto se puede guardar como secuencia).
- `Shared/FileListView.swift` (cabecera con «Orden» y «Orientación», que fija el ancho mínimo de la lista).

### 4. Decisiones
- Plan aprobado («dale»). Sin commit ni versión: queda en el árbol de trabajo y en el CHANGELOG bajo «Sin publicar».
- Vista nueva `CollagePreview` (`Shared/CollagePreview.swift`): tira horizontal, un `CollageResultView` por collage a 900 px de lado mayor, para que al tocar un collage solo se redibuje ese. Carrusel: la tira entera con las opciones reales del carrusel (1080 px por diapositiva, sin título), a 500 px por diapositiva.
- `CollageOptions.scaled(toLongestSide:)` en el motor: al dibujar pequeño, separación y esquinas bajan en proporción. Antes la vista «Resultado» del editor de foco los dejaba en píxeles de la salida y salían más gruesos; ahora se ve igual que el fichero (afecta también al editor de foco y al inspector del Slideshow, para bien). Sustituye al `gap / 3` a ojo del carrusel. Test nuevo.
- Columna derecha con `VSplitView` (lista arriba, previsualización abajo, 400 pt ideales cada una, mínimo 180).
- Aleatorias: `randomSequence` en `CollageView`. Se sortea al entrar, al cambiar fotos, plantillas marcadas o «Enfoque», y con «Otro reparto» (en la fila de «Enfoque»). Los focos se calculan después en segundo plano; Generar se desactiva hasta que acaban, para que salga lo que se ve. Si mientras tanto se retoca un encuadre a mano, se respeta. En otros modos el reparto se tira y se sortea al volver.
- El editor de enfoque se abre desde la previsualización con una hoja propia de `CollageView` (sobre `sequence` o `randomSequence`).
- Carrusel: fuera el conmutador «Encuadre / Resultado», el texto de «Resultado» y el `carousel.result` de pruebas. Las líneas de corte pasan a `CarouselCuts`, compartido. El formato pasa a desplegable: como botones (más la etiqueta) medía unos 530 pt.
- Recorte de la columna izquierda: venía de controles que no encogen (el formato del carrusel y el conmutador). Además el mínimo de la columna sube de 360 a 400 pt. Con 420 la lista de fotos se cortaba a 1000 pt de ventana: su cabecera mide unos 350 pt. Con 400 caben las dos a 1000 pt, comprobado con capturas.
- Comprobado con capturas a 1000×625: Secuencia (oscuro), Aleatorias (claro) y Carrusel (claro y oscuro). Generar en Aleatorias (`collage.run=1`) ha sacado los mismos tres collages que la previsualización. 145 tests en verde.

### 5. Alternativas descartadas
- Previsualizar solo el collage seleccionado o la foto seleccionada: el usuario prefiere ver la secuencia entera.
- Reparto de muestra orientativo en Aleatorias (Generar sorteando otro): descartado por el usuario; lo que se ve tiene que ser lo que sale.
- Esquema rápido con `TemplateView` en vez del render real: no enseña fondo, esquinas, título ni logo.
- Rejilla o uno debajo de otro: el usuario eligió tira horizontal.
- Dibujar toda la secuencia en una sola imagen: cualquier cambio obligaría a redibujarla entera.
- Mínimo de 420 pt en la columna izquierda: a 1000 pt de ventana cortaba la lista de fotos.
- Tocar la cabecera de `FileListView` para que encoja: la usan otros módulos; no hacía falta.

### 6. Pendiente de comprobar
- Con carpetas grandes (más de 100 fotos) y enfoque «Automático» o «Caras», cada nuevo sorteo vuelve a pedir los focos; van con caché, pero la primera vez Generar tarda en activarse.
- No se ha probado a mano el clic en la previsualización ni «Otro reparto» (solo compilación y capturas).

## 2026-10-21 — Selección y previsualización de Collage en un solo bloque abajo; encuadre manual en el carrusel

### 1. La petición tal como se ha entendido
La pantalla de Collage pasa a tener **arriba** las opciones (izquierda) y la lista de fotos entera (derecha), y **abajo, a todo el ancho**, un único bloque con la secuencia, separado por un divisor que se arrastra (el bloque empieza con unos 260 pt).
- **El bloque de abajo** une selección y previsualización. Su cabecera lleva los botones y el recuento del modo; debajo, la tira con los collages dibujados de verdad (fondo, separación, esquinas, título, logo).
  - **Secuencia**: cabecera con Componer, Añadir, Ajustar foco, Vaciar y «N de M fotos asignadas · K collages». Sobre cada collage: clic → editor de enfoque; arrastrar → cambia el orden; clic derecho → «Editar enfoque» y «Quitar». Desaparecen las tarjetas de la izquierda y el grupo «Secuencia».
  - **Aleatorias**: cabecera con «Otro reparto» y el recuento; los collages del reparto con las mismas acciones. A la izquierda se quedan los filtros, el «Enfoque» y la lista de plantillas permitidas.
  - **Carrusel**: cabecera con Componer, Añadir, Ajustar foco, Vaciar y «N de 10 diapositivas…»; la tira real con los cortes y el número de cada diapositiva. Sobre cada tramo: clic → **editor de encuadre del carrusel** (nuevo); arrastrar → cambia el orden; clic derecho → cambiar o quitar el tramo. A la izquierda queda solo el «Formato»; desaparecen la tira de encuadre y las fichas de tramos.
- **Editor de encuadre del carrusel** (hoja, como el de Secuencia): el tramo en grande con los cortes entre diapositivas, cada foto se arrastra dentro de su celda, flechas para pasar de un tramo a otro, «Centrar celdas» y conmutador «Encuadre / Resultado».
- «Generar» sigue al pie de la columna de opciones.
Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Qué se puede hacer sobre cada collage del bloque unificado de abajo?** → Todo lo que hacían las tarjetas de «Secuencia»: clic abre el editor de enfoque, arrastrar cambia el orden, clic derecho «Editar enfoque» y «Quitar».
- **¿Cómo se reparte la altura entre la parte de arriba y el bloque de abajo?** → Divisor ajustable; el bloque empieza con unos 260 pt.
- **¿Dónde van los botones de la secuencia (Componer, Añadir, Ajustar foco, Vaciar) y el recuento?** → En la cabecera del bloque de abajo; a la izquierda quedan solo las opciones.
- **En el carrusel, ¿cómo se ajusta a mano el encuadre?** → Con un editor que se abre al pulsar un tramo, como en Secuencia (fotos arrastrables, cortes visibles, flechas entre tramos, «Encuadre / Resultado»).

### 3. Fuentes analizadas
- Captura del usuario: tira de tarjetas de «Secuencia» tachada; recuadro a todo el ancho en la parte baja (de «Título» hasta «Generar», más la previsualización).
- `CollageView.swift`, `Shared/CollageSequenceEditor.swift`, `Shared/CollagePreview.swift`, `Modules/CarouselEditor.swift`.

### 4. Decisiones
- Plan aprobado («dale»). Sin commit: queda en el árbol de trabajo y en el CHANGELOG bajo «Sin publicar» (las entradas de la previsualización de antes se han rehecho, porque ninguna se había publicado).
- Publicado después, a petición del usuario, como versión 3.14.0 (junto con el desplegable «Tipo»), con release en GitHub. La landing añade «Toda la secuencia a la vista» y el encuadre por tramo del carrusel.
- `CollageSequenceEditor` solo lo usa Collage (el Slideshow tiene su propio editor), así que se ha convertido entero en el bloque de abajo sin tocar el Slideshow.
- Tira interactiva: `CollagePreview` con `onSelect`, `onMove` y el menú de cada modo; las acciones van en `SequenceItemActions` (clic, arrastrar, soltar, menú) y `moveSequenceItem`, compartidos por los tres modos.
- Carrusel: se sigue dibujando de una pieza (cortes exactos) y encima van zonas invisibles por tramo para el clic, el arrastre y el menú. Al arrastrar se ve la plantilla del tramo en pequeño.
- Editor nuevo `CarouselFocusEditorSheet` (en `CarouselEditor.swift`), hecho a semejanza de `FocusEditorSheet`; los números de diapositiva siguen la numeración del carrusel. Opción de arranque `carousel.editor=1` para capturas.
- Divisor propio `BottomSplit` en vez de `VSplitView`: con `VSplitView` el bloque salía con 340 pt en un modo y con 180 en otro; el propio empieza en 260 y guarda la altura en las preferencias (`collage.sequenceBlockHeight`).
- «Otro reparto» pasa de la fila de «Enfoque» a la cabecera del bloque «Reparto».
- Se quitan `PreviewTarget`, la vista `preview` y el `VSplitView` de la columna derecha de la versión anterior, la tira de encuadre y las fichas de tramos del carrusel, y el `updateFocus(globalCell:)`.
- El `body` de `CollageView` se ha partido (`setUp`, `modeChanged`, `randomEditingTarget`) porque el compilador no podía comprobar los tipos de la expresión entera.
- Comprobado con capturas: Secuencia a 1000×625 (oscuro), Aleatorias a 1440×900 (claro), Carrusel (claro y oscuro) y el editor del carrusel. Generar en Aleatorias ha vuelto a sacar los mismos cuatro collages que se ven.

### 5. Alternativas descartadas
- Encuadrar el carrusel arrastrando sobre la propia tira: la tira es pequeña y el arrastre chocaría con el de reordenar (descartado por el usuario).
- Dejar los botones de la secuencia en la columna izquierda (descartado por el usuario).
- Altura fija del bloque (el usuario prefirió divisor ajustable).
- `VSplitView`: no respeta la altura inicial.
- Dibujar cada tramo del carrusel por separado: los bordes entre tramos no saldrían exactamente como en el fichero.

### 6. Pendiente de comprobar
- A 1000×625 la parte de arriba queda baja (unos 250 pt para las opciones) y hay que hacer scroll; se puede bajar el divisor.
- No se ha probado a mano: arrastrar para reordenar en la tira, el menú del clic derecho, el divisor, «Otro reparto», ni la vista «Resultado» del editor del carrusel.

## 2026-10-23 — Botón principal de cada módulo al final de la barra inferior

### 1. La petición tal como se ha entendido
El botón que lanza la acción principal de cada módulo deja el pie de la columna de opciones y pasa al **extremo derecho de la barra inferior**, como «Generar vídeo» en Slideshow.
- **Con barra de destino** (Collage, Contact Sheet, Procesador, Marca de agua, Renombrador): el botón se añade al final de su barra, tras «Elegir…» (o tras el aviso de «Sobrescribir originales») y separado con una línea vertical.
- **Sin barra** (Metadatos, Código QR): estrenan una barra inferior con el mismo aspecto, solo para su botón principal y lo que lo acompaña.
- **Lo que acompaña al botón baja con él**, justo delante y separado con una línea: «Comparar antes / después» (Procesador), «N cambios» (Renombrador), «Guardar cambio de esta foto» y «N pendientes» (Metadatos) y el mensaje de error (QR).
- El botón conserva su texto, su estilo destacado y sus condiciones para activarse.
- Slideshow y Shutter Count no cambian («Elegir foto…» de Shutter Count no es una acción de proceso).

Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿A qué módulos se aplica?** → A los 7 con botón principal: los 5 con barra de destino y, además, Metadatos y Código QR con una barra nueva.
- **¿Qué pasa con los botones y textos que acompañan al botón principal?** → Bajan con él a la barra, delante del botón y separados con una línea.

### 3. Fuentes analizadas
- Captura del usuario: «Generar» de Collage al pie de las opciones, con una flecha hacia el final de la barra «Carpeta de salida».
- `Shared/DestinationBar.swift`, `ContentView.swift`, `Model/Module.swift` (`destinationKind`), `Slideshow/SlideshowView.swift` (`SlideshowActionBar`), y las vistas `CollageView`, `ContactSheetView`, `ProcessorView`, `WatermarkView`, `RenamerView`, `MetadataView`, `QRView`, `ShutterCountView`.

### 4. Decisiones
- Plan aprobado («dale»). Sin commit: queda en el árbol de trabajo y en el CHANGELOG bajo «Sin publicar».
- Publicado después, a petición del usuario («publica»), como versión 3.15.0, con release en GitHub. La landing no cambia (no anuncia nada nuevo y la versión la lee de GitHub).
- La barra la pone cada módulo debajo de su vista (como el Slideshow) y `ContentView` deja de pintarla: el botón principal y sus condiciones viven en el módulo. `DestinationBar` pasa a ser genérica con un cierre `actions` que se pinta al final tras una línea; con `kind: .none` solo salen las acciones, a la derecha.
- `Module.destinationKind` se mantiene; cada módulo pasa a la barra el tipo que le toca.
- A 1000 pt de ventana la barra de carpeta con dos botones no cabía: el Procesador se salía de la ventana y el Renombrador hacía caer la app (excepción de AppKit al recalcular las restricciones de la ventana). Arreglo: «Guardar» como texto pegado al selector (sin la columna ancha de `LabeledRow`), ruta y avisos con `minWidth: 0` (ceden y se acortan por el medio) y acciones, «Guardar» y «Elegir…» con `fixedSize` (no se cortan nunca).
- «Comparar antes / después» del Procesador pasa a «Comparar» (con el texto largo como ayuda al pasar el ratón; traducción «Compare» añadida): con el texto largo no cabía a 1000 pt.
- Comprobado con capturas a 1000×625 de los 7 módulos (Collage en Secuencia y Aleatorias, claro y oscuro). 145 tests en verde.

### 5. Alternativas descartadas
- Dejar la barra en `ContentView` y que cada módulo le pase sus botones por `AppState`: habría que sacar del módulo las condiciones y la acción de cada botón.
- Selector de guardar como desplegable en vez de segmentado para ganar sitio: cambiaba el aspecto de la barra en todas las secciones.
- Cambiar solo Collage, o solo los 5 módulos con barra (el usuario quiere los 7).
- Dejar arriba los botones y textos acompañantes (el usuario prefiere que bajen con el principal).

### 6. Pendiente de comprobar
- Metadatos ya salía cortado por los dos lados a 1000×625 antes de este cambio (comprobado con la 3.14.0 instalada): las columnas piden más ancho del que hay. No se ha tocado.
- No se ha capturado el modo «Sobrescribir originales» con los botones al lado del aviso (no hay opción de arranque para dejarlo puesto); el aviso puede partirse en dos líneas en ventanas estrechas.
- No se ha probado a mano pulsar cada botón desde la barra (solo compilación y capturas); la acción es la misma de antes.

## 2026-10-23 — Valores más pequeños en «Aparición» del Slideshow

### 1. La petición tal como se ha entendido
En Slideshow → Vídeo (modo collage), el deslizador «Aparición» (lo que tarda en entrar cada foto de un collage) baja su mínimo de 0,3 s a **0,1 s**, manteniendo el paso de 0,1 s y el máximo de 5 s. El motor (`CollageSlideshow.Options`), que hoy sube a 0,2 s cualquier valor menor, pasa a aceptar 0,1 s para que lo elegido sea lo que sale en el vídeo. El fundido de cada foto sigue durando lo mismo que la aparición (como mucho 1 s).

Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Hasta qué valor mínimo debe bajar «Aparición»?** → 0,1 s (fundido muy corto, sin llegar al corte seco).

### 3. Fuentes analizadas
- `Slideshow/SlideshowInspector.swift` (deslizador `0.3...5`, paso 0,1), `Model/SlideshowDocument.swift` (`reveal`), `CaobaCore/Slideshow/CollageSlideshow.swift` (`max(0.2, reveal)`, fundido `min(1, reveal)`), `SlideshowSpec.swift` (la duración de transición admite cualquier valor ≥ 0), `CollageSlideshowTests.swift`.

### 4. Decisiones
- Plan aprobado («dale»). Sin commit: queda en el árbol de trabajo y en el CHANGELOG bajo «Sin publicar».
- Publicado después, a petición del usuario («publica»), en la versión 3.16.0 con release en GitHub.
- Deslizador `0.1...5` (paso 0,1, sin cambios) y suelo del motor `max(0.1, reveal)`: si solo se tocaba el deslizador, al generar 0,1 se convertía en 0,2 sin avisar.
- Test nuevo en `CollageSlideshowTests` (0,1 se respeta; 0,05 y 0 suben a 0,1). 146 tests en verde.
- Comprobado con captura de la pestaña Vídeo: el tirador queda donde corresponde al rango nuevo.

### 5. Alternativas descartadas
- Tocar solo el deslizador y dejar el motor en 0,2: el vídeo no saldría con el valor elegido.
- 0,2 s (el límite actual del motor): se queda corto para lo que se pide.
- 0 s (corte seco): el usuario prefiere conservar un fundido mínimo.

### 6. Pendiente de comprobar
- No se ha generado un vídeo a 0,1 s ni se ha mirado cómo queda el fundido tan corto (a 30 fps son unos 3 fotogramas).
- No se ha capturado el deslizador en 0,1: no hay opción de arranque para fijar el valor.

## 2026-10-23 — Cambiar el fichero de una pista de audio sin perder sus ajustes, y reordenar pistas

### 1. La petición tal como se ha entendido
En el Slideshow, una pista de música ya puesta puede cambiar de fichero conservando todo lo demás: su inicio en el vídeo (un segundo concreto o «tras la anterior»), el recorte «Desde» / «Hasta» y su lugar en la lista.
- **Dónde**: botón «Cambiar fichero…» en el editor de la pista (junto a «Quitar pista»), opción «Cambiar fichero…» en el clic derecho del bloque de la pista en el timeline (hoy no tiene menú) y botón en cada fila de la pestaña Música (junto a «Editar»).
- Abre el selector de audio en la carpeta del fichero actual. Solo cambia esa pista, aunque otra use el mismo fichero.
- **Si el fichero nuevo es más corto que el recorte**: se mantiene lo que quepa. «Hasta» baja al final del fichero nuevo (pasa a «hasta el final») y, si «Desde» también se sale, baja para que suene al menos 1 s. Sale un aviso que dice qué se ha ajustado. La posición en el timeline no cambia.
- Funciona igual con el fichero original presente o desaparecido («Localizar…» sigue como está).

Confirmada por el usuario («si»). Después, antes de empezar, el usuario amplía la petición:
- **Reordenar pistas arrastrando** en la lista de la pestaña Música. Cada pista conserva su forma de empezar: las de segundo fijo se quedan donde están y las de «tras la anterior» se encadenan según el nuevo orden (la primera de la lista, si es «tras la anterior», empieza en 0). El orden nuevo es también el de «Repetir la lista».

Ampliación confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Desde dónde se podrá cambiar el fichero?** → Editor de la pista, clic derecho en el timeline y cada fila de la lista de Música.
- **Si el fichero nuevo es más corto que el recorte, ¿qué hacemos?** → Ajustar lo que no quepa y avisar.
- **Al reordenar pistas, ¿qué pasa con su posición en el vídeo?** → Se respeta el inicio de cada una: las fijas no se mueven y las de «tras la anterior» siguen el nuevo orden.

### 3. Fuentes analizadas
- `CaobaCore/Slideshow/SlideshowSpec.swift` (`AudioTrack`: `url`, `startMode`, `trimStart`, `trimEnd`), `Model/SlideshowDocument.swift` (`addTracks`, `relocate`/`replace`, `trimLeading`/`trimTrailing`, `trackDurations`), `Slideshow/SlideshowInspector.swift` (`TrackInspector`, lista de Música, `MissingFileNotice`, `audioFileTypes`), `Slideshow/SlideshowTimelineView.swift` (bloque de pista, sin menú contextual).

### 4. Decisiones
- Plan aprobado («dale»). Sin commit: queda en el árbol de trabajo y en el CHANGELOG bajo «Sin publicar».
- Publicado después, a petición del usuario («publica»), en la versión 3.16.0 con release en GitHub.
- `SlideshowDocument.replaceTrackFile(_:with:)` lee primero la duración del fichero nuevo; si no se puede, no cambia nada y avisa. Cambia solo esa pista (por `id`), su duración y, si hace falta, el recorte. El aviso va en `trackFileNotice` y lo enseña una alerta en `SlideshowView`.
- Ajuste del recorte: «Hasta» más allá del final → `nil` (hasta el final); «Desde» más tarde que duración − 1 s → duración − 1 s (como mínimo suena 1 s, igual que al recortar arrastrando).
- Un solo helper `chooseTrackFile(for:doc:)` para los tres sitios. El bloque de la pista en el timeline estrena clic derecho con «Cambiar fichero…» y «Quitar pista».
- Reordenar: la lista de Música no es una `List` (no vale `onMove`), así que va con `draggable` + `dropDestination`, como la tira de Collage. `moveSequenceItem` pasa a `moveItem`, genérico para cualquier `Identifiable`, y lo usan collages, carrusel y pistas (`moveTrack(_:onto:)`). La fila lleva asa ≡ y el texto «Arrastra una pista para cambiar el orden» cuando hay más de una.
- Opción de prueba `--state slideshow.replaceTrack=/ruta`. La prueba se hizo sobre una copia clonada de BOOK en el scratchpad, porque en modo captura la configuración de la carpeta también se guarda.
- Comprobado: con un audio de 3 s sobre la pista «Desde 0:05 Hasta 2:00», el inicio sigue en 0:00, «Desde» pasa a 0:02, «Hasta» al final (0:03) y la alerta lo cuenta; captura de la pestaña Música a 1000×625 con asas y botones. 146 tests en verde.

### 5. Alternativas descartadas
- Reutilizar `relocate` para cambiar el fichero: cambia todas las referencias a esa ruta (otras pistas, portada…) y busca otros ficheros que falten.
- Botones ↑/↓ para reordenar: el usuario pidió arrastrar.
- `onMove`: solo funciona dentro de una `List`.
- Solo en el editor de la pista (el usuario quiere también el clic derecho y la lista de Música).
- Ajustar sin avisar o no permitir el cambio si el recorte no cabe (el usuario prefiere ajustar y avisar).
- Al reordenar, encadenar todas las pistas (se perderían los inicios fijos) o intercambiar sus inicios (el usuario prefiere respetar el de cada una).

### 6. Pendiente de comprobar
- No se ha probado a mano el arrastre en la lista de Música (no se puede automatizar desde las capturas) ni el clic derecho del timeline.
- No se ha probado elegir un fichero que no se puede leer (el aviso está, pero sin captura).
- El análisis de ritmo se guarda por ruta: el fichero nuevo se analiza al pulsar «Ajustar al ritmo»; las duraciones ya ajustadas al ritmo de la canción anterior no se recalculan solas.

## 2026-10-23 — Vista previa completa del Slideshow con fotos reducidas

### 1. La petición tal como se ha entendido
«Vista previa» del Slideshow pasa a enseñar **el vídeo entero**: todas las fotos o todos los collages, portada, créditos, tarjetas de texto, pies, marca de agua y música, con las mismas duraciones y transiciones que el vídeo final. Hoy se corta en las 10 primeras fotos o los 3 primeros collages.
- **Tamaño fijo pequeño**: 640 px de lado mayor (640×360 en 16:9, 360×640 en vertical, 512×640 en 4:5…), siempre en píxeles pares.
- **Fotos reducidas**: cada foto se carga ya reducida a lo que necesita ese tamaño; en modo collage, los pasos de cada collage se dibujan a ese tamaño y no al del vídeo final.
- **Mismos fotogramas por segundo** que el vídeo final.
- El audio va sin normalizar (como ahora), para no tener que analizar cada canción antes.
- **El fallo de Intel**: en el iMac (iMac20,2, macOS 14.6.1) la app se cierra en cuanto empieza la vista previa, pero «Generar vídeo» funciona. No hay informe de fallo (`.ips`); los diagnósticos que hay son avisos de CPU y disco sin acción. La vista previa nueva codificará con los mismos ajustes que «Generar vídeo» (calidad proporcional al tamaño, sin el recorte a la cuarta parte) para no pedir al codificador nada que «Generar» no pida ya. No se puede comprobar aquí: en Rosetta la vista previa actual tampoco falla.
- Se sigue viendo en la ventana de la app, como ahora.

Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Se cae con «Vista previa», con «Generar» o con ambos? ¿Cuándo?** → Solo con «Vista previa», en cuanto empieza el proceso.
- **¿Hay informe del fallo?** → El usuario dejó en `logs/` cinco `.diag` (avisos de CPU y de escritura en disco, sin acción). Buscado el `.ips`: no hay ninguno.
- **¿A qué resolución sale la vista previa completa?** → Fija pequeña, 640 px de lado mayor.
- **¿A cuántos fotogramas por segundo?** → Los mismos que el vídeo final.

### 3. Fuentes analizadas
- `Model/SlideshowDocument.swift` (`preview`, `launch`: `makePhotos(limit: 10)`, `prefix(3)` de collages, `makeSpec(preview:)`), `CaobaCore/Slideshow/SlideshowSpec.swift` (`renderSize`: mitad en preview), `VideoWriter.swift` (`bitrate(for:preview:)`: cuarta parte en preview; `cachedImage`: `PhotoLoader.load(fittingAtLeast:)` a 1,2× o 2,4× el lienzo), `CollageSlideshow.swift` (pasos a `collage.longestSide`).
- `logs/` (cinco `.diag` del iMac de Irene, versiones 3.4.1 y 3.15.0).
- Prueba en Rosetta (x86_64) de la 3.16.0: la vista previa actual genera 22,5 s a 960×540 sin caerse.

### 4. Decisiones
- Plan aprobado («si»). Sin commit: queda en el árbol de trabajo y en el CHANGELOG bajo «Sin publicar». `logs/` no entra en el commit.
- Publicado después, a petición del usuario («publica»), en la versión 3.17.0 con release en GitHub.
- `SlideshowSpec.previewLongestSide = 640`; `renderSize` en vista previa escala el formato a ese lado mayor, redondea y deja los píxeles pares (16:9 → 640×360, 9:16 → 360×640, 4:5 → 512×640, 2:3 → 426×640).
- `VideoWriter.bitrate(for:)` sin el parámetro `preview`: misma fórmula para vista previa y final. Es lo único del codificador que distinguía la vista previa (además del tamaño), y la sospecha del cierre en Intel.
- App: sin `limit: 10` ni `prefix(3)`; `makePhotos` pierde el parámetro `limit` (solo lo usaba la vista previa). Los collages de la vista previa se dibujan con `collageOptionsForPreview` (`scaled(toLongestSide: 640)`). Las fotos sueltas no necesitan cambios: `VideoWriter` ya las carga reducidas a lo que pide el lienzo.
- Tests: nuevo `previewSize` (tamaños y bitrate) y adaptados los dos que tenían 960×540 fijo (el de fotogramas, con puntos en proporción del lienzo). 147 tests en verde.
- Comprobado con una copia de BOOK (24 fotos en collages, 50 s en el timeline): la vista previa dura 49,5 s, sale a 640×360 con audio y los collages se ven bien; tarda ~10 s (Debug, M2 Pro), ~9 s (Release, M2 Pro) y ~15 s (Release en Rosetta, x86_64).

### 5. Alternativas descartadas
- Mitad de la resolución del vídeo o la misma resolución que el final (el usuario prefiere 640 px, lo más rápido).
- 15 fps (el usuario prefiere la misma fluidez que el vídeo final).

### 6. Pendiente de comprobar
- **Probar en el iMac Intel** (iMac20,2, macOS 14.6.1): la causa del cierre no se conoce (no hubo `.ips`) y en Rosetta no se reproducía ni antes ni ahora. Igualar el bitrate al de «Generar» es la apuesta razonable, no una certeza.
- No se ha probado con un vídeo largo en modo fotos (cientos de fotos) para ver el tiempo; cada foto se sigue decodificando del original (reducida al cargarla), sin caché entre vistas previas.

## 2026-10-23 — Cruces entre pistas: duración ajustable, rampas en el timeline y escucha del cruce

### 1. La petición tal como se ha entendido
El cruce entre pistas de música ya existe (3 s fijos: la que entra sube de 0 a su volumen y la que sale baja a 0 a la vez). Se mejora en tres cosas:
- **Duración ajustable**:
  - General, en «Opciones» de la pestaña Música: «Cruce entre pistas», de 0 a 10 s de 0,5 en 0,5 (3 s por defecto, como ahora). Con 0 el cambio es un corte seco.
  - Propia por pista, en su editor: la duración de **su entrada** (el cruce con la anterior), con vuelta a la general. La primera pista no tiene entrada (no se funde con nada), salvo al repetirse la lista.
  - Con «tras la anterior», la pista entra tantos segundos antes del final de la anterior como dure su cruce.
  - El «Fundido de salida» del final sigue siendo una casilla y, marcada, enseña su duración: de 1 a 10 s (3 s por defecto).
  - Se guarda en la configuración de la carpeta; las antiguas abren con 3 s.
- **Timeline**: cada bloque de música dibuja su volumen: el principio sube en diagonal durante su entrada y el final baja durante su salida (también el fundido final).
- **Escuchar el cruce sin generar**: en la «Preescucha» del editor de la pista, «Escuchar entrada» (cruce con la anterior) y «Escuchar salida» (con la siguiente o el fundido final). Suena la mezcla real (las mismas rampas que el vídeo) desde 5 s antes hasta 5 s después del cruce, con play/pausa. Cada botón solo aparece si la pista tiene ese cruce.

Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Hay forma de fundir pistas al cambiar?** → Sí, ya existe: 3 s fijos, siempre. Lo que falta es ajustar la duración, verlo en el timeline y oírlo sin generar; el usuario quiere las tres («las 3»).
- **¿Duración general o por cambio?** → Una general y, en cada pista, una propia opcional.
- **¿Qué valores?** → De 0 a 10 s, de 0,5 en 0,5; 0 = corte seco; 3 s por defecto.
- **¿También el fundido de salida del final?** → Sí, de 1 a 10 s.
- **¿Cómo se marca en el timeline?** → Rampas de volumen en los bloques.
- **¿Cómo se escucha?** → Botones «Escuchar entrada» / «Escuchar salida» en la Preescucha del editor de la pista.

### 3. Fuentes analizadas
- `CaobaCore/Audio/AudioPlan.swift` (`build`: inicio automático = final de la anterior − cruce; el tramo que sale se alarga hasta inicio de la siguiente + cruce), `Audio/AudioMuxer.swift` (`makeComposition`: rampas de volumen, repetición del tramo recortado), `Slideshow/SlideshowSpec.swift` (`AudioOptions.crossfadeSeconds = 3`, `fadeOutSeconds = 3`), `Slideshow/SlideshowInspector.swift` (pestaña Música, `TrackInspector`, `TrackPreview`), `Slideshow/SlideshowTimelineView.swift` (`TrackBlock`).

### 4. Decisiones
- Plan aprobado («dale»). Sin commit: queda en el árbol de trabajo y en el CHANGELOG bajo «Sin publicar».
- Publicado después, a petición del usuario («publica»), en la versión 3.17.0 con release en GitHub.
- Datos: `AudioOptions.crossfade` y `fadeOutDuration` (3 s por defecto, también al leer configuraciones antiguas); `AudioTrack.crossfade` opcional. Preset: `audio.crossfade`, `audio.fadeoutDuration` y `musicTracks[].crossfade`.
- `AudioSegment` pasa de `fadeIn`/`fadeOut` (sí/no) a `fadeInSeconds`/`fadeOutSeconds`, y lleva `trackID`. Con él, `effectiveStart` y los tramos de relleno del timeline ya no buscan por ruta y recorte (dos pistas con el mismo fichero y recorte se confundían).
- `AudioPlan.build`: cada cambio usa el cruce de la pista que entra; «tras la anterior» entra ese tiempo antes; la que sale se alarga lo mismo; con 0, corte seco. `AudioMuxer` aplica esas duraciones con los mismos recortes de antes y `makeComposition` pasa a pública.
- **Fallo encontrado y corregido**: `AudioPlan` calculaba los cruces en el orden de la lista. Si una pista con inicio fijo iba más abajo y empezaba antes, la otra se quedaba sin duración y desaparecía del vídeo (pasaba ya antes arrastrando un bloque en el timeline; con el reordenado de la 3.16.0 era más fácil). Ahora se ordena por inicio (desempate por orden de llegada). Test que lo reproducía antes del arreglo.
- «Entrada» en el editor solo aparece si algún tramo de esa pista entra tras otro (al principio se puso «no es la primera o la lista se repite», y salía en la primera pista aunque la lista no llegara a repetirse). El valor muestra solo los segundos; debajo, «Usa el cruce general…».
- Reproductor del cruce (`MixPreviewPlayer`) en el mismo fichero que `TrackPreviewPlayer`, para no tener que regenerar el proyecto de Xcode.
- Comprobado sobre una copia de BOOK con dos tonos puros (440 y 1000 Hz) en lugar de las canciones, cruce de 6 s y fundido final de 5 s: midiendo cada frecuencia por separado, entre 0:24 y 0:30 una baja de −21 a −56 dB y la otra sube de −56 a −21; en los últimos 5 s baja la que queda. Igual con la lista invertida. Capturas de Música (oscuro) y del editor (claro). 153 tests en verde.

### 5. Alternativas descartadas
- Escuchar el cruce generando un trozo de vídeo: montar la mezcla con AVFoundation es instantáneo y suena igual.
- Solo duración general, o solo por pista (el usuario prefiere general + propia).
- Rango de 0,5 a 10 s (sin corte seco) o de 0 a 5 s.
- Dejar fijo el fundido de salida del final.
- Franja sombreada en el timeline en vez de rampas.
- Escuchar el cruce pulsando en el timeline (el usuario prefiere los botones del editor).

### 6. Pendiente de comprobar
- No se han pulsado a mano «Escuchar entrada» / «Escuchar salida» (el audio no se puede comprobar desde una captura); la mezcla que usan es la misma que se ha medido en el vídeo.
- Con «Normalizar volumen», la escucha del cruce va sin normalizar (como la vista previa).

## 2026-10-23 — «Recientes» no se queda con el foco

### 1. La petición tal como se ha entendido
El menú «Recientes» de la barra de carpeta deja de quedarse con el foco del teclado (y su marco) al abrir la ventana: no lo recibe nunca. Se sigue usando con el ratón; con Tab se lo salta, como ya pasa con «Reiniciar» y «Elegir carpeta…». Se hace igual que en la hoja de donación (`.focusable(false)`).

Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Que no coja el foco nunca, o solo que no lo coja al abrir (sí con Tab)?** → Que no lo coja nunca.

### 3. Fuentes analizadas
- Captura del usuario: marco de foco alrededor de «Recientes».
- `Shared/SourceFolderBar.swift` (menú con `.menuStyle(.borderlessButton)`), `Shared/DonationSheet.swift` (precedente con `.focusable(false)`).

### 4. Decisiones
- Plan aprobado («si»). Sin commit: queda en el árbol de trabajo y en el CHANGELOG bajo «Sin publicar».
- Publicado después, a petición del usuario («publica»), en la versión 3.17.0 con release en GitHub.
- `.focusable(false)` en el menú «Recientes» de `SourceFolderBar`, con comentario del porqué.

### 5. Alternativas descartadas
- Que solo con Tab llegue a él (el usuario prefiere que no lo coja nunca).

### 6. Pendiente de comprobar
- **Comprobar a mano** que el marco ya no sale y si el foco pasa a otro control (p. ej. «Sin preset» o un selector segmentado). Las capturas no sirven para esto: en modo captura la ventana no es la activa y macOS no dibuja el foco (tampoco salía el marco en «Recientes» en las capturas de antes del cambio).

## 2026-10-23 — Cuadrar los cruces entre pistas con el ritmo

### 1. La petición tal como se ha entendido
Nuevo botón **«Cuadrar cruces»** en Música → Ritmo, junto a «Ajustar al ritmo». Analiza las canciones (el mismo análisis de golpes que ya hay) y, en cada cambio de pista:
1. **El cruce empieza en un golpe** de la canción que sale: el inicio de la que entra se mueve al golpe más cercano.
2. **Los golpes de las dos coinciden** durante el cruce: se ajusta la fase de la que entra para que sus golpes caigan encima de los de la que sale.
- Cada pista se mueve **como mucho medio golpe** (unas décimas) respecto a donde estaba.
- Se mueven **todas**, también las de inicio fijo. Las de «tras la anterior» pasan a inicio fijo en su sitio nuevo, para que el ajuste no se pierda si luego cambia la anterior.
- El cambio se ve en el timeline y en el editor de la pista, y se puede retocar a mano después.
- **Cuándo no se cuadra un cruce** (y se dice en el mensaje del resultado): si alguna de las dos canciones no tiene ritmo claro, si los tempos son demasiado distintos (más de un 6 % de diferencia, contando como compatibles el doble y la mitad, p. ej. 70 y 140 ppm), si el cruce es un corte seco (0 s) o si falta el fichero.
- Mensaje al terminar: cuántos cruces se han cuadrado y cuáles no y por qué.
- No toca las duraciones de las fotos. Si se quiere que los cambios de foto también caigan en los golpes, se pulsa después «Ajustar al ritmo» (que usa las posiciones nuevas de las pistas).

Confirmada por el usuario («ok»).

### 2. Preguntas y respuestas
- **¿Se puede ajustar el paso de una pista a otra al ritmo?** → Se explicaron tres niveles (cruce en un golpe; golpes coincidentes; igualar tempo). El usuario elige el 2 (que incluye el 1).
- **¿Cuándo se cuadran?** → Con un botón que mueve de verdad las pistas (se ve en el timeline y se puede retocar).
- **¿Se pueden mover las pistas de inicio fijo?** → Sí, todas, como mucho medio golpe; las de «tras la anterior» pasan a inicio fijo.

### 3. Fuentes analizadas
- `CaobaCore/Audio/BeatDetector.swift` (`BeatTrack`: tempo, golpes en segundos del fichero, confianza, `isReliable`), `Slideshow/RhythmPlanner.swift` (`videoBeats`), `Audio/AudioPlan.swift` (cruces por orden de inicio), `Model/SlideshowDocument.swift` (`beatTracks`, `adjustToRhythm`, `rhythmMessage`), pestaña Música (`SlideshowInspector.swift`, grupo Ritmo).

### 4. Decisiones
- Plan aprobado («dale»). Sin commit: queda en el árbol de trabajo y en el CHANGELOG bajo «Sin publicar».
- Publicado después, a petición del usuario («publica»), en la versión 3.17.0 con release en GitHub.
- El cálculo es puro y está en el motor (`CrossfadeAligner`, fichero nuevo), con 6 tests; la app solo lo orquesta (`alignCrossfades`, `nextCrossfade`) y comparte con «Ajustar al ritmo» el análisis de golpes (`analyzePendingBeats`, sacado de `adjustToRhythm`).
- Para conseguir a la vez «el cruce empieza en un golpe» y «los golpes coinciden», además del inicio se mueve el **Desde** de la que entra (como mucho medio golpe): con mover solo el inicio no se pueden cumplir las dos cosas. Se avisó en el plan.
- Tolerancia de tempo del 6 % (doble y mitad compatibles) y fotos sin tocar: decididos por mí y aceptados en la confirmación.
- Comprobado sobre una copia de BOOK con dos pistas de clics a 120 ppm (A: 440 Hz desde 0; B: 1000 Hz desfasada 0,2 s, empezando en 24,15 s): tras «Cuadrar cruces», B queda en 23,998 s con Desde 0,197 s (lo esperado: 24,0 y 0,2) y, en la vista previa, sus clics caen a 0–12 ms de los de A durante el cruce (sin cuadrar, 150 ms). Captura del botón con «1 cruce cuadrado con el ritmo.». 159 tests en verde.

### 5. Alternativas descartadas
- Solo empezar el cruce en un golpe (nivel 1): el usuario quiere también que coincidan los golpes.
- Igualar el tempo acelerando o frenando la canción (nivel 3): cambia la velocidad de la canción y es mucho más trabajo.
- Ajuste automático al generar (sin tocar las pistas) o dentro de «Ajustar al ritmo»: el usuario prefiere un botón propio que mueva las pistas.
- Mover solo las de «tras la anterior».
- Cuadrar con el compás («el uno»): la app no detecta dónde empieza el compás.

### 6. Pendiente de comprobar
- Probado con clics sintéticos; con canciones reales el resultado depende de lo bien que el detector encuentre los golpes (en música sin batería marcada puede decir «sin ritmo claro» o cuadrar a contratiempo).
- Al mover el Desde de la que entra, cambia unas décimas lo primero que se oye de esa canción.

## 2026-10-24 — «Ajustar al ritmo» según las fotos de cada collage

### 1. La petición tal como se ha entendido
«Ajustar al ritmo», en modo collage, deja de dar a todos los collages la misma duración y tiene en cuenta cuántas fotos lleva cada uno:
- **Referencia por collage**: la duración que tendría sin ritmo, `0,5 s + Aparición × sus fotos + Mantener`. El ritmo la lleva al golpe más cercano (antes la referencia era la de un collage de 3 fotos para todos).
- **«Golpes por foto» en Auto**: para cada collage se elige, entre 1, 2, 4, 8, 16 y 32 golpes, el número que deja su duración más cerca de su referencia.
- **«Golpes por foto» con un número fijo**: se multiplica por las fotos del collage (con 2: 1 foto → 2 golpes; 5 fotos → 10 golpes).
- En ambos casos, si con esos golpes no cabe la aparición de todas sus fotos, se alarga al golpe siguiente que quepa; y si el golpe que toca no está dentro de los límites, se busca el que deje la duración más cerca de su referencia (hoy se busca el más cerca de los golpes elegidos).
- Lo demás no cambia: los collages con «Mantener» propio no se tocan, el modo fotos sigue igual (cada elemento es una foto) y portada, créditos y textos tampoco se tocan.

Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Qué duración de referencia usa el ritmo para cada collage?** → La que tendría sin ritmo (0,5 s + Aparición × fotos + Mantener).
- **Con un número fijo en «Golpes por foto», ¿cómo se aplica a los collages?** → Por cada foto del collage (se multiplica por sus fotos).

### 3. Fuentes analizadas
- `Model/SlideshowDocument.swift` (`applyRhythm`: un solo `target` = `0,5 + reveal × 3 + hold` para todos los collages; mínimo = la aparición de sus fotos), `CaobaCore/Slideshow/RhythmPlanner.swift` (`plan`: un `target` común, densidad automática entre potencias de dos, búsqueda de alternativa por cercanía a `densidad × periodo`; `RhythmItem`).

### 4. Decisiones
- Plan aprobado («dale»). Sin commit: queda en el árbol de trabajo y en el CHANGELOG bajo «Sin publicar».
- Publicado después, a petición del usuario («publica»), en la versión 3.18.0 con release en GitHub.
- `RhythmItem` gana `target` (referencia propia; `nil` = la general) y `photos` (1 por defecto): el modo fotos y lo que no es collage no cambian. Sin golpes a la vista, se usa la referencia propia acotada por los límites.
- Automático entre 1, 2, 4, 8, 16 y 32 golpes (`automaticDensities`); el selector sigue de 1 a 16. Decidido por mí: con Mantener alto o muchas fotos, 16 golpes se quedaban cortos.
- Si el golpe que toca no cabe: en fijo, el más cercano a los golpes pedidos (como antes); en automático, el más cercano a la referencia.
- Tests nuevos (`collageTargets`, `collagePerPhoto`); los de antes siguen igual. 161 tests en verde.
- Comprobado sobre una copia de BOOK (9 collages de 1 a 5 fotos, Aparición 1,5 s, Mantener 0) con una pista de clics a 120 ppm, «Ajustar al ritmo» con la 3.17.0 y con esta versión: los de 1 foto pasan de ~4 s a 2,5 s, los de 4 fotos de 6,5 s a 8 s, y los de 2, 3 y 5 se quedan como estaban (~4, 5,5 y 8,1 s).

### 5. Alternativas descartadas
- Un ajuste nuevo de «segundos por foto» como referencia (el usuario prefiere la duración que tendría sin ritmo).
- «Golpes por collage» igual para todos, como ahora.

### 6. Pendiente de comprobar
- Con una canción real (golpes menos regulares que los clics) no se ha probado; el reparto depende igual de que el detector encuentre los golpes.
- Las duraciones que ya se ajustaron al ritmo con la versión anterior no cambian solas: hay que volver a pulsar «Ajustar al ritmo».

## 2026-10-24 — Ver qué diapositivas tienen tiempo manual y que el inspector cuente como manual

### 1. La petición tal como se ha entendido
Dos cambios en el Slideshow:
- **Marca en el timeline**: en los bloques de fotos y collages, junto a la cifra de segundos, un icono de mano si la duración es manual y uno de metrónomo si la puso «Ajustar al ritmo». Las que siguen la duración general (o Mantener general), sin icono. Cada icono con su tooltip. Portada, créditos y textos, sin icono.
- **Recuento separado en el inspector general**: «N fotos con duración propia» / «N collages con duración propia» pasa a distinguir manuales y al ritmo (p. ej. «2 manuales · 5 al ritmo»). «Igualar duraciones» sigue quitando las dos.
- **Corrección**: cambiar la Duración de una foto o el Mantener de un collage desde su inspector cuenta como manual, igual que estirar el bloque en el timeline; así «Ajustar al ritmo» ya no lo pisa. Deshacer con la flecha la devuelve a la general (sin marca).

Confirmada por el usuario («si»).

Petición original: «¿tenemos forma de saber cuáles son los frames que tienen tiempo manual?». Tras explicar que hoy solo hay un recuento (que mezcla manuales y ajustadas al ritmo) y que un cambio desde el inspector no cuenta como manual para «Ajustar al ritmo», el usuario pide las dos cosas: marcarlas en el timeline y corregir el fallo del inspector.

### 2. Preguntas y respuestas
- **¿Cómo se marca en el timeline el tiempo de cada diapositiva?** → Icono junto a la duración: mano para las manuales, metrónomo para las ajustadas al ritmo; las que siguen la duración general, sin icono. Con tooltip.
- **¿Portada, créditos y textos llevan icono?** → No: solo fotos y collages, que son los que pueden seguir la general o el ritmo.
- **¿Se separa el recuento del inspector general?** → Sí: «N manuales · N al ritmo».
- **(Encontrado al probar) En modo collage, al reabrir la carpeta los collages reciben un identificador nuevo y se pierde cuáles ajustó el ritmo: salen como manuales y «Ajustar al ritmo» ya no los recalcula. ¿Se corrige aquí?** → Sí, guardándolo por posición en la secuencia (como ya se guarda su Mantener). Los proyectos ya guardados no se recuperan: hay que pulsar «Igualar duraciones» y luego «Ajustar al ritmo».

### 3. Fuentes analizadas
- `Model/SlideshowDocument.swift` (`rhythmItems`, `setDuration`, `setHold`, `applyRhythm`, guardado y carga del preset: `holdByRow` por posición, `SequenceItem` con `UUID()` nuevo al cargar), `Views/Modules/CollageView.swift` (`SequenceItem`), `Views/Modules/Slideshow/SlideshowInspector.swift` (recuentos de «duración propia», sliders Duración y Mantener que escribían directamente), `SlideshowTimelineView.swift` (bloque del timeline).

### 4. Decisiones
- Plan aprobado («si»). Sin commit.
- Publicado después, a petición del usuario («publica»), en la versión 3.18.0 con release en GitHub.
- `DurationSource` (`general`, `manual`, `rhythm`) sale de lo que ya se guardaba: tiempo propio + estar o no en `rhythmItems`. No hace falta guardar nada nuevo para las fotos.
- Iconos SF Symbols `hand.raised.fill` y `metronome`, con tooltip, en el timeline y en el recuento de Vídeo (`OwnDurationsRow`, compartido por los modos fotos y collage). El recuento cuenta solo las fotos marcadas del vídeo (antes contaba todas las entradas guardadas, también de fotos quitadas).
- `setPhotoDuration` y `setHold` sacan el elemento de `rhythmItems`; `applyRhythm` sigue escribiendo directo, así que el ritmo no se borra a sí mismo.
- Collages en el fichero como `collage:<posición>`; al cargar se traducen al identificador del collage. Los identificadores antiguos se descartan (no se pueden recuperar), así que esos collages salen como manuales.
- Comprobado sobre una copia de BOOK: «Ajustar al ritmo» guarda `collage:0…8`; tras quitar uno de la lista (manual) y otro con su Mantener (general) y reabrir, el timeline muestra la mano, los metrónomos y el collage general sin icono, y Vídeo dice «1 manual · 7 al ritmo».

### 5. Alternativas descartadas
- Marcar solo las manuales o usar colores en la cifra (el usuario prefiere los dos iconos).
- Icono también en portada, créditos y textos: siempre tienen tiempo propio, no aporta.
- Identificador estable para cada collage guardado en el fichero: más cambio para lo mismo; la posición ya es como se guarda su Mantener.
- Suponer que en los proyectos antiguos todos los collages con Mantener propio eran del ritmo: el usuario prefiere no suponerlo.

### 6. Pendiente de comprobar
- No se ha probado moviendo el slider del editor en la app (la corrección es una línea en `setPhotoDuration`/`setHold`).
- En bloques muy estrechos del timeline el icono quita sitio a la cifra (ya se partía antes).
- Tu BOOK real tiene la lista del ritmo con identificadores antiguos: saldrá con todos los collages como manuales hasta «Igualar duraciones» + «Ajustar al ritmo».

## 2026-10-24 — Saltos al estirar la duración de una diapositiva en el timeline

### 1. La petición tal como se ha entendido
Al arrastrar el asa del borde derecho de un bloque del timeline para alargar o acortar su duración, el bloque va dando saltos (adelante y atrás) mientras se mantiene pulsado el ratón. Debe seguir al ratón de forma estable, avanzando de 0,5 en 0,5 s como hasta ahora.

Causa encontrada en `SlideshowTimelineView.swift`: el arrastre mide cuánto se ha movido el ratón respecto al propio asa, y el asa se mueve con el borde del bloque al cambiar su duración. Cada cambio de anchura altera la medida del siguiente movimiento y el bloque rebota.

### 2. Preguntas y respuestas
- Ninguna: la causa se encontró en el código.

Confirmada por el usuario («si»), junto con la solución propuesta.

### 3. Fuentes analizadas
- `Views/Modules/Slideshow/SlideshowTimelineView.swift`: asa de duración de los bloques (`DragGesture` en coordenadas locales del asa, que se mueve con el borde), arrastre de pistas (`moveGesture`) y asas de recorte de pistas (mismo caso).

### 4. Decisiones
- `coordinateSpace: .global` en los tres arrastres: la ventana no se mueve, así que la distancia arrastrada es la real y no depende de la anchura que va tomando el bloque.
- Publicado después, a petición del usuario («publica»), en la versión 3.18.0 con release en GitHub.
- Se incluyen el arrastre y los recortes de las pistas de música aunque no se pidieron: es el mismo fallo (la pista o el asa se mueven bajo el ratón). Avisado al usuario.

### 5. Alternativas descartadas
- Un espacio de coordenadas con nombre en el contenido del timeline: también vale, pero el global basta porque solo se usan diferencias y el timeline no se desplaza mientras se arrastra.

### 6. Pendiente de comprobar
- No se ha podido probar arrastrando de verdad (no hay forma de simular el ratón desde aquí): compila, pero falta que el usuario lo pruebe.
- Si el timeline se desplazara solo mientras se arrastra (no lo hace hoy), la medida global no lo tendría en cuenta.

## 2026-10-24 — El timeline termina en el fin del vídeo

### 1. La petición tal como se ha entendido
El scroll del timeline del Slideshow acaba en la marca «Fin del vídeo», aunque alguna pista de música dure más: lo que pase de ahí no va a sonar.
- La regla, los bloques y los carriles de música se dibujan solo hasta el fin del vídeo; la parte de una pista que pase del final se corta (ya no se ve apagada como ahora).
- El «Hasta» de una pista que pase del final ya no se puede estirar en el timeline (su asa queda fuera): se ajusta desde el editor de la pista.
- Una pista con inicio fijo que empiece después del final no se verá en el timeline (sigue en la lista de Música).
- El texto «Fin del vídeo» pasa a la izquierda de la línea, para que quepa sin dejar hueco detrás.

### 2. Preguntas y respuestas
- **¿Qué se hace con la parte de las pistas que pasa del fin (y con su asa de Hasta)?** → Cortarla en el fin; el Hasta se ajusta desde el editor de la pista.

Confirmada por el usuario («si»).

### 3. Fuentes analizadas
- `Views/Modules/Slideshow/SlideshowTimelineView.swift` (anchura = `timelineExtent` = máximo entre vídeo y audio; hueco de 60 pt tras el contenido para el texto «Fin del vídeo»; `TrackBlock` con el tramo tras el fin apagado), `Model/SlideshowDocument.swift` (`audioExtent`, `timelineExtent`).

### 4. Decisiones
- Plan aprobado («dale»). Sin commit.
- Publicado después, a petición del usuario («publica»), en la versión 3.18.0 con release en GitHub.
- La anchura sale de `totalDuration`; los carriles se recortan con `.clipped()`. Se quitan `audioExtent`, `timelineExtent` y el sombreado del tramo que no suena (`videoEnd` de `TrackBlock`), que ya no se usaban o no se verían.
- El texto «Fin del vídeo» va a la izquierda de la línea y se quita el hueco de detrás. Las marcas de la regla (y de golpes) que caerían bajo el texto (80 pt) se omiten: en la captura el «0:50» se montaba con él. Decidido por mí.
- Comprobado con capturas sobre una copia de BOOK (dos pistas que pasan del final): las pistas se cortan en la línea y el texto ya no se monta con la regla.

### 5. Alternativas descartadas
- Dejar un margen de un par de segundos tras el fin para ver que la pista sigue (el usuario prefiere cortar justo en el fin).
- Fondo opaco detrás del texto para tapar las marcas: el panel es translúcido y el color no casaría igual en claro y oscuro.

### 6. Pendiente de comprobar
- No se ha probado arrastrando: una pista cuyo borde derecho queda fuera solo se recorta desde su editor.
- Una pista con inicio fijo después del final no aparece en el timeline (sí en la lista de Música).

## 2026-10-24 — Marcar en el timeline la parte de una pista que no suena porque entra otra

### 1. La petición tal como se ha entendido
En el timeline del Slideshow, el tramo del bloque de una pista que no se oye porque ya ha entrado la siguiente (desde el final de su cruce hasta su Hasta) se dibuja **rayado**:
- Rayas oscuras (negras semitransparentes), no rojas, para no confundirlo con una pista cuyo fichero no se encuentra (que ya va rayada en rojo).
- Sirve igual para cualquier tramo del bloque que no suene, también si una pista con inicio fijo corta a la anterior.
- El bloque sigue entero: se puede seleccionar, mover y estirar su Hasta como ahora.
- Lo que pase del fin del vídeo sigue cortado como en el cambio anterior.

Petición original: «¿podríamos marcar también de alguna forma la parte de pista que ya no va a sonar en el vídeo porque hay otra?» (captura: la primera pista sigue dibujada a todo color después del cruce con la segunda).

### 2. Preguntas y respuestas
- **¿Cómo se marca la parte que no suena?** → Rayada.

Confirmada por el usuario («si»).

### 3. Fuentes analizadas
- `Views/Modules/Slideshow/SlideshowTimelineView.swift` (`lanes`, `fillerRanges`, `TrackBlock`), `Views/Shared/Theme.swift` (`MissingStripes`), `Model/SlideshowDocument.swift` (`audioSegments`).

### 4. Decisiones
- Plan aprobado («si»). Sin commit.
- Publicado después, a petición del usuario («publica»), en la versión 3.18.0 con release en GitHub.
- Tramos sin sonar = el bloque principal menos los tramos de esa pista en `audioSegments` (incluido su cruce de salida), con 0,05 s de margen para no dibujar astillas.
- `Stripes` (color y opacidades) pasa a ser la base de `MissingStripes` (rojas) y de la nueva `SilentStripes` (negras), para no duplicar el dibujo.
- Las rayas van encima del bloque sin capturar el ratón: mover, seleccionar y estirar no cambian.
- Comprobado con capturas en claro y oscuro sobre una copia de BOOK: la primera pista sale rayada desde el final de su cruce con la segunda hasta el fin del vídeo.

### 5. Alternativas descartadas
- Oscurecer el tramo o recortar el bloque (el usuario prefiere rayado; recortar quitaría el asa del Hasta).
- Rayas rojas como las de fichero no encontrado: se confundirían.

### 6. Pendiente de comprobar
- Con «Repetir la lista» o pistas que se repiten, solo se raya el bloque principal; las vueltas atenuadas siguen como estaban.

## 2026-10-27 — El fundido final de la música, al acabar el vídeo aunque la pista dure más

### 1. La petición tal como se ha entendido
Revisar que el fundido final de la música (Música → Opciones, «Fundido al final») se haga al acabar el vídeo, aunque la pista que suena dure más.

Revisión hecha:
- **Caso normal (bien)**: la última pista que suena se corta en el fin del vídeo y baja en los últimos segundos indicados. Medido sobre una vista previa de una copia de BOOK (52,4 s, fundido 3 s): −11 / −13 dB hasta el segundo 49, −15 dB en el 50, −23 dB en el 51 y −35 dB en el 52.
- **Fallo encontrado**: si hay una pista con inicio fijo que empieza en el fin del vídeo o después (por ejemplo, porque se acortó el vídeo), el fundido final se le asigna a esa pista (que no llega a sonar) y la que de verdad suena al final se corta en seco. Además, a esa última se le quita su fundido porque «la siguiente no llega a entrar».

Propuesta de corrección (en `AudioPlan.build`):
- Las pistas que empiezan en el fin del vídeo o después no cuentan para los cruces ni para el fundido final (no suenan).
- El fundido final se aplica a todas las que estén sonando al acabar el vídeo (si una ya estaba saliendo en un cruce más largo, se queda con el más largo).
- Test nuevo con estos casos.

### 2. Preguntas y respuestas
- Ninguna por ahora: la revisión responde a lo pedido y la corrección es la consecuencia directa.

Confirmada por el usuario («si»), junto con la corrección propuesta.

### 3. Fuentes analizadas
- `CaobaCore/Audio/AudioPlan.swift` (`build`: el fundido final solo iba al último segmento, que podía ser uno de duración 0 que luego se descartaba), `CaobaCore/Audio/AudioMuxer.swift` (rampas: la de salida termina en el `end` del segmento, que ya es el fin del vídeo), configuración de BOOK (dos pistas con inicio fijo, fundido 3 s, lista en bucle).

### 4. Decisiones
- Sin commit.
- Publicado después, a petición del usuario («publica»), en la versión 3.18.1 con release en GitHub.
- Se descartan las pistas que empiezan a 0,05 s o menos del fin (mismo margen con el que ya se quitaban los tramos diminutos), antes de calcular los cruces.
- El fundido final va a todos los tramos que llegan al fin, con `max(su salida, fundido final)`.
- Test nuevo («Fundido final al acabar el vídeo aunque una pista con inicio fijo empiece después»); 162 tests en verde.
- Comprobado con una copia de BOOK a la que se añadió una tercera pista con inicio en 70 s (vídeo de 52,4 s): con la 3.18.0 el final se queda en −12/−13 dB hasta el último segundo (corte en seco); con la corrección baja a −15, −23 y −35 dB en los segundos 50, 51 y 52.

### 5. Alternativas descartadas
- Avisar en la app de las pistas que empiezan después del fin en lugar de corregir el cálculo: el timeline ya no las enseña, y el fundido debe salir bien igualmente.

### 6. Pendiente de comprobar
- Nada más en el caso normal (ya funcionaba y se midió).

## 2026-10-28 — «Segundos por foto» con tiempos más pequeños

### 1. La petición tal como se ha entendido
En Slideshow, modo Fotos, se podrán poner tiempos por foto mucho más cortos, igual que se hizo con «Aparición» en collage:

- **Segundos por foto** (pestaña Vídeo): mínimo 0,1 s en lugar de 1 s, con pasos de 0,1 s. El máximo sigue en 15 s.
- **Duración de cada foto**:
  - En el inspector: mínimo 0,1 s y pasos de 0,1 s. El máximo sigue en 30 s.
  - Al estirar la foto en el timeline: lo mismo, mínimo 0,1 s y pasos de 0,1 s.
  - Portada, créditos, textos y collages mantienen sus mínimos de ahora.
- **Ajustar al ritmo**: una foto puede quedarse en 0,1 s en lugar de 1 s. Así, con «1 golpe por foto», la foto cambia de verdad en cada golpe. Nunca se corta a mitad de golpe.
- **Transiciones**: al generar el vídeo y la vista previa, la transición de entrada de una foto se acorta sola si dura más que lo que se ve esa foto. Los ajustes guardados no cambian. Así no hay saltos cuando la siguiente foto entra antes de que esta termine de aparecer.

### 2. Preguntas y respuestas
- **¿Hasta qué mínimo debe bajar «Segundos por foto»?** (hoy 1 s, pasos de 0,5) → 0,1 s, igual que «Aparición».
- **¿Bajar también a 0,1 s la duración de cada foto (inspector y estirar en el timeline)?** (hoy 0,5 s, pasos de 0,5) → Sí: mínimo 0,1 s y pasos de 0,1 en los dos sitios.
- **Si la transición dura más que la foto (p. ej. 0,2 s de foto con 1 s de fundido), ¿qué se hace?** → Acortarla sola al generar: la transición de entrada de una foto nunca dura más que lo que se ve esa foto. Los ajustes del usuario no cambian.
- **¿Bajar también el mínimo de «Ajustar al ritmo» (hoy 1 s)?** → Sí, a 0,1 s, para que «1 golpe por foto» cambie de foto en cada golpe.

Confirmada por el usuario («sí, publica al finalizar»): se publica al acabar.

Plan aprobado por el usuario («dale»).

### 3. Fuentes analizadas
- `Views/Modules/Slideshow/SlideshowInspector.swift` (deslizadores «Segundos por foto», 1–15 en pasos de 0,5, y «Duración» de la foto, 0,5–30 en pasos de 0,5), `Model/SlideshowDocument.swift` (`setDuration`: mínimo 0,5 y redondeo a medios segundos para todo; `applyRhythm`: mínimo 1 s por foto), `CaobaCore/Slideshow/SlideshowSpec.swift` (`SlideshowTimeline.init(durations:transitions:)`: no comprobaba que la transición cupiera en la foto), `CaobaCore/Slideshow/RhythmPlanner.swift` (densidad mínima 1 golpe; sin música usa el objetivo acotado al mínimo).

### 4. Decisiones
- Sin commit hasta acabar; el usuario pidió publicar al finalizar.
- Publicado después, a petición del usuario («publica al finalizar»), en la versión 3.19.0 con release en GitHub.
- Deslizadores a `0.1...15` y `0.1...30`, paso 0,1.
- `setDuration`: las fotos redondean a décimas con mínimo 0,1 s; portada, créditos, textos y collages siguen con 0,5 s y medios segundos (no se pidió y en ellos un tiempo tan corto no tiene sentido).
- `applyRhythm`: mínimo 0,1 s por foto. Arregla también el caso sin música, donde un valor general de 0,3 s subía a 1 s.
- El recorte de la transición va en `SlideshowTimeline.init` (`min(transición, duración)`): de ahí salen el vídeo, la vista previa y el timeline de la app, así que todo cuadra con un solo cambio. Los ajustes guardados no cambian.
- Tests nuevos: «Fotos más cortas que su transición…» (Transiciones) y «Fotos muy cortas: con mínimo de 0,1 s…» (RhythmPlanner). 164 tests en verde.
- Comprobado generando una vista previa de una copia de BOOK con 0,2 s por foto y fundido de 1 s: las fotos cambian cada 0,2 s con fundidos cortos y sin saltos (hoja de contactos a 10 fps).

### 5. Alternativas descartadas
- Avisar en el inspector cuando la transición dura más que la foto, sin tocarla: el usuario prefirió que se acorte sola.
- Bajar solo el valor general y dejar la foto suelta en 0,5 s: no podría ponerse a mano lo mismo que el valor general.
- Mantener el mínimo de 1 s en el ritmo: «1 golpe por foto» seguiría saliendo cada 2 golpes a 120 ppm.
- Corte seco (0 s) como mínimo: igual que con «Aparición», se queda en 0,1 s.

### 6. Pendiente de comprobar
- `RhythmPlanner` calcula dónde cae cada corte con la transición sin recortar; con fotos más cortas que su transición, el corte puede quedar unas centésimas desplazado del golpe.
- En el timeline, una foto de 0,1 s mide 4 puntos y es difícil de pulsar o estirar.

## 2026-10-28 — Previsualización de fotos a pantalla grande con Anterior/Siguiente y casilla

### 1. La petición tal como se ha entendido
Se cambia la previsualización de la lista de fotos, la que se abre con el botón de cada fila. Como esa lista es la misma en todos los módulos, el cambio llega a todos: Slideshow (modo Fotos), Procesador, Marca de agua, Contact Sheet, Renombrar, Collage y Metadatos.

- **Tamaño**: la hoja se abre ocupando toda la ventana de CAOBA, con un margen pequeño. No es una pantalla completa aparte.
- **Foto original**: se ve la foto a su resolución real, ajustada al espacio. Ya no es una miniatura de 2000 px como máximo.
- **Anterior / Siguiente**: dos botones para recorrer todas las fotos de la lista, en su orden y con el filtro de orientación aplicado. También pasa por las desmarcadas. En la primera foto, «Anterior» queda desactivado; en la última, «Siguiente».
- **Casilla**: marca o desmarca la foto de la selección directamente. Es lo mismo que la casilla de su fila, y la lista se actualiza al momento.
- **Información**: el nombre del fichero y la posición («3 de 24»).
- **Teclado**: ← y → para ir a la anterior y la siguiente, espacio para marcar o desmarcar y Esc para cerrar.

### 2. Preguntas y respuestas
- **¿Solo en Slideshow (modo Fotos) o en todos los módulos que usan la lista de fotos?** (la previsualización es de la lista compartida `FileListView`) → En todos.
- **¿Hasta dónde llega «el mayor espacio posible»?** → Toda la ventana de CAOBA (la hoja toma el tamaño de la ventana menos un margen pequeño), no pantalla completa aparte.
- **¿Qué fotos recorren Anterior/Siguiente?** → Todas las de la lista (en su orden y con el filtro de orientación), también las desmarcadas, para poder volver a marcarlas.
- **¿Atajos de teclado?** → Sí: ← / → para anterior y siguiente, espacio para marcar o desmarcar la foto, Esc para cerrar.

Confirmada por el usuario («sí, publica al finalizar»): se publica al acabar.

Plan aprobado por el usuario («si»).

### 3. Fuentes analizadas
- `Views/Shared/FileListView.swift` (lupa de cada fila → `PhotoPreviewSheet`: hoja de 700×500 mínimo, miniatura de 2000 px, solo nombre y «Cerrar»; la lista la usan Slideshow, Collage, Contact Sheet, Procesador, Marca de agua, Renombrador y Metadatos), `Model/AppState.swift` (`files` ya filtrado por orientación y en el orden de la lista, `excludedNames`, `toggle`, `--state` y capturas con `capture.sheets`), `CaobaCore/Thumbnails/ThumbnailProvider.swift` (`makeThumbnail` con orientación EXIF; con un máximo enorme da la foto a su resolución real).

### 4. Decisiones
- Sin commit hasta acabar; el usuario pidió publicar al finalizar.
- Publicado después, a petición del usuario («publica al finalizar»), en la versión 3.20.0 con release en GitHub.
- `PhotoViewerSheet` nuevo en `Views/Shared/PhotoViewerSheet.swift` sustituye a `PhotoPreviewSheet` (borrada: nadie más la usaba).
- Tamaño medido al abrir (`PhotoViewerTarget`): contenido de la ventana principal menos 40 puntos, con un mínimo de 700×500.
- Carga en dos pasos (1600 px y luego la original) con `.task(id:)`: al pasar de foto se cancela la carga anterior y nunca se queda en blanco.
- La casilla y los botones leen y cambian `AppState` directamente, así que la lista de fondo y el contador cambian a la vez.
- Espacio con un botón oculto con atajo: marca o desmarca aunque el foco esté en otro control.
- `--state preview.photo=N` para capturas (abre el visor un segundo después de tener la lista: pedido antes, la hoja se perdía).
- Comprobado con capturas en oscuro (foto 3, horizontal) y claro (foto 1, vertical, «Anterior» desactivado): la hoja ocupa la ventana y la foto llena el alto.

### 5. Alternativas descartadas
- Solo en Slideshow: la lista es compartida y el visor sirve igual en todos los módulos.
- Pantalla completa aparte: el usuario prefirió la ventana de CAOBA.
- Recorrer solo las marcadas: no se podría volver a marcar una desmarcada por error.
- Cargar solo la original: con fotos grandes, al pasar rápido se quedaría un momento vacío.

### 6. Pendiente de comprobar
- Teclado (← → espacio Esc) y clics en Anterior, Siguiente y la casilla: no se pueden simular aquí (sin permiso de accesibilidad para enviar teclas).
- Memoria con fotos muy grandes (p. ej. 50 MP, unos 200 MB descomprimida mientras se ve).
- Con el visor abierto, la app de pruebas no se cerraba sola tras la captura (igual que pasaba con la hoja anterior); revisar si ⌘Q con el visor abierto funciona.

## 2026-11-03 — Borrar el destino al cambiar la carpeta de origen

### 1. La petición tal como se ha entendido
Al elegir una carpeta de origen **distinta** de la que había (con «Elegir carpeta», arrastrándola o desde las recientes), se borra todo destino anterior, para que no se pueda pisar sin querer el resultado generado con otra carpeta:
- **Fichero de destino** (Slideshow y Contact Sheet): queda vacío. Hay que volver a elegir dónde guardar antes de generar.
- **Carpeta de destino**: queda vacía, ya no pasa sola a `origen/caoba`.
  - Collage: no deja generar hasta pulsar «Elegir…».
  - Procesador, Marca de agua y Renombrador: con «Copias nuevas» se ve «Misma carpeta (con sufijo)» y se puede generar enseguida; las copias van junto a los originales con sufijo.
- Si se vuelve a elegir la misma carpeta que ya estaba abierta, el destino se conserva.

Confirmada por el usuario («correcto»).

### 2. Preguntas y respuestas
- **En los módulos que guardan en una carpeta (Collage, Procesador, Marca de agua, Renombrador), al cambiar de origen, ¿se mantiene el destino automático `origen/caoba` o se deja vacío para que haya que elegirlo?** → Vacío (opción 2).
- **En Procesador, Marca de agua y Renombrador, el destino vacío ya significa «Misma carpeta (con sufijo)». ¿Se deja así o se obliga a elegir carpeta también ahí?** → Se deja así (opción 1): vacío equivale a «Misma carpeta (con sufijo)». Solo el Collage obliga a elegir.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Model/AppState.swift` (`selectSourceFolder` pone `destinationFolder = origen/caoba` y no toca `destinationFile`, que comparten Slideshow y Contact Sheet), `Views/Shared/DestinationBar.swift` (con `destinationFolder` vacío y «Copias nuevas» muestra «Misma carpeta (con sufijo)»), `Views/Modules/CollageView.swift` (`canRun` exige `destinationFolder`).

Plan aprobado por el usuario («apruebo»).

### 4. Decisiones
- En `AppState.selectSourceFolder`, si la carpeta nueva es distinta de la abierta (comparando `standardizedFileURL`), `destinationFolder` y `destinationFile` pasan a `nil`. Se quita el destino por defecto `origen/caoba`.
- Volver a elegir la misma carpeta conserva el destino: no hay riesgo de pisar nada de otra carpeta y evita volver a elegirlo sin motivo.
- Procesador, Marca de agua y Renombrador: el botón «Abrir» del aviso final usa `destinationFolder ?? sourceFolder`. Con la carpeta de salida vacía las copias van junto al original, así que lo que hay que abrir es el origen.
- README y `docs/documentacion.md` actualizados. El `CHANGELOG.md` no tiene sección de cambios sin publicar: la entrada se añade al sacar versión.
- Sin commit hasta que lo pida el usuario.
- Publicado después, a petición del usuario («haz commit y publica»), en la versión 3.20.1 con release en GitHub.
- Comprobado: compila (`xcodebuild … build`) y pasan los 164 tests de `CaobaCore`.

### 5. Alternativas descartadas
- Mantener `origen/caoba` como destino automático (lo que había): el usuario prefirió dejarlo vacío.
- Obligar a elegir carpeta también en Procesador, Marca de agua y Renombrador: el destino vacío ya significa «Misma carpeta (con sufijo)», que es seguro porque no pisa nada, y obligar a elegir se habría cargado esa opción.
- Borrar el destino aunque se vuelva a elegir la misma carpeta: no evita ningún riesgo y obliga a elegirlo otra vez.

### 6. Pendiente de comprobar
- Probar en la app: generar un Slideshow, cambiar de carpeta y ver que «Generar vídeo» pide destino; lo mismo con el Contact Sheet y el Collage.
- Las capturas del Collage con `--folder` saldrán ahora con «Elige una carpeta» y Generar desactivado.

## 2026-11-03 — Fechas entre llaves en el patrón del Renombrador

### 1. La petición tal como se ha entendido
En el modo «Patrón» del Renombrador, las fechas pasan a escribirse entre llaves, igual que las demás variables: `{YYYY}` año, `{MM}` mes, `{DD}` día, `{hh}` hora, `{mm}` minuto y `{ss}` segundo (siguen distinguiendo mayúsculas: `{MM}` mes, `{mm}` minuto). Fuera de las llaves, el texto se deja tal cual: «EMMA_{n}» da «EMMA_01» y «JESSICA» no se toca. Los tokens sueltos de antes (`YYYY`, `MM`…) dejan de ser variables. Se actualizan la ayuda bajo el campo, los tests y la documentación. Los rótulos `{fecha}` del Slideshow siguen funcionando igual.

Confirmada por el usuario («si»).

### 2. Preguntas y respuestas
- **¿Fechas con llaves como las demás variables (`{YYYY}`) o con corchetes (`[YYYY]`)?** → Con llaves (opción 1).

### 3. Fuentes analizadas
- `CaobaCore/Sources/CaobaCore/Renaming/Renamer.swift` (`expand` sustituye `YYYY MM DD hh mm ss` sueltos en todo el patrón, así que el texto fijo «EMMA» o «JESSICA» se come el mes o los segundos; `patternNeedsDate` busca esos mismos tokens), `CaobaApp/Sources/Views/Modules/RenamerView.swift` (ayuda «Variables: … y fecha YYYY MM DD hh mm ss»; el patrón no se guarda en el `.caoba`, así que no hay patrones antiguos que convertir), `CaobaApp/Sources/Model/SlideshowDocument.swift` y `Views/Modules/Slideshow/TextPreviewPanel.swift` (los rótulos con `{fecha}` cambian `{fecha}` por `YYYY` solo para que `gatherInfo` lea la fecha: hay que adaptarlo), `CaobaCore/Tests/CaobaCoreTests/RenamerTests.swift`.

Plan aprobado por el usuario («si»).

### 4. Decisiones
- `Renamer.dateTokens` (`{YYYY} {MM} {DD} {hh} {mm} {ss}`) es la única lista de variables de fecha: la usan `expand` y `patternNeedsDate`. La fecha se sigue sustituyendo antes que `{nombre}`.
- Los tokens sueltos de antes dejan de ser variables, sin compatibilidad: era justo lo que causaba el fallo, y el patrón no se guarda, así que no hay patrones antiguos.
- Los rótulos `{fecha}` del Slideshow cambian `{fecha}` por `{YYYY}` (antes `YYYY`) para que `gatherInfo` siga leyendo la fecha.
- Ayuda del campo actualizada en español y en inglés (`Localizable.xcstrings`).
- Tests: los tres existentes pasan a llaves y hay uno nuevo con texto fijo («EMMA_jessica_{n}», `YYYYMMDD` sin llaves). Pasan los 165 tests y la app compila.
- `CHANGELOG.md` al publicar. Sin commit hasta que lo pida el usuario.
- Publicado después, a petición del usuario («haz commit y publica»), en la versión 3.20.2 con release en GitHub.

### 5. Alternativas descartadas
- Corchetes (`[YYYY]`): el usuario prefirió llaves, igual que las demás variables.
- Aceptar también los tokens sueltos: el fallo seguiría.

### 6. Pendiente de comprobar
- Probar en la app el Renombrador con «EMMA_{n}» y con `{YYYY}-{MM}-{DD}`, y un rótulo `{fecha}` en el Slideshow.

## 2026-11-08 — Recuperación de fotos borradas con PhotoRec

### 1. La petición tal como se ha entendido
Nuevo módulo **«Recuperar fotos»** en CAOBA (macOS), con PhotoRec 7.2 empaquetado, para recuperar fotos y vídeos borrados de tarjetas sin usar el Terminal.

- **Disco**: lista solo discos externos físicos (DiskArbitration / `diskutil … external physical`) con nombre, tamaño y sistema de archivos; nunca el disco interno; se refresca al conectar o quitar tarjetas.
- **Opciones**: sistema de archivos «FAT/exFAT/NTFS/HFS+ (Other)» por defecto o ext2/3/4 (`options,mode_ext2`); ámbito «Solo espacio libre» o «Toda la tarjeta» con explicación (el primero solo en FAT/exFAT; en el resto se ofrece solo «Toda la tarjeta» y se explica por qué); tipos JPG, RAW (CR2, CR3, NEF, ARW, DNG, RAF, ORF), HEIC, vídeo (MOV, MP4) o todos; carpeta de destino que no esté en la tarjeta, con aviso si el espacio libre es menor que lo que se va a analizar.
- **Ejecución**: desmonta la tarjeta sin expulsarla; pide la contraseña con el diálogo de macOS; un script root lanza PhotoRec sin interfaz (`/log /d … /cmd /dev/rdiskN …`, sintaxis comprobada en el código de 7.2) sobre el dispositivo en bruto; cancelación con un fichero de aviso que vigila el script, sin pedir otra vez la contraseña; al acabar, los ficheros pasan a ser del usuario y la tarjeta se vuelve a montar. Nunca se escribe en la tarjeta. Guía de «Acceso total al disco» solo si la prueba demuestra que hace falta. Todo detrás de un componente intercambiable para pasar a un helper SMAppService con Developer ID.
- **Progreso**: vigila `recup_dir.*` y el log: total y por tipo, tiempo y estado; errores explicados para quien no es técnico.
- **Resultados**: cuadrícula de miniaturas perezosa (QuickLook, con RAW y vídeo) que aguante miles de ficheros, vista ampliada y filtro por tipo.
- **Ordenar por fecha**: fecha EXIF (`DateTimeOriginal`) con ImageIO y de creación en vídeo con AVFoundation; COPIA a una carpeta elegida en `AAAA/MM-DD/AAAA-MM-DD_HHMMSS.ext`, con colisiones resueltas y `sin_fecha/` para lo que no la tenga; resumen al acabar.
- **Empaquetado**: script reproducible que descarga TestDisk 7.2 (suma comprobada), compila PhotoRec universal (arm64 + x86_64) sin ntfs-3g ni e2fsprogs y con libjpeg, y lo deja como recurso firmado con Hardened Runtime.
- **GPL**: licencia y versión dentro de la app, aviso en «Acerca de» y en el módulo, y el código fuente (más el script) adjunto a cada release de GitHub por `make-release.sh`.
- **Código**: inglés y `camelCase` como el resto de CAOBA, comentarios en español; la lógica que se puede probar (orden de PhotoRec, lectura del log, fechas, organizador) en `CaobaCore`, solo macOS, con tests.
- **Entrega**: por fases con confirmación al final de cada una; en `main` pero oculto en la barra lateral hasta acabar; publicación al final.
- **Pruebas**: tests unitarios del constructor de la orden, del lector de fechas y del organizador; prueba manual con una imagen de disco con fotos borradas (se explicará cómo crearla).

Confirmada por el usuario («es correcto»), con un añadido: **por defecto la herramienta está enfocada a fotógrafos** (como Wondershare Recoverit), aunque haya opción para recuperar otros tipos de fichero. Queda así:
- Por defecto se recuperan **fotos y vídeos de cámara**: JPG, HEIC, TIFF, RAW de todas las marcas que reconoce PhotoRec 7.2 (CR2, CR3, CRW, NEF, ARW, DNG, PEF, RAF, ORF, RW2, MRW…) y vídeo (MOV, MP4, MTS/M2TS, AVI…). Se pueden afinar por grupos (JPG, RAW, HEIC, vídeo).
- Una opción aparte, desmarcada, **«Otros archivos»**, añade el resto de tipos que conoce PhotoRec (documentos, audio, comprimidos…).
- Comprobado en el código de 7.2: los RAW tipo TIFF (CR2, NEF, ARW, DNG, PEF) van en la familia `tif`; CR3 y HEIC en `mov`; RAF, ORF, RW2, MRW y CRW tienen familia propia. `fileopt` selecciona por familia, no por extensión.

Plan por fases aprobado por el usuario («si»): (1) PhotoRec dentro de la app, (2) lógica en `CaobaCore` con tests, (3) discos y ejecución, (4) interfaz de recuperación, (5) resultados y orden por fecha, (6) cierre.

Petición original: integrar en CAOBA un frontal de PhotoRec (TestDisk, GPL) empaquetado en la app para recuperar fotos de tarjetas SD sin Terminal: selección de disco externo, opciones, ejecución con privilegios, progreso, resultados con miniaturas y organización por fecha EXIF. Trabajo por fases con confirmación en cada una.

### 2. Preguntas y respuestas
- **¿Cómo se obtienen los permisos de administrador para leer `/dev/rdiskN`?** (1: diálogo de contraseña de macOS con `do shell script … with administrator privileges` y un script root que lanza PhotoRec, vigila un fichero de cancelación y devuelve los ficheros al usuario; 2: helper SMAppService + XPC, que exige Developer ID; 3: `AuthorizationExecuteWithPrivileges`, obsoleto) → Opción 1, detrás de un componente con interfaz propia para poder pasar a la 2 con Developer ID.
- **Nombres en el código: español en `snake_case` (como pedía el encargo), español en `camelCase` o inglés en `camelCase` como el resto de CAOBA?** → Inglés y `camelCase`, como el resto de CAOBA (opción 3); comentarios en español.
- **¿Cómo se ofrece el código fuente de PhotoRec (GPL)?** (1: adjunto a cada release de GitHub con el script de compilación, enlazado desde «Acerca de» y el módulo; 2: dentro de la app; 3: ambas) → Opción 1.
- **¿Qué se hace con el módulo mientras está a medio hacer?** (1: en `main` pero oculto en la barra lateral hasta acabar, activable en local; 2: rama aparte; 3: visible como beta) → Opción 1.
- **¿Con qué librerías se compila PhotoRec?** (1: sin ntfs-3g ni e2fsprogs, «Solo espacio libre» para FAT/exFAT y «Toda la tarjeta» para el resto; 2: con ambas) → Opción 1, con libjpeg (recomendada en ambas).

### 3. Fuentes analizadas
- `project.yml` (macOS 14, Swift 6 con concurrencia estricta, sin sandbox, Hardened Runtime, firma ad hoc `-`, xcodegen), decisión P6 (distribución fuera del App Store, sin sandbox), `Tools/make-release.sh` (DMG en GitHub, binario universal, firma ad hoc salvo `CAOBA_SIGN_IDENTITY`, notarización opcional con `CAOBA_NOTARY_PROFILE`), `Tools/fetch-exiftool.sh` y `CaobaCore/ShutterCount/ShutterCountReader.swift` (precedente de herramienta externa empaquetada y lanzada con `Process`), `Model/Module.swift` (módulos de la barra lateral), `CaobaCore/Thumbnails/ThumbnailProvider.swift` (miniaturas con ImageIO y caché), `Model/JobRunner.swift` y `Views/Shared/ProgressSheet.swift`.
- Equipo: sin identidad de firma Developer ID en el llavero (`security find-identity` → 0). PhotoRec 7.2 (febrero de 2024) instalado con Homebrew, compilado sin ext2fs, ntfs, ewf ni libjpeg.
- Repositorio público en GitHub sin fichero de licencia.

### 4. Decisiones
**Fase 1 (PhotoRec dentro de la app), 08-11-2026:**
- `Tools/build-photorec.sh`: TestDisk 7.2 (SHA-256 igual que la fórmula de Homebrew) y libjpeg 9f de la IJG (SHA-256 fijada al descargarla por HTTPS), libjpeg estática, PhotoRec solo CLI (`--without-ncurses --disable-qt`) sin ntfs-3g, e2fsprogs, ewf ni reiserfs, arm64 + x86_64 con mínimo macOS 14 y `lipo`. El script comprueba que solo se enlazan librerías del sistema.
- libjpeg 9f y no la 10 (la que trae ahora Homebrew): la 9f es la que había cuando salió TestDisk 7.2 y no necesita cmake ni nasm, como libjpeg-turbo.
- El binario, `VERSION`, `COPYING` y `LICENSE-libjpeg` van en la app (`Resources/photorec`); los tarballs y una copia del script van a `Vendor/photorec-source`, fuera de la app, y `make-release.sh --publish` los adjunta a la release (respuesta 3). Si PhotoRec está en la app y falta su código fuente, la release se para.
- Firma: `make-release.sh` firma PhotoRec aparte y antes de la app con hardened runtime (`--deep` no firma ejecutables sueltos en Resources). Probado con firma ad hoc y `runtime`: funciona en arm64 y en x86_64 con Rosetta.
- Créditos en `Resources/{es,en}.lproj/Credits.html`, que el panel estándar «Acerca de» enseña solo: PhotoRec, licencia, enlace a las releases con el código y la frase de la IJG que exige la licencia de libjpeg.
- La CI compila también PhotoRec, para que la compilación de la app se pruebe con él dentro.
- Sintaxis de `/cmd` comprobada en el código de 7.2 y probada con una imagen FAT32: documentada en `docs/documentacion.md`. Hallazgos que condicionan las fases siguientes: la carpeta que contiene `recup_dir` tiene que existir; `photorec.log` se escribe en la carpeta de trabajo; el código de salida es 0 aunque falle (errores desde el log); `fileopt` va por familia (`tif` incluye CR2/NEF/ARW/DNG/PEF y `mov` incluye MP4/HEIC/CR3); 500 ficheros por `recup_dir.N`; PhotoRec deja `report.xml` y miniaturas `t*.jpg` de los JPG.
- El interruptor que oculta el módulo pasa a la fase 4: hasta entonces no hay módulo que ocultar.

**Fase 2 (lógica en `CaobaCore`), 08-11-2026:**
- Todo en `CaobaCore/Recovery`: `RecoveryFileGroup`, `PhotoRecCommand` (+ `PhotoRecOptions`, `RecoveryFileSystem`, `RecoveryScope`), `PhotoRecReport` (+ `PhotoRecProblem`), `RecoveredFiles`, `CaptureDateReader`, `PhotoOrganizer`. Nueva fase de progreso `organizingFiles` («Ordenando por fecha…»).
- Sin `#if os(macOS)`: el código solo usa Foundation, ImageIO y AVFoundation, que existen en iOS; lo que es solo de Mac (lanzar PhotoRec, discos) irá en la app.
- Grupos y familias: JPG → `jpg`; RAW → `tif crw raf orf rw2 mrw x3f raw mov` (`mov` por CR3); HEIC → `mov`; vídeo → `mov m2ts ts riff mpg mkv mxf mlv r3d dv`. Probado con el binario: 46 firmas activas y sin «Syntax error». Como las familias se solapan, lo recuperado se clasifica por extensión y lo que no es de ningún grupo cuenta como «Otros».
- «Otros archivos» activa todas las familias (`everything,enable`) en lugar de calcular «todo menos los grupos no elegidos»: es lo que se espera de esa casilla y evita listas largas.
- `/logname <salida>/photorec.log` además de `/log`: el log queda junto a los resultados y no depende de la carpeta de trabajo del proceso (comprobado).
- Errores: se sacan del log y de la salida estándar con los textos exactos de 7.2; los de escritura se distinguen por el `strerror` del final (sin espacio, sin permiso, no existe).
- Miniaturas `t*.jpg` y `report.xml` no cuentan como recuperados.
- Fecha: solo metadatos, nunca la del fichero (PhotoRec la cambia: a los JPG les pone la del EXIF). Organizador en hora local; `sin_fecha` en español también con la app en inglés.
- Sin porcentaje de avance: PhotoRec no dice por qué sector va en el log mientras trabaja. El progreso será recuento por tipo y tiempo transcurrido.
- Tests (15 nuevos, 180 en total): orden por defecto, ext + toda la tarjeta, familias sin repetir, «Otros», opciones inválidas, familias existentes, PhotoRec real sobre una imagen en bruto (se salta si no está compilado), log correcto, fallos de escritura, otros errores, listado y recuento, fechas de foto y vídeo, rutas y organizador.
- Las traducciones al inglés de los textos nuevos de la app se harán todas en la fase 6.

**Fase 3 (discos y ejecución), 08-11-2026:**
- `ExternalDiskMonitor` con DiskArbitration (notificaciones de aparecer, desaparecer y cambiar) en lugar de `diskutil list -plist external physical` a intervalos: se entera al momento y no lanza procesos. Filtro comprobado con un volcado real: entero, no interno, no virtual, no contenedor APFS sintetizado, no del volumen de arranque; imágenes de disco solo con `caoba.dev.recoveryDiskImages`. Probado con un arnés: sin el ajuste no ofrece nada en este Mac; con él, la imagen de prueba sale como «PRUEBA», MS-DOS (FAT32), con espacio libre disponible, montada o sin montar.
- `DiskMounter` con `diskutil unmountDisk`/`mountDisk` en lugar de DiskArbitration (`DADiskUnmount`): mismo resultado sin root, más simple y con el motivo del fallo en texto.
- Lanzador con `NSAppleScript` dentro de la app y no `osascript` como proceso aparte: así el diálogo dice «CAOBA» y no «osascript». Se ejecuta en una cola global porque bloquea hasta que PhotoRec acaba.
- Script de root sin fichero en disco: va entero dentro del `do shell script`, así no hay un `.sh` que otro proceso pudiera cambiar entre que se escribe y se ejecuta. Vigila también el PID de la app para no dejar PhotoRec corriendo como root si la app se cierra.
- Fichero de cancelación dentro de la carpeta de salida (`.caoba-cancelar`): es del usuario, root solo lo mira.
- Prueba como root hecha por el usuario con el AppleScript generado por el código: diálogo correcto, `/dev/rdisk7` en solo lectura, HEIC idéntico al original, ficheros devueltos al usuario y sin necesidad de «Acceso total al disco».
- Hallazgo en esa prueba: el JPG borrado ya no estaba porque la imagen se había montado antes (para volcar DiskArbitration) y macOS escribió en el espacio libre. Comprobado con una copia en bruto. Consecuencias: la receta de prueba pasa a `hdiutil attach -nomount` y la interfaz tendrá que avisar de dejar de usar la tarjeta.
- Tests nuevos (17 en recuperación): comillas de shell y AppleScript (ida y vuelta con `osascript`) y el script de root ejecutado con `/bin/sh` sin root: recupera, escribe el código, y con el aviso de cancelación para PhotoRec (imagen dispersa de 4 GB) sin darlo por bueno.

### 6. Pendiente de comprobar
- Con una tarjeta y un lector reales: que el filtro de DiskArbitration la ofrece (protocolo USB o Secure Digital) y que `unmountDisk` funciona con el Finder abierto en ella.
- macOS monta solo las tarjetas al meterlas y puede escribir en ellas (`.fseventsd`, Spotlight). Una opción para más adelante: bloquear el montaje automático mientras el módulo está abierto (`DARegisterDiskMountApprovalCallback`). No está en el plan; decidir con el usuario.

**Fase 4 (interfaz de recuperación), 08-11-2026:**
- `RecoverySession` en `AppState` y no en la vista: la búsqueda puede durar una hora y no debe perderse al cambiar de módulo.
- Arranque real detectado por el fichero de salida del script de root, no por tiempo: así «Esperando la contraseña…» dura lo que tarde el usuario y el cronómetro empieza con PhotoRec. El ejecutor distingue «diálogo cerrado» (`.notAuthorized`) de «Cancelar» (`.cancelled`).
- Cada recuperación en su propia subcarpeta con nombre de tarjeta y fecha: no se mezclan dos recuperaciones y PhotoRec siempre empieza en `recup_dir.1`.
- Destino en la tarjeta: bloqueo comparando el dispositivo del volumen (`statfs`), no rutas. Espacio: aviso, no bloqueo (lo recuperado suele ser mucho menos que el máximo, y si se llena PhotoRec para y se conserva lo hecho).
- Aviso fijo de dejar de usar la tarjeta, por lo visto en la fase 3.
- Interruptor del módulo oculto (`caoba.dev.recovery`), que se movió aquí desde la fase 1.
- Captura comprobada con la imagen de prueba (ajuste `caoba.dev.recoveryDiskImages` activado en este Mac para probar).
- **Prueba completa desde la app (usuario, destino en el Escritorio):** recupera el JPG y el HEIC borrados y vuelve a montar la tarjeta, pero **los ficheros quedaban de root**: `chown: … Operation not permitted`. TCC deja al proceso root crear ficheros en carpetas protegidas (Escritorio, Documentos, Descargas, discos externos) pero no cambiarles el dueño. En la prueba de la fase 3 no se vio porque el destino era una carpeta temporal sin proteger, así que lo de «ficheros devueltos al usuario» de esa fase solo valía fuera de esas carpetas.
- **Solución: root solo abre la tarjeta.** Perl del sistema abre el dispositivo como root, suelta los privilegios (comprobándolo) y arranca PhotoRec como el usuario con `/dev/fd/N`. Probado de nuevo desde la app con destino en el Escritorio: PhotoRec «User is not root!», lee `/dev/fd/6` en solo lectura, recupera los dos ficheros y todo es del usuario. Además es más seguro: PhotoRec ya no corre nunca como root. Se quita el `chown`.
- Alternativas descartadas para este fallo: `chmod`/`chown` con otros permisos (es la misma operación que TCC bloquea); que root escriba en una carpeta temporal y la app copie después (el doble de espacio y de tiempo con tarjetas grandes, y quedaría basura de root); `sudo -u`/`su` para soltar privilegios (`sudo` cierra los descriptores abiertos y `su` depende de la configuración de PAM; Perl hace exactamente lo necesario).
- `photorec-output.txt` lo crea la app vacío antes de lanzar (si no, el shell de root lo creaba suyo) y el arranque se detecta por `photorec.log`, que crea PhotoRec ya como usuario.

**Fase 5 (resultados y orden por fecha), 08-11-2026:**
- Miniaturas con QuickLook (`QLThumbnailGenerator`) y no con el `ThumbnailProvider` del motor: QuickLook hace también vídeo, y RAW y HEIC igual de bien. Caché propia, límite de peticiones a la vez y cancelación cuando la celda sale de la pantalla, para aguantar miles de ficheros.
- Vista previa con `.quickLookPreview` de SwiftUI (macOS 14) y no con `QLPreviewPanel`: misma vista previa del sistema, que abre RAW y vídeo y recorre lo filtrado con las flechas, con mucho menos código.
- «Ordenar por fecha…» copia **lo que se ve** con el filtro actual (así se puede ordenar solo las fotos sin los «Otros»). Usa la hoja de progreso de `JobRunner` pero en modo silencioso, y el resumen propio (con fecha / sin fecha / fallos) va encima de la cuadrícula, porque el de `JobRunner` solo dice «procesados».
- Los resultados viven en `RecoverySession`, no en la vista: no se pierden al cambiar de módulo.
- Gancho `--state recovery.results=<carpeta>` para capturas y para probar sin recuperar (sin contraseña). Probado con 2.000 ficheros clonados (`cp -c`, sin ocupar disco): carga fluida y fotogramas de vídeo correctos.
- Test inestable encontrado al repetir la batería (1 fallo de cada 9): con el aviso de cancelación puesto desde el principio, el script podía matar a PhotoRec antes de que el hijo creara `photorec-output.txt`. En la app no pasa (la crea la app antes de lanzar); el test ahora hace lo mismo. 13 repeticiones seguidas sin fallos.
- Prueba del usuario: cuadrícula fluida, vista previa y filtros correctos. «Ordenar por fecha…» con el filtro HEIC: las 200 HEIC de prueba (que sí tienen fecha EXIF, 26-01-2024 21:10:32) van a `2024/01-26/` numeradas `_2`…`_200` sin pisarse.
- Con 896 CR3 reales de una recuperación anterior del usuario (solo lectura): fecha EXIF leída con ImageIO y miniaturas de QuickLook correctas, también las verticales.

**Fase 6 (cierre), 08-11-2026:**
- Traducciones: 73 textos nuevos al inglés. Se sacaron con `xcstringstool sync` sobre una copia, pero se añadieron a mano al catálogo: la sincronización completa reordenaba y quitaba entradas existentes que no tocaban a este trabajo. Comprobado con una captura en inglés.
- Módulo visible: quitado el interruptor `caoba.dev.recovery` (y el arranque en el Procesador si el último módulo estaba oculto). Se mantiene `caoba.dev.recoveryDiskImages` solo para probar con imágenes de disco.
- `make-release.sh`: PhotoRec y su código fuente pasan a ser obligatorios; sin ellos no compila la release.
- README: módulo en la lista (ahora 10), sección propia, tecnologías, desarrollo y una sección nueva de licencias de terceros (PhotoRec, libjpeg, ExifTool). Documentación: quitadas las menciones a «oculto».
- CHANGELOG: entrada 3.21.0. `MARKETING_VERSION` y `CaobaCoreInfo.version` se suben al publicar.

### 6. Pendiente de comprobar (actualizado)
- Con una tarjeta y un lector reales: que el filtro de DiskArbitration la ofrece (USB o Secure Digital) y que `unmountDisk` funciona con el Finder abierto en ella.
- Bloquear el montaje automático de tarjetas mientras el módulo está abierto (`DARegisterDiskMountApprovalCallback`): no está en el plan; decidir con el usuario.
- Recuperación larga (tarjeta de 64 GB o más): tiempo, memoria de la cuadrícula con decenas de miles de ficheros y cancelación a mitad.
- Paso a helper con SMAppService cuando haya Developer ID (el ejecutor ya está detrás de `PhotoRecRunning`).

**Fase 6, prueba final: fallo y cambio de mecanismo de permisos, 08-11-2026:**
- Prueba del usuario con el módulo visible: «PhotoRec ha dado un error: PhotoRec» (sin log ni salida). Tras dejar que Perl abriera la salida ya como usuario, el código fue **91**: el proceso, ya sin root, no podía abrir un fichero en `Escritorio/RECUPERAR`. Conclusión: lo que se lanza con `do shell script … with administrator privileges` queda fuera de los permisos de carpetas (TCC) de CAOBA. A las 14:03 funcionó y luego no; probablemente porque cada compilación cambia la firma ad hoc y macOS deja de asociar el permiso. Impredecible para el usuario.
- **Pregunta al usuario: ¿cómo seguir?** (1: `authopen` de macOS —la app pide autorización de solo lectura para esa tarjeta, `authopen` abre `/dev/rdiskN` y pasa el descriptor por `SCM_RIGHTS`, y PhotoRec corre como hijo normal de CAOBA con sus permisos de carpetas, sin código nuestro como root—; 2: mantener el script y exigir un destino fuera de carpetas protegidas o «Acceso total al disco»; 3: helper SMAppService con Developer ID) → **Opción 1.**
- **Implementación de `authopen`:** `AuthOpen` (lanza `authopen -stdoutpipe -extauth`, recibe el descriptor por `SCM_RIGHTS`) y `PhotoRecLauncher` (PhotoRec con el descriptor como entrada estándar, `/dev/fd/0`) en `CaobaCore`; `AuthOpenPhotoRecRunner` en la app pide el derecho `sys.openfile.readonly./dev/rdiskN` con Authorization Services y el texto de CAOBA. Se borran `PhotoRecRootScript` (shell, Perl, AppleScript, fichero de cancelación) y sus tests.
- Tests nuevos sin contraseña (`authopen` no pide nada si el usuario ya puede leer la ruta): descriptor recibido en solo lectura (escribir falla), error con un fichero que no existe, recuperación por `/dev/fd/0` idéntica byte a byte, y cancelación a mitad con una imagen dispersa de 8 GB. 184 tests, tres pasadas seguidas sin fallos.
- **Prueba del usuario con contraseña, destino en el Escritorio:** recupera el JPG y el HEIC, todo a su nombre (carpeta, log, salida y ficheros), PhotoRec lee `/dev/fd/0` en solo lectura y sin root, y la tarjeta se vuelve a montar.
- Al cerrar la app (⌘Q) a mitad de una búsqueda, la sesión para PhotoRec (`willTerminateNotification`). Pendiente: si la app se cuelga, PhotoRec sigue como proceso del usuario hasta acabar (no escribe en la tarjeta, pero la deja desmontada hasta entonces).
- Publicado a petición del usuario («haz commit y publica») en la versión 3.21.0, con release en GitHub y el código fuente de PhotoRec y libjpeg (y el script de compilación) adjuntos.

## 2026-11-08 — Captura de «Recuperar fotos» para la landing

### 1. La petición tal como se ha entendido
*(modo directo, sin análisis previo: «hazlo en automático»)* Hacer una captura de la nueva funcionalidad y añadirla a `index.html`.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `index.html` (tarjetas de módulos en rejilla de 12 columnas, captura con `<picture>` WebP + PNG y encuadre con `--x`/`--y`; textos que enumeran los módulos), `assets/screenshots/` (2880×1800, PNG de 256 colores y WebP), `docs/documentacion.md` («Capturas de pantalla») y el bloque de capturas del 16-10-2026 (fotos de ejemplo «A&S», que ya no están en Descargas pero sí en `Escritorio/BOOK`, como confirma la captura publicada del Contact Sheet).

### 4. Decisiones
- Captura de la pantalla de **resultados** (lo más vistoso: miniaturas, recuento y filtros) con `--state recovery.results`, sobre una carpeta con la estructura de PhotoRec hecha con clones de las fotos de `Escritorio/BOOK` (20 JPG y 4 pasadas a HEIC). Nada de fotos de clientes: los CR3 de la recuperación del usuario no se usan.
- Repetida tras recompilar: la primera salía con «v3.20.2» porque la app de Debug era anterior a la subida de versión.
- `assets/screenshots/recovery.png` (pngquant a 256 colores, 696 KB: pesa más que las otras porque casi toda la captura son fotos) y `recovery.webp` (cwebp -q 82, 256 KB). Se instaló `pngquant` con Homebrew para igualar el formato de las demás PNG.
- Landing: tarjeta **10 «Recuperar fotos»** detrás de Shutter Count, con encuadre `--x:-15%;--y:-27.5%` (empieza en «Mostrar en el Finder», sin la fila del recuento cortada), y los textos que enumeran los módulos (descripción, `og:description`, entradilla en los dos idiomas y «Diez módulos, una carpeta»). Comprobado con una captura de la página hecha con WebKit.
- `og:image` sigue siendo la del Slideshow.

### 5. Alternativas descartadas
- Captura de la pantalla de opciones: solo controles, sin fotos; dice menos de lo que hace el módulo.
- Usar los CR3 reales que tenía el usuario en `Escritorio/RECUPERAR`: son fotos de una sesión de clientes.
- Dejar la PNG sin reducir (2,4 MB): las demás están en 256 colores.

### 6. Pendiente de comprobar
- Ver la landing publicada en Pages (móvil y tema claro) con la tarjeta nueva.

## 2026-11-09 — Destino obligatorio en copias y destino limpio al cambiar de sección

### 1. La petición tal como se ha entendido
- **Copias con destino obligatorio**: en Procesador, Marca de agua y Renombrador, con «Copias nuevas» hay que elegir carpeta de destino; sin ella no se puede lanzar. Desaparece «Misma carpeta (con sufijo)». Con «Sobrescribir originales» no hace falta destino, como ahora.
- **Nunca en la carpeta de origen**: en ningún módulo (Procesador, Marca de agua, Renombrador, Collage, Contact Sheet y Slideshow) se puede elegir como destino la carpeta de origen exacta, ni como carpeta ni como carpeta del fichero de salida. Si se elige, se avisa y no se acepta. Las subcarpetas de la de origen sí valen.
- **Al cambiar de sección**: se vacían la carpeta y el fichero de destino compartidos, y el selector vuelve a «Copias nuevas». Hay que volver a elegir destino en la sección nueva.
- **Sin cambios**: «Recuperar fotos» conserva su destino propio, recordado entre sesiones. Al cambiar de carpeta de origen el destino se sigue vaciando como hasta ahora.

Confirmada por el usuario («si»).

Petición original: «en todos los procesos, cuando se selecciona copia en lugar de modificar originales, hay que seleccionar destino (no permitir usar la misma carpeta); cada vez que se cambia de sección, se tiene que limpiar el destino».

### 2. Preguntas y respuestas
- **¿Qué se bloquea al elegir destino para las copias?** (1: solo la carpeta de origen exacta, subcarpetas sí; 2: la de origen y cualquier subcarpeta) → Opción 1.
- **¿La regla de no guardar en la carpeta de origen vale también para Collage, Contact Sheet y Slideshow?** (1: sí, en todos; 2: solo Collage y Contact Sheet, que crean JPG que se colarían en la lista; 3: no, solo copias) → Opción 1.
- **¿Se limpia también el destino propio de «Recuperar fotos» (recordado entre sesiones) al cambiar de sección?** (1: sí; 2: no, solo el destino compartido de los demás módulos) → Opción 2.
- **Al cambiar de sección, ¿el selector «Copias nuevas / Sobrescribir originales» vuelve a «Copias nuevas»?** (1: sí, siempre; 2: se deja como esté) → Opción 1.

### 3. Fuentes analizadas
- `Model/AppState.swift` (`destinationFolder` y `destinationFile` compartidos por todos los módulos; `saveMode` con `newCopy(outputFolder: nil)` = misma carpeta con sufijo; se vacían al cambiar de carpeta de origen desde el 03-11), `Views/Shared/DestinationBar.swift` («Misma carpeta (con sufijo)» con la carpeta vacía), `ProcessorView`, `WatermarkView`, `RenamerView` (botón «Abrir» con `destinationFolder ?? sourceFolder`), `CollageView`, `ContactSheetView` y `SlideshowView` (destino obligatorio ya), `RecoverySession` (destino propio, recordado en `caoba.recovery.destination`).
- Decisión del 03-11 (pregunta 2 de aquel bloque): se aceptó «vacío = misma carpeta con sufijo» en Procesador, Marca de agua y Renombrador. Esta petición la cambia.

Plan aprobado por el usuario («dale»).

### 4. Decisiones
- `AppState`: `clearDestination()` (vacía carpeta y fichero y vuelve a «Copias nuevas»), llamado desde el `didSet` de `currentModule` solo si el módulo cambia de verdad; `needsDestinationFolder`; `isSourceFolder(_:)` comparando rutas normalizadas y con los enlaces resueltos; aviso `NSAlert` en `chooseDestinationFolder()` y `chooseDestinationFile()` si se elige la carpeta de origen (en el fichero se mira su carpeta).
- Procesador, Marca de agua y Renombrador: el botón principal se desactiva sin carpeta con «Copias nuevas» y `run()` lo vuelve a comprobar. El «Abrir» del aviso final vuelve a ser solo la carpeta de destino (se quita el `?? sourceFolder` del 03-11).
- `DestinationBar`: «Elige una carpeta» (en gris) en lugar de «Misma carpeta (con sufijo)»; esa cadena se quita del catálogo y se añaden las dos del aviso en inglés.
- El diálogo de elegir fichero sigue abriéndose en la carpeta de origen si no hay otra: así es fácil crear ahí una subcarpeta, que sí vale.
- Comprobado con una captura del Procesador con `Escritorio/BOOK`: «Copias nuevas» → «Elige una carpeta» y «Procesar» desactivado.

### 5. Alternativas descartadas
- Bloquear también las subcarpetas de la de origen: la lista no las lee, así que no hay mezcla, y crear `copias` dentro de la sesión es lo habitual (respuesta 1).
- Dejar que Slideshow, Collage y Contact Sheet guarden en la carpeta de origen: los JPG del Collage y del Contact Sheet acabarían en la lista de fotos; se aplica la misma regla a todos por coherencia (respuesta 2).
- Limpiar también el destino de «Recuperar fotos»: es propio y no se comparte con ningún otro módulo (respuesta 3).
- Mantener «Sobrescribir originales» al cambiar de sección: en Marca de agua o Procesador no se puede deshacer (respuesta 4).
- Elegir de nuevo el destino automáticamente (abrir el diálogo) al pulsar el botón sin carpeta: el botón desactivado y la barra ya dicen qué falta.

### 6. Pendiente de comprobar
- El aviso al elegir la carpeta de origen (en carpeta y en fichero) y el cambio de sección con un destino elegido: no se pueden accionar desde aquí; los prueba el usuario.

## 2026-11-09 — Comprobar que la lista de fotos sigue al día antes de lanzar

### 1. La petición tal como se ha entendido
- **Comprobación antes de lanzar**: en todas las acciones que leen las fotos de la carpeta (Slideshow: «Generar vídeo» y «Vista previa»; Collage y Contact Sheet: «Generar»; Procesador, Marca de agua y Renombrador: su botón principal; Metadatos: guardar), antes de empezar se mira si la carpeta sigue coincidiendo con la lista: fotos de la lista que ya no están (borradas, renombradas, movidas) y fotos nuevas que no salen en la lista. Las modificadas no cuentan.
- **Si no coincide**: no se lanza. Sale un aviso con lo que ha cambiado (cuántas faltan y cuántas son nuevas, con algunos nombres) y un botón «Recargar» que vuelve a leer la carpeta sin lanzar nada, para revisar la lista y volver a pulsar. Al recargar se conservan el orden manual y las fotos desmarcadas que sigan existiendo; las nuevas entran marcadas.
- **Botón «Recargar» fijo** en la barra de la carpeta de origen, para releerla cuando se quiera.

Confirmada por el usuario («si»).

Petición original: «en ocasiones tras seleccionar una carpeta origen, hacen cambios en los ficheros (borran, renombran...); tendríamos que controlar antes de lanzar el proceso que la lista coincide, y si no avisar e indicar que hay que recargar los datos».

### 2. Preguntas y respuestas
- **¿Qué cuenta como «la lista no coincide»?** (1: solo fotos de la lista que ya no están; 2: eso y fotos nuevas que no salen en la lista; 3: además fotos modificadas) → Opción 2.
- **¿Qué se hace al detectarlo?** (1: avisar con lo que ha cambiado y un botón «Recargar» que relee la carpeta sin lanzar; 2: avisar con «Recargar» o «Continuar igualmente»; 3: recargar sola y avisar) → Opción 1.
- **¿En qué acciones se comprueba?** (1: en todas las que leen las fotos de la carpeta, también la vista previa del Slideshow y guardar en Metadatos; 2: solo en las que generan o modifican ficheros) → Opción 1.
- **¿Botón «Recargar» fijo en la barra de la carpeta de origen?** (1: sí; 2: no, solo desde el aviso) → Opción 1.

### 3. Fuentes analizadas
- `Model/AppState.swift` (`files` se lee al abrir la carpeta y al cambiar orden o filtro con `rescan()`; no se vigila la carpeta ni hay botón de recargar), `Views/Shared/SourceFolderBar.swift` («Reiniciar» borra la configuración, no relee), `Model/SlideshowDocument.swift` (`missingFiles`: el Slideshow ya avisa «Falta N ficheros: se generará sin ellos» para fotos de su proyecto que no están), `RenamerView` (relee la carpeta tras renombrar).

Plan aprobado por el usuario («dale»).

### 4. Decisiones
- Motor: `FolderChanges` (faltan / nuevas, por nombre, en orden natural) y `FolderScanner.changes(in:known:)`, que reutiliza `listImageURLs` (mismo criterio que la lista y sin abrir ninguna foto: rápido con miles). Test nuevo: sin cambios, ruido que no cuenta (ocultos, `_caoba_`, `.txt`), borrada, renombrada y nuevas. 185 tests.
- `AppState`: `knownNames` se guarda en `rescan()` antes del filtro de orientación (así una foto que el filtro oculta no cuenta como nueva); `ensureFolderUnchanged()`, `pendingFolderChanges` y `reload()`.
- Un solo aviso para todos los módulos, en `ContentView` (`.alert` ligado a `pendingFolderChanges`), con hasta 5 nombres de cada tipo. «Recargar» relee y no lanza.
- Comprobación como primera línea de las siete acciones (en el Slideshow, en la función común de «Vista previa» y «Generar vídeo»). «Guardar cambio de esta foto» en Metadatos no, porque no escribe.
- Botón «Recargar» en la barra de la carpeta, visible siempre que haya carpeta (no solo con «Configuración restaurada») y desactivado mientras lee.
- Añadido al revisar: Procesador y Marca de agua, al sobrescribir, releen la carpeta al terminar (`rescanWhenJobFinishes()`): sobrescribir cambiando el formato escribe `foto.png` junto a `foto.jpg`, y sin releer el siguiente proceso daría el aviso por un cambio de la propia app. El Renombrador ya releía.
- Traducciones de los 6 textos nuevos. Captura del Procesador con «Recargar» junto a «24 fotos».

### 5. Alternativas descartadas
- Vigilar la carpeta con FSEvents y recargar sola: el usuario prefirió avisar y no lanzar (respuesta 2); además, una lista que cambia mientras se trabaja en ella despista.
- «Continuar igualmente» en el aviso: se procesaría una lista que no se ha visto (respuesta 2).
- Contar también las fotos modificadas: se procesan ya con su contenido nuevo (respuesta 1).
- Comparar con `scan()` completo: abre las cabeceras de todas las fotos; con nombres basta.

### 6. Pendiente de comprobar
- El aviso y «Recargar» con cambios reales hechos en el Finder: no se pueden accionar desde aquí; los prueba el usuario con `scratchpad/prueba-recargar`.
- Publicado junto con la petición anterior (destino obligatorio) a petición del usuario («haz commit y publica») en la versión 3.22.0, con release en GitHub. Las dos peticiones van en un mismo commit porque tocan los mismos ficheros.

## 2026-11-14 — La tarjeta del lector SD del Mac no aparece en «Recuperar fotos»; recargar la lista y más pistas en cada tarjeta

### 1. La petición tal como se ha entendido
- **Lector SD del Mac**: la lista de tarjetas ofrece también los discos que macOS marca como internos pero extraíbles (el lector SD integrado). El SSD del Mac sigue fuera (no es extraíble) y el disco de arranque sigue excluido aparte.
- **Más pistas en cada tarjeta**: nombre del volumen, cámara que la usó (deducida de los nombres de las carpetas de `DCIM`, como `100CANON` → Canon; sin escribir nada y solo si la tarjeta está montada y se reconoce la marca), por dónde está conectada («Lector SD del Mac» o el modelo del lector USB), tamaño, sistema de archivos y espacio ocupado («38 GB usados de 124,7 GB», solo si está montada). Lo que no se pueda saber, no se enseña.
- **Botón «Recargar»** en el grupo «Tarjeta»: vuelve a preguntar a macOS por todos los discos y actualiza la lista y sus datos. No monta ni desmonta nada.

Confirmada por el usuario («si»).

Petición original: «¿puedes comprobar si funciona el mostrar una tarjeta SD en recuperar?». Diagnóstico: una SD Canon de 124,7 GB (`EOS_DIGITAL`, exFAT) metida en el lector SD integrado del Mac no salía en la lista, porque macOS marca ese lector como interno (`DADeviceInternal = 1`, aunque `DAMediaRemovable = 1`) y `ExternalDiskMonitor.isOffered` descarta todo lo interno. Propuesta aceptada: ofrecer también los discos internos extraíbles. Ampliación del usuario: «añade también opción en la interfaz de recargar esa lista... y ver si de algún modo podemos mostrar el título o nombre del volumen para dar más pistas».

### 2. Preguntas y respuestas
- **¿Qué datos se enseñan en cada tarjeta?** (1: nombre del volumen y por dónde está conectada; 2: además la cámara, deducida de las carpetas de `DCIM`; 3: además el espacio ocupado) → Opción 3: nombre del volumen, cámara, conexión, tamaño, sistema de archivos y espacio ocupado.
- **¿Qué hace «Recargar»?** (1: volver a leer la lista de discos sin tocar nada; 2: además montar las tarjetas conectadas sin montar, con el riesgo de que macOS escriba en ellas) → Opción 1.

### 3. Fuentes analizadas
- `Model/Recovery/ExternalDiskMonitor.swift` (`isOffered` descartaba todo `DADeviceInternal`; nombre del volumen ya leído de `DAVolumeName`, con el modelo del dispositivo como reserva; `volumeType` leído de `DAVolumeType`), `Views/Modules/Recovery/RecoveryView.swift` (`DiskRow` en una línea), `Views/Shared/Theme.swift` (`OptionGroup`).
- Descripción de DiskArbitration de la tarjeta real (`disk4`, lector «Built In SDXC Reader», protocolo «Secure Digital»: `DADeviceInternal = 1`, `DAMediaRemovable = 1`; `disk4s1`: `DAVolumeKind = exfat`, `DAVolumeName = EOS_DIGITAL`, y **ninguna clave `DAVolumeType`**) y del SSD (`disk0`: interno, no extraíble, «Apple Fabric»).
- Contenido de `DCIM` de la tarjeta (solo listado): `100EOSR6` y `CANONMSC`. No hay `100CANON`.

Plan aprobado por el usuario («dale»).

### 4. Decisiones
- Se ofrecen los discos internos si `DAMediaRemovable` es cierto. El disco de arranque sigue excluido aparte (por si arranca desde algo extraíble).
- Marca de la cámara en `CaobaCore` (`CameraBrand`, testeable) por votación entre las carpetas de `DCIM`; con empate gana la que va antes en la lista, para que el resultado no dependa del orden del diccionario. Las Canon actuales se reconocen por `EOS…` y `CANONMSC`, comprobado con la tarjeta real.
- Fila en dos líneas: arriba nombre del volumen y marca; debajo, en gris, conexión, tamaño, sistema de archivos y «X usados de Y» (capacidad del volumen, no del disco: así usado y total salen de la misma fuente). Sin nombre de volumen se enseña «Sin nombre de volumen» en vez del modelo del lector (que ya sale en la conexión).
- `OptionGroup` gana un hueco opcional (`accessory`) a la derecha del título; con un `init` sin él, los otros 50 usos no cambian.
- **Añadido al probar**: el sistema de archivos salía siempre «desconocido» porque `DAVolumeType` no existe en la descripción de DiskArbitration (fallo de la versión 3.21.0). Ahora se saca de `DAVolumeKind` (`exfat` → «exFAT», `msdos` → «FAT»…).
- Traducción al inglés de los 6 textos nuevos (insertados a mano arriba del catálogo, como en las peticiones anteriores).

### 5. Alternativas descartadas
- Montar las tarjetas sin montar al recargar: macOS escribe sus ficheros ocultos y puede pisar lo borrado (respuesta 2).
- Reconocer la marca solo por `NNNCANON`, `NNNNIKON`…: la tarjeta real (Canon EOS R6) usa `100EOSR6`, así que habría fallado justo con el caso probado.
- Leer la marca del EXIF de una foto de la tarjeta: más preciso (daría el modelo), pero abre ficheros de la tarjeta y es más lento; para una pista basta con los nombres de las carpetas.
- Sacar el sistema de archivos del volumen montado (`volumeLocalizedFormatDescription`): sin montar no da nada, y `DAVolumeKind` sí está aunque no esté montada.

### 6. Pendiente de comprobar
- Probado con la tarjeta real en el lector SD del Mac (captura): sale «EOS_DIGITAL · Canon» y «Lector SD del Mac · 124,68 GB · exFAT · 69,61 GB usados de 124,64 GB». 186 tests en verde.
- Botón «Recargar»: no se ha pulsado desde aquí; lo prueba el usuario (por ejemplo, sacando y metiendo la tarjeta o renombrándola).
- Reglas de marca de Nikon, Sony, Fujifilm, OM System, Panasonic, Pentax, Ricoh, Leica y GoPro: salen de la convención de cada marca, sin tarjeta real. `ND…` para Nikon podría confundir alguna carpeta de otra marca que empiece igual.
- Lector SD USB: el texto de conexión será el modelo que dé el lector («STORAGE DEVICE» en muchos), que puede no decir mucho.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-14 — Identificar los discos APFS y las imágenes de disco en «Recuperar fotos»

### 1. La petición tal como se ha entendido
- **Discos APFS**: cuando el volumen de un disco está en un contenedor APFS (un disco virtual aparte, `disk6`, cuyo almacén físico es una partición del disco ofrecido, `disk5s1`), la fila enseña el nombre de ese volumen y «APFS» como sistema de archivos, igual que con FAT o exFAT. Vale para discos reales (USB, SSD externa) y para imágenes.
- **Imágenes de disco** (solo con el ajuste de desarrollo `caoba.dev.recoveryDiskImages`): en lugar de «Imagen de disco», el nombre del fichero de la imagen («CAOBA-3.17.0.dmg»), o «Disco en RAM» si es un `ram://`.
- La marca de la cámara y el espacio usado también salen si el volumen APFS está montado.

Confirmada por el usuario («si»).

Petición original: «estos discos iguales no se pueden identificar de algún modo?», con captura de tres filas «Sin nombre de volumen · Imagen de disco · Sistema de archivos desconocido» (el simulador de iOS 26.2, el DMG de CAOBA 3.17.0 y un disco en RAM montado en `/private/tmp/.ws_preview`).

### 2. Preguntas y respuestas
- **¿Qué se hace?** (1: seguir el contenedor APFS hasta su volumen, que arregla también los discos reales en APFS; 2: nombre del fichero en las imágenes de disco; o las dos) → Las dos.

### 3. Fuentes analizadas
- `hdiutil info` (las tres filas eran el simulador de iOS 26.2, `dist/CAOBA-3.17.0.dmg` y un `ram://` montado en `/private/tmp/.ws_preview`), `diskutil info -plist disk6` (`APFSPhysicalStores` = `disk5s1`) e `ioreg` (el `IOMedia` del contenedor `disk6` cuelga del de `disk5s1`; las imágenes llevan `DiskImageURL` o `image-path` en sus padres).

Plan aprobado por el usuario («si»), junto con el arreglo de la petición siguiente, que se hizo primero.

### 4. Decisiones
- Todo con IOKit desde el propio aviso de DiskArbitration (`DADiskCopyIOMedia`), sin lanzar `diskutil` ni `hdiutil`. Lo encontrado se guarda en la descripción con claves propias, así «Recargar» (que borra las descripciones) lo limpia también.
- Los volúmenes de los contenedores APFS cuentan como volúmenes del disco físico: nombre, «APFS», puntos de montaje, marca y espacio usado salen sin más cambios. De paso, la comprobación de que el destino no esté en la tarjeta (que mira los puntos de montaje) cubre ahora también los discos APFS.
- Resultado comprobado con captura: «iOS 26.2 Simulator · 043-87504-067.dmg · 17,65 GB · APFS · 17,19 GB usados de 17,65 GB», «CAOBA 3.17.0 · CAOBA-3.17.0.dmg · 59,2 MB · APFS» y «Sin nombre de volumen · Disco en RAM · 361,8 MB».

### 5. Alternativas descartadas
- `diskutil info -plist` para el almacén APFS y `hdiutil info -plist` para las imágenes: lanzar procesos en cada aviso de disco, más lento y frágil; IOKit da lo mismo directamente.
- Ocultar los discos en RAM: solo salen con el ajuste de desarrollo, y con el nombre ya no confunden.

### 6. Pendiente de comprobar
- Un disco USB real formateado en APFS (solo probado con imágenes).
- «CAOBA 3.17.0» no enseña espacio usado: el volumen de esa imagen no da capacidad (probablemente por ser de solo lectura). No afecta a tarjetas.

## 2026-11-14 — PhotoRec no puede abrir una tarjeta real («No se ha podido leer la tarjeta»)

### 1. La petición tal como se ha entendido
Al recuperar de la SD (`EOS_DIGITAL` en el lector del Mac), pide la contraseña y luego termina con «No se ha podido leer la tarjeta». Hay que hacer que PhotoRec lea la tarjeta que abre `authopen`. Petición del usuario: «intento recuperar de la SD, me pide password y cuando lanza el proceso da error». Diagnóstico y arreglo propuestos y aprobados («si»).

### 2. Preguntas y respuestas
- Ninguna: el fallo y el arreglo se explicaron con el diagnóstico y el usuario aprobó el plan.

### 3. Fuentes analizadas
- `photorec-output.txt` de los dos intentos (`~/Desktop/RECUPERAR/Recuperado EOS_DIGITAL 2026-11-14 10.30` y `10.31`): «Unable to open file or device /dev/fd/0: Permission denied». Sin `photorec.log`.
- TestDisk 7.2, `src/hdaccess.c` (`file_test_availability`: abre la ruta con `open(device, O_RDONLY|O_EXCL)`; no hay otro `open` del dispositivo) y `src/phmain.c` (modo por defecto `TESTDISK_O_RDONLY`).
- Permisos: `/dev/rdisk4` es `root:operator` `crw-r-----`; los dispositivos de una imagen montada con `hdiutil attach` son del usuario.
- Reproducción sin contraseña: fichero abierto en el descriptor 3, luego `chmod 000`, y PhotoRec con `/cmd /dev/fd/0 … <&3` da el mismo «Permission denied».

### 4. Decisiones
- Causa: en macOS, abrir `/dev/fd/N` no es un simple duplicado; vuelve a comprobar los permisos del fichero o dispositivo de debajo. El descriptor de `authopen` llegaba bien, pero PhotoRec no lo usaba tal cual. En las pruebas de 3.21.0 no se vio porque se usó una imagen de disco, cuyos dispositivos son del usuario. **Las versiones 3.21.0 y 3.22.0 no pueden recuperar de una tarjeta real.**
- Arreglo: `Tools/photorec-fd.patch` (tres líneas en `hdaccess.c`): si la ruta empieza por `/dev/fd/`, `dup(N)` en lugar de `open`. Lo aplica `build-photorec.sh`, que también lo copia a `photorec-source` (se adjunta a la release con el resto del código, como pide la GPL para versiones modificadas) y recompila si el parche cambia. Créditos (es/en) avisan del cambio.
- Comprobado con el binario parcheado y la reproducción de arriba: «Disk /dev/fd/0 - 8388 KB (RO)» y búsqueda completa.

### 5. Alternativas descartadas
- Pasar a PhotoRec una tubería con los datos leídos por CAOBA: PhotoRec necesita saltar de un sitio a otro del disco (`pread`), no vale una tubería.
- Volver a lanzar PhotoRec como root: es lo que se quitó por los permisos de carpetas (TCC, código 91).
- Pedir al usuario «Acceso total al disco» o meterlo en el grupo `operator`: no daría permiso sobre un dispositivo de root, y además es pedir demasiado.
- Cambiar `PhotoRecLauncher` para pasar otra ruta: cualquier ruta que PhotoRec abra pasa por la misma comprobación de permisos.

### 6. Pendiente de comprobar
- Prueba con la SD real (necesita la contraseña del usuario).
- Publicar cuanto antes una versión con el arreglo (3.21.0 y 3.22.0 están rotas para tarjetas reales), cuando lo indique el usuario.
- Los dos intentos fallidos dejaron carpetas con solo `photorec-output.txt` en `~/Desktop/RECUPERAR`; se pueden borrar.

## 2026-11-14 — Ver lo recuperado mientras PhotoRec busca y eliminar lo que no interesa

### 1. La petición tal como se ha entendido
- **Mientras busca**: bajo el progreso, la cuadrícula de lo encontrado, refrescada cada pocos segundos y agrupada por bloques (cada `recup_dir.N` de PhotoRec es «Bloque N · X ficheros»). El bloque en el que escribe PhotoRec sale «en curso»: no se puede eliminar entero ni tocar el fichero que se está escribiendo.
- **Marcar y eliminar**: casilla en cada miniatura, mayúsculas + clic para un tramo, «Marcar lo que se ve» (respeta el filtro de tipo), «Desmarcar todo», y en cada cabecera «Marcar bloque» y «Eliminar bloque». «Eliminar marcadas» y «Eliminar bloque» piden confirmación y borran definitivamente. El recuento enseña encontrados y eliminados.
- **Espacio y pausa**: siempre a la vista «Ocupa X · Quedan Y libres» del destino. Con menos de 2 GB libres, CAOBA pausa PhotoRec y avisa; tras liberar espacio, «Continuar» sigue donde estaba. «Pausar» y «Continuar» también a mano. «Cancelar» como ahora.
- **Al terminar**: la misma cuadrícula con las mismas formas de marcar y eliminar, y «Ordenar por fecha…» como ahora.

Confirmada por el usuario («si»).

Petición original: «hay herramientas como Wondershare Recoverit que permiten previsualizar los ficheros (jpg, raw...) antes de recuperar. A medida que va realizando análisis de la tarjeta va mostrando un grid con los ficheros y luego se marcan checks para recuperar. ¿Eso es viable? ¿Esa acción requiere espacio en disco?». Se explicaron dos caminos: A (cuadrícula en directo con PhotoRec tal cual, que escribe todo lo que encuentra y necesita espacio temporal) y B (motor propio que solo indexa y lee de la tarjeta, sin espacio pero con mucho trabajo y peor calidad que PhotoRec). Respuesta: «me gusta la primera opción, pero como realmente ya está grabando en disco no veo lo de la check para guardar seleccionadas. A lo mejor puede haber la check pero para eliminar del disco recuperado, incluso por bloques (que veo que PhotoRec va recuperando por carpetas). De ese modo puedes ir limpiando el disco si no son las fotos que quieres recuperar mientras el proceso sigue».

### 2. Preguntas y respuestas
- **¿Qué se puede eliminar mientras busca?** (1: fotos sueltas con casilla y «Eliminar marcadas»; 2: bloques enteros, una carpeta `recup_dir.N` de PhotoRec; 3: las dos, con la cuadrícula agrupada por bloques) → Opción 3.
- **¿Qué pasa con lo eliminado?** (1: se borra definitivamente, con confirmación, y libera espacio al momento; 2: a la Papelera, que no libera espacio hasta vaciarla) → Opción 1. Si hay un error, lo borrado sigue en la tarjeta y se puede volver a buscar.
- **¿Atajos para marcar?** (1: casilla, mayúsculas + clic para un tramo, «Marcar lo que se ve» respetando el filtro, «Desmarcar todo», y «Marcar bloque» / «Eliminar bloque» en cada cabecera; 2: solo casilla y «Desmarcar todo») → Opción 1.
- **¿Qué se hace con el espacio en disco?** (1: enseñar ocupado y libre y avisar con menos de 2 GB; 2: además pausar PhotoRec sola con menos de 2 GB, con «Continuar» y un botón «Pausar» manual) → Opción 2. El usuario añade: «ahora está pasando que se para y no puedo continuar por donde había quedado tras liberar espacio».

### 3. Fuentes analizadas
- TestDisk 7.2 `src/photorec.c`: nueva `recup_dir.N` cada 500 ficheros según su propio contador (`params->file_nbr % MAX_FILES_PER_DIR`), no según lo que hay en disco; `photorec_mkdir` salta números que ya existan. Borrar ficheros o carpetas ya cerradas no le afecta.
- `src/file_jpg.c`: la miniatura de un JPG se llama como el fichero cambiando la `f` inicial por `t`.
- `RecoverySession` (resultados solo al terminar, recuento cada medio segundo), `RecoveryResults`, `RecoveryResultsView`, `RecoveryView` (progreso), `PhotoRecLauncher` (`Process`, cancelar con SIGTERM), `RecoveredFiles`.

Plan aprobado por el usuario («dale»).

### 4. Decisiones
- **Mientras busca solo se ve lo «asentado»** (sin cambios en 3 segundos). Es la forma más sencilla de proteger el fichero que PhotoRec está escribiendo (no sale, así que no se puede marcar ni borrar) y de no pedir a QuickLook miniaturas de ficheros a medias. Un vídeo grande aparece cuando PhotoRec termina de escribirlo.
- **Bloque «en curso»** = el último mientras busca: sin «Eliminar bloque». Sus ficheros asentados sí se pueden marcar y borrar.
- **Borrar sin molestar a PhotoRec**: comprobado en `photorec.c` que la carpeta nueva sale de su contador, no de lo que hay en disco. Al borrar un JPG se borra también su miniatura `t…jpg` (ocupa y no se ve).
- **Pausa con SIGSTOP / SIGCONT** (`Process.suspend()` / `resume()`): PhotoRec no se entera y sigue donde estaba. Umbral de 2 GB sobre el espacio libre real (`volumeAvailableCapacity`), no el «disponible para lo importante», que cuenta lo que macOS podría purgar y engaña. Al cancelar en pausa se despierta antes al proceso. Test: el proceso queda en estado `T` y cancelar en pausa lo para en menos de 10 segundos.
- «Ordenar por fecha…» solo al terminar: mientras busca la lista está incompleta.
- La comprobación de espacio antes de empezar ahora dice que CAOBA pausará si se llena (antes decía que PhotoRec pararía).
- **Test endurecido del descriptor**: el test que lanza PhotoRec por `/dev/fd/0` ahora quita los permisos de la imagen tras abrirla, como una tarjeta de root. Sin el parche de la petición anterior fallaría; antes pasaba aunque PhotoRec no pudiera leer tarjetas reales.
- **Modo de prueba** (`DemoPhotoRecRunner`, solo Debug, `--state recovery.demo` y `recovery.demoOut`) para probar y capturar sin tarjeta ni contraseña. Probado: la cuadrícula se llena en directo por bloques con «en curso», el recuento y «Ocupa · Quedan libres» se actualizan, borrar un bloque desde fuera mientras busca se refleja en el siguiente refresco, y al terminar sale la misma cuadrícula con «Ordenar por fecha…». 188 tests.
- Traducción al inglés de los 29 textos nuevos.

### 5. Alternativas descartadas
- Casillas «para guardar» en lugar de «para eliminar»: PhotoRec ya ha escrito todo en el disco; guardar lo marcado no ahorraría nada (propuesta del usuario).
- Motor propio que solo indexa y lee de la tarjeta (como Recoverit): mucho trabajo y peor que PhotoRec en formatos, validación y ficheros partidos.
- Papelera en lugar de borrar: no libera espacio hasta vaciarla (respuesta 2).
- Proteger el fichero en curso buscando el más reciente por nombre: PhotoRec nombra por posición en la tarjeta, no por orden de escritura en todas las pasadas; la fecha de modificación es más fiable.
- Retomar una búsqueda que PhotoRec ya dio por acabada (sesión `photorec.ses`): en modo `/cmd` no es fiable; con la pausa automática no debería hacer falta.

### 6. Pendiente de comprobar
- Desde la interfaz, con clics de verdad: casillas, mayúsculas + clic, «Marcar lo que se ve», «Eliminar marcadas», «Eliminar bloque…», «Pausar» y «Continuar». Desde aquí no se puede hacer clic; lo prueba el usuario con el modo de prueba o con la SD.
- La pausa automática con un disco que se llena de verdad.
- Con la SD real (contraseña): que PhotoRec lee la tarjeta con el parche de `/dev/fd` y que la pausa SIGSTOP no da problemas con el lector.
- Sin commit ni publicación hasta que lo indique el usuario.
- Publicado junto con las tres peticiones anteriores del mismo día (tarjeta del lector SD y más datos de cada tarjeta, discos APFS e imágenes, y el arreglo de `/dev/fd`) a petición del usuario («haz commit, push y publica release») en la versión 3.23.0, con release en GitHub. Van en un mismo commit porque tocan los mismos ficheros. La recuperación con la SD real sigue sin probar por el usuario.

## 2026-11-14 — Descargar las fotos de una tarjeta a una carpeta del disco

### 1. La petición tal como se ha entendido
- **Módulo nuevo «Descargar tarjeta»** en Utilidades, con la misma lista de tarjetas que «Recuperar fotos» (nombre, marca, conexión, espacio usado, «Recargar»). Solo tarjetas montadas: se leen como ficheros normales, sin contraseña. Nunca se escribe en la tarjeta.
- **Qué**: casillas por tipo (JPG, RAW, HEIC, vídeo; todas por defecto). Cada foto o vídeo se lleva sus acompañantes con el mismo nombre (`.XMP`, `.WAV`, `.THM`, `.LRF`). Se ignora lo que la cámara guarda para sí (`MISC`, `CANONMSC`…).
- **Destino**: carpeta elegida (recordada) y organización «Todo junto» o «Por fecha» (`AAAA/MM-DD/`), recordada. Siempre con el nombre original. La fecha es la que la cámara guarda en el fichero (hora de la foto, rápida de leer).
- **Resumen antes de empezar**: «N en la tarjeta · M ya descargadas · faltan K (X GB)», con aviso si no cabe, y «Descargar».
- **Ya descargada**: mismo nombre, tamaño y fecha en su sitio de destino → se salta. Solo el nombre → se guarda con sufijo `_2`. Nunca se sobrescribe.
- **Copia segura**: nombre temporal, forzada a disco, suma de comprobación al leer de la tarjeta comparada con la de la copia releída, y solo entonces nombre definitivo, conservando la fecha original. Si falla, un reintento; si vuelve a fallar, se apunta como fallida y se sigue.
- **Durante**: fichero actual, cuántas van, GB, velocidad y tiempo restante; «Pausar», «Continuar», «Cancelar». Si la siguiente no cabe, pausa y avisa. Tras cancelar, sacar la tarjeta o un corte, volver a descargar salta lo completo y rehace lo que quedó a medias.
- **Al terminar**: resumen (copiadas, ya estaban, fallidas con nombres), «Mostrar en el Finder», «Expulsar tarjeta», «Nueva descarga»; casilla «Expulsar la tarjeta al terminar» (recordada); notificación de macOS si la app está en segundo plano.

Confirmada por el usuario («si»).

Petición original: «otra de las funcionalidades que me gustaría tener en la app es, a partir de una SD (como la selección de recuperar) poder realizar una copia a una carpeta del disco. Esto es interesante para los fotógrafos, para descargar las fotos de forma ágil al ordenador. Me gustaría saber si se puede hacer nativo o podemos usar alguna herramienta para realizar copias fiables. Habría que controlar si se cancela el proceso, si quedamos sin espacio... para poder reanudar. Controlar si existe el mismo fichero, para descargar solo lo restante (por ejemplo a mitad de sesión de fotos descargas al disco y al finalizar vuelves a descargar lo que falte)».

Respuesta a la consulta: se puede hacer nativo en Swift y es lo recomendado. Cada fichero se copia con un nombre temporal (`.caoba-part`), se fuerza a disco, se comprueba (tamaño y suma) y solo entonces se renombra al definitivo, así un corte nunca deja un fichero a medias con nombre bueno. Reanudar es volver a lanzar: lo que ya está completo se salta y lo temporal se rehace. Alternativas: `rsync` (el de macOS cambia según versión, con `openrsync` desde macOS 15, y su salida es incómoda de seguir) y `ditto` (sin reanudar ni comprobar); descartadas frente a nativo por control de progreso, cancelación, espacio y comprobación.

### 2. Preguntas y respuestas
- **¿Dónde va?** (1: módulo nuevo «Descargar tarjeta» en Utilidades, con la misma lista de tarjetas que «Recuperar fotos»; 2: como modo dentro de «Recuperar fotos») → Opción 1.
- **¿Cómo se organiza el destino?** (1: igual que en la tarjeta, `DCIM/100EOSR6/…`; 2: todo junto en la carpeta elegida; 3: por fecha de captura `AAAA/MM-DD/`; 4: elegir cada vez entre 2 y 3, recordando la última) → Opción 4. En los dos casos se conserva el nombre original.
- **¿Cómo se reconoce lo ya descargado?** (1: mismo nombre, tamaño y fecha → se salta; si solo coincide el nombre, es otra foto y va con sufijo `_2`, nunca se sobrescribe; 2: comparar la suma del contenido con lo del disco, infalible pero relee todo; 3: registro de descargas oculto en el destino, que aguanta renombrados) → Opción 1.
- **¿Qué se descarga?** (1: fotos y vídeos con casillas por tipo como en «Recuperar fotos», más los acompañantes con el mismo nombre `.XMP`, `.WAV`, `.THM`, `.LRF`, ignorando `MISC`, `CANONMSC`…; 2: todo `DCIM`; 3: toda la tarjeta) → Opción 1.
- **¿Ver y elegir antes de descargar?** (1: descarga directa con resumen previo «N en la tarjeta · M ya descargadas · faltan K (X GB)»; 2: cuadrícula previa con casillas; 3: las dos) → Opción 1. La cuadrícula queda para más adelante.
- **¿Cómo se comprueba cada copia?** (1: solo tamaño; 2: suma de comprobación al leer la tarjeta y relectura de la copia, con un reintento y aviso si vuelve a fallar; 3: elegible, con suma por defecto) → Opción 2.
- **¿Qué pasa al terminar?** (1: resumen con copiadas, ya estaban y fallidas, «Mostrar en el Finder», «Expulsar tarjeta», «Nueva descarga» y notificación si la app está en segundo plano; 2: además casilla «Expulsar la tarjeta al terminar», recordada) → Opción 2.
- **Aportación del usuario al revisar el plan**: «es normal que para una misma sesión haya varias SD o cámaras, así que desde la pantalla al terminar con una SD se expulsará y se meterá otra para seguir... revisa que no habrá problema con eso».
  Respuesta: se revisó el plan y se corrigió lo que fallaba con varias tarjetas (ver Decisiones). Plan aprobado por el usuario con esos cambios («si»).

### 3. Fuentes analizadas
- `RecoverySession`, `ExternalDiskMonitor`, `DiskMounter`, `RecoveryFileGroup` y `PhotoOrganizer` (para reutilizar la lista de tarjetas, los grupos de tipos y las carpetas por fecha), `Module` y `ContentView`.
- Estructura de tarjetas: Canon (`DCIM/100EOSR6`, `CANONMSC/*.CTG`, `MISC`), Sony (vídeo XAVC en `PRIVATE/M4ROOT/CLIP`, con miniaturas en `THMBNL` que no se tocan), Panasonic y Sony AVCHD (`PRIVATE/AVCHD/BDMV/STREAM`).

### 4. Decisiones
- **Nativo**, en `CaobaCore/CardImport`: escáner, plan, copia comprobada e importador, sin interfaz y con 6 tests (lectura de la tarjeta, organización, saltar lo que ya está, dos tarjetas con los mismos nombres descargadas por turnos y repetidas, copia comprobada y reanudar tras un corte, pausa por espacio y cancelar).
- **Además de `DCIM`, las carpetas de vídeo de Sony y Panasonic**: si no, su vídeo no se descargaría. Sus miniaturas (`THMBNL`) quedan fuera porque no están en esas carpetas.
- **Fecha = fecha del fichero** que pone la cámara: se lee al instante (leer los metadatos de miles de RAW desde la tarjeta sería lento) y coincide con la hora de la foto.
- **«Ya está» mira también los sufijos** (`_2`, `_3`…): sin esto, repetir la segunda tarjeta de una sesión duplicaba sus fotos con nombres repetidos (lo detectó la revisión pedida por el usuario).
- **Siguiente tarjeta** = disco que no estaba conectado al empezar la descarga y que no es el de destino. En la primera versión valía «cualquier otra», y al probar ofrecía la imagen del simulador que ya estaba conectada (en la vida real, el propio disco USB de destino). La lista de discos avisa a la sesión de cada cambio (`onChange`) para enterarse aunque se esté en otro módulo.
- **Pausa y espacio**: pausa entre fotos (no a mitad de una); antes de cada foto se mira que quepa con 50 MB de margen y, si no, se pausa y «Continuar» espera a que haya sitio.
- **`ExternalDiskMonitor` en `AppState.disks`**, compartido por los dos módulos; `ExternalDiskRow` (antes privada de «Recuperar fotos») se reutiliza.
- Comprobado con dos imágenes FAT32 de prueba (CANON_A con 12 JPG y un `.XMP`, CANON_B con tres JPG con los mismos nombres) y capturas: descarga completa idéntica al byte y con la fecha original; con dos fotos nuevas en A, «2 copiadas · 12 ya estaban»; al meter B tras terminar, botón «Descargar CANON_B (Canon · 209,7 MB)»; B se guarda como `IMG_0001_2.JPG`…, idénticas a las de B y sin tocar las de A; repetir B da «3 ya descargadas · faltan 0». 194 tests.
- Pruebas por línea de comandos: `--state cardImport.card=<disco>` y `cardImport.start=1`.
- Traducción al inglés de los 43 textos nuevos.

### 5. Alternativas descartadas
- `rsync` / `openrsync`: cambia según la versión de macOS y su salida es incómoda de seguir para el progreso; `ditto`: sin reanudar ni comprobar.
- Comparar contenido (suma) para saber si ya está: relee todo lo descargado en cada repetición (respuesta 3).
- Registro de descargas en el destino: más complejo y frágil (respuesta 3).
- Cuadrícula previa para elegir fotos: para más adelante (respuesta 5).
- Leer la fecha de los metadatos para «Por fecha»: más lento desde la tarjeta y en la práctica igual que la del fichero.
- Pausar a mitad de una foto: complica la copia comprobada y una foto tarda segundos.

### 6. Pendiente de comprobar
- Con la SD real y en el lector del Mac: velocidad, expulsión y que al meter otra tarjeta en la misma ranura se ofrezca.
- La pantalla de progreso con una descarga larga (en la prueba las descargas duran menos de un segundo), la pausa manual y la pausa por espacio con un disco que se llena de verdad.
- La notificación de macOS con la app en segundo plano (la primera vez pide permiso).
- Tarjetas Sony y Panasonic con vídeo en `PRIVATE`.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-14 — Descargar tarjeta: elegir qué sesiones descargar

### 1. La petición tal como se ha entendido
- Al leer la tarjeta, las fotos se agrupan en **sesiones** por la hora de cada foto: si entre una y la siguiente hay más hueco del elegido, empieza otra.
- Selector «Separar sesiones con más de»: 1 h, 2 h, 4 h, 8 h o «Por días»; empieza en 4 h y se recuerda.
- Lista de sesiones, de la más reciente a la más antigua, cada una con casilla, fecha y horas, fotos, tamaño, estado («faltan 412», «faltan 12 de 230», «ya descargada»), una tira de unas 6 miniaturas repartidas (cargadas al verse) y «Ver todas» (la sesión entera en QuickLook, con flechas).
- Por defecto marcadas las que tienen algo pendiente; las ya descargadas, desmarcadas.
- El resumen y «Descargar» cuentan solo lo marcado («2 sesiones marcadas · faltan 424 (10,1 GB)»). El resto de «Descargar tarjeta» no cambia.

Confirmada por el usuario («si»).

Petición original (llegó mientras se terminaba «Descargar tarjeta»): «me he dado cuenta de una cosa: puede haber fotos en la SD de sesiones pasadas... a lo mejor habría que poder hacer una selección por fechas para la copia o algo que ayude a decidir... lo normal es que haya cierta separación de tiempo en las sesiones».

### 2. Preguntas y respuestas
- **¿Cómo se elige qué descargar?** (1: sesiones detectadas solas por huecos de tiempo, en una lista con casillas, fecha, horas, fotos, tamaño y lo que falta, marcadas por defecto las que tienen algo pendiente; 2: rango de fechas desde–hasta; 3: lista por días) → Opción 1.
- **¿Cuánto hueco separa dos sesiones?** (1: fijo en 4 h; 2: ajustable con un selector de 1 h, 2 h, 4 h, 8 h o «por días», empezando en 4 h y recordado; 3: siempre por días naturales) → Opción 2.
- **¿Cómo se reconoce cada sesión?** (1: tira de unas 6 miniaturas repartidas, leídas de la tarjeta al verse; 2: además «Ver todas», que abre la sesión entera en QuickLook; 3: solo texto) → Opción 2.

### 3. Fuentes analizadas
- `CardImportSession`, `CardImportView`, `CardImportPlan` y `QuickLookThumbnails` (miniaturas de «Recuperar fotos», que sacan la vista previa que lleva dentro el RAW).

Plan aprobado por el usuario («dale»).

### 4. Decisiones
- `CardSessions` y `CardSessionGap` en `CaobaCore`, con 2 tests (hueco en el límite, varias sesiones el mismo día, la que cruza medianoche, «por días», orden y muestra repartida). 196 tests.
- Una sesión se identifica por la hora de su primera foto: así la marca no se pierde al releer la misma tarjeta.
- **Dos planes**: el de toda la tarjeta (para el estado de cada sesión) y el de lo marcado (lo que se descarga), rehecho entero y no filtrado, para que los sufijos `_2` no cuenten fotos que no se van a copiar.
- Cambiar el hueco solo reagrupa lo ya leído y vuelve a marcar las sesiones con algo pendiente.
- **Cambio en «Descargar otra tarjeta»** (pantalla final): descarga directamente solo si la tarjeta nueva tiene una sola sesión pendiente; si tiene varias, se queda en las opciones para elegir. Sin esto, se habrían descargado sin preguntar encargos antiguos que no estuvieran en la carpeta, justo lo que esta petición quiere evitar.
- Caché de miniaturas en `@State` de la vista: como propiedad normal se recreaba en cada redibujado.
- Comprobado con una imagen de prueba (PRUEBA_SES) con tres sesiones (24 oct, 1 nov y 14 nov, fechas puestas con `touch -t`) y la más antigua ya descargada: con 4 h salen tres sesiones, la del 24 oct «ya descargada» y desmarcada, resumen «2 sesiones marcadas · faltan 16 (228,2 MB)»; con 1 h, la del 14 nov se parte en dos; con la del 24 oct a medias sale «faltan 4 de 8» y marcada; la descarga copia exactamente las 20 que faltaban, sin sufijos.
- Al preparar la prueba, el clasificador de permisos bloqueó crear la imagen con el nombre «EOS_DIGITAL»: la SD real del usuario está montada con ese nombre y las copias podían acabar en ella. Se repitió con un nombre propio y comprobando la ruta de montaje antes de escribir. No se escribió nada en la tarjeta del usuario.
- Traducción al inglés de los textos nuevos.

### 5. Alternativas descartadas
- Rango de fechas o lista por días (respuesta 1): obligan a pensar en fechas; las sesiones salen solas.
- Hueco fijo (respuesta 2): no separa dos encargos el mismo día.
- Filtrar el plan de toda la tarjeta en vez de rehacerlo: los sufijos podían saltar números por fotos no marcadas.
- Sesiones por EXIF en vez de la fecha del fichero: más lento leyendo de la tarjeta; la fecha del fichero es la de la foto.

### 6. Pendiente de comprobar
- Con la SD real: sesiones de encargos reales, rapidez de las miniaturas con RAW desde el lector y «Ver todas» con cientos de fotos.
- Desmarcar una sesión a mano y descargar (comprobado el cálculo, no el clic).
- Sin commit ni publicación hasta que lo indique el usuario.
- Publicado junto con la petición anterior («Descargar tarjeta») a petición del usuario («al finalizar haz commit, push y lanza release») en la versión 3.24.0, con release en GitHub. Las dos peticiones van en un mismo commit porque tocan los mismos ficheros.

## 2026-11-15 — Ruta por defecto en Ajustes para elegir origen y destino

### 1. La petición tal como se ha entendido
- En **Ajustes**, una opción nueva «Carpeta inicial de los diálogos» con «Elegir…» y «Quitar». Sin carpeta puesta, todo funciona como ahora.
- Es **una sola ruta** para todos los diálogos de elegir carpeta o fichero (origen, destino, marca de agua, logo del QR, fotos del collage, presets…) y para los de guardar.
- **Solo marca dónde se abre el diálogo**: no rellena el origen ni el destino; hay que elegir igual.
- **Al abrir la app**, el primer diálogo empieza en esa ruta. Desde ahí, cualquier diálogo se abre donde se eligió la última vez, sea del módulo que sea: si se eligió una carpeta, en la carpeta que la contiene (para ver sus hermanas); si se eligió un fichero, en su carpeta. Al cerrar la app se olvida y la siguiente vez vuelve a empezar en la ruta por defecto.
- Si la ruta ya no existe (por ejemplo, un disco desconectado), el diálogo se abre donde decida macOS, sin avisos.
- **Excepciones que siguen igual**: guardar un fichero único (se abre en el destino o, si no hay, en el origen), cambiar la música del Slideshow y cambiar otro fichero del Slideshow (se abren en la carpeta del actual).
- Arrastrar carpetas o usar «Recientes» no cambia la última carpeta: solo cuenta lo elegido en un diálogo.

**No confirmada.** El usuario contestó «no exactamente... vamos a ver cómo adaptarlo» y amplió la petición (ver abajo). Se reabren las preguntas sobre la petición ampliada.

Petición ampliada (resumida con las palabras del usuario):
- La forma normal de trabajar en el estudio: una carpeta por año (`2026`) y dentro una carpeta por sesión con fecha y nombre (`2026-11-15 ALEX y SOFIA`). Dentro de la sesión: `RAW` (donde se descargan todas las SD), el catálogo de Lightroom y `JPG` con las fotos finales.
- `JPG` es el origen habitual de Slideshow, Collage, Renombrador…; el destino suele ser la carpeta de la sesión con otro nombre («estaría bien facilitar algo automático»).
- Casi siempre solo cambia el origen: p. ej. en el Slideshow de las sesiones de Navidad se repite la música, la portada final, etc. → poder prefijar ajustes y cambiar solo el origen, con varios juegos de ajustes.
- El Renombrador suele usar el nombre de la sesión + un autonumérico.
- «Quizás la app debería gestionar el concepto de sesión». El objetivo es facilitar la rutina diaria del estudio, que es casi siempre repetitiva.
- En Ajustes se podrían preestablecer esos aspectos (otros estudios no nombrarán así las sesiones).
- Algunas herramientas no necesitan una sesión para trabajar con un origen de fotos.

**La petición ampliada tal como se ha entendido** (con las respuestas de abajo):

Objetivo: que CAOBA entienda las **sesiones** del estudio para que la rutina diaria —repetitiva casi siempre— se haga con menos clics. Se entrega por fases, cada una probada antes de la siguiente.

**Fase A — Sesiones**
- **Ajustes › Sesiones** (campos sencillos, con la estructura del estudio de partida):
  - Carpeta raíz (p. ej. `~/Fotos/Sesiones`).
  - Casilla «Una carpeta por año» (marcada).
  - Nombre de la sesión: formato de fecha (`AAAA-MM-DD`) y si va delante o detrás del nombre → `2026-11-15 ALEX y SOFIA`.
  - Subcarpetas: `RAW` (descargas), `JPG` (fotos finales), `Lightroom`; se pueden renombrar, quitar o añadir, y se marca cuál es la de descargas y cuál la de finales.
  - Nombre del destino de cada módulo dentro de la sesión (Procesador → `JPG web`, Marca de agua → `JPG marca`, Collage → `Collages`, Slideshow → `{fecha_sesion} {sesion} - Slideshow`, Contact Sheet → `… - Contact Sheet`).
- **Sesión activa** arriba en la barra lateral, común a toda la app y recordada al cerrarla: lista de las sesiones encontradas en la raíz (de la más reciente a la más antigua, con buscador), «Nueva sesión» (fecha —hoy por defecto— y nombre; crea la carpeta y sus subcarpetas) y «Sin sesión».
- Con sesión activa, Slideshow, Collage, Contact Sheet, Procesador, Marca de agua, Renombrador y Metadatos salen con origen `JPG` y, donde lo hay, el destino de Ajustes dentro de la sesión. Se puede cambiar a mano. QR, Shutter Count y Recuperar fotos la ignoran. Si se elige a mano una carpeta que está dentro de otra sesión, también se reconoce para el destino.
- Si ya existe el destino, lo que la app ya hace hoy (preguntar o sufijo, según el módulo).
- **Diálogos de elegir carpeta o fichero**: el primero de cada apertura de la app se abre en la sesión activa o, sin sesión, en la raíz; después, en la última carpeta usada en cualquier diálogo (la que contiene a la carpeta elegida, o la del fichero elegido). Siguen igual: guardar un fichero único y cambiar música u otro fichero del Slideshow. Arrastrar o «Recientes» no cuentan. Si la carpeta no existe, donde decida macOS.

**Fase B — Descargar tarjeta**: con sesión activa el destino es su `RAW`; sin sesión, al marcar fotos de la tarjeta se ofrece «Crear sesión» con la fecha de esas fotos (solo se escribe el nombre), se crean las carpetas, se descarga en `RAW` y esa sesión queda activa.

**Fase C — Renombrador**: marcadores `{sesion}` y `{fecha_sesion}` (`{nombre}` sigue siendo el nombre original del fichero), patrones guardados con nombre y, con sesión activa, el patrón por defecto de Ajustes (p. ej. `{sesion}_{n}`).

**Fase D — Plantillas**: plantillas con nombre en el Slideshow que guardan todo menos las fotos (canciones, portada, cierre, textos, marca de agua, transiciones, duraciones, formato), con marcadores `{sesion}` y `{fecha_sesion}` en los textos; y presets con nombre en Contact Sheet como los de Procesador, Marca de agua y Collage.

Confirmada por el usuario («prepara el plan y lánzalo directamente»): el plan de la fase A no espera aprobación.

Petición original: «podría asignarse en ajustes una ruta por defecto para cada vez que se busca un origen o destino en el programa?».

### 2. Preguntas y respuestas
- **¿Qué hace la ruta por defecto?** (1: el diálogo de elegir carpeta o fichero se abre ya en esa ruta, pero hay que elegir igual; 2: además el origen o destino aparece ya puesto al abrir un módulo, sin elegir nada; 3: depende de si es origen o destino) → Opción 1: solo el punto de partida del diálogo.
- **¿Cuántas rutas?** (1: una sola para todo; 2: dos, una para origen y otra para destino; 3: una por módulo) → Opción 1: una sola para todo.
- **¿Siempre en la ruta por defecto, o solo cuando no hay otra mejor?** (1: siempre; 2: la ruta por defecto la primera vez, y después donde se eligió la última vez; 3: si el módulo ya tiene una carpeta relacionada —el origen al elegir destino, la carpeta de la música actual—, se abre ahí, y si no, en la ruta por defecto) → Opción 2: la primera vez en la ruta por defecto, después donde se eligió la última vez.
- **¿Qué es «la primera vez»?** (1: el primer diálogo cada vez que se abre la app, y desde ahí la última carpeta usada en cualquier diálogo; 2: lo mismo, pero contando cada módulo por separado; 3: la última carpeta se recuerda también entre aperturas de la app, y la ruta por defecto solo vale si nunca se eligió nada o la última ya no existe) → Opción 1: el primer diálogo de cada apertura de la app, y después la última carpeta usada en cualquier diálogo.
- **Los diálogos que hoy se abren en una carpeta relacionada** (guardar un Slideshow o collage junto al destino u origen; cambiar la música o la imagen en la carpeta de la actual) (1: siguen igual, la regla nueva solo para el resto; 2: todos siguen la regla nueva) → Opción 1: siguen igual.

Preguntas sobre la petición ampliada:
- **¿La sesión la crea CAOBA o solo la reconoce?** (1: CAOBA la crea —nombre y fecha— con su estructura de carpetas y luego se elige de una lista; 2: CAOBA solo reconoce las carpetas que ya existen dentro de la carpeta raíz; 3: las dos cosas) → Opción 3: reconoce las que existen y además «Nueva sesión» crea la estructura.
- **¿Cómo se configura la estructura en Ajustes?** (1: campos fijos —carpeta raíz, ¿carpeta por año?, formato del nombre de sesión, nombres de las subcarpetas RAW/JPG/Lightroom—; 2: una plantilla de ruta con marcadores, p. ej. `{año}/{fecha} {nombre}/RAW`; 3: lo del estudio fijo, sin configurar) → Opción 1: campos sencillos, con la estructura del estudio como valor de partida.
- **¿Cómo se usa la sesión en los módulos?** (1: una «sesión activa» elegida arriba en la barra lateral, común a toda la app, que rellena origen y destino de los módulos que la usan; 2: cada módulo tiene su propio «Elegir sesión» junto a «Elegir carpeta»; 3: no hay sesión activa: al elegir como origen una carpeta que está dentro de una sesión, CAOBA lo detecta solo) → Opción 1: sesión activa común en la barra lateral, combinada con la 3 (si se elige a mano una carpeta dentro de otra sesión, también se reconoce).
- **¿Qué destino pone la sesión en cada módulo?** (1: dentro de la carpeta de la sesión, con un nombre por módulo configurable en Ajustes —p. ej. Procesador → `JPG web`, Marca de agua → `JPG marca`, Slideshow → fichero `ALEX y SOFIA - Slideshow.mp4`—; 2: igual pero con nombres fijos, sin configurar; 3: siempre la carpeta de la sesión y el nombre lo pone el usuario cada vez) → Opción 1: dentro de la sesión, con nombre por módulo configurable en Ajustes.
- **Plantillas del Slideshow: ¿qué guardan?** (1: todo menos las fotos —música, portada, cierre, transiciones, duración, formato de salida—; 2: lo mismo, y además los textos de portada pueden llevar marcadores como `{nombre}` o `{fecha}` de la sesión; 3: solo los ajustes de salida, sin música ni portada) → Opción 2: todo menos las fotos, y los textos admiten marcadores de la sesión. (Nota: en el Renombrador `{nombre}` ya es el nombre original del fichero, así que el de la sesión se llamará distinto, p. ej. `{sesion}`.)
- **Renombrador con sesión** (1: marcadores nuevos `{sesion}` y `{fecha_sesion}` + presets de patrón con nombre, y con sesión activa se propone un patrón por defecto configurable en Ajustes, p. ej. `{sesion}_{n}`; 2: solo los marcadores nuevos; 3: solo el patrón por defecto) → Opción 1: marcadores `{sesion}` y `{fecha_sesion}`, presets de patrón y patrón por defecto en Ajustes.
- **Descargar tarjeta con sesiones** (1: con sesión activa el destino es su `RAW`; sin sesión, al marcar una sesión de fotos de la tarjeta se ofrece «Crear sesión» con la fecha de esas fotos y solo hay que escribir el nombre; 2: solo destino `RAW` de la sesión activa; 3: no cambia) → Opción 1: destino `RAW` de la sesión activa, o «Crear sesión» con la fecha de las fotos, y esa sesión queda activa.
- **¿Qué módulos usan la sesión?** (1: Slideshow, Collage, Contact Sheet, Procesador, Marca de agua, Renombrador y Metadatos con origen `JPG` —destino según Ajustes donde lo hay—; Descargar tarjeta con `RAW`; QR, Shutter Count y Recuperar fotos la ignoran; 2: otra lista) → Opción 1: el reparto propuesto.
- **¿Dónde se abren ahora los diálogos de elegir carpeta?** (1: con sesión activa, en la carpeta de la sesión; sin sesión, en la carpeta raíz de sesiones; y se mantiene lo ya respondido —tras elegir algo, la última carpeta usada, y las tres excepciones—; 2: siempre en la carpeta raíz; 3: se olvida la idea original, ya no hace falta) → Opción 1: en la sesión activa o, sin sesión, en la raíz; luego la última carpeta usada; las tres excepciones siguen igual.
- **¿Todo de golpe o por fases?** (1: por fases, cada una usable y probada antes de la siguiente —A: Ajustes, sesiones, sesión activa, destinos y diálogos; B: Descargar tarjeta con sesiones; C: Renombrador; D: plantillas del Slideshow y presets de Contact Sheet—; 2: todo junto) → Opción 1: por fases (A, B, C, D).

### 3. Fuentes analizadas
- `AppState` (`chooseSourceFolder`, `chooseDestinationFolder`, `chooseDestinationFile`), `SettingsView` en `ContentView`, `Preferences` y los `NSOpenPanel` de los módulos (Recuperar, Descargar tarjeta, Marca de agua, QR, Collage, Slideshow, Cuentadisparos).

Plan de la fase A (sin espera de aprobación, a petición del usuario):
1. `CaobaCore/Sessions/SessionLayout.swift`: la estructura configurable (raíz, carpeta por año, formato de fecha, fecha delante o detrás, subcarpetas, cuál es la de descargas y cuál la de finales, nombres de destino por módulo) y `StudioSession` (carpeta, fecha, nombre). Funciones puras y probadas: nombre de carpeta, reconocer un nombre, buscar sesiones en la raíz, crear una sesión con sus subcarpetas, encontrar la sesión que contiene una carpeta, rellenar `{sesion}` y `{fecha_sesion}`.
2. `StudioSessions` en la app (`@Observable`): estructura guardada en preferencias, sesión activa recordada, lista y creación.
3. Ajustes con pestañas «General» y «Sesiones».
4. Selector de sesión arriba en la barra lateral: lista con buscador, «Nueva sesión…» y «Sin sesión».
5. Origen y destino automáticos: al activar una sesión, el origen pasa a su `JPG`; al cambiar de módulo o de origen, si el origen está dentro de una sesión, el destino se rellena con el nombre de Ajustes.
6. Carpeta inicial de los diálogos: un ayudante común que decide dónde se abre cada diálogo y recuerda la última carpeta elegida.
7. Tests, textos en inglés, documentación y comprobación con la app.

### 4. Decisiones
Fase A hecha:
- **Motor** en `CaobaCore/Sessions/SessionLayout.swift` con 7 tests (203 en total): nombres en los 4 formatos y las 2 posiciones, carpetas que no son sesión, crear (con año, sin año, repetida), lista ordenada, sesión que contiene una carpeta, destinos con marcadores y sufijo « 2», y lectura tolerante de lo guardado.
- Una carpeta es sesión solo si su nombre sigue el formato **exacto** (fecha válida + espacio + nombre). Los formatos de fecha son todos de ancho fijo para separar fecha y nombre sin ambigüedad.
- Se reconoce una sesión **por el nombre de la carpeta**, esté o no dentro de la raíz: así funciona también con carpetas elegidas a mano en otro disco.
- La lista mira la raíz y sus carpetas de año (4 cifras) a la vez, sea cual sea la casilla «Una carpeta por año»: encuentra las sesiones de las dos formas de organizarlas.
- El destino solo se rellena cuando acaba de vaciarse (cambio de módulo o de origen): nunca pisa lo que el usuario eligió a mano en ese módulo.
- Para ficheros (Slideshow, Contact Sheet), si el nombre ya existe se propone « 2», « 3»…: un destino rellenado solo no pasa por el diálogo de guardar, que es el que preguntaría antes de reemplazar.
- El destino de la sesión no se pone si coincide con el origen (la app no deja guardar en la carpeta de las fotos).
- El Renombrador con sesión pasa a «en su sitio» (`overwrite`), que se puede deshacer desde su historial.
- La sesión activa se guarda por la ruta de su carpeta; si al abrir la app ya no existe, se arranca sin sesión.
- En modo captura (`--screenshot`) la sesión no pone el origen al arrancar, para que las capturas sean repetibles.
- «Sin sesión» no vacía el origen: solo deja de haber sesión activa.
- Selector en la barra lateral con nombre y fecha en dos líneas: la carpeta completa no cabía y salía cortada («2026-11…y SOFIA»).
- Ajustes pasa a tener pestañas («General» y «Sesiones»): la de sesiones es larga y no cabía en la ventana de antes.
- Al renombrar o quitar una subcarpeta en Ajustes, si era la de descargas o la de finales, la elección la sigue.
- Diálogos: un ayudante común (`DialogFolders` + `runFromStartFolder()`/`runKeepingFolder()`) en los 19 sitios que abren un diálogo, en lugar de repetir la lógica en cada uno.
- Comprobado con sesiones de prueba en el scratchpad (no en la SD del usuario): Procesador → `…/JPG web`, Collage → `…/Collages`, Slideshow → `2026-11-15 ALEX y SOFIA - Slideshow.mp4`, Renombrador en su sitio, lista con tres sesiones (dos años) y la activa marcada, hoja «Nueva sesión» con la ruta que se creará y Ajustes › Sesiones. Las preferencias de prueba se borraron después.
- Textos nuevos traducidos al inglés.

### 5. Alternativas descartadas
- Una sola «ruta por defecto» para los diálogos (la petición original): el usuario la amplió a sesiones; la ruta queda como la carpeta raíz de sesiones.
- Diálogo siempre en la ruta por defecto (pregunta 3, opción 1): obliga a navegar cada vez a la misma carpeta durante el día.
- Rutas por módulo (pregunta 2): Ajustes mucho más largo para poca ganancia; con las sesiones ya no hace falta.
- Plantilla de ruta con marcadores en Ajustes (`{año}/{fecha} {nombre}`): más flexible, pero difícil para quien no programa.
- Elegir sesión en cada módulo: en un día se hacen varias cosas seguidas para la misma sesión.
- Crear la carpeta `JPG` si falta al activar la sesión: el usuario puede tenerla con otro nombre; mejor avisar y que elija.
- Reconocer sesiones solo dentro de la raíz: fallaría con discos externos o sesiones antiguas fuera de la raíz.
- Usar `{nombre}` para el nombre de la sesión: en el Renombrador ya es el nombre original del fichero.

### 6. Pendiente de comprobar
- Con clics de verdad: elegir sesión, buscar, «Nueva sesión» (crea las carpetas y la deja activa), «Sin sesión» y el aviso de una sesión sin `JPG`.
- Que los diálogos empiecen en la sesión y luego sigan a la última carpeta (no se puede capturar desde línea de comandos).
- Editar Ajustes › Sesiones con la estructura real del estudio (raíz en el disco de fotos).
- Fases B (Descargar tarjeta), C (Renombrador) y D (plantillas del Slideshow y presets de Contact Sheet): se harán cuando el usuario dé por buena la A.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Sesiones: más formatos de fecha en el nombre

### 1. La petición tal como se ha entendido
- El selector de formato de fecha de Ajustes › Sesiones pasa de 4 a **16 formatos**, todos numéricos y de ancho fijo: separador guion, punto, guion bajo o ninguno × año delante (`2026-11-15`) o día delante (`15-11-2026`) × año de 4 o de 2 cifras (`26-11-15`, `15-11-26`).
- En el desplegable, agrupados: primero los de año delante y luego los de día delante, cada uno mostrado con la fecha de hoy.
- Los años de 2 cifras se leen como 20xx.
- Lo ya guardado (los 4 formatos actuales) sigue valiendo sin tocar nada.
- Sin mes en letra ni formato libre.
- **Añadido por el usuario** (con captura de «Nueva sesión»): «no uses estos nombres como ejemplo, algo más genérico, también en ajustes». En la hoja «Nueva sesión» y en el ejemplo de Ajustes › Sesiones se cambia «ALEX y SOFIA» por un texto genérico: «Nombre de la sesión». De paso, la ruta de la hoja se recorta por el principio para que se vea el final (hoy se corta justo en el nombre).

Confirmada por el usuario («si»).

Petición original (con captura del selector de formato de Ajustes › Sesiones): «ofrecer más opciones de formatos en las fechas».

### 2. Preguntas y respuestas
- **¿Qué formatos?** (1: ampliar la lista con más formatos numéricos de ancho fijo —con guion, punto, guion bajo o junto; año delante o día delante; año con 4 o 2 cifras—; 2: lo mismo y además los que llevan el mes en letra —`15 nov 2026`, `2026-nov-15`—; 3: un campo libre donde escribir el formato, p. ej. `AAAA_MM_DD`) → Opción 1: más formatos numéricos de ancho fijo.

### 3. Fuentes analizadas
- `SessionDateFormat` y `SessionLayout.parse(folderName:)` (`CaobaCore/Sessions/SessionLayout.swift`), `SessionSettingsView`.

### 4. Decisiones
- 16 casos en `SessionDateFormat`; los 4 de la primera versión conservan nombre y valor guardado, así lo que ya está en Ajustes sigue valiendo.
- Año de 2 cifras siempre 20xx (`twoDigitStartDate` = 2000), para que una sesión de 2069 no se lea como 1969.
- Desplegable con los de año delante, una línea y los de día delante, cada uno con la fecha de hoy.
- Ejemplos genéricos «Nombre de la sesión» en la hoja, en Ajustes, en los comentarios del código y en la documentación (los tests mantienen sus nombres de prueba).
- La ruta de la hoja «Nueva sesión» va en una línea recortada por el principio.
- Test nuevo con los 16 formatos (escribir y volver a leer la misma fecha) y una fecha imposible. 204 tests.

### 5. Alternativas descartadas
- Mes en letra (`15 nov 2026`): no es de ancho fijo y dependería del idioma.
- Formato libre: hay que entender la notación; con 16 fijos se cubre lo habitual.
- Tres desplegables (separador, orden, año): más controles para lo mismo; uno solo se ve de un vistazo.

### 6. Pendiente de comprobar
- Abrir el desplegable en la app (no se puede capturar abierto desde línea de comandos).
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Sesiones, fase B: Descargar tarjeta con sesiones

### 1. La petición tal como se ha entendido
La fase B de la petición «Ruta por defecto en Ajustes para elegir origen y destino» (ya confirmada allí, pregunta «Descargar tarjeta con sesiones», opción 1):
- Con sesión activa, el destino de «Descargar tarjeta» es su carpeta de descargas (`RAW`).
- Sin sesión (o para un encargo nuevo), al marcar sesiones de la tarjeta se ofrece «Crear sesión…» con la fecha de esas fotos: solo hay que escribir el nombre; se crean las carpetas, se descarga en `RAW` y esa sesión queda activa.

Arrancada por el usuario («si» a «¿Empiezo con la fase B?»), tras señalar con una captura que «Descargar tarjeta» no proponía el `RAW` de su sesión activa.

### 2. Preguntas y respuestas
- Sin preguntas nuevas: lo decidido en la petición de la fase A.

### 3. Fuentes analizadas
- `CardImportSession` (destino recordado en `caoba.cardImport.destination`, `scheduleScan`, `regroup`, `isBusy`), `CardImportActionBar`, `NewSessionSheet`, `AppState.activateSession`.

Plan (sin espera de aprobación, como en la fase A):
1. `AppState.activateSession`: con sesión, el destino de la descarga pasa a su `RAW` (si no hay una descarga en marcha), sin perder las sesiones marcadas de la tarjeta.
2. `CardImportSession`: cambiar el destino conservando lo marcado, fecha de la primera foto marcada, y «empezar cuando esté listo».
3. Barra de la descarga: «Crear sesión…» (con la carpeta raíz configurada y algo marcado), la sesión de destino a la vista y un aviso si las fotos marcadas son de otro día que la sesión activa.
4. `NewSessionSheet` con fecha inicial y «Crear y descargar».

### 4. Decisiones
- Al activar una sesión, el destino de la descarga pasa a su `RAW` aunque el usuario estuviera en otro módulo; con una descarga en marcha no se toca.
- Se conservan las sesiones de la tarjeta que estaban marcadas al cambiar el destino: sin esto, crear la sesión volvía a marcar «todo lo pendiente» y se perdía la elección del usuario.
- «Crear sesión…» está siempre que haya carpeta raíz (también con una sesión activa), porque lo normal es meter la tarjeta de un encargo nuevo con la sesión de ayer aún activa. El botón de la hoja es «Crear y descargar»: crea, activa y empieza en cuanto la tarjeta está leída.
- Fecha propuesta: la de la primera foto marcada.
- Aviso (no bloquea) si ninguna foto marcada es del día de la sesión activa: es el error fácil de descargar un encargo en la sesión de otro.
- De paso: con una tarjeta sin ficheros de los tipos elegidos salía «Ya está todo descargado en esta carpeta»; ahora dice «En la tarjeta no hay ficheros de los tipos elegidos».
- Para probar sin tocar la sesión del usuario: `--state session.activate=<carpeta>` activa una sesión sin guardarla en modo captura.
- Comprobado con una imagen FAT32 de solo lectura (`CANON_A`, 14 fotos del 14-11) y la sesión de prueba del 15-11: destino `…/2026-11-15 ALEX y SOFIA/RAW`, aviso de otro día, 14 copiadas y comprobadas en `RAW`. Las preferencias de la descarga que cambió la prueba (tipos y destino) se dejaron como las tenía el usuario, y su sesión activa no cambió.
- Textos nuevos traducidos al inglés.

### 5. Alternativas descartadas
- Cambiar el destino solo al entrar en «Descargar tarjeta»: si la sesión se elige estando ya en el módulo, no se enteraría.
- Bloquear la descarga si las fechas no coinciden: hay encargos de varios días o tarjetas descargadas al día siguiente; basta con avisar.
- Empezar a descargar al crear la sesión sin decirlo en el botón: por eso se llama «Crear y descargar».

### 6. Pendiente de comprobar
- Con clics: «Crear sesión…» → «Crear y descargar» con una tarjeta real (crea las carpetas, la activa y descarga en `RAW`).
- Elegir otra sesión en la barra lateral con la pantalla de descarga abierta y sesiones marcadas: tiene que conservar las marcas.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Descargar tarjeta: huecos más cortos entre sesiones y no perder lo marcado al cambiar el destino

### 1. La petición tal como se ha entendido
- «Separar sesiones con más de» suma 15 min, 30 min y 45 min a lo que había (1 h, 2 h, 4 h, 8 h y «Por días»).
- Las sesiones de la tarjeta marcadas se conservan al cambiar el destino con «Elegir…», y también al cambiar los tipos de fichero o la organización (todo junto / por fecha). Solo se vuelve a «marcar lo pendiente» al cambiar de tarjeta.

Confirmada por el usuario («si»).

Petición original: «para descargar tarjeta: hay que reducir por lo menos a media hora la diferencia entre fotos para separar sesiones. Si tengo seleccionado qué descargar y cambio el destino, vuelve a recargar la pantalla y pierdo lo seleccionado».

### 2. Preguntas y respuestas
- **¿Qué huecos cortos se añaden?** (1: solo 30 min; 2: 15 y 30 min; 3: 15, 30 y 45 min) → Opción 3: 15, 30 y 45 min.

### 3. Fuentes analizadas
- `CardSessionGap` (`CaobaCore/CardImport/CardSessions.swift`), `CardImportSession` (`regroup`, `selectionToKeep`, `changeDestination`), `CardImportActionBar.chooseDestination`.

### 4. Decisiones
- `CardSessionGap` con `fifteenMinutes`, `thirtyMinutes` y `fortyFiveMinutes` delante de los que había; lo guardado sigue valiendo (los valores antiguos no cambian). Test nuevo con tres minisesiones separadas 20 y 40 min. 205 tests.
- La causa de perder lo marcado: cada cambio de opción relee la tarjeta y, al agrupar, se volvía a «marcar lo pendiente». Ahora `scheduleScan` guarda lo marcado y la lectura lo respeta (solo las sesiones que sigan existiendo); si no queda ninguna (p. ej. al cambiar el hueco, que cambia las sesiones), se marca lo pendiente como antes.
- Con otra tarjeta, al volver a las opciones tras descargar y en «Descargar otra tarjeta» se marca lo pendiente (`keepingSelection: false`): lo marcado ya no aplica.
- «Elegir…» del destino usa `changeDestination(to:)`: si se elige la misma carpeta, no se relee la tarjeta.

### 5. Alternativas descartadas
- Solo 30 min (respuesta 1): el usuario quiso más precisión para minisesiones seguidas.
- Conservar lo marcado solo al cambiar el destino: cambiar los tipos o la organización también lo perdía, y es el mismo fallo.

### 6. Pendiente de comprobar
- Con clics: marcar/desmarcar sesiones, cambiar destino, tipos u organización, y que las marcas sigan.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Descargar tarjeta: sesiones en una columna a la derecha

### 1. La petición tal como se ha entendido
- Si la ventana es lo bastante ancha (unos 1100 pt de contenido), la pantalla de opciones de «Descargar tarjeta» se parte en dos columnas: a la izquierda «Tarjeta», «Qué descargar» y «Cómo organizarlas»; a la derecha «Sesiones en la tarjeta», que ocupa todo el alto y se desplaza por su cuenta (una tarjeta puede tener muchas sesiones).
- Si no cabe, todo en una columna como hoy.
- En la columna derecha la tira de miniaturas se ajusta al ancho (menos miniaturas si no caben las 6).
- La barra de abajo (destino, «Crear sesión…», «Descargar») sigue igual, a todo lo ancho.

*Confirmada por el usuario («si»).*

Petición original (llegó mientras se terminaba la anterior): «si hay espacio en esa pantalla, que la selección de secciones sea una columna a la derecha del resto de opciones» («secciones» se entiende como las sesiones de la tarjeta).

### 2. Preguntas y respuestas
- Sin preguntas: el «si hay espacio» deja claro que con poco ancho se queda como está.

### 3. Fuentes analizadas
- `CardImportView`, `CardImportSetupView`, `CardSessionsView`.

### 4. Decisiones
- Umbral de 1.100 pt medido con `GeometryReader` (la app va desde macOS 14). Columna de opciones fija de 400 pt: lo que piden «Tarjeta» y los tipos sin apretar; el resto, para las sesiones.
- Sin sesiones en la tarjeta (o sin tarjeta) se queda en una columna: una columna derecha vacía no aporta nada.
- Las tres tarjetas de opciones se sacan a `CardImportOptionsView` para usarlas en los dos montajes sin duplicar código.
- Miniaturas con `ViewThatFits`: 6, 4, 2 o ninguna; «Ver todas» siempre queda.

### 5. Alternativas descartadas
- `ViewThatFits` para elegir entre una y dos columnas: con `ScrollView` dentro no mide bien el ancho que necesita cada opción.
- `onGeometryChange`: más limpio, pero no hay garantías con el mínimo de macOS 14.

### 6. Pendiente de comprobar
- Comprobado con capturas a 1.500 y 1.000 de ancho con la tarjeta de prueba `CANON_A`. Falta probarlo con una tarjeta con muchas sesiones (el desplazamiento de la columna derecha).
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Descargar tarjeta: casilla general de sesiones y dos columnas desde 900 pt

### 1. La petición tal como se ha entendido
- Los botones «Marcar todas» y «Desmarcar todas» desaparecen. En su lugar, una casilla general delante del título «Sesiones en la tarjeta», al estilo del Finder o de Mail:
  - marcada si están todas las sesiones marcadas;
  - vacía si no hay ninguna;
  - con un guion si solo hay algunas.
  - Al pulsarla con guion o vacía, se marcan todas; al pulsarla marcada, se desmarcan todas.
- Las dos columnas aparecen desde 900 pt de ancho de contenido (antes, 1.100). Por debajo, todo en una columna como hasta ahora.

*Confirmada por el usuario («sí»), que añade:*
- La casilla de cada sesión, alineada arriba con la primera línea del texto (la fecha), no centrada.
- «Ver todas» deja de ser un botón bajo el texto y pasa a ser una miniatura más, al final de la tira, con una lupa en el centro.

Petición original: «el marcar/desmarcar todas como una check principal donde el titulo Secciones de la tarjeta / ventana ancha a partir de 900 puntos» (con captura de la cabecera de sesiones).

### 2. Preguntas y respuestas
- Sin preguntas: el comportamiento de la casilla con guion es el habitual de macOS.

### 3. Fuentes analizadas
- `CardImportView` (`CardSessionsView`, `CardImportSetupView`), `OptionGroup` en `Theme.swift`, `CardImportSession` (`selectAllSessions`, `deselectAllSessions`).

### 4. Decisiones
- `OptionGroup` gana un `leading` opcional delante del título (con inicializadores que mantienen igual todas las llamadas de antes), para no copiar la cabecera solo en este módulo.
- Casilla general con `Toggle(sources:)` y dos fuentes («todas marcadas» y «alguna marcada»): es la forma de SwiftUI de sacar el guion. Al pulsar, la segunda llamada no hace nada, así el plan solo se rehace una vez.
- «Ver todas» (`SeeAllTile`) va siempre, también cuando no cabe ninguna miniatura.
- Al probar se vieron dos fallos de anchos, ya corregidos: en dos columnas la tira se salía (ahora la columna derecha tiene un ancho exacto) y en una columna salían 2 miniaturas cabiendo 6 (la fila repartía el hueco a partes iguales; ahora la tira va con `layoutPriority`).

### 5. Alternativas descartadas
- Una casilla de dos estados (marcar o desmarcar todas): no deja ver de un vistazo que solo hay algunas marcadas.
- Hacer la cabecera a mano en `CardSessionsView`: duplicaba el estilo de `OptionGroup`.

### 6. Pendiente de comprobar
- Comprobado con capturas a 1.250 (dos columnas) y 1.100 (una columna) de ancho de ventana con la tarjeta de prueba. Falta probar con clics el guion de la casilla general (con varias sesiones, unas marcadas y otras no) y la lupa.
- Sin commit ni publicación hasta que lo indique el usuario.
- Con la ventana a unos 1.140 pt (dos columnas justas) la columna de sesiones se desbordaba y tapaba la cabecera. Causa: cuando no cabe ninguna miniatura se piden 0 de muestra y `CardSession.sample(0)` devolvía **todas** las fotos de la sesión (14 en la tarjeta de prueba, 1.109 en la del usuario). Arreglado en `sample` (0 → ninguna, 1 → la primera) con su test; se quita el ancho exacto de la columna derecha, que no era la causa.

## 2026-11-15 — La sesión activa en la barra superior

### 1. La petición tal como se ha entendido
- El selector de sesión sale de la barra lateral y pasa a ocupar el sitio del título de la ventana, arriba a la izquierda:
  - Con sesión: el nombre de la sesión en grande con «⌄» y debajo, pequeño, «2026-11-15 · Descargar tarjeta» (fecha y módulo).
  - Sin sesión: «CAOBA ⌄» y debajo el módulo, como ahora pero pulsable.
- Al pulsarlo se abre la misma lista de hoy (buscador, sesiones, «Nueva sesión…», «Sin sesión», o el aviso de Ajustes si no hay carpeta raíz).
- El aviso naranja de «la sesión no tiene carpeta JPG» pasa a la barra de la carpeta de origen de los módulos.
- Al pasar el ratón por el título, la ruta de la sesión (como hoy en el selector).

*Confirmada por el usuario («sí»), con un cambio:* el nombre del módulo sobra arriba, porque ya sale dentro de cada módulo con la tipografía de CAOBA. Queda así:
- Con sesión: nombre de la sesión con «⌄» y debajo solo la fecha.
- Sin sesión: solo «CAOBA ⌄».

Petición original: «quizás sería interesante que la sesión con la que trabajamos tuviera protagonismo en la barra superior» (con captura: flecha del selector de sesión de la barra lateral hacia el título «CAOBA / Descargar tarjeta»).

### 2. Preguntas y respuestas
- P1: ¿La sesión se mueve a la barra superior (y sale de la lateral), se pone en las dos, o solo se enseña en el título sin cambiar el selector? — **1: se mueve a la barra superior** (sale de la lateral), como botón con nombre y fecha que abre la misma lista.
- P2: ¿Dónde, dentro de la barra superior? (1 en el centro, 2 pegado al título, 3 en lugar del título) — **3: en lugar del título**: el nombre de la sesión ocupa el sitio de «CAOBA» y debajo, pequeño, la fecha y el módulo.
- P3: ¿Qué se ve arriba cuando no hay sesión activa? (1 «Sin sesión ⌄», 2 «CAOBA ⌄») — **2: «CAOBA ⌄»** con el módulo debajo, pulsable para abrir la lista.
- P4: ¿Dónde va el aviso naranja «Esta sesión no tiene carpeta JPG…», que hoy sale bajo el selector? (1 triángulo junto al nombre, 2 en la barra de la carpeta de origen) — **2: en la barra de la carpeta de origen**, donde se elige el origen a mano.

### 3. Fuentes analizadas
- `ContentView` (barra lateral, `navigationTitle`/`navigationSubtitle`), `SessionPicker` y `SessionList` (`SessionPicker.swift`), `SourceFolderBar`.

### 4. Decisiones
- El selector va en `ToolbarItem(placement: .navigation)`, que es el sitio del título, y el título se oculta. Desde macOS 15 con `.toolbar(removing: .title)`, que conserva «CAOBA» para el menú Ventana y Mission Control; en macOS 14 (el mínimo de la app) no existe y el título se deja vacío.
- Letra del título del sistema (negrita) y fecha debajo en pequeño: que parezca el título de la ventana y no un botón más.
- El aviso de «sin carpeta JPG» va dentro del panel de `SourceFolderBar`, debajo de la ruta, en naranja.
- Nuevo valor de prueba `--state session.activate=none`, para capturar sin sesión sin tocar la sesión guardada del usuario.

### 5. Alternativas descartadas
- Dejar el selector también en la barra lateral (respuesta 1).
- Ponerlo en el centro o pegado al título (respuesta 2: en lugar del título).
- «Sin sesión ⌄» cuando no hay sesión (respuesta 3: «CAOBA ⌄», más discreto).
- Triángulo naranja junto al nombre para el aviso de JPG (respuesta 4: en la barra de origen, donde se arregla).
- Mantener el módulo como subtítulo: el usuario prefirió quitarlo porque ya sale dentro de cada módulo.

### 6. Pendiente de comprobar
- Comprobado con capturas: con sesión, sin sesión y con una sesión sin carpeta JPG. La lista al pulsar no sale en las capturas (es una ventana aparte): falta verla con clics, y también «Nueva sesión…» desde ahí.
- En macOS 14 no se ha probado: el título queda vacío en el menú Ventana.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Título de sesión: quitar la cápsula de la barra

### 1. La petición tal como se ha entendido
- El título de la sesión deja de ir dentro de la cápsula de cristal de la barra: nombre en negrita con «⌄» y la fecha debajo, sueltos como el título de una ventana.
- Al pasar el ratón, un fondo suave redondeado para que se note que se puede pulsar.
- En versiones de macOS sin cápsula (14 y 15) se ve igual que ahora.

*Confirmada por el usuario («sí»).*

Petición original: «se ve un poco feo... a lo mejor el menú selector tiene que ser solo un botón.. o se puede cambiar el borde?» (captura: el nombre y la fecha dentro de la cápsula de cristal que macOS 26 pone a cada elemento de la barra).

### 2. Preguntas y respuestas
- P1: ¿Sin cápsula (como un título normal, con un fondo suave solo al pasar el ratón) o con cápsula pero en una sola línea («SESION BLABLABLA · 2026-11-15») para que encaje en su altura? — **1: sin cápsula**, con fondo suave solo al pasar el ratón.

### 3. Fuentes analizadas
- `SessionPicker` (`SessionPicker.swift`) y la barra de `ContentView`.

### 4. Decisiones
- `.sharedBackgroundVisibility(.hidden)` en el `ToolbarItem`, solo desde macOS 26 (`if #available`); en 14 y 15 no hay cápsula y no hace falta.
- Fondo `Color.primary` al 8 % con esquinas de 6 pt al pasar el ratón (`onHover`), que se ve igual en claro y en oscuro.

### 5. Alternativas descartadas
- Cápsula con una sola línea (respuesta 1): el título perdía protagonismo.

### 6. Pendiente de comprobar
- Comprobado con capturas con sesión y sin sesión: ya no sale la cápsula. El fondo al pasar el ratón falta verlo con el ratón.
- En una ventana de 500 pt de alto la barra de la carpeta de origen queda tapada bajo la barra superior; con 700 se ve bien. Parece que el Procesador no cabe en tan poco alto y no tiene que ver con este cambio, pero no se ha confirmado con la versión anterior.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Barra lateral: sección aparte para lo que no es de una sesión

### 1. La petición tal como se ha entendido
- La barra lateral queda en tres secciones:
  - **Creadores:** Slideshow, Collage, Contact Sheet (sin cambios).
  - **Utilidades:** Descargar tarjeta, Procesador, Marca de agua, Metadatos, Renombrador.
  - **Otras herramientas** (nueva, al final): Código QR, Shutter Count, Recuperar fotos.
- Solo cambia dónde salen en la barra lateral; los módulos funcionan igual.

*Confirmada por el usuario («sí»).*

Petición original: «QR, shutter count o recuperar fotos deberían ir en otra sección, ya que no son utilidades de una sesión» (captura de la sección «Utilidades»).

### 2. Preguntas y respuestas
- P1: ¿Cómo se llama la sección nueva? (Herramientas, Otras herramientas, Cámara y tarjeta) — **2: «Otras herramientas»**.
- P2: ¿Dónde va «Descargar tarjeta», que sí es de la sesión (descarga en su RAW)? (1 primera de Utilidades, 2 donde está, 3 en Otras herramientas) — **1: la primera de «Utilidades»**, que es lo primero que se hace con una sesión.

### 3. Fuentes analizadas
- `Module.swift` (`creators`, `utilities`) y la barra lateral de `ContentView`.

### 4. Decisiones
- Nueva lista `Module.otherTools` junto a `creators` y `utilities`; la barra lateral pinta una sección por lista. Nada más dependía del orden.
- «Otras herramientas» en inglés: «Other tools».

### 5. Alternativas descartadas
- «Herramientas» o «Cámara y tarjeta» como nombre (respuesta 1).
- Dejar «Descargar tarjeta» al final de Utilidades o llevarla a «Otras herramientas» (respuesta 2): es lo primero que se hace con una sesión.

### 6. Pendiente de comprobar
- Comprobado con captura de la barra lateral.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — «Recientes»: nombres que se distingan

### 1. La petición tal como se ha entendido
- En el menú «Recientes» de la barra de la carpeta de origen, cada carpeta se nombra así:
  - Dentro de una sesión: nombre de la sesión (sin la fecha) › ruta dentro de ella, p. ej. «SESION BLABLABLA › JPG» o «SESION BLABLABLA › JPG › Selección».
  - Fuera de sesiones: carpeta de encima › carpeta, p. ej. «Fotos boda › BOOK».
- Al pasar el ratón por cada una sigue saliendo la ruta completa.

*Confirmada por el usuario («sí»), con un añadido:* «Recientes» solo sale, en cualquier módulo, cuando **no** hay sesión activa. Con sesión, el origen ya lo pone la sesión y el menú sobra.

Petición original: «quizás lo de recientes no tiene mucho sentido que muestre solamente el nombre final del directorio si todos son JPG» (captura: el menú «Recientes» con «JPG», «JPG», «BOOK»).

### 2. Preguntas y respuestas
- P1: ¿Cómo se nombra cada carpeta reciente? (1 con la sesión delante si es de una, 2 siempre carpeta de encima › carpeta, 3 ruta completa) — **1: con la sesión delante** («SESION BLABLABLA › JPG»); si no es de una sesión, «carpeta de encima › carpeta».

### 3. Fuentes analizadas
- `SourceFolderBar` (menú «Recientes», `url.lastPathComponent` y la ruta como ayuda), `AppState.recentFolders`, `SessionLayout.session(containing:)`.

### 4. Decisiones
- `SessionLayout.displayName(of:)` en CaobaCore, con su test: usa el mismo reconocimiento de sesiones que el resto (`session(containing:)`), así que funciona aunque la carpeta no esté bajo la raíz configurada, siempre que el nombre siga el formato de Ajustes.
- La sesión va sin fecha (solo el nombre), para que sea corto.
- «Recientes» se oculta con `sessions.active != nil`; la lista se sigue guardando igual, para cuando se vuelva a trabajar sin sesión.

### 5. Alternativas descartadas
- Siempre «carpeta de encima › carpeta» o la ruta completa (respuesta 1).

### 6. Pendiente de comprobar
- Comprobado con capturas que con sesión no sale y sin sesión sí. Los nombres del menú desplegado están probados con el test (el menú abierto no sale en las capturas); falta verlos con clics.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Sesiones, fase C: Renombrador con sesiones

### 1. La petición tal como se ha entendido
- **Variables nuevas** en el modo Patrón del Renombrador:
  - `{sesion}`: el nombre de la sesión, sin la fecha (p. ej. «ALEX y SOFIA»).
  - `{fecha_sesion}`: la fecha de la sesión con el formato de Ajustes › Sesiones (el de las carpetas; hoy `2026-11-15`).
  - Salen de la sesión que **contiene la carpeta de origen** (no de la activa). Si el patrón las usa y las fotos no son de ninguna sesión, no se deja renombrar y sale un aviso.
  - Ejemplo: `{fecha_sesion} {sesion} {n}` → `2026-11-15 ALEX y SOFIA 001.jpg`.
- **Presets del Renombrador**, con el mismo menú que Procesador, Marca de agua y Collage. Guardan todo el modo Patrón: patrón, orden, dígitos, empezar en, mayúsculas y limpiezas. Entran en la exportación e importación de presets de Ajustes.
- **Por defecto para sesiones**, en Ajustes › Sesiones: se elige un preset del Renombrador («Ninguno» = `{fecha_sesion} {sesion} {n}` con el resto de opciones de partida).
  - Al entrar en el Renombrador con fotos de una sesión, o al cambiar a una carpeta de otra sesión, se pone en modo Patrón con ese preset.
  - Si luego se tocan las opciones, se respetan mientras no cambie la carpeta.
  - Con fotos que no son de ninguna sesión, el Renombrador empieza como hoy (`{nombre}`).

*Confirmada por el usuario («sí»).*

Petición original: «C» (de la lista de fases pendientes: patrones con `{sesion}` y `{fecha_sesion}`, patrones guardados y patrón por defecto en Ajustes › Sesiones).

### 2. Preguntas y respuestas
- P1: ¿Cómo suelen quedar los nombres finales de las fotos de una sesión? (1 `ALEX y SOFIA 001`, 2 `ALEX y SOFIA_001`, 3 `2026-11-15 ALEX y SOFIA 001`) — **3: con la fecha delante, como la carpeta**: `2026-11-15 ALEX y SOFIA 001.jpg`.
- P2: ¿`{fecha_sesion}` sale con el formato de fecha de Ajustes › Sesiones o con uno propio? — **1: el de Ajustes › Sesiones**, el mismo de las carpetas.
- P3: ¿De qué sesión salen `{sesion}` y `{fecha_sesion}`, y qué pasa si las fotos no son de ninguna? (propuesta: de la sesión que contiene la carpeta de origen; 1 no dejar renombrar con aviso, 2 dejarlas vacías, 3 usar la sesión activa) — **1: salen de la sesión de la carpeta de origen; si no es de ninguna, no se deja renombrar y sale un aviso.**
- P4: ¿Qué guarda un preset del Renombrador? (1 todo el modo Patrón, 2 solo el patrón) — **1: todo el modo Patrón** (patrón, orden, dígitos, empezar en, mayúsculas y limpiezas).
- P5: ¿Cómo es lo «por defecto» para las sesiones en Ajustes › Sesiones? (1 un patrón de texto, 2 un preset del Renombrador) — **2: un preset del Renombrador**; sin ninguno elegido, `{fecha_sesion} {sesion} {n}`.

### 3. Fuentes analizadas
- `Renamer.swift` (modo patrón: `{nombre}`, `{n}`, `{camara}`, `{objetivo}`, `{ancho}`, `{alto}`, `{orientacion}`, fecha de captura `{YYYY}`…; contador con dígitos automáticos o fijos, empezar en, orden por nombre o fecha, mayúsculas y limpiezas).
- `RenamerView.swift`: las opciones no se guardan (cada vez empieza en `{nombre}`); cuatro modos (patrón, corregir numeración, buscar y reemplazar, prefijo/sufijo); deshacer el último renombrado.
- `PresetStore` (presets de Procesador, Marca de agua y Collage), `SessionLayout`.

### 4. Decisiones
- `RenameSession` con la fecha ya escrita: el motor no necesita saber nada del formato de Ajustes y la app usa `SessionLayout.dateText`, el mismo de las carpetas (respuesta 2).
- Las variables de sesión se sustituyen las últimas en `expand`, para que un nombre de sesión con llaves no se tome por variable.
- `RenamerSettings` agrupa las 6 opciones que eran `@State` sueltas: es lo que guarda el preset (respuesta 4) y simplifica la vista (un solo `onChange`).
- El preset por defecto se guarda por nombre en `SessionLayout.renamerPreset` (junto a la estructura de sesiones, y «Volver a los valores de partida» lo quita). Si se borra el preset, se usa el patrón de partida sin tocar lo guardado.
- `PresetStore.Bundle` con lectura tolerante (`decodeIfPresent` para `renamer`): los ficheros exportados antes no traían el Renombrador y fallaban al importar.
- Con un preset del Renombrador, al aplicarlo se cambia al modo Patrón, que es lo que guarda.

### 5. Alternativas descartadas
- Nombres sin fecha o con guion bajo (respuesta 1): el estudio pone la fecha delante, como la carpeta.
- Formato de fecha propio para `{fecha_sesion}` (respuesta 2).
- Dejar vacías las variables o usar la sesión activa cuando las fotos no son de una sesión (respuesta 3): fácil equivocarse sin verlo.
- Preset solo con el patrón (respuesta 4) y patrón de texto en Ajustes (respuesta 5).
- Recordar las opciones del Renombrador entre aperturas: no se pidió; sigue empezando en `{nombre}` fuera de sesiones.

### 6. Pendiente de comprobar
- Comprobado con capturas: con fotos de la sesión de prueba, la vista previa da `2026-11-15 ALEX y SOFIA 01.jpg`…; con fotos fuera de sesión y el patrón de sesión, aviso y «Renombrar» desactivado. No se ha renombrado nada.
- La fila «Renombrador» de Ajustes › Sesiones queda por debajo de lo que sale en la captura (la ventana de Ajustes se desplaza): falta verla, y también guardar un preset, elegirlo en Ajustes y que se aplique, con clics.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Sesiones, fase D: plantillas de Slideshow y Contact Sheet

### 1. La petición tal como se ha entendido
**Slideshow: plantillas**
- Menú «Plantilla» en la cabecera del Slideshow (como el de «Preset»): «Guardar como…», la lista para aplicar, «Actualizar», «Eliminar». Son globales (valen para cualquier carpeta) y entran en exportar/importar presets de Ajustes.
- Una plantilla guarda todo menos lo que depende de las fotos:
  - Entra: formato y duración por foto, transición por defecto y su duración, portada y créditos (imagen y duración), marca de agua, música (pistas, recortes, entradas) y audio, Ken Burns general, estilos de títulos y pies, patrón de pies, ajustes de collage y de «Componer», modo (fotos/collages), y las tarjetas de texto del principio y del final.
  - No entra: orden y fotos excluidas, duraciones, efectos y focos por foto, secuencia de collages, pies escritos por foto, transiciones por foto, ritmo, y las tarjetas de texto que van delante de una foto concreta (al guardar se avisa de cuántas se quedan fuera).
- Aplicar una plantilla a mano sobre un montaje que ya existe cambia lo general y respeta lo de las fotos.
- `{sesion}` y `{fecha_sesion}` en los textos de las tarjetas se cambian por el nombre y la fecha de la sesión de las fotos **al aplicar** la plantilla; luego se pueden retocar. Sin sesión, se quedan tal cual.
- En Ajustes › Sesiones, «Slideshow»: plantilla por defecto (o «Ninguna»). Se aplica sola al abrir el Slideshow con fotos de una sesión que **todavía no tiene montaje** guardado.

**Contact Sheet: presets**
- Menú «Preset» como los demás módulos, con todos sus ajustes (columnas, tamaño, disposición, recorte, nombres, numeración, título, fondo, borde, calidad y logo). Entran en exportar/importar.
- En Ajustes › Sesiones, «Contact Sheet»: preset por defecto (o «Ninguno»). Se pone solo al abrir el Contact Sheet con fotos de una sesión (o al cambiar a otra carpeta de sesión), como el Renombrador.
- El título admite `{sesion}` y `{fecha_sesion}`, que se cambian al aplicar el preset.

*Confirmada por el usuario («sí»).*

Petición original: «sigue» (tras la fase C; la fase D quedó apuntada así: plantillas de Slideshow con todo menos las fotos, varias, con `{sesion}` y `{fecha_sesion}` en los textos, y presets del Contact Sheet).

### 2. Preguntas y respuestas
- P1: ¿Cómo se usa una plantilla del Slideshow en una sesión nueva? (1 menú «Plantilla» a mano, 2 menú y además una por defecto en Ajustes › Sesiones que se aplica sola en sesiones sin montaje, 3 preguntar al abrir) — **2: menú «Plantilla» y una por defecto en Ajustes › Sesiones**, que se aplica sola al abrir el Slideshow con fotos de una sesión sin montaje.
- P2: ¿Cuándo se cambian `{sesion}` y `{fecha_sesion}` de los textos por los datos de la sesión? (1 al aplicar la plantilla, 2 al ver y generar) — **1: al aplicar la plantilla**; después se pueden retocar a mano.
- P3: Contact Sheet (hoy no guarda nada: columnas, tamaño, disposición, recorte, nombres, numeración, título, fondo, borde, calidad y logo empiezan siempre igual): ¿presets como los demás, y además uno por defecto en Ajustes › Sesiones? — **1: presets y uno por defecto en Ajustes › Sesiones**; el título admite `{sesion}` y `{fecha_sesion}`, que se cambian al aplicarlo.
- P4: En el Slideshow, ¿qué pasa con las tarjetas de texto que van delante de una foto concreta (no al principio ni al final)? (1 no entran y se avisa, 2 se ponen al final, 3 por posición) — **1: no entran en la plantilla y se avisa al guardar.**

### 3. Fuentes analizadas
- `SlideshowPreset` (sección `slideshow` del `.caoba` de cada carpeta): mezcla lo general (formato y duración, transición, portada y créditos, marca de agua, música y audio, Ken Burns general, estilos de texto, ajustes de collage y de «Componer») con lo ligado a las fotos (orden, excluidas, duraciones, efectos y focos por foto, secuencia de collages, pies por foto, transiciones por elemento, ritmo).
- `TextCard`: las tarjetas de texto van ancladas al principio, al final o ante un elemento concreto (`anchor`).
- `PresetStore` / `PresetBar` (presets globales de Procesador, Marca de agua, Collage y Renombrador).

### 4. Decisiones
- La plantilla es el mismo `SlideshowPreset` de cada carpeta con lo de las fotos vacío: un solo formato, que ya sabe leer y escribir todo el montaje, y que gana solo los campos nuevos que se añadan.
- `templated()` y `applying(template:session:)` en el motor, con tests; la app solo junta y carga. `load(_:)` se separó de `loadPresetIfNeeded()` para usarlo en los dos sitios.
- Al aplicar, las tarjetas de la plantilla llevan id nuevo (si no, aplicar dos veces dejaría ids repetidos) y sus transiciones propias se pasan al id nuevo.
- Al aplicar desde la app no se tocan el orden ni las excluidas (ya están en la lista; al abrir una sesión nueva la carpeta puede estar leyéndose).
- Plantillas y presets globales en `PresetStore` (nuevos `PresetModule.slideshow` y `.contactSheet`), con el mismo menú `PresetBar`, que gana `wording` y `saveNote` para hablar de plantillas y avisar de los textos que no entran.
- Contact Sheet: sus 15 `@State` sueltos pasan a `ContactSheetSettings`, como el Renombrador.
- Ajustes: un `presetPicker` genérico para Slideshow, Contact Sheet y Renombrador.

### 5. Alternativas descartadas
- Formato propio para plantillas: habría que mantener dos formatos del montaje.
- Aplicar a mano solo, o preguntar al abrir (respuesta 1).
- Cambiar las variables al ver y al generar (respuesta 2): en el editor se verían las variables.
- Contact Sheet solo con presets en el menú (respuesta 3).
- Llevar a la plantilla los textos que van delante de una foto, al final o por posición (respuesta 4).

### 6. Pendiente de comprobar
- Comprobado sin clics en una sesión de prueba nueva («2026-11-20 Navidad García»), con una plantilla y un preset importados y elegidos en Ajustes (preferencias del usuario guardadas antes y restauradas después, idénticas): el Slideshow empieza con la portada «Navidad García / 2026-11-20», 6 s por foto, corte y cierre «Feliz Navidad»; el Contact Sheet con 3 columnas, numeración y título «2026-11-20 Navidad García».
- Tras aplicar, el menú dice «Sin plantilla» / «Sin preset»: los textos ya llevan el nombre real y no coinciden con la plantilla guardada. Por la misma razón, si se aplica una plantilla y luego se usa «Actualizar», se guarda con el nombre real en vez de `{sesion}`: hay que volver a escribir la variable. Pendiente de decidir si se mejora.
- Falta con clics: guardar una plantilla desde un montaje real (y el aviso de textos que no entran), aplicarla sobre un montaje existente, y las filas nuevas de Ajustes.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Arreglos: plantillas tras aplicarlas, «1 sesión marcada» y miniaturas en la columna de sesiones

### 1. La petición tal como se ha entendido
1. **Plantillas del Slideshow y presets del Contact Sheet**, con fotos de una sesión:
   - Al guardar («Guardar como…») o actualizar, donde un texto diga el nombre de la sesión se guarda `{sesion}`, y donde diga su fecha (con el formato de Ajustes), `{fecha_sesion}`. En el Slideshow, en el texto y el subtítulo de las tarjetas; en el Contact Sheet, en el título.
   - El menú reconoce como suya la plantilla o el preset recién aplicado (con su ✓ y su nombre) mientras no se toque nada.
   - Si un texto se retoca y ya no coincide (p. ej. «Alex & Sofía»), se guarda tal cual.
   - El Renombrador no lo necesita: su patrón no se rellena al aplicar.
2. «Descargar tarjeta»: «1 sesión marcada» en singular; «2 sesiones marcadas» en plural.
3. «Descargar tarjeta», columna de sesiones: menos ancho reservado al texto de cada sesión, para que con el ancho justo de dos columnas quepan 2 miniaturas además de la lupa.

*Confirmada por el usuario («sí»).*

Petición original: «arregla 1, 2 y 3» de la lista de mejoras pendientes:
1. Tras aplicar una plantilla o preset, el menú dice «Sin plantilla»/«Sin preset», y «Actualizar» guarda el nombre real de la sesión en vez de `{sesion}`.
2. En Descargar tarjeta sale «1 sesiones marcadas».
3. En la columna de sesiones de Descargar tarjeta, con el ancho justo, solo cabe la lupa; reservar menos sitio al texto para que entren 2 miniaturas.

### 2. Preguntas y respuestas
- P1: Para el punto 1, ¿cómo se arregla? (1 al guardar, el nombre y la fecha de la sesión vuelven a ser variables; 2 recordar la plantilla aplicada y avisar al actualizar) — **1: al guardar o actualizar con fotos de una sesión, su nombre y su fecha se guardan como `{sesion}` y `{fecha_sesion}`**, y así el menú reconoce lo aplicado.

### 3. Fuentes analizadas
- `PresetBar`, `SlideshowDocument` (`currentTemplate`, `apply(template:)`), `SlideshowTemplate.swift`, `ContactSheetView`, `RenamerView`, `CardImportView` (`CardSessionsView`, `CardImportActionBar`).

### 4. Decisiones
- `SlideshowPreset.unfill` en el motor (lo contrario de `fill`): primero la fecha y luego el nombre; con nombre o fecha vacíos no hace nada.
- `templated(session:)` da a las tarjetas que entran un id fijo por posición (`00000000-…-000000000001`…) y pasa sus transiciones propias a ese id. Sin eso el menú nunca reconocía una plantilla aplicada, porque al aplicar las tarjetas cambian de id.
- Al juntar, si ni el montaje ni la plantilla tenían transiciones por elemento, el resultado no tiene ninguna (antes salía una lista vacía y la ida y vuelta no era igual).
- Contact Sheet: el menú compara y guarda `presetSettings` (el título con las variables), y aplica rellenándolas.
- «1 sesión marcada» como texto aparte, con su traducción.
- Texto de cada sesión de la tarjeta con ancho mínimo de 190 (antes 260) y bajando de línea si hace falta.
- Valor de prueba `slideshow.saveTemplate` (con 2 s de espera: el montaje de la carpeta se carga después del `onAppear` de las vistas de dentro).

### 5. Alternativas descartadas
- Recordar la plantilla aplicada y avisar al actualizar (respuesta 1).

### 6. Pendiente de comprobar
- Comprobado sin clics: plantilla guardada desde «Navidad García» queda con `{sesion}`, `{fecha_sesion}` y ids fijos; aplicada sola en otra sesión nueva («Navidad López») el menú dice «Navidad real» y la portada «Navidad López». Descargar tarjeta a 1.140: «1 sesión marcada» y 2 miniaturas con la lupa en la columna derecha. Preferencias del usuario guardadas antes y restauradas (idénticas; incluida su plantilla «Sesion Familia», que se conserva).
- Las plantillas guardadas antes de este cambio (p. ej. «Sesion Familia») no se reconocen en el menú tras aplicarlas hasta usar «Actualizar» una vez.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Sin origen: elegir una sesión o una carpeta

### 1. La petición tal como se ha entendido
- Cuando un módulo no tiene carpeta de origen, la barra de arriba dice «Elige la sesión con la que vas a trabajar o una carpeta de fotos» y ofrece:
  - **«Elegir sesión…»**, el botón principal (destacado): abre la misma lista de sesiones del título de la ventana (buscador, «Nueva sesión…»). Al elegir una, queda activa en toda la app y el origen pasa a su carpeta de finales, como ahora desde el título.
  - **«Elegir carpeta…»**, para una carpeta suelta, como ahora.
  - «Recientes» se queda (sin sesión activa, como hasta ahora) y arrastrar una carpeta sigue funcionando.
- Sin carpeta raíz configurada, «Elegir sesión…» abre la lista con el aviso de ir a Ajustes, igual que el título.
- Con una sesión activa sin carpeta JPG sigue el aviso naranja de siempre.
- Con origen elegido, la barra queda como está.

*Confirmada por el usuario («sí»).*

Petición original: «este aviso ahora debería ser una opción para seleccionar una sesión (lo más frecuente) o una carpeta independiente» (captura: la barra de origen vacía, en rojo, con «Empieza eligiendo o arrastrando una carpeta de fotos», «Recientes» y «Elegir carpeta…»).

### 2. Preguntas y respuestas
- P1: ¿Cómo se ofrece elegir sesión en esa barra? (1 dos botones, «Elegir sesión…» principal y «Elegir carpeta…»; 2 las últimas sesiones como botones) — **1: dos botones**.

### 3. Fuentes analizadas
- `SourceFolderBar` (texto, «Recientes», «Elegir carpeta…», arrastrar), `SessionPicker` / `SessionList` (lista con buscador, «Nueva sesión…»), `AppState.activateSession(_:)`.

### 4. Decisiones
- Se reutiliza `SessionList` (deja de ser privada) para que la lista sea la misma que la del título de la ventana; la hoja «Nueva sesión» se abre desde la propia barra.
- «Elegir sesión…» con estilo destacado (`.borderedProminent`), porque es lo más frecuente; «Elegir carpeta…» se queda normal.
- Los botones solo salen sin origen; con origen la barra no cambia.

### 5. Alternativas descartadas
- Las últimas sesiones como botones directos (respuesta 1): ocupan más sitio.

### 6. Pendiente de comprobar
- Comprobado con captura sin sesión ni origen. La lista que abre el botón es una ventana aparte y no sale en la captura: falta verla con clics, y «Nueva sesión…» desde ahí.
- Los textos de dentro de los módulos sin carpeta («Sin carpeta · Elige una carpeta de fotos arriba», «Sin fotos · Elige una carpeta para montar el slideshow») siguen hablando solo de carpeta.
- Con la ventana a 500 pt de alto, la barra de origen queda tapada por la barra superior también en el Slideshow (ya apuntado antes).
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Textos sin carpeta y ventana baja

Petición original: «si» a las dos propuestas: cambiar los textos de dentro de los módulos sin carpeta para que hablen de sesión o carpeta, y arreglar que con la ventana baja la barra de origen quede tapada por la barra superior.

### 1. La petición tal como se ha entendido
- «Sin carpeta · Elige una carpeta de fotos arriba» → «Elige una sesión o una carpeta de fotos arriba.»; en el timeline del Slideshow, «Elige una sesión o una carpeta para montar el slideshow.»
- Que la barra de origen no quede tapada con la ventana baja.

*Confirmada con el «sí» a la propuesta concreta (los textos eran los propuestos).*

### 2. Preguntas y respuestas
- Sin preguntas.

### 3. Fuentes analizadas
- `FileListView`, `SlideshowTimelineView`, `CaobaApp.swift` (tamaño mínimo de la ventana).

### 4. Decisiones
- Textos cambiados con su traducción.
- Ventana baja: **no hay nada que arreglar**. La ventana ya tiene un mínimo de 960 × 640 (`CaobaApp.swift`) y con ese alto la barra de origen se ve bien en los 8 módulos con carpeta (capturas a 960 × 640). Lo tapado salía solo en capturas a 500 de alto, que el modo captura fuerza por debajo del mínimo.

### 5. Alternativas descartadas
- Subir el mínimo de la ventana o compactar los módulos: no hace falta.

### 6. Pendiente de comprobar
- Hallado al probar: en **Metadatos**, con la ventana al ancho mínimo (960), el contenido se corta por los dos lados (título, «Orden», «Usar mi autor…»). Sin arreglar; se pregunta al usuario.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-15 — Metadatos se corta con la ventana al ancho mínimo

Petición original: «arregla lo de metadatos» (hallado al revisar los módulos a 960 × 640: el contenido de Metadatos se cortaba por los dos lados).

### 1. La petición tal como se ha entendido
- Con la ventana al ancho mínimo (960), Metadatos se ve entero, sin cortes en el título, «Orden» ni «Usar mi autor».
- Bajando los mínimos de las dos columnas para que quepan; se pueden seguir ensanchando con el separador.
- Con la ventana más ancha se ve igual y el resto de módulos no se tocan.

*Confirmada por el usuario («sí»); plan aprobado («dale»).*

### 2. Preguntas y respuestas
- Sin preguntas.

### 3. Fuentes analizadas
- `MetadataView` (`HSplitView` con la lista a 340/420 y la ficha a 420 como mínimos), `LabeledRow` (etiqueta de 130 fija), `FileListView` (cabecera con «Orden» y «Orientación»).

### 4. Decisiones
- Causa: los mínimos (340 + 420) y lo que de verdad mide el contenido pasaban de los ~726 pt que deja la ventana al mínimo; al no caber, todo se desbordaba por igual a los dos lados.
- No bastó con bajar los mínimos (primer intento, 300 + 400): el contenido no se encoge. Se midió en capturas y se ajustó en tres vueltas:
  - Lista: 380 de mínimo y de partida (su cabecera, con los bordes del bloque, mide unos 376).
  - Ficha: 340 de mínimo, separación con el divisor de 12 a 8, y la miniatura de 160 a 140.
  - «Aplicar a» encima del selector y no al lado (el selector mide unos 315 y en una fila no cabía); el selector puede estrecharse un poco si hace falta.
- Resultado: a 960 todo cabe (título, bloque de la lista con sus bordes, ficha completa); a 1.400 se ve como antes, salvo «Aplicar a», que ahora va encima del selector.

### 5. Alternativas descartadas
- Subir el ancho mínimo de la ventana: lo demás cabe en 960 y solo fallaba este módulo.
- Acortar el texto «Todas las marcadas (3)»: no hizo falta.
- Tocar la cabecera de `FileListView`: la comparten varios módulos.

### 6. Pendiente de comprobar
- Comprobado con capturas a 960 × 640 y 1.400 × 640.
- Con un nombre de cámara u objetivo muy largo, el dato baja de línea en la ficha (como ya pasa con «Dimensiones» a 960): visto, aceptable.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-16 — Simuladores de iOS en la lista de tarjetas

Petición original: «¿hay forma de detectar unidades que son simuladores de iOS?» (captura: «iOS 26.2 Simulator», «iOS 18.6 Simulator Bundle» e «iOS 18.6 Simulator» en la lista de tarjetas de Descargar tarjeta).

### 1. La petición tal como se ha entendido
- Que los simuladores de iOS no salgan como tarjetas. Respuesta: salían solo porque en el Mac del usuario estaba activada la opción de pruebas `caoba.dev.recoveryDiskImages`, que enseña las imágenes de disco montadas; sin ella la app ya las oculta todas.

### 2. Preguntas y respuestas
- P1: ¿Desactivar la opción de pruebas en el Mac del usuario, ocultar siempre los simuladores (montados en `/Library/Developer/CoreSimulator/…` y con `nobrowse`) aunque la opción esté activa, o las dos? — **1: desactivar la opción de pruebas.**

### 3. Fuentes analizadas
- `hdiutil info` y `mount`: los tres simuladores son imágenes de Xcode montadas en `/Library/Developer/CoreSimulator/…`, de solo lectura y con `nobrowse`.
- `ExternalDiskMonitor` (`showDiskImagesKey`, `isDiskImage`).

### 4. Decisiones
- Borrada la preferencia `caoba.dev.recoveryDiskImages` del Mac del usuario (`defaults delete`) y relanzada la app. Sin cambios en el código.

### 5. Alternativas descartadas
- Filtrar los simuladores en el código (opción 2): a quien no tiene la opción de pruebas ya no le salen; no hace falta.

### 6. Pendiente de comprobar
- Para volver a probar con tarjetas de mentira: `defaults write com.marcosesperon.caoba caoba.dev.recoveryDiskImages -bool YES` (y entonces volverán a salir los simuladores).

## 2026-11-16 — Descargar tarjeta: sin tarjeta, solo lo necesario

### 1. La petición tal como se ha entendido
- **Sin tarjeta elegida** (ninguna metida, o varias y ninguna marcada):
  - Se ve el bloque «Tarjeta» como ahora (el aviso «Mete la tarjeta en el lector…» o la lista para elegir una).
  - Debajo (o a la derecha con la ventana ancha, como cuando hay sesiones) sale **«Sesiones en la tarjeta» en previa**: atenuado, con un texto como «Cuando metas la tarjeta, aquí verás sus sesiones para elegir cuáles descargar».
  - **No salen** «Qué descargar» ni «Cómo organizarlas».
  - La **barra de abajo** se ve **atenuada** y sin poder tocarla (destino, «Elegir…», «Crear sesión…», «Descargar»).
- Con tarjeta elegida, todo como hasta ahora.

*Confirmada por el usuario («sí»); plan aprobado («adelante»).*

Petición original: «guiemos al usuario, si no hay tarjeta seleccionada que no salgan las secciones de qué descargar ni cómo organizarlas. Tampoco está disponible el destino» (captura: sin tarjeta, con «Qué descargar», «Cómo organizarlas» y la barra de destino a la vista).

### 2. Preguntas y respuestas
- P1: ¿Qué pasa con la barra de abajo (destino, «Crear sesión…», «Descargar») sin tarjeta? (1 quitarla, 2 atenuada) — **2: atenuada**, y además «muestra también la previa de la sección de sesiones».

### 3. Fuentes analizadas
- `CardImportView` (`CardImportSetupView`, `CardImportOptionsView`, `CardImportActionBar`), `CardImportSession.selectedDiskID`.

### 4. Decisiones
- «Sin tarjeta» = `session.selectedDisk == nil` (cubre no tener ninguna metida y tener varias sin elegir).
- Adelanto `CardSessionsPlaceholder`: el mismo bloque «Sesiones en la tarjeta» al 60 % con un texto que explica qué saldrá; va donde irán las sesiones (columna derecha con ventana ancha, debajo de «Tarjeta» si no).
- Barra de abajo con `.disabled` y al 45 %, como los módulos sin carpeta de origen.

### 5. Alternativas descartadas
- Quitar la barra de abajo entera (respuesta 1).

### 6. Pendiente de comprobar
- Comprobado con capturas: sin tarjeta a 1.000 y 1.400 de ancho, y con la tarjeta de prueba (vuelve a ser como antes).
- La tarjeta de prueba de la carpeta temporal se había borrado: se rehízo (`CANON_A`, FAT32, 2 fotos), comprobando antes de escribir que se montaba en `/Volumes/CANON_A`. La opción de pruebas `caoba.dev.recoveryDiskImages` se activó solo para la captura y se volvió a quitar; los tipos de descarga del usuario (solo RAW) se dejaron como estaban.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-16 — Al quitar la sesión, los módulos se vacían

### 1. La petición tal como se ha entendido
- Al pasar de una sesión activa a «Sin sesión» (desde el título de la ventana o desde la lista de la barra de origen):
  - Se vacían **siempre** la carpeta de origen, la lista de fotos y los destinos de los módulos, venga de donde venga el origen. Todos los módulos quedan en «Elige una sesión o una carpeta» (como al abrir la app sin nada).
  - Se vacía también el **destino de Descargar tarjeta**: al meter una tarjeta habrá que elegir dónde descargar o crear una sesión.
  - Si hay una descarga de tarjeta en marcha, su destino no se toca (como ya pasa al cambiar de sesión).
- Si no había sesión activa, «Sin sesión» no hace nada nuevo.

*Confirmada por el usuario («sí»), que añade:* «aprovecha también para hacer la revisión de ayuda al usuario en sentido que secciones que no puede usar porque dependen de otra aparezcan atenuadas». Se entiende como: repasar todos los módulos buscando partes que no se pueden usar hasta hacer otra cosa antes (elegir tarjeta, foto, PNG…) y que hoy se ven como si se pudieran usar; proponer la lista antes de cambiarlas.

Petición original: «lo mismo en otros módulos, si tenía una sesión activa y cambio a sin sesión, deberían limpiar el contenido».

### 2. Preguntas y respuestas
- P1: ¿Se vacía siempre, o solo si el origen era de la sesión que se quita? (1 solo si es de la sesión, 2 siempre) — **2: siempre**, venga de donde venga.
- P2: ¿También el destino de Descargar tarjeta (el RAW de la sesión que se quita)? (1 se vacía, 2 se queda) — **1: se vacía.**

### 3. Fuentes analizadas
- `AppState.activateSession(_:)`: con `nil` hoy solo quita la sesión; el origen, los destinos y el destino de Descargar tarjeta se quedan. `clearSource()` ya vacía origen, lista y destinos.

### Revisión: partes que dependen de otra (propuesta aprobada: «adelante»)
Repaso de los 11 módulos con capturas (con y sin carpeta) y del código:
- Ya bien: módulos con carpeta de origen (todo atenuado sin carpeta), Descargar tarjeta (recién hecho), logo de Collage y Contact Sheet (sus opciones solo salen con logo), Procesador (recorte y tamaño solo salen al marcarlos), Shutter Count (sin foto solo hay «Elige una foto»), QR («Guardar PNG…» apagado sin contenido), botones de Collage y Slideshow que dependen de la secuencia (ya desactivados).
- Por arreglar:
  1. **Recuperar fotos**, sin tarjeta: igual que Descargar tarjeta (solo «Tarjeta»; sin «Qué buscar» ni «Dónde buscar»; barra de abajo atenuada).
  2. **Marca de agua**, sin PNG elegido: «Colocación» atenuada y sin poder tocarla.
  3. **Slideshow › Música**, sin pistas: «Opciones» (cruce, fundido, normalizar) y «Ritmo» atenuados.

### 4. Decisiones
- «Sin sesión»: `activateSession(nil)` con sesión previa llama a `clearSource()` y a `CardImportSession.clearDestination()` (nuevo; no hace nada con una descarga en marcha). Sin sesión previa no cambia nada.
- Recuperar fotos sin tarjeta: sin «Qué buscar» ni «Dónde buscar» y la barra atenuada, igual que Descargar tarjeta.
- Marca de agua: «Colocación» con `.disabled` y al 45 % sin PNG.
- Slideshow › Música: «Opciones» y «Ritmo» juntos con `.disabled` y al 45 % sin pistas.
- Valor de prueba `session.clear=1` para comprobar «Sin sesión» sin clics.

### 5. Alternativas descartadas
- Vaciar solo si el origen era de la sesión (respuesta 1) y dejar el destino de la descarga (respuesta 2).
- Ocultar en vez de atenuar en Marca de agua y Música: atenuado se ve qué se podrá ajustar.

### 6. Pendiente de comprobar
- Comprobado con capturas: Recuperar fotos sin tarjeta, Marca de agua sin PNG, Música sin pistas, y el Procesador con sesión y justo después de «Sin sesión» (todo vacío y atenuado, con «Elegir sesión…»). Tests pasan.
- Al probar en modo captura, quitar la sesión vació el destino guardado de Descargar tarjeta del usuario (las capturas guardan algunas preferencias, como el tamaño de la ventana y «Recientes»). Se restauraron las preferencias desde la copia (idénticas). No afecta al uso normal.
- Sin commit ni publicación hasta que lo indique el usuario.

## 2026-11-16 — En «Otras herramientas», el título dice solo «CAOBA»

### 1. La petición tal como se ha entendido
En los módulos de «Otras herramientas» (Código QR, Shutter Count y Recuperar fotos) el título de la ventana no enseña la sesión activa, porque esas herramientas no trabajan con ella: pone solo «CAOBA», como texto fijo (sin flecha y sin abrir la lista de sesiones). La sesión no se quita: sigue activa por debajo y vuelve a verse en el título al ir a cualquier otro módulo.

*Confirmada («si»).*

### 2. Preguntas y respuestas
- **¿En esas herramientas, «CAOBA» es texto fijo o sigue siendo el botón con la lista de sesiones?** — Texto fijo.
- **¿El aviso «Elige una foto» de Shutter Count se centra solo a lo ancho o también a lo alto?** — A lo ancho y a lo alto.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Shared/SessionPicker.swift` (selector del título), `CaobaApp/Sources/Views/ContentView.swift` (barra de herramientas), `CaobaApp/Sources/Model/Module.swift` (`Module.otherTools`), `CaobaApp/Sources/Views/Modules/ShutterCountView.swift`, en `main` tras `6a25984`.

### 4. Decisiones
- `Module.usesSession` (falso para lo que está en `Module.otherTools`) decide qué sale en el título: así una herramienta que se añada a «Otras herramientas» lo hereda sin tocar nada más. `SessionPicker` pinta el selector o solo «CAOBA» en negrita, con el mismo relleno para que el título no salte de sitio al cambiar de módulo.
- La sesión activa no se toca al entrar en esas herramientas: solo cambia lo que se ve. Así, al volver a un módulo de sesión todo sigue donde estaba.
- Shutter Count: el aviso vacío ocupa todo el hueco libre (`maxWidth`/`maxHeight: .infinity`) y queda centrado; la nota de exiftool sigue abajo.

### 5. Alternativas descartadas
- **Mantener el botón con «CAOBA» y la lista de sesiones**: elegir sesión desde una herramienta que no la usa confunde; descartado por el usuario.
- **Desactivar la sesión al entrar en esas herramientas**: al volver habría que elegirla otra vez y se vaciarían los módulos.

### 6. Pendiente de comprobar
- Comprobado con capturas: Shutter Count y Recuperar fotos con «CAOBA» y el Procesador con la sesión. Sin probar con clics el paso de un módulo a otro (en la app real el título cambia al momento porque `currentModule` es observable).

## 2026-11-16 — Recuperar fotos: explicar los bloques y que se pueden ir borrando

### 1. La petición tal como se ha entendido
En Recuperar fotos, encima de la cuadrícula de lo encontrado (mientras busca y también al terminar), sale una explicación corta:
- Qué es un bloque: PhotoRec guarda lo que encuentra en carpetas de hasta 500 ficheros, en el orden en que aparecen en la tarjeta (no por fecha ni por sesión), y cada una es un «Bloque».
- Que se puede ir borrando lo que no interese (ficheros sueltos marcados o bloques enteros) para no llenar el disco mientras sigue buscando; el bloque que se está llenando no se puede borrar todavía.

Lleva un botón «Entendido»: al cerrarla no vuelve a salir en las siguientes recuperaciones.

*Confirmada («si»).*

### 2. Preguntas y respuestas
- **¿La explicación se queda siempre visible o se puede cerrar?** — Se puede cerrar, y una vez cerrada no vuelve a salir.
- **¿Sale solo mientras busca o también al terminar?** — Mientras busca y al terminar.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Recovery/RecoveryView.swift` (fases) y `RecoveryResultsView.swift` (cuadrícula por bloques, marcar y eliminar), `CaobaCore/Sources/CaobaCore/Recovery/RecoveredFiles.swift` (bloque = `recup_dir.N`, hasta 500 ficheros), en `main` tras `6a25984` con los cambios del título sin commit.

### 4. Decisiones
- El aviso va dentro de `RecoveryResultsView`, encima de los filtros: así sale igual mientras busca y al terminar, sin repetirlo en cada fase.
- Se recuerda con una preferencia (`caoba.recovery.blocksTipDismissed`, `@AppStorage`): basta leerlo una vez.
- Texto sin `fixedSize`: con `.fixedSize(horizontal: false, vertical: true)` dentro de esa pantalla la ventana entera se quedaba en blanco (lo dejó ver una captura); con `.frame(maxWidth: .infinity, alignment: .leading)` el texto se reparte en líneas igual y se pinta bien.
- Texto en inglés con «Delete block…» tal como está traducido el botón.

### 5. Alternativas descartadas
- **Siempre visible**: ocupa sitio encima de la cuadrícula a quien ya lo sabe; descartado por el usuario.
- **Cerrable solo esta vez**: volvería a salir en cada recuperación; descartado por el usuario.
- **Un botón «?» con la explicación en un globo**: se ve menos justo cuando hace falta, al empezar a llenarse el disco.

### 6. Pendiente de comprobar
- Comprobado con captura en la pantalla de «Terminado» (con y sin el aviso cerrado). Sin probar con clics «Entendido» ni mientras busca con una tarjeta real (es la misma vista).

## 2026-11-16 — Capturas nuevas y web (index.html) y README al día

### 1. La petición tal como se ha entendido
Rehacer las capturas de la web con la interfaz actual y poner al día `index.html` y `README.md` con todo lo que hace la app hoy:
- **Capturas** (unas 14, 2880×1800 en PNG y WebP, como las de ahora), con las fotos «BOOK A&S» de `Escritorio/BOOK`: una por módulo (las 10 de siempre rehechas, Shutter Count por primera vez con el CR3 que ha pasado el usuario, `Escritorio/9738333703.cr3`, contador 9276) más Descargar tarjeta, la lista de sesiones del título y Ajustes › Sesiones.
- **Sesiones de muestra**: una raíz en una carpeta temporal con 5-6 sesiones de nombre inventado y clones de esas fotos; las sesiones y los Ajustes del usuario no se tocan (copia de preferencias antes y restaurar después).
- **Web**: sección nueva «Sesiones» antes de los módulos (sesión activa, carpetas, plantillas y presets por sesión, con sus dos capturas); Descargar tarjeta entra como módulo y las tarjetas se agrupan como en la app (Creadores, Utilidades y Otras herramientas, 11 módulos); textos al día (plantillas del Slideshow, presets del Contact Sheet y del Renombrador, variables de sesión…), en español e inglés.
- **README**: el mismo contenido nuevo, para que GitHub y la web digan lo mismo.

*Confirmada («si»).*

### 2. Preguntas y respuestas
- **¿Alcance de las capturas?** — Una por módulo más sesiones (unas 14).
- **¿Qué sesiones salen?** — Sesiones de muestra en una carpeta temporal, sin tocar las del usuario.
- **¿Shutter Count, con qué foto?** — Con un RAW que pasa el usuario: `/Users/marcosesperon/Desktop/9738333703.cr3` (Canon EOS R6 Mark III, `ImageCount` 9276).
- **¿Cómo encaja lo nuevo en la web?** — Sección propia «Sesiones» y Descargar tarjeta como módulo, agrupando como en la app.
- **¿También el README?** — Sí, igual que la web.

### 3. Fuentes analizadas
- `index.html` (456 líneas, 10 módulos, capturas en `assets/screenshots/`), `README.md`, `docs/documentacion.md` (cómo se hacen las capturas: `--folder`, `--module`, `--window 1440x900`, `--state`, `pngquant`, `cwebp`), en `main` tras `89b63f7`.

### 4. Decisiones
- **Ruta de las sesiones de muestra**: en la carpeta temporal la barra de origen enseñaba «/private/tmp/claude-501/…», ilegible. Se preguntó al usuario y se montaron en `~/Pictures/Estudio` (clones de las fotos, casi sin ocupar), borradas al terminar.
- **Shutter Count**: estado de arranque nuevo `shutter.file=<ruta>` (solo para capturas), para abrir el CR3 sin diálogo.
- **Simuladores de iOS fuera de la lista de discos**: con `caoba.dev.recoveryDiskImages` salían las imágenes de los simuladores de Xcode y ensuciaban la captura de Descargar tarjeta. Se quitan de la lista las imágenes montadas en `/Library/Developer/CoreSimulator/` (`ExternalDiskMonitor.isSimulatorImage`): nunca son una tarjeta y solo afecta al modo de pruebas.
- **Tarjeta de muestra con tres sesiones**: la agrupación usa la fecha de modificación del fichero (la que pone la cámara), así que se ajustó con `touch -t` además del EXIF.
- **Collage** con la secuencia compuesta por contenido (`collage.autocompose=content`), que enseña plantillas variadas (redondas, en diagonal, giradas).
- **Web**: sección «Sesiones» con dos capturas (lista de sesiones del título y Ajustes › Sesiones, esta en vertical con su propio encaje `.shot.portrait`); módulos agrupados con un rótulo por grupo; el Slideshow a todo el ancho con Collage y Contact Sheet a medias debajo (con el Slideshow a dos filas quedaba un hueco grande bajo su texto); Descargar tarjeta ancho junto al Procesador. Se quitó «macOS 14» del pie de la captura grande: las capturas son de un macOS más nuevo.
- **README**: misma información (sesiones, Descargar tarjeta, plantillas, presets, bloques, atenuado) en su estructura de siempre.
- **Preferencias**: `defaults import` mezcla en vez de sustituir; la clave de pruebas añadida se borró a mano y el md5 final coincide con la copia de antes.

### 5. Alternativas descartadas
- **Dejar la ruta temporal** en las capturas: ilegible y con el nombre de usuario de la sesión de Claude.
- **Desmontar los simuladores** para la captura: tocaba el entorno de Xcode del usuario.
- **Una galería completa (35-40 capturas)**: descartada por el usuario; una por módulo y las de sesiones.
- **El Slideshow a dos filas** con Collage y Contact Sheet al lado: dejaba un hueco grande.

### 6. Pendiente de comprobar
- La captura de Shutter Count enseña el **número de serie** de la cámara del CR3 (157202000423) y la de Metadatos el autor de Ajustes («Irene Valdes y Marcos Esperon», como en las capturas de antes): confirmar con el usuario que se pueden publicar.
- Ver la web publicada en GitHub Pages en móvil y en tema claro.

## 2026-11-16 — Web: funcionalidades presentadas una a una con el scroll

### 1. La petición tal como se ha entendido
Simplificar la web (`index.html`) cambiando cómo se presentan las funcionalidades: en lugar de la rejilla de tarjetas actual, una **secuencia guiada por el scroll** que las enseña una a una.
- **Formato:** a un lado, el texto de cada paso, que va pasando con el scroll; al otro, la captura **fija** que cambia con un fundido según el paso que se esté leyendo (estilo Apple).
- **Pasos (13):** Sesiones (lista del título) y Ajustes › Sesiones, y luego los 11 módulos en su orden (01–11). Las cabeceras Creadores / Utilidades / Otras herramientas quedan como separadores dentro de la secuencia. Las secciones «Sesiones» y «Lo que hace» actuales se funden en esta.
- **Texto por paso:** título, una frase de para qué sirve y como mucho 3 puntos cortos, en español e inglés como ahora. El detalle completo se queda en el README.
- **Índice lateral fino** con los pasos: resalta el actual y salta al pulsar.
- **Se mantiene:** las capturas actuales (sin hacer capturas nuevas), el clic en la captura para verla a tamaño completo, y el resto de la web (cabecera, por qué, descarga, historia) sin tocar.
- **Sin animación forzada:** en móvil la secuencia pasa a texto + captura uno debajo de otro y sin índice; y quien tenga activado «Reducir movimiento» ve el cambio sin animación.
- Solo HTML/CSS/JS dentro de `index.html`, sin librerías externas.

*Confirmado por el usuario («dale»).*

### 2. Preguntas y respuestas
- **Petición original:** «la web me parece algo complicada... para presentar las diferentes funcionalidades, podríamos jugar con el scroll de la página y darle animación? presentar una a una las funcionalidades para que se vean claras».
- **¿Cómo se presentan las funcionalidades al hacer scroll?** → *Captura fija que cambia*: texto de cada funcionalidad a un lado y la captura fija al otro, cambiando con fundido según la que se esté leyendo (estilo Apple).
- **¿Qué entra en la secuencia?** → *Sesiones + los 11 módulos*: una sola secuencia, Sesiones primero y luego los módulos en orden; las cabeceras Creadores / Utilidades / Otras herramientas se quedan como separadores dentro. El resto de la web (por qué, descarga, historia) no se toca.
- **¿Cuánto texto por funcionalidad?** → *Frase + 3 puntos clave*: título, una frase de para qué sirve y como mucho 3 puntos cortos; el detalle completo se queda en el README.
- **¿Guía para saber dónde estás?** → *Índice lateral fino*: nombres o puntos de cada paso, el actual resaltado al hacer scroll y clic para saltar; en móvil se oculta.

### 3. Fuentes analizadas
- `index.html` (versión 3.26.0, commit `a3ae6ea`): secciones `#sesiones` y `#modulos` con la rejilla de tarjetas `.grid` / `.mod`, y el JS del final (idioma, tema, versión de GitHub).
- `assets/screenshots/` (las 14 capturas de la 3.26.0).

### 4. Decisiones
- **Una sola sección `#modulos` («Lo que hace»)** con 13 pasos: la de Sesiones desaparece como sección aparte y sus dos tarjetas son los dos primeros pasos. En el menú, «Sesiones» y «Módulos» pasan a un solo enlace, «Lo que hace».
- **Cada paso lleva su texto y su captura en su `<article>`**; el índice y el escenario los monta el JS copiando de ahí. Así no hay dos sitios que mantener, y sin JS (o en móvil) la página ya se ve bien con cada captura en su paso.
- **El paso activo se calcula al hacer scroll** (el último cuyo principio ha pasado la mitad de la pantalla, una vez por fotograma con `requestAnimationFrame`) y no con `IntersectionObserver`: se probó primero y en Chrome sin ventana no llegaba a avisar, así que no había forma de comprobarlo; el cálculo a mano es igual de barato con 13 pasos y no depende de eso.
- **Capturas completas, sin recortes** (`--x`/`--y` desaparecen): en el escenario hay sitio de sobra; la vertical de Ajustes va centrada sobre fondo.
- **Textos recortados** a frase + como mucho 3 puntos; los detalles que se quitan siguen en el README.
- **La sección se ensancha** hasta 1360 px (el resto de la web sigue a 1120) para que la captura se vea grande junto al índice y el texto.

### 5. Alternativas descartadas
- **Una pantalla por funcionalidad** y **bloques alternados izquierda/derecha**: el usuario eligió la captura fija que cambia.
- **Mantener la sección de Sesiones aparte**: el usuario prefirió una sola secuencia.
- **Todo el texto actual** o **solo título y frase**: el usuario eligió frase + 3 puntos.
- **Barra de progreso o nada** en vez del índice: el usuario eligió el índice lateral.
- **`IntersectionObserver`** para detectar el paso: ver Decisiones.
- **Una librería de scroll (GSAP, ScrollTrigger…)**: para fundir capturas y marcar un paso basta con CSS y unas líneas de JS, y la web no carga librerías.

### 6. Pendiente de comprobar
- Verlo en un navegador de verdad con scroll de ratón o trackpad (comprobado con capturas de Chrome sin ventana: escritorio en oscuro y claro, Ajustes, el último paso y móvil de 390 px).
- Safari: `position: sticky` dentro de la rejilla y el `aspect-ratio` del escenario.
- Sin commit hasta que el usuario lo pida.

## 2026-11-20 — Con sesión activa, no dejar elegir otra carpeta de origen

### 1. La petición tal como se ha entendido
Con una sesión activa, el origen de las fotos es **siempre** la carpeta de fotos finales de esa sesión (`JPG`, o la que diga Ajustes › Sesiones) y no se puede cambiar por otra:
- **«Elegir carpeta…»** de la barra de origen se oculta mientras haya sesión (igual que ya pasa con «Recientes»).
- **Menú Archivo › «Abrir carpeta…» (⌘O)** sale deshabilitado con sesión.
- **Arrastrar una carpeta a la barra** no hace nada con sesión (ni se ilumina la barra).
- **Sesión sin carpeta de fotos finales:** el aviso naranja deja de decir «elige el origen a mano» y en su lugar hay un botón **«Crear carpeta JPG»** (con el nombre que tenga en Ajustes) que la crea dentro de la sesión y la abre como origen.
- Para trabajar con cualquier otra carpeta hay que elegir antes «Sin sesión» en el título. Sin sesión, todo sigue como ahora.
- No cambia nada en las otras herramientas (QR, Shutter Count, Recuperar fotos), que no usan la sesión, ni en el arranque con `--folder` para las capturas.

*Confirmado por el usuario («ok»).*

### 2. Preguntas y respuestas
- **Petición original:** «si tengo una sesión activa, no me dejes seleccionar otra carpeta» (con captura de la barra de origen señalando «Elegir carpeta…» y la sesión «SESION BLABLABLA» activa).
- **¿Bloquear cualquier otra carpeta o dejar elegir subcarpetas de la sesión?** → *Bloquear del todo*: con sesión, el origen es siempre su carpeta de fotos finales; para usar otra, primero «Sin sesión».
- **Sesión sin carpeta de fotos finales (JPG), ¿qué se hace?** → *Botón «Crear carpeta JPG»*: crea la carpeta de fotos finales en la sesión y la abre como origen; nunca se sale de la sesión.
- **¿Ocultar «Elegir carpeta…» o dejarlo deshabilitado con explicación?** → *Ocultarlo*, como ya pasa con «Recientes»; arrastrar una carpeta y el menú «Abrir carpeta…» (⌘O) se bloquean igual (el menú, deshabilitado).

### 3. Fuentes analizadas
- `SourceFolderBar.swift`, `AppState.swift` (`chooseSourceFolder`, `selectSourceFolder`, `activateSession`), `StudioSessions.swift` (`lacksFinals`), `CaobaApp.swift` (menú «Abrir carpeta…»), `FileListView.swift` (estado vacío) y `Localizable.xcstrings`, en la versión 3.26.0 (commit `4a3ac49`).

### 4. Decisiones
- **Una sola regla, `AppState.canChangeSource`** (verdadera solo sin sesión), que miran el botón, el menú ⌘O, el arrastrar y soltar y el propio `chooseSourceFolder()`: así no hay un camino que se escape.
- **«Crear carpeta JPG»** sustituye a «elige el origen a mano»: crea la carpeta de fotos finales de la sesión y la abre como origen, sin salir de la sesión.
- **Caso sin JPG, retocado al verlo en la app:** la barra decía «Elige la sesión… o una carpeta» y enseñaba «Elegir sesión…» teniendo ya sesión. Ahora enseña en gris la ruta que tendrá la carpeta, oculta «Elegir sesión…» con sesión (se cambia en el título) y el estado vacío de la lista dice «Crea arriba la carpeta JPG de la sesión».
- **`--folder` del arranque no se bloquea**: es para capturas y pruebas.

### 5. Alternativas descartadas
- **Dejar elegir carpetas dentro de la sesión** (p. ej. su RAW): el usuario prefirió bloquear del todo.
- **Botón deshabilitado con explicación**: el usuario prefirió ocultarlo, como «Recientes».
- **En la sesión sin JPG, dejar «Elegir carpeta…» o solo el aviso**: el usuario eligió el botón que crea la carpeta.

### 6. Pendiente de comprobar
- Pulsar «Crear carpeta JPG» y ver el menú ⌘O deshabilitado: las capturas en modo prueba no pulsan botones ni abren menús. Comprobado con capturas: con sesión no sale «Elegir carpeta…», sesión sin JPG con aviso y botón, y «Sin sesión» con todo como antes. Compila y pasan los 211 tests.
- Sin commit hasta que el usuario lo pida.

## 2026-11-20 — Análisis: varias ventanas, cada una con su sesión

### 1. La petición tal como se ha entendido
Analizar, **sin tocar código**, si CAOBA puede tener **varias ventanas abiertas a la vez, cada una con su propia sesión**, pensando sobre todo en **trabajos largos en paralelo** (p. ej. generar el vídeo de una sesión mientras se procesa o se descarga la tarjeta de otra).
- Revisar qué está hoy pensado para una sola ventana: el estado de la app (`AppState`), la sesión activa guardada en Ajustes, los trabajos en curso (`JobRunner`), Descargar tarjeta y Recuperar fotos, los diálogos (`DialogFolders`), los presets y lo que se guarda en cada carpeta.
- Entregar un informe en `docs/analisis-varias-ventanas.md` (como los otros `analisis-*.md`) con: veredicto de viabilidad, qué habría que cambiar, riesgos (dos ventanas con la misma sesión o la misma carpeta, uso de CPU/memoria con dos vídeos a la vez…), alternativas más baratas (p. ej. una cola de trabajos en segundo plano en una sola ventana) y un plan por fases con el esfuerzo estimado.
- Un resumen corto en la respuesta.

*Confirmado por el usuario («ok»).*

### 2. Preguntas y respuestas
- **Petición original:** «si quisiera trabajar con varias sesiones a la vez, ¿puedes analizar si es viable tener distintas ventanas abiertas?».
- **¿Para qué se quieren las varias ventanas?** → *Trabajos largos en paralelo*: por ejemplo, generar el vídeo de una sesión mientras se procesa o se descarga la tarjeta de otra, sin esperar.
- **¿Qué se entrega?** → *Informe + propuesta por fases*: si es viable, qué habría que cambiar, riesgos, alternativas más baratas y un plan por fases con esfuerzo estimado, sin tocar código.

### 3. Fuentes analizadas
- `CaobaApp.swift` (un solo `AppState` para el `WindowGroup`, «Nueva ventana» quitada), `AppState.swift`, `JobRunner.swift` y `ProgressSheet.swift` (`jobPresentation`: hoja modal, un trabajo a la vez), `StudioSessions.swift` (`activate` guarda una sola sesión activa), `DialogFolders.swift` (estático), `ModulePresets.swift` (`PresetStore.shared` en `UserDefaults`), `CardImportSession` y `RecoverySession` (van por su cuenta, sin `JobRunner`, salvo «Ordenar por fecha»), `SlideshowView.swift` (el montaje vive en la vista, ligado a `AppState`). Versión 3.26.0 (commit `4a3ac49`) más los cambios sin subir del bloqueo de origen.

### 4. Decisiones
- **Veredicto: viable**, con ventanas por sesión (`WindowGroup(for:)`) tras separar el estado en `AppModel` (app) y `WindowState` (ventana). 5–8 días en 4 fases; informe en `docs/analisis-varias-ventanas.md`.
- **Regla «una sesión, una ventana»** para que dos montajes no se pisen el `.caoba`.
- **Descargar tarjeta y Recuperar fotos, de la app** (el lector es uno).
- **Sin límite de trabajos pesados al principio**: la ganancia es no esperar, no ir más rápido; si dos vídeos a la vez van mal, cola de «uno pesado a la vez» en la fase 4.

### 5. Alternativas descartadas
- **Dos copias de la app (`open -n`)**: funciona hoy sin código, pero comparten preferencias (sesión activa, presets…) y se pisan; solo para probar la idea.
- **Trabajo en segundo plano en la misma ventana**: el trabajo va ligado a la carpeta y al montaje abiertos; desligarlo cuesta casi lo mismo que la fase 1 y solo se ve una sesión.
- **Cola de trabajos en vez de ventanas**: mismo problema; tiene sentido encima de las ventanas, no en su lugar.

### 6. Pendiente de comprobar
- Las estimaciones son a partir del código, sin prototipo.
- Cuánto se frenan dos vídeos a la vez en la máquina del usuario (se puede medir ya con dos copias de la app).
- Decidir si se hace y por qué fase se empieza.

## 2026-11-20 — Varias ventanas, cada una con su sesión (desarrollo)

### 1. La petición tal como se ha entendido
Llevar a cabo el plan de `docs/analisis-varias-ventanas.md` **fase a fase**, con prueba del usuario entre una y otra. Los cambios pendientes ya se subieron antes (commit `2cc5518`).

**Esta vez, solo la fase 1: separar el estado**, sin cambios visibles:
- Partir `AppState` en lo que es **de toda la app** (estructura y lista de sesiones, discos, Descargar tarjeta, Recuperar fotos, recientes, aviso de versión, donativo y novedades) y lo que es **de cada ventana** (módulo, sesión de la ventana, carpeta de origen, fotos, marcas y orden, destino, trabajo en curso y carpeta en la que se abren los diálogos).
- Adaptar las vistas para que cada una lea lo que le toca.
- Sigue habiendo **una sola ventana** y la app hace exactamente lo mismo que ahora.
- Se comprueba con los tests y con la batería de capturas de los módulos, comparándolas con las de ahora.
- Las preguntas de cómo se abren y se comportan las ventanas (fase 2) se harán al empezar esa fase.

*Confirmado por el usuario («ok»).*

### 2. Preguntas y respuestas
- **Petición original:** «vamos a ello», tras el análisis de `docs/analisis-varias-ventanas.md`.
- **¿Las 4 fases de una vez o fase a fase?** → *Fase a fase*: fase 1 (separar el estado, sin cambios visibles), comprobada con capturas y tests, y se sigue con la 2 cuando el usuario dé el visto bueno.
- **¿Subir antes los cambios pendientes (bloqueo de origen y análisis)?** → *Sí, commit y push antes*, para que la fase 1 vaya en su propio commit.

### 3. Fuentes analizadas
- `AppState.swift`, `StudioSessions.swift`, `CaobaApp.swift`, `ContentView.swift`, `DonationSheet.swift`, `SessionSettingsView.swift`, `SessionPicker.swift`, `SourceFolderBar.swift`, `CardImportView.swift` y `DialogFolders.swift`, sobre el commit `2cc5518`.

### 4. Decisiones
- **`AppModel` nuevo para lo de toda la app; `AppState` se queda como estado de la ventana** con su nombre de siempre: casi todo lo que usan las vistas ya era de la ventana, y renombrarlo habría tocado ~300 líneas sin ganar nada. El comentario de la clase dice ahora «Estado de una ventana».
- **Atajos en `AppState` a lo compartido** (`sessions`, `cardImport`, `recovery`, `thumbnails`, `recentFolders`, `launchState`, `openExternal`…): las vistas siguen igual. Solo leen el `AppModel` directamente la banda de versión, novedades, donativo y Ajustes, que no deben repetirse por ventana.
- **La sesión activa pasa a `AppState.activeSession`** y `StudioSessions` se queda con estructura y lista. Recordarla al cerrar es `StudioSessions.remember`.
- **`DialogFolders` sigue siendo uno**: los diálogos son modales y se abren desde la ventana de delante; en la fase 2 se pondrá su sesión al pasar una ventana al frente.
- **Comprobación por capturas píxel a píxel**: 16 capturas (11 módulos con sesión, sesión sin JPG, «Sin sesión», carpeta suelta, lista de sesiones y Ajustes › Sesiones) con sesiones de prueba temporales y un comparador en Swift. Dos pasadas de «antes» difieren un 0,06 % como mucho (Slideshow) y «después» da lo mismo: sin cambios visibles.

### 5. Alternativas descartadas
- **Renombrar `AppState` a `WindowState`**: más claro, pero toca casi todas las vistas sin cambiar nada; se puede hacer aparte si se quiere.
- **`DialogFolders` por ventana ya en la fase 1**: con una sola ventana no cambia nada y obliga a tocar los 23 sitios que abren diálogos.

### 6. Pendiente de comprobar
- Lo que las capturas no recorren: elegir sesión desde la lista, que al abrir la app vuelva la sesión recordada, y cambiar el formato de sesiones en Ajustes con una sesión activa. Para el usuario, con la app abierta.
- El tamaño de la ventana se recuerda bajo una clave que incluye la estructura de la vista; al haber cambiado, la primera vez la ventana se abre con el tamaño por defecto.
- Sin commit hasta que el usuario lo pida. La fase 2 empieza con sus preguntas cuando el usuario dé el visto bueno.

## 2026-11-20 — Varias ventanas, fase 2: ventanas por sesión

### 1. La petición tal como se ha entendido
Fase 2 del plan de `docs/analisis-varias-ventanas.md`: **varias ventanas, cada una con su sesión** y su trabajo en curso, sobre el estado ya separado en la fase 1.
- **Ventana nueva** con ⌘N (Archivo › Nueva ventana): sale **sin sesión y con la lista de sesiones del título ya desplegada** para elegir una (Esc para trabajar sin sesión).
- **Desde la lista de sesiones**, cada fila tiene, al pasar el ratón, un botón **«Abrir en ventana nueva»**; el clic normal sigue cambiando la sesión de la ventana.
- **Una sesión, una ventana:** la sesión que ya está abierta en otra ventana sale **en gris y no se puede elegir** en la lista de las demás (tampoco con el botón de ventana nueva).
- **Carpetas sueltas** (sin sesión): si se elige, arrastra o toma de Recientes una carpeta que otra ventana tiene abierta, o que está dentro de una sesión abierta en otra ventana, sale un **aviso y no se abre**.
- **Al cerrar CAOBA y volver a abrirla**, vuelven **todas las ventanas**, cada una con su sesión y su módulo.
- **Cada ventana es independiente:** su módulo, su origen, su destino y su trabajo; se puede generar un vídeo en una y procesar en otra a la vez. Descargar tarjeta y Recuperar fotos siguen siendo uno para toda la app (su ajuste fino es la fase 3).
- **Cerrar una ventana con un trabajo en marcha** pide confirmación, porque el trabajo se cancelaría.
- **Pestañas:** las de macOS funcionan solas (Ventana › Combinar todas las ventanas, o la preferencia del sistema de abrir en pestañas); no se añade nada propio.
- Las novedades, el donativo y el aviso de versión salen una sola vez (en la ventana de delante), no en cada ventana.

*Confirmado por el usuario («si»).*

### 2. Preguntas y respuestas
- **Petición original:** «vale, funciona... sigue», tras probar la fase 1 en la app (sesión recordada al abrir, cambio de sesión y formato de Ajustes): visto bueno a la fase 1 y paso a la fase 2.
- **Ventana nueva (⌘N), ¿con qué sesión arranca?** → *Sin sesión, con la lista de sesiones del título ya desplegada* para elegir una (o Esc y trabajar sin sesión).
- **Elegir una sesión que ya está abierta en otra ventana, ¿qué pasa?** → *Deshabilitada en la lista*: en las demás ventanas sale en gris y no se puede elegir.
- **¿La misma carpeta suelta en dos ventanas?** → *No: aviso y no la abre*, tanto si otra ventana la tiene abierta como si está dentro de una sesión abierta en otra ventana (al elegirla, arrastrarla o tomarla de Recientes).
- **Al cerrar con varias ventanas y volver a abrir** → *Volver a todas*, cada una con su sesión y su módulo.
- **¿Cómo abrir una sesión en otra ventana desde la lista del título?** → *Botón en cada fila*: al pasar el ratón sale «Abrir en ventana nueva»; el clic normal sigue cambiando la sesión de esta ventana.

### 3. Fuentes analizadas
- `CaobaApp.swift`, `AppModel.swift`, `AppState.swift`, `ContentView.swift`, `SessionPicker.swift` y `DialogFolders.swift` tras la fase 1 (sin subir), sobre el commit `2cc5518`.

### 4. Decisiones
- **`WindowGroup(for: WindowSeed.self)`**: el valor dice con qué arranca cada ventana (sesión o carpeta, módulo, lista desplegada) y lleva un `id` propio para que `openWindow` abra siempre una aparte.
- **Registro de ventanas en `AppModel`** (`openWindows`, `frontWindow`): responde si una sesión o carpeta está abierta en otra ventana y cuál está delante (novedades y donativo solo ahí; diálogos en su sesión).
- **Volver a todas las ventanas con una lista propia** (`caoba.windows`) y **sin la restauración de macOS** (`CaobaAppDelegate`): la de macOS no sabe de sesiones y repetiría ventanas. Sin lista, la sesión recordada de siempre.
- **Confirmar al cerrar con trabajo** con un delegado que envuelve al de SwiftUI (`WindowCloseGuard`), porque SwiftUI no deja interceptar el cierre; vale para el botón rojo y ⌘W.
- **Carpeta repetida**: la comprobación va en `selectSourceFolder`, así cubre elegir, arrastrar y Recientes de una vez; al restaurar ventanas no avisa, solo deja vacía la repetida.
- **Selector del título recreado al cambiar de sesión** (`.id`): salió al probar que, al pasar de «CAOBA» a un nombre más largo, la barra no lo agrandaba («Prue…»). Antes no se veía en las capturas porque arrancaban ya con la sesión del usuario (nombre largo); con ventanas que nacen sin sesión pasaba siempre.
- **Ganchos de prueba** `windows.restore` y `capture.windows` para probar varias ventanas con capturas.

### 5. Alternativas descartadas
- **Traer al frente la ventana que ya tiene la sesión** o **avisar**: el usuario prefirió la sesión en gris en la lista.
- **Ventana nueva con la misma sesión o vacía sin lista**: el usuario eligió sin sesión y con la lista desplegada.
- **⌘-clic o solo ⌘N para abrir en ventana nueva**: el usuario eligió el botón en cada fila.
- **Dejar la restauración de macOS**: no conoce las sesiones; repetiría ventanas.
- **Título fijo «CAOBA» en la ventana**: se probó al buscar el corte del selector y no era la causa; se deja el nombre de la sesión para pestañas y menú Ventana.

### 6. Pendiente de comprobar
- Comprobado con capturas: las 16 de una ventana salen como antes (la de «carpeta suelta» cambia porque antes, en modo captura, el título mostraba la sesión real del usuario aunque se trabajara con una carpeta suelta: ahora dice «CAOBA», que es lo correcto); dos y tres ventanas con sesiones distintas; sesión repetida y carpeta repetida al restaurar (la segunda queda vacía); ventana nueva con la lista desplegada y las sesiones abiertas en gris. Compila sin avisos nuevos y pasan los 211 tests.
- Para el usuario, a mano: ⌘N, el botón «Abrir en ventana nueva» al pasar el ratón, el aviso de carpeta repetida al elegirla o arrastrarla, cerrar una ventana con un trabajo en marcha (botón rojo y ⌘W), cerrar CAOBA con varias ventanas y volver a abrirla, y dos trabajos a la vez en dos ventanas.
- Lanzando el ejecutable directamente (no con `open`) con otra CAOBA abierta, la app arranca sin ventana; también la versión anterior. No afecta al uso normal (Finder, Dock, `open`), pero queda anotado.
- Al actualizar, el tamaño de la ventana se recuerda bajo otra clave: la primera vez sale con el tamaño por defecto.
- Sin commit hasta que el usuario lo pida.
- **Probado por el usuario en la app** («estupendo»): visto bueno a la fase 2.

## 2026-11-20 — Varias ventanas, fase 3: Descargar tarjeta y Recuperar fotos

### 1. La petición tal como se ha entendido
Fase 3 de `docs/analisis-varias-ventanas.md`: que **Descargar tarjeta** y **Recuperar fotos** se comporten bien con varias ventanas.
- **Descargar tarjeta** sigue siendo una sola para toda la app (el lector es uno): todas las ventanas enseñan la misma tarjeta, la misma selección y, si la hay, la misma descarga en marcha.
- **Su destino es el de la ventana de delante**, y cada ventana tiene el suyo:
  - con sesión, el `RAW` de su sesión (como ahora);
  - sin sesión, vacío hasta que se elija uno con «Elegir…»;
  - lo que se elija a mano con «Elegir…» se queda en esa ventana (si se pasa a otra y se vuelve, sigue ahí) hasta que esa ventana cambie de sesión.
  - Al pasar de una ventana a otra, la descarga cambia a su destino (y vuelve a mirar qué falta por descargar allí).
- **Con una descarga en marcha**, el destino queda fijo hasta que acabe, se mire desde la ventana que se mire.
- «Crear sesión…» de Descargar tarjeta crea la sesión en la ventana de delante y descarga en ella (como ahora).
- El aviso «las fotos no son del día de la sesión» mira la sesión de la ventana de delante (ya lo hace).
- **Recuperar fotos** sigue siendo una para toda la app, con su destino propio y recordado, sin depender de la sesión: no cambia. «Ordenar por fecha» usa el trabajo de la ventana desde la que se pulsa (ya lo hace).

*Confirmado por el usuario («dale»).*

### 2. Preguntas y respuestas
- **Petición original:** «dale», para seguir con la fase 3 de `docs/analisis-varias-ventanas.md` tras subir las fases 1 y 2 (commit `f51d2e5`).
- **Situación de partida (revisada en el código):** Descargar tarjeta y Recuperar fotos son uno para toda la app. El destino de la descarga lo cambia cualquier ventana al elegir sesión (`changeDestination` al `RAW` de esa sesión) y lo vacía «Sin sesión»; con dos ventanas, la descarga apunta al `RAW` de la última que cambió de sesión, aunque se abra desde la otra. Recuperar fotos tiene destino propio, recordado, y no depende de la sesión.
- **Con varias ventanas, ¿a qué sesión descarga la tarjeta?** → *La de la ventana desde la que se mira*: Descargar tarjeta se ve igual en todas, pero el destino es el `RAW` de la sesión de la ventana de delante; al empezar a descargar queda fijo hasta que acabe.
- **Ventana de delante sin sesión, ¿qué destino tiene la descarga?** → *El que se elija en esa ventana*: empieza vacío y lo elegido con «Elegir…» se queda en esa ventana aunque se pase a otra y se vuelva.

### 3. Fuentes analizadas
- `CardImportSession.swift` (`destinationFolder`, `changeDestination`, `clearDestination`, `phase`), `CardImportView.swift` («Elegir…»), `AppState.swift` (`activateSession`), `AppModel.swift` (`bringToFront`) y `WindowRoot.swift`, sobre el commit `f51d2e5`.

### 4. Decisiones
- **Destino de descarga por ventana** (`AppState.cardDestination`) y **aplicado solo desde la de delante** (`applyCardDestination`): la descarga es una, pero cada ventana recuerda el suyo (sesión, ninguno o el elegido a mano).
- **`changeDestination(to:)` acepta `nil`** y sustituye a `clearDestination()`: una sola puerta para cambiar el destino, que respeta la descarga en marcha.
- **Al acabar una descarga** (`onIdle`, al salir de copiando/pausa/cancelando) se vuelve a aplicar el destino de la ventana de delante.
- **La primera ventana sin sesión se queda con el destino recordado**, como antes; las nuevas sin sesión empiezan vacías.
- **Ventana de delante más robusta**: además del aviso de «pasa a activa», al terminar de preparar cada ventana se mira si ya es la activa (`bringToFrontIfKey`). Salió al probar: si la ventana pasaba a activa antes de engancharla, CAOBA no se enteraba.
- **En capturas de varias ventanas se activa la app** (`capture.windows`): sin eso, con otra app delante, ninguna ventana pasaba a activa y la prueba salía unas veces sí y otras no.

### 5. Alternativas descartadas
- **Solo una ventana con Descargar tarjeta a la vez**: el usuario prefirió que se vea en todas con el destino de la de delante.
- **Sin sesión, destino siempre vacío o uno común a todas**: el usuario eligió el de cada ventana.

### 6. Pendiente de comprobar
- Comprobado con capturas: con dos ventanas en Descargar tarjeta, el destino es el de la de delante en los tres casos (delante una con sesión distinta, una sin sesión y una con sesión tras otra sin), seis pasadas bien. Las 16 capturas de una ventana salen como antes (las diferencias vistas eran de foco: ventana desactivada o el globo de la lista cerrado, y también le pasan a la compilación anterior). Compila (los avisos que salen ya estaban) y pasan los 211 tests.
- Sin tarjeta no se ha probado una descarga real con varias ventanas (destino fijo durante la descarga y vuelta al de la de delante al acabar): para el usuario, con una tarjeta.
- Sin commit hasta que el usuario lo pida.

## 2026-11-21 — Varias ventanas, fase 4: avisos al terminar y al salir

### 1. La petición tal como se ha entendido
Fase 4 (última) de `docs/analisis-varias-ventanas.md`, para el día a día con varias ventanas:
- **Notificación de macOS al terminar un trabajo** (vídeo, collage, contact sheet, procesado, marca de agua, metadatos, renombrado, ordenar por fecha) **cuando no se está viendo**: con CAOBA detrás o si el trabajo era de una ventana distinta de la de delante. Dice qué ha terminado, en qué sesión y si fue bien, con avisos o con error. Al pulsarla, CAOBA pasa al frente con esa ventana. Si se está viendo, solo la alerta de siempre (que sigue esperando en su ventana en cualquier caso). Descargar tarjeta mantiene su notificación de ahora.
- **Salir (⌘Q) con trabajos en marcha** pregunta antes: «Hay trabajos en marcha» con la lista de cuáles y en qué sesión (los de cada ventana, los vídeos en cola, la descarga de la tarjeta y la búsqueda de Recuperar fotos), con «Seguir trabajando» o «Salir y cancelarlos». Sin trabajos, sale como siempre.
- **Cola de vídeos:** solo un «Generar vídeo» del Slideshow a la vez en toda la app. Si se pulsa en una ventana mientras otra genera el suyo, esa ventana espera con «En cola: esperando a que termine el vídeo de *sesión*…» (con «Cancelar») y empieza sola al acabar el otro, por orden de llegada. La «Vista previa» no entra en la cola. El resto de trabajos no tiene límite.

*Confirmado por el usuario («ok»).*

### 2. Preguntas y respuestas
- **Petición original:** «vamos con la fase 4», la última de `docs/analisis-varias-ventanas.md` (pulido: aviso al terminar con la ventana detrás, confirmación al salir con trabajos en marcha y, si hiciera falta, límite de trabajos pesados a la vez), tras publicar la 3.27.0.
- **Situación de partida (revisada en el código):** al acabar un trabajo de `JobRunner` sale una alerta con el resultado en su ventana (`JobOutcomeAlert`). Descargar tarjeta ya manda una notificación de macOS si la app no está delante. Salir con ⌘Q con trabajos en marcha los corta sin preguntar.
- **¿Cuándo la notificación de macOS al terminar un trabajo?** → *Si no se está viendo*: con CAOBA detrás o con el trabajo en otra ventana distinta de la de delante; al pulsarla se trae esa ventana al frente. Si se está viendo, solo la alerta de siempre.
- **Salir (⌘Q) con trabajos en marcha** → *Preguntar con la lista*: «Hay trabajos en marcha» con cuáles y en qué sesión (también la descarga de la tarjeta y la búsqueda de Recuperar fotos), y «Seguir trabajando» o «Salir y cancelarlos».
- **¿Límite de trabajos pesados a la vez?** → *Cola de vídeos*: solo un vídeo del Slideshow a la vez; el segundo espera en su ventana con «En cola…» y empieza solo al acabar el primero.
- **¿La «Vista previa» del Slideshow entra en la cola?** → *No, solo «Generar vídeo»*: la vista previa es rápida y se quiere ver al momento.

### 3. Fuentes analizadas
- `JobRunner.swift`, `ProgressSheet.swift`, `SlideshowDocument.swift` (`generate`, `launch`), `CardImportSession.swift` (notificación), `RecoverySession.swift` (`isBusy`, `cancel`), `Module.swift`, `AppModel.swift`, `AppState.swift`, `WindowRoot.swift` y `CaobaApp.swift`, sobre el commit `3c6980d` (3.27.0).

### 4. Decisiones
- **`JobRunner.onFinish`** para que la ventana sepa que acabó su trabajo (notificación y turno de la cola), y **`SystemNotifier`** como único sitio para notificar (Descargar tarjeta lo usa también; de paso desaparecen sus avisos de concurrencia).
- **Notificación solo si no se está viendo** (CAOBA detrás u otra ventana delante) y nunca por cancelar ni por la vista previa que sale bien; al pulsarla, la ventana del trabajo al frente (id de ventana en la notificación).
- **`VideoQueue`** en `AppModel` con estado «en cola» en `JobRunner` (`queuedBehind`): la hoja de progreso enseña la espera y «Cancelar» sale de la cola. Si un vídeo no llega a arrancar, suelta el turno.
- **⌘Q propio** (`AppModel.quit`): al probar se vio que, con una hoja de progreso abierta, macOS no deja salir ni llama a `applicationShouldTerminate`, así que el aviso con la lista nunca salía (y ⌘Q no hacía nada, también en la versión anterior). Ahora ⌘Q pregunta, cancela, espera a que paren (hasta 10 s) y sale. `isQuitting` evita que cada ventana vuelva a preguntar al cerrarse.
- **`Module.titleText`** (texto traducido) y `title` sacado de él, para usar el nombre del módulo en notificaciones y en el aviso de salir.

### 5. Alternativas descartadas
- **Notificar siempre** o **solo con CAOBA detrás**: el usuario eligió «si no lo estás viendo».
- **Avisar al salir sin detalle** o **no dejar salir**: el usuario eligió el aviso con la lista.
- **Sin límite de vídeos**: el usuario prefirió la cola. **Vista previa en la cola**: descartado por el usuario.
- **Contestar más tarde desde `applicationShouldTerminate` (`.terminateLater`)**: no sirve, porque con una hoja abierta macOS no llega a preguntar.

### 6. Pendiente de comprobar
- Comprobado con capturas: dos ventanas con «Generar vídeo», una codificando y la otra «En cola: esperando a que termine el vídeo de Prueba con JPG»; dejándolas, el segundo vídeo empieza solo al acabar el primero y salen los dos MP4; saliendo con los dos en marcha, se cancelan, no queda ningún MP4 a medias y la app se cierra en unos 11 s. Las 16 capturas de una ventana salen igual (solo cambian la versión del pie y la fecha de hoy en Ajustes). Compila sin avisos nuevos y pasan los 211 tests.
- Para el usuario, a mano: las notificaciones (que aparezcan con CAOBA detrás y con otra ventana delante, y que al pulsarlas salga la ventana del trabajo; la primera vez macOS pide permiso), el aviso de ⌘Q con la lista y sus dos botones, y salir desde el Dock.
- Sin commit hasta que el usuario lo pida.

## 2026-11-21 — Dejar solo la última release en GitHub

### 1. La petición tal como se ha entendido
Borrar en GitHub las releases anteriores a la 3.28.0 y dejar solo la última. Es una operación directa, sin plan aparte.

### 2. Preguntas y respuestas
- **¿Se borran también las etiquetas de versión (56 `v…`)?** → Solo las releases; las etiquetas se quedan.

### 3. Fuentes analizadas
- `gh release list`: había 4 releases (v3.25.0, v3.26.0, v3.27.0 y v3.28.0).
- Búsqueda de enlaces a versiones concretas en la web, la app y los documentos: no hay ninguno.

### 4. Decisiones
- Se borran las releases v3.25.0, v3.26.0 y v3.27.0 con sus DMG. Queda solo la v3.28.0, que es la «Latest», así que la comprobación de versión nueva y la descarga desde la web siguen funcionando.
- Las etiquetas se mantienen, para que siga quedando marcado en el historial qué commit es cada versión.

### 5. Alternativas descartadas
- Borrar también las etiquetas: no aporta nada y se pierde la referencia de cada versión en el historial.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-21 — README y web al día con las novedades

### 1. La petición tal como se ha entendido
Poner al día el `README.md` y la web (`index.html`) con lo que ha entrado desde la 3.26, que es lo último que recogen:

- **Varias ventanas** (3.27): cada ventana con su sesión (⌘N o «Abrir en ventana nueva» en la lista); una sesión no se abre en dos ventanas; al volver a abrir CAOBA vuelven todas; cerrar una ventana con un trabajo en marcha pide confirmación.
- **Descargar tarjeta** descarga en la sesión de la ventana de delante (3.27).
- **Con sesión, el origen es siempre el suyo**, con «Crear carpeta JPG» si falta (3.27).
- **Aviso al terminar** lo que no estás viendo, **cola de vídeos** y **salir con trabajos en marcha** (3.28).

En la web, las varias ventanas van como **paso nuevo** en el grupo «Sesión», detrás de «La sesión, en el título», con una **captura nueva** de dos ventanas con dos sesiones de muestra (las fotos «A&S» de siempre, nada de clientes reales), en español como las demás, y sus 3 puntos en español e inglés. Lo demás entra como puntos en los pasos y apartados que toque. Se revisan de paso los datos que hayan cambiado (p. ej. el tamaño de la descarga, que ahora es de 17 MB y no de 14).

**Confirmación:** «ok» (2026-11-21).

### 2. Preguntas y respuestas
- **En la web, ¿cómo se presentan las varias ventanas?** → Paso nuevo con captura.

### 3. Fuentes analizadas
- `README.md` e `index.html` en `main` (al día hasta la 3.26), `CHANGELOG.md` de la 3.27 y la 3.28.

### 4. Decisiones
- **Paso nuevo «Varias ventanas»** en la web, detrás de «La sesión, en el título», con captura `windows.png`/`.webp`: detrás, «Familia Ortega» en Collage y, delante, el vídeo de «Alex & Sofía» generándose con su hoja de progreso. Es justo la razón de ser de las ventanas: un trabajo largo en una y otra cosa en la otra.
- La captura es un montaje de las dos ventanas (cada una capturada por la app con `capture.windows`) escalonadas y con sombra sobre fondo transparente, porque la app captura ventanas sueltas, no la pantalla.
- La cola de vídeos y el aviso al terminar van en los puntos del paso nuevo y no en el del Slideshow, que ya tiene sus 3.
- Descargar tarjeta: «la sesión de la ventana de delante». «Por qué CAOBA»: 17 MB (el DMG de la 3.28) y el aviso antes de cerrar con trabajos en marcha dentro de «Pensada para no perder nada». Las descripciones de la página mencionan las ventanas.
- README: dos puntos nuevos en Sesiones (varias ventanas y trabajos en paralelo), el destino de Descargar tarjeta, el origen fijo con sesión y el aviso al terminar en Interfaz.

### 5. Alternativas descartadas
- Solo texto, sin captura: la idea de dos sesiones a la vez se entiende mucho mejor viéndola.
- Capturar la pantalla entera con las dos ventanas: pide permiso de grabación de pantalla y saldría el escritorio y lo que haya abierto; el montaje queda limpio y del mismo tamaño que las demás.

### 6. Pendiente de comprobar
- Que el usuario revise la web y el README antes del commit.

## 2026-11-22 — Espacio libre del disco en el destino de Descargar tarjeta y Recuperar fotos

### 1. La petición tal como se ha entendido
En la barra del destino de **Descargar tarjeta** y de **Recuperar fotos**, debajo de la carpeta elegida, una **barra de ocupación del disco** de destino, como la de Finder:

- Delante, el nombre del disco («Macintosh HD», «SSD Fotos»…); detrás, el texto «182 GB libres de 1 TB · …».
- **Descargar tarjeta**: encima de lo ocupado, el tramo de lo que falta por descargar de las sesiones marcadas, con «esta descarga 10,1 GB». Cambia al marcar o desmarcar sesiones, al cambiar los tipos o al cambiar de destino.
- **Recuperar fotos**: como no se sabe cuánto saldrá, el tramo es lo máximo que puede salir (lo libre de la tarjeta, o la tarjeta entera), **rayado**, con «puede ocupar hasta 58 GB».
- **Si no cabe**: el tramo que no cabe se pinta en **naranja** hasta el final de la barra, y se mantiene el aviso naranja de ahora (que explica que se pausará para liberar espacio).
- Solo **antes de empezar**; en marcha se queda como está. Sin destino elegido (o sin tarjeta, o sin nada que descargar) no sale el tramo, y sin destino no sale la barra.

**Confirmación:** «ok» (2026-11-22).

### 2. Preguntas y respuestas
- **¿Cómo se ve el espacio en la barra del destino?** → Barra de ocupación del disco, como la de Finder: lo ocupado, lo que se va a descargar o recuperar encima y el texto «182 GB libres de 1 TB · esta descarga 10,1 GB», con el nombre del disco delante.
- **En Recuperar fotos, ¿qué se pinta encima de lo ocupado, si no se sabe cuánto saldrá?** → Lo máximo que puede salir (lo libre de la tarjeta o la tarjeta entera), rayado, con «puede ocupar hasta 58 GB».
- **Si no cabe, ¿qué pasa con el aviso naranja de ahora?** → Se mantiene, y además el tramo que no cabe se pinta en naranja hasta el final de la barra.
- **¿La barra solo antes de empezar o también en marcha?** → Solo antes de empezar.

### 3. Fuentes analizadas
- `CardImportView.swift` (`CardImportActionBar`) y `CardImportSession.swift` (`spaceWarning`, `plan.bytesToCopy`, `freeSpace`), en `main` tras la 3.28.0.
- `RecoveryView.swift` (`RecoveryActionBar`) y `RecoverySession.swift` (`spaceWarning`, `neededSpace(for:)`, `freeSpace`).
- `CardImporter.freeSpace(at:)` y `URL.existingAncestor` (CaobaCore).

### 4. Decisiones
- **Un componente para los dos módulos** (`DiskSpaceBar`) y un modelo pequeño (`DiskSpace`) que mide el disco: nombre, capacidad y libre.
- **Lo libre es el libre de verdad** (`volumeAvailableCapacity`), el mismo que miran las pausas de los dos módulos: así la barra se llena justo cuando la descarga o la búsqueda pararían. Por eso el aviso de Recuperar fotos, que usaba lo «disponible para lo importante» (que incluye lo que macOS podría liberar), pasa a usar el mismo dato.
- **«No cabe» lo decide cada módulo** con la cuenta de su aviso (`spaceWarning != nil`), para que la barra y el aviso digan siempre lo mismo (Descargar tarjeta deja además 50 MB de margen).
- El tramo de lo que se guarda solo sale cuando se puede empezar ya (sin `blockingProblem`): leyendo la tarjeta, sin nada marcado o sin nada pendiente no hay cifra fiable.
- El disco se mide cada vez que se dibuja la barra y no en una tarea aparte: es una consulta rápida y así está al día al marcar sesiones, al cambiar el destino o al volver de una descarga. (La primera versión lo medía en `.task` y no salía nunca: la tarea de una vista vacía no llega a arrancar).
- Si lo que se guarda es diminuto frente al disco, el tramo se pinta con 3 puntos como mínimo, para que se vea que está.
- Para las capturas de prueba se añade `--state recovery.card=diskN`, como el que ya había en Descargar tarjeta.

### 5. Alternativas descartadas
- **Solo texto junto a la ruta** («Macintosh HD · 182 GB libres»): el usuario prefirió la barra, que deja ver de un vistazo cuánto se come la descarga.
- **Sin tramo en Recuperar fotos**: se descartó en favor del máximo rayado, que avisa de lo que podría llegar a ocupar sin presentarlo como seguro.
- **Quitar el aviso naranja** y dejar solo la barra: el aviso explica que se pausará para liberar espacio, cosa que la barra no cuenta.
- **La barra también en marcha**: en marcha ya se ve el espacio (pausa por espacio en Descargar tarjeta, «Ocupa … · Quedan … libres» en Recuperar fotos).

### 6. Pendiente de comprobar
- Comprobado con capturas (tarjeta FAT32 de prueba en solo lectura y un disco de 200 MB casi lleno): en los dos módulos, que cabe (tramo rojo, rayado en Recuperar) y que no cabe (naranja hasta el final, con el aviso). Compila y pasan los 211 tests; preferencias restauradas sin diferencias.
- **Posible fallo aparte (3.27)**: en las capturas sin sesión, Descargar tarjeta arrancó sin el destino recordado (`caoba.cardImport.destination`) aunque se le pasaba. Puede que al pasar la primera ventana al frente se aplique su destino vacío antes de leer el recordado. No se ha confirmado; queda para revisarlo aparte.

## 2026-11-22 — Descargar tarjeta pierde el destino recordado al arrancar sin sesión

### 1. La petición tal como se ha entendido
Investigar el posible fallo visto en las capturas de la 3.29: sin sesión, Descargar tarjeta arranca sin la carpeta de descarga recordada. Si se confirma, arreglarlo para que la primera ventana sin sesión vuelva a tener la carpeta de siempre, como antes de la 3.27, sin cambiar nada más: con sesión, el destino sigue siendo su `RAW`, y una ventana nueva sin sesión sigue empezando sin destino.

**Confirmación:** «si» (2026-11-22).

### 2. Preguntas y respuestas
- Ninguna: el fallo se confirmó con una traza y el arreglo no tiene decisiones que tomar.

### 3. Fuentes analizadas
- `AppModel.register` / `bringToFront`, `AppState.startAsFirstWindow` / `applyCardDestination` y `CardImportSession.destinationFolder` (`main`, v3.29.0; el código es de la 3.27.0, commit 3c6980d).
- Traza temporal en el `didSet` de `CardImportSession.destinationFolder` con la pila de llamadas, en una compilación aparte (ya quitada).

**Resultado:** confirmado. Al arrancar, `WindowRoot.start` llama a `app.register(appState)`; como aún no hay ventana delante, `register` llama a `bringToFront`, que aplica el destino de la ventana (`applyCardDestination`). Ese destino todavía está vacío, porque se rellena después, en `startAsFirstWindow`. Así que `CardImportSession.destinationFolder` pasa a `nil`, **y se borra de las preferencias** (`caoba.cardImport.destination`). Cuando `startAsFirstWindow` va a leer el recordado, ya no está. Pasa en cada arranque sin sesión; con sesión no se nota, porque la sesión pone su `RAW`. En la prueba se borró la clave de verdad de las preferencias del usuario; se restauró enseguida desde la copia y se comprobó que quedan iguales.

### 4. Decisiones
- **`applyCardDestination` no hace nada hasta que la primera ventana ha arrancado** (`guard app.didLaunch`). Es el único camino por el que se colaba: `register` → `bringToFront` → `applyCardDestination` con el destino de la ventana aún vacío. `startAsFirstWindow` pone `didLaunch` y lee el recordado sin que nada lo haya tocado; si arranca con sesión, `restore` pone su `RAW` como siempre. Las ventanas que se abren después arrancan con `didLaunch` ya puesto, así que no cambia nada para ellas.

### 5. Alternativas descartadas
- **Guardar el destino recordado en `AppModel` al crearlo** y dárselo a la primera ventana: también vale, pero añade un dato más solo para esto y deja el borrado de las preferencias sin cortar (se volvería a escribir después). Cortar el camino por el que se borraba es más simple.

### 6. Pendiente de comprobar
- Comprobado con una traza temporal en una compilación aparte (ya quitada), con el destino pasado por argumento: sin sesión no se toca y sale en la barra (con su barra de espacio); con sesión pasa al `RAW` de la sesión; con dos ventanas sin sesión, al pasar al frente la segunda queda sin destino, como estaba pensado. Compila y pasan los 211 tests; preferencias restauradas sin diferencias.

## 2026-11-25 — Maquetación de álbumes de fotos

### 1. La petición tal como se ha entendido
Un módulo nuevo, **Álbum**, para maquetar álbumes de fotos por pliegos y exportarlos listos para el laboratorio.

- **Pliego = doble página abierta.** Un álbum de 30 × 30 se maqueta y se exporta en imágenes de 60 × 30 cm (más el sangrado), con el lomo en el centro. Una foto puede cruzar de una página a otra.
- **Tipos de álbum en Ajustes.** Ajustes tiene un mantenimiento de tipos de álbum, que son las plantillas base de cada álbum. Cada tipo lleva:
  - nombre;
  - número de pliegos por defecto (opcional);
  - medidas de la página;
  - márgenes;
  - primer y último pliego de una página;
  - portada y sus medidas;
  - ppp de exportación.

  CAOBA **no trae tipos de serie**: los define el usuario (crear, editar, duplicar, borrar). Las medidas son las de la página cerrada (por ejemplo 30 × 30 cm). Mientras no haya ningún tipo, el módulo Álbum invita a crear el primero en Ajustes. Al crear un álbum en la sesión se elige un tipo. El álbum se queda con una **copia** de sus valores, así que cambiar el tipo después no toca los álbumes ya hechos. En el propio álbum se pueden ajustar sus valores: número de pliegos, páginas sueltas, portada, ppp y, si hace falta, medidas y márgenes. Cada formato lleva tres márgenes en mm, que se ven en pantalla como guías:
  - **sangrado**: lo que se corta; la imagen crece por fuera;
  - **seguridad**: por dentro; las fotos no lo invaden;
  - **franja del lomo**: a cada lado del lomo; no deben quedar caras.
- **Fotos.** Se marcan las fotos del `JPG` de la sesión (o de una carpeta suelta) que van al álbum. Quedan en una **tira** ordenada por fecha de disparo, que se reordena arrastrando. También se puede arrastrar una foto suelta a una casilla.
- **Rejilla de casillas que no se pisan**, separadas por un hueco fijo y sobre fondo blanco. No hay textos ni adornos: solo fotos. Al arrastrar una guía crecen unas casillas y menguan las vecinas. La foto se puede reencuadrar dentro de su casilla.
- **Reparto automático.** Sigue el orden de la tira y la proporción de cada foto (vertical en casilla vertical, horizontal en horizontal), centra el encuadre en las caras y evita dejarlas en la franja del lomo. Da enseguida una primera versión de todo el álbum: reparte las fotos de la tira entre el número de pliegos del álbum. Si el tipo no indica número de pliegos (es opcional), el reparto añade los que hagan falta.
- **Cambiar el número de fotos de un pliego** lo recoloca, y las fotos corren **en cascada** por los pliegos siguientes (se añaden o quitan pliegos al final). Hay **candado** a dos niveles:
  - **pliego**: un pliego retocado a mano se fija y la cascada lo salta entero;
  - **foto**: una foto se fija a su pliego y a su casilla. Por mucho que se recoloque, la foto sigue ahí, y el reparto automático y la cascada colocan las demás a su alrededor, saltándosela en el orden de la tira. Si el pliego cambia de número de fotos, la casilla fijada conserva su sitio y su forma lo más parecidos posible. Se pueden añadir pliegos a mano.
- **Exportación**: una imagen por pliego.
  - Formato JPEG sRGB a calidad máxima, a la medida real con el sangrado.
  - Resolución elegida en el álbum: 300 ppp por defecto, hasta 600.
  - Avisa de las fotos que se amplían demasiado para esa resolución.
  - Los ficheros van a la carpeta del álbum dentro de la sesión (`Álbum/<nombre>`).
- **Opciones de cada álbum**:
  - primer y último pliego de una sola página (la otra mitad sale en blanco);
  - con o sin **portada**, con sus propias medidas en mm (tapas, lomo, sangrado o solapa), que se maqueta como un pliego con el lomo marcado.
- **Varios álbumes por sesión**, cada uno con su nombre (por localizaciones, por personas, versiones…). Se crean, se duplican (para sacar una versión), se renombran y se borran. Cada uno se guarda solo, en su fichero dentro de la sesión, y exporta a su propia subcarpeta: `Álbum/<nombre>`.
- **Por fases**, cada una probada antes de seguir:
  1. álbumes de la sesión, medidas, tira y reparto automático con caras;
  2. guías que se arrastran, encuadre a mano, candados (de pliego y de foto) y cascada;
  3. exportación;
  4. primer y último pliego de una página, y portada.

**Confirmación:** «si» (2026-11-25).

Petición original: nueva funcionalidad para maquetar álbumes de fotos por pliegos. Medidas estándar (20 × 20, 25 × 30, 30 × 30, 30 × 35) y otras definibles, con márgenes de impresión que no se pueden invadir. Rejilla lo más flexible posible: guías que se arrastran para reajustar los tamaños, ajuste automático según las caras y generación automática siguiendo el orden de las fotos, teniendo en cuenta la proporción de cada foto y dónde está la cara. Al cambiar el número de fotos de un pliego, el programa lo recoloca solo, para tener ya una primera versión del álbum. Se pueden añadir los pliegos que hagan falta. La exportación genera una imagen final por pliego, a la medida real del álbum y con la máxima resolución, para enviarla al laboratorio.

### 2. Preguntas y respuestas
- **P1. ¿Qué es un pliego para el laboratorio?** ¿La doble página abierta (en un 30 × 30, una imagen de 60 × 30 con el lomo en medio) o cada página por separado?
  - **R:** doble página abierta. Un 30 × 30 se exporta como una imagen de 60 × 30 con el lomo en el centro, y una foto puede cruzar de una página a otra.
- **P2. ¿Qué márgenes define el laboratorio?** ¿Solo un margen de seguridad alrededor, o también sangrado (lo que se corta) y una franja junto al lomo?
  - **R:** sangrado, seguridad y lomo, las tres en mm. El sangrado es lo que se corta (la imagen crece por fuera), el margen de seguridad va por dentro y hay una franja a cada lado del lomo donde no deben ir caras.
- **P3. ¿Cómo es la rejilla de un pliego?** ¿Fotos en casillas que no se pisan, separadas por guías que se arrastran, o también fotos libres que se superponen?
  - **R:** casillas que no se pisan. El pliego se divide en casillas separadas por un hueco, y al arrastrar una guía crecen unas casillas y menguan las vecinas.
- **P4. ¿De dónde salen las fotos y dónde se guarda el álbum?** ¿Las fotos del `JPG` de la sesión y un fichero de álbum dentro de ella, o algo distinto?
  - **R:** en la sesión. Las fotos salen del `JPG` de la sesión (o de una carpeta suelta) y el álbum se guarda solo en un fichero dentro de la sesión. Los pliegos exportados van a una carpeta «Álbum» de la misma sesión.
- **P5. ¿Qué fotos entran en el álbum y en qué orden?**
  - **R:** selección en una tira. Se marcan las fotos de la sesión que van al álbum y quedan en una tira, ordenadas por fecha de disparo, que se reordena arrastrando. El reparto automático sigue ese orden, y después se pueden arrastrar fotos sueltas a una casilla.
- **P6. Al cambiar el número de fotos de un pliego, ¿qué pasa con los siguientes?** ¿Corren las fotos al siguiente pliego en cascada, o solo se reajusta ese pliego?
  - **R:** en cascada, salvo los pliegos fijados. Las fotos corren por los pliegos siguientes siguiendo la tira, y se añaden o quitan pliegos al final. Los pliegos retocados a mano se pueden fijar con un candado y no se tocan.
- **P7. ¿Qué resolución lleva la exportación?** ¿Un valor fijo, uno que se elige, o el que permitan las fotos?
  - **R:** la resolución se elige en el álbum, con 300 ppp por defecto y hasta 600. Al exportar se avisa de las fotos que se amplían demasiado para ese tamaño.
- **P8. ¿En qué formato y perfil de color se exporta?**
  - **R:** JPEG sRGB a calidad máxima.
- **P9. ¿Entra la portada, y son especiales el primer y el último pliego?**
  - **R:** se decide en cada álbum: si el primer y el último pliego son de una sola página, y si se incluye portada.
- **P10. ¿Cómo se mide la portada?** ¿Con el mismo tamaño que un pliego, o con sus propias medidas (tapa, lomo y contraportada)?
  - **R:** medidas propias en mm, sacadas de la plantilla del laboratorio: ancho y alto de cada tapa, ancho del lomo y sangrado o solapa. Se maqueta igual que un pliego, con la franja del lomo marcada en el centro.
- **P11. Además de las fotos, ¿qué más lleva un pliego?** Separación entre casillas, fondo, textos…
  - **R:** solo fotos. Separación fija y fondo blanco; todo el esfuerzo va a las casillas y al reparto.
- **P12. ¿Se entrega todo de una vez o por fases?**
  - **R:** por fases, y cada una se prueba antes de seguir:
    1. álbum, medidas, tira de fotos y reparto automático con caras;
    2. guías que se arrastran, encuadre a mano, candado y cascada;
    3. exportación a JPEG, con aviso de ampliación;
    4. primer y último pliego de una página, y portada.
- **Corrección a lo entendido (2026-11-25)**:
  - **P4**: puede haber **varios álbumes a la vez por sesión** (por localizaciones, por personas, versiones…).
  - **Candado también por foto**: fija una foto a su casilla del pliego aunque luego haya ajustes automáticos.
  - **Tipos de álbum en Ajustes**: un mantenimiento con nombre, número de pliegos por defecto, medidas, etc., que hacen de plantilla base. Una vez elegido el tipo en la sesión, en cada álbum se pueden hacer ajustes.
  - **Sin tipos de serie**: la aplicación no trae tipos de álbum; los define el usuario.
  - **Número de pliegos opcional**: si el tipo no lo indica, el reparto automático añade los pliegos necesarios.
- **Plan, corrección (2026-11-25)**: el número de fotos por pliego no puede ser una media fija («depende de los formatos de las fotos… se debería realizar un análisis»). El reparto lo decide analizando la tira.
- **Plan aprobado:** «adelante» (2026-11-25). Fase 1: tipos de álbum en Ajustes, módulo Álbum con varios álbumes por sesión, tira, árbol de cortes, reparto automático por análisis de la tira (formato, caras, hora de disparo) y guardado en `Álbum/<nombre>`.

### 3. Fuentes analizadas
- `CollageTemplate` / `CollageRenderer` (plantillas en 0-1 y encuadre por foco), `FocusDetector` (caras y saliencia sobre 1024 px), `CropGeometry.rect(in:ratio:focus:)`, `SessionLayout` / `SessionOutput`, `AppState`, `ContentView` / `SettingsView` y `SessionSettingsView` (`main`, v3.29.1, commit f17b86c).

### 4. Decisiones
- **Fase 1** hecha: tipos en Ajustes, módulo Álbum con varios álbumes por sesión, tira, reparto automático por análisis y guardado. Lo demás (guías, encuadre a mano, candados, exportación, una página y portada) en las fases 2 a 4.
- **Todo en milímetros**; los píxeles solo al dibujar o exportar. Las medidas son las del laboratorio y así no dependen de la resolución.
- **Árbol de cortes** en lugar de plantillas fijas: las casillas no se pisan nunca, y en la fase 2 arrastrar una guía es cambiar dos partes de un corte.
- **Bloque con área**: una composición puede ocupar solo parte de la página, centrada con blanco alrededor. Sin esto, una vertical sola en una página cuadrada se recortaba hasta quedar cuadrada (lo cazó un test).
- **Reparto por programación dinámica sobre la tira**, sin número fijo de fotos por pliego (corrección del usuario al plan). Cada pliego se puntúa por encaje, espacio (tamaño real de la cara más pequeña impresa, en mm), panorámicas, lomo y momento (saltos de tiempo). Con número de pliegos fijo se buscan exactamente esos; sin él, cada pliego tiene un coste y el análisis decide cuántos.
- **Pesos** ajustados con casos de prueba: 12 apaisadas sin caras salen 4 + 4 + 4; 24 mezcladas, de 3 en 3; 12 retratos, de 4 en 4; doce grupos grandes piden más pliegos que doce retratos; una panorámica va sola a pliego completo; un grupo de 14 va solo; una cara en el centro de una apaisada no cruza el lomo; dos ráfagas separadas una hora se cortan entre ellas. Con las 24 fotos de muestra salen 8 pliegos.
- **Cascada**: cambiar el número de fotos de un pliego deja los anteriores tal cual, recoloca ese y reparte de nuevo los siguientes. «Repartir automáticamente» lo rehace todo y olvida los números pedidos a mano. Al cambiar la tira (meter, sacar o mover fotos), se rehace desde el primer pliego afectado.
- **Añadir o quitar pliego** fija el número de pliegos del álbum (pasa a número fijo) y reparte de nuevo desde el que se ve.
- **Fotos por nombre de fichero** en la carpeta de origen (el `JPG` de la sesión). Al meter una foto, va a su sitio por fecha de disparo.
- **Análisis de caras en segundo plano**, guardado en el propio álbum (no se repite al abrirlo). Al acabar, rehace el reparto desde el primer pliego que tenía alguna foto sin analizar.
- **Carpeta**: `Álbum/<nombre>/<nombre>.caobaalbum` dentro de la sesión; el nombre «Álbum» se cambia en Ajustes › Sesiones como los demás. En una carpeta suelta, `Álbum` dentro de ella. Borrar un álbum manda su carpeta a la Papelera.
- **El modelo del álbum vive en `AppState`** (uno por ventana) y no en la vista, para que siga abierto al cambiar de módulo.
- **«Primero y último de una página» y «Portada»** ya se guardan en el tipo y en el álbum, con el aviso «Próximamente», para no tener que volver a definir los tipos en la fase 4.
- **Renombrar cambiando solo mayúsculas** pasa por un nombre intermedio, porque en un disco que no las distingue «Boda» y «boda» son el mismo sitio (con test).
- `FocusDetector` deja ahora cada cara por separado (`FocusResult.faces`). Se añade sin cambiar lo que ya devolvía.
- Ajustes recuerda la última pestaña (`caoba.settings.tab`), para que el aviso del módulo abra directamente «Álbumes».

### 5. Alternativas descartadas
- **Una media fija de fotos por pliego** (unas 4) o un campo «fotos por pliego» en el tipo: el usuario lo descartó, porque depende de los formatos de las fotos.
- **Reutilizar las plantillas del Collage**: son proporciones de lienzo fijas y no se reajustan arrastrando guías. El árbol de cortes sale de las propias fotos y prepara la fase 2.
- **Dejar el número de fotos de un pliego solo en ese pliego**, sin cascada: el usuario eligió la cascada (con candados en la fase 2).
- **Guardar los álbumes en las preferencias o en un documento aparte**: el usuario eligió guardarlos dentro de la sesión.
- **Tipos de serie** (20 × 20, 25 × 30, 30 × 30, 30 × 35): el usuario prefiere que los defina cada uno con las medidas de su laboratorio.
- **Analizar las caras antes de enseñar nada**: con muchas fotos tarda; se reparte enseguida con el formato y la fecha, y se afina al terminar el análisis.

### 6. Pendiente de comprobar
- Comprobado: compila; pasan los 228 tests del motor (211 de antes y 17 nuevos del álbum). En la app real, con clones de las 24 fotos de muestra en una carpeta temporal y un tipo de 30 × 30 pasado por argumento: aviso sin álbumes, álbum creado, análisis de caras, 8 pliegos razonables, guardado y vuelto a abrir. Capturada Ajustes › Álbumes. Preferencias restauradas sin diferencias.
- **No probado a mano**: arrastrar en la tira, el selector de número de fotos, añadir o quitar pliego, renombrar, duplicar y borrar. Lo cubre el motor con tests, pero falta probarlo en la app.
- **Rendimiento con álbumes grandes** (300 o más fotos): el reparto es rápido en los tests, pero no se ha medido con una sesión real.
- **Los pesos del reparto** se han ajustado con fotos de muestra; habrá que revisarlos con álbumes reales del usuario.

## 2026-11-25 — Álbum, fase 2: guías, encuadre a mano, candados y fotos entre las dos hojas

### 1. La petición tal como se ha entendido
Fase 2 del módulo Álbum: retocar a mano lo que propone el reparto, sin que la cascada lo deshaga, y fotos entre las dos hojas del pliego.

- **Fotos entre las dos hojas**:
  - El reparto automático propone también composiciones de todo el pliego con varias fotos, alguna cruzando el lomo (por ejemplo, una grande en la página izquierda y un trozo de la derecha, con dos pequeñas al lado). Las elige cuando encajan mejor que las de página a página, y nunca con caras en la franja del lomo.
  - A mano, una guía se puede llevar por encima del lomo.
- **Guías que se arrastran**: al arrastrar la línea entre dos casillas, una crece y la vecina mengua, sin pisarse nunca. Con **imán**: la guía se pega al lomo, al centro de cada página y a las guías de alrededor, y enseña la medida en mm. Hay un tamaño mínimo de casilla.
- **Encuadre a mano**, en el propio pliego: doble clic en la casilla. Arrastrar mueve la foto, y la rueda o el pellizco la amplían (nunca menos que llenar la casilla). Lo que queda fuera se ve en tenue; Esc o un clic fuera para salir.
- **Cambiar fotos de casilla**: al soltar una foto (desde la tira o desde otra casilla) sobre una casilla ocupada, sale un menú para **elegir cada vez** qué hacer:
  - **Intercambiar**: las dos fotos cambian de sitio, aunque estén en pliegos distintos. La tira se reordena sola y no corre nada.
  - **Sustituir y correr**: la nueva entra y la que había vuelve a la tira justo detrás. Los pliegos siguientes sin candado se rehacen en cascada.
  - **Sustituir y sacar**: la nueva entra y la que había sale del álbum.
  
  Sobre una casilla vacía, la foto entra sin preguntar.
- **Herramientas de la rejilla** de un pliego:
  - **Otras composiciones**: ‹ › recorren las siguientes mejores del reparto con las mismas fotos, incluidas las que cruzan el lomo.
  - **Igualar tamaños**: reparte a partes iguales el espacio de una fila o columna.
  - **Ajustar a las fotos**: recoloca las guías para que cada casilla tenga la proporción de su foto (lo mínimo que recortar), sin cambiar la rejilla.
  - **Plantillas de collage**: las rectangulares que no se pisan y se pueden pasar a guías (666 de las 1049), filtradas por número de fotos. Se aplican a una página o al pliego entero y se retocan como cualquier rejilla. El reparto automático también las prueba junto a sus propias composiciones.
- **Candados**:
  - **De pliego**: la cascada y «Repartir automáticamente» lo saltan. Se pone **solo** al retocar un pliego a mano (guía, encuadre, cambio de foto, otra composición o plantilla) y se quita con un clic.
  - **De foto**: la foto se queda en su pliego y su casilla. El reparto y la cascada colocan las demás alrededor, saltándosela en la tira; si cambia el número de fotos del pliego, su casilla conserva el sitio y la forma lo más parecidos posible.
- **Cascada** con candados: al cambiar el número de fotos de un pliego o la tira, las fotos corren por los pliegos siguientes sin candado.

**Confirmación:** «si» (2026-11-25).

Petición original: «sigue con la fase 2; recuerda que es posible (y habitual) que fotos puedan estar posicionadas entre las 2 hojas del pliego». La fase 2 acordada en la petición anterior incluye las guías que se arrastran, el encuadre a mano, los candados (de pliego y de foto) y la cascada.

### 2. Preguntas y respuestas
- **P1. Fotos entre las dos hojas: ¿cómo las tiene que proponer el reparto automático?** Hoy solo cruza el lomo una foto sola a pliego completo.
  - **R:** mezcladas con otras. El reparto también propone composiciones de todo el pliego con varias fotos, por ejemplo una grande que ocupa la página izquierda y un trozo de la derecha con dos pequeñas al lado. Las elige cuando encajan mejor, y siempre sin caras en la franja del lomo.
- **P2. Cuando retocas un pliego a mano (mueves una guía, reencuadras), ¿se fija solo con el candado?**
  - **R:** sí, solo. Al retocar un pliego a mano (guía, encuadre o cambio de foto) se le pone el candado, que se quita con un clic.
- **P3. ¿Cómo se reencuadra una foto dentro de su casilla?**
  - **R:** en el propio pliego. Doble clic en la casilla para entrar en modo encuadre: arrastrar mueve la foto, y la rueda o el pellizco del trackpad la amplían. La parte que queda fuera se ve en tenue; Esc o un clic fuera para salir.
- **P4. Al arrastrar una foto sobre una casilla ocupada, ¿qué pasa con la que había?**
  - **R:** se intercambian. Las dos fotos cambian de sitio, aunque estén en pliegos distintos. La tira se reordena sola para seguir al álbum y no corre nada en cascada.
- **P5. Además de arrastrar guías, ¿qué otras herramientas para cambiar la rejilla de un pliego?**
  - **R:** todas las propuestas (otras composiciones, guías con imán, igualar tamaños y ajustar a las fotos) y, además, «usar algunas de las plantillas de slideshow para la definición del grid del pliego».
- **P6. ¿Qué plantillas son esas y cómo se usan en el pliego?** Las plantillas del Slideshow son montajes (música, portada, textos), sin rejilla; las rejillas son las de collage (1049, que usan el Collage y el modo Collages del Slideshow). De ellas, 678 son rectángulos que no se pisan; las otras llevan marcos superpuestos, círculos, giros o polígonos, y no encajan con las casillas sin pisarse.
  - **R:** plantillas de collage, también en el reparto. Hay un selector con las rectangulares que no se pisan, filtradas por número de fotos, que se aplican a una página o al pliego entero y se retocan con las guías. Además, el reparto automático las prueba junto a sus propias composiciones. (Comprobado: 666 de las 678 rectangulares se pueden pasar a guías; las otras 12 tienen casillas entrelazadas que no se parten con cortes rectos y se quedan fuera).
- **P4 repetida a petición del usuario**: ahora la respuesta es «preguntar entre las tres opciones al usuario». Al soltar una foto sobre una casilla ocupada sale un menú con Intercambiar, Sustituir y correr, y Sustituir y sacar. Sustituye a la respuesta anterior («se intercambian»).
- **Plan aprobado:** «adelante» (2026-11-25). Las decisiones del plan son mías: casilla mínima de 15 mm, imán a 3 mm, plantilla con el mismo número de fotos y reparto en segundo plano.

### 3. Fuentes analizadas
- El módulo Álbum de la fase 1 (sin commit, sobre `main` v3.29.1), `CollageTemplates` (`templates.json`, 1049 plantillas) y `TemplateView`.
- Recuento de plantillas: 678 rectangulares que no se pisan; 666 se pueden partir con cortes rectos de lado a lado (comprobado con un script y luego en `AlbumTemplates`, con test).

### 4. Decisiones
- **Fotos entre las dos hojas**: el reparto prueba también el pliego entero con hasta 6 fotos (las mismas formas justificadas y plantillas, sobre la zona útil del pliego). Una cara en la franja del lomo cuesta mucho, y un borde de casilla dentro de la franja también (un corte en el pliegue). Página a página tiene una pequeña preferencia cuando empatan. A mano, el lomo de un pliego página a página es una guía más: al moverlo se juntan las dos páginas en una sola composición.
- **Guías**: salen del propio árbol de cortes. Mover una solo cambia las partes de sus dos casillas vecinas; mínimo de 15 mm por casilla. También se mueven los bordes de un bloque que no llena su zona (para dar más o menos blanco). El imán, a 3 mm, pega al lomo, al centro de cada página, a los bordes útiles y a las guías paralelas.
- **Encuadre**: cada casilla guarda `focus` y `zoom` (de 1 a 5). Se hace en el propio pliego, con un monitor de eventos para la rueda y Esc mientras dura. El recorte sale siempre de `visibleRegion`, la misma cuenta del reparto, para que lo que se ve sea lo que se exportará.
- **Candados**: el de pliego se pone solo con cualquier retoque (guía, encuadre, cambio de foto, otra composición, plantilla, igualar, ajustar o fijar una foto). Cambiar el número de fotos del pliego lo quita, porque es pedir que se rehaga, y también sacar una de sus fotos.
- **Cascada con candados**: los pliegos con candado parten el álbum en tramos, y cada foto libre va al tramo que le toca por su sitio en la tira. Entre dos candados se conserva el número de pliegos; el último tramo sigue el del álbum.
- **Fotos fijadas** en un pliego sin candado: ese pliego tiene que llevarlas todas (es una restricción más del reparto). Con el mismo número de fotos conserva la rejilla; con otro, gana la composición donde las fijadas se mueven menos, y recuperan su encuadre.
- **La tira sigue al álbum**: después de cada reparto o cambio de casilla, la tira toma el orden de los pliegos. Así el «sitio en la tira» de cada foto siempre tiene sentido. En la tira no se pueden arrastrar las fotos fijadas ni las de pliegos con candado.
- **Cambiar fotos de casilla**: menú con tres opciones (P4 repetida). «Sustituir y correr» deja la foto de antes en la tira detrás del pliego entero, no justo detrás de la nueva: así los pliegos anteriores no se rehacen. Dentro del mismo pliego se intercambian sin preguntar, y en una casilla vacía la foto entra sin preguntar.
- **Otras composiciones**: lista de las 24 mejores del pliego con sus fotos, sin repetidas (mismo dibujo de casillas). Se calcula al pulsar ‹ o › y se recorre en bucle.
- **Plantillas**: se aplican con el mismo número de fotos que la página o el pliego. En un pliego que ya cruza el lomo solo se ofrece «Pliego entero».
- **Reparto en segundo plano** con un contador de revisiones: con plantillas y pliego entero cuesta más (150 fotos, unos 3 s en depuración). Mientras, «Repartiendo…» en la cabecera y los retoques desactivados.

### 5. Alternativas descartadas
- **Que el reparto solo cruzara el lomo con una foto sola** (como en la fase 1) o **solo a mano**: el usuario quiere composiciones mezcladas.
- **Favorecer siempre cruzar el lomo**: se descartó; se elige solo cuando encaja mejor.
- **Candado solo a mano** o **preguntar antes de rehacer un pliego retocado**: el usuario prefirió el candado automático.
- **Encuadre en una hoja aparte** (como el editor de foco del Collage) o **solo mover, sin zoom**: el usuario prefirió en el propio pliego y con zoom.
- **Una sola acción fija al soltar una foto** (intercambiar): el usuario pidió elegir cada vez entre las tres.
- **Las plantillas del Slideshow**: son montajes sin rejilla. Las de collage con círculos, giros, polígonos o solapes no encajan con casillas que no se pisan, y las de molinillo no se parten con cortes rectos.
- **Dejar la foto de antes justo detrás de la nueva en la tira** al «sustituir y correr»: obligaba a rehacer también los pliegos de antes.

### 6. Pendiente de comprobar
- Comprobado: compila sin avisos y pasan 239 tests (211 de antes y 28 del álbum, 11 de ellos nuevos: plantillas, guías, lomo, imán, igualar y ajustar, zoom, candado de pliego, foto fijada, otras composiciones, varias fotos cruzando el lomo y rapidez). En la app, con las 24 fotos de muestra en una carpeta temporal: un pliego con varias fotos cruzando el lomo, el encuadre ampliado con la foto entera en tenue, otra composición aplicada y los candados en la miniatura, en la tira y en la casilla; todo se guarda y se vuelve a abrir. Preferencias restauradas sin diferencias.
- **No probado a mano** (no se puede automatizar el ratón en las capturas): arrastrar guías y el lomo con el imán y la medida, mover y ampliar con rueda o pellizco, soltar fotos con el menú de tres opciones, el selector de plantillas y la tira con candados. El motor de todo esto tiene tests, pero hay que probarlo con el ratón.
- Los pesos nuevos (lomo, preferencia página a página, foto fijada que se mueve) habrá que revisarlos con álbumes reales.

## 2026-11-26 — Álbum, fase 3: exportación de los pliegos

### 1. La petición tal como se ha entendido
Fase 3 del módulo Álbum: exportar los pliegos listos para el laboratorio.

- **Una imagen por pliego**:
  - JPEG sRGB a calidad máxima, con el perfil sRGB incrustado y los ppp guardados en el fichero.
  - Medida real del pliego abierto más el sangrado, a los ppp del álbum (300 por defecto, hasta 600). Un 30 × 30 a 300 ppp sale de 7157 × 3614 px.
  - Las fotos se leen del original a la resolución que pide cada casilla, con su encuadre y su ampliación, exactamente como se ven en el pliego.
- **A sangre, por casilla**:
  - El menú de la casilla tiene «A sangre»: los lados de la casilla que tocan el margen de seguridad se estiran hasta el corte y el sangrado.
  - Se ve así en el pliego y se exporta así.
  - Las caras se siguen vigilando con el margen de seguridad.
  - El reparto automático no lo propone solo.
- **Aviso de ampliación**:
  - Cada foto tiene unos ppp efectivos: sus píxeles reales dentro de lo que mide impresa.
  - Por debajo de 200 el aviso es **naranja** y por debajo de 150, **rojo**.
  - Se ve en la casilla mientras se maqueta.
  - Al exportar sale la lista de las fotos afectadas, con «Exportar igualmente» o «Volver».
- **Dónde y cómo se llaman**:
  - En la carpeta del álbum, dentro de la carpeta de álbumes de Ajustes, solo con el número: `Álbum/<nombre>/01.jpg`, `02.jpg`… (con tres cifras si hay más de 99 pliegos).
  - Al exportar el álbum entero, los números de la exportación anterior van a la Papelera.
- **Qué se exporta**:
  - El botón principal exporta el álbum entero.
  - «Exportar este pliego» guarda solo el que se ve, con su número, sin tocar los demás.
  - Un pliego en blanco sale como una imagen blanca, para no descuadrar la numeración.
- **Durante la exportación**: la hoja de progreso de siempre, que se puede cancelar. Al acabar, el aviso y el botón para verla en el Finder, como en los demás módulos.

**Confirmación:** «si» (2026-11-26).

Petición original: «sigue con la fase 3». Lo acordado el 2026-11-25:
- una imagen por pliego, en JPEG sRGB a calidad máxima;
- a la medida real del álbum con el sangrado y a los ppp del álbum (300 por defecto, hasta 600);
- un aviso de las fotos que se amplían demasiado;
- los ficheros van a `Álbum/<nombre>` dentro de la sesión.

### 2. Preguntas y respuestas
- **P1. Fotos a sangre.** Hoy todas las fotos quedan dentro del margen de seguridad y el sangrado sale blanco. ¿Las fotos que tocan el margen tienen que poder llegar hasta el corte y el sangrado?
  - **R:** sí, por casilla. El menú de la casilla tiene «A sangre»: los lados que tocan el margen se estiran hasta el sangrado. Al exportar, la foto llena también el sangrado, y las caras se siguen vigilando con el margen de seguridad. El reparto automático no lo propone solo.
- **P2. Umbral del aviso de ampliación.** ¿Por debajo de cuántos ppp efectivos se avisa, y qué se hace?
  - **R:** aviso escalonado. Por debajo de 200 ppp efectivos el aviso es naranja y por debajo de 150, rojo. Se ve en la casilla mientras se maqueta. Al exportar sale la lista de las fotos afectadas, con la opción de exportar igualmente o volver.
- **P3. Nombres de los ficheros y exportaciones anteriores.**
  - **R:** una carpeta con el título del álbum dentro de la carpeta de álbumes definida en Ajustes, y los ficheros con solo el número. Es decir, `Álbum/<nombre>/01.jpg`, `02.jpg`… junto al `.caobaalbum`.
- **P4. Exportar otra vez: ¿qué pasa con los ficheros de la exportación anterior?**
  - **R:** se sustituyen. Antes de exportar, los números anteriores (`01.jpg`, `02.jpg`…) van a la Papelera, para que no quede uno suelto si el álbum tiene ahora menos pliegos.
- **P5. ¿Se exporta siempre el álbum entero o se pueden elegir pliegos?**
  - **R:** todo y, además, este pliego aparte. El botón principal exporta el álbum entero, sustituyendo lo anterior. Un segundo botón, «Exportar este pliego», guarda solo el que se ve, con su número, sin tocar los demás.
- **Plan aprobado:** «dale» (2026-11-26).

### 3. Fuentes analizadas
- El módulo Álbum de las fases 1 y 2 (sin commit, sobre `main` v3.29.1), `ImageWriter`, `ThumbnailProvider.makeThumbnail`, `CGContext.rgba`, `JobRunner`, `JobProgress` y `BatchSummary`.

### 4. Decisiones
- **A sangre** es una marca de la casilla (`bleed`). Se calcula aparte lo que se dibuja (`drawRects`), y las guías, el imán y el reparto siguen con la casilla normal. En un pliego de páginas sueltas, el lado del lomo llega hasta el lomo y no pasa a la otra página. El encuadre se calcula con el rectángulo alargado, así que la foto llena también el sangrado.
- **Lo que se ve es lo que sale**: el pliego en pantalla y la exportación usan los mismos rectángulos y la misma cuenta del encuadre (`visibleRegion`).
- **Ppp efectivos** por el lado más justo, sobre lo que se dibuja (con sangre incluida), y con los píxeles reales de la foto (los de la lista de la carpeta, ya girados).
- **Lectura de las fotos** con `makeThumbnail` a la medida justa: es rápido, aplica la orientación y nunca amplía por encima del original. Se dibuja un pliego cada vez, por la memoria.
- **JPEG a calidad 100** con los ppp en el fichero (DPI y densidad JFIF). La imagen se dibuja en sRGB y el perfil se incrusta con ella (comprobado con `sips`: «sRGB IEC61966-2.1»).
- **Nombres**: solo el número, en la carpeta del álbum (P3). Con tres cifras si hay más de 99 pliegos. Un pliego en blanco sale blanco para no saltar números.
- **Sustituir la exportación anterior** (P4): solo van a la Papelera los `.jpg` que se llaman con un número. El `.caobaalbum` y cualquier otro fichero que haya puesto el usuario se quedan.
- **Exportar este pliego** solo escribe su número y no toca los demás.
- El aviso de ampliación sale antes de exportar con la lista. «Exportar igualmente» sigue adelante.

### 5. Alternativas descartadas
- **Fotos siempre con margen**, sin sangre, o **sangre propuesta por el reparto**: el usuario eligió «a sangre» por casilla y a mano.
- **Un solo umbral de aviso**, o **bloquear la exportación**: el usuario eligió el aviso escalonado, que deja exportar igualmente.
- **«Álbum - pliego 01.jpg» en una subcarpeta `Exportado`**, o **una carpeta nueva con fecha en cada exportación**: el usuario quiere solo el número, en la carpeta del álbum.
- **Preguntar antes de sustituir**, o **regenerar solo los pliegos cambiados**: el usuario eligió sustituir siempre.
- **Elegir pliegos con una lista**: basta con el álbum entero más «Exportar este pliego».
- **Leer el original entero y reducirlo después**: con fotos de 45 Mpx y 12 casillas sería mucho más lento y gastaría mucha más memoria; `makeThumbnail` lee ya reducido.

### 6. Pendiente de comprobar
- Comprobado: compila; pasan los tests (5 nuevos de la fase 3: a sangre en página y pliego, ppp efectivos, lista de avisos, dibujo de un pliego con foto, sangre y blanco, y exportación con nombres, sustitución, un solo pliego, ppp y perfil sRGB). En la app, con las 24 fotos de muestra: exportación real de 6 pliegos de 7157 × 3614 px a 300 ppp con perfil sRGB, una casilla a sangre que llega al corte, y el aviso de 140 ppp en rojo en la casilla y en la miniatura. Preferencias restauradas sin diferencias.
- **No probado a mano**: la hoja con la lista de avisos antes de exportar, el aviso final con la carpeta y cancelar a medias. Hay que probarlo en la app.
- **Rendimiento y memoria a 600 ppp con fotos grandes** (unos 400 MB por pliego): no se ha medido con fotos reales de 45 Mpx.
- **Confirmar con el laboratorio** que acepta el JPEG a calidad 100 con perfil sRGB y la medida con sangrado tal cual.

## 2026-11-26 — Álbum, fase 4: primer y último pliego de una página, y portada

### 1. La petición tal como se ha entendido
Fase 4 del módulo Álbum: primer y último pliego de una sola página, y portada.

- **Primer y último pliego de una página** (si el álbum lo tiene marcado):
  - El primero solo usa la página derecha y el último solo la izquierda; la otra va pegada a la tapa.
  - En el pliego, la mitad que no se usa sale rayada con «Pegada a la tapa» y no admite fotos.
  - El reparto automático, las guías, las plantillas y los cambios de casilla solo trabajan con la página útil, y esos pliegos no pueden cruzar el lomo.
  - Al cambiar la opción, se rehace el reparto.
- **Cómo se exportan**: lo elige el **tipo de álbum** (y se puede cambiar en cada álbum), según el laboratorio:
  - el pliego entero con la mitad en blanco, como los demás;
  - o solo la página útil (la página con su sangrado).
- **Portada** (si el álbum la lleva):
  - Una pieza aparte con sus propias medidas: contraportada, lomo y tapa, más su sangrado o solapa. El margen de seguridad es el del álbum.
  - El lomo está marcado y no deben quedar caras en él.
  - Se maqueta como un pliego más: guías con imán, encuadre, otras composiciones, plantillas, «a sangre» y candado.
  - Sus fotos son libres: se arrastran desde la carpeta o desde la tira, y pueden estar también dentro del álbum. No cuenta para la tira ni para la cascada.
  - Para empezar, propone la primera foto del álbum a sangre en la tapa.
  - En la fila de pliegos va delante del pliego 1, como «Portada».
- **Exportar la portada**:
  - `00.jpg`, en la misma carpeta, a la medida de la portada abierta más su sangrado, con los ppp del álbum.
  - Al exportar el álbum entero se sustituye con los demás.
  - «Exportar este pliego», con la portada delante, exporta solo la portada.
  - El aviso de ampliación también la revisa.
- **Fuera el «Próximamente»** de las dos opciones en Ajustes y en los ajustes del álbum.

**Confirmación:** «si» (2026-11-26).

Petición original: «sigue con la fase 4». Lo acordado el 2026-11-25:
- cada álbum decide si el primer y el último pliego son de una sola página (la otra va pegada a la tapa);
- cada álbum decide si lleva portada, con sus propias medidas en mm (tapas, lomo y sangrado o solapa), y se maqueta como un pliego con el lomo marcado.

Esas opciones ya se guardan desde la fase 1, con el aviso «Próximamente».

### 2. Preguntas y respuestas
- **P1. Primer y último pliego de una página: ¿cómo se exportan?**
  - **R:** se elige en el tipo. El tipo de álbum tiene una opción más para elegir entre exportar el pliego entero con la mitad en blanco o solo la página útil, según el laboratorio.
- **P2. ¿Qué lleva la portada y de dónde salen sus fotos?**
  - **R:** rejilla propia y fotos libres. La portada se maqueta como un pliego más, con guías, encuadre, plantillas y «a sangre». Sus fotos se arrastran desde la carpeta o desde la tira, y pueden estar también dentro del álbum. Para empezar, propone la primera foto del álbum a sangre en la tapa.
- **P3. ¿Cómo se llama el fichero de la portada al exportar?**
  - **R:** `00.jpg`, delante de los pliegos y siguiendo la numeración. Al exportar el álbum entero se sustituye con los demás.
- **Plan aprobado:** «dale» (2026-11-26).

### 3. Fuentes analizadas
- El módulo Álbum de las fases 1 a 3 (sin commit, sobre `main` v3.29.1): `AlbumSpec`, `AlbumSpreadLayout.drawRects`, el planificador de `AlbumAutoLayout`, `AlbumExport` y las vistas del pliego.

### 4. Decisiones
- **El lomo con ancho** entra en `AlbumSpec` (`spineWidthMM`, 0 en los pliegos), en vez de hacer una geometría aparte para la portada. Así la portada reutiliza todo lo de los pliegos: guías, imán, a sangre, encuadre, otras composiciones, plantillas, aviso de ampliación y exportación. Se repasó lo que suponía el lomo en la mitad: imán, guía del lomo, a sangre y medida de exportación.
- **Páginas sueltas en el reparto**: el primer trozo de la tira es el primer pliego (página derecha) y el último trozo del último tramo es el último pliego (página izquierda). Se componen solo con esa página, sin cruzar el lomo, sin cobrar la otra en blanco y con 6 fotos como máximo. Si el último pliego tiene candado, se respeta tal cual.
- **Exportar una página sola**: se dibuja el pliego entero y se recorta la página con su sangrado. «A sangre», por el lado del lomo, llega entonces también al sangrado, para que no quede una tira blanca al cortar.
- **La portada es una pieza más** con el índice -1 (`AlbumExport.coverIndex`) en el modelo, la exportación y los avisos, para no duplicar código. Sus fotos son libres y no tocan la tira.
- **Portada de partida**: la primera foto a sangre en la tapa. Si la portada está vacía y sin candado, coge la primera foto en cuanto la haya.
- **`00.jpg`** (P3): como es un número, al exportar el álbum entero también se sustituye.
- **La barra de exportación** enseña la medida de lo que se ve, y con la portada delante el botón dice «Exportar la portada».

### 5. Alternativas descartadas
- **Exportar siempre el pliego entero** o **siempre solo la página**: depende del laboratorio, así que se elige en el tipo (P1).
- **Una foto en la tapa** o **una foto envolvente** como única portada: el usuario quiere una rejilla propia con fotos libres (P2).
- **`portada.jpg`** o elegir el nombre en el tipo: el usuario eligió `00.jpg` (P3).
- **Una geometría aparte para la portada**: obligaba a duplicar guías, a sangre y exportación. Se prefirió dar ancho al lomo.
- **Que las fotos de la portada salgan de la tira** (y cuenten para la cascada): la portada suele repetir una foto del álbum, y moverla rehacía pliegos sin motivo.

### 6. Pendiente de comprobar
- Comprobado: compila; pasan 247 tests (211 de antes y 36 del álbum, 3 de ellos nuevos: geometría de la portada con lomo ancho, reparto con páginas sueltas con número fijo y libre, y exportación con portada y páginas solas). En la app, con las 24 fotos de muestra y un tipo con páginas sueltas («Solo la página útil») y portada de 31 × 31 cm con lomo de 2 cm: el primer y el último pliego con la otra página rayada, la portada con su lomo y la tapa a sangre, y la exportación real `00.jpg` de 7913 × 4016, `01.jpg` y `07.jpg` de 3614 × 3614 y los demás de 7157 × 3614. Preferencias restauradas sin diferencias.
- **No probado a mano**: soltar fotos en la portada, sus guías y su lomo, y cambiar la opción de páginas sueltas en un álbum ya maquetado.
- **Confirmar con el laboratorio** las medidas de la portada (cómo cuenta la solapa) y si quiere las páginas sueltas enteras o solas.
- **Ajuste tras probarlo (2026-11-26)**: el usuario vio la pantalla de un álbum recién creado «un poco rara, sin las secciones bien definidas». Ahora cada zona va en su bloque con el estilo común (`caobaPanel`) y ocupa todo el alto aunque esté vacía. La fila de pliegos y la tira vacías llevan un texto que explica qué saldrá ahí, y el selector de álbum ya no deja un hueco a su izquierda.
- **Fallo encontrado al probarlo (2026-11-26)**: «para qué valen los botones de + y -… los pulso y no hacen nada». Eran añadir y quitar pliego. Repartían solo desde el pliego que se veía, que era el último y tenía candado, así que no había fotos que mover: el pliego nuevo salía en blanco al final y, al quitar uno, las fotos creaban otro. Arreglo:
  - ahora reparten de nuevo **todo el álbum** con el número nuevo, sin tocar los pliegos con candado;
  - si el último tramo no tiene fotos, los pliegos de más o de menos van al último tramo que sí las tiene;
  - los botones llevan texto: «Añadir pliego» y «Quitar pliego».
  
  Con test (`testChangingTheSpreadCountKeepsItAndTheLocks`).
- **Fallo encontrado al probarlo (2026-11-26)**: en el menú de plantillas solo se veían rectángulos en blanco. En modo oscuro, el gris «secundario» del sistema es casi blanco y las casillas no se distinguían del fondo blanco. Ahora llevan un gris fijo. Lo mismo para el fondo de una casilla vacía del pliego.
- **Fallo encontrado al probarlo (2026-11-26)**: con un álbum ya maquetado, «Ninguna» y luego «Todas» dejaban los primeros pliegos en blanco. Eran dos fallos:
  - «Ninguna» no quitaba el candado de los pliegos que se quedaban sin sus fotos, que seguían con ellas aunque ya no estaban en el álbum;
  - al volver a meter fotos, el reparto empezaba en el primer pliego con fotos y se saltaba los pliegos en blanco de delante.
  
  Arreglo:
  - cada vez que cambia la tira, el pliego que tenga fotos fuera del álbum pierde el candado (y también esas fotos);
  - el reparto empieza también desde los pliegos en blanco sin candado que haya delante.
  
  Comprobado en la app con `--state album.retoggle=1`, un gancho nuevo para capturas que hace «Ninguna» y «Todas».

## 2026-11-26 — Álbum: deshacer los últimos cambios

### 1. La petición tal como se ha entendido
Poder deshacer y rehacer los cambios del álbum abierto.

- **Qué se deshace: todo lo que cambia el álbum**:
  - guías, encuadre y «a sangre»;
  - cambios de foto entre casillas, otras composiciones, plantillas, igualar y ajustar a las fotos;
  - candados de pliego y de foto;
  - fotos que entran o salen, el orden de la tira, el número de fotos de un pliego y añadir o quitar pliegos;
  - «Repartir automáticamente»;
  - los ajustes del álbum y la portada.
- **Cada gesto es un paso**: arrastrar una guía de principio a fin, un encuadre completo (de entrar a salir) o meter una foto con el reparto que provoca. Deshacer vuelve a como estaba justo antes.
- **Cómo**:
  - ⌘Z deshace y ⇧⌘Z rehace (Edición › Deshacer / Rehacer);
  - dos botones ↶ ↷ en la cabecera del álbum, que se apagan cuando no hay nada que deshacer o rehacer y dicen en su ayuda qué deshacen.
- **Cuánto**: hasta 50 pasos atrás por álbum, mientras siga abierto. Al cambiar de álbum o de sesión, o al cerrar CAOBA, se empieza de cero.
- **Lo que no se deshace**:
  - las caras ya analizadas (no cambian el álbum);
  - las exportaciones, que son ficheros;
  - crear, duplicar, renombrar o borrar álbumes.
- Deshacer también se guarda solo, como cualquier otro cambio.

**Confirmación:** «si» (2026-11-26).

Petición original: «posibilidad de deshacer los ultimos cambios» (en el módulo Álbum).

### 2. Preguntas y respuestas
- **P1. ¿Qué cambios se deshacen y cómo?**
  - **R:** todo, con ⌘Z y con botones. Se deshace cualquier cambio del álbum: guías, encuadre, cambios de casilla, candados, plantillas, repartos, fotos que entran o salen y ajustes del álbum. Con ⌘Z y ⇧⌘Z (Edición › Deshacer / Rehacer) y con dos botones ↶ ↷ en la cabecera del álbum.
- **P2. ¿Cuánto historial y hasta cuándo dura?**
  - **R:** 50 pasos, mientras esté abierto. Hasta 50 cambios atrás por álbum mientras siga abierto. Al cambiar de álbum o de sesión, o al cerrar CAOBA, se empieza de cero; lo guardado se queda como está.
- **Plan aprobado:** «si» (2026-11-26).

### 3. Fuentes analizadas
- `AlbumWorkspace` (todas las acciones que cambian el álbum), `SpreadEditorCanvas` y `AlbumView` (sin commit, sobre `main` v3.29.1).

### 4. Decisiones
- **El deshacer de la ventana** (`UndoManager`) en vez de uno propio: así ⌘Z, ⇧⌘Z y Edición › Deshacer funcionan solos y el menú dice qué se deshace. Los botones ↶ ↷ llaman al mismo deshacer y se refrescan con un contador (`undoToken`).
- **Copias del álbum** (tira, pliegos, portada y ajustes) en lugar de deshacer acción por acción: cada acción solo apunta la copia de antes y deshacer vuelve a ella. Es sencillo y vale para todo, repartos incluidos.
- **El paso se apunta en la acción del usuario**, no en el reparto. Así el reparto que provoca va en el mismo paso, aunque acabe después, y el que se lanza tras analizar las caras no cuenta.
- **Las acciones repetidas en menos de un segundo son un solo paso**: teclear una medida o pulsar varias veces el número de fotos no llena el historial.
- **Guía y encuadre ya eran un solo cambio** al soltar o al salir, así que cada uno es un paso.
- **Las caras no se deshacen**, y el análisis de una foto que sale se conserva mientras siga en la carpeta, para no repetirlo al deshacer.
- **Deshacer cancela el reparto en marcha**: ya no corresponde a lo que hay.
- **50 pasos y solo mientras el álbum está abierto** (P2). Al abrir otro álbum o cambiar de carpeta, se borra.

### 5. Alternativas descartadas
- **Solo los retoques a mano** o **solo con el teclado**: el usuario quiere deshacer todo, con ⌘Z y con botones (P1).
- **Guardar el historial con el álbum** o **sin límite de pasos**: el usuario eligió 50 pasos mientras está abierto (P2).
- **Un deshacer propio con su propio ⌘Z**: habría chocado con el de la ventana (casillas de texto, menú Edición).

### 6. Pendiente de comprobar
- Comprobado: compila y pasan los tests. En la app, con las fotos de muestra (`album.alternative=5` y `album.undo=1`): tras deshacer, la tira y los pliegos guardados son idénticos a los de antes del cambio, ↶ se apaga y ↷ se enciende. Preferencias restauradas sin diferencias.
- **No probado a mano**: ⌘Z y ⇧⌘Z desde el teclado y el menú Edición, deshacer una guía y un encuadre, y deshacer durante un reparto.

## 2026-11-26 — Álbum: herramientas de la portada

### 1. La petición tal como se ha entendido
La portada es una sola foto en la tapa y solo se cambia la foto y su encuadre.

- **Se quedan**: soltar una foto en la tapa, encuadrarla con doble clic, «A sangre» y «Quitar de la portada» (en el menú de la casilla).
- **Se quitan en la portada**: «Otras composiciones», «Igualar», «Ajustar a las fotos», «Plantilla…», el candado (no hace falta: la portada no entra en la cascada), las guías y el lomo (no se arrastran) y «Fijar la foto en esta casilla».
- Si una portada ya tiene otra rejilla (de antes de este cambio, con varias casillas o cruzando a la contraportada), sale un botón «Una sola foto en la tapa» que la deja como al principio, con la primera de sus fotos a sangre en la tapa.

**Confirmación:** «si» (2026-11-26). Cambio pequeño: se hace directamente tras confirmar lo entendido, que ya describe qué se toca.

Petición original: «en la portada no me debería permitir las opciones de composición, igualar, ajustar...».

### 2. Preguntas y respuestas
- **P1. ¿Qué herramientas se quedan en la portada?**
  - **R:** solo foto y encuadre. La portada lleva una sola foto en la tapa. Se quitan también «Plantilla…», el candado y mover las guías o el lomo. Se quedan soltar la foto, encuadrarla (doble clic), «A sangre» y «Quitar de la portada».

### 3. Fuentes analizadas
- `AlbumView` (barra de retoques), `SpreadEditorCanvas` (guías y menú de la casilla) y `AlbumWorkspace` (sin commit).

### 4. Decisiones
- En la portada, la barra de retoques se cambia por una con solo «Una sola foto en la tapa» (si hace falta) y una ayuda. Tampoco se dibujan guías que arrastrar, y el menú de la casilla no ofrece fijar la foto. Encuadre, «A sangre» y «Quitar de la portada» se quedan.
- `resetCover` deja la portada como al principio, con la primera de sus fotos o, si no tiene, la primera del álbum. Cuenta como un paso que se puede deshacer.
- Las herramientas siguen igual en los pliegos.

### 5. Alternativas descartadas
- Quitar solo composiciones, igualar y ajustar, o dejar las guías para cruzar a la contraportada: el usuario eligió solo foto y encuadre (P1).

### 6. Pendiente de comprobar
- Comprobado en la app con las fotos de muestra: la portada sin barra de retoques y, con otra rejilla, el botón «Una sola foto en la tapa». Compila. Preferencias restauradas sin diferencias.
- No probado a mano: pulsar «Una sola foto en la tapa» y deshacerlo.

## 2026-11-26 — Álbum: reparto automático o a mano

### 1. La petición tal como se ha entendido
Cada álbum elige si el reparto se hace solo o solo cuando se pide.

- **La casilla «Reparto automático»** va junto al botón «Repartir» y se guarda con cada álbum.
  - Por defecto está **desmarcada** (manual), también en los álbumes que ya existen.
  - Un álbum nuevo se reparte solo la primera vez que se le meten fotos, para tener ya una primera versión.
  - Al marcarla con cambios pendientes, se reparte en ese momento.
- **Marcada**: como hasta ahora, cada cambio vuelve a repartir lo que hace falta.
- **Desmarcada (manual)**: lo maquetado no se mueve hasta pulsar el botón.
  - **Fotos que entran** (una suelta, «Todas» o tras sustituir y correr): quedan en la tira marcadas como «sin colocar» y se pueden soltar en una casilla.
  - **Fotos que salen** (una suelta, «Ninguna» o tras sustituir y sacar): dejan su casilla vacía.
  - **Añadir pliego**: sale en blanco detrás del que se ve. **Quitar pliego**: desaparece y sus fotos quedan «sin colocar».
  - **Número de fotos de un pliego**: se apunta como pedido («5 fotos, pendiente») y se aplica al repartir.
  - **Ordenar la tira** y **cambiar las medidas o las páginas sueltas**: se apuntan para el siguiente reparto.
  - Lo que no cambia a qué pliego va cada foto se aplica al momento, como hasta ahora: intercambiar fotos, guías, encuadre, plantillas, otras composiciones, igualar y ajustar.
  - Mientras haya algo pendiente, el botón lo avisa: «Hay cambios sin repartir».
- **El botón «Repartir»** reparte el álbum entero con el número de pliegos que tenga y respeta:
  - los pliegos con candado;
  - las fotos fijadas;
  - el número de fotos pedido en cada pliego (ahora en todos los pliegos, no solo en el que se cambió).

  El menú del botón añade «Olvidar los números de fotos pedidos», además de «Quitar todos los candados».
- Todo se puede deshacer, también marcar o desmarcar la casilla.

**Confirmación:** «si» (2026-11-26).

Petición original: «lo de repartir automáticamente cuando el álbum ya está creado a lo mejor debería ser pulsando el botón… es decir, tengo el álbum con fotos, añado/quito pliegos y finalmente recalculo. O por lo menos que sea un check para que pueda estar funcionando automático o cuando quiera».

### 2. Preguntas y respuestas
- **P1. ¿Cómo se elige entre automático y a mano?**
  - **R:** una casilla por álbum, en manual por defecto. La casilla «Reparto automático» va junto al botón y se guarda con cada álbum. Un álbum nuevo se reparte solo la primera vez que se le meten fotos y después queda en manual; marcando la casilla, sigue repartiéndose solo.
- **P2. En manual, ¿qué pasa con lo que cambias hasta que pulsas el botón?**
  - **R:** nada se mueve y todo espera. Lo maquetado no se toca hasta pulsar el botón:
    - las fotos nuevas quedan en la tira marcadas como «sin colocar», y se pueden soltar en una casilla;
    - las que se sacan dejan su casilla vacía;
    - un pliego añadido sale en blanco y uno quitado desaparece;
    - el botón avisa «Hay cambios sin repartir» hasta que se pulsa.
- **P3. ¿Qué hace el botón «Repartir» cuando lo pulsas?**
  - **R:** todo, respetando lo del usuario. Reparte el álbum entero con el número de pliegos que tenga, y respeta los pliegos con candado, las fotos fijadas y el número de fotos pedido en cada pliego.
- **Plan aprobado:** «dale» (2026-11-26).

### 3. Fuentes analizadas
- `AlbumWorkspace` (cada acción que reparte), `AlbumAutoLayout.redistribute` / `solveRun` / `Planner` (cortes con número fijo y libre) y `AlbumView` (sin commit).

### 4. Decisiones
- **Dos datos en el álbum**: `autoLayout` (la casilla) y `pendingLayout` (cambios esperando). Los álbumes de antes se abren en manual y sin nada pendiente (P1).
- **«Manual» empieza tras el primer reparto**: un álbum sin pliegos se reparte solo al meterle fotos, para tener la primera versión.
- **En manual cada acción deja el álbum coherente pero sin repartir** (P2): fotos sin colocar en la tira, casillas vacías, pliego en blanco o quitado, número pedido apuntado. Lo que no cambia a qué pliego va cada foto (intercambiar, guías, encuadre, plantillas…) se aplica al momento.
- **El motor respeta ahora las fotos pedidas en todos los pliegos** (P3), no solo en el del cambio. Con número fijo, cada pliego pedido es una restricción más de la programación dinámica. Con número libre se calcula la tabla por número de pliegos y se elige el mejor contando el coste de cada pliego. Si lo pedido es imposible con número fijo, se reparte sin esas restricciones.
- **«Repartir»** ya no olvida los números pedidos (antes sí): eso pasa a «Olvidar los números de fotos pedidos», en su menú.
- **Las fotos sin colocar** no son un dato aparte: son las de la tira que no están en ningún pliego. El reparto ya las coloca porque trabaja sobre la tira.
- El modo y lo pendiente entran en el deshacer.

### 5. Alternativas descartadas
- **Automático por defecto** o **siempre a mano, sin casilla**: el usuario eligió la casilla, desmarcada (P1).
- **Rehacer solo el pliego tocado** o **preguntar tras cada cambio**: el usuario prefirió que todo espere (P2).
- **Repartir solo desde el primer cambio** o **de cero olvidando lo pedido**: el usuario quiere todo el álbum respetando lo suyo (P3).

### 6. Pendiente de comprobar
- Comprobado: compila y pasan los tests (3 nuevos: fotos pedidas en varios pliegos con número fijo y libre; fotos sin colocar y casillas vacías; álbumes de antes en manual). En la app, con las fotos de muestra (`album.manualtest`): en manual, sacar una foto deja su casilla vacía, añadir un pliego lo pone en blanco y sale el aviso; al pulsar «Repartir» se reparte todo, el pliego pedido queda con 2 fotos y el aviso desaparece. Preferencias restauradas sin diferencias.
- **No probado a mano**: soltar una foto sin colocar en una casilla, la casilla marcada con cambios pendientes, y deshacer en manual.
- **Ajuste tras probarlo (2026-11-26)**: «separa esta parte en una sección con marco diferente y que se vea bien» (los controles bajo el pliego). Ahora van en su propio bloque dentro del del pliego, con otro fondo y su borde: navegación, una línea, los retoques y la línea de estado. Al revisarlo apareció otro fallo: la fila de pliegos y la tira eran más altas que su hueco y se montaban sobre el bloque de arriba. Ese hueco pasa a tener 250 pt como mínimo (260 de partida) y se recorta a su sitio.

## 2026-11-26 — Álbum: maquetar un pliego vacío y llevarle fotos

### 1. La petición tal como se ha entendido
Maquetar a mano un pliego vacío, con casillas vacías, y llenarlo de fotos arrastrando.

- **Rejilla de un pliego vacío**:
  - Un pliego sin fotos enseña tantas casillas vacías como fotos pide. Si no pide ninguna, se avisa de que se elija con el número de fotos.
  - Al cambiar el número de fotos de un pliego vacío, se rehace su rejilla vacía con ese número (no queda «pendiente»).
  - Las casillas vacías se cambian como en cualquier pliego: ‹ › (otras composiciones con ese número de casillas, también cruzando el lomo), «Plantilla…» (las de ese número de casillas), guías, «Igualar» y «Ajustar» (que con casillas vacías las deja de 3:2).
  - El pliego queda **con candado**, para que «Repartir» no deshaga la rejilla.
- **Llevar fotos a un pliego** (desde la tira, la carpeta u otro pliego):
  - **Sobre una casilla vacía**: entra ahí.
  - **Sobre una casilla ocupada**: el menú de siempre (intercambiar, sustituir y correr, sustituir y sacar).
  - **Sobre una zona libre del pliego grande, o sobre su miniatura** en la fila de pliegos: va a la primera casilla vacía o, si no hay, el pliego se recompone con una foto más (con su mejor composición), y queda con candado.
  - **Si la foto venía de otro pliego**: allí deja su casilla vacía en manual, o se reparte lo que corra en automático.
  - **Si no estaba en el álbum** (viene de la carpeta): entra en el álbum.
  - En la **portada**, soltarla sobre el pliego o su miniatura la pone en la tapa.

**Confirmación:** «si» (2026-11-26).

Petición original: «en un pliego sin fotos debería poder ajustar la composición, grid, plantilla para tener una previa. Además tengo que poder mover fotos para ahí: en la tira debería poder arrastrar y llevar a ese pliego».

### 2. Preguntas y respuestas
- **P1. ¿Cómo se monta la rejilla de un pliego vacío?**
  - **R:** casillas vacías según el número. El pliego enseña tantas casillas vacías como fotos pide (si no pide ninguna, se elige con el número de fotos). Con ‹ ›, «Plantilla…», las guías, «Igualar» y «Ajustar» se cambian como en cualquier pliego, y luego se sueltan fotos en ellas. Queda con candado para que «Repartir» no lo deshaga.
- **P2. ¿Cómo se llevan fotos de la tira a un pliego?**
  - **R:** sobre una casilla, sobre el pliego o sobre su miniatura.
    - Sobre una casilla vacía, la foto entra ahí; sobre una ocupada, sale el menú de siempre.
    - Sobre una zona libre del pliego grande, o sobre su miniatura en la fila de pliegos, va a la primera casilla vacía o, si no hay, el pliego se recompone con una foto más.
    - Si venía de otro pliego, allí deja su casilla vacía (en manual) o corre el reparto (en automático).
- **Plan aprobado:** «dale» (2026-11-26).

### 3. Fuentes analizadas
- `AlbumAutoLayout` (`ranked`, `redistribute` con los tramos de los candados), `AlbumWorkspace` (`setPhotoCount`, `drop`, `alternatives`, `photoCount`), `SpreadEditorCanvas` y la fila de pliegos (sin commit).

### 4. Decisiones
- **Rejilla vacía** con fotos de relleno en 3:2 y las mismas formas y plantillas del reparto. La de partida es página a página: sin fotos no se sabe dónde caerán las caras, y la primera prueba dejó una cara en el lomo. Las que cruzan siguen en ‹ ›. Se calcula la lista entera antes de elegir: con una sola, salía la mejor aunque cruzara (fallo encontrado al probarlo).
- **El número de fotos en un pliego vacío** hace la rejilla al momento y con candado (P1), sin dejarlo «pendiente».
- **Pliegos con candado y solo casillas vacías**: el reparto los respeta y los deja en su sitio. Antes solo partía el álbum por los pliegos con candado que tenían fotos, así que estos se rehacían o se iban de sitio (fallo encontrado con un test).
- **Plantillas por casillas**, no por fotos, para que un pliego vacío también las tenga.
- **Soltar en el pliego o en su miniatura** (P2): primera casilla vacía o el pliego con una foto más (mejor composición, con las fijadas en su sitio), con candado. La foto se coloca en la tira detrás de las del pliego.
- El número de fotos cuenta las casillas mientras quede alguna vacía.

### 5. Alternativas descartadas
- **Solo con plantilla** o **casillas vacías sin candado**: el usuario eligió casillas según el número, con candado (P1).
- **Soltar solo en casillas** o **sin recomponer**: el usuario quiere poder soltar en el pliego y en su miniatura, recomponiendo si no hay hueco (P2).

### 6. Pendiente de comprobar
- Comprobado: compila y pasan los tests (3 nuevos: rejillas vacías, también de una página y de partida sin cruzar; recomponer con una foto más respetando la fijada; pliego vacío con candado que sobrevive al reparto en su sitio). En la app (`album.emptytest=drop`): pliego vacío con 3 casillas página a página, la foto soltada entra en la primera, y el pliego de donde venía deja su casilla vacía (manual). Preferencias restauradas sin diferencias.
- **No probado a mano**: arrastrar de verdad a una zona libre del pliego y a una miniatura (y el resalte), y recomponer un pliego lleno con una foto más.
- **Fallo encontrado al probarlo (2026-11-26)**: «Otras composiciones», «Ajustar a las fotos» y «Plantilla…» seguían desactivados en un pliego vacío, porque se apagaban cuando el pliego no tenía fotos. Ahora se apagan solo si no tiene casillas. La lista de otras composiciones se recalcula también si cambia el número de casillas.

## 2026-11-26 — Álbum: dividir, fusionar y quitar casillas

### 1. La petición tal como se ha entendido
Organizar las casillas de un pliego como las celdas de una tabla de Word, y que el número de fotos se ajuste solo.

- **Operaciones de casilla**, en el menú de la casilla (clic derecho) y en un menú «Casilla» de la barra de retoques, para la casilla elegida:
  - **Dividir en columnas / en filas**: la casilla se parte en dos y la nueva sale vacía, al lado o debajo. Si ya estaba en una fila (o columna), se añade a ella.
  - **Fusionar con la de la izquierda / derecha / arriba / abajo**: solo con una vecina que comparte todo ese lado. Las dos pasan a ser una sola casilla que ocupa el sitio de ambas.
    - Se queda la foto de la casilla elegida (o la única que haya).
    - Si las dos tenían foto, la otra sale del pliego y sigue en el álbum: «sin colocar» en manual, o corre a los siguientes en automático.
  - **Quitar casilla**: desaparece y su sitio se lo quedan las vecinas. Si tenía foto, pasa lo mismo que al fusionar.
- **El número de fotos se ajusta solo**: tras cada operación, el pliego tiene las casillas que se ven, sin «pendiente», y queda con candado.
- **En manual, cambiar el número de fotos de un pliego con fotos se aplica ya a ese pliego**:
  - Se recompone con ese número de casillas y sus fotos en orden.
  - Si hay más casillas que fotos, las de más quedan vacías. Si hay menos, las fotos que sobran quedan «sin colocar».
  - Los demás pliegos no se tocan y el pliego queda con candado.
  - (En automático sigue como hasta ahora: recoloca y las demás corren).
- Todo se puede deshacer. Las fotos fijadas no se mueven al dividir ni fusionar, y no se pueden quitar ni fusionar perdiendo su foto.
- En la portada no hay operaciones de casilla (es una sola foto en la tapa).

**Confirmación:** «si» (2026-11-26).

Petición original: «tenía un pliego con 8 fotos, muevo una al pliego anterior, cambio el pliego a 7 fotos… de algún modo tengo que poder hacer que desaparezca esa plantilla [casilla], unificarla con otra de las fotos existentes… además, en una casilla debería tener la posibilidad de dividirla, en fila o columna, fusionarla (con la casilla de al lado que cumpla condiciones), similar a como trabajamos con las celdas de una tabla en Word. Al hacer esos pasos el número de fotos del pliego cambia automáticamente. La idea es dar al usuario una forma más ágil de organizar las fotos en los pliegos».

### 2. Preguntas y respuestas
- **P1. ¿Qué operaciones sobre una casilla y dónde?**
  - **R:** en el menú de la casilla y en la barra, para la casilla elegida:
    - «Dividir en columnas» y «Dividir en filas» (sale una casilla vacía al lado);
    - «Fusionar con la de la izquierda / derecha / arriba / abajo» (solo con las vecinas que comparten todo el lado);
    - «Quitar casilla» (su sitio se lo quedan las vecinas).
  
  El usuario mandó además una captura de su caso: el pliego 3 con una casilla vacía arriba a la izquierda (encima de una foto, en la misma columna) y «7 fotos (pendiente)». Con «Fusionar con la de abajo» o «Quitar casilla», la foto de abajo ocuparía toda la columna.
- **P2. Al fusionar dos casillas que tienen foto, ¿qué pasa con la otra foto?**
  - **R:** se queda la foto de la casilla elegida. La otra sale del pliego y queda en la tira «sin colocar» (en manual) o corre a los pliegos siguientes (en automático); sigue en el álbum.
- **P3. En manual, ¿qué hace el número de fotos de un pliego que ya tiene fotos?**
  - **R:** se aplica ya a ese pliego. Se recompone al momento con ese número de casillas y sus fotos en orden: si hay más casillas que fotos, las de más quedan vacías; si hay menos, las fotos que sobran quedan «sin colocar». Los demás pliegos no se tocan y el pliego queda con candado.
- **Plan aprobado:** «dale» (2026-11-26).

### 3. Fuentes analizadas
- El árbol de cortes (`AlbumNode`, `AlbumSpreadLayout` en `AlbumLayout.swift` y `AlbumEditing.swift`), `AlbumAutoLayout.ranked` y `AlbumWorkspace.setPhotoCount` (sin commit). Captura del usuario con el pliego 3 en «7 fotos (pendiente)» y una casilla vacía encima de una foto.

### 4. Decisiones
- **Vecinas que comparten todo el lado = casillas hermanas en el mismo corte**. Es exacto con el árbol de cortes y no necesita medir rectángulos: dos casillas de cortes distintos nunca comparten un lado entero.
- **Dividir añade al corte del mismo sentido** si la casilla ya está en uno (como insertar una columna en una fila de tabla), repartiendo su parte a medias. Si no, crea un corte de dos.
- **Fusionar** se queda con la foto de la elegida (P2), o con la de la vecina si la elegida está vacía (el caso de la captura). Las dos partes se suman.
- **Quitar** simplifica los cortes con un solo hijo, para que el árbol no se llene de cortes vacíos; puede dejar una página en blanco.
- **Las fotos fijadas no se pierden** al fusionar ni al quitar casillas: esas opciones salen apagadas.
- **Tras cada operación el pliego queda con candado y sin número pendiente**: el número de fotos pasa a ser el de casillas.
- **Número de fotos en manual con fotos**: se aplica ya a ese pliego (P3) con `composed` (fotos de relleno para las casillas de más, que luego se vacían).
- La ayuda «Doble clic…» sale de la barra de retoques, que se quedaba corta con el menú «Casilla». Pasa a la ayuda de cada casilla y a la línea de estado.

### 5. Alternativas descartadas
- **Operaciones solo en el menú o solo en la barra**: el usuario quiere las dos (P1).
- **Que la otra foto salga del álbum al fusionar**, o **fusionar solo con una vacía**: el usuario eligió que quede sin colocar (P2).
- **Que el número de fotos siga pendiente en manual** o **que pregunte**: el usuario eligió que se aplique ya (P3).
- **Fusionar por rectángulos** (cualquier vecina que toque todo el lado): con el árbol de cortes no siempre se puede representar sin rehacer la rejilla.

### 6. Pendiente de comprobar
- Comprobado: compila y pasan los tests (5 nuevos: fusionar una vacía, fusionar dos fotos y no poder con una fijada, dividir en un corte del mismo sentido o de otro, quitar hasta dejar la página en blanco y no poder con una fijada, y componer con más o menos casillas que fotos). En la app (`album.celltest`): casilla vacía que cuenta como casilla («6 fotos»), menú «Casilla» encendido, fusionar (la foto de al lado ocupa el hueco y el pliego pasa a 4 fotos con candado) y quitar (de 6 a 5 fotos). Preferencias restauradas sin diferencias.
- **No probado a mano**: los menús con el ratón (clic derecho y barra) y dividir desde la app.

## 2026-11-26 — Álbum: el clic derecho elige la casilla

### 1. La petición tal como se ha entendido
El clic derecho sobre una casilla, además de abrir su menú, la deja elegida, para que el menú «Casilla» de la barra actúe sobre ella. Cambio pequeño y sin dudas: se hace directamente.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `SpreadEditorCanvas` (sin commit).

### 4. Decisiones
- SwiftUI no avisa al abrir un menú contextual, así que un monitor de eventos local mira dónde cae el clic derecho y elige la casilla que hay debajo. Solo en la ventana de ese pliego. El menú se abre igual.

### 5. Alternativas descartadas
- Elegirla desde el propio menú, al construirlo: SwiftUI no garantiza cuándo se construye.

### 6. Pendiente de comprobar
- Compila. No se puede probar con capturas (hace falta el ratón): comprobar en la app que el clic derecho deja la casilla con el borde rojo.

## 2026-11-26 — Álbum: el reparto, a la cabecera

### 1. La petición tal como se ha entendido
«Estos controles [Reparto automático y Repartir] ¿hacen referencia al pliego o son generales del álbum? Si son generales, a lo mejor podían ir arriba». Son del álbum entero, así que se suben a su cabecera. Cambio pequeño de colocación: se hace directamente.

### 2. Preguntas y respuestas
- Ninguna (la pregunta del usuario se contesta: son del álbum).

### 3. Fuentes analizadas
- `AlbumView` (cabecera y barra del pliego) y `AlbumAutoLayout.reason` (sin commit).

### 4. Decisiones
- «Reparto automático» y «Repartir» (con su menú) pasan a la cabecera del álbum, a la derecha. Con cambios pendientes, un punto naranja delante del botón: dentro de la etiqueta de un menú no se veía. El aviso «Hay cambios sin repartir» sigue en la línea de estado del pliego.
- **Fallo visto en la captura del usuario**: «Fotos del mismo momento (en -257 s)». Si las fotos de un pliego no iban en orden de hora (movidas a mano), se restaba la primera de la última. Ahora se mide de la más antigua a la más nueva.

### 5. Alternativas descartadas
- Dejarlos en la barra del pliego: llevaban a pensar que solo afectaban a ese pliego.

### 6. Pendiente de comprobar
- Comprobado con capturas: los dos controles en la cabecera, en una línea, con el punto naranja si hay cambios pendientes. Compila y pasan los tests. Preferencias restauradas sin diferencias.

## 2026-11-26 — Álbum: mover en la tira fotos sin colocar

### 1. La petición tal como se ha entendido
En manual, mover una foto en la tira la mueve también en los pliegos, como si la tira fueran las casillas en fila.

- **Soltar una foto en la tira entre las fotos de un pliego** (delante de una de ellas):
  - la foto entra en ese pliego en ese sitio: ocupa esa casilla y las fotos siguientes del pliego se corren una casilla;
  - la última foto del pliego, que se queda fuera, pasa a «?» (sin colocar), justo detrás en la tira;
  - la rejilla del pliego no cambia.
- **Si la foto venía de otro pliego**, allí deja su casilla vacía. Si viene del mismo pliego, solo cambian de orden sus fotos (nada sale).
- **Si se suelta entre fotos sin colocar**, o fuera de cualquier pliego, solo cambia el orden de la tira, como ahora.
- Las casillas vacías del pliego se aprovechan: si hay alguna, la última foto no sale y se ocupa el hueco.
- Las fotos fijadas no se mueven ni se empujan: se saltan, y en los pliegos con candado tampoco se puede soltar (ya era así en la tira).
- En automático no cambia nada: mover en la tira reparte, como hasta ahora.
- Cuenta como un paso que se puede deshacer, y marca que hay cambios sin repartir si alguna foto queda sin colocar.

**Confirmación:** «si, dale» (2026-11-26). Cambio acotado: se hace directamente tras confirmar lo entendido, que ya dice qué se toca.

Petición original: «he quitado un pliego, me marca fotos con ?, muevo una de esas fotos… tendría que haberla metido en el pliego siguiente y la que queda detrás pasarla ahora a ?». La captura muestra la tira con «? ? [foto del pliego 1] ? [foto del pliego 1]…»: en manual, mover en la tira solo cambia su orden, así que la foto movida sigue sin colocar.

### 2. Preguntas y respuestas
- **P1. ¿Qué debe pasar al mover en la tira una foto sin colocar?**
  - **R:** entra y empuja a la última. La foto entra en ese pliego donde se suelta (ocupa la casilla de la que había ahí y las demás se corren una casilla) y la última foto de ese pliego, que se queda fuera, pasa a «?». La rejilla del pliego no cambia.

### 3. Fuentes analizadas
- `AlbumWorkspace.movePhotos` / `stripChanged` y la tira de `AlbumView` (sin commit). Captura del usuario con «? ? [foto] ? [foto]» tras quitar un pliego y mover una foto.

### 4. Decisiones
- En manual, `movePhotos` con una sola foto prueba primero `moveIntoSpread`. Si la foto de destino está en un pliego sin candado, la foto movida entra en su casilla y las siguientes se corren. Solo se corren las casillas sin foto fijada.
- Si hay casillas vacías en el pliego, se ocupa una (la primera detrás o, si no, cualquiera) y no sale ninguna foto. Si no, sale la última, que se pone en la tira detrás de las fotos de ese pliego.
- La foto movida deja vacía su casilla de origen si venía de otro pliego. Si es del mismo, solo se reordenan.
- El pliego queda con candado y sin número pendiente. Si alguna foto queda sin colocar, se marca que hay cambios sin repartir.
- Si el destino es una foto sin colocar, o está en un pliego con candado, solo se reordena la tira, como antes. En automático, mover en la tira sigue repartiendo.

### 5. Alternativas descartadas
- **Que el pliego crezca con una casilla más** o **mandar la foto al primer hueco del pliego siguiente**: el usuario eligió que entre y empuje a la última (P1).

### 6. Pendiente de comprobar
- Comprobado en la app (`album.striptest=1`): al quitar un pliego, sus 4 fotos quedan «?»; al llevar la primera delante del pliego siguiente, entra en él, sus fotos se corren, la última pasa a «?» detrás del pliego y este queda con candado. Compila. Preferencias restauradas sin diferencias.
- **No probado a mano**: el arrastre real en la tira con el ratón.
- **Fallo encontrado al probarlo (2026-11-26)**: «¿por qué me deja meter una foto con ? en medio de dos del pliego?». El pliego tenía candado, y en ese caso solo se reordenaba la tira, así que la «?» quedaba en medio de sus fotos sin entrar en él. Arreglo:
  - soltar una foto entre las de un pliego la mete en él aunque tenga candado, porque el candado es para que «Repartir» no lo toque, no para los cambios a mano; las fijadas se siguen respetando;
  - si no puede entrar, va en la tira detrás de ese pliego, nunca en medio de sus fotos.
  
  Comprobado con `album.striptest=twice`.

## 2026-11-26 — Álbum: empezar en automático y la tira en el orden en que se eligen las fotos

### 1. La petición tal como se ha entendido
Al crear un álbum y elegir fotos, se ve ya cómo va quedando.

- **Los álbumes nuevos empiezan con «Reparto automático» marcado**. Siguen en automático mientras se eligen fotos y se retoca: los retoques ponen candado al pliego y el reparto lo respeta. Pasan a manual solo si se desmarca la casilla.
- Los álbumes que ya existen se quedan como estén (el «A00» del usuario está en manual; se puede marcar).
- **Las fotos entran en la tira en el orden en que se marcan**: cada una va al final, y en automático los últimos pliegos se rehacen al momento, así el álbum va saliendo según se eligen. «Todas» mete las que faltan al final, por fecha de disparo.
- También en manual, la foto que se marca va al final de la tira, sin colocar.

- **Añadido al confirmar**: en el reparto automático hay que cuidar las proporciones.
  - Una foto vertical nunca va a una casilla horizontal, ni al revés (las casi cuadradas valen para las dos).
  - Un recorte moderado sí vale, por ejemplo una 4:5 en una casilla 2:3, pero centrado en lo principal: las caras o, si no hay, lo más llamativo.

**Confirmación:** «sí» (2026-11-26), con el añadido de las proporciones. Cambio acotado: se hace directamente.

Petición original: «creo que tenemos que cambiar un poco el inicio del álbum: si selecciono solo una foto ya se queda en manual, debería estar en reparto automático. Si voy seleccionando fotos va usando ese orden en la tira, así voy previsualizando ya el resultado final».

### 2. Preguntas y respuestas
- **P1. ¿Cuándo pasa un álbum de automático a manual?**
  - **R:** solo si se desmarca. El álbum sigue en automático mientras se eligen fotos y se retoca (los retoques ponen candado al pliego y el reparto lo respeta), y pasa a manual solo cuando el usuario desmarca la casilla.
- **P2. ¿En qué orden entran las fotos en la tira?**
  - **R:** en el orden en que se marcan. Cada foto que se marca va al final de la tira, así el álbum sigue el orden de elección. «Todas» mete las que faltan al final, por fecha de disparo.
- **Dos peticiones más mientras se hacía (2026-11-26)**, de ejecución directa:
  - «El recálculo automático siempre afecta de la posición en la que estoy hacia adelante». En automático se recalcula desde el pliego que se ve (o desde el del cambio, si es anterior); los de antes no se tocan. «Repartir» y los cambios de medidas siguen repartiendo todo el álbum.
  - «En fotos de la carpeta, el cursor en medio de la foto muestra una lupa que abre previsualización de la foto en grande». Con el ratón encima sale una lupa en el centro de la miniatura que abre el visor de siempre; en el álbum, su casilla es «En el álbum».

### 3. Fuentes analizadas
- `AlbumDocument` (valor de partida de `autoLayout`), `AlbumWorkspace` (`toggle`, `toggleAll`, todos los `redistribute`), `AlbumAutoLayout.cellCost` y `spineCost`, y `PhotoViewerSheet` (sin commit).

### 4. Decisiones
- **Los álbumes nuevos empiezan en automático**; los guardados de antes, sin el dato, se abren en manual. Así el «A00» del usuario no cambia solo.
- **Orden de elección**: cada foto marcada va al final de la tira. «Todas» añade las que faltan al final, por fecha.
- **Recálculo desde la posición actual** (`autoStart`). Además arregla un fallo que salió al probarlo: al elegir fotos una a una, cada foto nueva se repartía solo desde el último pliego (los anteriores no se revisaban) y salían 7 pliegos de una foto. Desde el pliego 1, salen 2 pliegos bien repartidos.
- **Orientación**: cambiar de vertical a apaisada cuesta 25 en el reparto, así que no pasa si hay otra salida. Hay test con verticales 2:3 y 4:5, apaisadas 3:2 y 16:9 y cuadradas, con número de pliegos libre y fijo. Los recortes moderados ya se centraban en las caras o en lo llamativo (`visibleRegion` con el foco).
- **Fotos sin analizar en el lomo**: salió al probarlo (una vertical sola, aún sin caras analizadas, quedó cruzando el lomo con la cara en el pliegue). Ahora, sin análisis, se protege el centro de la foto, salvo en panorámicas. Analizada y sin caras, puede cruzar el lomo, como antes (para que las panorámicas sigan pudiendo).
- **La lupa** usa el visor que ya tenían los demás módulos, con una casilla configurable: en el álbum mete o saca la foto del álbum, no la selección de la lista.

### 5. Alternativas descartadas
- **Pasar a manual al primer retoque** o **al añadir o quitar pliegos**: el usuario eligió solo al desmarcar (P1).
- **Por fecha siempre** o **elegirlo con un selector**: el usuario eligió el orden en que se marcan (P2).
- **Proteger lo más llamativo de las fotos sin caras en el lomo**: impedía que las panorámicas cruzaran el lomo (lo cazó un test).

### 6. Pendiente de comprobar
- Comprobado: compila y pasan los tests (3 nuevos: ninguna foto cambia de orientación; los álbumes nuevos empiezan en automático; una foto sin analizar no deja su centro en el lomo). En la app (`album.pick`): álbum nuevo en automático, una foto ya maquetada y, con 7, dos pliegos en el orden de elección. Preferencias restauradas sin diferencias.
- **No probado a mano**: la lupa con el ratón y el visor desde el álbum.

## 2026-11-26 — Álbum: plantillas repetidas y vertical doblada por el lomo

### 1. La petición tal como se ha entendido
«¿Qué pasa aquí con las plantillas?». En la captura, el menú de plantillas de 1 foto enseña muchas iguales, y el pliego tiene una foto vertical sola centrada sobre el lomo (con el perro en el pliegue). Son dos fallos: se arreglan directamente.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumTemplates.templates(photos:)` y `AlbumAutoLayout.Planner.spineCost` (sin commit).

### 4. Decisiones
- **Plantillas sin repetidas**: se comparan por su forma (cortes y partes redondeadas). Las de collage que solo cambian en la proporción del lienzo son, estiradas al pliego, la misma rejilla. Las de 1 foto pasan de 20 a 1.
- **Una vertical o cuadrada no se dobla por su centro**: si cruza el lomo y el pliegue cae entre el 30 % y el 70 % de su ancho, cuesta como una cara en el lomo. Ahí la foto estaba analizada y sus caras quedaban a los lados, pero lo principal (el perro) no es una cara.
- **Las apaisadas sí pueden cruzar a doble página** si sus caras no caen en el pliegue. Es lo habitual en los álbumes layflat con fotos de grupo; lo cazaron dos tests al aplicar la regla primero a todas.

### 5. Alternativas descartadas
- Aplicar la regla del centro también a las apaisadas: impedía las fotos de grupo a doble página.

### 6. Pendiente de comprobar
- Comprobado: pasan los tests (2 nuevos: la vertical no se dobla por el centro; las plantillas de 1 foto quedan en una y las de 3 siguen siendo varias). En la app, una vertical sola en un álbum nuevo queda en su página. Preferencias restauradas sin diferencias.

## 2026-11-26 — Álbum: más casillas que fotos en automático

### 1. La petición tal como se ha entendido
«Si en el pliego aumento el número de fotos me lo tiene que permitir, dejando las casillas en blanco si no hay más selección de fotos». En automático, pedir más fotos de las que quedan no hacía nada, porque el reparto solo usa las fotos que hay. Fallo de ejecución directa.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumWorkspace.setPhotoCount` y `AlbumAutoLayout.composed` (sin commit).

### 4. Decisiones
- En automático, si se piden más fotos de las que quedan en la tira desde ese pliego (las suyas y las de detrás), el pliego se recompone ya con ese número de casillas y las de más quedan en blanco, con candado; igual que en manual. Si hay fotos de sobra, sigue como antes (reparte desde ese pliego).
- Las casillas en blanco no tocan la franja del lomo: de las mejores composiciones se elige la primera en la que ninguna lo hace, porque no se sabe qué foto irá ahí. Salió al probarlo: con 2 fotos y 3 casillas, la vacía cruzaba el lomo.

### 5. Alternativas descartadas
- Que el número no pudiera pasar de las fotos disponibles: el usuario quiere poder pedir más y dejar casillas en blanco.

### 6. Pendiente de comprobar
- Comprobado: pasan los tests (1 nuevo: casillas vacías fuera del lomo). En la app (`album.count=3` con 2 fotos): dos fotos en una página y la casilla en blanco en la otra. Preferencias restauradas sin diferencias.
- **Fallo encontrado al probarlo (2026-11-26)**: «aumento a más fotos en el pliego y cuando cambio la composición no tiene en cuenta las casillas sin foto». Las otras composiciones se calculaban solo con las fotos del pliego, así que las casillas vacías desaparecían. Ahora, si el pliego tiene casillas vacías, las alternativas tienen el mismo número de casillas (`AlbumAutoLayout.composedOptions`, que también usa `composed`), y primero salen las que no tienen ninguna vacía en el lomo. Con test; comprobado en la app con 2 fotos y 4 casillas.
- **Fallo encontrado al probarlo (2026-11-26)**: «si ahora selecciono una nueva foto de la carpeta debería usar la casilla vacía… y lo que está haciendo es crear un pliego nuevo». El pliego con la casilla vacía tenía candado (por cambiar la composición), y el reparto no toca los pliegos con candado, así que la foto nueva abría otro. Ahora, al marcar una foto, si hay una casilla vacía (primero en el pliego que se ve; si no, en el primero que la tenga), la foto entra ahí y se coloca en la tira detrás de las fotos de ese pliego. Solo si no hay ninguna va al final y se reparte. Comprobado en la app (`album.addone=1`): con 2 fotos y 3 casillas, la tercera foto ocupa la vacía y sigue habiendo un pliego.

## 2026-11-26 — Álbum: reordenar o intercambiar en la tira

### 1. La petición tal como se ha entendido
En la tira hay que distinguir dos gestos: soltar una foto **entre dos fotos** cambia el orden, y soltarla **encima de otra** las intercambia de posición. Petición clara: se hace directamente.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumStrip` (`AlbumView`) y `AlbumWorkspace.movePhotos` (sin commit).

### 4. Decisiones
- Entre cada dos miniaturas (y al principio y al final) hay una franja fina de 10 pt que se ilumina al pasar con una foto; soltar ahí reordena, como antes. La miniatura, al pasar por encima, se marca con un borde, y soltar ahí intercambia.
- Intercambiar (`swapPhotos`) cambia el sitio de las dos en la tira y su casilla en los pliegos, aunque estén en pliegos distintos o tengan candado. Los dos pliegos quedan con candado.
  - Si una estaba sin colocar, ocupa la casilla de la otra, que queda sin colocar: en manual, como cambio pendiente; en automático, se reparte desde ese pliego.
  - Las fotos fijadas no se intercambian.

### 5. Alternativas descartadas
- Un modificador de teclado (⌥ para intercambiar): menos visible que soltar entre o encima.

### 6. Pendiente de comprobar
- Comprobado en el fichero del álbum (`album.swaptest=1`): la 01 y la 05 cambian de casilla (pliego 1 ↔ pliego 2) y de sitio en la tira. Compila. Preferencias restauradas sin diferencias.
- **No probado a mano**: el arrastre real, el resalte de la franja y de la miniatura.
- **Cambio de texto (2026-11-26)**: «Olvidar los números de fotos pedidos», en el menú de «Repartir», no se entendía. Pasa a «Quitar los números de fotos fijados a mano»; el paso de deshacer se llama «Quitar los números fijados a mano».

## 2026-11-26 — Publicar la primera versión de los álbumes

### 1. La petición tal como se ha entendido
«Lanza un commit, push y release con esta primera versión de los álbumes». Petición de publicación directa.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `CHANGELOG.md`, `README.md`, `project.yml` y `CaobaCore.swift` (versión), `Tools/make-release.sh`.

### 4. Decisiones
- Versión **3.30.0** (funcionalidad nueva): `MARKETING_VERSION` y `CaobaCoreInfo.version`, sección en el `CHANGELOG.md` (texto de la release y de las novedades) y el módulo en el `README.md` (lista de 12 módulos y su apartado).
- Commit `8030448` solo a nombre del usuario, sin coautoría; push y `Tools/make-release.sh --publish` con la cuenta personal de gh, y vuelta a la de EDISA.
- Como siempre, se borra la release anterior (3.29.1) y se dejan las etiquetas.

### 5. Alternativas descartadas
- Ninguna.

### 6. Pendiente de comprobar
- Publicado: https://github.com/marcosesperon/caoba/releases/tag/v3.30.0 (DMG de 20 MB, firma ad hoc correcta). Antes, compilado y pasados los 266 tests.
- **La web (`index.html`) no tiene aún el paso del Álbum**: queda para cuando se quiera, con su captura.

## 2026-11-26 — Panel del pliego más compacto

### 1. La petición tal como se ha entendido
Juntar el panel de controles del pliego, que hoy ocupa tres filas, en **una sola fila** para ganar alto para el pliego:
- Izquierda: ‹ Pliego N de M › · número de fotos con sus flechas · añadir y quitar pliego (solo icono).
- Luego, solo con icono y su ayuda al pasar el ratón: candado (abierto o cerrado), ‹ otras composiciones › (con «N/M» pequeño cuando se está recorriendo la lista), igualar, ajustar a las fotos, menú de casilla y plantilla.
- Al final, un icono de estado con el texto de hoy como ayuda: naranja si hay cambios sin repartir; si no, la varita (por qué quedó así), el candado (retocado a mano) o el libro (portada).
- En la portada, la misma fila con la navegación, «Una sola foto en la tapa» (si hace falta) y el icono de estado.
- No cambia nada de lo que hace cada botón.

*Confirmación:* sí, «con tooltips con los textos para ayuda al usuario»: cada icono lleva como ayuda su nombre y lo que hace (p. ej. «Igualar: reparte a partes iguales…»).

### 2. Preguntas y respuestas
- **P1. Ahora el panel ocupa tres filas (navegación, herramientas, estado). ¿Cómo se compacta?** — Una sola fila: navegación a la izquierda, herramientas solo con icono y su ayuda al pasar el ratón; la línea de estado pasa a un icono con su texto como ayuda (o se quita).
- **P2. ¿Qué se hace con la línea de estado?** — Un icono al final de la fila con el texto como ayuda; el aviso de cambios sin repartir sigue en naranja.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Album/AlbumView.swift` (v3.30.0): `navigation`, `tools`, `statusLine`, `coverTools`.

### 4. Decisiones
- Una fila con iconos (`.labelStyle(.iconOnly)`): el texto sigue en el `Label` para VoiceOver.
- La ayuda de cada icono es «Nombre — lo que hace», juntando dos textos ya traducidos con `Text + Text`; solo hacen falta 5 cadenas nuevas (pliego anterior/siguiente, composición anterior/siguiente y la de Plantilla).
- La línea de estado pasa a un icono al final con el mismo texto como ayuda; el de cambios sin repartir va en naranja.
- «Otras composiciones» queda como ‹ icono › y muestra «2/5» mientras se recorren.
- Con la ventana estrecha (1100 px) la fila no cabía y se salía por los lados: `ViewThatFits` la parte en dos filas solo en ese caso.
- En la portada con una sola foto no queda ninguna herramienta, así que se quita el separador que quedaba suelto.

### 5. Alternativas descartadas
- Dos filas fijas (navegación + herramientas y el estado debajo): gana menos alto.
- Una fila con textos cortos y menú «Más»: más ancha y más lógica para poco beneficio.
- Quitar la línea de estado: se perdía el porqué del pliego y la ayuda de la portada.

### 6. Pendiente de comprobar
- Los tooltips a mano (las capturas no los muestran).

## 2026-11-26 — Tooltip propio, rojo y rápido, en el panel del pliego

### 1. La petición tal como se ha entendido
Cambiar el tooltip de macOS por uno propio **solo en los iconos de la fila del pliego** (navegación, fotos, añadir/quitar pliego, candado, composiciones, igualar, ajustar, casilla, plantilla, «Una sola foto en la tapa» y el icono de estado):
- Fondo con el rojo de la app y texto blanco, esquinas redondeadas y una sombra suave.
- Sale a los **0,3 s** de dejar el ratón encima. Si ya había uno a la vista, al pasar al icono de al lado sale enseguida, como en macOS.
- Va encima del botón, sin taparlo, y no se sale de la ventana. Los textos largos se parten en varias líneas.
- Desaparece al sacar el ratón o al pulsar.
- Mismo texto que ahora («Nombre — lo que hace»). VoiceOver sigue leyendo la ayuda.
- El resto de la app sigue con el tooltip normal de macOS.

*Confirmación:* sí. Plan aprobado («dale»).

### 2. Preguntas y respuestas
- **P1. ¿Dónde se usa el tooltip propio?** — Solo en los iconos de la fila del pliego; el resto de la app sigue con el tooltip normal de macOS.
- **P2. ¿Cuánto tarda en salir?** — 0,3 s.

### 3. Fuentes analizadas
- `AlbumView.swift` (la fila del pliego de la petición anterior) y `Views/Shared/Theme.swift` (`caobaPanel` recorta con `clipShape`).

### 4. Decisiones
- Globo propio en `Views/Shared/CaobaTip.swift`, reutilizable: `.caobaTip` en cada botón y `.caobaTipHost` en la zona. Un solo globo por zona, colocado con `anchorPreference`.
- El host va después de `.caobaPanel`, porque el panel recorta y el globo cae fuera.
- Al entrar en un botón con un globo a la vista, el nuevo sale al momento; al salir se deja un margen de 0,15 s para que pasar al vecino no lo reinicie.
- El rojo es `Color.accentColor` (el AccentColor de la app). El nombre va en negrita delante de la explicación.
- El texto se pasa también como `accessibilityHint`, para que VoiceOver lo siga leyendo.
- `ViewThatFits` prepara las dos versiones de la fila (una y dos filas). Para el gancho de captura el globo forzado se guarda por botón y solo sale en el que de verdad se ve.

### 5. Alternativas descartadas
- Bajar `NSInitialToolTipDelay`: afecta a toda la app y no permite cambiar el color.
- `.popover` como tooltip: lleva flecha, roba el foco y es lento de abrir.
- Un globo dentro de cada botón (overlay propio): lo recortaría el panel y no se podría encajar en los bordes.

### 6. Pendiente de comprobar
- Pasar el ratón de verdad: el retraso, el salto de un icono al vecino y si los botones **desactivados** (p. ej. Igualar sin casilla elegida) enseñan su globo.


## 2026-11-26 — Bloque de pliegos y tira a su alto justo

### 1. La petición tal como se ha entendido
«La sección de abajo de pliegos y tira del álbum no tiene sentido que pueda crecer hacia arriba, tienen que ocupar el alto mínimo.» Se quita la barra de arrastre entre el pliego y el bloque de abajo: el bloque de pliegos y tira ocupa siempre su alto justo y todo lo demás es para el pliego. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumView.swift` (`BottomSplit` con `album.bottomHeight`) y `Views/Shared/CollagePreview.swift` (`BottomSplit`, que sigue usando Collage).

### 4. Decisiones
- En el Álbum ya no se usa `BottomSplit`. Se mide el bloque de abajo (`onGeometryChange`) y el de arriba (fotos de la carpeta + pliego) recibe un alto fijo: el que queda (mínimo 300 pt).
- El alto fijo hace falta porque el `HSplitView` no se ajusta solo dentro de un `VStack` y se desbordaba por toda la ventana (visto en la primera captura).
- La preferencia `album.bottomHeight` deja de usarse; no se borra de las preferencias del usuario (no molesta).

### 5. Alternativas descartadas
- Dejar la barra con un máximo igual al alto natural: seguiría siendo una barra que no sirve para nada.

### 6. Pendiente de comprobar
- Ventanas muy bajas: el bloque de arriba no baja de 300 pt.

## 2026-11-26 — Texto en los botones del pliego si hay sitio

### 1. La petición tal como se ha entendido
«En los botones que modificamos antes, que se vea algo de texto si hay espacio en la ventana, que queden solo botones si el tamaño es reducido.» *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumView.swift`: la fila del pliego de esta misma fecha.

### 4. Decisiones
- Cuatro tamaños con `ViewThatFits`, del más ancho al más estrecho: nombres enteros, nombres cortos, solo iconos y dos filas de iconos.
- El tamaño de nombres cortos hace falta porque con los enteros la fila pide unos 1.300 pt. Con la ventana a 1800 pt solo cabían iconos, y ahora caben los cortos. Los enteros salen a partir de unos 2200 pt.
- Los nombres cortos reutilizan textos ya traducidos («Añadir», «Quitar», «Igualar», «Casilla», «Plantilla»). Solo «Ajustar» es nuevo («Fit»).
- El candado y «Una sola foto en la tapa» no tienen nombre corto y van solo con icono en ese tamaño.
- Los ‹ › de composiciones, el número de fotos y el icono de estado son iguales en todos los tamaños.

### 5. Alternativas descartadas
- Solo dos tamaños (con todo el texto o solo iconos): en ventanas normales casi nunca se vería el texto.

### 6. Pendiente de comprobar
- Nada especial; comprobado con capturas a 2200, 1800, 1440 y 1100 pt.

## 2026-11-28 — Fotos a sangre y margen de seguridad para caras

### 1. La petición tal como se ha entendido
Que las fotos de los pliegos puedan ir **a sangre**, como hacen los laboratorios: hasta el filo, sin el marco blanco exterior. El margen de seguridad pasa a ser una zona donde no deben quedar **caras**, en vez de un hueco vacío.

- **Opción del tipo de álbum** (Ajustes › Álbumes y «Ajustes del álbum»): «Fotos hasta el borde (a sangre)» o «Con margen blanco».
  - Los tipos nuevos empiezan a sangre.
  - Los tipos y álbumes que ya existen siguen con margen blanco hasta que se cambie.
- **Cada pliego se puede cambiar**: un botón en la fila del pliego para ponerlo a sangre o con margen, distinto de lo que diga el tipo. Entra en ⌘Z.
- **En un pliego a sangre**:
  - Las casillas que tocan el borde exterior se estiran hasta el filo del sangrado. Las que tocan el lomo llegan hasta su línea (apertura plana).
  - La separación entre fotos no cambia.
  - La opción «A sangre» de cada casilla solo tiene sentido en los pliegos con margen, donde se queda como está.
  - La portada no cambia.
- **Zona sin caras**: en los pliegos a sangre es el margen de seguridad del tipo (sin campo nuevo), por los bordes exteriores. Junto al lomo manda la franja del lomo, como ahora.
  - El reparto automático y las composiciones evitan dejar caras en esa zona.
- **Aviso**: si aun así una cara cae en la zona de corte o en la franja del lomo (por ejemplo al encuadrar a mano), la casilla lleva una etiqueta naranja como la de los ppp («Cara en el corte» / «Cara en el lomo»). Sale también en la lista de avisos antes de exportar.
- **Exportación**: dibuja exactamente lo que se ve (las fotos a sangre llegan al filo de la imagen exportada).

*Confirmación:* sí. Plan aprobado («dale»).

### 2. Preguntas y respuestas
- **Contexto:** el usuario pega dos textos sobre margen de corte, sangrado y seguridad (margen de seguridad de 2–5 mm, hasta 1–2 cm para caras y textos; fotos a sangre extendidas hasta el filo; pliegue central sin caras; guías de corte y de seguridad; 300 ppp).
- **P1. ¿Qué se quiere cambiar a partir de esos textos?** — «Fotos a sangre»: las fotos que tocan el borde exterior llegan solas hasta el filo del sangrado. El margen de seguridad deja de ser un hueco blanco y pasa a ser una zona donde no deben quedar caras: el reparto lo evita y el editor avisa.
- **P2. ¿A sangre siempre, o se elige en el tipo de álbum?** — Es una opción del tipo de álbum, y luego cada pliego se puede cambiar.
- **P3. En un pliego a sangre, ¿qué pasa junto al lomo?** — Las fotos de cada página llegan hasta la línea del lomo (apertura plana). La franja del lomo sigue evitando caras.
- **P4. ¿Qué distancia del corte es la «zona sin caras» en los pliegos a sangre?** — El margen de seguridad que ya tiene el tipo; no hay campo nuevo.
- **P5. ¿Cómo se avisa si una cara cae en la zona de corte o en el lomo?** — Etiqueta naranja en la casilla, como la de los ppp, y en la lista de avisos al exportar.

### 3. Fuentes analizadas
- `AlbumSpec.swift`, `AlbumLayout.swift` (`drawRects`, `bled`, `AlbumSpread`), `AlbumAutoLayout.swift` (`Planner`, `cellCost`, `spineCost`, `whiteSpace`), `AlbumExport.swift`, `AlbumEditing.swift` (guías sobre `pageContent`/`spreadContent`), `AlbumWorkspace.swift`, `AlbumView.swift`, `SpreadEditorCanvas.swift`, `SpreadCanvas.swift` y `AlbumSpecForm.swift` (v3.30.1).

### 4. Decisiones
- **Un solo interruptor en las medidas** (`AlbumSpec.fullBleed`). A sangre, la zona de las casillas pasa a ser la página al corte (`contentInset` = 0). Como todo (guías, igualar, plantillas, encuadre, reparto, exportación) trabaja sobre esa zona, nada de eso ha hecho falta tocarlo.
- **El cambio por pliego** es `AlbumSpread.fullBleed: Bool?` y `spec.forSpread(spread)`, aplicado en los pocos sitios por los que pasan las medidas de un pliego. Si queda igual que el álbum se guarda `nil`.
- **Cambiar un pliego pone candado**: es un retoque a mano. Si se quita el candado, el siguiente reparto lo rehace con lo del álbum (el cambio se pierde, a propósito).
- **Tipos nuevos a sangre; lo de antes, con margen.** Así no cambia ningún álbum que ya exista.
- **Zona sin caras** = margen de seguridad (P4).
  - En el reparto cuesta 8 por cara, igual que una cara en el lomo.
  - Los avisos usan el margen por fuera y la franja del lomo por dentro.
  - Las fotos sin analizar no avisan.
- **El blanco cuesta más a sangre**. En la primera prueba, el pliego 3 salía con las fotos al filo por arriba y por abajo y franjas blancas a los lados, porque el reparto prefería no recortar. Con el blanco a 6 en vez de 1,5 llena la página.
- **La opción «A sangre» por casilla** solo sale en los pliegos con margen; a sangre ya va todo.
- **La portada no cambia**: `coverSpec` no copia `fullBleed`.

### 5. Alternativas descartadas
- Estirar solo las casillas del borde (sin cambiar la zona): las del borde quedaban más grandes que las de dentro y una rejilla igualada dejaba de serlo.
- Un campo aparte «Margen para caras»: descartado en P4.
- Avisar también de las fotos sin analizar, suponiendo el centro como en el lomo: junto al borde casi nunca cae el centro y daría avisos sin sentido.

### 6. Pendiente de comprobar
- Probar a mano el botón «A sangre / Con margen» con ⌘Z, cambiar la opción en «Ajustes del álbum» de un álbum ya hecho y la hoja de avisos con caras. En la prueba, la exportación del pliego 3 salió bien: fotos hasta el filo y sin franja en el lomo.
- Ajustar `bleedWhiteSpaceCost` si con otros juegos de fotos recorta demasiado.
- Al terminar una exportación lanzada con el gancho `album.export`, la app de prueba se quedó con una hoja abierta y no se cerró sola. Hubo que cerrarla a mano; no afecta al uso normal.


## 2026-11-28 — Repartir de nuevo al azar (otra distribución)

### 1. La petición tal como se ha entendido
Una acción **«Otra distribución…»** en el desplegable de «Repartir» de la cabecera del álbum. Abre un diálogo pequeño y, al aceptar, reparte de nuevo con algo de azar para que salga una distribución distinta a la de ahora, pero siempre entre opciones buenas: nada de verticales en casillas apaisadas, caras en el lomo o casillas enanas.

En el diálogo se elige:
- **Qué cambia**:
  - *Cortes y composiciones*: las fotos siguen en el orden de la tira; cambia cuántas van en cada pliego y cómo se colocan.
  - *Solo composiciones*: cada pliego conserva sus fotos y solo cambia cómo se colocan.
  - *También el orden*: además se mezclan las fotos y la tira cambia. Aquí se elige además cuánto se mezclan: *dentro de cada momento* (solo las hechas a la vez, sin un salto de tiempo grande entre ellas) o *todo mezclado*.
- **Desde dónde**: *todo el álbum* o *desde este pliego* hacia adelante.

Reglas:
- Respeta los candados, igual que «Repartir»: lo que tiene candado no se mueve.
- Se aplica al momento y se deshace con ⌘Z. Volver a pedirla da otra distinta.
- El diálogo recuerda lo elegido la última vez.
- Funciona igual con el reparto automático marcado o no. Lo que deja no se mueve hasta el siguiente cambio, como cualquier reparto.

*Confirmación:* sí.

### 2. Preguntas y respuestas
- **Contexto:** «una vez que tengo generado un álbum, con unos pliegos y fotos ya distribuidas, ¿habría forma de tener un modo de repartir de nuevo de forma aleatoria y que nos ofrezca otra distribución?». Hoy «Repartir» es determinista: siempre elige la opción de menor coste.
- **P1. ¿Qué puede cambiar al pedir otra distribución (cortes y composiciones, solo composiciones, también el orden)?** — Que la app pregunte qué modo se quiere: se ofrecen los tres al pedirla.
- **P2. ¿Respeta los candados?** — Sí, igual que «Repartir»: lo que tiene candado no se mueve.
- **P3. ¿Desde dónde: todo el álbum o desde el pliego que se ve?** — Se elige en el diálogo, junto al modo.
- **P4. En el modo que cambia el orden, ¿cuánto se mezclan las fotos (dentro de cada momento o todo)?** — También se pregunta en el diálogo.
- **P5. ¿Cómo se ve el resultado?** — Se aplica al momento y se deshace con ⌘Z; volver a pulsar da otra. El diálogo recuerda lo elegido.

### 3. Fuentes analizadas
- `AlbumAutoLayout.swift` (`redistribute`, `solveRun`, `Planner.segmentCost`, `bestSpread`, `ranked`, `alternatives`, `composedOptions`) y `AlbumWorkspace.swift` (`redistribute(from:)`, `record`) (v3.30.1 con lo de sangre sin publicar).

### 4. Decisiones
- **El azar va dentro del reparto de siempre**, no en un reparto aparte.
  - Cada trozo posible de la tira recibe un ruido que depende de la semilla y de su primera foto, y así cambian los cortes.
  - En cada pliego se elige al azar entre las composiciones que no cuestan más de 1,5 sobre la mejor.
  - Lo malo (vertical en casilla apaisada, caras en el lomo o en el corte, casillas enanas) cuesta 8 o más, así que no entra.
- **Una semilla nueva en cada petición** (`UInt64.random`), y la semilla manda en todo el cálculo. Así una misma petición es coherente y los tests son repetibles.
- **«Solo composiciones»** reutiliza «Otras composiciones» de cada pliego: una al azar entre las 4 mejores que no sea la que tiene.
- **«También el orden»** baraja la tira y luego reparte con variación.
  - Las fotos de pliegos con candado y las fijadas no se mueven de su sitio.
  - Un «momento» son fotos seguidas con menos de 2 minutos entre ellas (`momentGap`).
- **El diálogo recuerda lo elegido** (`@AppStorage`), como se pidió.

### 5. Alternativas descartadas
- Barajar sin más y repartir: saldrían composiciones malas. Con el ruido acotado, el azar solo elige entre buenas.
- Vista previa antes de aplicar: descartada en P5 (se aplica y se deshace con ⌘Z).
- Una semilla fija por álbum que avanza con cada petición: no aporta nada a quien la usa y complica.

### 6. Pendiente de comprobar
- Ver el diálogo a mano: la herramienta de capturas solo toma la ventana principal, no las hojas.
- Si la variación se queda corta (en la prueba, con «Cortes y composiciones», cambiaron 3 de 6 pliegos), se puede subir `segmentNoise` o `layoutTolerance`.


## 2026-11-28 — Editor como el de los laboratorios: sangrado rayado, reglas, líneas de seguridad y fotos libres

### 1. La petición tal como se ha entendido
**Fase 1, solo lo visual del pliego grande del editor:**
- **Sangrado**: la franja de alrededor del pliego, entre el corte y el borde del sangrado, se dibuja con rayas diagonales finas en rojo claro, como en la captura. Hoy es un naranja liso. Las fotos a sangre siguen pintándose encima. En las miniaturas no cambia nada.
- **Reglas en cm**: arriba y a la izquierda del pliego, con marcas cada mm y números cada 2 cm (más espaciados si el pliego se ve pequeño).
  - El 0 está en la línea de corte, así que el sangrado queda en negativo.
  - Un botón con su globo de ayuda («Reglas») las enseña u oculta, y la app lo recuerda.
- **Líneas de seguridad**: en gris discontinuo, con menos opacidad que ahora.
- La franja del lomo y la línea del lomo se quedan como están.

**Fase 2, el pliego libre**: más adelante, con sus propias preguntas.

*Confirmación:* «dale». Con lo poco que había que hacer, se tomó como visto bueno de la petición y del plan a la vez. El plan quedó en: rayas en `SpreadBackground`, gris en `SpreadGuidesOverlay`, `SpreadRulers` nuevo y botón en la fila del pliego.

### 2. Preguntas y respuestas
- **Contexto:** el usuario enseña una captura de un editor de álbumes online de laboratorio y pide:
  - que las franjas alrededor del pliego son el sangrado y se reflejen igual (rayadas en diagonal, en rojo claro);
  - reglas en cm (arriba y a la izquierda) que se puedan ver u ocultar;
  - las líneas de seguridad en otro color y con menos opacidad;
  - en un pliego **sin rejilla**, poder añadir fotos libremente, estirarlas desde cualquier esquina y moverlas a cualquier sitio, incluso fuera del lienzo (esa parte no se ve; solo el borde, para saber dónde está la foto).
- **P1. ¿Todo junto o por fases?** — Dos fases: primero lo visual (sangrado rayado, reglas, líneas de seguridad); después, con sus propias preguntas, el pliego libre.
- **P2. ¿De qué color son las líneas de seguridad?** — Gris (discontinuo, con menos opacidad).
- **P3. ¿Dónde empieza el 0 de las reglas?** — En la línea de corte (el sangrado queda en negativo).

### 3. Fuentes analizadas
- `SpreadCanvas.swift` (`SpreadGeometry`, `SpreadBackground`, `SpreadGuidesOverlay`), `SpreadEditorCanvas.swift`, `Views/Shared/Theme.swift` (`Stripes`) y la fila del pliego en `AlbumView.swift`.

### 4. Decisiones
- **Rayas**: se reutiliza `Stripes`, con separación y grosor configurables (por defecto, igual que antes). Para el sangrado son finas (0,7 pt cada 4 pt) y en rojo claro.
- **Reglas fuera del pliego**: el editor deja una banda de 18 pt y las reglas calculan la misma geometría. Así no hay que tocar nada de lo que se arrastra (guías, encuadre, clic derecho), porque sigue en las coordenadas del pliego.
- **Escalones de marcas y números** según los puntos por mm, para que no se amontonen al ver el pliego pequeño.
- **El botón de las reglas** es un icono que se pone en rojo al estar activadas. La primera versión, un `Toggle` con estilo de botón, salía como una píldora roja rara.
- **Las reglas empiezan activadas.**

### 5. Alternativas descartadas
- Reglas encima del pliego (tapando el borde): taparían justo el sangrado que se quiere ver.
- Números cada cm siempre: con el pliego pequeño se pisan.

### 6. Pendiente de comprobar
- **Fase 2 (pliego libre)**: fotos sin rejilla que se mueven, se estiran desde las esquinas y pueden salirse del lienzo. Queda para su propio análisis.


## 2026-11-28 — Pliego libre (fase 2 del editor como el de los laboratorios)

### 1. La petición tal como se ha entendido
Un **pliego libre**: sin rejilla, con las fotos en marcos sueltos que se mueven y se estiran a mano, como en los editores de los laboratorios.

- **Cómo se activa**: con un botón «Libre» en la fila del pliego. Cada casilla de la rejilla pasa a ser un marco suelto en el mismo sitio, con su foto y su encuadre. Si se elige una composición o una plantilla, el pliego vuelve a tener rejilla. Todo entra en ⌘Z.
- **Libre = con candado**: el reparto automático no lo toca. Si se le quita el candado, el siguiente reparto le vuelve a poner rejilla, como a cualquier pliego.
- **Mover**: se arrastra la foto a cualquier sitio, incluso fuera del pliego.
  - Lo que se sale del borde del sangrado no se ve ni se exporta; queda solo el contorno, para saber dónde está.
  - Arrastrar en un pliego libre **siempre mueve el marco**. Para cambiar fotos entre marcos se suelta una desde la tira o la carpeta encima (pregunta, como ahora) o se usa el menú de la foto. El doble clic sigue siendo para encuadrar.
- **Estirar**: con tiradores en las cuatro esquinas y en los cuatro lados.
  - Por defecto mantiene la proporción del marco.
  - Con Mayús se deforma el marco y la foto se recorta dentro, como en una casilla.
- **Imán**: los bordes y el centro del marco se imantan al corte, al borde del sangrado, al margen de seguridad, al lomo y a los bordes y centros de las otras fotos. Sale una línea que lo indica. Con ⌘ pulsado no se imanta.
- **Solapes**: se permiten. La última foto tocada va encima, y el menú de la foto tiene «Traer al frente» y «Enviar al fondo».
- **Soltar una foto nueva** en un hueco del pliego libre: aparece donde se suelta, a un cuarto de página aproximadamente y con su proporción. Encima de otra foto pregunta qué hacer, como ahora.
- **Lo que sigue igual**: el número de fotos, el aviso de ppp, el de caras en el corte o el lomo, a sangre o con margen y la exportación. Lo que se ve es lo que se exporta.
- **Lo que no aplica** en un pliego libre: igualar, ajustar a las fotos, dividir, fusionar o quitar casilla (en su lugar, «Quitar foto»), ni las guías entre casillas.

*Confirmación:* «dale», con la duda resuelta: arrastrar mueve el marco.

### 2. Preguntas y respuestas
- **Contexto:** «en un pliego que no tiene definido un grid, puedes añadir fotos libremente, estirarlas desde cualquier esquina, moverlas a cualquier posición (incluso saliendo del lienzo, esa parte no se ve, solo el borde para saber dónde está la foto)».
- **P1. ¿Cuándo es libre un pliego?** — Se elige por pliego: un botón «Libre» en la fila del pliego convierte la rejilla en fotos sueltas (cada casilla pasa a ser un marco que se puede mover y estirar). Se vuelve a rejilla eligiendo una composición o una plantilla.
- **P2. Al estirar desde una esquina, ¿qué pasa con la proporción?** — Por defecto la mantiene; con Mayús se deforma el marco (y la foto se recorta dentro).
- **P3. ¿Se pueden solapar las fotos?** — Sí: la última tocada va encima, y el menú de la foto tiene «Traer al frente» y «Enviar al fondo».
- **P4. ¿Se imantan los bordes al mover o estirar?** — Sí, con guías: al corte, al borde del sangrado, al margen de seguridad, al lomo y a los bordes y centros de las otras fotos, con una línea que lo indica; con ⌘ no se imanta.
- **P5. ¿Qué pasa con el reparto automático y al soltar una foto nueva?** — Libre = con candado (el reparto no lo toca). Una foto soltada en un hueco aparece donde se suelta, a un cuarto de página y con su proporción; encima de otra, pregunta como ahora.

### 3. Fuentes analizadas
- `AlbumLayout.swift` (`AlbumSpreadLayout`, `drawRects`, `cellRects`), `AlbumEditing.swift` (guías, `updatingCell`, `changingBlock`, `removing`), `AlbumExport.swift` (`render`), `AlbumWorkspace.swift` (`dropOnSpread`, `setLayout`, `cellAction`), `SpreadEditorCanvas.swift` y `SpreadCanvas.swift`.

### 4. Decisiones
- **Un caso más del enum** (`.free`) en vez de un tipo aparte. Todo lo que recorre casillas (avisos, exportación, candados, intercambios, encuadre) sigue funcionando sin cambios, y los ficheros de antes se leen igual.
- **Los marcos guardan su rectángulo en mm del pliego**, no en fracciones de una zona. Por eso no se estiran al cambiar a sangre o a margen: están donde se pusieron.
- **Recortar lo que se sale**: en pantalla con una máscara del tamaño del sangrado, en la exportación por el propio lienzo, y los contornos encima sin recortar. Se comprobó exportando: la foto medio fuera queda cortada en el filo y la de encima se pinta encima.
- **Arrastrar siempre mueve el marco**: la duda que quedó resuelta al confirmar. Las fotos se cambian soltando desde la tira o la carpeta, o con el menú.
- **La foto movida o estirada pasa al frente** al soltarla («la última tocada va encima», P3). Un clic solo la elige, para no llenar ⌘Z de pasos.
- **Imán**: a 6 puntos de pantalla, para que se comporte igual con cualquier zoom. Con ⌘ no se imanta.
- **Las miniaturas también recortan al sangrado**: en la primera prueba, la foto que salía del pliego se veía fuera de su miniatura.

### 5. Alternativas descartadas
- Un pliego libre como un tipo nuevo de pliego, aparte de la composición: habría que repetir en otro sitio toda la lógica de casillas.
- Fracciones de la página en vez de mm: un marco que se sale del pliego no tiene buena representación en fracciones.
- Pasar al frente con un simple clic: cada clic sería un paso de ⌘Z.

### 6. Pendiente de comprobar
- Probar a mano arrastrar y estirar con el ratón: el imán, Mayús, ⌘, los tiradores pequeños y soltar una foto de la tira en un hueco del pliego libre. Las capturas solo enseñan el resultado.
- El aviso de ppp en un marco muy estirado se calcula igual que en una casilla.

## 2026-11-28 — Elegir «libre» en un pliego nuevo antes de meter fotos

### 1. La petición tal como se ha entendido
«En un nuevo pliego debería poder seleccionar previamente, antes de meter alguna foto, si es libre, porque si no siempre me ajusta las dimensiones de la primera foto que añado.» El botón «Libre» estaba desactivado en los pliegos vacíos. Ahora se puede pasar a libre un pliego vacío y cada foto que entre se queda suelta. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumView.swift` (botón «Libre»), `SpreadEditorCanvas.swift` (aviso del pliego vacío) y `AlbumWorkspace.swift` (`makeFree`, `dropOnSpread`).

### 4. Decisiones
- «Libre» se puede elegir también con el pliego vacío (`.free([])`), y el aviso del pliego vacío trae un botón «Pliego libre». Un pliego libre sin fotos enseña su propio aviso: «suelta aquí fotos…».
- Al pasar a libre se olvida el número de fotos pedido (`manualCount`): era para la rejilla y en un pliego vacío dejaba «pendiente».
- Una foto que entra sin punto (soltada en la miniatura) va al centro de la página con menos fotos. En la primera prueba caía en el centro del pliego, encima del lomo, y salía «Cara en el lomo».

### 5. Alternativas descartadas
- Que «Añadir pliego» pregunte si el pliego nuevo es libre o con rejilla: un paso más cada vez, y con el botón basta.

### 6. Pendiente de comprobar
- Un álbum nuevo sin ningún pliego enseña «Sin fotos en el álbum», sin pliego que pasar a libre. Para empezar libre hay que añadir un pliego (en manual) o meter una foto y pasarlo después.

## 2026-11-28 — Imán a la línea de corte al estirar desde una esquina

### 1. La petición tal como se ha entendido
Al estirar un marco del pliego libre desde la esquina de abajo, el borde de abajo no se pegaba a la línea de corte. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumFree.swift` (`resizingFree`).

### 4. Decisiones
- **La causa**: con la proporción mantenida, desde una esquina mandaba el sentido que más crecía (el ancho, en una foto apaisada que se arrastra en diagonal) y se tiraba el imán del otro sentido. El borde de abajo nunca podía pegarse.
- **El arreglo**: primero se calcula el marco con su proporción, sin imán. Después se mira qué borde que se mueve (de lado o de arriba/abajo) queda más cerca de una línea, y se recalcula haciendo mandar ese sentido para que caiga justo en ella. Sin proporción, cada borde se pega por su cuenta.
- Hay un test nuevo: la esquina de abajo a la derecha se pega al corte de abajo manteniendo 3:2.

### 5. Alternativas descartadas
- Pegar los dos bordes a la vez con proporción: no se puede salvo casualidad. Deformaría la foto, y para eso ya está Mayús.

### 6. Pendiente de comprobar
- Probarlo a mano. Si el imán (6 puntos de pantalla) se queda corto, se sube.


## 2026-11-28 — Álbum nuevo con un pliego en blanco

### 1. La petición tal como se ha entendido
- **Un álbum nuevo nace con pliegos en blanco**:
  - si el tipo no fija número, con **un** pliego en blanco;
  - si lo fija (por ejemplo 10), con **esos** pliegos en blanco.
  
  Así se ven desde el principio y cualquiera se puede pasar a libre antes de meter fotos. El primero y el último de una página, si el tipo los lleva, salen ya con su página pegada a la tapa.
- **El reparto respeta los pliegos libres aunque estén vacíos**: un pliego libre (que lleva candado) no se rehace ni se mueve al elegir fotos. Hoy, un pliego con candado y sin casillas se tomaba como uno más.
- **Elegir una foto en «Fotos de la carpeta» con un pliego libre a la vista** la mete suelta en ese pliego (centro de la página con menos fotos), como al soltarla en su miniatura. Estando en un pliego con rejilla o en la portada, se reparte como siempre.
- Los álbumes que ya existen no cambian.

*Confirmación:* «dale». El cambio es pequeño y se tomó como visto bueno también del plan, que va en el apartado 4.

### 2. Preguntas y respuestas
- **Contexto:** «quizás al crear un álbum nuevo que no tiene un número de pliegos definido, debería nacer siempre con un pliego en blanco». Hoy nace sin pliegos y, para empezar en libre, hay que desmarcar el reparto automático y añadir uno. Además, un pliego libre vacío no cuenta como candado para el reparto (solo cuentan los que tienen casillas), así que el reparto se lo llevaría al elegir fotos.
- **P1. Si el pliego que se ve es libre y se elige una foto en «Fotos de la carpeta», ¿a dónde va?** — A ese pliego libre: entra suelta (centro de la página con menos fotos). El reparto no toca el pliego libre; lo que se elige estando en otro pliego se reparte como siempre.
- **P2. Si el tipo fija el número de pliegos, ¿cómo nace el álbum?** — Con esos pliegos en blanco.

### 3. Fuentes analizadas
- `AlbumWorkspace.swift` (`create`, `toggle`, `dropOnSpread`) y `AlbumAutoLayout.redistribute` (qué pliegos con candado parten el álbum en tramos).

### 4. Decisiones
- **`create`** deja `spec.spreads ?? 1` pliegos en blanco. Con reparto automático, el primer reparto los sustituye (sin número) o los llena (con número), como antes. Los que se hayan pasado a libre se quedan.
- **En `redistribute`**, el candado vale también para un pliego libre vacío (`locked && (cells no vacías || isFree)`). Hay un test nuevo.
- **`toggle`**: con un pliego libre a la vista, la foto nueva va a ese pliego por `dropOnSpread`, que guarda su propio paso para ⌘Z. Sacar una foto de un pliego libre quita su marco sin quitarle el candado; si se lo quitara, el reparto le pondría rejilla.
- **En cascada**: en la prueba, la tercera foto caía justo encima de la primera, en el centro de la misma página, y la tapaba. Ahora se desplaza 12 mm por cada foto que ya tenga esa página.

### 5. Alternativas descartadas
- Que las fotos elegidas vayan siempre al reparto y solo se puedan arrastrar al pliego libre: descartado en P1.

### 6. Pendiente de comprobar
- Probar a mano: álbum nuevo, pasar a libre, elegir fotos, quitarlas, y desmarcar o marcar el reparto automático con el pliego libre.


## 2026-11-28 — Una foto nueva en un pliego libre perdía su proporción

### 1. La petición tal como se ha entendido
Al meter una foto vertical en un pliego libre, el marco salía apaisado (3:2). *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumWorkspace.dropOnSpread` y `refreshPhotoInfo`.

### 4. Decisiones
- **La causa**: el marco se creaba con la proporción del análisis (`doc.info`), y una foto recién elegida aún no lo tiene (se completa justo después). Por eso salía el 3:2 por defecto.
- **El arreglo**: si no hay análisis, la proporción sale del tamaño del fichero según la carpeta (`folderFiles[photo].size`), que es lo mismo que usa luego el análisis.
- **Comprobado** con 8 fotos elegidas en un pliego libre: cada marco tiene la proporción de su foto (0,67, 1,5 y 1,78).

### 5. Alternativas descartadas
- Esperar al análisis para crear el marco: la foto tardaría en aparecer.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-28 — Publicar la versión 3.31.0

### 1. La petición tal como se ha entendido
«ok, commit, push y release», con lo hecho desde la 3.30.1: fotos a sangre, avisos de caras, «Otra distribución», sangrado rayado, reglas, líneas de seguridad en gris, pliego libre, álbum nuevo con pliego en blanco y los arreglos del imán y de la proporción.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `CHANGELOG.md`, `README.md`, `project.yml`, `CaobaCore.swift` y `Tools/make-release.sh`.

### 4. Decisiones
- **Versión 3.31.0**, una menor: son funciones nuevas, no solo arreglos.
- **CHANGELOG**, con cuatro puntos: a sangre, pliego libre, «Otra distribución» y editor. Es también el texto de la release y del aviso de novedades.
- **README**: la sección del Álbum se pone al día.
- **Publicación**: con la cuenta personal de `gh` y volviendo luego a la de EDISA. Se borra la release anterior y se conservan las etiquetas.

### 5. Alternativas descartadas
- Una 3.30.2: no reflejaría que hay funciones nuevas.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-28 — El sangrado rayado, por encima de las fotos

### 1. La petición tal como se ha entendido
«Las franjas del sangrado se deberían ver por encima de las fotos»: en los pliegos a sangre, las fotos tapaban el rayado y no se veía qué se pierde al cortar. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `SpreadCanvas.swift` (`SpreadBackground`, `SpreadGuidesOverlay`).

### 4. Decisiones
- El rayado se dibuja también en la capa de guías, encima de las fotos. Se recorta a la franja (todo el sangrado menos el corte) con `BleedBand`, rellena par-impar, y con algo de color de fondo (12 %) para que la foto se vea a través.
- Solo en el pliego grande del editor, donde van las guías; en las miniaturas y en la exportación no.

### 5. Alternativas descartadas
- Dibujar las fotos solo hasta el corte en el editor: se perdería ver cuánto sangrado lleva cada foto.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-28 — Publicar la versión 3.31.1

### 1. La petición tal como se ha entendido
«ok, commit, push y release» con el sangrado rayado por encima de las fotos.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `CHANGELOG.md`, `project.yml` y `CaobaCore.swift`.

### 4. Decisiones
- Versión 3.31.1 (un retoque visual), con su punto en el CHANGELOG. Se publica con la cuenta personal de `gh`, se vuelve luego a la de EDISA y se borra la release anterior (las etiquetas se quedan).

### 5. Alternativas descartadas
- Ninguna.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-28 — Mover columnas o filas enteras de la rejilla

### 1. La petición tal como se ha entendido
Poder mover **columnas o filas enteras** de la rejilla de un pliego, con sus fotos y sus guías.
- **Qué es una columna o una fila**: la parte de la rejilla donde está la casilla, dentro del corte (vertical u horizontal) más cercano que la contiene. Si una columna tiene dos fotos apiladas, se mueve la columna entera con las dos.
- **Menú de la casilla** (clic derecho y menú «Casilla»): «Mover columna a la izquierda / a la derecha» y «Mover fila arriba / abajo», un paso cada vez. Se desactivan si no hay hacia dónde.
- **Arrastrar una foto con ⌥ pulsado sobre otra** del mismo pliego intercambia sus columnas enteras si son vecinas en el mismo corte de columnas; si no, sus filas. Si están en páginas distintas de un pliego página a página, intercambia las dos páginas enteras. Sin ⌥, arrastrar sigue intercambiando solo las fotos.
- **Cada columna o fila conserva su ancho o su alto**: las guías se mueven con ella.
- **Página a página**: las columnas no pasan de una página a otra (solo con ⌥, cambiando las páginas enteras). En un pliego que cruza el lomo, se mueven por todo el pliego.
- Es un retoque a mano: el pliego coge candado y todo se deshace con ⌘Z. Las fotos fijadas van con su casilla. En un pliego libre o en la portada no aplica.
- **Rejillas en «Plantilla…»**: arriba del selector, un apartado «Rejillas» con todas las rejillas sencillas para ese número de fotos.
  - De columnas: cada columna con 1, 2 o 3 fotos apiladas, hasta 6 columnas, del mismo ancho.
  - De filas: lo mismo girado.
  
  Para 5 fotos, por ejemplo, salen 2+1+1+1, 1+2+1+1, 1+1+2+1… Debajo, las plantillas de collage como ahora. Se aplican igual: a una página o al pliego entero.

*Confirmación:* «vamos». El cambio está acotado y se tomó como visto bueno también del plan, que va en el apartado 4.

### 2. Preguntas y respuestas
- **Contexto:** en un pliego con una columna vertical a la izquierda, una columna con dos horizontales apiladas y dos verticales, el usuario quiere llevar la primera columna detrás de la de las horizontales. Hoy solo se consigue con una plantilla y varios intercambios de foto, o pasando el pliego a libre. Pide plantearlo como cambio.
- **P1. ¿Cómo se mueve una columna o fila?** — Con las dos formas: en el menú de la casilla, «Mover columna ← / →» y «Mover fila ↑ / ↓», un paso cada vez; y arrastrando una foto con ⌥ sobre otra, para intercambiar sus columnas (o filas) enteras de golpe.
- **P2. Página a página, ¿una columna puede pasar a la otra página?** — Solo dentro de su página. Para cambiar entre páginas, «⌥ arrastrar» sobre una foto de la otra página intercambia las dos páginas enteras.
- **P3. (Al señalar el usuario que no hay plantillas de 5 con esa distribución.) ¿Se añaden al selector de «Plantilla…» las rejillas sencillas de columnas y filas?** — Sí, en su propio apartado, arriba.

### 3. Fuentes analizadas
- `AlbumEditing.swift` (árbol de cortes, `changingBlock`, fusionar y quitar), `AlbumTemplates.swift`, el menú de la casilla y el selector de plantillas de `AlbumView.swift`, y `SpreadEditorCanvas.handleDrop`.
- Con una prueba aparte se listaron las 22 plantillas de 5 fotos que hay: ninguna es una columna de 2 apiladas más 3 columnas.

### 4. Decisiones
- **«Columna»** es la rama donde está la casilla dentro del corte de columnas más cercano. Así, en una columna de dos fotos apiladas, cualquiera de las dos mueve la columna entera. Si dentro hay un corte del mismo sentido, manda el más cercano. Al moverse, las fracciones se intercambian con las ramas: cada columna conserva su ancho.
- **⌥ + arrastrar** intercambia las ramas en el corte común más cercano de las dos casillas. Es columnas o filas según cómo estén, sin tener que elegir. Si no se puede (pliego libre, foto de otro pliego), se hace lo de siempre.
- **Rejillas**: columnas o filas del mismo tamaño, con partes de 1 a 3 y hasta 6. Es la familia que usa el reparto y basta para 12 fotos (6 × 2 o 4 × 3). Se ajustan luego con las guías y «Ajustar a las fotos».

### 5. Alternativas descartadas
- Arrastrar la columna por su guía: las guías ya sirven para cambiar anchos y se confundirían.
- Añadir a mano plantillas de collage nuevas: siempre faltaría alguna. Las rejillas generadas las cubren todas.

### 6. Pendiente de comprobar
- Probar a mano ⌥ + arrastrar (que macOS dé la tecla al soltar) y el apartado «Rejillas» del selector: la ventana flotante no sale en las capturas.

## 2026-11-28 — Plantillas en un solo apartado, para cualquier número de fotos

### 1. La petición tal como se ha entendido
«Junta las plantillas en un único apartado; que valga para todas las combinaciones de número de fotos que puede tener un pliego.» Al preguntar, el usuario aclara que se refiere a que las rejillas nuevas no sean solo para 5 fotos. *(Hecho directamente.)*

### 2. Preguntas y respuestas
- **P1. ¿Elegir otro número en el selector, que no falte ninguna forma, o las dos cosas?** — «No, me refiero a que el cambio que hicimos no solo fuera para casos de 5 fotos.»

### 3. Fuentes analizadas
- `AlbumTemplates.swift` y el selector de plantillas de `AlbumView.swift`.

### 4. Decisiones
- Las rejillas ya se generaban para cualquier número de fotos (de 1 a 18 con partes de 1 a 3 y hasta 6). El 5 era solo el ejemplo. Un test nuevo lo comprueba de 1 a 12.
- **Un solo apartado**: `AlbumTemplates.all(photos:)` pone primero las rejillas y luego las de collage, quitando las de collage con la misma forma que una rejilla. Un solo título: «Plantillas de N fotos».

### 5. Alternativas descartadas
- Columnas de hasta 4 fotos: para 12 fotos serían más de 1.000 rejillas. Con 3 por columna salen 344, que ya cubren lo que cabe con comodidad.

### 6. Pendiente de comprobar
- Ver a mano el selector con muchas fotos (12): 344 rejillas más las de collage en la lista, por si hace falta filtrar.


## 2026-11-28 — Publicar la versión 3.32.0

### 1. La petición tal como se ha entendido
«ok, commit, push y release», con mover columnas y filas enteras y las rejillas en «Plantilla…».

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `CHANGELOG.md`, `README.md`, `project.yml` y `CaobaCore.swift`.

### 4. Decisiones
- Versión 3.32.0, una menor (funciones nuevas), con dos puntos en el CHANGELOG y el README del Álbum al día. Se publica con la cuenta personal de `gh`, se vuelve luego a la de EDISA y se borra la release anterior (las etiquetas se quedan).

### 5. Alternativas descartadas
- Ninguna.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-28 — Separación entre fotos de la rejilla, por álbum y por pliego

### 1. La petición tal como se ha entendido
Poder cambiar la **separación entre las fotos de la rejilla**, que hoy es fija en 4 mm.
- **En el álbum**: un campo «Separación entre fotos» en el tipo de álbum (Ajustes › Álbumes) y en «Ajustes del álbum», de 0 a 10 mm de 0,5 en 0,5. Con 0, las fotos quedan pegadas. Los tipos y álbumes de antes siguen en 4 mm.
- **En cada pliego**: un control en la fila del pliego con el valor en mm. Empieza con el del álbum y se puede cambiar solo para ese pliego. Como «A sangre», es un retoque a mano: pone candado y se deshace con ⌘Z. Si vuelve al valor del álbum, se olvida el cambio.
- **Qué cambia**: solo el hueco entre casillas. Las casillas se reparten la zona igual que ahora: las de borde no se mueven del margen o del corte y las guías siguen donde estaban en proporción. La exportación sale exactamente como se ve.
- **Lo que no cambia**: el pliego libre (cada marco está donde se pone) y la portada.

*Confirmación:* «dale». El cambio está acotado y se tomó como visto bueno también del plan, que va en el apartado 4.

### 2. Preguntas y respuestas
- **Contexto:** «¿habría posibilidad de poder reducir (por álbum o pliego) el margen entre fotos de la rejilla?». Hoy la separación es fija: `AlbumSpec.gapMM` = 4 mm.
- **P1. ¿Dónde se elige?** — En el álbum (el tipo y «Ajustes del álbum»; los de antes siguen en 4 mm) y, además, en cada pliego desde su fila, como «A sangre».
- **P2. ¿Qué valores?** — De 0 a 10 mm, de 0,5 en 0,5 (0 = fotos pegadas). En el pliego, un control pequeño con el valor en mm.

### 3. Fuentes analizadas
- Los usos de `AlbumSpec.gapMM` (antes una constante): `AlbumLayout.swift` (`AlbumBlock.cellRects`), `AlbumEditing.swift` (guías y mover guía) y `AlbumAutoLayout.swift` (`candidates`, `naturalArea`, `build` y los costes).

### 4. Decisiones
- **La constante pasa a ser un valor de las medidas** (`gapMM`), con el cambio por pliego por el mismo camino que «a sangre» (`forSpread`). Así llega igual al editor, a las miniaturas, al reparto y a la exportación.
- **Cambiar la separación no recoloca**: la rejilla guarda fracciones y solo cambia el hueco. Por eso, al cambiarla en «Ajustes del álbum», no se rehace el reparto.
- **En el pliego** es un `Stepper` con el valor (de 0,5 en 0,5), desactivado en el pliego libre o con una sola foto. Pone candado, como «A sangre».
- **Comprobado** con un test (separación del álbum, del pliego, a 0 y lectura de lo de antes) y con una captura del pliego 4 a 0 mm: las fotos quedan pegadas y las de borde, en su sitio.

### 5. Alternativas descartadas
- Un menú con unos pocos valores: descartado en P2.

### 6. Pendiente de comprobar
- Probar a mano el control del pliego y el campo del tipo o del álbum.


## 2026-11-28 — Que las flechas no se muevan al cambiar el número

### 1. La petición tal como se ha entendido
Al subir o bajar la separación, el número cambia de largo («0 mm», «9,5 mm») y las flechas del control se mueven: no se puede ir pulsando sin mover el ratón. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- La fila del pliego de `AlbumView.swift` y el formulario `AlbumSpecForm.swift`.

### 4. Decisiones
- Nuevo `View.fixedWidth(like:)` (en `Theme.swift`): el texto ocupa siempre lo que ocuparía el más largo («9,5 mm» o «12 fotos»), alineado a la derecha, con dígitos de ancho fijo.
- Se aplica a la separación del pliego, a la del formulario y también al número de fotos del pliego, que tenía el mismo problema (de «9 fotos» a «10 fotos»).

### 5. Alternativas descartadas
- Un ancho fijo en puntos: con otro idioma o tamaño de letra podría quedarse corto.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-28 — Plantillas ordenadas por cómo encajan con las fotos

### 1. La petición tal como se ha entendido
«En el listado de plantillas para el pliego, ordenar primero las que coinciden con las mismas proporciones de las fotos incluidas (verticales y horizontales).» *(Hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumTemplates.swift`, `AlbumWorkspace.apply(_:to:inSpread:)` (en qué orden pone las fotos) y el selector de `AlbumView.swift`.

### 4. Decisiones
- **Se puntúa con las fotos en su orden**, porque así las coloca una plantilla al aplicarla.
  - Primero cuenta cuántas quedan en una casilla de otra orientación: vertical en apaisada o al revés, con los mismos umbrales que el reparto (menos de 0,9 o más de 1,1).
  - Si empatan, la suma de diferencias de proporción.
  - Si siguen empatadas, el orden de antes.
- **Las casillas vacías** no cuentan. Sin datos de ninguna foto, la lista no cambia.
- **La proporción** sale del análisis o, si falta, del fichero (como en el pliego libre).

### 5. Alternativas descartadas
- Probar todas las formas de colocar las fotos en cada plantilla: la plantilla las pone en orden; para cambiarlas está arrastrar, o ⌥ para columnas enteras.

### 6. Pendiente de comprobar
- Ver a mano el selector con el pliego de la captura: tendrían que salir primero las de una columna con dos apaisadas.

## 2026-11-28 — Publicar la versión 3.33.0

### 1. La petición tal como se ha entendido
«ok, commit, push y release», con la separación entre fotos, las flechas quietas y el orden de las plantillas.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `CHANGELOG.md`, `README.md`, `project.yml` y `CaobaCore.swift`.

### 4. Decisiones
- Versión 3.33.0, una menor (funciones nuevas), con tres puntos en el CHANGELOG y la separación en la lista de medidas del README. Se publica con la cuenta personal de `gh`, se vuelve luego a la de EDISA y se borra la release anterior (las etiquetas se quedan).

### 5. Alternativas descartadas
- Ninguna.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-28 — Reparto que mantiene las proporciones de las fotos

### 1. La petición tal como se ha entendido
Una opción **«Mantener las proporciones de las fotos»** para el reparto automático.
- **Dónde**: en el tipo de álbum y en «Ajustes del álbum» (desmarcada en los de antes), y en cada pliego desde su fila, como «A sangre». Cambiarla en el álbum vuelve a repartir los pliegos sin candado; cambiarla en un pliego lo recompone a él solo y le pone candado.
- **Sin la opción**: todo como hasta ahora.
- **Con la opción**: el reparto busca que cada casilla tenga una proporción «de copia» para su foto, en este orden: 2:3, 3:4, 4:5, 5:7 y 1:1 (en apaisado, las mismas giradas: 3:2, 4:3…).
  - Cada foto empieza por la más cercana a la suya: una 2:3 por 2:3; una 16:9, que no está en la lista, también por 3:2. Después sigue por la lista.
  - La orientación no cambia nunca.
  - Se intenta en la mayoría de fotos del pliego. Para eso, entre las composiciones posibles, se prefieren las que lo permiten, y las guías se colocan para que esas casillas queden justo en su proporción.
  - Cuando ya no se puede con todas, las que quedan se adaptan moviendo los ejes de la rejilla y se recortan, como ahora.
  - El pliego queda lleno, sin huecos blancos.
- **En el ejemplo** (4 fotos, 20 × 20): sale una vertical a la izquierda, otra cruzando el lomo y, a la derecha, una columna con las dos apaisadas en 3:2, en vez de dos columnas verticales con dos apaisadas grandes recortadas.
- **Lo que sigue igual**: el resto de reglas del reparto (caras, lomo, tamaño mínimo, momentos) y los candados.

*Confirmación:* «si». Plan aprobado («dale»).

### 2. Preguntas y respuestas
- **Contexto:** «en el álbum vamos a poder marcar una opción para intentar mantener las proporciones de la foto (o sus equivalentes) lo máximo posible». Sin la opción, el reparto funciona como hasta ahora. Con ella, una foto 2:3 se intenta poner en una casilla 2:3; si no, en 4:5 o 5:7. Una 16:9 pasaría a 2:3 (en apaisado, 3:2); si no entra, a 4:5, etc. Se busca en la mayoría de fotos de la rejilla, y cuando ya no se puede es cuando se mueven los ejes de la rejilla para recortar las fotos restantes. El usuario enseña dos capturas de un pliego de 4 fotos: el reparto de ahora (dos columnas verticales y, a la derecha, dos apaisadas grandes recortadas) y el buscado (una vertical a la izquierda, otra cruzando el lomo y, a la derecha, una columna de dos apaisadas en 3:2).
- **P1. ¿Qué proporciones «de copia» puede tener una casilla, y en qué orden?** — 2:3 → 3:4 → 4:5 → 5:7 → 1:1 (en apaisado, las mismas giradas). Cada foto empieza por la más cercana a la suya (una 2:3 por 2:3; una 16:9 también por 2:3) y sigue por la lista; el cuadrado, el último.
- **P2. ¿Dónde se marca?** — En el tipo y en «Ajustes del álbum», y también en cada pliego.

### 3. Fuentes analizadas
- `AlbumAutoLayout.swift` (`candidates`, `Planner.pages`, `ranked`, `cellCost`), `AlbumEditing.swift` (`fittedToPhotos`, galería justificada) y `AlbumLayout.swift` (`cellRects` con fracciones y huecos).

### 4. Decisiones
- **Una sola casilla se adapta por composición.** Con todas las demás fijas en su proporción, el sistema tiene solución exacta: cada trozo se resume en «ancho = p · alto + q», incluidos los huecos, y la casilla libre se lleva lo que sobra. Se prueba cada casilla como la libre y el reparto elige con sus costes de siempre más el de la lista.
- **Se ajusta cada composición candidata, no solo la ganadora.** Así gana la que mejor encaja con las proporciones (en el ejemplo, una columna de dos apaisadas en 3:2) en vez de forzar después una rejilla que no las admite.
- **El pliego queda lleno**: las variantes ocupan toda la zona, sin el blanco de las composiciones naturales.
- **Por pliego**, el botón recompone ese pliego con `alternatives` y la opción cambiada. Si el pliego tiene casillas vacías, se queda la rejilla.
- **Tests**: la lista (16:9 → 3:2), el cálculo con el hueco, y el caso del usuario (20 × 20, dos verticales y dos apaisadas) con al menos 3 casillas exactas, el pliego lleno y sin cambios de orientación. Captura de un pliego de 6 fotos antes y después: solo una foto se recorta para llenar.

### 5. Alternativas descartadas
- Probar para cada foto todas las proporciones de la lista (5 elevado al número de fotos por composición): demasiado lento para el reparto entero. En esta versión las fijas usan la primera de su lista y la libre puede caer en cualquiera (se premia si cae en una de la lista).
- Dejar huecos blancos en vez de recortar una foto: el usuario quiere el pliego lleno.

### 6. Pendiente de comprobar
- Probarlo con más juegos de fotos. Si alguna vez la foto que se adapta queda demasiado recortada, se puede probar también la segunda proporción de la lista para las demás.

- **Proteger lo importante aunque no sean caras** (pedido por el usuario como pendiente, 2026-11-28). Hoy, al recortar, el reparto solo penaliza cortar caras; en fotos sin caras, el encuadre se centra en el punto más llamativo, pero no se penaliza cortar parte de lo importante (una mascota, un objeto, un cartel). Idea: usar también la zona más llamativa de Vision (saliencia por atención) y los animales detectados, y tratarlos como las caras al puntuar los recortes, también para elegir qué foto se adapta con «Mantener las proporciones».

## 2026-11-28 — Soltar una foto entre dos de la tira la mete en ese pliego

### 1. La petición tal como se ha entendido
Al soltar una foto **entre dos fotos de la tira**, la foto entra en el pliego de esas dos y nada más se mueve:
- **El pliego de destino** gana una foto: pasa a tener una más, fijada a mano, con la foto en ese sitio de su orden, y se recompone con su mejor composición.
- **El pliego de origen**, si la foto venía de otro pliego, pierde una: una menos, fijada a mano, y se recompone. Si se queda sin fotos, queda en blanco.
- **Los demás pliegos no se mueven**, también con el reparto automático. Los dos pliegos que cambian se quedan con su número fijado, para que el reparto no lo deshaga.
- **En el límite entre dos pliegos** (entre la última foto de uno y la primera del siguiente), sale un menú: «Al final del pliego N» / «Al principio del pliego N+1».
- **Dentro del mismo pliego**: solo cambia su orden y se recompone.
- **Foto que no estaba colocada** (de la carpeta, o sin colocar con el reparto a mano): solo gana el pliego de destino.
- **Soltar encima de otra foto** sigue intercambiándolas, como ahora.
- Se deshace con ⌘Z. Los pliegos con candado también reciben o ceden la foto, como cuando se suelta en ellos.

*Confirmación:* «si». Plan aprobado («dale»).

### 2. Preguntas y respuestas
- **Contexto:** «al arrastrar una foto entre otras 2 de la tira, no va a desplazar las fotos como ahora… lo que va a hacer es aumentar en 1 las fotos del pliego donde se encuentran esas 2 y añadirla a ese pliego… además resta 1 foto del pliego de donde sale». Hoy, soltar entre dos fotos cambia el orden de la tira y el reparto vuelve a correr las fotos por los pliegos siguientes.
- **P1. Si se suelta justo en el límite entre dos pliegos, ¿a cuál va?** — Se pregunta con un menú: «Al final del pliego N» / «Al principio del pliego N+1».
- **P2. ¿Qué pasa con los demás pliegos y con los dos que cambian?** — Solo cambian esos dos: el que gana (+1) y el que pierde (−1), con su número fijado a mano. Los demás no se mueven, también con el reparto automático. Si el de origen se queda sin fotos, queda en blanco.

### 3. Fuentes analizadas
- `AlbumStrip` de `AlbumView.swift` (huecos y soltar encima), `AlbumWorkspace.swift` (`movePhotos`, `location`, `setPhotoCount`) y `AlbumAutoLayout.composed`.

### 4. Decisiones
- **Un hueco de la tira** es «delante de la foto N». El pliego de destino se saca de la foto de antes y de la de después, sin contar la que se mueve.
- **Los dos pliegos que cambian se recomponen** con `composed`, que respeta las fotos fijadas. Quedan con `manualCount` y candado; el resto del álbum no se reparte. La tira queda con la foto en su sitio nuevo, y como el pliego de destino es contiguo en la tira, el orden sigue cuadrando.
- **El pliego de origen que se queda sin fotos** queda en blanco (`.empty`), sin número fijado.
- **Pliego libre**: no se recompone; solo gana o pierde el marco de la foto (centrado en una página).
- **Comprobado con el gancho**: el pliego 1 pasa de 4 a 5 fotos y el 3 de 6 a 5, los dos con su número y candado, y los demás quedan igual.

### 5. Alternativas descartadas
- Dejar que el reparto automático siga desde ahí: descartado en P2. Movía fotos de pliegos que no se habían tocado.

### 6. Pendiente de comprobar
- Probar a mano el arrastre real en la tira, incluido el menú del límite entre dos pliegos.


## 2026-11-28 — La separación entre fotos también en el lomo

### 1. La petición tal como se ha entendido
En un pliego a sangre compuesto página a página, las fotos de las dos páginas se juntaban en el lomo, sin la separación que hay entre las demás fotos. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumSpec.pageContent` y `AlbumSpreadLayout.bled` (el alargado a sangre).

### 4. Decisiones
- A sangre, la zona de cada página acaba a media separación del lomo. Las casillas «A sangre» de un pliego con margen también se alargan hasta ahí, y no hasta el lomo.
- No se aplica a la portada, cuyo lomo tiene ancho: la foto de la tapa sí llega hasta él. Tampoco al exportar una página sola: el lado del lomo sigue llenando su sangrado.
- Se actualizan los dos tests de antes (la casilla a sangre de 103 a 101 mm, la zona a sangre de 300 a 298 mm) y se añade que entre las dos páginas quedan 4 mm. Comprobado con una captura del lomo.

### 5. Alternativas descartadas
- Dejar la separación entera a un solo lado del lomo: las dos páginas quedarían distintas.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-28 — Publicar la versión 3.34.0

### 1. La petición tal como se ha entendido
«ok, commit, push y release», con mantener las proporciones, soltar en la tira y la separación en el lomo.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `CHANGELOG.md`, `README.md`, `project.yml` y `CaobaCore.swift`.

### 4. Decisiones
- Versión 3.34.0, una menor (funciones nuevas), con tres puntos en el CHANGELOG y la opción en el README del Álbum. Se publica con la cuenta personal de `gh`, se vuelve luego a la de EDISA y se borra la release anterior (las etiquetas se quedan).

### 5. Alternativas descartadas
- Ninguna.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-29 — Mantener las proporciones también al ajustar y con plantillas

### 1. La petición tal como se ha entendido
Con «Mantener las proporciones de las fotos» activa (en el álbum o en ese pliego):
- **«Ajustar a las fotos»** deja cada casilla en la proporción de copia de su foto (2:3, 3:4, 4:5, 5:7 o 1:1, girada si es apaisada) y una sola foto se adapta, recortándose, para llenar la página o el pliego. No cambia la rejilla: mismas columnas, filas y orden; solo se mueven las guías.
- **Al elegir una plantilla**, se aplica y sus medidas se reajustan igual, sin cambiar su forma.
- La foto que se adapta es la que menos pierde, con el mismo criterio que el reparto: que no corte caras ni las meta en el lomo o en el margen, y que su forma caiga lo más arriba posible en la lista.
- Las casillas vacías cuentan como fotos 3:2.
- Si no hay forma de que quepa (alguna casilla quedaría demasiado pequeña), se hace lo de ahora: «Ajustar» con la proporción exacta de cada foto, y la plantilla con sus medidas.
- Con la opción desactivada, todo sigue como ahora.

Confirmado: «si».

### 2. Preguntas y respuestas
- **¿Se aplica «Mantener las proporciones» al aumentar/disminuir fotos, a «Ajustar a las fotos» y al elegir una plantilla?** Se miró en el código: al aumentar/disminuir sí (también en «Otras composiciones» y «Otra distribución»); «Ajustar a las fotos» pone la proporción exacta de cada foto y la plantilla se aplica con sus medidas. Se propone que esas dos también la respeten con la opción activa. Respuesta: «si».
- **¿Qué foto se adapta (recortándose) para llenar?** La que menos pierda, con el mismo criterio que el reparto (caras, lomo, margen y puesto en la lista). Descartadas: la más grande siempre, o la de la casilla seleccionada.
- **¿Qué forma tienen las casillas vacías?** Como si fueran fotos 3:2, igual que al aumentar fotos o en un pliego vacío. Descartadas: que se adapten ellas para llenar, o no ajustar nada si hay alguna vacía.

### 3. Fuentes analizadas
- `AlbumAutoLayout.Planner.printFitted` / `pages` / `ranked`, `AlbumPrintRatios.variants`.
- `AlbumSpreadLayout.fittedToPhotos` (AlbumEditing.swift) y el botón «Ajustar a las fotos» de `AlbumView`.
- `AlbumWorkspace.apply(_:to:inSpread:)`, `setPhotoCount`, `AlbumAutoLayout.composed` / `emptyLayouts`.

### 4. Decisiones
- **Un solo ajuste para los dos casos**: `AlbumAutoLayout.printFitted(_:full:document:spec:)` (un bloque) y `printFitted(_:document:spec:)` (un pliego, cada página por su cuenta). Prueba las variantes de `AlbumPrintRatios.variants`, una por cada casilla que se adapta, y gana la de menor coste.
- **La puntuación es la del reparto**: se saca a `Planner.placementCost` (blanco, recorte, tamaño, caras en el margen y lomo), que ahora usan también `pages` y `ranked`. Así no hay dos criterios. Los tests de siempre siguen igual.
- **Las vacías como 3:2**: fotos de relleno, igual que en `composedOptions`.
- **Límite para la foto que se adapta** (`AlbumPrintRatios.isReasonable`): no puede quedar girada (una vertical en una casilla apaisada o al revés) ni con más de 2,5 veces de diferencia de proporción. Salió al probar la plantilla «1 arriba + 2 abajo» con dos apaisadas y una vertical en un 30 × 30: la de arriba «cabía», pero como una tira de 38:1, más de 10 mm de alto y muy por encima del mínimo de casilla. Con el límite, la plantilla se queda tal cual. Con «1 a la izquierda + 2 a la derecha» se ajusta: las dos apaisadas en 3:2 exacto y la vertical se adapta a 0,91. Comprobado con captura y con el JSON guardado.
- **En la app**: `AlbumWorkspace.fitToPhotos(forSpread:)` para el botón (si no cabe, `fittedToPhotos` de siempre) y `apply` reajusta el bloque de la plantilla. El texto de ayuda del botón cambia con la opción y tiene su traducción al inglés. Para capturas, los ganchos `album.template=N` y `album.fit=1`.

### 5. Alternativas descartadas
- **Aceptar el ajuste solo si puntúa mejor que el bloque tal cual**: la puntuación castiga el recorte de la que se adapta y descartaba casi siempre ajustes razonables, como dos verticales en columnas.
- **Subir el mínimo de casilla** para quitar las tiras: no distingue una tira de una casilla pequeña pero bien proporcionada.
- **Ajustar el pliego entero al aplicar una plantilla en una página**: tocaría la otra página, que no se ha elegido.

### 6. Pendiente de comprobar
- Probar a mano el botón «Ajustar a las fotos» y el selector de plantillas. Con capturas solo se ha visto la plantilla aplicada por el gancho.
- Con este límite, en pliegos con mezcla de orientaciones muchas plantillas se quedan tal cual. Si se ve que pasa demasiado, se puede subir el 2,5.

## 2026-11-29 — Unificar «Fotos de la carpeta» y la «Tira del álbum» (análisis)

### 1. La petición tal como se ha entendido
Juntar «Fotos de la carpeta» y la «Tira del álbum» en el panel de la izquierda:
- **Una sola lista** con todas las fotos de la carpeta en un orden. Las del álbum van marcadas y su orden es el del álbum (el que usa el reparto). Las que no están se ven atenuadas en su sitio; al marcarlas, entran en el álbum justo ahí.
- **Orden**: por nombre de fichero al crear el álbum. Un menú «Ordenar por nombre / por fecha de disparo» reordena toda la lista y reparte de nuevo; las fotos de pliegos con candado no se mueven.
- **Pulsar**: el círculo de la esquina mete o saca la foto. Pulsar en la foto, si está en el álbum, selecciona su pliego; si no está, no hace nada.
- **Arrastrar**, con las mismas funciones que la tira:
  - entre dos fotos (franja fina entre miniaturas), la foto entra en ese pliego: una más allí y una menos en el suyo. En el límite entre dos pliegos, pregunta a cuál;
  - encima de otra, se intercambian;
  - si la foto arrastrada no estaba en el álbum, entra: entre dos, en ese pliego; encima de una del álbum, la sustituye y la otra sale, atenuada en el sitio de la nueva;
  - entre fotos que no están en el álbum, solo cambia el sitio;
  - se sigue pudiendo arrastrar a una casilla o a un pliego.
- **Pliego seleccionado**: sus fotos llevan detrás un fondo del color de la app y la lista se desplaza hasta ellas al cambiar de pliego.
- **La lupa** para verla en grande pasa a la esquina inferior derecha de la miniatura (sale al pasar el ratón por encima, para no tapar las fotos). El candado de las fijadas va a la esquina inferior izquierda; el círculo sigue arriba a la derecha y la marca de «sin colocar», arriba a la izquierda.
- **Se mantiene** de la tira y del panel: el candado de las fijadas, la marca de «sin colocar», el menú «Quitar del álbum» y el botón «Todas / Ninguna».
- **La tira de abajo desaparece**: abajo queda solo la fila de pliegos y el pliego en grande gana ese alto.
- **Álbumes que ya existen**: conservan el orden de su tira. Las fotos de la carpeta que no están en el álbum, y las que se añadan después a la carpeta, se colocan por nombre entre las demás.

Confirmado: «ok» (tras añadir la lupa).

### 2. Preguntas y respuestas
- **Petición**: «¿se podría unificar en la sección de Fotos de la Carpeta la Tira del álbum? Las fotos del álbum comenzarían ordenadas por nombre; ahí puedo reorganizar con drag&drop igual que en la tira, con las mismas funcionalidades (soltar sobre una foto o soltar entre dos fotos); con un pliego seleccionado se sombrearían las fotos que están incluidas; etc.»
- **¿Dónde van las fotos que no están en el álbum?** Mezcladas, en su sitio: una sola lista con todas las fotos en un orden; las del álbum son las marcadas y su orden es el del álbum; las otras, atenuadas en su sitio, y al marcarlas entran justo ahí. Descartadas: al final de la lista, o dos apartados en el mismo panel.
- **¿Se puede volver a ordenar toda la lista?** Sí: por nombre al crear el álbum y un menú «Ordenar por nombre / por fecha de disparo» que reordena toda la lista y reparte de nuevo (las fotos de pliegos con candado no se mueven). Descartado: solo por nombre al crear.
- **¿Qué pasa con la tira de abajo?** Desaparece: abajo queda solo la fila de pliegos y el pliego en grande gana ese alto. Descartadas: dejar las dos sincronizadas, o poder ocultarla.
- **¿Qué hace pulsar en una miniatura?** El círculo de la esquina mete o saca la foto. Pulsar en la foto, si está en el álbum, selecciona su pliego (y se sombrean las de ese pliego); si no está, no la mete: eso solo el círculo («pero no la mete si no esta... eso solo el circulo»). Descartado: que pulsar en cualquier sitio meta o saque, como ahora.
- **¿Y si se arrastra una foto que no está en el álbum?** Entra en el álbum: entre dos fotos, en ese pliego (+1, como en la tira; en el límite entre dos pliegos, pregunta); encima de una del álbum, la sustituye y la otra sale del álbum, atenuada en el sitio de la nueva. Descartado: que solo cambie de sitio y siga fuera.
- **¿Cómo se marcan las fotos del pliego seleccionado?** Con un fondo del color de la app detrás (como un bloque), y al cambiar de pliego la lista se desplaza hasta ellas. Descartadas: el fondo sin desplazar, o atenuar las demás (se confundiría con las que no están en el álbum).
- **¿Cómo se distingue «soltar entre dos» de «soltar encima» en la cuadrícula?** Con franjas entre fotos, como en la tira; encima de la miniatura, intercambiar. Descartado: por zonas de la miniatura (cuartos izquierdo/derecho = entre dos, centro = encima).
- **Corrección a lo entendido**: «hay que mantener también la opción de la lupa... a lo mejor en la esquina inferior derecha de la miniatura». Se pone ahí, al pasar el ratón, y el candado pasa a la esquina inferior izquierda.
- **Al presentar el plan: ¿se mantiene que una foto que entra vaya a una casilla vacía si la hay?** Se propuso mantenerlo (la foto se mueve en la lista al sitio de ese pliego). Respuesta: «dale».

### 3. Fuentes analizadas
- `AlbumView.swift`: `AlbumPhotoPicker` (fotos de la carpeta: pulsar mete o saca, arrastrar a una casilla, lupa), `AlbumBottomBlock` (fila de pliegos + tira) y `AlbumStrip` (huecos, soltar encima, menú del límite).
- `AlbumWorkspace.swift`: `toggle` (la foto nueva va al final, o a una casilla vacía), `toggleAll` (las que faltan, por fecha de disparo), `movePhotos`, `insertFromStrip`, `swapPhotos`.

### 4. Decisiones
- **Un campo nuevo `order` en el documento** con la lista entera; `photos` (la tira) no cambia de significado, así el reparto, la exportación y todo lo demás siguen igual. Los álbumes de antes se leen con `order` vacío y la lista se rehace sola.
- **La lista se calcula, no se mantiene a mano** (`AlbumOrder.list`): las fotos del álbum mandan con el orden de la tira y las de fuera se pegan a la foto que tenían delante. Así, cualquier función que toque la tira (reparto, intercambios, soltar en casillas…) deja la lista bien sin tocarla una por una.
- **Para soltar entre dos se reutiliza lo de la tira**: se traduce el hueco de la lista al de la tira y se llama a `stripGapSpreads` / `insertFromStrip`. Solo se cambió que `insertFromStrip` acepte una foto que no estaba en el álbum.
- **Soltar encima** cambia el sitio de las dos. La que cae en un sitio del álbum queda en el álbum: es la misma regla para una de fuera encima de una del álbum, y al revés.
- **«Todas»** mete las que faltan en su sitio de la lista y no al final por fecha. Al meter una foto se mantiene la casilla vacía si la hay, como se decidió en el plan.
- **Comprobado con ganchos y el JSON guardado**: con dos fotos sacadas, se quedan atenuadas en su sitio; al soltar una de fuera encima de la 05, la sustituye en su casilla y la 05 queda fuera en su sitio; al soltar una de fuera entre la 05 y la 06, entra en ese pliego (+1). En los dos casos, los demás pliegos no cambian.

### 5. Alternativas descartadas
- **Guardar la lista y mantenerla en cada función** que cambia la tira: muchas funciones y fácil dejarse una.
- **Cambiar `photos` para que incluya las de fuera** con una marca: habría que tocar el reparto, la cascada y la exportación.
- **Zonas de la miniatura para soltar entre dos**: descartado por el usuario; se usan franjas como en la tira.

### 6. Pendiente de comprobar
- El arrastre real con el ratón (franjas, encima, el menú del límite entre dos pliegos) y el menú «Ordenar»: con capturas solo se han visto las funciones por ganchos.
- Con muchas fotos (cientos), que la lista no vaya lenta: se rehace en cada dibujo.

## 2026-11-29 — Lista de fotos de arriba abajo y pliegos bajo el pliego en grande

### 1. La petición tal como se ha entendido
Con la tira quitada, cambiar la distribución del módulo, según la captura del usuario: la lista de fotos ocupa toda la columna izquierda de arriba abajo, y la fila de pliegos va solo debajo del pliego en grande. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna: la captura marcaba las dos zonas.

### 3. Fuentes analizadas
- `AlbumView.body` (el `GeometryReader` con el `HSplitView` y el bloque de abajo).

### 4. Decisiones
- El `HSplitView` ocupa todo el alto. A la izquierda va la lista; a la derecha, un `VStack` con el pliego (alto fijo: el total menos lo que mide la fila de pliegos) y la fila de pliegos con su alto justo, medida con `onGeometryChange` como antes. Comprobado con captura.

### 5. Alternativas descartadas
- Ninguna.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-29 — Marcar en la lista la foto de la casilla seleccionada

### 1. La petición tal como se ha entendido
Al tener una casilla seleccionada en el pliego en grande, la foto correspondiente de la lista se marca con un borde que la identifique. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumSpreadEditor.selectedCell` (estado del editor) y `AlbumPhotoPicker.thumbnail`.

### 4. Decisiones
- La casilla seleccionada se copia a `AlbumWorkspace.selectedCell` (con `onChange(initial:)` en el editor), y la lista busca su foto en el pliego que se ve. Esa miniatura lleva un borde de 3 pt del color de la app, el mismo que al soltar encima, sobre el fondo del pliego. Comprobado con captura (`album.crop=1`).

### 5. Alternativas descartadas
- Mover la selección del editor entera al workspace: más cambios para lo mismo.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-29 — Tamaño de las miniaturas de la lista de fotos

### 1. La petición tal como se ha entendido
Un control deslizante en la parte de abajo de la lista de fotos para agrandar o achicar las miniaturas, como el de Finder. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumPhotoPicker` (`AlbumView.swift`) y `ThumbnailView`.

### 4. Decisiones
- Abajo a la derecha de la lista: un icono de foto pequeño, el control y un icono grande, como en Finder. Va de 50 a 160 pt; por defecto 70, el tamaño de antes. Se recuerda en `album.thumbSize`.
- Con el tamaño cambian la columna de la cuadrícula y la altura de las franjas para soltar. Por encima de 100 pt, la miniatura se pide a 400 px para que no salga borrosa; por debajo, a 200 px. Comprobado con captura a 120 pt.

### 5. Alternativas descartadas
- Pasos fijos (pequeño, mediano, grande): Finder usa un control continuo y era lo pedido.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-29 — Publicar la versión 3.35.0, con la web y la captura del Álbum

### 1. La petición tal como se ha entendido
«commit, push y release... actualiza md e index con capturas»: publicar la 3.35.0 (lista unificada, marca de la casilla seleccionada, tamaño de miniaturas y proporciones al ajustar y con plantillas). Además, poner al día el README, el CHANGELOG y la web (`index.html`) con capturas.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `CHANGELOG.md`, `README.md`, `index.html`, `assets/screenshots/`, `project.yml` y `CaobaCore.swift`.

### 4. Decisiones
- **Versión 3.35.0**, una menor (funciones nuevas), con cuatro puntos en el CHANGELOG.
- **La web no tenía el módulo Álbum**: se añade su paso (03) detrás de Collage con captura nueva y textos en español e inglés. Los siguientes se renumeran (04 a 12), «once módulos» pasa a «doce» y las descripciones mencionan los álbumes. Las demás capturas no cambian, porque esos módulos no han cambiado.
- **La captura** sigue el estilo de las anteriores: ventana de 1440 × 900 (2880 × 1800 px), sesión de muestra «2026-11-15 Alex & Sofía» en `~/Pictures/Estudio/2026` con las fotos de prueba, PNG con paleta (pngquant) y WebP. La sesión de muestra se creó solo para la captura; el borrado automático lo bloqueó el modo automático y queda para el usuario.
- **README**: punto nuevo de la lista unificada y «Mantener las proporciones» también al ajustar y con plantillas.

### 5. Alternativas descartadas
- Capturar desde la carpeta temporal de pruebas: en la barra de ruta salía `/private/tmp/claude-501/…`.

### 6. Pendiente de comprobar
- Borrar la sesión de muestra `~/Pictures/Estudio` (no existía antes de la captura).

## 2026-11-29 — De dónde salen las fotos de cada álbum (análisis)

### 1. La petición tal como se ha entendido
Cada álbum tiene **su propia lista de fotos**, que guarda en el álbum de dónde sale cada una:
- **Al crear el álbum**, la lista son los JPG de la sesión, sin marcar, como ahora. Mientras siga siendo esa lista tal cual, las fotos nuevas que aparezcan en la carpeta de JPG entran solas. En cuanto se vacía, se carga de otra parte o se quitan fotos, deja de seguir a los JPG.
- **Dos niveles**, como ahora: la lista son las candidatas y el círculo las mete o saca del álbum. «Quitar de la lista» (menú o tecla Borrar) quita una foto del todo, y «Vaciar» deja la lista en blanco.
- **Atajos para cargar**:
  - «Cargar las fotos con la etiqueta…»: se elige la carpeta (por defecto la de JPG) y una de las etiquetas de Finder que tienen sus fotos.
  - «Cargar una carpeta…»: por ejemplo, la subcarpeta de selección.
  - Si la lista ya tiene fotos, pregunta «Añadir a la lista» o «Sustituir la lista». Las que salen dejan su casilla vacía o se reparte, como al sacar fotos.
- **Arrastrar ficheros desde Finder** a la lista los añade. Si están fuera de la sesión, pregunta si se copian a la sesión (en la carpeta del álbum) o se enlazan donde están.
- **Al cargar o arrastrar**, el mismo diálogo pregunta también si las fotos entran ya marcadas en el álbum.
- **Varios álbumes de la misma sesión**: cada uno con su lista (una etiqueta, una subcarpeta o una mezcla).
- **Dónde se guarda cada foto**: con su ruta. Relativa a la sesión si está dentro de ella (JPG, una subcarpeta…) y absoluta si está enlazada fuera. Una foto que no se encuentra (disco desconectado, fichero movido) se marca como no encontrada.
- **Álbumes que ya existen**: su lista son los JPG de la sesión, como ahora.

Confirmado: «si».

### 2. Preguntas y respuestas
- **Petición**: «por defecto, y es correcto, para generar un álbum usamos como base la carpeta origen de JPGs definida en la sesión. Pueden pasar varias cosas: las fotos no son todas, se marcan con una etiqueta en Finder; se crea una subcarpeta con la selección; podemos tener varias etiquetas o subcarpetas de selección para diferentes álbumes de la misma sesión. ¿Cómo podríamos plantearlo? Pensaba en que el listado de fotos del álbum se carga de los JPGs inicialmente, pero se puede vaciar o quitar fotos individuales y arrastrar archivos desde otras ubicaciones; eso almacenará en la info del álbum el origen de las fotos. ¿O qué se te ocurre?»
- **¿Cómo se plantea?** Lista propia de cada álbum con atajos: nace con los JPG de la sesión; se puede vaciar, quitar fotos y arrastrar ficheros desde Finder; y «Cargar las fotos con la etiqueta…» y «Cargar una carpeta…» añaden o sustituyen. Descartadas: la lista propia solo a mano, y un origen fijo (carpeta + etiqueta) que no deja mezclar carpetas.
- **¿Qué se hace con las fotos de fuera de la sesión que se arrastran?** Preguntar cada vez: copiarlas a la sesión (carpeta del álbum) o enlazarlas donde están. Descartadas: copiar siempre, o enlazar siempre.
- **¿Dos niveles (en la lista / en el álbum) o uno?** Dos: la lista son las candidatas (de los JPG, una etiqueta, una carpeta o arrastradas) y el círculo las mete o saca del álbum; «Quitar de la lista» (menú o tecla Borrar) la quita del todo y «Vaciar» deja la lista en blanco. Descartado: un solo nivel, con la lista igual a las fotos del álbum.
- **Al cargar por etiqueta o carpeta con la lista llena, ¿qué pasa?** Si la lista está vacía, se carga sin más. Si tiene fotos, pregunta «Añadir a la lista» o «Sustituir la lista» (las que salen dejan su casilla vacía o se reparte, como al sacar fotos). Descartadas: añadir siempre, o sustituir siempre.
- **¿Las fotos que entran en la lista (etiqueta, carpeta o arrastradas) entran ya marcadas en el álbum?** «Preguntar». Se pregunta en el mismo diálogo de la carga (añadir/sustituir o copiar/enlazar), con la opción de meterlas también en el álbum. Descartadas: entrar siempre marcadas, o siempre sin marcar.
- **¿Las fotos nuevas que aparecen en la carpeta de JPG entran solas en la lista?** Solo mientras la lista siga a los JPG (nunca vaciada, ni cargada de otra parte, ni con fotos quitadas); en cuanto cambia, deja de seguirlos. Descartadas: nunca solas, o siempre.
- **¿Dónde busca «Cargar las fotos con la etiqueta…»?** En una carpeta que se elige, que por defecto es la de JPG («3) por defecto la carpeta de JPG»). Descartadas: buscar en toda la sesión, o solo en la carpeta de JPG sin poder cambiarla.

### 3. Fuentes analizadas
- `AlbumWorkspace.swift`: las fotos salen de `window.files`, que es la carpeta de origen de la ventana (`sourceFolder`). Las miniaturas, el análisis, el pliego y la exportación hacen `sourceFolder.appendingPathComponent(nombre)`.
- `AlbumDocument`: `photos` y `order` guardan solo nombres de fichero.
- La app no lee hoy etiquetas de Finder (`tagNames`).

- **Durante el desarrollo**: «ten en cuenta las etiquetas de color de Finder». Las etiquetas de color (Rojo, Verde…) ya salían, porque son etiquetas como las demás, pero sin su color. Se lee el color del atributo que guarda Finder y se enseña con su punto en el diálogo y en la cabecera.

### 4. Decisiones
- **Cada foto se guarda por su ruta respecto a la carpeta de JPG** (`AlbumPhotoRef`): el nombre solo si está en ella (los álbumes de antes valen tal cual), `Sub/x.jpg` o `../Otra/x.jpg` si está en la sesión, y la ruta completa si se enlaza fuera. La sesión es la carpeta de encima de la de álbumes. Así no cambia nada de lo que ya maneja nombres (tira, pliegos, análisis, info), y donde se abría el fichero ahora se usa `AlbumPhotoRef.url` (9 sitios: miniaturas, pliego, encuadre, análisis y exportación).
- **`AlbumDocument.listFollowsFolder`** (por defecto sí): mientras siga a los JPG, la lista es la de siempre (`AlbumOrder.list` con la carpeta). Si no, es exactamente `order`. Quitar, vaciar o cargar lo pone a falso; «Volver a los JPG de la sesión» lo pone a verdadero y saca del álbum las fotos de otras carpetas.
- **`AlbumDocument.listOrigin`** (`AlbumListOrigin`: JPG, carpeta, etiqueta con su color, a mano o varias) es lo que se enseña en la cabecera. Al añadir fotos de otra procedencia pasa a «varias»; si no entra ninguna nueva, se queda como estaba.
- **Fotos de otras carpetas**: el formato y la fecha se leen una vez por fichero (`FolderScanner.scanFile`) y se juntan con los de la carpeta (`folderFiles`), así el reparto, los ppp y la exportación las tratan igual. Las que no están van a `missingPhotos`: en la lista llevan un icono de carpeta con interrogación y en su casilla, «No se encuentra».
- **Una sola función para cargar** (`addToList`): añade al final o sustituye (las que salen de la lista salen del álbum) y, si se pide, las mete en el álbum en su sitio. La usan los tres caminos: etiqueta (`photos(inFolder:tag:)`), carpeta (`photos(inFolder:)`) y ficheros de Finder (`importFiles`, que copia a `Álbum/<nombre>/Fotos añadidas` sin pisar nombres, o enlaza).
- **Etiquetas con color**: se lee el atributo `com.apple.metadata:_kMDItemUserTags` («Nombre\nColor»); si no se puede, `tagNames` sin color. En el diálogo, primero las de color en el orden de Finder.
- **Comprobado con ganchos y el JSON guardado**:
  - etiqueta «Ana» añadida: entran sus tres fotos en el álbum;
  - una foto de fuera enlazada: queda con su ruta completa;
  - quitar de la lista: la lista deja de seguir a los JPG;
  - «Selección» sustituyendo la lista: lista y álbum con sus cuatro fotos;
  - una foto de fuera copiada: queda en `Álbum/…/Fotos añadidas` con ruta relativa;
  - etiqueta «Rojo» (color 6) sustituyendo la lista: la cabecera enseña «etiqueta «Rojo»» con su punto rojo.

### 5. Alternativas descartadas
- **Un origen fijo por álbum** (carpeta + etiqueta) que se relee solo: descartado por el usuario, porque no deja mezclar ni quitar fotos sueltas.
- **Guardar las rutas relativas a la sesión** en vez de a la carpeta de JPG: habría que convertir todos los álbumes de antes, que guardan solo el nombre.
- **Buscar la etiqueta en toda la sesión**: el usuario prefirió elegir la carpeta, con la de JPG por defecto.

### 6. Pendiente de comprobar
- **A mano**: el diálogo de carga (etiqueta y carpeta), arrastrar ficheros desde Finder, la tecla Borrar y el menú «Quitar de la lista». Con ganchos solo se han probado las funciones.
- **La lupa** (ver en grande) solo está en las fotos de la carpeta de JPG, porque el visor trabaja con la lista de la carpeta.
- **Durante las pruebas** apareció en la carpeta temporal de pruebas un álbum «N2» (tipo «A30x25», 33 fotos «Navidad 2026 - Marina»), que no era de las pruebas: seguramente lo guardó la app de desarrollo del usuario apuntando a esa carpeta. No se tocó.

## 2026-11-29 — Publicar la versión 3.36.0

### 1. La petición tal como se ha entendido
«commit, push y release», con la lista propia de cada álbum (etiquetas de Finder con su color, carpetas, arrastrar desde Finder, quitar de la lista y fotos no encontradas).

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `CHANGELOG.md`, `README.md`, `project.yml` y `CaobaCore.swift`.

### 4. Decisiones
- Versión 3.36.0, una menor (funciones nuevas), con cuatro puntos en el CHANGELOG y un punto nuevo en el apartado del Álbum del README. La web no cambia: su captura del Álbum sigue valiendo.

### 5. Alternativas descartadas
- Ninguna.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-29 — ¿Mac App Store y de pago? (pendiente de analizar)

### 1. La petición tal como se ha entendido
Pregunta: «¿esta app se podría llegar a publicar en la Mac App Store? ¿podría llegar a ser de pago?». Se contestó con una primera valoración y el usuario pidió dejarlo como puntos pendientes a analizar («déjalo como puntos pendientes a analizar»). No se ha hecho ningún cambio.

### 2. Preguntas y respuestas
- Ninguna todavía.

### 3. Fuentes analizadas
- `project.yml`: sandbox desactivado («Sin sandbox (decisión P6): distribución fuera del App Store»), hardened runtime activado y firma ad hoc.
- `PhotoRecRunner.swift` / `DiskMounter.swift`: Recuperar fotos lee la tarjeta en bruto con `authopen` y monta discos con `diskutil`.
- `ShutterCountReader.swift`: Shutter Count usa ExifTool (script de Perl dentro de la app).
- `Updater.swift`: actualizador propio (descarga el DMG y sustituye la app).
- `ContentView.swift` / `DonationSheet.swift`: botón «Donación» con enlace externo.
- README («Licencias de terceros»): PhotoRec con GPL v2, ExifTool con la licencia de Perl. El repositorio no tiene fichero de licencia propio, aunque la web dice «gratis y de código abierto».

### 4. Decisiones
- Ninguna: queda para analizar.

### 5. Alternativas descartadas
- Ninguna todavía.

### 6. Pendiente de comprobar
- **Camino a elegir**: Mac App Store (más alcance, pero con versión en sandbox) o venta directa firmada con Developer ID y notarizada (Paddle, Lemon Squeezy, Gumroad… con claves de licencia), que mantiene todos los módulos. También cabría Setapp.
- **Para la App Store**:
  - activar el sandbox;
  - quitar Recuperar fotos (raw disk con `authopen`/`diskutil`; además, GPL v2 incompatible con las condiciones de la tienda);
  - rehacer Shutter Count sin ExifTool/Perl, o quitarlo;
  - quitar el actualizador propio;
  - guardar permisos de acceso (*bookmarks*) para sesiones, «Recientes», carpetas de álbumes y fotos enlazadas fuera;
  - en Descargar tarjeta, que el usuario elija la tarjeta (al menos la primera vez);
  - quitar el botón de donación o cobrar a través de Apple.
- **Modelo de cobro**: precio único, gratis con compra dentro de la app (p. ej. Álbum o Slideshow) o suscripción. Costes: 99 $/año de la cuenta de desarrollador y comisión del 15 % (programa para pequeños desarrolladores).
- **Licencia del código**: decidir si se mantiene abierto (y se cobra por la versión firmada y actualizada), se cierra a partir de ahora o se abre solo una parte; y añadir un fichero de licencia al repositorio, que hoy no tiene.
- **En cualquier caso**: firmar con Developer ID y notarizar, para que macOS no avise al abrirla (ahora va firmada ad hoc).

## 2026-11-29 — Fotos por página y otra composición por página, con la fila del pliego más sencilla (análisis)

### 1. La petición tal como se ha entendido
Controles por página sobre el propio pliego, y la fila de abajo mucho más corta sin perder nada:
- **Pastilla de cada página**: al pasar el ratón por una página sale abajo, en su centro, una pastilla con:
  - «− 3 +», las fotos de esa página. El pliego gana o pierde una foto, que sale del siguiente pliego o pasa a él (en manual, casilla vacía). La otra página mantiene su número y el orden de la tira se respeta. Las composiciones de esa página se calculan con ese número;
  - ‹ ›, que pasan por las mejores composiciones de esa página en orden («2/8» mientras se recorren), sin tocar la otra página;
  - un botón «al azar», con otra buena composición para esa página;
  - «Ajustar a las fotos» y «Plantilla…», para esa página.
- **Pastilla del lomo**: al pasar por el lomo, una pastilla «Pliego entero» con ‹ ›, al azar, «Ajustar» y «Plantilla…» para las composiciones que cruzan el lomo. Si el pliego ya cruza, no salen las de página, y esta tiene también «− N +» y «Separar en páginas».
- **Pliegos de una sola página** (primero y último): solo la pastilla de su página. En un pliego libre, las pastillas sirven para volver a una rejilla.
- **Fila de abajo**:
  - ‹ Pliego N de M ›;
  - un botón «Pliego» con un panel: candado, «A sangre», separación, «Proporciones» y «Libre». Junto a él, unos iconos pequeños con el estado;
  - las reglas y el estado.
  - Desaparecen de la fila «N fotos», las ‹ › de composiciones, «Igualar», «Ajustar», «Casilla», «Plantilla…» y «Añadir / Quitar pliego».
- **Casilla elegida**: una barra pequeña junto a ella con «Igualar», el menú «Casilla» (dividir, fusionar, mover, quitar) y «Encuadrar». Siguen también en su menú contextual.
- **Fila de miniaturas**: un «+» al final para añadir un pliego, y «Añadir pliego detrás» y «Quitar pliego» en el menú de cada miniatura.
- **La portada** sigue con sus controles de ahora.
- **Atajos y ganchos de prueba** que usan las funciones de siempre se mantienen. No se pierde ninguna función: solo cambian de sitio.

Confirmado: «sí», con un punto de seguridad para poder volver a la versión actual. Se trabaja en la rama `editor-pastillas`; `main` se queda en la 3.36.0 (etiqueta y release `v3.36.0`). Volver es `git switch main`.

### 2. Preguntas y respuestas
- **Petición**: ideas de mejora del editor, empezando por la 1 (indicar cuántas fotos van a la izquierda y cuántas a la derecha, y que las composiciones se calculen por página) y la 2 (otra composición al azar por página, por separado), como en el editor de Dreambooks. «Pero que no sea añadir funcionalidades sin sentido: si hay que reorganizar los botones y opciones, es el momento de dejarlo más sencillo para el usuario sin perder ninguna funcionalidad.»
- **¿Dónde van los controles de cada página?** Sobre cada página: al pasar el ratón sale abajo, en su centro, una pastilla pequeña con «− 3 +» y «otra composición». Si el pliego cruza el lomo (una sola composición), sale una sola pastilla centrada. La fila de abajo pierde el «N fotos» y las ‹ › de composiciones. Descartado: dos números «3 · 2» y las ‹ › desdobladas en la fila de abajo.
- **¿Cómo funciona «otra composición» en la pastilla?** Las dos cosas («1 y 2»): ‹ › para pasar por sus mejores composiciones en orden (con «2/8» mientras se recorren, y se puede volver) y un botón al azar entre las buenas.
- **¿Cómo se llega a las composiciones que cruzan el lomo?** Con una pastilla en el lomo, «Pliego entero ‹ › y al azar», con las que cruzan. Si el pliego ya cruza, las de página no salen, y esta ofrece también «Separar en páginas». Descartadas: meterlas al final de la lista de cada página, o dejar unas ‹ › de pliego en la fila de abajo.
- **Al pulsar «+» en una página, ¿de dónde sale la foto?** El pliego gana una, como con el «N fotos» de ahora: sale del siguiente pliego en automático, o queda una casilla vacía en manual. La otra página mantiene su número y las fotos siguen el orden de la tira. Con «−», la foto pasa al siguiente pliego. Descartado: tomarla de la otra página sin cambiar el total.
- **¿Qué se agrupa para simplificar la fila de abajo?** Las cuatro propuestas:
  - candado, «A sangre», separación, «Proporciones» y «Libre», en un botón «Pliego» con un panel (y unos iconos pequeños de estado en la fila);
  - «Igualar», el menú «Casilla» y «Encuadrar», en una barra pequeña junto a la casilla elegida (siguen también en su menú contextual);
  - «Ajustar a las fotos» y «Plantilla…», en la pastilla de cada página y en la del lomo;
  - «Añadir / Quitar pliego», en la fila de miniaturas (un «+» al final y «Quitar» en el menú de cada miniatura).

### 3. Fuentes analizadas
- `AlbumView.swift`, fila del pliego (`AlbumSpreadEditor`):
  - ‹ Pliego N de M ›, «N fotos» (un solo número para el pliego) y «Añadir / Quitar pliego»;
  - candado, «A sangre», separación (mm), «Proporciones» y «Libre»;
  - ‹ › de «Otras composiciones» (pliego entero);
  - «Igualar», «Ajustar a las fotos», menú «Casilla», «Plantilla…», reglas y estado.
- Cabecera del álbum: «Reparto automático», «Repartir» y «Otra distribución…».
- `AlbumSpreadLayout`: `.pages(left:right:)` (cada página su bloque) o `.full` (cruza el lomo). `AlbumSpread.manualCount` es el número pedido para el pliego entero.

### 4. Decisiones
- **Fotos por página en el motor**: un campo nuevo, `AlbumSpread.leftCount` (cuántas a la izquierda; el total sigue en `manualCount`). El reparto, al encontrar un pliego pedido así (`solveRun`, `splits`), lo compone solo página a página con ese número a la izquierda (`Planner.ranked(… leftCount:)`); igual a mano (`composed`, `emptyLayouts`). Las fotos siguen en el orden de la tira.
- **«− N +» de una página** (`AlbumWorkspace.setPageCount`) usa el mismo `setPhotoCount` de siempre con el nuevo total y `leftCount`, así que en automático las fotos corren a los siguientes y a mano quedan casillas, como hasta ahora. En un pliego de una sola página es su número.
- **Otras composiciones de una página** (`AlbumAutoLayout.pageOptions`): las mejores de esa página con sus fotos (las casillas vacías siguen vacías), sin repetidas; se ponen con `replacingPage`, sin tocar la otra. Las del lomo son las «otras composiciones» que cruzan (`spineOptions`), y «Separar en páginas» la mejor página a página (`bestPages`). «Al azar» elige entre las 8 mejores, distinta de la que se ve.
- **Pastillas** (`AlbumPagePills`): salen con el ratón (`onContinuousHover` del lienzo) en la página o el lomo bajo él, abajo en su centro. Se esconden mientras se arrastra una guía, un marco o se encuadra. En un pliego que cruza el lomo o libre solo hay la del lomo (en el libre, sus ‹ › vuelven a una rejilla). El selector de plantillas se abre ya en esa página (`initialPlace`).
- **Barra de la casilla** (`AlbumCellToolbar`): encima de la casilla elegida (o debajo si no cabe), con «Igualar», el menú «Casilla» y «Encuadrar».
- **Fila de abajo**: ‹ Pliego N de M ›, el botón «Pliego» con su panel (`AlbumSpreadOptions`: candado, sangre, separación, proporciones y libre, cada uno con su explicación) y sus iconos de estado (candado, sangre/margen, mm, proporciones, libre), reglas y estado. Con poco sitio, solo iconos.
- **Fila de miniaturas**: «+» al final y «Añadir pliego detrás» / «Quitar pliego» en el menú de cada una.
- **Comprobado con ganchos y capturas**:
  - el pliego 2 pasa de 2·1 a 1·1 con «izquierda a 1», sin cambiar el orden de la tira;
  - se ven la pastilla de una página con la barra de la casilla, y la del lomo en un pliego que lo cruza;
  - el panel «Pliego» no sale en las capturas (las ventanas de prueba no están delante).
- **Se trabaja en la rama `editor-pastillas`**: `main` se queda en la 3.36.0.

### 5. Alternativas descartadas
- **Dos números «3 · 2» y ‹ › desdobladas en la fila de abajo**: más botones en una fila ya llena; el usuario prefirió los controles sobre la página.
- **Tomar la foto de la otra página al subir una**: el total no cambiaría, pero haría falta otro control para el total.
- **Guardar la composición de cada página por separado en el motor**: con `leftCount` basta, porque cada página ya es su propio bloque.

### 6. Pendiente de comprobar
- **A mano**: que las pastillas se encuentran con facilidad (solo salen con el ratón), el panel «Pliego», la barra de la casilla, el «+» y el menú de las miniaturas.
- **En las capturas** los iconos de las pastillas se ven grises porque la ventana de prueba no está activa. Con la ventana activa deberían verse normales; si no, se les da más contraste.

## 2026-11-29 — Pastillas que se vean bien y con sus globos de ayuda

### 1. La petición tal como se ha entendido
«No se aprecian bien los botones, y hay que añadir tooltips como los que había»: los iconos de las pastillas y de la barra de la casilla salían grises y apagados sobre las fotos, y solo tenían el tooltip lento de macOS. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumPagePills.swift` (pastillas y barra de la casilla), `CaobaTip.swift` (globo rojo rápido) y `SpreadEditorCanvas.swift`.

### 4. Decisiones
- **Aspecto propio de pastilla** (`albumPillStyle`, `AlbumPillButtonStyle`): fondo negro al 78 % con borde fino, iconos blancos en seminegrita, un poco más claros al pulsarlos y atenuados si no se pueden usar. Separadores blancos finos. Se ven igual sobre fotos claras u oscuras, con la ventana activa o no.
- **Globos como los de la fila**: `.caobaTip` con «Nombre — lo que hace» (`pillTip`), reutilizando los textos y traducciones que ya tenían esos botones. El lienzo lleva su propio `.caobaTipHost()` por fuera del recorte del pliego. Comprobado con captura.

### 5. Alternativas descartadas
- Mantener el material translúcido del sistema y solo forzar el color de los iconos: sobre fotos claras seguía perdiéndose.

### 6. Pendiente de comprobar
- Que los globos salgan bien colocados sobre las pastillas al pasar el ratón (a mano).

## 2026-11-29 — Que se vea a qué afecta cada pastilla

### 1. La petición tal como se ha entendido
«No me queda muy claro cuando sale la pastilla a qué está afectando realmente, si a una página, si al lomo…», y después «¿y para que afecte a todo el pliego?».

### 2. Preguntas y respuestas
- **¿Cómo se deja claro a qué parte afecta?** Marco y nombre: mientras se ve la pastilla, su página (o el pliego entero) lleva un marco rojo fino y un velo muy suave, y la pastilla empieza con su nombre («Página izquierda», «Página derecha» o «Pliego entero»). Descartadas: solo el marco, o solo el nombre.
- **¿Cómo se llega a la del pliego entero?** Pasando el ratón por el lomo, en el centro. Como la franja del lomo es estrecha (unos 2 cm) y costaba acertar, la zona se ensancha. *(Arreglo claro, hecho directamente.)*

### 3. Fuentes analizadas
- `AlbumPagePills.swift` (`zone(at:)`, `pill(for:)`).

### 4. Decisiones
- La zona marcada es la página (`spec.pageRect`) o el corte del pliego entero (`geometry.trim`), sin recibir clics.
- La zona del lomo es la franja del lomo más un margen a cada lado de 30 puntos o el 5 % del ancho del pliego (lo que sea mayor).
- Comprobado con capturas de la pastilla de una página y de la del pliego entero.

### 5. Alternativas descartadas
- Un botón aparte para el pliego entero en la fila de abajo: volvía a cargar la fila que se acababa de simplificar.

### 6. Pendiente de comprobar
- A mano: que la zona del lomo, más ancha, se encuentra con facilidad y no molesta al trabajar con las fotos del centro.

## 2026-11-29 — Plantillas propias: de una composición y del álbum entero (análisis)

### 1. La petición tal como se ha entendido
Plantillas propias, guardadas en la app (para cualquier sesión y álbum), que se gestionan en Ajustes › Álbumes (renombrar, borrar, exportar e importar en un fichero):
- **Plantilla de composición**:
  - **Qué guarda**: la forma de una página o del pliego entero (también las que cruzan el lomo) o de un pliego libre (dónde va cada marco), con su separación y si va a sangre. Sin fotos.
  - **Cómo se guarda**: en el selector «Plantilla…» de una pastilla, «Guardar esta composición…» pide un nombre y guarda lo de esa pastilla.
  - **Cómo se usa**: en ese mismo selector, arriba, «Mis plantillas» enseña las propias con el mismo número de fotos (o de marcos). Al aplicarla entran las fotos de esa parte en orden.
- **Plantilla de álbum**:
  - **Qué guarda**: las medidas (el tipo) y la secuencia de pliegos (número de fotos, por página, composición, pliegos libres, sangre y separación de cada uno) y la portada.
  - **Cómo se guarda**: «Guardar como plantilla de álbum…» en el menú del álbum, con un nombre.
  - **Cómo se aplica**:
    - En «Nuevo álbum», «Partir de una plantilla» crea el álbum con sus medidas.
    - En un álbum ya hecho, «Aplicar plantilla de álbum…» rehace los pliegos sin candado; si las medidas no coinciden, avisa y las composiciones se estiran.
    - Cada pliego recibe su número de fotos y su composición, en el orden de la lista. Si una foto no encaja en su casilla (vertical en apaisada), ese pliego toma la mejor composición con el mismo número.
    - Si sobran fotos, van a pliegos nuevos al final con el reparto de siempre; si faltan, los últimos pliegos quedan en blanco.

Confirmado: «si».

### 2. Preguntas y respuestas
- **Petición**: «vale, seguimos con más fases». Siguen las ideas 4 (guardar la composición de una página o un pliego como plantilla, para usarla más adelante) y 5 (guardar toda la distribución del álbum como plantilla, para aplicarla a otro álbum), como en el editor de Dreambooks.
- **¿Dónde se guardan?** En la app, para todo, como los tipos de álbum: valen para cualquier sesión y álbum, se gestionan en Ajustes › Álbumes (renombrar, borrar) y se pueden exportar e importar en un fichero para pasarlas a otro Mac. Descartadas: en la sesión, o elegir al guardar.
- **¿Qué se puede guardar como plantilla de composición?** Rejillas y pliegos libres: la forma de una página o del pliego entero (también las que cruzan el lomo) y la de un pliego libre (dónde va cada marco). Sin fotos: al aplicarla entran las fotos de esa parte en orden. Guarda también la separación y si va a sangre. Descartadas: solo rejillas, o solo la forma sin separación ni sangre.
- **¿Cómo se guardan y se usan?** Desde «Plantilla…»: arriba, «Mis plantillas» con las propias del mismo número de fotos (o de marcos), y un botón «Guardar esta composición…» que pide un nombre. Guarda lo de esa pastilla (la página o el pliego entero). Descartado: un botón aparte en la pastilla y las propias mezcladas con el resto.
- **Plantilla de álbum: al aplicarla, ¿qué se respeta?** Números y composiciones: cada pliego con su número de fotos (y por página) y su composición, en orden. Si una foto no encaja en su casilla (vertical en apaisada), se cambia por la mejor composición con ese mismo número. Si sobran fotos, van a pliegos nuevos al final; si faltan, los últimos quedan en blanco. Descartadas: solo los números, o las composiciones tal cual aunque no encajen.
- **¿Cuándo se aplica, y qué pasa con las medidas?** Al crear y en uno ya hecho. Guarda también las medidas (el tipo). En «Nuevo álbum» se puede «Partir de una plantilla», que crea el álbum con esas medidas. En uno ya hecho, «Aplicar plantilla de álbum…» en el menú del álbum rehace los pliegos sin candado; si las medidas no coinciden, avisa y las composiciones se estiran. Descartadas: solo al crear, o solo en uno ya hecho sin medidas.

### 3. Fuentes analizadas
- `AlbumTemplates` (plantillas de collage y rejillas, con `Entry.node`), `AlbumTemplatePicker` (selector de la pastilla) y `AlbumTypeStore` (tipos de álbum guardados en las preferencias).

### 4. Decisiones
- **Motor** (`AlbumUserTemplates.swift`):
  - `AlbumCompositionTemplate`: una página (`.full(bloque)`) o el pliego entero, sin fotos (`withoutPhotos`), con la separación, la sangre y el tamaño del pliego donde se guardó. Un pliego libre se lleva a otro tamaño en proporción (`scaledFree`). Al aplicarla entran las fotos en orden (`filled(with:)`, casillas nuevas que conservan si iban a sangre).
  - `AlbumTemplate`: medidas, portada y, por pliego, composición, fotos por página (`leftCount`) y opciones.
  - `apply(to:)` reparte las fotos de la tira en orden. Un pliego con una foto de la orientación contraria a su casilla toma `composed` con el mismo número. Lo que sobra va con `distribute`; los que se quedan sin fotos conservan su composición vacía. Los pliegos de la plantilla llevan candado.
  - Los pliegos con candado y con fotos del álbum se respetan en su sitio. Los vacíos con candado, que son los de un álbum recién creado desde una plantilla, se rellenan; salió en la prueba, porque si no, todas las fotos acababan en pliegos nuevos.
- **Almacén** (`AlbumTemplateStore`): en las preferencias (`caoba.album.userTemplates`), con exportar e importar en JSON (sin duplicar por id).
- **Álbum nuevo desde plantilla**: nace con sus pliegos vacíos y guarda la plantilla en `AlbumDocument.pendingTemplate`. Con las primeras fotos (`stripChanged`) se colocan con ella y se borra.
- **Vista**:
  - en «Plantilla…», «Mis plantillas» arriba (mismo número y misma parte) con su miniatura (`AlbumLayoutPreview`), el menú «Borrar plantilla» y el botón «Guardar esta composición…»;
  - en el menú del álbum, «Guardar como plantilla de álbum…» y «Aplicar plantilla de álbum…» (`AlbumApplyTemplateSheet`, avisa si las medidas no coinciden);
  - en «Nuevo álbum», «Partir de: un tipo / una plantilla»;
  - en Ajustes › Álbumes, «Tipos de álbum / Mis plantillas» (`AlbumUserTemplatesSettingsView`: renombrar, borrar, importar y exportar).
- **Comprobado con ganchos y el JSON guardado**:
  - un álbum guardado como plantilla y otro creado desde ella con las mismas 24 fotos quedan con la misma forma pliego a pliego (1·3, 2·1, 2·4, 5, 2, 2·2), con candado y sin plantilla pendiente;
  - la página izquierda de un pliego, guardada y aplicada a otro, queda con la misma forma.
  - Tests en el motor para composiciones, pliegos libres en otro tamaño, álbum con más y menos fotos, foto que no encaja y álbum recién creado.
- Las pruebas dejan la clave `caoba.album.userTemplates` en las preferencias aunque se restauren; se borra a mano después, porque no estaba en la copia de antes.

### 5. Alternativas descartadas
- **Guardar la plantilla en el álbum por su id** (y buscarla en el almacén al meter fotos): si se borraba la plantilla, el álbum se quedaba sin ella. Se guarda entera.
- **Aplicar la plantilla de álbum sin candado**: «Repartir» la desharía al primer cambio.

### 6. Pendiente de comprobar
- A mano: el selector con «Mis plantillas», guardar con nombre, el menú del álbum, «Nuevo álbum» desde plantilla y Ajustes › Mis plantillas (exportar e importar). Los paneles y diálogos no salen en las capturas.

## 2026-11-29 — La pastilla no salta mientras el ratón está encima

### 1. La petición tal como se ha entendido
Tras separar el pliego en páginas, al ir a los botones de los lados de la pastilla «Pliego entero» (que es ancha y pisa las dos páginas), el ratón pasaba sobre una página y la pastilla cambiaba a la de esa página. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumPagePills.swift` (`zone(at:)` y el cuerpo de la vista).

### 4. Decisiones
- Se recuerda la pastilla que se ve (`shownZone`) y lo que mide (`pillSize`). Mientras el ratón esté encima de ella (con 10 puntos de margen), se queda esa, aunque debajo haya otra página. Al salir de la pastilla vuelve a mandar la parte que hay debajo.

### 5. Alternativas descartadas
- Hacer más estrecha la pastilla del pliego entero: tiene más botones y no cabría en el lomo.

### 6. Pendiente de comprobar
- A mano: ir de un extremo a otro de la pastilla del pliego entero sin que cambie.

## 2026-11-29 — Más composiciones por página con «mantener las proporciones»

### 1. La petición tal como se ha entendido
«¿Realmente para esta página solo hay 3 combinaciones posibles?»: las ‹ › de la pastilla de una página de 3 fotos solo ofrecían 3 composiciones. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumAutoLayout.Planner.pages` y `AlbumAutoLayout.pageOptions`. Sondeo con 3 fotos en una página de 20 × 20 a sangre: sin la opción salían 19-22 composiciones distintas; con «mantener las proporciones», 4-6.

### 4. Decisiones
- La causa: con «mantener las proporciones» muchas candidatas se ajustan a la misma forma. `pages` se quedaba con las 24 mejores y después `pageOptions` quitaba las repetidas, así que casi todas eran copias. Ahora `pages` quita las repetidas por forma antes de quedarse con las 24.
- Resultado del sondeo: 8 composiciones distintas con la opción (es lo que da de sí dejar las fotos en proporciones de copia) y 24 sin ella.
- La mejor de cada página no cambia, porque de cada forma se queda la de menor coste, y el reparto sigue igual: pasan los 315 tests.

### 5. Alternativas descartadas
- Subir solo el límite de 24: seguirían llegando muchas repetidas y costaría más calcularlo.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-29 — Ordenar y duplicar pliegos, y vista de todo el álbum (análisis)

### 1. La petición tal como se ha entendido
- **Mover pliegos**: arrastrando una miniatura en la fila de abajo, o un pliego en la cuadrícula, a otro sitio. El pliego viaja entero, con sus fotos y su composición; el orden de la lista cambia con él y los demás pliegos no se tocan. El que se mueve queda con candado.
  - En los álbumes con primer y último pliego de una página, esos dos no se mueven y ningún otro puede ir a su sitio, porque perdería una página. La portada tampoco se mueve.
- **Duplicar pliego** (en el menú de la miniatura y de la cuadrícula): crea detrás uno con la misma composición y opciones, con las casillas vacías y candado, para soltarle fotos.
- **Vista de todo el álbum**:
  - un botón en la fila del pliego cambia entre «Pliego» y «Todo el álbum»; la cuadrícula ocupa el sitio del pliego en grande y la fila de miniaturas se oculta;
  - cada pliego enseña su número, sus fotos («3 · 5 fotos») y el candado, y los mismos avisos que en el editor (ampliación, cara en el corte o en el lomo) y las fotos sin colocar;
  - un control abajo, como el de Finder, cambia el tamaño de los pliegos y se recuerda;
  - se arrastran pliegos para reordenar y se sueltan fotos en ellos, como en la fila;
  - con clic se elige un pliego; con doble clic se vuelve al editor con él.

Confirmado: «si». Plan aprobado: «dale».

### 2. Preguntas y respuestas
- **Petición**: «sigue con las fases en esta rama». Siguen las ideas 6 (ordenar los pliegos arrastrándolos y «Duplicar pliego») y 9 (vista de todo el álbum en cuadrícula para revisar el ritmo y reordenar), en la rama `editor-pastillas`.
- **Al mover un pliego, ¿qué pasa con sus fotos?** Viajan con él: el pliego se mueve entero, con sus fotos y su composición, y el orden de la lista cambia con él. Los demás pliegos no se tocan ni se reparten de nuevo, y el pliego movido queda con candado. Descartado: mover solo la composición y repartir las fotos por su sitio.
- **¿Qué hace «Duplicar pliego»?** Crea detrás un pliego con la misma composición y opciones, con las casillas vacías y candado, para soltarle fotos. Descartadas: rellenarlo con las fotos siguientes (repartiendo los de detrás), o permitir fotos repetidas.
- **¿Dónde va la vista de todo el álbum?** En el sitio del pliego: un botón de la fila del pliego cambia entre «Pliego» y «Todo el álbum», y la cuadrícula ocupa el sitio del pliego en grande. Doble clic en un pliego vuelve a él. En la cuadrícula se arrastran pliegos para reordenarlos y se sueltan fotos en ellos. Descartadas: una ventana aparte, o desplegar la fila de miniaturas.
- **¿Qué se ve y qué hay en la cuadrícula?** Todo lo propuesto: el número y las fotos de cada pliego (y el candado), los avisos (ampliación, cara en el corte o en el lomo, fotos sin colocar), un control de tamaño como el de Finder (se recuerda), y la fila de miniaturas de abajo oculta mientras se ve la cuadrícula.

### 3. Fuentes analizadas
- `AlbumBottomBlock` (fila de miniaturas: elegir, soltar fotos, menú «Añadir pliego detrás / Quitar pliego», «+» al final).
- `AlbumWorkspace`: `changeSpreadCount`, `redistribute` y la tira (`photos`), que tiene que ir en el mismo orden que los pliegos.

### 4. Decisiones
- **Motor** (`AlbumSpreadOrder.swift`):
  - `movingSpread(from:to:)` saca el pliego y lo pone delante del de `to` (o al final), con candado, y rehace la tira en el orden de los pliegos, con las fotos sin colocar al final;
  - `canMoveSpread` no deja mover el primero ni el último de una página, ni poner otro en su sitio;
  - `duplicatingSpread(at:)` inserta detrás la misma composición sin fotos (`withoutPhotos`), con sus opciones y candado, y sube el número de pliegos del álbum si lo tenía fijo.
- **Arrastrar pliegos**: lo que se arrastra es «spread:<número>». `SpreadDropTarget`, que ya recibía fotos en las miniaturas, ahora también recibe pliegos y los pone delante. El «+» del final recibe los que van al final. `SpreadEditorCanvas.photo(from:)` solo acepta fotos («album:» o «folder:»), para que un pliego soltado en una casilla no se tome por una foto.
- **Vista de todo el álbum** (`AlbumSpreadGrid`, con `AlbumWorkspace.showAllSpreads`):
  - ocupa el sitio del pliego y de la fila de miniaturas;
  - cada pliego enseña su número, sus fotos, las casillas vacías (en naranja), el candado y los avisos (punto de ampliación y cara en el corte o en el lomo);
  - arriba, cuántas fotos hay sin colocar;
  - el tamaño de los pliegos se elige con un control y se recuerda (`album.gridSize`);
  - clic elige, doble clic vuelve al editor con ese pliego, y su menú tiene editar, añadir detrás, duplicar y quitar;
  - se entra con «Todo el álbum» en la fila del pliego y se sale con «Pliego».
- **Comprobado con ganchos y el JSON guardado**: el pliego 2 (fotos 05-07) puesto delante del 6 viaja con sus fotos y su candado, la tira cambia con él y los demás no se tocan; el duplicado del 1 queda detrás vacío, con la misma forma y candado; la cuadrícula se ve con avisos y candados.

### 5. Alternativas descartadas
- Reordenar con flechas «mover a la izquierda / derecha» en el menú: arrastrar es más directo y la cuadrícula deja verlo todo.

### 6. Pendiente de comprobar
- A mano: arrastrar pliegos en la fila y en la cuadrícula (y soltar uno al final en el «+»), el doble clic y el control de tamaño.

## 2026-11-29 — Revisión antes de exportar (análisis)

### 1. La petición tal como se ha entendido
Una hoja de revisión que reúne todo lo que conviene mirar antes de mandar el álbum al laboratorio:
- **Qué revisa**, de más grave a menos:
  - fotos que no se encuentran (saldrían en blanco), en rojo;
  - fotos que se amplían demasiado;
  - caras en el corte o en el lomo;
  - casillas vacías y pliegos (o páginas) en blanco;
  - fotos sin colocar en ningún pliego;
  - número de pliegos distinto del fijado en el álbum.
- **Cada aviso** dice su pliego y su foto. Al pulsarlo, la hoja se cierra y se abre ese pliego en grande, con la casilla de la foto elegida y su foto marcada en la lista.
- **Cuándo sale**:
  - al pulsar «Exportar álbum» o «Exportar este pliego», si hay algo que mirar (de lo que se exporta), con «Volver / Exportar igualmente»;
  - con un botón «Revisar» junto a los de exportar, cuando se quiera. Si está todo bien, lo dice.
- Ningún aviso impide exportar.

Confirmado: «si». Plan aprobado: «dale».

### 2. Preguntas y respuestas
- **Petición**: «ok, sigue». Sigue la idea 11: una revisión antes de exportar con todo lo que conviene mirar antes de mandar el álbum al laboratorio, en una sola hoja.
- **¿Qué más debe revisar?** Todo lo propuesto: fotos no encontradas, casillas vacías y pliegos en blanco, fotos sin colocar y número de pliegos distinto del fijado, además de la ampliación y las caras.
- **¿Cuándo sale?** Al exportar, si hay algo que mirar (como ahora), y a mano con un botón «Revisar» junto a los de exportar, que la abre aunque esté todo bien (y entonces lo dice). Descartadas: salir siempre al exportar, o solo si hay avisos sin botón aparte.
- **¿Qué pasa al pulsar un aviso?** Lleva a ese pliego: cierra la hoja y abre ese pliego en grande con la casilla de la foto elegida (y su foto marcada en la lista). La revisión se vuelve a abrir con «Revisar». Descartado: que la lista solo informe.

### 3. Fuentes analizadas
- `AlbumExportBar.start` y `AlbumResolutionSheet`: al exportar, si hay fotos que se amplían demasiado (`resolutionIssues`) o caras en el corte o el lomo (`faceIssues`), sale una hoja con las dos listas y «Volver / Exportar igualmente».
- Otras cosas que hoy no se avisan al exportar: fotos sin colocar (`unplacedPhotos`), casillas vacías y pliegos en blanco, fotos no encontradas (`missingPhotos`) y número de pliegos distinto del fijado en el álbum.

### 4. Decisiones
- **Motor** (`AlbumReview.items(in:missing:pixels:spreads:)`): una lista de avisos (`Item`: tipo, pliego, foto y casilla), ordenada de más grave a menos y, dentro de cada tipo, por pliego.
  - Tipos: fotos que no se encuentran, ampliación (muy baja y baja), caras, pliegos o páginas en blanco, casillas vacías, fotos sin colocar y número de pliegos.
  - Reutiliza `AlbumExport.issues` y `faceIssues`.
  - La página pegada a la tapa de un pliego de una página no cuenta como en blanco. La portada solo se revisa por fotos que no están, ampliación y caras.
  - Lo que es del álbum entero (sin colocar, número de pliegos) solo sale al revisarlo entero, no al exportar un pliego.
- **App**:
  - `AlbumWorkspace.review(spreads:)` le pasa `missingPhotos` y los tamaños reales;
  - `goTo(_:)` cierra «Todo el álbum», elige el pliego y pide su casilla (`cellToSelect`), que el editor elige después de cambiar de pliego, porque cambiar de pliego borra la selección.
- **Hoja** (`AlbumReviewSheet`, en lugar de `AlbumResolutionSheet`):
  - un apartado por tipo con su explicación y filas pulsables con flecha; si no hay nada, «Todo listo para exportar»;
  - al exportar sale solo si hay algo, con «Volver / Exportar igualmente»;
  - con «Revisar», sale siempre, con «Cerrar»;
  - sin el marco del foco en las filas (salía en la primera).
- **Comprobado con captura** (gancho `album.review=1`, con un pliego duplicado): salen el aviso de ampliación del pliego 1 (153 ppp) y las 6 casillas vacías del duplicado, cada uno con su flecha. La hoja abierta no deja cerrarse sola a la instancia de prueba, así que hay que cerrarla aparte.

### 5. Alternativas descartadas
- Mantener la hoja de antes y añadirle apartados sueltos: la nueva reúne todo con el mismo formato y lleva al sitio.

### 6. Pendiente de comprobar
- A mano: pulsar un aviso y que lleve al pliego con su casilla elegida; «Exportar igualmente».

## 2026-11-29 — Volver a componer el pliego entero desde la pastilla

### 1. La petición tal como se ha entendido
«En la píldora de pliego, si tengo separadas por páginas… ¿no haría falta una opción para volver a trabajar por pliego?»: lo contrario de «Separar en páginas». *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumPagePills.swift` (pastilla del lomo) y `AlbumWorkspace.separateIntoPages` / `spineOptions`.

### 4. Decisiones
- En la pastilla del pliego entero, con el pliego página a página, sale «Componer como pliego entero» (`AlbumWorkspace.joinIntoSpread`): pone la mejor de las composiciones que cruzan el lomo. Con el pliego cruzando, sigue «Separar en páginas». Es un botón u otro, en el mismo sitio.

### 5. Alternativas descartadas
- Dejarlo solo en las ‹ › de la pastilla: ya llevaban a las que cruzan, pero no se veía que era la forma de volver a trabajar por pliego.

### 6. Pendiente de comprobar
- A mano: que el botón cambia entre los dos según el pliego.

## 2026-11-29 — Las flechas del pliego entero no cambiaban nada

### 1. La petición tal como se ha entendido
Tras «Componer como pliego entero», al pulsar las flechas de la pastilla para elegir otra composición no pasaba nada. *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumWorkspace.spineOptions` / `alternatives(forSpread:)` y `AlbumPagePills.loadOptions`. Sondeo con 5 fotos en un 30 × 25: de las 24 «otras composiciones» solo 4 cruzaban el lomo (15 con proporciones), cuando hay 80 (35).

### 4. Decisiones
- Las que cruzan el lomo se buscan entre todas (`alternatives(forSpread:limit: 400)`, que pasa el límite al motor) y se quedan las 24 mejores.
- Las ‹ › de las pastillas (página y pliego entero) quitan de su lista la composición que ya está puesta (misma forma redondeada a mm). Antes, la primera solía ser esa y el primer clic no cambiaba nada.

### 5. Alternativas descartadas
- Empezar la lista en la segunda: si la puesta no era la mejor, se saltaba una buena.

### 6. Pendiente de comprobar
- A mano: recorrer con las flechas las del pliego entero y las de una página.

## 2026-11-29 — División del pliego: hoja entera, 1:1, ⅓-⅔ y ⅔-⅓ (análisis)

### 1. La petición tal como se ha entendido
Cada pliego guarda su **división**:
- **Automática**: lo de ahora y lo que tienen los pliegos que ya existen. El reparto elige entre página a página y cruzar el lomo.
- **Hoja entera**: solo composiciones de lado a lado, que cruzan el lomo.
- **Dos páginas (1:1)**: solo página a página.
- **⅓-⅔** y **⅔-⅓**: el pliego en dos partes, la pequeña de un tercio del ancho y la grande cruzando el lomo.

**Cómo se usa:**
- **Dónde se elige**: en un menú «División» de la pastilla del lomo, que sustituye a los botones «Componer como pliego entero» y «Separar en páginas».
- **Quién la respeta**: el reparto, el número de fotos, las ‹ ›, «al azar», «Ajustar» y las plantillas.
- **Las partes**: en ⅓-⅔ y ⅔-⅓, cada parte se trabaja como una página. Tiene su pastilla («− N +», ‹ ›, al azar, ajustar y plantilla) y su marco. La pastilla del lomo sigue siendo la del pliego entero, para el número total y la división.
- **El lomo**: cae dentro de la parte grande. Al componerla se cuida, como ya se hace en las composiciones que cruzan, que no caigan en el pliegue ni caras ni cortes entre casillas.
- **La línea entre las dos partes** queda fija en un tercio; las guías de dentro de cada parte se siguen arrastrando.
- **Las plantillas de pliego entero** guardan y aplican también la división.

Confirmado: «si». Plan aprobado: «dale».

### 2. Preguntas y respuestas
- **Petición**: «¿y dónde están estas opciones?» (Hoja entera, Dos páginas iguales 1:1, ⅓ a la izquierda y ⅔ a la derecha, ⅔ a la izquierda y ⅓ a la derecha, del editor de Dreambooks). Es la idea 3, que no estaba hecha. «Sí, empieza».
- **¿Se guarda en el pliego o es una acción de un momento?** Se guarda en el pliego, como en Dreambooks: el pliego «es» ⅓-⅔, y el reparto, las ‹ ›, «al azar», las plantillas y el número de fotos la respetan, cada parte con sus fotos. Se cambia en el menú de la pastilla del lomo. Descartado: recomponer una vez y que luego cualquier cosa vuelva a otra composición.
- **¿Cómo se trabaja cada parte en ⅓-⅔?** Como las páginas: cada parte tiene su pastilla («− N +», ‹ ›, al azar, ajustar y plantilla) y su marco, y la del lomo sigue para el pliego entero (número total y cambiar la división). Descartado: una sola pastilla y que el reparto decida cuántas van en cada parte.
- **¿Se arrastra la línea entre la parte de ⅓ y la de ⅔?** No, queda fija en un tercio; las guías de dentro de cada parte sí se arrastran. Descartado: que se arrastre y deje de ser ⅓-⅔ exacto.

### 3. Fuentes analizadas
- `AlbumSpreadLayout`: `.pages(left:right:)` (dos páginas iguales) o `.full(bloque)` (cruza el lomo). Una división ⅓-⅔ cabe ya como `.full` con dos columnas en proporción 1:2 en la raíz, la grande cruzando el lomo.
- Pastilla del lomo: «Componer como pliego entero» y «Separar en páginas». `AlbumSpread.leftCount` (fotos de la izquierda) y el reparto (`ranked`, `spineCost`, que vigila caras y cortes en el pliegue).

### 4. Decisiones
- **Motor**:
  - `AlbumSpreadDivision` (`whole`, `pages`, `oneThird`, `twoThirds`) en `AlbumSpread.division`; `nil` es automática (los álbumes de antes).
  - Un pliego ⅓-⅔ es `.full` con dos columnas en la raíz de un tercio y dos tercios del ancho útil sin la separación (`AlbumSpec.partRects`, `AlbumSpreadLayout.divided`). Así el dibujo, la exportación y los avisos de caras sirven sin cambios.
  - `Planner.part` compone las fotos dentro del rectángulo de una parte (solo composiciones que la llenan), contando caras y cortes en el pliegue si la parte cruza el lomo.
  - `Planner.divided` prueba los repartos entre las dos partes, o el pedido con `leftCount`.
  - `ranked(… division:)`: hoja entera, solo las que cruzan (hasta 12 fotos); dos páginas, solo página a página; ⅓-⅔, `divided`.
  - El reparto (`redistribute`/`solveRun`), `alternatives`, `composed`/`composedOptions` y `emptyLayouts` la respetan.
  - `partOptions` da otras composiciones de una parte, y `replacingPart` la pone sin tocar la otra.
  - La guía de la raíz de un ⅓-⅔ no sale (`guides(_:division:)`).
  - Los pliegos en automática se reparten igual que antes: pasan los tests de siempre (323).
- **Plantillas**: la de pliego entero guarda la división y la aplica; la de álbum la guarda por pliego.
- **App**:
  - `setDivision` guarda la división y pone la mejor composición que la cumple (entre todas, no solo las 24 primeras).
  - `setLayout` devuelve la línea al tercio si un retoque la movió (igualar, ajustar), y vuelve a automática si se pone una composición que no la cumple.
  - En ⅓-⅔, las funciones de página (número de fotos, otras composiciones, ajustar, plantilla, guardar y aplicar composiciones) trabajan con la parte (`sideBlock`, `replacingSide`). Ajustar una parte usa la proporción exacta de las fotos.
- **Pastillas**:
  - en ⅓-⅔, una por parte («Parte izquierda / derecha»), con su marco y en su centro;
  - la del lomo (franja del lomo, dentro de la parte grande) sigue siendo la del pliego entero;
  - el menú «División», con las cinco opciones con icono y marca en la elegida, sustituye a «Componer como pliego entero» y «Separar en páginas» (se quitan esas dos funciones).
- **Comprobado con ganchos, capturas y el JSON guardado**: ⅓-⅔ queda como dos columnas 192:384 mm con 2 y 4 fotos, la izquierda de un tercio; ⅔-⅓, al revés, con el menú a la vista.

### 5. Alternativas descartadas
- **Un tipo de composición nuevo para ⅓-⅔**: habría que tocar el dibujo, la exportación, los avisos y las guías. Con dos columnas en la raíz todo sirve igual.
- **Que la línea entre las partes se arrastre**: descartado por el usuario; queda fija.

### 6. Pendiente de comprobar
- A mano: el menú «División» y las pastillas de cada parte.
- En ⅔-⅓ de la prueba el perro queda en el lomo: el motor protege las caras de personas pero no las de animales (ya está apuntado como pendiente: proteger lo importante que no sea una cara).

## 2026-11-29 — La división se guarda sin recomponer el pliego

### 1. La petición tal como se ha entendido
«De tener páginas con unas distribuciones, al pasar a pliego o a hoja entera… ¿es necesario que redistribuya? ¿O puede mantener lo actual hasta que yo quiera que cambie?». *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumWorkspace.setDivision` y `setLayout`.

### 4. Decisiones
- `setDivision` solo guarda la división (y olvida el número de fotos de la izquierda si la composición de ahora no la cumple). El pliego se queda tal cual.
- La división se aplica en la siguiente composición que se pida: ‹ › o al azar de la pastilla del lomo, el número de fotos o repartir. Todas esas ya la respetan.
- `setLayout` ya no devuelve la división a automática cuando la composición no la cumple, porque así un retoque (mover una guía, encuadrar) no la borra. Solo devuelve la línea de un ⅓-⅔ a su tercio.
- El globo de «División» lo explica.

### 5. Alternativas descartadas
- Recomponer al elegir la división (como estaba): cambiaba una composición que podía gustar.

### 6. Pendiente de comprobar
- A mano: elegir una división y que nada cambie hasta pulsar ‹ › o al azar.

## 2026-11-29 — Publicar la versión 3.37.0 (rama `editor-pastillas`)

### 1. La petición tal como se ha entendido
«commit, push y release» de todo lo hecho en la rama `editor-pastillas`: pastillas por página y fila del pliego simplificada, plantillas propias, mover y duplicar pliegos, todo el álbum, revisión antes de exportar y división del pliego.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `CHANGELOG.md`, `README.md`, `project.yml` y `CaobaCore.swift`.

### 4. Decisiones
- Versión 3.37.0, una menor (funciones nuevas), con seis puntos en el CHANGELOG y el apartado del Álbum del README al día.
- Se hace commit en la rama, se pasa a `main` sin mezcla (avance directo, porque `main` no ha cambiado desde que se abrió la rama) y se publica desde `main`. La rama se deja.
- La web no cambia: su captura del Álbum sigue valiendo para presentar el módulo.

### 5. Alternativas descartadas
- Publicar desde la rama: las releases salen siempre de `main`.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-29 — Al dividir en dos páginas no salían las pastillas de cada página

### 1. La petición tal como se ha entendido
Antes de publicar, el usuario vio un fallo: al dividir en dos páginas un pliego que cruzaba el lomo, no salían las pastillas de cada página, y las ‹ › de la pastilla del lomo seguían recorriendo composiciones que cruzan («4/24»). *(Arreglo claro, hecho directamente; corrige el bloque «La división se guarda sin recomponer el pliego».)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumWorkspace.setDivision` y `AlbumPagePills` (`key(for:)`, `loadOptions`).

### 4. Decisiones
- **Dos fallos**:
  - la lista de las ‹ › se guardaba sin la división, así que al cambiarla seguía la de antes;
  - «mantener lo actual» no puede valer cuando la composición no cabe en la división, como una que cruza el lomo pasada a dos páginas.
- **`AlbumSpreadLayout.converted(to:spec:)` conserva lo que se puede**:
  - dos páginas a hoja entera: unidas tal cual, en dos columnas;
  - páginas o partes a ⅓-⅔ o ⅔-⅓: cada una con su composición y el ancho nuevo;
  - a automática: igual.
- **Si no se puede, `setDivision` recompone** con la mejor que cumple la división, como al principio.
- **Las ‹ › y «al azar» del lomo**, con una división elegida, recorren las composiciones que la cumplen (entre todas); en automática, las que cruzan. La lista se rehace al cambiar la división.
- **Comprobado con ganchos, capturas y el JSON guardado**: el pliego 4 (cruzaba) pasa a dos páginas y sale la pastilla «Página izquierda»; el pliego 1 (páginas) pasa a hoja entera con dos columnas de 280 mm, sus dos composiciones tal cual. Test de `converted`.
- El CHANGELOG de la 3.37.0 se corrige para decir que se conserva si se puede.

### 5. Alternativas descartadas
- Dejar siempre el pliego como estaba hasta pulsar ‹ ›: es lo que dio el fallo, porque una composición que no cabe en la división dejaba las pastillas sin sentido.

### 6. Pendiente de comprobar
- A mano: cambiar entre divisiones y ver que se conserva o se recompone como se espera.

## 2026-11-29 — Publicación de la 3.37.0: `main` sustituido en GitHub

### 1. La petición tal como se ha entendido
«Vale, ahora sí, commit, push y release», tras arreglar la división. Al publicar, el push de `main` no entró: el primer intento (parado por el usuario) ya había subido el commit `fe28015` sin el arreglo, y en local ese commit se había rehecho con el arreglo (`e278d20`).

### 2. Preguntas y respuestas
- **¿Cómo se deja?** «Sustituir en GitHub»: subir `e278d20` forzando, pero solo si GitHub seguía en `fe28015`. Descartado: un commit nuevo encima, que dejaba dos commits de la 3.37.0 y la etiqueta fuera de `main`.

### 3. Fuentes analizadas
- `git log` de `main` local y de `origin/main`, la etiqueta `v3.37.0` y las releases de GitHub.

### 4. Decisiones
- `git push --force-with-lease=main:fe28015 origin main`: `main` en GitHub queda en `e278d20`, que es de donde salió el DMG y adonde apunta `v3.37.0`.
- Release 3.36.0 borrada (su etiqueta se queda); `gh` vuelve a la cuenta de EDISA; la rama `editor-pastillas` se pone en `e278d20`.

### 5. Alternativas descartadas
- Un commit nuevo encima de `fe28015` (ver arriba).

### 6. Pendiente de comprobar
- Nada. Este bloque queda sin commit hasta la próxima vez.

## 2026-11-29 — Alinear los cortes casi alineados en el reparto (análisis)

### 1. La petición tal como se ha entendido
Que CAOBA no deje cortes casi alineados en lo que genera.
- **Qué se alinea**: dos cortes entre casillas (separaciones horizontales de columnas vecinas, o verticales de filas vecinas) que queden a menos de una medida de seguridad se ponen exactamente alineados. Vale dentro de la misma página y de una página a la otra.
- **Si no se puede**: cuando alinearlos deformaría de más alguna foto, se separan hasta esa medida, para que se vea que no van alineados a propósito.
- **La medida**: es una opción del tipo de álbum (y de «Ajustes del álbum»). Por defecto, un 4 % del alto de la página (12 mm en un 30 × 30, 8 mm en un 20 × 20), y el usuario puede cambiarla.
- **Cuándo**: en todo lo que genera CAOBA, que es el reparto, las otras composiciones (‹ › y al azar), la división, «Ajustar a las fotos» y las plantillas. Lo que se mueve a mano no se toca, y los pliegos libres tampoco.

Confirmado: «si». Plan aprobado: «dale» (con alineación antes que proporción exacta).

### 2. Preguntas y respuestas
- **Petición** (con captura: la separación horizontal de dos columnas vecinas, desplazada unos milímetros): «cuando se hace reparto automático y regenera distribuciones, hay que tener en cuenta un margen de seguridad para que no pase esto de que dos ejes que deberían ir seguidos queden con una diferencia mínima; hay que calcular una medida de seguridad para que se alineen».
- **¿Qué se hace con dos cortes casi alineados?** Alinearlos: se ponen exactamente a la misma altura (o en la misma vertical) y las casillas cambian unos milímetros. Si no pueden moverse sin deformar de más una foto, se separan lo suficiente para que se vea claramente que no van alineados. Descartadas: solo evitar esas composiciones, o las dos cosas.
- **¿A partir de qué diferencia se alinea?** Proporcional al álbum, con un valor por defecto en el tipo de álbum que el usuario puede cambiar («con un valor por defecto en el tipo de álbum pero que el usuario puede cambiar»). Por defecto, un 4 % del alto de la página (12 mm en un 30 × 30, 8 mm en un 20 × 20). Descartadas: 5, 10 o 15 mm fijos.
- **¿Qué cortes se alinean entre sí?** Dentro de la misma página (columnas o filas vecinas) y de una página a la otra (al abrir el álbum se ven juntos). Descartado: los marcos de los pliegos libres.
- **¿Cuándo se alinean?** En todo lo que genera CAOBA: el reparto, las otras composiciones (‹ › y al azar), la división, «Ajustar a las fotos» y las plantillas. Lo que se mueve a mano (guías) no se toca; ahí manda el imán de siempre. Descartado: solo el reparto.

### 3. Fuentes analizadas
- `AlbumAutoLayout.candidates` / `build`: las partes de cada fila o columna salen de la proporción de cada foto (galería justificada), así que dos columnas vecinas cortan a alturas que casi nunca coinciden. `AlbumPrintRatios.solve` hace lo mismo con las proporciones de copia.
- Al arrastrar guías ya hay imán (`AlbumFree`, guías), pero en el reparto no.

### 4. Decisiones
- **La medida**: `AlbumSpec.alignMM` (opcional) y `alignToleranceMM`, que vale esa medida o el 4 % del alto de la página. Los álbumes y tipos de antes no la tienen y usan el 4 %. En el formulario del tipo y en «Ajustes del álbum» hay un campo «Alinear cortes» (0-40 mm) con «Por defecto». Cambiarla reparte de nuevo los pliegos sin candado.
- **`AlbumSpreadLayout.aligningCuts`** (`AlbumAlignment.swift`):
  - busca parejas de guías de corte del mismo sentido, una al lado de la otra (sus tramos no se pisan, así que no son de la misma fila o columna), a más de 0,3 mm y a menos de la medida;
  - las lleva a la mitad, o a donde está la otra si solo una se puede mover, con el mismo mover guías de siempre;
  - si una no llega (su tope por el mínimo de casilla) o una foto pasaría a una casilla de la orientación contraria, la aleja hasta la medida;
  - vale de página a página, porque las guías de las dos páginas se comparan juntas;
  - nunca mueve la línea de un ⅓-⅔ ni toca los pliegos libres.
- **Dónde se aplica**:
  - en `Planner.finish`, por donde salen todas las composiciones del reparto, las otras composiciones, la división y `composed`/`emptyLayouts`, antes de quitar las repetidas;
  - en `pageOptions`, dentro de la página;
  - en la plantilla de álbum (`AlbumTemplate.apply`);
  - en la app, al poner otra composición en una página, «Ajustar a las fotos», plantillas de collage y propias, con `movable` solo en la página que cambia, que se alinea a la otra sin tocarla.
- **Con «mantener las proporciones», la alineación manda**: alguna casilla puede quedar a unos milímetros de su proporción exacta.
- **Comprobado**:
  - tests: alinea a 5 mm y no a 30, de página a página, solo la página que se puede mover, la medida es del álbum, y un reparto de 30 fotos variadas no deja ningún par casi alineado;
  - captura de todo el álbum de muestra, con los cortes vecinos alineados;
  - los tests de antes siguen pasando.

### 5. Alternativas descartadas
- **Evitar las composiciones con cortes casi alineados sin tocar las medidas**: descartado por el usuario.
- **Una medida fija en mm**: el usuario la quiso proporcional y editable.

### 6. Pendiente de comprobar
- A mano: cambiar la medida en el tipo o en «Ajustes del álbum» y repartir.
- El test del ritmo «el ruido sin ritmo no se considera fiable» (`RhythmTests`) falló una vez y pasó tres veces seguidas: genera ruido sin semilla fija y a veces sale algo parecido a un ritmo. No tiene que ver con esto; convendría fijarle la semilla.

## 2026-11-29 — Botones en la fila del pliego para fijar las pastillas

### 1. La petición tal como se ha entendido
«En esta zona de la barra pon botones de información del pliego y páginas (si están divididas) que al pulsar abran la misma pastilla que al posicionarse con el cursor». *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumView.spreadRow`, `AlbumPagePills` (cómo se elige la pastilla que se ve).

### 4. Decisiones
- **En el hueco central de la fila del pliego**, unos botones con las partes del pliego (`AlbumPagePills.zones`):
  - con dos páginas o en ⅓-⅔, «Página izquierda / Pliego entero / Página derecha» o «Parte izquierda / … / Parte derecha»;
  - si el pliego cruza el lomo o es libre, solo «Pliego entero»;
  - en un pliego de una página, solo esa página.
- **Al pulsar uno**, su pastilla queda fija (`AlbumWorkspace.pinnedPill`) con su marco, sin pasar el ratón. El botón se ve en rojo. Se quita al pulsarlo otra vez o al cambiar de pliego, y si esa parte deja de existir (por ejemplo, el pliego pasa a cruzar el lomo) se ignora.
- Con una pastilla fijada, manda esa sobre la del ratón.
- Comprobado con captura (gancho `album.pin=left`).

### 5. Alternativas descartadas
- Que pasar el ratón por los botones también enseñe la pastilla: se pidió al pulsar.

### 6. Pendiente de comprobar
- A mano: fijar y quitar, y que al cambiar de pliego se quite.

## 2026-11-29 — Cambiar las fotos de una página no recompone la otra

### 1. La petición tal como se ha entendido
«Si tengo esto, y elimino una foto de la página derecha… me cambia la distribución de la página izquierda, ¿por qué?». *(Arreglo claro, hecho directamente.)*

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumWorkspace.setPageCount` → `setPhotoCount(_:forSpread:leftCount:)`: a mano compone el pliego entero (`composed`) y en automático lo reparte (`solveRun` con `ranked(… leftCount:)`), que elige la mejor composición de las dos páginas juntas.

### 4. Decisiones
- **La causa**: pedir otro número de fotos en una página rehacía las dos páginas, aunque la otra tuviera exactamente las mismas fotos.
- **`AlbumSpreadLayout.keepingUnchangedSides(from:spec:division:info:)`**: tras recomponer, la página (o parte de un ⅓-⅔) que sigue con las mismas fotos en el mismo orden recupera su composición y su encuadre de antes. La otra alinea sus cortes con ella (`aligningCuts` con `movable` solo en la que cambia).
- **Se aplica** en el reparto cuando el pliego tiene fotos pedidas por página, y a mano en `setPhotoCount` con `leftCount`.
- **Si cambian las dos** (subir la izquierda hace pasar una foto de la derecha a la izquierda), se recomponen las dos, porque no hay otra.
- Test: la derecha de 3 a 2 deja la izquierda igual casilla por casilla, en automático y a mano.

### 5. Alternativas descartadas
- Recomponer solo la página con el «−» sin pasar por el reparto: en automático la foto que sobra tiene que correr a los siguientes pliegos, y eso lo hace el reparto.

### 6. Pendiente de comprobar
- A mano: quitar y poner fotos en una página y que la otra no cambie.

## 2026-11-29 — Publicar la versión 3.38.0

### 1. La petición tal como se ha entendido
«ok, commit, push y release» con los cortes alineados, los botones de las pastillas y que cambiar una página no toque la otra.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `CHANGELOG.md`, `README.md`, `project.yml` y `CaobaCore.swift`.

### 4. Decisiones
- Versión 3.38.0, una menor (funciones nuevas), con tres puntos en el CHANGELOG y uno en el README. Se publica desde `main`; la rama `editor-pastillas` se pone al día.

### 5. Alternativas descartadas
- Ninguna.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-29 — Atajos de teclado en el editor del álbum (análisis)

### 1. La petición tal como se ha entendido
Atajos de teclado para la composición, sobre la parte activa: la pastilla fijada; si no hay, la que está a la vista con el ratón; si no, la página de la casilla elegida; y si tampoco, el pliego entero.

| Tecla | Hace |
|---|---|
| + / − | una foto más o menos |
| [ / ] | composición anterior o siguiente |
| R | otra al azar |
| A | ajustar a las fotos |
| T | abrir las plantillas |

- Hacen lo mismo que los botones de esa pastilla y se ven en sus globos de ayuda, por ejemplo «(R)».
- ← y → siguen siendo pliego anterior y siguiente.
- No hacen nada mientras se escribe en un campo ni con una hoja o un diálogo abiertos.

Confirmado: «si». Plan aprobado: «dale».

### 2. Preguntas y respuestas
- **Petición**: «sigue con las fases». Se elige la idea 12, atajos de teclado.
- **¿Qué atajos?** Los de composición: más y menos fotos, composición anterior y siguiente, al azar, ajustar a las fotos y plantillas, sobre la parte activa (página o pliego entero). Descartados (por ahora): elegir la parte activa con teclas, los del pliego (candado, sangre, todo el álbum, añadir, duplicar) y los de la casilla elegida.
- **¿Sobre qué parte actúan?** La pastilla que se ve: la fijada con los botones de la fila; si no hay, la que está a la vista con el ratón; si no, la página de la casilla elegida; y si tampoco, el pliego entero. Descartado: siempre el pliego entero.
- **¿Qué teclas?** Teclas sueltas: + / − (una foto más o menos), [ / ] (composición anterior o siguiente), R (otra al azar), A (ajustar a las fotos) y T (plantillas). ← y → siguen siendo pliego anterior y siguiente. Descartado: todas con ⌥.

### 3. Fuentes analizadas
- Atajos que hay en el módulo Álbum: ← y → (pliego anterior y siguiente, en la fila del pliego), Borrar (quitar de la lista la foto elegida), Esc (salir del encuadre) y ⌘Z / ⇧⌘Z (deshacer).

### 4. Decisiones
- **Las teclas** se leen con un monitor de eventos del lienzo (`SpreadEditorCanvas.installKeyMonitor`), por el carácter que llega (`AlbumPillCommand(key:)`). Así «[» y «]» valen aunque en el teclado español se escriban con ⌥. Se aceptan también «=» para «+» y «−» para «-».
- **No cuentan** con ⌘ o ⌃, mientras se escribe en un campo (el que tiene el teclado es un `NSText`), con una hoja abierta, en la portada ni mientras se encuadra.
- **La orden pasa por `AlbumWorkspace.pillCommand`** y la hace `AlbumPagePills` sobre la parte activa (`activeZone`): la fijada, la del ratón, la página de la casilla elegida o el pliego entero. Usa las mismas funciones que los botones (`changeCount`, `browse`, `shuffle`, `fitToPhotos`, abrir plantillas), sin duplicar código.
- **Los globos** de esos botones llevan su tecla: «Al azar (R)», «Composición anterior ([)»…
- **Comprobado con un gancho** (`album.pin=left` y `album.key=+`): el pliego 3 pasa de 2·4 a 3·4 y la derecha se queda igual.

### 5. Alternativas descartadas
- **Atajos de botón de SwiftUI sin modificadores**: no reconocen «[» o «]» cuando el teclado pide ⌥ para escribirlos.
- **Atajos del pliego y de la casilla**: el usuario solo quiso los de composición por ahora.

### 6. Pendiente de comprobar
- A mano: cada tecla con la página bajo el ratón, con una pastilla fijada y sin ninguna (pliego entero).

## 2026-11-29 — Textos en el pliego (análisis)

### 1. La petición tal como se ha entendido
Cajas de texto sueltas encima de cualquier pliego (con rejilla o libre) y de la portada.
- **Dónde van**: en cualquier sitio, sobre una foto o sobre el blanco. Se mueven y se estiran con imán (corte, margen de seguridad, lomo, centros y bordes de las fotos), como los marcos libres. No cambian la composición, y el reparto no las toca.
- **Cómo se ponen**: «Añadir texto», en la pastilla del pliego o con clic derecho en el pliego.
- **Cómo se escribe**: doble clic en la caja para escribir encima, en el propio pliego.
- **Barra del texto**: al elegir la caja sale una barra junto a ella con:
  - tipo de letra (las fuentes del Mac, con buscador) y tamaño en puntos de imprenta;
  - color (negro, blanco o el selector de macOS);
  - alineación (izquierda, centro o derecha), negrita, cursiva e interlineado;
  - giro (horizontal o vertical hacia cada lado, para el lomo de la portada);
  - insertar {sesion} o {fecha_sesion}, que se cambian por el nombre y la fecha de la sesión al verse y al exportar;
  - estilos guardados con nombre («Título», «Pie»…): guardar el del texto o aplicar uno. Valen para cualquier álbum, como las plantillas.
- **Además**:
  - el menú de la caja: traer al frente o al fondo, duplicar y borrar;
  - se exportan dibujados a la resolución del álbum, igual que las fotos;
  - la revisión antes de exportar avisa de un texto fuera del margen de seguridad o en la franja del lomo;
  - las plantillas de pliego y de álbum guardan también sus textos.

Confirmado: «si». Plan en tres tandas aprobado: «dale».

### 2. Preguntas y respuestas
- **Petición**: «más fases». Se elige la idea 7: cajas de texto (títulos, nombres, fecha) en la portada y los pliegos.
- **¿Cómo van?** Cajas sueltas encima: una caja que se pone en cualquier sitio (sobre una foto o sobre el blanco), se mueve y se estira con imán, en cualquier pliego (con rejilla o libre) y en la portada, sin tocar la composición. Descartadas: casillas de texto dentro de la rejilla, o las dos cosas.
- **¿Qué se puede elegir del aspecto?** Todo lo propuesto: tipo de letra (cualquier fuente instalada, con buscador) y tamaño en puntos de imprenta; color (selector de macOS, con negro y blanco a mano); alineación, negrita, cursiva e interlineado; y estilos guardados con nombre («Título», «Pie»…) para otros textos y álbumes.
- **¿Cómo se escribe y se edita?** En el pliego y con una barra: «Añadir texto» (en la pastilla del pliego o con clic derecho) pone una caja; doble clic para escribir encima, en el propio pliego; al elegirla, una barra junto a ella con fuente, tamaño, color, alineación, estilo y «Estilos». Descartado: escribir solo en un panel aparte.
- **¿Se pueden girar?** 90° a cada lado: horizontal, o vertical leyendo de abajo arriba o de arriba abajo (como en los lomos de los libros), para el lomo de la portada y textos de lado. Descartados: giro libre, o sin girar.
- **¿Llevan datos que se rellenan solos?** Sí: {sesion} y {fecha_sesion} (como en Contact Sheet), que se cambian por el nombre y la fecha de la sesión al verse y al exportar; un menú en la barra del texto los inserta. Descartado: texto siempre fijo.

### 3. Fuentes analizadas
- `AlbumSpread` / `AlbumSpreadLayout`: hoy un pliego solo tiene casillas de foto (rejilla o marcos libres, `AlbumFreeItem`).
- `AlbumExport`: dibuja cada pieza con Core Graphics a la resolución del álbum; los textos tendrían que dibujarse ahí también.
- Pliego libre (`AlbumFree.swift`): marcos que se mueven y se estiran con imán, un buen modelo para cajas sueltas.

### 4. Decisiones
- **Tanda 1 (motor, hecha)**:
  - **Modelo**: `AlbumText` (texto, rectángulo en mm del pliego, `AlbumTextStyle` y giro `none/up/down`) en `AlbumSpread.texts`; los de antes se leen sin textos. `AlbumTextStyle` guarda familia de letra, puntos de imprenta, `AlbumColor` sRGB, alineación, negrita, cursiva e interlineado.
  - **Variables**: `resolved(session:)` cambia `{sesion}` y `{fecha_sesion}` (`RenameSession`, como en el Slideshow).
  - **Dibujo** (`AlbumTextRenderer`): Core Text, con la fuente por familia y rasgos (si no hay esa variante, la más parecida), puntos a mm (1 pt = 25,4/72 mm), centrado en vertical, girado 90° si toca y cortado si no cabe. Es el mismo para la pantalla y para la exportación.
  - **Exportación**: dibuja los textos encima de las fotos (también en la portada), con la sesión de las fotos (`AlbumWorkspace.photoSession`).
  - **Revisión**: aviso `.textOutside` (fuera del margen de seguridad o en la franja del lomo, salvo en la portada), en un apartado propio de la hoja.
  - **Plantillas**: las de pliego entero y las de álbum (también la portada) guardan los textos y los aplican en proporción, con ids nuevos.
  - Tests: guardar y leer, variables, puntos a mm, que el texto sale en el JPEG exportado, avisos de la revisión y textos en las plantillas (333 en total).
- **Tanda 2 (en el pliego, hecha)**:
  - **Funciones** (`AlbumWorkspace`): `addText` (en el centro o donde se hizo clic derecho, con el estilo del último texto del pliego; queda elegida y escribiendo), `updateText`, `removeText`, `duplicateText` y `reorderText`, todas con deshacer. También valen en la portada.
  - **Capa del lienzo** (`AlbumTextLayer`, encima de las fotos): clic para elegir; arrastrar para mover y 8 tiradores para estirar, con el imán de los marcos libres generalizado (`AlbumSpreadLayout.snapping` / `resizing`) y las líneas de `AlbumSpread.textSnapLines` (corte, sangrado, margen, lomo, centros y bordes de casillas y de los demás textos; ⌘ sin imán).
  - **Escribir**: doble clic abre un campo encima con la misma letra a la escala del pliego; al salir se guarda (vacío, se borra).
  - **Menú de la caja**: editar, al frente, al fondo, duplicar y borrar. Con un texto elegido, Borrar lo quita y Esc lo suelta.
  - **Añadir**: botón «Añadir texto» en la pastilla del pliego entero y «Añadir texto aquí» en el clic derecho (fondo, casillas y marcos libres).
  - **Miniaturas**: la fila de pliegos, la portada y «Todo el álbum» dibujan también los textos (`AlbumTextView`, Core Text como al exportar).
  - **Comprobado con captura** (gancho `album.addtext=…`): el texto sale en el centro con su letra y sus tiradores, y se guarda en el álbum.
- **Tanda 3 (barra y estilos, hecha)**:
  - **Barra del texto** (`AlbumTextToolbar`, encima de la caja elegida o debajo si no cabe):
    - fuente con buscador (`AlbumFontPicker`, las familias del Mac escritas con su letra);
    - tamaño en puntos (de 1 en 1);
    - color (negro, blanco o `ColorPicker` sRGB);
    - alineación, negrita y cursiva, interlineado (0,8 a 2) y giro;
    - insertar {sesion} o {fecha_sesion};
    - «Estilos»: aplicar uno guardado o «Guardar este estilo…».
    - Cada cambio se deshace con ⌘Z.
  - **Estilos guardados**: en `AlbumTemplateStore.textStyles` (misma preferencia y mismo fichero de exportar que las plantillas). Se renombran y se borran en Ajustes › Álbumes › Mis plantillas › Estilos de texto.
  - **Lectura de lo guardado antes**: se encontró que las plantillas guardadas con la 3.37 / 3.38 no se habrían podido leer al añadir los textos, porque la lectura automática de Swift exige todos los campos, y se habrían perdido todas. Ahora `AlbumCompositionTemplate`, `AlbumTemplate` y `AlbumTemplate.Spread` (y el `Saved` del almacén) se leen con valores por defecto. Test con una plantilla sin textos.
  - **Durante las pruebas**, el modo automático bloqueó un borrado de la clave `caoba.album.userTemplates` de las preferencias que iba en la limpieza: el usuario puede tener ya plantillas propias ahí. No se volverá a borrar esa clave.
  - **Comprobado con captura**: la barra sale encima del texto elegido con todos sus controles.

### 5. Alternativas descartadas
- **Casillas de texto en la rejilla**: descartado por el usuario; cajas sueltas encima.
- **Dibujar el texto en pantalla con `Text` de SwiftUI**: no saldría igual que al exportar (otro motor de composición). Se usa Core Text en los dos sitios.
- **Atajos de botón de SwiftUI para escribir**: se escribe en un campo encima de la caja, con la misma letra.

### 6. Pendiente de comprobar
- **A mano**: escribir con doble clic, mover, estirar, la barra entera (sobre todo el selector de fuentes y el de color) y los estilos guardados.
- **{sesion} y {fecha_sesion}** solo se rellenan con fotos de una sesión (en la carpeta de pruebas se ven tal cual).



## 2026-11-29 — Varios cambios: lista ordenada, pastillas solo con botones y más (análisis)

### 1. La petición tal como se ha entendido
1. **Soltar una foto en un pliego con varias casillas vacías**: va a la casilla vacía cuya forma encaja mejor con la proporción de la foto (una vertical, a la más vertical), y no a la primera.
2. **Pastillas solo con los botones de la barra**: pasar el ratón ya no saca pastillas ni marca la página. Al fijar una con su botón sale solo la pastilla, sin marco ni velo. Los atajos de teclado actúan sobre la fijada; si no hay, sobre la página de la casilla elegida o el pliego entero.
3. **Checks en la barra inferior**: «Reglas» y «Zona de corte» (el rayado del sangrado y las líneas del margen de seguridad), para mostrarlas u ocultarlas. Se recuerdan.
4. **La lista de fotos puede ser más ancha**: se puede arrastrar bastante más hacia la derecha.
5. **Miniaturas más grandes**: el control de tamaño llega más lejos.
6. **Fotos que sobran al restar** (a mano): salen del álbum, en vez de quedarse en la lista con «?» sin colocar. En automático siguen pasando a los pliegos siguientes, como ahora.
7. **La lista se ve siempre ordenada** por nombre o por fecha, según el menú de ordenar.
   - Es solo una vista: el orden del álbum es el de los pliegos y el reparto lo respeta, salvo en «Otra distribución» con el orden que puede cambiar.
   - Ya no se arrastra entre fotos de la lista, ni encima de otra.
   - Para cambiar una foto por otra, se arrastra desde la lista a la casilla del pliego.
   - Una foto que se mete en el álbum entra en su sitio según ese orden.

Confirmado: «si». Plan aprobado: «dale».

### 2. Preguntas y respuestas
- **Petición** (lista pegada por el usuario):
  1. al arrastrar una foto a un pliego con varias casillas vacías, no asignarla a la primera sin antes comprobar si hay alguna que encaje con la proporción de la foto, y priorizar esa;
  2. no mostrar el sombreado de la página al posicionar el cursor sobre la zona;
  3. quitar el activar pastillas con la posición del cursor: se usarán los botones de la barra inferior;
  4. en esa barra inferior, checks rápidos para mostrar u ocultar las reglas y la zona de corte;
  5. permitir aumentar más hacia la derecha la zona de fotos del álbum;
  6. permitir más tamaño de las miniaturas con el slider;
  7. cuando se restan fotos de un pliego o página y ya no se muestran, ahora aparecen marcadas con un «?» en la lista; deberían quitarse directamente del álbum;
  8. «un cambio importante: las fotos del álbum siempre se van a mostrar ordenadas por lo que elija el usuario, nombre o fecha. Quitamos el que se pueda arrastrar y soltar fotos entre otras y queden con ese orden. De este modo ahí siempre tenemos la vista ordenada. Reemplazar una foto por otra será arrastrando desde la foto del álbum a la casilla del pliego que quiero cambiar.»
- **¿El orden del álbum (el del reparto) es el de la lista?** «Si en el reparto no indico que puede cambiar el orden, sigue el de los pliegos»: la lista es solo una vista ordenada; el orden del álbum es el de los pliegos (lo que se mueva a mano), y el reparto lo respeta salvo en «Otra distribución» con el orden que puede cambiar. Descartado: que el álbum siga siempre el orden de la lista.
- **¿Qué muestra u oculta el check de «zona de corte»?** El rayado rojo del sangrado y las líneas grises del margen de seguridad; sin ellas se ve el pliego limpio. Descartados: solo el sangrado, o recortar a la medida final.
- **Al fijar una pastilla con su botón, ¿se marca la parte?** Nada: ni marco ni velo; basta con la pastilla y el botón en rojo. Descartados: un marco fino, o marco y velo como ahora.

### 3. Fuentes analizadas
- `AlbumPhotoPicker` (lista, franjas para soltar entre dos, menú de ordenar, control de tamaño 50-160), `AlbumPagePills` (pastilla por zona del ratón, velo y marco), fila del pliego, `AlbumView` (ancho máximo de la lista 380), `AlbumWorkspace.dropOnSpread` (primera casilla vacía), `setPhotoCount` a mano (las que sobran quedan sin colocar).

### 4. Decisiones
- **Casilla que mejor encaja** (`AlbumLayout.bestEmptyCell(for:spec:)` en CaobaCore): entre las casillas vacías se elige la de proporción más parecida a la de la foto, comparando en escala logarítmica (así una 2:3 y una 3:2 quedan igual de lejos de una cuadrada). La usan soltar en un pliego y meter con el círculo. Si la foto no tiene medidas, la primera vacía, como antes.
- **Pastillas solo con botones**: fuera del lienzo el seguimiento del ratón (`onContinuousHover`) y, de `AlbumPagePills`, la zona bajo el ratón, el velo y el marco. Se ve la pastilla que pide la plantilla, la forzada o la fijada. La «zona activa» de los atajos es: la fijada → la página de la casilla elegida → el pliego entero.
- **Checks «Reglas» y «Zona de corte»** en la fila del pliego, en el sitio del antiguo botón de reglas. La zona de corte se guarda en `album.cutZone` (`SpreadEditorCanvas.cutZoneKey`) y, si está apagada, el fondo no pinta el rayado ni el lienzo las líneas del margen de seguridad. No afecta a lo exportado.
- **Zona de corte apagada → fotos recortadas a la línea de corte** (arreglo claro, hecho directamente, a raíz de una captura del usuario): sin el check, lo que una foto a sangre sobresale del corte no se ve; el pliego se ve como quedará. Se hace con una máscara sobre las fotos del lienzo.
- **Borrar quita la casilla elegida** (arreglo claro, hecho directamente): la tecla Borrar (o Supr) hace lo mismo que «Quitar casilla» del menú, si se puede quitar. Para no chocar con Borrar en la lista (que quita la foto elegida de la lista), la casilla solo se borra si la lista no tiene el foco (`AlbumWorkspace.listFocused`).
- **Un solo borde en la lista** (arreglo claro, hecho directamente): al elegir una casilla, la lista suelta su foto elegida y el foco, marca con el borde la foto de la casilla y se desplaza hasta ella. Si se elige una foto en la lista, el borde va solo a esa. Descartado: que convivan los dos bordes (el de la lista y el de la casilla), que es lo que confundía.
- **Meter una foto con el círculo llena primero los huecos de los primeros pliegos** (arreglo claro, hecho directamente): la casilla vacía se buscaba primero en el pliego que se ve y luego en los demás, así que la foto acababa en el pliego elegido aunque hubiera huecos antes. Ahora se busca por orden desde el primer pliego (y, dentro de él, la casilla que mejor encaja). Sigue la excepción del pliego libre a la vista, donde la foto entra suelta en él.
- **Lista más ancha**: hasta 900 pt al arrastrar. Para que no abra ya ancha, el pliego tiene preferencia de sitio (`layoutPriority(1)`, mínimo 560) y la lista empieza en su ancho mínimo. «Pliego N de M» no se parte en varias líneas.
- **Miniaturas**: el control va de 50 a 300 pt; por encima de 180 se piden miniaturas de 640 px para que no se vean borrosas.
- **Restar a mano**: las fotos que ya no caben salen de `doc.photos` (dejan de ser del álbum). En automático no cambia nada: pasan a los pliegos siguientes.
- **Lista ordenada**: `photoList` devuelve siempre la lista ordenada (por nombre o, con `listSortByDate`, por fecha). Ordenar solo cambia esa preferencia y no toca el orden del álbum. Al meter una foto (círculo, «todas») entra en su sitio según ese orden. Fuera las franjas para soltar entre fotos, soltar una foto encima de otra para cambiarlas y el aviso de cruzar un límite de pliego.
- **Textos nuevos** traducidos al inglés en el catálogo, añadidos sin reordenar el fichero.

### 5. Alternativas descartadas
- **Elegir la casilla por área** (la más grande): una foto vertical podía acabar en una casilla apaisada grande y recortarse mucho; la proporción es lo que evita el recorte.
- **Mantener el ratón como forma secundaria de sacar pastillas**: el usuario quería quitarlo; con dos formas convivía la confusión de qué pastilla manda.
- **Un solo check para reglas y zona de corte**: son cosas distintas (medir frente a ver el límite de corte); con dos checks se elige cada una.
- **Ancho ideal de la lista con `idealWidth`**: el `HSplitView` no lo respeta y abría la lista a casi 900 pt, aplastando el pliego; se resolvió dándole preferencia al pliego.
- **Que el orden de la lista mande en el álbum**: descartado por el usuario; el orden del álbum es el de los pliegos.
- **Dejar las fotos sobrantes con «?»**: es lo que había y lo que se pidió quitar.

### 6. Pendiente de comprobar
- Con miniaturas muy grandes y muchas fotos, que la lista siga yendo fluida (miniaturas de 640 px).
- Que en pantallas pequeñas (portátil de 13") el mínimo de 560 pt del pliego más el de la lista quepa sin que se corte la fila del pliego.
- Probar en uso real que no se echa de menos cambiar dos fotos arrastrando una encima de otra en la lista.

## 2026-11-29 — Lista de fotos: el check solo indica y pulsar la foto mete o lleva a su casilla (análisis)

### 1. La petición tal como se ha entendido
1. **El check de cada miniatura es solo un indicador**: verde (relleno) si la foto está en el álbum, círculo vacío si no. Ya no es un botón.
2. **Todas las fotos con toda la opacidad**: las que no están en el álbum dejan de verse atenuadas; se distinguen solo por el check.
3. **Pulsar una foto que no está en el álbum la mete** (lo que antes hacía el círculo: a la primera casilla vacía por orden de pliegos o, si no hay, a su sitio según el orden de la lista).
4. **Pulsar una foto que ya está en el álbum** lleva a su pliego y deja su casilla elegida en el editor (con la barra de la casilla y el borde en la lista). Si está sin colocar, solo se marca en la lista.
5. **Sacar una foto del álbum**: con «Quitar del álbum» del clic derecho o con la tecla Borrar teniendo la foto elegida en la lista. «Quitar de la lista» pasa a estar solo en el clic derecho (hoy es lo que hace Borrar).

Confirmado: «si».

### 2. Preguntas y respuestas
- **Petición** (con captura de la lista): «la check de las fotos es solo un indicador visual si esta en el album (y se pasa a color verde); una foto que no esta en el album se ve con toda la opacidad, al pulsarla es el toggle para incluirla; una foto que ya está en el album, al pulsarla nos lleva al pliego donde esta y marca su casilla seleccionada».
- **Si el círculo ya no es botón, ¿cómo se saca una foto del álbum?** «Clic derecho y Borrar»: «Quitar del álbum» del clic derecho y la tecla Borrar con la foto elegida en la lista. Descartados: solo el clic derecho, o pulsar otra vez una foto ya elegida (dos clics con significados distintos, fácil de equivocarse).

### 3. Fuentes analizadas
- `AlbumPhotoPicker.thumbnail` en `AlbumView.swift` (círculo como botón con `album.toggle`, opacidad 0,55 fuera del álbum, clic que elige la foto y va a su pliego, menú con «Quitar del álbum» y «Quitar de la lista», `onDeleteCommand` que quita de la lista) y `AlbumWorkspace.toggle` / `removeFromList`.

### 4. Decisiones
- **Check**: un icono que no se pulsa (`allowsHitTesting(false)`): verde con la marca blanca si la foto está en el álbum, círculo blanco vacío si no. Fuera la opacidad del 55 % de las fotos de fuera.
- **Clic** (`AlbumPhotoPicker.pick`): elige la foto en la lista y le da el foco. Si no está en el álbum, `toggle` (lo de siempre: primera casilla vacía por orden de pliegos o su sitio en la lista). Si está colocada, va a su pliego y pide su casilla con `cellToSelect`, el mismo camino que usan los avisos de la revisión (se aplica tras el cambio de pliego, que borra la selección).
- **Foco**: al elegirse la casilla desde la lista, la lista no suelta el foco (antes lo soltaba al elegir cualquier casilla); así Borrar va a la lista y no quita la casilla del pliego. Si la casilla se elige en el pliego, el foco pasa al pliego como antes.
- **Borrar en la lista**: saca la foto elegida del álbum (`toggle`), que se queda en la lista con el círculo vacío. Con una foto de fuera elegida no hace nada. «Quitar de la lista» queda en el clic derecho.
- **Textos**: la frase de la cabecera pasa a «Pulsa una foto para meterla o ir a su casilla…», con su traducción.
- Para capturas: `--state album.listpick=N` pulsa la foto N de la lista.

### 5. Alternativas descartadas
- **Mantener el círculo como botón además del clic**: dos sitios que hacen cosas distintas en la misma miniatura; el usuario lo quería solo como indicador.
- **Sacar del álbum pulsando otra vez la foto**: descartado por el usuario; un mismo clic con dos efectos según el momento es fácil de equivocar.
- **Seguir atenuando las fotos de fuera**: el usuario pidió verlas con toda la opacidad; el check ya las distingue.
- **Un canal nuevo para elegir la casilla desde la lista**: ya existía `cellToSelect` (de la revisión) y hace justo eso.

### 6. Pendiente de comprobar
- Probar con el ratón: pulsar una foto de fuera, Borrar con una foto del álbum elegida, y que tras pulsar una casilla del pliego Borrar quite la casilla y no la foto.
- Que el verde del check se distinga bien sobre fotos con mucho verde (exteriores).

## 2026-11-29 — Las pastillas pasan a la fila del pliego (análisis)

### 1. La petición tal como se ha entendido
Las pastillas flotantes sobre el pliego desaparecen y todo pasa a la fila de debajo del pliego:
1. **Navegación**: solo ‹ ›, sin el texto «Pliego N de M» en medio.
2. **«Todo el álbum»** pasa a la barra de arriba (la de «Ajustes del álbum»).
3. **Tras el botón «Pliego»**: Plantilla… (del pliego entero), Añadir texto (Aa) y el menú División.
4. **En el centro, según el pliego**:
   - *Modo pliego* (la composición cruza el lomo o es hoja entera): las acciones de la pastilla del pliego (− N +, ‹ composición ›, al azar, ajustar a las fotos, y «Separar en páginas» si la tenía).
   - *Modo páginas* (o ⅓-⅔): dos secciones, una por página o parte, cada una con − N +, ‹ composición ›, al azar, ajustar y su Plantilla….
   - Para pasar de páginas a pliego entero, el menú División («Hoja entera»).
5. **Desaparecen** los botones «Página izquierda / Pliego entero / Página derecha» (fijar pastillas), el velo y las pastillas sobre el pliego.
6. **Se quedan**: la barrita flotante de la casilla elegida (Igualar, Casilla, Encuadrar), los checks «Reglas» y «Zona de corte» y el estado. Los atajos de teclado actúan sobre la página de la casilla elegida o, si no hay, sobre el pliego entero.

Confirmado: «si».

### 2. Preguntas y respuestas
- **Petición** (con dos capturas): «no está gustando las pastillas posicionadas sobre el album.. vamos a tener que pasarlo a barra de herramientas»:
  - quitar el texto entre las ‹ › de los pliegos («Pliego N de M»);
  - mover el botón «Todo el álbum» a la barra superior;
  - pasar los botones Plantilla (rejilla), Añadir texto (Aa) y División (varita) a la fila, después del botón del menú «Pliego»;
  - en modo pliego, en el centro de la fila, las acciones de la pastilla del pliego;
  - en modo páginas, dos secciones, una por página, con sus acciones.
- **En modo páginas, ¿dónde va «Plantilla…» de cada página?** «En cada sección»: el botón suelto junto a «Pliego» es la plantilla del pliego entero, y cada sección de página lleva además el suyo. Descartados: un solo botón que actúa según la casilla elegida, o solo el del pliego entero.
- **¿Qué pasa con la barrita de la casilla elegida (Igualar, Casilla, Encuadrar)?** «Se queda flotante»: es de la casilla, no del pliego. Descartado: pasarla también a la fila.
- **En modo páginas, ¿cómo se pasa a una composición de pliego entero?** «Con el menú División»: en modo páginas solo se ven las dos secciones y se vuelve a pliego con «Hoja entera». Descartado: dejar además ‹ › del pliego entre las dos secciones.
- **Mientras se hacía** (mensaje del usuario, con captura del menú): «el icono del menu de division, en lugar de la barrita, deberia ser uno de estos dependiendo del modo activo». Hecho: el botón enseña la forma de la división elegida o, en automática, la que ha salido.
- **Más mensajes mientras se hacía** (con captura): «mueve las checks y elimina esto de la barra» → «Reglas» y «Zona de corte» a la barra de arriba (antes de «Reparto automático»); fuera de la fila ‹ › y los indicadores de estado tras «Pliego» (candado, sangre, separación…). «que las secciones de acciones de las paginas se posicionen centradas a la pagina de arriba del album». «quita el tooltip nativo que aparece cuando posicionamos el cursor por las casillas del pliego».

### 3. Fuentes analizadas
- `AlbumPagePills` (pastillas sobre el lienzo, zonas, contador, composiciones, plantillas, menú División, atajos), `AlbumView.spreadRow` (navegación con «Pliego N de M», botón «Pliego», botones para fijar pastillas, «Todo el álbum», checks y estado), la barra de arriba del álbum y `SpreadEditorCanvas` (donde se pintaban las pastillas).

### 4. Decisiones
- **`AlbumSpreadActions`** (en `AlbumPagePills.swift`, que conserva también la barrita de la casilla y los estilos): las acciones de las pastillas, en la fila. Una sola vista hace las herramientas (Plantilla del pliego, Añadir texto, División) y las secciones del centro, para que el estado de «recorrer composiciones» y los atajos estén en un solo sitio.
- **Secciones** (`zones(of:glued:)`): `.pages` o ⅓-⅔ → dos (izquierda y derecha, con su nombre); cruza el lomo, hoja entera o libre → una, la del pliego (sin nombre: ya se sabe); pliego de una página → solo esa página. Cada sección va en un fondo suave para que se vea qué botones van juntos.
- **Plantilla**: la del pliego entero, tras «Pliego»; la de cada página, dentro de su sección. La tecla T abre la de la parte activa.
- **Atajos**: actúan sobre la página de la casilla elegida o, si no hay, sobre el pliego entero (o la única página, en un pliego de una página). Fuera `pinnedPill` y su gancho `album.pin`, y `album.pills`.
- **Icono de División**: la forma de la división elegida o, en automática, la que tiene el pliego (hoja entera si cruza el lomo, dos páginas si no).
- **Fila**: sin ‹ › (las flechas ← → del teclado siguen cambiando de pliego, con botones invisibles) y sin los indicadores tras «Pliego»; el estado del final se queda. Antes se rehacía la fila entera en dos versiones con `ViewThatFits`; ahora habría dos copias de las acciones con su estado, así que se mide el sitio de la fila (con `minWidth: 0` para que no ensanche el panel) y se elige una densidad (`AlbumRowDensity`): completa («Página izquierda», «2 fotos»), compacta («Izq.», «2») o mínima (icono de media página, sin separadores, «Pliego» solo con icono).
- **Secciones centradas bajo su página**: el lienzo publica dónde está (`AlbumWorkspace.canvasFrame`) y la fila coloca cada sección bajo el centro de su página (o del pliego, o de su parte en ⅓-⅔) con `SpreadGeometry`, apartándola si pisaría las herramientas de la izquierda o se saldría por la derecha.
- **«Reglas» y «Zona de corte»** en la barra de arriba, antes de «Reparto automático», separados por una línea.
- **Plantilla del pliego entero al final de la fila** (petición posterior, con captura: «pasa este boton a la zona derecha»): a la derecha, antes del estado; las secciones no la pisan.
- **Candado en el clic derecho de los pliegos** (petición posterior, con captura: «opcion para quitar el candado del pliego», arreglo claro hecho directamente): «Quitar candado» / «Poner candado» en el menú de las miniaturas de la fila de pliegos y de la cuadrícula «Todo el álbum», con `toggleSpreadLock`, lo mismo que el panel «Pliego».
- **En «Todo el álbum» se ocultan** «Reglas», «Zona de corte», «Reparto automático» y «Repartir» (petición posterior, con captura: «en modo todo el album estas opciones se ocultan»).
- **Botón «+» de la fila de pliegos** (petición posterior, con captura): del mismo tamaño que una miniatura (156 × 86 pt, con el hueco del número debajo) y se pulsa en todo el recuadro, no solo en el borde y el icono.
- **Cabecera de la lista de fotos** (petición posterior, con captura: «si el titulo no entra, se muestra en una fila superior y los iconos saltan a la siguiente»): con `ViewThatFits`, en una fila si «Fotos del álbum» cabe entero junto a los botones; si no, el título arriba y los botones debajo. «Ninguna» / «Todas» ya no se corta.
- **Borrar con una casilla con foto la saca del álbum** (petición posterior, con captura: «con una casilla seleccionada con foto, la tecla borrar quita la foto del album»): como «Quitar del álbum» (`toggle`). Con la casilla vacía, Borrar sigue quitando la casilla.
- **Encuadrar: Esc cancela, Intro o clic fuera guardan** (petición posterior, con captura): Esc tira el borrador y la foto queda como estaba (`cancelCrop`); Intro (también el del teclado numérico) y el clic fuera guardan como antes. El texto de ayuda lo dice.
- **Barrita de la casilla en una casilla de todo el alto** (petición posterior, con capturas): si no cabe encima ni debajo dentro del lienzo, sale dentro de la casilla, arriba (antes quedaba fuera y no se veía).
- **«Repartir» abre «Otra distribución»** (petición posterior, con captura: «al pulsar el boton superior de repartir que abra la ventana de otra distribucion. esa opcion de menu contextual desaparece»): el botón abre la ventana y la opción sale del menú, que se queda con quitar los números fijados y los candados. Con el álbum aún sin pliegos, reparte directamente (no hay nada que redistribuir). Ya no hay un «Repartir» sin azar a mano; con «Reparto automático» marcado, cada cambio sigue repartiendo solo.
- **Sin círculo blanco en las fotos de fuera del álbum** (petición posterior, con captura: «ya no hace falta el circulo blanco»): solo llevan marca las del álbum (el check verde).
- **A mano, sin casillas vacías, la foto pulsada va al pliego que se ve** (pregunta del usuario con captura: «por que no me asigna la foto en el pliego seleccionado?»; un álbum en manual con pliegos sin casillas dejaba la foto «sin colocar» hasta «Repartir»). Elegido «Al pliego seleccionado»: entra como una foto más, igual que soltarla encima (`dropOnSpread`). Descartados: al primer pliego vacío, o dejarlo como estaba. En automático no cambia: va a su sitio de la lista y el reparto la coloca.
- **Sin globo nativo en las casillas** ni en los marcos del pliego libre; los de los avisos (ppp, cara, fichero que falta) se quedan porque explican el aviso.
- **«Todo el álbum»** en la barra de arriba, tras «Ajustes del álbum», como interruptor: pulsado se ve la cuadrícula y pulsando otra vez se vuelve al pliego.
- **Estilo**: botones sin borde con el color del texto (`AlbumRowButtonStyle`), no las cápsulas negras, que eran para ir sobre las fotos.

### 5. Alternativas descartadas
- **Dos vistas (herramientas y centro) separadas**: el atajo T de la plantilla del pliego y el recorrido de composiciones del pliego quedarían repartidos entre dos estados.
- **Mantener `ViewThatFits` con dos filas completas**: habría dos copias de las acciones (con su estado y su atajo); solo se adapta el botón «Pliego».
- **Dejar ‹ › del pliego en modo páginas**: descartado por el usuario; se pasa a pliego con División.
- **Botón «Todo el álbum» normal** (solo para ir a la cuadrícula): la cuadrícula ya tenía su «Pliego» para volver, pero el interruptor deja claro arriba en qué vista se está.

### 6. Pendiente de comprobar
- Probado con ventanas de 1280, 1500 y 1800 en modo páginas: cabe. Falta probar con la lista de fotos muy ancha (pliego pequeño), donde las dos secciones podrían tocarse entre sí.
- Que no se echen de menos los indicadores tras «Pliego» (se ven abriendo el panel «Pliego») ni los ‹ › visibles.
- Que no se eche de menos ver el número del pliego («Pliego N de M»): se ve en la fila de miniaturas.

## 2026-11-29 — Una foto o está en el álbum (colocada) o no está (análisis)

### 1. La petición tal como se ha entendido
Una foto del álbum siempre está en un pliego. Nunca más «en el álbum pero sin colocar» (check verde y «?» a la vez):
1. **A mano, cuando una foto sale de su pliego** (quitar su casilla, soltar otra encima, quitar el pliego, restar fotos, cambiar la composición o la división y que no quepa, intercambiar…), **sale del álbum**: en la lista queda sin check.
2. **A mano, al meter fotos**:
   - una sola (pulsándola): a una casilla vacía (por orden de pliegos) o, si no hay, al pliego que se ve como una foto más (lo de antes). Si el álbum no tiene ningún pliego, se reparte;
   - varias («Todas», cargar fotos que entren en el álbum): primero llenan las casillas vacías y, con las que sobren, se reparte desde el primer pliego afectado como «Repartir», respetando los candados.
3. **En automático** no cambia nada (el reparto ya coloca todas).
4. **Álbumes guardados con fotos sin colocar**: al abrirlos, esas fotos salen del álbum; los pliegos no se tocan.
5. Como ese estado ya no existe, fuera de la lista la marca «?» y su borde naranja, y el aviso «fotos sin colocar» de la cuadrícula y de la revisión deja de salir.

Confirmado: «si».

### 2. Preguntas y respuestas
- **Petición** (con captura de una miniatura con el check verde y el «?» naranja de «sin colocar»): «esta situacion de la foto no debería producirse nunca, o esta en el album o no».
- **Dónde nace hoy ese estado** (mirado en el código antes de preguntar): sobre todo a mano (sin «Reparto automático»): quitar una casilla con foto (`cellAction(.remove)`), soltar una foto encima de otra (la de antes queda sin colocar), intercambiar con una sin colocar, quitar un pliego, «Todas» y cargar fotos con «incluir» (`stripChanged`, que en manual deja las nuevas esperando a «Repartir»), y meter una foto sin pliegos. En automático solo de forma pasajera, mientras reparte.
- **A mano, cuando una foto sale de su pliego (quitar casilla, soltar otra encima, quitar pliego, restar…), ¿qué le pasa?** «Sale del álbum»: en la lista se queda sin check. Descartado: que pase a otro pliego con sitio.
- **A mano, ¿qué hace «Todas» (y cargar fotos que entren en el álbum) si no hay huecos para todas?** «Rellena huecos y reparte el resto»: primero las casillas vacías y, con las que sobren, reparte desde el primer pliego afectado como «Repartir», respetando los candados. Descartados: solo rellenar huecos (las demás fuera) o meterlas todas en el pliego que se ve.
- **Álbumes ya guardados con fotos sin colocar: al abrirlos, ¿qué se hace?** «Salen del álbum»: se quitan del álbum (en la lista, sin check) y los pliegos no se tocan. Descartado: repartirlas al abrir (podría cambiar pliegos sin candado ya maquetados).
- **En automático** no hizo falta preguntar: el reparto coloca todas las fotos (si no caben en los pliegos fijados, añade pliegos y lo avisa la revisión); el «sin colocar» solo dura mientras reparte.

### 3. Fuentes analizadas
- `AlbumDocument.unplacedPhotos`; en `AlbumWorkspace`: `toggle`, `toggleAll`, `stripChanged` (rama a mano), `cellAction`, `drop(_:onCell:)` a mano, `swapPhotos`, `changeSpreadCount` a mano, `redistribute`, `open`; en la vista, la miniatura de la lista («?» y borde naranja) y el aviso de la cuadrícula.

### 4. Decisiones
- **Una red de seguridad en vez de tocar cada camino**: `document` tiene un `didSet` que, a mano y sin estar repartiendo, saca del álbum las fotos que no estén en ningún pliego (`AlbumDocument.withoutUnplaced()`, en el motor y con test). Cubre quitar casilla, soltar encima, quitar pliego, restar, intercambiar, cambiar composición o división, deshacer y rehacer.
- **El reparto se marca antes de tocar el documento** (`isRelayouting = true` antes de `document = doc` en `redistribute`): si no, la red quitaría las fotos que el reparto va a colocar.
- **Meter varias a mano** (`stripChanged`): las que entran llenan primero las casillas vacías (por orden de pliegos, la que mejor encaja con `bestEmptyCell`) y, si sobran, se reparte desde el pliego de la primera que sobra (`spreadIndex(ofPhotoAt:)`), respetando candados.
- **Al abrir**, `withoutUnplaced()` siempre (manual o automático): los álbumes guardados con fotos sin colocar las pierden del álbum; los pliegos no cambian.
- **Punto naranja de pendiente**: ya no se enciende por una foto desplazada (quitar casilla, soltar encima sin casilla de origen, intercambiar con una sin colocar, quitar pliego). Sí por un pliego en blanco añadido o una casilla que se queda vacía.
- **Interfaz**: fuera el «?», su borde naranja y su globo en la lista, y «N fotos sin colocar» en «Todo el álbum». El aviso `.unplaced` de la revisión sigue en el código como comprobación, pero no debería salir.
- Para capturas: `--state album.removecell=N` (a mano, quita la casilla N con su foto).

### 5. Alternativas descartadas
- **Cambiar cada función que deja fotos sin colocar**: muchos caminos (y los que vengan); con uno solo en el `didSet` no se escapa ninguno.
- **Que la foto desplazada pase a otro pliego**: descartado por el usuario; sale del álbum.
- **Repartir al abrir los álbumes con fotos sin colocar**: podía cambiar pliegos ya maquetados sin candado.
- **Solo rellenar huecos con «Todas» a mano**: dejaba fotos sin poder entrar; el usuario prefirió repartir las que sobran.

### 6. Pendiente de comprobar
- Con el ratón, en manual: «Todas» con pocos huecos (que reparta las que sobran desde el pliego correcto) y cargar una carpeta marcando que entren.
- Que deshacer tras quitar una casilla devuelve la foto al álbum y a su casilla (el documento entero vuelve; la red no debería tocarlo porque la foto está colocada).

## 2026-11-29 — «Vaciar pliego» en el menú del pliego

*(Arreglo claro, hecho directamente.)*

### 1. La petición tal como se ha entendido
En el clic derecho de un pliego (fila de miniaturas y «Todo el álbum»), «Vaciar pliego»: sus fotos salen del álbum y el pliego se queda en blanco, sin composición ni casillas.

### 2. Preguntas y respuestas
- **Petición**: «en el menu contextual del pliego una opcion para limpiar, quita todas las fotos y elimina todas las distribuciones y casillas». Sin preguntas: el detalle se decidió por coherencia con lo ya hecho (ver Decisiones).

### 3. Fuentes analizadas
- `AlbumSpread` (campos del pliego), los menús de las miniaturas en `AlbumView` y `AlbumSpreadGrid`, `duplicateSpread` como modelo.

### 4. Decisiones
- `AlbumWorkspace.clearSpread(_:)`: fuera del álbum sus fotos (coherente con «una foto o está en un pliego o no está»), composición en blanco (`.empty`), sin división, ni fotos por página, ni número pedido, ni motivo.
- **Se conservan** sus textos y sus opciones (sangre, separación, proporciones): no son fotos ni casillas.
- **Queda con candado**, para que el reparto automático no lo vuelva a llenar (si no, en automático vaciarlo no serviría de nada).
- Desactivada si el pliego ya no tiene casillas. Se deshace con ⌘Z. Para capturas: `--state album.clearspread=1`.

### 5. Alternativas descartadas
- **Borrar también los textos**: la petición habla de fotos, distribuciones y casillas.
- **Dejarlo sin candado**: en automático, el reparto lo rellenaría al momento.

### 6. Pendiente de comprobar
- Que el usuario no quiera que los textos también se vayan.
- **Cambio posterior** (mensaje del usuario: «al vaciar pliego tambien le quita el calendario», entendido como «candado»): vaciar también quita el candado. No se reparte al momento; el siguiente reparto (en automático, el próximo cambio) puede volver a llenarlo. Sustituye a la decisión de dejarlo con candado.
- **División en un pliego vacío** (pregunta posterior del usuario, con captura: «si el pliego esta vacio, por que no puedo cambiar la divison?»; el menú estaba desactivado sin casillas porque solo sabía convertir una composición): ahora se puede. En un pliego vacío solo se guarda la división, sin candado (el reparto lo puede llenar con ella), y las fotos que entren se colocan con ella. Vacío y de hoja entera, la fila enseña la sección del pliego entero.
- **Fuera «Automática» del menú División** (petición: «quita la opcion de automatica de la division»): el menú solo ofrece hoja entera, dos páginas, ⅓-⅔ y ⅔-⅓. Un pliego sin división elegida (los de siempre) la sigue decidiendo el reparto y el icono enseña la que tiene; lo que ya no se puede es volver a «automática» desde el menú.
- **Un pliego de «Hoja entera» trabajaba como dos páginas** (pregunta del usuario con captura: «si tengo el pliego con division hoja entera, por que trabaja como dos paginas con sus secciones de herramientas?»): al soltar o meter una foto, `AlbumAutoLayout.recomposed` no pasaba la división al planificador y salía una composición de dos páginas; y la fila decide sus secciones por la forma del pliego. Arreglo: `recomposed` respeta la división (test `testAddingAPhotoKeepsTheWholeSheetDivision`) y, con «Hoja entera», la fila enseña siempre la sección del pliego entero (aunque ahora esté en dos páginas: la siguiente composición ya será de hoja entera).

## 2026-11-29 — Mantener las proporciones sin estirar (análisis)

### 1. La petición tal como se ha entendido
Solo con «Mantener las proporciones» marcado (en el álbum o en el pliego):
1. **Por defecto, sin estirar**: en cada composición todas las fotos tienen su proporción de copia (ninguna se adapta recortándose para llenar). La rejilla se ajusta a esas proporciones y queda **centrada** en su página (o en el pliego, si es de hoja entera), con el mismo blanco a cada lado si no llena.
2. **Interruptor «Estirar»** en la fila del pliego: en cada sección de página (o en la del pliego entero). Encendido, esa página o pliego llena el 100 % como hasta ahora (una foto se adapta). Se guarda en el pliego y vale para las composiciones siguientes (‹ ›, al azar, + −, ajustar, plantillas y reparto) hasta apagarlo. Al encenderlo o apagarlo, la composición que se ve se rehace al momento.
3. **El reparto** sigue prefiriendo las composiciones que dejan menos blanco, así que sin estirar elegirá las que mejor encajan con las fotos.
4. **Sin «Mantener las proporciones»** no cambia nada y el botón no sale.
5. **Álbumes ya hechos**: sus pliegos se quedan como están hasta que se cambie su composición.

Confirmado: «si».

### 2. Preguntas y respuestas
- **Petición** (con captura de un pliego de hoja entera con 4 fotos, la de abajo hecha una tira muy recortada): «en un album que tiene marcado mantener las proporciones esto no deberia pasar, la foto de abajo pierde toda proporcion. una posible causa es porque se busca aprovechar el 100% del pliego, a lo mejor hay que dar la opcion de que en hoja entera (o por cada pagina) no estire y aplique la rejilla adaptando el ancho para que las proporciones de las fotos se mantengan lo maximo posible, quedando espacios en blanco. en las barras de herramientas apareceria la opcion para "estirar" y ocupar el 100%».
- **Cómo funciona hoy** (mirado en el código): con «Mantener las proporciones», todas las casillas toman la proporción de copia de su foto menos una, que se adapta (recortándose) para que la rejilla llene el 100 % de la página o del pliego (`AlbumPrintRatios`, `printFitted`). La base para dejar blanco ya existe: un bloque puede ocupar solo una parte de la zona útil (`AlbumBlock.area`).
- **Con «Mantener las proporciones», ¿cómo salen por defecto?** «Sin estirar»: todas las fotos con su proporción de copia y la rejilla con blanco alrededor si hace falta; el botón «Estirar» de la fila la hace llenar el 100 %. Descartado: estiradas por defecto con un botón «No estirar».
- **¿Dónde queda el blanco?** «Centrada»: la rejilla, centrada en su página o en el pliego, con el mismo blanco a cada lado. Descartados: pegada al lomo o pegada al exterior.
- **El botón «Estirar», ¿interruptor o acción puntual?** «Un interruptor que se guarda»: queda encendido en esa página o pliego y las composiciones siguientes (‹ ›, al azar, + −, reparto) salen estiradas hasta apagarlo. Descartado: estirar solo la composición de ese momento.
- **Matiz del usuario al aprobar el plan**: «ten en cuenta que si luego añado una foto nueva al pliego y ahí sí puede aprovechar el 100% pues perfecto; lo que no quiero es que ahora no ocupe nunca el 100% del pliego, tiene que usarlo todo dentro de unos limites de proporciones». Queda así: sin estirar, se sigue llenando el 100 % con una foto que se adapta **si se aleja poco de su proporción** (límite: un 50 %, ver Decisiones); solo si ninguna composición cabe dentro de ese límite, la rejilla queda centrada con blanco. «Estirar» quita el límite (lo de antes: hasta 2,5 veces).

### 3. Fuentes analizadas
- `AlbumPrintRatios` (escalera de proporciones, `solve`, `variants`, `isReasonable`), `AlbumAutoLayout.Planner` (`printFitted`, `pages`, `ranked`, `bestPrintFit`, `whiteSpace`), `AlbumDivision` (partes de ⅓-⅔), `AlbumSpec.forSpread`, `AlbumSpread`, `AlbumWorkspace.fitToPhotos` y `apply(_:to:inSpread:)`.

### 4. Decisiones
- **Límite sin estirar: un 50 %** (`AlbumPrintRatios.keepAdaptFactor = 1.5`). Se probó el 30 % que se había propuesto: el caso con el que se diseñó «Mantener las proporciones» (20 × 20 a sangre, dos verticales y dos apaisadas, test `testKeepingPrintRatiosLeavesMostCellsExactAndFillsTheSpread`) dejaba de llenar, porque necesita una vertical 2:3 recortada a cuadrado (un 49 %). Con el 50 % lo llena, y el caso de la captura (una apaisada hecha una tira, casi tres veces) no se permite. «Estirar» usa el límite de antes (2,5 veces).
- **La rejilla con blanco, solo como último recurso**: para cada composición, si alguna forma llena dentro del límite se usa esa; si ninguna, la rejilla a su tamaño natural (`AlbumPrintRatios.natural`: todas las casillas con su proporción de copia, lo más grande que cabe, centrada con `AlbumBlock.area`). Esa forma cuesta mucho (`naturalCost`), así que el reparto elige cualquier composición que llene antes que una con blanco (lo que pidió el usuario: «tiene que usarlo todo dentro de unos límites»).
- **Dónde vive el interruptor**: `AlbumSpread.stretch` (lista de partes: `full`, `left`, `right`; `nil` = ninguna), y `AlbumSpec.forSpread` lo pasa a `AlbumSpec.stretch`, que no se guarda con las medidas (`CodingKeys` explícitas). El planificador decide por parte: `pages(start:count:place:)` (con su caché aparte para cada caso), el pliego entero con `.full`, `bestPrintFit(_:place:)` y `printFitted(_:place:document:spec:)` (antes `full:`).
- **⅓-⅔ y ⅔-⅓**: sus partes siempre llenan su zona (`place: nil`) y no tienen botón: esa forma no deja blanco dentro de una parte.
- **Botón «Estirar»** en cada sección de la fila (solo con «Mantener las proporciones» y fuera de los pliegos libres), resaltado si está encendido. `AlbumWorkspace.setStretch` lo guarda y rehace esa parte con su misma rejilla (como «Ajustar a las fotos», `fittedLayout`), en un solo paso de deshacer.
- Los tests de proporciones de antes se quedan probando el modo estirado; tests nuevos para sin estirar (con blanco centrado, llenando dentro del límite) y para cómo se guarda. Para capturas: `--state album.stretch=full|left|right` (tras `album.ratios`).

### 5. Alternativas descartadas
- **Límite del 30 %**: rompía el caso de referencia (ver arriba).
- **Ofrecer siempre la versión con blanco junto a las que llenan**: el reparto la prefería a veces y el pliego dejaba de llenarse aunque se pudiera.
- **Guardar «Estirar» en las medidas del álbum**: es de cada pliego y de cada página.
- **Estirar como acción puntual**: descartado por el usuario (interruptor que se guarda).

### 6. Pendiente de comprobar
- Con las fotos del usuario (el pliego de la captura): que sin estirar elija otra composición que llene o, si no hay, quede centrado con blanco; y que «Estirar» devuelva la de antes.
- Si el 50 % le parece mucho o poco recorte en la práctica.
- **«Estirar» no hacía nada** (captura del usuario: «el estirar no me hace nada»; pliego de hoja entera con 2 + 2 fotos centrado con blanco): al encenderlo se reajustaba la misma rejilla dejando que una foto se adaptara hasta 2,5 veces; con esa rejilla no cabía, el ajuste fallaba y la composición se quedaba igual. Arreglo: encendido, si aun así no llena, la rejilla se estira tal cual hasta ocupar toda su zona (`AlbumWorkspace.filling`), que es lo que pide el botón. Apagado, se reajusta como antes (dentro del 50 % o centrada con blanco).
- **Con «Estirar» apagado seguía saliendo una tira** (captura del usuario tras encender y apagar «Estirar» varias veces y pulsar «al azar»): el motor ya no la daba (test `testWithoutStretchNoAlternativeMakesAStrip`), pero la fila guardaba la lista de composiciones calculada con «Estirar» encendido y su clave no lo tenía en cuenta. Arreglo: la clave incluye «Mantener las proporciones» y las partes estiradas, así que al cambiar el interruptor la lista se recalcula.
- **Vaciar pliego conserva la división** (petición: «al vaciar un pliego, que mantenga el tipo de division»): ya no se borra; las fotos que entren después se colocan con ella.
- **Ajustar solo tras cambiar de composición** (petición con captura del botón «Ajustar a las fotos»: «si tenemos mantener proporciones, al cambiar la composicion tiene automaticamente despues lanzar ajustar las fotos»): con «Mantener las proporciones», ‹ ›, al azar y sus atajos aplican la composición y después «Ajustar a las fotos» en esa parte, en el mismo paso de deshacer (`fitToPhotos(…, recordingUndo: false)`).
- **Límite sin estirar, del 50 % al 30 %** (captura del usuario: una vertical sola en su página recortada a cuadrado: «ocupa todo en lugar de mantener la proporcion de la foto»): ese recorte (un 49 %) era justo el que el 50 % dejaba pasar. Con el 30 % ya no; eso queda para «Estirar». El test de referencia de «Mantener las proporciones» pasa a probarse con «Estirar».
- **Pasar una foto a la otra página** (respuesta «sí» a la propuesta): arrastrar una foto del pliego y soltarla en una zona libre de la otra página (o parte de un ⅓-⅔) la pasa allí (`AlbumWorkspace.movePhoto(_:to:inSpread:)`): las dos páginas se recomponen con sus fotos en el orden de la tira, con `leftCount` nuevo y candado. Las casillas vacías de las dos páginas se pierden. No hace nada si el pliego cruza el lomo, es libre o de una página, o si la página se pasaría de 6 fotos. Para capturas: `--state album.movephoto=N`.

## 2026-11-29 — Hoja entera por defecto en los pliegos nuevos

### 1. La petición tal como se ha entendido
Los pliegos que se crean a partir de ahora nacen con la división «Hoja entera»: los del álbum nuevo, el que se añade a mano y los que añade el reparto. Los pliegos de los álbumes ya hechos se quedan como estaban. (Confirmado con la respuesta a la pregunta.)

### 2. Preguntas y respuestas
- **Petición**: «por defecto en los pliegos usar division hoja entera, tambien al crear un album nuevo».
- **¿A qué pliegos se aplica?** «Solo a los nuevos». Descartado: pasar también a hoja entera los pliegos ya hechos sin división elegida.

### 3. Fuentes analizadas
- `AlbumWorkspace.create(named:type:)`, `changeSpreadCount` (a mano), `AlbumAutoLayout.redistribute` y `solveRun` (pliegos que añade el reparto y los que salen en blanco).

### 4. Decisiones
- `AlbumSpreadDivision.forNewSpreads = .whole`, en un solo sitio por si se quiere cambiar.
- **El reparto lo recibe como parámetro** (`redistribute(…, newSpreads:)`, que llega a `solveRun` como `newDivision`): solo se aplica a los pliegos que no estaban; los que estaban conservan la suya (o automática). Por defecto el motor sigue en automática, así que sus tests no cambian; la app pasa `.whole`.
- **Pliegos de una sola página** (primero y último, si el tipo lo pide): sin división, porque no pueden ser de hoja entera.
- Test `testNewSpreadsComeAsWholeSheets`.

### 5. Alternativas descartadas
- **Que `AlbumSpread()` naciera con hoja entera**: el motor crea pliegos de paso al calcular composiciones y se colaría en todos lados (y en los tests).
- **Aplicarlo a los álbumes ya hechos**: descartado por el usuario.

### 6. Pendiente de comprobar
- Con un tipo de primer y último pliego de una página: que esos dos se queden sin división.
- **Borrar en dos pasos** (petición: «la casilla seleccionada con foto, al pulsar la tecla borrar quita la foto. la casilla sigue seleccionada, si pulso de nuevo borrar la eliminaría del pliego»): al sacar la foto con Borrar, la casilla ya no se deselecciona; un segundo Borrar la quita. Con «Reparto automático», si el reparto rehace el pliego, la casilla deja de existir y la selección se pierde.
- **A veces Borrar no hacía nada con una casilla elegida** (aviso del usuario): dos causas posibles en el código. (1) Un campo de texto que se había usado (texto del pliego, buscador de fuentes, separación…) seguía con el foco del teclado al pulsar una casilla, porque el lienzo no lo coge, y el editor no atiende Borrar mientras hay un campo con el foco. (2) Tras pulsar una foto en la lista, la lista seguía con el foco si luego se pulsaba en el pliego la misma casilla que ya estaba elegida, y Borrar iba a la lista. Arreglo: al pulsar una casilla (`SpreadEditorCanvas.select`), se suelta el campo de texto con el foco (`makeFirstResponder(nil)`) y la lista lo suelta (`album.listFocused = false`, que la lista sigue).
- **Al borrar la foto de una casilla, las demás perdían su proporción** (capturas del usuario: tres verticales en hoja entera con «Mantener las proporciones»; al borrar la foto de la última, las otras dos se quedaban con las medidas de antes, con una adaptada): con el reparto a mano y «Mantener las proporciones», Borrar saca la foto y después ajusta esa parte (`AlbumWorkspace.removePhoto(inCell:inSpread:)`, con `fitToPhotos(…, recordingUndo: false)`): las fotos que quedan vuelven a su proporción de copia y se adapta la casilla vacía (cuenta como 3:2). Un solo paso de deshacer; la casilla sigue elegida (el ajuste conserva las casillas).
- **Las casillas vacías no cuentan para el límite de proporción** (mismo caso): la casilla vacía cuenta como 3:2 al ajustar, pero puede tomar cualquier forma; si se le aplicaba el límite del 30 %, el ajuste acababa centrado con blanco en vez de llenar. Ahora el límite (y el de «Estirar») solo mira las casillas con foto. Test `testEmptyCellTakesTheSlackWhenFitting`.

## 2026-11-30 — Reparto a mano al crear y «Restablecer» el álbum

### 1. La petición tal como se ha entendido
1. Un álbum nuevo nace con «Reparto automático» desmarcado.
2. En el menú ⋯ del álbum, «Restablecer…»: deja el álbum como recién creado. Conserva el nombre y la lista de fotos (sin ninguna en el álbum); todo lo demás vuelve a como al crearlo. (Confirmado con la respuesta a la pregunta.)

### 2. Preguntas y respuestas
- **Petición**: «desactiva el reparto automatico por defecto al crear un album / añade en el menu contextual de opciones del album una opcion para restablecer todo como si fuera nuevo».
- **¿Qué conserva «Restablecer»?** «Solo nombre y lista»: el nombre y la lista de fotos (sin ninguna en el álbum); los pliegos en blanco del tipo, los ajustes del tipo, sin textos ni portada retocada, reparto a mano. Descartados: conservar también los «Ajustes del álbum», o volver también la lista a la de origen.

### 3. Fuentes analizadas
- `AlbumWorkspace.create(named:type:)`, `AlbumDocument` (campos y `autoLayout`), `AlbumTypeStore`, el menú ⋯ y los diálogos de `AlbumView`.

### 4. Decisiones
- `create` pone `autoLayout = false`. Al meter fotos con «Todas» en un álbum nuevo, como sus pliegos están en blanco (sin casillas), se reparten igual (lo que no cabe en casillas vacías se reparte).
- `AlbumWorkspace.resetAlbum()`: documento nuevo con el tipo del álbum (buscado por nombre; si ya no existe, con las medidas de ahora), conservando `order`, `listFollowsFolder`, `listOrigin`, `listSortByDate` e `info` (lo analizado, para no volver a buscar caras); pliegos en blanco como al crear (`blankSpreads(for:)`, compartido con `create`); reparto a mano; portada inicial. Se deshace con ⌘Z.
- **Pide confirmación** («¿Restablecer el álbum…?»), porque se pierde todo lo maquetado.
- Para capturas: `--state album.reset=1`.

### 5. Alternativas descartadas
- **Conservar los ajustes del álbum o volver también la lista a su origen**: descartado por el usuario.
- **Restablecer sin preguntar**: es fácil pulsarlo sin querer y se pierde mucho trabajo (aunque se pueda deshacer).

### 6. Pendiente de comprobar
- Un álbum cuyo tipo se ha renombrado o borrado: se restablece con sus medidas actuales.
- **Pasar de una composición a la siguiente no cambiaba nada** (capturas del usuario: de la 8/23 a la 9/23, iguales; con «Mantener las proporciones»): tras aplicar cada composición se ajustan las fotos solas, y dos composiciones distintas de la lista quedaban iguales después del ajuste. Arreglo: con «Mantener las proporciones», la lista de ‹ › y al azar (`AlbumSpreadActions.loadOptions`) se calcula ya ajustada (`AlbumAutoLayout.printFitted`) y sin repetidas, ni la que se ve.

## 2026-11-30 — Más composiciones que llenen con «Mantener las proporciones» (análisis)

### 1. La petición tal como se ha entendido
Con «Mantener las proporciones», que más composiciones llenen el 100 % sin recortar de más:
1. **Otras proporciones de copia (punto 2)**: al ajustar una composición, cada foto puede usar cualquier proporción de copia de su lista (2:3, 3:4, 4:5, 5:7 o 1:1, sin cambiar su orientación), no solo la más cercana; todas quedan en tamaños de copia exactos salvo una, que se adapta para llenar como ahora (hasta un 30 % sin «Estirar»). Se prefieren las que menos se alejan de la foto. Si ninguna combinación llena, la composición queda centrada con blanco, como ahora.
2. **Formas de tres niveles (punto 1)**: además de filas o columnas de fotos y las plantillas, se prueban formas anidadas un nivel más (p. ej. una grande a un lado y, al otro, una fila arriba y dos debajo), con las fotos en su orden. Valen en el reparto, ‹ › / al azar y plantillas, hasta 6 fotos por página o pliego.
3. **Velocidad**: se mide el reparto antes y después; si se nota más lento, se acota (menos fotos o menos combinaciones).
4. El orden de las fotos sigue fijo (punto 3, para más adelante). Sin «Mantener las proporciones», nada cambia.

Confirmado: «sí, implementalo bajo un parametro interno, luego si vemos que funciona bien lo dejamos activo siempre... o que desde ajustes se pueda cambiar». Todo esto va detrás de un **parámetro interno**, apagado por defecto; si funciona bien, se deja siempre activo o se pone en Ajustes.

### 2. Preguntas y respuestas
- **Pregunta del usuario**: «con la check de mantener proporciones, es posible que haya otras composiciones de fotos que aprovechen mejor el 100% del espacio pero que como no estan definidas como plantilla el programa no lo aplica?». Respuesta (mirado en el código): sí; (1) solo se prueban rejillas de dos niveles (filas o columnas de fotos, en orden) y las plantillas de collage; (2) al ajustar, todas las casillas van a la proporción de copia más cercana a su foto y solo una se adapta para llenar (hasta un 30 %); (3) el orden de las fotos es fijo. Propuesta: empezar por (2) y luego (1), dejando (3).
- **Petición**: «sí, empieza por la 2 y luego la 1».
- **Punto 2: ¿qué se permite a las demás fotos?** «Otra proporción de copia»: cualquier foto puede pasar a otra proporción de copia de la lista (2:3, 3:4, 4:5, 5:7 o 1:1, sin girarla), todas en tamaños de copia exactos, y una se adapta como ahora (hasta un 30 %); si aun así no llena, centrada con blanco. Descartados: repartir el recorte entre dos fotos (sin proporción exacta), o las dos cosas.
- **Punto 1: ¿dónde se usan las formas de tres niveles?** «En todo, acotado»: en el reparto, ‹ › / al azar y plantillas, pero solo hasta 6 fotos por página o pliego; se mide que repartir siga siendo rápido y, si no, se acota más. Descartado: solo en ‹ › y al azar.

### 3. Fuentes analizadas
- `AlbumPrintRatios.variants`/`solve`/`ladder`, `AlbumAutoLayout.candidates`/`compositions`/`build`, `Planner.printFitted`/`pages`/`ranked`, `AlbumSpec`, `AlbumWorkspace.document`.

### 4. Decisiones
- **Parámetro interno**: `AlbumSpec.extendedFits` (no se guarda con las medidas), que la app pone desde la preferencia oculta `caoba.album.extendedFits` (apagada) en el `didSet` de `AlbumWorkspace.document`. Apagado, todo igual que antes (los tests de siempre pasan sin cambios). Se enciende con `defaults write com.marcosesperon.caoba caoba.album.extendedFits -bool YES` (o `-caoba.album.extendedFits YES` al lanzar).
- **Formas de tres niveles** (`AlbumAutoLayout.nestedShapes`, desde `candidates(…, nested:)`): grupos seguidos en un sentido y, en alguno de 3 o más fotos, una rejilla en el otro sentido con alguna línea de 2 o más; sin las de dos niveles, que ya estaban; hasta 6 fotos (`maxNestedPhotos`). Solo con «Mantener las proporciones», que recalcula las medidas.
- **Otras proporciones de copia** (`AlbumPrintRatios.variants(…, rungs:)`, `Planner.extendedVariants`): una foto con su 2.ª o 3.ª proporción de la lista y, si no sale, dos; cada puesto que bajan cuesta `rankCost`. **Solo se prueban cuando ninguna composición de esa página o pliego llena** (una segunda pasada en `pages` y en el pliego entero de `ranked`).
- **Medidas** (reparto de 36 fotos en 20 × 20 con «Mantener las proporciones»; motor optimizado, como en la app): apagado 0,6 s, encendido 1,2 s. Por páginas, el relleno pasa del 77 % al 96 %; en hoja entera, del 98 % al 96 %. Sin número de pliegos fijo, el reparto mete más fotos por pliego (36 fotos: 6 pliegos en vez de 9), porque encuentra formas que llenan con 6.
- Probar las otras proporciones en todas las candidatas hacía el reparto unas 20 veces más lento sin mejorar el relleno en el caso medido: por eso solo entran cuando no hay ninguna que llene.
- Tests: `testExtendedFitsUseAnotherPrintRatioToFill`, `testNestedShapesHaveThreeLevelsAndNoDuplicates`, `testExtendedFitsFillPagesBetterAndOffChangesNothing`.

### 5. Alternativas descartadas
- **Otras proporciones de copia en todas las candidatas**: unas 20 veces más lento y sin mejora medible (ver arriba).
- **Repartir el recorte entre dos fotos** o **cambiar el orden** de las fotos: descartados por ahora (preguntas de arriba).
- **Activarlo ya para todos**: el usuario prefirió probarlo detrás de un parámetro.

### 6. Pendiente de comprobar
- Probarlo con álbumes reales encendiendo el parámetro; decidir si se deja siempre activo o se pone en Ajustes.
- Si el reparto con más fotos por pliego (sin número fijo) gusta o hay que compensarlo.


## 2026-11-30 — Marcas de la lista de fotos del álbum

*(arreglo claro, hecho directamente)*

### 1. La petición tal como se ha entendido
En la lista de fotos del álbum: no marcar con fondo las fotos del pliego seleccionado, marcar con fondo rojo las fotos que no están en el álbum y quitar el icono de candado de las miniaturas.

### 2. Preguntas y respuestas
- Ninguna: la petición era clara.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/Album/AlbumView.swift` (`AlbumPhotoPicker.thumbnail`), versión 3.41.0.

### 4. Decisiones
- El fondo de la miniatura pasa de «color de la app si es del pliego que se ve» a «rojo (45 % de opacidad) si no está en el álbum». Así el rojo y el check verde se complementan: o una marca o la otra.
- Se quitan los parámetros `inSelected` y `fixed` de `thumbnail`; el borde de la casilla seleccionada se mantiene.

### 5. Alternativas descartadas
- Tintar la foto entera de rojo: taparía la imagen; con el fondo basta para distinguirla.

### 6. Pendiente de comprobar
- Que el tono de rojo se vea bien en modo claro y oscuro.

## 2026-11-30 — El candado solo lo pone el usuario

### 1. La petición tal como se ha entendido
*(confirmada por el usuario: «si»)*

El candado de un pliego deja de ponerse y quitarse automáticamente: solo lo pone y lo quita el usuario.
- **Poner:** se elimina el candado automático en todos los sitios donde hoy aparece solo:
  - al editar casillas, cambiar de composición, poner a sangre, proporciones, división, textos…;
  - al arrastrar o intercambiar fotos entre casillas;
  - al mover o duplicar pliegos;
  - al aplicar plantillas de álbum o de composición.
- **Quitar:** tampoco se quita solo. Sacar o mover una foto de un pliego con candado, o pedirle otro número de fotos, deja el candado puesto: el pliego se queda con su hueco y el reparto no lo toca. Las únicas excepciones son las acciones explícitas de candado:
  - «Vaciar pliego», como se pidió el 2026-11-29;
  - «Quitar candado»;
  - «Quitar todos los candados».
- **Pliegos sin candado:** el reparto (automático o «Repartir») puede rehacerlos aunque se hayan editado a mano. Para protegerlos, el usuario les pone el candado.
- **Casillas:** el candado de casilla («Fijar la foto en esta casilla») ya lo pone solo el usuario; no cambia.
- **Álbumes ya guardados:** conservan los candados que tengan; se quitan con «Quitar todos los candados».

### 2. Preguntas y respuestas
- **P:** Si el candado lo pone solo el usuario, ¿qué pasa con un pliego editado a mano y sin candado cuando se reparte?
  **R:** Se rehace. Si se quiere protegerlo, se le pone el candado.
- **P:** ¿El candado de casilla («foto fijada») también solo lo pone el usuario?
  **R:** Sí, también. Al revisar el código resultó que ya era así: el candado de casilla solo se pone desde su menú.
- **P:** Hoy el candado se quita solo al sacar o mover una foto de un pliego con candado o al pedir otro número de fotos. ¿Qué se hace?
  **R:** Se mantiene el candado. «Vaciar pliego» lo sigue quitando.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Model/Album/AlbumWorkspace.swift`, versión 3.41.0: unas 25 asignaciones de `locked = true` y 8 de `locked = false`.
- `CaobaCore/Sources/CaobaCore/Album/AlbumSpreadOrder.swift` (`movingSpread`, `duplicatingSpread`).
- `CaobaCore/Sources/CaobaCore/Album/AlbumUserTemplates.swift` (pliegos de plantilla con `locked: true`).
- `CaobaCore/Sources/CaobaCore/Album/AlbumAutoLayout.swift`: tramos entre pliegos con candado; las fotos fijadas conservan su candado.

### 4. Decisiones
- Plan aprobado («dale»).
- `AlbumWorkspace`:
  - se quitan todos los `locked = true` automáticos y el parámetro `lock` de `setLayout`;
  - se quitan también los `locked = false` automáticos (sacar o mover una foto, «Ninguna», pedir otro número);
  - se mantienen los de «Vaciar pliego», `toggleSpreadLock` y `unlockAll`.
- `AlbumDocument.movingSpread` conserva el candado que tuviera; `duplicatingSpread` y `AlbumTemplate.apply` crean pliegos sin candado (con `manualCount`, que no es candado).
- **Pliegos libres:** antes dependían del candado automático para que el reparto no los deshiciera. Ahora `AlbumAutoLayout` los trata siempre como fijos, con o sin candado, porque un pliego libre es a mano por definición. Sin esto, el primer «Repartir» convertiría en rejilla un pliego libre.
- El candado de casilla de las fotos que salen del álbum se sigue quitando: no tiene sentido fijar una foto que ya no está.
- Tests: plantillas, mover y duplicar comprueban ahora que no hay candado; mover conserva el del usuario; el pliego libre vacío sobrevive al reparto sin candado.

### 5. Alternativas descartadas
- **Marca interna invisible que el reparto respete:** se prefirió la regla sencilla, «sin candado se puede rehacer».
- **Candado automático solo en modo automático:** misma razón.
- **Seguir quitándolo solo:** contradice que el candado sea cosa del usuario.

### 6. Pendiente de comprobar
- Qué tests de CaobaCore dependen del candado automático (mover, duplicar, plantillas) y hay que ajustar.

## 2026-11-30 — Soltar desde la lista sustituye sin preguntar

### 1. La petición tal como se ha entendido
Al arrastrar una foto desde la lista de fotos del álbum a una casilla del pliego que ya tiene foto, se hace directamente «Sustituirla y sacarla del álbum», sin enseñar el cuadro «¿Qué hacemos con la foto que había?».

Confirmado: el usuario lo aclaró al contestar la pregunta («Lo que quiero es que se ejecute directamente la opción de sustituirla y sacarla del álbum, sin que muestre pregunta al usuario»).

### 2. Preguntas y respuestas
- **Petición**: «el arrastrar una foto desde la seccion de fotos del album a una casilla del pliego donde ya hay una foto, sustituye y saca la foto. no pregunta al usuario si quiere correr las otras». Se entendió primero como un fallo (el cuadro no salía).
- **¿No sale ningún cuadro o sale pero correr no corre?** «No sale ningún cuadro». Se puso una traza temporal para buscar la causa.
- **Con captura en la que el cuadro sí sale, ¿qué se diferenciaba?** La respuesta aclaró que era una petición: sustituir y sacar directamente, sin preguntar.

### 3. Fuentes analizadas
- `SpreadEditorCanvas.handleDrop` y `photo(from:)`.
- La miniatura de la lista en `AlbumView` (`.draggable`).
- `AlbumWorkspace.drop(_:onCell:inSpread:action:)`.
- Versión 3.42.0.

### 4. Decisiones
- La lista arrastra ahora `list:<foto>`, tanto si la foto está en el álbum como si no, para distinguirla de lo que se arrastra desde otra casilla (`album:`) o desde la carpeta (`folder:`). `photo(from:)` lo acepta, así que soltarla en una zona libre o en una miniatura de pliego funciona igual que antes.
- `handleDrop`: con `list:` sobre una casilla ocupada se llama a `drop(..., action: .replaceAndRemove)`. En una casilla vacía entra como siempre.
- Arrastrar desde otra casilla sigue preguntando, con Intercambiar o Sustituir.
- Se quitó la traza temporal.

### 5. Alternativas descartadas
- **Quitar el cuadro en todos los arrastres:** la petición habla solo de la lista. Entre casillas, «Intercambiar» sigue siendo útil.

### 6. Pendiente de comprobar
- En modo a mano, «Sustituirla y que corra a los siguientes» (arrastrando entre casillas) acaba sacando la foto de antes igual que «sacarla», por la regla «o está en el álbum o no». Queda por decidir si en modo a mano esa opción se quita o hace otra cosa.
- **Cambio posterior** (petición: «si arrastro una foto que estaba en un pliego, el sustituir no la saca del album, la intercambia con la otra directamente sin preguntar»): desde la lista, si la foto ya está en un pliego se intercambian (`.swap`); si no está en el álbum, se sustituye y la de antes sale (`.replaceAndRemove`). Nunca se pregunta.

## 2026-11-30 — Cambiar de pliego no mueve la lista de fotos

*(arreglo claro, hecho directamente)*

### 1. La petición tal como se ha entendido
Al pulsar un pliego en la fila de pliegos, la lista de fotos del álbum no cambia su scroll. Tenía sentido cuando se resaltaban las fotos del pliego; ahora no.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumView` (`AlbumPhotoPicker`): el `onChange(of: album.selectedSpread)` que hacía `scrollTo`. Versión 3.42.0.

### 4. Decisiones
- Se quita ese `onChange`. Se mantiene el desplazamiento al elegir una casilla, hasta su foto, que se pidió el 2026-11-29.

### 5. Alternativas descartadas
- Ninguna.

### 6. Pendiente de comprobar
- Nada.

## 2026-11-30 — Indicador de la proporción de la foto en la casilla

### 1. La petición tal como se ha entendido
*(confirmada por el usuario: «si»; plan aprobado: «dale»)*

En el pliego grande, las casillas con foto enseñan en la esquina superior derecha un indicador pequeño con la forma de la foto:
- **Qué indica:** la proporción **original** de la foto, la del fichero ya girado según su orientación, no la de la casilla.
- **Cómo:** un rectángulo pequeño dibujado, sin texto, con esa forma (apaisado, vertical o cuadrado), sobre un fondo semitransparente para que se vea sobre cualquier foto. Si la casilla tiene además el candado de foto fijada, el rectángulo va a su lado.
- **Cuándo:** solo en la casilla bajo el ratón o en la casilla elegida. No sale en la exportación, ni en las miniaturas de la fila de pliegos, ni en la portada.

### 2. Preguntas y respuestas
- **¿Qué proporción indica?** «La original de la foto». Descartadas la de la casilla y las dos juntas.
- **¿Cómo se ve?** «Un rectángulo dibujado». Descartados el texto («3:2») y el rectángulo con texto.
- **¿Cuándo se ve?** «Al pasar el ratón o elegir la casilla». Descartado: siempre.

### 3. Fuentes analizadas
- `SpreadEditorCanvas.cellView` (versión 3.43.0): ya tiene en la esquina superior derecha el candado de foto fijada, y en otra esquina los avisos de ppp y caras.
- `document.info[foto].aspect`, la proporción de la foto ya girada.

### 4. Decisiones
- **`AlbumPhotoShapeBadge`** (en `SpreadEditorCanvas.swift`): rectángulo con contorno blanco cuyo lado largo mide 14 pt y el corto lo que le toque (4 pt como mínimo). Iba en un círculo oscuro semitransparente de 22 pt; a petición del usuario («deja solo el icono, sin el circulo alrededor») va sin fondo, con una sombra para que se vea sobre fotos claras. Su ayuda dice «apaisada», «vertical» o «cuadrada», con un margen del 2 % para la cuadrada.
- **Proporción:** sale de `AlbumWorkspace.photoAspect(_:)`, que usa la analizada (`info.aspect`, ya girada) o, si falta, la del fichero de la carpeta.
- **Cuándo sale:** el estado `hoveredCell` del editor y la casilla elegida deciden cuándo sale. No sale en la portada, al encuadrar ni al arrastrar una guía.
- **Dónde:** en la esquina superior derecha, al lado del candado de foto fijada si lo hay. También en los marcos del pliego libre.
- Tres textos nuevos en el catálogo, traducidos al inglés.

### 5. Alternativas descartadas
- Las de las preguntas: la proporción de la casilla, el texto y que se vea siempre.

### 6. Pendiente de comprobar
- Probarlo con el ratón: que no tape nada importante en casillas pequeñas.

## 2026-11-30 — Número fijo de pliegos y máximo de fotos por pliego

### 1. La petición tal como se ha entendido
*(confirmada por el usuario: «si», también el rango de 2 a 24)*

**El problema:** con un tipo de 6 pliegos fijos y 83 fotos, crear el álbum y pulsar «Todas» deja 15 pliegos. Un pliego admite como mucho 12 fotos (6 por página), así que en 6 pliegos caben 72. Cuando no caben, el reparto olvida el número fijo y pone los pliegos que le parecen naturales.

**Lo que se quiere:**
1. **El número fijo de pliegos se respeta siempre.** Si las fotos no caben, los pliegos se llenan por orden y las últimas de la lista (por nombre o fecha, según esté ordenada) quedan fuera del álbum, sin check.
2. **Aviso:** al quedarse fotos fuera, sale un aviso con cuántas no caben, por ejemplo «11 fotos no caben en los 6 pliegos del álbum (máximo 12 por pliego) y se han quedado fuera».
3. **Nuevo ajuste «Máximo de fotos por pliego»** en el formulario del tipo de álbum y en «Ajustes del álbum». Por defecto 12; se propone un rango de 2 a 24.
   - Con dos páginas, cada una admite como mucho la mitad (16 por pliego → 8 por página).
   - Con hoja entera, el máximo vale para todo el pliego.
   - Vale también sin número fijo: el reparto nunca pone más fotos que ese máximo en un pliego.
   - El «+» de fotos del pliego tampoco pasa de ese máximo.
4. **Álbumes y tipos ya guardados:** sin el ajuste, valen 12, como ahora.

### 2. Preguntas y respuestas
- **Petición:** «si el album tiene un numero de pliegos definido, cuando creo el album y le doy a incluir todas las fotos... ¿por que aumenta el numero de pliegos?».
- **No se reproducía con 33 fotos.** Se preguntaron los pasos: «Crear y pulsar "Todas"». El usuario pidió generar 50 JPG de ejemplo en `2026-11-15 MARINA/JPG` (`Ejemplo 01.jpg` … `Ejemplo 50.jpg`, copias de sus fotos). Con 83 fotos se reprodujo: 15 pliegos.
- **Cuando las fotos no caben en los pliegos fijados, ¿qué se prefiere?** «Mantener el número fijo, y en los ajustes del álbum (y tipo de álbum) poder especificar un máximo de fotos por pliego, que por defecto será 12». Descartados: añadir solo los pliegos que falten y subir el máximo sin ajuste.
- **¿Cuáles se quedan fuera?** «Las últimas de la lista». Descartado: no dejar meterlas.
- **¿Y el límite por página?** «La mitad del máximo». Descartado: dejarlo siempre en 6.

### 3. Fuentes analizadas
- `AlbumAutoLayout.solveRun` (versión 3.43.0):
  - `maxPerSpread = maxPerPage * 2`;
  - si `photos.count > count * maxPerSpread`, usa `freeCuts`, sin número fijo;
  - `maxPerPage = 6`, `maxFullSpread = 6`.
- `AlbumAutoLayout.redistribute`: el número del último tramo.
- `AlbumSpec`: ajustes del tipo y del álbum.
- `AlbumSpecForm`.

### 4. Decisiones
- Plan aprobado («dale»).
- **`AlbumSpec.maxPhotosPerSpread`** (`Int?`, se guarda; `nil` = 12):
  - `photosPerSpread` lo acota entre 2 y 24 (`photosPerSpreadRange`);
  - `photosPerPage` es la mitad.
- **Fuera los límites fijos.** Desaparece `AlbumAutoLayout.maxPerPage` (6). El planificador, la división (⅓-⅔) y la app leen `spec.photosPerPage` y `spec.photosPerSpread`. La hoja entera admite `photosPerSpread`. El pliego entero cruzando el lomo sigue con su tope de 6 (`maxFullSpread`): es un tope de lo que se prueba, no del álbum.
- **`solveRun` con número fijo.** Si las fotos superan la capacidad, solo entran las primeras (`prefix`). La capacidad es el número de pliegos × máximo, y los pliegos de una sola página cuentan la mitad. Así siempre hay `fixedCuts` y ya no se cae en `freeCuts`, que ponía los pliegos que hicieran falta.
- **App:** al acabar `redistribute`, las fotos sin colocar salen del álbum (`withoutUnplaced`). Con número fijo, `notice` muestra la alerta «Fotos que no caben» con cuántas, cuántos pliegos y el máximo.
- **Controles:** el «+» de página y de pliego, `setPageCount`, la rejilla vacía (`setPhotoCount`) y pasar una foto a la otra página usan el máximo del álbum.
- **Formulario** (`AlbumSpecForm`, para el tipo y para «Ajustes del álbum»): «Fotos por pliego», un control de 2 a 24. En 12 se guarda `nil`.
- **Tests:** 83 fotos en 6 pliegos dejan 72 dentro (las primeras); con 16 por pliego caben todas y no más de 8 por página; sin número fijo, ningún pliego pasa de 4 con máximo 4; los tipos antiguos se leen con 12 y el valor se guarda.
- Comprobado en la app con las 83 fotos (copia en el scratchpad): 6 pliegos de 12 fotos, 72 de 83 en el álbum y el aviso.

### 5. Alternativas descartadas
- **Añadir solo los pliegos que falten:** el usuario prefirió mantener el número fijo.
- **Subir el máximo por pliego sin ajuste:** el usuario quiere decidirlo él.
- **No dejar meter las que no caben:** se prefirió que entren y salgan las últimas, con un aviso.
- **Mantener 6 por página aunque el máximo suba:** con 16 por pliego no cabrían en dos páginas.

### 6. Pendiente de comprobar
- Con máximos altos (20-24 por pliego), cuánto tarda el reparto y si las composiciones de 10-12 fotos por página se ven bien.
- Si las fotos que no caben quedan entre dos pliegos con candado, salen las últimas de ese tramo, no las del final del álbum.
- Borrar los 50 `Ejemplo NN.jpg` de MARINA cuando ya no hagan falta (los pidió el usuario).

## 2026-11-30 — Al cambiar de sesión se cierra el álbum en curso

*(arreglo claro, hecho directamente tras una pregunta)*

### 1. La petición tal como se ha entendido
Al cambiar de sesión, el álbum que estaba abierto se cierra y no se abre ninguno de la sesión nueva: se elige desde el selector de álbumes.

### 2. Preguntas y respuestas
- **¿Es algo que pasa y no debería, o algo que quieres que pase?** (hoy se abría el primer álbum de la sesión nueva). «Quiero que se cierre».

### 3. Fuentes analizadas
- `AlbumWorkspace.folderChanged()`, versión 3.43.0, llamado desde `AppState` al cambiar la carpeta de origen.

### 4. Decisiones
- Si cambia la carpeta de álbumes (otra sesión), `open(nil)`: no hay álbum abierto. Antes se guarda lo pendiente (`flushSave`).
- **Al abrir la app** (aún no había biblioteca de álbumes) se sigue abriendo el primero, como antes: no es un cambio de sesión.
- Una carpeta distinta dentro de la misma sesión (misma carpeta de álbumes) no cambia nada.

### 5. Alternativas descartadas
- **No abrir ninguno tampoco al arrancar:** la petición habla de cambiar de sesión.

### 6. Pendiente de comprobar
- Que al arrancar con la última sesión se siga viendo su primer álbum.

## 2026-11-30 — La lista no siempre se desplaza a la foto de la casilla pulsada

*(arreglo claro, hecho directamente)*

### 1. La petición tal como se ha entendido
A veces, al pulsar una casilla con foto, la lista de fotos del álbum no se desplaza hasta esa foto (captura con la casilla elegida y la lista en otro sitio). Tiene que hacerlo siempre.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `AlbumView` (`AlbumPhotoPicker`): `onChange(of: album.selectedCell)` y `SpreadEditorCanvas.select`. Versión 3.43.0.

### 4. Decisiones
Se encontraron tres causas:
1. **La casilla ya estaba elegida.** Si estaba elegida y se movía la lista a mano, al volver a pulsarla no cambiaba la selección y no había desplazamiento. Ahora `AlbumWorkspace.cellTapCount` sube con cada pulsación y la lista lo sigue.
2. **La foto se había pulsado antes en la lista.** Si la foto de la casilla era la última pulsada en la lista, se salía antes de desplazar. Ahora esa condición solo decide si la lista conserva el foco; desplazarse, se desplaza siempre.
3. **La rejilla de miniaturas es perezosa.** Una foto lejana aún no existe y el primer `scrollTo` se puede quedar corto. `scrollToPhoto` lo repite a los 250 ms.

### 5. Alternativas descartadas
- **Rejilla no perezosa:** con muchas fotos se dibujarían todas las miniaturas de golpe.

### 6. Pendiente de comprobar
- Con listas largas (cientos de fotos), que el segundo `scrollTo` llegue siempre.

## 2026-11-30 — Carpeta «ALBUMES», web con subpasos y capturas nuevas con «UN PASEO CON SAM»

### 1. La petición tal como se ha entendido
*(confirmada: el usuario contestó con el RAW que usar, `/Users/marcosesperon/Desktop/CAOBA/8016365993.cr3`)*

1. **Carpeta de álbumes por defecto: «ALBUMES».** Solo cambia el valor por defecto (`SessionLayout.defaultOutputs[.album]` y la carpeta de reserva de `AlbumWorkspace`). Lo usan las instalaciones nuevas y «Restablecer» en Ajustes › Sesiones. Los ajustes ya guardados y las carpetas «Álbum» que ya existen no se tocan.
2. **`README.md`:** al día con lo último (álbum: pliegos fijos, fotos por pliego, forma de la foto, carpeta ALBUMES…).
3. **`index.html`, cabecera:** el bloque principal (título CAOBA, texto, botones y versión) va centrado y desaparecen las dos tarjetas de la derecha («Slideshow 25 fps · H.264» y «Collage 1049 plantillas»).
4. **`index.html`, «Lo que hace»:** Slideshow, Collage y Álbum llevan detrás de su paso principal 3 o 4 subpasos (03.1, 03.2…). Cada subpaso:
   - tiene su texto, en español y en inglés, y su captura;
   - cambia la captura fija de la derecha al pasar con el scroll;
   - sale sangrado en el índice de la izquierda, bajo su módulo.

   Sin JS o en móvil se ven uno debajo de otro, como los demás. Los otros módulos quedan como están.
5. **Todas las capturas, nuevas**, con la sesión «2026-06-30 UN PASEO CON SAM» (67 JPG):
   - las de la web y la social (`og`);
   - las de los subpasos;
   - el montaje de varias ventanas.

   El usuario tiene permiso para publicarlas. Se trabaja **en la sesión real** del Escritorio (`Escritorio/CAOBA/2026-06-30 UN PASEO CON SAM`): se quedan ahí el slideshow, los collages, el álbum y lo demás que se cree. Las preferencias se restauran al acabar.
   - Tarjeta y Recuperar fotos: con imágenes y carpetas temporales hechas con fotos de esta sesión.
   - Shutter Count: con un RAW con contador, que la sesión no tiene (su carpeta RAW está vacía).
   - PNG y WebP como siempre.

### 2. Preguntas y respuestas
- **Petición:** «en ajustes, la subcarpeta de los albumes que se llame "ALBUMES" por defecto / actualiza el md y el index. en el index: cabecera centrada y sin las pildoras de la derecha [captura con las dos tarjetas tachadas]; en el bloque de lo que hace, en aquellas funcionalidades que son mas potentes, añade un subnivel mas de pasos con informacion y captura de pantalla / regenera todas las capturas, usa siempre la sesion "UN PASEO CON SAM"».
- **¿Hasta dónde llega «ALBUMES»?** «Solo el valor por defecto». Descartados: cambiar también a quien tenía «Álbum» y renombrar las carpetas.
- **¿Qué funcionalidades llevan subpasos?** Slideshow, Collage y Álbum. Descartados: Descargar tarjeta, Procesado y Metadatos.
- **¿Cómo encajan los subpasos?** Como pasos propios con scroll. Descartado: un desplegable dentro del paso.
- **¿Hay permiso para publicar las fotos de esa sesión?** «Sí, tengo permiso».
- **¿Dónde se monta lo de las capturas?** «En la sesión real». Descartado: una copia temporal.
- **¿Qué RAW se usa para Shutter Count?** `/Users/marcosesperon/Desktop/CAOBA/8016365993.cr3`.

### 3. Fuentes analizadas
- `SessionLayout.defaultOutputs`.
- `AlbumWorkspace.folderChanged`.
- `index.html`: cabecera, `#modulos` y el JS de la secuencia.
- `docs/documentacion.md`: «Capturas» y «La web».
- `README.md`.
- `assets/screenshots/`.

### 4. Decisiones
- Plan aprobado («dale»).
- **ALBUMES:**
  - `SessionLayout.defaultOutputs[.album] = "ALBUMES"`, con test: por defecto ALBUMES, y quien tenía «Álbum» guardado lo conserva;
  - la carpeta de reserva de `AlbumWorkspace` también pasa a ALBUMES.
  - **Ojo:** los ajustes de sesiones que no tenían guardada la carpeta de álbumes (como los del usuario, guardados antes de que existiera) pasan a usar ALBUMES. Sus carpetas «Álbum» dejan de verse hasta renombrarlas o poner «Álbum» en Ajustes.
- **Web:**
  - cabecera centrada y sin `.side`;
  - 13 `article.step.sub`: Slideshow 01.1-01.4, Collage 02.1-02.4 y Álbum 03.1-03.5;
  - `li.sub` en el índice;
  - textos al día: álbum, varias ventanas y los `alt`.
- **Capturas:** las 18 de antes y las 13 nuevas, con SAM; el procedimiento está en `docs/documentacion.md`.
- **Arreglos encontrados al hacer las capturas:**
  - **Análisis de caras del álbum que no terminaba.** `folderChanged` cancelaba el análisis al volver a leer la misma carpeta y salía sin arrancarlo («Analizando caras: faltan 67» para siempre). Ahora solo se cancela al cambiar de carpeta de álbumes.
  - **Ayuda de «Con candado».** Seguía diciendo «Se pone solo al retocarlo a mano»; ahora dice «Solo lo pones y lo quitas tú».
- **Estados de arranque nuevos:**
  - `text.title` y `text.subtitle`; `text.demo` ahora espera a que se lea la carpeta, porque si no la configuración pisaba los textos;
  - `album.demoName`;
  - `album.relayout`.
- **En la sesión real quedan:**
  - `JPG/.caoba`, con el título y la música;
  - `MUSICA/`, con dos mp3 copiados de Descargas;
  - `ALBUMES/Sam`.

### 5. Alternativas descartadas
- **Copia temporal de la sesión:** el usuario prefirió la sesión real.
- **Música en Descargas:** macOS pide permiso y bloquea las capturas mientras el aviso está abierto.
- **Varias ventanas con dos sesiones:** solo hay una sesión de muestra. La segunda ventana es Shutter Count, sin sesión.

### 6. Pendiente de comprobar
- **DMG del actualizador:** seguían conectadas 10 de `$TMPDIR/caoba` (CAOBA 3.28-3.44). Parece que el actualizador no las desconecta al terminar; se desconectaron a mano para la captura de la tarjeta.
- **Simulador de iOS:** la imagen «iOS 27.0 Simulator» sigue saliendo en la lista de tarjetas con `recoveryDiskImages`.
- **Revisión en el navegador:** que el usuario revise la web en local (subpasos y cabecera) antes de publicar.

## 2026-11-30 — «Mantener las proporciones» en Collage

### 1. La petición tal como se ha entendido
*(confirmada: «si»; plan aprobado: «dale»)*

Una opción «Mantener las proporciones» en Collage que funcione como la del álbum:
1. **Qué hace:** en cada collage, las casillas toman la proporción de copia de su foto (2:3, 3:4, 4:5, 5:7 o 1:1). Solo una foto se adapta para llenar, como mucho un 30 %. Si no basta, la rejilla queda centrada en el lienzo, con borde del color de fondo.
   - El lienzo **mantiene su proporción** de salida (1:1, 16:9…).
   - Se usa el mismo motor que el álbum (`AlbumPrintRatios`).
2. **Dónde vale:**
   - la Secuencia: los collages que crea «Componer», aleatorio o según el contenido, y los que se editan a mano;
   - la pestaña Aleatorias;
   - los collages del Slideshow en modo collages.
   - **No** vale en el carrusel.
3. **Plantillas que no se pueden ajustar** (círculos, fotos giradas, polígonos o fotos superpuestas): se siguen usando como siempre, con sus fotos recortadas, y llevan un aviso pequeño en su miniatura.
4. **Elegir plantilla:** con la opción activa, «Componer» y Aleatorias prefieren entre las plantillas permitidas la que, ya ajustada, llena el lienzo. Si ninguna llena, la que deja menos borde.
5. **Dónde se activa:**
   - una casilla «Mantener las proporciones de las fotos» en Salida, guardada con la configuración de Collage de la sesión y en los presets;
   - en el editor de cada collage, un **«Estirar»** que llena el 100 % solo ese collage, aunque una foto se aleje mucho de su proporción;
   - apagada, todo queda como ahora.

### 2. Preguntas y respuestas
- **Petición:** «en la funcionalidad de collage, ¿podríamos tener algún parámetro similar al mantener proporciones que implementamos en el álbum con la misma funcionalidad?». Se explicó cómo podía hacerse y el usuario contestó «dale».
- **¿Qué pasa con el lienzo si no llena?** Se mantiene, como el álbum. Descartados: un lienzo que se adapta y uno que se adapta dentro de un margen.
- **¿Dónde se aplica?** Secuencia, Aleatorias y Slideshow en modo collages. Descartado: el carrusel.
- **¿Y las plantillas que no se pueden ajustar?** Se quedan como están. Descartado: ocultarlas.
- **¿Cómo se activa y si lleva «Estirar»?** Casilla general y «Estirar» en cada collage. Descartados: solo la casilla general, y un «Estirar» general.
- **¿«Componer» y Aleatorias prefieren las plantillas que llenan?** Sí.

### 3. Fuentes analizadas
- `CollageTemplate` y `CollageCell`: rectángulos relativos, más círculos, giros, polígonos y superpuestas.
- `templates.json`, con 1049 plantillas.
- `CollageRenderer`: `assignByAspect` y el recorte con `CropGeometry`.
- `ContentComposer`.
- En el álbum: `AlbumPrintRatios`, `AlbumNode` y `Planner.printFitted`.
- Versión 3.45.0.

### 4. Decisiones
- **Motor nuevo, `CollagePrintFit`**, que reutiliza `AlbumPrintRatios`: `variants`, `natural`, `isReasonable` y los mismos límites (30 % sin estirar y 2,5 veces estirando).
  - Las plantillas de rejilla se pasan al árbol del álbum buscando cortes de lado a lado; son 625 de 1049.
  - Las casillas recolocadas se guardan en la misma plantilla (`CollageRow.template`), así que el render, la vista previa, el editor y el Slideshow no cambian.
- **Al elegir plantilla:**
  - «Componer» según el contenido resta por cómo queda cada grupo: casi nada si llena, 0,8 por foto con borde y 1,2 por foto si no se puede ajustar;
  - Aleatorias y «Componer» aleatorio sortean entre las que llenan.
- **Cambio sobre el plan:** al principio las no ajustables restaban menos que el borde (0,2) y «Componer» elegía círculos y fotos giradas, que recortan. Ahora restan más que el borde (1,2), porque recortar es justo lo que la opción evita. Se siguen pudiendo elegir a mano y se usan si no hay otra.
- **Dónde se guarda:**
  - la casilla, en el `.caoba` de la sesión y en los presets (campo opcional: los presets de antes se leen sin la opción);
  - «Estirar», en cada collage (`SequenceItem.stretch`); en el Slideshow se guarda (`stretchRows`), y en Collage dura lo que la secuencia, que no se guarda.
- **Tests (`CollagePrintFitTests`):**
  - rejillas a árbol;
  - solo una se adapta y el lienzo no cambia;
  - centrada con borde si no llena, y «Estirar»;
  - las no ajustables quedan tal cual;
  - «Componer» prefiere la que llena.
- **Comprobado con SAM:** con la opción, «Componer» según el contenido deja rejillas que llenan, sin círculos ni fotos giradas. Aleatorias también, y el editor enseña «Estirar».
- **Estado de arranque nuevo:** `collage.keepRatios`. Se aplica después de leer la configuración de la sesión; antes esta lo pisaba.

### 5. Alternativas descartadas
- **Aplicarlo al carrusel:** descartado por el usuario.
- **Ocultar las plantillas no ajustables:** el usuario prefirió dejarlas, con una marca.
- **Un lienzo que se adapta a las fotos:** el usuario prefirió mantener la proporción de salida.
- **Penalizar poco las no ajustables:** «Componer» las elegía en lugar de rejillas, y recortaban.

### 6. Pendiente de comprobar
- Probarlo con más sesiones: si el borde de las rejillas que no llenan se ve bien con fondos de color y esquinas redondeadas.
- Con separaciones muy pequeñas, una rejilla centrada a menos del 1 % del borde se dibuja con la separación entera en ese lado (`cellRect` la trata como de borde): un desplazamiento mínimo.
- **Cambio posterior** (petición: «deja por defecto activa la check de mantener las proporciones de las fotos en la salida de collage»): en Collage la casilla viene marcada. Los presets y lo último usado sin el campo también la dejan activa. Una sesión que la tenga guardada apagada la conserva apagada. El Slideshow no cambia: allí sigue apagada por defecto.
- **Cambio posterior** (petición: «sí, déjala activa por defecto también en el slideshow»): en el Slideshow también viene marcada (`csKeepPrintRatios = true`, también al reiniciar la configuración). Ahora se guarda siempre, también apagada, porque antes apagada no se escribía. Un montaje guardado sin el campo, de antes o de la 3.46.0 apagado, se lee activo.

## 2026-11-30 — Imagen principal en el README

*(arreglo claro, hecho directamente)*

### 1. La petición tal como se ha entendido
Que el `README.md` enseñe al menos la imagen principal de la web (la captura del Slideshow), para que se vea en la portada del repositorio en GitHub.

### 2. Preguntas y respuestas
- Ninguna.

### 3. Fuentes analizadas
- `README.md` y la cabecera de `index.html` (versión 3.46.1).

### 4. Decisiones
- Debajo de las insignias va `assets/screenshots/slideshow.png`, la misma de la cabecera de la web, enlazada a la web.
- Debajo, un pie pequeño que lleva a la web para ver el resto de capturas.
- PNG y no WebP, por compatibilidad con cualquier visor de Markdown.

### 5. Alternativas descartadas
- **Poner todas las capturas en el README:** lo alargarían mucho; ya están en la web, paso a paso.

### 6. Pendiente de comprobar
- Que se vea bien en GitHub tras el push.

## 2026-12-02 — Cerrar la app al cerrar la última ventana

### 1. La petición tal como se ha entendido
Al cerrar la última ventana de trabajo, CAOBA se cierra del todo, en lugar de quedarse abierta en el Dock sin ventanas.

Confirmado: «OK».

### 2. Preguntas y respuestas
- **Petición:** «¿se puede hacer que se cierre la app completamente al cerrar la última ventana?».
- **Se explicó** qué pasaría con:
  - los trabajos en marcha: sale el aviso, como con ⌘Q;
  - las ventanas al volver a abrir: al cerrarlas todas a mano, solo una con la sesión activa;
  - la ventana de Ajustes: no cuenta.

  También se ofreció conservar la lista de ventanas. El usuario contestó «OK» a la propuesta principal.

### 3. Fuentes analizadas
- `AppModel.register`/`unregister`, `saveWindows`, `confirmQuit` y `quit`.
- `CaobaAppDelegate.applicationShouldTerminate`.
- `WindowRoot`: `WindowLink` y `WindowCloseGuard`.
- Versión 3.46.1.

### 4. Decisiones
- En `unregister`, si no quedan ventanas (con la app ya arrancada, sin estar saliendo ni en capturas), `NSApp.terminate(nil)` un instante después. Así pasa por `applicationShouldTerminate`, que pregunta si hay trabajos de toda la app.
- **No se usa `applicationShouldTerminateAfterLastWindowClosed`:** cuenta también la ventana de Ajustes, y con ella abierta no saldría.
- **Comprobado** con una instancia de prueba y un estado de arranque temporal que cerraba su única ventana: la app termina. Ya está quitado.

### 5. Alternativas descartadas
- **`applicationShouldTerminateAfterLastWindowClosed`:** por la ventana de Ajustes.
- **Conservar la lista de ventanas al cerrarlas todas:** no se pidió.

### 6. Pendiente de comprobar
- Con el ratón: cerrar la última ventana con el botón rojo y con ⌘W. Una instancia en segundo plano no se dejaba cerrar con `performClose`, solo con `close()`.

## 2026-12-05 — Al cambiar de sesión, el álbum anterior se escribía en la sesión nueva

*(arreglo claro, hecho directamente)*

### 1. La petición tal como se ha entendido
Con un álbum abierto, al elegir otra sesión en el menú superior se creaba en la sesión nueva una carpeta con el álbum de la anterior. Al cambiar de sesión el álbum se cierra, y nada de la sesión anterior debe escribirse en la nueva.

### 2. Preguntas y respuestas
Ninguna: el fallo y lo esperado estaban claros.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Model/Album/AlbumWorkspace.swift` (`folderChanged`, `open`, `flushSave`, `write`), versión 3.46.1 + commit «Cerrar la app al cerrar la última ventana».

### 4. Decisiones
- La causa: `folderChanged` cambiaba `library` a la carpeta de álbumes de la sesión nueva y luego llamaba a `open(nil)`, que empieza con `flushSave()`. En ese momento `name` y `document` seguían siendo los del álbum anterior, así que se guardaba en la carpeta nueva.
- El arreglo: un `closeCurrent()` que, antes de cambiar de carpeta, guarda lo pendiente en la carpeta de siempre y corta el guardado, el análisis de caras y el reparto en segundo plano (sube `revision` para que un reparto que acabe tarde no se aplique), y deja el álbum cerrado.

### 5. Alternativas descartadas
- Solo quitar el `flushSave()` de `open`: lo necesita al cambiar de álbum dentro de la misma sesión, y no cortaba un reparto o un guardado programado que terminase después del cambio.

### 6. Pendiente de comprobar
- Probar a mano: un álbum abierto con cambios recientes, cambiar de sesión y comprobar que la nueva no tiene carpeta del álbum y que el de la anterior conserva los cambios.
- Las carpetas que ya se crearon por el fallo en otras sesiones hay que borrarlas a mano.

## 2026-12-07 — Collage: lista de fotos y arrastrar como en el álbum

### 1. La petición tal como se ha entendido
Rehacer la pestaña Collage para que funcione como el álbum, sin perder lo que hace hoy (Componer, Aleatorio, plantillas, «Mantener las proporciones», «Estirar», ajustes de salida y presets):

- **Collages con nombre**: cada sesión puede tener varios, en `Collages/<nombre>/` (fichero del collage + imágenes generadas). Cabecera con el collage abierto: nuevo, abrir, duplicar, renombrar, borrar. Al cambiar de sesión se cierra el abierto.
- **Lista de fotos propia** de cada collage, igual que la del álbum: cargar desde una carpeta o por etiqueta de Finder (sumar o sustituir, copiar o enlazar las de fuera de la sesión), arrastrar desde Finder, reordenar, miniaturas con tamaño ajustable y lupa, check y fondo rojo en las que no están en ningún collage. Pulsar una foto que no está la mete y recompone desde el collage que se ve en adelante; pulsar una que está lleva a su casilla. Borrar o clic derecho la sacan.
- **Paneles como el álbum**: fotos a la izquierda, el collage elegido en grande en el centro, fila de collages abajo, opciones de salida en un botón de la cabecera y «Generar» en la cabecera (sin la barra de destino de abajo).
- **Un solo modo**: la fila se llena con «Componer» (plantillas según las fotos) o «Aleatorio» (sorteo) y luego se retoca: cambiar la plantilla de un collage, añadir y quitar collages. El carrusel de Instagram sigue como hoy, en una pestaña aparte.
- **Cada casilla guarda su foto** (ya no se reparten por orden). Candado por collage, que solo pone y quita el usuario: recomponer no toca los collages con candado.
- **En el collage en grande**: soltar desde la lista (sobre una ocupada, sustituye y saca la anterior; si la foto ya estaba en otro collage, se intercambian), arrastrar entre casillas (intercambia, también entre collages de la fila), encuadre en el sitio (mover y ampliar dentro de la casilla) y Borrar para quitar la foto. Deshacer ⌘Z / ⇧⌘Z con ↶ ↷.
- **Generar**: todos (o solo el que se ve) en `Collages/<nombre>/` como «Nombre 01.jpg», «02»…; lo que sobre de la vez anterior va a la Papelera.
- **Sesiones con Collage de antes**: empiezan sin collages; sus ajustes de salida guardados son el punto de partida del nuevo.
- El Slideshow en modo collages no cambia.

**Confirmada** por el usuario («si»).

### 2. Preguntas y respuestas
- **¿La lista de fotos de Collage es propia (como la del álbum) o la común de la ventana?** → Propia, como el álbum.
- **¿Dónde se guarda la lista: una por sesión o varios collages con nombre?** → Varios con nombre, como los álbumes (nuevo, abrir, duplicar, borrar; cada uno con su lista y su secuencia).
- **¿Dónde van los collages con nombre?** → En `Collages/<nombre>/` de la sesión, con su fichero y las imágenes que genere (como el álbum); la barra de destino desaparece en Collage.
- **¿Cómo se reparten los paneles?** → Como el álbum: fotos a la izquierda, el collage elegido en grande en el centro (donde se sueltan fotos), la fila de collages abajo y las opciones de salida en un botón de la cabecera.
- **¿Cómo encajan los modos Secuencia, Aleatorias y Carrusel?** → Uno solo: cada collage con nombre es una fila de collages que se llena con «Componer» o «Aleatorio» y luego se retoca a mano (plantilla, fotos, añadir o quitar collages). El carrusel se queda como está, en una pestaña aparte.
- **¿Qué pasa al pulsar una foto que no está en ningún collage?** → Entra y se recompone, como en el álbum: «Componer» reparte de nuevo desde el collage que se ve en adelante (los de antes no se tocan). Cada casilla guarda su foto.
- **¿Llevan candado los collages?** → Sí, como en el álbum: solo lo pones y lo quitas tú, y con candado recomponer no toca ese collage.
- **¿Qué se puede hacer con las casillas del collage en grande?** → Todo: soltar desde la lista (sustituye y saca la anterior; si ya estaba en otro collage, se intercambian), arrastrar entre casillas (intercambia), encuadre en el sitio con Borrar para quitar la foto, y deshacer ⌘Z / ⇧⌘Z con botones ↶ ↷.
- **¿Qué pasa con las sesiones que ya tenían Collage configurado?** → Empiezan vacías (sin collages con nombre hasta pulsar «Nuevo»); sus ajustes de salida guardados son el punto de partida del collage nuevo.
- **Al generar otra vez, ¿qué pasa con las imágenes de antes?** → Se sustituyen: se reescriben «Nombre 01.jpg», «02»… y las que sobren van a la Papelera. Además se puede generar solo el collage que se ve.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Modules/CollageView.swift`, `Views/Shared/CollageSequenceEditor.swift`, `CollagePreview.swift`, `CollageResultView.swift`, `TemplateViews.swift` (versión 3.46.2).
- `CaobaApp/Sources/Model/Album/AlbumWorkspace.swift`, `Views/Modules/Album/AlbumView.swift` (`AlbumPhotoPicker`) y `AlbumLoadSheet.swift` (versión 3.46.2).
- `CaobaCore`: `CollageRenderer`, `CropGeometry`, `CollagePrintFit`, `ContentComposer`, `AlbumDocument` (`AlbumLibrary`, `AlbumListOrigin`), `AlbumOrder`, `AlbumPhotoRef`.

### 4. Decisiones
- **Documento propio en CaobaCore** (`CollageDocument`): cada casilla guarda su foto. Las operaciones (soltar, intercambiar, cambiar plantilla, recomponer respetando candados) son funciones puras con tests, igual que las del álbum.
- **`CollageSettings` pasa a CaobaCore**: va dentro de cada collage y sigue siendo lo que guardan los presets (mismas claves, los presets de antes se leen igual).
- **Misma biblioteca que el álbum** (`AlbumLibrary` con otra extensión) en `Collages/<nombre>/`: nombres sin repetir, renombrar y borrar ya estaban resueltos.
- **Lista de fotos compartida**: la del álbum se sacó a `PhotoListPanel` + `PhotoListModel` (y `PhotoLoadSheet`, `PhotoListFiles`), que cumplen el álbum y el collage. Así no hay dos copias y el álbum se ha vuelto a probar.
- **Encuadre automático por foto** (`autoFocus`) y encuadre a mano por casilla: al intercambiar o mover una foto, su encuadre automático la sigue y el puesto a mano se reinicia.
- **Zoom por casilla**: nuevo en el motor (`CollageRow.zooms`, `CropGeometry.rect(…, zoom:)`), opcional; el Slideshow no lo usa.
- **Casillas vacías** (`CollageRow.emptyCells`): se dibujan con el fondo; un collage vacío no se genera.
- **Pulsar una foto de fuera**: primero una casilla vacía del collage que se ve (el usuario la dejó para eso); si no hay, se recompone desde ese collage.
- **«Ninguna»** quita todos los collages (vaciar las casillas dejaría collages vacíos sin sentido); se deshace con ⌘Z.
- **Generar** numera por el sitio en la fila y manda a la Papelera las «Nombre NN.jpg» que sobran (solo al generar todos).
- **Pestañas «Collages» / «Carrusel»**: el carrusel no cambia; se separó a `CollageCarouselView` y comparte el formulario de salida (`CollageOutputForm`).
- **Arreglo claro, hecho directamente** (pedido a mitad del trabajo): con la sección vacía, el aviso «Sin collages en esta sesión» salía pegado arriba a la izquierda; ahora ocupa todo el sitio y queda centrado.

### 5. Alternativas descartadas
- **Seguir con `SequenceItem` y fotos por orden**: no permite soltar una foto en una casilla concreta ni intercambiar, que era el centro de la petición.
- **Copiar la lista del álbum para el collage**: dos copias de casi 300 líneas que se separarían con el tiempo.
- **Editor de encuadre en una hoja aparte** (el de antes): se pidió encuadrar en el sitio; la hoja se queda para el Slideshow.
- **Arrastrar la casilla elegida para intercambiarla**: chocaba con arrastrar para encuadrar. La elegida se encuadra; las demás se arrastran para intercambiar.

### 6. Pendiente de comprobar
- Probar a mano con el ratón: soltar desde la lista, arrastrar entre casillas y entre collages (pasando por la fila), pellizcar para ampliar, Borrar y ⌘Z. En las pruebas automáticas se comprobaron crear, componer las 67 fotos (27 collages), elegir casilla, generar y el álbum con la lista compartida.
- Las capturas de la web y el README de Collage usan las pruebas de arranque de antes (`collage.autocompose`, `collage.tab=random`): hay que rehacerlas.
- La sección `collage` del `.caoba` de cada sesión guarda aún `compose` y `keepPrintRatios` de antes: solo se leen como punto de partida al crear un collage.

## 2026-12-07 — Carrusel: también como el álbum

### 1. La petición tal como se ha entendido
Que el carrusel de Instagram funcione igual que los collages con nombre recién hechos:

- **Sin pestañas**: «Nuevo…» pide el tipo, «Collages» o «Carrusel de Instagram», y en el carrusel su formato (4:5, 1:1 o 3:4). El tipo no cambia después; el formato sí (en «Opciones»; cada tramo pasa al mismo tramo del formato nuevo, como ahora).
- **Un carrusel con nombre** se guarda como los collages, en `Collages/<nombre>/`, con su propia lista de fotos (la misma lista que el álbum y los collages: cargar por carpeta o etiqueta, check verde y fondo rojo).
- **La fila de abajo** son los tramos del carrusel, dibujados de seguido con los cortes de las diapositivas y su número; **en grande**, el tramo elegido con sus cortes, donde se sueltan fotos de la lista, se intercambian casillas (también entre tramos), se encuadra y amplía la casilla elegida y Borrar quita su foto. Candado por tramo, cambiar el tramo («Plantilla»), añadir y quitar tramos, deshacer.
- **Componer / Aleatorio** con los tramos marcados (al azar o según el contenido), igual que los collages, respetando los candados.
- **Máximo 10 diapositivas**: al meter fotos o «Todas», entran hasta llenar las 10; las que no caben se quedan fuera (fondo rojo) y sale un aviso con cuántas son.
- **Generar** en `Collages/<nombre>/`: «Nombre 01.jpg»… y «Nombre panorámica.jpg», sustituyendo; lo que sobre de la vez anterior va a la Papelera.
- **Sesiones con carrusel de antes**: empiezan sin carruseles; el formato y los tramos marcados guardados en el `.caoba` son el punto de partida del nuevo.

**Confirmada** por el usuario («si»).

### 2. Preguntas y respuestas
- Contexto: en la petición anterior se decidió dejar el carrusel como estaba; ahora el usuario pide que el cambio (lista propia, arrastrar y soltar, etc.) se aplique también al carrusel.
- **¿Cómo encaja el carrusel con los collages con nombre?** → Tipo al crear: «Nuevo…» pide «Collages» o «Carrusel de Instagram» (con formato 4:5, 1:1 o 3:4). Un carrusel con nombre funciona igual que un collage (lista propia, tramos en la fila, tramo en grande con los cortes, soltar e intercambiar, candado, generar en `Collages/<nombre>/`). Desaparecen las pestañas.
- **¿Y si las fotos no caben en 10 diapositivas?** → Entran hasta llenar las 10; las que no caben se quedan fuera (fondo rojo) y sale un aviso con cuántas son.
- **¿Cómo se genera un carrusel con nombre?** → En su carpeta `Collages/<nombre>/`, sustituyendo: «Nombre 01.jpg»… y «Nombre panorámica.jpg»; las de la vez anterior que sobren van a la Papelera.

### 3. Fuentes analizadas
- `CaobaCore/Sources/CaobaCore/Collage/Carousel.swift` (`combine`, `generate`, `limited`, `CarouselTemplates`) y `CollageDocument.swift` (de la petición anterior, sin commit).
- `CaobaApp/Sources/Views/Modules/CarouselEditor.swift` y `Collage/CollageCarouselView.swift` (versión 3.46.2 + cambios sin commit).

### 4. Decisiones
- **El carrusel es un tipo de `CollageDocument`** (`carouselFormat`): así reutiliza la lista, los retoques, el candado, el deshacer, el guardado y la carpeta sin duplicar nada. Los ficheros de collage de antes no lo llevan y siguen siendo collages.
- **Límite de 10 diapositivas en el documento** (`limitSlides`): los tramos con candado cuentan primero y nunca se quitan; de los demás, se quedan los primeros que caben. Devuelve cuántas fotos salen para el aviso.
- **Tramos marcados sin formato** en `compose.selectedTemplates`, como guardaba el carrusel de antes, para que cambiar de formato no los pierda.
- **La fila del carrusel se dibuja de una pieza** (como el editor de antes) para que los cortes sean exactos; el tramo en grande lleva los cortes con su número en el carrusel.
- **«Opciones» sin lado mayor, título ni «Mantener las proporciones»** en un carrusel: el motor los ignora (cada diapositiva mide lo que pide Instagram).
- **Generar todo el carrusel siempre** (sin «solo este»): las diapositivas salen cortadas de la misma panorámica.
- **Se borran** `CarouselEditor`, `CarouselFocusEditorSheet`, `CollageCarouselView` y la parte de carrusel de `CollagePreview`, que ya no usaba nadie. `Carousel.generate` (subcarpeta `carrusel_N`) se queda en el motor con sus tests.

### 5. Alternativas descartadas
- **Pestañas con carruseles con nombre aparte**: dos bibliotecas y dos pantallas casi iguales; el usuario eligió el tipo al crear.
- **Dejar pasar de 10 mientras se monta**: el usuario prefirió que entren hasta llenar y avisar.
- **Nombres 01.jpg… sin el nombre del carrusel**: elegido «Nombre 01.jpg» y «Nombre panorámica.jpg», como los collages.

### 6. Pendiente de comprobar
- Probar a mano con el ratón en un carrusel: soltar, intercambiar entre tramos, encuadrar una foto que cruza un corte, cambiar de formato y ⌘Z. En las pruebas automáticas: crear (4:5), meter las 67 fotos (entran 18 en 10 diapositivas, aviso de 49), generar (10 de 1080×1350 y la panorámica de 10800×1350) y los collages normales siguen igual.
- La captura `collage-carousel` de la web hay que rehacerla con la receta nueva.

## 2026-12-07 — Indicador de carga al dibujar el carrusel y al generar

*(arreglo claro, hecho directamente)*

### 1. La petición tal como se ha entendido
Que se vea que algo está en marcha mientras se dibuja el carrusel (la fila y el tramo en grande) y mientras se genera.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `CaobaApp/Sources/Views/Shared/CollageResultView.swift` y `ProgressSheet.swift` (sin commit, sobre la 3.46.2).

### 4. Decisiones
- `CollageResultView`: mientras vuelve a dibujar, deja el dibujo anterior a la vista con un indicador pequeño en la esquina («Dibujando…»). Antes solo salía «Renderizando…» la primera vez; al cambiar algo no se veía nada hasta que acababa, y el carrusel entero (hasta 10 diapositivas) tarda. Vale también para los collages y el Slideshow.
- Generar ya enseña la hoja de progreso (`jobPresentation`, común a todos los módulos) con el fichero que se escribe y «Cancelar».

### 5. Alternativas descartadas
- Tapar el dibujo con un velo mientras se redibuja: parpadea con cada retoque.

### 6. Pendiente de comprobar
- Que el indicador se vea a mano al meter fotos o cambiar tramos en un carrusel largo.

## 2026-12-07 — Mantener las proporciones en el carrusel

### 1. La petición tal como se ha entendido
Llevar «Mantener las proporciones de las fotos» a los carruseles con nombre, como en Collage:

- **Qué hace:** en los tramos de rejilla, cada casilla toma la proporción de copia de su foto y solo una se adapta (hasta un 30 %) para llenar; si no basta, el tramo queda centrado con borde. El tamaño del tramo (sus diapositivas) no cambia. Los tramos que no son de rejilla (tarjetas encima, con marco…) van como siempre, con la marca naranja en el selector.
- **«Estirar»** por tramo, como en Collage.
- **«Respetar los cortes»**: con ella, un eje que está justo en un corte entre diapositivas no se mueve (cada trozo entre cortes se ajusta por su cuenta) y ninguna foto que estaba entera en una diapositiva acaba partida; sin ella, los ejes se mueven libremente y una foto puede cruzar un corte.
- **Dónde se eligen:** «Mantener las proporciones» y «Respetar los cortes» en «Opciones», para todo el carrusel; «Respetar los cortes» y «Estirar» también por tramo, en su barra (por tramo manda lo suyo si se ha cambiado).
- **Por defecto:** las dos activas en un carrusel nuevo.
- Componer y Aleatorio prefieren los tramos que llenan, como en Collage.

**Confirmada** por el usuario («sí»), con una nota: hay tramos hechos justo para que una imagen se salte los cortes (una foto de fondo a lo ancho con tarjetas encima, o una casilla que cruza el corte). Esos cruces son del diseño y se respetan siempre: «Respetar los cortes» solo impide que el ajuste mueva un eje que estaba en un corte.

### 2. Preguntas y respuestas
- **¿Se añade «Mantener las proporciones» al carrusel?** → Sí.
- **¿Los ejes pueden cruzar los cortes entre diapositivas?** → «Seleccionable»: que lo elija el usuario.
- **¿Dónde se elige si se respetan los cortes?** → En «Opciones» (la de partida, para todo el carrusel) y por tramo en su barra (como «Estirar»).
- **¿Vienen activadas por defecto en un carrusel nuevo?** → Las dos activas: «Mantener las proporciones» y «Respetar los cortes».
- Plan aprobado («sí»), y el usuario añade una petición nueva: poder convertir un tramo en **libre**, como el pliego libre del álbum, para colocar y escalar las fotos a mano. Se pregunta aparte (bloque siguiente).

## 2026-12-07 — Tramos (y collages) libres, como el pliego libre del álbum

### 1. La petición tal como se ha entendido
Poder pasar cualquier collage o tramo de carrusel a **libre**, como el pliego libre del álbum:

- **Pasar a libre** (botón «Libre» en la barra del collage en grande): cada casilla se convierte en un marco suelto en el mismo sitio, con su foto y su encuadre. Desde ahí no hay plantilla.
- **Marcos:** se mueven arrastrando y se estiran por sus tiradores (esquinas y lados), con imán a los bordes, al centro, a los otros marcos y, en un carrusel, a los cortes de las diapositivas (⌘ al soltar para no imantar, como en el álbum). Pueden salirse del lienzo (lo de fuera no sale) y cruzar los cortes.
- **Superponer y ordenar:** los marcos se pueden montar unos sobre otros; «Traer delante» y «Llevar detrás».
- **Fotos:** soltar una foto de la lista en un hueco crea un marco ahí con la proporción de la foto; soltarla sobre un marco cambia su foto (como ahora). Borrar quita el marco elegido (la foto vuelve a la lista). La foto de cada marco se encuadra y amplía como en las casillas.
- **Marco blanco y sombra** por marco (como las tarjetas de los tramos).
- **Componer y Aleatorio** no tocan los libres (como con candado). **Volver a plantilla:** se elige una en «Plantilla» y las fotos entran en orden.
- «Mantener las proporciones», «Estirar» y «Respetar los cortes» no aplican a un libre (cada marco es como lo dejas).
- Se genera igual que los demás (en un carrusel, cortado en diapositivas).

**Confirmada** por el usuario («sí»).

### 2. Preguntas y respuestas
- **¿Libre solo en tramos del carrusel o también en collages?** → En los dos: cualquier tramo y cualquier collage se puede pasar a libre.
- **¿Qué se puede hacer con los marcos en libre?** → Todo: mover y estirar (con imán a bordes, centro, otros marcos y cortes), superponer y ordenar (traer delante / llevar detrás), soltar una foto en un hueco crea un marco (Borrar lo quita), y marco blanco con sombra por marco.
- **¿Se puede volver a plantilla? ¿Componer toca los libres?** → Libre es como con candado: «Componer» y «Aleatorio» no los tocan. Para volver a plantilla, se elige una en «Plantilla» y las fotos entran en orden.

### 3. Fuentes analizadas (proporciones en el carrusel y libre)
- `CaobaCore`: `CollagePrintFit`, `ContentComposer`, `CollageRenderer` (`cellRect`, `group`), `Carousel.combine`, `CollageDocument` (sin commit, sobre la 3.46.2).
- `CaobaCore/Sources/CaobaCore/Album/AlbumFree.swift` y `SpreadEditorCanvas.swift` (el pliego libre del álbum, como modelo).

### 4. Decisiones
- **Proporciones por trozos**: con «Respetar los cortes», el tramo se parte solo por los cortes que ninguna casilla cruza; así los cruces que son del diseño se respetan siempre. Cada trozo se ajusta como una plantilla propia con su separación en sus unidades.
- **Separación por tramo** (`fitGap(for:)`): en un carrusel cada tramo mide distinto (1080 px por diapositiva), así que la separación relativa depende del tramo; para elegir tramos al componer basta una aproximada (la de dos diapositivas).
- **`respectCuts` se pasa al compositor y al sorteo** para que prefieran los tramos que llenan con la opción tal como está.
- **El libre reutiliza las casillas**: los marcos van en paralelo a `photos`/`focus`/`zoom`, así soltar, intercambiar, encuadrar, deshacer y el guardado no cambian. Se dibuja con el mismo motor gracias a `CollageCell.exact` (sin separación y pudiendo salirse), que también vale al cortar el carrusel.
- **Libre = fijo** para componer (como con candado), como pidió el usuario.
- **Doble clic para encuadrar** la foto de un marco: con un solo arrastre para mover el marco no hay choque de gestos.
- **Botones de la barra del libre solo con icono**: con ellos la barra no cabía y se cortaban los textos.

### 5. Alternativas descartadas
- **Un indicador por plantilla** (`CollageFit` con separación y cortes en vez de `fitGap`): más limpio, pero cambiaba muchas llamadas del Slideshow; se añadió `respectCuts` como parámetro opcional.
- **Marcos libres en milímetros** como en el álbum: aquí no hay medidas físicas; en partes del lienzo vale para collage y carrusel.
- **Mover la foto al arrastrar el marco elegido** (como las casillas): en un libre arrastrar mueve el marco, que es lo más frecuente.

### 6. Pendiente de comprobar
- A mano con el ratón: mover y estirar marcos con el imán (y con ⌘), doble clic para encuadrar, soltar fotos en huecos, Delante/Detrás, Marco, volver a plantilla y ⌘Z; en un carrusel, «Cortes» por tramo.
- En las pruebas automáticas: carrusel 4:5 con las 67 fotos (aviso), tramo 2 pasado a libre con sus tiradores, y generar (panorámica de 10 diapositivas con el tramo libre bien dibujado).

## 2026-12-07 — Generar abajo, como en el álbum

*(arreglo claro, hecho directamente)*

### 1. La petición tal como se ha entendido
Que generar el collage o el carrusel se vea igual que exportar en el álbum: una barra en la parte de abajo.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `AlbumExportBar` en `CaobaApp/Sources/Views/Modules/Album/AlbumView.swift` y `CollageBoardView.swift` (sin commit, sobre la 3.46.2).

### 4. Decisiones
- «Generar» sale de la cabecera y va a una barra al pie, como la del álbum: carpeta («Collages/<nombre>», con la ruta entera en la ayuda), tamaño del collage que se ve (o «N × 1080 × 1350 px» en un carrusel) y los botones: «Generar este collage» y «Generar todos» (el principal), o «Generar carrusel».
- Los botones se apagan sin fotos, con un trabajo en marcha o mientras se compone según el contenido.

### 5. Alternativas descartadas
- Dejar también «Generar» en la cabecera: dos sitios para lo mismo.

### 6. Pendiente de comprobar
- Nada más allá de verlo en la app.

## 2026-12-07 — Las acciones del collage/tramo como la fila del pliego del álbum

*(arreglo claro, hecho directamente)*

### 1. La petición tal como se ha entendido
Que los botones de acción del collage o tramo se vean como en el álbum, en la barra del pliego.

### 2. Preguntas y respuestas
Ninguna.

### 3. Fuentes analizadas
- `AlbumSpreadEditor.spreadRow`, `AlbumSpreadOptions`, `AlbumCellToolbar` y los estilos `AlbumRowButtonStyle` / `albumPillStyle` (`AlbumView.swift`, `AlbumPagePills.swift`), y `CollageEditorPanel.swift` (sin commit, sobre la 3.46.2).

### 4. Decisiones
- La barra de arriba del collage en grande desaparece. Debajo del lienzo va la fila, en su bloque con otro fondo y borde, como la del pliego: el botón «Collage»/«Tramo» abre sus opciones (candado, estirar, cortes, pasar a libre, centrar encuadres, quitar), «Encuadre / Resultado», en el centro ‹ N de M › y a la derecha el estado (candado, libre) y «Plantilla…».
- Lo de la casilla va en una pastilla oscura sobre ella, como en el álbum: zoom (− 100 % +), centrar y quitar; en un libre, además encuadrar, marco y sombra, y delante/detrás.
- Se usan los mismos estilos del álbum (`AlbumRowButtonStyle`, `albumPillStyle`, globos `caobaTip`).
- Se quita el texto de ayuda de debajo del lienzo: lo cuentan los globos, como en el álbum.

### 5. Alternativas descartadas
- Mantener la barra de arriba con iconos: no se parecía al álbum, que es lo pedido.

### 6. Pendiente de comprobar
- A mano: los botones de la pastilla y del panel del collage.

## 2026-12-07 — «Recomponer al meter fotos» (como el reparto automático del álbum)

### 1. La petición tal como se ha entendido
Al quitar un tramo, los demás no se recalculaban (se aclaró); lo que sí recomponía solo era meter una foto sin casilla vacía. El usuario acepta la propuesta: una casilla **«Recomponer al meter fotos»**, desmarcada por defecto como el «Reparto automático» del álbum. Desmarcada, una foto entra en una casilla vacía (del collage que se ve o la primera que haya) o, en un libre, en un marco nuevo; si no hay sitio, no entra y se avisa. Marcada, como hasta ahora.

**Confirmada** por el usuario («sí» a la propuesta).

### 2. Preguntas y respuestas
- **¿Al borrar un tramo se recalculan los otros? ¿No había en el álbum algo para desactivarlo?** → No se recalculan; en el álbum está «Reparto automático». Se propone la casilla y el usuario dice que sí.

### 3. Fuentes analizadas
- `CollageWorkspace.add`, `addToList`, `CollageStrip.handleDrop` y el «Reparto automático» del álbum (`AlbumDocument.autoLayout`), sin commit, sobre la 3.46.2.

### 4. Decisiones
- `CollageDocument.autoRecompose` (se guarda con cada collage, `false` por defecto); casilla en la cabecera.
- Desmarcada: `firstEmptyCell(preferring:)` (primero el collage que se ve, los libres no cuentan); en un libre, marco nuevo en el centro; sin sitio, aviso «Fotos que no caben». Igual al soltar en la fila (`addToCollage`) y al cargar con «Meterlas también» (a las vacías por orden).
- Sin ningún collage se compone siempre, para poder empezar pulsando fotos.
- «Todas», «Componer…» y «Aleatorio» siguen recomponiendo: son acciones explícitas.

### 5. Alternativas descartadas
- Marcada por defecto (como hasta ahora): el usuario pidió el comportamiento del álbum, que es a mano.

### 6. Pendiente de comprobar
- A mano: pulsar fotos con y sin la casilla, y soltarlas en la fila.

## 2026-12-07 — Un tramo libre no volvía a la plantilla de la que salió

*(arreglo claro, hecho directamente)*

- **Fallo:** en un collage o tramo libre, «Plantilla…» no hacía nada al elegir la misma plantilla de la que salió (el libre la guarda en `templateID` y `CollageWorkspace.changeTemplate` la daba por ya puesta).
- **Arreglo:** si es libre, elegir esa plantilla también lo devuelve a ella. Test `testFreeGoesBackToTheTemplateItCameFrom`.

## 2026-12-07 — Sombras en el collage en grande sin tenerlas activas

*(arreglo claro, hecho directamente)*

- **Fallo:** en «Encuadre», cada foto del collage (o tramo) en grande salía con sombra aunque «Sombra» estuviera apagada. La sombra que el editor pone alrededor del lienzo se aplicaba a cada foto de dentro (en SwiftUI, `.shadow` sobre un grupo sin `.compositingGroup()` se pone a cada parte). La imagen generada no la llevaba.
- **Arreglo:** `.compositingGroup()` antes de la sombra del lienzo en `CollageEditorCanvas` y `CollageFreeCanvas`; y en un libre, la sombra de los marcos con «Marco» solo si la sombra está activa en «Opciones», como al generar.

## 2026-12-07 — «Sombra» para todas las fotos

### 1. La petición tal como se ha entendido
Que la casilla de sombra de Collage valga para todas las fotos, no solo para las de marco.

**Confirmada** con la pregunta de abajo.

### 2. Preguntas y respuestas
- **¿Sombra en todas las fotos o solo cambiar el nombre?** → Sombra en todas las fotos: marcada, cada foto lleva su sombra (también las de rejilla); desmarcada, ninguna.

### 3. Fuentes analizadas
- `CollageRenderer.render`, `drawFramedPhoto`, `Drawing.fillRect`, `CollageSettings.options` (sin commit, sobre la 3.46.2).

### 4. Decisiones
- `CollageOptions.shadowOnAll` (por defecto `false`): el Slideshow, que usa el mismo motor, no cambia. `CollageSettings.options` la pone a `true`, así que en Collage (collages y carruseles) «Sombra en las fotos» manda en todas.
- Cada foto sin marco se dibuja encima de su forma (rectángulo con sus esquinas, círculo o polígono) rellena del color del fondo con la sombra debajo, del mismo tamaño que la de las tarjetas. Las de marco siguen con la suya.
- La casilla pasa a llamarse «Sombra en las fotos». El collage en grande y el libre la enseñan igual.
- Test `testShadowOnAllPhotosOnlyWhenAsked`.

### 5. Alternativas descartadas
- Cambiar solo el nombre: el usuario prefirió que valga para todas.

### 6. Pendiente de comprobar
- Los ajustes de salida guardados traen la sombra marcada por defecto (`CollageSettings.shadow = true`): quien no la haya tocado verá ahora sombra en todas las fotos hasta que la desmarque.

## 2026-12-07 — Por collage/tramo: otras composiciones (‹ › y al azar) y número de fotos (− N +)

### 1. La petición tal como se ha entendido
En la fila del collage (o tramo) en grande, como en la del pliego del álbum:

- **Otras composiciones ‹ ›:** recorre las plantillas con el mismo número de fotos y la misma proporción de lienzo (en un carrusel, las mismas diapositivas y el mismo formato), ordenadas de mejor a peor para sus fotos (cómo quedan las caras y el sujeto, y con «Mantener las proporciones», las que llenan primero). Las fotos se quedan; cada foto va a la casilla que mejor le encaja.
- **Al azar:** una de esas plantillas, distinta de la actual.
- **− N +:** cambia cuántas fotos lleva. +1 mete la siguiente foto de la lista que no está en ningún collage (detrás de las suyas); −1 saca la última, que vuelve a la lista. Se elige la mejor plantilla de ese número de fotos y del mismo formato. Los demás collages no se tocan. Si no hay plantilla de ese número en ese formato, o no quedan fotos libres para subir, el botón no se puede pulsar.
- No en los libres (no tienen plantilla). Se deshace con ⌘Z.

**Confirmada** por el usuario («si»).

### 2. Preguntas y respuestas
- **De lo que hace el álbum y aún no el collage/carrusel, ¿qué se añade?** → De momento, 1) otras composiciones ‹ › y «al azar» por collage/tramo y 2) número de fotos − N + por collage/tramo.
- **¿Qué plantillas entran en ‹ › y «al azar»?** → Mismo formato: mismo número de fotos y misma proporción de lienzo (en un carrusel, mismas diapositivas), ordenadas de mejor a peor para esas fotos.
- **Con − N +, ¿de dónde sale la foto nueva y a dónde va la que sobra?** → De la lista y a la lista: +1 mete la siguiente foto de la lista que no está en ningún collage (detrás de las suyas); −1 saca la última, que vuelve a la lista. Los demás collages no se tocan.

### 3. Fuentes analizadas
- `AlbumSpreadActions` (− N +, ‹ ›, al azar) del álbum, `ContentComposer.groupScore`/`bestAssignment`, `CarouselTemplates` y `CollageWorkspace` (sin commit, sobre la 3.46.2).

### 4. Decisiones
- **Puntuar con lo de «Componer»** (`ContentComposer.groupScore`): mismo criterio en todas partes y además da qué foto va en cada casilla.
- **Sujeto y caras guardados por foto** (`CollageDocument.photoInfo`), calculados a la vez que el encuadre automático (el mismo `FocusDetector.focus`): sin volver a analizar al pulsar ‹ ›.
- **Lista ordenada en caché** mientras no cambien el collage, sus fotos u opciones: ‹ › recorre sin recalcular.
- **+1 desde la última foto del collage en la lista** (y dando la vuelta): la foto que entra es la que sigue en el orden de la lista.
- Los controles van en el centro de la fila, junto a la navegación, con los estilos del álbum.

### 5. Alternativas descartadas
- Cambiar de proporción o de diapositivas al recorrer: el usuario eligió el mismo formato (el collage no cambia de tamaño y el carrusel no se descuadra).
- Que − N + corra fotos con los collages siguientes: el usuario eligió «de la lista y a la lista».

### 6. Pendiente de comprobar
- Con muchas plantillas de carrusel no hay otra de ±1 foto con las mismas diapositivas: el botón queda apagado. Si se echa de menos, se podría permitir otras diapositivas cuando quepan en 10.
- Probado en la instancia: ‹ › en un collage de 3 fotos y +1 en un tramo del carrusel (de 1 a 2 fotos con una libre de la lista); con todas las fotos usadas, «+» apagado.


## 2026-12-09 — Slideshow montado como el álbum y el collage (análisis)

### 1. La petición tal como se ha entendido
Pasar el Slideshow al mismo modelo que el álbum y el Collage:

- **Varios slideshows con nombre** por sesión, cada uno en `Slideshows/<nombre>/`. Se crean con «Nuevo…» y se renombran y borran desde el selector de arriba. Al crearlo se elige si es de **Fotos** o de **Collages**, y no se cambia después.
- **Lo que ya hay**: el slideshow guardado hoy en el `.caoba` de la sesión se convierte en uno con nombre, con todo lo que tenía (orden, efectos, duraciones, textos, música, collages).
- **Lista de fotos propia**, la del álbum (cargar de carpeta o por etiqueta, ordenar por fecha…):
  - en **Fotos**, la lista es el vídeo: todo lo que hay en ella entra, en su orden;
  - en **Collages**, la lista es la reserva, como en el Collage.
- **Pantalla** como el álbum más el timeline:
  - lista a la izquierda;
  - en el centro, pestañas **Frame | Vídeo | Portada y texto | Música**. «Frame» muestra el frame elegido en grande, con ‹ N de M › y su editor;
  - el timeline debajo;
  - Vista previa y Generar abajo del todo.
- **Frame de Fotos**: lo de hoy (Ken Burns, duración, transición y pie), y además:
  - soltar una foto de la lista para cambiarla o meterla;
  - reordenar en el timeline, y la lista sigue el orden;
  - ⌘Z;
  - «Recomponer» por fecha más variedad: sin fotos casi iguales seguidas y alternando horizontales y verticales.
- **Frame de Collages**: el editor del Collage para cada frame (soltar, intercambiar, encuadre en el sitio, candado, libre, − N + y ‹ ›, Recomponer y «Recomponer al meter fotos», ⌘Z). Se mantienen la duración por frame y las plantillas superpuestas del Slideshow.
- **Generar** guarda en `Slideshows/<nombre>/<nombre>.mp4` sin preguntar, y el anterior va a la papelera.
- **Las plantillas de Slideshow** (guardar el montaje para usarlo en otras sesiones) se mantienen.
- **Por fases**, probando entre cada una:
  1. Slideshows con nombre, migración, lista propia, vídeo en su carpeta y pantalla nueva con pestañas.
  2. Frame de Fotos.
  3. Modo Collages con el editor del Collage.

*Confirmado por el usuario («ok», 2026-12-09). Se trabaja en la rama `slideshow-con-nombre`.*

Petición original: «analiza la posibilidad de aplicar el mismo cambio (lo que aplicamos del album al collage) para la funcionalidad de slideshow: posibilidad de tener varios slideshows, la gestión de la lista de fotos, el gestionar cada uno de los frames del slideshow, etc».

### 2. Preguntas y respuestas
- **¿Varios slideshows con nombre?** → Sí, como el Collage: cada uno en `Slideshows/<nombre>/` de la sesión, con su montaje y el vídeo dentro; Nuevo…, renombrar y borrar desde el selector.
- **¿Qué pasa con el slideshow que ya está en el `.caoba`?** → Se pasa a uno con nombre dentro de `Slideshows/`, con todo lo que tenía.
- **En modo Fotos, ¿cómo va la lista con el vídeo?** → La lista es el vídeo: lista propia como la del álbum (carpeta o etiqueta, por fecha…), y todo lo que hay en ella entra en su orden; para dejar una fuera, se quita de la lista.
- **Modo Collages: ¿editor nuevo del Collage?** → Sí, un collage por frame con el panel del Collage (soltar desde la lista, intercambiar, encuadre en el sitio, candado, libre, − N + y ‹ ›, Recomponer, ⌘Z), manteniendo la duración por frame y las plantillas superpuestas.
- **¿Cómo queda la pantalla?** → Como el álbum más el timeline: lista a la izquierda, el frame elegido en grande en el centro (‹ N de M › y su editor), el timeline debajo y Generar abajo del todo.
- **¿Dónde van Vídeo, Portada y texto y Música?** → Pestañas encima del centro: Frame | Vídeo | Portada y texto | Música.
- **¿Modo Fotos/Collages al crear o cambiable?** → Al crear, en «Nuevo…»; para tener los dos, dos slideshows.
- **Modo Fotos: ¿qué más se hace con cada frame?** → Todo lo propuesto: soltar una foto de la lista para cambiarla o meterla, reordenar en el timeline (la lista sigue el orden), deshacer ⌘Z y recomponer por contenido.
- **¿Qué orden busca «Recomponer» en Fotos?** → Fecha más variedad: por fecha de toma, sin dejar seguidas fotos casi iguales y alternando horizontales y verticales cuando se pueda.
- **¿Dónde se guarda el vídeo?** → En su carpeta, `Slideshows/<nombre>/<nombre>.mp4`, sin preguntar; el anterior va a la papelera.
- **Modo Collages: ¿cómo va la lista?** → Como en el Collage: es la reserva, Componer reparte, las usadas llevan marca y se respeta «Recomponer al meter fotos».
- **¿De una vez o por fases?** → Por fases, con pruebas al final de cada una y release cuando lo diga el usuario.

### 3. Fuentes analizadas
- `SlideshowDocument.swift` (app), `SlideshowView.swift`, `SlideshowPreset.swift` (core), `CollageSequenceEditor.swift`, en la 3.47.0.
- Estado actual: un solo montaje por carpeta, guardado en la sección `slideshow` del `.caoba`; las fotos son las marcadas en la lista de la carpeta (`FileListView`, `app.checkedFiles`); dos modos, «Fotos» y «Collages» (este último con la secuencia de plantillas del Collage antiguo: `SequenceItem` + `CollageSequenceEditor.rows`); el vídeo se genera al destino que se elige al pulsar Generar.

### 4. Decisiones
Plan de la fase 1 aprobado («dale»). Lo hecho en la fase 1:
- **Fichero propio por slideshow** (`Slideshows/<nombre>/<nombre>.caobaslideshow`) con el mismo `SlideshowPreset`, más `photoList`: se reutiliza todo lo que ya sabía leer y guardar (efectos, textos, música, collages) y las plantillas siguen funcionando igual.
- **La lista vive en el documento** (`SlideshowDocument+List.swift`, que cumple `PhotoListModel`), no en el `SlideshowWorkspace`: el documento ya usaba `files` para todo (timeline, render, collages), y así solo cambia de dónde salen.
- **`files` pasa a ser guardado** (no calculado) y se rehace al cambiar la lista o la carpeta (`refreshList`): con fotos ordenadas por fecha se pedía muchas veces por dibujo.
- **Conversión sin tocar el `.caoba`** y solo si no hay carpeta `Slideshows`: si hay que volver a `main`, la versión de antes sigue viendo su slideshow; y no se repite cada vez que se abre la sesión.
- **El tipo no se cambia al aplicar una plantilla**: se fija en la app (`apply(template:)`), no en el motor, para no romper la ida y vuelta de las plantillas (`SlideshowTemplateTests`).
- **Salida de sesión del Slideshow = carpeta**: el valor guardado de antes (el nombre del vídeo) se traduce a `Slideshows` al leer los ajustes; uno cambiado a mano se respeta.
- **Panel con `listIsContent`**: en el Slideshow todo lo de la lista está dentro, así que fuera «Todas/Ninguna», marcas verdes/rojas y «Meter/Quitar». Borrar quita de la lista.
- **Sin elegir nada, «Frame»** explica cómo empezar; el editor del elegido ocupa todo el centro (dentro de un `ScrollView` el editor de foto se quedaba sin alto).
- **La vista se rehace con cada documento** (`.id`): los ganchos de prueba y los `onAppear` van con el slideshow que se acaba de abrir.

### 5. Alternativas descartadas
- Lista con fotos dentro y fuera del vídeo (como las casillas de antes): el usuario eligió que la lista sea el vídeo.
- Borrar la sección `slideshow` del `.caoba` tras convertirla: la versión de `main` perdería el slideshow si se vuelve atrás.
- Guardar varios slideshows dentro del `.caoba`: el usuario eligió una carpeta por slideshow, como el Collage.
- Popover de opciones o panel a la derecha para Vídeo, Portada y texto y Música: el usuario eligió pestañas en el centro.

### 6. Pendiente de comprobar
- Fase 1 probada en una instancia aparte con la sesión de Sam: la conversión crea «Slideshow» (Collages, 67 fotos, 14 collages, 2 pistas); uno nuevo de Fotos sale con los 67 JPG; elegir una foto de la lista abre su frame («3 de 67»); el editor de collage se ve en «Frame»; «Generar vídeo» deja `Slideshows/Slideshow/Slideshow.mp4`. Después se borró la carpeta `Slideshows` de la prueba y se devolvieron las preferencias.
- Falta probar a mano: arrastrar en el timeline (orden manual), cargar por etiqueta, quitar fotos con Borrar, renombrar y borrar slideshows, y generar dos veces (el anterior a la Papelera).
- El modo Collages sigue con el editor de secuencia antiguo hasta la fase 3.

### Fase 2 (frame de Fotos) — 2026-12-09
Plan aprobado («si»). Decisiones:
- **Soltar sobre el timeline = mover delante; sobre el frame grande = intercambiar.** Como en Fotos la lista es el vídeo, la foto soltada ya estaba dentro: «cambiar la foto» de un frame es cambiarles el sitio a las dos.
- **Deshacer por estados completos** (`SlideshowPreset` de antes de cada cambio) y no acción por acción: el Slideshow tiene muchos controles enlazados directamente al documento, y así todo se deshace sin tocar cada uno. Se juntan los cambios de menos de 1 s.
- **Parecido con la huella de Vision** (`VNGenerateImageFeaturePrintRequest`) y umbral 0,52, calibrado mirando las parejas de la sesión de Sam.
- **Ventana de 4 fotos** al recomponer: mejora la variedad sin desordenar la historia.

Alternativas descartadas:
- Parecido por la hora de disparo (ráfagas del mismo segundo): no detecta dos fotos iguales hechas con unos segundos de diferencia.
- Reordenar toda la lista buscando la máxima variedad: rompería el orden temporal, que es lo que cuenta la historia del vídeo.

Probado en una instancia aparte con Sam: intercambiar las fotos 1 y 3 (la lista pasa a manual), «Recomponer» (las parejas casi iguales 23/24, 35/36 y 43/44 quedan separadas, en unos segundos) y deshacer un intercambio (vuelve el orden de antes y se enciende ↷). Después se borró el slideshow de prueba y se devolvieron las preferencias. Falta probar a mano el arrastre con el ratón (lista → timeline y lista → frame).

### Fase 3 (slideshows de Collages con el editor del Collage) — 2026-12-09
Plan aprobado («sigue»). Decisiones:
- **Un `CollageWorkspace` incrustado por slideshow** en vez de copiar su lógica: el editor, las alternativas, el libre, recomponer y la lista son los mismos que en el módulo Collage, y lo que se arregle allí vale aquí.
- **Los collages dentro del fichero del slideshow** (`collage.collages`) y no en `Collages/`: son parte del vídeo, no collages sueltos.
- **Un solo deshacer, el del slideshow**: si el editor también apuntara pasos, cada cambio se deshacería dos veces.
- **«Componer…» reparte toda la lista** (no solo lo colocado, como en el Collage): es lo que hacía el Slideshow y lo que se espera al empezar uno nuevo.
- **Se mantiene «Añadir…»** en la cabecera: el editor no tiene fila de collages (en el Slideshow la fila es el timeline) y era la única forma de añadir uno vacío. En el plan se dijo que desaparecía; se ha dejado por eso.
- **Fuera «Ajustar foco» y «Vaciar»**: el encuadre automático lo hace el editor solo y vaciar es «Ninguna» en la lista.
- **La conversión de la secuencia se guarda al abrir**: el fichero queda ya en la forma nueva.
- **`CenteredRow` en la fila del editor**: con la columna del vídeo al lado faltaba ancho y el centro pisaba los botones; ahora se corre. Mejora también el módulo Collage en ventanas estrechas.

Alternativas descartadas:
- Reescribir el editor de secuencia antiguo con las funciones nuevas: duplicaría todo lo del Collage.
- Guardar los collages del slideshow como un collage con nombre en `Collages/`: aparecerían en el módulo Collage y se podrían borrar desde allí.
- Columna de tiempo, transición y pie en un popover: se usan mucho y se quedan a la vista, más estrecha (240 pt).

Probado en una instancia aparte con Sam: el slideshow de Collages de antes se abre con sus 14 collages en el editor y se guarda convertido; la vista previa sale entera (96,5 s, los collages apareciendo foto a foto); uno nuevo de Collages con «Componer» según el contenido da 25 collages con las 67 fotos y plantillas 16:9; «Aleatorio» y ⌘Z vuelven a lo de antes. Después se borró el de prueba, se devolvió `Slideshows/Slideshow` a como estaba (se convertirá al abrirlo el usuario) y las preferencias.

Pendiente de comprobar a mano: soltar fotos y arrastrar entre casillas, encuadre con zoom, modo libre y «Plantilla…» con superpuestas dentro del slideshow; generar el vídeo final de un slideshow de Collages.
- Arreglo claro, hecho directamente (2026-12-09): «Añadir…» dejaba «Frame» en blanco. El collage vacío se creaba, pero «Frame» lo buscaba solo entre los collages del vídeo (los que tienen alguna foto). Ahora «Frame» muestra también los vacíos (`editorRow`) para llenarlos; siguen sin salir en el vídeo ni en el timeline hasta que tengan alguna foto, y la ayuda del botón lo dice.
- Arreglo claro, hecho directamente (2026-12-09): «Añadir…» del Slideshow añade el collage **siempre al final** del vídeo (el usuario: «siempre al final»), no detrás del elegido. En el módulo Collage sigue añadiendo detrás del que se ve.

### Collages del Slideshow solo en la proporción del vídeo — 2026-12-09
- **Pregunta:** ¿tiene sentido elegir plantillas de otra proporción que la del vídeo? → No: el vídeo encaja el collage entero en su fotograma y sale con franjas negras (no con el fondo del collage). Se propuso limitarlo y el usuario contestó «si, que se reajusten solos».
- **Decisiones:**
  - En un slideshow de Collages solo se ofrecen y se usan plantillas de la proporción del vídeo: «Plantilla…» (los filtros enseñan la proporción, pero no dejan cambiarla), «Añadir…», «Componer…» (también las marcadas de antes de otra proporción se ignoran) y las otras composiciones (‹ ›, − N +), que ya iban en la misma proporción.
  - Al cambiar el formato del vídeo, cada collage pasa solo a su plantilla equivalente (`CollageTemplates.equivalent`: la del mismo nombre sin la proporción; si no, la del mismo tipo y fotos), con las fotos en las mismas casillas, sus encuadres, candado y «Estirar»; los libres conservan sus marcos. Se deshace con ⌘Z como cualquier cambio.
  - Al abrir un slideshow cuyos collages no van en la proporción del vídeo (de antes), se pasan a ella y se guarda.
- **Alternativas descartadas:** solo avisar de los que no cuadran (el usuario prefirió que se reajusten solos); dejar elegir cualquier proporción (franjas negras).
- **Probado** en una instancia aparte: «Componer» en 16:9 y cambio a 9:16 → los 21 collages pasan a plantillas 9:16 con sus fotos; y al revés, 20 collages a 16:9, guardado. Después se borró la prueba, se devolvió `Slideshows/Slideshow` a como estaba y las preferencias.

### Formato y plantilla al crear el slideshow — 2026-12-10
- **Petición:** «el formato del video debería pedirse al crear el slideshow, y ya no cambia»; y, durante el trabajo, «tambien preguntar por la plantilla al crear el slideshow (antes que formato de video), si se selecciona una plantilla se usará el formato de video de la plantilla».
- **Decisiones:**
  - «Nuevo slideshow…» pide, en este orden: tipo (Fotos/Collages), plantilla, formato y nombre. Con una plantilla, el formato es el suyo (se enseña, no se elige); con «Ninguna» o una plantilla sin formato, se elige (de partida, el último elegido, `slideshow.newFormat`).
  - En una sesión sale ya elegida la plantilla de Ajustes › Sesiones › Slideshow; ya no se aplica sola por detrás.
  - Después, el formato no se cambia: en la pestaña Vídeo se enseña. Aplicar una plantilla desde la barra no cambia ni el tipo ni el formato.
  - Con el formato fijo sobra el reajuste al cambiarlo; se queda solo al abrir un slideshow de antes cuyos collages no van en su proporción.
- **Alternativas descartadas:** dejar cambiar el formato con reajuste (lo que se acababa de hacer): el usuario prefiere fijarlo al crear; que la plantilla también fije Fotos/Collages: no se pidió, y una plantilla sirve para los dos tipos.
- **Probado** en una instancia aparte: uno nuevo de Collages en 9:16 sale con sus 20 collages en 9:16; uno con la plantilla «Sesion Familia» (16:9) pidiendo 9:16 sale en 16:9 y con los ajustes de la plantilla; captura de la hoja. Después, pruebas borradas y preferencias devueltas.
- Arreglo claro, hecho directamente (2026-12-10): la app se cerraba al abrir la vista previa del vídeo. El informe de fallo apunta a `_AVKit_SwiftUI`, que falla al preparar el `VideoPlayer` de SwiftUI en macOS 27.2.1 (antes de reproducir nada). La vista previa usa ahora el reproductor de AppKit (`AVPlayerView`, en `PlayerView`), que hace lo mismo sin pasar por ahí. Probado en una instancia aparte: la vista previa se abre y se reproduce. Afecta también a `main` (la hoja de vista previa es la misma). De paso, el texto de la hoja ya no dice «primeras fotos a media resolución» (la vista previa es el vídeo entero, en pequeño).
- Arreglo claro, hecho directamente (2026-12-10): la marca de efecto de las fotos del timeline («?», «Z+», «←»…) no decía qué era. Al pasar el ratón ahora dice «Efecto: <nombre>» y, en «Aleatorio», que se sortea al generar el vídeo (lo pidió el usuario: «si, añade la ayuda»).
- Arreglo claro, hecho directamente (2026-12-10): esa ayuda de la marca de efecto usa el globo rojo propio de CAOBA (`caobaTip`, sale a los 0,3 s) en vez del tooltip de macOS; el timeline hace de `caobaTipHost`.
- Arreglo claro, hecho directamente (2026-12-10): en el timeline, la marca de «Aleatorio» es el icono de azar (`shuffle`) en vez de «?» (lo pidió el usuario).
- Arreglo claro, hecho directamente (2026-12-10): al arrastrar en el timeline no se veía dónde iba a caer lo arrastrado, y además el sitio dependía de hacia dónde se arrastraba (hacia la derecha caía detrás de la tarjeta; hacia la izquierda, delante). Ahora cada tarjeta mira en qué mitad está el ratón (`TimelineDropDelegate`): en la izquierda cae delante y en la derecha detrás, y una barra roja marca el hueco. Vale para fotos (también las que vienen de la lista), collages y textos (`movePhoto(_:to:after:)`, `moveCollage(_:to:after:)`). Pendiente de probar a mano con el ratón.
- Arreglo claro, hecho directamente (2026-12-10): el usuario vio una foto vertical recortada a lo ancho en un vídeo horizontal. El vídeo ya la ajustaba al alto: sin efecto (o con el encuadre en «contener»), `VideoWriter.photoFrame` pone la foto entera sobre negro. Lo que salía mal era la vista previa de «Frame», que siempre llenaba el recuadro recortando. Ahora enseña lo mismo que el vídeo: entera sobre negro sin efecto o en «contener», y recortada y en movimiento con efecto Ken Burns. `ThumbnailView` gana `showsBackground` para no pintar su cuadro gris detrás.
- Arreglo claro, hecho directamente (2026-12-10): en esa vista previa, una foto horizontal que no era 16:9 salía pequeña, encajada en un cuadrado del lado corto (así dibuja `ThumbnailView`). Ahora se encaja en el fotograma entero (`ThumbnailView(square: false)`): una 3:2 llena el alto con franjas a los lados y una vertical igual, como en el vídeo. Comprobado con 01.jpg (horizontal) y 03.jpg (vertical).

- Arreglo claro, hecho directamente (2026-12-10): sobraba el divisor entre las pestañas y el timeline del Slideshow (el usuario: «el timeline ocupa siempre lo necesario abajo y lo que crece es el area del frame»). Se quita el `BottomSplit`: el timeline toma su alto justo (`fixedSize` vertical, según las pistas que tenga) y las pestañas se quedan con el resto. Se borra la preferencia `slideshow.timelineHeight`, que ya no se usa. El Collage sigue con su divisor.
- Arreglo claro, hecho directamente (2026-12-10): la casilla de las fotos del timeline venía de cuando se podía dejar una foto fuera sin quitarla. Ahora siempre salía marcada y desmarcarla quitaba la foto de la lista, lo que confundía. Pasa a ser un botón «×» (con el globo «Quitar del vídeo») que quita la foto de la lista, igual que Borrar o el clic derecho en la lista; se deshace con ⌘Z. La función pasa a llamarse `removePhoto` (era `toggleExcluded`). Lo pidió el usuario: «si, cámbialo por la ×».

## 2026-12-10 — Quitar del vídeo sin quitar de la lista
1. **La petición tal como se ha entendido** — confirmada («si»)
   - En un slideshow de Fotos, la × de una foto del timeline la saca del vídeo pero la deja en la lista.
   - En la lista, las fotos que no van en el vídeo salen atenuadas. Pulsar una atenuada la vuelve a meter en el vídeo, en su sitio según el orden de la lista. Pulsar una que sí va sigue llevando a su frame.
   - Borrar y el clic derecho «Quitar» de la lista siguen sacando la foto de la lista (y así del vídeo).
   - El vídeo son las fotos de la lista no quitadas, en el orden de la lista. Ordenar, Recomponer y arrastrar mueven toda la lista, quitadas incluidas. Las fotos nuevas que entran al seguir a la carpeta van al vídeo.
   - Lo quitado se guarda en el fichero del slideshow y se deshace con ⌘Z.
   - Los slideshows de Collages no cambian (sus fotos ya se ven atenuadas cuando están en un collage).
2. **Preguntas y respuestas**
   - Petición: «y si hacemos que la quite del video, pero no de la lista?» (la × de las fotos del timeline). Cambia la decisión de la fase 1 «la lista es el vídeo»: la lista pasaría a ser la reserva y el vídeo, las fotos de la lista que no se hayan quitado.
   - P1: ¿cómo se ve en la lista una foto quitada del vídeo y cómo se vuelve a meter? → «Atenuada + pulsar»: sale atenuada y basta con pulsarla para volver a meterla en su sitio. Descartadas: atenuada y volver por menú o arrastrando; una casilla por foto en la lista.
   - Plan aprobado («adelante»), con una propuesta añadida: al pasar el slideshow antiguo del `.caoba`, las fotos desmarcadas se quedan en la lista como quitadas, en vez de salir de ella.
3. **Fuentes analizadas** — `SlideshowDocument`, `SlideshowDocument+List`, `PhotoListPanel` (rama `slideshow-con-nombre`, sin commit).
4. **Decisiones**
   - Lo quitado se guarda en la lista: `SlideshowPhotoList.excluded` (opcional, así los ficheros de antes se leen igual: entran todas).
   - El vídeo (`files`) es la lista sin las que no se encuentran ni las quitadas. `setInVideo` mete o saca una foto; la × del timeline y Borrar con un frame elegido la sacan del vídeo (`removePhoto`).
   - En la lista: pulsar una quitada la vuelve a meter y elige su frame; clic derecho y visor, «Meter/Quitar del vídeo»; Borrar y «Quitar de la lista» la sacan de la lista y de las quitadas. Cargar fotos que estaban quitadas las vuelve a meter.
   - El panel cambia `listIsContent` («todo está dentro») por `listDimsUnused`: las de fuera atenuadas (0,35), sin fondo rojo ni check verde, sin «Todas/Ninguna». La cabecera: «N de M en el vídeo».
   - Conversión del `.caoba`: las desmarcadas se quedan en la lista como quitadas y la lista sigue a la carpeta salvo con filtro de orientación (antes, con alguna desmarcada, dejaba de seguirla).
5. **Alternativas descartadas**
   - Mantener «la lista es el vídeo» (fase 1): quitar una foto obligaba a volver a buscarla para meterla.
   - Volver a meterla solo por menú o arrastrando: el usuario prefirió pulsarla.
   - Una casilla por foto en la lista: más ruido en la lista.
6. **Pendiente de comprobar**
   - Probado en una instancia aparte: con las fotos 2 y 3 quitadas, la lista dice «65 de 67 en el vídeo», salen atenuadas y no están en el timeline; el fichero guarda `"excluded": ["02.jpg", "03.jpg"]`. Tests del núcleo en verde (169 XCTest + 222 Swift Testing). Prueba borrada, `Slideshows/Slideshow` como estaba y preferencias devueltas.
   - A mano, con el ratón: la × del timeline, pulsar una atenuada para volver a meterla, el clic derecho y ⌘Z.
- Cambio pedido por el usuario (2026-12-10): las fotos quitadas del vídeo ya no salen atenuadas, sino con el fondo rojo, y las que van, con el check verde, como en el Álbum y el Collage. Preguntó «por que en lugar del atenuado no usamos el fondo rojo…?»: no había razón de peso (el atenuado lo propuse yo y el rojo no estaba entre las opciones de P1). Se le preguntó si también el check verde (casi todas lo llevarían) o solo el rojo, y contestó «las dos marcas». `listDimsUnused` pasa a ser `listIsVideo`: ya no cambia las marcas; solo quita «Todas/Ninguna», hace que Borrar quite de la lista y que al cargar no se pregunte si meterlas. Comprobado con captura (02 y 03 en rojo, las demás con check). Prueba borrada y preferencias devueltas.
- Arreglo claro, hecho directamente (2026-12-10): el usuario: «al arrastrar desde la lista una foto que no está en el video, debería crear el frame y agregar la foto al video». Antes se movía en la lista pero seguía quitada, y no salía nada. Ahora `movePhoto(_:to:after:)` la saca de las quitadas: aparece su frame en el hueco donde se suelta y queda elegido. Soltarla sobre la foto del frame grande (`swapPhotos`) también la mete en el vídeo; la otra sigue en él, en el sitio de la soltada. Probado con el gancho `slideshow.dropBefore=3,1` tras quitar la 2 y la 3: la 03 entra la primera y elegida, la 02 sigue en rojo («66 de 67»). Pendiente de probar arrastrando con el ratón. Prueba borrada y preferencias devueltas.
- Arreglo claro, hecho directamente (2026-12-10): el usuario pidió que el editor de Foto del área «Frame» tuviera la misma disposición que el de Collage: «primero el detalle de frame a la izquierda y luego los campos de ajustes a la derecha». `KenBurnsFramingView` ya no usa `InspectorSplit`: la previsualización va a la izquierda, lo más grande que quepa (antes, como mucho un tercio del ancho y a la derecha); con «Personalizado», el Encuadre en el centro; y Efecto, Tiempo, Transición y Pie a la derecha en una columna de 240 puntos, como la del Collage. Nuevo gancho de prueba `slideshow.custom=1`. Comprobado con captura con «Ninguno» y con «Personalizado». Pruebas borradas y preferencias devueltas.
- Arreglo claro, hecho directamente (2026-12-10): el usuario propuso pasar ‹ N de M › a la cabecera del editor, delante de «Editando», para ganar sitio (en Fotos y en Collages). Sale de `FrameTab` a su propia vista, `FrameNavigator`, que va en `EditorHeader` (todos los editores) separada por una raya; sin nada elegido sigue arriba, centrada, con «N frames». Comprobado con captura de una foto y de un collage. Pruebas borradas y preferencias devueltas.
- Arreglo claro, hecho directamente (2026-12-10): el usuario: «si sobran huecos en la zona de detalle del frame, los campos pueden crecer». En el editor de Foto, la previsualización toma solo el ancho justo para llenar el alto (encoge si no caben las columnas) y la columna de Efecto, Tiempo, Transición y Pie se lleva lo que sobre (como mínimo 240 puntos), en vez de dejar huecos a los lados de la previsualización. Con «Personalizado», el Encuadre sigue con su ancho fijo. El editor de Collage no se ha tocado. Comprobado con captura con «Ninguno» y con «Personalizado». Pruebas borradas y preferencias devueltas.

## 2026-12-10 — Comprobar tarjetas SD con F3 (Fight Flash Fraud)
1. **La petición tal como se ha entendido** — confirmada («si»); plan aprobado («dale»)
   - Módulo nuevo **«Comprobar tarjeta»** en Utilidades, debajo de «Recuperar fotos», para saber si una tarjeta (SD, CFexpress… cualquier volumen extraíble montado) graba y lee bien: sin sectores defectuosos, sin capacidad falsa y con su velocidad real.
   - Por debajo, **F3** (`f3write` y `f3read`) compilado como binario universal y metido en la app como PhotoRec: con su licencia GPL v3 en la app y su código fuente adjunto a cada release.
   - Se elige la tarjeta (como en «Recuperar fotos») y el tipo de comprobación:
     - **Completa** (por defecto): llena todo el espacio libre de ficheros de prueba y los relee. Es la única que garantiza toda la tarjeta y detecta capacidad falsa. Avisa de lo que va a tardar.
     - **Rápida**: prueba unos pocos GB, para ver la velocidad real y fallos gordos en un par de minutos.
   - Si la tarjeta tiene fotos, avisa y ofrece **borrarla entera antes** (con confirmación clara) para comprobarla al 100 %, o comprobar solo el espacio libre sin tocar nada.
   - Durante la comprobación: avance, velocidad y tiempo que queda, y se puede cancelar. Al acabar (o cancelar) se borran los ficheros de prueba.
   - Resultado: veredicto (correcta, con fallos o capacidad falsa), cuánto se ha comprobado, sectores bien / corruptos / sobrescritos y velocidades de escritura y lectura.
   - **Historial** de las comprobaciones (nombre, capacidad, número de serie si macOS lo da, fecha, resultado y velocidades); al meter una tarjeta ya comprobada, se ve cuándo fue y qué salió.
   - Para probarlo nunca se usa la tarjeta real del usuario (`/Volumes/EOS_DIGITAL`): solo imágenes de disco creadas para la prueba.
2. **Preguntas y respuestas**
   - Petición: analizar una funcionalidad nueva, debajo de «Recuperar fotos», para comprobar si una tarjeta SD está bien (sectores defectuosos, capacidad falsa…) antes de usarla, con F3 (Fight Flash Fraud) integrado en la app.
   - Lo que hay que saber de F3 para decidir: en macOS solo funcionan `f3write` y `f3read`, que trabajan sobre la tarjeta montada como ficheros: llenan el **espacio libre** con ficheros de 1 GB (`1.h2w`, `2.h2w`…), los vuelven a leer y dicen qué sectores están bien, corruptos o sobrescritos, y la velocidad real de escritura y lectura. `f3probe` (rápido y que va a nivel de dispositivo) solo funciona en Linux. F3 es GPL v3: se compila y se mete en la app como PhotoRec, con su licencia y su código fuente en la release. La comprobación escribe la tarjeta entera: con una de 64 GB, del orden de 20 a 60 minutos.
   - P1: como F3 solo comprueba el espacio libre, ¿qué hacemos con lo que ya hay en la tarjeta? → «Ofrecer borrarla»: si tiene fotos, avisa y ofrece borrarla entera antes (con confirmación) para probarla al 100 %, o probar solo el espacio libre sin tocar nada. Descartadas: solo dejar comprobar tarjetas vacías; probar solo el espacio libre, sin ofrecer borrar.
   - P2: ¿comprobación completa siempre, o también una rápida que pruebe solo una parte? → «Completa y rápida»: por defecto la completa (toda la tarjeta; la única que detecta capacidad falsa) y una rápida que prueba unos pocos GB para ver la velocidad real y fallos gordos en un par de minutos. Descartada: solo la completa.
   - P3: ¿se guarda un historial de las tarjetas comprobadas? → «Sí, con historial»: cada comprobación (nombre, capacidad, número de serie si macOS lo da, fecha, resultado y velocidades); al meter una tarjeta ya comprobada se ve cuándo fue y qué salió. Descartado: solo enseñar el resultado.
3. **Fuentes analizadas** — módulo «Recuperar fotos» (`PhotoRecRunner`, `PhotoRecLauncher`, `ExternalDiskMonitor`, `Tools/build-photorec.sh`, `make-release.sh`) en `main` (3.48.0); F3 **10.0** (la última, de mayo de 2026; no la 8.0 que se dijo al preguntar): su README (macOS solo `f3write`/`f3read`, necesita argp), `Makefile`, `src/f3write.c` (`write_all`, `fill_fs`), `src/libutils.c` (`nsec_to_str`, formato de los tiempos), `src/libfile.c` (caché en macOS con `F_NOCACHE`); argp-standalone 1.5.0 (`meson.build`, licencia GNU Library GPL v2+). Todo en la rama `comprobar-tarjeta`, sin commit.
4. **Decisiones**
   - Módulo `cardCheck` («Comprobar tarjeta», icono `checkmark.shield`) en Otras herramientas, tras Recuperar fotos. Estado en `AppModel.cardCheck` (`CardCheckSession`), como Recuperar fotos, para que una comprobación larga siga al cambiar de módulo; aviso al salir.
   - F3 compilado por `Tools/build-f3.sh` (F3 10.0 + argp-standalone 1.5.0 estático, universal, sin Homebrew) en `CaobaApp/Vendor/f3`; su código fuente, el parche y el script, en `Vendor/f3-source`, adjuntos a cada release. `make-release.sh` no publica sin F3 y firma sus binarios aparte. Créditos actualizados (F3 GPL v3 y argp).
   - Se desmonta y se vuelve a montar la tarjeta entre `f3write` y `f3read`: si no, la lectura podría salir de la caché del Mac y dar por buena una tarjeta que no guarda nada.
   - FAT en macOS da «sin espacio» aunque lo haya (justo tras un fichero grande, y con escrituras mayores que el hueco): `f3write` dejaba hasta un 30 % sin comprobar en las pruebas con FAT32. Dos arreglos: un parche a F3 (`Tools/f3-enospc.patch`, reintenta con trozos menores y espera un poco) y, en la app, más pasadas de `f3write --start-at` mientras quede espacio (hasta 6). Con las dos, una imagen FAT32 de 1,57 GB se comprobó en 1,54 GB.
   - Solo se ofrecen tarjetas **montadas y extraíbles** (`DAMediaRemovable`), nunca discos o SSD externos: aquí se escribe y se puede borrar (la primera captura enseñaba todas las imágenes de disco montadas, y en uso real habrían salido los discos externos).
   - Borrar = `diskutil eraseVolume` con el mismo sistema de archivos (FAT32/exFAT; otro → exFAT) y nombre, tras una alerta que repite nombre, elementos y espacio usado. No pide contraseña con imágenes de disco.
   - Veredicto: correcta si no se pierde nada; capacidad falsa si lo sobrescrito es al menos el 90 % de lo perdido y el 1 % de lo comprobado; si no, con fallos.
   - Historial en `Application Support/com.marcosesperon.caoba/card-checks.json`: la carpeta `Application Support/CAOBA` ya existe y es de la app antigua (Electron). La tarjeta se reconoce por el identificador del volumen o, sin él, por nombre y capacidad; **sin número de serie** (con un lector USB, macOS da el del lector).
   - Estimación previa con 40 MB/s de escritura y 80 MB/s de lectura (lector USB 3 con una SD normal); durante la comprobación manda lo que dice F3.
5. **Alternativas descartadas**
   - `f3probe` (rápido y a nivel de dispositivo): solo funciona en Linux.
   - Homebrew para argp: la app no puede depender de lo que haya instalado; se compila argp dentro.
   - Usar el número de serie para el historial: en lectores USB es el del lector y confundiría tarjetas.
   - Guardar el historial en `Application Support/CAOBA`: es de la versión antigua.
   - Ofrecer cualquier disco externo, como Recuperar fotos: allí solo se lee; aquí se escribe y se borra.
6. **Pendiente de comprobar**
   - Probado con imágenes de disco (nunca con la tarjeta `EOS_DIGITAL`): pantalla de elegir; completa en exFAT de 8 GB en marcha; borrar + rápida en FAT32 (se borró, se mantuvo el nombre, sin ficheros de prueba al final, apuntada en el historial); completa en FAT32 (1,54 de 1,57 GB, correcta); solo espacio libre + cancelar (fotos intactas por MD5, ficheros de prueba borrados). Tests del motor: 11 nuevos con salidas reales de F3, también una con fallos provocados (200 sectores corruptos, 5 cambiados, 300 sobrescritos). Después se borraron las imágenes y el historial de pruebas y se devolvieron las preferencias (la clave de desarrollo, quitada).
   - **Con una tarjeta real** (no se ha podido aquí): que el lector SD del Mac y los USB salen como extraíbles; que borrar no pide contraseña; tiempos y velocidades reales; si FAT en una tarjeta real también para antes de tiempo.
   - Un test del motor falló una vez de 233 sin repetirse en las dos pasadas siguientes; no se sabe cuál (intermitente).
- Arreglo claro, hecho directamente (2026-12-10): el usuario pidió quitar del mensaje de arriba de «Comprobar tarjeta» la parte de F3 («Lo hace F3 (Fight Flash Fraud): llena la tarjeta…»). Queda solo qué comprueba; F3 sigue nombrado en los créditos y en el «Informe de F3» del resultado.
- Arreglo claro, hecho directamente (2026-12-10): probando con la imagen PRUEBA_SD, el usuario vio la rápida parada al 53 % («¿se ha quedado bloqueado?»). `f3write` estaba atascado en el segundo fichero (0 bytes tras un minuto): la espera y reintento del parche `f3-enospc.patch`, ante el «sin espacio» falso de FAT, se repetía en cada trozo y el avance era casi nulo. Probado aparte: **sin parche** y con las pasadas de `--start-at` de la app, una FAT32 de 2 GB queda llena (60 MB libres) en 5 pasadas y 7 s, siempre igual (cada pasada llena la mitad de lo que queda). Así que se **quita el parche** (F3 va sin cambios; fuera de `build-f3.sh`, de las fuentes de la release y de los créditos), las pasadas suben a 12 y la **rápida también** las usa, hasta su cuarto fichero. Comprobado: la rápida en una FAT32 de 6 GB comprueba sus 4 GB. Se paró el `f3write` atascado; la app limpió los ficheros de prueba y las fotos de PRUEBA_SD siguen ahí.

## 2026-12-10 — Capturas de la web al día y «Comprobar tarjeta» en la web
1. **La petición tal como se ha entendido** — confirmada («si»); plan aprobado («dale»)
   - En la rama `comprobar-tarjeta` (sale con la release 3.49.0, junto con Comprobar tarjeta).
   - **Capturas nuevas**, con la sesión de Sam en modo oscuro a 1440×900 como la batería anterior: Slideshow (principal + 4 subpasos), Collage (principal + 4), Álbum (principal + 5, mismos temas: solo cambia la lista), la principal de arriba (también en el README), la social (`og.png`) y la de varias ventanas. PNG reducidas con `pngquant` y WebP con `cwebp`, como siempre. El resto de capturas se quedan.
   - **Textos de Slideshow y Collage rehechos** para contar cómo funcionan ahora (varios con nombre, lista de fotos, editor del frame, Recomponer, collages con el editor del Collage, carrusel, ⌘Z…), cambiando subpasos si hace falta; los del Álbum, solo si algo ya no es cierto. En español e inglés.
   - **Paso nuevo «Comprobar tarjeta»** en Otras herramientas, tras Recuperar fotos, con su texto (es/en) y la captura del resultado («La tarjeta está bien», detalle e historial), hecha con una imagen de disco de 64 GB con nombre de tarjeta y una comprobación real (nunca la `EOS_DIGITAL`). Se ajusta lo que cuente los pasos o módulos (p. ej. «11 módulos»).
   - Antes de cada captura, copia de las preferencias y de `Slideshows`/`Collages`/`Albumes` de la sesión de Sam; después, todo como estaba y las pruebas borradas.
2. **Preguntas y respuestas**
   - Petición: «habrá que actualizar las capturas que usamos en el index con las vistas nuevas del slideshow, collage, album... (si eran viejas) y añadir también información y captura de la nueva funcionalidad».
   - Lo que hay: todas las capturas de `assets/screenshots/` son del 30-11-2026 (v3.44). Desde entonces cambiaron el Collage (3.47: con nombre, lista, editor y carrusel nuevos), el Slideshow (3.48: pantalla nueva) y la lista de fotos del Álbum (3.47: la misma que la del Collage). La captura principal (`slideshow.png`) también va en el README y la social (`og.png`).
   - P1: ¿qué capturas se rehacen? → «Las que han cambiado»: Slideshow (5), Collage (5) y Álbum (6), más la principal (también en el README), la social (`og.png`) y la de varias ventanas (sale el álbum). El resto se queda. Descartadas: rehacerlas todas; solo Slideshow y Collage.
   - P2: ¿los textos y subpasos de Slideshow y Collage se mantienen (solo captura nueva) o se rehacen para contar lo nuevo? → «Rehacer para contar lo nuevo»: mismos temas donde sigan valiendo, con lo nuevo (con nombre, lista, editor del frame, Recomponer, collages con el editor del Collage, ⌘Z…); puede cambiar algún subpaso. Descartado: solo corregir lo que ya no es cierto.
   - P3: «Comprobar tarjeta» está en la rama `comprobar-tarjeta`, sin publicar. ¿Cuándo y desde dónde va la web? → «Todo en la rama, con la release»: capturas nuevas y Comprobar tarjeta en `comprobar-tarjeta`; la web sale con la release que la lleva (3.49.0). Descartado: publicar ya en main las capturas sin Comprobar tarjeta.
   - P4: ¿qué pantalla de «Comprobar tarjeta» sale en la web? → «El resultado»: «La tarjeta está bien» con el detalle y el historial debajo, hecho con una imagen de disco de 64 GB con nombre de tarjeta (nunca la `EOS_DIGITAL`). Descartadas: la comprobación en marcha; la pantalla de elegir.
3. **Fuentes analizadas** — `index.html` (sección `#modulos`, 14 pasos con subpasos), `assets/screenshots/`, `docs/documentacion.md` (baterías de capturas de noviembre), `git log` de las capturas.
4. **Decisiones**
   - Capturas con la captura propia de la app (`--screenshot`): sale la ventana activa, como las de noviembre; las primeras, hechas desde fuera, salían inactivas.
   - Slideshow con uno de muestra («Un paseo con Sam», copia del de la sesión con su música y un título), para no tocar el del usuario. Subpasos nuevos: 01.1 «Uno por entrega» (hoja Nuevo slideshow), 01.2 «Cada foto, a mano» (Personalizado y la ×), 01.3 «Collages en el vídeo» (editor del Collage), 01.4 «Títulos y música». «Vídeo y transiciones» y «Música al ritmo» pasan a puntos de otros pasos.
   - Collage: 02.1 Componer (con las 1049 plantillas), 02.2 Encuadrar en su sitio, 02.3 Collage libre (nuevo), 02.4 Carrusel. Fuera el subpaso de plantillas: la hoja Componer ya las enseña.
   - Álbum: capturas nuevas con los mismos textos (siguen siendo ciertos). `album-types` se queda (Ajustes no cambió).
   - Paso 13 «Comprobar tarjeta» con su captura (resultado de una completa real en una imagen de 16 GB, no de 64: en el disco quedaban 44 GB libres); recuentos a «trece módulos»; descripciones y README al día (lista de módulos, sección del Slideshow, sección y licencia de F3).
   - PNG con `pngquant --quality=70-90` y WebP con `cwebp -q 82`; `og.png` es la principal. Fuera `slideshow-video`, `slideshow-music` y `collage-templates`.
5. **Alternativas descartadas**
   - Rehacer todas las capturas (el usuario eligió solo las que cambiaron).
   - Una imagen de 64 GB para Comprobar tarjeta: la completa escribiría 64 GB de verdad y no había sitio.
   - Capturar el carrusel nuevo de 4:5: salía con el aviso de las fotos que no caben encima; se usó el «Carrusel» de la sesión.
6. **Pendiente de comprobar**
   - Ver la web en el navegador (con el scroll y el escenario de la derecha): no se ha podido mirar aquí; el HTML está bien formado y todas las capturas existen.
   - En la captura de Comprobar tarjeta, como lector sale «r6.sparseimage» (es una imagen de disco).
   - Después se devolvieron las preferencias, `Slideshows`, `Collages`, `ALBUMES` y el historial de Comprobar tarjeta, y se borraron las imágenes de prueba.

## 2026-12-10 — Contact Sheet con la lista de fotos de los demás módulos

1. **La petición tal como se ha entendido** — confirmada por el usuario («si»).
   Contact Sheet pasa a tener la misma lista de fotos que Álbum, Collage y Slideshow, y una previsualización de la hoja en la que se monta:
   - **Tres columnas**: a la izquierda la lista de fotos (`PhotoListPanel`, con sus textos propios), en el centro la hoja y a la derecha los ajustes de ahora con scroll. Arriba, título del módulo y preset; abajo, destino y «Generar», como hasta ahora.
   - **La lista** es la de los demás: miniaturas con check verde si entran en la hoja y fondo rojo si no, tamaño de miniatura abajo, lupa, «Todas / Ninguna», cargar una etiqueta de Finder o una carpeta, arrastrar fotos desde Finder (las de fuera de la carpeta se enlazan, sin preguntar si copiarlas), volver a las fotos de la carpeta y vaciar. Pulsar una foto fuera de la hoja la mete; pulsar una que ya está marca su posición en la hoja. Borrar o clic derecho la sacan.
   - **La hoja** se dibuja como saldrá: las posiciones del motor (rejilla o masonry, recorte), título, nombres o numeración, fondo, borde y logo, a escala; cambia al momento al tocar un ajuste. En ella se arrastran fotos para cambiarlas de sitio; se suelta una foto de la lista entre dos para meterla ahí; pulsar una la marca y lleva la lista hasta ella; Borrar o clic derecho la quitan (sigue en la lista, en rojo); lupa para verla en grande.
   - **Orden**, como en el Slideshow: la hoja sigue el de la lista (nombre o fecha de disparo); al mover fotos en la hoja pasa a «manual» y la lista lo sigue; elegir nombre o fecha vuelve a ese orden y pierde el manual.
   - **Se guarda** en una sección `contactSheet` del `.caoba` de la carpeta de fotos (lista, cuáles entran, orden y procedencia), tanto con sesión como con una carpeta suelta. Sin nada guardado, empieza con todas las fotos de la carpeta dentro. «Reiniciar» la borra con lo demás.
   - La selección de Contact Sheet deja de ser la de las casillas de la lista general (la de Procesar o Marca de agua), que no cambia.
2. **Preguntas y respuestas**
   - *¿Hasta dónde se iguala la selección de fotos con Álbum, Collage y Slideshow: solo el aspecto (rejilla con check verde / fondo rojo, tamaño y lupa, sobre las fotos de la carpeta de arriba) o la lista propia completa (cargar etiqueta o carpeta, arrastrar desde Finder, vaciar)?* → **Lista propia completa.**
   - *¿Se guarda la lista (fotos cargadas y cuáles entran) para la próxima vez: una por sesión, no se guarda, o varias con nombre como Collage y Slideshow?* → **Una por sesión**: se guarda en la sesión; con una carpeta suelta, empieza con sus fotos cada vez.
   - *¿En qué orden salen las fotos en la hoja: el de la lista (nombre o fecha de disparo) o también a mano, arrastrando miniaturas?* → **Nombre o fecha**, con el botón de ordenar de la lista; se pierde el orden a mano de ahora.
   - *¿Dónde se guarda la lista?* → El usuario preguntó si no existía ya un fichero `.caoba`. Existe (uno por carpeta de fotos, con una sección por módulo). Repreguntado: *¿en una sección `contactSheet` del `.caoba`, que vale también para carpetas sueltas, enlazando siempre las fotos de fuera?* → **En el `.caoba`**, también con carpetas sueltas (cambia lo dicho en la segunda respuesta para carpetas sin sesión).
   - *¿Disposición y qué hace pulsar una foto (aquí no hay casillas)?* → **Lista a la izquierda, y además una previsualización de la hoja**: arrastrando en ella se cambian fotos de sitio, y pulsar una foto en la lista marca su posición en la hoja.
   - *¿Cómo conviven el orden de la lista (nombre o fecha) y el de arrastrar en la hoja?* → **Como el Slideshow**: la hoja sigue el orden de la lista; al arrastrar pasa a «manual» y la lista lo sigue; elegir nombre o fecha vuelve a ese orden y pierde el manual.
   - *¿Dónde van los ajustes y el preset?* → **Columna a la derecha**: lista | hoja | ajustes; arriba título y preset, abajo destino y «Generar».
   - *¿Qué más se hace en la hoja, además de arrastrar para mover?* → **Todo lo propuesto**: pulsar una foto la marca y lleva la lista hasta ella; Borrar o clic derecho la quitan de la hoja (queda en la lista en rojo); soltar una foto de la lista entre dos de la hoja la mete ahí; lupa para verla en grande.
   - *¿Cómo de fiel es la previsualización?* → **Como saldrá**: posiciones del motor (rejilla o masonry, recorte), con título, nombres o numeración, fondo, borde y logo, a escala; se actualiza al tocar un ajuste.
3. **Fuentes analizadas** — `ContactSheetView.swift` (usa `FileListView` con reordenar), `PhotoListPanel.swift` (`PhotoListModel`, `PhotoListTexts`), `PhotoListFiles.swift`, `CollageWorkspace.swift` y `SlideshowDocument+List.swift` (cómo cumplen `PhotoListModel`), `CaobaConfig.swift` y `FileOrderSettings.swift` (el `.caoba` de la carpeta y sus secciones).
4. **Decisiones**
   - Plan aprobado por el usuario («dale»).
   - Lista con un modelo propio por ventana (`ContactSheetWorkspace`, en `AppState` como el álbum y el collage) que cumple `PhotoListModel`; así la lista es literalmente la misma vista (`PhotoListPanel`) que en los demás módulos, con textos propios (`PhotoListTexts.contactSheet`).
   - Lo guardado reutiliza `SlideshowPhotoList` (fotos, orden, quitadas, procedencia, sigue a la carpeta) dentro de `ContactSheetList`, sección `contactSheet` del `.caoba`: es justo lo que hace falta y el Slideshow ya lo maneja igual.
   - La previsualización pinta con SwiftUI sobre las posiciones del motor (`ContactSheetRenderer.layout`) en lugar de generar la imagen: cambia al momento con cada ajuste y cada foto es una vista que se puede pulsar y arrastrar. Para que el logo caiga donde en la hoja de verdad, se sacó `Drawing.logoRect` de `drawLogo`; `titleOffset`, `titleHeight` y `CanvasColor.border` pasan a públicos.
   - Pulsar una foto de la lista fuera de la hoja la mete y la marca; ya dentro, la marca (aquí no hay casillas a las que ir).
   - Arrastrar en la hoja: delante o detrás de la foto según el lado (con barra, como el timeline del Slideshow); en un hueco, al final.
   - Las fotos de fuera de la carpeta se enlazan sin preguntar (`outsideSession` vacío): no hay carpeta propia donde copiarlas.
5. **Alternativas descartadas**
   - Solo el aspecto sobre las fotos de la carpeta de arriba: el usuario quiere la lista propia completa, como en los demás.
   - Varias hojas con nombre por sesión (como Collage y Slideshow): el usuario prefirió una por carpeta.
   - Guardar en un fichero oculto propio, en una carpeta «Contact Sheet» de la sesión o en los datos de la app: ya existe el `.caoba` de la carpeta, que vale también para carpetas sueltas.
   - Ajustes debajo de la hoja (como el editor del Collage): elegida la columna a la derecha.
   - Previsualizar generando la imagen de verdad (`render`) a tamaño reducido: más lento con cada ajuste y no deja pulsar ni arrastrar cada foto.
   - Solo las fotos en la previsualización, sin título, etiquetas ni logo: el usuario la quiere como saldrá.
6. **Pendiente de comprobar**
   - Probado con la sesión de Sam (67 fotos) arrancando con ganchos: sacar fotos de la hoja, moverlas y marcarlas, y lo guardado en el `.caoba` (que después se devolvió como estaba). No se ha probado a mano arrastrar con el ratón, Borrar, la lupa, el diálogo de cargar ni «Generar» con el orden nuevo.
   - Masonry, título, borde y logo en la previsualización no se han visto en captura (no hay gancho para cambiar ajustes al arrancar).
   - Con hojas muy grandes (cientos de fotos) se pintan todas las miniaturas a la vez: ver si va fluido.
   - Con una carpeta suelta, el menú de la lista sigue diciendo «Volver a los JPG de la sesión» y la procedencia «JPG de la sesión», como en los demás módulos.

## 2026-12-10 — Contact Sheet: reemplazar al soltar sobre una foto, soltar entre dos y deshacer

1. **La petición tal como se ha entendido** — confirmada («sí»), y el usuario añade: con la casilla «Borde» activada, poder elegir el **color del borde**.
   - **Soltar encima de una foto de la hoja la reemplaza.** Si la foto viene de la lista, ocupa ese sitio y la que estaba sale de la hoja (queda en rojo en la lista). Si viene de la propia hoja, las dos se cambian de sitio. Mientras se arrastra, la foto de destino se resalta con un borde.
   - **Soltar entre dos fotos la mete en ese orden**, sin sacar ninguna (si estaba fuera de la hoja, entra). «Entre dos» es el hueco entre fotos y una franja en el borde izquierdo y derecho de cada foto (en masonry las columnas van pegadas y no hay hueco); ahí sale la barra vertical de ahora. En un hueco vacío de la hoja, al final.
   - **Deshacer y rehacer** de todo lo que cambia la lista y la hoja (meter, sacar, mover, reemplazar, cambiar de sitio, cargar, quitar de la lista, vaciar, «Todas / Ninguna», ordenar), con ⌘Z / ⇧⌘Z, el menú Edición y los botones de deshacer y rehacer junto al título, como en Álbum y Collage. Los ajustes de la derecha no entran. Lo deshecho también se guarda en el `.caoba`. Al cambiar de carpeta se vacía el historial.
2. **Preguntas y respuestas**
   - Petición: «arrastrar y soltar sobre una foto del sheet, la reemplaza; soltar entre dos, la mete en ese orden; añadir deshacer».
   - *Al soltar sobre una foto de la hoja, ¿qué pasa con la que estaba?* → **Según de dónde venga**: desde la lista, la de antes sale de la hoja (en rojo en la lista); desde la propia hoja, se cambian de sitio.
   - *¿Qué se puede deshacer?* → **Los cambios de fotos** (meter, sacar, mover, reemplazar, cargar, vaciar, ordenar), con ⌘Z y ⇧⌘Z como en el Collage; los ajustes de la derecha no.
   - *(2026-12-11) ¿Cómo se elige el color del borde?* → **Automático o propio**: desplegable «Automático» (el de ahora, según el fondo) o «Personalizado» con el selector de color de macOS, como el fondo; los presets de antes salen igual.
3. **Fuentes analizadas** — `ContactSheetPreview.swift` y `ContactSheetWorkspace.swift` (de la petición anterior); deshacer de `CollageWorkspace.swift`, `AlbumView.swift` y `CollageBoardView.swift`.
4. **Decisiones**
   - Plan aprobado («si»).
   - Tres zonas al soltar sobre una foto: franjas de los bordes (20 % del ancho, como mucho 24 pt) para meter entre dos y el centro para reemplazar. Hace falta la franja porque en masonry las columnas van pegadas. Los huecos de la rejilla también meten entre dos (junto a la foto más cercana de esa fila).
   - Reemplazar con una foto de la lista que ya estaba en la hoja es un cambio de sitio (no se saca ninguna): si no, se perdería una foto que el usuario no ha tocado.
   - La de antes, al ser reemplazada desde la lista, pasa al sitio que tenía la nueva en la lista (cambian de sitio), así no se va al final.
   - Deshacer apuntando la lista entera antes de cada cambio (es pequeña), con el `UndoManager` de la ventana como Álbum, Collage y Slideshow.
   - Color del borde como `RGBColor?` (nil = automático): los presets de antes siguen saliendo igual.
5. **Alternativas descartadas**
   - Que la foto reemplazada salga siempre de la hoja, venga de donde venga: el usuario prefirió cambiar de sitio cuando se arrastra dentro de la hoja.
   - Deshacer también los ajustes de la derecha: el usuario lo quiso solo para las fotos.
   - Color del borde solo con el selector (sin «Automático»): al cambiar el fondo, el borde no se adaptaría.
6. **Pendiente de comprobar**
   - Probado con ganchos en la sesión de Sam: reemplazar con una foto de dentro (cambio de sitio) y de fuera (la de antes queda en rojo), y deshacer (vuelve al estado de antes y lo guarda). No probado a mano: arrastrar con el ratón y ver las zonas, ⌘Z desde el menú, el selector del color del borde.
   - El `UndoManager` es el de la ventana y lo comparten Álbum, Collage, Slideshow y Contact Sheet: con ⌘Z en un módulo se podría deshacer un paso de otro si es el último de la pila. Ya pasaba entre los otros tres; no se ha tocado.
   - Incidencia en la prueba: el `.caoba` de Sam había cambiado tras las pruebas a mano del usuario y se sobrescribió con la copia del día anterior sin hacer copia nueva antes. Lo que el usuario hubiera montado a mano en esa carpeta (lista del Contact Sheet u otros cambios) se perdió del fichero; la app de pruebas abierta lo conserva en memoria y lo vuelve a guardar al siguiente cambio en ella. A partir de ahora, copia nueva antes de cada prueba.

## 2026-12-11 — La lista de fotos con la misma apariencia en las demás secciones

1. **La petición tal como se ha entendido** — confirmada («si»). Al aprobar el plan, el usuario añade: **la lista de fotos, siempre a la izquierda** en los cuatro módulos.
   En Procesador, Marca de agua, Metadatos y Renombrador, la lista de filas con casilla (`FileListView`) pasa a verse como la lista de Álbum, Collage, Slideshow y Contact Sheet, sin cambiar cómo funcionan:
   - **Rejilla de miniaturas**: check verde en las marcadas, fondo rojo en las desmarcadas; tamaño de miniatura abajo (el mismo control y el mismo tamaño recordado que las otras listas); lupa con el ratón encima, que abre el visor de siempre.
   - **Cabecera**: «N de M» marcadas, «Todas / Ninguna», el menú de ordenar (nombre, fecha; «Manual» cuando se ha arrastrado) y el filtro de orientación (Todas, Horizontales, Verticales).
   - **Siguen siendo las fotos de la carpeta de arriba**, con la misma selección compartida por los cuatro módulos. Sin cargar etiquetas ni carpetas.
   - **Pulsar una foto** la marca o desmarca (Procesador, Marca de agua, Renombrador). **En Metadatos** pulsar la abre en la ficha (borde del color de la app) y se marca o desmarca con el círculo del check, el clic derecho o el visor; el punto de «cambios pendientes» sigue saliendo en la miniatura.
   - **Arrastrar miniaturas** las ordena a mano: la lista pasa a «Manual» y el orden se guarda en la carpeta (`fileOrder`), como hasta ahora. Volver a nombre o fecha pide confirmación, como ahora.
   - Los avisos de lista vacía (sin carpeta, carpeta vacía, falta la carpeta de la sesión) siguen igual.
2. **Preguntas y respuestas**
   - Petición: «¿podemos dar la misma apariencia a la lista de fotos en las otras secciones de la app?».
   - *¿Solo la apariencia o una lista propia por módulo?* → **Solo la apariencia**: rejilla con check verde / fondo rojo, tamaño, lupa y «Todas / Ninguna»; siguen con las fotos de la carpeta, su filtro y la misma selección para los cuatro.
   - *En Metadatos, ¿el clic elige la ficha o marca la foto?* → **Clic elige la ficha** (borde del color de la app); marcar o desmarcar con el círculo del check, el clic derecho o el visor. El punto de cambios pendientes sigue en la miniatura.
   - *¿Qué orden se deja en la rejilla?* → **Nombre, fecha y arrastrar**: el menú de ordenar de las otras listas y el filtro de orientación, y arrastrar miniaturas para ordenar a mano (pasa a «Manual» y se guarda en la carpeta, como hasta ahora; cuenta para {n} del Renombrador).
3. **Fuentes analizadas** — `FileListView.swift` (la usan Procesador, Marca de agua, Metadatos y Renombrador), `PhotoListPanel.swift`.
4. **Decisiones**
   - Plan aprobado («sí»), con lo añadido de la lista siempre a la izquierda.
   - Se sacó la miniatura de `PhotoListPanel` a una pieza común (`PhotoTile`) y `FileListView` la usa: las dos listas se ven igual por construcción y no hay dos dibujos que mantener.
   - `FileListView` conserva su forma de usarse (`selection`, `markedNames`, `framed`); se quitó `allowsReorder`, que ya no usaba nadie: arrastrar para ordenar va siempre.
   - Disposición: título y preset arriba a todo el ancho; debajo, lista | ajustes (Procesador), lista | vista previa encima de los ajustes (Marca de agua), lista | ajustes encima de los nombres nuevos (Renombrador). Metadatos ya la tenía a la izquierda.
   - Las desmarcadas pasan de verse atenuadas a fondo rojo, como en las otras listas.
   - *Arreglo claro, hecho directamente*: en Marca de agua, dos columnas en lugar de tres: la lista a la izquierda y, a la derecha, la vista previa arriba (lo más grande que quepa, con las flechas para pasar de foto debajo) y los ajustes debajo, con su alto justo. Un primer intento dejó las tres columnas con la imagen arriba y las flechas debajo; el usuario aclaró que quería una columna con dos filas.
   - *Arreglo claro, hecho directamente*: lo mismo en el Renombrador, pero al revés (lo pidió el usuario): lista a la izquierda y, a la derecha, arriba el modo, sus ajustes y «Último renombrado», y debajo la tabla de nombres (original y nuevo), que se queda el alto que sobra.
   - *Arreglo claro, hecho directamente*: la lista empieza con unos 300 puntos de ancho (el de la captura del usuario) en Contact Sheet, Procesador, Marca de agua, Metadatos y Renombrador. `HSplitView` no respeta el ancho de partida, así que se hizo `PhotoListSplit`: separador arrastrable, doble clic para volver a 300 y el ancho recordado (`photoList.width`, común a los cinco). En Metadatos el título pasa arriba, a todo el ancho, como en los demás. Álbum, Collage y Slideshow no se han tocado.
5. **Alternativas descartadas**
   - Lista propia por módulo (cargar etiquetas o carpetas): estos módulos trabajan sobre la carpeta; el usuario quiso solo la apariencia.
   - En Metadatos, que pulsar marque y la ficha se abra con doble clic: el usuario prefirió que pulsar abra la ficha.
   - Quitar el orden a mano: cuenta para {n} del Renombrador.
6. **Pendiente de comprobar**
   - Capturas de los cuatro módulos y del Contact Sheet con la sesión de Sam: bien. No probado a mano: arrastrar para ordenar, el círculo del check en Metadatos, el clic derecho y la confirmación al salir del orden manual.
   - En el Procesador la lista se queda con casi todo el ancho y los ajustes estrechos a la derecha; se puede mover la división.

## 2026-12-11 — Ver la etiqueta de color de Finder en la lista de fotos

1. **La petición tal como se ha entendido** — confirmada («si»).
   - En **todas las listas de fotos** (Álbum, Collage, Slideshow, Contact Sheet, Procesador, Marca de agua, Metadatos y Renombrador), cada miniatura muestra las **etiquetas de color de Finder** que tenga la foto.
   - Van **abajo a la izquierda** de la miniatura, como **puntos de color solapados** al estilo de Finder, uno por color. Con el ratón encima se ven los nombres de las etiquetas.
   - Las etiquetas **sin color** no salen, y las fotos sin etiquetas de color se ven como ahora.
   - Es **solo para ver**: desde la app no se ponen ni se quitan etiquetas.
   - Si cambias una etiqueta en Finder con CAOBA abierta, el punto se actualiza **al volver a CAOBA**.
2. **Preguntas y respuestas**
   - Petición: «¿en el listado de fotos podría salir un identificador de la etiqueta de Finder si tiene color?» (con una captura de Finder: puntos verdes y naranja junto al nombre).
   - *¿En qué listas?* → **En todas**: Álbum, Collage, Slideshow, Contact Sheet, Procesador, Marca de agua, Metadatos y Renombrador (todas usan la misma miniatura).
   - *¿Dónde va el punto dentro de la miniatura?* → **Abajo a la izquierda** (arriba a la derecha está el check, arriba a la izquierda el punto de cambios pendientes de Metadatos, abajo a la derecha la lupa).
   - *¿Y si tiene varias etiquetas de color?* → **Como Finder**: puntos solapados, uno por color; con el ratón encima, los nombres. Las etiquetas sin color no salen.
   - *¿Cuándo se actualiza si cambias la etiqueta en Finder con la app abierta?* → **Al volver a CAOBA**: al activarse la app se vuelven a leer las etiquetas de las fotos que se ven.
3. **Fuentes analizadas** — `PhotoListFiles.swift` (`finderTags(of:)` ya lee nombre y color de las etiquetas), `PhotoTile.swift` (miniatura común a todas las listas).
4. **Decisiones**
   - Plan aprobado («dale»).
   - Una pieza nueva, `FinderTagBadge`, que `PhotoTile` pone abajo a la izquierda: como todas las listas usan esa miniatura, sale en las ocho de una vez.
   - Se reutiliza lo que ya había: `PhotoListFiles.finderTags(of:)` para leer (el atributo de Finder con nombre y color), `FinderTag.finderOrder` para el orden y `FinderTagDot.color` para los colores, los mismos del menú de cargar por etiqueta.
   - Cada miniatura lee sus etiquetas al aparecer (un atributo pequeño del fichero), no la carpeta entera de golpe.
   - Para releer al volver a la app, un contador compartido (`FinderTagRefresh`) que sube con `didBecomeActiveNotification`; las miniaturas visibles lo usan como clave de su `.task`.
   - Comprobado con capturas de la sesión de Sam (Procesador y Contact Sheet): 03 y 04 en verde y 06 en naranja, como en Finder. `.caoba` sin cambios y preferencias restauradas.
5. **Alternativas descartadas**
   - *Leer las etiquetas de toda la carpeta al cargarla y guardarlas en el modelo*: más cambios (cada módulo tiene su modelo de lista) para algo que cada miniatura puede leer sola y barato.
   - *Vigilar la carpeta para actualizar al momento*: más complejo; el usuario eligió actualizar al volver a CAOBA.
   - *Un solo punto con la primera etiqueta* o *puntos separados*: el usuario eligió puntos solapados, como Finder.
   - *Arriba a la izquierda o junto al check*: arriba a la izquierda está el punto de cambios pendientes de Metadatos y arriba a la derecha el check; abajo a la izquierda estaba libre en todas.
6. **Pendiente de comprobar**
   - A mano: cambiar una etiqueta en Finder con CAOBA abierta y volver a la app; el nombre de las etiquetas con el ratón encima.
   - En fotos verticales el punto va en la esquina de la casilla, no de la imagen (igual que el check).

## 2026-12-11 — Quitar el check verde de las miniaturas

1. **La petición tal como se ha entendido** — confirmada («si»).
   - En las listas de fotos de Álbum, Collage, Slideshow, Contact Sheet, Procesador, Marca de agua y Renombrador desaparece el check verde de arriba a la derecha de las miniaturas.
   - Las fotos que están fuera se siguen distinguiendo por el fondo rojo.
   - **En Metadatos se queda como ahora**: el círculo del check sigue saliendo y se pulsa para marcar o desmarcar.
2. **Preguntas y respuestas**
   - Petición: «quita la check verde de la esquina superior de las fotos».
   - *En Metadatos el check sirve para marcar o desmarcar, ¿qué se hace allí?* → **Dejarlo en Metadatos** como está.
3. **Fuentes analizadas** — `PhotoTile.swift` (`checkMark`: check verde fijo en todas las listas; en Metadatos, círculo que se pulsa para marcar o desmarcar).
4. **Decisiones**
   - En `PhotoTile` el check solo se dibuja cuando se puede pulsar (`onToggleCheck`, que solo pasa Metadatos); en las demás listas ya no sale nada arriba a la derecha.
   - Comprobado con capturas de la sesión de Sam: Procesador sin check y Metadatos con él. `.caoba` sin cambios y preferencias restauradas.
5. **Alternativas descartadas**
   - *Check solo con el ratón encima en Metadatos* o *quitarlo también allí*: el usuario prefirió dejar Metadatos como estaba, donde el círculo es lo que marca o desmarca.
6. **Pendiente de comprobar**
   - Que sin check se distinga bien qué fotos están dentro solo por el fondo rojo de las de fuera.

## 2026-12-11 — Opciones para previsualizar el álbum como saldrá impreso

1. **La petición tal como se ha entendido** — confirmada («si»).
   Una previsualización del álbum como saldrá impreso, para revisarlo tú y para enseñárselo al cliente:
   - **Hojeador**: un botón «Previsualizar» en el Álbum abre el álbum en una ventana (que puede ir a pantalla completa). Empieza cerrado con la portada; las páginas pasan con un **giro de página** sobre el lomo, con flechas, teclado y clic. Las páginas salen **ya cortadas** (sin sangrado), sobre un **fondo liso** con sombra debajo y sombra suave en el lomo. Los pliegos de una sola página del principio y el final salen como en el álbum real, y al final, la contraportada.
   - **Tamaño real**: un botón en el hojeador pone el pliego a su tamaño físico según el monitor; si no cabe, se mueve arrastrando.
   - **Ver avisos**: un interruptor del hojeador, apagado por defecto, que enseña el sangrado que se corta, la zona segura y las marcas de los avisos de la revisión.
   - **PDF de prueba**: los pliegos ya cortados, con la portada, una página del PDF por pliego, en el mismo fondo liso con sombra.
   - **Vídeo de prueba**: el álbum pasando páginas con el mismo giro. Se ajustan los segundos por pliego, una canción opcional (como en el Slideshow), 1080p o 4K, y horizontal o cuadrado.
   - El PDF y el vídeo se guardan en la carpeta del álbum (`Álbum/<nombre>/`) como «<nombre> - Prueba.pdf» y «<nombre> - Prueba.mp4»; si ya existían, el anterior va a la Papelera.
   - Fuera de esta petición: la maqueta en 3D y la prueba de color con perfil ICC.
2. **Preguntas y respuestas**
   - Petición: «en la funcionalidad de álbum, ¿qué opciones tendríamos para generar una previsualización del resultado físico?».
   - Opciones presentadas: (1) hojeador con páginas que pasan, ya cortadas y con la sombra del lomo; (2) vista a tamaño real en la pantalla; (3) maqueta en 3D del álbum (abierto o cerrado, con grosor y tapa); (4) prueba de color con el perfil ICC del laboratorio; (5) prueba para el cliente (PDF o vídeo del hojeado). Recomendación: empezar por (1) con (2) como opción, y después (5).
   - *¿Para quién es la previsualización, para ti o para enseñársela al cliente?* → **Para las dos cosas**: revisarla antes de mandarla al laboratorio y enseñarla al cliente.
   - *¿Cómo le llega al cliente?* → **Hojeador + PDF + vídeo**: se la enseñas en el Mac con el hojeador y además puedes exportar un PDF con los pliegos cortados y un vídeo del álbum pasando páginas.
   - *¿Cómo pasan las páginas?* → **Giro de página**: la hoja gira sobre el lomo, como en un álbum de verdad (en el hojeador y en el vídeo).
   - *¿Qué se ve alrededor del álbum?* → **Fondo liso con sombra**: fondo neutro, sombra debajo del álbum y sombra suave en el lomo.
   - *¿Vista a tamaño real?* → **Sí, como botón** en el hojeador; si el pliego no cabe, se mueve arrastrando.
   - *¿Qué se ajusta del vídeo?* → **Tiempo, música y formato**: segundos por pliego, canción opcional (como en el Slideshow), 1080p o 4K, horizontal o cuadrado.
   - *¿Dónde se guardan el PDF y el vídeo?* → **En la carpeta del álbum** (`Álbum/<nombre>/`), como «<nombre> - Prueba.pdf» y «<nombre> - Prueba.mp4»; el anterior va a la Papelera.
   - *¿El hojeador enseña también el corte y los avisos?* → **Sí, con un interruptor**: limpio por defecto (para el cliente); con «Ver avisos», el sangrado que se corta, la zona segura y las marcas de los avisos de la revisión.
3. **Fuentes analizadas** — `docs/documentacion.md` (sección Álbum), `AlbumSpec.swift` (medidas, sangrado, lomo, portada, ppp), `AlbumReview.swift` (revisión antes de exportar), `AlbumExport.swift`.
4. **Decisiones**
   - Plan aprobado («dale») en tres fases, parando al final de cada una: (1) motor en `CaobaCore`; (2) hojeador en la app con tamaño real y «Ver avisos»; (3) exportar el PDF y el vídeo desde el hojeador.
   - El álbum se modela como **hojas con dos caras** que giran sobre el lomo, y no como una lista de pliegos: el giro de página necesita saber qué hay detrás de cada página (la izquierda del pliego siguiente).
   - Sin portada, **tapa lisa** (gris pardo, que se distingue del fondo oscuro y del claro), 5 mm mayor que las páginas. Al confirmar la petición se dijo que sin portada la tapa saldría lisa; el color se eligió tras ver la primera prueba (el gris oscuro se confundía con el fondo).
   - Las caras se sacan de `AlbumExport.render` y se cortan: lo que se ve es exactamente lo que va al laboratorio, sin sangrado.
   - El giro se dibuja con una transformación de perspectiva (la hoja se estrecha y su borde de fuera crece) más oscurecido y sombra; no se curva la hoja.
   - El PDF guarda cada página como JPEG (unos 7,5 MB con los 11 pliegos de Sam); el vídeo usa el mismo codificador y bitrate que el Slideshow y `AudioMuxer` para la canción.
   - Fase 1 comprobada con el álbum de Sam (sin portada, 11 hojas): fotogramas quietos y a medio giro, PDF de 12 páginas y vídeo de 31,2 s.
   - Fase 2 («sigue»): el hojeador va en una **ventana propia** (no en una hoja), para poder ponerlo a pantalla completa delante del cliente. En pantalla, el giro se hace con `rotation3DEffect` animado (fluido), con la misma geometría que el motor; el PDF y el vídeo usan el dibujo del motor.
   - Las caras se preparan a 160 ppp y solo las de alrededor: a pantalla completa y a tamaño real se ve nítido sin llenar la memoria.
   - En «Ver avisos» el sangrado solo se enseña por fuera (arriba, abajo y el borde exterior): en un pliego abierto, junto al lomo no hay corte. Se vio en la primera captura, donde el sangrado de una página pisaba la otra.
   - La perspectiva del giro en pantalla se suavizó (de 0,35 a 0,12) tras la primera captura: el borde de fuera crecía demasiado.
   - Fase 2 comprobada con capturas del álbum de Sam (pliego 3 abierto, con avisos, a medio giro en los dos sentidos y a tamaño real); `.caoba`, álbum y su carpeta sin cambios, preferencias restauradas.
   - Fase 3 («sigue»): «Exportar prueba» es un menú del hojeador (PDF directo; Vídeo… con su hoja de ajustes). El avance va **en la barra del hojeador** y no en la hoja de progreso de siempre (`JobRunner`), porque esa sale en la ventana principal, que queda detrás del hojeador.
   - Los ajustes del vídeo se recuerdan entre exportaciones (y la canción, si sigue existiendo).
   - Comprobada con un enganche que manda la prueba a una carpeta temporal (`album.preview.exportTo`), para no escribir en la carpeta del álbum de Sam: PDF de 8 MB y vídeo 1080p de 25,2 s (12 posiciones de 1 s y 11 giros de 1,2 s), con el aviso de guardado en la barra. `.caoba`, álbum y su carpeta sin cambios, preferencias restauradas.
5. **Alternativas descartadas**
   - *Hoja curvada (como iBooks)*: mucho más trabajo (malla deformada) para un álbum de hojas rígidas (layflat), que gira casi plano.
   - *Usar el vídeo del Slideshow (VideoWriter) con los pliegos como fotos*: sus transiciones no saben girar una hoja sobre el lomo; se reutiliza solo el codificador y el audio.
   - *PDF con las imágenes sin comprimir*: ocuparía cientos de MB.
   - *Maqueta en 3D y prueba de color ICC*: fuera de esta petición.
   - *Avance de la exportación en la hoja de progreso común (`JobRunner`)*: sale en la ventana principal, tapada por el hojeador.
6. **Pendiente de comprobar**
   - A mano: el vídeo con canción, en 4K y cuadrado; cancelar a medias; que el anterior vaya a la Papelera al volver a exportar.
   - A mano: la animación del giro, el teclado, pulsar en cada mitad, pantalla completa, arrastrar en «Tamaño real» y que el tamaño real coincida con una regla.

## 2026-12-11 — Previsualización del álbum con el ángulo más bajo

1. **La petición tal como se ha entendido** — confirmada («si»).
   - El álbum del hojeador deja de ser una lámina plana vista desde arriba: tiene **grosor** y se puede mirar **con el ángulo más bajo**.
   - **Ángulo**: un deslizador en la barra del hojeador, de cenital (como ahora) a bastante inclinado. Se recuerda para la próxima vez.
   - **Grosor**: el canto del bloque de páginas (blanco; más hojas a un lado o al otro según dónde esté abierto), el canto de las tapas y, en el lomo, la curva de la tapa al doblarse. Sale de dos medidas nuevas del tipo de álbum (Ajustes › Álbumes y ajustes de cada álbum): grueso de cada hoja (1,5 mm por defecto) y de cada tapa (3 mm), y del número de pliegos.
   - **Cerrado** (portada y contraportada) el álbum gira unos grados hacia un lado para que se vea el lomo; al abrirse vuelve de frente, poco a poco.
   - El giro de página, «Tamaño real» y «Ver avisos» siguen funcionando con el ángulo que haya.
   - El **PDF y el vídeo** de prueba salen con el mismo ángulo y el mismo grosor que el hojeador.
2. **Preguntas y respuestas**
   - Petición: «¿y si quisiéramos que la previsualización no se viera tan cenital? Que se pudiera bajar un poco el ángulo para ver el borde del lomo del álbum».
   - Se explicó que, además de inclinar, hace falta darle grosor (canto del bloque de páginas, canto de las tapas y la curva del lomo); si no, solo se vería una lámina en perspectiva.
   - *¿Cómo se elige el ángulo?* → **Deslizador** «Ángulo» en la barra del hojeador, de cenital (como ahora) a bastante inclinado; se recuerda.
   - *¿También en el PDF y el vídeo?* → **Sí, el mismo**: salen con el ángulo del hojeador (cenital si se deja arriba).
   - *¿De dónde sale el grosor?* → **Del tipo de álbum**: dos medidas nuevas en Ajustes › Álbumes, grueso de cada hoja (1,5 mm por defecto, layflat) y de cada tapa (3 mm); el grosor total sale del número de pliegos.
   - *Cerrado, el lomo queda a un lado: ¿cómo se ve?* → **Girarlo un poco**: cerrado (portada y contraportada) gira unos grados hacia un lado para que se vea el lomo; al abrirse vuelve de frente.
3. **Fuentes analizadas** — `AlbumBookViewer.swift` (hojeador, `AlbumBookStage`), `AlbumBookRenderer.swift` (dibujo del PDF y el vídeo, `AlbumBookGeometry`), `AlbumBook.swift` (hojas y tapas).
4. **Decisiones**
   - Plan aprobado («dale»), incluido lo de «Tamaño real».
   - El álbum pasa a dibujarse en **3D con SceneKit** (`AlbumBookScene`), y el hojeador, el PDF y el vídeo salen de la misma escena. Se retira el dibujo 2D de la fase 1 (`AlbumBookRenderer`, `AlbumBookGeometry` y el escenario 2D del hojeador) para no tener dos motores; cenital se ve casi igual que antes (cámara con ángulo de visión estrecho).
   - Cada hoja es una placa con su grueso; la pose de cada hoja (ángulo y altura) es una función pura de `AlbumBook` (`poses`), probada aparte.
   - **«Tamaño real» se mira cenital** (el deslizador se desactiva): con perspectiva no hay un tamaño que se pueda medir con una regla. Se avisó en el plan y se aprobó.
   - Cerrado, el giro hacia un lado depende de la inclinación (cenital, ninguno), para que la vista desde encima siga como antes.
   - En el dorso de la tapa (mayor que la página), la página va pegada al lomo: centrada, asomaba una franja de foto por el borde de fuera (se vio en la primera prueba).
   - El lomo abierto es un medio cilindro aplanado bajo el pliegue: sin aplanar parecía un bulto.
   - «Ver avisos» sigue: el sangrado como planos con la imagen encima de cada página y el corte, la zona segura y las marcas llevados a la página inclinada (`canvasPoint`).
   - Los gruesos son opcionales en `AlbumSpec` (los álbumes guardados se leen con 1,5 y 3 mm) y se ajustan en la ficha del tipo («Grosor»).
   - Comprobado con el álbum de Sam: escena a 0°, 35° y 55°, cerrado, a medio giro y con avisos (fotogramas del motor y capturas del hojeador). `.caoba`, álbum y su carpeta sin cambios, preferencias restauradas (se borró la clave nueva `album.preview.angle` que dejaron las capturas).
5. **Alternativas descartadas**
   - *Inclinar con trucos 2D* (perspectiva sobre el dibujo plano y cantos pintados): frágil con la hoja girando y el grosor cambiando entre las dos pilas.
   - *RealityKit*: dibujar fuera de pantalla para el PDF y el vídeo es más complicado que con `SCNRenderer`.
   - *Arrastrar para girar la cámara*: se eligió el deslizador (y choca con arrastrar en «Tamaño real»).
   - *Tamaño real con perspectiva*: no se puede medir; se mira cenital.
   - *Mantener el dibujo 2D para cenital y 3D para inclinado*: dos motores que mantener y que no se verían igual.
6. **Pendiente de comprobar**
   - A mano: mover el deslizador y pasar páginas inclinado (que la animación vaya fluida), el giro al abrir y cerrar, el lomo con una portada de verdad (la franja del lomo), los gruesos desde Ajustes y el PDF y el vídeo inclinados.

## 2026-12-11 — Las dos páginas del pliego a la misma altura

*Arreglo claro, hecho directamente.*

1. **La petición tal como se ha entendido** — Con el hojeador inclinado se ve un escalón en el lomo: la pila de la derecha (más hojas) queda más alta que la de la izquierda. Aunque se aplique un ángulo, las dos páginas del pliego tienen que quedar a la misma altura para que no se vea ese corte.
2. **Preguntas y respuestas** — Ninguna: venía con una captura que marcaba el escalón.
3. **Fuentes analizadas** — `AlbumBook.swift` (`poses`), `AlbumBookScene.swift` (`update`, `canvasPoint`, `showBleed`).
4. **Decisiones**
   - La pila más baja se estira hasta la altura de la alta: sus hojas se ven algo más gruesas, que se nota mucho menos que el escalón. `Pose` lleva un `scale` que se aplica al grueso (eje z de la hoja).
   - Mientras gira una hoja, la altura común pasa suave de la de una posición a la de la siguiente, para que no salte al terminar el giro.
   - Las marcas de «Ver avisos» y el sangrado usan la altura nueva (`faceHeight`).
   - Comprobado con un test (las dos caras a la misma altura en cada pliego y sin saltos al acabar el giro) y con una captura del pliego 2 de Sam a 55°. `.caoba` y álbum con el mismo contenido; preferencias restauradas.
5. **Alternativas descartadas**
   - *Subir la pila baja entera*: la tapa de ese lado quedaría flotando sobre la mesa.
   - *Separar las hojas de la pila baja*: se verían huecos entre ellas en el canto.
   - *Altura fija (la mitad del grosor) en todas las posiciones*: al principio y al final la tapa sola tendría que estirarse muchísimo.
6. **Pendiente de comprobar** — Que el estirado no se note raro al pasar hojas inclinado, sobre todo en los primeros y últimos pliegos (donde un lado tiene muy pocas hojas).

## 2026-12-11 — Ocultar portada y contraportada en la previsualización

1. **La petición tal como se ha entendido** — confirmada («dale»).
   - En la barra del hojeador, en el hueco a la izquierda de «Ver avisos», una casilla «Portada y contraportada», activada por defecto.
   - Desactivada, desaparecen las vistas con el álbum cerrado (portada y contraportada): se empieza en el pliego 1 abierto y se acaba en el último, y las flechas, el teclado y el título («Pliego 1 de N») solo recorren el interior.
   - Las tapas siguen debajo de las páginas, como un álbum abierto de verdad.
   - Al cambiarla se queda en el pliego que se estaba viendo; si se estaba en la portada o la contraportada, pasa al primer o al último pliego.
   - El PDF y el vídeo de prueba lo tienen en cuenta: sin las páginas de portada y contraportada, y el vídeo empieza abierto en el pliego 1 y acaba en el último.
   - Se recuerda para todos los álbumes, como el ángulo.
2. **Preguntas y respuestas**
   - Petición: «una check para activar/desactivar portada y contraportada; de modo que pueda tener solo la vista del interior de los pliegos (se tiene en cuenta al exportar)». La captura marca el hueco libre de la barra del hojeador, a la izquierda de «Ver avisos».
   - *Desactivada, ¿qué pasa con las tapas físicas?* (empieza en el pliego 1 y acaba en el último, sin las vistas del álbum cerrado) → **Siguen debajo**: las páginas siguen apoyadas sobre las tapas, como un álbum abierto; solo desaparecen las vistas con el álbum cerrado.
   - *¿Recuerda cómo la dejaste?* → **Sí, para todos los álbumes**, como el ángulo.
3. **Fuentes analizadas** — `AlbumBook.swift` (posiciones del hojeado), `AlbumBookExport.swift` (PDF, vídeo y su línea de tiempo), `AlbumBookViewer.swift` (modelo y barra del hojeador).
4. **Decisiones**
   - Plan aprobado («dale»).
   - Las posiciones que se recorren salen de un solo sitio, `AlbumBook.positions(covers:)`, que usan el hojeador, el PDF y el vídeo: así los tres no pueden ir cada uno por su lado.
   - La casilla va donde marcaba la captura, a la izquierda de «Ver avisos» (si hay una exportación en marcha, su estado va delante). Casilla y no botón, porque se pidió «una check».
   - Al cambiarla se mueve sin animación al pliego más cercano del recorrido; si se cambia mientras gira una hoja, al acabar el giro se coloca en el recorrido.
   - Las tapas siguen dibujadas debajo de las páginas: solo cambia qué posiciones se recorren.
   - Comprobado con Sam sin tapas: el pliego 1 con la flecha de volver desactivada, el pliego 10 con la de avanzar desactivada, un PDF de 10 páginas y un vídeo de 20,8 s (10 pliegos de 1 s y 9 giros de 1,2 s; con tapas eran 25,2 s). Exportados a la carpeta temporal.
5. **Alternativas descartadas**
   - *Quitar también las tapas físicas*: se prefirió que siguieran debajo, como un álbum abierto de verdad.
   - *Guardarlo por álbum* o *no recordarlo*: se eligió recordarlo para todos, como el ángulo.
   - *Un ajuste aparte en el diálogo del vídeo*: la casilla del hojeador vale para todo, y así lo que se ve es lo que se exporta.
6. **Pendiente de comprobar**
   - A mano: activar y desactivar la casilla en la portada, la contraportada y a mitad de giro; las teclas y los clics en los extremos del recorrido.

## 2026-12-11 — Fundido de la música en el vídeo de prueba del álbum

1. **La petición tal como se ha entendido** — confirmada («si»).
   - En el vídeo de prueba del álbum («Exportar prueba › Vídeo…» del hojeador), cuando lleva música, esta entra siempre con un fundido de 2 s y sale con uno de 3 s, sin tener que tocar nada.
   - La salida va donde acabe lo que suena: al final del vídeo si la canción dura más, o al final de la canción si dura menos (el resto del vídeo, en silencio).
   - En vídeos o canciones muy cortos cada fundido se acorta para no pasar de una cuarta parte de lo que suena.
   - Sin música, nada cambia. Solo afecta al vídeo de prueba del álbum (el Slideshow tiene sus propios ajustes de música).
2. **Preguntas y respuestas**
   - Petición: «cuando se añade música al álbum, que automáticamente haga fade in y fade out al inicio y al final, para que no queden cortes muy bruscos al empezar y finalizar el vídeo».
   - Situación actual (mirado en `AlbumBookExport.writeVideo`): la canción entra de golpe; solo se baja al final (hasta 3 s) si dura más que el vídeo. Si dura menos, se corta donde acabe.
   - *¿Cuánto duran los fundidos?* → **Fijos: 2 s de entrada y 3 s de salida**; en vídeos muy cortos se acortan para no pasar de una cuarta parte cada uno.
   - *Si la canción dura menos que el vídeo* (ahora se corta de golpe) → **Fundido al acabar**: baja en sus últimos 3 s y el resto del vídeo queda en silencio.
3. **Fuentes analizadas** — `AlbumBookExport.writeVideo` (cómo se montaba la canción), `AudioMuxer` (ya sabía hacer fundidos de entrada y salida con `AudioSegment`).
4. **Decisiones**
   - Plan aprobado («dale»).
   - El cálculo va en una función aparte y probada, `AlbumBookExport.musicSegment(song:songLength:videoLength:)`; los fundidos los hace el `AudioMuxer` de siempre.
   - Fundidos fijos (2 s y 3 s), sin ajustes nuevos en el diálogo del vídeo.
   - Gancho de prueba nuevo `album.preview.music=<fichero>` para exportar el vídeo con canción sin abrir el diálogo.
   - Comprobado con Sam y «the-loft» (vídeo de 25,2 s): comparando el volumen con la canción original en los mismos instantes, sube en línea recta en los 2 primeros segundos (3 % al empezar, 27 % a 0,5 s, 52 % a 1 s, 77 % a 1,5 s, entero a 2 s) y baja en los 3 últimos (98 % a 22,2 s, 65 % a 23,2 s, 31 % a 24,2 s, 2 % a 25,1 s). Exportado a la carpeta temporal; `.caoba` y álbum sin cambios en su contenido; preferencias restauradas.
5. **Alternativas descartadas**
   - *Duración ajustable en el diálogo*: se prefirió fija, sin más opciones.
   - *Repetir la canción si es más corta*: se prefirió que baje al acabar y el resto quede en silencio.
6. **Pendiente de comprobar**
   - Escucharlo: que 2 s y 3 s suenen bien con otras canciones (sobre todo las que empiezan fuerte).

## 2026-12-11 — Buscar actualizaciones al pulsar la versión

1. **La petición tal como se ha entendido** — confirmada («si»).
   - La versión del pie de la barra lateral («v3.51.0») se puede pulsar; al pasar el ratón lo indica con su ayuda («Buscar actualizaciones»).
   - Al pulsarla busca en GitHub igual que al arrancar. Si hay una versión más nueva, sale la banda de «Actualizar ahora» (aunque se hubiera cerrado con la ×).
   - Mientras busca, una rueda pequeña junto a la versión, y no se puede volver a pulsar hasta que acabe.
   - Si no hay nada nuevo, junto a la versión sale unos segundos «Estás al día»; si falla la red, «No se pudo comprobar».
2. **Preguntas y respuestas**
   - Petición: «al pulsar la versión de la barra lateral, volver a buscar si hay actualizaciones como cuando se entra a la app». La captura marca el «v3.51.0» del pie de la barra lateral.
   - Situación actual (mirado en `AppModel.checkForUpdates` y `WindowRoot`): al arrancar se pregunta a GitHub por la última release y, si es más nueva, sale la banda de «Actualizar ahora». Si no hay nada nuevo o falla la red, no se dice nada.
   - *¿Y si al pulsarla no hay versión nueva?* → **Aviso en la versión**: mientras busca, una rueda junto a la versión; después, unos segundos, «Estás al día» o «No se pudo comprobar».
3. **Fuentes analizadas** — `AppModel.checkForUpdates` (la búsqueda al arrancar), `VersionCheck` (en `AppState.swift`: pregunta a la API de GitHub), `ContentView.sidebarFooter` (el pie con la versión).
4. **Decisiones**
   - Plan aprobado («dale»).
   - Se reutiliza `VersionCheck.fetchLatest()`: si no devuelve nada es que no se pudo preguntar («No se pudo comprobar»); si devuelve una versión que no es más nueva, «Estás al día». Así se distinguen los dos casos sin tocar la búsqueda del arranque.
   - La versión sigue pareciendo un texto (botón sin borde) y la ayuda dice «Buscar actualizaciones».
   - El aviso se va solo a los 4 s; si se vuelve a pulsar antes, empieza de nuevo.
   - Gancho `update.check=1` para las capturas.
   - Comprobado con capturas: nada más pulsar, la rueda junto a la versión; a los 3 s, «Estás al día» (la 3.51.0 es la última). El caso sin red no se ha podido provocar. Datos de Sam sin cambios y preferencias restauradas.
5. **Alternativas descartadas**
   - *Una alerta*: interrumpe para decir que no hay nada; se prefirió el aviso junto a la versión.
   - *No decir nada si no hay novedad*: al pulsar no se sabría si ha hecho algo.
6. **Pendiente de comprobar**
   - Sin conexión: que salga «No se pudo comprobar».
   - Que el aviso quepa en la barra lateral si se estrecha o en inglés («Couldn't check»).

## 2026-12-11 — Dudas del carrusel: guías, plantillas por número de fotos, más plantillas y dividir un tramo

1. **La petición tal como se ha entendido** — confirmada («sí»).
   - **Más plantillas en el carrusel**: además de sus 30 propias, las del álbum (las plantillas de collage que se parten con cortes rectos, más las rejillas sencillas), estiradas al tamaño del tramo (sus diapositivas juntas). Primero salen las 30 del carrusel y luego las del álbum, ordenadas por lo bien que encajan las fotos del tramo.
   - **Filtros en «Cambiar el tramo»**: dos menús, fotos y diapositivas; por defecto los del tramo que se está cambiando, con la opción «Todas». Solo salen las que caben en las diapositivas libres del carrusel.
   - **Guías arrastrables** en el collage, el carrusel y el collage del Slideshow, como en el álbum: en cualquier composición hecha con cortes rectos se pulsa la línea entre fotos y se arrastra; las casillas de los dos lados crecen o encogen sin bajar de un mínimo. Lo movido se guarda con el collage o el tramo. Las plantillas que no se pueden partir con cortes rectos (con formas, giros, fotos que se pisan o algunas del carrusel) siguen fijas.
   - **Dividir un tramo** de varias diapositivas, desde su menú: se elige dónde cortar entre los cortes posibles («1 + 2», «2 + 1», «1 + 1 + 1»…). Cada foto va al tramo nuevo donde cae su centro, y cada tramo nuevo toma la plantilla que mejor encaja con sus fotos. El número total de diapositivas no cambia.
2. **Preguntas y respuestas**
   - Petición (con capturas del carrusel 3:4, tramo 3 de 5): «en las guías, ¿no se podría pulsar y reajustar como en el álbum?»; «si estoy en un tramo que tiene 3 fotos, ¿tiene sentido que me salgan plantillas con menos o más fotos?»; «¿no debería tener disponibles muchas más plantillas?»; «si un tramo incluye varias diapositivas, ¿no debería poder dividirlo?».
   - Situación actual (mirado en el código):
     - *Guías*: en el álbum la composición es un árbol de cortes (`AlbumGuide`, `AlbumEditing.swift`) y cada corte se arrastra. En el collage y el carrusel la plantilla es una lista de rectángulos sin cortes: no hay guías que mover; lo único a mano es «Tramo libre» (cada foto en un marco suelto).
     - *Plantillas por fotos*: «Cambiar el tramo» enseña todas las plantillas del formato que caben en las diapositivas libres, tengan las fotos que tengan (`templateChoices`); el collage normal sí tiene filtros (fotos, proporción, tipo).
     - *Cuántas*: el carrusel tiene 30 plantillas (`carousel_templates.json`), entre 1 y 5 diapositivas y 1 a 11 fotos (para 3 fotos hay 7); el collage normal tiene 1049.
     - *Dividir*: no existe; un tramo de varias diapositivas solo se puede cambiar de plantilla o quitar.
   - *¿Cuáles se hacen?* → **Las cuatro**: filtrar por fotos, más plantillas, dividir un tramo y guías arrastrables. Con una pregunta añadida: «¿se pueden usar las plantillas que tenemos actualmente para el slideshow/álbum?».
     - Respuesta (mirado en `AlbumTemplates.swift`): sí. El álbum ya pasa 666 de las 1049 plantillas de collage (las rectangulares que se parten con cortes rectos) a **árbol de cortes**, más rejillas sencillas generadas, y las estira a la página o al pliego. Si el carrusel usara esas mismas plantillas convertidas, tendría muchas más (para 3 fotos, decenas en lugar de 7) y, al ser árboles de cortes, las guías se podrían arrastrar como en el álbum con la misma lógica. Las del Slideshow son las mismas plantillas de collage (comparte el módulo).
   - *¿Y las 30 plantillas propias del carrusel?* → **Juntas**: primero las 30 del carrusel y después las del álbum, filtradas por fotos. Las guías se arrastran en las del álbum; las del carrusel que no se puedan partir en cortes rectos se quedan fijas.
   - *¿Guías también en el collage normal y el del Slideshow?* → **En todos**: collage, carrusel y collage del Slideshow, en cualquier plantilla que se pueda partir con cortes rectos.
   - *¿Cómo se divide un tramo?* → **Eligiendo dónde**: «Dividir» ofrece los cortes posibles entre diapositivas (en uno de 3: «1 + 2», «2 + 1», «1 + 1 + 1»). Cada foto va al tramo donde cae su centro, y cada tramo nuevo toma la plantilla que mejor encaja con sus fotos.
   - *¿Qué filtros lleva «Cambiar el tramo»?* → **Fotos y diapositivas**: dos menús como en el collage; por defecto las fotos y las diapositivas del tramo, o «Todas».
3. **Fuentes analizadas** — `CarouselTemplates` y `carousel_templates.json` (30 tramos), `AlbumTemplates` (plantillas de collage pasadas a árbol de cortes y rejillas), `CollagePrintFit` (árbol de una plantilla), `CollageDocument` y `CollageItem`, `CollageEditorPanel` (lienzo, «Cambiar el tramo», opciones), `CollageStrip` (menú del tramo), `SpreadEditorCanvas.guideHandle` del álbum (cómo se arrastran allí las guías).
4. **Decisiones**
   - Plan aprobado («dale»), en tres fases: plantillas y filtros, dividir y guías.
   - Las plantillas del álbum en el carrusel no se guardan en un catálogo: se fabrican al pedirlas y su id dice de cuál salen y cuántas diapositivas ocupan, así no hay miles de entradas fijas y los carruseles guardados las vuelven a encontrar.
   - En «Cambiar el tramo» primero van las 30 propias del carrusel (están pensadas para cruzar diapositivas) y luego las del álbum ordenadas por encaje.
   - Al probarlo salió que la lista de «Cambiar el tramo» no se rehacía al tocar los filtros dentro del popover; se pasó a su propia vista (`CollageTemplatePanel`) que recibe los filtros.
   - «Dividir» reparte por el centro de cada casilla (una foto de fondo que ocupa todo el tramo cae en el trozo donde está su centro) y elige la plantilla de cada trozo con el mismo criterio de encaje.
   - Guías: se reutiliza el árbol de `CollagePrintFit`; lo movido se guarda como casillas (`adjustedCells`) y no como árbol, para que el dibujo, la fila y el carrusel no cambien. Al mover una guía el collage queda «ajustado a mano»: «Mantener las proporciones» ya no lo recoloca (decisión aprobada en el plan); «Volver a la plantilla» lo deshace.
   - Comprobado con capturas sobre una **copia** de la sesión de Sam (los collages reales estaban en uso): «Cambiar el tramo» con 5 fotos y 2 diapositivas solo enseña esas; «Dividir 1 + 1» del tramo 3 deja dos tramos de una diapositiva y el total sigue en 9; las tres guías del tramo 4 y la primera movida un 15 %. Datos reales sin cambios y preferencias restauradas. Tests nuevos de plantillas, filtros, encaje, dividir y guías; pasan todos.
5. **Alternativas descartadas**
   - *Solo las plantillas del álbum*: se pierden los tramos que cruzan diapositivas a propósito.
   - *Guardar el árbol de cortes en el collage*: habría que cambiar el dibujo y el carrusel; guardar las casillas no cambia nada fuera.
   - *Seguir ajustando solo después de mover una guía*: desharía lo movido en cada dibujo.
   - *Dividir siempre en diapositivas sueltas*: se prefirió elegir dónde.
6. **Pendiente de comprobar**
   - A mano: arrastrar guías en el collage normal y en el del Slideshow, deshacer, «Volver a la plantilla», y cómo se ven los filtros y «Dividir» en los menús.
   - Si «Componer», «Aleatorio» y «Añadir tramo» deberían ofrecer también las plantillas del álbum (ahora no).

## 2026-12-11 — Encuadrar en el collage como en el álbum (doble clic y rueda)

1. **La petición tal como se ha entendido** — confirmada («si»).
   - En el collage, el carrusel y el collage del Slideshow se encuadra como en el álbum: **doble clic** en una casilla con foto (o «Encuadrar» en su pastilla) abre el encuadre, con la foto entera en tenue alrededor y la parte que entra nítida. Arrastrar mueve la foto, la **rueda** o el pellizco la amplían, **Intro** o clic fuera guardan y **Esc** sale sin guardar. Un solo paso para deshacer.
   - Fuera del encuadre, arrastrar una casilla (elegida o no) la lleva a otra, como en el álbum; ya no mueve el encuadre.
   - La pastilla de la casilla elegida lleva «Encuadrar», centrar y quitar; desaparecen − 100 % +. En el libre sigue con marco y sombra y delante/detrás, y su «Encuadrar» pasa a ser el mismo encuadre.
   - En las casillas redondas, giradas o en polígono se encuadra sobre su caja recta (que es sobre lo que se recorta al dibujarlas).
2. **Preguntas y respuestas**
   - Petición: «lo del zoom así [botones − 100 % + en la pastilla] en lugar de doble clic como en el álbum para usar el scroll, ¿es por algún motivo especial?». Respuesta: no; es herencia del antiguo editor de foco del Collage (casilla elegida = arrastrar la foto para encuadrar, zoom con botones o pellizcando). Al igualar el aspecto con el álbum se copió la pastilla pero no el modo de encuadre del álbum (doble clic, rueda, Intro guarda, Esc sale; `SpreadEditorCanvas`). El collage libre ya entra a encuadrar con doble clic. El usuario pidió unificarlo («ok»).
   - Situación actual (mirado en `CollageEditorCanvas`): sin elegir, arrastrar una casilla la lleva a otra (intercambio); elegida, arrastrar mueve el encuadre y pellizcar amplía.
   - *¿Qué lleva la pastilla de la casilla elegida?* → **Como el álbum**: «Encuadrar» (lo mismo que el doble clic), centrar y quitar; sin los botones − 100 % +.
3. **Fuentes analizadas** — `AlbumCropOverlay` y `SpreadEditorCanvas` (encuadre del álbum), `CollageEditorCanvas`, `CollageCellToolbar` y `CollageFreeCanvas` (encuadre del collage), `CollageWorkspace.setFocus/setZoom`, `AlbumAutoLayout.visibleRegion` y `CropGeometry.rect(in:ratio:focus:zoom:)` (para ver que el encuadre significa lo mismo en los dos).
4. **Decisiones**
   - Plan aprobado («dale»).
   - Una sola vista de encuadre para los dos módulos (`CellFramingOverlay`), sacada de la del álbum sin cambiar lo que hace; recibe la foto, el encuadre de partida y el zoom máximo.
   - Se guarda al acabar y de una vez (`setFraming`), como en el álbum; `setFocus` y `setZoom` del collage se quitan porque ya nada los usa.
   - El encuadre se cierra solo al cambiar de collage o de casilla.
   - Ganchos `collage.frame` y `album.crop` para capturas.
   - Comprobado con capturas sobre la copia de la sesión de Sam: el encuadre en un tramo del carrusel (foto entera en tenue y la ayuda abajo) y el del álbum, igual que antes. Datos reales sin cambios y preferencias restauradas.
5. **Alternativas descartadas**
   - *Mantener los botones − 100 % + en la pastilla*: el usuario prefirió la pastilla como la del álbum.
   - *Dos vistas de encuadre (una por módulo)*: se separarían con el tiempo, que es justo lo que había pasado.
6. **Pendiente de comprobar**
   - A mano: doble clic, rueda, Intro, Esc y ⌘Z en el collage, el carrusel, el libre y el collage del Slideshow; que arrastrar la casilla elegida la lleve a otra.
   - El editor de collages antiguo de la tira del Slideshow (`CollageSequenceEditor`, si se sigue usando) conserva su encuadre de antes.

## 2026-12-11 — Guías en un tramo centrado con borde

*Arreglo claro, hecho directamente.*

1. **La petición tal como se ha entendido** — En un tramo de 3 fotos (plantilla del álbum en 2 diapositivas) no se podían mover las guías: «¿en este tramo no funciona ajustar las guías por algo?».
2. **Preguntas y respuestas** — Ninguna: el motivo se vio en el código.
3. **Fuentes analizadas** — `CollageGuides`, `CollagePrintFit.tree(of:)`.
4. **Decisiones**
   - Causa: con «Mantener las proporciones», ese tramo queda centrado con blanco a los lados, y las guías solo se sacaban si las casillas llenaban todo el lienzo.
   - Ahora el árbol de cortes se hace sobre la zona que ocupan las fotos (`CollageGuides.photoArea`, `CollagePrintFit.tree(of:in:)`); al mover una guía el borde se queda como estaba.
   - Comprobado con un test (rejilla centrada con borde) y con una captura de ese mismo tramo (copia de la sesión de Sam): salen sus dos guías. Datos reales sin cambios y preferencias restauradas.
5. **Alternativas descartadas**
   - *Sacar las guías de la plantilla sin ajustar*: no coincidirían con lo que se ve.
6. **Pendiente de comprobar** — Al mover una guía en un tramo así, el borde blanco se mantiene (ya no se recoloca solo); si se quiere que vuelva a llenar, «Volver a la plantilla».

## 2026-12-26 — Álbum: fusionar casillas que comparten el lado entero

1. **La petición tal como se ha entendido** — confirmada por el usuario («si»); plan aprobado («si»).
   - En el editor del álbum, «Fusionar con la de la izquierda / derecha / arriba / abajo» también funciona cuando la vecina está en otra rama del árbol (por ejemplo, en otra columna), siempre que las dos casillas compartan el lado entero.
   - «Lado entero» admite un pequeño descuadre: si los dos extremos del lado común difieren como mucho un 3 % del alto (o del ancho) de la página, primero se iguala el de la vecina con el de la casilla pulsada, que conserva su tamaño, y luego se fusionan. Las casillas de alrededor que compartan ese borde se mueven con él.
   - El resultado tiene que seguir siendo una rejilla de cortes rectos de lado a lado, para que sigan funcionando las guías y «Mover columna/fila». Si no lo es (el «molinillo»), la opción sale desactivada.
   - La foto que se queda, la desplazada y el candado funcionan igual que ahora; se deshace con ⌘Z.
   - Fuera de alcance: fusionar entre las dos páginas de un pliego con páginas separadas, porque son bloques distintos; los pliegos libres; el collage, que no tiene «Fusionar».
2. **Preguntas y respuestas**
   - Motivo de partida: en un pliego con la página derecha en dos columnas (vacía arriba y foto abajo en cada una), «Fusionar con la de la izquierda» salía desactivado aunque las dos casillas vacías se tocaban de arriba abajo. Pasa porque hoy solo se fusiona con la vecina del mismo corte del árbol. El usuario pide que se pueda fusionar siempre que compartan el lado entero.
   - P1: ¿«Lado entero» exacto, o también cuando casi coinciden (p. ej. tras mover una guía) y entonces se alinean solas? — **Casi (se alinean)**: si los bordes están muy cerca, se igualan y se fusionan.
   - P2: Si al fusionar el reparto resultante no se puede expresar con cortes rectos de lado a lado (el «molinillo»: cuatro casillas alrededor de una central), ¿qué se hace? — **No dejar fusionar**: en ese caso la opción sale desactivada.
   - P3: Cuando casi coinciden, ¿qué borde se mueve para igualarlos? — **El de la vecina**: la casilla pulsada conserva su tamaño.
3. **Fuentes analizadas** — `AlbumNode.merging` y `AlbumSpreadLayout.merging` (`AlbumEditing.swift`), `AlbumWorkspace.canMerge`, menú de casilla de `AlbumView`, `CollagePrintFit.tree(of:in:)` (rehace un árbol de cortes a partir de rectángulos).
4. **Decisiones**
   - Primero se intenta la fusión de siempre (vecina del mismo corte); si no, la nueva entre ramas (`mergingAcross`). Así nada de lo que ya funcionaba cambia.
   - El árbol se rehace a partir de las posiciones con `AlbumNode.guillotine`, que es el antiguo `CollagePrintFit.split` movido al álbum; el collage lo sigue usando igual. Motivo: no duplicar ese código.
   - Las cuentas se hacen en mm con la separación real (`AlbumSpreadLayout.merging` recibe el `spec`), y las partes de cada corte se sacan de lo que mide cada trozo (`refitted`). Motivo: con las cuentas «sin separación», al rehacer la rejilla de tu pliego 10 la foto grande se movía 2 mm.
   - Al igualar se mueve el corte que hace de borde de la vecina, en dos pasadas (por si los dos bordes están en cortes de distinta hondura). No se fusiona si alguna casilla que cambia baja de 15 mm (el mínimo de las guías) o de lo que ya medía. Las dos cosas las sacó el `revisor`.
   - Nivel: con revisión. Una vuelta del `revisor` (rechazo leve por la casilla mínima), corregido y comprobado por la sesión principal.
   - El `auditor` pidió corregir antes del commit, y el usuario dijo que se arreglara («si»):
     - Un corte casi alineado en otra zona (a 1 mm) apagaba la fusión, porque `guillotine` se rendía sin probar el otro sentido. Ahora, si en un sentido no sale, prueba el otro. En el collage esto solo puede dar guías donde antes no había.
     - `guillotine` empieza por el sentido de la raíz que ya tenía el bloque, para que el orden de las casillas y lo que agrupa «Mover columna / fila» cambien lo menos posible.
     - El `auditor` no se repitió: eran fallos no graves, y los comprobó la sesión principal con dos tests nuevos.
5. **Alternativas descartadas**
   - *Reorganizar el árbol solo en la zona afectada* («columnas de filas» a «filas de columnas»): más casos raros a mano; rehacerlo a partir de las posiciones cubre todos.
   - *Pasar el pliego a libre en el caso del molinillo*: el usuario prefirió no dejar fusionar.
   - *Igualar al punto medio*: el usuario prefirió que la casilla pulsada no cambie.
6. **Pendiente de comprobar**
   - La prueba con el pliego 10 real se hizo con un test sobre una copia del álbum (después de igualar el corte como en la captura), no con una captura del menú en la app. En el fichero actual la vacía de la derecha mide 87 mm frente a 123 (un 14 %), así que ahí la opción sigue apagada hasta que se iguale.
   - Tras una fusión entre ramas el árbol queda rehecho (empezando por el sentido que ya tenía): en casos raros, el orden de las casillas o lo que agrupa «Mover columna / fila» puede cambiar.

## 2026-12-27 — Álbum: al quitar una foto de un pliego de 7, se reorganiza y deja márgenes

1. **La petición tal como se ha entendido** — confirmada por el usuario («si»); plan aprobado («dale»).
   - En el editor del álbum, al sacar una foto con la tecla Borrar en un pliego con «Mantener las proporciones», solo se vacía su casilla, igual que con la opción apagada. El pliego ya no se reajusta solo, así que ni se reorganiza ni aparece blanco alrededor.
   - Si se quiere reajustar, se hace a mano con «Ajustar a las fotos».
   - No cambia: «Quitar casilla» (ya no reajustaba), «Quitar del álbum» del menú (ya no reajustaba), «Otra composición» (sigue ajustando sola, con la rejilla nueva) ni el resto de «Mantener las proporciones».
2. **Preguntas y respuestas**
   - Lo que cuenta el usuario: en un pliego de siete fotos que ocupaba el pliego completo, al quitar una foto se reorganizaba la distribución y quedaban márgenes a los lados. Ahora no lo puede reproducir.
   - P1: ¿Estaba activo «Reparto automático»? — **No, a mano.**
   - P2 (sustituida tras mirar el álbum): en el álbum de Sam, «Mantener las proporciones» está apagado y ningún pliego lo cambia. A mano y así, sacar una foto solo vacía su casilla, sin reorganizar. Lo que sí rehace el pliego es el número de fotos («−» / «+», `AlbumAutoLayout.composed`, cuyas candidatas incluyen versiones centradas con blanco) o «Quitar casilla».
   - P3: ¿Cómo se quitó la foto? — **Con «Quitar casilla» o con la tecla Borrar.**
     - Borrar con una casilla con foto llama a `removePhoto(inCell:)`: saca la foto y, si «Mantener las proporciones» está encendido, rehace esa parte con «Ajustar a las fotos» (`fitToPhotos`). Si la rejilla no llena sin deformar las fotos más de la cuenta y «Estirar» está apagado, queda centrada con blanco alrededor. Pulsar Borrar otra vez, ya con la casilla vacía, la quita.
     - «Quitar casilla» (`AlbumNode.removing`) reparte el sitio entre las vecinas y no cambia la zona del bloque: por sí sola no deja blanco.
     - Pista: el pliego 10 de Sam tiene «Estirar» encendido (`stretch: ["full"]`), y eso solo sirve con «Mantener las proporciones».
   - P4: ¿Tenía ese pliego (o el álbum) «Mantener las proporciones» encendido? — **Sí, encendido.** Por tanto la causa es `removePhoto` → `fitToPhotos` con «Estirar» apagado: es el comportamiento previsto hoy, no un fallo de cálculo.
   - P5: ¿Qué debe pasar al sacar una foto con Borrar en un pliego con «Mantener las proporciones»? — **No reajustar**: solo se vacía la casilla; si se quiere, «Ajustar a las fotos» a mano.
3. **Fuentes analizadas**
   - `AlbumWorkspace.toggle` y `removePhoto(inCell:inSpread:)`.
   - `AlbumAutoLayout.candidates`: entre las candidatas hay versiones «a su proporción natural, centrada con blanco alrededor».
   - `AlbumPrintRatios.natural` y «Estirar» (`setStretch`): con «Mantener las proporciones», si la rejilla no llena, queda con blanco alrededor.
4. **Decisiones**
   - `AlbumWorkspace.removePhoto(inCell:inSpread:)` (tecla Borrar) ya solo saca la foto, igual que «Quitar del álbum». Se quita el `fitToPhotos` que hacía con «Mantener las proporciones».
   - Nivel: directo. Se quitan unas líneas en un solo sitio.
5. **Alternativas descartadas**
   - *Reajustar pero seguir llenando si el pliego llenaba* (como «Estirar» solo en ese caso): seguiría reorganizando las casillas, que también era parte de la queja.
   - *Dejarlo como estaba y arreglarlo con «Estirar»*: el usuario prefirió que no se reajuste.
6. **Pendiente de comprobar**
   - No se ha hecho la captura en la copia de la sesión de Sam: los scripts de captura del scratchpad ya no estaban. Ahora Borrar hace lo mismo que «Quitar del álbum», que no reajusta. Lo prueba el usuario: en un pliego con «Mantener las proporciones», Borrar sobre una foto deja la casilla vacía, sin blanco y sin reorganizar.
