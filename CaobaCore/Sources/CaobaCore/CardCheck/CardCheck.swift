import Foundation

/// Qué dice la comprobación de una tarjeta.
public enum CardCheckVerdict: String, Codable, Sendable {
    /// Todo lo escrito se ha leído igual.
    case ok
    /// Se han perdido datos: sectores corruptos o cambiados (tarjeta dañada o lector con fallos).
    case faulty
    /// Lo perdido son, casi todo, sectores sobrescritos por otros: la tarjeta dice tener más
    /// capacidad de la que tiene (falsificada) y, al llenarla, lo nuevo pisa lo de antes.
    case fakeCapacity

    /// El veredicto de un resumen de `f3read`. Para hablar de capacidad falsa, lo sobrescrito
    /// tiene que ser casi todo lo perdido (al menos el 90 %) y no poca cosa (al menos un 1 % de
    /// lo comprobado): unos pocos sectores sobrescritos son un fallo, no una falsificación.
    public init(_ summary: F3.ReadSummary) {
        guard summary.lostSectors > 0 else { self = .ok; return }
        let mostlyOverwritten = Double(summary.overwrittenSectors) >= 0.9 * Double(summary.lostSectors)
        let large = Double(summary.overwrittenSectors) >= 0.01 * Double(max(1, summary.testedSectors))
        self = mostlyOverwritten && large ? .fakeCapacity : .faulty
    }
}

/// Qué parte de la tarjeta se comprobó.
public enum CardCheckScope: String, Codable, Sendable {
    /// Se borró antes y se comprobó entera.
    case wholeCard
    /// Solo el espacio libre: lo que ocupaban las fotos de la tarjeta no se comprobó.
    case freeSpace
}

/// Una comprobación terminada, para el historial.
public struct CardCheckRecord: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var date: Date
    /// Nombre del volumen (cuando se comprobó).
    public var volumeName: String
    /// Identificador del volumen (cambia si la tarjeta se formatea fuera de CAOBA).
    public var volumeUUID: String?
    /// Tamaño del disco entero, en bytes.
    public var capacity: Int64
    /// Por dónde estaba conectada (lector).
    public var connection: String
    public var mode: F3.Mode
    public var scope: CardCheckScope
    public var verdict: CardCheckVerdict
    /// Lo que se leyó al final (sectores bien, corruptos, cambiados y sobrescritos).
    public var read: F3.ReadSummary
    /// Velocidad media de escritura, en bytes por segundo.
    public var writeSpeed: Double?

    public init(id: UUID = UUID(), date: Date = Date(), volumeName: String, volumeUUID: String?, capacity: Int64,
                connection: String, mode: F3.Mode, scope: CardCheckScope, read: F3.ReadSummary, writeSpeed: Double?) {
        self.id = id
        self.date = date
        self.volumeName = volumeName
        self.volumeUUID = volumeUUID
        self.capacity = capacity
        self.connection = connection
        self.mode = mode
        self.scope = scope
        self.verdict = CardCheckVerdict(read)
        self.read = read
        self.writeSpeed = writeSpeed
    }

    /// Si es de esta tarjeta: por el identificador del volumen y, si no lo hay, por nombre y
    /// capacidad. No hay número de serie de la tarjeta: con un lector USB, macOS da el del
    /// lector, que valdría para todas las tarjetas que se meten en él.
    public func matches(volumeUUID: String?, volumeName: String?, capacity: Int64) -> Bool {
        if let volumeUUID, let own = self.volumeUUID { return own == volumeUUID }
        return volumeName == self.volumeName && capacity == self.capacity
    }
}

/// El historial de comprobaciones, en un JSON (lo más nuevo primero).
public struct CardCheckHistory: Codable, Sendable, Equatable {
    public var records: [CardCheckRecord]

    public init(records: [CardCheckRecord] = []) { self.records = records }

    /// La última comprobación de una tarjeta.
    public func latest(volumeUUID: String?, volumeName: String?, capacity: Int64) -> CardCheckRecord? {
        records.first { $0.matches(volumeUUID: volumeUUID, volumeName: volumeName, capacity: capacity) }
    }

    public mutating func add(_ record: CardCheckRecord) {
        records.insert(record, at: 0)
    }

    public mutating func remove(id: UUID) {
        records.removeAll { $0.id == id }
    }

    public static func load(from url: URL) -> CardCheckHistory {
        guard let data = try? Data(contentsOf: url) else { return CardCheckHistory() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(CardCheckHistory.self, from: data)) ?? CardCheckHistory()
    }

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
