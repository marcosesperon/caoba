import Foundation
import Vision

/// «Recomponer» de un slideshow de Fotos: ordena por fecha de disparo y retoca el orden para que
/// no salgan seguidas dos fotos casi iguales y, cuando se pueda, se alternen horizontales y
/// verticales. Ninguna foto se aleja mucho de su momento: solo se elige entre las siguientes
/// `window` fotos que tocaban.
public enum SlideshowRecompose {
    /// Lo que hace falta saber de cada foto.
    public struct Photo: Sendable, Equatable {
        public var id: String
        public var date: Date?
        /// `nil` si no se sabe (cuenta como cualquier orientación).
        public var isLandscape: Bool?

        public init(id: String, date: Date?, isLandscape: Bool?) {
            self.id = id
            self.date = date
            self.isLandscape = isLandscape
        }
    }

    /// Cuánto se parecen las fotos: distancia de Vision entre dos (por su posición en la lista que
    /// se analizó). Solo se guardan las de fotos cercanas en el tiempo, que son las que pueden
    /// acabar seguidas. Menos distancia, más parecidas.
    public struct Similarity: Sendable {
        public var distances: [Int: [Int: Float]]

        public init(distances: [Int: [Int: Float]] = [:]) { self.distances = distances }

        public func distance(_ a: Int, _ b: Int) -> Float? {
            distances[min(a, b)]?[max(a, b)]
        }
    }

    /// Por debajo de esta distancia, dos fotos se consideran casi iguales (la misma escena con
    /// el mismo encuadre). Calibrado con la sesión de Sam: la misma escena y encuadre da de 0,38 a
    /// 0,51; la misma pose en otra orientación, 0,56; fotos de otro momento, más de 0,8.
    public static let nearDuplicateDistance: Float = 0.52
    /// Entre cuántas de las siguientes se puede elegir.
    public static let window = 4
    /// A partir de cuántas seguidas con la misma orientación se intenta cambiar.
    public static let maxRun = 3

    /// El orden por fecha (sin fecha, al final; empates por nombre). Es la base de `order`.
    public static func byDate(_ photos: [Photo]) -> [Int] {
        photos.indices.sorted { a, b in
            switch (photos[a].date, photos[b].date) {
            case let (da?, db?) where da != db: return da < db
            case (nil, _?): return false
            case (_?, nil): return true
            default: return AlbumOrder.byName(photos[a].id, photos[b].id)
            }
        }
    }

    /// El orden final (ids). `similarity` va por la posición de cada foto en `photos`.
    public static func order(_ photos: [Photo], similarity: Similarity,
                             threshold: Float = nearDuplicateDistance, window: Int = window, maxRun: Int = maxRun) -> [String] {
        var remaining = byDate(photos)
        var result: [Int] = []
        while !remaining.isEmpty {
            let candidates = Array(remaining.prefix(window))
            let last = result.last
            let fresh = { (i: Int) -> Bool in
                guard let last, let d = similarity.distance(last, i) else { return true }
                return d >= threshold
            }
            // ¿Llevamos `maxRun` seguidas con la misma orientación?
            let run = result.suffix(maxRun).map { photos[$0].isLandscape }
            let runOrientation: Bool? = run.count == maxRun && run.allSatisfy({ $0 != nil && $0 == run.first! }) ? run.first! : nil
            let varies = { (i: Int) -> Bool in
                guard let runOrientation, let own = photos[i].isLandscape else { return true }
                return own != runOrientation
            }
            // Primero, una que no se parezca a la anterior y rompa la racha; si no, una que no se
            // parezca; si no, la que tocaba.
            let pick = candidates.first { fresh($0) && varies($0) }
                ?? candidates.first(where: fresh)
                ?? candidates[0]
            result.append(pick)
            remaining.removeAll { $0 == pick }
        }
        return result.map { photos[$0].id }
    }

    /// Analiza las fotos (en el orden por fecha) y mide el parecido de cada una con las que tiene
    /// cerca (`2 × window`). `urls` va en el mismo orden que `photos`. Las que no se pueden leer
    /// se quedan sin distancias (cuentan como distintas).
    public static func analyze(_ photos: [Photo], urls: [URL], progress: @escaping @Sendable (Int) -> Void) async throws -> Similarity {
        let sorted = byDate(photos)
        var prints: [Int: VNFeaturePrintObservation] = [:]
        for (done, index) in sorted.enumerated() {
            try Task.checkCancellation()
            if urls.indices.contains(index), let print = featurePrint(of: urls[index]) { prints[index] = print }
            progress(done + 1)
        }
        var distances: [Int: [Int: Float]] = [:]
        let reach = 2 * window
        for (position, a) in sorted.enumerated() {
            guard let pa = prints[a] else { continue }
            for b in sorted[(position + 1)..<min(sorted.count, position + 1 + reach)] {
                guard let pb = prints[b] else { continue }
                var distance: Float = 0
                if (try? pa.computeDistance(&distance, to: pb)) != nil {
                    distances[min(a, b), default: [:]][max(a, b)] = distance
                }
            }
        }
        return Similarity(distances: distances)
    }

    /// La «huella» de Vision de una foto (sobre una miniatura: basta para comparar escenas).
    static func featurePrint(of url: URL) -> VNFeaturePrintObservation? {
        guard let image = ThumbnailProvider.makeThumbnail(url: url, maxPixelSize: 512) else { return nil }
        let request = VNGenerateImageFeaturePrintRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.first
    }
}
