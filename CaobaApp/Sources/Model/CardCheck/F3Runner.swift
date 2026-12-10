import Foundation
import CaobaCore

/// Lanza `f3write`, `f3read` y `diskutil` como procesos normales de la app (F3 trabaja sobre la
/// tarjeta montada: no hace falta contraseña) y va pasando lo que escriben.
@MainActor
final class F3Runner {
    enum Failure: Error, Equatable {
        /// La app no lleva F3 (compilada sin `Tools/build-f3.sh`).
        case f3Missing
        /// No arrancó o acabó mal; lleva lo que dijo.
        case failed(String)
    }

    /// Cómo acabó un proceso.
    struct Exit {
        var status: Int32
        /// Todo lo que escribió (salida y errores juntos).
        var output: String
        /// Se paró con «Cancelar».
        var wasCancelled: Bool
    }

    private var process: Process?
    private var cancelled = false

    /// La carpeta de F3 dentro de la app (`Resources/f3`).
    static func bundled(_ tool: String) -> URL? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("f3/\(tool)"),
              FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return url
    }

    static var isAvailable: Bool { bundled("f3write") != nil && bundled("f3read") != nil }

    /// Lanza `f3write` o `f3read` y, cada vez que llega algo, avisa con lo último que ha escrito
    /// (el final, donde está el avance; todo junto llega al acabar, en `Exit.output`).
    func runF3(_ tool: String, arguments: [String], onOutput: @escaping @MainActor @Sendable (String) -> Void) async throws -> Exit {
        guard let executable = Self.bundled(tool) else { throw Failure.f3Missing }
        return try await run(executable, arguments: arguments, onOutput: onOutput)
    }

    /// `diskutil` con esos argumentos (borrar, desmontar, montar…). Acaba mal → `failed` con su mensaje.
    @discardableResult
    func diskutil(_ arguments: [String]) async throws -> String {
        let exit = try await run(URL(fileURLWithPath: "/usr/sbin/diskutil"), arguments: arguments, onOutput: { _ in })
        guard exit.status == 0 || exit.wasCancelled else {
            throw Failure.failed(exit.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return exit.output
    }

    /// Dónde está montado un volumen ahora mismo (`diskutil info -plist`); `nil` si no lo está.
    func mountPoint(of volume: String) async -> URL? {
        guard let output = try? await diskutil(["info", "-plist", volume]),
              let data = output.data(using: .utf8),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let path = info["MountPoint"] as? String, !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Para lo que esté corriendo (`run` vuelve enseguida con `wasCancelled`).
    func cancel() {
        cancelled = true
        if let process, process.isRunning { process.terminate() }
    }

    /// Antes de empezar otra comprobación.
    func reset() { cancelled = false }

    var isCancelled: Bool { cancelled }

    private func run(_ executable: URL, arguments: [String], onOutput: @escaping @MainActor @Sendable (String) -> Void) async throws -> Exit {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        self.process = process
        defer { self.process = nil }

        // Lo que llega se va juntando; a quien mira el avance solo se le pasa el final (en una
        // comprobación de una hora, F3 repinta el avance miles de veces).
        let buffer = OutputBuffer()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let tail = buffer.append(data)
            Task { @MainActor in onOutput(tail) }
        }
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { process in continuation.resume(returning: process.terminationStatus) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: Failure.failed(error.localizedDescription))
            }
        }
        pipe.fileHandleForReading.readabilityHandler = nil
        // Lo que quedara en la tubería al acabar.
        let rest = pipe.fileHandleForReading.readDataToEndOfFile()
        if !rest.isEmpty { _ = buffer.append(rest) }
        return Exit(status: status, output: buffer.text, wasCancelled: cancelled)
    }
}

/// Junta lo que va llegando de la tubería (desde el hilo de lectura).
private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    /// Añade lo que ha llegado y devuelve el final de todo lo recibido (los últimos 4 KB).
    func append(_ chunk: Data) -> String {
        lock.withLock {
            data.append(chunk)
            return String(decoding: data.suffix(4096), as: UTF8.self)
        }
    }

    var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
}
