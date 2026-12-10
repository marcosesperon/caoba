import Foundation

/// La lista de fotos de un slideshow con nombre, la misma idea que la del álbum y el Collage: de
/// dónde salen las fotos, si siguen a la carpeta de JPG y cómo se ordenan.
///
/// En un slideshow de Fotos el vídeo son las fotos de la lista, en su orden, menos las quitadas
/// (`excluded`), que siguen en la lista para poder volver a meterlas.
public struct SlideshowPhotoList: Codable, Sendable, Equatable {
    /// Cómo se ordena la lista (y, en Fotos, el vídeo).
    public enum Sort: String, Codable, Sendable {
        case name, date
        /// El orden guardado en `order`, hecho a mano o por «Componer según el contenido».
        case manual
    }

    /// Las fotos, con la ruta que guarda el álbum (`AlbumPhotoRef`): el nombre si está en la
    /// carpeta de JPG, la ruta relativa dentro de la sesión o la ruta completa.
    public var order: [String]
    /// Con `true`, entran solas las fotos nuevas de la carpeta de JPG.
    public var followsFolder: Bool
    public var origin: AlbumListOrigin?
    public var sort: Sort
    /// Fotos de la lista que no entran en el vídeo (quitadas con la × del timeline). `nil` o
    /// vacío: entran todas.
    public var excluded: [String]?

    public init(order: [String] = [], followsFolder: Bool = true, origin: AlbumListOrigin? = nil, sort: Sort = .name, excluded: [String]? = nil) {
        self.order = order
        self.followsFolder = followsFolder
        self.origin = origin
        self.sort = sort
        self.excluded = excluded
    }
}

extension SlideshowPreset {
    /// Extensión del fichero de cada slideshow con nombre (`Slideshows/<nombre>/<nombre>.caobaslideshow`).
    public static let fileExtension = "caobaslideshow"

    /// Guarda el slideshow en su fichero (JSON legible, con las claves ordenadas).
    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    public static func load(fromFile url: URL) throws -> SlideshowPreset {
        try JSONDecoder().decode(SlideshowPreset.self, from: Data(contentsOf: url))
    }

    /// El slideshow que se guardaba en el `.caoba` de la carpeta, pasado a uno con nombre: sus
    /// fotos (en su orden y con el filtro de orientación que tenía) pasan a ser su lista; las que
    /// estaban desmarcadas se quedan en ella como quitadas del vídeo. Lo demás se queda tal cual.
    ///
    /// `folder` son las fotos de la carpeta de JPG por nombre, con si son horizontales (`nil` si
    /// no se sabe). Sin orden guardado, la lista son esas fotos y sigue a la carpeta.
    public func convertedToNamed(folder: [(name: String, isLandscape: Bool?)]) -> SlideshowPreset {
        var result = self
        let excluded = Set(excludedFiles ?? [])
        let landscape = Dictionary(folder.map { ($0.name, $0.isLandscape) }, uniquingKeysWith: { a, _ in a })
        // El filtro de orientación dejaba fuera las de la otra orientación (las que no se sabe, dentro).
        let fits: (String) -> Bool = { name in
            switch self.orientationFilter {
            case "horizontal": return (landscape[name] ?? nil) ?? true
            case "vertical": return !((landscape[name] ?? nil) ?? false)
            default: return true
            }
        }
        let sort: SlideshowPhotoList.Sort = sortMode == "manual" ? .manual : (sortMode == "date" ? .date : .name)
        if let fileOrder {
            let order = fileOrder.filter(fits)
            // Sin filtro de orientación, la lista sigue a la carpeta (como antes: las nuevas entraban).
            let follows = (orientationFilter ?? "all") == "all"
            result.photoList = SlideshowPhotoList(order: order, followsFolder: follows, origin: follows ? nil : .sessionJPG, sort: sort,
                                                  excluded: Self.excludedIn(order, excluded))
        } else {
            let order = folder.map(\.name).filter(fits)
            result.photoList = SlideshowPhotoList(order: order, followsFolder: true, origin: nil, sort: sort,
                                                  excluded: Self.excludedIn(order, excluded))
        }
        // Ya no se usan: el orden y las fotos van en la lista.
        result.sortMode = nil
        result.orientationFilter = nil
        result.fileOrder = nil
        result.excludedFiles = nil
        return result
    }

    /// Las desmarcadas que siguen en la lista, en su orden (`nil` si no hay ninguna).
    private static func excludedIn(_ order: [String], _ excluded: Set<String>) -> [String]? {
        let kept = order.filter(excluded.contains)
        return kept.isEmpty ? nil : kept
    }
}

extension SlideshowPreset {
    /// La secuencia de collages de antes (plantillas en orden y las fotos de `photos` repartidas
    /// en orden, como hacía el Slideshow) pasada a collages del editor del Collage, con los focos
    /// puestos a mano, «Estirar» y la lista de fotos. Devuelve también el tiempo propio de cada
    /// collage (por su id nuevo). `nil` si ya tiene collages del editor o no tiene secuencia.
    public func legacyCollages(photos: [String]) -> (document: CollageDocument, holds: [String: Double])? {
        guard let cs = collage, cs.collages == nil, let sequence = cs.sequence, !sequence.isEmpty else { return nil }
        var document = CollageDocument(settings: CollageSettings(gap: cs.gap ?? 10,
                                                                 background: cs.bgColor.flatMap(CanvasColor.init(rawValue:)) ?? .white,
                                                                 cornerRadius: cs.borderRadius ?? 0,
                                                                 shadow: (cs.shadowIntensity ?? 50) > 0,
                                                                 keepPrintRatios: cs.keepPrintRatios ?? true),
                                       compose: cs.compose ?? ComposeSettings())
        let list = photoList ?? SlideshowPhotoList(order: photos)
        document.order = photos
        document.listFollowsFolder = list.followsFolder
        document.listOrigin = list.origin
        document.listSortByDate = list.sort == .date
        let stretched = Set(cs.stretchRows ?? [])
        var holds: [String: Double] = [:]
        var next = 0
        for (index, templateID) in sequence.enumerated() {
            // Como antes: un collage sin fotos suficientes para llenarse ya no salía.
            guard let template = CollageTemplates.template(id: templateID), next + template.photos <= photos.count else { break }
            let own = Array(photos[next..<(next + template.photos)])
            next += template.photos
            let saved = cs.focusPoints?[String(index)] ?? []
            let focus = own.indices.map { cell -> CGPoint? in
                guard saved.indices.contains(cell), let fx = saved[cell].fx, let fy = saved[cell].fy else { return nil }
                return CGPoint(x: fx, y: fy)
            }
            let item = CollageItem(templateID: templateID, photos: own, focus: focus, stretch: stretched.contains(index))
            if let hold = cs.holdByRow?[String(index)] { holds[item.id.uuidString] = hold }
            document.collages.append(item)
        }
        return (document, holds)
    }
}

extension AlbumLibrary {
    /// Los slideshows con nombre de una carpeta (`Slideshows` de la sesión).
    public static func slideshows(folder: URL) -> AlbumLibrary {
        AlbumLibrary(folder: folder, fileExtension: SlideshowPreset.fileExtension)
    }
}
