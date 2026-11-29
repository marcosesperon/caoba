import Foundation
import CoreGraphics

// Plantillas propias: la composición de una página o de un pliego, o el álbum entero, guardadas
// para usarlas más adelante en cualquier álbum. Se guardan sin fotos: al aplicarlas, entran las
// fotos que toquen en orden.

/// Una composición guardada: la forma de una página o del pliego entero (rejilla, foto que cruza el
/// lomo o pliego libre), con su separación y si va a sangre.
public struct AlbumCompositionTemplate: Codable, Sendable, Identifiable, Equatable {
    /// De qué parte es: una página o el pliego entero.
    public enum Scope: String, Codable, Sendable {
        case page
        case spread
    }

    public var id: UUID
    public var name: String
    public var scope: Scope
    /// La forma, sin fotos. Una página va como `.full(su bloque)`.
    public var layout: AlbumSpreadLayout
    /// Tamaño del pliego donde se guardó (mm): los marcos de un pliego libre se adaptan a otro.
    public var spreadSize: CGSize
    public var fullBleed: Bool
    public var gapMM: Double
    /// La división del pliego (⅓-⅔, hoja entera…), si se guardó un pliego entero que la tenía.
    public var division: AlbumSpreadDivision?
    /// Los textos del pliego entero (con su posición en el pliego donde se guardó).
    public var texts: [AlbumText] = []

    /// Una página: su bloque.
    public init(name: String, page block: AlbumBlock, spec: AlbumSpec) {
        self.init(name: name, scope: .page, layout: .full(block), spec: spec)
    }

    /// El pliego entero (también uno libre), con su división y sus textos.
    public init(name: String, spread layout: AlbumSpreadLayout, spec: AlbumSpec, division: AlbumSpreadDivision? = nil,
                texts: [AlbumText] = []) {
        self.init(name: name, scope: .spread, layout: layout, spec: spec)
        self.division = division
        self.texts = texts
    }

    /// Sus textos llevados a un pliego de esas medidas (con ids nuevos).
    public func texts(for spec: AlbumSpec) -> [AlbumText] {
        texts.map { var t = $0.scaled(from: spreadSize, to: spec.spreadSize); t.id = UUID(); return t }
    }

    private init(name: String, scope: Scope, layout: AlbumSpreadLayout, spec: AlbumSpec) {
        id = UUID()
        self.name = name
        self.scope = scope
        self.layout = layout.withoutPhotos
        spreadSize = spec.spreadSize
        fullBleed = spec.fullBleed
        gapMM = spec.gapMM
    }

    /// Cuántas fotos (o marcos) lleva.
    public var photoCount: Int { layout.cells.count }

    /// La página con estas fotos, en orden de lectura (las que falten, casillas vacías).
    public func block(with photos: [String?]) -> AlbumBlock? {
        guard case .full(let block) = layout.filled(with: photos) else { return nil }
        return block
    }

    /// El pliego con estas fotos, en orden; un pliego libre, a la medida de `spec`.
    public func spreadLayout(with photos: [String?], spec: AlbumSpec) -> AlbumSpreadLayout {
        layout.scaledFree(from: spreadSize, to: spec.spreadSize).filled(with: photos)
    }
}

/// Un álbum guardado como plantilla: sus medidas, su portada y, de cada pliego, su composición,
/// cuántas fotos lleva (y por página) y sus opciones.
public struct AlbumTemplate: Codable, Sendable, Identifiable, Equatable {
    public struct Spread: Codable, Sendable, Equatable {
        public var layout: AlbumSpreadLayout
        public var leftCount: Int?
        public var division: AlbumSpreadDivision?
        public var fullBleed: Bool?
        public var gapMM: Double?
        public var keepPrintRatios: Bool?
        public var texts: [AlbumText] = []
    }

    public var id: UUID
    public var name: String
    /// El tipo del que salió el álbum (informativo) y sus medidas.
    public var typeName: String
    public var spec: AlbumSpec
    public var spreads: [Spread]
    public var cover: AlbumSpreadLayout?
    public var coverTexts: [AlbumText] = []

    /// La plantilla de un álbum tal como está.
    public init(name: String, document: AlbumDocument) {
        id = UUID()
        self.name = name
        typeName = document.typeName
        spec = document.spec
        spreads = document.spreads.map { spread in
            let left: Int? = {
                if case .pages(let l, _) = spread.layout { return l?.cells.count ?? 0 }
                if spread.division?.isAsymmetric == true { return spread.layout.divisionParts?.left.cells.count }
                return nil
            }()
            return Spread(layout: spread.layout.withoutPhotos, leftCount: left, division: spread.division, fullBleed: spread.fullBleed,
                          gapMM: spread.gapMM, keepPrintRatios: spread.keepPrintRatios, texts: spread.texts)
        }
        cover = document.cover?.layout.withoutPhotos
        coverTexts = document.cover?.texts ?? []
    }

    /// Las medidas de la plantilla y las del álbum coinciden (página, sangrado y lomo).
    public func matches(_ other: AlbumSpec) -> Bool {
        spec.pageWidthMM == other.pageWidthMM && spec.pageHeightMM == other.pageHeightMM && spec.spineMM == other.spineMM
    }

    /// Aplica la plantilla a un álbum: cada pliego con su composición y las fotos de la lista en
    /// orden (la tira del álbum). Los pliegos con candado y con fotos del álbum se quedan en su
    /// sitio con ellas. Si una foto no encaja en su casilla (vertical en apaisada), ese pliego toma la mejor
    /// composición con el mismo número. Si sobran fotos, van a pliegos nuevos con el reparto de
    /// siempre; si faltan, los últimos se quedan con las casillas vacías. Los de la plantilla llevan
    /// candado, para que «Repartir» no los deshaga. Devuelve los pliegos, la tira en su orden nuevo
    /// y la portada.
    public func apply(to document: AlbumDocument) -> (spreads: [AlbumSpread], photos: [String], cover: AlbumSpread?) {
        // Se respetan los pliegos con candado que tienen fotos (los de un álbum recién creado desde
        // una plantilla también llevan candado, pero están vacíos: esos se rellenan).
        let kept = Set(document.spreads.indices.filter { document.spreads[$0].locked && !document.spreads[$0].photos.isEmpty })
        let keptPhotos = Set(kept.flatMap { document.spreads[$0].photos })
        var queue = document.photos.filter { !keptPhotos.contains($0) }[...]
        var result: [AlbumSpread] = []
        for (i, plan) in spreads.enumerated() {
            if kept.contains(i) {
                result.append(document.spreads[i])
                continue
            }
            let count = plan.layout.cells.count
            let photos = Array(queue.prefix(count))
            queue = queue.dropFirst(photos.count)
            var spread = AlbumSpread(manualCount: photos.isEmpty ? nil : count, reason: photos.isEmpty ? nil : .manualCount,
                                     locked: true, fullBleed: plan.fullBleed)
            spread.gapMM = plan.gapMM
            spread.keepPrintRatios = plan.keepPrintRatios
            spread.leftCount = plan.leftCount
            spread.division = plan.division
            spread.texts = plan.texts.map { var t = $0.scaled(from: spec.spreadSize, to: document.spec.spreadSize); t.id = UUID(); return t }
            let spreadSpec = document.spec.forSpread(spread)
            var layout = plan.layout.scaledFree(from: spec.spreadSize, to: document.spec.spreadSize)
                .filled(with: photos + Array(repeating: nil, count: count - photos.count))
            // Una foto que no encaja (vertical en casilla apaisada o al revés): la mejor con ese número.
            if !layout.isFree, Self.hasMismatch(layout, spec: spreadSpec, document: document) {
                layout = AlbumAutoLayout.composed(photos, cells: count, document: document, spec: spreadSpec, leftCount: plan.leftCount,
                                                  division: plan.division)
            }
            // Los cortes casi alineados (al estirar a otras medidas pueden quedar así), alineados.
            spread.layout = layout.aligningCuts(spreadSpec, tolerance: spreadSpec.alignToleranceMM, info: document.info, division: plan.division)
            result.append(spread)
        }
        // Los pliegos con candado que van más allá de la plantilla, detrás.
        result += kept.filter { $0 >= spreads.count }.sorted().map { document.spreads[$0] }
        // Fotos que sobran: a pliegos nuevos, con el reparto de siempre.
        let rest = Array(queue)
        if !rest.isEmpty {
            let photos = rest.map { AlbumAutoLayout.Photo(name: $0, info: document.info[$0] ?? AlbumPhotoInfo(aspect: 1.5, captureDate: .distantPast)) }
            result += AlbumAutoLayout.distribute(photos, spec: document.spec)
        }
        // La portada: su composición con las fotos que ya tenía.
        var cover = document.cover
        if let layout = self.cover, var current = cover {
            let from = spec.coverSpec?.spreadSize ?? spec.spreadSize, to = document.spec.coverSpec?.spreadSize ?? document.spec.spreadSize
            current.layout = layout.scaledFree(from: from, to: to).filled(with: current.layout.cells.map(\.photo))
            current.texts = coverTexts.map { var t = $0.scaled(from: from, to: to); t.id = UUID(); return t }
            cover = current
        }
        return (result, result.flatMap(\.photos) + document.photos.filter { photo in !result.contains { $0.photos.contains(photo) } }, cover)
    }

    /// Alguna foto en una casilla de la orientación contraria.
    static func hasMismatch(_ layout: AlbumSpreadLayout, spec: AlbumSpec, document: AlbumDocument) -> Bool {
        layout.cellRects(spec).contains { entry in
            guard let photo = entry.cell.photo, let aspect = document.info[photo]?.aspect else { return false }
            let cell = entry.rect.width / max(entry.rect.height, 0.0001)
            return AlbumAutoLayout.isVertical(aspect) && AlbumAutoLayout.isHorizontal(cell)
                || AlbumAutoLayout.isHorizontal(aspect) && AlbumAutoLayout.isVertical(cell)
        }
    }
}

extension AlbumSpreadLayout {
    /// La misma forma sin fotos (ni encuadres ni candados), para guardarla como plantilla.
    public var withoutPhotos: AlbumSpreadLayout {
        filled(with: Array(repeating: nil, count: cells.count))
    }

    /// La misma forma con estas fotos, en orden de lectura (las que falten, casillas vacías). Las
    /// casillas son nuevas (sin encuadre ni candado) y conservan si iban a sangre.
    public func filled(with photos: [String?]) -> AlbumSpreadLayout {
        let fresh = cells.enumerated().map { i, cell in
            AlbumCell(photo: i < photos.count ? photos[i] : nil, bleed: cell.bleed)
        }
        switch self {
        case .full(let block):
            return .full(AlbumBlock(node: block.node.assigning(fresh), area: block.area))
        case .pages(let left, let right):
            let leftCount = left?.cells.count ?? 0
            return .pages(left: left.map { AlbumBlock(node: $0.node.assigning(Array(fresh.prefix(leftCount))), area: $0.area) },
                          right: right.map { AlbumBlock(node: $0.node.assigning(Array(fresh.dropFirst(leftCount))), area: $0.area) })
        case .free(let items):
            return .free(zip(items, fresh).map { AlbumFreeItem(cell: $1, rect: $0.rect) })
        }
    }

    /// Un pliego libre de un álbum de `from` mm llevado a uno de `to` mm: cada marco en el mismo
    /// sitio y del mismo tamaño en proporción. Las rejillas ya se adaptan solas.
    public func scaledFree(from: CGSize, to: CGSize) -> AlbumSpreadLayout {
        guard case .free(let items) = self, from.width > 0, from.height > 0, from != to else { return self }
        let sx = to.width / from.width, sy = to.height / from.height
        return .free(items.map { item in
            AlbumFreeItem(cell: item.cell, rect: CGRect(x: item.rect.minX * sx, y: item.rect.minY * sy,
                                                        width: item.rect.width * sx, height: item.rect.height * sy))
        })
    }
}

// MARK: - Lectura de plantillas guardadas antes

// Las plantillas guardadas con versiones anteriores no tienen los campos que se han ido añadiendo
// (los textos, por ejemplo): se leen con sus valores por defecto en vez de fallar (si fallara,
// se perderían todas las plantillas guardadas).

extension AlbumCompositionTemplate {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        scope = try c.decode(Scope.self, forKey: .scope)
        layout = try c.decode(AlbumSpreadLayout.self, forKey: .layout)
        spreadSize = try c.decode(CGSize.self, forKey: .spreadSize)
        fullBleed = try c.decodeIfPresent(Bool.self, forKey: .fullBleed) ?? false
        gapMM = try c.decodeIfPresent(Double.self, forKey: .gapMM) ?? AlbumSpec.defaultGapMM
        division = try c.decodeIfPresent(AlbumSpreadDivision.self, forKey: .division)
        texts = try c.decodeIfPresent([AlbumText].self, forKey: .texts) ?? []
    }
}

extension AlbumTemplate {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        typeName = try c.decodeIfPresent(String.self, forKey: .typeName) ?? ""
        spec = try c.decode(AlbumSpec.self, forKey: .spec)
        spreads = try c.decode([Spread].self, forKey: .spreads)
        cover = try c.decodeIfPresent(AlbumSpreadLayout.self, forKey: .cover)
        coverTexts = try c.decodeIfPresent([AlbumText].self, forKey: .coverTexts) ?? []
    }
}

extension AlbumTemplate.Spread {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        layout = try c.decode(AlbumSpreadLayout.self, forKey: .layout)
        leftCount = try c.decodeIfPresent(Int.self, forKey: .leftCount)
        division = try c.decodeIfPresent(AlbumSpreadDivision.self, forKey: .division)
        fullBleed = try c.decodeIfPresent(Bool.self, forKey: .fullBleed)
        gapMM = try c.decodeIfPresent(Double.self, forKey: .gapMM)
        keepPrintRatios = try c.decodeIfPresent(Bool.self, forKey: .keepPrintRatios)
        texts = try c.decodeIfPresent([AlbumText].self, forKey: .texts) ?? []
    }
}
