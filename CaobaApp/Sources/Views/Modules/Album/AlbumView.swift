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
    /// Pregunta antes de restablecer el álbum.
    @State private var confirmReset = false
    /// Guardar el álbum como plantilla (su nombre) y elegir una para aplicarla.
    @State private var albumTemplateName: String?
    @State private var showApplyTemplate = false

    private var album: AlbumWorkspace { appState.album }
    /// Lo que ocupa la fila de pliegos (se mide; el pliego se lleva el resto).
    @State private var bottomBlockHeight: CGFloat = 250
    @AppStorage(SpreadRulers.preferenceKey) private var showRulers = true
    @AppStorage(SpreadEditorCanvas.cutZoneKey) private var showCutZone = true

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
                                .frame(minWidth: 230, idealWidth: 270, maxWidth: 900)
                            VStack(spacing: 12) {
                                if album.showAllSpreads {
                                    // Todo el álbum en cuadrícula: ocupa también el sitio de la fila de pliegos.
                                    AlbumSpreadGrid(document: document)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .caobaPanel()
                                        .frame(height: max(300, geo.size.height))
                                } else {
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
                            }
                            .padding(.leading, 6)
                            // El pliego tiene preferencia: se queda con todo el sitio que sobra y la
                            // lista solo se ensancha cuando la arrastras.
                            .frame(minWidth: 560, maxWidth: .infinity)
                            .layoutPriority(1)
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
        .sheet(isPresented: $showApplyTemplate) { AlbumApplyTemplateSheet() }
        .alert("Guardar como plantilla de álbum", isPresented: Binding(get: { albumTemplateName != nil }, set: { if !$0 { albumTemplateName = nil } })) {
            TextField("Nombre", text: Binding(get: { albumTemplateName ?? "" }, set: { albumTemplateName = $0 }))
            Button("Guardar") { album.saveAlbumTemplate(named: albumTemplateName ?? ""); albumTemplateName = nil }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se guardan las medidas, la portada y, de cada pliego, su composición, cuántas fotos lleva y sus opciones. Sin las fotos.")
        }
        .sheet(isPresented: $showShuffle) { AlbumShuffleSheet(isPresented: $showShuffle) }
        .alert("Renombrar álbum", isPresented: Binding(get: { renameText != nil }, set: { if !$0 { renameText = nil } })) {
            TextField("Nombre", text: Binding(get: { renameText ?? "" }, set: { renameText = $0 }))
            Button("Renombrar") { if let text = renameText { album.rename(to: text) } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog(Text("¿Restablecer el álbum «\(album.name ?? "")»?"), isPresented: $confirmReset) {
            Button("Restablecer", role: .destructive) { album.resetAlbum() }
        } message: {
            Text("Queda como recién creado: pliegos en blanco, ajustes del tipo y ninguna foto en el álbum. La lista de fotos se conserva. Se puede deshacer con ⌘Z.")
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
        .alert("Fotos que no caben", isPresented: Binding(get: { album.notice != nil }, set: { if !$0 { album.notice = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(album.notice ?? "")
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
            // `album.demoName=<nombre>` le pone otro nombre al álbum de muestra.
            album.create(named: state["album.demoName"] ?? "Alex & Sofía", type: type)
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
        // `album.relayout=1`: «Repartir» todo el álbum (p. ej., tras el análisis de caras), esperando a que acabe.
        if state["album.relayout"] != nil, album.document != nil {
            for _ in 0..<80 where album.pendingAnalysis > 0 { try? await Task.sleep(for: .milliseconds(250)) }
            album.autoLayoutAll()
            for _ in 0..<80 where album.isRelayouting { try? await Task.sleep(for: .milliseconds(250)) }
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
                Button("Guardar como plantilla de álbum…") { albumTemplateName = album.name ?? "" }
                Button("Aplicar plantilla de álbum…") { showApplyTemplate = true }
                    .disabled(AlbumTemplateStore.shared.albums.isEmpty)
                Divider()
                Button("Restablecer…") { confirmReset = true }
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
            // Todos los pliegos en cuadrícula (o, pulsando otra vez, de vuelta al pliego en grande).
            Toggle(isOn: Binding(get: { album.showAllSpreads }, set: { album.showAllSpreads = $0 })) {
                Label("Todo el álbum", systemImage: "square.grid.2x2")
            }
            .toggleStyle(.button)
            .disabled(document.spreads.isEmpty)
            .help("Todos los pliegos en cuadrícula, para revisar el ritmo y reordenarlos")
            Text(summary(document))
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            // En «Todo el álbum» no hacen falta: son del pliego en grande y del reparto.
            if !album.showAllSpreads {
                // Cómo se ve el pliego: reglas y zona de corte (se recuerdan).
                viewChecks
                Divider().frame(height: 16)
                // Del álbum entero: cómo se reparte y el botón para repartirlo.
                layoutControls(document)
            }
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

    /// Checks para enseñar u ocultar las reglas y la zona de corte del pliego (se recuerdan).
    private var viewChecks: some View {
        HStack(spacing: 10) {
            Toggle("Reglas", isOn: $showRulers)
                .help("Enseña u oculta las reglas en cm alrededor del pliego (el 0 es la línea de corte).")
            Toggle("Zona de corte", isOn: $showCutZone)
                .help("Enseña u oculta el rayado del sangrado y las líneas del margen de seguridad")
        }
        .toggleStyle(.checkbox)
        .fixedSize()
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
                Button("Quitar los números de fotos fijados a mano") { album.forgetRequestedCounts() }
                Button("Quitar todos los candados") { album.unlockAll() }
            } label: {
                Label("Repartir", systemImage: "wand.and.stars")
            } primaryAction: {
                // Abre «Otra distribución» para elegir qué cambia. Sin pliegos todavía (un álbum
                // recién hecho), reparte directamente: no hay nada que redistribuir.
                if document.spreads.isEmpty { album.autoLayoutAll() } else { showShuffle = true }
            }
            .fixedSize()
            .help("Reparte de nuevo el álbum: elige qué puede cambiar (cortes y composiciones, solo composiciones o también el orden) y desde dónde. Lo que tiene candado no se mueve.")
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
    @State private var templates = AlbumTemplateStore.shared
    @State private var name = ""
    @State private var typeID: UUID?
    /// Partir de una plantilla de álbum en vez de un tipo.
    @State private var fromTemplate = false
    @State private var templateID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Nuevo álbum").font(.headline)
            LabeledRow("Nombre") {
                TextField("", text: $name, prompt: Text("Por ejemplo, Novios"))
                    .labelsHidden().frame(width: 240)
            }
            if !templates.albums.isEmpty {
                LabeledRow("Partir de") {
                    Picker("", selection: $fromTemplate) {
                        Text("Un tipo").tag(false)
                        Text("Una plantilla").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden().frame(width: 240)
                }
            }
            if fromTemplate {
                LabeledRow("Plantilla") {
                    Picker("", selection: $templateID) {
                        ForEach(templates.albums) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden().frame(width: 240)
                }
                Text("El álbum nace con las medidas y los pliegos de la plantilla. Las fotos que metas se colocan con ella; si sobran, van a pliegos nuevos al final.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LabeledRow("Tipo") {
                    Picker("", selection: $typeID) {
                        ForEach(types.types) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden().frame(width: 240)
                }
                Text("El álbum se queda con una copia de las medidas del tipo: si luego cambias el tipo, este álbum no cambia.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Crear") {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    if fromTemplate, let template = templates.album(id: templateID) {
                        appState.album.create(named: trimmed, template: template)
                    } else if let type = types.type(id: typeID) {
                        appState.album.create(named: trimmed, type: type)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(fromTemplate ? templateID == nil : typeID == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            typeID = typeID ?? types.types.first?.id
            templateID = templateID ?? templates.albums.first?.id
        }
    }
}

/// «Aplicar plantilla de álbum…»: elegir una y aplicarla al álbum abierto (avisa si sus medidas
/// no coinciden: las composiciones se estirarán).
private struct AlbumApplyTemplateSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var templates = AlbumTemplateStore.shared
    @State private var templateID: UUID?

    var body: some View {
        let spec = appState.album.document?.spec ?? AlbumSpec()
        let chosen = templates.album(id: templateID)
        VStack(alignment: .leading, spacing: 14) {
            Text("Aplicar plantilla de álbum").font(.headline)
            Picker("Plantilla", selection: $templateID) {
                ForEach(templates.albums) { template in
                    Text(verbatim: "\(template.name) · \(template.spreads.count) " + L("pliegos")).tag(Optional(template.id))
                }
            }
            Text("Rehace los pliegos sin candado: cada uno con su composición y su número de fotos, con las fotos del álbum en orden. Si una foto no encaja en su casilla, ese pliego toma la mejor composición con ese número. Si sobran fotos, van a pliegos nuevos al final.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let chosen, !chosen.matches(spec) {
                Label(L("Las medidas de la plantilla (\(Self.size(chosen.spec))) no son las de este álbum (\(Self.size(spec))): las composiciones se estirarán."),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Aplicar") {
                    if let chosen { appState.album.applyAlbumTemplate(chosen) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen == nil)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear { templateID = templateID ?? templates.albums.first?.id }
    }

    static func size(_ spec: AlbumSpec) -> String { AlbumApplyTemplateSize.size(spec) }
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
/// tira (el que usa el reparto); las demás, en su sitio. El check solo indica si está en el álbum.
/// Pulsar una foto de fuera la mete; pulsar una del álbum lleva a su pliego y elige su casilla.
/// Borrar o el clic derecho la sacan. Arrastrando, a una casilla o a un pliego.
private struct AlbumPhotoPicker: View {
    @Environment(AppState.self) private var appState
    /// Foto abierta en grande (con la lupa de la esquina de la miniatura).
    @State private var viewerTarget: PhotoViewerTarget?
    /// Miniatura con el ratón encima, para enseñar la lupa.
    @State private var hovered: String?
    /// Tamaño de las miniaturas (pt), con el control de abajo, como en Finder. Se recuerda.
    @AppStorage("album.thumbSize") private var thumbSize = 70.0
    static let thumbSizes = 50.0...300.0
    /// Foto elegida en la lista (pulsando en ella): con la tecla Borrar sale de la lista.
    @State private var listSelected: String?
    @FocusState private var listFocused: Bool
    /// Lo que se va a cargar en la lista (abre el diálogo).
    @State private var pendingLoad: AlbumPendingLoad?
    /// Se están arrastrando ficheros desde Finder sobre la lista.
    @State private var finderTargeted = false

    var body: some View {
        let album = appState.album
        let document = album.document
        let photos = document?.photos ?? []
        let inAlbum = Set(photos)
        let list = album.photoList
        let files = Dictionary(appState.files.enumerated().map { ($1.name, (index: $0, url: $1.url)) }, uniquingKeysWith: { a, _ in a })
        let spreadOf = spreadIndexByPhoto
        // La foto de la casilla seleccionada en el pliego en grande.
        let selectedPhoto = album.selectedCell.flatMap { id in album.piece(album.selectedSpread)?.layout.cells.first { $0.id == id }?.photo }
        // Los botones de la cabecera: cargar, ordenar y todas o ninguna.
        let controls = HStack {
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
                    // Cómo se ve la lista (no cambia el orden del álbum).
                    let byDate = document?.listSortByDate ?? false
                    Button { album.sortList(byDate: false) } label: { Label("Ordenar por nombre", systemImage: byDate ? "" : "checkmark") }
                    Button { album.sortList(byDate: true) } label: { Label("Ordenar por fecha de disparo", systemImage: byDate ? "checkmark" : "") }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(list.isEmpty)
                .help("Cómo se ordena la lista: por nombre o por fecha de disparo (no cambia el orden del álbum)")
                Button(inAlbum.count == list.count && !inAlbum.isEmpty ? "Ninguna" : "Todas") { album.toggleAll() }
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(list.isEmpty)
        }
        VStack(alignment: .leading, spacing: 6) {
            // Si el título no cabe en una línea junto a los botones, va arriba y los botones debajo.
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Fotos del álbum").font(.headline).lineLimit(1).fixedSize()
                    Spacer()
                    controls
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Fotos del álbum").font(.headline)
                    HStack {
                        controls
                        Spacer()
                    }
                }
            }
            HStack(spacing: 4) {
                Text("\(inAlbum.count) de \(list.count) en el álbum · \(originText(album.listOrigin))")
                // Cargada por una etiqueta de color: su punto, como en Finder.
                if case .tag(_, let color)? = album.listOrigin, color != 0 { FinderTagDot(color: color) }
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text("Pulsa una foto para meterla o ir a su casilla; arrástrala a una casilla para ponerla ahí o a un pliego para añadírsela")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbSize + 14), spacing: 0)], spacing: 6) {
                        ForEach(list, id: \.self) { name in
                            HStack(spacing: 0) {
                                thumbnail(name, url: files[name]?.url, chosen: inAlbum.contains(name),
                                          selected: (listSelected ?? selectedPhoto) == name,
                                          spread: spreadOf[name], viewerIndex: files[name]?.index)
                            }
                            .id(name)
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
                // Con una foto del álbum elegida en la lista, la tecla Borrar la saca del álbum (se
                // queda en la lista; «Quitar de la lista» está en el clic derecho).
                .focusable()
                .focused($listFocused)
                .focusEffectDisabled()
                .onDeleteCommand {
                    guard let photo = listSelected, album.document?.photos.contains(photo) == true else { return }
                    album.toggle(photo)
                }
                // El editor lo mira para saber a quién va la tecla Borrar; y si el editor le quita el
                // foco (al pulsar una casilla), la lista lo suelta.
                .onChange(of: listFocused) { album.listFocused = listFocused }
                .onChange(of: album.listFocused) {
                    if !album.listFocused, listFocused { listFocused = false }
                }
                // Al elegir una casilla del pliego, la lista suelta su foto elegida y el foco (así solo
                // queda un borde, el de la foto de la casilla) y se desplaza hasta esa foto.
                .onChange(of: album.selectedCell) {
                    guard album.selectedCell != nil else { return }
                    // Si la casilla se ha elegido pulsando su foto en la lista, la lista sigue con el
                    // foco (para que Borrar saque la foto del álbum); si no, lo suelta.
                    if selectedPhoto == nil || selectedPhoto != listSelected {
                        listSelected = nil
                        listFocused = false
                    }
                    if let selectedPhoto { scrollToPhoto(selectedPhoto, proxy: proxy) }
                }
                // Pulsar otra vez la casilla ya elegida (tras mover la lista a mano) también lleva a su foto.
                .onChange(of: album.cellTapCount) {
                    if let selectedPhoto { scrollToPhoto(selectedPhoto, proxy: proxy) }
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
        // Para capturas: `--state album.listpick=N` pulsa la foto N de la lista (cuando ya se ha repartido).
        .task {
            guard let n = appState.launchState["album.listpick"].flatMap(Int.init) else { return }
            try? await Task.sleep(for: .seconds(6))
            for _ in 0..<60 where appState.album.pendingAnalysis > 0 || appState.album.isRelayouting { try? await Task.sleep(for: .milliseconds(250)) }
            let list = appState.album.photoList
            if list.indices.contains(n - 1) { pick(list[n - 1]) }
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
    }

    /// Lleva la lista hasta una foto. La rejilla es perezosa: si la foto está lejos aún no existe
    /// y el primer `scrollTo` puede quedarse corto, así que se repite cuando ya se ha dibujado.
    private func scrollToPhoto(_ name: String, proxy: ScrollViewProxy) {
        Task { @MainActor in
            withAnimation { proxy.scrollTo(name, anchor: .center) }
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation { proxy.scrollTo(name, anchor: .center) }
        }
    }

    /// Una miniatura con sus marcas: el check verde (arriba a la derecha) dice que está en el
    /// álbum y la lupa (con el ratón encima) abre el visor. Detrás, fondo rojo si la foto no está
    /// en el álbum; con un borde del color de la app si es la de la casilla seleccionada.
    private func thumbnail(_ name: String, url: URL?, chosen: Bool,
                           selected: Bool, spread: Int?, viewerIndex: Int?) -> some View {
        let album = appState.album
        let missing = album.missingPhotos.contains(name)
        return ThumbnailView(url: url ?? folderURL(name), maxPixelSize: thumbSize > 180 ? 640 : (thumbSize > 100 ? 400 : 200), displaySize: thumbSize)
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
                // Solo indica que está en el álbum (verde); las de fuera no llevan nada. No se pulsa.
                if chosen {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.white, Color.green)
                        .shadow(radius: 1)
                        .padding(3)
                        .allowsHitTesting(false)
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
            .background(RoundedRectangle(cornerRadius: 5).fill(chosen ? Color.clear : Color.red.opacity(0.45)))
            .overlay {
                // La de la casilla seleccionada (o donde se va a soltar): borde del color de la app.
                if selected {
                    RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
            .contentShape(Rectangle())
            // Pulsar una foto de fuera la mete en el álbum; una del álbum lleva a su pliego y elige
            // su casilla (si está colocada).
            .onTapGesture { pick(name) }
            .contextMenu {
                Button(chosen ? "Quitar del álbum" : "Meter en el álbum") { album.toggle(name) }
                Button("Quitar de la lista") { album.removeFromList([name]) }
            }
            .draggable("list:" + name)
            .help(AlbumPhotoRef.displayName(name) == name ? name : "\(AlbumPhotoRef.displayName(name)) · \(name)")
    }

    /// Pulsar una foto de la lista: si no está en el álbum, la mete; si está, lleva a su pliego y
    /// elige su casilla (si está colocada). Queda elegida en la lista, para Borrar.
    private func pick(_ name: String) {
        let album = appState.album
        listSelected = name
        listFocused = true
        guard album.document?.photos.contains(name) == true else {
            album.toggle(name)
            return
        }
        if let spread = spreadIndexByPhoto[name] {
            album.selectedSpread = spread
            album.cellToSelect = album.piece(spread)?.layout.cells.first { $0.photo == name }?.id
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
    /// El panel del botón «Pliego» (candado, sangre, separación, proporciones, libre).
    @State private var showSpreadOptions = false
    /// Reglas del pliego y zona de corte (las dibuja `SpreadEditorCanvas`, que lee las mismas preferencias).
    /// Ancho de la fila del pliego, para elegir cuánto texto cabe en ella.
    @State private var rowWidth: CGFloat = 1400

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
                // se mezclen con el pliego: lo del pliego y sus páginas, en la fila; lo de la casilla,
                // en su barra sobre ella.
                spreadRow(spread: spread, index: index, spec: spec, isCover: isCover,
                          density: AlbumRowDensity(width: rowWidth))
                    // Se mide el sitio que hay (no lo que ocupa la fila, que puede pasarse): con
                    // `minWidth: 0` la fila no ensancha el panel aunque no quepa.
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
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
        // Al ir a un aviso de la revisión: su casilla, elegida (después de cambiar de pliego, que
        // borra la selección).
        .onChange(of: album.cellToSelect) {
            guard let id = album.cellToSelect else { return }
            Task { @MainActor in
                selectedCell = id
                album.cellToSelect = nil
            }
        }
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
                || state["album.importfile"] != nil || state["album.removelist"] != nil
                || state["album.select"] != nil || state["album.pagecount"] != nil || state["album.options"] != nil
                || state["album.pageshuffle"] != nil || state["album.templateflow"] != nil || state["album.compflow"] != nil
                || state["album.grid"] != nil || state["album.movespread"] != nil || state["album.duplicate"] != nil
                || state["album.division"] != nil || state["album.pin"] != nil || state["album.key"] != nil
                || state["album.addtext"] != nil || state["album.removecell"] != nil || state["album.clearspread"] != nil || state["album.stretch"] != nil || state["album.movephoto"] != nil || state["album.reset"] != nil else { return }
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
        // `album.removecell=N`: en manual, quita la casilla N del pliego que se ve con su foto (que
        // sale del álbum: nunca se queda sin colocar).
        if let n = state["album.removecell"].flatMap(Int.init), let cells = album.piece(index)?.layout.cells, cells.indices.contains(n - 1) {
            album.setAutoLayout(false)
            album.cellAction(.remove, cell: cells[n - 1].id, inSpread: index)
        }
        // `album.movephoto=N`: suelta la foto de la casilla N en el centro de la otra página.
        if let n = state["album.movephoto"].flatMap(Int.init), let piece = album.piece(index), let spec = album.spec(ofPiece: index),
           let entry = piece.layout.cellRects(spec).dropFirst(n - 1).first, let photo = entry.cell.photo {
            let side: AlbumPageSide = entry.rect.midX < spec.spineCenter ? .right : .left
            let target = spec.pageRect(side)
            album.movePhoto(photo, to: CGPoint(x: target.midX, y: target.midY), inSpread: index)
        }
        // `album.reset=1`: restablece el álbum (como «Restablecer…» del menú).
        if state["album.reset"] != nil { album.resetAlbum() }
        // `album.clearspread=1`: vacía el pliego que se ve (como «Vaciar pliego»).
        if state["album.clearspread"] != nil { album.clearSpread(index) }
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
        // `album.pagecount=left|right,N`: esa página pasa a tener N fotos (como con su pastilla).
        if let parts = state["album.pagecount"]?.split(separator: ","), parts.count == 2, let n = Int(parts[1]) {
            album.setPageCount(n, side: parts[0] == "left" ? .left : .right, forSpread: index)
            await waitRelayout()
        }
        // `album.pageshuffle=left|right`: otra composición de esa página (la segunda de su lista).
        if let side = state["album.pageshuffle"].map({ $0 == "left" ? AlbumPageSide.left : .right }) {
            let options = album.pageOptions(forSpread: index, side: side)
            if options.count > 1 { album.setPage(options[1], side: side, forSpread: index) }
        }
        // `album.templateflow=1`: guarda el álbum como plantilla, crea otro desde ella y le mete
        // todas las fotos (como «Todas»).
        if state["album.templateflow"] != nil {
            album.saveAlbumTemplate(named: "Plantilla de prueba")
            if let template = AlbumTemplateStore.shared.albums.last {
                album.create(named: "Desde plantilla", template: template)
                album.toggleAll()
                await waitRelayout()
            }
        }
        // `album.compflow=1`: guarda la página izquierda del pliego que se ve y la aplica a la
        // izquierda del siguiente pliego que tenga ese mismo número de fotos en su izquierda.
        if state["album.compflow"] != nil, let counts = album.pageCounts(ofSpread: index) {
            album.saveComposition(named: "Página de prueba", place: .left, inSpread: index)
            if let template = AlbumTemplateStore.shared.compositions.last,
               let target = (index + 1..<(album.document?.spreads.count ?? 0)).first(where: { album.pageCounts(ofSpread: $0)?.left == counts.left }) {
                album.applyComposition(template, place: .left, inSpread: target)
                album.selectedSpread = target
            }
        }
        // `album.division=whole|pages|oneThird|twoThirds|auto`: la división del pliego que se ve.
        if let value = state["album.division"] {
            album.setDivision(AlbumSpreadDivision(rawValue: value), forSpread: index)
        }
        // `album.addtext=Texto`: pone una caja de texto en el centro con ese texto (blanco, 48 pt,
        // en negrita) y la deja elegida.
        if let value = state["album.addtext"] {
            album.addText(toPiece: index)
            album.editingText = nil
            if let id = album.selectedText {
                album.updateText(id, inPiece: index, action: "Texto") {
                    $0.text = value
                    $0.style = AlbumTextStyle(fontFamily: "Georgia", sizePt: 48, color: .white, alignment: .center, bold: true)
                }
            }
        }
        // `album.key=X`: como pulsar esa tecla de atajo (después de `album.pin`, sobre esa parte).
        if let key = state["album.key"] {
            try? await Task.sleep(for: .milliseconds(500))
            album.pillCommand = AlbumPillCommand(key: key)
            try? await Task.sleep(for: .milliseconds(500))
            await waitRelayout()
        }
        // `album.movespread=A,B`: lleva el pliego A delante del B (empezando en 1; B = nº de pliegos + 1,
        // al final). `album.duplicate=N` duplica el pliego N. `album.grid=1` abre «Todo el álbum».
        if let pair = state["album.movespread"]?.split(separator: ",").compactMap({ Int($0) }), pair.count == 2 {
            album.moveSpread(from: pair[0] - 1, to: pair[1] - 1)
        }
        if let n = state["album.duplicate"].flatMap(Int.init) { album.duplicateSpread(n - 1) }
        if state["album.grid"] != nil { album.showAllSpreads = true }
        // `album.select=N`: elige la casilla N (para ver su barra); `album.options=1` abre el panel «Pliego».
        if let n = state["album.select"].flatMap(Int.init), let cells = album.piece(index)?.layout.cells, cells.indices.contains(n - 1) {
            selectedCell = cells[n - 1].id
        }
        if state["album.options"] != nil { showSpreadOptions = true }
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
        // `album.stretch=full|left|right`: enciende «Estirar» en esa parte (tras `album.ratios`).
        if let value = state["album.stretch"], let place = AlbumBlockPlace(rawValue: value) {
            album.setStretch(true, place: place, forSpread: index)
        }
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

    /// Las flechas ← → del teclado van al pliego anterior o siguiente (sin botones a la vista: se
    /// cambia de pliego en la fila de miniaturas).
    private func navigation(index: Int) -> some View {
        let album = appState.album
        return ZStack {
            Button("") { album.selectedSpread = max(album.firstPiece, index - 1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(index <= album.firstPiece)
            Button("") { album.selectedSpread = min(document.spreads.count - 1, index + 1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(index >= document.spreads.count - 1)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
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

    /// La fila del pliego: el botón «Pliego», las acciones del pliego y de sus páginas
    /// (`AlbumSpreadActions`) y, al final, el estado. Lo de la casilla va en su barra, sobre ella;
    /// las reglas y la zona de corte, en la barra de arriba. ← → cambian de pliego.
    private func spreadRow(spread: AlbumSpread, index: Int, spec: AlbumSpec, isCover: Bool, density: AlbumRowDensity) -> some View {
        HStack(spacing: 10) {
            navigation(index: index)
            if isCover {
                if !appState.album.coverIsSinglePhoto {
                    coverTools(mode: .full)
                }
                Spacer(minLength: 0)
            } else {
                spreadOptions(spread: spread, index: index, spec: spec, mode: density == .minimal ? .icons : .full)
                    .fixedSize()
                AlbumSpreadActions(spreadIndex: index, spread: spread, spec: spec,
                                   glued: document.singleSide(ofSpread: index).map { $0 == .left ? AlbumPageSide.right : .left },
                                   density: density)
            }
            statusIcon(spread: spread, isCover: isCover)
        }
    }

    /// El botón «Pliego» con sus opciones (candado, sangre, separación, proporciones y libre).
    private func spreadOptions(spread: AlbumSpread, index: Int, spec: AlbumSpec, mode: AlbumToolMode) -> some View {
        HStack(spacing: 8) {
            Button { showSpreadOptions = true } label: {
                toolLabel("Pliego", short: "Pliego", systemImage: "slider.horizontal.3", mode: mode)
            }
            .caobaTip(tip("Pliego", "Candado, fotos a sangre, separación entre fotos, proporciones y pliego libre"))
            .popover(isPresented: $showSpreadOptions, arrowEdge: .top) {
                AlbumSpreadOptions(index: index)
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
/// Cuánto texto lleva la fila del pliego, según su ancho: todo, nombres cortos o solo iconos.
enum AlbumRowDensity {
    case full, compact, minimal

    init(width: CGFloat) {
        self = width >= 1130 ? .full : (width >= 860 ? .compact : .minimal)
    }
}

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
struct AlbumTemplatePicker: View {
    @Environment(AppState.self) private var appState
    let spread: AlbumSpread
    let index: Int
    let spec: AlbumSpec
    /// En un pliego de una página, la única página que se puede tocar.
    var single: AlbumPageSide? = nil
    /// Dónde empieza (la página de la pastilla desde la que se abre, o el pliego entero).
    var initialPlace: AlbumBlockPlace = .full
    let onApply: () -> Void

    @State private var place: AlbumBlockPlace = .full
    /// Las plantillas propias, y el nombre de la que se va a guardar (abre la pregunta).
    @State private var mine = AlbumTemplateStore.shared
    @State private var saveName: String?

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
            // Las propias de esta parte con este número de fotos, primero.
            let own = mine.compositions(scope: place == .full ? .spread : .page, photos: count)
            if !own.isEmpty {
                Text("Mis plantillas").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ownGrid(own, zone: zone)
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
                .frame(height: own.isEmpty ? 340 : 240)
            }
            HStack {
                Spacer()
                Button("Guardar esta composición…") { saveName = "" }
                    .disabled(count == 0)
                    .help("Guarda la forma de esta parte (sin fotos) en «Mis plantillas», para usarla en cualquier álbum")
            }
        }
        .padding(16)
        .frame(width: 460)
        .alert("Guardar esta composición", isPresented: Binding(get: { saveName != nil }, set: { if !$0 { saveName = nil } })) {
            TextField("Nombre", text: Binding(get: { saveName ?? "" }, set: { saveName = $0 }))
            Button("Guardar") {
                appState.album.saveComposition(named: saveName ?? "", place: place, inSpread: index)
                saveName = nil
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se guarda la forma, la separación y si va a sangre, sin las fotos.")
        }
        .onAppear {
            place = initialPlace
            if let single { place = single == .left ? .left : .right }
        }
    }

    /// Las plantillas propias: se aplican al pulsarlas y se borran con su menú.
    private func ownGrid(_ entries: [AlbumCompositionTemplate], zone: CGRect) -> some View {
        let album = appState.album
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: place == .full ? 120 : 70), spacing: 10)], spacing: 10) {
            ForEach(entries) { template in
                VStack(spacing: 3) {
                    AlbumLayoutPreview(layout: template.layout, spec: spec, page: template.scope == .page)
                        .aspectRatio(zone.width / zone.height, contentMode: .fit)
                    Text(template.name).font(.caption2).lineLimit(1)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    album.applyComposition(template, place: place, inSpread: index)
                    onApply()
                }
                .contextMenu {
                    Button("Borrar plantilla", role: .destructive) { mine.deleteComposition(template.id) }
                }
                .help(template.name)
            }
        }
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

/// Dibujo sencillo de una composición guardada: una página (su rejilla) o el pliego entero
/// (con lo que cruza el lomo, o los marcos de un pliego libre), con las casillas en gris.
struct AlbumLayoutPreview: View {
    let layout: AlbumSpreadLayout
    let spec: AlbumSpec
    /// Es una página: se dibuja su rejilla ocupando todo.
    var page = false

    var body: some View {
        if page, case .full(let block) = layout {
            AlbumNodePreview(node: block.node)
        } else {
            GeometryReader { geo in
                let size = spec.spreadSize
                let scale = min(geo.size.width / max(size.width, 1), geo.size.height / max(size.height, 1))
                let rects = layout.isFree ? layout.freeItems.map(\.rect) : layout.cellRects(spec).map(\.rect)
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(Color.white)
                    ForEach(Array(rects.enumerated()), id: \.offset) { _, rect in
                        Rectangle().fill(Color(white: 0.62))
                            .overlay(Rectangle().stroke(Color.white, lineWidth: layout.isFree ? 1 : 0))
                            .frame(width: rect.width * scale, height: rect.height * scale)
                            .offset(x: rect.minX * scale, y: rect.minY * scale)
                    }
                    // El lomo.
                    Rectangle().fill(Color(white: 0.4))
                        .frame(width: 1, height: size.height * scale)
                        .offset(x: size.width / 2 * scale)
                }
                .clipped()
            }
            .overlay(Rectangle().stroke(Color(white: 0.5), lineWidth: 1))
        }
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
        SpreadDropTarget(index: index, targeted: $targeted,
                         onDrop: { photo in appState.album.dropOnSpread(photo, index: index) },
                         onSpread: index == AlbumExport.coverIndex ? nil : { moved in appState.album.moveSpread(from: moved, to: index) })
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
                                             folder: appState.sourceFolder, showGuides: false, thumbnailSize: 240,
                                             texts: cover.texts, session: album.photoSession)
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
                                             glued: document.singleSide(ofSpread: index).map { $0 == .left ? AlbumPageSide.right : .left },
                                             texts: spread.texts, session: album.photoSession)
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
                            // Arrastrándolo sobre otro, se pone delante de él (con sus fotos).
                            .draggable(SpreadDropTarget.payload(index))
                            .contextMenu {
                                Button("Añadir pliego detrás") { album.selectedSpread = index; album.changeSpreadCount(by: 1) }
                                Button("Duplicar pliego") { album.duplicateSpread(index) }
                                // Fuera sus fotos (salen del álbum), casillas y división: en blanco.
                                Button("Vaciar pliego") { album.clearSpread(index) }
                                    .disabled(spread.layout.cells.isEmpty)
                                Button("Quitar pliego") { album.selectedSpread = index; album.changeSpreadCount(by: -1) }
                                    .disabled(document.spreads.count <= 1)
                                Divider()
                                // El candado del pliego (lo mismo que en el panel «Pliego»).
                                Button(spread.locked ? "Quitar candado" : "Poner candado") { album.toggleSpreadLock(index) }
                            }
                        }
                        // Al final, un pliego más.
                        if !document.spreads.isEmpty {
                            Button {
                                album.selectedSpread = document.spreads.count - 1
                                album.changeSpreadCount(by: 1)
                            } label: {
                                // Del mismo tamaño que una miniatura (con su número debajo, en blanco)
                                // y se pulsa en cualquier sitio del recuadro.
                                VStack(spacing: 2) {
                                    RoundedRectangle(cornerRadius: 6)
                                        .strokeBorder(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                        .frame(width: 156, height: 86)
                                        .overlay(Image(systemName: "plus").font(.title3).foregroundStyle(.secondary))
                                        .contentShape(RoundedRectangle(cornerRadius: 6))
                                    Text(verbatim: " ").font(.caption2).hidden()
                                }
                            }
                            .buttonStyle(.plain)
                            // Un pliego soltado aquí va al final.
                            .dropDestination(for: String.self) { items, _ in
                                guard let moved = SpreadDropTarget.spread(from: items) else { return false }
                                album.moveSpread(from: moved, to: document.spreads.count)
                                return true
                            }
                            .help(document.autoLayout
                                  ? "Añadir un pliego al final: las fotos se reparten de nuevo (los que tienen candado no se tocan)"
                                  : "Añadir un pliego en blanco al final; las fotos se reparten al pulsar «Repartir»")
                            .disabled(album.isRelayouting)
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
struct SpreadDropTarget: ViewModifier {
    let index: Int
    @Binding var targeted: Int?
    let onDrop: (String) -> Void
    /// Un pliego soltado encima (arrastrado de la fila o de la cuadrícula): va delante de este.
    var onSpread: ((Int) -> Void)? = nil

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted == index {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
            .dropDestination(for: String.self) { items, _ in
                if let moved = Self.spread(from: items) {
                    guard let onSpread, moved != index else { return false }
                    onSpread(moved)
                    return true
                }
                guard let photo = SpreadEditorCanvas.photo(from: items) else { return false }
                onDrop(photo)
                return true
            } isTargeted: { inside in
                if inside { targeted = index } else if targeted == index { targeted = nil }
            }
    }

    /// Lo que se arrastra al coger un pliego: «spread:<número>».
    static func payload(_ index: Int) -> String { "spread:\(index)" }

    static func spread(from items: [String]) -> Int? {
        items.first.flatMap { $0.hasPrefix("spread:") ? Int($0.dropFirst(7)) : nil }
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
        let items: [AlbumReview.Item]
        /// Abierta al exportar (o a mano, con «Revisar»).
        let exporting: Bool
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
            Button { pending = PendingExport(only: nil, items: album.review(), exporting: false) } label: {
                Label("Revisar", systemImage: "checklist")
            }
            .disabled(document.spreads.isEmpty)
            .help("Todo lo que conviene mirar antes de mandar el álbum al laboratorio")
            Button(isCover ? LocalizedStringKey("Exportar la portada") : LocalizedStringKey("Exportar este pliego")) { start(only: album.selectedSpread) }
                .disabled(!canExport)
            Button("Exportar álbum") { start(only: nil) }
                .buttonStyle(.borderedProminent)
                .disabled(!canExport)
        }
        .caobaPanel(padding: 8)
        // Para capturas: `--state album.review=1` abre la revisión cuando el álbum ya está repartido.
        .task {
            guard appState.launchState["album.review"] != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            for _ in 0..<60 where appState.album.isRelayouting || appState.album.pendingAnalysis > 0 { try? await Task.sleep(for: .milliseconds(250)) }
            pending = PendingExport(only: nil, items: appState.album.review(), exporting: false)
        }
        .sheet(item: $pending) { export in
            AlbumReviewSheet(items: export.items, exporting: export.exporting, onExport: {
                pending = nil
                album.export(only: export.only)
            }, onClose: { pending = nil })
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

    /// Exporta; si hay algo que mirar en lo que se exporta, antes sale la revisión.
    private func start(only: Int?) {
        let album = appState.album
        let items = album.review(spreads: only.map { [$0] })
        if items.isEmpty {
            album.export(only: only)
        } else {
            pending = PendingExport(only: only, items: items, exporting: true)
        }
    }
}

/// La revisión antes de exportar: todo lo que conviene mirar, por apartados y de más grave a
/// menos. Pulsar un aviso lleva a su pliego. Al exportar, «Exportar igualmente»; abierta a mano
/// con «Revisar», solo «Cerrar» (y si no hay nada, lo dice).
private struct AlbumReviewSheet: View {
    @Environment(AppState.self) private var appState
    let items: [AlbumReview.Item]
    /// Abierta al exportar (con «Exportar igualmente») o a mano.
    let exporting: Bool
    let onExport: () -> Void
    let onClose: () -> Void

    /// Los apartados, en orden: cada uno con su título, su explicación y sus avisos.
    private struct Section: Identifiable {
        let id: Int
        let title: LocalizedStringKey
        let detail: LocalizedStringKey
        let icon: String
        let color: Color
        let items: [AlbumReview.Item]
    }

    private var sections: [Section] {
        func of(_ test: (AlbumReview.Kind) -> Bool) -> [AlbumReview.Item] { items.filter { test($0.kind) } }
        let missing = of { $0 == .missing }
        let resolution = of { if case .resolution = $0 { return true }; return false }
        let faces = of { if case .face = $0 { return true }; return false }
        let texts = of { $0 == .textOutside }
        let empty = of {
            switch $0 { case .blankSpread, .blankPage, .emptyCells: return true; default: return false }
        }
        let album = of {
            switch $0 { case .unplaced, .spreadCount: return true; default: return false }
        }
        let veryLow = resolution.contains { if case .resolution(_, .veryLow) = $0.kind { return true }; return false }
        return [
            Section(id: 0, title: "Fotos que no se encuentran", detail: "Su fichero no está (disco desconectado o fichero movido): saldrían en blanco.",
                    icon: "questionmark.folder.fill", color: .red, items: missing),
            Section(id: 1, title: "Hay fotos que se amplían demasiado",
                    detail: "Sus píxeles no llegan para imprimirlas a ese tamaño y pueden verse blandas. Por debajo de 200 ppp efectivos, en naranja; por debajo de 150, en rojo.",
                    icon: "exclamationmark.triangle.fill", color: veryLow ? .red : .orange, items: resolution),
            Section(id: 2, title: "Hay caras que pueden quedar cortadas",
                    detail: "Están a menos del margen de seguridad del borde (la guillotina puede llevárselas) o en la franja del lomo (se pierden en el pliegue).",
                    icon: "person.crop.circle.badge.exclamationmark", color: .orange, items: faces),
            Section(id: 5, title: "Textos en el corte o en el lomo",
                    detail: "Están fuera del margen de seguridad (la guillotina puede cortarlos) o en la franja del lomo (se pierden en el pliegue).",
                    icon: "textformat", color: .orange, items: texts),
            Section(id: 3, title: "Casillas vacías y pliegos en blanco", detail: "Saldrán en blanco en el álbum impreso.",
                    icon: "rectangle.dashed", color: .orange, items: empty),
            Section(id: 4, title: "El álbum", detail: "Fotos marcadas que no están en ningún pliego, o un número de pliegos distinto del fijado.",
                    icon: "book", color: .orange, items: album),
        ].filter { !$0.items.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Revisión antes de exportar").font(.title3.weight(.semibold))
            if items.isEmpty {
                Label("Todo listo para exportar", systemImage: "checkmark.seal.fill")
                    .font(.headline).foregroundStyle(.green)
                Text("No hay fotos que falten ni que se amplíen demasiado, caras en peligro, casillas vacías ni fotos sin colocar.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Pulsa un aviso para ir a su pliego y arreglarlo.").font(.callout).foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(sections) { section in sectionView(section) }
                    }
                }
                .frame(maxHeight: 420)
            }
            HStack {
                Spacer()
                if exporting {
                    Button("Volver", role: .cancel) { onClose() }
                        .keyboardShortcut(.cancelAction)
                    Button("Exportar igualmente") { onExport() }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Cerrar") { onClose() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func sectionView(_ section: Section) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(section.title, systemImage: section.icon)
                .font(.headline).foregroundStyle(section.color)
            Text(section.detail).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                    row(item, color: section.color)
                    Divider()
                }
            }
        }
    }

    /// Un aviso: dónde, qué foto y lo que pasa. Pulsándolo, a su pliego.
    private func row(_ item: AlbumReview.Item, color: Color) -> some View {
        Button {
            appState.album.goTo(item)
            onClose()
        } label: {
            HStack {
                Circle().fill(dotColor(item.kind, fallback: color)).frame(width: 9, height: 9)
                pieceName(item.spread).monospacedDigit().frame(width: 80, alignment: .leading)
                if let photo = item.photo {
                    // En los avisos de texto, el propio texto (sin cortarlo por las barras).
                    Text(item.kind == .textOutside ? photo : AlbumPhotoRef.displayName(photo)).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                what(item.kind).foregroundStyle(dotColor(item.kind, fallback: color))
                if item.spread != nil { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Sin el marco del foco del teclado (salía en la primera fila al abrirse).
        .focusEffectDisabled()
        .disabled(item.spread == nil)
    }

    private func dotColor(_ kind: AlbumReview.Kind, fallback: Color) -> Color {
        if case .resolution(_, let level) = kind { return level == .veryLow ? .red : .orange }
        return fallback
    }

    /// «Pliego 3», «Portada» o, para lo del álbum entero, nada.
    @ViewBuilder
    private func pieceName(_ index: Int?) -> some View {
        if let index {
            index == AlbumExport.coverIndex ? Text("Portada") : Text("Pliego \(index + 1)")
        } else {
            Text(verbatim: "")
        }
    }

    private func what(_ kind: AlbumReview.Kind) -> Text {
        switch kind {
        case .missing: return Text("No se encuentra")
        case .resolution(let ppi, _): return Text("\(Int(ppi.rounded())) ppp")
        case .face(let risk): return risk == .cut ? Text("Cara en el corte") : Text("Cara en el lomo")
        case .textOutside: return Text("Texto fuera del margen")
        case .blankSpread: return Text("Pliego en blanco")
        case .blankPage(let side): return side == .left ? Text("Página izquierda en blanco") : Text("Página derecha en blanco")
        case .emptyCells(let n): return n == 1 ? Text("1 casilla vacía") : Text("\(n) casillas vacías")
        case .unplaced(let n): return n == 1 ? Text("1 foto sin colocar") : Text("\(n) fotos sin colocar")
        case .spreadCount(let expected, let actual): return Text("\(actual) pliegos de \(expected)")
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
