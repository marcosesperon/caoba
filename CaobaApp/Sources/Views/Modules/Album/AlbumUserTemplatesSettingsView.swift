import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CaobaCore

/// Ajustes › Álbumes › Mis plantillas: las composiciones y los álbumes guardados como plantilla,
/// para renombrarlos, borrarlos, y exportarlos o importarlos en un fichero (para otro Mac).
struct AlbumUserTemplatesSettingsView: View {
    @State private var store = AlbumTemplateStore.shared
    /// Plantilla que se renombra (su id, si es de álbum, y el nombre nuevo).
    @State private var renaming: (id: UUID, album: Bool, name: String)?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.compositions.isEmpty && store.albums.isEmpty {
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
                                    id: template.id, album: true)
                            }
                        }
                    }
                    if !store.compositions.isEmpty {
                        Section("Composiciones") {
                            ForEach(store.compositions) { template in
                                row(name: template.name,
                                    detail: (template.scope == .page ? L("Página") : L("Pliego entero")) + " · "
                                        + (template.photoCount == 1 ? L("1 foto") : L("\(template.photoCount) fotos")),
                                    id: template.id, album: false)
                            }
                        }
                    }
                }
                .listStyle(.bordered)
            }
            HStack {
                Button("Importar…") { importFile() }
                Button("Exportar…") { exportFile() }
                    .disabled(store.compositions.isEmpty && store.albums.isEmpty)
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
                    if r.album { store.renameAlbum(r.id, to: name) } else { store.renameComposition(r.id, to: name) }
                }
                renaming = nil
            }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func row(name: String, detail: String, id: UUID, album: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { renaming = (id, album, name) } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless)
                .help("Renombrar")
            Button { if album { store.deleteAlbum(id) } else { store.deleteComposition(id) } } label: { Image(systemName: "trash") }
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
