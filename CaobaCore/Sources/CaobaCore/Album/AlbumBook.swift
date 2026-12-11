import Foundation
import CoreGraphics

/// El álbum como objeto físico, para hojearlo: una pila de **hojas** que giran sobre el lomo.
///
/// Cada hoja tiene dos caras: la de delante (la que se ve a la derecha antes de pasarla) y la de
/// detrás (la que queda a la izquierda después). Así, con el álbum abierto en un pliego, la página
/// izquierda es la cara de detrás de la hoja ya pasada y la derecha, la de delante de la siguiente.
///
/// - La primera hoja es la **tapa**: delante, la portada (o una tapa lisa si el álbum no lleva);
///   detrás, la página izquierda del primer pliego (en blanco si el primer pliego es de una página).
/// - Las del medio unen la página derecha de un pliego con la izquierda del siguiente.
/// - La última es la **contratapa**: delante, la página derecha del último pliego (en blanco si es
///   de una página); detrás, la contraportada.
///
/// Las posiciones van de 0 (cerrado, se ve la portada) a `leaves.count` (cerrado por detrás, se ve
/// la contraportada); la posición `p` es «abierto con `p` hojas pasadas».
public struct AlbumBook: Sendable, Equatable {
    /// Lo que va dibujado en una cara de una hoja.
    public enum Content: Sendable, Equatable, Hashable {
        /// En blanco (el dorso de la tapa, el lado sin usar de un pliego de una página).
        case blank
        /// Tapa lisa, para álbumes sin portada.
        case plainCover
        /// Una página de la portada: `.right` es la tapa delantera; `.left`, la contraportada.
        case cover(AlbumPageSide)
        /// Una página de un pliego.
        case spread(Int, AlbumPageSide)
        /// El lomo de la portada (la franja entre las dos tapas), para el álbum cerrado.
        case coverSpine
    }

    /// Una hoja: sus dos caras, su tamaño al corte y su grueso, en mm.
    public struct Leaf: Sendable, Equatable {
        public var front: Content
        public var back: Content
        public var sizeMM: CGSize
        /// Es una tapa (portada o contraportada).
        public var isCover: Bool
        public var thicknessMM: Double
    }

    public var leaves: [Leaf]
    /// Tamaño de una página interior al corte, en mm.
    public var pageSizeMM: CGSize
    /// Lleva portada de verdad (si no, tapas lisas).
    public var hasCover: Bool

    /// Grosor del álbum cerrado (todas las hojas y las dos tapas), en mm.
    public var thicknessMM: Double { leaves.reduce(0) { $0 + $1.thicknessMM } }

    /// Cómo está cada hoja en un momento del hojeado: girada `angle` (0 a la derecha, boca
    /// arriba; π a la izquierda, del revés) sobre el lomo, a la altura `z` (mm sobre la mesa) de
    /// su arista del lomo. Las hojas de la derecha se apilan de la última (abajo) a la siguiente
    /// por pasar (arriba); las de la izquierda, de la tapa (abajo) a la última pasada (arriba).
    public struct Pose: Sendable, Equatable {
        public var angle: Double
        public var z: Double
        /// Cuánto se estira el grueso de la hoja para que las dos pilas acaben a la misma altura
        /// (1 = su grueso de verdad).
        public var scale: Double = 1
    }

    /// La pose de cada hoja en la posición `position` con la hoja siguiente girada `turn` (0-1,
    /// ya suavizado o no: se usa tal cual).
    ///
    /// Las dos páginas del pliego tienen que quedar a la misma altura, aunque a un lado haya más
    /// hojas que al otro (si no, con la vista inclinada se ve un escalón en el lomo). Por eso la
    /// pila más baja se «estira» hasta la altura de la alta: sus hojas se ven algo más gruesas,
    /// que se nota mucho menos que el escalón.
    public func poses(position: Int, turn: Double) -> [Pose] {
        let t = leaves.map(\.thicknessMM)
        /// Lo que hay debajo de una hoja en la pila de la derecha (las de después).
        func rightBase(_ i: Int) -> Double { t.indices.filter { $0 > i }.reduce(0) { $0 + t[$1] } }
        /// Lo que hay debajo en la pila de la izquierda (las de antes).
        func leftBase(_ i: Int) -> Double { t.indices.filter { $0 < i }.reduce(0) { $0 + t[$1] } }
        let turning = turn > 0 && position < leaves.count
        let progress = turning ? turn : 0

        // Altura común de las dos pilas: la de la más alta, pasando suave de una posición a la otra
        // mientras gira la hoja.
        let total = t.reduce(0, +)
        func level(_ p: Int) -> Double {
            let left = t.prefix(max(0, min(p, t.count))).reduce(0, +)
            return max(left, total - left)
        }
        let height = level(position) + (level(position + 1) - level(position)) * progress
        // Lo que mide de verdad cada pila (la hoja que gira cuenta en las dos a medias).
        let turningT = turning ? t[position] : 0
        let leftReal = leftBase(min(position, t.count)) + turningT * progress
        let rightReal = (position < t.count ? rightBase(position) + t[position] : 0) - turningT * progress
        func stretch(_ real: Double) -> Double { real > 0.0001 ? height / real : 1 }
        let kLeft = stretch(leftReal), kRight = stretch(rightReal)

        return leaves.indices.map { i in
            if i < position {
                // Del revés: la arista del lomo queda arriba de su grueso.
                return Pose(angle: .pi, z: (leftBase(i) + t[i]) * kLeft, scale: kLeft)
            }
            if i == position && turning {
                let from = rightBase(i) * kRight, to = (leftBase(i) + t[i]) * kLeft
                // Se levanta un poco a mitad de camino, como al coger la hoja.
                let lift = sin(turn * .pi) * t[i] * 2
                return Pose(angle: turn * .pi, z: from + (to - from) * turn + lift,
                            scale: kRight + (kLeft - kRight) * turn)
            }
            return Pose(angle: 0, z: rightBase(i) * kRight, scale: kRight)
        }
    }

    /// La altura de la cara que se ve de la hoja `index` con esas poses: la de arriba de su grueso
    /// (a la derecha) o la arista del lomo (a la izquierda, del revés).
    public func faceHeight(_ poses: [Pose], index: Int, side: AlbumPageSide) -> Double {
        let pose = poses[index]
        return side == .left ? pose.z : pose.z + leaves[index].thicknessMM * pose.scale
    }

    /// Margen de la tapa lisa alrededor de las páginas, en mm (como un álbum de verdad, la tapa
    /// sobresale un poco).
    public static let plainCoverOverhangMM = 5.0

    public init(document: AlbumDocument) {
        let spec = document.spec
        let page = CGSize(width: spec.pageWidthMM, height: spec.pageHeightMM)
        pageSizeMM = page
        let n = document.spreads.count
        // La portada solo cuenta si el tipo la lleva y está hecha (lo mismo que al exportar).
        let coverSize: CGSize
        let hasCover: Bool
        if let cover = spec.cover, document.cover != nil {
            coverSize = CGSize(width: cover.widthMM, height: cover.heightMM)
            hasCover = true
        } else {
            let extra = Self.plainCoverOverhangMM * 2
            coverSize = CGSize(width: page.width + extra, height: page.height + extra)
            hasCover = false
        }

        /// La página de un lado de un pliego, o en blanco si ese pliego es de una página y ese lado no se usa.
        func content(_ index: Int, _ side: AlbumPageSide) -> Content {
            guard index >= 0, index < n else { return .blank }
            if let single = document.singleSide(ofSpread: index), single != side { return .blank }
            return .spread(index, side)
        }

        let leafT = spec.leafThickness, coverT = spec.coverThickness
        var result: [Leaf] = []
        result.append(Leaf(front: hasCover ? .cover(.right) : .plainCover, back: content(0, .left), sizeMM: coverSize, isCover: true, thicknessMM: coverT))
        if n > 1 {
            for k in 0..<(n - 1) {
                result.append(Leaf(front: content(k, .right), back: content(k + 1, .left), sizeMM: page, isCover: false, thicknessMM: leafT))
            }
        }
        result.append(Leaf(front: content(n - 1, .right), back: hasCover ? .cover(.left) : .plainCover, sizeMM: coverSize, isCover: true, thicknessMM: coverT))
        leaves = result
        self.hasCover = hasCover
    }

    /// Dónde empieza la página (mm desde el borde izquierdo de su cara) en una hoja más ancha que
    /// ella: pegada al lomo en las páginas de los pliegos (la izquierda tiene el lomo a la derecha),
    /// centrada en la portada.
    public static func pageInset(_ content: Content, leafWidth: Double, pageWidth: Double) -> Double {
        let extra = max(0, leafWidth - pageWidth)
        switch content {
        case .spread(_, .left): return extra
        case .spread(_, .right): return 0
        default: return extra / 2
        }
    }

    /// Cuántas posiciones tiene el hojeado (cerrado delante, cada pliego, cerrado detrás).
    public var positionCount: Int { leaves.count + 1 }

    /// Las posiciones que se recorren. Con `covers` todas, del álbum cerrado por delante (0) al
    /// cerrado por detrás; sin ellas, solo el interior: del pliego 1 al último (las tapas siguen
    /// debajo de las páginas, solo se quitan las vistas con el álbum cerrado).
    public func positions(covers: Bool) -> ClosedRange<Int> {
        guard !covers, leaves.count >= 2 else { return 0...leaves.count }
        return 1...(leaves.count - 1)
    }

    /// La cara que se ve a la izquierda en la posición `p` (nada si está cerrado por delante).
    public func left(at p: Int) -> (content: Content, sizeMM: CGSize)? {
        guard p > 0, p <= leaves.count else { return nil }
        return (leaves[p - 1].back, leaves[p - 1].sizeMM)
    }

    /// La cara que se ve a la derecha en la posición `p` (nada si está cerrado por detrás).
    public func right(at p: Int) -> (content: Content, sizeMM: CGSize)? {
        guard p >= 0, p < leaves.count else { return nil }
        return (leaves[p].front, leaves[p].sizeMM)
    }

    /// El tamaño máximo de una hoja (la tapa, normalmente): lo que ocupa el álbum de alto y, por
    /// cada lado del lomo, de ancho.
    public var maxLeafSizeMM: CGSize {
        CGSize(width: leaves.map(\.sizeMM.width).max() ?? pageSizeMM.width,
               height: leaves.map(\.sizeMM.height).max() ?? pageSizeMM.height)
    }

    /// El pliego que se ve en la posición `p` (para enseñar «Pliego N»); `nil` cerrado.
    public func spreadIndex(at p: Int) -> Int? {
        guard p > 0, p < leaves.count else { return nil }
        for side in [left(at: p)?.content, right(at: p)?.content] {
            if case let .spread(index, _)? = side { return index }
        }
        return nil
    }

    /// La posición en la que se ve el pliego `index`.
    public func position(ofSpread index: Int) -> Int? {
        (1..<leaves.count).first { p in
            [left(at: p)?.content, right(at: p)?.content].contains { content in
                if case let .spread(i, _)? = content { return i == index }
                return false
            }
        }
    }
}

/// Las caras de las hojas dibujadas, ya cortadas (sin sangrado), a la resolución que se pida.
/// Dibuja cada pliego una vez (con `AlbumExport.render`, lo mismo que va al laboratorio) y guarda
/// sus dos páginas.
///
/// No es seguro usarla desde varios hilos a la vez: cada trabajo (hojeador, PDF, vídeo) tiene la suya.
public final class AlbumBookPages: @unchecked Sendable {
    public let book: AlbumBook
    private let document: AlbumDocument
    private let folder: URL
    private let session: RenameSession?
    /// Píxeles por mm.
    public let pixelsPerMM: Double
    private var cache: [AlbumBook.Content: CGImage] = [:]
    private var bleedCache: [AlbumBook.Content: CGImage] = [:]

    /// Color de la tapa lisa: un gris pardo, como una tela, que se distingue del fondo oscuro y del claro.
    public static let plainCoverColor = CGColor(srgbRed: 0.42, green: 0.38, blue: 0.34, alpha: 1)

    /// `ppi` es la resolución de las caras (no hace falta la de imprenta: con 100-200 basta para
    /// la pantalla y el vídeo).
    public init(document: AlbumDocument, folder: URL, ppi: Int, session: RenameSession? = nil) {
        book = AlbumBook(document: document)
        self.document = document
        self.folder = folder
        self.session = session
        pixelsPerMM = Double(ppi) / 25.4
    }

    /// La cara dibujada al tamaño de su hoja (centrada si la página es más pequeña, como el dorso
    /// de la tapa). `size` es el tamaño de la hoja en mm.
    public func image(_ content: AlbumBook.Content, sizeMM: CGSize) throws -> CGImage {
        if let cached = cache[content] { return cached }
        let image = try draw(content, sizeMM: sizeMM)
        cache[content] = image
        return image
    }

    /// La página con su sangrado alrededor (para enseñar lo que se corta). Solo para páginas de
    /// pliegos y de la portada; `nil` en las demás.
    public func imageWithBleed(_ content: AlbumBook.Content) throws -> (image: CGImage, bleedMM: Double)? {
        guard content != .coverSpine, let source = try source(for: content) else { return nil }
        if let cached = bleedCache[content] { return (cached, source.spec.bleedMM) }
        let scale = pixelsPerMM
        let bleed = source.spec.bleedMM
        let page = source.spec.pageRect(source.side)
        // En el pliego dibujado la página empieza en su x más el sangrado; con sangrado, en x.
        let rect = CGRect(x: page.minX * scale, y: 0, width: (page.width + bleed * 2) * scale,
                          height: (page.height + bleed * 2) * scale)
        guard let cropped = source.image.croppedTopLeft(rect) else { return nil }
        bleedCache[content] = cropped
        return (cropped, bleed)
    }

    /// Se queda solo con las caras de `contents` (y los pliegos de los que salen) y suelta lo
    /// demás: un pliego dibujado ocupa decenas de MB y el hojeador solo necesita los de alrededor.
    public func trim(keeping contents: Set<AlbumBook.Content>) {
        cache = cache.filter { contents.contains($0.key) }
        bleedCache = bleedCache.filter { contents.contains($0.key) }
        let keys = Set(contents.compactMap { content -> Int? in
            switch content {
            case .cover, .coverSpine: return Self.coverKey
            case let .spread(index, _): return index
            case .blank, .plainCover: return nil
            }
        })
        spreadImages = spreadImages.filter { keys.contains($0.key) }
    }

    /// Suelta las imágenes guardadas (al cambiar el álbum).
    public func clear() {
        cache = [:]
        bleedCache = [:]
        spreadImages = [:]
    }

    // MARK: - Dibujo

    private var spreadImages: [Int: CGImage] = [:]
    private static let coverKey = AlbumExport.coverIndex

    /// El pliego (o la portada) dibujado entero con su sangrado, y las medidas con las que se dibujó.
    private func source(for content: AlbumBook.Content) throws -> (image: CGImage, spec: AlbumSpec, side: AlbumPageSide)? {
        let key: Int
        let side: AlbumPageSide
        switch content {
        case .blank, .plainCover: return nil
        case let .cover(s): key = Self.coverKey; side = s
        // El lomo sale de la portada; el lado no se usa.
        case .coverSpine: key = Self.coverKey; side = .left
        case let .spread(index, s): key = index; side = s
        }
        guard let piece = AlbumExport.piece(key, of: document) else { return nil }
        var spec = piece.spec
        spec.ppi = max(1, Int((pixelsPerMM * 25.4).rounded()))
        if let cached = spreadImages[key] { return (cached, spec, side) }
        // Siempre el pliego entero (sin `pageOnly`): de él salen las dos caras.
        let image = try AlbumExport.render(piece.spread, document: document, folder: folder, spec: spec, session: session)
        spreadImages[key] = image
        return (image, spec, side)
    }

    private func draw(_ content: AlbumBook.Content, sizeMM: CGSize) throws -> CGImage {
        let scale = pixelsPerMM
        let width = max(1, Int((sizeMM.width * scale).rounded()))
        let height = max(1, Int((sizeMM.height * scale).rounded()))
        guard let ctx = CGContext.rgba(width: width, height: height) else { throw CaobaError.cannotWriteImage("hoja") }
        let full = CGRect(x: 0, y: 0, width: width, height: height)
        if content == .plainCover {
            ctx.setFillColor(Self.plainCoverColor)
            ctx.fill(full)
        } else {
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(full)
        }
        if content == .coverSpine, let source = try source(for: content) {
            // La franja del lomo de la portada, estirada a lo que se pida.
            let spec = source.spec
            let crop = CGRect(x: (spec.spineStart + spec.bleedMM) * scale, y: spec.bleedMM * scale,
                              width: max(1, spec.spineWidthMM * scale), height: spec.pageHeightMM * scale)
            if let piece = source.image.croppedTopLeft(crop) {
                ctx.interpolationQuality = .high
                ctx.draw(piece, in: full)
            }
        } else if let source = try source(for: content) {
            let spec = source.spec
            let page = spec.pageRect(source.side)
            // La página al corte: en el pliego dibujado, desplazada por el sangrado.
            let crop = CGRect(x: (page.minX + spec.bleedMM) * scale, y: spec.bleedMM * scale,
                              width: page.width * scale, height: page.height * scale)
            if let piece = source.image.croppedTopLeft(crop) {
                // En una hoja mayor que la página (el dorso de la tapa), la página va pegada al
                // lomo y centrada de alto, como pegada a la tapa de un álbum de verdad.
                let w = page.width * scale, h = page.height * scale
                let x = AlbumBook.pageInset(content, leafWidth: sizeMM.width, pageWidth: page.width) * scale
                ctx.interpolationQuality = .high
                ctx.draw(piece, in: CGRect(x: x, y: (Double(height) - h) / 2, width: w, height: h))
            }
        }
        guard let image = ctx.makeImage() else { throw CaobaError.cannotWriteImage("hoja") }
        return image
    }
}
