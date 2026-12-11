import Foundation
import CoreGraphics

/// Un collage de la fila: su plantilla y, por casilla, su foto, su encuadre y su zoom.
public struct CollageItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var templateID: String
    /// La foto de cada casilla (ruta guardada, ver `AlbumPhotoRef`); `nil` = casilla vacía.
    public var photos: [String?]
    /// Encuadre puesto a mano en cada casilla (0-1 sobre la foto). `nil` = el automático de la foto.
    public var focus: [CGPoint?]
    /// Ampliación de cada casilla sobre el encuadre que llena (1 = sin ampliar).
    public var zoom: [Double]
    /// Con candado, recomponer no lo toca (lo pone y lo quita solo el usuario).
    public var locked: Bool
    /// Con «Mantener las proporciones», llena el 100 % aunque una foto se recorte más («Estirar»).
    public var stretch: Bool
    /// En un carrusel, «Respetar los cortes» de este tramo; `nil` = lo de todo el carrusel.
    public var respectCuts: Bool?
    /// Collage (o tramo) libre: un marco suelto por casilla, en el mismo orden que `photos` (el
    /// orden es también el de apilado: el último, encima). `nil` = va con su plantilla. Ver
    /// `CollageFree.swift`.
    public var free: [CollageFreeFrame]?
    /// Las casillas tal como quedaron al mover las guías a mano (en el orden de la plantilla).
    /// `nil` = las de la plantilla. Con ellas, «Mantener las proporciones» ya no recoloca este
    /// collage: se queda como se dejó hasta cambiar de plantilla o volver a ella.
    public var adjustedCells: [CollageCell]?

    public init(id: UUID = UUID(), templateID: String, photos: [String?], focus: [CGPoint?]? = nil,
                locked: Bool = false, stretch: Bool = false) {
        self.id = id
        self.templateID = templateID
        let count = CollageTemplates.template(id: templateID)?.photos ?? photos.count
        // Siempre tantas casillas como la plantilla: lo que falte, vacío; lo que sobre, fuera.
        self.photos = Array((photos + Array(repeating: nil, count: max(0, count - photos.count))).prefix(count))
        let given = focus ?? []
        self.focus = Array((given + Array(repeating: nil, count: max(0, count - given.count))).prefix(count))
        self.zoom = Array(repeating: 1, count: count)
        self.locked = locked
        self.stretch = stretch
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        templateID = try c.decode(String.self, forKey: .templateID)
        photos = try c.decodeIfPresent([String?].self, forKey: .photos) ?? []
        focus = try c.decodeIfPresent([CGPoint?].self, forKey: .focus) ?? []
        zoom = try c.decodeIfPresent([Double].self, forKey: .zoom) ?? []
        locked = try c.decodeIfPresent(Bool.self, forKey: .locked) ?? false
        stretch = try c.decodeIfPresent(Bool.self, forKey: .stretch) ?? false
        respectCuts = try c.decodeIfPresent(Bool.self, forKey: .respectCuts)
        free = try c.decodeIfPresent([CollageFreeFrame].self, forKey: .free)
        adjustedCells = try c.decodeIfPresent([CollageCell].self, forKey: .adjustedCells)
        // Un fichero tocado a mano no puede dejar las listas descuadradas.
        let count = free?.count ?? photos.count
        if photos.count != count { photos = Array((photos + Array(repeating: nil, count: count)).prefix(count)) }
        if focus.count != count { focus = Array((focus + Array(repeating: nil, count: count)).prefix(count)) }
        if zoom.count != count { zoom = Array((zoom + Array(repeating: 1, count: count)).prefix(count)) }
    }

    /// La plantilla, con las casillas movidas a mano si las hay.
    public var template: CollageTemplate? {
        guard var template = CollageTemplates.template(id: templateID) else { return nil }
        if let adjustedCells, adjustedCells.count == template.cells.count { template.cells = adjustedCells }
        return template
    }

    /// Si se han movido sus guías a mano.
    public var isAdjusted: Bool { adjustedCells != nil }

    /// Fotos que tiene (sin las casillas vacías).
    public var placedPhotos: [String] { photos.compactMap { $0 } }

    /// Pone una foto en una casilla. El encuadre y el zoom de esa casilla vuelven a los de partida.
    public mutating func setPhoto(_ photo: String?, at cell: Int) {
        guard photos.indices.contains(cell) else { return }
        photos[cell] = photo
        focus[cell] = nil
        zoom[cell] = 1
    }
}

/// Una casilla concreta de la fila: el collage (su posición) y la casilla dentro de él.
public struct CollageCellRef: Hashable, Sendable {
    public var item: Int
    public var cell: Int

    public init(item: Int, cell: Int) {
        self.item = item
        self.cell = cell
    }
}

/// Un collage con nombre de la sesión: su lista de fotos (como la del álbum), cómo se compone,
/// los ajustes de salida y la fila de collages, cada casilla con su foto. Se guarda en
/// `Collages/<nombre>/<nombre>.caobacollage`, junto con las imágenes que genera.
///
/// Una foto o está en una casilla o no está en ningún collage: nunca en dos sitios.
public struct CollageDocument: Codable, Sendable, Equatable {
    public static let fileExtension = "caobacollage"
    public static let currentVersion = 1

    public var version: Int
    /// Ajustes de salida (tamaño, separación, fondo, logo, mantener las proporciones…).
    public var settings: CollageSettings
    /// Cómo se compone: reparto (al azar o según el contenido), reordenar, filtros y plantillas.
    public var compose: ComposeSettings
    /// La lista del panel de fotos, en su orden (ver `AlbumDocument.order`).
    public var order: [String]
    /// La lista sigue a la carpeta de JPG de la sesión: las fotos nuevas entran solas.
    public var listFollowsFolder: Bool
    /// De dónde se cargó la lista cuando no sigue a la carpeta.
    public var listOrigin: AlbumListOrigin?
    /// La lista se ve ordenada por fecha de disparo (si no, por nombre).
    public var listSortByDate: Bool
    /// La fila de collages, en orden.
    public var collages: [CollageItem]
    /// Encuadre automático de cada foto (caras o lo más llamativo), por ruta guardada.
    public var autoFocus: [String: CGPoint]
    /// Sujeto y caras de cada foto (para ‹ › y − N +), por ruta guardada. Se calcula con el encuadre.
    public var photoInfo: [String: CollagePhotoInfo]
    /// Si es un carrusel de Instagram, su formato; `nil` en un collage normal. En un carrusel la
    /// fila son tramos (`CarouselTemplates`), van seguidos y no pasan de `Carousel.maxSlides`
    /// diapositivas, y las plantillas marcadas de `compose` son tramos sin formato («pano_2»…).
    public var carouselFormat: CarouselFormat?
    /// En un carrusel, «Respetar los cortes»: al ajustar las proporciones, un eje que está en un
    /// corte entre diapositivas no se mueve. Activa por defecto; cada tramo puede cambiarla.
    public var respectCuts: Bool
    /// «Recomponer al meter fotos»: una foto que entra y no tiene casilla vacía recompone desde el
    /// collage que se ve. Desmarcada (lo normal, como el reparto a mano del álbum), solo entra en una
    /// casilla vacía y no se mueve nada más.
    public var autoRecompose: Bool

    public init(settings: CollageSettings = CollageSettings(), compose: ComposeSettings = ComposeSettings(),
                carouselFormat: CarouselFormat? = nil) {
        version = Self.currentVersion
        self.carouselFormat = carouselFormat
        respectCuts = true
        autoRecompose = false
        self.settings = settings
        self.compose = compose
        order = []
        listFollowsFolder = true
        listOrigin = nil
        listSortByDate = false
        collages = []
        autoFocus = [:]
        photoInfo = [:]
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        settings = try c.decodeIfPresent(CollageSettings.self, forKey: .settings) ?? CollageSettings()
        compose = try c.decodeIfPresent(ComposeSettings.self, forKey: .compose) ?? ComposeSettings()
        order = try c.decodeIfPresent([String].self, forKey: .order) ?? []
        listFollowsFolder = try c.decodeIfPresent(Bool.self, forKey: .listFollowsFolder) ?? true
        listOrigin = try c.decodeIfPresent(AlbumListOrigin.self, forKey: .listOrigin)
        listSortByDate = try c.decodeIfPresent(Bool.self, forKey: .listSortByDate) ?? false
        collages = try c.decodeIfPresent([CollageItem].self, forKey: .collages) ?? []
        autoFocus = try c.decodeIfPresent([String: CGPoint].self, forKey: .autoFocus) ?? [:]
        photoInfo = try c.decodeIfPresent([String: CollagePhotoInfo].self, forKey: .photoInfo) ?? [:]
        carouselFormat = try c.decodeIfPresent(CarouselFormat.self, forKey: .carouselFormat)
        respectCuts = try c.decodeIfPresent(Bool.self, forKey: .respectCuts) ?? true
        autoRecompose = try c.decodeIfPresent(Bool.self, forKey: .autoRecompose) ?? false
    }

    // MARK: - Carrusel

    public var isCarousel: Bool { carouselFormat != nil }

    /// Diapositivas que ocupan los tramos (en un collage normal, cuántos collages hay).
    public var slideCount: Int { collages.reduce(0) { $0 + ($1.template?.slides ?? 1) } }

    /// «Mantener las proporciones» de verdad: en un carrusel no se aplica.
    public var fitGap: Double? {
        guard settings.keepPrintRatios ?? true else { return nil }
        guard let format = carouselFormat else { return settings.fitGap }
        // Para elegir tramos: la separación respecto a un tramo de dos diapositivas (cada tramo se
        // ajusta luego con la suya, `fitGap(for:)`).
        return settings.gap / Double(max(2 * Carousel.slideWidth, format.slideSize.height))
    }

    /// La separación de un tramo concreto en partes de su lado mayor (como se dibuja: cada
    /// diapositiva a 1080 px de ancho). En un collage, la de siempre.
    public func fitGap(for template: CollageTemplate) -> Double? {
        guard settings.keepPrintRatios ?? true else { return nil }
        guard let format = carouselFormat else { return settings.fitGap }
        let slides = template.slides ?? 1
        return settings.gap / Double(max(slides * Carousel.slideWidth, format.slideSize.height))
    }

    /// «Respetar los cortes» de un tramo: lo suyo o, si no lo ha cambiado, lo de todo el carrusel.
    public func respectsCuts(_ item: CollageItem) -> Bool {
        item.respectCuts ?? respectCuts
    }

    /// En un carrusel, quita los tramos sin candado que pasan de `Carousel.maxSlides` diapositivas
    /// (los del candado cuentan primero y no se quitan). Devuelve cuántas fotos se han quedado fuera.
    @discardableResult
    public mutating func limitSlides() -> Int {
        guard isCarousel else { return 0 }
        let lockedSlides = collages.filter(\.isFixed).reduce(0) { $0 + ($1.template?.slides ?? 1) }
        var budget = Carousel.maxSlides - lockedSlides
        var dropped = 0
        collages = collages.filter { item in
            let slides = item.template?.slides ?? 1
            if item.isFixed { return true }
            if slides <= budget { budget -= slides; return true }
            dropped += item.placedPhotos.count
            return false
        }
        return dropped
    }

    /// Pasa el carrusel a otro formato: cada tramo al mismo tramo del formato nuevo, con sus fotos.
    public mutating func changeFormat(to format: CarouselFormat) {
        guard isCarousel, carouselFormat != format else { return }
        carouselFormat = format
        for i in collages.indices {
            guard let template = collages[i].template, let target = CarouselTemplates.template(id: CarouselTemplates.id(base: CarouselTemplates.baseID(of: template), format: format)) else { continue }
            collages[i].templateID = target.id
        }
    }

    // MARK: - Consultas

    /// Las fotos que están en algún collage.
    public var usedPhotos: Set<String> { Set(collages.flatMap(\.placedPhotos)) }

    /// Las fotos de los collages, en el orden de la fila.
    public var photosInOrder: [String] { collages.flatMap(\.placedPhotos) }

    /// Dónde está una foto (`nil` si no está en ningún collage).
    public func location(of photo: String) -> CollageCellRef? {
        for (i, item) in collages.enumerated() {
            if let cell = item.photos.firstIndex(of: photo) { return CollageCellRef(item: i, cell: cell) }
        }
        return nil
    }

    /// La foto de una casilla.
    public func photo(at ref: CollageCellRef) -> String? {
        guard collages.indices.contains(ref.item), collages[ref.item].photos.indices.contains(ref.cell) else { return nil }
        return collages[ref.item].photos[ref.cell]
    }

    /// La primera casilla vacía: la del collage `preferred` si tiene alguna; si no, la primera de la
    /// fila. Los libres no cuentan (en ellos se añade un marco).
    public func firstEmptyCell(preferring preferred: Int) -> CollageCellRef? {
        let order = (collages.indices.contains(preferred) ? [preferred] : []) + collages.indices.filter { $0 != preferred }
        for i in order where !collages[i].isFree {
            if let cell = collages[i].photos.firstIndex(where: { $0 == nil }) { return CollageCellRef(item: i, cell: cell) }
        }
        return nil
    }

    private func isValid(_ ref: CollageCellRef) -> Bool {
        collages.indices.contains(ref.item) && collages[ref.item].photos.indices.contains(ref.cell)
    }

    // MARK: - Retocar a mano

    /// Suelta una foto de la lista en una casilla. Si la foto ya estaba en otra casilla, se
    /// intercambian; si no, ocupa la casilla y la que hubiera sale de los collages.
    public mutating func drop(_ photo: String, on ref: CollageCellRef) {
        guard isValid(ref) else { return }
        if let from = location(of: photo) {
            swap(from, ref)
        } else {
            collages[ref.item].setPhoto(photo, at: ref.cell)
        }
    }

    /// Intercambia las fotos de dos casillas (del mismo collage o de dos distintos). Si una está
    /// vacía, la foto se mueve y su casilla se queda vacía.
    public mutating func swap(_ a: CollageCellRef, _ b: CollageCellRef) {
        guard a != b, isValid(a), isValid(b) else { return }
        let pa = photo(at: a), pb = photo(at: b)
        collages[a.item].setPhoto(pb, at: a.cell)
        collages[b.item].setPhoto(pa, at: b.cell)
    }

    /// Saca fotos de los collages: sus casillas se quedan vacías.
    public mutating func removePhotos(_ photos: Set<String>) {
        guard !photos.isEmpty else { return }
        for i in collages.indices {
            // En un libre, el marco se va con su foto.
            if collages[i].isFree {
                for cell in collages[i].photos.indices.reversed() where collages[i].photos[cell].map(photos.contains) ?? false {
                    collages[i].removeFrame(at: cell)
                }
                continue
            }
            for cell in collages[i].photos.indices where collages[i].photos[cell].map(photos.contains) ?? false {
                collages[i].setPhoto(nil, at: cell)
            }
        }
    }

    /// Cambia la plantilla de un collage conservando sus fotos en orden. Si la nueva tiene menos
    /// casillas, las últimas fotos salen; si tiene más, las nuevas casillas quedan vacías.
    public mutating func changeTemplate(at index: Int, to template: CollageTemplate) {
        guard collages.indices.contains(index) else { return }
        let old = collages[index]
        // Primero las fotos (para no perder ninguna por una casilla vacía de en medio).
        let photos = old.placedPhotos + Array(repeating: nil, count: old.photos.count - old.placedPhotos.count)
        var item = CollageItem(id: old.id, templateID: template.id, photos: photos, locked: old.locked, stretch: old.stretch)
        item.respectCuts = old.respectCuts
        // Los encuadres a mano siguen a su foto si sigue dentro.
        for (cell, photo) in item.photos.enumerated() {
            guard let photo, let was = old.photos.firstIndex(of: photo) else { continue }
            item.focus[cell] = old.focus[was]
            item.zoom[cell] = old.zoom[was]
        }
        collages[index] = item
    }

    // MARK: - Dividir un tramo

    /// Las formas de partir un tramo de `slides` diapositivas en dos o más tramos, en orden:
    /// para 3, `[1, 2]`, `[2, 1]` y `[1, 1, 1]`.
    public static func splitOptions(slides: Int) -> [[Int]] {
        AlbumTemplates.compositions(of: slides, maxPart: slides, maxParts: slides).filter { $0.count >= 2 }
    }

    /// Parte el tramo `index` de un carrusel en tramos de `parts` diapositivas (que suman las
    /// suyas). Cada foto va al tramo donde cae el centro de su casilla, con su encuadre y su zoom,
    /// y cada tramo nuevo toma la plantilla (del carrusel o del álbum) que mejor encaja con sus
    /// fotos; uno sin fotos queda con una casilla vacía. Heredan el candado y lo demás del tramo.
    /// `aspect` da la proporción de cada foto. Devuelve si se ha podido.
    @discardableResult
    public mutating func split(at index: Int, into parts: [Int], aspect: (String) -> Double?) -> Bool {
        guard let format = carouselFormat, collages.indices.contains(index),
              let base = collages[index].template, let slides = base.slides,
              parts.count >= 2, parts.allSatisfy({ $0 >= 1 }), parts.reduce(0, +) == slides else { return false }
        let old = collages[index]
        let drawn = old.freeTemplate(base: base) ?? base
        // Dónde empieza y acaba cada trozo (en partes del tramo, de 0 a 1).
        var bounds: [ClosedRange<Double>] = []
        var start = 0
        for part in parts {
            bounds.append(Double(start) / Double(slides)...Double(start + part) / Double(slides))
            start += part
        }
        // Las casillas con foto de cada trozo, en su orden.
        var groups = Array(repeating: [Int](), count: parts.count)
        for (cell, photo) in old.photos.enumerated() where photo != nil && drawn.cells.indices.contains(cell) {
            let c = drawn.cells[cell]
            let center = min(max(c.x + c.w / 2, 0), 0.9999)
            let part = bounds.firstIndex { center >= $0.lowerBound && center < $0.upperBound } ?? parts.count - 1
            groups[part].append(cell)
        }
        var items: [CollageItem] = []
        for (part, cells) in groups.enumerated() {
            let photos = cells.compactMap { old.photos[$0] }
            let candidates = CarouselTemplates.choices(for: format, photos: max(1, photos.count), slides: parts[part])
            guard let template = CarouselTemplates.sortedByFit(candidates, aspects: photos.map(aspect)).first else { return false }
            var item = CollageItem(templateID: template.id, photos: photos, locked: old.locked, stretch: old.stretch)
            item.respectCuts = old.respectCuts
            for (i, cell) in cells.enumerated() where i < item.photos.count {
                item.focus[i] = old.focus[cell]
                item.zoom[i] = old.zoom[cell]
            }
            items.append(item)
        }
        collages.replaceSubrange(index...index, with: items)
        return true
    }

    /// Un collage nuevo (vacío) con esta plantilla en la posición `index` (al final si se pasa).
    public mutating func insertCollage(_ template: CollageTemplate, at index: Int) {
        let item = CollageItem(templateID: template.id, photos: [])
        collages.insert(item, at: min(max(0, index), collages.count))
    }

    /// Quita un collage: sus fotos salen de los collages.
    public mutating func removeCollage(at index: Int) {
        guard collages.indices.contains(index) else { return }
        collages.remove(at: index)
    }

    // MARK: - Recomponer

    /// Las fotos que se reparten al recomponer desde el collage `start`: las de los collages sin
    /// candado de ahí en adelante y las de `adding`, en el orden de la lista (`list`). Las que no
    /// están en la lista van al final, en el orden de la fila. Las de los collages de antes y las
    /// de los que llevan candado no se mueven.
    public func recomposePool(from start: Int, adding: [String], list: [String]) -> [String] {
        let from = min(max(0, start), collages.count)
        let fixed = Set(collages.enumerated().filter { $0.offset < from || $0.element.isFixed }.flatMap { $0.element.placedPhotos })
        var seen = Set<String>()
        let candidates = (collages[from...].filter { !$0.isFixed }.flatMap(\.placedPhotos) + adding)
            .filter { !fixed.contains($0) && seen.insert($0).inserted }
        let position = Dictionary(list.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let inList = candidates.filter { position[$0] != nil }.sorted { position[$0]! < position[$1]! }
        return inList + candidates.filter { position[$0] == nil }
    }

    /// Cambia los collages sin candado desde `start` por los nuevos, en sus sitios; los que llevan
    /// candado se quedan donde están. Los nuevos que sobran van al final y los sitios que sobran
    /// desaparecen.
    public mutating func replaceUnlocked(from start: Int, with newItems: [CollageItem]) {
        let from = min(max(0, start), collages.count)
        var result = Array(collages[..<from])
        var queue = newItems[...]
        for item in collages[from...] {
            if item.isFixed {
                result.append(item)
            } else if let next = queue.popFirst() {
                result.append(next)
            }
        }
        result += queue
        collages = result
    }

    // MARK: - Dibujar

    /// Los collages listos para dibujar: cada foto con su fichero, su encuadre (el puesto a mano o
    /// el automático) y su zoom; las casillas vacías, marcadas. Con «Mantener las proporciones»,
    /// las plantillas de rejilla se ajustan a sus fotos (en un carrusel, cada tramo con su
    /// separación y, si se respetan los cortes, por trozos); las casillas vacías usan la proporción
    /// que tienen en la plantilla. `aspect` da la proporción de cada foto.
    public func rows(url: (String) -> URL, aspect: (String) -> Double?) -> [CollageRow] {
        collages.compactMap { item in
            guard let base = item.template else { return nil }
            // Un libre va con sus marcos, tal cual (sin ajustar proporciones).
            let template = item.freeTemplate(base: base) ?? base
            // Con las guías movidas a mano, tampoco: se queda como se dejó.
            let fitGap = item.isFree || item.isAdjusted ? nil : fitGap(for: template)
            let placeholder = URL(fileURLWithPath: "/dev/null")
            var row = CollageRow(id: item.id, template: template,
                                 files: item.photos.map { $0.map(url) ?? placeholder },
                                 focusPoints: item.photos.enumerated().map { cell, photo in
                                     item.focus[cell] ?? photo.flatMap { autoFocus[$0] }
                                 })
            row.zooms = item.zoom
            row.emptyCells = Set(item.photos.indices.filter { item.photos[$0] == nil })
            if let fitGap {
                let aspects = item.photos.enumerated().map { cell, photo -> Double in
                    if let photo, let value = aspect(photo) { return value }
                    let c = template.cells[cell]
                    return c.w * template.aspectRatio / max(c.h, 0.0001)
                }
                if let fitted = CollagePrintFit.fitted(template, aspects: aspects, gap: fitGap, stretch: item.stretch,
                                                       respectCuts: isCarousel && respectsCuts(item)) {
                    row.template = fitted.template
                }
            }
            return row
        }
    }

    // MARK: - Ficheros

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    public static func load(from url: URL) throws -> CollageDocument {
        try JSONDecoder().decode(CollageDocument.self, from: Data(contentsOf: url))
    }
}
