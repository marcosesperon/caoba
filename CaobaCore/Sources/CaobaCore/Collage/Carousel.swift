import Foundation
import CoreGraphics

/// Formato de cada diapositiva de un carrusel de Instagram (1080 px de ancho).
public enum CarouselFormat: String, Sendable, Codable, CaseIterable, Identifiable {
    case portrait4x5 = "4x5"
    case square = "1x1"
    case portrait3x4 = "3x4"

    public var id: String { rawValue }

    /// Proporción de una diapositiva (ancho : alto).
    public var aspect: (width: Int, height: Int) {
        switch self {
        case .portrait4x5: return (4, 5)
        case .square: return (1, 1)
        case .portrait3x4: return (3, 4)
        }
    }

    /// Tamaño en píxeles de una diapositiva.
    public var slideSize: PixelSize {
        PixelSize(width: Carousel.slideWidth, height: Carousel.slideWidth * aspect.height / aspect.width)
    }

    public var label: String { "\(aspect.width):\(aspect.height)" }
}

/// Tramo de carrusel tal como va en `carousel_templates.json`: cuántas diapositivas
/// ocupa y sus celdas, en coordenadas 0-1 sobre el tramo entero (vale para cualquier formato).
struct CarouselSegmentDefinition: Decodable {
    var id: String
    var name: String
    var slides: Int
    var cells: [CollageCell]
}

/// Catálogo de tramos de carrusel. Va aparte de las plantillas de collage para no
/// mezclarlos en los selectores; cada tramo se ofrece en los tres formatos.
public enum CarouselTemplates {
    static let definitions: [CarouselSegmentDefinition] = {
        guard let url = Bundle.module.url(forResource: "carousel_templates", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([CarouselSegmentDefinition].self, from: data) else { return [] }
        return list
    }()

    /// Todos los tramos en todos los formatos.
    public static let all: [CollageTemplate] = CarouselFormat.allCases.flatMap { format in
        definitions.map { make($0, format: format) }
    }

    /// Tramos de un formato.
    public static func templates(for format: CarouselFormat) -> [CollageTemplate] {
        all.filter { $0.id.hasPrefix(prefix(format)) }
    }

    public static func template(id: String) -> CollageTemplate? {
        all.first { $0.id == id } ?? albumTemplate(id: id)
    }

    /// Identificador de un tramo en un formato: «carousel_4x5_bg_span_2_card».
    public static func id(base: String, format: CarouselFormat) -> String { prefix(format) + base }

    /// El tramo sin formato («bg_span_2_card»), para guardar qué tramos se eligieron.
    public static func baseID(of template: CollageTemplate) -> String {
        CarouselFormat.allCases.reduce(template.id) { id, f in id.hasPrefix(prefix(f)) ? String(id.dropFirst(prefix(f).count)) : id }
    }

    /// Formato de un tramo.
    public static func format(of template: CollageTemplate) -> CarouselFormat? {
        CarouselFormat.allCases.first { template.id.hasPrefix(prefix($0)) }
    }

    static func prefix(_ format: CarouselFormat) -> String { "carousel_\(format.rawValue)_" }

    private static func make(_ d: CarouselSegmentDefinition, format: CarouselFormat) -> CollageTemplate {
        let a = format.aspect
        return CollageTemplate(id: id(base: d.id, format: format), name: d.name, photos: d.cells.count,
                               aspect: [a.width * d.slides, a.height], overlap: false, cells: d.cells, slides: d.slides)
    }
}

// MARK: - Plantillas del álbum como tramos

/// Las plantillas del álbum (las de collage que se parten con cortes rectos y las rejillas
/// sencillas) puestas como tramos de carrusel: cada una, estirada a 1, 2… 5 diapositivas. No se
/// guardan en ningún sitio: se fabrican al pedirlas y su id dice de cuál salen
/// («carousel_3x4_album2_grid-columns-1 + 2» = la rejilla «1 + 2» en un tramo de 2 diapositivas).
extension CarouselTemplates {
    /// Fotos y diapositivas que se ofrecen con las plantillas del álbum.
    public static let albumPhotoRange = 1...12
    public static let albumSlideRange = 1...5

    /// Los tramos sacados del álbum con esas fotos y diapositivas en un formato.
    public static func albumTemplates(for format: CarouselFormat, photos: Int, slides: Int) -> [CollageTemplate] {
        guard albumPhotoRange.contains(photos), albumSlideRange.contains(slides) else { return [] }
        return AlbumTemplates.all(photos: photos).map { make($0, format: format, slides: slides) }
    }

    /// Todos los tramos que se ofrecen en un formato: los propios del carrusel y los del álbum,
    /// con `photos` y `slides` como filtro (`nil` = todos).
    public static func choices(for format: CarouselFormat, photos: Int?, slides: Int?) -> [CollageTemplate] {
        let own = templates(for: format).filter { t in
            (photos == nil || t.photos == photos) && (slides == nil || (t.slides ?? 1) == slides)
        }
        let photoList = photos.map { [$0] } ?? Array(albumPhotoRange)
        let slideList = slides.map { [$0] } ?? Array(albumSlideRange)
        let fromAlbum = photoList.flatMap { p in slideList.flatMap { albumTemplates(for: format, photos: p, slides: $0) } }
        return own + fromAlbum
    }

    /// Ordena tramos por lo bien que encajan unas fotos (`aspects`, ancho / alto, en el orden de
    /// las casillas; `nil` = casilla vacía), como el álbum: primero los que dejan cada foto en una
    /// casilla de su misma orientación y, a igualdad, los de proporciones más parecidas. Los demás
    /// se quedan en su orden.
    public static func sortedByFit(_ templates: [CollageTemplate], aspects: [Double?]) -> [CollageTemplate] {
        guard aspects.contains(where: { $0 != nil }) else { return templates }
        let scored = templates.enumerated().map { index, template -> (template: CollageTemplate, mismatches: Int, distance: Double, index: Int) in
            var mismatches = 0
            var distance = 0.0
            for (i, cell) in template.cells.enumerated() where i < aspects.count {
                guard let photo = aspects[i], cell.w > 0, cell.h > 0 else { continue }
                let aspect = cell.w * template.aspectRatio / cell.h
                if AlbumAutoLayout.isVertical(photo) && AlbumAutoLayout.isHorizontal(aspect)
                    || AlbumAutoLayout.isHorizontal(photo) && AlbumAutoLayout.isVertical(aspect) { mismatches += 1 }
                distance += abs(log(aspect / max(photo, 0.01)))
            }
            return (template, mismatches, distance, index)
        }
        return scored.sorted {
            if $0.mismatches != $1.mismatches { return $0.mismatches < $1.mismatches }
            if abs($0.distance - $1.distance) > 0.0001 { return $0.distance < $1.distance }
            return $0.index < $1.index
        }.map(\.template)
    }

    /// Si un tramo es de los sacados del álbum.
    public static func isFromAlbum(_ template: CollageTemplate) -> Bool {
        CarouselFormat.allCases.contains { template.id.hasPrefix(prefix($0) + "album") }
    }

    /// Un tramo del álbum por su id, o `nil` si el id no es de esos.
    static func albumTemplate(id: String) -> CollageTemplate? {
        if let cached = albumCache.get(id) { return cached }
        guard let format = CarouselFormat.allCases.first(where: { id.hasPrefix(prefix($0) + "album") }) else { return nil }
        let rest = id.dropFirst((prefix(format) + "album").count)
        guard let underscore = rest.firstIndex(of: "_"), let slides = Int(rest[..<underscore]),
              albumSlideRange.contains(slides) else { return nil }
        let entryID = String(rest[rest.index(after: underscore)...])
        guard let entry = AlbumTemplates.entry(id: entryID) else { return nil }
        return make(entry, format: format, slides: slides)
    }

    private static func make(_ entry: AlbumTemplates.Entry, format: CarouselFormat, slides: Int) -> CollageTemplate {
        let id = prefix(format) + "album\(slides)_" + entry.id
        if let cached = albumCache.get(id) { return cached }
        let a = format.aspect
        // Las casillas, pegadas unas a otras en 0-1 (la separación la pone el dibujo, como en las
        // demás plantillas). Al estirarse al tramo cambian de forma, igual que en el pliego.
        let cells = entry.node.cellRects(in: CGRect(x: 0, y: 0, width: 1, height: 1), gap: 0).map {
            CollageCell(x: $0.rect.minX, y: $0.rect.minY, w: $0.rect.width, h: $0.rect.height)
        }
        let template = CollageTemplate(id: id, name: entry.name, photos: cells.count,
                                       aspect: [a.width * slides, a.height], overlap: false, cells: cells, slides: slides)
        albumCache.set(id, template)
        return template
    }

    /// Los ya fabricados (los lienzos piden la plantilla de cada tramo muchas veces).
    private static let albumCache = TemplateCache()
}

/// Caché sencilla con cerrojo, para poder usarla desde cualquier hilo.
final class TemplateCache: @unchecked Sendable {
    private var storage: [String: CollageTemplate] = [:]
    private let lock = NSLock()

    func get(_ id: String) -> CollageTemplate? {
        lock.lock(); defer { lock.unlock() }
        return storage[id]
    }

    func set(_ id: String, _ template: CollageTemplate) {
        lock.lock(); defer { lock.unlock() }
        storage[id] = template
    }
}

/// Carrusel de Instagram: tramos encadenados que forman una tira ancha, que se dibuja
/// con el motor de collage y se corta en diapositivas exactas.
public enum Carousel {
    public static let slideWidth = 1080
    /// Máximo de diapositivas de un carrusel de Instagram.
    public static let maxSlides = 10

    /// Diapositivas que ocupan unos tramos.
    public static func slideCount(_ rows: [CollageRow]) -> Int {
        rows.reduce(0) { $0 + ($1.template.slides ?? 1) }
    }

    /// Recorta unos tramos para no pasar de `maxSlides` diapositivas.
    public static func limited(_ rows: [CollageRow]) -> [CollageRow] {
        var total = 0
        return rows.prefix { row in
            total += row.template.slides ?? 1
            return total <= maxSlides
        }
    }

    /// Une los tramos en una sola fila: una plantilla de N diapositivas con las celdas de
    /// cada tramo colocadas en su sitio, las fotos en orden y el foco de cada celda.
    public static func combine(_ rows: [CollageRow], format: CarouselFormat) -> CollageRow? {
        let total = slideCount(rows)
        guard total > 0 else { return nil }
        var cells: [CollageCell] = []
        var files: [URL] = []
        var focus: [CGPoint?] = []
        // El zoom y las casillas vacías de cada tramo (en los carruseles con nombre).
        var zooms: [Double] = []
        var empty = Set<Int>()
        var offset = 0
        for row in rows {
            let slides = row.template.slides ?? 1
            let first = cells.count
            zooms += row.template.cells.indices.map { row.zooms.indices.contains($0) ? row.zooms[$0] : 1 }
            empty.formUnion(row.emptyCells.map { $0 + first })
            for cell in row.template.cells {
                var c = cell
                c.x = (Double(offset) + cell.x * Double(slides)) / Double(total)
                c.w = cell.w * Double(slides) / Double(total)
                cells.append(c)
            }
            files += row.files
            focus += row.focusPoints
            offset += slides
        }
        let a = format.aspect
        let template = CollageTemplate(id: "carousel", name: "Carrusel", photos: cells.count,
                                       aspect: [a.width * total, a.height], overlap: false, cells: cells, slides: total)
        var combined = CollageRow(template: template, files: files, focusPoints: focus)
        combined.zooms = zooms
        combined.emptyCells = empty
        return combined
    }

    /// Panorámica completa: N diapositivas de ancho exacto. Ignora el lado mayor y el título
    /// de las opciones (cada diapositiva mide lo que pide Instagram).
    public static func renderPanorama(_ rows: [CollageRow], format: CarouselFormat, options: CollageOptions) throws -> CGImage {
        guard let combined = combine(rows, format: format) else { throw CaobaError.noFiles }
        var opts = options
        let slides = combined.template.slides ?? 1
        opts.longestSide = max(slideWidth * slides, format.slideSize.height)
        opts.title = ""
        return try CollageRenderer.render(combined, options: opts)
    }

    /// Corta la panorámica en diapositivas de `slideWidth` px.
    public static func slices(of panorama: CGImage, slides: Int) -> [CGImage] {
        (0..<slides).compactMap { i in
            panorama.cropping(to: CGRect(x: i * slideWidth, y: 0, width: slideWidth, height: panorama.height))
        }
    }

    /// Escribe el carrusel en una subcarpeta nueva de `outputFolder`: `01.jpg`, `02.jpg`…
    /// (en el orden de subida) y `panoramica.jpg`. Devuelve la subcarpeta.
    public static func generate(_ rows: [CollageRow], format: CarouselFormat, options: CollageOptions, outputFolder: URL,
                                progress: ProgressHandler? = nil) throws -> URL {
        let rows = limited(rows)
        guard !rows.isEmpty else { throw CaobaError.noFiles }
        let slides = slideCount(rows)
        progress?(.step(0, of: slides + 1, phase: .generatingCollage, file: "panoramica.jpg"))
        let panorama = try renderPanorama(rows, format: format, options: options)
        try Task.checkCaobaCancellation()
        let folder = uniqueFolder(in: outputFolder)
        _ = try write(panorama, slides: slides, options: options, to: folder, slideName: { Renamer.pad($0, digits: 2) },
                      panoramaName: "panoramica", progress: progress)
        return folder
    }

    /// Escribe un carrusel con nombre en su carpeta (sin subcarpeta nueva): «Nombre 01.jpg»,
    /// «Nombre 02.jpg»… y «Nombre panorámica.jpg». Devuelve los ficheros escritos.
    public static func generateNamed(_ rows: [CollageRow], format: CarouselFormat, options: CollageOptions, folder: URL,
                                     name: String, panoramaWord: String, progress: ProgressHandler? = nil) throws -> [URL] {
        let rows = limited(rows)
        guard !rows.isEmpty else { throw CaobaError.noFiles }
        let slides = slideCount(rows)
        progress?(.step(0, of: slides + 1, phase: .generatingCollage, file: "\(name) \(panoramaWord).jpg"))
        let panorama = try renderPanorama(rows, format: format, options: options)
        try Task.checkCaobaCancellation()
        return try write(panorama, slides: slides, options: options, to: folder, slideName: { "\(name) \(Renamer.pad($0, digits: 2))" },
                         panoramaName: "\(name) \(panoramaWord)", progress: progress)
    }

    /// Corta la panorámica y escribe cada diapositiva (`slideName` de su número, desde 1) y la panorámica.
    private static func write(_ panorama: CGImage, slides: Int, options: CollageOptions, to folder: URL, slideName: (Int) -> String,
                              panoramaName: String, progress: ProgressHandler?) throws -> [URL] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoding = ImageEncoding(format: .jpeg, quality: options.quality)
        var written: [URL] = []
        for (i, slide) in slices(of: panorama, slides: slides).enumerated() {
            try Task.checkCaobaCancellation()
            let url = folder.appendingPathComponent(slideName(i + 1)).appendingPathExtension("jpg")
            progress?(.step(i + 1, of: slides + 1, phase: .generatingCollage, file: url.lastPathComponent))
            try ImageWriter.write(slide, to: url, encoding: encoding)
            written.append(url)
        }
        let panoramaURL = folder.appendingPathComponent(panoramaName).appendingPathExtension("jpg")
        try ImageWriter.write(panorama, to: panoramaURL, encoding: encoding)
        written.append(panoramaURL)
        progress?(.step(slides + 1, of: slides + 1, phase: .generatingCollage))
        return written
    }

    /// «carrusel», o «carrusel_2», «carrusel_3»… si ya existe.
    static func uniqueFolder(in parent: URL) -> URL {
        var candidate = parent.appendingPathComponent("carrusel", isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent("carrusel_\(n)", isDirectory: true)
            n += 1
        }
        return candidate
    }
}
