import SwiftUI
import CaobaCore

/// Módulo Álbum: maqueta de álbumes por pliegos. Arriba el álbum abierto (con sus ajustes),
/// a la izquierda las fotos de la carpeta para meterlas o sacarlas, en el centro el pliego en
/// grande y abajo la fila de pliegos y la tira de fotos en el orden del álbum.
struct AlbumView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openSettings) private var openSettings
    /// El deshacer de la ventana: el álbum apunta en él cada cambio (⌘Z, ⇧⌘Z, Edición › Deshacer).
    @Environment(\.undoManager) private var undoManager
    @State private var types = AlbumTypeStore.shared

    @State private var showNewAlbum = false
    /// El diálogo de «Otra distribución».
    @State private var showShuffle = false
    @State private var showSettings = false
    @State private var renameText: String?
    @State private var confirmDelete = false

    private var album: AlbumWorkspace { appState.album }
    /// Lo que ocupa la fila de pliegos (se mide; el pliego se lleva el resto).
    @State private var bottomBlockHeight: CGFloat = 250

    var body: some View {
        Group {
            if album.document == nil && album.names.isEmpty {
                if types.types.isEmpty { noTypes } else { noAlbums }
            } else if let document = album.document {
                VStack(spacing: 12) {
                    header(document)
                        .caobaPanel(padding: 8)
                    // Cada zona en su bloque, como en los demás módulos, y ocupando todo el alto
                    // aunque el álbum esté vacío. A la izquierda, la lista de fotos de arriba abajo;
                    // a la derecha, el pliego en grande y debajo la fila de pliegos.
                    // La fila de pliegos ocupa su alto justo y no se agranda (no caben más filas):
                    // todo lo que sobra es para el pliego. Se mide lo que ocupa y el pliego se lleva
                    // el resto, con un alto fijo (el `HSplitView` no se apaña solo y se desbordaba).
                    GeometryReader { geo in
                        HSplitView {
                            AlbumPhotoPicker()
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                .caobaPanel()
                                .padding(.trailing, 6)
                                .frame(minWidth: 230, idealWidth: 270, maxWidth: 380)
                            VStack(spacing: 12) {
                                AlbumSpreadEditor(document: document)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .caobaPanel()
                                    .frame(height: max(300, geo.size.height - bottomBlockHeight - 12))
                                AlbumBottomBlock(document: document)
                                    .frame(maxWidth: .infinity, alignment: .top)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .caobaPanel()
                                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomBlockHeight = $0 }
                            }
                            .padding(.leading, 6)
                            .frame(minWidth: 440)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    AlbumExportBar(document: document)
                }
            } else {
                // Hay álbumes pero ninguno abierto (falló al abrir).
                noAlbums
            }
        }
        .sheet(isPresented: $showNewAlbum) { NewAlbumSheet() }
        .sheet(isPresented: $showShuffle) { AlbumShuffleSheet(isPresented: $showShuffle) }
        .alert("Renombrar álbum", isPresented: Binding(get: { renameText != nil }, set: { if !$0 { renameText = nil } })) {
            TextField("Nombre", text: Binding(get: { renameText ?? "" }, set: { renameText = $0 }))
            Button("Renombrar") { if let text = renameText { album.rename(to: text) } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog(Text("¿Borrar el álbum «\(album.name ?? "")»?"), isPresented: $confirmDelete) {
            Button("Mover a la Papelera", role: .destructive) { album.deleteCurrent() }
        } message: {
            Text("Su carpeta, con lo exportado dentro, va a la Papelera.")
        }
        .alert("Álbum", isPresented: Binding(get: { album.lastError != nil }, set: { if !$0 { album.lastError = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(album.lastError ?? "")
        }
        .onDisappear { album.flushSave() }
        .onAppear { album.undoManager = undoManager }
        .onChange(of: undoManager) { album.undoManager = undoManager }
        .task { await applyLaunchState() }
    }

    /// Para capturas y pruebas: `--state album.demo=1` crea un álbum con todas las fotos (si la
    /// carpeta no tiene ninguno) con el primer tipo, y `--state album.spread=N` va al pliego N.
    private func applyLaunchState() async {
        let state = appState.launchState
        // Primero, que la carpeta esté leída (sus fotos y su carpeta de álbumes).
        for _ in 0..<40 where album.library == nil || appState.files.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
        if state["album.demo"] != nil, album.names.isEmpty, let type = types.types.first {
            album.create(named: "Alex & Sofía", type: type)
            // `album.demo=empty` lo deja sin fotos (para ver el álbum recién creado).
            if state["album.demo"] != "empty" { album.toggleAll() }
        }
        // `album.pick=N`: marca una a una las N últimas fotos de la carpeta, de la más nueva a la más
        // antigua (para ver que la tira sigue el orden en que se eligen).
        if let n = state["album.pick"].flatMap(Int.init) {
            for file in appState.files.sorted(by: { $0.captureDate > $1.captureDate }).prefix(n) {
                album.toggle(file.name)
                for _ in 0..<40 where album.isRelayouting { try? await Task.sleep(for: .milliseconds(100)) }
            }
        }
        if state["album.shuffle"] == "sheet" { showShuffle = true }
        if let spread = state["album.spread"].flatMap(Int.init) {
            // Se espera al análisis de caras, que rehace el reparto al acabar.
            for _ in 0..<40 where album.pendingAnalysis > 0 { try? await Task.sleep(for: .milliseconds(250)) }
            // `album.spread=0` es la portada.
            album.selectedSpread = spread == 0 ? AlbumExport.coverIndex : max(0, spread - 1)
        }
    }

    // MARK: - Sin tipos o sin álbumes

    private var noTypes: some View {
        ContentUnavailableView {
            Label("Primero, un tipo de álbum", systemImage: "book")
        } description: {
            Text("Los tipos de álbum guardan las medidas del laboratorio: tamaño de página, sangrado, margen de seguridad, franja del lomo y número de pliegos. Se crean en Ajustes › Álbumes.")
        } actions: {
            Button("Abrir Ajustes › Álbumes") {
                UserDefaults.standard.set("albums", forKey: Preferences.settingsTabKey)
                openSettings()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var noAlbums: some View {
        ContentUnavailableView {
            Label("Sin álbumes en esta sesión", systemImage: "book")
        } description: {
            Text("Crea un álbum a partir de uno de tus tipos. Cada sesión puede tener varios: por localizaciones, por personas o versiones.")
        } actions: {
            Button("Nuevo álbum…") { showNewAlbum = true }
                .buttonStyle(.borderedProminent)
        }
    }

    // MARK: - Cabecera

    private func header(_ document: AlbumDocument) -> some View {
        HStack(spacing: 10) {
            Picker("Álbum", selection: Binding(get: { album.name }, set: { album.open($0) })) {
                ForEach(album.names, id: \.self) { Text($0).tag(Optional($0)) }
            }
            .labelsHidden()
            .fixedSize()
            Button { showNewAlbum = true } label: { Image(systemName: "plus") }
                .help("Nuevo álbum")
            undoButtons
            Menu {
                Button("Duplicar") { album.duplicate() }
                Button("Renombrar…") { renameText = album.name }
                Divider()
                Button("Borrar…", role: .destructive) { confirmDelete = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Button { showSettings = true } label: { Label("Ajustes del álbum", systemImage: "slider.horizontal.3") }
                .popover(isPresented: $showSettings, arrowEdge: .bottom) {
                    AlbumSettingsPopover(spec: document.spec, typeName: document.typeName) { album.updateSpec($0) }
                }
            Text(summary(document))
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            // Del álbum entero: cómo se reparte y el botón para repartirlo.
            layoutControls(document)
            if album.isRelayouting {
                ProgressView().controlSize(.small)
                Text("Repartiendo…").font(.caption).foregroundStyle(.secondary)
            } else if album.pendingAnalysis > 0 {
                ProgressView().controlSize(.small)
                Text("Analizando caras: faltan \(album.pendingAnalysis)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// «Reparto automático» y «Repartir»: son del álbum entero, así que van en su cabecera.
    private func layoutControls(_ document: AlbumDocument) -> some View {
        HStack(spacing: 10) {
            Toggle("Reparto automático", isOn: Binding(get: { document.autoLayout }, set: { album.setAutoLayout($0) }))
                .toggleStyle(.checkbox)
                .fixedSize()
                .help("Marcada, cada cambio vuelve a repartir el álbum solo. Desmarcada, lo maquetado no se mueve hasta pulsar «Repartir».")
            // Con cambios sin repartir, un punto naranja delante (dentro del menú no se ve).
            if document.pendingLayout {
                Circle().fill(Color.orange).frame(width: 8, height: 8)
                    .help("Hay cambios sin repartir")
            }
            Menu {
                Button("Otra distribución…") { showShuffle = true }
                    .disabled(document.spreads.isEmpty)
                Divider()
                Button("Quitar los números de fotos fijados a mano") { album.forgetRequestedCounts() }
                Button("Quitar todos los candados") { album.unlockAll() }
            } label: {
                Label("Repartir", systemImage: "wand.and.stars")
            } primaryAction: {
                album.autoLayoutAll()
            }
            .fixedSize()
            .help("Reparte todo el álbum con sus pliegos, respetando los candados, las fotos fijadas y las fotos pedidas en cada pliego")
        }
        .disabled(album.isRelayouting || document.spreads.isEmpty && document.photos.isEmpty)
    }

    /// ↶ ↷: deshacer y rehacer el último cambio del álbum (lo mismo que ⌘Z y ⇧⌘Z).
    private var undoButtons: some View {
        // `undoToken` cambia con cada paso: así los botones se encienden y apagan a tiempo.
        let _ = album.undoToken
        let canUndo = undoManager?.canUndo ?? false
        let canRedo = undoManager?.canRedo ?? false
        return HStack(spacing: 2) {
            Button { album.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!canUndo || album.isRelayouting)
                .help(canUndo ? (undoManager?.undoMenuItemTitle ?? "") : L("Nada que deshacer"))
            Button { album.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!canRedo || album.isRelayouting)
                .help(canRedo ? (undoManager?.redoMenuItemTitle ?? "") : L("Nada que rehacer"))
        }
    }

    /// «30 × 30 cm · 12 pliegos · 64 fotos».
    private func summary(_ document: AlbumDocument) -> String {
        let size = "\(AlbumSpecPreview.cm(document.spec.pageWidthMM)) × \(AlbumSpecPreview.cm(document.spec.pageHeightMM)) cm"
        return L("\(size) · \(document.spreads.count) pliegos · \(document.photos.count) fotos")
    }
}

// MARK: - Álbum nuevo

/// Nombre y tipo del álbum nuevo.
private struct NewAlbumSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var types = AlbumTypeStore.shared
    @State private var name = ""
    @State private var typeID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Nuevo álbum").font(.headline)
            LabeledRow("Nombre") {
                TextField("", text: $name, prompt: Text("Por ejemplo, Novios"))
                    .labelsHidden().frame(width: 240)
            }
            LabeledRow("Tipo") {
                Picker("", selection: $typeID) {
                    ForEach(types.types) { Text($0.name).tag(Optional($0.id)) }
                }
                .labelsHidden().frame(width: 240)
            }
            Text("El álbum se queda con una copia de las medidas del tipo: si luego cambias el tipo, este álbum no cambia.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Crear") {
                    if let type = types.type(id: typeID) {
                        appState.album.create(named: name.trimmingCharacters(in: .whitespaces), type: type)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(typeID == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear { typeID = typeID ?? types.types.first?.id }
    }
}

// MARK: - Ajustes del álbum

/// Las medidas del álbum abierto (empiezan siendo una copia de las de su tipo).
private struct AlbumSettingsPopover: View {
    @State var spec: AlbumSpec
    let typeName: String
    let onChange: (AlbumSpec) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Ajustes de este álbum").font(.headline)
                if !typeName.isEmpty {
                    Text("Creado con el tipo «\(typeName)». Los cambios solo afectan a este álbum.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                AlbumSpecForm(spec: $spec)
            }
            .padding(16)
        }
        .frame(width: 600, height: 560)
        .onChange(of: spec) { onChange(spec) }
    }
}

// MARK: - Fotos de la carpeta (y la tira del álbum)

/// Todas las fotos de la carpeta en una sola lista: las del álbum, marcadas y en el orden de la
/// tira (el que usa el reparto); las demás, atenuadas en su sitio. El círculo mete o saca la foto;
/// pulsar en la foto lleva a su pliego. Arrastrando: entre dos fotos entra en ese pliego (una más
/// allí y una menos en el suyo), encima de otra se cambian el sitio, y a una casilla o a un pliego
/// como siempre.
private struct AlbumPhotoPicker: View {
    @Environment(AppState.self) private var appState
    /// Foto abierta en grande (con la lupa de la esquina de la miniatura).
    @State private var viewerTarget: PhotoViewerTarget?
    /// Miniatura con el ratón encima, para enseñar la lupa.
    @State private var hovered: String?
    /// Lo que se ilumina mientras se arrastra: una franja entre fotos o una foto.
    @State private var targetGap: Int?
    @State private var targetPhoto: String?
    /// Soltada en el límite entre dos pliegos: a cuál va (se pregunta).
    @State private var boundaryDrop: BoundaryDrop?
    /// Tamaño de las miniaturas (pt), con el control de abajo, como en Finder. Se recuerda.
    @AppStorage("album.thumbSize") private var thumbSize = 70.0
    static let thumbSizes = 50.0...160.0
    /// Foto elegida en la lista (pulsando en ella): con la tecla Borrar sale de la lista.
    @State private var listSelected: String?
    @FocusState private var listFocused: Bool
    /// Lo que se va a cargar en la lista (abre el diálogo).
    @State private var pendingLoad: AlbumPendingLoad?
    /// Se están arrastrando ficheros desde Finder sobre la lista.
    @State private var finderTargeted = false

    struct BoundaryDrop: Identifiable {
        let photo: String
        /// Hueco de la tira (no de la lista).
        let gap: Int
        let before: Int
        let after: Int
        var id: String { photo + "\(gap)" }
    }

    /// La foto que se arrastra, venga de la lista, de la carpeta o de una casilla.
    private func dragged(_ items: [String]) -> String? {
        items.lazy.compactMap { item -> String? in
            for prefix in ["album:", "folder:"] where item.hasPrefix(prefix) { return String(item.dropFirst(prefix.count)) }
            return nil
        }.first
    }

    var body: some View {
        let album = appState.album
        let document = album.document
        let photos = document?.photos ?? []
        let inAlbum = Set(photos)
        let list = album.photoList
        let files = Dictionary(appState.files.enumerated().map { ($1.name, (index: $0, url: $1.url)) }, uniquingKeysWith: { a, _ in a })
        let spreadOf = spreadIndexByPhoto
        let fixed = album.fixedPhotos
        let unplaced = document?.unplacedPhotos ?? []
        // La foto de la casilla seleccionada en el pliego en grande.
        let selectedPhoto = album.selectedCell.flatMap { id in album.piece(album.selectedSpread)?.layout.cells.first { $0.id == id }?.photo }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Fotos del álbum").font(.headline)
                Spacer()
                // De dónde salen las fotos de la lista: cargar, volver a los JPG o vaciar.
                Menu {
                    Button("Cargar las fotos con la etiqueta…") { pendingLoad = AlbumPendingLoad(mode: .tag) }
                    Button("Cargar una carpeta…") { pendingLoad = AlbumPendingLoad(mode: .folder) }
                    Divider()
                    Button("Volver a los JPG de la sesión") { album.followSessionJPG() }
                        .disabled(document?.listFollowsFolder ?? true)
                    Button("Vaciar la lista") { album.clearList() }
                        .disabled(list.isEmpty)
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Cargar fotos en la lista (una etiqueta de Finder o una carpeta), volver a los JPG de la sesión o vaciarla. También puedes arrastrar fotos desde Finder.")
                Menu {
                    Button("Ordenar por nombre") { album.sortList(byDate: false) }
                    Button("Ordenar por fecha de disparo") { album.sortList(byDate: true) }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(list.isEmpty)
                .help("Ordenar toda la lista (las fotos de pliegos con candado no se mueven)")
                Button(inAlbum.count == list.count && !inAlbum.isEmpty ? "Ninguna" : "Todas") { album.toggleAll() }
                    .controlSize(.small)
                    .disabled(list.isEmpty)
            }
            HStack(spacing: 4) {
                Text("\(inAlbum.count) de \(list.count) en el álbum · \(originText(album.listOrigin))")
                // Cargada por una etiqueta de color: su punto, como en Finder.
                if case .tag(_, let color)? = album.listOrigin, color != 0 { FinderTagDot(color: color) }
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text("El círculo mete o saca la foto; arrástrala entre dos para llevarla a ese pliego, encima de otra para cambiarles el sitio, o a una casilla")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbSize + 14), spacing: 0)], spacing: 6) {
                        ForEach(Array(list.enumerated()), id: \.element) { index, name in
                            HStack(spacing: 0) {
                                gap(index)
                                thumbnail(name, url: files[name]?.url, chosen: inAlbum.contains(name),
                                          inSelected: spreadOf[name] == album.selectedSpread, fixed: fixed.contains(name),
                                          unplaced: unplaced.contains(name), selected: selectedPhoto == name || listSelected == name,
                                          spread: spreadOf[name], viewerIndex: files[name]?.index)
                            }
                            .id(name)
                        }
                        HStack(spacing: 0) {
                            gap(list.count)
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .overlay {
                    if list.isEmpty {
                        Text("La lista está vacía. Carga una etiqueta o una carpeta con el botón de la carpeta, o arrastra fotos desde Finder.")
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .padding()
                    }
                }
                // Ficheros desde Finder: se añaden a la lista (con el diálogo).
                .dropDestination(for: URL.self) { urls, _ in
                    let files = urls.filter(\.isFileURL)
                    guard !files.isEmpty else { return false }
                    pendingLoad = AlbumPendingLoad(mode: .files(files))
                    return true
                } isTargeted: { finderTargeted = $0 }
                .overlay {
                    if finderTargeted {
                        RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 3)
                    }
                }
                // Con una foto elegida en la lista, la tecla Borrar la quita de la lista.
                .focusable()
                .focused($listFocused)
                .focusEffectDisabled()
                .onDeleteCommand {
                    guard let photo = listSelected else { return }
                    listSelected = nil
                    album.removeFromList([photo])
                }
                // Al cambiar de pliego, la lista va hasta sus fotos.
                .onChange(of: album.selectedSpread) {
                    guard let doc = album.document, doc.spreads.indices.contains(album.selectedSpread),
                          let first = doc.spreads[album.selectedSpread].photos.min(by: { (photos.firstIndex(of: $0) ?? 0) < (photos.firstIndex(of: $1) ?? 0) })
                    else { return }
                    withAnimation { proxy.scrollTo(first, anchor: .center) }
                }
            }
            // Abajo a la derecha, el tamaño de las miniaturas (como en Finder).
            HStack(spacing: 6) {
                Spacer()
                Image(systemName: "photo").font(.system(size: 9)).foregroundStyle(.secondary)
                Slider(value: $thumbSize, in: Self.thumbSizes)
                    .controlSize(.mini)
                    .frame(width: 110)
                    .help("Tamaño de las miniaturas")
                Image(systemName: "photo").font(.system(size: 14)).foregroundStyle(.secondary)
            }
        }
        .sheet(item: $pendingLoad) { load in
            AlbumLoadSheet(load: load) { pendingLoad = nil }
        }
        .sheet(item: $viewerTarget) { target in
            // En el visor, la casilla mete o saca la foto del álbum.
            PhotoViewerSheet(target: target, inclusion: ("En el álbum",
                                                         { appState.album.contains($0.name) },
                                                         { appState.album.toggle($0.name) }))
        }
        .confirmationDialog(Text("¿A qué pliego va la foto?"), isPresented: Binding(get: { boundaryDrop != nil }, set: { if !$0 { boundaryDrop = nil } }),
                            presenting: boundaryDrop) { drop in
            Button(L("Al final del pliego \(drop.before + 1)")) { album.insertFromStrip(drop.photo, gap: drop.gap, into: drop.before) }
            Button(L("Al principio del pliego \(drop.after + 1)")) { album.insertFromStrip(drop.photo, gap: drop.gap, into: drop.after) }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("La has soltado entre dos pliegos. Ese pliego tendrá una foto más y el de donde sale, una menos.")
        }
    }

    /// Una miniatura con sus marcas: el círculo (arriba a la derecha) mete o saca la foto, «sin
    /// colocar» arriba a la izquierda, el candado abajo a la izquierda y la lupa (con el ratón
    /// encima) abajo a la derecha. Detrás, el color de la app si es del pliego que se ve; con un
    /// borde de ese color si es la de la casilla seleccionada.
    private func thumbnail(_ name: String, url: URL?, chosen: Bool, inSelected: Bool, fixed: Bool,
                           unplaced: Bool, selected: Bool, spread: Int?, viewerIndex: Int?) -> some View {
        let album = appState.album
        let missing = album.missingPhotos.contains(name)
        return ThumbnailView(url: url ?? folderURL(name), maxPixelSize: thumbSize > 100 ? 400 : 200, displaySize: thumbSize)
            .opacity(chosen ? 1 : 0.55)
            .overlay {
                // El fichero no está (disco desconectado, fichero movido…).
                if missing {
                    Image(systemName: "questionmark.folder.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white, .red)
                        .help(L("No se encuentra el fichero: \(name)"))
                }
            }
            .overlay(alignment: .topTrailing) {
                Button { album.toggle(name) } label: {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(chosen ? Color.accentColor : .white)
                        .shadow(radius: 1)
                        .padding(3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(chosen ? "Sacar del álbum" : "Meter en el álbum")
            }
            .overlay(alignment: .topLeading) {
                // Sin colocar (a mano, hasta el siguiente reparto).
                if unplaced {
                    Image(systemName: "questionmark.circle.fill").font(.system(size: 11))
                        .foregroundStyle(.white, .orange)
                        .padding(3)
                }
            }
            .overlay(alignment: .bottomLeading) {
                // Fijada (o en un pliego con candado): no se mueve al reordenar.
                if fixed {
                    Image(systemName: "lock.fill").font(.system(size: 9))
                        .padding(2).background(.ultraThinMaterial, in: Circle())
                        .padding(3)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if hovered == name, let viewerIndex {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(.black.opacity(0.55), in: Circle())
                        .contentShape(Circle())
                        .onTapGesture { viewerTarget = PhotoViewerTarget(index: viewerIndex) }
                        .help("Ver en grande")
                        .padding(3)
                }
            }
            .onHover { inside in hovered = inside ? name : (hovered == name ? nil : hovered) }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 5).fill(inSelected ? Color.accentColor.opacity(0.35) : .clear))
            .overlay {
                if unplaced {
                    RoundedRectangle(cornerRadius: 5).strokeBorder(Color.orange, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                // La de la casilla seleccionada (o donde se va a soltar): borde del color de la app.
                if targetPhoto == name || selected {
                    RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
            .contentShape(Rectangle())
            // Pulsar en la foto lleva a su pliego; meterla o sacarla es solo con el círculo.
            .onTapGesture {
                listSelected = name
                listFocused = true
                if let spread { album.selectedSpread = spread }
            }
            .contextMenu {
                Button(chosen ? "Quitar del álbum" : "Meter en el álbum") { album.toggle(name) }
                Button("Quitar de la lista") { album.removeFromList([name]) }
            }
            .draggable((chosen ? "album:" : "folder:") + name)
            // Encima de otra foto: se cambian el sitio (ver `exchangeInList`).
            .dropDestination(for: String.self) { items, _ in
                guard let moving = dragged(items), moving != name else { return false }
                album.exchangeInList(moving, name)
                return true
            } isTargeted: { inside in
                if inside { targetPhoto = name } else if targetPhoto == name { targetPhoto = nil }
            }
            .help(unplaced ? L("\(AlbumPhotoRef.displayName(name)) · sin colocar: suéltala en una casilla o pulsa «Repartir»")
                           : (AlbumPhotoRef.displayName(name) == name ? name : "\(AlbumPhotoRef.displayName(name)) · \(name)"))
    }

    /// Franja fina delante de la foto `index` de la lista: soltar aquí la mete en el pliego de las
    /// fotos de los lados (en el límite entre dos, pregunta). Entre fotos que no están en el
    /// álbum, solo cambia de sitio.
    private func gap(_ index: Int) -> some View {
        ZStack {
            Color.clear
            Capsule().fill(targetGap == index ? Color.accentColor : .clear).frame(width: 3, height: thumbSize - 8)
        }
        .frame(width: 10, height: thumbSize + 4)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            guard let photo = dragged(items) else { return false }
            drop(photo, inGap: index)
            return true
        } isTargeted: { inside in
            if inside { targetGap = index } else if targetGap == index { targetGap = nil }
        }
    }

    private func drop(_ photo: String, inGap index: Int) {
        let album = appState.album
        guard let doc = album.document else { return }
        let list = album.photoList
        let inAlbum = doc.photos.contains(photo)
        let left = list[..<min(index, list.count)].last { $0 != photo }
        let right = list[min(index, list.count)...].first { $0 != photo }
        // Una foto de fuera soltada entre fotos de fuera: solo cambia de sitio.
        if !inAlbum && ![left, right].contains(where: { $0.map(doc.photos.contains) ?? false }) {
            album.moveInList(photo, toGap: index)
            return
        }
        let stripGap = AlbumOrder.stripGap(index, in: list, photos: doc.photos)
        let spreads = album.stripGapSpreads(stripGap, moving: photo)
        switch (spreads.before, spreads.after) {
        case let (before?, after?) where before != after:
            boundaryDrop = BoundaryDrop(photo: photo, gap: stripGap, before: before, after: after)
        case let (before?, _):
            album.insertFromStrip(photo, gap: stripGap, into: before)
        case let (nil, after?):
            album.insertFromStrip(photo, gap: stripGap, into: after)
        default:
            // Entre fotos sin colocar: cambia de sitio (y si era de fuera, entra en el álbum ahí).
            album.moveInList(photo, toGap: index, include: !inAlbum)
        }
    }

    /// De dónde sale la lista, para la cabecera.
    private func originText(_ origin: AlbumListOrigin?) -> String {
        switch origin {
        case .sessionJPG?: return L("JPG de la sesión")
        case .folder(let name)?: return L("carpeta «\(name)»")
        case .tag(let tag, _)?: return L("etiqueta «\(tag)»")
        case .manual?: return L("fotos añadidas a mano")
        case .mixed?: return L("varias procedencias")
        case nil: return L("lista vacía")
        }
    }

    private func folderURL(_ name: String) -> URL {
        appState.album.url(of: name) ?? URL(fileURLWithPath: "/").appendingPathComponent(name)
    }

    /// En qué pliego está cada foto, para resaltar las del pliego que se ve.
    private var spreadIndexByPhoto: [String: Int] {
        var result: [String: Int] = [:]
        for (i, spread) in (appState.album.document?.spreads ?? []).enumerated() {
            for photo in spread.photos { result[photo] = i }
        }
        return result
    }
}

// MARK: - Pliego en grande

/// El pliego elegido, que se retoca a mano, y sus controles: navegación y número de fotos
/// arriba; candado, otras composiciones, igualar, ajustar a las fotos y plantillas abajo.
private struct AlbumSpreadEditor: View {
    @Environment(AppState.self) private var appState
    let document: AlbumDocument

    @State private var selectedCell: UUID?
    @State private var croppingCell: UUID?
    /// «Otras composiciones» del pliego que se ve (se calculan al pedirlas).
    @State private var alternatives: [AlbumSpreadLayout] = []
    @State private var alternativesKey = ""
    @State private var alternativeIndex = -1
    @State private var showTemplates = false
    /// Reglas del pliego (las dibuja `SpreadEditorCanvas`, que lee la misma preferencia).
    @AppStorage(SpreadRulers.preferenceKey) private var showRulers = true

    var body: some View {
        let album = appState.album
        // La pieza que se ve: un pliego o la portada (`AlbumExport.coverIndex`, delante del 1).
        let index = max(album.firstPiece, min(album.selectedSpread, max(0, document.spreads.count - 1)))
        let isCover = index == AlbumExport.coverIndex
        VStack(spacing: 8) {
            if document.spreads.isEmpty && !isCover {
                ContentUnavailableView {
                    Label("Sin fotos en el álbum", systemImage: "photo.on.rectangle.angled")
                } description: {
                    Text("Marca a la izquierda las fotos que van al álbum. CAOBA las reparte en pliegos según su formato, sus caras y el momento en que se hicieron.")
                }
            } else {
                let spread = album.piece(index) ?? AlbumSpread()
                let spec = album.spec(ofPiece: index) ?? document.spec
                let glued = document.singleSide(ofSpread: index).map { $0 == .left ? AlbumPageSide.right : .left }
                SpreadEditorCanvas(spreadIndex: index, spread: spread, document: document, spec: spec, glued: glued,
                                   selectedCell: $selectedCell, croppingCell: $croppingCell)
                    .padding(.horizontal, 8)
                    .disabled(album.isRelayouting)
                // Los controles del pliego, en su propio bloque (con otro fondo y borde) para que no
                // se mezclen con el pliego. Todo en una fila y casi todo solo con icono, para dejarle
                // el máximo alto al pliego; lo que hace cada botón va en su ayuda al pasar el ratón.
                // Se queda con el primero de estos que quepa a lo ancho: una fila con icono y texto;
                // la misma con textos cortos; una fila solo con iconos; o, si la ventana es muy
                // estrecha, dos filas de iconos.
                ViewThatFits(in: .horizontal) {
                    spreadRow(spread: spread, index: index, spec: spec, isCover: isCover, mode: .full)
                    spreadRow(spread: spread, index: index, spec: spec, isCover: isCover, mode: .short)
                    spreadRow(spread: spread, index: index, spec: spec, isCover: isCover, mode: .icons)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            navigation(spread: spread, index: index, mode: .icons)
                            Spacer(minLength: 0)
                            rulersToggle
                            statusIcon(spread: spread, isCover: isCover)
                        }
                        spreadTools(spread: spread, index: index, spec: spec, isCover: isCover, mode: .icons)
                    }
                }
                .controlSize(.small)
                .disabled(album.isRelayouting)
                .caobaPanel(padding: 8, fill: Color(nsColor: .underPageBackgroundColor), border: Color(nsColor: .separatorColor))
                // Los globos de ayuda de la fila (rojos y rápidos); por fuera del panel, que recorta.
                .caobaTipHost()
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: album.selectedSpread) { selectedCell = nil; croppingCell = nil }
        // La lista de fotos marca con un borde la foto de la casilla seleccionada.
        .onChange(of: selectedCell, initial: true) { album.selectedCell = selectedCell }
        .task { await applyLaunchState() }
    }

    /// Para capturas y pruebas, después de `album.spread`: `--state album.alternative=N` aplica la
    /// composición N de la lista, `album.lockPhoto=1` fija la primera foto y `album.crop=1` entra
    /// en el encuadre de la primera casilla (con `album.zoom=1.6`, ampliada).
    private func applyLaunchState() async {
        let state = appState.launchState
        guard state["album.alternative"] != nil || state["album.crop"] != nil || state["album.lockPhoto"] != nil
                || state["album.bleed"] != nil || state["album.export"] != nil || state["album.retoggle"] != nil
                || state["album.undo"] != nil || state["album.manualtest"] != nil || state["album.emptytest"] != nil || state["album.celltest"] != nil || state["album.striptest"] != nil || state["album.count"] != nil || state["album.addone"] != nil || state["album.swaptest"] != nil
                || state["album.spreadBleed"] != nil || state["album.shuffle"] != nil || state["album.free"] != nil
                || state["album.movecol"] != nil || state["album.gap"] != nil
                || state["album.ratios"] != nil || state["album.stripdrop"] != nil
                || state["album.fit"] != nil || state["album.template"] != nil || state["album.exclude"] != nil
                || state["album.exchange"] != nil || state["album.listgap"] != nil
                || state["album.loadfolder"] != nil || state["album.loadtag"] != nil
                || state["album.importfile"] != nil || state["album.removelist"] != nil else { return }
        // Se espera a que acaben el análisis y el reparto (y a que `album.spread` elija el pliego).
        try? await Task.sleep(for: .seconds(2))
        for _ in 0..<60 where appState.album.pendingAnalysis > 0 || appState.album.isRelayouting { try? await Task.sleep(for: .milliseconds(250)) }
        try? await Task.sleep(for: .milliseconds(500))
        let album = appState.album
        let index = album.selectedSpread
        guard album.piece(index) != nil else { return }
        if let n = state["album.alternative"].flatMap(Int.init) {
            let options = album.alternatives(forSpread: index)
            if options.indices.contains(n - 1) { album.setLayout(options[n - 1], forSpread: index) }
        }
        // `album.manualtest=1`: en manual, saca la primera foto, añade un pliego y pide 2 fotos
        // en el pliego que se ve (para ver lo pendiente antes de repartir).
        if state["album.manualtest"] != nil, let doc = album.document {
            album.setAutoLayout(false)
            if let first = doc.photos.first { album.toggle(first) }
            album.changeSpreadCount(by: 1)
            album.setPhotoCount(2, forSpread: max(0, index))
            if state["album.manualtest"] == "repartir" {
                album.autoLayoutAll()
                for _ in 0..<60 where album.isRelayouting { try? await Task.sleep(for: .milliseconds(250)) }
            }
        }
        // `album.emptytest=1`: en manual, añade un pliego vacío, le pone 3 casillas y (con `=drop`)
        // le suelta la última foto de la tira. Con `=free`, lo pasa a libre antes de soltársela.
        if let mode = state["album.emptytest"] {
            album.setAutoLayout(false)
            album.changeSpreadCount(by: 1)
            let target = album.selectedSpread
            if mode == "free" {
                album.makeFree(target)
                if let last = album.document?.photos.last { album.dropOnSpread(last, index: target) }
            } else {
                album.setPhotoCount(3, forSpread: target)
            }
            if mode == "drop", let last = album.document?.photos.last {
                album.dropOnSpread(last, index: target)
            }
        }
        // `album.celltest=empty|remove|merge`: en manual, saca la primera foto del pliego que se ve
        // (deja su casilla vacía) y luego la quita o la fusiona con la primera vecina posible.
        if let mode = state["album.celltest"], let spread = album.piece(index), let first = spread.layout.cells.first {
            album.setAutoLayout(false)
            if let photo = first.photo { album.toggle(photo) }
            switch mode {
            case "remove": album.cellAction(.remove, cell: first.id, inSpread: index)
            case "merge":
                if let side = AlbumMergeSide.allCases.first(where: { album.canMerge(cell: first.id, side: $0, inSpread: index) }) {
                    album.cellAction(.merge(side), cell: first.id, inSpread: index)
                }
            default: break
            }
            selectedCell = first.id
        }
        // `album.striptest=1`: en manual, quita el pliego que se ve (sus fotos quedan sin colocar) y
        // lleva en la tira la primera de ellas delante de la primera foto del pliego siguiente.
        if state["album.striptest"] != nil {
            album.setAutoLayout(false)
            album.changeSpreadCount(by: -1)
            if let doc = album.document, let moving = doc.photos.first(where: { doc.unplacedPhotos.contains($0) }),
               doc.spreads.indices.contains(album.selectedSpread), let target = doc.spreads[album.selectedSpread].photos.first,
               let from = doc.photos.firstIndex(of: moving), let to = doc.photos.firstIndex(of: target) {
                album.movePhotos(from: IndexSet(integer: from), to: to)
            }
            // `=twice`: otra «?» entre la 1.ª y la 2.ª foto de ese pliego (que ya tiene candado).
            if state["album.striptest"] == "twice", let doc = album.document,
               let moving = doc.photos.first(where: { doc.unplacedPhotos.contains($0) }),
               doc.spreads.indices.contains(album.selectedSpread), doc.spreads[album.selectedSpread].photos.count > 1,
               let from = doc.photos.firstIndex(of: moving),
               let to = doc.photos.firstIndex(of: doc.spreads[album.selectedSpread].photos[1]) {
                album.movePhotos(from: IndexSet(integer: from), to: to)
            }
        }
        // `album.addone=1`: marca la foto más antigua que aún no está en el álbum.
        if state["album.addone"] != nil,
           let file = appState.files.sorted(by: { $0.captureDate < $1.captureDate }).first(where: { !album.contains($0.name) }) {
            album.toggle(file.name)
        }
        // `album.swaptest=1`: intercambia la primera foto del pliego 1 con la primera del 2.
        if state["album.swaptest"] != nil, let doc = album.document, doc.spreads.count > 1,
           let a = doc.spreads[0].photos.first, let b = doc.spreads[1].photos.first {
            album.swapPhotos(a, b)
        }
        // `album.count=N`: pide N fotos en el pliego que se ve.
        if let n = state["album.count"].flatMap(Int.init) { album.setPhotoCount(n, forSpread: index) }
        // `album.undo=N`: deshace N pasos (para probar el deshacer).
        if let steps = state["album.undo"].flatMap(Int.init) {
            try? await Task.sleep(for: .milliseconds(300))
            for _ in 0..<steps { album.undo() }
        }
        if state["album.lockPhoto"] != nil, let cell = album.piece(index)?.layout.cells.first {
            album.togglePhotoLock(cell: cell.id, inSpread: index)
        }
        // `album.retoggle=1`: «Ninguna» y luego «Todas», como al probarlo a mano.
        if state["album.retoggle"] != nil {
            album.toggleAll()
            for _ in 0..<60 where album.isRelayouting { try? await Task.sleep(for: .milliseconds(250)) }
            album.toggleAll()
            for _ in 0..<60 where album.isRelayouting { try? await Task.sleep(for: .milliseconds(250)) }
        }
        if state["album.bleed"] != nil, let layout = album.piece(index)?.layout, let cell = layout.cells.first {
            album.setLayout(layout.updatingCell(cell.id) { $0.bleed = true }, forSpread: index)
        }
        // `album.shuffle=cutsAndLayouts|layoutsOnly|order`: «Otra distribución» de todo el álbum (el
        // orden mezcla dentro de cada momento). Con `sheet`, solo se abre el diálogo (lo hace `AlbumView`).
        if let shuffle = state["album.shuffle"] {
            if let mode = AlbumShuffle.Mode(rawValue: shuffle) {
                album.anotherDistribution(mode: mode, mixing: .withinMoments, fromCurrent: false)
            }
        }
        // `album.free=1`: pasa el pliego a libre y, para ver cómo queda, saca la primera foto medio
        // fuera por la izquierda y monta la segunda sobre la primera.
        if state["album.free"] != nil {
            album.makeFree(index)
            if let items = album.piece(index)?.layout.freeItems, items.count >= 2 {
                var layout = album.piece(index)!.layout
                let a = items[0].rect, b = items[1].rect
                layout = layout.settingFreeRect(items[0].cell.id, a.offsetBy(dx: -a.width / 2, dy: 20))
                layout = layout.settingFreeRect(items[1].cell.id, CGRect(x: a.midX - 30, y: a.midY, width: b.width * 0.8, height: b.height * 0.8))
                album.setLayout(layout, forSpread: index)
                selectedCell = items[1].cell.id
            }
        }
        // `album.stripdrop=1`: suelta en la tira la primera foto del pliego 3 entre la primera y la
        // segunda del pliego 1 (como arrastrándola entre ellas).
        if state["album.stripdrop"] != nil, let doc = album.document, doc.spreads.count > 2,
           let photo = doc.spreads[2].photos.first, doc.spreads[0].photos.count > 1,
           let gap = doc.photos.firstIndex(of: doc.spreads[0].photos[1]) {
            album.insertFromStrip(photo, gap: gap, into: 0)
        }
        // `album.exclude=N,M…`: saca del álbum esas fotos de la lista (empezando en 1), para ver
        // las atenuadas en su sitio.
        if let numbers = state["album.exclude"] {
            let list = album.photoList
            for n in numbers.split(separator: ",").compactMap({ Int($0) }) where list.indices.contains(n - 1) { album.toggle(list[n - 1]) }
            // Sacar una foto reparte de nuevo: se espera a que acabe (mientras, no se retoca).
            for _ in 0..<60 where album.isRelayouting { try? await Task.sleep(for: .milliseconds(250)) }
        }
        // Cargar en la lista, como con el diálogo (metiéndolas también en el álbum):
        // `album.loadfolder=Carpeta,replace|add` (una subcarpeta de la de origen),
        // `album.loadtag=Etiqueta[,replace]` (de la carpeta de origen) e `album.importfile=/ruta,copy|link`.
        // `album.removelist=N` quita de la lista la foto N.
        let waitRelayout = { for _ in 0..<60 where album.isRelayouting { try? await Task.sleep(for: .milliseconds(250)) } }
        if let value = state["album.loadfolder"], let base = appState.sourceFolder {
            let parts = value.split(separator: ",").map(String.init)
            album.addToList(album.photos(inFolder: base.appendingPathComponent(parts[0])), replace: parts.last == "replace",
                            include: true, origin: .folder(parts[0]))
            await waitRelayout()
        }
        if let value = state["album.loadtag"], let base = appState.sourceFolder {
            let parts = value.split(separator: ",").map(String.init)
            let tag = parts[0]
            let color = album.tags(inFolder: base).first { $0.name == tag }?.color ?? 0
            album.addToList(album.photos(inFolder: base, tag: tag), replace: parts.last == "replace", include: true, origin: .tag(tag, color: color))
            await waitRelayout()
        }
        if let value = state["album.importfile"] {
            let parts = value.split(separator: ",").map(String.init)
            album.addToList(album.importFiles([URL(fileURLWithPath: parts[0])], copy: parts.last == "copy"),
                            replace: false, include: true, origin: .manual)
            await waitRelayout()
        }
        if let n = state["album.removelist"].flatMap(Int.init), album.photoList.indices.contains(n - 1) {
            album.removeFromList([album.photoList[n - 1]])
            await waitRelayout()
        }
        // `album.exchange=A,B`: suelta la foto A de la lista encima de la B (como arrastrándola).
        if let pair = state["album.exchange"]?.split(separator: ",").compactMap({ Int($0) }), pair.count == 2 {
            let list = album.photoList
            if list.indices.contains(pair[0] - 1), list.indices.contains(pair[1] - 1) { album.exchangeInList(list[pair[0] - 1], list[pair[1] - 1]) }
        }
        // `album.listgap=N,G`: suelta la foto N de la lista en el hueco G (delante de la foto G),
        // dentro del pliego de la foto de antes.
        if let pair = state["album.listgap"]?.split(separator: ",").compactMap({ Int($0) }), pair.count == 2, let doc = album.document {
            let list = album.photoList
            if list.indices.contains(pair[0] - 1) {
                let photo = list[pair[0] - 1]
                let gap = AlbumOrder.stripGap(pair[1] - 1, in: list, photos: doc.photos)
                if let target = album.stripGapSpreads(gap, moving: photo).before { album.insertFromStrip(photo, gap: gap, into: target) }
            }
        }
        // `album.ratios=1`: cambia «mantener las proporciones» en el pliego que se ve.
        if state["album.ratios"] != nil { album.toggleSpreadPrintRatios(index) }
        // `album.template=N`: aplica al pliego entero la plantilla N (de todas las de su número de fotos).
        if let n = state["album.template"].flatMap(Int.init), let count = album.piece(index)?.layout.cells.count {
            let templates = AlbumTemplates.all(photos: count)
            if templates.indices.contains(n - 1) { album.apply(templates[n - 1], to: .full, inSpread: index) }
        }
        // `album.fit=1`: pulsa «Ajustar a las fotos» en el pliego que se ve.
        if state["album.fit"] != nil { album.fitToPhotos(forSpread: index) }
        // `album.gap=N`: separación de N mm en el pliego que se ve.
        if let gap = state["album.gap"].flatMap(Double.init) { album.setSpreadGap(gap, forSpread: index) }
        // `album.movecol=1`: lleva la columna de la primera casilla un paso a la derecha.
        if state["album.movecol"] != nil, let first = album.piece(index)?.layout.cells.first {
            album.moveBranch(cell: first.id, axis: .columns, step: 1, inSpread: index)
        }
        // `album.spreadBleed=1`: cambia el pliego que se ve entre a sangre y con margen.
        if state["album.spreadBleed"] != nil { album.toggleSpreadBleed(index) }
        // `--state album.export=all` (o el número de un pliego) exporta sin el aviso de ampliación.
        if let what = state["album.export"] {
            album.export(only: what == "all" ? nil : Int(what).map { $0 - 1 })
        }
        if state["album.crop"] != nil, let cell = album.piece(index)?.layout.cells.first {
            if let zoom = state["album.zoom"].flatMap(Double.init), let layout = album.piece(index)?.layout {
                album.setLayout(layout.updatingCell(cell.id) { $0.zoom = zoom }, forSpread: index)
            }
            selectedCell = cell.id
            croppingCell = cell.id
        }
    }

    private func navigation(spread: AlbumSpread, index: Int, mode: AlbumToolMode) -> some View {
        let album = appState.album
        // A mano, el número pedido se ve aunque aún no se haya repartido («5 fotos, pendiente»).
        // En un pliego vacío maquetado a mano cuentan sus casillas.
        let shown = spread.layout.cells.contains { $0.photo == nil } ? spread.layout.cells.count : spread.photos.count
        let count = spread.manualCount ?? shown
        let countPending = spread.manualCount.map { $0 != shown } ?? false
        let isCover = index == AlbumExport.coverIndex
        return HStack(spacing: 10) {
            Button { album.selectedSpread = max(album.firstPiece, index - 1) } label: { Image(systemName: "chevron.left") }
                .disabled(index <= album.firstPiece)
                .keyboardShortcut(.leftArrow, modifiers: [])
                .caobaTip("Pliego anterior (←)")
            Group {
                if isCover { Text("Portada") } else { Text("Pliego \(index + 1) de \(document.spreads.count)") }
            }
            .monospacedDigit()
            Button { album.selectedSpread = min(document.spreads.count - 1, index + 1) } label: { Image(systemName: "chevron.right") }
                .disabled(index >= document.spreads.count - 1)
                .keyboardShortcut(.rightArrow, modifiers: [])
                .caobaTip("Pliego siguiente (→)")
            if !isCover {
                Divider().frame(height: 16)
                Stepper(value: Binding(get: { max(count, 1) }, set: { album.setPhotoCount($0, forSpread: index) }),
                        in: 1...(document.singleSide(ofSpread: index) == nil ? 12 : 6)) {
                    HStack(spacing: 4) {
                        Text(count == 1 ? LocalizedStringKey("1 foto") : LocalizedStringKey("\(count) fotos"))
                            .monospacedDigit()
                            // Siempre el ancho del más largo: las flechas no se mueven al ir pulsando.
                            .fixedWidth(like: Text("\(12) fotos"))
                        if countPending {
                            Text("(pendiente)").foregroundStyle(.orange)
                        }
                    }
                }
                .fixedSize()
                .caobaTip(document.autoLayout
                      ? LocalizedStringKey("Cambia cuántas fotos lleva este pliego: lo recoloca y las demás corren a los siguientes")
                      : LocalizedStringKey("Pide cuántas fotos lleva este pliego; se aplica al pulsar «Repartir»"))
                Divider().frame(height: 16)
                Button { album.changeSpreadCount(by: 1) } label: { toolLabel("Añadir pliego", short: "Añadir", systemImage: "plus.rectangle.on.rectangle", mode: mode) }
                    .caobaTip(tip("Añadir pliego", document.autoLayout
                          ? "Añade un pliego al álbum y reparte de nuevo las fotos entre todos (los que tienen candado no se tocan)"
                          : "Añade un pliego en blanco detrás de este; las fotos se reparten al pulsar «Repartir»"))
                Button { album.changeSpreadCount(by: -1) } label: { toolLabel("Quitar pliego", short: "Quitar", systemImage: "minus.rectangle", mode: mode) }
                    .caobaTip(tip("Quitar pliego", document.autoLayout
                          ? "Quita este pliego y reparte sus fotos entre los demás (los que tienen candado no se tocan)"
                          : "Quita este pliego; sus fotos quedan sin colocar hasta pulsar «Repartir»"))
                    .disabled(document.spreads.count <= 1)
            }
        }
    }

    /// La etiqueta de un botón de la fila del pliego, con más o menos texto según `mode`.
    @ViewBuilder
    private func toolLabel(_ name: LocalizedStringKey, short: LocalizedStringKey?, systemImage: String, mode: AlbumToolMode) -> some View {
        switch mode {
        case .full:
            Label(name, systemImage: systemImage).labelStyle(.titleAndIcon)
        case .short:
            if let short {
                Label(short, systemImage: systemImage).labelStyle(.titleAndIcon)
            } else {
                Label(name, systemImage: systemImage).labelStyle(.iconOnly)
            }
        case .icons:
            Label(name, systemImage: systemImage).labelStyle(.iconOnly)
        }
    }

    /// La ayuda de un botón que solo enseña el icono: su nombre y, detrás, lo que hace. Se juntan
    /// dos textos que ya están traducidos, así no hace falta traducir cada frase entera otra vez.
    private func tip(_ name: LocalizedStringKey, _ detail: LocalizedStringKey) -> Text {
        Text(name).bold() + Text(verbatim: " — ") + Text(detail)
    }

    /// Enseña u oculta las reglas del pliego (se recuerda).
    private var rulersToggle: some View {
        Button { showRulers.toggle() } label: {
            Label("Reglas", systemImage: "ruler")
                .labelStyle(.iconOnly)
                .foregroundStyle(showRulers ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.borderless)
        .accessibilityValue(showRulers ? Text("Activadas") : Text("Desactivadas"))
        .caobaTip(tip("Reglas", "Enseña u oculta las reglas en cm alrededor del pliego (el 0 es la línea de corte)."))
    }

    /// La fila entera del pliego, con más o menos texto en los botones según `mode`.
    private func spreadRow(spread: AlbumSpread, index: Int, spec: AlbumSpec, isCover: Bool, mode: AlbumToolMode) -> some View {
        HStack(spacing: 10) {
            navigation(spread: spread, index: index, mode: mode)
            // En la portada con una sola foto no hay herramientas: sin separador suelto.
            if !isCover || !appState.album.coverIsSinglePhoto {
                Divider().frame(height: 16)
            }
            spreadTools(spread: spread, index: index, spec: spec, isCover: isCover, mode: mode)
            Spacer(minLength: 0)
            rulersToggle
            statusIcon(spread: spread, isCover: isCover)
        }
    }

    /// Las herramientas del pliego, o las de la portada si es ella.
    @ViewBuilder
    private func spreadTools(spread: AlbumSpread, index: Int, spec: AlbumSpec, isCover: Bool, mode: AlbumToolMode) -> some View {
        if isCover {
            coverTools(mode: mode)
        } else {
            tools(spread: spread, index: index, spec: spec, mode: mode)
        }
    }

    private func tools(spread: AlbumSpread, index: Int, spec: AlbumSpec, mode: AlbumToolMode) -> some View {
        let album = appState.album
        // La lista de otras composiciones vale mientras no cambien las fotos ni el número de casillas.
        let key = spread.id.uuidString + spread.photos.joined(separator: "|") + "#\(spread.layout.cells.count)"
        let browsing = alternativesKey == key && alternativeIndex >= 0
        return HStack(spacing: 10) {
            Button { album.toggleSpreadLock(index) } label: {
                toolLabel(spread.locked ? "Con candado" : "Sin candado", short: nil, systemImage: spread.locked ? "lock.fill" : "lock.open", mode: mode)
            }
            .caobaTip(tip(spread.locked ? "Con candado" : "Sin candado",
                      "Con candado, la cascada y «Repartir automáticamente» no tocan este pliego. Se pone solo al retocarlo."))
            // Fotos a sangre o con margen blanco en este pliego (empieza con lo del álbum).
            Button { album.toggleSpreadBleed(index) } label: {
                toolLabel(spec.fullBleed ? "A sangre" : "Con margen", short: spec.fullBleed ? "A sangre" : "Con margen",
                          systemImage: spec.fullBleed ? "rectangle.fill" : "rectangle.inset.filled", mode: mode)
            }
            .caobaTip(tip(spec.fullBleed ? "A sangre" : "Con margen",
                          spec.fullBleed ? "Las fotos de este pliego llegan hasta el filo. Pulsa para dejarlas con margen blanco."
                                         : "Las fotos de este pliego quedan dentro del margen de seguridad. Pulsa para llevarlas hasta el filo."))
            // Separación entre fotos de este pliego (empieza con la del álbum).
            Stepper(value: Binding(get: { spec.gapMM }, set: { album.setSpreadGap($0, forSpread: index) }),
                    in: AlbumSpec.gapRange, step: 0.5) {
                Label {
                    Text(verbatim: spec.gapMM.formatted(.number.precision(.fractionLength(0...1))) + " mm").monospacedDigit()
                        // Siempre el ancho del más largo: las flechas no se mueven al ir pulsando.
                        .fixedWidth(like: Text(verbatim: (9.5).formatted(.number.precision(.fractionLength(0...1))) + " mm").monospacedDigit())
                } icon: {
                    Image(systemName: "square.split.2x1")
                }
                .labelStyle(.titleAndIcon)
            }
            .fixedSize()
            .disabled(spread.layout.isFree || spread.layout.cells.count < 2)
            .caobaTip(tip("Separación", "Lo que se separan las fotos de este pliego (de 0 a 10 mm). Empieza con la del álbum."))
            // Mantener las proporciones de las fotos en este pliego (empieza con lo del álbum).
            Button { album.toggleSpreadPrintRatios(index) } label: {
                toolLabel(spec.keepPrintRatios ? "Proporciones" : "Libres", short: spec.keepPrintRatios ? "Prop." : "Libres",
                          systemImage: spec.keepPrintRatios ? "aspectratio.fill" : "aspectratio", mode: mode)
            }
            .disabled(spread.layout.isFree || spread.layout.cells.isEmpty)
            .caobaTip(tip(spec.keepPrintRatios ? "Proporciones" : "Libres", spec.keepPrintRatios
                          ? "Este pliego mantiene las proporciones de copia de las fotos (2:3, 3:4, 4:5, 5:7 o 1:1). Pulsa para recomponerlo sin mantenerlas."
                          : "Las casillas de este pliego toman la forma que mejor llena el pliego. Pulsa para recomponerlo manteniendo las proporciones de copia de las fotos."))
            // Pliego libre: sin rejilla, cada foto en un marco que se mueve y se estira a mano.
            Button { album.makeFree(index) } label: {
                toolLabel("Libre", short: "Libre", systemImage: "rectangle.on.rectangle.angled", mode: mode)
            }
            // También en un pliego vacío: así las fotos entran sueltas desde la primera.
            .disabled(spread.layout.isFree)
            .caobaTip(tip("Libre", spread.layout.isFree
                          ? "Este pliego ya es libre. Para volver a una rejilla, elige otra composición o una plantilla."
                          : "Quita la rejilla: cada foto pasa a un marco suelto que se mueve, se estira desde las esquinas y puede salirse del pliego."))
            Divider().frame(height: 16)
            // ‹ › para ir pasando por otras composiciones; mientras se recorren, «2/5» entre medias.
            HStack(spacing: 4) {
                Button { showAlternative(-1, spread: spread, index: index, key: key) } label: { Image(systemName: "chevron.backward.circle") }
                    .caobaTip(tip("Composición anterior", "Otras formas de componer este pliego con las mismas fotos, de mejor a peor"))
                if browsing {
                    Text(verbatim: "\(alternativeIndex + 1)/\(alternatives.count)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                } else {
                    Image(systemName: "square.on.square").foregroundStyle(.secondary)
                }
                Button { showAlternative(1, spread: spread, index: index, key: key) } label: { Image(systemName: "chevron.forward.circle") }
                    .caobaTip(tip("Composición siguiente", "Otras formas de componer este pliego con las mismas fotos, de mejor a peor"))
            }
            .disabled(spread.layout.cells.isEmpty)
            Button { if let cell = selectedCell { album.setLayout(spread.layout.equalizing(around: cell, spec: spec), forSpread: index, action: L("Igualar")) } } label: {
                toolLabel("Igualar", short: "Igualar", systemImage: "equal.square", mode: mode)
            }
            .disabled(selectedCell == nil || spread.layout.isFree)
            .caobaTip(tip("Igualar", "Reparte a partes iguales la fila o columna de la casilla elegida"),
                      showNow: appState.launchState["album.tip"] != nil) // para capturas: el globo a la vista
            Button {
                album.fitToPhotos(forSpread: index)
            } label: {
                toolLabel("Ajustar a las fotos", short: "Ajustar", systemImage: "rectangle.arrowtriangle.2.inward", mode: mode)
            }
            .disabled(spread.layout.cells.isEmpty || spread.layout.isFree)
            .caobaTip(tip("Ajustar a las fotos", spec.keepPrintRatios
                ? "Coloca las guías para que cada casilla tenga una proporción de copia (2:3, 3:4, 4:5, 5:7 o 1:1) y una foto se adapte para llenar, sin cambiar la rejilla"
                : "Coloca las guías para que cada casilla tenga la proporción de su foto, sin cambiar la rejilla"))
            Menu {
                if let cell = selectedCell {
                    AlbumCellMenuItems(cell: cell, spreadIndex: index)
                }
            } label: {
                toolLabel("Casilla", short: "Casilla", systemImage: "rectangle.split.2x1", mode: mode)
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(selectedCell == nil || spread.layout.isFree)
            .caobaTip(tip("Casilla", "Dividir, fusionar o quitar la casilla elegida (como las celdas de una tabla)"))
            Button { showTemplates = true } label: { toolLabel("Plantilla…", short: "Plantilla", systemImage: "square.grid.3x2", mode: mode) }
                .disabled(spread.layout.cells.isEmpty)
                .caobaTip(tip("Plantilla…", "Elige una plantilla de collage con este número de fotos"))
                .popover(isPresented: $showTemplates, arrowEdge: .bottom) {
                    AlbumTemplatePicker(spread: spread, index: index, spec: spec, single: document.singleSide(ofSpread: index)) { showTemplates = false }
                }
        }
    }

    /// Al final de la fila, un icono que cuenta en su ayuda si hay cambios sin repartir (en naranja,
    /// para que se vea), qué es la portada o por qué el pliego quedó así.
    @ViewBuilder
    private func statusIcon(spread: AlbumSpread, isCover: Bool) -> some View {
        Group {
            if document.pendingLayout && !isCover {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
                    .caobaTip("Hay cambios sin repartir: pulsa «Repartir» cuando acabes")
            } else if isCover {
                Image(systemName: "book.closed")
                    .foregroundStyle(.secondary)
                    .caobaTip(Text("Portada: contraportada, lomo y tapa. Suelta aquí fotos de la carpeta o de la tira; no cambian el álbum.")
                          + Text(verbatim: " ") + Text("Suelta una foto en la tapa para cambiarla · doble clic para encuadrarla"))
            } else if let reason = spread.reason, !spread.locked {
                Image(systemName: "wand.and.stars")
                    .foregroundStyle(.secondary)
                    .caobaTip(verbatim: reasonText(reason))
            } else if spread.locked {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                    .caobaTip("Retocado a mano: «Repartir» no lo toca · doble clic en una foto para encuadrarla")
            }
        }
        .imageScale(.large)
        .frame(width: 20, height: 20)
        .contentShape(Rectangle())
    }

    /// En la portada solo se cambia la foto y su encuadre (sin composiciones, plantillas, guías
    /// ni candado). Si viene con otra rejilla de antes, se puede volver a una sola foto.
    private func coverTools(mode: AlbumToolMode) -> some View {
        let album = appState.album
        return HStack(spacing: 10) {
            if !album.coverIsSinglePhoto {
                Button { album.resetCover() } label: { toolLabel("Una sola foto en la tapa", short: nil, systemImage: "rectangle.portrait", mode: mode) }
                    .caobaTip(tip("Una sola foto en la tapa", "Deja la portada con una sola foto a sangre en la tapa"))
            }
        }
    }

    /// Pasa a la composición siguiente (o anterior) de la lista; la lista se calcula la primera vez.
    private func showAlternative(_ step: Int, spread: AlbumSpread, index: Int, key: String) {
        let album = appState.album
        if alternativesKey != key {
            alternatives = album.alternatives(forSpread: index)
            alternativesKey = key
            alternativeIndex = -1
        }
        guard !alternatives.isEmpty else { return }
        alternativeIndex = alternativeIndex < 0
            ? (step > 0 ? 0 : alternatives.count - 1)
            : (alternativeIndex + step + alternatives.count) % alternatives.count
        album.setLayout(alternatives[alternativeIndex], forSpread: index, action: L("Otra composición"))
        // Al aplicarla cambian los ids de las casillas, pero no las fotos: la lista sigue valiendo.
        alternativesKey = key
    }

    private func reasonText(_ reason: AlbumSpreadReason) -> String {
        switch reason {
        case .panorama: return L("Panorámica: ocupa el pliego entero")
        case .group(let faces): return L("Grupo de \(faces) personas: necesita sitio para que se vean las caras")
        case .sameMoment(let seconds): return L("Fotos del mismo momento (en \(seconds) s)")
        case .manualCount: return L("Número de fotos elegido a mano")
        case .bestFit: return L("Lo que mejor encaja con el formato y las caras de estas fotos")
        }
    }
}

/// Cuánto texto llevan los botones de la fila del pliego, según el sitio que haya.
enum AlbumToolMode {
    /// Icono y el nombre entero.
    case full
    /// Icono y un nombre corto («Ajustar»); los que no tienen corto, solo icono.
    case short
    /// Solo icono (el nombre sigue para VoiceOver y en el globo de ayuda).
    case icons
}

/// Lo que se puede hacer con una casilla, como con las celdas de una tabla: dividirla, fusionarla
/// con una vecina que comparte todo el lado o quitarla. Va en el menú de la casilla y en el menú
/// «Casilla» de la barra.
struct AlbumCellMenuItems: View {
    @Environment(AppState.self) private var appState
    let cell: UUID
    let spreadIndex: Int

    var body: some View {
        let album = appState.album
        Button("Dividir en columnas") { album.cellAction(.splitColumns, cell: cell, inSpread: spreadIndex) }
        Button("Dividir en filas") { album.cellAction(.splitRows, cell: cell, inSpread: spreadIndex) }
        Divider()
        Button("Fusionar con la de la izquierda") { album.cellAction(.merge(.left), cell: cell, inSpread: spreadIndex) }
            .disabled(!album.canMerge(cell: cell, side: .left, inSpread: spreadIndex))
        Button("Fusionar con la de la derecha") { album.cellAction(.merge(.right), cell: cell, inSpread: spreadIndex) }
            .disabled(!album.canMerge(cell: cell, side: .right, inSpread: spreadIndex))
        Button("Fusionar con la de arriba") { album.cellAction(.merge(.top), cell: cell, inSpread: spreadIndex) }
            .disabled(!album.canMerge(cell: cell, side: .top, inSpread: spreadIndex))
        Button("Fusionar con la de abajo") { album.cellAction(.merge(.bottom), cell: cell, inSpread: spreadIndex) }
            .disabled(!album.canMerge(cell: cell, side: .bottom, inSpread: spreadIndex))
        Divider()
        // La columna o la fila entera (con sus fotos y su ancho o alto). También con ⌥ + arrastrar.
        Button("Mover columna a la izquierda") { album.moveBranch(cell: cell, axis: .columns, step: -1, inSpread: spreadIndex) }
            .disabled(!album.canMoveBranch(cell: cell, axis: .columns, step: -1, inSpread: spreadIndex))
        Button("Mover columna a la derecha") { album.moveBranch(cell: cell, axis: .columns, step: 1, inSpread: spreadIndex) }
            .disabled(!album.canMoveBranch(cell: cell, axis: .columns, step: 1, inSpread: spreadIndex))
        Button("Mover fila arriba") { album.moveBranch(cell: cell, axis: .rows, step: -1, inSpread: spreadIndex) }
            .disabled(!album.canMoveBranch(cell: cell, axis: .rows, step: -1, inSpread: spreadIndex))
        Button("Mover fila abajo") { album.moveBranch(cell: cell, axis: .rows, step: 1, inSpread: spreadIndex) }
            .disabled(!album.canMoveBranch(cell: cell, axis: .rows, step: 1, inSpread: spreadIndex))
        Divider()
        Button("Quitar casilla") { album.cellAction(.remove, cell: cell, inSpread: spreadIndex) }
            .disabled(!album.canRemove(cell: cell, inSpread: spreadIndex))
    }
}

/// Plantillas de collage para la rejilla de una página o del pliego entero, con el mismo
/// número de fotos que tiene esa parte.
private struct AlbumTemplatePicker: View {
    @Environment(AppState.self) private var appState
    let spread: AlbumSpread
    let index: Int
    let spec: AlbumSpec
    /// En un pliego de una página, la única página que se puede tocar.
    var single: AlbumPageSide? = nil
    let onApply: () -> Void

    @State private var place: AlbumBlockPlace = .full

    var body: some View {
        let album = appState.album
        let count = album.photoCount(of: place, inSpread: index)
        // Todas las de ese número de fotos en una sola lista (rejillas sencillas y de collage), con
        // primero las que encajan con las fotos: cada una en una casilla de su misma orientación.
        let zoneRect = place == .full ? spec.spreadContent : spec.pageContent(.left)
        let templates = AlbumTemplates.sorted(AlbumTemplates.all(photos: count),
                                              aspects: album.photoAspects(of: place, inSpread: index),
                                              zone: zoneRect, gap: spec.gapMM)
        let isPages: Bool = { if case .pages = spread.layout { return true }; return false }()
        // Proporción de la zona donde se aplica, para dibujar las miniaturas como quedarán.
        let zone = place == .full ? spec.spreadContent : spec.pageContent(.left)
        VStack(alignment: .leading, spacing: 10) {
            Text("Plantilla para la rejilla").font(.headline)
            if isPages && single == nil {
                Picker("", selection: $place) {
                    Text("Página izquierda").tag(AlbumBlockPlace.left)
                    Text("Pliego entero").tag(AlbumBlockPlace.full)
                    Text("Página derecha").tag(AlbumBlockPlace.right)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Text(count == 1 ? LocalizedStringKey("Plantillas de 1 foto") : LocalizedStringKey("Plantillas de \(count) fotos"))
                .font(.caption).foregroundStyle(.secondary)
            if templates.isEmpty {
                Text("No hay plantillas con ese número de fotos.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollView {
                    templateGrid(templates, zone: zone)
                        .padding(2)
                }
                .frame(height: 340)
            }
        }
        .padding(16)
        .frame(width: 460)
        .onAppear { if let single { place = single == .left ? .left : .right } }
    }

    /// Miniaturas que se aplican al pulsarlas.
    private func templateGrid(_ entries: [AlbumTemplates.Entry], zone: CGRect) -> some View {
        let album = appState.album
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: place == .full ? 120 : 70), spacing: 10)], spacing: 10) {
            ForEach(entries) { template in
                AlbumNodePreview(node: template.node)
                    .aspectRatio(zone.width / zone.height, contentMode: .fit)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        album.apply(template, to: place, inSpread: index)
                        onApply()
                    }
                    .help(template.name)
            }
        }
    }
}

/// Dibujo sencillo de un árbol de cortes (las casillas en gris), para elegir plantillas.
struct AlbumNodePreview: View {
    let node: AlbumNode

    var body: some View {
        GeometryReader { geo in
            let rects = node.cellRects(in: CGRect(origin: .zero, size: geo.size), gap: 2)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.white)
                // Gris fijo: el «secundario» del sistema en modo oscuro es casi blanco y no se distinguía.
                ForEach(Array(rects.enumerated()), id: \.offset) { _, entry in
                    Rectangle().fill(Color(white: 0.62))
                        .frame(width: entry.rect.width, height: entry.rect.height)
                        .offset(x: entry.rect.minX, y: entry.rect.minY)
                }
            }
        }
        .overlay(Rectangle().stroke(Color(white: 0.5), lineWidth: 1))
    }
}

// MARK: - Fila de pliegos y tira

/// Abajo: la fila de pliegos (para moverse) y la tira de fotos en el orden del álbum.
private struct AlbumBottomBlock: View {
    @Environment(AppState.self) private var appState
    let document: AlbumDocument
    /// Miniatura sobre la que se está arrastrando una foto (para resaltarla).
    @State private var targeted: Int?

    /// Las miniaturas aceptan fotos: van a ese pliego (a una casilla vacía o una más).
    private func dropTarget(_ index: Int) -> some ViewModifier {
        SpreadDropTarget(index: index, targeted: $targeted) { photo in appState.album.dropOnSpread(photo, index: index) }
    }

    var body: some View {
        let album = appState.album
        // Peor aviso de ampliación de cada pliego, para el punto de color de su miniatura.
        let worst = Dictionary(album.resolutionIssues().map { ($0.spread, $0.level) }, uniquingKeysWith: { a, b in a == .veryLow ? a : b })
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        if album.hasCover, let cover = document.cover, let coverSpec = document.spec.coverSpec {
                            VStack(spacing: 2) {
                                SpreadCanvas(spec: coverSpec, layout: cover.layout, info: document.info,
                                             folder: appState.sourceFolder, showGuides: false, thumbnailSize: 240)
                                    .frame(width: 150, height: 80)
                                    .padding(3)
                                    .background(RoundedRectangle(cornerRadius: 6)
                                        .stroke(album.selectedSpread == AlbumExport.coverIndex ? Color.accentColor : .clear, lineWidth: 2))
                                Text("Portada").font(.caption2).foregroundStyle(.secondary)
                            }
                            .id(cover.id)
                            .contentShape(Rectangle())
                            .onTapGesture { album.selectedSpread = AlbumExport.coverIndex }
                            .modifier(dropTarget(AlbumExport.coverIndex))
                        }
                        ForEach(Array(document.spreads.enumerated()), id: \.element.id) { index, spread in
                            VStack(spacing: 2) {
                                SpreadCanvas(spec: document.spec.forSpread(spread), layout: spread.layout, info: document.info,
                                             folder: appState.sourceFolder, showGuides: false, thumbnailSize: 240,
                                             glued: document.singleSide(ofSpread: index).map { $0 == .left ? AlbumPageSide.right : .left })
                                    .frame(width: 150, height: 80)
                                    .overlay(alignment: .topTrailing) {
                                        if spread.locked {
                                            Image(systemName: "lock.fill").font(.caption2)
                                                .padding(3).background(.ultraThinMaterial, in: Circle())
                                        }
                                    }
                                    .overlay(alignment: .bottomLeading) {
                                        if let level = worst[index] {
                                            Circle().fill(level == .veryLow ? Color.red : Color.orange)
                                                .frame(width: 9, height: 9)
                                                .overlay(Circle().stroke(.white, lineWidth: 1))
                                                .padding(4)
                                                .help("Alguna foto se amplía demasiado en este pliego")
                                        }
                                    }
                                    .padding(3)
                                    .background(RoundedRectangle(cornerRadius: 6)
                                        .stroke(index == album.selectedSpread ? Color.accentColor : .clear, lineWidth: 2))
                                Text("\(index + 1)").font(.caption2).foregroundStyle(.secondary)
                            }
                            .id(spread.id)
                            .contentShape(Rectangle())
                            .onTapGesture { album.selectedSpread = index }
                            .modifier(dropTarget(index))
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: 104)
                .overlay {
                    if document.spreads.isEmpty && !album.hasCover {
                        Text("Aquí saldrán los pliegos en cuanto marques fotos.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .onChange(of: album.selectedSpread) {
                    if document.spreads.indices.contains(album.selectedSpread) {
                        withAnimation { proxy.scrollTo(document.spreads[album.selectedSpread].id, anchor: .center) }
                    }
                }
            }
        }
    }
}

/// Una miniatura de la fila de pliegos donde se pueden soltar fotos (se resalta al pasar por encima).
private struct SpreadDropTarget: ViewModifier {
    let index: Int
    @Binding var targeted: Int?
    let onDrop: (String) -> Void

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted == index {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
            .dropDestination(for: String.self) { items, _ in
                guard let photo = SpreadEditorCanvas.photo(from: items) else { return false }
                onDrop(photo)
                return true
            } isTargeted: { inside in
                if inside { targeted = index } else if targeted == index { targeted = nil }
            }
    }
}

// MARK: - Exportación

/// Al pie del módulo: dónde se exporta, cuánto mide cada pliego y los dos botones. Antes de
/// exportar, si alguna foto se amplía demasiado, sale la lista para decidir.
private struct AlbumExportBar: View {
    @Environment(AppState.self) private var appState
    let document: AlbumDocument

    /// Lo que se iba a exportar cuando salió el aviso (`nil` = el álbum entero).
    @State private var pending: PendingExport?

    struct PendingExport: Identifiable {
        let only: Int?
        let issues: [AlbumExport.Issue]
        let faces: [AlbumExport.FaceIssue]
        let id = UUID()
    }

    var body: some View {
        let album = appState.album
        let isCover = album.selectedSpread == AlbumExport.coverIndex && album.hasCover
        // Medida del fichero de lo que se ve: la portada, una página sola o un pliego.
        let size = isCover ? (document.spec.coverSpec?.exportPixelSize ?? document.spec.exportPixelSize)
            : (document.spec.singlePageExport == .pageOnly && document.singleSide(ofSpread: album.selectedSpread) != nil
               ? document.spec.pagePixelSize : document.spec.exportPixelSize)
        HStack(spacing: 10) {
            Image(systemName: "folder").foregroundStyle(.secondary)
            Text(folderText)
                .lineLimit(1).truncationMode(.middle)
            Text(L("\(size.width) × \(size.height) px a \(document.spec.ppi) ppp · JPEG sRGB"))
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Button(isCover ? LocalizedStringKey("Exportar la portada") : LocalizedStringKey("Exportar este pliego")) { start(only: album.selectedSpread) }
                .disabled(!canExport)
            Button("Exportar álbum") { start(only: nil) }
                .buttonStyle(.borderedProminent)
                .disabled(!canExport)
        }
        .caobaPanel(padding: 8)
        .sheet(item: $pending) { export in
            AlbumResolutionSheet(issues: export.issues, faces: export.faces, onExport: {
                pending = nil
                album.export(only: export.only)
            }, onCancel: { pending = nil })
        }
    }

    private var canExport: Bool {
        !document.spreads.isEmpty && !appState.album.isRelayouting && !appState.jobRunner.isBusy && appState.album.exportFolder != nil
    }

    /// «Álbum/Novios» (o la ruta entera si no hay sesión).
    private var folderText: String {
        guard let folder = appState.album.exportFolder else { return "" }
        let parent = folder.deletingLastPathComponent().lastPathComponent
        return "\(parent)/\(folder.lastPathComponent)"
    }

    private func start(only: Int?) {
        let album = appState.album
        let issues = album.resolutionIssues(spreads: only.map { [$0] })
        let faces = album.faceIssues(spreads: only.map { [$0] })
        if issues.isEmpty && faces.isEmpty {
            album.export(only: only)
        } else {
            pending = PendingExport(only: only, issues: issues, faces: faces)
        }
    }
}

/// Avisos antes de exportar: fotos que se amplían demasiado y caras cerca del corte o en el lomo.
private struct AlbumResolutionSheet: View {
    let issues: [AlbumExport.Issue]
    let faces: [AlbumExport.FaceIssue]
    let onExport: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !issues.isEmpty { resolution }
            if !faces.isEmpty { faceList }
            HStack {
                Spacer()
                Button("Volver", role: .cancel) { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Button("Exportar igualmente") { onExport() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    /// «Pliego 3» o «Portada».
    private func pieceName(_ index: Int) -> Text {
        index == AlbumExport.coverIndex ? Text("Portada") : Text("Pliego \(index + 1)")
    }

    private var faceList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Hay caras que pueden quedar cortadas", systemImage: "person.crop.circle.badge.exclamationmark")
                .font(.headline)
                .foregroundStyle(Color.orange)
            Text("Están a menos del margen de seguridad del borde (la guillotina puede llevárselas) o en la franja del lomo (se pierden en el pliegue). Puedes encuadrarlas hacia dentro, mover la foto o exportar igualmente.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List(Array(faces.enumerated()), id: \.offset) { _, issue in
                HStack {
                    Circle().fill(Color.orange).frame(width: 9, height: 9)
                    pieceName(issue.spread).monospacedDigit().frame(width: 80, alignment: .leading)
                    Text(issue.photo).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(issue.risk == .cut ? LocalizedStringKey("Cara en el corte") : LocalizedStringKey("Cara en el lomo"))
                        .foregroundStyle(Color.orange)
                }
            }
            .frame(height: min(200, CGFloat(faces.count) * 28 + 20))
        }
    }

    private var resolution: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Hay fotos que se amplían demasiado", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(issues.contains { $0.level == .veryLow } ? Color.red : Color.orange)
            Text("Sus píxeles no llegan para imprimirlas a ese tamaño y pueden verse blandas. Por debajo de 200 ppp efectivos, en naranja; por debajo de 150, en rojo. Puedes hacer su casilla más pequeña, quitar la ampliación del encuadre o exportar igualmente.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List(issues, id: \.photo) { issue in
                HStack {
                    Circle().fill(issue.level == .veryLow ? Color.red : Color.orange).frame(width: 9, height: 9)
                    pieceName(issue.spread).monospacedDigit().frame(width: 80, alignment: .leading)
                    Text(issue.photo).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text("\(Int(issue.ppi.rounded())) ppp").monospacedDigit()
                        .foregroundStyle(issue.level == .veryLow ? Color.red : Color.orange)
                }
            }
            .frame(height: min(faces.isEmpty ? 260 : 180, CGFloat(issues.count) * 28 + 20))
        }
    }
}

/// «Otra distribución»: qué puede cambiar, cuánto se mezclan las fotos y desde dónde. Lo elegido
/// se recuerda para la próxima vez.
private struct AlbumShuffleSheet: View {
    @Environment(AppState.self) private var appState
    @Binding var isPresented: Bool
    @AppStorage("album.shuffle.mode") private var mode = AlbumShuffle.Mode.cutsAndLayouts.rawValue
    @AppStorage("album.shuffle.mixing") private var mixing = AlbumShuffle.Mixing.withinMoments.rawValue
    @AppStorage("album.shuffle.fromCurrent") private var fromCurrent = false

    var body: some View {
        let album = appState.album
        VStack(alignment: .leading, spacing: 14) {
            Label("Otra distribución", systemImage: "shuffle")
                .font(.headline)
            Text("Reparte de nuevo con algo de azar, siempre entre opciones que encajan bien. Lo que tiene candado no se mueve. Si no te gusta, ⌘Z vuelve a la de antes; si vuelves a pedirla, sale otra.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Picker("Qué cambia", selection: $mode) {
                option("Cortes y composiciones", "Las fotos siguen en su orden; cambia cuántas van en cada pliego y cómo se colocan.")
                    .tag(AlbumShuffle.Mode.cutsAndLayouts.rawValue)
                option("Solo composiciones", "Cada pliego conserva sus fotos; solo cambia cómo se colocan.")
                    .tag(AlbumShuffle.Mode.layoutsOnly.rawValue)
                option("También el orden", "Además se mezclan las fotos: la tira cambia.")
                    .tag(AlbumShuffle.Mode.order.rawValue)
            }
            .pickerStyle(.radioGroup)
            if mode == AlbumShuffle.Mode.order.rawValue {
                Picker("Mezclar", selection: $mixing) {
                    Text("Solo fotos del mismo momento").tag(AlbumShuffle.Mixing.withinMoments.rawValue)
                    Text("Todas").tag(AlbumShuffle.Mixing.everything.rawValue)
                }
                .pickerStyle(.radioGroup)
                .help("Del mismo momento: las hechas seguidas, sin más de 2 minutos entre una y otra. Así la historia del álbum sigue en orden.")
            }
            Picker("Desde", selection: $fromCurrent) {
                Text("Todo el álbum").tag(false)
                Text(album.selectedSpread > 0 ? L("Este pliego (\(album.selectedSpread + 1)) en adelante") : L("Este pliego en adelante"))
                    .tag(true)
            }
            .pickerStyle(.radioGroup)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                Button("Repartir") {
                    album.anotherDistribution(mode: AlbumShuffle.Mode(rawValue: mode) ?? .cutsAndLayouts,
                                              mixing: AlbumShuffle.Mixing(rawValue: mixing) ?? .withinMoments,
                                              fromCurrent: fromCurrent)
                    isPresented = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    /// Una opción con su explicación debajo.
    private func option(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }
}
