import Foundation
import CoreGraphics

/// «Otra distribución»: repartir de nuevo con algo de azar para que salga algo distinto, pero
/// siempre entre opciones buenas (las malas cuestan tanto que el azar nunca llega a ellas).
public enum AlbumShuffle {
    /// Qué puede cambiar.
    public enum Mode: String, Sendable, CaseIterable {
        /// Las fotos siguen en el orden de la tira; cambian los cortes entre pliegos y las composiciones.
        case cutsAndLayouts
        /// Cada pliego conserva sus fotos; solo cambia cómo se colocan.
        case layoutsOnly
        /// Además se mezclan las fotos (la tira cambia).
        case order
    }

    /// Cuánto se mezclan las fotos en el modo `.order`.
    public enum Mixing: String, Sendable, CaseIterable {
        /// Solo entre fotos del mismo momento (sin un salto de más de `momentGap` entre ellas).
        case withinMoments
        /// Cualquier foto libre con cualquiera.
        case everything
    }

    /// Más de esto entre dos fotos seguidas y empieza otro momento.
    public static let momentGap: TimeInterval = 120

    // MARK: - Mezclar la tira

    /// La tira con las fotos libres mezcladas desde el pliego `start` (las de antes no se tocan).
    /// No se mueven de su sitio las fotos de los pliegos con candado ni las fijadas en su casilla.
    public static func shuffledStrip(_ document: AlbumDocument, from start: Int, mixing: Mixing, seed: UInt64) -> [String] {
        var strip = document.photos
        let keptCount = document.spreads.prefix(max(0, start)).flatMap(\.photos).count
        let fixed = Set(document.spreads.filter(\.locked).flatMap(\.photos) + document.spreads.flatMap(\.lockedPhotos))
        let free = strip.indices.filter { $0 >= keptCount && !fixed.contains(strip[$0]) }
        var random = SeededRandom(seed: seed)
        for group in groups(of: free, in: strip, document: document, mixing: mixing) where group.count > 1 {
            let photos = group.map { strip[$0] }.shuffled(using: &random)
            for (position, photo) in zip(group, photos) { strip[position] = photo }
        }
        return strip
    }

    /// Las posiciones libres agrupadas por lo que se puede mezclar entre sí: todas juntas, o por
    /// momentos (fotos seguidas en la tira sin un salto grande de tiempo).
    static func groups(of positions: [Int], in strip: [String], document: AlbumDocument, mixing: Mixing) -> [[Int]] {
        guard mixing == .withinMoments else { return [positions] }
        // Momento de cada foto de la tira, recorriéndola en orden.
        var moment = Array(repeating: 0, count: strip.count)
        for i in strip.indices.dropFirst() {
            let a = document.info[strip[i - 1]]?.captureDate ?? .distantPast
            let b = document.info[strip[i]]?.captureDate ?? .distantPast
            let sameMoment = a != .distantPast && b != .distantPast && abs(b.timeIntervalSince(a)) <= momentGap
            moment[i] = moment[i - 1] + (sameMoment ? 0 : 1)
        }
        return Dictionary(grouping: positions) { moment[$0] }.sorted { $0.key < $1.key }.map(\.value)
    }

    // MARK: - Solo composiciones

    /// Los pliegos con otra composición al azar desde `start`, cada uno con sus mismas fotos: una
    /// de sus mejores «otras composiciones» que no sea la que tiene. Los de candado no se tocan.
    public static func reshuffledLayouts(_ document: AlbumDocument, from start: Int, seed: UInt64, pick: Int = 4) -> [AlbumSpread] {
        var random = SeededRandom(seed: seed)
        var spreads = document.spreads
        for i in spreads.indices where i >= start && !spreads[i].locked && !spreads[i].layout.cells.isEmpty {
            let spread = spreads[i]
            let spec = document.spec.forSpread(spread)
            let side = document.singleSide(ofSpread: i)
            let hasEmpty = spread.layout.cells.contains { $0.photo == nil }
            let options = hasEmpty
                ? AlbumAutoLayout.composedOptions(spread.photos, cells: spread.layout.cells.count, document: document,
                                                  keeping: spread, spec: spec, side: side)
                : AlbumAutoLayout.alternatives(for: spread, document: document, spec: spec, side: side)
            let current = shape(of: spread.layout, spec: spec)
            let others = options.filter { shape(of: $0, spec: spec) != current }.prefix(pick)
            guard let chosen = others.randomElement(using: &random) else { continue }
            spreads[i].layout = chosen
        }
        return spreads
    }

    /// La forma de una composición (dónde cae cada casilla), para no repetir la que ya tiene.
    private static func shape(of layout: AlbumSpreadLayout, spec: AlbumSpec) -> [CGRect] {
        layout.cellRects(spec).map { $0.rect.integral }
    }

    // MARK: - Azar

    /// Un número entre 0 y 1 que solo depende de la semilla y de lo que se le pase: así cada trozo
    /// de la tira recibe siempre el mismo «ruido» durante un reparto (y los tests son repetibles).
    static func noise(_ seed: UInt64, _ key: String, _ extra: Int = 0) -> Double {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325 // FNV-1a
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        var generator = SeededRandom(seed: seed ^ hash ^ UInt64(bitPattern: Int64(extra) &* 0x9E37_79B9))
        return Double(generator.next() >> 11) / Double(1 << 53)
    }
}

/// Generador de números al azar con semilla (SplitMix64): la misma semilla da la misma serie.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
