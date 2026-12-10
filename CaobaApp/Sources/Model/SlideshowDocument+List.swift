import Foundation
import CaobaCore

/// La lista de fotos del slideshow, la misma que la del álbum y el Collage (`PhotoListModel`):
/// cargar de una carpeta o por etiqueta, seguir a los JPG de la sesión, ordenar por nombre o fecha.
///
/// En un slideshow de Fotos el vídeo son las fotos de la lista, en su orden, menos las quitadas
/// con la × del timeline: esas siguen en la lista (con fondo rojo) y se vuelven a meter pulsándolas. En uno de Collages la lista es la del editor
/// del Collage incrustado (`collageEditor`, la reserva), y es él quien hace de `PhotoListModel`.
extension SlideshowDocument: PhotoListModel {
    // MARK: - La lista

    /// Vuelve a montar la lista (con su orden) y lo que entra en el vídeo. Se llama al abrir el
    /// slideshow, al cambiar la lista y cuando la ventana vuelve a leer la carpeta.
    func refreshList() {
        // En Collages, la lista es la del editor del Collage (la reserva): aquí solo se copia.
        if mode == .collage, collageEditor.isEmbedded {
            collageEditor.scanOtherFiles()
            let list = collageEditor.photoList
            if list != photoList { photoList = list }
            let missing = collageEditor.missingPhotos
            if missing != missingPhotos { missingPhotos = missing }
            let urls = list.filter { !missing.contains($0) }.compactMap(url(of:))
            if urls != files { files = urls }
            return
        }
        let state = photoListState
        let folder = app.files.map(\.name)
        let list = AlbumOrder.list(order: state.order, photos: [], folder: state.followsFolder ? folder : state.order)
        let sorted: [String]
        switch state.sort {
        case .manual: sorted = list
        case .name: sorted = list.sorted(by: AlbumOrder.byName)
        case .date:
            let files = folderFiles
            let date = { (photo: String) in files[photo]?.captureDate ?? .distantPast }
            sorted = list.sorted { a, b in
                let da = date(a), db = date(b)
                return da != db ? da < db : AlbumOrder.byName(a, b)
            }
        }
        if sorted != photoList { photoList = sorted }
        scanOtherFiles()
        let out = excludedPhotos
        let urls = sorted.filter { !missingPhotos.contains($0) && !out.contains($0) }.compactMap(url(of:))
        if urls != files { files = urls }
    }

    /// Las fotos de la lista que no entran en el vídeo.
    var excludedPhotos: Set<String> { Set(photoListState.excluded ?? []) }

    /// Mete o saca una foto del vídeo sin sacarla de la lista.
    func setInVideo(_ photo: String, _ inVideo: Bool) {
        var out = photoListState.excluded ?? []
        out.removeAll { $0 == photo }
        if !inVideo { out.append(photo) }
        photoListState.excluded = out.isEmpty ? nil : out
        if !inVideo, selectedPhoto == photo { selection = .none }
        listChanged()
    }

    /// Tras cambiar la lista: se monta otra vez y se guarda.
    private func listChanged() {
        refreshList()
        scheduleSave()
    }

    /// Formato y fecha de cada foto: las de la carpeta de la ventana y las de otras carpetas.
    private var folderFiles: [String: ScannedFile] {
        Dictionary(app.files.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
            .merging(otherFiles) { a, _ in a }
    }

    /// Lee las fotos de la lista que no son de la carpeta de la ventana y apunta las que no están.
    private func scanOtherFiles() {
        guard let base = app.sourceFolder else { return }
        let inFolder = Set(app.files.map(\.name))
        var missing = Set<String>()
        for photo in Set(photoListState.order + photoList) where !inFolder.contains(photo) {
            if otherFiles[photo] == nil, let file = FolderScanner.scanFile(AlbumPhotoRef.url(photo, base: base)) { otherFiles[photo] = file }
            if otherFiles[photo] == nil { missing.insert(photo) }
        }
        if missing != missingPhotos { missingPhotos = missing }
    }

    /// La foto de la lista que corresponde a un elemento del timeline (que va por nombre de fichero).
    func photoRef(for name: String) -> String? {
        photoList.first { $0 == name } ?? photoList.first { URL(fileURLWithPath: $0).lastPathComponent == name }
    }

    /// Orden hecho a mano (arrastrando en el timeline): la lista pasa a orden manual.
    func setManualOrder(_ order: [String]) {
        photoListState.order = order
        photoListState.sort = .manual
        listChanged()
    }

    /// El orden que deja «Componer según el contenido» (puede reordenar las fotos).
    func reorderList(to urls: [URL]) {
        let refs = urls.compactMap { photoRef(for: $0.lastPathComponent) }
        let rest = photoList.filter { !Set(refs).contains($0) }
        setManualOrder(refs + rest)
    }

    /// Mueve una foto delante (o detrás, con `after`) de otra (soltándola en el timeline). La
    /// lista queda en orden manual. Si venía de la lista y estaba quitada, entra en el vídeo
    /// (sale su frame) y queda elegida.
    func movePhoto(_ moved: String, to target: String, after: Bool) {
        guard let from = photoRef(for: moved), let to = photoRef(for: target), from != to else { return }
        var order = photoList
        order.removeAll { $0 == from }
        guard let index = order.firstIndex(of: to) else { return }
        order.insert(from, at: after ? index + 1 : index)
        let wasOut = includeInVideo(from)
        setManualOrder(order)
        if wasOut { selection = .photo(URL(fileURLWithPath: from).lastPathComponent) }
    }

    /// Quita una foto de las quitadas sin montar la lista (lo hace quien llama). Devuelve si lo estaba.
    @discardableResult
    private func includeInVideo(_ photo: String) -> Bool {
        guard var out = photoListState.excluded, out.contains(photo) else { return false }
        out.removeAll { $0 == photo }
        photoListState.excluded = out.isEmpty ? nil : out
        return true
    }

    /// Soltar una foto sobre otra (en el frame grande): se cambian el sitio. Cada una se lleva sus
    /// ajustes, que van por nombre de fichero. La lista queda en orden manual. La que se suelta
    /// (`a`), si estaba quitada, entra en el vídeo.
    func swapPhotos(_ a: String, _ b: String) {
        var order = photoList
        guard a != b, let i = order.firstIndex(of: a), let j = order.firstIndex(of: b) else { return }
        order.swapAt(i, j)
        includeInVideo(a)
        setManualOrder(order)
    }

    /// Lo que llega al soltar algo sobre una foto del vídeo: una foto de la lista (`list:<ruta>`)
    /// o una tarjeta del timeline (`photo:<nombre>`). Devuelve la foto de la lista.
    func droppedPhoto(_ payload: String) -> String? {
        if payload.hasPrefix("list:") { return photoRef(for: URL(fileURLWithPath: String(payload.dropFirst(5))).lastPathComponent) }
        if payload.hasPrefix("photo:") { return photoRef(for: String(payload.dropFirst(6))) }
        return nil
    }

    // MARK: - Recomponer (fecha + variedad)

    /// Ordena la lista por fecha de disparo sin dejar seguidas dos fotos casi iguales y alternando
    /// horizontales y verticales cuando se pueda (`SlideshowRecompose`). Primero analiza las
    /// fotos (se ve el avance y se puede cancelar); al acabar, la lista queda en orden manual.
    func recompose() {
        recomposeTask?.cancel()
        let list = photoList.filter { !missingPhotos.contains($0) }
        let files = folderFiles
        let photos = list.map { ref in
            SlideshowRecompose.Photo(id: ref, date: files[ref]?.captureDate, isLandscape: files[ref]?.size?.isLandscape)
        }
        let urls = list.compactMap(url(of:))
        guard photos.count > 1, urls.count == photos.count else { return }
        composeProgress = ComposeProgress(done: 0, total: photos.count)
        // El avance llega desde el análisis (fuera del hilo principal) y se pinta en él.
        let report: @Sendable (Int) -> Void = { [weak self] done in
            Task { @MainActor [weak self] in
                guard let self, self.composeProgress != nil else { return }
                self.composeProgress = ComposeProgress(done: done, total: photos.count)
            }
        }
        recomposeTask = Task { [weak self] in
            do {
                let similarity = try await SlideshowRecompose.analyze(photos, urls: urls, progress: report)
                try Task.checkCancellation()
                let order = SlideshowRecompose.order(photos, similarity: similarity)
                guard let self else { return }
                // Las que no se pudieron analizar (no se encuentran) se quedan al final.
                self.setManualOrder(order + self.photoList.filter { !Set(order).contains($0) })
            } catch {
                // Cancelado: se deja todo como estaba.
            }
            self?.composeProgress = nil
            self?.recomposeTask = nil
        }
    }

    func cancelRecompose() {
        recomposeTask?.cancel()
        recomposeTask = nil
        composeProgress = nil
    }

    /// La carpeta de la sesión: la de encima de `Slideshows` (o la carpeta suelta).
    private var sessionRoot: URL? {
        fileURL?.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() ?? app.sourceFolder
    }

    private var listFiles: PhotoListFiles? {
        guard let base = app.sourceFolder, let root = sessionRoot else { return nil }
        return PhotoListFiles(base: base, root: root)
    }

    // MARK: - PhotoListModel

    /// En Fotos, lo de la lista que no se ha quitado; en Collages, lo que ya tiene collage.
    var usedPhotos: Set<String> {
        guard mode == .collage else { return Set(photoList).subtracting(excludedPhotos) }
        let used = Set(rows.flatMap(\.files).map(\.lastPathComponent))
        return Set(photoList.filter { used.contains(URL(fileURLWithPath: $0).lastPathComponent) })
    }

    var listOrigin: AlbumListOrigin? { photoListState.followsFolder ? .sessionJPG : photoListState.origin }
    var listFollowsFolder: Bool { photoListState.followsFolder }
    var listSortByDate: Bool { photoListState.sort == .date }
    var listSortManual: Bool { photoListState.sort == .manual }
    var listIsVideo: Bool { true }
    var isListBusy: Bool { composeProgress != nil || isAssigning }

    /// La foto del frame elegido en el timeline.
    var selectedPhoto: String? {
        if case .photo(let name) = selection { return photoRef(for: name) }
        return nil
    }

    func url(of photo: String) -> URL? {
        app.sourceFolder.map { AlbumPhotoRef.url(photo, base: $0) }
    }

    /// Pulsar una foto de la lista: en Fotos, elige su frame (y si estaba quitada, antes la vuelve
    /// a meter en el vídeo); en Collages, el collage donde está.
    func pick(_ photo: String) {
        let name = URL(fileURLWithPath: photo).lastPathComponent
        switch mode {
        case .photos:
            if excludedPhotos.contains(photo) { setInVideo(photo, true) }
            if files.contains(where: { $0.lastPathComponent == name }) { selection = .photo(name) }
        case .collage:
            if let row = rows.first(where: { $0.files.contains { $0.lastPathComponent == name } }) { selection = .collage(row.id) }
        }
    }

    /// Meter o sacar del vídeo (clic derecho y visor); la foto sigue en la lista.
    func toggle(_ photo: String) { setInVideo(photo, excludedPhotos.contains(photo)) }

    /// No hay «Todas o ninguna» (el panel no enseña el botón).
    func toggleAll() {}

    func removeFromList(_ photos: [String]) {
        guard !photos.isEmpty else { return }
        let gone = Set(photos)
        photoListState.order = photoList.filter { !gone.contains($0) }
        // Fuera de la lista, también se olvida que estaba quitada.
        let out = (photoListState.excluded ?? []).filter { !gone.contains($0) }
        photoListState.excluded = out.isEmpty ? nil : out
        photoListState.origin = photoListState.followsFolder ? .sessionJPG : photoListState.origin
        photoListState.followsFolder = false
        // Lo que estaba elegido ya no está.
        if let selected = selectedPhoto, gone.contains(selected) { selection = .none }
        listChanged()
    }

    func clearList() {
        photoListState.order = []
        photoListState.excluded = nil
        photoListState.followsFolder = false
        photoListState.origin = nil
        selection = .none
        listChanged()
    }

    /// La lista vuelve a ser la carpeta de JPG (y a seguirla). Las fotos de otras carpetas salen.
    func followSessionJPG() {
        let folder = Set(app.files.map(\.name))
        photoListState.order = photoList.filter(folder.contains)
        photoListState.followsFolder = true
        photoListState.origin = nil
        listChanged()
    }

    /// Por nombre o por fecha de disparo (y deja de ser manual).
    func sortList(byDate: Bool) {
        let wanted: SlideshowPhotoList.Sort = byDate ? .date : .name
        guard photoListState.sort != wanted else { return }
        photoListState.sort = wanted
        listChanged()
    }

    /// Mete fotos en la lista (sumándolas o sustituyéndola), con el orden que tenga la lista (en
    /// orden manual, al final). Lo que entra en la lista entra en el vídeo (también las que
    /// estaban quitadas), así que `include` no cambia nada.
    func addToList(_ photos: [String], replace: Bool, include: Bool, origin: AlbumListOrigin) {
        var seen = Set<String>()
        let incoming = photos.filter { seen.insert($0).inserted }
        let current = photoList
        let previous = listOrigin
        let addsNew = !Set(incoming).isSubset(of: Set(current))
        if replace {
            photoListState.order = incoming
        } else {
            let known = Set(current)
            photoListState.order = current + incoming.filter { !known.contains($0) }
        }
        let incomingSet = Set(incoming)
        let out = replace ? [] : (photoListState.excluded ?? []).filter { !incomingSet.contains($0) }
        photoListState.excluded = out.isEmpty ? nil : out
        photoListState.followsFolder = false
        photoListState.origin = replace || current.isEmpty || previous == origin ? origin : (addsNew ? .mixed : previous)
        listChanged()
    }

    func photos(inFolder folder: URL) -> [String] { listFiles.map { $0.photos(inFolder: folder) } ?? [] }
    func tags(inFolder folder: URL) -> [FinderTag] { PhotoListFiles.tags(inFolder: folder) }
    func photos(inFolder folder: URL, tag: String) -> [String] { listFiles.map { $0.photos(inFolder: folder, tag: tag) } ?? [] }
    func outsideSession(_ urls: [URL]) -> [URL] { listFiles?.outside(urls) ?? [] }

    /// Ficheros arrastrados: los de fuera de la sesión, con `copy`, van a `Slideshows/<nombre>/Fotos añadidas`.
    func importFiles(_ urls: [URL], copy: Bool) -> [String] {
        guard let listFiles else { return [] }
        let destination = fileURL?.deletingLastPathComponent().appendingPathComponent(L("Fotos añadidas"), isDirectory: true)
        let result = listFiles.importFiles(urls, copy: copy, into: destination)
        if let error = result.error { lastError = error }
        return result.photos
    }
}
