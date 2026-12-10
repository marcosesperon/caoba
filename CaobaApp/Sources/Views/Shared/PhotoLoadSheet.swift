import SwiftUI
import AppKit
import CaobaCore

/// Lo que se va a cargar en la lista de fotos (del álbum o del collage).
struct PhotoPendingLoad: Identifiable {
    enum Mode {
        /// Las fotos de una carpeta con una etiqueta de Finder.
        case tag
        /// Todas las fotos de una carpeta.
        case folder
        /// Ficheros arrastrados desde Finder.
        case files([URL])
    }

    let id = UUID()
    let mode: Mode
}

/// El diálogo de cargar fotos en la lista: de dónde (carpeta y etiqueta), si se suman a la lista o
/// la sustituyen, si las de fuera de la sesión se copian o se enlazan, y si entran también en el
/// álbum (o en los collages).
struct PhotoLoadSheet<Model: PhotoListModel>: View {
    @Environment(AppState.self) private var appState
    let model: Model
    let load: PhotoPendingLoad
    let texts: PhotoListTexts
    let dismiss: () -> Void

    @State private var folder: URL?
    @State private var tags: [FinderTag] = []
    @State private var tag = ""
    @State private var replace = false
    @State private var copy = true
    @State private var include = true

    private var album: Model { model }

    /// Ficheros arrastrados que son imágenes.
    private var droppedImages: [URL] {
        guard case .files(let urls) = load.mode else { return [] }
        return urls.filter { SupportedFormats.isImage($0, includingRaw: false) }
    }

    /// Cuántas fotos se van a cargar.
    private var count: Int {
        switch load.mode {
        case .tag: return tags.first { $0.name == tag }?.count ?? 0
        case .folder: return folder.map { album.photos(inFolder: $0).count } ?? 0
        case .files: return droppedImages.count
        }
    }

    private var title: LocalizedStringKey {
        switch load.mode {
        case .tag: return "Cargar las fotos con una etiqueta"
        case .folder: return "Cargar una carpeta"
        case .files: return "Añadir fotos a la lista"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            if case .files = load.mode {
                Text("\(count) fotos arrastradas").foregroundStyle(.secondary)
            } else {
                // La carpeta: por defecto, la de JPG de la sesión.
                HStack {
                    Image(systemName: "folder")
                    Text(folder?.path ?? "—").lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Elegir…") { chooseFolder() }
                }
            }
            if case .tag = load.mode {
                if tags.isEmpty {
                    Text("Ninguna foto de esta carpeta tiene etiquetas de Finder.").foregroundStyle(.secondary)
                } else {
                    // Como en Finder: cada etiqueta con su punto de color.
                    Picker("Etiqueta", selection: $tag) {
                        ForEach(tags, id: \.name) { item in
                            Label {
                                Text(verbatim: "\(item.name) (\(item.count))")
                            } icon: {
                                Image(systemName: item.color == 0 ? "circle" : "circle.fill")
                                    .foregroundStyle(FinderTagDot.color(item.color))
                            }
                            .tag(item.name)
                        }
                    }
                }
            } else if case .folder = load.mode {
                Text("\(count) fotos en la carpeta").foregroundStyle(.secondary)
            }
            if !album.photoList.isEmpty {
                Picker("La lista", selection: $replace) {
                    Text("Añadir a la lista").tag(false)
                    Text("Sustituir la lista").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if !album.outsideSession(droppedImages).isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Las de fuera de la sesión", selection: $copy) {
                        Text("Copiar a la sesión").tag(true)
                        Text("Enlazar donde están").tag(false)
                    }
                    .pickerStyle(.segmented)
                    Text(copy ? texts.copyHelp
                              : "No ocupan más espacio, pero si mueves el fichero o el disco no está, la foto saldrá como no encontrada.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // En el Slideshow lo que entra en la lista entra en el vídeo: no hay nada que elegir.
            if !model.listIsVideo {
                Toggle(texts.loadInclude, isOn: $include)
            }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Cargar") { apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(count == 0)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear {
            folder = appState.sourceFolder
            refreshTags()
        }
        .onChange(of: folder) { refreshTags() }
    }

    private func refreshTags() {
        guard case .tag = load.mode, let folder else { return }
        tags = album.tags(inFolder: folder)
        if !tags.contains(where: { $0.name == tag }) { tag = tags.first?.name ?? "" }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        if panel.runModal() == .OK, let url = panel.url { folder = url }
    }

    private func apply() {
        switch load.mode {
        case .tag:
            guard let folder else { return }
            let color = tags.first { $0.name == tag }?.color ?? 0
            album.addToList(album.photos(inFolder: folder, tag: tag), replace: replace, include: include, origin: .tag(tag, color: color))
        case .folder:
            guard let folder else { return }
            album.addToList(album.photos(inFolder: folder), replace: replace, include: include, origin: .folder(folder.lastPathComponent))
        case .files:
            album.addToList(album.importFiles(droppedImages, copy: copy), replace: replace, include: include, origin: .manual)
        }
        dismiss()
    }
}

/// El punto de color de una etiqueta de Finder.
struct FinderTagDot: View {
    let color: Int

    /// Los colores de Finder por su número (0 sin color).
    static func color(_ number: Int) -> Color {
        switch number {
        case 1: return .gray
        case 2: return .green
        case 3: return .purple
        case 4: return .blue
        case 5: return .yellow
        case 6: return .red
        case 7: return .orange
        default: return .secondary
        }
    }

    var body: some View {
        Circle()
            .fill(color == 0 ? Color.clear : Self.color(color))
            .overlay(Circle().strokeBorder(color == 0 ? Color.secondary : .clear, lineWidth: 1))
            .frame(width: 8, height: 8)
    }
}
