import Foundation
import Observation
import CaobaCore

/// La lista de fotos del Contact Sheet de una ventana: la misma lista que Álbum, Collage y
/// Slideshow (`PhotoListModel`), con las fotos que entran en la hoja (check verde) y las que no
/// (fondo rojo), y la foto marcada en la previsualización.
///
/// Se guarda en la sección `contactSheet` del `.caoba` de la carpeta de fotos, también con una
/// carpeta suelta. Sin nada guardado, la lista sigue a la carpeta y entran todas.
///
/// El orden funciona como en el Slideshow: la hoja va en el orden de la lista (nombre o fecha de
/// disparo); mover fotos en la hoja lo deja en «manual», y elegir nombre o fecha lo deshace.
@MainActor
@Observable
final class ContactSheetWorkspace {
    /// La ventana dueña (la pone `AppState` al crearse).
    @ObservationIgnored weak var window: AppState?

    /// Lo guardado: fotos, orden, cuáles no entran y de dónde salen.
    private(set) var state = SlideshowPhotoList()
    /// La lista tal como se ve, ya ordenada.
    private(set) var photoList: [String] = []
    private(set) var missingPhotos: Set<String> = []
    /// La carpeta de fotos cuyo `.caoba` se usa.
    private(set) var folder: URL?
    /// Formato y fecha de las fotos de la lista que no son de la carpeta de la ventana.
    @ObservationIgnored private var otherFiles: [String: ScannedFile] = [:]

    /// La foto marcada en la hoja (con borde); la lista va hasta ella.
    var selectedPhoto: String?
    /// Sube cada vez que se marca una foto: la lista va hasta ella aunque ya fuera la marcada.
    var cellTapCount = 0
    /// La lista tiene el foco (Borrar es para ella y no para la hoja).
    var listFocused = false
    /// Algo que no se pudo hacer (copiar una foto, guardar), para el aviso.
    var lastError: String?

    /// El deshacer de la ventana (lo pone la vista). Cada cambio de la lista apunta cómo estaba antes.
    @ObservationIgnored weak var undoManager: UndoManager? {
        didSet { undoManager?.levelsOfUndo = 50 }
    }
    /// Sube con cada cambio, deshacer o rehacer: los botones de deshacer miran aquí para ponerse al día.
    private(set) var undoToken = 0
    /// La lista tal como quedó tras el último cambio: es lo que se apunta para deshacer el siguiente.
    @ObservationIgnored private var committed = SlideshowPhotoList()

    // MARK: - La carpeta

    /// La ventana ha cambiado de carpeta o la ha vuelto a leer.
    func folderChanged() {
        let source = window?.sourceFolder
        if source != folder {
            folder = source
            otherFiles = [:]
            selectedPhoto = nil
            state = source.flatMap { ContactSheetList.load(from: $0)?.list } ?? SlideshowPhotoList()
            startHistory()
        }
        refresh()
    }

    /// Tras «Reiniciar» la carpeta: la lista vuelve a ser la carpeta entera.
    func configReset() {
        state = SlideshowPhotoList()
        selectedPhoto = nil
        startHistory()
        refresh()
    }

    // MARK: - Lo que entra en la hoja

    /// Las fotos que no entran en la hoja (siguen en la lista).
    var excludedPhotos: Set<String> { Set(state.excluded ?? []) }

    /// Las fotos de la hoja, en su orden (sin las que faltan en el disco).
    var sheetPhotos: [String] {
        let out = excludedPhotos
        return photoList.filter { !out.contains($0) && !missingPhotos.contains($0) }
    }

    /// Los ficheros de la hoja, para «Generar».
    var sheetURLs: [URL] { sheetPhotos.compactMap(url(of:)) }

    /// Ancho entre alto de una foto (con su orientación), para la masonry de la previsualización.
    func aspect(of photo: String) -> Double {
        guard let size = scannedFiles[photo]?.size, size.height > 0 else { return 1 }
        return Double(size.width) / Double(size.height)
    }

    /// Marcar una foto de la hoja (pulsándola en la hoja): la lista va hasta ella.
    func mark(_ photo: String?) {
        selectedPhoto = photo
        cellTapCount += 1
    }

    /// Mete o saca una foto de la hoja sin sacarla de la lista.
    func setInSheet(_ photo: String, _ inSheet: Bool) {
        var out = state.excluded ?? []
        out.removeAll { $0 == photo }
        if !inSheet { out.append(photo) }
        state.excluded = out.isEmpty ? nil : out
        if !inSheet, selectedPhoto == photo { selectedPhoto = nil }
        changed(inSheet ? L("Meter en la hoja") : L("Quitar de la hoja"))
    }

    /// Soltar una foto en la hoja, delante (o detrás, con `after`) de otra; con `target` `nil`, al
    /// final. Si estaba fuera de la hoja, entra. La lista queda en orden manual y la foto, marcada.
    func move(_ photo: String, to target: String?, after: Bool) {
        guard photo != target, photoList.contains(photo) else { return }
        let rest = photoList.filter { $0 != photo }
        var before = target
        if after, let target, let index = rest.firstIndex(of: target) {
            // Detrás de `target` es delante de la siguiente foto de la hoja (o al final).
            let out = excludedPhotos
            before = rest[(index + 1)...].first { !out.contains($0) }
        }
        state.order = ContactSheetList.move(photo, before: before, in: photoList)
        state.sort = .manual
        var out = state.excluded ?? []
        out.removeAll { $0 == photo }
        state.excluded = out.isEmpty ? nil : out
        selectedPhoto = photo
        changed(L("Mover la foto"))
    }

    /// Soltar una foto encima de otra de la hoja. Si venía de la propia hoja, se cambian de sitio;
    /// si venía de la lista, ocupa su sitio y la de antes sale de la hoja (sigue en la lista). La
    /// lista queda en orden manual y la foto soltada, marcada.
    func replace(_ target: String, with photo: String, fromSheet: Bool) {
        guard photo != target, photoList.contains(photo), photoList.contains(target) else { return }
        let photoWasIn = !excludedPhotos.contains(photo)
        state.order = ContactSheetList.replace(target, with: photo, in: photoList)
        state.sort = .manual
        var out = state.excluded ?? []
        out.removeAll { $0 == photo }
        // Desde la lista, la de antes sale; si la soltada ya estaba en la hoja, es un cambio de sitio.
        if !(fromSheet || photoWasIn) { out.append(target) }
        state.excluded = out.isEmpty ? nil : out
        selectedPhoto = photo
        changed(fromSheet || photoWasIn ? L("Cambiar de sitio") : L("Reemplazar la foto"))
    }

    // MARK: - Deshacer

    func undo() { undoManager?.undo() }
    func redo() { undoManager?.redo() }

    /// Empieza el historial de cero (otra carpeta, «Reiniciar»): lo de antes era de otra lista.
    private func startHistory() {
        undoManager?.removeAllActions(withTarget: self)
        committed = state
        undoToken += 1
    }

    /// Apunta cómo estaba la lista antes de este cambio, para deshacerlo (y, al deshacer, para rehacerlo).
    private func registerUndo(_ action: String) {
        let before = committed
        committed = state
        guard let undoManager, before != state else { return }
        undoManager.registerUndo(withTarget: self) { workspace in workspace.restore(before, action: action) }
        undoManager.setActionName(action)
    }

    /// Vuelve a una lista apuntada (deshacer o rehacer) y la guarda.
    private func restore(_ snapshot: SlideshowPhotoList, action: String) {
        state = snapshot
        changed(action)
    }

    // MARK: - Montar y guardar

    /// Vuelve a montar la lista con su orden y apunta las fotos que faltan.
    private func refresh() {
        let folderNames = window?.files.map(\.name) ?? []
        let list = AlbumOrder.list(order: state.order, photos: [], folder: state.followsFolder ? folderNames : state.order)
        scanOtherFiles(list, inFolder: Set(folderNames))
        let sorted: [String]
        switch state.sort {
        case .manual: sorted = list
        case .name: sorted = list.sorted(by: AlbumOrder.byName)
        case .date:
            let files = scannedFiles
            let date = { (photo: String) in files[photo]?.captureDate ?? .distantPast }
            sorted = list.sorted { a, b in
                let da = date(a), db = date(b)
                return da != db ? da < db : AlbumOrder.byName(a, b)
            }
        }
        if sorted != photoList { photoList = sorted }
        if let selectedPhoto, !sheetPhotos.contains(selectedPhoto) { self.selectedPhoto = nil }
    }

    /// Tras cambiar algo: se apunta para deshacer, se monta otra vez y se guarda en el `.caoba`.
    private func changed(_ action: String) {
        registerUndo(action)
        undoToken += 1
        refresh()
        guard let folder else { return }
        do {
            try ContactSheetList(list: state).save(in: folder)
            window?.markFolderConfigSaved()
        } catch {
            lastError = L("No se puede guardar la lista del Contact Sheet: \(error.localizedDescription)")
        }
    }

    /// Lee las fotos de la lista que no son de la carpeta de la ventana y apunta las que no están.
    private func scanOtherFiles(_ list: [String], inFolder: Set<String>) {
        guard let base = folder else { return }
        var missing = Set<String>()
        for photo in list where !inFolder.contains(photo) {
            if otherFiles[photo] == nil, let file = FolderScanner.scanFile(AlbumPhotoRef.url(photo, base: base)) { otherFiles[photo] = file }
            if otherFiles[photo] == nil { missing.insert(photo) }
        }
        if missing != missingPhotos { missingPhotos = missing }
    }

    /// Formato y fecha de cada foto: las de la carpeta de la ventana y las de otras carpetas.
    private var scannedFiles: [String: ScannedFile] {
        Dictionary((window?.files ?? []).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
            .merging(otherFiles) { a, _ in a }
    }

    /// La carpeta de la sesión (o la carpeta suelta): las fotos de dentro se guardan con su ruta
    /// relativa y las de fuera, con la completa.
    private var listFiles: PhotoListFiles? {
        guard let window, let base = folder else { return nil }
        let layout = window.sessions.layout
        let root = layout.session(containing: base)?.folder ?? base
        return PhotoListFiles(base: base, root: root)
    }
}

// MARK: - PhotoListModel

extension ContactSheetWorkspace: PhotoListModel {
    var usedPhotos: Set<String> { Set(photoList).subtracting(excludedPhotos) }
    var listOrigin: AlbumListOrigin? { state.followsFolder ? .sessionJPG : state.origin }
    var listFollowsFolder: Bool { state.followsFolder }
    var listSortByDate: Bool { state.sort == .date }
    var listSortManual: Bool { state.sort == .manual }
    var isListBusy: Bool { false }

    func url(of photo: String) -> URL? {
        folder.map { AlbumPhotoRef.url(photo, base: $0) }
    }

    /// Pulsar una foto de la lista: si no estaba en la hoja, entra; y queda marcada en la hoja.
    func pick(_ photo: String) {
        if excludedPhotos.contains(photo) { setInSheet(photo, true) }
        guard sheetPhotos.contains(photo) else { return }
        selectedPhoto = photo
    }

    /// Meter o sacar de la hoja (clic derecho, Borrar y el visor); la foto sigue en la lista.
    func toggle(_ photo: String) { setInSheet(photo, excludedPhotos.contains(photo)) }

    /// «Todas» mete todas en la hoja; «Ninguna», si ya estaban todas, las saca.
    func toggleAll() {
        let allIn = !photoList.isEmpty && excludedPhotos.isDisjoint(with: photoList)
        state.excluded = allIn ? photoList : nil
        if allIn { selectedPhoto = nil }
        changed(allIn ? L("Ninguna") : L("Todas"))
    }

    func removeFromList(_ photos: [String]) {
        guard !photos.isEmpty else { return }
        let gone = Set(photos)
        state.order = photoList.filter { !gone.contains($0) }
        let out = (state.excluded ?? []).filter { !gone.contains($0) }
        state.excluded = out.isEmpty ? nil : out
        state.origin = state.followsFolder ? .sessionJPG : state.origin
        state.followsFolder = false
        if let selectedPhoto, gone.contains(selectedPhoto) { self.selectedPhoto = nil }
        changed(L("Quitar de la lista"))
    }

    func clearList() {
        state.order = []
        state.excluded = nil
        state.followsFolder = false
        state.origin = nil
        selectedPhoto = nil
        changed(L("Vaciar la lista"))
    }

    /// La lista vuelve a ser la carpeta (y a seguirla). Las fotos de otras carpetas salen.
    func followSessionJPG() {
        let inFolder = Set(window?.files.map(\.name) ?? [])
        state.order = photoList.filter(inFolder.contains)
        state.followsFolder = true
        state.origin = nil
        changed(L("Volver a los JPG de la sesión"))
    }

    /// Por nombre o por fecha de disparo (y deja de ser manual).
    func sortList(byDate: Bool) {
        let wanted: SlideshowPhotoList.Sort = byDate ? .date : .name
        guard state.sort != wanted else { return }
        state.sort = wanted
        changed(L("Ordenar la lista"))
    }

    /// Mete fotos en la lista (sumándolas o sustituyéndola). Con `include`, entran también en la
    /// hoja; si no, las nuevas quedan fuera (en rojo).
    func addToList(_ photos: [String], replace: Bool, include: Bool, origin: AlbumListOrigin) {
        var seen = Set<String>()
        let incoming = photos.filter { seen.insert($0).inserted }
        let current = photoList
        let previous = listOrigin
        let known = Set(current)
        let addsNew = !Set(incoming).isSubset(of: known)
        state.order = replace ? incoming : current + incoming.filter { !known.contains($0) }
        let incomingSet = Set(incoming)
        var out = replace ? [] : (state.excluded ?? [])
        if include {
            out.removeAll { incomingSet.contains($0) }
        } else {
            out += incoming.filter { replace || !known.contains($0) }
        }
        state.excluded = out.isEmpty ? nil : out
        state.followsFolder = false
        state.origin = replace || current.isEmpty || previous == origin ? origin : (addsNew ? .mixed : previous)
        changed(L("Cargar fotos"))
    }

    func photos(inFolder folder: URL) -> [String] { listFiles.map { $0.photos(inFolder: folder) } ?? [] }
    func tags(inFolder folder: URL) -> [FinderTag] { PhotoListFiles.tags(inFolder: folder) }
    func photos(inFolder folder: URL, tag: String) -> [String] { listFiles.map { $0.photos(inFolder: folder, tag: tag) } ?? [] }

    /// No hay carpeta propia donde copiar: las fotos de fuera se enlazan siempre, así que el
    /// diálogo de cargar no pregunta.
    func outsideSession(_ urls: [URL]) -> [URL] { [] }

    func importFiles(_ urls: [URL], copy: Bool) -> [String] {
        listFiles.map { $0.importFiles(urls, copy: false, into: nil).photos } ?? []
    }
}
