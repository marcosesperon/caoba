import SwiftUI
import AppKit
import SceneKit
import CaobaCore

// MARK: - Ventana

/// El hojeador del álbum va en su propia ventana (se puede poner a pantalla completa para
/// enseñárselo al cliente). Una por ventana de CAOBA: si ya está abierta, se trae delante.
@MainActor
enum AlbumBookWindow {
    private static var open: [ObjectIdentifier: NSWindow] = [:]

    static func show(for appState: AppState) {
        let key = ObjectIdentifier(appState)
        if let window = open[key] {
            window.makeKeyAndOrderFront(nil)
            return
        }
        guard let model = AlbumBookViewerModel(appState: appState) else { return }
        let host = NSHostingController(rootView: AlbumBookViewer(model: model).environment(appState))
        let window = NSWindow(contentViewController: host)
        window.title = L("Previsualizar") + " · " + (appState.album.name ?? "")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.collectionBehavior = [.fullScreenPrimary]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 1280, height: 820))
        window.minSize = NSSize(width: 700, height: 480)
        window.center()
        window.makeKeyAndOrderFront(nil)
        open[key] = window
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { open[key] = nil }
        }
    }
}

// MARK: - Modelo

/// Lo que necesita el hojeador: el álbum como hojas, sus caras dibujadas (se preparan en segundo
/// plano, solo las de alrededor de donde se está) y dónde está abierto.
@MainActor
@Observable
final class AlbumBookViewerModel {
    private(set) var book: AlbumBook
    private(set) var document: AlbumDocument
    /// Cerrado delante (0), cada pliego y cerrado detrás (`book.leaves.count`).
    var position = 0
    /// Lo girada que está la hoja siguiente (0-1). Se anima.
    var turn: Double = 0
    private(set) var isTurning = false
    var showWarnings = false
    var realSize = false
    /// Inclinación de la vista (grados, 0 cenital). Se recuerda; el PDF y el vídeo salen con ella.
    var angle: Double = UserDefaults.standard.object(forKey: AlbumBookViewerModel.angleKey) as? Double ?? 0 {
        didSet { UserDefaults.standard.set(angle, forKey: Self.angleKey) }
    }
    static let angleKey = "album.preview.angle"
    /// Con portada y contraportada (las vistas con el álbum cerrado) o solo el interior, del
    /// pliego 1 al último. Se recuerda para todos los álbumes; el PDF y el vídeo lo siguen.
    var showCovers: Bool = UserDefaults.standard.object(forKey: AlbumBookViewerModel.coversKey) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(showCovers, forKey: Self.coversKey)
            // Si se estaba en la portada o la contraportada, al primer o al último pliego.
            if !isTurning { go(to: position) }
        }
    }
    static let coversKey = "album.preview.covers"
    /// Las posiciones que se recorren con la casilla como esté.
    var positions: ClosedRange<Int> { book.positions(covers: showCovers) }
    /// La escena 3D del álbum (la misma geometría que el PDF y el vídeo).
    private(set) var scene: AlbumBookScene?

    /// Las caras ya dibujadas, y con su sangrado (para «Ver avisos»).
    private(set) var faces: [AlbumBook.Content: CGImage] = [:]
    private(set) var bleedFaces: [AlbumBook.Content: (image: CGImage, bleedMM: Double)] = [:]
    /// Las marcas de los avisos de cada cara, en mm de su página.
    private(set) var markers: [AlbumBook.Content: [Marker]] = [:]
    /// Avisos del pliego que no son de una casilla (página en blanco, casillas vacías…).
    private(set) var spreadNotes: [Int: [AlbumReview.Kind]] = [:]

    struct Marker: Identifiable {
        let id = UUID()
        /// En mm, desde la esquina de arriba a la izquierda de la página al corte.
        let rect: CGRect
        let kind: AlbumReview.Kind
    }

    /// Resolución de las caras: con 160 ppp se ve nítido a pantalla completa y a tamaño real.
    static let ppi = 160

    private var loader: AlbumBookImageLoader
    private var loadTask: Task<Void, Never>?

    /// Para exportar la prueba: la carpeta del álbum, su nombre, la de las fotos y la sesión.
    private var exportFolder: URL?
    private var albumName: String
    private var photosFolder: URL
    private var session: RenameSession?
    /// La exportación en marcha: su avance (0-1) y lo que está haciendo.
    private(set) var exportProgress: Double?
    private(set) var exportingVideo = false
    /// Lo último exportado (para «Mostrar en Finder») o el error.
    private(set) var exported: URL?
    private(set) var exportError: String?
    private var exportTask: Task<Void, Never>?

    init?(appState: AppState) {
        let album = appState.album
        guard let document = album.document, let folder = appState.sourceFolder else { return nil }
        self.document = document
        book = AlbumBook(document: document)
        loader = AlbumBookImageLoader(document: document, folder: folder, ppi: Self.ppi, session: album.photoSession)
        exportFolder = album.exportFolder
        albumName = album.name ?? "Álbum"
        photosFolder = folder
        session = album.photoSession
        rebuildMarkers(review: album.review())
        // Para capturas: `--state album.preview.page=N` abre en el pliego N; `album.preview.warnings=1`, `album.preview.realsize=1`.
        if let page = appState.launchState["album.preview.page"].flatMap(Int.init), let p = book.position(ofSpread: page - 1) { position = p }
        showWarnings = appState.launchState["album.preview.warnings"] != nil
        realSize = appState.launchState["album.preview.realsize"] != nil
        if let t = appState.launchState["album.preview.turn"].flatMap(Double.init) { turn = t }
        if let a = appState.launchState["album.preview.angle"].flatMap(Double.init) { angle = a }
        if let c = appState.launchState["album.preview.covers"] { showCovers = c != "0" }
        position = clamped(position)
        makeScene()
        load()
        // Para probar la exportación sin tocar la carpeta del álbum: `album.preview.exportTo=<carpeta>`
        // y `album.preview.export=pdf` (o `video`, con 1 s por pliego y, con `album.preview.music=<fichero>`, esa canción).
        if let path = appState.launchState["album.preview.exportTo"] { exportFolder = URL(fileURLWithPath: path) }
        switch appState.launchState["album.preview.export"] {
        case "pdf": exportPDF()
        case "video":
            let music = appState.launchState["album.preview.music"].map { URL(fileURLWithPath: $0) }
            exportVideo(AlbumBookExport.VideoOptions(secondsPerSpread: 1, music: music))
        default: break
        }
    }

    /// El álbum ha cambiado mientras estaba abierto: se rehace todo y se queda en el mismo pliego.
    func reload(appState: AppState) {
        guard let document = appState.album.document, let folder = appState.sourceFolder, document != self.document else { return }
        let spread = book.spreadIndex(at: position)
        self.document = document
        book = AlbumBook(document: document)
        loader = AlbumBookImageLoader(document: document, folder: folder, ppi: Self.ppi, session: appState.album.photoSession)
        exportFolder = appState.album.exportFolder
        albumName = appState.album.name ?? albumName
        photosFolder = folder
        session = appState.album.photoSession
        faces = [:]
        bleedFaces = [:]
        rebuildMarkers(review: appState.album.review())
        position = clamped(spread.flatMap { book.position(ofSpread: $0) } ?? position)
        makeScene()
        load()
    }

    /// La escena del álbum, que pide cada cara a lo ya dibujado (en blanco hasta que esté).
    private func makeScene() {
        scene = AlbumBookScene(book: book) { [weak self] content, _ in
            MainActor.assumeIsolated { self?.faces[content] }
        }
    }

    // MARK: Pasar páginas

    var canGoForward: Bool { position < positions.upperBound }
    var canGoBack: Bool { position > positions.lowerBound }

    /// La posición `p` metida en las que se recorren.
    private func clamped(_ p: Int) -> Int { min(max(p, positions.lowerBound), positions.upperBound) }

    /// Pasa la hoja siguiente con el giro.
    func forward() {
        guard canGoForward, !isTurning else { return }
        isTurning = true
        scene?.showBleed(nil)
        turn = 0
        withAnimation(.easeInOut(duration: Self.turnDuration)) { turn = 1 } completion: {
            // Si mientras giraba se quitó la contraportada, se queda en el último pliego.
            self.position = self.clamped(self.position + 1)
            self.turn = 0
            self.isTurning = false
            self.load()
        }
        load(around: position + 1)
    }

    /// Vuelve la hoja anterior: se pone ya pasada y se anima hacia atrás.
    func back() {
        guard canGoBack, !isTurning else { return }
        isTurning = true
        scene?.showBleed(nil)
        position -= 1
        turn = 1
        withAnimation(.easeInOut(duration: Self.turnDuration)) { turn = 0 } completion: {
            self.isTurning = false
            self.position = self.clamped(self.position)
            self.load()
        }
        load()
    }

    /// Ir directamente a una posición (sin giro).
    func go(to p: Int) {
        guard !isTurning else { return }
        position = clamped(p)
        turn = 0
        load()
    }

    static let turnDuration = 0.9

    /// «Portada», «Pliego 3 de 10», «Contraportada».
    var title: String {
        if position == 0 { return L("Portada") }
        if position == book.positionCount - 1 { return L("Contraportada") }
        if let spread = book.spreadIndex(at: position) { return L("Pliego \(spread + 1) de \(document.spreads.count)") }
        return ""
    }

    /// Avisos del pliego que se ve (marcas y notas).
    var warningCount: Int {
        let visible = [book.left(at: position)?.content, book.right(at: position)?.content].compactMap { $0 }
        let marks = visible.reduce(0) { $0 + (markers[$1]?.count ?? 0) }
        let notes = book.spreadIndex(at: position).map { spreadNotes[$0]?.count ?? 0 } ?? 0
        return marks + notes
    }

    // MARK: Caras

    /// Prepara las caras de alrededor de `around` (la posición actual si no se dice) y suelta las demás.
    private func load(around center: Int? = nil) {
        let p = center ?? position
        var wanted: [(AlbumBook.Content, CGSize)] = []
        for q in (p - 1)...(p + 2) {
            if let face = book.left(at: q) { wanted.append(face) }
            if let face = book.right(at: q) { wanted.append(face) }
        }
        // Cerrado, el lomo de la portada.
        if book.hasCover { wanted.append((.coverSpine, AlbumBookScene.spineSize(book))) }
        let keep = Set(wanted.map(\.0))
        let missing = wanted.filter { faces[$0.0] == nil }
        let bleedWanted = showWarnings ? [book.left(at: p), book.right(at: p)].compactMap { $0?.content }.filter { bleedFaces[$0] == nil } : []
        faces = faces.filter { keep.contains($0.key) }
        bleedFaces = bleedFaces.filter { keep.contains($0.key) }
        loadTask?.cancel()
        let loader = loader
        loadTask = Task {
            // Primero lo que se ve, luego lo de alrededor.
            let visible = Set([book.left(at: p)?.content, book.right(at: p)?.content].compactMap { $0 })
            let ordered = missing.filter { visible.contains($0.0) } + missing.filter { !visible.contains($0.0) }
            for (content, size) in ordered {
                if Task.isCancelled { return }
                if let image = await loader.image(content, sizeMM: size) {
                    faces[content] = image
                    scene?.refreshImages()
                }
            }
            for content in bleedWanted {
                if Task.isCancelled { return }
                if let bled = await loader.bleed(content) { bleedFaces[content] = bled }
            }
            updateBleed()
            await loader.trim(keeping: keep)
        }
    }

    /// Al encender «Ver avisos» hacen falta las caras con su sangrado.
    func warningsChanged() {
        updateBleed()
        load()
    }

    /// Con «Ver avisos» y quieto, cada página que se ve lleva encima su versión con sangrado.
    private func updateBleed() {
        guard let scene else { return }
        guard showWarnings, !isTurning, turn == 0 else { scene.showBleed(nil); return }
        var list: [(side: AlbumPageSide, image: CGImage, bleedMM: Double, pageSize: CGSize)] = []
        for (side, face) in [(AlbumPageSide.left, book.left(at: position)), (.right, book.right(at: position))] {
            guard let face, let bled = bleedFaces[face.content], let info = pageInfo(face.content) else { continue }
            list.append((side, bled.image, bled.bleedMM, info.size))
        }
        scene.showBleed(list)
    }

    // MARK: Exportar la prueba

    var isExporting: Bool { exportTask != nil }

    /// El PDF de prueba: una página por posición, en la carpeta del álbum.
    func exportPDF() {
        let angle = angle, covers = showCovers
        return export(extension: "pdf", video: false) { pages, url, progress in
            try AlbumBookExport.writePDF(pages, to: url, angle: angle, covers: covers, progress: progress)
        }
    }

    /// El vídeo de prueba con sus ajustes.
    func exportVideo(_ chosen: AlbumBookExport.VideoOptions) {
        var adjusted = chosen
        adjusted.angle = angle
        adjusted.covers = showCovers
        let options = adjusted
        export(extension: "mp4", video: true, ppi: options.resolution == .uhd4k ? 200 : 110) { pages, url, progress in
            try await AlbumBookExport.writeVideo(pages, to: url, options: options, progress: progress)
        }
    }

    func cancelExport() { exportTask?.cancel() }

    /// Escribe en un temporal y, si sale bien, lo pone en la carpeta del álbum como
    /// «<álbum> - Prueba.<ext>» (el anterior, a la Papelera). El avance se ve en el hojeador.
    private func export(extension ext: String, video: Bool, ppi: Int = 150,
                        write: @escaping @Sendable (AlbumBookPages, URL, @escaping ProgressHandler) async throws -> Void) {
        guard let folder = exportFolder, exportTask == nil else { return }
        let destination = folder.appendingPathComponent(AlbumBookExport.proofName(album: albumName, extension: ext))
        let pages = AlbumBookPages(document: document, folder: photosFolder, ppi: ppi, session: session)
        exported = nil
        exportError = nil
        exportProgress = 0
        exportingVideo = video
        exportTask = Task {
            let progress: ProgressHandler = { [weak self] p in
                Task { @MainActor in if let fraction = p.fraction, self?.exportTask != nil { self?.exportProgress = fraction } }
            }
            do {
                let temp = try TempFiles.makeFileURL(extension: ext)
                defer { TempFiles.remove(temp) }
                // El trabajo pesado, fuera del hilo principal; cancelar el de fuera lo cancela.
                let work = Task.detached(priority: .userInitiated) { try await write(pages, temp, progress) }
                try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                try Task.checkCancellation()
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.trashItem(at: destination, resultingItemURL: nil)
                }
                try FileManager.default.moveItem(at: temp, to: destination)
                exported = destination
            } catch is CancellationError {
            } catch CaobaError.cancelled {
            } catch {
                exportError = error.localizedDescription
            }
            exportProgress = nil
            exportTask = nil
        }
    }

    // MARK: Avisos

    private func rebuildMarkers(review items: [AlbumReview.Item]) {
        var result: [AlbumBook.Content: [Marker]] = [:]
        var notes: [Int: [AlbumReview.Kind]] = [:]
        for item in items {
            guard let index = item.spread, let piece = AlbumExport.piece(index, of: document) else { continue }
            guard let cellID = item.cell,
                  let entry = piece.spread.layout.drawRects(piece.spec).first(where: { $0.cell.id == cellID }) else {
                if index != AlbumExport.coverIndex { notes[index, default: []].append(item.kind) }
                continue
            }
            // Una casilla que cruza el lomo deja marca en las dos páginas.
            for side in [AlbumPageSide.left, .right] {
                let page = piece.spec.pageRect(side)
                let part = entry.rect.intersection(page)
                guard !part.isNull, part.width > 1, part.height > 1 else { continue }
                let content: AlbumBook.Content = index == AlbumExport.coverIndex ? .cover(side) : .spread(index, side)
                result[content, default: []].append(Marker(rect: part.offsetBy(dx: -page.minX, dy: -page.minY), kind: item.kind))
            }
        }
        markers = result
        spreadNotes = notes
    }

    /// Medidas de la página de una cara (para dibujar el corte y la zona segura): su tamaño al
    /// corte, el margen de seguridad y el sangrado.
    func pageInfo(_ content: AlbumBook.Content) -> (size: CGSize, safety: Double, bleed: Double)? {
        switch content {
        case .spread(let index, _):
            guard let piece = AlbumExport.piece(index, of: document) else { return nil }
            return (CGSize(width: piece.spec.pageWidthMM, height: piece.spec.pageHeightMM), piece.spec.safetyMM, piece.spec.bleedMM)
        case .cover:
            guard let spec = document.spec.coverSpec else { return nil }
            return (CGSize(width: spec.pageWidthMM, height: spec.pageHeightMM), spec.safetyMM, spec.bleedMM)
        case .blank, .plainCover, .coverSpine:
            return nil
        }
    }
}

/// Dibuja las caras fuera del hilo principal, de una en una (`AlbumBookPages` no es para varios hilos).
actor AlbumBookImageLoader {
    private let pages: AlbumBookPages

    init(document: AlbumDocument, folder: URL, ppi: Int, session: RenameSession?) {
        pages = AlbumBookPages(document: document, folder: folder, ppi: ppi, session: session)
    }

    func image(_ content: AlbumBook.Content, sizeMM: CGSize) -> CGImage? {
        try? pages.image(content, sizeMM: sizeMM)
    }

    func bleed(_ content: AlbumBook.Content) -> (image: CGImage, bleedMM: Double)? {
        (try? pages.imageWithBleed(content)) ?? nil
    }

    func trim(keeping contents: Set<AlbumBook.Content>) {
        pages.trim(keeping: contents)
    }
}

// MARK: - Vista

/// El hojeador: el álbum sobre fondo liso y, abajo, las flechas, «Ver avisos» y «Tamaño real».
/// Se pasa de página con las flechas, el teclado (← →, espacio) o pulsando en la mitad
/// izquierda o derecha.
struct AlbumBookViewer: View {
    @Environment(AppState.self) private var appState
    @Bindable var model: AlbumBookViewerModel
    /// Lo movido arrastrando en «Tamaño real».
    @State private var pan: CGSize = .zero
    @State private var panStart: CGSize = .zero
    @State private var showVideoOptions = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                AlbumBookStage(model: model, turn: model.turn, angle: model.angle, canvas: geo.size, scale: realScale,
                               pan: model.realSize ? pan : .zero)
                    .frame(width: geo.size.width, height: geo.size.height)
                    // Una capa transparente encima recoge los clics y el arrastre (la vista 3D se los quedaría).
                    .overlay { Color.clear.contentShape(Rectangle()) }
                    .onTapGesture(coordinateSpace: .local) { point in
                        if point.x < geo.size.width / 2 { model.back() } else { model.forward() }
                    }
                    .simultaneousGesture(panGesture)
            }
            .background(Color(cgColor: AlbumBookScene.Style.darkBackground))
            .clipped()
            controls
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.rightArrow) { model.forward(); return .handled }
        .onKeyPress(.leftArrow) { model.back(); return .handled }
        .onKeyPress(.space) { model.forward(); return .handled }
        .onChange(of: appState.album.document) { model.reload(appState: appState) }
        .onChange(of: model.showWarnings) { model.warningsChanged() }
        .onChange(of: model.realSize) { pan = .zero; panStart = .zero }
        .sheet(isPresented: $showVideoOptions) {
            AlbumProofVideoSheet { options in
                showVideoOptions = false
                model.exportVideo(options)
            } onCancel: { showVideoOptions = false }
        }
    }

    /// Puntos por mm de la pantalla (para «Tamaño real»), o `nil` para ajustar a la ventana.
    private var realScale: Double? {
        guard model.realSize else { return nil }
        return ScreenPhysicalSize.pointsPerMM(NSApp.keyWindow?.screen ?? NSScreen.main)
    }

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard model.realSize else { return }
                pan = CGSize(width: panStart.width + value.translation.width, height: panStart.height + value.translation.height)
            }
            .onEnded { _ in panStart = pan }
    }

    /// El avance de la exportación (con «Cancelar») o, al acabar, lo guardado con «Mostrar».
    @ViewBuilder
    private var exportStatus: some View {
        if let fraction = model.exportProgress {
            HStack(spacing: 6) {
                Text(model.exportingVideo ? "Exportando el vídeo…" : "Exportando el PDF…").font(.caption)
                ProgressView(value: fraction).frame(width: 120)
                Button("Cancelar") { model.cancelExport() }.controlSize(.small)
            }
        } else if let url = model.exported {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(url.lastPathComponent).font(.caption).lineLimit(1).truncationMode(.middle)
                Button("Mostrar") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.controlSize(.small)
            }
        } else if let error = model.exportError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(.red).lineLimit(1)
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button { model.back() } label: { Image(systemName: "chevron.left") }
                .disabled(!model.canGoBack)
                .help("Página anterior (←)")
            Text(model.title)
                .font(.callout.monospacedDigit())
                .frame(minWidth: 150)
            Button { model.forward() } label: { Image(systemName: "chevron.right") }
                .disabled(!model.canGoForward)
                .help("Página siguiente (→)")
            Spacer()
            exportStatus
            Toggle("Portada y contraportada", isOn: $model.showCovers)
                .toggleStyle(.checkbox)
                .help("Desactivada, solo se ven los pliegos por dentro (también en el PDF y el vídeo)")
            if model.showWarnings {
                let count = model.warningCount
                Text(count == 0 ? L("Sin avisos en este pliego") : (count == 1 ? L("1 aviso en este pliego") : L("\(count) avisos en este pliego")))
                    .font(.caption)
                    .foregroundStyle(count == 0 ? Color.secondary : Color.orange)
            }
            Toggle(isOn: $model.showWarnings) { Label("Ver avisos", systemImage: "exclamationmark.triangle") }
                .toggleStyle(.button)
                .help("Enseña el sangrado que se corta, la zona segura y los avisos de la revisión")
            HStack(spacing: 6) {
                Image(systemName: "angle").foregroundStyle(.secondary)
                Slider(value: $model.angle, in: AlbumBookScene.angleRange)
                    .frame(width: 110)
            }
            .disabled(model.realSize)
            .help("Ángulo: desde encima (a la izquierda) o más bajo, para ver el grosor y el lomo del álbum")
            Toggle(isOn: $model.realSize) { Label("Tamaño real", systemImage: "ruler") }
                .toggleStyle(.button)
                .help("El álbum a su tamaño de verdad en esta pantalla; arrastra para moverlo")
            Menu {
                Button("PDF") { model.exportPDF() }
                Button("Vídeo…") { showVideoOptions = true }
            } label: {
                Label("Exportar prueba", systemImage: "square.and.arrow.up")
            }
            .fixedSize()
            .disabled(model.isExporting)
            .help("Guarda en la carpeta del álbum un PDF o un vídeo del álbum pasando páginas, para mandárselo al cliente")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

/// Lo que mide la pantalla de verdad, para dibujar a tamaño real.
enum ScreenPhysicalSize {
    /// Puntos por mm de la pantalla (si el sistema sabe lo que mide).
    static func pointsPerMM(_ screen: NSScreen?) -> Double? {
        guard let screen,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        let size = CGDisplayScreenSize(CGDirectDisplayID(number.uint32Value))
        guard size.width > 0 else { return nil }
        return screen.frame.width / size.width
    }
}

/// El álbum en 3D en un momento del hojeado (`AlbumBookScene`, la misma escena del PDF y el
/// vídeo). Es `Animatable` por `turn`: SwiftUI la vuelve a pedir en cada paso del giro. Con «Ver
/// avisos», encima van el corte, la zona segura y las marcas, llevadas a la página inclinada.
private struct AlbumBookStage: View, Animatable {
    let model: AlbumBookViewerModel
    var turn: Double
    let angle: Double
    let canvas: CGSize
    /// Puntos por mm fijos («Tamaño real»), o `nil` para que quepa.
    let scale: Double?
    let pan: CGSize

    nonisolated var animatableData: Double {
        get { turn }
        set { turn = newValue }
    }

    var body: some View {
        let camera = AlbumBookScene.Camera(position: model.position, turn: turn, angle: angle, fixedScale: scale, pan: pan)
        // Se coloca aquí (antes de dibujar) para que las marcas usen la misma cámara.
        let _ = model.scene?.update(camera, canvas: canvas)
        ZStack(alignment: .topLeading) {
            if let scene = model.scene {
                AlbumBookSceneView(scene: scene, camera: camera, canvas: canvas)
            }
            if model.showWarnings && turn == 0 && !model.isTurning, let scene = model.scene {
                warnings(scene)
            }
        }
        .frame(width: canvas.width, height: canvas.height)
    }

    /// Las marcas de «Ver avisos» de las dos páginas que se ven.
    @ViewBuilder
    private func warnings(_ scene: AlbumBookScene) -> some View {
        let book = model.book
        let faces: [(AlbumPageSide, AlbumBook.Content)] = [(.left, book.left(at: model.position)?.content),
                                                           (.right, book.right(at: model.position)?.content)]
            .compactMap { side, content in content.map { (side, $0) } }
        ForEach(faces, id: \.0) { side, content in
            if let info = model.pageInfo(content) {
                pageMarks(scene, side: side, content: content, info: info)
            }
        }
    }

    /// Un rectángulo de la página (mm desde su esquina de arriba a la izquierda) en el lienzo.
    private func quad(_ scene: AlbumBookScene, _ side: AlbumPageSide, _ size: CGSize, _ r: CGRect) -> [CGPoint]? {
        let corners = [(r.minX, r.minY), (r.maxX, r.minY), (r.maxX, r.maxY), (r.minX, r.maxY)]
        let points = corners.compactMap { scene.canvasPoint(side: side, pageSize: size, x: $0.0, y: $0.1) }
        return points.count == 4 ? points : nil
    }

    private func polygon(_ points: [CGPoint], in path: inout Path) {
        path.move(to: points[0])
        points.dropFirst().forEach { path.addLine(to: $0) }
        path.closeSubpath()
    }

    @ViewBuilder
    private func pageMarks(_ scene: AlbumBookScene, side: AlbumPageSide, content: AlbumBook.Content,
                           info: (size: CGSize, safety: Double, bleed: Double)) -> some View {
        let page = CGRect(origin: .zero, size: info.size)
        // Lo que se corta: el sangrado por fuera (junto al lomo no hay corte).
        let b = info.bleed
        let outer = side == .left
            ? CGRect(x: -b, y: -b, width: info.size.width + b, height: info.size.height + b * 2)
            : CGRect(x: 0, y: -b, width: info.size.width + b, height: info.size.height + b * 2)
        if let trim = quad(scene, side, info.size, page), let out = quad(scene, side, info.size, outer) {
            Path { path in
                polygon(out, in: &path)
                polygon(trim, in: &path)
            }
            .fill(Color.red.opacity(0.4), style: FillStyle(eoFill: true))
            Path { polygon(trim, in: &$0) }.stroke(Color.red, lineWidth: 1)
        }
        if let safe = quad(scene, side, info.size, page.insetBy(dx: info.safety, dy: info.safety)) {
            Path { polygon(safe, in: &$0) }
                .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .shadow(color: .black.opacity(0.6), radius: 1)
        }
        ForEach(model.markers[content] ?? []) { marker in
            if let q = quad(scene, side, info.size, marker.rect) {
                Path { polygon(q, in: &$0) }.stroke(Color.orange, lineWidth: 3)
                marker.kind.label
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.orange, in: RoundedRectangle(cornerRadius: 4))
                    .fixedSize()
                    .offset(x: q[0].x + 5, y: q[0].y + 5)
            }
        }
    }
}

/// La vista 3D de SceneKit con la escena del álbum. No anima por su cuenta: la escena se coloca
/// desde fuera (`AlbumBookScene.update`) y SceneKit redibuja al cambiar.
private struct AlbumBookSceneView: NSViewRepresentable {
    let scene: AlbumBookScene
    let camera: AlbumBookScene.Camera
    let canvas: CGSize

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        view.scene = scene.scene
        view.pointOfView = scene.cameraNode
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = false
        view.backgroundColor = NSColor(cgColor: AlbumBookScene.Style.darkBackground) ?? .black
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        if view.scene !== scene.scene {
            view.scene = scene.scene
            view.pointOfView = scene.cameraNode
        }
        scene.update(camera, canvas: canvas)
        view.needsDisplay = true
    }
}

/// Los ajustes del vídeo de prueba: segundos por pliego, canción, resolución y forma. Se
/// recuerdan para la próxima vez (la canción, si sigue existiendo).
private struct AlbumProofVideoSheet: View {
    let onExport: (AlbumBookExport.VideoOptions) -> Void
    let onCancel: () -> Void

    @AppStorage("album.proof.seconds") private var seconds = 3.0
    @AppStorage("album.proof.resolution") private var resolution = AlbumBookExport.VideoOptions.Resolution.hd1080.rawValue
    @AppStorage("album.proof.shape") private var shape = AlbumBookExport.VideoOptions.Shape.landscape.rawValue
    @AppStorage("album.proof.music") private var musicPath = ""

    private var music: URL? {
        musicPath.isEmpty || !FileManager.default.fileExists(atPath: musicPath) ? nil : URL(fileURLWithPath: musicPath)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Vídeo de prueba").font(.title3.weight(.semibold))
            Text("El álbum pasando páginas, para mandárselo al cliente. Se guarda en la carpeta del álbum.")
                .font(.callout).foregroundStyle(.secondary)
            LabeledRow("Cada pliego") {
                Slider(value: $seconds, in: AlbumBookExport.VideoOptions.secondsRange, step: 0.5)
                Text("\(seconds.formatted(.number.precision(.fractionLength(1)))) s").monospacedDigit().frame(width: 44, alignment: .trailing)
            }
            LabeledRow("Música") {
                Text(music?.lastPathComponent ?? String(localized: "Sin música"))
                    .lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(music == nil ? .secondary : .primary)
                if music != nil {
                    Button { musicPath = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help("Sin música")
                }
                Button("Elegir…") { chooseMusic() }
            }
            LabeledRow("Resolución") {
                Picker("", selection: $resolution) {
                    Text(verbatim: "1080p").tag(AlbumBookExport.VideoOptions.Resolution.hd1080.rawValue)
                    Text(verbatim: "4K").tag(AlbumBookExport.VideoOptions.Resolution.uhd4k.rawValue)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            LabeledRow("Formato") {
                Picker("", selection: $shape) {
                    Text("Horizontal").tag(AlbumBookExport.VideoOptions.Shape.landscape.rawValue)
                    Text("Cuadrado").tag(AlbumBookExport.VideoOptions.Shape.square.rawValue)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            HStack {
                Spacer()
                Button("Cancelar") { onCancel() }.keyboardShortcut(.cancelAction)
                Button("Exportar") { onExport(options) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private var options: AlbumBookExport.VideoOptions {
        AlbumBookExport.VideoOptions(secondsPerSpread: seconds,
                                     resolution: .init(rawValue: resolution) ?? .hd1080,
                                     shape: .init(rawValue: shape) ?? .landscape,
                                     music: music)
    }

    private func chooseMusic() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = audioFileTypes
        guard panel.runFromStartFolder() == .OK, let url = panel.url else { return }
        musicPath = url.path
    }
}
