import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CaobaCore

/// Ajustes › Álbumes › Mis plantillas: las composiciones y los álbumes guardados como plantilla,
/// para renombrarlos, borrarlos, y exportarlos o importarlos en un fichero (para otro Mac).
struct AlbumUserTemplatesSettingsView: View {
    @State private var store = AlbumTemplateStore.shared
    /// Qué se renombra o se borra.
    enum Kind { case album, composition, style }
    /// Plantilla que se renombra (su id, de qué tipo y el nombre nuevo).
    @State private var renaming: (id: UUID, kind: Kind, name: String)?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.compositions.isEmpty && store.albums.isEmpty && store.textStyles.isEmpty {
                ContentUnavailableView {
                    Label("Sin plantillas propias", systemImage: "square.grid.3x2")
                } description: {
                    Text("Guarda una composición desde «Plantilla…» en la pastilla de una página o del pliego, o el álbum entero desde el menú del álbum.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    if !store.albums.isEmpty {
                        Section("Álbumes") {
                            ForEach(store.albums) { template in
                                row(name: template.name,
                                    detail: L("\(template.spreads.count) pliegos") + " · " + AlbumApplyTemplateSize.size(template.spec),
                                    id: template.id, kind: .album)
                            }
                        }
                    }
                    if !store.compositions.isEmpty {
                        Section("Composiciones") {
                            ForEach(store.compositions) { template in
                                row(name: template.name,
                                    detail: (template.scope == .page ? L("Página") : L("Pliego entero")) + " · "
                                        + (template.photoCount == 1 ? L("1 foto") : L("\(template.photoCount) fotos")),
                                    id: template.id, kind: .composition)
                            }
                        }
                    }
                    if !store.textStyles.isEmpty {
                        Section("Estilos de texto") {
                            ForEach(store.textStyles) { saved in
                                row(name: saved.name,
                                    detail: "\(saved.style.fontFamily) · \(Int(saved.style.sizePt.rounded())) pt",
                                    id: saved.id, kind: .style)
                            }
                        }
                    }
                }
                .listStyle(.bordered)
            }
            HStack {
                Button("Importar…") { importFile() }
                Button("Exportar…") { exportFile() }
                    .disabled(store.compositions.isEmpty && store.albums.isEmpty && store.textStyles.isEmpty)
                Spacer()
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(20)
        .alert("Renombrar plantilla", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nombre", text: Binding(get: { renaming?.name ?? "" }, set: { renaming?.name = $0 }))
            Button("Renombrar") {
                if let r = renaming {
                    let name = r.name.trimmingCharacters(in: .whitespaces)
                    switch r.kind {
                    case .album: store.renameAlbum(r.id, to: name)
                    case .composition: store.renameComposition(r.id, to: name)
                    case .style: store.renameTextStyle(r.id, to: name)
                    }
                }
                renaming = nil
            }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func row(name: String, detail: String, id: UUID, kind: Kind) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { renaming = (id, kind, name) } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless)
                .help("Renombrar")
            Button {
                switch kind {
                case .album: store.deleteAlbum(id)
                case .composition: store.deleteComposition(id)
                case .style: store.deleteTextStyle(id)
                }
            } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help("Borrar")
        }
    }

    private func exportFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = L("Plantillas de álbum") + ".json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.exportData().write(to: url, options: .atomic)
            message = L("Plantillas exportadas")
        } catch {
            message = error.localizedDescription
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let added = try store.importData(Data(contentsOf: url))
            message = L("\(added) plantillas importadas")
        } catch {
            message = L("No se pueden leer las plantillas de ese fichero")
        }
    }
}

/// «30 × 30 cm» de unas medidas (la página), para las listas de plantillas.
enum AlbumApplyTemplateSize {
    static func size(_ spec: AlbumSpec) -> String {
        let f = { (mm: Double) in (mm / 10).formatted(.number.precision(.fractionLength(0...1))) }
        return "\(f(spec.pageWidthMM)) × \(f(spec.pageHeightMM)) cm"
    }
}
