import SwiftUI
import AVKit
import UniformTypeIdentifiers
import CaobaCore

/// Pestañas del centro: el frame elegido y los ajustes generales del vídeo.
enum SlideshowTab: String, Hashable {
    case frame, video, extras, music
}

/// Slideshow: los slideshows con nombre de la sesión, como el álbum y el Collage. Arriba el
/// slideshow abierto con sus acciones y plantillas; a la izquierda la lista de fotos (en Fotos, la
/// lista es el vídeo); en el centro las pestañas Frame | Vídeo | Portada y texto | Música; debajo
/// el timeline, y abajo del todo la barra de generar.
struct SlideshowView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @State private var tab: SlideshowTab = .frame
    @State private var showComposePicker = false
    @State private var showAddPicker = false
    @State private var showNew = false
    @State private var renameText: String?
    @State private var confirmDelete = false
    /// Alto del timeline (se recuerda).

    private var workspace: SlideshowWorkspace { appState.slideshow }

    var body: some View {
        Group {
            if workspace.library == nil {
                ContentUnavailableView("Sin sesión", systemImage: "film",
                                       description: Text("Abre una sesión o una carpeta de fotos para hacer slideshows."))
            } else if let document = workspace.document {
                // Con otro slideshow abierto la vista se rehace (y sus `onAppear` van con el nuevo).
                content(document)
                    .id(ObjectIdentifier(document))
            } else {
                noSlideshows
            }
        }
        .sheet(isPresented: $showNew) {
            NewSlideshowSheet(sessionTemplate: sessionTemplateName) { name, mode, format, template in
                workspace.create(named: name, mode: mode, format: format, template: template)
                tab = .frame
                showNew = false
            } cancel: { showNew = false }
        }
        .alert("Renombrar slideshow", isPresented: Binding(get: { renameText != nil }, set: { if !$0 { renameText = nil } })) {
            TextField("Nombre", text: Binding(get: { renameText ?? "" }, set: { renameText = $0 }))
            Button("Renombrar") { if let text = renameText { workspace.rename(to: text) } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog(Text("¿Borrar el slideshow «\(workspace.name ?? "")»?"), isPresented: $confirmDelete) {
            Button("Mover a la Papelera", role: .destructive) { workspace.deleteCurrent() }
        } message: {
            Text("Su carpeta, con el vídeo generado dentro, va a la Papelera.")
        }
        .alert("Slideshow", isPresented: Binding(get: { workspace.lastError != nil }, set: { if !$0 { workspace.lastError = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(workspace.lastError ?? "")
        }
        .onDisappear { workspace.flushSave() }
        .task { await applyDemoState() }
    }

    /// Sin ningún slideshow: crear uno (o abrir uno, si los hay), en el centro.
    private var noSlideshows: some View {
        ContentUnavailableView {
            Label("Sin slideshows en esta sesión", systemImage: "film")
        } description: {
            Text("Crea un slideshow de fotos o de collages. Cada sesión puede tener varios, cada uno con su lista de fotos, y se guardan en la carpeta Slideshows.")
        } actions: {
            HStack {
                if !workspace.names.isEmpty {
                    Menu("Abrir") {
                        ForEach(workspace.names, id: \.self) { name in Button(name) { workspace.open(name) } }
                    }
                    .fixedSize()
                }
                Button("Nuevo slideshow…") { showNew = true }
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func content(_ doc: SlideshowDocument) -> some View {
        @Bindable var doc = doc
        VStack(spacing: 12) {
            header(doc)
                .caobaPanel(padding: 8)
            HSplitView {
                Group {
                    // En Collages, la lista del editor del Collage (la reserva, con sus marcas).
                    if doc.mode == .collage {
                        PhotoListPanel(model: doc.collageEditor, texts: .slideshowCollages)
                    } else {
                        PhotoListPanel(model: doc, texts: .slideshow)
                    }
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .caobaPanel()
                    .padding(.trailing, 6)
                    .frame(minWidth: 230, idealWidth: 270, maxWidth: 900)
                // El timeline ocupa abajo lo que necesita y el resto es para las pestañas (sin divisor).
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        tabPicker(doc)
                        tabContent(doc)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .caobaPanel()
                    SlideshowTimelineView(doc: doc)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 6)
                .frame(minWidth: 560, maxWidth: .infinity)
                .layoutPriority(1)
            }
            SlideshowActionBar(doc: doc, folderText: folderText)
        }
        // Al elegir algo en el timeline o en la lista, se ve en «Frame».
        .onChange(of: doc.selection) { if doc.selection != .none { tab = .frame } }
        .alert("Slideshow", isPresented: Binding(get: { doc.lastError != nil }, set: { if !$0 { doc.lastError = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(doc.lastError ?? "")
        }
        .onChange(of: appState.configResetToken) { doc.resetToDefaults() }
        .onAppear {
            // Para capturas desde línea de comandos: `--state slideshow.compose=open` abre la hoja de Componer
            // (en un slideshow de Collages).
            if appState.launchState["slideshow.compose"] != nil, doc.mode == .collage { showComposePicker = true }
            if appState.launchState["slideshow.add"] != nil, doc.mode == .collage { showAddPicker = true }
            // Para pruebas: `--state slideshow.saveTemplate=<nombre>` guarda el montaje como plantilla.
            if let name = appState.launchState["slideshow.saveTemplate"] {
                // Con un momento de espera: el montaje de la carpeta se carga después de este `onAppear`.
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    PresetStore.shared.save(doc.currentTemplate, named: name, module: .slideshow)
                }
            }
            // `--state text.demo=card|overlay`: título, cierre y pies de ejemplo; `slideshow.generate=/ruta.mp4` genera una vista previa ahí.
            if let demo = appState.launchState["text.demo"] {
              // Se espera a que esté leída la carpeta: si no, su configuración pisa los textos.
              Task {
                var waits = 0
                while doc.files.isEmpty && waits < 40 { try? await Task.sleep(for: .milliseconds(250)); waits += 1 }
                let carry = appState.launchState["text.carry"] != nil
                // Cada tarjeta lleva su estilo: el de la app, con los retoques que pida la prueba.
                var demoStyle = TextStyle.title
                if carry { demoStyle.animation = .fade; demoStyle.animationDuration = 0.5; demoStyle.exitAnimation = .fade; demoStyle.exitDuration = 0.5 }
                let animation = appState.launchState["text.animation"].flatMap(TextAnimation.init(rawValue:))
                if let animation { demoStyle.animation = animation; demoStyle.animationDuration = 1 }
                // `text.title` y `text.subtitle` cambian los textos del título de ejemplo.
                var title = TextCard(text: appState.launchState["text.title"] ?? "Alex & Sofi",
                                     subtitle: appState.launchState["text.subtitle"] ?? "Biar, julio de 2025", background: demo == "overlay" ? nil : .black, duration: carry ? 3 : 4,
                                     style: demoStyle, anchor: TextCard.startAnchor)
                title.carryNext = carry; title.carryNextSeconds = 2
                var closing = TextCard(text: "Gracias", subtitle: "caobafoto.com", background: .black, duration: carry ? 3 : 4, style: demoStyle, anchor: TextCard.endAnchor)
                closing.carryPrevious = carry; closing.carryPreviousSeconds = 2
                doc.textCards = [title, closing]
                // `text.section=1`: un título de sección superpuesto ante el tercer elemento (cuando haya fotos).
                if appState.launchState["text.section"] != nil {
                    Task {
                        var attempts = 0
                        while doc.items.filter({ !$0.isText }).count < 3 && attempts < 40 { try? await Task.sleep(for: .milliseconds(250)); attempts += 1 }
                        guard let third = doc.items.filter({ !$0.isText }).dropFirst(2).first else { return }
                        var sectionStyle = demoStyle
                        sectionStyle.anchor = .bottomRight; sectionStyle.animation = .slideLeft; sectionStyle.animationDuration = 0.75
                        doc.textCards.append(TextCard(text: "Segunda parte", subtitle: "", background: nil, duration: 3, style: sectionStyle, anchor: third.id))
                    }
                }
                if carry { doc.transitionChoice = .kind(.crossfade); doc.transitionDuration = 1; doc.itemTransitions = [:] }
                if let animation { doc.captionStyle.animation = animation; doc.captionStyle.animationDuration = 0.75 }
                doc.captionPattern = "{n} de {total} · {nombre}"
                if appState.launchState["slideshow.tab"] == nil { tab = .extras }
              }
            }
            if let path = appState.launchState["slideshow.generate"] {
                Task {
                    var attempts = 0
                    while doc.files.isEmpty && attempts < 40 { try? await Task.sleep(for: .milliseconds(250)); attempts += 1 }
                    doc.generateForTest(to: URL(fileURLWithPath: path))
                }
            }
            // `--state slideshow.queue=1`: «Generar vídeo» de verdad (a la carpeta del slideshow), para
            // probar la cola de vídeos con varias ventanas.
            if appState.launchState["slideshow.queue"] != nil {
                Task {
                    var attempts = 0
                    while doc.files.isEmpty && attempts < 40 { try? await Task.sleep(for: .milliseconds(250)); attempts += 1 }
                    doc.generate()
                }
            }
            // `--state slideshow.recompose=1`: pulsa «Recomponer»; `slideshow.swap=N,M` intercambia
            // las fotos N y M de la lista (como al soltar una sobre otra). Para pruebas.
            // `--state slideshow.composeAll=random|content`: «Componer» en un slideshow de Collages (para pruebas).
            if let mode = appState.launchState["slideshow.composeAll"].flatMap(ComposeMode.init(rawValue:)), doc.mode == .collage {
                Task {
                    var attempts = 0
                    while doc.files.isEmpty && attempts < 40 { try? await Task.sleep(for: .milliseconds(250)); attempts += 1 }
                    doc.composeSheet.mode = mode
                    doc.compose()
                }
            }
            if appState.launchState["slideshow.recompose"] != nil || appState.launchState["slideshow.swap"] != nil
                || appState.launchState["slideshow.composeAll"] != nil || appState.launchState["slideshow.exclude"] != nil {
                Task {
                    var attempts = 0
                    while doc.files.isEmpty && attempts < 40 { try? await Task.sleep(for: .milliseconds(250)); attempts += 1 }
                    if let pair = appState.launchState["slideshow.swap"]?.split(separator: ",").compactMap({ Int($0) }), pair.count == 2,
                       doc.photoList.indices.contains(pair[0] - 1), doc.photoList.indices.contains(pair[1] - 1) {
                        doc.swapPhotos(doc.photoList[pair[0] - 1], doc.photoList[pair[1] - 1])
                    }
                    // `slideshow.exclude=N,M`: quita del vídeo esas fotos de la lista (siguen en ella).
                    for n in appState.launchState["slideshow.exclude"]?.split(separator: ",").compactMap({ Int($0) }) ?? []
                    where doc.photoList.indices.contains(n - 1) {
                        doc.setInVideo(doc.photoList[n - 1], false)
                    }
                    // `slideshow.dropBefore=N,M`: como soltar la foto N de la lista delante de la M en el timeline.
                    if let pair = appState.launchState["slideshow.dropBefore"]?.split(separator: ",").compactMap({ Int($0) }), pair.count == 2,
                       doc.photoList.indices.contains(pair[0] - 1), doc.photoList.indices.contains(pair[1] - 1) {
                        let moved = doc.photoList[pair[0] - 1], target = doc.photoList[pair[1] - 1]
                        doc.movePhoto(moved, to: target, after: false)
                    }
                    if appState.launchState["slideshow.recompose"] != nil { doc.recompose() }
                    // `slideshow.undo=1`: al acabar, deshace el último paso (para probar ⌘Z).
                    if appState.launchState["slideshow.undo"] != nil {
                        try? await Task.sleep(for: .milliseconds(500))
                        for _ in 0..<120 where doc.composeProgress != nil || doc.collageEditor.composeProgress != nil { try? await Task.sleep(for: .milliseconds(250)) }
                        try? await Task.sleep(for: .milliseconds(1200))
                        doc.undo()
                    }
                }
            }
            // `--state slideshow.preview=1`: pulsa «Vista previa» en cuanto haya fotos (para pruebas).
            if appState.launchState["slideshow.preview"] != nil {
                Task {
                    var attempts = 0
                    while !doc.canPreview && attempts < 40 { try? await Task.sleep(for: .milliseconds(250)); attempts += 1 }
                    doc.preview()
                }
            }
            // `--state slideshow.tab=frame|video|extras|music`: abre esa pestaña.
            if let name = appState.launchState["slideshow.tab"], let wanted = SlideshowTab(rawValue: name) { tab = wanted }
            // `--state slideshow.select=collage|photo|text|track`: selecciona el primer collage, foto, tarjeta
            // de texto o pista del timeline en cuanto estén, para capturar sus editores.
            if let kind = appState.launchState["slideshow.select"] {
                Task {
                    var attempts = 0
                    while firstSelection(kind, in: doc) == nil && attempts < 40 { try? await Task.sleep(for: .milliseconds(250)); attempts += 1 }
                    if let selection = firstSelection(kind, in: doc) { doc.selection = selection }
                    // `slideshow.custom=1`: a la foto elegida le pone el efecto «Personalizado» (sale el Encuadre).
                    if appState.launchState["slideshow.custom"] != nil, case .photo(let name) = doc.selection,
                       let url = doc.files.first(where: { $0.lastPathComponent == name }) {
                        doc.setChoice(.effect(.custom), for: url)
                    }
                }
            }
            // `--state slideshow.replaceTrack=/ruta.m4a`: cambia el fichero de la primera pista y la
            // selecciona (para probar el ajuste del recorte y el aviso). Ojo: guarda la configuración
            // de la carpeta, así que mejor sobre una copia.
            if let path = appState.launchState["slideshow.replaceTrack"] {
                Task {
                    var attempts = 0
                    while (doc.tracks.first.map { doc.trackDurations[$0.id] == nil } ?? true) && attempts < 40 {
                        try? await Task.sleep(for: .milliseconds(250)); attempts += 1
                    }
                    guard let track = doc.tracks.first else { return }
                    doc.selection = .track(track.id)
                    await doc.replaceTrackFile(track.id, with: URL(fileURLWithPath: path))
                }
            }
            // `--state slideshow.alignCrossfades=1`: pulsa «Cuadrar cruces» en cuanto haya pistas con duración (para pruebas).
            if appState.launchState["slideshow.alignCrossfades"] != nil {
                Task {
                    var attempts = 0
                    while (doc.tracks.count < 2 || doc.tracks.contains { doc.trackDurations[$0.id] == nil }) && attempts < 40 {
                        try? await Task.sleep(for: .milliseconds(250)); attempts += 1
                    }
                    await doc.alignCrossfades()
                }
            }
            // `--state slideshow.rhythm=1`: ajusta al ritmo en cuanto haya fotos y pistas (para pruebas).
            if appState.launchState["slideshow.rhythm"] != nil {
                Task { await autoAdjustToRhythm(doc) }
            }
        }
        // Cada cambio del montaje se guarda y se apunta en el deshacer.
        .onChange(of: doc.snapshot) { doc.scheduleSave(); doc.noteChange() }
        .onAppear { doc.undoManager = undoManager }
        .onChange(of: undoManager) { doc.undoManager = undoManager }
        // Lo del vídeo que el editor de collages dibuja igual (fondo, separación…).
        .onChange(of: [doc.csGap, doc.csRadius, doc.csShadow]) { doc.syncCollageSettings() }
        .onChange(of: doc.csBackground) { doc.syncCollageSettings() }
        .onChange(of: doc.csKeepPrintRatios) { doc.syncCollageSettings() }
        // El collage elegido en el editor y el elegido en el timeline van a la par.
        .onChange(of: doc.collageEditor.selectedItem) {
            let ids = doc.collageState?.collages.map(\.id) ?? []
            guard doc.mode == .collage, ids.indices.contains(doc.collageEditor.selectedItem) else { return }
            let id = ids[doc.collageEditor.selectedItem]
            if doc.selection != .collage(id) { doc.selection = .collage(id) }
        }
        .onChange(of: doc.selection) {
            guard case .collage(let id) = doc.selection,
                  let index = doc.collageState?.collages.firstIndex(where: { $0.id == id }),
                  index != doc.collageEditor.selectedItem else { return }
            doc.collageEditor.selectedItem = index
            doc.collageEditor.selectedCell = nil
        }
        .alert("Fotos que no caben", isPresented: Binding(get: { doc.collageEditor.notice != nil }, set: { if !$0 { doc.collageEditor.notice = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(doc.collageEditor.notice ?? "")
        }
        .onChange(of: appState.jobRunner.isRunning) { _, running in if !running { doc.jobFinished() } }
        .onDeleteCommand { doc.deleteSelection() }
        .onMoveCommand { direction in
            switch direction {
            case .left: doc.moveSelection(-1)
            case .right: doc.moveSelection(1)
            default: break
            }
        }
        .sheet(item: $doc.previewURL) { url in VideoPreviewSheet(url: url) }
        // Aviso tras «Cambiar fichero…» de una pista (recorte ajustado o fichero que no se lee).
        .alert("Cambiar fichero de la pista", isPresented: Binding(get: { doc.trackFileNotice != nil }, set: { if !$0 { doc.trackFileNotice = nil } })) {
            Button("Vale") { doc.trackFileNotice = nil }
        } message: {
            Text(doc.trackFileNotice ?? "")
        }
        .sheet(isPresented: $showComposePicker) {
            TemplatePickerSheet(title: "Componer secuencia",
                                subtitle: doc.composeSheet.mode == .random
                                    ? "Elige qué plantillas pueden usarse. Se repartirán al azar entre las \(doc.files.count) fotos de la lista."
                                    : "Elige qué plantillas pueden usarse. Se analizarán las \(doc.files.count) fotos de la lista para dar a cada grupo la plantilla que mejor le encaje.",
                                // Solo de la proporción del vídeo: otra saldría con franjas negras.
                                templates: { CollageTemplates.filter(photos: $0.photos, aspectLabel: doc.format.label, includeOverlap: true, type: $0.type) },
                                filters: $doc.composeSheet.filters,
                                fixedAspect: doc.format.label,
                                selection: $doc.selectedTemplates, confirmTitle: "Componer",
                                composeMode: $doc.composeSheet.mode, allowReorder: $doc.composeSheet.allowReorder) {
                doc.compose()
            }
        }
        .sheet(isPresented: $showAddPicker) {
            TemplatePickerSheet(title: "Añadir collage",
                                subtitle: "\(doc.files.count - doc.collageEditor.usedPhotos.count) fotos de la lista sin collage.",
                                templates: { f in doc.visibleTemplatesForAdd.filter { (f.photos == nil || $0.photos == f.photos) && (f.aspect == nil || $0.aspectLabel == f.aspect) && (f.type == nil || CollageTemplates.type(of: $0) == f.type) } },
                                filters: $doc.addFilters,
                                fixedAspect: doc.format.label,
                                selection: .constant([]), confirmTitle: nil, onPick: { doc.addTemplate($0); showAddPicker = false }) {}
        }
    }

    /// Espera a que haya fotos y pistas, va a Música y ajusta al ritmo (solo para pruebas).
    private func autoAdjustToRhythm(_ doc: SlideshowDocument) async {
        var attempts = 0
        while (doc.files.isEmpty || doc.tracks.isEmpty) && attempts < 40 {
            try? await Task.sleep(for: .milliseconds(250))
            attempts += 1
        }
        tab = .music
        await doc.adjustToRhythm()
    }

    /// Contenido de la pestaña elegida.
    private func tabContent(_ doc: SlideshowDocument) -> some View {
        Group {
            switch tab {
            case .frame: FrameTab(doc: doc)
            case .video: ScrollView { VideoTab(doc: doc).padding(.horizontal, 4) }
            case .extras:
                // Controles a la izquierda y, a la derecha, cómo quedan los textos sobre el vídeo.
                HStack(alignment: .top, spacing: 14) {
                    ScrollView { ExtrasTab(doc: doc).padding(.horizontal, 4) }
                    // Solo el pie: cada tarjeta de texto se ve en su propio editor.
                    TextPreviewPanel(doc: doc, content: .caption).frame(width: 380)
                }
            case .music: ScrollView { MusicTab(doc: doc).padding(.horizontal, 4) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Cabecera

    /// El slideshow abierto (elegir otro, nuevo, duplicar, renombrar, borrar), su tipo, las
    /// acciones de su modo y, a la derecha, las plantillas.
    private func header(_ doc: SlideshowDocument) -> some View {
        HStack(spacing: 10) {
            Picker("Slideshow", selection: Binding(get: { workspace.name }, set: { workspace.open($0) })) {
                ForEach(workspace.names, id: \.self) { Text($0).tag(Optional($0)) }
            }
            .labelsHidden()
            .fixedSize()
            // Fotos o Collages: se elige al crearlo y se ve de un vistazo.
            Label(doc.mode == .photos ? "Fotos" : "Collages", systemImage: doc.mode == .photos ? "photo.on.rectangle" : "square.grid.2x2")
                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                .fixedSize()
            Button { showNew = true } label: { Image(systemName: "plus") }
                .help("Nuevo slideshow")
            Menu {
                Button("Duplicar") { workspace.duplicate() }
                Button("Renombrar…") { renameText = workspace.name }
                Divider()
                Button("Borrar…", role: .destructive) { confirmDelete = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            undoButtons(doc)
            Divider().frame(height: 16)
            modeActions(doc)
            if doc.isAssigning { ProgressView().controlSize(.small) }
            Spacer()
            // Plantillas: todo menos las fotos, para usar el mismo montaje en otras sesiones.
            PresetBar(module: .slideshow, current: doc.currentTemplate, defaults: SlideshowPreset(),
                      apply: { doc.apply(template: $0) }, wording: .template,
                      saveNote: {
                          let dropped = doc.cardsOutsideTemplate
                          return dropped == 0 ? nil : String(localized: "\(dropped) textos van delante de fotos concretas y no entran en la plantilla.")
                      })
        }
    }

    /// ↶ ↷: deshacer y rehacer (lo mismo que ⌘Z y ⇧⌘Z), como en el álbum y el Collage.
    private func undoButtons(_ doc: SlideshowDocument) -> some View {
        // `undoToken` cambia con cada paso: así los botones se encienden y apagan a tiempo.
        let _ = doc.undoToken
        let canUndo = undoManager?.canUndo ?? false
        let canRedo = undoManager?.canRedo ?? false
        return HStack(spacing: 2) {
            Button { doc.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!canUndo)
                .help(canUndo ? L("Deshacer") : L("Nada que deshacer"))
            Button { doc.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!canRedo)
                .help(canRedo ? L("Rehacer") : L("Nada que rehacer"))
        }
    }

    /// En Fotos, asignar efectos a todas; en Collages, componer la secuencia.
    @ViewBuilder
    private func modeActions(_ doc: SlideshowDocument) -> some View {
        if doc.mode == .photos {
            Menu("Asignar efectos") {
                Button("Ninguno a todas") { doc.assignAll(.none) }
                Button("Aleatorio") { doc.assignAll(.random) }
                Button("Automático (saliencia)") { doc.assignAuto(.saliency) }
                Button("Caras") { doc.assignAuto(.faces) }
            }
            .fixedSize()
            .disabled(doc.files.isEmpty || doc.isAssigning)
            Button("Recomponer") { doc.recompose() }
                .disabled(doc.files.count < 2 || doc.composeProgress != nil)
                .help("Ordena las fotos por fecha de disparo sin dejar seguidas dos casi iguales y alternando horizontales y verticales cuando se pueda. Se deshace con ⌘Z.")
            if let progress = doc.composeProgress {
                ComposeProgressView(progress: progress) { doc.cancelRecompose() }
            } else {
                Text("\(doc.files.count) fotos")
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } else {
            Button("Componer…") { showComposePicker = true }
                .disabled(doc.files.isEmpty)
                .help("Reparte las fotos de la lista en collages con las plantillas que elijas, al azar o según su contenido. Los collages con candado y los libres no se tocan.")
            Button("Aleatorio") { doc.collageEditor.composeAll(mode: .random) }
                .disabled(doc.collageEditor.usedPhotos.isEmpty)
                .help("Vuelve a sortear las plantillas de los collages sin candado, con las mismas fotos")
            Button("Añadir…") { showAddPicker = true }
                .help("Un collage vacío con la plantilla que elijas, al final del vídeo: se llena soltando fotos de la lista. Hasta que tenga alguna foto no sale en el vídeo ni en el timeline.")
            Toggle("Recomponer al meter fotos", isOn: Binding(get: { doc.collageEditor.document?.autoRecompose ?? false },
                                                              set: { doc.collageEditor.setAutoRecompose($0) }))
                .toggleStyle(.checkbox)
                .help("Marcada, una foto que entra y no tiene casilla vacía recompone desde el collage que se ve (los de candado y los libres no se tocan). Desmarcada, solo entra en una casilla vacía.")
            if let progress = doc.collageEditor.composeProgress {
                ComposeProgressView(progress: progress) { doc.cancelCompose() }
            } else {
                Text("\(doc.rows.count) collages · \(doc.collageEditor.usedPhotos.count) de \(doc.files.count) fotos")
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func tabPicker(_ doc: SlideshowDocument) -> some View {
        Picker("", selection: $tab) {
            Text("Frame").tag(SlideshowTab.frame)
            Text("Vídeo").tag(SlideshowTab.video)
            Text("Portada y texto").tag(SlideshowTab.extras)
            Text("Música").tag(SlideshowTab.music)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    /// La plantilla de Ajustes › Sesiones › Slideshow, si las fotos son de una sesión: sale ya
    /// elegida al crear uno nuevo.
    private var sessionTemplateName: String? {
        guard let source = appState.sourceFolder, appState.sessions.layout.session(containing: source) != nil else { return nil }
        return appState.sessions.layout.slideshowTemplate
    }

    /// «Slideshows/Boda/Boda.mp4».
    private var folderText: String {
        guard let folder = workspace.outputFolder, let name = workspace.name else { return "" }
        return "\(folder.deletingLastPathComponent().lastPathComponent)/\(folder.lastPathComponent)/\(name).mp4"
    }

    /// `--state slideshow.demo=Nombre` abre ese slideshow o, si no existe, lo crea (con
    /// `slideshow.kind=collage`, de Collages) con la lista de la sesión.
    private func applyDemoState() async {
        let state = appState.launchState
        // `slideshow.newSheet=1`: abre «Nuevo slideshow…» (para capturas).
        if state["slideshow.newSheet"] != nil {
            for _ in 0..<40 where workspace.library == nil { try? await Task.sleep(for: .milliseconds(250)) }
            showNew = true
        }
        guard let demo = state["slideshow.demo"] else { return }
        for _ in 0..<40 where workspace.library == nil || appState.files.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
        if workspace.name == demo {
            // Ya abierto: no se vuelve a abrir (los ganchos de la vista ya van con él).
        } else if workspace.names.contains(demo) {
            workspace.open(demo)
        } else {
            // `slideshow.template=<nombre>`: con esa plantilla guardada (y su formato).
            let template = state["slideshow.template"].flatMap { name in
                PresetStore.shared.presets(.slideshow, as: SlideshowPreset.self).first { $0.name == name }?.settings
            }
            let format = template?.videoFormat.flatMap(VideoFormat.init(rawValue:))
                ?? state["slideshow.newFormat"].flatMap(VideoFormat.init(rawValue:)) ?? .landscape16x9
            workspace.create(named: demo, mode: state["slideshow.kind"] == "collage" ? .collage : .photos,
                             format: format, template: template)
        }
    }

    /// Primer collage, foto, tarjeta de texto o pista del timeline como selección (para `slideshow.select`).
    private func firstSelection(_ kind: String, in doc: SlideshowDocument) -> TimelineSelection? {
        if kind == "track" { return doc.tracks.first.map { .track($0.id) } }
        for item in doc.items {
            switch item.kind {
            case .collage(let row) where kind == "collage": return .collage(row.id)
            case .photo(let url) where kind == "photo": return .photo(url.lastPathComponent)
            case .text(let card) where kind == "text": return .text(card.id)
            default: continue
            }
        }
        return nil
    }
}

/// Pestaña «Frame»: ‹ N de M › por los elementos del timeline y el editor del elegido (foto,
/// collage, texto, portada, cierre o pista). Sin nada elegido, cómo empezar.
struct FrameTab: View {
    @Bindable var doc: SlideshowDocument
    /// Se está arrastrando algo sobre el frame.
    @State private var dropTargeted = false

    var body: some View {
        let items = doc.items
        VStack(alignment: .leading, spacing: 10) {
            // Sin nada elegido, ‹ N frames › va arriba; editando, va en la cabecera del editor.
            if doc.selection == .none {
                HStack {
                    Spacer()
                    FrameNavigator(doc: doc)
                    Spacer()
                }
            }
            if doc.selection == .none {
                ContentUnavailableView {
                    Label(items.isEmpty ? "Sin frames" : "Ningún frame elegido", systemImage: "rectangle.on.rectangle")
                } description: {
                    Text(items.isEmpty
                         ? (doc.mode == .photos ? "Añade fotos a la lista de la izquierda: todas entran en el vídeo, en su orden." : "Pulsa Componer o Añadir para repartir las fotos de la lista en collages.")
                         : "Pulsa un frame en el timeline o una foto de la lista para editarlo, o usa ‹ ›. Suelta una foto de la lista sobre la del frame para cambiarles el sitio.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Cada editor reparte su alto (vista previa, controles con su propio scroll):
                // ocupa todo el sitio, con el borde rojo de «editando».
                SelectionEditor(doc: doc)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .caobaPanel(padding: 12, border: .accentColor, borderWidth: 2)
                    // Soltar una foto de la lista (o del timeline) sobre la foto elegida: se cambian el sitio.
                    .dropDestination(for: String.self) { payloads, _ in
                        guard case .photo(let name) = doc.selection, let target = doc.photoRef(for: name),
                              let moved = payloads.first.flatMap(doc.droppedPhoto), moved != target else { return false }
                        doc.swapPhotos(moved, target)
                        return true
                    } isTargeted: { dropTargeted = $0 }
                    .overlay {
                        if dropTargeted, case .photo = doc.selection {
                            RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 4, dash: [8, 6]))
                                .allowsHitTesting(false)
                        }
                    }
            }
        }
    }
}

/// ‹ N de M › para ir de un frame a otro (también con ← →). Sin nada elegido dice cuántos hay.
struct FrameNavigator: View {
    @Bindable var doc: SlideshowDocument

    var body: some View {
        let items = doc.items
        let index = items.firstIndex { $0.selection == doc.selection }
        HStack(spacing: 8) {
            Button { doc.moveSelection(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(items.isEmpty || index == 0)
                .help("Frame anterior (←)")
            Text(index.map { L("\($0 + 1) de \(items.count)") } ?? L("\(items.count) frames"))
                .font(.callout.monospacedDigit())
                .frame(minWidth: 70)
            Button { doc.moveSelection(1) } label: { Image(systemName: "chevron.right") }
                .disabled(items.isEmpty || index == items.count - 1)
                .help("Frame siguiente (→)")
        }
        .fixedSize()
    }
}

/// Barra de abajo, como la de exportar del álbum: dónde se guarda el vídeo, cuánto dura,
/// vista previa y generar.
struct SlideshowActionBar: View {
    @Environment(AppState.self) private var appState
    let doc: SlideshowDocument
    /// «Slideshows/Boda/Boda.mp4».
    let folderText: String
    /// Acción pendiente de confirmar porque faltan ficheros (vista previa o generar).
    @State private var pendingAction: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder").foregroundStyle(.secondary)
            Text(folderText)
                .lineLimit(1).truncationMode(.middle)
                .help(doc.videoURL.map { L("Genera el vídeo en «\($0.path)»; el de la vez anterior va a la Papelera") } ?? "")
            Text(verbatim: L("\(SlideshowDocument.formatDuration(doc.totalDuration)) · \(doc.format.label)"))
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Button("Vista previa") { run(doc.preview) }.disabled(!doc.canPreview || appState.jobRunner.isBusy)
            Button("Generar vídeo") { run(doc.generate) }
                .buttonStyle(.borderedProminent)
                .disabled(!doc.canGenerate || appState.jobRunner.isBusy)
        }
        .caobaPanel(padding: 8)
        .confirmationDialog(doc.missingFiles.count == 1 ? "Falta 1 fichero: se generará sin él" : "Faltan \(doc.missingFiles.count) ficheros: se generará sin ellos",
                            isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } })) {
            Button("Generar igualmente") { pendingAction?(); pendingAction = nil }
        } message: {
            Text(doc.missingFiles.map(\.lastPathComponent).joined(separator: "\n"))
        }
    }

    /// Genera (o previsualiza) y, si faltan ficheros, pide confirmación antes.
    private func run(_ action: @escaping () -> Void) {
        // Si alguien ha borrado, renombrado o añadido fotos desde que se leyó la carpeta, no se lanza: sale el aviso con «Recargar».
        guard appState.ensureFolderUnchanged() else { return }
        if doc.missingFiles.isEmpty { action() } else { pendingAction = action }
    }
}

/// Tipo (de fotos o de collages), plantilla, formato y nombre del nuevo. Ni el tipo ni el formato
/// se cambian después. Con una plantilla, el formato es el suyo; sin ella, se elige (de partida,
/// el del último creado sin plantilla).
private struct NewSlideshowSheet: View {
    @State private var name = ""
    @State private var mode: SlideshowDocument.Mode = .photos
    @State private var templateName: String?
    @AppStorage("slideshow.newFormat") private var formatRaw = VideoFormat.landscape16x9.rawValue
    private let templates = PresetStore.shared.presets(.slideshow, as: SlideshowPreset.self)
    let create: (String, SlideshowDocument.Mode, VideoFormat, SlideshowPreset?) -> Void
    let cancel: () -> Void

    /// La plantilla de la sesión sale ya elegida (si existe).
    init(sessionTemplate: String?, create: @escaping (String, SlideshowDocument.Mode, VideoFormat, SlideshowPreset?) -> Void, cancel: @escaping () -> Void) {
        let names = PresetStore.shared.presets(.slideshow, as: SlideshowPreset.self).map(\.name)
        _templateName = State(initialValue: sessionTemplate.flatMap { names.contains($0) ? $0 : nil })
        self.create = create
        self.cancel = cancel
    }

    private var template: SlideshowPreset? { templates.first { $0.name == templateName }?.settings }
    /// El formato de la plantilla elegida (las de antes pueden no tenerlo).
    private var templateFormat: VideoFormat? { template?.videoFormat.flatMap(VideoFormat.init(rawValue:)) }
    private var format: VideoFormat { templateFormat ?? VideoFormat(rawValue: formatRaw) ?? .landscape16x9 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nuevo slideshow").font(.headline)
            // En filas con su etiqueta, alineadas: tipo, plantilla (si tiene formato, manda el suyo),
            // formato y nombre.
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Text("Tipo").gridColumnAlignment(.trailing)
                    Picker("", selection: $mode) {
                        Text("Fotos").tag(SlideshowDocument.Mode.photos)
                        Text("Collages").tag(SlideshowDocument.Mode.collage)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                GridRow {
                    Text("Plantilla")
                    Picker("", selection: $templateName) {
                        Text("Ninguna").tag(String?.none)
                        ForEach(templates) { Text($0.name).tag(String?.some($0.name)) }
                    }
                    .labelsHidden()
                }
                GridRow {
                    Text("Formato")
                    if let templateFormat {
                        Text("\(Text(templateFormat.usageTitle)) (\(templateFormat.label)) · el de la plantilla")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("", selection: $formatRaw) {
                            ForEach(VideoFormat.allCases) { f in Text("\(Text(f.usageTitle)) (\(f.label))").tag(f.rawValue) }
                        }
                        .labelsHidden()
                    }
                }
                GridRow {
                    Text("Nombre")
                    TextField("", text: $name, prompt: Text("Slideshow")).labelsHidden()
                }
            }
            .frame(width: 440)
            Text(mode == .photos
                 ? "Una foto detrás de otra. Empieza con los JPG de la sesión: todas las fotos de la lista entran en el vídeo, en su orden."
                 : "Las fotos van apareciendo en collages. Empieza con los JPG de la sesión: pulsa «Componer» para repartirlas.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 440, alignment: .leading)
            Text("Ni el tipo ni el formato se pueden cambiar después: para tener otro, crea otro slideshow.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 440, alignment: .leading)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { cancel() }.keyboardShortcut(.cancelAction)
                Button("Crear") { create(name, mode, format, template) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }
}

/// Hoja de selección de plantillas (componer o añadir).
struct TemplatePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: LocalizedStringKey
    let subtitle: String
    let templates: (TemplateFilterState) -> [CollageTemplate]
    @Binding var filters: TemplateFilterState
    /// Proporción fija (la del vídeo): se enseña en los filtros, pero no se cambia.
    var fixedAspect: String? = nil
    @Binding var selection: Set<String>
    /// Si hay título de confirmación se eligen varias; si no, un clic elige una.
    let confirmTitle: LocalizedStringKey?
    var onPick: ((CollageTemplate) -> Void)? = nil
    /// Solo en Componer: selector de reparto y casilla de reordenar.
    var composeMode: Binding<ComposeMode>? = nil
    var allowReorder: Binding<Bool>? = nil
    let onConfirm: () -> Void

    private var visible: [CollageTemplate] { templates(filters) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            Text(subtitle).font(.callout).foregroundStyle(.secondary)
            if let composeMode, let allowReorder {
                ComposeModeControls(mode: composeMode, allowReorder: allowReorder)
            }
            TemplateFilters(filters: $filters, showType: true, fixedAspect: fixedAspect)
            TemplatePicker(templates: visible, selected: confirmTitle == nil ? [] : selection) { template in
                if let onPick { onPick(template); return }
                if selection.contains(template.id) { selection.remove(template.id) } else { selection.insert(template.id) }
            }
            .frame(minHeight: 320)
            HStack {
                if confirmTitle != nil {
                    Toggle("Todas las visibles", isOn: Binding(
                        get: { !visible.isEmpty && visible.allSatisfy { selection.contains($0.id) } },
                        set: { on in if on { selection.formUnion(visible.map(\.id)) } else { selection.subtract(visible.map(\.id)) } }
                    )).toggleStyle(.checkbox)
                    HiddenSelectionNotice(selection: $selection, visible: visible)
                }
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                if let confirmTitle {
                    Button(confirmTitle) { onConfirm(); dismiss() }.buttonStyle(.borderedProminent).disabled(selection.isEmpty)
                }
            }
        }
        .padding(20)
        .frame(width: 720, height: composeMode == nil ? 600 : 660)
    }
}

/// Reproductor de la vista previa.
struct VideoPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        VStack {
            // El reproductor de AppKit y no el `VideoPlayer` de SwiftUI: en macOS 27.2 ese cerraba
            // la app al abrir la vista previa (fallo dentro de `_AVKit_SwiftUI`).
            PlayerView(player: player)
                .frame(minWidth: 720, minHeight: 405)
            HStack {
                Text("Vista previa: el vídeo entero, en pequeño y sin normalizar el audio.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cerrar") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding()
        .onAppear { player = AVPlayer(url: url); player?.play() }
        .onDisappear { player?.pause(); TempFiles.remove(url) }
    }
}

/// `AVPlayerView` (AppKit) con sus controles de siempre, para la vista previa.
struct PlayerView: NSViewRepresentable {
    let player: AVPlayer?

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}

/// Campo de texto para tiempos "m:ss" (acepta también segundos sueltos).
struct TimecodeField: View {
    @Binding var seconds: Double
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("0:00", text: $text)
            .frame(width: 56)
            .monospacedDigit()
            .focused($focused)
            .onAppear { text = Self.format(seconds) }
            .onChange(of: seconds) { text = Self.format(seconds) }
            // Se guarda con Intro, al salir del campo (Tab o clic fuera) y al cerrar el editor.
            .onSubmit { commit() }
            .onChange(of: focused) { if !focused { commit() } }
            .onDisappear { commit() }
    }

    private func commit() {
        // Solo si el texto ha cambiado: guardar lo mismo redondearía el valor a segundos enteros
        // (y, en «Inicio en el vídeo», dejaría de ser «tras la anterior») sin que nadie lo pidiera.
        guard text != Self.format(seconds) else { return }
        if let parsed = Self.parse(text) { seconds = parsed }
        text = Self.format(seconds)
    }

    static func format(_ s: Double) -> String {
        let total = Int(s.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func parse(_ raw: String) -> Double? {
        let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: ":")
        if parts.count == 2, let m = Double(parts[0]), let sec = Double(parts[1]) { return m * 60 + sec }
        if parts.count == 1, let sec = Double(parts[0]) { return sec }
        return nil
    }
}
