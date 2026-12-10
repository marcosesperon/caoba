import SwiftUI
import CaobaCore

/// Comprobar tarjeta: elegir la tarjeta y el tipo de comprobación, ver cómo va y el resultado,
/// con el historial debajo. El estado vive en `AppModel.cardCheck` para que siga al cambiar de módulo.
struct CardCheckView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let session = appState.cardCheck
        VStack(alignment: .leading, spacing: 12) {
            ModuleTitle(title: "Comprobar tarjeta")
            switch session.phase {
            case .setup:
                ScrollView { CardCheckSetupView(session: session) }
                CardCheckActionBar(session: session)
            case .running, .cancelling:
                CardCheckProgressView(session: session)
                Spacer()
            case .finished(let outcome):
                ScrollView { CardCheckFinishedView(session: session, outcome: outcome) }
            }
        }
        .onAppear {
            session.diskMonitor.start()
            // Para capturas: `--state cardcheck.card=<nombre del volumen>` elige esa tarjeta,
            // `cardcheck.mode=quick` la rápida, `cardcheck.keep=1` «solo espacio libre» y
            // `cardcheck.start=1` empieza (sin pedir confirmación) y `cardcheck.cancelAfter=N` cancela a los N s.
            guard let card = appState.launchState["cardcheck.card"] else { return }
            appState.launchState["cardcheck.card"] = nil
            Task {
                for _ in 0..<20 where !session.checkableDisks.contains(where: { $0.volumeName == card }) {
                    try? await Task.sleep(for: .milliseconds(250))
                }
                session.selectedDiskID = session.checkableDisks.first { $0.volumeName == card }?.id
                if appState.launchState["cardcheck.mode"] == "quick" { session.mode = .quick }
                if appState.launchState["cardcheck.keep"] != nil { session.eraseFirst = false }
                if appState.launchState["cardcheck.start"] != nil, let disk = session.selectedDisk {
                    session.start(erase: session.eraseFirst && session.hasContent(disk))
                    // `cardcheck.cancelAfter=N`: pulsa «Cancelar» a los N segundos.
                    if let seconds = appState.launchState["cardcheck.cancelAfter"].flatMap(Double.init) {
                        try? await Task.sleep(for: .seconds(seconds))
                        session.cancel()
                    }
                }
            }
        }
    }
}

// MARK: - Antes de empezar

/// Qué es, la tarjeta, el tipo de comprobación, qué hacer con lo que tiene y el historial.
struct CardCheckSetupView: View {
    @Bindable var session: CardCheckSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Comprueba que la tarjeta graba y lee bien antes de confiarle una sesión: sin sectores defectuosos, sin capacidad falsa y con su velocidad real.",
                  systemImage: "checkmark.shield")
                .frame(maxWidth: .infinity, alignment: .leading)
                .caobaPanel()
            diskSection
            if let disk = session.selectedDisk {
                modeSection(disk)
                if session.hasContent(disk) { contentSection(disk) }
            }
            CardCheckHistoryView(session: session)
        }
    }

    private var diskSection: some View {
        OptionGroup(title: "Tarjeta") {
            let disks = session.checkableDisks
            if disks.isEmpty {
                Label("Conecta la tarjeta o el lector. Aparecerá aquí sola si está montada (si el Mac no la reconoce, formatéala en la cámara). Los discos y SSD externos no salen: aquí se escribe en la tarjeta.",
                      systemImage: "sdcard")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(disks) { disk in
                    VStack(alignment: .leading, spacing: 2) {
                        ExternalDiskRow(disk: disk, isSelected: disk.id == session.selectedDiskID)
                        if let last = session.lastCheck(of: disk) {
                            CardCheckLastLine(record: last).padding(.leading, 52)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { session.selectedDiskID = disk.id }
                }
            }
        } accessory: {
            Button("Recargar") { session.diskMonitor.reload() }
                .controlSize(.small)
        }
    }

    private func modeSection(_ disk: ExternalDisk) -> some View {
        OptionGroup(title: "Comprobación") {
            Picker("", selection: $session.mode) {
                Text("Completa").tag(F3.Mode.full)
                Text("Rápida").tag(F3.Mode.quick)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            Text(session.mode == .full
                 ? "Escribe y lee todo el espacio. Es la única que garantiza la tarjeta entera y descubre las de capacidad falsa."
                 : "Escribe y lee los primeros 4 GB: da la velocidad real y descubre fallos gordos en un par de minutos, pero no garantiza el resto de la tarjeta.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func contentSection(_ disk: ExternalDisk) -> some View {
        OptionGroup(title: "Lo que hay en la tarjeta") {
            Picker("", selection: $session.eraseFirst) {
                Text("Borrarla y comprobarla entera").tag(true)
                Text("Comprobar solo el espacio libre, sin tocar nada").tag(false)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            Text(session.eraseFirst
                 ? "Se borra todo lo que tiene (te pedirá confirmación). Copia antes lo que quieras conservar."
                 : "F3 solo puede comprobar el espacio libre: lo que ocupan las fotos que ya tiene se queda sin comprobar.")
                .font(.caption).foregroundStyle(session.eraseFirst ? .orange : .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// «Comprobada el 3 dic. 2026: correcta» bajo la tarjeta.
struct CardCheckLastLine: View {
    let record: CardCheckRecord

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: record.verdict.symbol).foregroundStyle(record.verdict.color)
            Text(L("Comprobada el \(record.date.formatted(date: .abbreviated, time: .omitted)): \(record.verdict.title)"))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

// MARK: - Barra de acción

/// Lo que va a tardar y «Comprobar» (con la confirmación de borrar, si toca).
struct CardCheckActionBar: View {
    @Bindable var session: CardCheckSession
    @State private var confirmingErase = false

    var body: some View {
        let disk = session.selectedDisk
        let erase = disk.map { session.eraseFirst && session.hasContent($0) } ?? false
        HStack(spacing: 12) {
            if let problem = session.blockingProblem {
                Label(problem, systemImage: "info.circle").foregroundStyle(.secondary)
            } else if let disk {
                Label(L("Comprobará \(CardCheckFormat.bytes(session.bytesToTest(on: disk, erasing: erase))) · unos \(CardCheckFormat.duration(session.estimatedDuration(on: disk, erasing: erase))) (depende de la tarjeta y el lector)"),
                      systemImage: "clock")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(erase ? "Borrar y comprobar" : "Comprobar") {
                if erase { confirmingErase = true } else { session.start(erase: false) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(session.blockingProblem != nil)
            .fixedSize()
        }
        .font(.callout)
        .caobaPanel()
        .alert(L("¿Borrar «\(disk?.name ?? "")»?"), isPresented: $confirmingErase) {
            Button("Cancelar", role: .cancel) {}
            Button("Borrar y comprobar", role: .destructive) { session.start(erase: true) }
        } message: {
            if let disk {
                Text(L("Se borra todo lo que hay en la tarjeta (\(session.visibleItems(on: disk)) elementos, \(CardCheckFormat.bytes(disk.usedBytes ?? 0)) usados de \(CardCheckFormat.bytes(disk.volumeCapacity ?? disk.size))). No se puede deshacer."))
            }
        }
    }
}

// MARK: - Durante

/// Los pasos, la barra, la velocidad y lo que queda, y «Cancelar».
struct CardCheckProgressView: View {
    let session: CardCheckSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sdcard").foregroundStyle(.secondary)
                Text(session.checkingDisk?.name ?? "").font(.headline)
                Text(session.mode == .full ? "Completa" : "Rápida").foregroundStyle(.secondary)
                Spacer()
                if let start = session.startDate {
                    Text(timerInterval: start...Date.distantFuture, countsDown: false)
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }
            steps
            if case .running(let stage) = session.phase, stage == .writing || stage == .reading {
                ProgressView(value: session.progress?.fraction ?? 0)
                HStack(spacing: 16) {
                    Text((session.progress?.fraction ?? 0).formatted(.percent.precision(.fractionLength(1)))).monospacedDigit()
                    if let speed = session.progress?.bytesPerSecond {
                        Text(verbatim: CardCheckFormat.speed(speed)).monospacedDigit()
                    }
                    if let remaining = session.progress?.remaining {
                        Text(L("quedan \(CardCheckFormat.duration(remaining)) en este paso"))
                    }
                    Spacer()
                }
                .font(.callout).foregroundStyle(.secondary)
            } else {
                ProgressView().progressViewStyle(.linear)
            }
            HStack {
                Text("No saques la tarjeta hasta que acabe. El Mac no se dormirá mientras tanto.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(session.phase == .cancelling ? "Cancelando…" : "Cancelar") { session.cancel() }
                    .disabled(session.phase == .cancelling)
            }
        }
        .caobaPanel()
    }

    /// Borrar (si toca) → Escribir → Leer, con el que está en marcha resaltado.
    private var steps: some View {
        let current: CardCheckSession.Stage? = {
            if case .running(let stage) = session.phase { return stage }
            return nil
        }()
        var all: [(CardCheckSession.Stage, LocalizedStringKey)] = [(.writing, "Escribir"), (.reading, "Leer")]
        if session.erased { all.insert((.erasing, "Borrar"), at: 0) }
        let order: [CardCheckSession.Stage] = [.erasing, .writing, .remounting, .reading, .cleaning]
        let currentIndex = current.flatMap { order.firstIndex(of: $0) } ?? 0
        return HStack(spacing: 6) {
            ForEach(Array(all.enumerated()), id: \.offset) { index, step in
                if index > 0 { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
                let stepIndex = order.firstIndex(of: step.0) ?? 0
                // El paso de volver a montar va con «Leer»; el de limpiar, tras «Leer».
                let active = current == step.0 || (step.0 == .reading && current == .remounting)
                let done = stepIndex < currentIndex && !active
                Label(step.1, systemImage: done ? "checkmark.circle.fill" : (active ? "circle.dotted" : "circle"))
                    .foregroundStyle(active ? Color.accentColor : (done ? .green : .secondary))
                    .fontWeight(active ? .semibold : .regular)
            }
            if current == .cleaning {
                Text("· borrando los ficheros de prueba").foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Después

/// El veredicto en grande, el desglose y el informe de F3.
struct CardCheckFinishedView: View {
    let session: CardCheckSession
    let outcome: CardCheckOutcome
    @State private var showLog = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch outcome {
            case .completed(let record, let log):
                verdict(record)
                details(record)
                logSection(log)
            case .cancelled:
                Label("Comprobación cancelada. Los ficheros de prueba se han borrado de la tarjeta.", systemImage: "xmark.circle")
                    .font(.title3).frame(maxWidth: .infinity, alignment: .leading).caobaPanel()
            case .failed(let message, let log):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.title3)
                    .frame(maxWidth: .infinity, alignment: .leading).caobaPanel()
                if !log.isEmpty { logSection(log) }
            }
            HStack {
                Spacer()
                Button("Comprobar otra tarjeta") { session.reset() }
                    .buttonStyle(.borderedProminent)
            }
            CardCheckHistoryView(session: session)
        }
    }

    private func verdict(_ record: CardCheckRecord) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: record.verdict.symbol)
                .font(.system(size: 44))
                .foregroundStyle(record.verdict.color)
            VStack(alignment: .leading, spacing: 4) {
                Text(record.verdict.headline).font(.title2.bold())
                Text(record.verdict.advice(record)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .caobaPanel()
    }

    private func details(_ record: CardCheckRecord) -> some View {
        OptionGroup(title: "Detalle") {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("Tarjeta", "\(record.volumeName) · \(CardCheckFormat.bytes(record.capacity)) · \(record.connection)")
                row("Comprobado", "\(CardCheckFormat.bytes(record.read.testedBytes)) · \(record.mode.title) · \(record.scope.title)")
                row("Bien", CardCheckFormat.bytes(record.read.okBytes))
                row("Perdido", CardCheckFormat.bytes(record.read.lostBytes))
                if record.read.lostSectors > 0 {
                    row("Corrupto", L("\(CardCheckFormat.bytes(record.read.corruptedSectors * F3.sectorSize)) (\(record.read.corruptedSectors) sectores)"))
                    row("Cambiado", L("\(CardCheckFormat.bytes(record.read.changedSectors * F3.sectorSize)) (\(record.read.changedSectors) sectores)"))
                    row("Sobrescrito", L("\(CardCheckFormat.bytes(record.read.overwrittenSectors * F3.sectorSize)) (\(record.read.overwrittenSectors) sectores)"))
                }
                row("Escritura", record.writeSpeed.map(CardCheckFormat.speed) ?? "—")
                row("Lectura", record.read.averageSpeed.map(CardCheckFormat.speed) ?? "—")
            }
        }
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(verbatim: value).textSelection(.enabled)
        }
    }

    private func logSection(_ log: String) -> some View {
        DisclosureGroup("Informe de F3", isExpanded: $showLog) {
            ScrollView {
                Text(verbatim: log)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 260)
        }
        .caobaPanel()
    }
}

// MARK: - Historial

/// Las comprobaciones hechas, lo más nuevo arriba. Clic derecho para borrar una.
struct CardCheckHistoryView: View {
    let session: CardCheckSession

    var body: some View {
        OptionGroup(title: "Historial") {
            if session.history.records.isEmpty {
                Text("Aquí quedarán las tarjetas que compruebes: cuándo, qué salió y a qué velocidad.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    ForEach(session.history.records) { record in
                        GridRow {
                            Image(systemName: record.verdict.symbol).foregroundStyle(record.verdict.color)
                            Text(record.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                            Text(verbatim: "\(record.volumeName) · \(CardCheckFormat.bytes(record.capacity))")
                            Text(record.verdict.title)
                            Text(verbatim: "\(record.mode.title) · \(CardCheckFormat.bytes(record.read.testedBytes))").foregroundStyle(.secondary)
                            Text(verbatim: "↑ \(record.writeSpeed.map(CardCheckFormat.speed) ?? "—")  ↓ \(record.read.averageSpeed.map(CardCheckFormat.speed) ?? "—")")
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                        .contextMenu {
                            Button("Quitar del historial", role: .destructive) { session.removeFromHistory(record.id) }
                        }
                    }
                }
                .font(.callout)
            }
        }
    }
}

// MARK: - Textos

extension CardCheckVerdict {
    var symbol: String {
        switch self {
        case .ok: return "checkmark.seal.fill"
        case .faulty: return "exclamationmark.triangle.fill"
        case .fakeCapacity: return "xmark.octagon.fill"
        }
    }

    var color: Color {
        switch self {
        case .ok: return .green
        case .faulty: return .orange
        case .fakeCapacity: return .red
        }
    }

    /// Para listas: «correcta», «con fallos», «capacidad falsa».
    var title: String {
        switch self {
        case .ok: return L("correcta")
        case .faulty: return L("con fallos")
        case .fakeCapacity: return L("capacidad falsa")
        }
    }

    var headline: String {
        switch self {
        case .ok: return L("La tarjeta está bien")
        case .faulty: return L("La tarjeta tiene fallos")
        case .fakeCapacity: return L("La tarjeta tiene capacidad falsa")
        }
    }

    func advice(_ record: CardCheckRecord) -> String {
        switch self {
        case .ok:
            let part = record.scope == .freeSpace || record.mode == .quick
                ? L(" Solo se ha comprobado una parte: para garantizarla entera, haz una completa con la tarjeta vacía.") : ""
            return L("Todo lo escrito se ha leído igual. Formatéala en la cámara antes de usarla.") + part
        case .faulty:
            return L("Se han perdido datos al leer lo escrito. No la uses para trabajar. Si es nueva, devuélvela; prueba también con otro lector, por si el fallo es suyo.")
        case .fakeCapacity:
            return L("Dice tener más capacidad de la que tiene: al llenarla, lo nuevo pisa lo de antes y se pierden fotos. No la uses; si es nueva, devuélvela.")
        }
    }
}

extension F3.Mode {
    var title: String { self == .full ? L("Completa") : L("Rápida") }
}

extension CardCheckScope {
    var title: String { self == .wholeCard ? L("toda la tarjeta") : L("solo el espacio libre") }
}

/// Bytes, velocidades y tiempos como se enseñan.
enum CardCheckFormat {
    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    static func speed(_ bytesPerSecond: Double) -> String {
        "\(ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file))/s"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : (seconds >= 60 ? [.minute] : [.second])
        formatter.unitsStyle = .short
        return formatter.string(from: max(1, seconds)) ?? ""
    }
}
