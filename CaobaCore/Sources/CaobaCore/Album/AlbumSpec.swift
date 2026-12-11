import Foundation
import CoreGraphics

/// Medidas y opciones de un álbum, tal como las pide el laboratorio. Todo va en milímetros:
/// los píxeles solo salen al dibujar o al exportar (con los `ppi`).
///
/// Un pliego es la doble página abierta: en un álbum de 30 × 30 mide 60 × 30 cm más el sangrado.
public struct AlbumSpec: Codable, Sendable, Equatable, Hashable {
    /// Página cerrada (una sola cara), en mm.
    public var pageWidthMM: Double
    public var pageHeightMM: Double
    /// Lo que se corta al encuadernar: la imagen crece esto por cada lado del pliego.
    public var bleedMM: Double
    /// Margen de seguridad por dentro del corte (por fuera y junto al lomo). Con margen blanco, las
    /// fotos no lo invaden; a sangre (`fullBleed`), es la zona donde no deben quedar caras.
    public var safetyMM: Double
    /// Franja a cada lado del lomo donde no deben quedar caras (se pierde en el pliegue).
    public var spineMM: Double
    /// Número de pliegos del álbum. `nil` = los que pida el reparto automático.
    public var spreads: Int?
    /// El primer pliego solo usa la página derecha y el último solo la izquierda (fase 4).
    public var singleFirstLast: Bool
    /// Cómo se exportan esos pliegos de una página: enteros (la otra mitad en blanco) o solo la
    /// página útil. Según el laboratorio.
    public var singlePageExport: AlbumSinglePageExport
    /// Portada con sus propias medidas, o `nil` si el álbum no lleva (fase 4).
    public var cover: AlbumCover?
    /// Resolución de la exportación (de 300 a 600).
    public var ppi: Int
    /// Ancho del lomo entre las dos páginas. En los pliegos es 0 (el lomo es una línea); lo usa
    /// la portada, que lleva contraportada, lomo y tapa (`coverSpec`).
    public var spineWidthMM: Double
    /// Fotos hasta el borde: las casillas ocupan la página entera al corte y las que tocan el borde
    /// se alargan hasta el filo del sangrado (las del lomo, hasta su línea). Cada pliego lo puede
    /// cambiar (`AlbumSpread.fullBleed`). Los tipos de antes se leen con margen blanco.
    public var fullBleed: Bool
    /// Separación entre las fotos de la rejilla (mm). Cada pliego la puede cambiar
    /// (`AlbumSpread.gapMM`). Los álbumes de antes se leen con 4 mm.
    public var gapMM: Double
    /// «Mantener las proporciones de las fotos»: el reparto busca que cada casilla tenga una
    /// proporción de copia para su foto (`AlbumPrintRatios`) y que solo una por composición se
    /// adapte. Cada pliego lo puede cambiar. Los álbumes de antes se leen sin ella.
    public var keepPrintRatios: Bool
    /// A menos de esto (mm), dos cortes entre casillas casi alineados se alinean al generar
    /// composiciones. `nil` = el 4 % del alto de la página (ver `alignToleranceMM`).
    public var alignMM: Double?
    /// Máximo de fotos en un pliego (cada página, la mitad). `nil` = 12, lo de siempre. Con número
    /// fijo de pliegos, las fotos que no caben se quedan fuera del álbum.
    public var maxPhotosPerSpread: Int?
    /// Grueso de cada hoja y de cada tapa (mm), para dibujar el álbum con su grosor en el
    /// hojeador. `nil` = lo típico de un layflat (`defaultLeafThicknessMM`, `defaultCoverThicknessMM`).
    public var leafThicknessMM: Double?
    public var coverThicknessMM: Double?
    /// Partes del pliego que van «estiradas» (con «Mantener las proporciones», llenan su zona
    /// aunque la foto que se adapta se aleje mucho de su proporción). Lo pone `forSpread` desde el
    /// pliego (`AlbumSpread.stretch`); no se guarda con las medidas.
    public var stretch: Set<AlbumBlockPlace> = []
    /// Parámetro interno (en pruebas): con «Mantener las proporciones», buscar más composiciones
    /// que llenen: otras proporciones de copia para algunas fotos y formas de tres niveles. Lo pone
    /// la app desde una preferencia oculta; no se guarda con las medidas.
    public var extendedFits = false

    /// Lo que se guarda (sin `stretch`, que es del pliego).
    enum CodingKeys: String, CodingKey {
        case pageWidthMM, pageHeightMM, bleedMM, safetyMM, spineMM, spreads, singleFirstLast, singlePageExport, cover, ppi
        case spineWidthMM, fullBleed, gapMM, keepPrintRatios, alignMM, maxPhotosPerSpread
        case leafThicknessMM, coverThicknessMM
    }

    /// Separación entre casillas por defecto (la de los álbumes de antes).
    public static let defaultGapMM = 4.0
    /// Lo que se puede elegir de separación (mm).
    public static let gapRange = 0.0...10.0
    public static let ppiRange = 300...600
    /// Máximo de fotos por pliego: por defecto y lo que se puede elegir.
    public static let defaultPhotosPerSpread = 12
    public static let photosPerSpreadRange = 2...24
    /// Gruesos por defecto (layflat) y lo que se puede elegir (mm).
    public static let defaultLeafThicknessMM = 1.5
    public static let defaultCoverThicknessMM = 3.0
    public static let thicknessRange = 0.1...10.0

    /// Grueso de una hoja y de una tapa, con los valores por defecto si no se han puesto.
    public var leafThickness: Double { min(max(leafThicknessMM ?? Self.defaultLeafThicknessMM, Self.thicknessRange.lowerBound), Self.thicknessRange.upperBound) }
    public var coverThickness: Double { min(max(coverThicknessMM ?? Self.defaultCoverThicknessMM, Self.thicknessRange.lowerBound), Self.thicknessRange.upperBound) }

    /// Máximo de fotos en un pliego (de hoja entera o repartidas en sus dos páginas).
    public var photosPerSpread: Int {
        min(max(maxPhotosPerSpread ?? Self.defaultPhotosPerSpread, Self.photosPerSpreadRange.lowerBound), Self.photosPerSpreadRange.upperBound)
    }
    /// Máximo de fotos en una página: la mitad del pliego.
    public var photosPerPage: Int { max(1, photosPerSpread / 2) }

    public init(pageWidthMM: Double = 300, pageHeightMM: Double = 300, bleedMM: Double = 3, safetyMM: Double = 10,
                spineMM: Double = 10, spreads: Int? = nil, singleFirstLast: Bool = false, cover: AlbumCover? = nil, ppi: Int = 300,
                singlePageExport: AlbumSinglePageExport = .fullSpread, spineWidthMM: Double = 0, fullBleed: Bool = false,
                gapMM: Double = AlbumSpec.defaultGapMM, keepPrintRatios: Bool = false) {
        self.pageWidthMM = pageWidthMM
        self.pageHeightMM = pageHeightMM
        self.bleedMM = bleedMM
        self.safetyMM = safetyMM
        self.spineMM = spineMM
        self.spreads = spreads
        self.singleFirstLast = singleFirstLast
        self.cover = cover
        self.ppi = ppi
        self.singlePageExport = singlePageExport
        self.spineWidthMM = spineWidthMM
        self.fullBleed = fullBleed
        self.gapMM = gapMM
        self.keepPrintRatios = keepPrintRatios
    }

    /// Lee lo guardado siendo tolerante: lo que falte se queda por defecto.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = AlbumSpec()
        pageWidthMM = try c.decodeIfPresent(Double.self, forKey: .pageWidthMM) ?? base.pageWidthMM
        pageHeightMM = try c.decodeIfPresent(Double.self, forKey: .pageHeightMM) ?? base.pageHeightMM
        bleedMM = try c.decodeIfPresent(Double.self, forKey: .bleedMM) ?? base.bleedMM
        safetyMM = try c.decodeIfPresent(Double.self, forKey: .safetyMM) ?? base.safetyMM
        spineMM = try c.decodeIfPresent(Double.self, forKey: .spineMM) ?? base.spineMM
        spreads = try c.decodeIfPresent(Int.self, forKey: .spreads)
        singleFirstLast = try c.decodeIfPresent(Bool.self, forKey: .singleFirstLast) ?? false
        cover = try c.decodeIfPresent(AlbumCover.self, forKey: .cover)
        ppi = try c.decodeIfPresent(Int.self, forKey: .ppi) ?? base.ppi
        singlePageExport = (try? c.decodeIfPresent(AlbumSinglePageExport.self, forKey: .singlePageExport)) ?? .fullSpread
        spineWidthMM = try c.decodeIfPresent(Double.self, forKey: .spineWidthMM) ?? 0
        fullBleed = try c.decodeIfPresent(Bool.self, forKey: .fullBleed) ?? false
        gapMM = try c.decodeIfPresent(Double.self, forKey: .gapMM) ?? Self.defaultGapMM
        keepPrintRatios = try c.decodeIfPresent(Bool.self, forKey: .keepPrintRatios) ?? false
        alignMM = try c.decodeIfPresent(Double.self, forKey: .alignMM)
        maxPhotosPerSpread = try c.decodeIfPresent(Int.self, forKey: .maxPhotosPerSpread)
        leafThicknessMM = try c.decodeIfPresent(Double.self, forKey: .leafThicknessMM)
        coverThicknessMM = try c.decodeIfPresent(Double.self, forKey: .coverThicknessMM)
    }

    /// Las medidas con las que se maqueta este pliego: las del álbum, con su «a sangre» o no, su
    /// separación entre fotos y si mantiene las proporciones, si el pliego las ha cambiado.
    public func forSpread(_ spread: AlbumSpread?) -> AlbumSpec {
        var copy = self
        if let value = spread?.fullBleed { copy.fullBleed = value }
        if let value = spread?.gapMM { copy.gapMM = value }
        if let value = spread?.keepPrintRatios { copy.keepPrintRatios = value }
        if let spread { copy.stretch = Set(spread.stretch ?? []) }
        return copy
    }

    // MARK: - Geometría del pliego (mm, origen arriba-izquierda del corte)

    /// El pliego abierto al corte, sin sangrado (con el lomo en medio si tiene ancho).
    public var spreadSize: CGSize { CGSize(width: pageWidthMM * 2 + spineWidthMM, height: pageHeightMM) }

    /// Dónde empieza y acaba el lomo (en un pliego, los dos son la línea del centro).
    public var spineStart: Double { pageWidthMM }
    public var spineEnd: Double { pageWidthMM + spineWidthMM }
    /// Centro del lomo.
    public var spineCenter: Double { pageWidthMM + spineWidthMM / 2 }

    /// Lo que se separan las casillas del corte: el margen de seguridad, o nada si va a sangre.
    public var contentInset: Double { fullBleed ? 0 : safetyMM }

    /// Zona donde van las casillas en todo el pliego (las fotos que cruzan el lomo): dentro del
    /// margen de seguridad, o el pliego entero al corte si va a sangre.
    public var spreadContent: CGRect {
        let inset = contentInset
        return CGRect(x: inset, y: inset, width: spreadSize.width - inset * 2, height: pageHeightMM - inset * 2)
    }

    /// Zona donde van las casillas en una página (el margen también va junto al lomo). A sangre,
    /// la página entera al corte salvo junto al lomo, donde se deja media separación entre fotos:
    /// así las de las dos páginas no se juntan en el pliegue.
    public func pageContent(_ side: AlbumPageSide) -> CGRect {
        guard fullBleed else { return pageRect(side).insetBy(dx: contentInset, dy: contentInset) }
        let page = pageRect(side)
        let half = spineWidthMM > 0 ? 0 : gapMM / 2
        return side == .left
            ? CGRect(x: page.minX, y: page.minY, width: page.width - half, height: page.height)
            : CGRect(x: page.minX + half, y: page.minY, width: page.width - half, height: page.height)
    }

    /// Lo de dentro del margen de seguridad de una página, a sangre o no: la línea discontinua del
    /// editor. A sangre, lo de fuera es la zona donde no deben quedar caras.
    public func safeZone(_ side: AlbumPageSide) -> CGRect {
        pageRect(side).insetBy(dx: safetyMM, dy: safetyMM)
    }

    /// Lo de dentro del margen de seguridad de todo el pliego (para las fotos que cruzan el lomo).
    public var spreadSafeZone: CGRect {
        CGRect(origin: .zero, size: spreadSize).insetBy(dx: safetyMM, dy: safetyMM)
    }

    /// La página entera al corte (sin márgenes).
    public func pageRect(_ side: AlbumPageSide) -> CGRect {
        CGRect(x: side == .left ? 0 : spineEnd, y: 0, width: pageWidthMM, height: pageHeightMM)
    }

    /// Franja del lomo (el lomo y un margen a cada lado), donde no deben quedar caras.
    public var spineStrip: CGRect {
        CGRect(x: spineStart - spineMM, y: 0, width: spineWidthMM + spineMM * 2, height: pageHeightMM)
    }

    /// Píxeles de un pliego exportado, sangrado incluido.
    public var exportPixelSize: PixelSize {
        pixels(widthMM: spreadSize.width + bleedMM * 2, heightMM: pageHeightMM + bleedMM * 2)
    }

    /// Píxeles de una sola página exportada, sangrado incluido (pliegos de una página, fase 4).
    public var pagePixelSize: PixelSize {
        pixels(widthMM: pageWidthMM + bleedMM * 2, heightMM: pageHeightMM + bleedMM * 2)
    }

    func pixels(widthMM: Double, heightMM: Double) -> PixelSize {
        let perMM = Double(ppi) / 25.4
        return PixelSize(width: Int((widthMM * perMM).rounded()), height: Int((heightMM * perMM).rounded()))
    }

    /// Las medidas de la portada como si fuera un pliego: contraportada, lomo con su ancho y tapa,
    /// con su sangrado o solapa, el margen de seguridad y la franja del lomo del álbum y sus ppp.
    /// `nil` si el álbum no lleva portada.
    public var coverSpec: AlbumSpec? {
        guard let cover else { return nil }
        return AlbumSpec(pageWidthMM: cover.widthMM, pageHeightMM: cover.heightMM, bleedMM: cover.bleedMM, safetyMM: safetyMM,
                         spineMM: spineMM, spreads: nil, singleFirstLast: false, cover: nil, ppi: ppi, spineWidthMM: cover.spineWidthMM)
    }

    /// Que las medidas tengan sentido: página de al menos 5 cm y márgenes que dejen sitio.
    public var isValid: Bool {
        pageWidthMM >= 50 && pageHeightMM >= 50 && bleedMM >= 0 && safetyMM >= 0 && spineMM >= 0
            && safetyMM * 2 < min(pageWidthMM, pageHeightMM) - 20 && (spreads ?? 1) >= 1
    }
}

/// Cómo se exportan los pliegos de una sola página (el primero y el último, si el álbum los lleva).
public enum AlbumSinglePageExport: String, Codable, Sendable, Hashable, CaseIterable {
    /// Como los demás pliegos, con la página pegada a la tapa en blanco.
    case fullSpread
    /// Solo la página útil, con su sangrado.
    case pageOnly
}

/// Lado de la doble página.
public enum AlbumPageSide: String, Codable, Sendable, Hashable {
    case left, right
}

/// Portada: tapa, lomo y contraportada en una sola pieza, con su sangrado o solapa (fase 4).
public struct AlbumCover: Codable, Sendable, Equatable, Hashable {
    /// Cada tapa (delantera y trasera), en mm.
    public var widthMM: Double
    public var heightMM: Double
    /// Lomo del álbum cerrado.
    public var spineWidthMM: Double
    /// Lo que envuelve el cartón o se corta.
    public var bleedMM: Double

    public init(widthMM: Double = 310, heightMM: Double = 310, spineWidthMM: Double = 20, bleedMM: Double = 15) {
        self.widthMM = widthMM
        self.heightMM = heightMM
        self.spineWidthMM = spineWidthMM
        self.bleedMM = bleedMM
    }
}

/// Tipo de álbum de Ajustes: la plantilla base de la que sale cada álbum. Los define el usuario
/// (CAOBA no trae ninguno); al crear un álbum se copian sus medidas.
public struct AlbumType: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var spec: AlbumSpec

    public init(id: UUID = UUID(), name: String, spec: AlbumSpec = AlbumSpec()) {
        self.id = id
        self.name = name
        self.spec = spec
    }
}
