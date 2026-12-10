import Foundation

/// Lo que hace falta para lanzar F3 (`f3write` y `f3read`) y entender lo que escribe.
///
/// F3 trabaja sobre la tarjeta montada: `f3write` llena el espacio libre de ficheros de 1 GB
/// (`1.h2w`, `2.h2w`…) con datos que se pueden recalcular, y `f3read` los vuelve a leer y cuenta
/// los sectores (de 512 bytes) que están bien, corruptos, ligeramente cambiados o sobrescritos
/// por otros. Con `-p 1` va diciendo el avance aunque no tenga terminal.
public enum F3 {
    /// Extensión de los ficheros de prueba.
    public static let testFileExtension = "h2w"
    /// Tamaño de cada fichero de prueba (el último puede ser menor).
    public static let testFileSize: Int64 = 1 << 30
    /// Tamaño de sector con el que cuenta F3.
    public static let sectorSize: Int64 = 512

    /// Comprobación completa (todo el espacio libre) o rápida (los primeros GB).
    public enum Mode: String, Codable, Sendable, CaseIterable {
        case full, quick
    }

    /// Cuántos ficheros de 1 GB escribe la comprobación rápida.
    public static let quickFileCount = 4

    /// Argumentos de `f3write` o `f3read` (los dos aceptan los mismos). `startAt`: seguir desde
    /// ese fichero sin tocar los anteriores (para completar una escritura que paró antes de tiempo).
    public static func arguments(volume: URL, mode: Mode, startAt: Int? = nil) -> [String] {
        var args = ["--show-progress=1"]
        if let startAt { args.append("--start-at=\(startAt)") }
        if mode == .quick { args.append("--end-at=\(quickFileCount)") }
        args.append(volume.path)
        return args
    }

    /// El número del siguiente fichero de prueba (el mayor que haya + 1; 1 si no hay ninguno).
    public static func nextTestFileNumber(in volume: URL) -> Int {
        let numbers = testFiles(in: volume).compactMap { Int($0.deletingPathExtension().lastPathComponent) }
        return (numbers.max() ?? 0) + 1
    }

    /// Los ficheros de prueba que haya en la raíz del volumen (`N.h2w`), para borrarlos.
    public static func testFiles(in volume: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: volume.path)) ?? []
        return names.filter(isTestFileName).map { volume.appendingPathComponent($0) }
    }

    /// `12.h2w` sí; `foto.h2w` o `1.jpg`, no.
    public static func isTestFileName(_ name: String) -> Bool {
        let parts = name.split(separator: ".")
        return parts.count == 2 && parts[1] == testFileExtension && !parts[0].isEmpty && parts[0].allSatisfy(\.isNumber)
    }

    // MARK: - Avance

    /// Por dónde va: el porcentaje del total, la velocidad del momento y lo que queda.
    public struct Progress: Sendable, Equatable {
        /// De 0 a 1.
        public var fraction: Double
        /// Bytes por segundo.
        public var bytesPerSecond: Double?
        /// Segundos que quedan, si F3 lo dice.
        public var remaining: TimeInterval?
    }

    /// El último avance que aparece en lo que ha escrito F3 hasta ahora. F3 lo repinta en la
    /// misma línea con retrocesos (`\b`): «41.03% -- 649.97 MB/s -- 2.26s».
    public static func lastProgress(in output: String) -> Progress? {
        // Se parte por todo lo que separa un repintado de otro y se busca desde el final.
        // Ojo: «\r\n» es un solo carácter en Swift, por eso `isNewline` y no comparar con «\n».
        let pieces = output.split(whereSeparator: { $0 == "\u{8}" || $0.isNewline })
        for piece in pieces.reversed() {
            if let progress = parseProgress(String(piece)) { return progress }
        }
        return nil
    }

    /// «41.03% -- 649.97 MB/s -- 2.26s» (el tiempo, solo cuando F3 ya lo sabe).
    static func parseProgress(_ text: String) -> Progress? {
        let fields = text.components(separatedBy: " -- ").map { $0.trimmingCharacters(in: .whitespaces) }
        // Delante del porcentaje puede venir «Creating file 2.h2w ... ».
        guard let first = fields.first, let percentText = first.split(separator: " ").last, percentText.hasSuffix("%"),
              let percent = Double(percentText.dropLast()) else { return nil }
        var progress = Progress(fraction: min(1, max(0, percent / 100)))
        if fields.count > 1 { progress.bytesPerSecond = parseSpeed(fields[1]) }
        if fields.count > 2 { progress.remaining = parseDuration(fields[2]) }
        return progress
    }

    // MARK: - Resúmenes

    /// Lo que dice `f3write` al acabar.
    public struct WriteSummary: Sendable, Equatable, Codable {
        /// Espacio libre que vio al empezar.
        public var freeSpace: Int64?
        /// Bytes por segundo de media.
        public var averageSpeed: Double?
    }

    /// Lo que dice `f3read` al acabar.
    public struct ReadSummary: Sendable, Equatable, Codable {
        /// Sectores leídos bien.
        public var okSectors: Int64
        /// Sectores con basura.
        public var corruptedSectors: Int64
        /// Sectores con algún bit cambiado.
        public var changedSectors: Int64
        /// Sectores con los datos de otro sitio: la señal de una tarjeta con capacidad falsa.
        public var overwrittenSectors: Int64
        /// Bytes por segundo de media.
        public var averageSpeed: Double?

        public var lostSectors: Int64 { corruptedSectors + changedSectors + overwrittenSectors }
        public var testedSectors: Int64 { okSectors + lostSectors }
        public var okBytes: Int64 { okSectors * sectorSize }
        public var lostBytes: Int64 { lostSectors * sectorSize }
        public var testedBytes: Int64 { testedSectors * sectorSize }

        public init(okSectors: Int64, corruptedSectors: Int64, changedSectors: Int64, overwrittenSectors: Int64, averageSpeed: Double?) {
            self.okSectors = okSectors
            self.corruptedSectors = corruptedSectors
            self.changedSectors = changedSectors
            self.overwrittenSectors = overwrittenSectors
            self.averageSpeed = averageSpeed
        }
    }

    /// «Free space: 2.44 GB» y «Average sequential write speed: 1.03 GB/s (…)».
    public static func writeSummary(_ output: String) -> WriteSummary {
        var summary = WriteSummary()
        for line in lines(output) {
            // El primero: el espacio libre antes de escribir (luego repite lo que queda).
            if summary.freeSpace == nil, let value = value(after: "Free space:", in: line) { summary.freeSpace = parseSize(value) }
            if let value = value(after: "Average sequential write speed:", in: line) { summary.averageSpeed = parseSpeed(value) }
        }
        return summary
    }

    /// El resumen de `f3read`; `nil` si no llegó a escribirlo (cancelado o fallo).
    public static func readSummary(_ output: String) -> ReadSummary? {
        var ok: Int64?, lost: Int64?, corrupted: Int64 = 0, changed: Int64 = 0, overwritten: Int64 = 0
        var speed: Double?
        for line in lines(output) {
            if let value = value(after: "Data OK:", in: line) { ok = sectors(in: value) }
            if let value = value(after: "Data LOST:", in: line) { lost = sectors(in: value) }
            if let value = value(after: "Corrupted:", in: line) { corrupted = sectors(in: value) ?? 0 }
            if let value = value(after: "Slightly changed:", in: line) { changed = sectors(in: value) ?? 0 }
            if let value = value(after: "Overwritten:", in: line) { overwritten = sectors(in: value) ?? 0 }
            if let value = value(after: "Average sequential read speed:", in: line) { speed = parseSpeed(value) }
        }
        guard let ok, lost != nil else { return nil }
        return ReadSummary(okSectors: ok, corruptedSectors: corrupted, changedSectors: changed,
                           overwrittenSectors: overwritten, averageSpeed: speed)
    }

    /// Lo que escribió F3, como quedó a la vista en un terminal: sin los repintados del avance.
    public static func readableLog(_ output: String) -> String {
        lines(output).joined(separator: "\n")
    }

    // MARK: - Lectura de números

    /// Las líneas ya limpias: sin los repintados del avance.
    private static func lines(_ output: String) -> [String] {
        output.split(whereSeparator: \.isNewline).map { line in
            // Lo que va detrás del último retroceso es lo que quedó a la vista.
            String(line.split(separator: "\u{8}").last ?? "").trimmingCharacters(in: .whitespaces)
        }
    }

    private static func value(after label: String, in line: String) -> String? {
        guard let range = line.range(of: label) else { return nil }
        return line[range.upperBound...].trimmingCharacters(in: .whitespaces)
    }

    /// «252.50 KB (505 sectors)» → 505.
    private static func sectors(in text: String) -> Int64? {
        guard let open = text.firstIndex(of: "("), let close = text.firstIndex(of: ")"), open < close else { return nil }
        let inside = text[text.index(after: open)..<close]
        return inside.split(separator: " ").first.flatMap { Int64($0) }
    }

    /// Unidades de F3: potencias de 1024.
    private static let units: [String: Double] = [
        "Bytes": 1, "Byte": 1, "KB": 1024, "MB": 1024 * 1024, "GB": 1024 * 1024 * 1024,
        "TB": 1024 * 1024 * 1024 * 1024,
    ]

    /// «2.44 GB» → bytes.
    static func parseSize(_ text: String) -> Int64? {
        let parts = text.split(separator: " ")
        guard parts.count >= 2, let number = Double(parts[0]), let unit = units[String(parts[1])] else { return nil }
        return Int64(number * unit)
    }

    /// «649.97 MB/s» → bytes por segundo (lo de detrás, «(… sectors / 2.36s)», se ignora).
    static func parseSpeed(_ text: String) -> Double? {
        let parts = text.split(separator: " ")
        guard parts.count >= 2, let number = Double(parts[0]), parts[1].hasSuffix("/s"),
              let unit = units[String(parts[1].dropLast(2))] else { return nil }
        return number * unit
    }

    /// Tiempos tal como los escribe F3 (`nsec_to_str`) → segundos: «728.3ms», «2.26s»,
    /// «5'03"» (minutos y segundos), «1:05:20» o «1:05» (horas), y delante «2 days», «1 week»…
    static func parseDuration(_ text: String) -> TimeInterval? {
        let tokens = text.trimmingCharacters(in: .whitespaces).split(separator: " ").map(String.init)
        guard !tokens.isEmpty else { return nil }
        var total: TimeInterval = 0
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            // «2 days», «1 week»: número y unidad en dos trozos.
            if let number = Double(token), index + 1 < tokens.count {
                let unit = tokens[index + 1]
                guard let factor = unit.hasPrefix("week") ? 604_800.0 : (unit.hasPrefix("day") ? 86_400.0 : nil) else { return nil }
                total += number * factor
                index += 2
                continue
            }
            guard let seconds = singleDuration(token) else { return nil }
            total += seconds
            index += 1
        }
        return total
    }

    /// Un trozo suelto: «1:05:20», «5'03"», «5'», «3s», «2.26s», «728.3ms», «12.5us», «0ns».
    private static func singleDuration(_ token: String) -> TimeInterval? {
        if token.contains(":") {
            // h:mm o h:mm:ss.
            let parts = token.split(separator: ":").map { Double($0) }
            guard parts.count >= 2, parts.allSatisfy({ $0 != nil }) else { return nil }
            let values = parts.compactMap { $0 }
            return values[0] * 3600 + values[1] * 60 + (values.count > 2 ? values[2] : 0)
        }
        if let quote = token.firstIndex(of: "'") {
            guard let minutes = Double(token[..<quote]) else { return nil }
            let rest = token[token.index(after: quote)...].replacingOccurrences(of: "\"", with: "")
            return minutes * 60 + (rest.isEmpty ? 0 : (Double(rest) ?? 0))
        }
        for (suffix, factor) in [("ms", 1e-3), ("us", 1e-6), ("ns", 1e-9), ("s", 1.0)] where token.hasSuffix(suffix) {
            if let number = Double(token.dropLast(suffix.count)) { return number * factor }
        }
        return nil
    }
}
