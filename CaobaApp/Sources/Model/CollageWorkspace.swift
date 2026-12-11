import Foundation
import Observation
import CaobaCore

/// Los collages con nombre de la sesión de una ventana y el que está abierto: su lista de fotos
/// (la misma lista que el álbum, `PhotoListModel`), la fila de collages, recomponer, el encuadre
/// automático de las fotos en segundo plano, deshacer, el guardado automático y «Generar».
///
/// Vive en `AppState` (no en la vista) para que el collage siga abierto al cambiar de módulo.
@MainActor
@Observable
final class CollageWorkspace {
    /// La ventana dueña (la pone `AppState` al crearse).
    @ObservationIgnored weak var window: AppState?

    /// La carpeta de collages de la sesión (`Collages`); `nil` sin origen.
    private(set) var library: AlbumLibrary?
    private(set) var names: [String] = []
    /// Collage abierto.
    private(set) var name: String?
    private(set) var document: CollageDocument?

    /// Collage de la fila que se ve en grande.
    var selectedItem = 0
    /// Casilla elegida del collage en grande (para encuadrarla, quitar su foto o marcarla en la lista).
    var selectedCell: Int?
    /// Sube cada vez que se pulsa una casilla: la lista de fotos va hasta su foto.
    var cellTapCount = 0
    /// La lista de fotos tiene el foco (Borrar quita su foto elegida y no la de la casilla).
    var listFocused = false
    /// Último error, para enseñarlo.
    var lastError: String?
    /// Aviso que no es un error (fotos que no caben en las 10 diapositivas de un carrusel).
    var notice: String?
    /// Avance del análisis de «Componer según el contenido».
    private(set) var composeProgress: ComposeProgress?

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var composeTask: Task<Void, Never>?
    @ObservationIgnored private var focusTask: Task<Void, Never>?
    /// Sube con cada cambio de los collages: un reparto que acaba tarde no pisa lo que se hizo mientras.
    @ObservationIgnored private var revision = 0
    /// El «Componer según el contenido» en marcha (para quitar su progreso al acabar).
    @ObservationIgnored private var composeJob: UUID?
    @ObservationIgnored private let detector = FocusDetector()

    // MARK: - Incrustado en un slideshow

    /// Dentro de un slideshow de Collages (`SlideshowDocument.collageEditor`): sin carpeta propia
    /// ni imágenes que generar; sus collages viven en el fichero del slideshow y cada cambio se le
    /// pasa con `embeddedChange`. No apunta pasos para deshacer: eso lo lleva el slideshow.
    @ObservationIgnored private(set) var embeddedChange: ((CollageDocument) -> Void)?
    /// La carpeta de la sesión y la del slideshow (para «Fotos añadidas»), si va incrustado.
    @ObservationIgnored private var embeddedRoot: URL?
    @ObservationIgnored private var embeddedFolder: URL?
    /// Plantillas de partida si no se ha marcado ninguna (en el slideshow, las de la proporción del vídeo).
    @ObservationIgnored var embeddedDefaultTemplates: (() -> [CollageTemplate])?
    /// Se ofrecen también las plantillas superpuestas (marco y sombra): solo en el slideshow.
    var includesOverlap: Bool { embeddedChange != nil }
    /// En el slideshow, la proporción del vídeo: solo se ofrecen (y se usan al componer) plantillas
    /// de esa proporción. Fuera, `nil` (cualquiera).
    @ObservationIgnored var embeddedAspectLabel: (() -> String)?
    var fixedAspectLabel: String? { embeddedAspectLabel?() }

    /// El vídeo ha cambiado de formato: cada collage pasa a su plantilla equivalente en la nueva
    /// proporción, con las mismas fotos en su sitio (`CollageDocument.changeAspect`).
    func changeAspect(to label: String) {
        guard var doc = document, doc.changeAspect(to: label) > 0 else { return }
        commit(doc, analyze: false)
    }
    var isEmbedded: Bool { embeddedChange != nil }

    /// Lo prepara para ir dentro de un slideshow con estos collages.
    func attachEmbedded(_ doc: CollageDocument, window: AppState, root: URL?, folder: URL?, onChange: @escaping (CollageDocument) -> Void) {
        self.window = window
        embeddedRoot = root
        embeddedFolder = folder
        embeddedChange = onChange
        name = "·slideshow·"
        document = doc
        revision += 1
        selectedItem = 0
        selectedCell = nil
        scanOtherFiles()
        analyzeFocus()
    }

    /// El slideshow vuelve a un estado anterior (deshacer): se ponen esos collages, sin perder los
    /// encuadres automáticos ya calculados.
    func replaceEmbedded(_ doc: CollageDocument) {
        var doc = doc
        if let current = document { doc.autoFocus = current.autoFocus.merging(doc.autoFocus) { a, _ in a } }
        cancelCompose()
        document = doc
        selectedItem = max(0, min(selectedItem, doc.collages.count - 1))
        selectedCell = nil
        scanOtherFiles()
    }

    /// La ventana ha vuelto a leer la carpeta: se pone al día lo que se sabe de las fotos.
    func embeddedFolderRescanned() { scanOtherFiles() }

    /// Corta lo que va en segundo plano (al cerrar el slideshow).
    func detachEmbedded() {
        composeTask?.cancel(); composeTask = nil; composeProgress = nil
        focusTask?.cancel(); focusTask = nil
        embeddedChange = nil
        document = nil
    }

    /// Plantillas que se usan si no se ha marcado ninguna: las de rejilla de 1 a 4 fotos.
    static var defaultTemplates: [CollageTemplate] {
        CollageTemplates.all.filter { !$0.overlap && (1...4).contains($0.photos) }
    }

    // MARK: - Carpeta

    /// Con otra carpeta de origen, se buscan sus collages. La primera vez (al abrir la app) se abre
    /// el primero; al cambiar de sesión, el que estaba abierto se cierra y no se abre ninguno.
    func folderChanged() {
        guard let window, let source = window.sourceFolder else {
            closeCurrent()
            library = nil; names = []
            return
        }
        let layout = window.sessions.layout
        let folder = layout.session(containing: source).map { layout.output(.collage, in: $0) }
            ?? source.appendingPathComponent(SessionLayout.defaultOutputs[.collage] ?? "Collages", isDirectory: true)
        // La misma carpeta (la app vuelve a leer la de fotos): solo se pone al día la lista.
        guard library?.folder != folder else { scanOtherFiles(); return }
        let firstTime = library == nil
        // Primero se cierra el abierto (guardado en SU carpeta) y luego se cambia de carpeta.
        closeCurrent()
        library = .collages(folder: folder)
        reloadNames()
        open(firstTime ? names.first : nil)
    }

    /// Cierra el collage abierto: guarda lo pendiente donde estaba y corta lo que va en segundo
    /// plano, para que nada acabe tarde y escriba en otra carpeta.
    private func closeCurrent() {
        flushSave()
        composeTask?.cancel(); composeTask = nil; composeProgress = nil
        focusTask?.cancel(); focusTask = nil
        revision += 1
        name = nil
        document = nil
        selectedItem = 0
        selectedCell = nil
        clearUndo()
    }

    private func reloadNames() {
        names = library?.albumNames() ?? []
    }

    // MARK: - Abrir, crear, duplicar, renombrar, borrar

    func open(_ collageName: String?) {
        closeCurrent()
        guard let library, let collageName else { return }
        otherFiles = [:]
        do {
            document = try CollageDocument.load(from: library.file(of: collageName))
            name = collageName
            scanOtherFiles()
            analyzeFocus()
        } catch {
            lastError = L("No se puede abrir el collage «\(collageName)»: \(error.localizedDescription)")
        }
    }

    /// Collage nuevo, sin collages (o carrusel, con `carousel` = su formato). Los ajustes de salida
    /// de partida son los últimos usados; la forma de componer, la que la sesión tenía guardada de
    /// antes (si la tenía): la de Collage o la del carrusel.
    func create(named requested: String, settings: CollageSettings, carousel: CarouselFormat? = nil) {
        guard let library else { return }
        let newName = library.uniqueName(requested.isEmpty ? (carousel == nil ? L("Collage") : L("Carrusel")) : requested)
        let saved = window?.sourceFolder.flatMap(CollageFolderSettings.load(from:))
        var compose = saved?.compose ?? ComposeSettings()
        if carousel != nil {
            let old = saved?.carousel
            compose = ComposeSettings(mode: old?.mode, allowReorder: old?.allowReorder, selectedTemplates: old?.templates)
        }
        let doc = CollageDocument(settings: settings, compose: compose, carouselFormat: carousel)
        write(doc, as: newName)
        reloadNames()
        open(newName)
    }

    /// Copia del collage abierto (para sacar otra versión).
    func duplicate() {
        guard let library, let name, let document else { return }
        flushSave()
        let copyName = library.uniqueName(L("\(name) copia"))
        write(document, as: copyName)
        reloadNames()
        open(copyName)
    }

    func rename(to requested: String) {
        guard let library, let name else { return }
        let target = AlbumLibrary.cleanName(requested)
        guard !target.isEmpty, target != name else { return }
        guard !names.contains(where: { $0.lowercased() == target.lowercased() && $0 != name }) else {
            lastError = L("Ya hay un collage que se llama «\(target)».")
            return
        }
        flushSave()
        do {
            try library.rename(name, to: target)
            reloadNames()
            open(target)
        } catch {
            lastError = L("No se puede renombrar: \(error.localizedDescription)")
        }
    }

    /// Borra el collage abierto: su carpeta va a la Papelera (con lo generado dentro).
    func deleteCurrent() {
        guard let library, let name else { return }
        saveTask?.cancel()
        document = nil
        self.name = nil
        do {
            try FileManager.default.trashItem(at: library.folder(of: name), resultingItemURL: nil)
        } catch {
            lastError = L("No se puede borrar: \(error.localizedDescription)")
        }
        reloadNames()
        open(names.first)
    }

    // MARK: - Ajustes

    /// Cambia los ajustes de salida. Si cambia «Mantener las proporciones» o la separación, los
    /// collages se ven distinto, pero no se recomponen (eso lo decide el usuario).
    func updateSettings(_ settings: CollageSettings) {
        guard var doc = document, doc.settings != settings else { return }
        record(L("Ajustes de salida"))
        doc.settings = settings
        document = doc
        scheduleSave()
    }

    /// Cambia cómo se compone (reparto, reordenar, filtros y plantillas marcadas).
    func updateCompose(_ compose: ComposeSettings) {
        guard var doc = document, doc.compose != compose else { return }
        doc.compose = compose
        document = doc
        scheduleSave()
    }

    // MARK: - Fotos

    /// El fichero de una foto (ver `AlbumPhotoRef`).
    func url(of photo: String) -> URL? {
        window?.sourceFolder.map { AlbumPhotoRef.url(photo, base: $0) }
    }

    /// Proporción de una foto (ancho / alto, ya girada), si se sabe.
    func photoAspect(_ photo: String) -> Double? {
        folderFiles[photo]?.size?.aspectRatio
    }

    /// Formato y fecha de cada foto: las de la carpeta de la ventana y las de otras carpetas.
    private var folderFiles: [String: ScannedFile] {
        Dictionary((window?.files ?? []).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
            .merging(otherFiles) { a, _ in a }
    }

    /// Fotos de otras carpetas ya leídas (por su ruta guardada).
    @ObservationIgnored private var otherFiles: [String: ScannedFile] = [:]
    /// Fotos de la lista cuyo fichero no se encuentra.
    private(set) var missingPhotos: Set<String> = []

    /// Lee las fotos de la lista que no son de la carpeta de la ventana y apunta las que no están.
    func scanOtherFiles() {
        guard let doc = document, let base = window?.sourceFolder else { return }
        let inFolder = Set((window?.files ?? []).map(\.name))
        var missing = Set<String>()
        for photo in Set(list(of: doc) + doc.photosInOrder) where !inFolder.contains(photo) {
            if otherFiles[photo] == nil, let file = FolderScanner.scanFile(AlbumPhotoRef.url(photo, base: base)) { otherFiles[photo] = file }
            if otherFiles[photo] == nil { missing.insert(photo) }
        }
        if missing != missingPhotos { missingPhotos = missing }
    }

    /// La carpeta de la sesión: la de encima de la carpeta de collages.
    private var sessionRoot: URL? {
        embeddedRoot ?? library?.folder.deletingLastPathComponent() ?? window?.sourceFolder
    }

    /// Carpeta del collage abierto, donde van las imágenes generadas (junto a su fichero).
    var outputFolder: URL? {
        if isEmbedded { return embeddedFolder }
        guard let library, let name else { return nil }
        return library.folder(of: name)
    }

    // MARK: - Lista del panel de fotos

    var photoList: [String] { document.map(sortedList(of:)) ?? [] }

    /// La lista tal como se ve: ordenada por nombre o por fecha de disparo.
    private func sortedList(of doc: CollageDocument) -> [String] {
        let list = list(of: doc)
        guard doc.listSortByDate else { return list.sorted(by: AlbumOrder.byName) }
        let files = folderFiles
        let date = { (photo: String) in files[photo]?.captureDate ?? .distantPast }
        return list.sorted { a, b in
            let da = date(a), db = date(b)
            return da != db ? da < db : AlbumOrder.byName(a, b)
        }
    }

    /// Siguiendo a la carpeta de JPG entran las fotos nuevas de la carpeta; si no, la guardada.
    private func list(of doc: CollageDocument) -> [String] {
        AlbumOrder.list(order: doc.order, photos: [], folder: doc.listFollowsFolder ? (window?.files ?? []).map(\.name) : doc.order)
    }

    var usedPhotos: Set<String> { document?.usedPhotos ?? [] }
    var listFollowsFolder: Bool { document?.listFollowsFolder ?? true }
    var listSortByDate: Bool { document?.listSortByDate ?? false }
    var listOrigin: AlbumListOrigin? {
        guard let doc = document else { return nil }
        return doc.listFollowsFolder ? .sessionJPG : doc.listOrigin
    }
    var isListBusy: Bool { composeTask != nil }

    /// La foto de la casilla elegida.
    var selectedPhoto: String? {
        selectedCell.flatMap { document?.photo(at: CollageCellRef(item: selectedItem, cell: $0)) }
    }

    /// Pulsar una foto de la lista: si no está en ningún collage, la mete; si está, lleva a su
    /// collage y elige su casilla.
    func pick(_ photo: String) {
        guard let doc = document else { return }
        if let place = doc.location(of: photo) {
            selectedItem = place.item
            selectedCell = place.cell
        } else {
            add(photo)
        }
    }

    /// Mete o saca una foto de los collages.
    func toggle(_ photo: String) {
        guard let doc = document else { return }
        if doc.location(of: photo) != nil { removePhotos([photo], action: L("Sacar foto")) } else { add(photo) }
    }

    /// Mete una foto. Con «Recomponer al meter fotos» desmarcada (lo normal): entra en una casilla
    /// vacía (del collage que se ve o, si no tiene, la primera de la fila) o, si el que se ve es
    /// libre, en un marco nuevo; si no hay sitio, no entra y se avisa. Marcada: si el que se ve no
    /// tiene casilla vacía, se recompone desde él con ella dentro. Sin ningún collage, se compone.
    private func add(_ photo: String) {
        guard let doc = document else { return }
        if doc.collages.isEmpty {
            recompose(from: 0, adding: [photo], action: L("Meter foto"))
            return
        }
        if doc.collages.indices.contains(selectedItem), doc.collages[selectedItem].isFree {
            addFrame(photo, item: selectedItem, center: CGPoint(x: 0.5, y: 0.5))
            return
        }
        let target = doc.autoRecompose
            ? doc.collages[selectedItem].photos.firstIndex(where: { $0 == nil }).map { CollageCellRef(item: selectedItem, cell: $0) }
            : doc.firstEmptyCell(preferring: selectedItem)
        if let target {
            record(L("Meter foto"))
            var changed = doc
            changed.drop(photo, on: target)
            commit(changed)
            selectedItem = target.item
            selectedCell = target.cell
            return
        }
        guard doc.autoRecompose else {
            notice = noRoomNotice(1, carousel: doc.isCarousel)
            return
        }
        recompose(from: selectedItem, adding: [photo], action: L("Meter foto"))
    }

    /// El aviso de cuando no hay casillas vacías y no se recompone solo.
    private func noRoomNotice(_ count: Int, carousel: Bool) -> String {
        carousel
            ? L("\(count) fotos no tienen casilla vacía. Quita alguna, cambia un tramo por otro con más casillas, usa «Componer…» o marca «Recomponer al meter fotos».")
            : L("\(count) fotos no tienen casilla vacía. Añade un collage, cambia uno por una plantilla con más casillas, usa «Componer…» o marca «Recomponer al meter fotos».")
    }

    /// «Recomponer al meter fotos».
    func setAutoRecompose(_ on: Bool) {
        guard var doc = document, doc.autoRecompose != on else { return }
        doc.autoRecompose = on
        document = doc
        scheduleSave()
    }

    /// Meter fotos de la lista en un collage concreto (al soltarlas en la fila): primero en sus
    /// casillas vacías; si no hay, con «Recomponer al meter fotos» se recompone desde él y, sin ella,
    /// se avisa.
    func addToCollage(_ photo: String, item index: Int) {
        guard let doc = document, doc.collages.indices.contains(index) else { return }
        if doc.collages[index].isFree {
            addFrame(photo, item: index, center: CGPoint(x: 0.5, y: 0.5))
        } else if let cell = doc.collages[index].photos.firstIndex(where: { $0 == nil }) {
            drop(photo, on: CollageCellRef(item: index, cell: cell))
        } else if doc.autoRecompose {
            recompose(from: index, adding: [photo], action: L("Meter foto"))
        } else {
            notice = noRoomNotice(1, carousel: doc.isCarousel)
        }
    }

    /// «Todas»: las que faltan entran y se recompone desde el principio (los collages con candado
    /// se quedan). «Ninguna»: se quitan todos los collages.
    func toggleAll() {
        guard let doc = document else { return }
        let list = photoList
        if !list.isEmpty, Set(list).isSubset(of: doc.usedPhotos) {
            record(L("Todas o ninguna"))
            var changed = doc
            changed.collages = []
            selectedItem = 0
            selectedCell = nil
            commit(changed)
        } else {
            recompose(from: 0, adding: list.filter { !doc.usedPhotos.contains($0) }, action: L("Todas o ninguna"))
        }
    }

    /// Saca fotos de los collages: sus casillas se quedan vacías.
    private func removePhotos(_ photos: Set<String>, action: String) {
        guard var doc = document else { return }
        record(action)
        doc.removePhotos(photos)
        commit(doc)
    }

    func removeFromList(_ photos: [String]) {
        guard var doc = document, !photos.isEmpty else { return }
        record(L("Quitar de la lista"))
        let gone = Set(photos)
        doc.order = list(of: doc).filter { !gone.contains($0) }
        doc.listFollowsFolder = false
        doc.listOrigin = doc.listOrigin ?? .sessionJPG
        doc.removePhotos(gone)
        commit(doc)
    }

    func clearList() {
        guard var doc = document else { return }
        record(L("Vaciar la lista"))
        doc.order = []
        doc.listFollowsFolder = false
        doc.listOrigin = nil
        doc.removePhotos(doc.usedPhotos)
        commit(doc)
    }

    /// La lista vuelve a ser la carpeta de JPG (y a seguirla). Las fotos de otras carpetas salen.
    func followSessionJPG() {
        guard var doc = document, let window else { return }
        record(L("Volver a los JPG de la sesión"))
        let folder = Set(window.files.map(\.name))
        doc.order = list(of: doc).filter(folder.contains)
        doc.listFollowsFolder = true
        doc.listOrigin = nil
        doc.removePhotos(doc.usedPhotos.subtracting(folder))
        commit(doc)
    }

    func sortList(byDate: Bool) {
        guard var doc = document, doc.listSortByDate != byDate else { return }
        doc.listSortByDate = byDate
        document = doc
        scheduleSave()
    }

    /// Mete fotos en la lista (sumándolas o sustituyéndola). Con `include`, entran también en los
    /// collages: se recompone desde el que se ve.
    func addToList(_ photos: [String], replace: Bool, include: Bool, origin: AlbumListOrigin) {
        guard var doc = document else { return }
        record(replace ? L("Sustituir la lista") : L("Añadir a la lista"))
        var seen = Set<String>()
        let incoming = photos.filter { seen.insert($0).inserted }
        let current = list(of: doc)
        let previous: AlbumListOrigin? = doc.listFollowsFolder ? .sessionJPG : doc.listOrigin
        let addsNew = !Set(incoming).isSubset(of: Set(current))
        if replace {
            doc.order = incoming
            doc.removePhotos(doc.usedPhotos.subtracting(seen))
        } else {
            let known = Set(current)
            doc.order = current + incoming.filter { !known.contains($0) }
        }
        doc.listFollowsFolder = false
        doc.listOrigin = replace || current.isEmpty || previous == origin ? origin : (addsNew ? .mixed : previous)
        commit(doc)
        scanOtherFiles()
        let newcomers = incoming.filter { !doc.usedPhotos.contains($0) }
        guard include, !newcomers.isEmpty else { return }
        if doc.autoRecompose || doc.collages.isEmpty {
            recompose(from: doc.collages.isEmpty ? 0 : selectedItem, adding: newcomers, action: nil)
            return
        }
        // Sin recomponer: a las casillas vacías, por orden; las que no caben se quedan en la lista.
        var changed = doc
        var left = 0
        for photo in newcomers {
            if let cell = changed.firstEmptyCell(preferring: selectedItem) { changed.drop(photo, on: cell) } else { left += 1 }
        }
        commit(changed)
        if left > 0 { notice = noRoomNotice(left, carousel: doc.isCarousel) }
    }

    func photos(inFolder folder: URL) -> [String] { listFiles.map { $0.photos(inFolder: folder) } ?? [] }
    func tags(inFolder folder: URL) -> [FinderTag] { PhotoListFiles.tags(inFolder: folder) }
    func photos(inFolder folder: URL, tag: String) -> [String] { listFiles.map { $0.photos(inFolder: folder, tag: tag) } ?? [] }
    func outsideSession(_ urls: [URL]) -> [URL] { listFiles?.outside(urls) ?? [] }

    /// Ficheros arrastrados: los de fuera de la sesión, con `copy`, van a `Collages/<nombre>/Fotos añadidas`.
    func importFiles(_ urls: [URL], copy: Bool) -> [String] {
        guard let listFiles else { return [] }
        let result = listFiles.importFiles(urls, copy: copy, into: outputFolder?.appendingPathComponent(L("Fotos añadidas"), isDirectory: true))
        if let error = result.error { lastError = error }
        return result.photos
    }

    private var listFiles: PhotoListFiles? {
        guard let base = window?.sourceFolder, let root = sessionRoot else { return nil }
        return PhotoListFiles(base: base, root: root)
    }

    // MARK: - Collages a mano

    /// Los collages listos para dibujar (con «Mantener las proporciones» si está activa).
    var rows: [CollageRow] {
        guard let doc = document, let base = window?.sourceFolder else { return [] }
        let files = folderFiles
        return doc.rows(url: { AlbumPhotoRef.url($0, base: base) },
                        aspect: { files[$0]?.size?.aspectRatio ?? CollagePrintFit.aspect(of: AlbumPhotoRef.url($0, base: base)) })
    }

    /// Suelta una foto de la lista en una casilla (sustituye y saca la que había; si ya estaba en
    /// otra casilla, se intercambian).
    func drop(_ photo: String, on ref: CollageCellRef) {
        guard var doc = document, doc.photo(at: ref) != photo else { return }
        record(L("Soltar foto"))
        doc.drop(photo, on: ref)
        commit(doc)
        selectedItem = ref.item
        selectedCell = ref.cell
    }

    /// Intercambia las fotos de dos casillas.
    func swap(_ a: CollageCellRef, _ b: CollageCellRef) {
        guard var doc = document, a != b else { return }
        record(L("Intercambiar fotos"))
        doc.swap(a, b)
        commit(doc)
        selectedItem = b.item
        selectedCell = b.cell
    }

    /// Quita la foto de la casilla elegida (la casilla se queda vacía).
    func removeSelectedPhoto() {
        guard let photo = selectedPhoto else { return }
        removePhotos([photo], action: L("Quitar foto"))
    }

    /// Lo que deja el encuadre (doble clic o «Encuadrar»): el centro y la ampliación a la vez, en
    /// un solo paso de deshacer.
    func setFraming(focus: CGPoint, zoom: Double, at ref: CollageCellRef) {
        guard var doc = document, doc.collages.indices.contains(ref.item), doc.collages[ref.item].focus.indices.contains(ref.cell),
              doc.collages[ref.item].zoom.indices.contains(ref.cell) else { return }
        let z = min(Self.maxZoom, max(1, zoom))
        guard doc.collages[ref.item].focus[ref.cell] != focus || doc.collages[ref.item].zoom[ref.cell] != z else { return }
        record(L("Encuadrar"))
        doc.collages[ref.item].focus[ref.cell] = focus
        doc.collages[ref.item].zoom[ref.cell] = z
        commit(doc, analyze: false)
    }

    /// Lo más que se amplía una foto en su casilla.
    static let maxZoom = 4.0

    /// Vuelve el encuadre de una casilla al automático y sin zoom.
    func resetFraming(at ref: CollageCellRef) {
        guard var doc = document, doc.collages.indices.contains(ref.item), doc.collages[ref.item].focus.indices.contains(ref.cell) else { return }
        record(L("Centrar encuadre"))
        doc.collages[ref.item].focus[ref.cell] = nil
        doc.collages[ref.item].zoom[ref.cell] = 1
        commit(doc, analyze: false)
    }

    /// Vuelve el encuadre de todas las casillas de un collage al automático.
    func resetFraming(item index: Int) {
        guard var doc = document, doc.collages.indices.contains(index) else { return }
        record(L("Centrar encuadres"))
        let count = doc.collages[index].photos.count
        doc.collages[index].focus = Array(repeating: nil, count: count)
        doc.collages[index].zoom = Array(repeating: 1, count: count)
        commit(doc, analyze: false)
    }

    func changeTemplate(item index: Int, to template: CollageTemplate) {
        // Un libre guarda la plantilla de la que salió: elegir esa misma también lo devuelve a ella.
        guard var doc = document, doc.collages.indices.contains(index),
              doc.collages[index].templateID != template.id || doc.collages[index].isFree,
              fitsInCarousel(doc, extra: (template.slides ?? 1) - (doc.collages[index].template?.slides ?? 1)) else { return }
        record(L("Cambiar plantilla"))
        doc.changeTemplate(at: index, to: template)
        commit(doc)
        selectedCell = nil
    }

    /// Un collage vacío con esta plantilla detrás del que se ve (o el primero, si no hay).
    func addCollage(_ template: CollageTemplate) {
        guard var doc = document, fitsInCarousel(doc, extra: template.slides ?? 1) else { return }
        record(L("Añadir collage"))
        let at = doc.collages.isEmpty ? 0 : selectedItem + 1
        doc.insertCollage(template, at: at)
        commit(doc)
        selectedItem = at
        selectedCell = nil
    }

    /// Divide un tramo de varias diapositivas en tramos de `parts` diapositivas (ver
    /// `CollageDocument.split`). Se puede deshacer.
    func splitCollage(at index: Int, into parts: [Int]) {
        guard var doc = document else { return }
        guard doc.split(at: index, into: parts, aspect: photoAspect) else { return }
        record(L("Dividir tramo"))
        commit(doc)
        selectedItem = index
        selectedCell = nil
    }

    /// Cómo se llama una forma de dividir: «1 + 2».
    static func splitLabel(_ parts: [Int]) -> String { parts.map(String.init).joined(separator: " + ") }

    func removeCollage(at index: Int) {
        guard var doc = document, doc.collages.indices.contains(index) else { return }
        record(L("Quitar collage"))
        doc.removeCollage(at: index)
        commit(doc)
        selectedItem = max(0, min(selectedItem, doc.collages.count - 1))
        selectedCell = nil
    }

    /// Mueve el collage `moved` al sitio de `target` en la fila.
    func moveCollage(_ moved: UUID, onto target: UUID) {
        guard var doc = document else { return }
        let selectedID = doc.collages.indices.contains(selectedItem) ? doc.collages[selectedItem].id : nil
        record(L("Ordenar collages"))
        moveItem(&doc.collages, moved: moved, onto: target)
        commit(doc, analyze: false)
        if let selectedID, let index = doc.collages.firstIndex(where: { $0.id == selectedID }) { selectedItem = index }
    }

    /// Mueve un collage delante (o detrás, con `after`) de otro (el timeline del Slideshow).
    func moveCollage(_ moved: UUID, to target: UUID, after: Bool) {
        guard var doc = document else { return }
        let selectedID = doc.collages.indices.contains(selectedItem) ? doc.collages[selectedItem].id : nil
        record(L("Ordenar collages"))
        moveItem(&doc.collages, moved: moved, to: target, after: after)
        commit(doc, analyze: false)
        if let selectedID, let index = doc.collages.firstIndex(where: { $0.id == selectedID }) { selectedItem = index }
    }

    func setLocked(_ locked: Bool, item index: Int) {
        guard var doc = document, doc.collages.indices.contains(index), doc.collages[index].locked != locked else { return }
        record(locked ? L("Poner candado") : L("Quitar candado"))
        doc.collages[index].locked = locked
        commit(doc, analyze: false)
    }

    /// «Respetar los cortes» de todo el carrusel.
    func setRespectCuts(_ on: Bool) {
        guard var doc = document, doc.respectCuts != on else { return }
        record(L("Respetar los cortes"))
        doc.respectCuts = on
        commit(doc, analyze: false)
    }

    /// «Respetar los cortes» de un tramo (`nil` = lo de todo el carrusel).
    func setRespectCuts(_ on: Bool?, item index: Int) {
        guard var doc = document, doc.collages.indices.contains(index), doc.collages[index].respectCuts != on else { return }
        record(L("Respetar los cortes"))
        doc.collages[index].respectCuts = on
        commit(doc, analyze: false)
    }

    func setStretch(_ stretch: Bool, item index: Int) {
        guard var doc = document, doc.collages.indices.contains(index), doc.collages[index].stretch != stretch else { return }
        record(L("Estirar"))
        doc.collages[index].stretch = stretch
        commit(doc, analyze: false)
    }

    // MARK: - Guías

    /// Deja las casillas de un collage como quedaron al soltar una guía (se puede deshacer).
    func setAdjustedCells(_ cells: [CollageCell], item index: Int) {
        guard var doc = document, doc.collages.indices.contains(index), doc.collages[index].adjustedCells != cells else { return }
        record(L("Mover una guía"))
        doc.collages[index].adjustedCells = cells
        commit(doc, analyze: false)
    }

    /// Quita lo movido a mano: vuelve a las casillas de la plantilla (y a ajustarse solas).
    func resetAdjustedCells(item index: Int) {
        guard var doc = document, doc.collages.indices.contains(index), doc.collages[index].isAdjusted else { return }
        record(L("Volver a la plantilla"))
        doc.collages[index].adjustedCells = nil
        commit(doc, analyze: false)
    }

    // MARK: - Libre

    /// Pasa el collage a libre: cada casilla, un marco suelto donde se veía.
    func makeFree(item index: Int) {
        guard var doc = document, doc.collages.indices.contains(index), !doc.collages[index].isFree,
              let drawn = rows.first(where: { $0.id == doc.collages[index].id })?.template else { return }
        record(L("Pasar a libre"))
        doc.makeFree(at: index, drawn: drawn)
        commit(doc, analyze: false)
    }

    /// Una foto de la lista soltada en un hueco del libre: marco nuevo ahí (centrado en `center`).
    func addFrame(_ photo: String, item index: Int, center: CGPoint) {
        guard var doc = document, doc.collages.indices.contains(index), doc.collages[index].isFree else { return }
        record(L("Añadir marco"))
        doc.addFrame(photo: photo, to: index, center: center, photoAspect: photoAspect(photo) ?? 1.5)
        commit(doc)
        selectedItem = index
        selectedCell = doc.collages[index].photos.count - 1
    }

    /// Mueve o estira un marco. Los pasos seguidos (al arrastrar) se juntan en uno para deshacer.
    func setFrame(_ rect: CGRect, item index: Int, frame: Int) {
        guard var doc = document, doc.collages.indices.contains(index), let base = doc.collages[index].template else { return }
        record(L("Mover marco"))
        doc.collages[index].setFrame(rect, at: frame, canvasAspect: base.aspectRatio)
        commit(doc, analyze: false)
    }

    /// Quita el marco elegido (su foto vuelve a la lista).
    func removeSelectedFrame() {
        guard var doc = document, doc.collages.indices.contains(selectedItem), doc.collages[selectedItem].isFree,
              let cell = selectedCell else { return }
        record(L("Quitar marco"))
        doc.collages[selectedItem].removeFrame(at: cell)
        commit(doc, analyze: false)
        selectedCell = nil
    }

    /// «Traer delante» o «Llevar detrás» el marco elegido.
    func restackSelected(toFront: Bool) {
        guard var doc = document, doc.collages.indices.contains(selectedItem), let cell = selectedCell else { return }
        record(toFront ? L("Traer delante") : L("Llevar detrás"))
        let place = doc.collages[selectedItem].restack(cell, toFront: toFront)
        commit(doc, analyze: false)
        selectedCell = place
    }

    /// Marco blanco y sombra del marco elegido.
    func setFramed(_ framed: Bool) {
        guard var doc = document, doc.collages.indices.contains(selectedItem), let cell = selectedCell else { return }
        record(L("Marco y sombra"))
        doc.collages[selectedItem].setFramed(framed, at: cell)
        commit(doc, analyze: false)
    }

    // MARK: - Recomponer

    /// Plantillas para componer: las marcadas o, si no hay ninguna, las de rejilla de 1 a 4 fotos.
    /// En un carrusel, los tramos marcados (guardados sin formato) o, si no hay, todos los del formato.
    private func templates(_ doc: CollageDocument) -> [CollageTemplate] {
        let selected = doc.compose.selectedTemplates ?? []
        if let format = doc.carouselFormat {
            let all = CarouselTemplates.templates(for: format)
            let chosen = all.filter { selected.contains(CarouselTemplates.baseID(of: $0)) }
            return chosen.isEmpty ? all : chosen
        }
        // En el slideshow, solo las marcadas de la proporción del vídeo.
        let chosen = selected.compactMap(CollageTemplates.template(id:)).filter { fixedAspectLabel == nil || $0.aspectLabel == fixedAspectLabel }
        return chosen.isEmpty ? (embeddedDefaultTemplates?() ?? Self.defaultTemplates) : chosen
    }

    /// Cambia el formato del carrusel: cada tramo pasa al mismo tramo del formato nuevo.
    func changeFormat(_ format: CarouselFormat) {
        guard var doc = document, doc.isCarousel, doc.carouselFormat != format else { return }
        record(L("Cambiar el formato"))
        doc.changeFormat(to: format)
        commit(doc, analyze: false)
    }

    /// En un carrusel, si con este cambio se pasaría de 10 diapositivas (`extra` de más), avisa y no deja.
    private func fitsInCarousel(_ doc: CollageDocument, extra: Int) -> Bool {
        guard doc.isCarousel, doc.slideCount + extra > Carousel.maxSlides else { return true }
        lastError = L("Un carrusel tiene como mucho \(Carousel.maxSlides) diapositivas: ese tramo no cabe.")
        return false
    }

    /// «Componer» o «Aleatorio» desde el principio (los collages con candado se quedan).
    func composeAll(mode: ComposeMode) {
        recompose(from: 0, adding: [], mode: mode, action: mode == .random ? L("Aleatorio") : L("Componer"))
    }

    /// Reparte de nuevo las fotos de los collages sin candado desde `start` (más las de `adding`)
    /// con la forma de componer del collage: al azar, o según el contenido (analiza las fotos y
    /// puede tardar). Las que no completen un collage se quedan fuera.
    func recompose(from start: Int, adding: [String], mode: ComposeMode? = nil, action: String?) {
        guard let doc = document, let base = window?.sourceFolder else { return }
        if let action { record(action) }
        let pool = doc.recomposePool(from: start, adding: adding, list: photoList)
        let urls = pool.map { AlbumPhotoRef.url($0, base: base) }
        let refByURL = Dictionary(zip(urls, pool), uniquingKeysWith: { a, _ in a })
        let templates = templates(doc)
        let fitGap = doc.fitGap
        let respectCuts = doc.isCarousel && doc.respectCuts
        let mode = mode ?? doc.compose.mode.flatMap(ComposeMode.init(rawValue:)) ?? .random
        composeTask?.cancel()
        composeProgress = nil
        revision += 1
        let current = revision
        // Cada collage nuevo con sus fotos (en el orden en que vienen) y su plantilla.
        func items(_ sequence: [(templateID: String, files: [URL])]) -> [CollageItem] {
            sequence.map { CollageItem(templateID: $0.templateID, photos: $0.files.map { refByURL[$0] }) }
        }
        guard mode == .content else {
            let rows = CollageRenderer.group(files: urls, templates: templates, mode: .random, fitGap: fitGap, respectCuts: respectCuts).rows
            apply(items(rows.map { ($0.template.id, $0.files) }), from: start)
            return
        }
        let allowReorder = doc.compose.allowReorder ?? false
        composeProgress = ComposeProgress(done: 0, total: urls.count)
        let job = UUID()
        composeJob = job
        composeTask = Task { [weak self, detector] in
            // Al acabar (bien, cancelado o pisado por otro cambio), fuera el progreso si sigue siendo este.
            defer { if self?.composeJob == job { self?.composeProgress = nil; self?.composeTask = nil } }
            do {
                let result = try await ContentComposition.compose(files: urls, templates: templates, allowReorder: allowReorder,
                                                                  detector: detector, fitGap: fitGap, respectCuts: respectCuts) { done in
                    guard self?.revision == current else { return }
                    self?.composeProgress = ComposeProgress(done: done, total: urls.count)
                }
                guard let self, self.revision == current else { return }
                // El orden devuelto va collage a collage; las que sobran, al final (se quedan fuera).
                var queue = result.order[...]
                let sequence = result.sequence.compactMap { item -> (templateID: String, files: [URL])? in
                    guard let template = item.template, queue.count >= template.photos else { return nil }
                    let files = Array(queue.prefix(template.photos))
                    queue = queue.dropFirst(template.photos)
                    return (template.id, files)
                }
                self.apply(items(sequence), from: start)
            } catch {
                // Cancelado: se queda como estaba.
            }
        }
    }

    /// Coloca los collages recompuestos.
    private func apply(_ newItems: [CollageItem], from start: Int) {
        guard var doc = document else { return }
        doc.replaceUnlocked(from: start, with: newItems)
        // En un carrusel, lo que pase de 10 diapositivas se queda fuera, con aviso.
        let dropped = doc.limitSlides()
        if dropped > 0 {
            notice = L("\(dropped) fotos no caben en las \(Carousel.maxSlides) diapositivas del carrusel y se han quedado fuera.")
        }
        commit(doc)
        selectedItem = max(0, min(selectedItem, doc.collages.count - 1))
        selectedCell = nil
    }

    /// Cancela un «Componer según el contenido» en marcha.
    func cancelCompose() {
        composeTask?.cancel()
        composeTask = nil
        composeProgress = nil
        revision += 1
    }

    // MARK: - Encuadre automático

    /// Busca en segundo plano el encuadre (caras o lo más llamativo) de las fotos de los collages
    /// que aún no lo tienen, y de paso su sujeto y sus caras (para ‹ › y − N +). No es un cambio
    /// del usuario: no se deshace.
    private func analyzeFocus() {
        focusTask?.cancel()
        guard let doc = document, let base = window?.sourceFolder else { return }
        let pending = doc.photosInOrder.filter { doc.autoFocus[$0] == nil || doc.photoInfo[$0] == nil }
        guard !pending.isEmpty else { return }
        let collageName = name
        focusTask = Task { [weak self, detector] in
            for photo in pending {
                let result = await detector.focus(for: AlbumPhotoRef.url(photo, base: base), mode: .faces)
                guard !Task.isCancelled, let self, self.name == collageName, var doc = self.document else { return }
                doc.autoFocus[photo] = result.point
                doc.photoInfo[photo] = CollagePhotoInfo(subject: result.subject, faceCount: result.faceCount)
                self.document = doc
                self.scheduleSave()
            }
        }
    }

    // MARK: - Otras composiciones y número de fotos

    /// Lo que se sabe de estas fotos para puntuar plantillas.
    private func profiles(_ photos: [String], in doc: CollageDocument) -> [PhotoProfile] {
        photos.map { photo in
            let info = doc.photoInfo[photo]
            return PhotoProfile(aspectRatio: photoAspect(photo) ?? 1.5, subject: info?.subject, faceCount: info?.faceCount ?? 0)
        }
    }

    /// Las plantillas del mismo formato para estas fotos, de mejor a peor (se guardan mientras no
    /// cambien el collage, sus fotos o las opciones que puntúan).
    @ObservationIgnored private var rankedCache: (key: String, list: [CollageAlternatives.Candidate])?

    private func ranked(_ base: CollageTemplate, photos: [String], doc: CollageDocument, item: CollageItem) -> [CollageAlternatives.Candidate] {
        let fitGap = doc.fitGap(for: base)
        let cuts = doc.isCarousel && doc.respectsCuts(item)
        let key = "\(base.id)|\(base.aspectRatio)|\(photos.joined(separator: "/"))|\(fitGap ?? -1)|\(cuts)|\(photos.map { doc.photoInfo[$0] != nil })"
        if let cache = rankedCache, cache.key == key { return cache.list }
        let list = CollageAlternatives.ranked(CollageAlternatives.candidates(like: base, count: photos.count),
                                              profiles: profiles(photos, in: doc), fitGap: fitGap, respectCuts: cuts)
        rankedCache = (key, list)
        return list
    }

    /// Las otras composiciones del collage elegido y en cuál está (`nil` si no se puede: libre, sin
    /// fotos…). Para la fila: «‹ 3 de 12 ›».
    func compositions(item index: Int) -> (list: [CollageAlternatives.Candidate], current: Int?)? {
        guard let doc = document, doc.collages.indices.contains(index), !doc.collages[index].isFree,
              let base = doc.collages[index].template, !doc.collages[index].placedPhotos.isEmpty else { return nil }
        let item = doc.collages[index]
        let list = ranked(base, photos: item.placedPhotos, doc: doc, item: item)
        return (list, list.firstIndex { $0.template.id == item.templateID })
    }

    /// ‹ › : la composición anterior o la siguiente (da la vuelta).
    func stepComposition(_ step: Int, item index: Int) {
        guard let found = compositions(item: index), !found.list.isEmpty else { return }
        let count = found.list.count
        let next = found.current.map { (($0 + step) % count + count) % count } ?? (step > 0 ? 0 : count - 1)
        apply(found.list[next], item: index, photos: nil, action: L("Otra composición"))
    }

    /// Al azar: una composición distinta de la de ahora.
    func randomComposition(item index: Int) {
        guard let found = compositions(item: index) else { return }
        let others = found.list.indices.filter { $0 != found.current }
        guard let pick = others.randomElement() else { return }
        apply(found.list[pick], item: index, photos: nil, action: L("Composición al azar"))
    }

    /// La siguiente foto de la lista que no está en ningún collage, contando desde la última de este
    /// (da la vuelta a la lista).
    private func nextFreePhoto(after photos: [String], in doc: CollageDocument) -> String? {
        let list = photoList
        let used = doc.usedPhotos
        let start = photos.compactMap { list.firstIndex(of: $0) }.max().map { $0 + 1 } ?? 0
        let ordered = Array(list[min(start, list.count)...]) + Array(list[..<min(start, list.count)])
        return ordered.first { !used.contains($0) }
    }

    /// Qué haría − N + (la foto que entra o sale y la mejor plantilla), o `nil` si no se puede.
    private func countChange(_ delta: Int, item index: Int) -> (photos: [String], best: CollageAlternatives.Candidate)? {
        guard let doc = document, doc.collages.indices.contains(index), !doc.collages[index].isFree,
              let base = doc.collages[index].template else { return nil }
        let item = doc.collages[index]
        var photos = item.placedPhotos
        if delta > 0 {
            guard let next = nextFreePhoto(after: photos, in: doc) else { return nil }
            photos.append(next)
        } else {
            guard photos.count > 1 else { return nil }
            photos.removeLast()
        }
        // En un carrusel, el tramo no cambia de diapositivas (si no, podría pasarse de 10).
        guard let best = ranked(base, photos: photos, doc: doc, item: item).first else { return nil }
        return (photos, best)
    }

    func canChangePhotoCount(_ delta: Int, item index: Int) -> Bool {
        countChange(delta, item: index) != nil
    }

    /// − N + : una foto más (la siguiente libre de la lista) o una menos (la última vuelve a la
    /// lista), con la mejor plantilla de ese número de fotos y el mismo formato.
    func changePhotoCount(_ delta: Int, item index: Int) {
        guard let change = countChange(delta, item: index) else { return }
        apply(change.best, item: index, photos: change.photos, action: delta > 0 ? L("Una foto más") : L("Una foto menos"))
    }

    private func apply(_ candidate: CollageAlternatives.Candidate, item index: Int, photos: [String]?, action: String) {
        guard var doc = document else { return }
        record(action)
        doc.applyAlternative(candidate, photos: photos, at: index)
        commit(doc)
        selectedCell = nil
    }

    // MARK: - Generar

    /// Genera los collages (todos o solo el de la posición `only`) en `Collages/<nombre>/` como
    /// «Nombre 01.jpg», «02»…, por su sitio en la fila. Generando todos, las imágenes de la vez
    /// anterior que ya no tocan (collages quitados o vacíos) van a la Papelera.
    func generate(only: Int? = nil) {
        guard let window, let document, let name, let folder = outputFolder else { return }
        flushSave()
        if let format = document.carouselFormat {
            generateCarousel(format: format, name: name, folder: folder, window: window)
            return
        }
        let rows = rows
        let digits = max(2, String(rows.count).count)
        let options = document.settings.options
        let jobs: [(row: CollageRow, url: URL)] = rows.enumerated().compactMap { index, row in
            guard only == nil || only == index, row.emptyCells.count < row.template.photos else { return nil }
            return (row, folder.appendingPathComponent("\(name) \(String(format: "%0\(digits)d", index + 1))").appendingPathExtension("jpg"))
        }
        guard !jobs.isEmpty else { lastError = L("No hay ningún collage con fotos que generar."); return }
        let cleanUp = only == nil
        window.jobRunner.run(openURL: folder) { progress in
            var summary = BatchSummary()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (index, job) in jobs.enumerated() {
                try Task.checkCaobaCancellation()
                progress(.step(index, of: jobs.count, phase: .generatingCollage, file: job.url.lastPathComponent))
                do {
                    let image = try CollageRenderer.render(job.row, options: options)
                    try ImageWriter.write(image, to: job.url, encoding: ImageEncoding(format: .jpeg, quality: options.quality))
                    summary.processed += 1
                } catch let error as CaobaError where error == .cancelled {
                    throw error
                } catch {
                    summary.failures.append("\(job.url.lastPathComponent): \(error)")
                }
            }
            progress(.step(jobs.count, of: jobs.count, phase: .generatingCollage))
            if cleanUp { Self.trashOldOutputs(in: folder, name: name, keeping: Set(jobs.map(\.url.lastPathComponent))) }
            return summary
        }
    }

    /// Un carrusel con nombre: la panorámica cortada en diapositivas, «Nombre 01.jpg»… y «Nombre
    /// panorámica.jpg». Lo que sobre de la vez anterior va a la Papelera.
    private func generateCarousel(format: CarouselFormat, name: String, folder: URL, window: AppState) {
        let rows = rows
        let options = document?.settings.options ?? CollageOptions()
        guard rows.contains(where: { $0.emptyCells.count < $0.template.photos }) else {
            lastError = L("No hay ningún tramo con fotos que generar.")
            return
        }
        let panoramaWord = L("panorámica")
        window.jobRunner.run(openURL: folder) { progress in
            let written = try Carousel.generateNamed(rows, format: format, options: options, folder: folder, name: name,
                                                     panoramaWord: panoramaWord, progress: progress)
            Self.trashOldOutputs(in: folder, name: name, keeping: Set(written.map(\.lastPathComponent)))
            return BatchSummary(processed: written.count - 1)
        }
    }

    /// Manda a la Papelera las imágenes «Nombre NN.jpg» de la carpeta que no están en `keeping`.
    nonisolated private static func trashOldOutputs(in folder: URL, name: String, keeping: Set<String>) {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in items where url.pathExtension.lowercased() == "jpg" && !keeping.contains(url.lastPathComponent) {
            let stem = url.deletingPathExtension().lastPathComponent
            guard stem.hasPrefix(name + " "), Int(stem.dropFirst(name.count + 1)) != nil else { continue }
            try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }

    // MARK: - Deshacer (con el deshacer de la ventana: ⌘Z, ⇧⌘Z y Edición › Deshacer)

    /// El deshacer de la ventana (lo pone la vista). Guarda hasta 50 pasos.
    @ObservationIgnored weak var undoManager: UndoManager? {
        didSet { undoManager?.levelsOfUndo = 50 }
    }
    /// Sube con cada paso, deshacer o rehacer, para que los botones ↶ ↷ se refresquen.
    private(set) var undoToken = 0
    /// Último paso apuntado, para juntar en uno los cambios seguidos de lo mismo (arrastrar un encuadre).
    @ObservationIgnored private var lastRecord: (action: String, date: Date)?

    /// Apunta un paso antes de cambiar el collage. El encuadre automático no cuenta.
    private func record(_ action: String) {
        guard let undoManager, let before = document else { return }
        if let last = lastRecord, last.action == action, Date().timeIntervalSince(last.date) < 1, undoManager.canUndo {
            lastRecord = (action, Date())
            return
        }
        lastRecord = (action, Date())
        register(before, action: action, collage: name)
        undoToken += 1
    }

    private func register(_ state: CollageDocument, action: String, collage: String?) {
        undoManager?.registerUndo(withTarget: self) { workspace in
            MainActor.assumeIsolated { workspace.restore(state, action: action, collage: collage) }
        }
        undoManager?.setActionName(action)
    }

    /// Vuelve a un estado guardado (sin tocar los encuadres automáticos ya calculados) y deja el de
    /// ahora para rehacer.
    private func restore(_ state: CollageDocument, action: String, collage: String?) {
        guard name == collage, let current = document else { return }
        register(current, action: action, collage: collage)
        cancelCompose()
        lastRecord = nil
        var doc = state
        doc.autoFocus = current.autoFocus.merging(state.autoFocus) { a, _ in a }
        document = doc
        selectedItem = max(0, min(selectedItem, doc.collages.count - 1))
        selectedCell = nil
        scheduleSave()
        undoToken += 1
    }

    func undo() { undoManager?.undo() }
    func redo() { undoManager?.redo() }

    /// Olvida el historial (al abrir otro collage o cambiar de carpeta).
    func clearUndo() {
        undoManager?.removeAllActions(withTarget: self)
        lastRecord = nil
        undoToken += 1
    }

    // MARK: - Guardado

    /// Deja el documento cambiado, lo guarda en un momento y busca el encuadre de las fotos nuevas.
    private func commit(_ doc: CollageDocument, analyze: Bool = true) {
        revision += 1
        document = doc
        scheduleSave()
        if analyze { analyzeFocus() }
    }

    private func scheduleSave() {
        // Incrustado: el slideshow se entera ya (y él guarda y apunta el deshacer).
        if let embeddedChange, let document {
            var doc = document
            doc.order = list(of: doc)
            embeddedChange(doc)
            return
        }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.flushSave()
        }
    }

    /// Guarda ya lo pendiente (al cambiar de collage o de carpeta).
    func flushSave() {
        saveTask?.cancel()
        saveTask = nil
        guard let document, let name else { return }
        write(document, as: name)
    }

    private func write(_ doc: CollageDocument, as collageName: String) {
        guard let library else { return }
        var doc = doc
        // Se guarda la lista tal como se ve (con las fotos nuevas de la carpeta en su sitio).
        doc.order = list(of: doc)
        do {
            try doc.save(to: library.file(of: collageName))
        } catch {
            lastError = L("No se puede guardar el collage: \(error.localizedDescription)")
        }
    }
}

extension CollageWorkspace: PhotoListModel {}
