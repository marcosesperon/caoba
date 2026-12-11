import SwiftUI
import CaobaCore

/// La lista de las fotos de la carpeta de arriba (Procesador, Marca de agua, Metadatos y
/// Renombrador), con el mismo aspecto que la de Álbum, Collage, Slideshow y Contact Sheet: rejilla
/// de miniaturas (`PhotoTile`) con check verde en las marcadas y fondo rojo en las demás, tamaño de
/// miniatura abajo y lupa para el visor.
///
/// La selección (`AppState.excludedNames`) y el orden son de la ventana: los comparten los cuatro
/// módulos. Arrastrar una miniatura sobre otra la pone delante o detrás y el orden pasa a manual
/// (guardado en la carpeta, `fileOrder`).
struct FileListView: View {
    @Environment(AppState.self) private var appState
    /// Si se pasa, pulsar una miniatura la elige (ficha de Metadatos) en lugar de marcarla; se
    /// marca con el círculo del check, el clic derecho o el visor.
    var selection: Binding<URL?>? = nil
    /// Nombres que llevan un punto indicador (por ejemplo, con cambios pendientes).
    var markedNames: Set<String> = []
    /// Con `false` la lista va sin bloque propio, para quien ya la mete en uno.
    var framed = true
    /// Foto abierta en el visor (con Anterior / Siguiente y su casilla).
    @State private var viewerTarget: PhotoViewerTarget?
    /// Orden automático pendiente de confirmar (se pierde el orden manual).
    @State private var pendingSort: SortMode?
    /// Tamaño de las miniaturas: el mismo que el de las otras listas de fotos.
    @AppStorage("album.thumbSize") private var thumbSize = 70.0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Si la cabecera no cabe en una fila, los controles bajan a una segunda.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    countText
                    Spacer()
                    controls
                }
                VStack(alignment: .leading, spacing: 6) {
                    countText
                    HStack { controls; Spacer() }
                }
            }
            Text(selection == nil
                 ? "Pulsa una foto para marcarla o desmarcarla; arrástrala sobre otra para cambiar el orden"
                 : "Pulsa una foto para ver su ficha; el círculo de arriba la marca o desmarca. Arrástrala sobre otra para cambiar el orden")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbSize + 14), spacing: 0)], spacing: 6) {
                    ForEach(Array(appState.files.enumerated()), id: \.element.id) { index, file in
                        tile(file, index: index)
                    }
                }
                .padding(.vertical, 2)
            }
            .overlay { emptyState }
            // Abajo a la derecha, el tamaño de las miniaturas (como en Finder).
            HStack(spacing: 6) {
                Spacer()
                Image(systemName: "photo").font(.system(size: 9)).foregroundStyle(.secondary)
                Slider(value: $thumbSize, in: 50.0...300.0)
                    .controlSize(.mini)
                    .frame(width: 110)
                    .help("Tamaño de las miniaturas")
                Image(systemName: "photo").font(.system(size: 14)).foregroundStyle(.secondary)
            }
        }
        .modifier(OptionalPanel(enabled: framed))
        .sheet(item: $viewerTarget) { target in PhotoViewerSheet(target: target) }
        // Para capturas y pruebas: `--state preview.photo=3` abre el visor en la tercera foto en cuanto hay lista.
        .task(id: appState.files.count) {
            guard let n = appState.launchState["preview.photo"].flatMap(Int.init), appState.files.indices.contains(n - 1) else { return }
            // Un respiro para que la ventana termine de aparecer: una hoja pedida antes se pierde.
            try? await Task.sleep(for: .seconds(1))
            if viewerTarget == nil { viewerTarget = PhotoViewerTarget(index: n - 1) }
        }
        .confirmationDialog(pendingSort == .date ? "¿Ordenar por fecha?" : "¿Ordenar por nombre?",
                            isPresented: Binding(get: { pendingSort != nil }, set: { if !$0 { pendingSort = nil } })) {
            Button("Ordenar") { if let mode = pendingSort { appState.sortAutomatically(by: mode) }; pendingSort = nil }
        } message: {
            Text("Se perderá el orden que hiciste a mano arrastrando las fotos.")
        }
    }

    // MARK: - Cabecera

    /// «12 de 40 marcadas».
    private var countText: some View {
        Text("\(appState.checkedCount) de \(appState.files.count) marcadas")
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
    }

    /// Ordenar, orientación y «Todas / Ninguna».
    private var controls: some View {
        @Bindable var state = appState
        let allChecked = appState.checkedCount == appState.files.count && !appState.files.isEmpty
        return HStack(spacing: 8) {
            Menu {
                // Salir de Manual pide confirmación (se pierde el orden hecho a mano).
                let manual = appState.isManualOrder, byDate = appState.sortMode == .date
                Button { sort(.name) } label: { Label("Ordenar por nombre", systemImage: !manual && !byDate ? "checkmark" : "") }
                Button { sort(.date) } label: { Label("Ordenar por fecha de disparo", systemImage: !manual && byDate ? "checkmark" : "") }
                if manual {
                    Divider()
                    Label("Orden manual (arrastrando)", systemImage: "checkmark")
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(appState.files.isEmpty)
            .help("Cómo se ordena la lista: por nombre o por fecha de disparo; arrastrando, a mano")
            Picker("", selection: $state.orientationFilter) {
                Text("Todas").tag(OrientationFilter.all)
                Text("Horizontales").tag(OrientationFilter.horizontal)
                Text("Verticales").tag(OrientationFilter.vertical)
            }
            .labelsHidden()
            .fixedSize()
            .help("Qué fotos se ven: todas, solo las horizontales o solo las verticales")
            Button(allChecked ? "Ninguna" : "Todas") { appState.setAllChecked(!allChecked) }
                .controlSize(.small)
                .fixedSize()
                .disabled(appState.files.isEmpty)
        }
    }

    /// Por nombre o fecha; desde Manual, primero se confirma.
    private func sort(_ mode: SortMode) {
        if appState.isManualOrder { pendingSort = mode } else { appState.sortAutomatically(by: mode) }
    }

    // MARK: - Miniaturas

    private func tile(_ file: ScannedFile, index: Int) -> some View {
        let checked = !appState.excludedNames.contains(file.name)
        let toggle = { appState.toggle(file) }
        return PhotoTile(url: file.url, size: thumbSize, chosen: checked,
                         selected: selection?.wrappedValue == file.url,
                         marked: markedNames.contains(file.name),
                         onToggleCheck: selection == nil ? nil : toggle,
                         onViewer: { viewerTarget = PhotoViewerTarget(index: index) })
            .modifier(ReorderDropTarget(width: thumbSize + 4) { payload, after in move(payload, onto: file, after: after) })
            .contentShape(Rectangle())
            .onTapGesture {
                if let selection { selection.wrappedValue = file.url } else { toggle() }
            }
            .contextMenu {
                Button(checked ? "Quitar de la selección" : "Incluir en la selección", action: toggle)
            }
            .draggable("file:" + file.name)
            .help(file.size.map { "\(file.name) · \($0.width) × \($0.height)" } ?? file.name)
    }

    /// Soltar una miniatura de esta lista delante o detrás de otra: el orden pasa a manual.
    private func move(_ payload: String, onto target: ScannedFile, after: Bool) -> Bool {
        guard payload.hasPrefix("file:") else { return false }
        let name = String(payload.dropFirst(5))
        guard name != target.name, let from = appState.files.firstIndex(where: { $0.name == name }),
              let to = appState.files.firstIndex(where: { $0.name == target.name }) else { return false }
        // `move(fromOffsets:toOffset:)` cuenta el destino antes de quitar la que se mueve.
        appState.moveFiles(from: IndexSet(integer: from), to: after ? to + 1 : to)
        return true
    }

    /// Los avisos de lista vacía: sin carpeta, carpeta de la sesión por crear o sin imágenes.
    @ViewBuilder private var emptyState: some View {
        if appState.sessionLacksFinals {
            // Con sesión no se elige carpeta: lo que falta es crear la suya.
            ContentUnavailableView("Sin carpeta", systemImage: "folder", description: Text("Crea arriba la carpeta \(appState.sessions.layout.finalsFolder) de la sesión."))
        } else if appState.sourceFolder == nil {
            ContentUnavailableView("Sin carpeta", systemImage: "folder", description: Text("Elige una sesión o una carpeta de fotos arriba."))
        } else if appState.files.isEmpty && !appState.isScanning {
            ContentUnavailableView("Carpeta vacía", systemImage: "photo.on.rectangle", description: Text("No hay imágenes compatibles en esta carpeta."))
        }
    }
}

/// Bloque común solo si se pide (la lista puede ir dentro de otro bloque).
private struct OptionalPanel: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.caobaPanel(padding: 8) } else { content }
    }
}

/// Soltar una miniatura sobre otra: delante o detrás según el lado, con una barra que lo enseña.
private struct ReorderDropTarget: ViewModifier {
    let width: CGFloat
    let perform: @MainActor (String, Bool) -> Bool
    @State private var side: HorizontalEdge?

    func body(content: Content) -> some View {
        content
            .onDrop(of: [.text], delegate: ReorderDropDelegate(width: width, side: $side, perform: perform))
            .overlay(alignment: side == .trailing ? .trailing : .leading) {
                if side != nil {
                    Capsule().fill(Color.accentColor)
                        .frame(width: 4)
                        .padding(.vertical, 2)
                        .allowsHitTesting(false)
                }
            }
    }
}

private struct ReorderDropDelegate: DropDelegate {
    let width: CGFloat
    @Binding var side: HorizontalEdge?
    let perform: @MainActor (String, Bool) -> Bool

    func dropEntered(info: DropInfo) { update(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { side = nil }

    func performDrop(info: DropInfo) -> Bool {
        let after = info.location.x > width / 2
        side = nil
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? NSString else { return }
            let payload = String(text)
            Task { @MainActor in _ = perform(payload, after) }
        }
        return true
    }

    private func update(_ info: DropInfo) {
        let wanted: HorizontalEdge = info.location.x > width / 2 ? .trailing : .leading
        if side != wanted { side = wanted }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
