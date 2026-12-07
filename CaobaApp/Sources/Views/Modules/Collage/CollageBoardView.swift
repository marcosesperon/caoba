import SwiftUI
import CaobaCore

/// Collage: los collages y carruseles de Instagram con nombre de la sesión, como el álbum. Arriba el collage
/// abierto con sus acciones (componer, deshacer, opciones de salida, generar); a la izquierda la
/// lista de fotos; en el centro el collage elegido en grande y abajo la fila de collages.
struct CollageBoardView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager

    @State private var newName: String?
    @State private var renameText: String?
    @State private var confirmDelete = false
    @State private var showCompose = false
    @State private var showOptions = false
    /// Alto de la fila de collages (se recuerda).
    @AppStorage("collage.stripHeight") private var stripHeight = 190.0

    private var collage: CollageWorkspace { appState.collage }

    var body: some View {
        Group {
            if collage.library == nil {
                ContentUnavailableView("Sin sesión", systemImage: "square.grid.2x2",
                                       description: Text("Abre una sesión o una carpeta de fotos para hacer collages."))
            } else if let document = collage.document {
                VStack(spacing: 12) {
                    header(document)
                        .caobaPanel(padding: 8)
                    HSplitView {
                        PhotoListPanel(model: collage, texts: document.isCarousel ? .carousel : .collage)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .caobaPanel()
                            .padding(.trailing, 6)
                            .frame(minWidth: 230, idealWidth: 270, maxWidth: 900)
                        BottomSplit(bottomHeight: $stripHeight, minTop: 300, minBottom: 130) {
                            CollageEditorPanel(document: document)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .caobaPanel()
                        } bottom: {
                            CollageStrip(document: document)
                                .caobaPanel()
                        }
                        .padding(.leading, 6)
                        .frame(minWidth: 560, maxWidth: .infinity)
                        .layoutPriority(1)
                    }
                    // Abajo, como en el álbum: dónde se genera, qué tamaño y los botones de generar.
                    generateBar(document)
                }
            } else {
                noCollages
            }
        }
        .sheet(isPresented: Binding(get: { newName != nil }, set: { if !$0 { newName = nil } })) {
            NewCollageSheet(name: newName ?? "", format: savedCarouselFormat) { name, carousel in
                let settings = PresetStore.shared.last(.collage, as: CollageSettings.self) ?? CollageSettings()
                collage.create(named: name, settings: settings, carousel: carousel)
                newName = nil
            } cancel: { newName = nil }
        }
        .sheet(isPresented: $showCompose) {
            if let document = collage.document {
                CollageComposeSheet(compose: document.compose, keepRatios: document.fitGap != nil, carousel: document.carouselFormat) { compose, mode in
                    collage.updateCompose(compose)
                    collage.composeAll(mode: mode)
                }
            }
        }
        .alert("Renombrar collage", isPresented: Binding(get: { renameText != nil }, set: { if !$0 { renameText = nil } })) {
            TextField("Nombre", text: Binding(get: { renameText ?? "" }, set: { renameText = $0 }))
            Button("Renombrar") { if let text = renameText { collage.rename(to: text) } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog(Text("¿Borrar el collage «\(collage.name ?? "")»?"), isPresented: $confirmDelete) {
            Button("Mover a la Papelera", role: .destructive) { collage.deleteCurrent() }
        } message: {
            Text("Su carpeta, con las imágenes generadas dentro, va a la Papelera.")
        }
        .alert("Collage", isPresented: Binding(get: { collage.lastError != nil }, set: { if !$0 { collage.lastError = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(collage.lastError ?? "")
        }
        .alert("Fotos que no caben", isPresented: Binding(get: { collage.notice != nil }, set: { if !$0 { collage.notice = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(collage.notice ?? "")
        }
        .onDisappear { collage.flushSave() }
        .onAppear { collage.undoManager = undoManager }
        .onChange(of: undoManager) { collage.undoManager = undoManager }
        .task { await applyLaunchState() }
    }

    private var noCollages: some View {
        ContentUnavailableView {
            Label("Sin collages en esta sesión", systemImage: "square.grid.2x2")
        } description: {
            Text("Crea un collage o un carrusel de Instagram y carga sus fotos. Cada sesión puede tener varios, cada uno con su lista de fotos, y se guardan en la carpeta Collages.")
        } actions: {
            HStack {
                if !collage.names.isEmpty {
                    Menu("Abrir") {
                        ForEach(collage.names, id: \.self) { name in Button(name) { collage.open(name) } }
                    }
                    .fixedSize()
                }
                Button("Nuevo collage…") { newName = "" }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    // MARK: - Cabecera

    private func header(_ document: CollageDocument) -> some View {
        HStack(spacing: 10) {
            Picker("Collage", selection: Binding(get: { collage.name }, set: { collage.open($0) })) {
                ForEach(collage.names, id: \.self) { Text($0).tag(Optional($0)) }
            }
            .labelsHidden()
            .fixedSize()
            if let format = document.carouselFormat {
                // Es un carrusel: se ve de un vistazo (el formato se cambia en «Opciones»).
                Label("Carrusel \(format.label)", systemImage: "rectangle.split.3x1")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    .fixedSize()
            }
            Button { newName = "" } label: { Image(systemName: "plus") }
                .help("Nuevo collage")
            undoButtons
            Menu {
                Button("Duplicar") { collage.duplicate() }
                Button("Renombrar…") { renameText = collage.name }
                Divider()
                Button("Borrar…", role: .destructive) { confirmDelete = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Divider().frame(height: 16)
            Button("Componer…") { showCompose = true }
                .disabled(collage.photoList.isEmpty)
                .help(document.isCarousel
                      ? "Reparte las fotos en tramos del carrusel (hasta 10 diapositivas), al azar o según su contenido. Los tramos con candado no se tocan."
                      : "Reparte las fotos en collages con las plantillas que elijas, al azar o según su contenido. Los collages con candado no se tocan.")
            Button("Aleatorio") { collage.composeAll(mode: .random) }
                .disabled(collage.usedPhotos.isEmpty)
                .help("Vuelve a sortear las plantillas de los collages sin candado, con las mismas fotos")
            Toggle("Recomponer al meter fotos", isOn: Binding(get: { collage.document?.autoRecompose ?? false }, set: { collage.setAutoRecompose($0) }))
                .toggleStyle(.checkbox)
                .help("Marcada, una foto que entra y no tiene casilla vacía recompone desde el collage que se ve (los de candado y los libres no se tocan). Desmarcada, solo entra en una casilla vacía y no se mueve nada más, como el reparto a mano del álbum.")
            if let progress = collage.composeProgress {
                ComposeProgressView(progress: progress) { collage.cancelCompose() }
            }
            Text(summary(document))
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Button { showOptions = true } label: { Label("Opciones", systemImage: "slider.horizontal.3") }
                .popover(isPresented: $showOptions, arrowEdge: .bottom) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if let format = document.carouselFormat {
                                OptionGroup(title: "Carrusel") {
                                    LabeledRow("Formato") {
                                        Picker("", selection: Binding(get: { collage.document?.carouselFormat ?? format }, set: { collage.changeFormat($0) })) {
                                            ForEach(CarouselFormat.allCases) { f in
                                                Text("\(f.label) · \(f.slideSize.width)×\(f.slideSize.height)").tag(f)
                                            }
                                        }
                                        .frame(maxWidth: 220, alignment: .leading).labelsHidden()
                                    }
                                }
                            }
                            CollageOutputForm(settings: Binding(get: { collage.document?.settings ?? document.settings },
                                                                set: { settings in
                                                                    collage.updateSettings(settings)
                                                                    PresetStore.shared.saveLast(settings, module: .collage)
                                                                }),
                                              carousel: document.isCarousel,
                                              respectCuts: document.isCarousel
                                                ? Binding(get: { collage.document?.respectCuts ?? true }, set: { collage.setRespectCuts($0) })
                                                : nil,
                                              estimate: estimate(document))
                        }
                        .padding(16)
                    }
                    .frame(width: 470, height: 620)
                }
        }
    }

    /// ↶ ↷: deshacer y rehacer (lo mismo que ⌘Z y ⇧⌘Z), como en el álbum.
    private var undoButtons: some View {
        // `undoToken` cambia con cada paso: así los botones se encienden y apagan a tiempo.
        let _ = collage.undoToken
        let canUndo = undoManager?.canUndo ?? false
        let canRedo = undoManager?.canRedo ?? false
        return HStack(spacing: 2) {
            Button { collage.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!canUndo)
                .help(canUndo ? (undoManager?.undoMenuItemTitle ?? "") : L("Nada que deshacer"))
            Button { collage.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!canRedo)
                .help(canRedo ? (undoManager?.redoMenuItemTitle ?? "") : L("Nada que rehacer"))
        }
    }

    /// «4 collages · 14 de 40 fotos» o, en un carrusel, «7 de 10 diapositivas · 14 de 40 fotos».
    private func summary(_ document: CollageDocument) -> String {
        if document.isCarousel {
            return L("\(document.slideCount) de \(Carousel.maxSlides) diapositivas · \(document.usedPhotos.count) de \(collage.photoList.count) fotos")
        }
        return L("\(document.collages.count) collages · \(document.usedPhotos.count) de \(collage.photoList.count) fotos")
    }

    /// El formato del carrusel guardado en la sesión (el de antes), para empezar el nuevo con él.
    private var savedCarouselFormat: CarouselFormat {
        appState.sourceFolder.flatMap(CollageFolderSettings.load(from:))?.carousel?.format.flatMap(CarouselFormat.init(rawValue:)) ?? .portrait4x5
    }

    private var generateHelp: String {
        guard let folder = collage.outputFolder else { return "" }
        return L("Genera las imágenes en «\(folder.path)»; las de la vez anterior que ya no tocan van a la Papelera")
    }

    // MARK: - Generar (abajo, como «Exportar» en el álbum)

    /// La carpeta donde se genera («Collages/Paseo»), el tamaño que sale y los botones: en un
    /// collage, «Generar este collage» y «Generar todos»; en un carrusel, «Generar carrusel» (sale
    /// entero: las diapositivas van cortadas de la misma panorámica).
    private func generateBar(_ document: CollageDocument) -> some View {
        let busy = document.usedPhotos.isEmpty || appState.jobRunner.isBusy || collage.composeProgress != nil
        let current = document.collages.indices.contains(collage.selectedItem) ? document.collages[collage.selectedItem] : nil
        return HStack(spacing: 10) {
            Image(systemName: "folder").foregroundStyle(.secondary)
            Text(folderText)
                .lineLimit(1).truncationMode(.middle)
                .help(generateHelp)
            Text(verbatim: L("\(estimate(document)) · JPEG"))
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if document.isCarousel {
                Button("Generar carrusel") { collage.generate() }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy)
            } else {
                Button("Generar este collage") { collage.generate(only: collage.selectedItem) }
                    .disabled(busy || (current?.placedPhotos.isEmpty ?? true))
                Button("Generar todos") { collage.generate() }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy)
            }
        }
        .caobaPanel(padding: 8)
    }

    /// «Collages/Paseo».
    private var folderText: String {
        guard let folder = collage.outputFolder else { return "" }
        return "\(folder.deletingLastPathComponent().lastPathComponent)/\(folder.lastPathComponent)"
    }

    private func estimate(_ document: CollageDocument) -> String {
        if let format = document.carouselFormat {
            return "\(max(1, document.slideCount)) × \(format.slideSize.width) × \(format.slideSize.height) px"
        }
        // El del collage que se ve (cada collage puede tener otra proporción).
        let rows = collage.rows
        let selected = document.collages.indices.contains(collage.selectedItem) ? document.collages[collage.selectedItem].id : nil
        guard let template = (rows.first { $0.id == selected } ?? rows.first)?.template else { return "" }
        let size = template.canvasSize(longestSide: min(CollageOptions.maxDimension, max(100, document.settings.longestSide)))
        return "≈ \(size.width) × \(size.height) px"
    }

    // MARK: - Para capturas y pruebas

    /// `--state collage.demo=Nombre` crea (si no existe) un collage con ese nombre y lo compone con
    /// todas las fotos (con `collage.carousel=4x5`, un carrusel); `collage.item=N` elige el collage N y `collage.cell=N` su casilla N;
    /// `collage.free=1` lo pasa a libre; `collage.options=1` y `collage.compose=1` abren sus ventanas.
    private func applyLaunchState() async {
        let state = appState.launchState
        guard let demo = state["collage.demo"] else { return }
        for _ in 0..<40 where collage.library == nil || appState.files.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
        if collage.names.contains(demo) {
            collage.open(demo)
        } else {
            // `collage.carousel=4x5|1x1|3x4`: lo crea como carrusel de ese formato.
            collage.create(named: demo, settings: PresetStore.shared.last(.collage, as: CollageSettings.self) ?? CollageSettings(),
                           carousel: state["collage.carousel"].flatMap(CarouselFormat.init(rawValue:)))
            if state["collage.keepRatios"] == "0", var settings = collage.document?.settings {
                settings.keepPrintRatios = false
                collage.updateSettings(settings)
            }
            collage.toggleAll()
        }
        // Si compone según el contenido, se espera a que acabe.
        try? await Task.sleep(for: .milliseconds(300))
        for _ in 0..<120 where collage.composeProgress != nil { try? await Task.sleep(for: .milliseconds(250)) }
        if let item = state["collage.item"].flatMap(Int.init) { collage.selectedItem = max(0, item - 1) }
        if let cell = state["collage.cell"].flatMap(Int.init) { collage.selectedCell = max(0, cell - 1) }
        // `collage.free=1`: pasa a libre el collage elegido.
        if state["collage.free"] == "1" { collage.makeFree(item: collage.selectedItem) }
        // `collage.step=N` pasa N composiciones (‹ ›) y `collage.count=±N` cambia las fotos (− N +)
        // del collage elegido (para pruebas).
        if let steps = state["collage.step"].flatMap(Int.init) {
            for _ in 0..<abs(steps) { collage.stepComposition(steps > 0 ? 1 : -1, item: collage.selectedItem) }
        }
        if let delta = state["collage.count"].flatMap(Int.init) {
            for _ in 0..<abs(delta) { collage.changePhotoCount(delta > 0 ? 1 : -1, item: collage.selectedItem) }
        }
        // `collage.generate=1` genera todos (para pruebas).
        if state["collage.generate"] == "1" { collage.generate() }
        if state["collage.options"] == "1" { showOptions = true }
        if state["collage.compose"] == "1" { showCompose = true }
    }
}

/// Nombre y tipo del nuevo: collages o carrusel de Instagram (con su formato).
private struct NewCollageSheet: View {
    @State var name: String
    @State var format: CarouselFormat
    @State private var isCarousel = false
    let create: (String, CarouselFormat?) -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nuevo").font(.headline)
            Picker("", selection: $isCarousel) {
                Text("Collages").tag(false)
                Text("Carrusel de Instagram").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden()
            .frame(width: 300)
            if isCarousel {
                Picker("Formato", selection: $format) {
                    ForEach(CarouselFormat.allCases) { f in
                        Text("\(f.label) · \(f.slideSize.width)×\(f.slideSize.height)").tag(f)
                    }
                }
                .frame(width: 300)
            }
            TextField("Nombre", text: $name, prompt: Text(isCarousel ? "Carrusel" : "Collage"))
                .frame(width: 300)
            Text(isCarousel
                 ? "Una tira de hasta 10 diapositivas que se corta al generar. Empieza con la lista de fotos de la sesión y sin tramos: pulsa fotos para meterlas o «Componer…» para repartirlas."
                 : "Empieza con la lista de fotos de la sesión y sin collages: pulsa fotos para meterlas o «Componer…» para repartirlas.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 300, alignment: .leading)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { cancel() }.keyboardShortcut(.cancelAction)
                Button("Crear") { create(name, isCarousel ? format : nil) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }
}

/// «Componer…»: con qué plantillas y cómo se reparten las fotos de los collages sin candado.
private struct CollageComposeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var state: ComposeSheetState
    @State private var selected: Set<String>
    let keepRatios: Bool
    /// En un carrusel, su formato: se eligen tramos (y se guardan sin formato).
    let carousel: CarouselFormat?
    let compose: (ComposeSettings, ComposeMode) -> Void

    init(compose saved: ComposeSettings, keepRatios: Bool, carousel: CarouselFormat?, compose: @escaping (ComposeSettings, ComposeMode) -> Void) {
        _state = State(initialValue: ComposeSheetState(saved))
        // Sin nada marcado, de partida las de rejilla de 1 a 4 fotos (en un carrusel, todos los tramos).
        let chosen = Set(saved.selectedTemplates ?? [])
        let defaults = carousel.map { CarouselTemplates.templates(for: $0) } ?? CollageWorkspace.defaultTemplates
        _selected = State(initialValue: chosen.isEmpty ? Set(defaults.map { Self.key($0, carousel: carousel) }) : chosen)
        self.keepRatios = keepRatios
        self.carousel = carousel
        self.compose = compose
    }

    /// Lo que se guarda de cada plantilla: su id o, en un carrusel, el tramo sin formato.
    private static func key(_ template: CollageTemplate, carousel: CarouselFormat?) -> String {
        carousel == nil ? template.id : CarouselTemplates.baseID(of: template)
    }

    private var visible: [CollageTemplate] {
        if let carousel { return CarouselTemplates.templates(for: carousel) }
        return CollageTemplates.filter(photos: state.filters.photos, aspectLabel: state.filters.aspect, type: state.filters.type)
    }

    /// Las marcadas, con los ids de las que se ven (para el selector y «Todas las visibles»).
    private var selectedIDs: Set<String> {
        Set(visible.filter { selected.contains(Self.key($0, carousel: carousel)) }.map(\.id))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(carousel == nil ? "Componer los collages" : "Componer el carrusel").font(.headline)
            Text(state.mode == .random
                 ? "Las fotos de los collages sin candado (y las que aún no están en ninguno) se reparten al azar entre las plantillas marcadas, en el orden de la lista."
                 : "Se analizan las fotos para dar a cada grupo la plantilla que mejor le encaje. Los collages con candado no se tocan.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ComposeModeControls(mode: $state.mode, allowReorder: $state.allowReorder)
            if carousel == nil { TemplateFilters(filters: $state.filters) }
            TemplatePicker(templates: visible, selected: selectedIDs, markUnfittable: keepRatios) { template in
                let key = Self.key(template, carousel: carousel)
                if selected.contains(key) { selected.remove(key) } else { selected.insert(key) }
            }
            .frame(minHeight: 320)
            HStack {
                Toggle("Todas las visibles", isOn: Binding(
                    get: { !visible.isEmpty && visible.allSatisfy { selected.contains(Self.key($0, carousel: carousel)) } },
                    set: { on in
                        let keys = visible.map { Self.key($0, carousel: carousel) }
                        if on { selected.formUnion(keys) } else { selected.subtract(keys) }
                    }
                )).toggleStyle(.checkbox)
                if carousel == nil { HiddenSelectionNotice(selection: $selected, visible: visible) }
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Componer") {
                    compose(state.settings(selectedTemplates: selected), state.mode)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(selected.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 720, height: 640)
    }
}
