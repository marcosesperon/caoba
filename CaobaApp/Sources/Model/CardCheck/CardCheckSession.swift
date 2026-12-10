import Foundation
import AppKit
import Observation
import CaobaCore

/// Estado del módulo «Comprobar tarjeta»: qué tarjeta, qué comprobación, cómo va y el
/// historial. Vive en `AppModel` (como Recuperar fotos) para que una comprobación de una hora
/// siga aunque se cambie de módulo.
///
/// Pasos: (borrar la tarjeta, si se pidió) → `f3write` llena el espacio libre → se desmonta y
/// se vuelve a montar (para que la lectura venga de la tarjeta y no de la caché del Mac) →
/// `f3read` lo comprueba → se borran los ficheros de prueba y se apunta en el historial.
@MainActor
@Observable
final class CardCheckSession {
    /// En qué paso está.
    enum Stage: Equatable {
        case erasing, writing, remounting, reading, cleaning
    }

    enum Phase: Equatable {
        /// Eligiendo tarjeta y tipo de comprobación.
        case setup
        /// Comprobando.
        case running(Stage)
        /// Pulsado «Cancelar»: parando y borrando los ficheros de prueba.
        case cancelling
        /// Terminada (bien, cancelada o con un fallo).
        case finished(CardCheckOutcome)
    }

    // MARK: Opciones
    let diskMonitor: ExternalDiskMonitor
    var selectedDiskID: String?
    var mode: F3.Mode = .full
    /// Con fotos en la tarjeta: borrarla antes para comprobarla entera (lo recomendado).
    var eraseFirst = true

    // MARK: En marcha
    private(set) var phase: Phase = .setup
    private(set) var progress: F3.Progress?
    private(set) var startDate: Date?
    /// La tarjeta que se está comprobando (la lista puede cambiar mientras tanto).
    private(set) var checkingDisk: ExternalDisk?
    /// Se borró antes de comprobarla.
    private(set) var erased = false

    // MARK: Historial
    private(set) var history: CardCheckHistory

    @ObservationIgnored private let runner = F3Runner()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var activity: NSObjectProtocol?

    init(diskMonitor: ExternalDiskMonitor) {
        self.diskMonitor = diskMonitor
        history = CardCheckHistory.load(from: Self.historyURL)
        // Al cerrar la app (⌘Q) se para F3: si no, seguiría escribiendo en la tarjeta.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.runner.cancel() }
        }
    }

    /// `~/Library/Application Support/com.marcosesperon.caoba/card-checks.json`. Con el
    /// identificador de la app y no «CAOBA»: esa carpeta es de la versión antigua (Electron).
    static var historyURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.marcosesperon.caoba")
            .appendingPathComponent("card-checks.json")
    }

    // MARK: - Lo que se ve antes de empezar

    var selectedDisk: ExternalDisk? { diskMonitor.disks.first { $0.id == selectedDiskID } }

    var isBusy: Bool {
        switch phase {
        case .running, .cancelling: return true
        case .setup, .finished: return false
        }
    }

    /// Las tarjetas que se pueden comprobar: montadas (F3 trabaja con ficheros) y extraíbles. Como
    /// aquí se escribe y se puede borrar, nunca sale un disco o SSD externo (podría ser el de las
    /// copias). Las imágenes de disco, solo con el ajuste de desarrollo (el monitor ya lo mira) y
    /// en FAT o exFAT, como una tarjeta.
    var checkableDisks: [ExternalDisk] {
        diskMonitor.disks.filter { disk in
            guard disk.mountPoints.first != nil, disk.volumeBSDName != nil else { return false }
            if disk.isDiskImage { return disk.volumeKind == "msdos" || disk.volumeKind == "exfat" }
            return disk.isRemovable
        }
    }

    /// Lo que impide empezar, ya explicado. `nil` si se puede.
    var blockingProblem: String? {
        guard F3Runner.isAvailable else { return L("Esta copia de CAOBA no lleva F3: no se puede comprobar.") }
        guard let disk = selectedDisk, checkableDisks.contains(where: { $0.id == disk.id }) else { return L("Elige la tarjeta.") }
        guard disk.mountPoints.first != nil, disk.volumeBSDName != nil else {
            return L("La tarjeta no está montada. Si macOS no la reconoce, formatéala en la cámara.")
        }
        return nil
    }

    /// Lo que hay en la tarjeta (sin contar lo oculto del sistema). Vacía → se comprueba entera sin borrar.
    func visibleItems(on disk: ExternalDisk) -> Int {
        guard let mount = disk.mountPoints.first,
              let names = try? FileManager.default.contentsOfDirectory(atPath: mount.path) else { return 0 }
        return names.filter { !$0.hasPrefix(".") && $0 != "System Volume Information" && !F3.isTestFileName($0) }.count
    }

    func hasContent(_ disk: ExternalDisk) -> Bool { visibleItems(on: disk) > 0 }

    /// Lo que se va a comprobar, en bytes: lo libre (o la tarjeta entera, si se borra), y como
    /// mucho 4 GB en la rápida.
    func bytesToTest(on disk: ExternalDisk, erasing: Bool) -> Int64 {
        let free = erasing ? (disk.volumeCapacity ?? disk.size) : max(0, (disk.volumeCapacity ?? 0) - (disk.usedBytes ?? 0))
        return mode == .quick ? min(free, Int64(F3.quickFileCount) * F3.testFileSize) : free
    }

    /// Lo que tardará más o menos (escribir + leer) con velocidades normales de una tarjeta SD
    /// en un lector USB 3; se corrige en cuanto F3 empieza.
    func estimatedDuration(on disk: ExternalDisk, erasing: Bool) -> TimeInterval {
        let bytes = Double(bytesToTest(on: disk, erasing: erasing))
        return bytes / Self.typicalWriteSpeed + bytes / Self.typicalReadSpeed
    }

    static let typicalWriteSpeed: Double = 40 * 1024 * 1024
    static let typicalReadSpeed: Double = 80 * 1024 * 1024

    /// La última comprobación de una tarjeta, si la hay.
    func lastCheck(of disk: ExternalDisk) -> CardCheckRecord? {
        history.latest(volumeUUID: disk.volumeUUID, volumeName: disk.volumeName, capacity: disk.size)
    }

    func removeFromHistory(_ id: UUID) {
        history.remove(id: id)
        saveHistory()
    }

    // MARK: - Comprobar

    /// Empieza. `erase`: borrar antes toda la tarjeta (ya confirmado por el usuario).
    func start(erase: Bool) {
        guard !isBusy, blockingProblem == nil, let disk = selectedDisk, let volume = disk.volumeBSDName,
              let mount = disk.mountPoints.first else { return }
        runner.reset()
        checkingDisk = disk
        erased = erase
        progress = nil
        startDate = Date()
        // Que el Mac no se duerma a mitad (una completa puede durar una hora).
        activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated],
                                                         reason: "Comprobando la tarjeta")
        let mode = self.mode
        // Entera si se borra o si no tiene nada (lo que ocupan sus fotos no se comprueba).
        let scope: CardCheckScope = erase || !hasContent(disk) ? .wholeCard : .freeSpace
        task = Task { [weak self] in
            guard let self else { return }
            let outcome = await self.check(disk: disk, volume: volume, mount: mount, mode: mode, erase: erase, scope: scope)
            self.finish(outcome)
        }
    }

    /// Para donde esté y borra lo que haya dejado F3.
    func cancel() {
        guard isBusy else { return }
        phase = .cancelling
        runner.cancel()
    }

    /// Vuelve a la pantalla de elegir.
    func reset() {
        guard !isBusy else { return }
        phase = .setup
        progress = nil
        checkingDisk = nil
    }

    private func finish(_ outcome: CardCheckOutcome) {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        task = nil
        progress = nil
        if case .completed(let record, _) = outcome {
            history.add(record)
            saveHistory()
        }
        phase = .finished(outcome)
    }

    private func saveHistory() {
        try? history.save(to: Self.historyURL)
    }

    /// Todos los pasos. Lo que pase, al final se intentan borrar los ficheros de prueba.
    private func check(disk: ExternalDisk, volume: String, mount initialMount: URL, mode: F3.Mode, erase: Bool,
                       scope: CardCheckScope) async -> CardCheckOutcome {
        var mount = initialMount
        var log = ""
        do {
            // 1. Borrar (formatear) con el mismo sistema de archivos y nombre.
            if erase {
                phase = .running(.erasing)
                let format = Self.eraseFormat(for: disk)
                log += try await runner.diskutil(["eraseVolume", format.personality, format.name, volume]) + "\n"
                if runner.isCancelled { return .cancelled }
                guard let mounted = await runner.mountPoint(of: volume) else {
                    return .failed(L("Después de borrarla, la tarjeta no se ha vuelto a montar."), log: log)
                }
                mount = mounted
            }
            // Si quedaron ficheros de prueba de otra vez (la app se cerró a mitad), fuera.
            removeTestFiles(in: mount)

            // 2. Escribir. Con FAT en macOS, f3write para antes de llenarla (el sistema dice «sin
            // espacio» aunque lo haya, y cada vez llega a la mitad de lo que queda): mientras quede
            // sitio, se sigue desde el siguiente fichero (en la rápida, hasta su cuarto fichero).
            phase = .running(.writing)
            var writeSummary: F3.WriteSummary?
            for pass in 0..<Self.maxWritePasses {
                let startAt = pass == 0 ? nil : F3.nextTestFileNumber(in: mount)
                let write = try await runner.runF3("f3write", arguments: F3.arguments(volume: mount, mode: mode, startAt: startAt)) { [weak self] tail in
                    self?.update(with: tail)
                }
                log += write.output
                if write.wasCancelled { await cleanUp(volume: volume, mount: mount); return .cancelled }
                guard write.status == 0 else {
                    await cleanUp(volume: volume, mount: mount)
                    return .failed(L("F3 no ha podido escribir en la tarjeta."), log: log)
                }
                // La velocidad, la de la primera pasada (las otras son el final, unos pocos MB).
                if writeSummary == nil { writeSummary = F3.writeSummary(write.output) }
                guard Self.hasRoomLeft(mount), mode == .full || F3.nextTestFileNumber(in: mount) <= F3.quickFileCount else { break }
                log += "\n" + L("— Aún queda espacio libre: se sigue escribiendo desde el siguiente fichero. —") + "\n"
            }

            // 3. Desmontar y montar: así la lectura sale de la tarjeta, no de la caché.
            phase = .running(.remounting)
            progress = nil
            try await runner.diskutil(["unmount", volume])
            try await runner.diskutil(["mount", volume])
            guard let remounted = await runner.mountPoint(of: volume) else {
                return .failed(L("La tarjeta no se ha vuelto a montar para leerla."), log: log)
            }
            mount = remounted
            if runner.isCancelled { await cleanUp(volume: volume, mount: mount); return .cancelled }

            // 4. Leer y comprobar.
            phase = .running(.reading)
            let read = try await runner.runF3("f3read", arguments: F3.arguments(volume: mount, mode: mode)) { [weak self] tail in
                self?.update(with: tail)
            }
            log += "\n" + read.output
            if read.wasCancelled { await cleanUp(volume: volume, mount: mount); return .cancelled }
            guard let summary = F3.readSummary(read.output) else {
                await cleanUp(volume: volume, mount: mount)
                return .failed(L("F3 no ha terminado de leer la tarjeta."), log: log)
            }

            // 5. Limpiar y apuntar.
            phase = .running(.cleaning)
            removeTestFiles(in: mount)
            let record = CardCheckRecord(volumeName: disk.volumeName ?? L("Sin nombre de volumen"),
                                         volumeUUID: await currentVolumeUUID(volume) ?? disk.volumeUUID,
                                         capacity: disk.size, connection: disk.connection, mode: mode,
                                         scope: scope,
                                         read: summary, writeSpeed: writeSummary?.averageSpeed)
            return .completed(record, log: F3.readableLog(log))
        } catch {
            await cleanUp(volume: volume, mount: mount)
            if runner.isCancelled { return .cancelled }
            let message = (error as? F3Runner.Failure).map { failure -> String in
                switch failure {
                case .f3Missing: return L("Esta copia de CAOBA no lleva F3: no se puede comprobar.")
                case .failed(let text): return text
                }
            } ?? error.localizedDescription
            return .failed(message, log: F3.readableLog(log))
        }
    }

    /// Cuántas veces se lanza `f3write` como mucho para llenar la tarjeta (cada pasada de más
    /// llena la mitad de lo que queda: con 12, de 32 GB pendientes quedarían menos de 16 MB).
    static let maxWritePasses = 12

    /// Si queda espacio libre que merezca otra pasada: más de 64 MB y del 0,5 % de la capacidad.
    private static func hasRoomLeft(_ mount: URL) -> Bool {
        guard let values = try? mount.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey]),
              let free = values.volumeAvailableCapacity, let total = values.volumeTotalCapacity else { return false }
        return Int64(free) > max(64 * 1024 * 1024, Int64(total) / 200)
    }

    /// Con lo último que ha escrito F3, el avance.
    private func update(with tail: String) {
        guard case .running = phase, let latest = F3.lastProgress(in: tail) else { return }
        progress = latest
    }

    /// Borra los ficheros de prueba (si la tarjeta está montada; si no, se monta antes).
    private func cleanUp(volume: String, mount: URL) async {
        var place = mount
        if !FileManager.default.fileExists(atPath: place.path) {
            runner.reset()
            _ = try? await runner.diskutil(["mount", volume])
            if let mounted = await runner.mountPoint(of: volume) { place = mounted }
        }
        removeTestFiles(in: place)
    }

    private func removeTestFiles(in mount: URL) {
        for file in F3.testFiles(in: mount) { try? FileManager.default.removeItem(at: file) }
    }

    /// El identificador del volumen ahora (cambia al borrarla).
    private func currentVolumeUUID(_ volume: String) async -> String? {
        guard let output = try? await runner.diskutil(["info", "-plist", volume]),
              let data = output.data(using: .utf8),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return info["VolumeUUID"] as? String
    }

    /// Cómo se borra: con el mismo sistema de archivos (FAT32 o exFAT; cualquier otro pasa a
    /// exFAT, el de las cámaras) y el mismo nombre. En FAT el nombre va en mayúsculas y con
    /// 11 letras como mucho.
    static func eraseFormat(for disk: ExternalDisk) -> (personality: String, name: String) {
        let base = disk.volumeName ?? "SD"
        if disk.volumeKind == "msdos" {
            let name = String(base.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == " ") }.prefix(11))
            return ("MS-DOS FAT32", name.isEmpty ? "SD" : name)
        }
        return ("ExFAT", base)
    }
}

/// Cómo acabó una comprobación.
enum CardCheckOutcome: Equatable {
    /// Terminó: el resultado (ya en el historial) y lo que dijo F3, limpio.
    case completed(CardCheckRecord, log: String)
    /// Parada con «Cancelar» (los ficheros de prueba ya se borraron).
    case cancelled
    /// Algo fue mal: el motivo y lo que dijo F3 hasta ahí.
    case failed(String, log: String)
}
