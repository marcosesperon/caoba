import SwiftUI
import AppKit
import CaobaCore

/// El pliego grande, para retocarlo a mano:
/// - las guías entre casillas se arrastran (con imán y la medida de las dos casillas en mm);
/// - clic elige una casilla y doble clic entra en el encuadre (arrastrar mueve la foto, la
///   rueda o el pellizco la amplían; Intro o clic fuera guardan y Esc sale sin guardar);
/// - las fotos se arrastran de una casilla a otra, o desde la tira o la carpeta.
/// Cada retoque pone el candado del pliego (lo hace `AlbumWorkspace.setLayout`).
struct SpreadEditorCanvas: View {
    @Environment(AppState.self) private var appState
    let spreadIndex: Int
    let spread: AlbumSpread
    let document: AlbumDocument
    /// Medidas de esta pieza (la portada tiene las suyas).
    let spec: AlbumSpec
    /// En un pliego de una página, la que va pegada a la tapa (no admite fotos).
    var glued: AlbumPageSide? = nil
    @Binding var selectedCell: UUID?
    @Binding var croppingCell: UUID?

    /// Lo que se ve mientras se arrastra algo (guía o encuadre), antes de guardarlo.
    @State private var draft: AlbumSpreadLayout?
    /// Guía que se está arrastrando y el pliego tal como estaba al empezar.
    @State private var activeGuide: AlbumGuide?
    @State private var dragBase: AlbumSpreadLayout?
    @State private var dragInfo: AlbumGuideMove?
    @State private var dragSnapped = false
    @State private var hoveredGuide: String?
    /// Casilla bajo el ratón: enseña la forma de su foto (`AlbumPhotoShapeBadge`).
    @State private var hoveredCell: UUID?
    /// Foto soltada sobre una casilla ocupada, a la espera de elegir qué hacer.
    @State private var pendingDrop: PendingDrop?
    /// Se está arrastrando una foto por encima de una zona libre del pliego.
    @State private var isTargeted = false
    /// Dónde está el pliego en la ventana y sus casillas (en puntos de la vista), para elegir la
    /// casilla del clic derecho.
    @State private var canvasFrame: CGRect = .zero
    @State private var cellFrames: [(id: UUID, rect: CGRect)] = []
    @State private var rightClickMonitor: Any?
    /// Atajos de teclado de composición (+ −, [ ], R, A, T).
    @State private var keyMonitor: Any?
    /// Dónde se hizo el último clic derecho (puntos del lienzo), para «Añadir texto aquí».
    @State private var lastRightClick: CGPoint?
    /// Pliego libre: marco que se mueve o se estira, cómo era al empezar y dónde se ha imantado.
    @State var freeDrag: FreeDrag?
    @State var freeSnap = AlbumFreeSnap()
    /// Zona de corte (rayado del sangrado y líneas del margen de seguridad) a la vista.
    @AppStorage(SpreadEditorCanvas.cutZoneKey) private var showCutZone = true
    /// Reglas en cm arriba y a la izquierda (se enseñan u ocultan desde la fila del pliego).
    @AppStorage(SpreadRulers.preferenceKey) private var showRulers = true

    private var album: AlbumWorkspace { appState.album }
    private var isCover: Bool { spreadIndex == AlbumExport.coverIndex }
    private var layout: AlbumSpreadLayout { draft ?? spread.layout }

    struct PendingDrop: Identifiable {
        let photo: String
        let cell: UUID
        let fromAlbum: Bool
        var id: String { photo + cell.uuidString }
    }

    var body: some View {
        // Con reglas, el pliego deja sitio arriba y a la izquierda para ellas; las reglas calculan
        // la misma geometría con el mismo tamaño, así que sus marcas caen justo sobre el pliego.
        let band = showRulers ? SpreadRulers.thickness : 0
        ZStack(alignment: .topLeading) {
            canvas
                .padding(.leading, band)
                .padding(.top, band)
            if showRulers {
                SpreadRulers(spec: spec)
            }
        }
        // Los globos de ayuda de las pastillas y de la barra de la casilla (rojos y rápidos, como
        // los de la fila de abajo), por fuera del recorte del pliego.
        .caobaTipHost()
    }

    private var canvas: some View {
        GeometryReader { geo in
            let g = SpreadGeometry(spec: spec, size: geo.size)
            let frames = layout.drawRects(spec).map { (id: $0.cell.id, rect: g.rect($0.rect)) }
            ZStack(alignment: .topLeading) {
                SpreadBackground(geometry: g, showGuides: showCutZone)
                    .contentShape(Rectangle())
                    .onTapGesture { selectedCell = nil; album.selectedText = nil }
                    .contextMenu { addTextButton }
                    // Soltar en una zona libre del pliego: a la primera casilla vacía o una foto más
                    // (en un pliego libre, donde se suelta). Una foto de este mismo pliego soltada en
                    // la otra página pasa a esa página.
                    .dropDestination(for: String.self) { items, location in
                        guard let photo = Self.photo(from: items) else { return false }
                        if !layout.isFree, spread.photos.contains(photo) {
                            return album.movePhoto(photo, to: g.millimetres(location), inSpread: spreadIndex)
                        }
                        album.dropOnSpread(photo, index: spreadIndex, at: layout.isFree ? g.millimetres(location) : nil)
                        return true
                    } isTargeted: { isTargeted = $0 }
                if isTargeted {
                    RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: 3)
                        .frame(width: g.trim.width, height: g.trim.height)
                        .offset(x: g.trim.minX, y: g.trim.minY)
                        .allowsHitTesting(false)
                }
                // Lo que se dibuja (con «a sangre» llega hasta el sangrado), igual que al exportar.
                // Sin la zona de corte a la vista, se ve recortado a la línea de corte: como quedará.
                Group {
                    if layout.isFree {
                        // Pliego libre: las fotos recortadas al sangrado (lo de fuera no se imprime).
                        freeImages(g)
                    } else {
                        ForEach(layout.drawRects(spec), id: \.cell.id) { entry in
                            cellView(entry.cell, rect: g.rect(entry.rect), ppi: ppi(of: entry.cell, rect: entry.rect),
                                     faceRisk: AlbumExport.faceRisk(cell: entry.cell, rect: entry.rect, spec: spec, info: document.info))
                        }
                    }
                }
                .mask(alignment: .topLeading) {
                    let visible = showCutZone ? CGRect(origin: .zero, size: geo.size) : g.trim
                    Rectangle()
                        .frame(width: visible.width, height: visible.height)
                        .offset(x: visible.minX, y: visible.minY)
                }
                if showCutZone { SpreadGuidesOverlay(geometry: g) }
                SpineLine(geometry: g)
                if let glued { GluedPageOverlay(geometry: g, side: glued) }
                // En la portada no se mueven guías ni el lomo: es una foto en la tapa.
                if croppingCell == nil && !isCover {
                    guidesLayer(g)
                }
                // Pliego libre: los marcos (con su contorno aunque se salgan) y sus tiradores.
                if layout.isFree && croppingCell == nil {
                    freeFrames(g)
                }
                // Los textos, encima de las fotos (se tocan salvo mientras se encuadra o se arrastra una guía).
                AlbumTextLayer(geometry: g, spreadIndex: spreadIndex, spread: spread, spec: spec,
                               interactive: croppingCell == nil && activeGuide == nil && freeDrag == nil)
                if let id = croppingCell, let entry = layout.drawRects(spec).first(where: { $0.cell.id == id }) {
                    AlbumCropOverlay(cell: entry.cell, rect: g.rect(entry.rect), canvas: geo.size,
                                     photoAspect: entry.cell.photo.flatMap { document.info[$0]?.aspect } ?? 1.5,
                                     focus: SpreadCanvas.focus(of: entry.cell, info: document.info),
                                     folder: appState.sourceFolder,
                                     onChange: { focus, zoom in
                                         draft = layout.updatingCell(id) { $0.focus = focus; $0.zoom = zoom }
                                     },
                                     onFinish: finishCrop,
                                     onCancel: cancelCrop)
                }
                if let info = dragInfo, let guide = activeGuide {
                    measureLabel(info, guide: guide, geometry: g)
                }
                // Pliego sin casillas: cómo empezar a maquetarlo.
                if layout.cells.isEmpty && !isCover {
                    Group {
                        if layout.isFree { freeEmptyHint } else { emptyHint }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
                // Mientras no se arrastra ni se encuadra nada: la barra de la casilla elegida (lo de
                // las páginas y el pliego está en la fila de debajo).
                if !isCover && croppingCell == nil && activeGuide == nil && freeDrag == nil {
                    if !layout.isFree, let id = selectedCell, let frame = frames.first(where: { $0.id == id }) {
                        AlbumCellToolbar(cell: id, rect: frame.rect, canvasHeight: geo.size.height, spreadIndex: spreadIndex, layout: layout, spec: spec) {
                            croppingCell = id
                        }
                    }
                }
            }
            // La foto entera del encuadre no se sale del sitio del pliego.
            .clipped()
            .onAppear { canvasFrame = geo.frame(in: .global); album.canvasFrame = canvasFrame; cellFrames = frames }
            .onChange(of: geo.frame(in: .global)) { canvasFrame = geo.frame(in: .global); album.canvasFrame = canvasFrame }
            .onChange(of: frames.map(\.rect)) { cellFrames = frames }
            .coordinateSpace(name: Self.freeSpace)
        }
        .onAppear {
            installRightClickMonitor()
            installKeyMonitor()
        }
        .onDisappear(perform: removeRightClickMonitor)
        .confirmationDialog(Text("¿Qué hacemos con la foto que había?"), isPresented: Binding(get: { pendingDrop != nil }, set: { if !$0 { pendingDrop = nil } }),
                            presenting: pendingDrop) { drop in
            if drop.fromAlbum {
                Button("Intercambiarlas") { album.drop(drop.photo, onCell: drop.cell, inSpread: spreadIndex, action: .swap) }
            }
            Button("Sustituirla y que corra a los siguientes") { album.drop(drop.photo, onCell: drop.cell, inSpread: spreadIndex, action: .replaceAndFlow) }
            Button("Sustituirla y sacarla del álbum") { album.drop(drop.photo, onCell: drop.cell, inSpread: spreadIndex, action: .replaceAndRemove) }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Intercambiar no mueve nada más. Sustituir rehace los pliegos siguientes sin candado.")
        }
        .onChange(of: spread.id) { draft = nil; croppingCell = nil; selectedCell = nil; album.selectedText = nil; album.editingText = nil }
        .onChange(of: spread.layout) { if activeGuide == nil && croppingCell == nil { draft = nil } }
    }

    // MARK: - Casillas

    /// Ppp efectivos de la foto de una casilla (con su tamaño real, de la lista de la carpeta).
    private func ppi(of cell: AlbumCell, rect: CGRect) -> Double? {
        guard let photo = cell.photo, let size = appState.album.pixelSizes[photo] else { return nil }
        return AlbumExport.effectivePPI(pixels: size, cell: cell, rect: rect, focus: SpreadCanvas.focus(of: cell, info: document.info))
    }

    private func cellView(_ cell: AlbumCell, rect: CGRect, ppi: Double?, faceRisk: AlbumExport.FaceRisk?) -> some View {
        let selected = selectedCell == cell.id
        let level = ppi.map(AlbumExport.level(for:)) ?? .ok
        return AlbumCellImage(url: cell.photo.flatMap { appState.album.url(of: $0) },
                              focus: SpreadCanvas.focus(of: cell, info: document.info), zoom: cell.scale,
                              size: rect.size)
            .frame(width: rect.width, height: rect.height)
            .overlay {
                Rectangle().stroke(Color.accentColor, lineWidth: selected ? 3 : 0)
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 4) {
                    // El fichero no está (disco desconectado, fichero movido…).
                    if let photo = cell.photo, appState.album.missingPhotos.contains(photo) {
                        Label("No se encuentra", systemImage: "questionmark.folder.fill")
                            .albumCellBadge(.red)
                            .help(L("No se encuentra el fichero: \(photo)"))
                    }
                    // Se amplía demasiado para imprimirla a este tamaño.
                    if level != .ok, let ppi {
                        Label("\(Int(ppi.rounded())) ppp", systemImage: "exclamationmark.triangle.fill")
                            .albumCellBadge(level == .veryLow ? Color.red : Color.orange)
                            .help(level == .veryLow ? LocalizedStringKey("Por debajo de 150 ppp: se verá blanda al imprimirla a este tamaño")
                                                    : LocalizedStringKey("Por debajo de 200 ppp: puede verse algo blanda impresa a este tamaño"))
                    }
                    // Una cara cerca del corte o en el pliegue.
                    if let faceRisk {
                        Label(faceRisk == .cut ? LocalizedStringKey("Cara en el corte") : LocalizedStringKey("Cara en el lomo"),
                              systemImage: "person.crop.circle.badge.exclamationmark")
                            .albumCellBadge(.orange)
                            .help(faceRisk == .cut
                                  ? LocalizedStringKey("Hay una cara a menos del margen de seguridad del borde: al cortar el álbum puede quedar cortada. Encuádrala hacia dentro.")
                                  : LocalizedStringKey("Hay una cara en la franja del lomo: se perderá en el pliegue. Encuádrala o mueve la foto."))
                    }
                }
                .padding(4)
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 4) {
                    shapeBadge(for: cell)
                    if cell.locked {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .padding(4)
                            .background(.ultraThinMaterial, in: Circle())
                            .help("Foto fijada en esta casilla")
                    }
                }
                .padding(4)
            }
            .onHover { inside in hoveredCell = inside ? cell.id : (hoveredCell == cell.id ? nil : hoveredCell) }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                guard cell.photo != nil, !album.isRelayouting else { return }
                selectedCell = cell.id
                croppingCell = cell.id
            }
            .onTapGesture { select(cell.id) }
            .draggable("album:" + (cell.photo ?? "")) {
                AlbumCellImage(url: cell.photo.flatMap { appState.album.url(of: $0) },
                               focus: SpreadCanvas.focus(of: cell, info: document.info), size: CGSize(width: 90, height: 90 * rect.height / max(rect.width, 1)))
                    .frame(width: 90, height: 90 * rect.height / max(rect.width, 1))
            }
            .dropDestination(for: String.self) { items, _ in
                handleDrop(items, on: cell)
            }
            .contextMenu {
                // Como las celdas de una tabla: dividir, fusionar con una vecina o quitar.
                if !isCover {
                    AlbumCellMenuItems(cell: cell.id, spreadIndex: spreadIndex)
                    Divider()
                }
                if cell.photo != nil {
                    if !isCover {
                        Button(cell.locked ? LocalizedStringKey("Soltar la foto de esta casilla") : LocalizedStringKey("Fijar la foto en esta casilla")) {
                            album.togglePhotoLock(cell: cell.id, inSpread: spreadIndex)
                        }
                    }
                    Button("Encuadrar…") { selectedCell = cell.id; croppingCell = cell.id }
                    addTextButton
                    // A sangre ya va todo el pliego: la opción por casilla solo tiene sentido con margen.
                    if !spec.fullBleed && spread.layout.touchesMargin(cell.id, spec: spec) {
                        Toggle("A sangre", isOn: Binding(get: { cell.bleed }, set: { value in
                            album.setLayout(spread.layout.updatingCell(cell.id) { $0.bleed = value }, forSpread: spreadIndex, action: L("A sangre"))
                        }))
                    }
                    Button("Encuadre automático") {
                        album.setLayout(spread.layout.updatingCell(cell.id) { $0.focus = nil; $0.zoom = nil }, forSpread: spreadIndex, action: L("Encuadre automático"))
                    }
                    Divider()
                    if isCover {
                        Button("Quitar de la portada") { album.setCoverPhoto(nil, inCell: cell.id) }
                    } else {
                        Button("Quitar del álbum") { if let photo = cell.photo { album.toggle(photo) } }
                    }
                }
            }
            .offset(x: rect.minX, y: rect.minY)
    }

    /// Un pliego vacío: se elige cuántas casillas tendrá (con el número de fotos o aquí mismo, si
    /// ya pedía un número) o se le sueltan fotos.
    private var emptyHint: some View {
        VStack(spacing: 8) {
            Text("Pliego vacío").font(.headline)
            Text("Elige con el número de fotos cuántas casillas tendrá para maquetarlo, o suelta aquí fotos de la tira.")
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            HStack {
                if let wanted = spread.manualCount {
                    Button(L("Crear \(wanted) casillas")) { album.setPhotoCount(wanted, forSpread: spreadIndex) }
                        .buttonStyle(.borderedProminent)
                }
                // Sin rejilla desde el principio: cada foto que entre se queda suelta donde se suelte.
                Button { album.makeFree(spreadIndex) } label: { Label("Pliego libre", systemImage: "rectangle.on.rectangle.angled") }
                    .help("Sin rejilla: cada foto que sueltes se queda donde la sueltes y se mueve y se estira a mano.")
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    /// Un pliego libre todavía sin fotos.
    private var freeEmptyHint: some View {
        VStack(spacing: 6) {
            Label("Pliego libre", systemImage: "rectangle.on.rectangle.angled").font(.headline)
            Text("Suelta aquí fotos de la tira o de la carpeta: cada una se queda donde la sueltes y luego se mueve y se estira a mano.")
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .allowsHitTesting(false)
    }

    /// Nombre de la foto de lo que se suelta («album:<foto>», «folder:<foto>» o «list:<foto>»).
    static func photo(from items: [String]) -> String? {
        // Solo fotos («album:», «folder:» o «list:»): un pliego arrastrado («spread:») no es una foto.
        guard let item = items.first, item.hasPrefix("album:") || item.hasPrefix("folder:") || item.hasPrefix("list:") else { return nil }
        let photo = String(item.drop(while: { $0 != ":" }).dropFirst())
        return photo.isEmpty ? nil : photo
    }

    /// La forma de la foto original de una casilla, solo con el ratón encima o elegida (y nunca en
    /// la portada ni mientras se encuadra o se arrastra una guía).
    @ViewBuilder
    private func shapeBadge(for cell: AlbumCell) -> some View {
        if !isCover, croppingCell == nil, activeGuide == nil,
           hoveredCell == cell.id || selectedCell == cell.id,
           let photo = cell.photo, let aspect = album.photoAspect(photo) {
            AlbumPhotoShapeBadge(aspect: aspect)
        }
    }

    /// Lo que llega al soltar: «album:<foto>» (de la tira o de otra casilla) o «folder:<foto>».
    private func handleDrop(_ items: [String], on cell: AlbumCell) -> Bool {
        guard let item = items.first, !album.isRelayouting else { return false }
        let fromAlbum = item.hasPrefix("album:")
        // De la lista de fotos del álbum: sobre una casilla ocupada no se pregunta (ver abajo).
        let fromList = item.hasPrefix("list:")
        let photo = String(item.drop(while: { $0 != ":" }).dropFirst())
        guard !photo.isEmpty, photo != cell.photo, !cell.locked else { return false }
        // En la portada las fotos son libres: entra sin preguntar y no toca la tira.
        if isCover {
            album.setCoverPhoto(photo, inCell: cell.id)
            return true
        }
        let inAlbum = album.contains(photo)
        // ⌥ al soltar una foto del mismo pliego: se cambian sus columnas (o filas) enteras.
        if NSEvent.modifierFlags.contains(.option), fromAlbum, !spread.layout.isFree,
           let source = spread.layout.cells.first(where: { $0.photo == photo }),
           album.swapBranches(source.id, cell.id, inSpread: spreadIndex) {
            return true
        }
        // Casilla vacía: entra sin preguntar. Del mismo pliego: se intercambian.
        if cell.photo == nil {
            album.drop(photo, onCell: cell.id, inSpread: spreadIndex, action: .replaceAndFlow)
        } else if fromList {
            // Si ya estaba en un pliego, se intercambian; si no, la de antes sale del álbum.
            album.drop(photo, onCell: cell.id, inSpread: spreadIndex, action: album.location(of: photo) != nil ? .swap : .replaceAndRemove)
        } else if inAlbum, album.location(of: photo)?.spread == spreadIndex {
            album.drop(photo, onCell: cell.id, inSpread: spreadIndex, action: .swap)
        } else {
            pendingDrop = PendingDrop(photo: photo, cell: cell.id, fromAlbum: fromAlbum && inAlbum)
        }
        return true
    }

    // MARK: - Clic derecho

    /// El clic derecho, además de abrir el menú de la casilla, la deja elegida (así el menú
    /// «Casilla» de la barra actúa sobre ella). SwiftUI no avisa al abrir un menú contextual, así
    /// que se mira dónde cae el clic.
    private func installRightClickMonitor() {
        rightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { event in
            // Solo en la ventana de este pliego (con varias ventanas, cada una tiene el suyo).
            guard let window = event.window, window === appState.window, let content = window.contentView else { return event }
            // De la ventana (origen abajo) a puntos de SwiftUI (origen arriba).
            let point = CGPoint(x: event.locationInWindow.x, y: content.bounds.height - event.locationInWindow.y)
            guard canvasFrame.contains(point) else { return event }
            let local = CGPoint(x: point.x - canvasFrame.minX, y: point.y - canvasFrame.minY)
            if let hit = cellFrames.first(where: { $0.rect.contains(local) }) { selectedCell = hit.id }
            lastRightClick = local
            return event
        }
    }

    /// «Añadir texto aquí»: una caja de texto donde se hizo el clic derecho.
    private var addTextButton: some View {
        Button("Añadir texto aquí") {
            let point = lastRightClick.map { SpreadGeometry(spec: spec, size: canvasFrame.size).millimetres($0) }
            album.addText(toPiece: spreadIndex, at: point)
        }
    }

    private func removeRightClickMonitor() {
        if let rightClickMonitor { NSEvent.removeMonitor(rightClickMonitor) }
        rightClickMonitor = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// Los atajos de composición: la tecla (por su carácter, así «[» vale aunque se escriba con ⌥)
    /// se pasa a la parte activa. Borrar quita el texto elegido, saca del álbum la foto de la casilla
    /// elegida o, si está vacía, quita la casilla. No cuentan con ⌘ o ⌃, mientras se escribe en un campo, con una
    /// hoja abierta, en la portada ni mientras se encuadra.
    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let window = event.window, window === appState.window, window.attachedSheet == nil,
                  !(window.firstResponder is NSText), croppingCell == nil,
                  event.modifierFlags.intersection([.command, .control]).isEmpty else { return event }
            // Con un texto elegido: Borrar lo quita y Esc lo suelta.
            if let text = album.selectedText, album.editingText == nil {
                if event.keyCode == 51 || event.keyCode == 117 {
                    album.removeText(text, inPiece: spreadIndex)
                    return nil
                }
                if event.keyCode == 53 {
                    album.selectedText = nil
                    return nil
                }
            }
            // Con una casilla elegida, Borrar: si tiene foto, la saca del álbum (como «Quitar del
            // álbum»); si está vacía, quita la casilla (como «Quitar casilla», si se puede).
            // (El pliego se mira en el modelo al pulsar: este monitor se instaló con el de entonces.)
            let index = album.selectedSpread
            if index != AlbumExport.coverIndex, !album.listFocused, event.keyCode == 51 || event.keyCode == 117, let cell = selectedCell {
                // Primero la foto (la casilla sigue elegida, ya vacía); otra vez Borrar, la casilla.
                if album.piece(index)?.layout.cells.first(where: { $0.id == cell })?.photo != nil {
                    album.removePhoto(inCell: cell, inSpread: index)
                    return nil
                }
                if album.canRemove(cell: cell, inSpread: index) {
                    album.cellAction(.remove, cell: cell, inSpread: index)
                    selectedCell = nil
                    return nil
                }
            }
            guard !isCover, let key = event.characters, let command = AlbumPillCommand(key: key) else { return event }
            album.pillCommand = command
            return nil
        }
    }

    /// Elegir una casilla pulsándola: el teclado pasa al pliego. Un campo de texto que tuviera el
    /// foco lo suelta (si no, Borrar no llegaba) y la lista de fotos también (si no, Borrar sacaba
    /// su foto en vez de actuar sobre la casilla).
    private func select(_ id: UUID) {
        selectedCell = id
        album.cellTapCount += 1
        album.listFocused = false
        if let window = appState.window, window.firstResponder is NSText { window.makeFirstResponder(nil) }
    }

    // MARK: - Encuadre

    private func finishCrop() {
        if let draft { album.setLayout(draft, forSpread: spreadIndex, action: L("Encuadrar")) }
        draft = nil
        croppingCell = nil
    }

    /// Esc: fuera del encuadre sin guardar (el borrador se tira y la foto queda como estaba).
    private func cancelCrop() {
        draft = nil
        croppingCell = nil
    }

    // MARK: - Guías

    @ViewBuilder
    private func guidesLayer(_ g: SpreadGeometry) -> some View {
        // Mientras se arrastra, las zonas sensibles son las del pliego de antes: así la guía no
        // desaparece debajo del ratón (el lomo, por ejemplo, deja de ser guía al juntar páginas).
        let base = dragBase ?? spread.layout
        ForEach(base.guides(spec, division: spread.division)) { guide in
            guideHandle(guide, base: base, geometry: g)
        }
    }

    private func guideHandle(_ guide: AlbumGuide, base: AlbumSpreadLayout, geometry g: SpreadGeometry) -> some View {
        let vertical = guide.axis == .columns
        let isActive = activeGuide?.kind == guide.kind
        let position = isActive ? (dragInfo?.position ?? guide.position) : guide.position
        let lineLength = (guide.span.upperBound - guide.span.lowerBound) * g.scale
        let highlighted = isActive || hoveredGuide == guide.id
        let color: Color = isActive && dragSnapped ? .green : .accentColor
        return ZStack {
            Rectangle().fill(highlighted ? color : .clear)
                .frame(width: vertical ? 2 : lineLength, height: vertical ? lineLength : 2)
        }
        .frame(width: vertical ? 10 : lineLength, height: vertical ? lineLength : 10)
        .contentShape(Rectangle())
        .onHover { inside in
            hoveredGuide = inside ? guide.id : (hoveredGuide == guide.id ? nil : hoveredGuide)
            if inside { (vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    guard !album.isRelayouting else { return }
                    if activeGuide == nil {
                        activeGuide = guide
                        dragBase = base
                    }
                    let delta = g.mm(vertical ? value.translation.width : value.translation.height)
                    let snapped = base.snapped(guide.position + delta, for: guide, spec: spec)
                    let move = base.moving(guide, to: snapped.position, spec: spec)
                    dragSnapped = snapped.snapped
                    dragInfo = move
                    draft = move.layout
                }
                .onEnded { _ in
                    if let draft { album.setLayout(draft, forSpread: spreadIndex, action: L("Mover una guía")) }
                    activeGuide = nil
                    dragBase = nil
                    dragInfo = nil
                    draft = nil
                }
        )
        .position(x: vertical ? g.x(position) : g.x((guide.span.lowerBound + guide.span.upperBound) / 2),
                  y: vertical ? g.y((guide.span.lowerBound + guide.span.upperBound) / 2) : g.y(position))
        .help(guide.kind == .spine ? LocalizedStringKey("Arrastra el lomo para que las fotos crucen de una página a otra") : LocalizedStringKey("Arrastra para cambiar el tamaño de las casillas"))
    }

    /// «142 mm | 136 mm» junto a la guía que se arrastra (en verde si se ha pegado a algo).
    private func measureLabel(_ info: AlbumGuideMove, guide: AlbumGuide, geometry g: SpreadGeometry) -> some View {
        let vertical = guide.axis == .columns
        let text = "\(Int(info.before.rounded())) mm  |  \(Int(info.after.rounded())) mm"
        return Text(text)
            .font(.caption.monospacedDigit().weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(dragSnapped ? Color.green : Color.accentColor, in: Capsule())
            .foregroundStyle(.white)
            .fixedSize()
            .position(x: vertical ? g.x(info.position) : g.x(guide.span.lowerBound) + 70,
                      y: vertical ? g.y(guide.span.lowerBound) + 14 : g.y(info.position) - 14)
            .allowsHitTesting(false)
    }
}

/// Encuadre de una casilla: la foto entera en tenue alrededor y la parte que entra, nítida.
/// Arrastrar mueve la foto; la rueda o el pellizco la amplían. Intro o clic fuera guardan; Esc sale
/// sin guardar.
struct AlbumCropOverlay: View {
    @Environment(AppState.self) private var appState
    let cell: AlbumCell
    let rect: CGRect
    let canvas: CGSize
    let photoAspect: Double
    let focus: CGPoint
    let folder: URL?
    let onChange: (CGPoint, Double) -> Void
    /// Acabar guardando (Intro o clic fuera).
    let onFinish: () -> Void
    /// Salir sin guardar (Esc): la foto vuelve como estaba.
    let onCancel: () -> Void

    @State private var image: CGImage?
    @State private var current: (focus: CGPoint, zoom: Double)?
    @State private var dragStart: CGPoint?
    @State private var zoomStart: Double?
    @State private var monitor: Any?

    private var state: (focus: CGPoint, zoom: Double) { current ?? (focus, cell.scale) }

    var body: some View {
        let region = AlbumAutoLayout.visibleRegion(photoAspect: photoAspect, cellAspect: rect.width / max(rect.height, 1),
                                                   focus: state.focus, zoom: state.zoom)
        // Dónde queda la foto entera si la parte visible ocupa justo la casilla.
        let fullFrame = CGRect(x: rect.minX - region.minX / region.width * rect.width,
                               y: rect.minY - region.minY / region.height * rect.height,
                               width: rect.width / region.width, height: rect.height / region.height)
        ZStack(alignment: .topLeading) {
            // Todo el lienzo recoge el clic de fuera para acabar.
            Color.black.opacity(0.25)
                .frame(width: canvas.width, height: canvas.height)
                .contentShape(Rectangle())
                .onTapGesture { onFinish() }
            if let image {
                Image(decorative: image, scale: 1).resizable()
                    .frame(width: fullFrame.width, height: fullFrame.height)
                    .opacity(0.35)
                    .offset(x: fullFrame.minX, y: fullFrame.minY)
                    .allowsHitTesting(false)
                Image(decorative: image, scale: 1).resizable()
                    .frame(width: fullFrame.width, height: fullFrame.height)
                    .offset(x: fullFrame.minX - rect.minX, y: fullFrame.minY - rect.minY)
                    .frame(width: rect.width, height: rect.height, alignment: .topLeading)
                    .clipped()
                    .offset(x: rect.minX, y: rect.minY)
                    .allowsHitTesting(false)
            }
            Rectangle()
                .stroke(Color.accentColor, lineWidth: 2)
                .frame(width: rect.width, height: rect.height)
                .contentShape(Rectangle())
                .offset(x: rect.minX, y: rect.minY)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let start = dragStart ?? state.focus
                            if dragStart == nil { dragStart = start }
                            // Arrastrar la foto a la derecha enseña lo que había a la izquierda.
                            let fx = start.x - value.translation.width / fullFrame.width
                            let fy = start.y - value.translation.height / fullFrame.height
                            update(focus: CGPoint(x: fx, y: fy), zoom: state.zoom)
                        }
                        .onEnded { _ in dragStart = nil }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let start = zoomStart ?? state.zoom
                            if zoomStart == nil { zoomStart = start }
                            update(focus: state.focus, zoom: start * value.magnification)
                        }
                        .onEnded { _ in zoomStart = nil }
                )
            Text("Arrastra para mover · rueda o pellizco para ampliar · Intro o clic fuera para guardar · Esc para cancelar")
                .font(.caption)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
                .fixedSize()
                .position(x: canvas.width / 2, y: canvas.height - 14)
                .allowsHitTesting(false)
        }
        .task(id: cell.photo) {
            guard let name = cell.photo, let folder else { return }
            let url = AlbumPhotoRef.url(name, base: folder)
            image = await appState.thumbnails.thumbnail(for: url, maxPixelSize: 1600)
        }
        .onAppear(perform: installMonitor)
        .onDisappear(perform: removeMonitor)
    }

    /// Guarda el encuadre sin salirse de la foto (el centro se ajusta para que la parte visible quepa).
    private func update(focus: CGPoint, zoom: Double) {
        let z = min(max(zoom, 1), AlbumCell.maxZoom)
        let region = AlbumAutoLayout.visibleRegion(photoAspect: photoAspect, cellAspect: rect.width / max(rect.height, 1), focus: focus, zoom: z)
        let clamped = CGPoint(x: region.midX, y: region.midY)
        current = (clamped, z)
        onChange(clamped, z)
    }

    /// Mientras dura el encuadre: la rueda amplía, Intro acaba guardando y Esc sale sin guardar.
    private func installMonitor() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown]) { event in
            if event.type == .keyDown, event.keyCode == 53 {
                onCancel()
                return nil
            }
            // Intro (el del teclado principal o el del numérico).
            if event.type == .keyDown, event.keyCode == 36 || event.keyCode == 76 {
                onFinish()
                return nil
            }
            if event.type == .scrollWheel {
                let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.1
                update(focus: state.focus, zoom: state.zoom * (1 + delta))
                return nil
            }
            return event
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private extension View {
    /// Etiqueta de aviso sobre una casilla (pocos ppp, una cara en peligro).
    func albumCellBadge(_ color: Color) -> some View {
        self
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(color, in: Capsule())
            .foregroundStyle(.white)
    }
}

// MARK: - Forma de la foto

/// Un rectángulo pequeño con la proporción original de la foto (apaisada, vertical o cuadrada),
/// para verla sin abrir la foto. Sin fondo: una sombra lo separa de las fotos claras.
struct AlbumPhotoShapeBadge: View {
    let aspect: Double

    var body: some View {
        // El lado largo mide siempre 14 pt; el corto, lo que toque (con un mínimo para que se vea).
        let long: CGFloat = 14
        let width = aspect >= 1 ? long : max(4, long * aspect)
        let height = aspect >= 1 ? max(4, long / aspect) : long
        return RoundedRectangle(cornerRadius: 1.5)
            .fill(.white.opacity(0.25))
            .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(.white, lineWidth: 1.5))
            .frame(width: width, height: height)
            .shadow(color: .black.opacity(0.7), radius: 1.5)
            .frame(width: 22, height: 22)
            .help(aspect > 1.02 ? LocalizedStringKey("Proporción de la foto: apaisada")
                  : aspect < 0.98 ? LocalizedStringKey("Proporción de la foto: vertical")
                  : LocalizedStringKey("Proporción de la foto: cuadrada"))
            .allowsHitTesting(true)
    }
}

// MARK: - Pliego libre

extension SpreadEditorCanvas {
    /// Espacio de coordenadas del pliego, para los arrastres del pliego libre.
    static let freeSpace = "albumFreeCanvas"
    /// Preferencia del check «Zona de corte» de la fila del pliego.
    static let cutZoneKey = "album.cutZone"
    /// A cuántos puntos de pantalla se imanta un borde.
    static let freeSnapPoints = 6.0

    /// Lo que se está arrastrando en un pliego libre: el marco, cómo era al empezar y, si se
    /// estira, desde qué tirador.
    struct FreeDrag: Equatable {
        let id: UUID
        let original: CGRect
        let handle: AlbumFreeHandle?
    }

    /// Las fotos del pliego libre, en su orden de apilado y recortadas al borde del sangrado: lo
    /// que se sale no se imprime, así que no se ve (solo su contorno, en `freeFrames`).
    func freeImages(_ g: SpreadGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(layout.drawRects(spec), id: \.cell.id) { entry in
                let rect = g.rect(entry.rect)
                AlbumCellImage(url: entry.cell.photo.flatMap { appState.album.url(of: $0) },
                               focus: SpreadCanvas.focus(of: entry.cell, info: document.info), zoom: entry.cell.scale,
                               size: rect.size)
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .mask(alignment: .topLeading) {
            let bleed = g.bleedRect
            Rectangle().frame(width: bleed.width, height: bleed.height).offset(x: bleed.minX, y: bleed.minY)
        }
        .allowsHitTesting(false)
    }

    /// Los marcos del pliego libre: contorno (también fuera del pliego), avisos, arrastre para
    /// moverlos, tiradores del elegido para estirarlo y su menú. Encima, las líneas del imán y la
    /// medida mientras se arrastra.
    func freeFrames(_ g: SpreadGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(layout.drawRects(spec), id: \.cell.id) { entry in
                freeFrame(entry.cell, mm: entry.rect, g: g)
            }
            if let drag = freeDrag, let rect = layout.freeItems.first(where: { $0.cell.id == drag.id })?.rect {
                freeSnapLines(g)
                freeMeasure(rect, g: g)
            }
        }
    }

    private func freeFrame(_ cell: AlbumCell, mm rect: CGRect, g: SpreadGeometry) -> some View {
        let frame = g.rect(rect)
        let selected = selectedCell == cell.id
        let level = ppi(of: cell, rect: rect).map(AlbumExport.level(for:)) ?? .ok
        let risk = AlbumExport.faceRisk(cell: cell, rect: rect, spec: spec, info: document.info)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.clear)
                .contentShape(Rectangle())
                .overlay {
                    Rectangle().stroke(selected ? Color.accentColor : Color.gray.opacity(0.8),
                                       style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: selected ? [] : [4, 3]))
                }
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 4) {
                        if level != .ok, let ppi = ppi(of: cell, rect: rect) {
                            Label("\(Int(ppi.rounded())) ppp", systemImage: "exclamationmark.triangle.fill")
                                .albumCellBadge(level == .veryLow ? Color.red : Color.orange)
                        }
                        if let risk {
                            Label(risk == .cut ? LocalizedStringKey("Cara en el corte") : LocalizedStringKey("Cara en el lomo"),
                                  systemImage: "person.crop.circle.badge.exclamationmark")
                                .albumCellBadge(.orange)
                        }
                    }
                    .padding(4)
                }
                .onTapGesture(count: 2) {
                    guard cell.photo != nil, !album.isRelayouting else { return }
                    selectedCell = cell.id
                    croppingCell = cell.id
                }
                .overlay(alignment: .topTrailing) { shapeBadge(for: cell).padding(4) }
                .onHover { inside in hoveredCell = inside ? cell.id : (hoveredCell == cell.id ? nil : hoveredCell) }
                .onTapGesture { select(cell.id) }
                .gesture(freeDragGesture(cell.id, original: rect, handle: nil, g: g))
                .dropDestination(for: String.self) { items, _ in handleDrop(items, on: cell) }
                .contextMenu { freeMenu(cell) }
                .frame(width: frame.width, height: frame.height)
            if selected {
                ForEach(AlbumFreeHandle.allCases, id: \.self) { handle in
                    Rectangle().fill(Color.white)
                        .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 1.5))
                        .frame(width: 9, height: 9)
                        .contentShape(Rectangle().inset(by: -4))
                        .offset(x: handle.anchor.x * frame.width - 4.5, y: handle.anchor.y * frame.height - 4.5)
                        .gesture(freeDragGesture(cell.id, original: rect, handle: handle, g: g))
                }
            }
        }
        .offset(x: frame.minX, y: frame.minY)
    }

    /// Mover (sin tirador) o estirar (con tirador) un marco. Lo que se ve mientras se arrastra va en
    /// `draft`; al soltar se guarda, con la foto encima de las demás.
    private func freeDragGesture(_ id: UUID, original: CGRect, handle: AlbumFreeHandle?, g: SpreadGeometry) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.freeSpace))
            .onChanged { value in
                guard !album.isRelayouting else { return }
                if freeDrag == nil {
                    freeDrag = FreeDrag(id: id, original: original, handle: handle)
                    selectedCell = id
                    dragBase = spread.layout
                }
                guard let drag = freeDrag, let base = dragBase else { return }
                let flags = NSEvent.modifierFlags
                let threshold = flags.contains(.command) ? 0 : g.mm(Self.freeSnapPoints)
                let result: (rect: CGRect, snap: AlbumFreeSnap)
                if let handle = drag.handle {
                    result = base.resizingFree(id, from: drag.original, handle: handle, to: g.millimetres(value.location),
                                               keepAspect: !flags.contains(.shift), spec: spec, threshold: threshold)
                } else {
                    let moved = drag.original.offsetBy(dx: g.mm(value.translation.width), dy: g.mm(value.translation.height))
                    result = threshold > 0 ? base.snappingMove(id, rect: moved, spec: spec, threshold: threshold) : (moved, AlbumFreeSnap())
                }
                freeSnap = result.snap
                draft = base.settingFreeRect(id, result.rect)
            }
            .onEnded { _ in
                defer { freeDrag = nil; dragBase = nil; freeSnap = AlbumFreeSnap() }
                guard let drag = freeDrag, let current = draft else { return }
                album.setLayout(current.reordering(id, toFront: true), forSpread: spreadIndex,
                                action: drag.handle == nil ? L("Mover foto") : L("Estirar foto"))
                draft = nil
            }
    }

    /// Las líneas donde se ha imantado el marco, de lado a lado del pliego con su sangrado.
    private func freeSnapLines(_ g: SpreadGeometry) -> some View {
        let bleed = g.bleedRect
        return ZStack(alignment: .topLeading) {
            if let x = freeSnap.x {
                Rectangle().fill(Color.accentColor).frame(width: 1, height: bleed.height)
                    .offset(x: g.x(x), y: bleed.minY)
            }
            if let y = freeSnap.y {
                Rectangle().fill(Color.accentColor).frame(width: bleed.width, height: 1)
                    .offset(x: bleed.minX, y: g.y(y))
            }
        }
        .allowsHitTesting(false)
    }

    /// Medida del marco mientras se arrastra («12,5 × 8 cm»).
    private func freeMeasure(_ rect: CGRect, g: SpreadGeometry) -> some View {
        let frame = g.rect(rect)
        let cm = { (mm: Double) in (mm / 10).formatted(.number.precision(.fractionLength(0...1))) }
        return Text(verbatim: "\(cm(rect.width)) × \(cm(rect.height)) cm")
            .font(.caption.monospacedDigit())
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.regularMaterial, in: Capsule())
            .offset(x: frame.minX + 4, y: frame.minY + 4)
            .allowsHitTesting(false)
    }

    /// Menú de una foto del pliego libre.
    @ViewBuilder
    private func freeMenu(_ cell: AlbumCell) -> some View {
        addTextButton
        Divider()
        Button("Traer al frente") {
            album.setLayout(spread.layout.reordering(cell.id, toFront: true), forSpread: spreadIndex, action: L("Traer al frente"))
        }
        Button("Enviar al fondo") {
            album.setLayout(spread.layout.reordering(cell.id, toFront: false), forSpread: spreadIndex, action: L("Enviar al fondo"))
        }
        Divider()
        if cell.photo != nil {
            Button("Encuadrar…") { selectedCell = cell.id; croppingCell = cell.id }
            Button("Encuadre automático") {
                album.setLayout(spread.layout.updatingCell(cell.id) { $0.focus = nil; $0.zoom = nil }, forSpread: spreadIndex, action: L("Encuadre automático"))
            }
            Divider()
        }
        Button("Quitar foto") { album.cellAction(.remove, cell: cell.id, inSpread: spreadIndex) }
            .disabled(!album.canRemove(cell: cell.id, inSpread: spreadIndex))
        if let photo = cell.photo {
            Button("Quitar del álbum") { album.toggle(photo) }
        }
    }
}
