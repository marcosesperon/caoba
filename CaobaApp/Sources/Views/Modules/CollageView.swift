import SwiftUI
import CaobaCore

/// Una posición de la secuencia de collages: plantilla elegida y foco por celda.
struct SequenceItem: Identifiable, Equatable {
    var id = UUID()
    var templateID: String
    var focusPoints: [CGPoint?]
    /// Celdas cuyo foco ha ajustado el usuario a mano (no se pisan al "Ajustar foco").
    var manualCells: Set<Int> = []
    /// Segundos que se mantiene el collage completo en el slideshow; `nil` = valor global.
    var hold: Double? = nil
    /// Con «Mantener las proporciones»: este collage llena el 100 % aunque una foto se aleje mucho
    /// de su proporción («Estirar» del editor).
    var stretch = false

    var template: CollageTemplate? { CollageTemplates.template(id: templateID) }
}

/// Módulo Collage: los collages y carruseles de Instagram con nombre de la sesión
/// (`CollageBoardView`), montados como el álbum.
struct CollageView: View {
    var body: some View {
        CollageBoardView()
            // Ocupando todo el sitio: así lo de dentro (también el aviso de «sin collages») queda centrado.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Opciones de logo compartidas por Collage y Contact Sheet.
struct LogoOptionsGroup: View {
    @Binding var url: URL?
    @Binding var position: OverlayPosition
    @Binding var size: Double
    @Binding var opacity: Double

    var body: some View {
        OptionGroup(title: "Logo") {
            HStack {
                Text(url?.lastPathComponent ?? String(localized: "Sin logo"))
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                Button("Elegir…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.png, .jpeg]
                    if panel.runFromStartFolder() == .OK { url = panel.url }
                }
                if url != nil { Button("Quitar") { url = nil } }
            }
            if url != nil {
                LabeledRow("Posición") {
                    Picker("", selection: $position) {
                        Text("Abajo derecha").tag(OverlayPosition.bottomRight)
                        Text("Abajo izquierda").tag(OverlayPosition.bottomLeft)
                        Text("Arriba derecha").tag(OverlayPosition.topRight)
                        Text("Arriba izquierda").tag(OverlayPosition.topLeft)
                        Text("Centro").tag(OverlayPosition.center)
                    }
                    .labelsHidden()
                }
                LabeledSlider(title: "Tamaño", value: $size, in: 1...100, step: 1) { Text("\(Int(size)) %") }
                LabeledSlider(title: "Opacidad", value: $opacity, in: 0...100, step: 1) { Text("\(Int(opacity)) %") }
            }
        }
    }
}

/// Editor de enfoque: la plantilla a tamaño grande, cada foto se arrastra
/// dentro de su celda. Permite cambiar de collage y de plantilla.
struct FocusEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Binding var sequence: [SequenceItem]
    let rows: [CollageRow]
    @State var index: Int
    /// Opciones reales de salida, para la vista «Resultado».
    let options: CollageOptions
    var includeOverlap = false
    /// «Mantener las proporciones» activa (sale el botón «Estirar» de este collage).
    var fitGap: Double? = nil
    @State private var showTemplates = false
    @State private var showResult = false

    /// «Estirar» un collage de la secuencia.
    private func setStretch(_ on: Bool, for id: UUID) {
        guard let i = sequence.firstIndex(where: { $0.id == id }) else { return }
        sequence[i].stretch = on
    }

    private var row: CollageRow? { rows.indices.contains(index) ? rows[index] : nil }
    private var item: SequenceItem? { row.flatMap { r in sequence.first { $0.id == r.id } } }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button { index -= 1 } label: { Image(systemName: "chevron.left") }.disabled(index <= 0)
                Text("Collage \(index + 1) de \(rows.count)").font(.headline)
                Button { index += 1 } label: { Image(systemName: "chevron.right") }.disabled(index >= rows.count - 1)
                CollageViewModePicker(showResult: $showResult).padding(.leading, 8)
                Spacer()
                // Con «Mantener las proporciones», este collage puede llenar el 100 % aunque una foto
                // se aleje mucho de su proporción (solo en las plantillas de rejilla).
                if fitGap != nil, let row, let template = CollageTemplates.template(id: item?.templateID ?? ""), CollagePrintFit.canFit(template) {
                    Toggle("Estirar", isOn: Binding(get: { item?.stretch ?? false }, set: { on in setStretch(on, for: row.id) }))
                        .toggleStyle(.button)
                        .help("Llena todo el collage aunque alguna foto se recorte más de la cuenta")
                }
                if !showResult {
                    Toggle("Cambiar plantilla", isOn: $showTemplates).toggleStyle(.button)
                    Button("Centrar celdas") { resetFocus() }
                }
            }
            HStack(spacing: 12) {
                if let row, let item {
                    if showResult {
                        CollageResultView(row: row, options: options)
                            .background(Color(nsColor: .windowBackgroundColor))
                    } else {
                        TemplateView(template: row.template, files: row.files, focusPoints: item.focusPoints, gap: 4) { cell, point in
                            updateFocus(cell: cell, point: point)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .windowBackgroundColor))
                    }
                } else {
                    ContentUnavailableView("Sin collage", systemImage: "square.grid.2x2")
                }
                if showTemplates, !showResult, let row {
                    VStack(alignment: .leading) {
                        Text("Plantillas de \(row.template.photos) fotos").font(.callout).foregroundStyle(.secondary)
                        TemplatePicker(templates: CollageTemplates.filter(photos: row.template.photos, includeOverlap: includeOverlap), selected: [row.template.id], markUnfittable: fitGap != nil) { template in
                            changeTemplate(template)
                        }
                    }
                    .frame(width: 240)
                }
            }
            Text(showResult
                 ? "Así quedará el collage con las opciones de salida actuales. Vuelve a «Encuadre» para corregir cualquier foto."
                 : "Arrastra cada foto para encuadrarla. Los encuadres manuales se conservan al usar «Ajustar foco».")
                .font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Hecho") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(16)
        .frame(minWidth: 900, minHeight: 620)
        .onAppear {
            // Para capturas desde línea de comandos: `--state collage.editor=result` abre en «Resultado».
            if appState.launchState["collage.editor"] == "result" { showResult = true }
        }
    }

    private func updateFocus(cell: Int, point: CGPoint) {
        guard let row, let i = sequence.firstIndex(where: { $0.id == row.id }), sequence[i].focusPoints.indices.contains(cell) else { return }
        sequence[i].focusPoints[cell] = point
        sequence[i].manualCells.insert(cell)
    }

    private func resetFocus() {
        guard let row, let i = sequence.firstIndex(where: { $0.id == row.id }) else { return }
        sequence[i].focusPoints = Array(repeating: nil, count: row.template.photos)
        sequence[i].manualCells = []
    }

    private func changeTemplate(_ template: CollageTemplate) {
        guard let row, let i = sequence.firstIndex(where: { $0.id == row.id }) else { return }
        sequence[i].templateID = template.id
        sequence[i].focusPoints = Array(repeating: nil, count: template.photos)
        sequence[i].manualCells = []
    }
}
