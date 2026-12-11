import SwiftUI
import CaobaCore

/// Hoja de contactos: rejilla o masonry con título, etiquetas, borde y logo. Con fotos de una
/// sesión del estudio empieza con el preset de Ajustes › Sesiones › Contact Sheet.
///
/// Tres columnas: la lista de fotos (la misma que Álbum, Collage y Slideshow), la hoja tal como
/// saldrá (donde se montan las fotos) y los ajustes.
struct ContactSheetView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager

    /// Todas las opciones (lo que guardan los presets).
    @State private var settings = ContactSheetSettings()

    private var logoURL: Binding<URL?> {
        Binding(get: { settings.logoPath.map { URL(fileURLWithPath: $0) } }, set: { settings.logoPath = $0?.path })
    }

    private var options: ContactSheetOptions {
        let s = settings
        return ContactSheetOptions(columns: s.columns, thumbSize: s.thumbSize, layout: s.layout, cropMode: s.cropMode,
                                   showFilenames: s.showFilenames, showNumbering: s.showNumbering, title: s.title, background: s.background,
                                   showBorder: s.showBorder, borderWidth: s.borderWidth, borderColor: s.borderColor,
                                   logo: s.logoPath.map { LogoOptions(url: URL(fileURLWithPath: $0), position: s.logoPosition, sizePercent: s.logoSize, opacity: s.logoOpacity) },
                                   quality: Int(s.quality))
    }

    // MARK: - Sesión

    /// Sesión del estudio de las fotos, para `{sesion}` y `{fecha_sesion}` del título.
    private var photoSession: RenameSession? {
        let layout = appState.sessions.layout
        return appState.sourceFolder.flatMap { layout.session(containing: $0) }
            .map { RenameSession(name: $0.name, dateText: layout.dateText($0.date)) }
    }

    /// Lo que se guarda y se compara en el menú «Preset»: con fotos de una sesión, su nombre y su
    /// fecha del título vuelven a ser `{sesion}` y `{fecha_sesion}`.
    private var presetSettings: ContactSheetSettings {
        var unfilled = settings
        if let session = photoSession { unfilled.title = SlideshowPreset.unfill(unfilled.title, session) }
        return unfilled
    }

    /// Pone un preset: con fotos de una sesión, el título lleva ya su nombre y su fecha.
    private func apply(_ preset: ContactSheetSettings) {
        var filled = preset
        if let session = photoSession { filled.title = SlideshowPreset.fill(filled.title, session) }
        settings = filled
    }

    /// Con fotos de una sesión, el preset de Ajustes › Sesiones (o los valores de partida si no hay
    /// ninguno o se borró). Al entrar y al cambiar de carpeta; lo que se toque después se respeta.
    private func applySessionDefault() {
        guard photoSession != nil else { return }
        let name = appState.sessions.layout.contactSheetPreset
        let preset = PresetStore.shared.presets(.contactSheet, as: ContactSheetSettings.self).first { $0.name == name }
        apply(preset?.settings ?? ContactSheetSettings())
    }

    private var estimate: String {
        let count = appState.contactSheet.sheetPhotos.count
        guard count > 0 else { return "" }
        if settings.layout == .masonry {
            return String(localized: "≈ \(settings.columns * settings.thumbSize) px de ancho; la altura depende de las fotos")
        }
        let size = ContactSheetRenderer.estimatedSize(fileCount: count, options: options)
        let warning = (size.width > ContactSheetOptions.maxDimension || size.height > ContactSheetOptions.maxDimension) ? " ⚠︎" : ""
        return "≈ \(size.width) × \(size.height) px\(warning)"
    }

    var body: some View {
        let model = appState.contactSheet
        VStack(spacing: 12) {
            HStack {
                ModuleTitle(title: "Contact Sheet")
                undoButtons
                Spacer()
                PresetBar(module: .contactSheet, current: presetSettings, defaults: ContactSheetSettings(), apply: apply)
            }
            // La lista a la izquierda (ancho de partida común, `PhotoListSplit`); a la derecha, la hoja y los ajustes.
            PhotoListSplit {
                PhotoListPanel(model: model, texts: .contactSheet)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .caobaPanel()
            } content: {
                HSplitView {
                    ContactSheetPreview(model: model, options: options)
                        .caobaPanel(padding: 0)
                        .padding(.trailing, 6)
                        .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                    ScrollView { settingsColumn }
                        .padding(.leading, 6)
                        .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)
                }
            }
            DestinationBar(kind: .file) {
                Button("Generar") { run() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.sheetPhotos.isEmpty || appState.destinationFile == nil)
            }
        }
        .onAppear {
            model.undoManager = undoManager
            appState.destinationFileDefaultName = "contact_sheet_\(AppState.timestampSuffix()).jpg"
            applySessionDefault()
        }
        .onChange(of: appState.sourceFolder) { applySessionDefault() }
        .onChange(of: undoManager) { model.undoManager = undoManager }
        .task { await runLaunchHooks() }
        .alert("Contact Sheet", isPresented: Binding(get: { model.lastError != nil }, set: { if !$0 { model.lastError = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(model.lastError ?? "")
        }
    }

    /// ↶ ↷: deshacer y rehacer los cambios de fotos (lo mismo que ⌘Z y ⇧⌘Z), como en el Collage.
    private var undoButtons: some View {
        // `undoToken` cambia con cada paso: así los botones se encienden y apagan a tiempo.
        let _ = appState.contactSheet.undoToken
        let canUndo = undoManager?.canUndo ?? false
        let canRedo = undoManager?.canRedo ?? false
        return HStack(spacing: 2) {
            Button { appState.contactSheet.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!canUndo)
                .help(canUndo ? (undoManager?.undoMenuItemTitle ?? "") : L("Nada que deshacer"))
            Button { appState.contactSheet.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!canRedo)
                .help(canRedo ? (undoManager?.redoMenuItemTitle ?? "") : L("Nada que rehacer"))
        }
    }

    /// Los ajustes de la hoja (columna de la derecha).
    private var settingsColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionGroup(title: "Disposición") {
                LabeledRow("Modo") {
                    Picker("", selection: $settings.layout) {
                        Text("Rejilla").tag(ContactSheetOptions.Layout.grid)
                        Text("Masonry").tag(ContactSheetOptions.Layout.masonry)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                LabeledRow("Columnas") { Stepper("\(settings.columns)", value: $settings.columns, in: 1...20).fixedSize() }
                LabeledRow("Miniatura") {
                    TextField("", value: $settings.thumbSize, format: .number).frame(width: 80)
                    Text("px").foregroundStyle(.secondary)
                }
                if settings.layout == .grid {
                    LabeledRow("Recorte") {
                        Picker("", selection: $settings.cropMode) {
                            Text("Entera").tag(ContactSheetOptions.CropMode.contain)
                            Text("Rellenar").tag(ContactSheetOptions.CropMode.cover)
                        }
                        .labelsHidden()
                    }
                }
                Text(estimate).font(.caption).foregroundStyle(.secondary)
            }
            OptionGroup(title: "Etiquetas y estilo") {
                TextField("Título", text: $settings.title)
                Toggle("Nombres de archivo", isOn: $settings.showFilenames)
                Toggle("Numeración", isOn: $settings.showNumbering)
                LabeledRow("Fondo") {
                    BackgroundPicker(selection: $settings.background)
                }
                Toggle("Borde", isOn: $settings.showBorder)
                if settings.showBorder {
                    LabeledRow("Grosor") { Stepper("\(Int(settings.borderWidth)) px", value: $settings.borderWidth, in: 1...20).fixedSize() }
                    LabeledRow("Color") { BorderColorPicker(selection: $settings.borderColor, automatic: settings.background.border) }
                }
                LabeledSlider(title: "Calidad", value: $settings.quality, in: 1...100, step: 1) { Text("\(Int(settings.quality))") }
            }
            LogoOptionsGroup(url: logoURL, position: $settings.logoPosition, size: $settings.logoSize, opacity: $settings.logoOpacity)
        }
    }

    /// Para pruebas y capturas (`--state`), con la carpeta ya leída. Los números son posiciones
    /// en la lista (desde 1):
    /// - `contactsheet.exclude=2,4`: saca esas fotos de la hoja;
    /// - `contactsheet.move=5>1`: suelta la quinta delante de la primera (orden manual);
    /// - `contactsheet.mark=3`: marca la tercera de la hoja;
    /// - `contactsheet.replace=4>1`: suelta la cuarta encima de la primera (desde la lista);
    /// - `contactsheet.undo=N`: al final, deshace N pasos.
    private func runLaunchHooks() async {
        let state = appState.launchState
        guard state.keys.contains(where: { $0.hasPrefix("contactsheet.") && $0 != "contactsheet.listpick" }) else { return }
        try? await Task.sleep(for: .seconds(3))
        let model = appState.contactSheet
        let list = model.photoList
        func photo(_ text: Substring) -> String? { Int(text).flatMap { list.indices.contains($0 - 1) ? list[$0 - 1] : nil } }
        for n in (state["contactsheet.exclude"] ?? "").split(separator: ",") {
            if let p = photo(n) { model.setInSheet(p, false) }
        }
        if let move = state["contactsheet.move"]?.split(separator: ">"), move.count == 2, let a = photo(move[0]), let b = photo(move[1]) {
            model.move(a, to: b, after: false)
        }
        if let pair = state["contactsheet.replace"]?.split(separator: ">"), pair.count == 2, let a = photo(pair[0]), let b = photo(pair[1]) {
            model.replace(b, with: a, fromSheet: false)
        }
        if let n = state["contactsheet.mark"].flatMap(Int.init), model.sheetPhotos.indices.contains(n - 1) {
            model.mark(model.sheetPhotos[n - 1])
        }
        for _ in 0..<(state["contactsheet.undo"].flatMap(Int.init) ?? 0) { model.undo() }
    }

    private func run() {
        // Si alguien ha borrado, renombrado o añadido fotos desde que se leyó la carpeta, no se lanza: sale el aviso con «Recargar».
        guard appState.ensureFolderUnchanged() else { return }
        guard let output = appState.destinationFile else { return }
        // Las fotos de la hoja, en su orden.
        let files = appState.contactSheet.sheetURLs
        let opts = options
        appState.jobRunner.run(openURL: output) { progress in
            try await ContactSheetRenderer.generate(files: files, options: opts, output: output, progress: progress)
        }
    }
}

/// Color del borde: «Automático» (claro u oscuro según el fondo) o «Personalizado», con el selector
/// de color de macOS, como el fondo.
private struct BorderColorPicker: View {
    @Binding var selection: CaobaCore.RGBColor?
    /// El color automático, para partir de él al pasar a «Personalizado».
    let automatic: CGColor

    private var isCustom: Binding<Bool> {
        Binding(get: { selection != nil }, set: { custom in
            selection = custom ? Self.rgb(automatic) : nil
        })
    }

    /// El color del selector, en sRGB (el mismo espacio en que se dibuja el borde).
    private var color: Binding<Color> {
        Binding(get: {
            guard let c = selection else { return Color(cgColor: automatic) }
            return Color(.sRGB, red: c.red, green: c.green, blue: c.blue)
        }, set: { new in
            guard let c = NSColor(new).usingColorSpace(.sRGB) else { return }
            selection = CaobaCore.RGBColor(red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent))
        })
    }

    var body: some View {
        HStack(spacing: 8) {
            Picker("", selection: isCustom) {
                Text("Automático").tag(false)
                Text("Personalizado").tag(true)
            }
            .labelsHidden()
            .fixedSize()
            if selection != nil {
                ColorPicker("", selection: color, supportsOpacity: false).labelsHidden()
            }
        }
    }

    private static func rgb(_ color: CGColor) -> CaobaCore.RGBColor {
        let c = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components ?? [0.8, 0.8, 0.8]
        return CaobaCore.RGBColor(red: Double(c[0]), green: Double(c[min(1, c.count - 1)]), blue: Double(c[min(2, c.count - 1)]))
    }
}
