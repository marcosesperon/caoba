import SwiftUI
import UniformTypeIdentifiers
import CaobaCore

/// Editor de lo seleccionado en el timeline: tapa la parte de arriba del Slideshow
/// hasta cerrarlo (ver `EditorHeader`).
struct SelectionEditor: View {
    @Bindable var doc: SlideshowDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch doc.selection {
            case .none:
                EmptyView()
            case .cover: ImageSlotInspector(doc: doc, isCover: true)
            case .credits: ImageSlotInspector(doc: doc, isCover: false)
            case .text(let id): TextCardInspector(doc: doc, cardId: id)
            case .photo(let name):
                if let url = doc.files.first(where: { $0.lastPathComponent == name }) {
                    PhotoInspector(doc: doc, url: url)
                }
            case .track(let id):
                // Identificado por la pista: al pasar a otra, el reproductor de la anterior se para.
                if let track = doc.tracks.first(where: { $0.id == id }) { TrackInspector(doc: doc, track: track).id(track.id) }
            case .collage(let id):
                if let row = doc.rows.first(where: { $0.id == id }) { CollageInspector(doc: doc, row: row) }
            }
        }
    }
}

/// Cabecera de los editores: «Editando · tipo · nombre», las acciones de ese elemento y
/// «Cerrar» (también con Esc), que deselecciona el elemento y vuelve a dejar ver las pestañas.
struct EditorHeader<Actions: View>: View {
    @Bindable var doc: SlideshowDocument
    let kind: LocalizedStringKey
    let name: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("Editando").foregroundStyle(Color.accentColor)
                Text("·").foregroundStyle(.secondary)
                Text(kind)
                if !name.isEmpty {
                    Text("·").foregroundStyle(.secondary)
                    Text(name).lineLimit(1).truncationMode(.middle)
                }
            }
            .font(.headline)
            Spacer()
            actions
            Button { doc.selection = .none } label: { Label("Cerrar", systemImage: "xmark") }
                .keyboardShortcut(.cancelAction)
                .help("Terminar de editar (Esc)")
        }
    }
}

extension EditorHeader where Actions == EmptyView {
    /// Sin acciones propias (portada, créditos, pista).
    init(doc: SlideshowDocument, kind: LocalizedStringKey, name: String) {
        self.init(doc: doc, kind: kind, name: name) { EmptyView() }
    }
}

/// Pestaña Vídeo: formato, ritmo, fundido y ajustes globales de Ken Burns o del aspecto de los collages.
struct VideoTab: View {
    @Bindable var doc: SlideshowDocument
    @State private var showAdvanced = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionGroup(title: "Formato y ritmo") {
                LabeledRow("Formato") {
                    Picker("", selection: $doc.format) {
                        ForEach(VideoFormat.allCases) { f in Text("\(Text(f.usageTitle)) (\(f.label)) · \(f.size.width)×\(f.size.height)").tag(f) }
                    }
                    .labelsHidden()
                }
                if doc.mode == .photos {
                    LabeledSlider(title: "Segundos por foto", value: $doc.durationPerPhoto, in: 0.1...15, step: 0.1) { Text("\(doc.durationPerPhoto, specifier: "%.1f") s") }
                    OwnDurationsRow(doc: doc)
                } else {
                    LabeledSlider(title: "Aparición", value: $doc.reveal, in: 0.1...5, step: 0.1) { Text("\(doc.reveal, specifier: "%.1f") s") }
                    LabeledSlider(title: "Mantener", value: $doc.hold, in: 0...15, step: 0.5) { Text("\(doc.hold, specifier: "%.1f") s") }
                    OwnDurationsRow(doc: doc)
                }
                LabeledRow("Transición") {
                    Picker("", selection: $doc.transitionChoice) {
                        ForEach(TransitionChoice.all, id: \.self) { Text($0.title).tag($0) }
                    }
                    .frame(maxWidth: 260, alignment: .leading)
                    .labelsHidden()
                }
                if doc.transitionChoice.hasDuration {
                    LabeledSlider(title: "Duración transición", value: $doc.transitionDuration, in: 0.25...2, step: 0.25) { Text("\(doc.transitionDuration, specifier: "%.2f") s") }
                }
            }
            if doc.mode == .photos {
                OptionGroup(title: "Ken Burns") {
                    LabeledRow("Velocidad") {
                        Picker("", selection: $doc.kbSettings.intensity) {
                            Text("Lenta").tag(KenBurnsIntensity.slow)
                            Text("Normal").tag(KenBurnsIntensity.normal)
                            Text("Rápida").tag(KenBurnsIntensity.fast)
                        }
                        .labelsHidden()
                    }
                    DisclosureGroup("Avanzado", isExpanded: $showAdvanced) {
                        LabeledRow("Curva") {
                            Picker("", selection: $doc.kbSettings.easing) {
                                Text("Lineal").tag(KenBurnsEasing.linear)
                                Text("Ease in").tag(KenBurnsEasing.easeIn)
                                Text("Ease out").tag(KenBurnsEasing.easeOut)
                                Text("Ease in-out").tag(KenBurnsEasing.easeInOut)
                            }
                            .labelsHidden()
                        }
                        LabeledSlider(title: "Duración del efecto", value: $doc.kbSettings.durationPercent, in: 20...100, step: 5) { Text("\(Int(doc.kbSettings.durationPercent)) %") }
                    }
                    Text("Selecciona una foto del timeline para elegir su efecto y encuadre.").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                OptionGroup(title: "Aspecto de los collages") {
                    LabeledRow("Fondo") {
                        BackgroundPicker(selection: $doc.csBackground)
                    }
                    LabeledSlider(title: "Separación", value: $doc.csGap, in: 0...60, step: 1) { Text("\(Int(doc.csGap)) px") }
                    LabeledSlider(title: "Esquinas", value: $doc.csRadius, in: 0...100, step: 1) { Text("\(Int(doc.csRadius)) px") }
                    LabeledSlider(title: "Sombra", value: $doc.csShadow, in: 0...100, step: 5) { Text("\(Int(doc.csShadow)) %") }
                    Toggle("Mantener las proporciones de las fotos", isOn: $doc.csKeepPrintRatios)
                        .help("Cada casilla con la proporción de copia de su foto y solo una recortada, como mucho un 30 %; si no, el collage queda centrado con borde. Solo en las plantillas de rejilla.")
                }
            }
        }
    }
}

/// Cuántas fotos (o collages) tienen tiempo manual y cuántas al ritmo, con los mismos
/// iconos que el timeline, y el botón para volver todas a la duración general.
struct OwnDurationsRow: View {
    let doc: SlideshowDocument

    var body: some View {
        let counts = doc.ownDurationCounts
        if counts.manual + counts.rhythm > 0 {
            HStack(spacing: 8) {
                if counts.manual > 0 {
                    Label(counts.manual == 1 ? String(localized: "1 manual") : String(localized: "\(counts.manual) manuales"),
                          systemImage: SlideshowDocument.DurationSource.manual.symbol)
                        .help(SlideshowDocument.DurationSource.manual.help)
                }
                if counts.rhythm > 0 {
                    Label("\(counts.rhythm) al ritmo", systemImage: SlideshowDocument.DurationSource.rhythm.symbol)
                        .help(SlideshowDocument.DurationSource.rhythm.help)
                }
                Spacer()
                Button("Igualar duraciones") { doc.equalizeDurations() }.controlSize(.small)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Pestaña Portada y texto: título, pies, portada, créditos y marca de agua.
struct ExtrasTab: View {
    @Bindable var doc: SlideshowDocument

    var body: some View {
        // Las tarjetas de texto (y su estilo) se añaden desde el Timeline y se editan al pulsarlas allí.
        VStack(alignment: .leading, spacing: 12) {
            OptionGroup(title: "Portada y créditos") {
                slotRow(title: "Portada", url: $doc.coverURL, duration: $doc.coverDuration)
                slotRow(title: "Créditos", url: $doc.creditsURL, duration: $doc.creditsDuration)
                Text("Aparecen como primera y última tarjeta del timeline; selecciónalas allí para cambiar la imagen o la duración.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            OptionGroup(title: "Marca de agua") {
                if let url = doc.watermarkURL, SlideshowDocument.isMissing(url) {
                    MissingFileNotice(doc: doc, url: url, types: [.png])
                }
                HStack {
                    Text(doc.watermarkURL?.lastPathComponent ?? String(localized: "Ningún PNG elegido"))
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    if doc.watermarkURL != nil { Button("Quitar") { doc.watermarkURL = nil } }
                    Button("Elegir PNG…") { if let url = pickImage(types: [.png]) { doc.watermarkURL = url } }
                }
                if doc.watermarkURL != nil {
                    LabeledRow("Posición") {
                        Picker("", selection: $doc.wmPosition) {
                            Text("Abajo derecha").tag(OverlayPosition.bottomRight)
                            Text("Abajo izquierda").tag(OverlayPosition.bottomLeft)
                            Text("Arriba derecha").tag(OverlayPosition.topRight)
                            Text("Arriba izquierda").tag(OverlayPosition.topLeft)
                            Text("Centro").tag(OverlayPosition.center)
                        }
                        .labelsHidden()
                    }
                    LabeledSlider(title: "Tamaño", value: $doc.wmSize, in: 1...100, step: 1) { Text("\(Int(doc.wmSize)) %") }
                    LabeledSlider(title: "Opacidad", value: $doc.wmOpacity, in: 0...100, step: 1) { Text("\(Int(doc.wmOpacity)) %") }
                }
            }
            OptionGroup(title: "Pies de foto") {
                LabeledRow("Patrón") { TextField("", text: $doc.captionPattern).textFieldStyle(.roundedBorder).frame(maxWidth: 360) }
                Text("Vacío = sin pies. Variables: {nombre} {n} {total} {fecha} {camara} {objetivo}. Cada foto o collage puede llevar un pie propio desde su inspector.")
                    .font(.caption).foregroundStyle(.secondary)
                if !doc.captionPattern.isEmpty || !doc.itemCaptions.isEmpty {
                    TextStyleEditor(title: "Estilo de los pies", style: $doc.captionStyle, showsHold: true)
                }
            }
        }
    }

    private func slotRow(title: LocalizedStringKey, url: Binding<URL?>, duration: Binding<Double>) -> some View {
        HStack {
            Text(title).frame(width: 130, alignment: .leading)
            let missing = url.wrappedValue.map(SlideshowDocument.isMissing) ?? false
            HStack(spacing: 4) {
                if missing { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).help("No se encuentra el fichero: selecciónalo en el timeline para localizarlo") }
                Text(url.wrappedValue?.lastPathComponent ?? String(localized: "Ninguna"))
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(missing ? .red : (url.wrappedValue == nil ? .secondary : .primary))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if url.wrappedValue != nil {
                Stepper("\(duration.wrappedValue, specifier: "%.0f") s", value: duration, in: 1...30).fixedSize()
                Button("Quitar") { url.wrappedValue = nil }
            }
            Button("Elegir…") { if let picked = pickImage() { url.wrappedValue = picked } }
        }
    }
}

/// Pestaña Música: lista de pistas y opciones.
struct MusicTab: View {
    @Bindable var doc: SlideshowDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OptionGroup(title: "Pistas") {
                if doc.tracks.isEmpty {
                    Text("Sin pistas. Añade una canción y colócala arrastrando su bloque en el timeline.").font(.callout).foregroundStyle(.secondary)
                }
                if doc.tracks.count > 1 {
                    Text("Arrastra una pista para cambiar el orden.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(doc.tracks) { track in
                    HStack {
                        // Asa como la de la lista de fotos: indica que la fila se puede arrastrar.
                        Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                        Image(systemName: "music.note").foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            if let d = doc.trackDurations[track.id] {
                                HStack(spacing: 4) {
                                    Text("Empieza en \(TimecodeField.format(doc.effectiveStart(of: track))) · suena \(TimecodeField.format(track.effectiveDuration(assetDuration: d)))")
                                    if let beat = doc.beatTracks[track.url.path] {
                                        Text(beat.isReliable ? "· \(Int(beat.tempo.rounded())) ppm" : "· sin ritmo claro")
                                    }
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Editar") { doc.selection = .track(track.id) }.controlSize(.small)
                        Button("Cambiar fichero…") { chooseTrackFile(for: track, doc: doc) }.controlSize(.small)
                        Button { doc.removeTrack(track.id) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                    }
                    .contentShape(Rectangle())
                    // Arrastrar una fila y soltarla sobre otra la pone en su sitio.
                    .draggable(track.id.uuidString) {
                        Label(track.url.lastPathComponent, systemImage: "music.note").padding(6)
                    }
                    .dropDestination(for: String.self) { items, _ in
                        guard let moved = items.first.flatMap(UUID.init), moved != track.id else { return false }
                        doc.moveTrack(moved, onto: track.id)
                        return true
                    }
                }
                Button("Añadir pista…") { addTracks() }
            }
            // Sin pistas, las opciones y el ritmo no hacen nada: se ven, pero apagados hasta añadir una.
            VStack(alignment: .leading, spacing: 12) {
                OptionGroup(title: "Opciones") {
                    if doc.tracks.count > 1 {
                        Toggle("Repetir la lista si el vídeo es más largo", isOn: $doc.loopPlaylist)
                    }
                    LabeledSlider(title: "Cruce entre pistas", value: $doc.crossfade, in: AudioOptions.crossfadeRange, step: 0.5) {
                        CrossfadeLabel(seconds: doc.crossfade)
                    }
                    Text("Al cambiar de pista, la que entra sube mientras la anterior baja. Cada pista puede tener su propia entrada en su editor.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Fundido de salida", isOn: $doc.fadeOut)
                    if doc.fadeOut {
                        LabeledSlider(title: "Duración del fundido", value: $doc.fadeOutDuration, in: AudioOptions.fadeOutRange, step: 0.5) {
                            Text("\(doc.fadeOutDuration, specifier: "%.1f") s")
                        }
                    }
                    Toggle("Normalizar volumen (EBU R128, -16 LUFS)", isOn: $doc.normalize)
                }
                OptionGroup(title: "Ritmo") {
                    LabeledRow("Golpes por foto") {
                        Picker("", selection: $doc.beatsPerCut) {
                            Text("Auto").tag(Int?.none)
                            ForEach(RhythmPlanner.densities, id: \.self) { Text("\($0)").tag(Int?.some($0)) }
                        }
                        .pickerStyle(.segmented).fixedSize()
                        .labelsHidden()
                    }
                    HStack(spacing: 10) {
                        Button("Ajustar al ritmo") { Task { await doc.adjustToRhythm() } }
                            .disabled(doc.tracks.isEmpty || doc.isAnalyzingRhythm || doc.files.isEmpty)
                        if doc.isAnalyzingRhythm {
                            ProgressView().controlSize(.small)
                            Text("Analizando la música…").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let message = doc.rhythmMessage {
                        Text(message).font(.caption).foregroundStyle(Color.accentColor)
                    }
                    Text("Opcional: cada cambio de foto o collage cae en un golpe de la música que suene en ese momento. Las duraciones que hayas fijado a mano se respetan.")
                        .font(.caption).foregroundStyle(.secondary)
                    Divider()
                    Button("Cuadrar cruces") { Task { await doc.alignCrossfades() } }
                        .disabled(doc.tracks.count < 2 || doc.isAnalyzingRhythm)
                    if let message = doc.crossfadeMessage {
                        Text(message).font(.caption).foregroundStyle(Color.accentColor)
                    }
                    Text("En cada cambio de pista, el cruce empieza en un golpe de la que sale y la que entra arranca en uno de los suyos, para que los golpes de las dos caigan juntos. Mueve el inicio y el Desde de la que entra como mucho medio golpe. Después puedes pulsar «Ajustar al ritmo» para que las fotos sigan las posiciones nuevas.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(doc.tracks.isEmpty)
            .opacity(doc.tracks.isEmpty ? 0.45 : 1)
        }
    }

    private func addTracks() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.mp3, .mpeg4Audio, .wav, .aiff, .audio]
        panel.allowsMultipleSelection = true
        guard panel.runFromStartFolder() == .OK else { return }
        doc.addTracks(panel.urls)
    }
}

@MainActor
/// Aviso de un fichero que ya no está en su sitio, con «Localizar…»: elige el nuevo (puede
/// llamarse distinto), lo pone sin tocar el resto de ajustes y recoloca los demás que falten
/// con el mismo nombre en esa carpeta.
struct MissingFileNotice: View {
    @Bindable var doc: SlideshowDocument
    let url: URL
    let types: [UTType]
    @State private var foundMore: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text("No se encuentra el fichero").foregroundStyle(.red)
                Text(url.path).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
            }
            Spacer()
            Button("Localizar…") { locate() }
        }
        .alert(foundMore == 1 ? "Se ha encontrado otro fichero en esa carpeta" : "Se han encontrado \(foundMore ?? 0) ficheros más en esa carpeta",
               isPresented: Binding(get: { (foundMore ?? 0) > 0 }, set: { if !$0 { foundMore = nil } })) {
            Button("Vale") { foundMore = nil }
        } message: {
            Text("Tenían el mismo nombre que otros ficheros que faltaban y se han recolocado.")
        }
    }

    private func locate() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        panel.directoryURL = url.deletingLastPathComponent()
        panel.nameFieldStringValue = url.lastPathComponent
        guard panel.runKeepingFolder() == .OK, let picked = panel.url else { return }
        foundMore = doc.relocate(url, to: picked)
    }
}

/// Tipos de fichero de las pistas de audio.
let audioFileTypes: [UTType] = [.mp3, .mpeg4Audio, .wav, .aiff, .audio]

/// «Cambiar fichero…» de una pista (editor, lista de Música y clic derecho en el timeline):
/// abre el selector en la carpeta del fichero actual y cambia solo el fichero.
@MainActor
func chooseTrackFile(for track: AudioTrack, doc: SlideshowDocument) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = audioFileTypes
    panel.directoryURL = track.url.deletingLastPathComponent()
    guard panel.runKeepingFolder() == .OK, let picked = panel.url else { return }
    Task { await doc.replaceTrackFile(track.id, with: picked) }
}

func pickImage(types: [UTType] = [.jpeg, .png, .heic]) -> URL? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = types
    return panel.runFromStartFolder() == .OK ? panel.url : nil
}

/// Editor de un estilo de texto: fuente, negrita, tamaño, color, posición y fondo.
struct TextStyleEditor: View {
    /// Subtítulo encima de los controles; `nil` cuando el bloque que lo contiene ya lo dice.
    var title: LocalizedStringKey? = nil
    @Binding var style: TextStyle
    /// Solo en los pies: elegir si se muestran toda la foto o unos segundos.
    var showsHold = false

    @ViewBuilder
    private func animationPicker(_ selection: Binding<TextAnimation>, exit: Bool) -> some View {
        Picker("", selection: selection) {
            if exit {
                Text("Igual que la entrada (inversa)").tag(TextAnimation.mirror)
                Text("Ninguna (se queda)").tag(TextAnimation.none)
            } else {
                Text("Ninguna").tag(TextAnimation.none)
            }
            Text("Fundido").tag(TextAnimation.fade)
            Text(exit ? "Hacia abajo" : "Desde abajo").tag(TextAnimation.slideUp)
            Text(exit ? "Hacia arriba" : "Desde arriba").tag(TextAnimation.slideDown)
            Text(exit ? "Hacia la derecha" : "Desde la derecha").tag(TextAnimation.slideLeft)
            Text(exit ? "Hacia la izquierda" : "Desde la izquierda").tag(TextAnimation.slideRight)
            Text("Zoom").tag(TextAnimation.zoom)
            Text(exit ? "Máquina de escribir (se borra)" : "Máquina de escribir").tag(TextAnimation.typewriter)
            Text("Aleatorio").tag(TextAnimation.random)
        }
        .frame(maxWidth: 240, alignment: .leading).labelsHidden()
    }

    private var colorBinding: Binding<Color> {
        Binding(get: { Color(red: style.color.red, green: style.color.green, blue: style.color.blue) },
                set: { new in
                    if let c = NSColor(new).usingColorSpace(.sRGB) {
                        style.color = RGBColor(red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent))
                    }
                })
    }

    /// Partes del estilo, para montarlas juntas (pies) o cada una en su grupo (tarjetas).
    enum Part: CaseIterable { case letter, placement, animation }
    /// Qué partes se enseñan; por defecto todas.
    var parts: Set<Part> = Set(Part.allCases)
    /// En columna estrecha (inspector): cada etiqueta encima de su control.
    var stacked = false

    var body: some View {
        VStack(alignment: .leading, spacing: stacked ? 10 : 8) {
            if let title { Text(title).font(.subheadline.weight(.semibold)).padding(.top, 4) }
            if parts.contains(.letter) { letter }
            if parts.contains(.placement) { placement }
            if parts.contains(.animation) { animations }
        }
    }

    /// Fila con etiqueta: a la izquierda en la columna fija o, en columna estrecha, encima.
    @ViewBuilder
    private func row(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        if stacked {
            StackedRow(title, content: content)
        } else {
            LabeledRow(title, content: content)
        }
    }

    /// Deslizador de segundos de una animación (o de lo que se muestra el pie).
    @ViewBuilder
    private func secondsSlider(_ title: LocalizedStringKey, value: Binding<Double>, in range: ClosedRange<Double>, step: Double) -> some View {
        // Con la coma o el punto que toque según el idioma (0,60 s).
        let label = Text("\(value.wrappedValue.formatted(.number.precision(.fractionLength(2)))) s")
        if stacked {
            StackedSlider(title: title, value: value, in: range, step: step) { label }
        } else {
            HStack {
                Text(title).foregroundStyle(.secondary)
                Slider(value: value, in: range, step: step).frame(width: 120)
                label.monospacedDigit().frame(width: 52)
            }
        }
    }

    /// Letra: fuente con negrita, tamaño y color.
    @ViewBuilder
    private var letter: some View {
        row("Fuente") {
            if stacked {
                VStack(alignment: .leading, spacing: 6) {
                    FontField(fontName: $style.fontName)
                    Toggle("Negrita", isOn: $style.bold)
                }
            } else {
                HStack {
                    FontField(fontName: $style.fontName)
                    Toggle("Negrita", isOn: $style.bold)
                }
            }
        }
        if stacked {
            StackedSlider(title: "Tamaño", value: $style.sizePercent, in: 1...20, step: 0.5) { Text("\(style.sizePercent, specifier: "%.1f") %") }
        } else {
            LabeledSlider(title: "Tamaño", value: $style.sizePercent, in: 1...20, step: 0.5) { Text("\(style.sizePercent, specifier: "%.1f") %") }
        }
        row("Color") { ColorPicker("", selection: colorBinding, supportsOpacity: false).labelsHidden() }
    }

    /// Colocación: en qué parte de la pantalla y con qué realce (sombra o banda) para que se lea.
    @ViewBuilder
    private var placement: some View {
        row("Posición") {
            Picker("", selection: $style.anchor) {
                Text("Arriba izquierda").tag(TextAnchor.topLeft)
                Text("Arriba centro").tag(TextAnchor.top)
                Text("Arriba derecha").tag(TextAnchor.topRight)
                Text("Centro izquierda").tag(TextAnchor.left)
                Text("Centro").tag(TextAnchor.center)
                Text("Centro derecha").tag(TextAnchor.right)
                Text("Abajo izquierda").tag(TextAnchor.bottomLeft)
                Text("Abajo centro").tag(TextAnchor.bottom)
                Text("Abajo derecha").tag(TextAnchor.bottomRight)
            }
            .frame(maxWidth: 220, alignment: .leading).labelsHidden()
        }
        row("Realce") {
            Picker("", selection: $style.backdrop) {
                Text("Nada").tag(TextBackdrop.none)
                Text("Sombra").tag(TextBackdrop.shadow)
                Text("Banda").tag(TextBackdrop.band)
            }
            .pickerStyle(.segmented).fixedSize().labelsHidden()
        }
    }

    /// Animación: entrada, (en los pies) cuánto se muestra, y salida; cada una con sus segundos.
    // `$style.animation` chocaría con `Binding.animation(_:)` de SwiftUI: bindings explícitos.
    @ViewBuilder
    private var animations: some View {
        row("Entrada") {
            if stacked {
                animationPicker(Binding(get: { style.animation }, set: { style.animation = $0 }), exit: false)
            } else {
                HStack {
                    animationPicker(Binding(get: { style.animation }, set: { style.animation = $0 }), exit: false)
                    if style.animation != .none {
                        secondsSlider("en", value: $style.animationDuration, in: 0.25...3, step: 0.25)
                    }
                }
            }
        }
        if stacked, style.animation != .none {
            secondsSlider("Duración de la entrada", value: $style.animationDuration, in: 0.25...3, step: 0.25)
        }
        if showsHold {
            row("Mostrar") {
                HStack {
                    Picker("", selection: Binding(get: { style.holdSeconds == nil }, set: { style.holdSeconds = $0 ? nil : 3 })) {
                        Text("Toda la foto").tag(true)
                        Text("Unos segundos").tag(false)
                    }
                    .pickerStyle(.segmented).fixedSize().labelsHidden()
                    if let hold = style.holdSeconds {
                        Slider(value: Binding(get: { hold }, set: { style.holdSeconds = $0 }), in: 0.5...30, step: 0.5).frame(width: 120)
                        Text("\(hold, specifier: "%.1f") s").monospacedDigit().frame(width: 52)
                    }
                }
            }
        }
        row("Salida") {
            if stacked {
                animationPicker(Binding(get: { style.exitAnimation }, set: { style.exitAnimation = $0 }), exit: true)
            } else {
                HStack {
                    animationPicker(Binding(get: { style.exitAnimation }, set: { style.exitAnimation = $0 }), exit: true)
                    if style.resolvedExit != .none {
                        secondsSlider("en", value: $style.exitDuration, in: 0.25...3, step: 0.25)
                    }
                }
            }
        }
        if stacked, style.resolvedExit != .none {
            secondsSlider("Duración de la salida", value: $style.exitDuration, in: 0.25...3, step: 0.25)
        }
    }
}

/// Selector de fuente: el nombre en su propia tipografía, flechas para pasar a
/// la anterior o la siguiente (viendo la vista previa) y una lista desplegable
/// con buscador por la que se puede ir con las flechas del teclado.
struct FontField: View {
    @Binding var fontName: String?
    @Environment(AppState.self) private var appState
    @State private var showList = false

    /// Familias instaladas más Doto, que va con la app. "" = sistema.
    static let families: [String] = {
        var names = Set(NSFontManager.shared.availableFontFamilies)
        names.insert("Doto")
        return [""] + names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }()

    private var current: String { fontName ?? "" }

    static func font(_ family: String, size: CGFloat) -> Font {
        family.isEmpty ? .system(size: size) : .custom(family, size: size)
    }

    var body: some View {
        HStack(spacing: 4) {
            Button { step(-1) } label: { Image(systemName: "chevron.left") }
                .controlSize(.small).help("Fuente anterior")
            Button { showList.toggle() } label: {
                HStack {
                    Text(current.isEmpty ? String(localized: "Sistema") : current)
                        .font(Self.font(current, size: 13)).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
                .frame(width: 190)
            }
            .popover(isPresented: $showList, arrowEdge: .bottom) {
                FontListPopover(fontName: $fontName, dismiss: { showList = false })
            }
            Button { step(1) } label: { Image(systemName: "chevron.right") }
                .controlSize(.small).help("Fuente siguiente")
        }
        .onAppear {
            // Para capturas: `--state text.fontpicker=1` abre la lista.
            if appState.launchState["text.fontpicker"] != nil { showList = true }
        }
    }

    private func step(_ delta: Int) {
        let list = Self.families
        guard let index = list.firstIndex(of: current) else { fontName = nil; return }
        let next = list[(index + delta + list.count) % list.count]
        fontName = next.isEmpty ? nil : next
    }
}

/// Lista de fuentes con buscador: cada nombre en su tipografía; las flechas del
/// teclado cambian la selección y la vista previa de fondo se actualiza al momento.
struct FontListPopover: View {
    @Binding var fontName: String?
    let dismiss: () -> Void
    @State private var filter = ""
    @FocusState private var listFocused: Bool

    private var filtered: [String] {
        let query = filter.trimmingCharacters(in: .whitespaces)
        return FontField.families.filter { query.isEmpty || $0.isEmpty || $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 8) {
            TextField("Buscar fuente", text: $filter).textFieldStyle(.roundedBorder)
            List(selection: Binding<String?>(get: { fontName ?? "" }, set: { fontName = ($0 ?? "").isEmpty ? nil : $0 })) {
                ForEach(filtered, id: \.self) { family in
                    Text(family.isEmpty ? String(localized: "Sistema") : family)
                        .font(FontField.font(family, size: 15))
                        .lineLimit(1)
                        .tag(String?.some(family))
                }
            }
            .focused($listFocused)
            .onKeyPress(.return) { dismiss(); return .handled }
            Text("Flechas ↑↓ para probar; Intro para cerrar.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(width: 300, height: 420)
        .onAppear { listFocused = true }
    }
}

/// Pie propio de un elemento: patrón, texto propio o sin pie.
struct CaptionOverrideRow: View {
    @Bindable var doc: SlideshowDocument
    let id: String
    /// En columna (inspectores con columna de ajustes): selector y campo uno debajo de otro.
    var stacked = false

    private enum Choice: Hashable { case pattern, own, none }
    private var choice: Choice {
        guard let own = doc.itemCaptions[id] else { return .pattern }
        return own.isEmpty ? .none : .own
    }

    var body: some View {
        if stacked {
            VStack(alignment: .leading, spacing: 8) {
                picker
                if choice == .own { ownField }
            }
        } else {
            HStack(spacing: 10) {
                LabeledRow("Pie") { picker }
                if choice == .own { ownField.frame(maxWidth: 300) }
                Spacer()
            }
        }
    }

    /// Patrón (el de la pestaña «Portada y texto»), pie propio o ninguno.
    private var picker: some View {
        Picker("", selection: Binding<Choice>(get: { choice }, set: { new in
            switch new {
            case .pattern: doc.itemCaptions[id] = nil
            case .own: if doc.itemCaptions[id]?.isEmpty ?? true { doc.itemCaptions[id] = " " }
            case .none: doc.itemCaptions[id] = ""
            }
        })) {
            Text("Patrón").tag(Choice.pattern)
            Text("Propio").tag(Choice.own)
            Text("Sin pie").tag(Choice.none)
        }
        .pickerStyle(.segmented).fixedSize().labelsHidden()
    }

    /// Texto del pie propio (un espacio guardado = propio pero aún vacío).
    private var ownField: some View {
        TextField("", text: Binding(get: { doc.itemCaptions[id] ?? "" }, set: { doc.itemCaptions[id] = $0.isEmpty ? " " : $0 }))
            .textFieldStyle(.roundedBorder)
    }
}

/// Tarjeta de texto seleccionada: la vista previa a la izquierda y, en una columna,
/// contenido, pantalla y tiempo, letra, colocación, animación y empalmes. Cada tarjeta
/// lleva su propio estilo; «Aplicar estilo a todas» lo copia a las demás.
struct TextCardInspector: View {
    @Bindable var doc: SlideshowDocument
    let cardId: UUID
    @State private var confirmApplyAll = false

    private var card: Binding<TextCard> {
        Binding(get: { doc.textCard(cardId) ?? TextCard() }, set: { doc.updateTextCard($0) })
    }

    /// El estilo de la tarjeta (las antiguas sin estilo se migran al abrir; `.title` por si acaso).
    private var style: Binding<TextStyle> {
        Binding(get: { card.wrappedValue.style ?? .title }, set: { card.wrappedValue.style = $0 })
    }

    private var hasOwnScreen: Bool { card.wrappedValue.background != nil }
    private var otherCards: Int { max(0, doc.textCards.count - 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            // La vista previa, con la proporción del vídeo (más su título y su etiqueta); los ajustes, el resto.
            InspectorSplit(previewWidth: { height in (height - 56) * doc.format.aspectRatio }) {
                TextPreviewPanel(doc: doc, content: .card)
            } settings: {
                OptionGroup(title: "Contenido") { content }
                OptionGroup(title: "Pantalla y tiempo") { screenAndTime }
                OptionGroup(title: "Letra") { TextStyleEditor(style: style, parts: [.letter], stacked: true) }
                OptionGroup(title: "Colocación") { TextStyleEditor(style: style, parts: [.placement], stacked: true) }
                OptionGroup(title: "Animación") { TextStyleEditor(style: style, parts: [.animation], stacked: true) }
                if hasOwnScreen { OptionGroup(title: "Empalmes") { carryOvers } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .confirmationDialog("¿Aplicar este estilo a todas las tarjetas de texto?", isPresented: $confirmApplyAll) {
            Button("Aplicar a todas") { doc.applyStyleToAllCards(from: cardId) }
        } message: {
            Text("Las otras \(otherCards) tarjetas pasarán a tener la misma letra, colocación y animaciones que esta. El texto, la pantalla y los tiempos de cada una no cambian.")
        }
    }

    /// «Editando · Texto · primera línea» y la acción de copiar el estilo a las demás tarjetas.
    private var header: some View {
        EditorHeader(doc: doc, kind: "Texto", name: card.wrappedValue.text) {
            Button { confirmApplyAll = true } label: { Label("Aplicar estilo a todas", systemImage: "square.on.square") }
                .disabled(otherCards == 0)
                .help("Copia la letra, la colocación y las animaciones de esta tarjeta a todas las demás")
        }
    }

    /// Texto principal y subtítulo (opcional, en una segunda línea más pequeña).
    @ViewBuilder
    private var content: some View {
        let c = card
        StackedRow("Texto") { TextField("", text: c.text).textFieldStyle(.roundedBorder) }
        StackedRow("Subtítulo") { TextField("", text: c.subtitle, prompt: Text("Opcional")).textFieldStyle(.roundedBorder) }
    }

    /// Dónde se ve (pantalla propia con fondo o encima del elemento siguiente) y cuánto dura.
    @ViewBuilder
    private var screenAndTime: some View {
        let c = card
        StackedRow("Dónde se ve") {
            Picker("", selection: Binding(get: { hasOwnScreen }, set: { own in c.wrappedValue.background = own ? (c.wrappedValue.background ?? .black) : nil })) {
                Text("Pantalla propia").tag(true)
                Text("Sobre el siguiente").tag(false)
            }
            .pickerStyle(.segmented).fixedSize().labelsHidden()
        }
        if let background = c.wrappedValue.background {
            StackedRow("Fondo de la pantalla") {
                Picker("", selection: Binding(get: { background }, set: { c.wrappedValue.background = $0 })) {
                    Text("Negro").tag(CanvasBackground.black)
                    Text("Blanco").tag(CanvasBackground.white)
                    Text("Gris").tag(CanvasBackground.gray)
                }
                .pickerStyle(.segmented).fixedSize().labelsHidden()
            }
            StackedSlider(title: "Duración", value: c.duration, in: 1...30, step: 0.5) { Text("\(c.wrappedValue.duration, specifier: "%.1f") s") }
            StackedRow("Transición de entrada") { TransitionOverrideRow(doc: doc, id: cardId.uuidString, stacked: true) }
        } else {
            StackedSlider(title: "Segundos sobre el siguiente", value: c.duration, in: 0.5...30, step: 0.5) { Text("\(c.wrappedValue.duration, specifier: "%.1f") s") }
            Text("El texto aparece encima del elemento que viene después en el timeline, con su entrada y su salida.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Con pantalla propia: el texto puede empezar sobre el elemento anterior o seguir sobre el siguiente.
    @ViewBuilder
    private var carryOvers: some View {
        let c = card
        Toggle("Empezar sobre el anterior", isOn: c.carryPrevious)
        Text("El texto aparece ya sobre el elemento anterior y se queda quieto mientras se funde a esta pantalla.")
            .font(.caption).foregroundStyle(.secondary)
        if c.wrappedValue.carryPrevious {
            StackedSlider(title: "Segundos sobre el anterior", value: c.carryPreviousSeconds, in: 0.5...15, step: 0.5) {
                Text("\(c.wrappedValue.carryPreviousSeconds, specifier: "%.1f") s")
            }
        }
        Divider()
        Toggle("Seguir sobre el siguiente", isOn: c.carryNext)
        Text("El texto se queda quieto mientras esta pantalla se funde con el elemento siguiente y sigue un rato sobre él.")
            .font(.caption).foregroundStyle(.secondary)
        if c.wrappedValue.carryNext {
            StackedSlider(title: "Segundos sobre el siguiente", value: c.carryNextSeconds, in: 0.5...15, step: 0.5) {
                Text("\(c.wrappedValue.carryNextSeconds, specifier: "%.1f") s")
            }
        }
    }
}

/// Portada o créditos seleccionados.
struct ImageSlotInspector: View {
    @Bindable var doc: SlideshowDocument
    let isCover: Bool

    var body: some View {
        EditorHeader(doc: doc, kind: isCover ? "Portada" : "Créditos", name: (isCover ? doc.coverURL : doc.creditsURL)?.lastPathComponent ?? "")
        OptionGroup(title: "Imagen") {
            let url = isCover ? doc.coverURL : doc.creditsURL
            if let url {
                if SlideshowDocument.isMissing(url) {
                    MissingFileNotice(doc: doc, url: url, types: [.jpeg, .png, .heic])
                } else {
                    ThumbnailView(url: url, maxPixelSize: 600, displaySize: 220)
                    Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                }
            }
            HStack {
                Button("Cambiar…") { if let picked = pickImage() { if isCover { doc.coverURL = picked } else { doc.creditsURL = picked } } }
                Button("Quitar") { if isCover { doc.coverURL = nil } else { doc.creditsURL = nil }; doc.selection = .none }
            }
            LabeledSlider(title: "Duración", value: isCover ? $doc.coverDuration : $doc.creditsDuration, in: 1...30, step: 0.5) { Text("\(isCover ? doc.coverDuration : doc.creditsDuration, specifier: "%.1f") s") }
            TransitionOverrideRow(doc: doc, id: isCover ? "cover" : "credits")
        }
    }
}

/// Transición y duración de entrada propias de un elemento («Por defecto» = las globales).
struct TransitionOverrideRow: View {
    @Bindable var doc: SlideshowDocument
    let id: String
    /// En columna (inspectores con columna de ajustes): tipo arriba y duración debajo.
    var stacked = false

    private var hasDuration: Bool { doc.transitionChoice(for: id).hasDuration }

    private var duration: Binding<Double> {
        Binding(get: { doc.entryDuration(for: id) }, set: { doc.itemTransitionDurations[id] = $0 })
    }

    /// Botón de volver a la duración global; solo si esta tiene una propia.
    private var resetDuration: (() -> Void)? {
        doc.itemTransitionDurations[id] == nil ? nil : { doc.itemTransitionDurations[id] = nil }
    }

    var body: some View {
        if stacked {
            VStack(alignment: .leading, spacing: 8) {
                picker.frame(maxWidth: .infinity, alignment: .leading)
                if hasDuration {
                    StackedSlider(title: "Duración de la transición", value: duration, in: 0.25...2, step: 0.25, onReset: resetDuration) {
                        Text("\(doc.entryDuration(for: id), specifier: "%.2f") s")
                    }
                }
            }
        } else {
            HStack(spacing: 10) {
                LabeledRow("Transición") { picker.frame(maxWidth: 220, alignment: .leading) }
                if hasDuration {
                    Text("Duración").foregroundStyle(.secondary)
                    Slider(value: duration, in: 0.25...2, step: 0.25)
                        .frame(maxWidth: 160)
                    Text("\(doc.entryDuration(for: id), specifier: "%.2f") s").monospacedDigit().frame(width: 52)
                    if let resetDuration {
                        Button(action: resetDuration) { Image(systemName: "arrow.uturn.backward") }
                            .buttonStyle(.borderless).help("Volver a la duración global")
                    }
                }
                Spacer()
            }
        }
    }

    /// «Por defecto» = la transición global de la pestaña Vídeo.
    private var picker: some View {
        Picker("", selection: Binding<TransitionChoice?>(get: { doc.itemTransitions[id] }, set: { doc.itemTransitions[id] = $0 })) {
            Text("Por defecto").tag(TransitionChoice?.none)
            ForEach(TransitionChoice.all, id: \.self) { Text($0.title).tag(TransitionChoice?.some($0)) }
        }
        .labelsHidden()
    }
}

/// Foto seleccionada: a la izquierda efecto, tiempo, transición y pie; con «Personalizado»,
/// el encuadre en el centro; a la derecha la previsualización (ver `KenBurnsFramingView`).
struct PhotoInspector: View {
    @Bindable var doc: SlideshowDocument
    let url: URL

    private var name: String { url.lastPathComponent }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            EditorHeader(doc: doc, kind: "Foto", name: name)
            KenBurnsFramingView(doc: doc, url: url) {
                OptionGroup(title: "Efecto") {
                    Picker("", selection: Binding(get: { doc.choice(for: url) }, set: { doc.setChoice($0, for: url) })) {
                        ForEach(EffectChoice.all, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } trailing: {
                OptionGroup(title: "Tiempo") {
                    StackedSlider(title: "Duración", value: Binding(get: { doc.duration(of: url) }, set: { doc.setPhotoDuration($0, for: name) }),
                                  in: 0.1...30, step: 0.1, onReset: doc.photoDurations[name] == nil ? nil : { doc.setPhotoDuration(nil, for: name) }) {
                        Text("\(doc.duration(of: url), specifier: "%.1f") s")
                    }
                }
                OptionGroup(title: "Transición") { TransitionOverrideRow(doc: doc, id: name, stacked: true) }
                OptionGroup(title: "Pie") { CaptionOverrideRow(doc: doc, id: name, stacked: true) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// Pista seleccionada.
struct TrackInspector: View {
    @Bindable var doc: SlideshowDocument
    let track: AudioTrack

    private var index: Int? { doc.tracks.firstIndex { $0.id == track.id } }

    var body: some View {
        EditorHeader(doc: doc, kind: "Pista", name: track.url.lastPathComponent)
        OptionGroup(title: "Pista") {
            if SlideshowDocument.isMissing(track.url) {
                MissingFileNotice(doc: doc, url: track.url, types: audioFileTypes)
            }
            if let d = doc.trackDurations[track.id] {
                Text("Duración del fichero: \(TimecodeField.format(d)) · suena \(TimecodeField.format(track.effectiveDuration(assetDuration: d)))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            LabeledRow("Inicio en el vídeo") {
                TimecodeField(seconds: Binding(get: { doc.effectiveStart(of: track) }, set: { doc.setStart($0, for: track.id) }))
                Button("Tras la anterior") { if let i = index { doc.tracks[i].startMode = .automatic } }
                    .controlSize(.small)
                    .disabled(index == 0 || { if case .automatic = track.startMode { return true } else { return false } }())
            }
            LabeledRow("Desde") {
                TimecodeField(seconds: Binding(get: { track.trimStart }, set: { v in if let i = index { doc.tracks[i].trimStart = max(0, v) } }))
                Text("Hasta").padding(.leading, 12)
                TimecodeField(seconds: Binding(get: { track.trimEnd ?? doc.trackDurations[track.id] ?? 0 },
                                               set: { v in
                                                   guard let i = index else { return }
                                                   let asset = doc.trackDurations[track.id] ?? v
                                                   doc.tracks[i].trimEnd = v >= asset - 0.5 ? nil : max(track.trimStart + 1, v)
                                               }))
            }
            // Su entrada: el cruce con la pista anterior (solo si de verdad entra tras otra).
            if hasEntry {
                StackedSlider(title: "Entrada (cruce con la anterior)",
                              value: Binding(get: { track.crossfade ?? doc.crossfade }, set: { v in if let i = index { doc.tracks[i].crossfade = v } }),
                              in: AudioOptions.crossfadeRange, step: 0.5,
                              onReset: track.crossfade == nil ? nil : { if let i = index { doc.tracks[i].crossfade = nil } }) {
                    CrossfadeLabel(seconds: track.crossfade ?? doc.crossfade)
                }
                if track.crossfade == nil {
                    Text("Usa el cruce general de la pestaña Música.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("También puedes arrastrar el bloque en el timeline y estirar sus bordes.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Cambiar fichero…") { chooseTrackFile(for: track, doc: doc) }
                Button("Quitar pista", role: .destructive) { doc.removeTrack(track.id) }
            }
        }
        if let duration = doc.trackDurations[track.id] {
            OptionGroup(title: "Preescucha") {
                TrackPreview(url: track.url, start: track.trimStart, end: track.trimEnd ?? duration)
                CrossfadeListen(doc: doc, track: track)
            }
        }
    }

    /// Si algún tramo de esta pista entra tras otro (no es lo primero que suena, o vuelve al repetir la lista).
    private var hasEntry: Bool {
        doc.audioSegments.enumerated().contains { $0.offset > 0 && $0.element.trackID == track.id }
    }
}

/// Duración de un cruce, o «Corte seco» con 0.
struct CrossfadeLabel: View {
    let seconds: Double

    var body: some View {
        if seconds == 0 { Text("Corte seco") } else { Text("\(seconds, specifier: "%.1f") s") }
    }
}

/// «Escuchar entrada» y «Escuchar salida» de una pista: la mezcla real del vídeo (con las rampas)
/// desde 5 s antes hasta 5 s después del cruce, sin generar nada.
struct CrossfadeListen: View {
    @Bindable var doc: SlideshowDocument
    let track: AudioTrack
    @State private var player = MixPreviewPlayer()
    /// Margen que se escucha antes y después del cruce.
    private let margin = 5.0

    /// Tramos del vídeo y, de ellos, el principal de esta pista (el que se edita).
    private var segments: [AudioSegment] { doc.audioSegments }
    private var ownIndex: Int? { segments.firstIndex { $0.trackID == track.id } }

    /// Cruce de entrada (con el tramo anterior), en segundos del vídeo.
    private var entryWindow: ClosedRange<Double>? {
        guard let i = ownIndex, i > 0 else { return nil }
        let segment = segments[i]
        let fadeIn = TimelineFades.seconds(segment).fadeIn
        return max(0, segment.start - margin)...min(doc.totalDuration, segment.start + fadeIn + margin)
    }

    /// Cruce de salida (con el tramo siguiente o el fundido final).
    private var exitWindow: ClosedRange<Double>? {
        guard let i = ownIndex else { return nil }
        let segment = segments[i]
        let fadeOut = TimelineFades.seconds(segment).fadeOut
        guard i + 1 < segments.count || fadeOut > 0 else { return nil }
        // Sin rampa (corte seco), el cambio es donde empieza el siguiente.
        let change = fadeOut > 0 ? segment.end - fadeOut : segments[i + 1].start
        return max(0, change - margin)...min(doc.totalDuration, segment.end + margin)
    }

    var body: some View {
        if entryWindow != nil || exitWindow != nil {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    if let window = entryWindow { listenButton("entry", title: "Escuchar entrada", window: window) }
                    if let window = exitWindow { listenButton("exit", title: "Escuchar salida", window: window) }
                    if player.isLoading { ProgressView().controlSize(.small) }
                    if player.current != nil {
                        Text("\(TimecodeField.format(player.position)) / \(TimecodeField.format(player.end))").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Text("Suena la mezcla del vídeo, con los fundidos, desde 5 s antes hasta 5 s después del cruce.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            // Si cambia algo de la música, lo que sonaba ya no vale.
            .onChange(of: segments) { player.stop() }
            .onChange(of: track.id) { player.stop() }
            .onDisappear { player.stop() }
        }
    }

    private func listenButton(_ key: String, title: LocalizedStringKey, window: ClosedRange<Double>) -> some View {
        let playing = player.current == key && player.isPlaying
        return Button {
            Task { await player.play(key, segments: segments, totalDuration: doc.totalDuration, from: window.lowerBound, to: window.upperBound) }
        } label: {
            Label(title, systemImage: playing ? "pause.fill" : "play.fill")
        }
    }
}

/// Reproductor del tramo Desde → Hasta de una pista, para oír dónde empieza y acaba.
struct TrackPreview: View {
    let url: URL
    let start: Double
    let end: Double
    @State private var player = TrackPreviewPlayer()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button { player.togglePlay() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").frame(width: 16)
                }
                .help(player.isPlaying ? "Pausar" : "Escuchar el tramo entre Desde y Hasta")
                Text(TimecodeField.format(player.position)).monospacedDigit()
                Slider(value: Binding(get: { player.position }, set: { player.seek(to: $0) }), in: player.start...max(player.start + 0.1, player.end))
                Text(TimecodeField.format(player.end)).monospacedDigit().foregroundStyle(.secondary)
            }
            Text("Suena la pista tal cual, sin fundidos, del segundo Desde al Hasta. Si cambias Desde mientras suena, salta allí.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear {
            player.load(url)
            player.setRange(start: start, end: end)
        }
        .onChange(of: start) { player.setRange(start: start, end: end) }
        .onChange(of: end) { player.setRange(start: start, end: end) }
        .onDisappear { player.stop() }
    }
}

/// Reparto de los inspectores con vista grande (Texto, Collage y Foto): la vista toma
/// solo el ancho que necesita para llenar el alto disponible con su proporción, y los
/// ajustes se quedan con el resto, repartidos en columnas (`BalancedColumns`). Los
/// ajustes nunca bajan de `minSettingsWidth`: si no cabe, es la vista la que encoge.
struct InspectorSplit<Preview: View, Settings: View>: View {
    private let spacing: CGFloat = 16
    /// Ancho mínimo de los ajustes.
    var minSettingsWidth: CGFloat = 300
    /// Con `false`, los ajustes se colocan tal cual (quien llama monta sus propias columnas).
    var balancesSettings = true
    /// Vista a la derecha (Foto: primero los controles, luego la previsualización).
    var previewOnTrailingSide = false
    /// Parte del ancho que puede ocupar la vista como mucho (1 = sin más límite que el de los ajustes).
    var maxPreviewFraction: CGFloat = 1
    /// Ancho que necesita la vista para un alto dado (según su proporción).
    let previewWidth: (CGFloat) -> CGFloat
    @ViewBuilder var preview: Preview
    @ViewBuilder var settings: Settings

    var body: some View {
        GeometryReader { geo in
            let width = max(120, min(previewWidth(geo.size.height), geo.size.width - minSettingsWidth - spacing,
                                     geo.size.width * maxPreviewFraction))
            let sizedPreview = preview.frame(width: width, height: geo.size.height, alignment: .topLeading)
            HStack(alignment: .top, spacing: spacing) {
                if previewOnTrailingSide {
                    settingsArea
                    sizedPreview
                } else {
                    sizedPreview
                    settingsArea
                }
            }
        }
    }

    /// Los grupos de ajustes en columnas, con desplazamiento si no caben en alto.
    @ViewBuilder
    private var settingsArea: some View {
        if balancesSettings {
            InspectorScroll { BalancedColumns { settings } }
        } else {
            settings.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// Zona de ajustes con desplazamiento vertical si no cabe en alto.
struct InspectorScroll<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            content.padding(.trailing, 2)   // que el borde de los bloques no lo tape la barra de desplazamiento
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Reparte los grupos de ajustes en 1, 2 o 3 columnas según el ancho (cada una de al menos
/// `minColumnWidth`). Mantiene el orden: se leen de arriba abajo y de izquierda a derecha,
/// en tramos seguidos, y elige los cortes que dejan la columna más alta lo más baja posible.
struct BalancedColumns: Layout {
    var minColumnWidth: CGFloat = 280
    var maxColumns = 3
    var columnSpacing: CGFloat = 16
    var rowSpacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // SwiftUI a veces pregunta sin ancho o con uno infinito (para saber el máximo): se mide como una columna.
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? minColumnWidth
        let plan = arrange(width: width, subviews: subviews)
        return CGSize(width: width, height: plan.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = arrange(width: bounds.width, subviews: subviews)
        for (column, range) in plan.columns.enumerated() {
            var y = bounds.minY
            let x = bounds.minX + CGFloat(column) * (plan.columnWidth + columnSpacing)
            for index in range {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: plan.columnWidth, height: plan.heights[index]))
                y += plan.heights[index] + rowSpacing
            }
        }
    }

    /// Cuántas columnas caben, su ancho, el alto de cada grupo a ese ancho y qué grupos van en cada columna.
    private func arrange(width: CGFloat, subviews: Subviews) -> (columnWidth: CGFloat, heights: [CGFloat], columns: [Range<Int>], height: CGFloat) {
        let fitting = width.isFinite ? Int((width + columnSpacing) / (minColumnWidth + columnSpacing)) : 1
        let count = max(1, min(maxColumns, fitting, subviews.count))
        let columnWidth = (width - CGFloat(count - 1) * columnSpacing) / CGFloat(count)
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height }
        let columns = bestSplit(heights, into: count)
        let tallest = columns.map { columnHeight(heights, $0) }.max() ?? 0
        return (columnWidth, heights, columns, tallest)
    }

    /// Alto de una columna con esos grupos (y la separación entre ellos).
    private func columnHeight(_ heights: [CGFloat], _ range: Range<Int>) -> CGFloat {
        guard !range.isEmpty else { return 0 }
        return heights[range].reduce(0, +) + CGFloat(range.count - 1) * rowSpacing
    }

    /// Cortes en tramos seguidos que minimizan la columna más alta. Son pocos grupos y
    /// como mucho 3 columnas, así que basta con probar todas las combinaciones.
    private func bestSplit(_ heights: [CGFloat], into count: Int) -> [Range<Int>] {
        let n = heights.count
        guard count > 1, n > 1 else { return [0..<n] }
        var best: [Range<Int>] = [0..<n]
        var bestHeight = columnHeight(heights, 0..<n)
        func consider(_ cuts: [Int]) {
            let bounds = [0] + cuts + [n]
            let ranges = zip(bounds, bounds.dropFirst()).map { $0..<$1 }
            let height = ranges.map { columnHeight(heights, $0) }.max() ?? 0
            if height < bestHeight { bestHeight = height; best = ranges }
        }
        if count == 2 {
            for a in 1..<n { consider([a]) }
        } else {
            // Con 3 columnas hay al menos 3 grupos (`count` nunca pasa del número de grupos).
            for a in 1..<(n - 1) { for b in (a + 1)..<n { consider([a, b]) } }
        }
        return best
    }
}

/// Collage seleccionado: cabecera con las acciones, el collage (encuadre por celda o
/// resultado) a la izquierda y los ajustes de tiempo, transición y pie en una columna.
struct CollageInspector: View {
    @Bindable var doc: SlideshowDocument
    let row: CollageRow
    @State private var showTemplates = false
    @State private var showResult = false

    private var itemIndex: Int? { doc.sequence.firstIndex { $0.id == row.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            // El collage con la proporción de su plantilla (más la línea de ayuda); los ajustes, el resto.
            InspectorSplit(previewWidth: { height in (height - 24) * row.template.aspectRatio }) {
                collageView
            } settings: {
                OptionGroup(title: "Tiempo") {
                    StackedSlider(title: "Mantener", value: Binding(get: { row.hold ?? doc.hold }, set: { doc.setHold($0, for: row.id) }),
                                  in: 0...30, step: 0.5, onReset: row.hold == nil ? nil : { doc.setHold(nil, for: row.id) }) {
                        Text("\(row.hold ?? doc.hold, specifier: "%.1f") s")
                    }
                    Text("Segundos con el collage ya completo, antes de pasar al siguiente.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                OptionGroup(title: "Transición") { TransitionOverrideRow(doc: doc, id: row.id.uuidString, stacked: true) }
                OptionGroup(title: "Pie") { CaptionOverrideRow(doc: doc, id: row.id.uuidString, stacked: true) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// «Editando · Collage · plantilla» y acciones: modo de vista, centrar, cambiar plantilla y quitar.
    private var header: some View {
        EditorHeader(doc: doc, kind: "Collage", name: row.template.name) {
            CollageViewModePicker(showResult: $showResult)
            if !showResult {
                Button { centerCells() } label: { Label("Centrar", systemImage: "scope") }
                    .help("Volver a centrar todas las fotos en su celda")
                Button { showTemplates = true } label: { Label("Cambiar", systemImage: "rectangle.3.group") }
                    .help("Cambiar la plantilla por otra con el mismo número de fotos")
                    .popover(isPresented: $showTemplates, arrowEdge: .bottom) { templatePicker }
                // Con «Mantener las proporciones», este collage puede llenar el 100 % (solo rejillas).
                if doc.fitGap != nil, let i = doc.sequence.firstIndex(where: { $0.id == row.id }),
                   let template = doc.sequence[i].template, CollagePrintFit.canFit(template) {
                    Toggle(isOn: Binding(get: { doc.sequence[i].stretch }, set: { doc.sequence[i].stretch = $0 })) {
                        Label("Estirar", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .toggleStyle(.button)
                    .help("Llena todo el collage aunque alguna foto se recorte más de la cuenta")
                }
            }
            Button(role: .destructive) { doc.removeCollage(row.id) } label: { Label("Quitar", systemImage: "trash") }
                .help("Quitar este collage del vídeo")
        }
    }

    /// El collage a todo el espacio que quede: resultado final o encuadre arrastrable por celda.
    @ViewBuilder
    private var collageView: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showResult {
                // Con las opciones de collage del vídeo, que son las que se usan al generar.
                CollageResultView(row: row, options: doc.collageOptions.collage)
            } else {
                TemplateView(template: row.template, files: row.files, focusPoints: row.focusPoints, gap: 3) { cell, point in
                    guard let i = itemIndex, doc.sequence[i].focusPoints.indices.contains(cell) else { return }
                    doc.sequence[i].focusPoints[cell] = point
                    doc.sequence[i].manualCells.insert(cell)
                }
                Text("Arrastra cada foto para encuadrarla en su celda.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Plantillas con el mismo número de fotos; al elegir una se aplica y se cierra el popover.
    private var templatePicker: some View {
        TemplatePicker(templates: CollageTemplates.filter(photos: row.template.photos, includeOverlap: true), selected: [row.template.id]) { template in
            guard let i = itemIndex else { return }
            doc.sequence[i].templateID = template.id
            doc.sequence[i].focusPoints = Array(repeating: nil, count: template.photos)
            doc.sequence[i].manualCells = []
            showTemplates = false
        }
        .frame(width: 360, height: 440)
        .padding(10)
    }

    private func centerCells() {
        guard let i = itemIndex else { return }
        doc.sequence[i].focusPoints = Array(repeating: nil, count: row.template.photos)
        doc.sequence[i].manualCells = []
    }
}
