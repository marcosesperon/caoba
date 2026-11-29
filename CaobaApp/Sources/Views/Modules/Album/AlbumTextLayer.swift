import SwiftUI
import AppKit
import CaobaCore

/// Un texto dibujado con Core Text (el mismo dibujo que al exportar), del tamaño de su caja.
/// `scale` son puntos de pantalla por mm.
struct AlbumTextView: View {
    let text: AlbumText
    let scale: Double
    let session: RenameSession?

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                // El lienzo de SwiftUI tiene el origen arriba; Core Text dibuja con el origen abajo.
                cg.translateBy(x: 0, y: size.height)
                cg.scaleBy(x: 1, y: -1)
                AlbumTextRenderer.draw(text, in: cg, rect: CGRect(origin: .zero, size: size), scale: scale, session: session)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Los textos del pliego en grande: se eligen con clic, se mueven y se estiran (con imán), y con
/// doble clic se escribe encima. Su menú: editar, al frente, al fondo, duplicar y borrar.
struct AlbumTextLayer: View {
    @Environment(AppState.self) private var appState
    let geometry: SpreadGeometry
    let spreadIndex: Int
    let spread: AlbumSpread
    let spec: AlbumSpec
    /// Se puede tocar (no mientras se encuadra una foto).
    let interactive: Bool

    /// Lo que se está arrastrando: qué texto, cómo era y con qué tirador (sin tirador, moverlo).
    @State private var drag: (id: UUID, original: CGRect, handle: AlbumFreeHandle?)?
    @State private var draft: [UUID: CGRect] = [:]
    @State private var snap = AlbumFreeSnap()
    /// Lo que se escribe mientras se edita (se guarda al terminar).
    @State private var editingValue = ""
    @FocusState private var editorFocused: Bool

    private var album: AlbumWorkspace { appState.album }
    /// Puntos de pantalla por mm.
    private var scale: Double { geometry.scale }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(spread.texts) { text in
                box(text)
            }
            if drag != nil { snapLines }
        }
        .onChange(of: album.editingText) { startEditing() }
        .onAppear { startEditing() }
    }

    // MARK: - Una caja

    private func box(_ text: AlbumText) -> some View {
        let rect = geometry.rect(draft[text.id] ?? text.rect)
        let selected = album.selectedText == text.id
        let editing = album.editingText == text.id
        return ZStack(alignment: .topLeading) {
            if editing {
                editor(text, size: rect.size)
            } else {
                AlbumTextView(text: text, scale: scale, session: album.photoSession)
                    .frame(width: rect.width, height: rect.height)
                    .contentShape(Rectangle())
                    .overlay {
                        // El contorno: punteado al pasar el ratón, del color de la app si está elegido.
                        Rectangle().strokeBorder(selected ? Color.accentColor : Color.gray.opacity(0.6),
                                                 style: StrokeStyle(lineWidth: selected ? 1.5 : 1, dash: selected ? [] : [3, 3]))
                            .opacity(selected || interactive ? 1 : 0)
                    }
                    .onTapGesture(count: 2) { album.selectedText = text.id; album.editingText = text.id }
                    .onTapGesture { album.selectedText = text.id; album.selectedCell = nil }
                    .gesture(dragGesture(text, handle: nil))
                    .contextMenu { menu(text) }
                    .help("Arrastra para moverlo · tiradores para estirarlo (⌘: sin imán) · doble clic para escribir")
            }
            if selected && !editing && interactive {
                // La barra del texto, encima de la caja (o debajo, si arriba no cabe).
                AlbumTextToolbar(text: text, pieceIndex: spreadIndex)
                    .position(x: rect.width / 2, y: rect.minY > 44 ? -24 : rect.height + 24)
                ForEach(AlbumFreeHandle.allCases, id: \.self) { handle in
                    Rectangle().fill(Color.white)
                        .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 1.5))
                        .frame(width: 8, height: 8)
                        .contentShape(Rectangle().inset(by: -4))
                        .offset(x: handle.anchor.x * rect.width - 4, y: handle.anchor.y * rect.height - 4)
                        .gesture(dragGesture(text, handle: handle))
                }
            }
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .offset(x: rect.minX, y: rect.minY)
        .allowsHitTesting(interactive)
    }

    /// Escribir encima: un campo con la letra del texto (a la escala del pliego) y fondo claro.
    private func editor(_ text: AlbumText, size: CGSize) -> some View {
        let pointSize = text.style.sizePt * AlbumText.mmPerPoint * scale
        let font = AlbumTextRenderer.font(text.style, pointSize: max(pointSize, 6)) as NSFont
        let alignment: TextAlignment = text.style.alignment == .left ? .leading : (text.style.alignment == .right ? .trailing : .center)
        return TextField("", text: $editingValue, axis: .vertical)
            .textFieldStyle(.plain)
            .font(Font(font))
            .foregroundStyle(Color(cgColor: text.style.color.cgColor))
            .multilineTextAlignment(alignment)
            .focused($editorFocused)
            .padding(2)
            .frame(width: size.width, height: size.height)
            .background(Color.white.opacity(0.75))
            .overlay(Rectangle().strokeBorder(Color.accentColor, lineWidth: 1.5))
            .onExitCommand { finishEditing() }
            .onChange(of: editorFocused) { if !editorFocused { finishEditing() } }
    }

    private func startEditing() {
        guard let id = album.editingText, let text = spread.texts.first(where: { $0.id == id }) else { return }
        editingValue = text.text
        Task { @MainActor in editorFocused = true }
    }

    /// Termina de escribir y guarda (un texto vacío se borra).
    private func finishEditing() {
        guard let id = album.editingText else { return }
        album.editingText = nil
        let value = editingValue
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            album.removeText(id, inPiece: spreadIndex)
        } else {
            album.updateText(id, inPiece: spreadIndex, action: L("Escribir texto")) { $0.text = value }
        }
    }

    // MARK: - Mover y estirar

    private func dragGesture(_ text: AlbumText, handle: AlbumFreeHandle?) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(SpreadEditorCanvas.freeSpace))
            .onChanged { value in
                guard !album.isRelayouting else { return }
                if drag == nil {
                    drag = (text.id, text.rect, handle)
                    album.selectedText = text.id
                }
                guard let current = drag else { return }
                let threshold = NSEvent.modifierFlags.contains(.command) ? 0 : geometry.mm(SpreadEditorCanvas.freeSnapPoints)
                let lines = threshold > 0 ? spread.textSnapLines(excluding: text.id, spec: spec) : (x: [Double](), y: [Double]())
                let result: (rect: CGRect, snap: AlbumFreeSnap)
                if let handle = current.handle {
                    result = AlbumSpreadLayout.resizing(current.original, handle: handle, to: geometry.millimetres(value.location),
                                                        keepAspect: false, lines: lines, threshold: threshold)
                } else {
                    let moved = current.original.offsetBy(dx: geometry.mm(value.translation.width), dy: geometry.mm(value.translation.height))
                    result = threshold > 0 ? AlbumSpreadLayout.snapping(moved, lines: lines, threshold: threshold) : (moved, AlbumFreeSnap())
                }
                snap = result.snap
                draft[text.id] = result.rect
            }
            .onEnded { _ in
                defer { drag = nil; snap = AlbumFreeSnap(); draft = [:] }
                guard let current = drag, let rect = draft[current.id] else { return }
                album.updateText(current.id, inPiece: spreadIndex, action: current.handle == nil ? L("Mover texto") : L("Estirar texto")) {
                    $0.rect = rect
                }
            }
    }

    /// Las líneas donde se ha imantado, de lado a lado del pliego con su sangrado.
    private var snapLines: some View {
        let bleed = geometry.bleedRect
        return ZStack(alignment: .topLeading) {
            if let x = snap.x {
                Rectangle().fill(Color.accentColor).frame(width: 1, height: bleed.height).offset(x: geometry.x(x), y: bleed.minY)
            }
            if let y = snap.y {
                Rectangle().fill(Color.accentColor).frame(width: bleed.width, height: 1).offset(x: bleed.minX, y: geometry.y(y))
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Menú

    @ViewBuilder
    private func menu(_ text: AlbumText) -> some View {
        Button("Editar texto") { album.selectedText = text.id; album.editingText = text.id }
        Divider()
        Button("Traer al frente") { album.reorderText(text.id, inPiece: spreadIndex, toFront: true) }
        Button("Enviar al fondo") { album.reorderText(text.id, inPiece: spreadIndex, toFront: false) }
        Divider()
        Button("Duplicar texto") { album.duplicateText(text.id, inPiece: spreadIndex) }
        Button("Borrar texto", role: .destructive) { album.removeText(text.id, inPiece: spreadIndex) }
    }
}

// MARK: - Barra del texto

/// La barra del texto elegido: tipo de letra (con buscador), tamaño, color, alineación, negrita y
/// cursiva, interlineado, giro, {sesion} / {fecha_sesion} y estilos guardados. Cada cambio se
/// puede deshacer.
struct AlbumTextToolbar: View {
    @Environment(AppState.self) private var appState
    let text: AlbumText
    let pieceIndex: Int

    @State private var showFonts = false
    @State private var styleName: String?
    @State private var styles = AlbumTemplateStore.shared

    private var album: AlbumWorkspace { appState.album }

    /// Cambia el texto (estilo, giro…) como un retoque que se deshace.
    private func change(_ action: String, _ edit: @escaping (inout AlbumText) -> Void) {
        album.updateText(text.id, inPiece: pieceIndex, action: action, edit)
    }

    var body: some View {
        let style = text.style
        HStack(spacing: 8) {
            // Tipo de letra.
            Button { showFonts = true } label: {
                Text(verbatim: style.fontFamily).font(.custom(style.fontFamily, size: 12)).lineLimit(1).frame(maxWidth: 140)
            }
            .caobaTip(pillTip("Tipo de letra", "Cualquier fuente instalada en el Mac, con buscador"))
            .popover(isPresented: $showFonts, arrowEdge: .top) {
                AlbumFontPicker(selected: style.fontFamily) { family in
                    change(L("Tipo de letra")) { $0.style.fontFamily = family }
                    showFonts = false
                }
            }
            AlbumPillDivider()
            // Tamaño en puntos de imprenta.
            HStack(spacing: 2) {
                Button { change(L("Tamaño del texto")) { $0.style.sizePt = max(4, $0.style.sizePt - 1) } } label: { Image(systemName: "textformat.size.smaller") }
                Text(verbatim: "\(Int(style.sizePt.rounded())) pt").font(.caption).monospacedDigit()
                    .fixedWidth(like: Text(verbatim: "200 pt").font(.caption).monospacedDigit())
                Button { change(L("Tamaño del texto")) { $0.style.sizePt = min(400, $0.style.sizePt + 1) } } label: { Image(systemName: "textformat.size.larger") }
            }
            .caobaTip(pillTip("Tamaño", "En puntos de imprenta: lo que medirá impreso (72 pt son 2,54 cm)"))
            AlbumPillDivider()
            // Color: negro, blanco o cualquiera.
            HStack(spacing: 4) {
                ForEach([AlbumColor.black, .white], id: \.self) { color in
                    Button { change(L("Color del texto")) { $0.style.color = color } } label: {
                        Circle().fill(Color(cgColor: color.cgColor)).frame(width: 14, height: 14)
                            .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1))
                    }
                }
                ColorPicker("", selection: Binding(get: { Color(cgColor: style.color.cgColor) }, set: { value in
                    guard let srgb = NSColor(value).usingColorSpace(.sRGB) else { return }
                    let color = AlbumColor(red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent, alpha: srgb.alphaComponent)
                    change(L("Color del texto")) { $0.style.color = color }
                }), supportsOpacity: false)
                .labelsHidden()
                .controlSize(.mini)
                .fixedSize()
            }
            .caobaTip(pillTip("Color", "Negro, blanco u otro con el selector de macOS"))
            AlbumPillDivider()
            // Alineación.
            ForEach(AlbumTextStyle.Alignment.allCases, id: \.self) { alignment in
                Button { change(L("Alineación del texto")) { $0.style.alignment = alignment } } label: {
                    Image(systemName: alignment == .left ? "text.alignleft" : (alignment == .center ? "text.aligncenter" : "text.alignright"))
                        .opacity(style.alignment == alignment ? 1 : 0.45)
                }
            }
            // Negrita, cursiva e interlineado.
            Button { change(L("Negrita")) { $0.style.bold.toggle() } } label: { Image(systemName: "bold").opacity(style.bold ? 1 : 0.45) }
                .caobaTip(pillTip("Negrita", "Si la fuente la tiene"))
            Button { change(L("Cursiva")) { $0.style.italic.toggle() } } label: { Image(systemName: "italic").opacity(style.italic ? 1 : 0.45) }
                .caobaTip(pillTip("Cursiva", "Si la fuente la tiene"))
            Menu {
                ForEach([0.8, 1.0, 1.2, 1.5, 2.0], id: \.self) { value in
                    Button { change(L("Interlineado")) { $0.style.lineSpacing = value } } label: {
                        Label(value.formatted(.number.precision(.fractionLength(1))), systemImage: style.lineSpacing == value ? "checkmark" : "")
                    }
                }
            } label: { pillMenuLabel("text.line.first.and.arrowtriangle.forward") }
                .pillMenu()
                .caobaTip(pillTip("Interlineado", "Separación entre las líneas, en veces la normal"))
            AlbumPillDivider()
            // Giro.
            Menu {
                Button { change(L("Girar texto")) { $0.rotation = .none } } label: { Label("Horizontal", systemImage: "textformat") }
                Button { change(L("Girar texto")) { $0.rotation = .up } } label: { Label("Vertical, de abajo arriba", systemImage: "arrow.up") }
                Button { change(L("Girar texto")) { $0.rotation = .down } } label: { Label("Vertical, de arriba abajo", systemImage: "arrow.down") }
            } label: { pillMenuLabel("rotate.left") }
                .pillMenu()
                .caobaTip(pillTip("Girar", "Horizontal, o vertical como en los lomos de los libros"))
            // Datos de la sesión.
            Menu {
                Button("Nombre de la sesión: {sesion}") { change(L("Escribir texto")) { $0.text += "{sesion}" } }
                Button("Fecha de la sesión: {fecha_sesion}") { change(L("Escribir texto")) { $0.text += "{fecha_sesion}" } }
            } label: { pillMenuLabel("curlybraces") }
                .pillMenu()
                .caobaTip(pillTip("Datos de la sesión", "Añade {sesion} o {fecha_sesion}: se cambian por el nombre y la fecha de la sesión"))
            // Estilos guardados.
            Menu {
                ForEach(styles.textStyles) { saved in
                    Button(saved.name) { change(L("Aplicar estilo")) { $0.style = saved.style } }
                }
                if !styles.textStyles.isEmpty { Divider() }
                Button("Guardar este estilo…") { styleName = "" }
            } label: { pillMenuLabel("paintpalette") }
                .pillMenu()
                .caobaTip(pillTip("Estilos", "Aplica un estilo guardado o guarda este (fuente, tamaño, color…) para otros textos y álbumes"))
        }
        .albumPillStyle()
        .fixedSize()
        .alert("Guardar este estilo", isPresented: Binding(get: { styleName != nil }, set: { if !$0 { styleName = nil } })) {
            TextField("Nombre", text: Binding(get: { styleName ?? "" }, set: { styleName = $0 }))
            Button("Guardar") { styles.addTextStyle(named: styleName ?? "", style: text.style); styleName = nil }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Fuente, tamaño, color, alineación, negrita, cursiva e interlineado, para usarlo en otros textos y álbumes.")
        }
    }

    private func pillMenuLabel(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(minWidth: 22, minHeight: 22)
            .contentShape(Rectangle())
    }
}

private extension View {
    /// Un menú con el aspecto de los botones de la pastilla.
    func pillMenu() -> some View {
        self.menuIndicator(.hidden).menuStyle(.button).buttonStyle(AlbumPillButtonStyle()).fixedSize()
    }
}

/// Las fuentes del Mac, con buscador; cada una escrita con su propia letra.
struct AlbumFontPicker: View {
    let selected: String
    let onPick: (String) -> Void
    @State private var search = ""

    private static let families = NSFontManager.shared.availableFontFamilies.sorted { $0.localizedStandardCompare($1) == .orderedAscending }

    var body: some View {
        let shown = search.isEmpty ? Self.families : Self.families.filter { $0.localizedCaseInsensitiveContains(search) }
        VStack(alignment: .leading, spacing: 8) {
            TextField("Buscar fuente", text: $search)
                .textFieldStyle(.roundedBorder)
            List(shown, id: \.self) { family in
                Button { onPick(family) } label: {
                    HStack {
                        Text(verbatim: family).font(.custom(family, size: 15))
                        Spacer()
                        if family == selected { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(height: 320)
        }
        .padding(12)
        .frame(width: 300)
    }
}
