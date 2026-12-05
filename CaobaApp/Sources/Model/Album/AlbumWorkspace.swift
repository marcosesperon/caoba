import Foundation
import Observation
import CaobaCore

/// Una etiqueta de Finder de las fotos de una carpeta: su nombre, su color (como lo guarda Finder:
/// 0 sin color, 1 gris, 2 verde, 3 morado, 4 azul, 5 amarillo, 6 rojo, 7 naranja) y cuántas fotos la llevan.
struct FinderTag: Equatable {
    var name: String
    var color: Int
    var count: Int

    /// Posición del color en el menú de Finder (rojo, naranja, amarillo, verde, azul, morado, gris).
    static func finderOrder(_ color: Int) -> Int { [6, 7, 5, 2, 4, 3, 1].firstIndex(of: color) ?? 7 }
}

/// Los álbumes de la carpeta (o sesión) de una ventana y el que está abierto: su tira de fotos,
/// sus pliegos, el análisis de caras en segundo plano y el guardado automático.
///
/// Vive en `AppState` (no en la vista) para que el álbum siga abierto al cambiar de módulo.
@MainActor
@Observable
final class AlbumWorkspace {
    /// La ventana dueña (la pone `AppState` al crearse).
    @ObservationIgnored weak var window: AppState?

    /// Carpeta de álbumes de la carpeta de origen; `nil` sin origen.
    private(set) var library: AlbumLibrary?
    private(set) var names: [String] = []
    /// Álbum abierto.
    private(set) var name: String?
    private(set) var document: AlbumDocument? {
        // A mano, una foto o está en un pliego o no está en el álbum: las que se queden fuera de
        // todos los pliegos (al quitar su casilla, soltar otra encima, quitar un pliego…) salen.
        // Mientras se reparte no, que el reparto las está colocando.
        didSet {
            applyExtendedFits()
            dropUnplacedIfManual()
        }
    }

    /// Parámetro interno (en pruebas): con «Mantener las proporciones», buscar más composiciones que
    /// llenen (otras proporciones de copia y formas de tres niveles). Preferencia oculta, apagada:
    /// `defaults write com.marcosesperon.caoba caoba.album.extendedFits -bool YES`.
    static let extendedFitsKey = "caoba.album.extendedFits"

    /// Pasa el parámetro interno a las medidas del álbum abierto (no se guarda con el álbum).
    private func applyExtendedFits() {
        let enabled = UserDefaults.standard.bool(forKey: Self.extendedFitsKey)
        guard let doc = document, doc.spec.extendedFits != enabled else { return }
        document?.spec.extendedFits = enabled
    }
    /// Pliego que se ve en grande.
    var selectedSpread = 0
    /// Casilla seleccionada en el pliego en grande (la pone el editor), para marcar su foto en la lista.
    var selectedCell: UUID?
    /// Sube cada vez que se pulsa una casilla (aunque ya estuviera elegida): la lista de fotos se
    /// desplaza hasta su foto.
    var cellTapCount = 0
    /// La lista de fotos tiene el foco (Borrar quita su foto elegida y no la casilla del pliego).
    var listFocused = false
    /// En el sitio del pliego en grande, la cuadrícula con todo el álbum.
    var showAllSpreads = false
    /// Dónde está el lienzo del pliego en grande (en la ventana), para centrar bajo cada página sus
    /// acciones de la fila.
    var canvasFrame: CGRect = .zero
    /// Un atajo de teclado de composición, pendiente de que lo haga la parte activa (en la fila del pliego).
    var pillCommand: AlbumPillCommand?
    /// Caja de texto elegida en el pliego en grande (para su barra y para borrarla con la tecla).
    var selectedText: UUID?
    /// Caja de texto en la que se está escribiendo (con doble clic).
    var editingText: UUID?
    /// Casilla que el editor tiene que elegir (al ir a un aviso de la revisión); la borra al elegirla.
    var cellToSelect: UUID?
    /// Fotos que faltan por analizar (caras) en el álbum abierto.
    private(set) var pendingAnalysis = 0
    /// Último error al guardar o al cambiar ficheros, para enseñarlo.
    var lastError: String?
    /// Aviso para el usuario que no es un error (p. ej., fotos que no caben en los pliegos fijados).
    var notice: String?
    /// Se está calculando un reparto en segundo plano (mientras, no se retoca a mano).
    private(set) var isRelayouting = false

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var analysisTask: Task<Void, Never>?
    @ObservationIgnored private var relayoutTask: Task<Void, Never>?
    /// Sube con cada cambio de los pliegos: un reparto que acaba tarde no pisa lo que se hizo mientras.
    @ObservationIgnored private var revision = 0

    // MARK: - Carpeta

    /// Con otra carpeta de origen, se buscan sus álbumes. La primera vez (al abrir la app) se abre
    /// el primero; al cambiar de sesión, el álbum en curso se cierra y no se abre ninguno.
    func folderChanged() {
        flushSave()
        guard let window, let source = window.sourceFolder else {
            analysisTask?.cancel()
            library = nil; names = []; name = nil; document = nil
            clearUndo()
            return
        }
        let layout = window.sessions.layout
        let folder = layout.session(containing: source).map { layout.output(.album, in: $0) }
            ?? source.appendingPathComponent(SessionLayout.defaultOutputs[.album] ?? "ALBUMES", isDirectory: true)
        // La misma carpeta de álbumes (la app vuelve a leer la carpeta de fotos): el análisis de
        // caras sigue; antes se cancelaba aquí y ya no volvía a arrancar.
        guard library?.folder != folder else { refreshPhotoInfo(); return }
        let firstTime = library == nil
        // Ojo con el orden: primero se cierra el álbum en curso (guardado en SU carpeta) y luego se
        // cambia de carpeta. Al revés, el guardado pendiente lo escribía en la sesión nueva.
        closeCurrent()
        library = AlbumLibrary(folder: folder)
        reloadNames()
        open(firstTime ? names.first : nil)
    }

    /// Cierra el álbum abierto: guarda lo pendiente donde estaba y corta todo lo que va en segundo
    /// plano (guardado, análisis de caras, reparto), para que nada acabe tarde y lo escriba en otra
    /// carpeta.
    private func closeCurrent() {
        flushSave()
        analysisTask?.cancel()
        relayoutTask?.cancel()
        revision += 1
        isRelayouting = false
        name = nil
        document = nil
        selectedSpread = 0
        clearUndo()
    }

    private func reloadNames() {
        names = library?.albumNames() ?? []
    }

    // MARK: - Abrir, crear, duplicar, renombrar, borrar

    func open(_ albumName: String?) {
        flushSave()
        analysisTask?.cancel()
        // Otro álbum: su historial empieza de cero.
        clearUndo()
        guard let library, let albumName else { name = nil; document = nil; return }
        otherFiles = [:]
        do {
            // Las fotos que se guardaron sin colocar (de versiones de antes) salen del álbum.
            document = Self.withCover(try AlbumDocument.load(from: library.file(of: albumName))).withoutUnplaced()
            name = albumName
            selectedSpread = 0
            refreshPhotoInfo()
            analyzePending()
        } catch {
            lastError = L("No se puede abrir el álbum «\(albumName)»: \(error.localizedDescription)")
        }
    }

    /// Álbum nuevo con una copia de las medidas del tipo. Arranca sin fotos.
    func create(named requested: String, type: AlbumType) {
        guard let library else { return }
        let newName = library.uniqueName(requested.isEmpty ? type.name : requested)
        var doc = AlbumDocument(typeName: type.name, spec: type.spec)
        doc.spreads = Self.blankSpreads(for: doc)
        // Nace con el reparto a mano: nada se coloca solo hasta pulsar «Repartir».
        doc.autoLayout = false
        write(doc, as: newName)
        reloadNames()
        open(newName)
    }

    /// Los pliegos de un álbum recién hecho: en blanco (uno si el tipo no fija cuántos), así se ven
    /// desde el principio y cualquiera se puede pasar a libre antes de meter fotos. De hoja entera,
    /// salvo el primero y el último si son de una página.
    private static func blankSpreads(for doc: AlbumDocument) -> [AlbumSpread] {
        var probe = doc
        probe.spreads = (0..<(doc.spec.spreads ?? 1)).map { _ in AlbumSpread() }
        for i in probe.spreads.indices where probe.singleSide(ofSpread: i) == nil {
            probe.spreads[i].division = AlbumSpreadDivision.forNewSpreads
        }
        return probe.spreads
    }

    /// «Restablecer el álbum»: como recién creado con su tipo. Conserva el nombre y la lista de
    /// fotos (su origen, orden y lo analizado), pero ninguna en el álbum; los pliegos, en blanco;
    /// las medidas y opciones, las del tipo (si ya no existe, las de ahora); sin textos, portada
    /// retocada ni plantilla pendiente; reparto a mano. Se deshace con ⌘Z.
    func resetAlbum() {
        guard let doc = document, !isRelayouting else { return }
        record(L("Restablecer el álbum"))
        let type = AlbumTypeStore.shared.types.first { $0.name == doc.typeName }
        var fresh = AlbumDocument(typeName: doc.typeName, spec: type?.spec ?? doc.spec)
        fresh.order = doc.order
        fresh.listFollowsFolder = doc.listFollowsFolder
        fresh.listOrigin = doc.listOrigin
        fresh.listSortByDate = doc.listSortByDate
        fresh.info = doc.info
        fresh.spreads = Self.blankSpreads(for: fresh)
        fresh.autoLayout = false
        relayoutTask?.cancel()
        revision += 1
        selectedSpread = 0
        document = Self.withCover(fresh)
        scheduleSave()
    }

    /// Álbum nuevo desde una plantilla de álbum: con sus medidas y sus pliegos en blanco. Cuando
    /// entren fotos, se colocan con la plantilla (`pendingTemplate`).
    func create(named requested: String, template: AlbumTemplate) {
        guard let library else { return }
        let newName = library.uniqueName(requested.isEmpty ? template.name : requested)
        var doc = AlbumDocument(typeName: template.typeName, spec: template.spec)
        doc.spreads = template.apply(to: doc).spreads
        doc.pendingTemplate = template
        write(doc, as: newName)
        reloadNames()
        open(newName)
    }

    /// Copia del álbum abierto (para sacar otra versión).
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
            lastError = L("Ya hay un álbum que se llama «\(target)».")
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

    /// Borra el álbum abierto: su carpeta va a la Papelera (con lo exportado dentro).
    func deleteCurrent() {
        guard let library, let name else { return }
        saveTask?.cancel()
        do {
            try FileManager.default.trashItem(at: library.folder(of: name), resultingItemURL: nil)
        } catch {
            lastError = L("No se puede borrar: \(error.localizedDescription)")
        }
        document = nil
        self.name = nil
        reloadNames()
        open(names.first)
    }

    // MARK: - Ajustes del álbum

    /// Cambia las medidas del álbum abierto. Si cambia algo que afecta al reparto, se rehace.
    func updateSpec(_ spec: AlbumSpec) {
        guard var doc = document, doc.spec != spec, spec.isValid else { return }
        record(L("Ajustes del álbum"))
        let relayout = doc.spec.spreads != spec.spreads || doc.spec.pageWidthMM != spec.pageWidthMM
            || doc.spec.pageHeightMM != spec.pageHeightMM || doc.spec.safetyMM != spec.safetyMM || doc.spec.spineMM != spec.spineMM
            || doc.spec.singleFirstLast != spec.singleFirstLast || doc.spec.fullBleed != spec.fullBleed
            || doc.spec.keepPrintRatios != spec.keepPrintRatios
            || doc.spec.alignToleranceMM != spec.alignToleranceMM
        doc.spec = spec
        // A mano, el cambio espera al siguiente reparto.
        if relayout && isManual { doc.pendingLayout = true }
        document = Self.withCover(doc)
        if spec.cover == nil, selectedSpread < 0 { selectedSpread = 0 }
        if relayout && !isManual { redistribute(from: 0) } else { scheduleSave() }
    }

    // MARK: - Tira de fotos

    /// Fotos de la carpeta de origen, por nombre, para sacar su formato y su fecha.
    /// Proporción original de una foto (ancho / alto, ya girada): la analizada o, si aún no lo
    /// está, la del fichero. `nil` si no se sabe.
    func photoAspect(_ photo: String) -> Double? {
        document?.info[photo]?.aspect ?? folderFiles[photo]?.size?.aspectRatio
    }

    /// Formato y fecha de cada foto: las de la carpeta de la ventana y las de otras carpetas
    /// (subcarpetas, otras de la sesión o enlazadas fuera), que se leen una vez.
    private var folderFiles: [String: ScannedFile] {
        Dictionary((window?.files ?? []).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
            .merging(otherFiles) { a, _ in a }
    }

    /// Fotos de otras carpetas ya leídas (por su ruta guardada).
    @ObservationIgnored private var otherFiles: [String: ScannedFile] = [:]
    /// Fotos de la lista cuyo fichero no se encuentra (disco desconectado, fichero movido…).
    private(set) var missingPhotos: Set<String> = []

    /// El fichero de una foto del álbum (ver `AlbumPhotoRef`).
    func url(of photo: String) -> URL? {
        window?.sourceFolder.map { AlbumPhotoRef.url(photo, base: $0) }
    }

    /// La carpeta de la sesión: la de encima de la carpeta de álbumes (si no hay sesión, la de
    /// origen). Lo de dentro se guarda con ruta relativa; lo de fuera, con la completa.
    private var sessionRoot: URL? {
        library?.folder.deletingLastPathComponent() ?? window?.sourceFolder
    }

    /// Lee las fotos de la lista que no son de la carpeta de la ventana y apunta las que no están.
    private func scanOtherFiles(_ doc: AlbumDocument) {
        guard let base = window?.sourceFolder else { return }
        let inFolder = Set((window?.files ?? []).map(\.name))
        var missing = Set<String>()
        for photo in Set(list(of: doc) + doc.allPhotos) where !inFolder.contains(photo) {
            if otherFiles[photo] == nil, let file = FolderScanner.scanFile(AlbumPhotoRef.url(photo, base: base)) { otherFiles[photo] = file }
            if otherFiles[photo] == nil { missing.insert(photo) }
        }
        if missing != missingPhotos { missingPhotos = missing }
    }

    func contains(_ photo: String) -> Bool { document?.photos.contains(photo) ?? false }

    // MARK: - Lista del panel de fotos (carpeta + tira)

    /// Todas las fotos de la carpeta en el orden del panel: las del álbum en el orden de la tira y
    /// las demás en su sitio entre ellas (ver `AlbumOrder`).
    var photoList: [String] { document.map(sortedList(of:)) ?? [] }

    /// La lista tal como se ve: siempre ordenada por nombre o por fecha de disparo (lo que se
    /// elija en su menú). Es solo una vista: el orden del álbum es el de los pliegos.
    private func sortedList(of doc: AlbumDocument) -> [String] {
        let files = folderFiles
        let list = list(of: doc)
        guard doc.listSortByDate else { return list.sorted(by: AlbumOrder.byName) }
        let date = { (photo: String) in files[photo]?.captureDate ?? doc.info[photo]?.captureDate ?? .distantPast }
        return list.sorted { a, b in
            let da = date(a), db = date(b)
            return da != db ? da < db : AlbumOrder.byName(a, b)
        }
    }

    /// Con la lista siguiendo a la carpeta de JPG, entran las fotos nuevas de la carpeta; si no,
    /// la lista es la guardada.
    private func list(of doc: AlbumDocument) -> [String] {
        AlbumOrder.list(order: doc.order, photos: doc.photos,
                        folder: doc.listFollowsFolder ? (window?.files ?? []).map(\.name) : doc.order)
    }

    // MARK: - Cargar y quitar fotos de la lista

    /// De dónde sale la lista, para enseñarlo en la cabecera.
    var listOrigin: AlbumListOrigin? {
        guard let doc = document else { return nil }
        return doc.listFollowsFolder ? .sessionJPG : doc.listOrigin
    }

    /// Quita fotos de la lista (y del álbum, si estaban). La lista deja de seguir a los JPG.
    func removeFromList(_ photos: [String]) {
        guard var doc = document, !isRelayouting, !photos.isEmpty else { return }
        record(L("Quitar de la lista"))
        let gone = Set(photos)
        doc.order = list(of: doc).filter { !gone.contains($0) }
        doc.listFollowsFolder = false
        doc.listOrigin = doc.listOrigin ?? .sessionJPG
        let strip = doc.photos.filter { !gone.contains($0) }
        if strip == doc.photos {
            document = doc
            scheduleSave()
        } else {
            doc.photos = strip
            stripChanged(doc)
        }
    }

    /// «Vaciar la lista»: sin fotos en la lista ni en el álbum.
    func clearList() {
        guard var doc = document, !isRelayouting else { return }
        record(L("Vaciar la lista"))
        doc.order = []
        doc.listFollowsFolder = false
        doc.listOrigin = nil
        doc.photos = []
        stripChanged(doc)
    }

    /// «Volver a los JPG de la sesión»: la lista vuelve a ser la carpeta de JPG (y a seguirla). Las
    /// fotos de otras carpetas salen del álbum.
    func followSessionJPG() {
        guard var doc = document, !isRelayouting, let window else { return }
        record(L("Volver a los JPG de la sesión"))
        let folder = Set(window.files.map(\.name))
        doc.order = list(of: doc).filter(folder.contains)
        doc.listFollowsFolder = true
        doc.listOrigin = nil
        let strip = doc.photos.filter(folder.contains)
        if strip == doc.photos {
            document = doc
            scheduleSave()
        } else {
            doc.photos = strip
            stripChanged(doc)
        }
    }

    /// Mete estas fotos (rutas guardadas) en la lista: sumándolas al final o sustituyéndola, y con
    /// `include`, también en el álbum, cada una en su sitio. Las que salen de la lista al sustituir,
    /// salen del álbum. `origin` dice de dónde vienen (para la cabecera).
    func addToList(_ photos: [String], replace: Bool, include: Bool, origin: AlbumListOrigin) {
        guard var doc = document, !isRelayouting else { return }
        record(replace ? L("Sustituir la lista") : L("Añadir a la lista"))
        var seen = Set<String>()
        let incoming = photos.filter { seen.insert($0).inserted }
        let current = list(of: doc)
        let wasEmpty = current.isEmpty
        // De dónde salía la lista; si al añadir no entra nada nuevo, sigue siendo de ahí.
        let previous: AlbumListOrigin? = doc.listFollowsFolder ? .sessionJPG : doc.listOrigin
        let addsNew = !Set(incoming).isSubset(of: Set(current))
        if replace {
            doc.order = incoming
            doc.photos = doc.photos.filter(seen.contains)
        } else {
            let known = Set(current)
            doc.order = current + incoming.filter { !known.contains($0) }
        }
        doc.listFollowsFolder = false
        doc.listOrigin = replace || wasEmpty || previous == origin ? origin : (addsNew ? .mixed : previous)
        if include {
            for photo in incoming where !doc.photos.contains(photo) {
                doc.photos.insert(photo, at: AlbumOrder.stripIndex(of: photo, in: doc.order, photos: doc.photos))
            }
        }
        scanOtherFiles(doc)
        stripChanged(doc)
    }

    /// Las rutas guardadas de las fotos de una carpeta (solo esa carpeta, sin subcarpetas).
    func photos(inFolder folder: URL) -> [String] {
        guard let base = window?.sourceFolder, let root = sessionRoot else { return [] }
        let urls = (try? FolderScanner().listImageURLs(in: folder)) ?? []
        return urls.map { AlbumPhotoRef.ref(for: $0, base: base, root: root) }
    }

    /// Las etiquetas de Finder de las fotos de una carpeta, con su color y cuántas fotos tiene
    /// cada una. Primero las de color, en el orden de Finder; luego las demás, por nombre.
    func tags(inFolder folder: URL) -> [FinderTag] {
        let urls = (try? FolderScanner().listImageURLs(in: folder)) ?? []
        var found: [String: FinderTag] = [:]
        for url in urls {
            for tag in Self.finderTags(of: url) {
                found[tag.name, default: FinderTag(name: tag.name, color: tag.color, count: 0)].count += 1
            }
        }
        return found.values.sorted { a, b in
            if (a.color == 0) != (b.color == 0) { return a.color != 0 }
            if a.color != b.color { return FinderTag.finderOrder(a.color) < FinderTag.finderOrder(b.color) }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Las rutas guardadas de las fotos de una carpeta que llevan esa etiqueta de Finder.
    func photos(inFolder folder: URL, tag: String) -> [String] {
        guard let base = window?.sourceFolder, let root = sessionRoot else { return [] }
        let urls = (try? FolderScanner().listImageURLs(in: folder)) ?? []
        return urls.filter { Self.finderTags(of: $0).contains { $0.name == tag } }.map { AlbumPhotoRef.ref(for: $0, base: base, root: root) }
    }

    /// Las etiquetas de Finder de un fichero con su color. Finder las guarda en un atributo del
    /// fichero como «Nombre\nColor» (0 sin color, 1 gris, 2 verde, 3 morado, 4 azul, 5 amarillo,
    /// 6 rojo, 7 naranja); si no se puede leer, solo los nombres.
    static func finderTags(of url: URL) -> [(name: String, color: Int)] {
        let attribute = "com.apple.metadata:_kMDItemUserTags"
        let size = getxattr(url.path, attribute, nil, 0, 0, 0)
        if size > 0 {
            var data = Data(count: size)
            let read = data.withUnsafeMutableBytes { getxattr(url.path, attribute, $0.baseAddress, size, 0, 0) }
            if read == size, let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String] {
                return list.map { entry in
                    let parts = entry.split(separator: "\n", maxSplits: 1)
                    return (String(parts.first ?? ""), parts.count > 1 ? Int(parts[1]) ?? 0 : 0)
                }
            }
        }
        return ((try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []).map { ($0, 0) }
    }

    /// Ficheros arrastrados desde Finder: cuáles están fuera de la sesión (para preguntar si se
    /// copian o se enlazan). Solo cuentan las imágenes.
    func outsideSession(_ urls: [URL]) -> [URL] {
        guard let root = sessionRoot?.standardizedFileURL.resolvingSymlinksInPath().path else { return [] }
        return urls.filter { !$0.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(root + "/") }
    }

    /// Las rutas guardadas de unos ficheros arrastrados. Los de fuera de la sesión, con `copy`, se
    /// copian antes a `Álbum/<nombre>/Fotos añadidas` (sin pisar ninguno); si no, se enlazan.
    func importFiles(_ urls: [URL], copy: Bool) -> [String] {
        guard let base = window?.sourceFolder, let root = sessionRoot else { return [] }
        let images = urls.filter { SupportedFormats.isImage($0, includingRaw: false) }
        let outside = Set(outsideSession(images))
        let destination = exportFolder?.appendingPathComponent(L("Fotos añadidas"), isDirectory: true)
        return images.compactMap { url in
            guard copy, outside.contains(url), let destination else { return AlbumPhotoRef.ref(for: url, base: base, root: root) }
            do {
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                let target = Self.freeName(for: url.lastPathComponent, in: destination)
                try FileManager.default.copyItem(at: url, to: target)
                return AlbumPhotoRef.ref(for: target, base: base, root: root)
            } catch {
                lastError = L("No se puede copiar «\(url.lastPathComponent)»: \(error.localizedDescription)")
                return nil
            }
        }
    }

    /// Un nombre libre en la carpeta: el mismo o con « 2», « 3»… delante de la extensión.
    private static func freeName(for name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var candidate = folder.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return candidate
    }

    /// Suelta `photo` en el hueco `gap` de la lista (delante de la foto `gap`) sin meterla en
    /// ningún pliego: solo cambia de sitio. Con `include`, además entra en el álbum ahí. Si es del
    /// álbum, la tira cambia con ella (las fijadas no se mueven).
    func moveInList(_ photo: String, toGap gap: Int, include: Bool = false) {
        guard var doc = document, !isRelayouting else { return }
        if doc.photos.contains(photo) && fixedPhotos.contains(photo) { return }
        var list = list(of: doc)
        guard let from = list.firstIndex(of: photo) else { return }
        record(include ? L("Meter foto") : L("Ordenar la lista"))
        list.remove(at: from)
        list.insert(photo, at: min(gap > from ? gap - 1 : gap, list.count))
        doc.order = list
        let album = Set(doc.photos).union(include ? [photo] : [])
        let strip = list.filter(album.contains)
        if strip == doc.photos {
            document = doc
            scheduleSave()
        } else {
            doc.photos = strip
            stripChanged(doc)
        }
    }

    /// Suelta `moving` encima de `target` en la lista: se cambian el sitio. Si las dos son del álbum,
    /// se intercambian también en los pliegos (`swapPhotos`); si solo lo es una, la de fuera la
    /// sustituye (su casilla y su sitio en la tira) y la otra sale del álbum; si ninguna lo es,
    /// solo cambian de sitio en la lista.
    func exchangeInList(_ moving: String, _ target: String) {
        guard let doc = document, moving != target else { return }
        switch (doc.photos.contains(moving), doc.photos.contains(target)) {
        case (true, true): swapPhotos(moving, target)
        case (false, true): replacePhoto(target, with: moving)
        case (true, false): replacePhoto(moving, with: target)
        case (false, false):
            var list = list(of: doc)
            guard let a = list.firstIndex(of: moving), let b = list.firstIndex(of: target) else { return }
            record(L("Ordenar la lista"))
            list.swapAt(a, b)
            var changed = doc
            changed.order = list
            document = changed
            scheduleSave()
        }
    }

    /// `newcomer` (de fuera del álbum) ocupa el sitio de `old` en la tira y su casilla; `old` sale del
    /// álbum y se queda en la lista donde estaba `newcomer`. No se hace con una foto fijada.
    func replacePhoto(_ old: String, with newcomer: String) {
        guard var doc = document, !isRelayouting, let index = doc.photos.firstIndex(of: old), !doc.photos.contains(newcomer) else { return }
        let place = location(of: old)
        if let place, doc.spreads[place.spread].layout.cells.first(where: { $0.id == place.cell })?.locked == true { return }
        record(L("Sustituir foto"))
        var list = list(of: doc)
        if let a = list.firstIndex(of: old), let b = list.firstIndex(of: newcomer) { list.swapAt(a, b) }
        doc.order = list
        doc.photos[index] = newcomer
        if let place {
            doc.spreads[place.spread].layout = doc.spreads[place.spread].layout.settingPhoto(newcomer, in: place.cell)
        }
        revision += 1
        document = doc
        refreshPhotoInfo()
        scheduleSave()
        analyzePending()
    }

    /// «Ordenar por nombre / por fecha de disparo»: cómo se ve la lista. No cambia el orden del
    /// álbum (el de los pliegos) ni reparte.
    func sortList(byDate: Bool) {
        guard var doc = document, doc.listSortByDate != byDate else { return }
        doc.listSortByDate = byDate
        document = doc
        scheduleSave()
    }

    /// Mete o saca una foto del álbum. Al meterla entra en una casilla vacía si hay alguna (en el
    /// primer pliego que la tenga); si no, a mano, en el pliego que se ve como una foto más, y en
    /// automático, en su sitio de la lista (el reparto la coloca).
    func toggle(_ photo: String) {
        guard var doc = document else { return }
        // Se guarda la lista tal cual: así, una foto que sale se queda en su sitio.
        doc.order = list(of: doc)
        // Con un pliego libre a la vista, la foto elegida entra suelta en él (no va al reparto).
        if !doc.photos.contains(photo), doc.spreads.indices.contains(selectedSpread), doc.spreads[selectedSpread].layout.isFree {
            dropOnSpread(photo, index: selectedSpread)
            return
        }
        record(doc.photos.contains(photo) ? L("Sacar foto") : L("Meter foto"))
        if let index = doc.photos.firstIndex(of: photo) {
            doc.photos.remove(at: index)
            if let spread = doc.spreads.firstIndex(where: { $0.photos.contains(photo) }) {
                // En un pliego libre se quita su marco y el pliego sigue libre. En los demás, el
                // candado (si lo tiene) lo pone y lo quita solo el usuario: no se toca.
                if doc.spreads[spread].layout.isFree, let cell = doc.spreads[spread].layout.cells.first(where: { $0.photo == photo }) {
                    doc.spreads[spread].layout = doc.spreads[spread].layout.removing(cell.id)?.layout ?? doc.spreads[spread].layout
                }
            }
        } else {
            // Si hay una casilla vacía, la foto entra ahí (el usuario la dejó para eso): en el primer
            // pliego del álbum que tenga alguna, aunque se esté viendo otro, para ir llenando los
            // huecos por orden.
            let aspect = doc.info[photo]?.aspect ?? folderFiles[photo]?.size?.aspectRatio
            if let index = doc.spreads.indices.first(where: { i in doc.spreads[i].layout.cells.contains { $0.photo == nil } }),
               let cell = doc.spreads[index].layout.bestEmptyCell(for: aspect, spec: doc.spec.forSpread(doc.spreads[index])) {
                doc.spreads[index].layout = doc.spreads[index].layout.settingPhoto(photo, in: cell)
                // En la tira, detrás de las fotos de ese pliego (o de los de antes, si no tenía).
                let placed = doc.spreads.prefix(index + 1).flatMap(\.photos).filter { $0 != photo }
                let after = placed.compactMap { doc.photos.firstIndex(of: $0) }.max()
                doc.photos.insert(photo, at: after.map { $0 + 1 } ?? 0)
                revision += 1
                document = doc
                refreshPhotoInfo()
                scheduleSave()
                analyzePending()
                return
            }
            // A mano y sin casillas vacías: al pliego que se ve, como una foto más (igual que
            // soltarla encima); así no se queda sin colocar esperando a «Repartir».
            if isManual, doc.spreads.indices.contains(selectedSpread) {
                dropOnSpread(photo, index: selectedSpread)
                return
            }
            // En su sitio según el orden de la lista: detrás de las del álbum que tiene delante.
            doc.photos.insert(photo, at: AlbumOrder.stripIndex(of: photo, in: sortedList(of: doc), photos: doc.photos))
        }
        stripChanged(doc)
    }

    /// Mete todas las fotos de la carpeta (o las saca si ya están todas).
    func toggleAll() {
        guard var doc = document, let window else { return }
        record(L("Todas o ninguna"))
        _ = window
        let inAlbum = Set(doc.photos)
        doc.order = list(of: doc)
        // «Ninguna» si ya están todas las de la lista; si no, las que faltan, cada una en su sitio
        // según el orden de la lista (las que ya estaban no se mueven).
        if Set(doc.order).isSubset(of: inAlbum) {
            doc.photos = []
        } else {
            let sorted = sortedList(of: doc)
            for photo in sorted where !doc.photos.contains(photo) {
                doc.photos.insert(photo, at: AlbumOrder.stripIndex(of: photo, in: sorted, photos: doc.photos))
            }
        }
        stripChanged(doc)
    }

    /// Mueve fotos de la tira (arrastrando). Las que están fijadas no se mueven.
    func movePhotos(from source: IndexSet, to destination: Int) {
        guard var doc = document else { return }
        let fixed = fixedPhotos
        let movable = IndexSet(source.filter { doc.photos.indices.contains($0) && !fixed.contains(doc.photos[$0]) })
        guard !movable.isEmpty else { return }
        record(L("Ordenar la tira"))
        // A mano, soltar una foto delante de una de un pliego la mete en ese pliego. Si no puede
        // entrar, va detrás de ese pliego: nunca se queda en la tira en medio de sus fotos.
        if isManual, movable.count == 1, let from = movable.first, doc.photos.indices.contains(destination) {
            let photo = doc.photos[from], target = doc.photos[destination]
            if moveIntoSpread(photo, before: target) { return }
            if let place = location(of: target), location(of: photo)?.spread != place.spread {
                let after = doc.spreads[place.spread].photos.compactMap { doc.photos.firstIndex(of: $0) }.max() ?? destination
                doc.photos.move(fromOffsets: movable, toOffset: after + 1)
                stripChanged(doc)
                return
            }
        }
        doc.photos.move(fromOffsets: movable, toOffset: destination)
        stripChanged(doc)
    }

    /// A mano, en la tira: `photo` entra en el pliego de `target`, en su casilla; las fotos
    /// siguientes de ese pliego se corren una casilla y la última, si no cabe (no hay casillas
    /// vacías), pasa a sin colocar, justo detrás en la tira. La rejilla no cambia (y el candado del
    /// pliego, tampoco). Si `photo` venía de otro pliego, allí deja su casilla vacía. `false` si `target`
    /// no está en un pliego que se pueda tocar (entonces solo se reordena la tira).
    private func moveIntoSpread(_ photo: String, before target: String) -> Bool {
        // También en pliegos con candado: el candado es para que «Repartir» no los toque, no para
        // impedir cambiarlos a mano. Las fotos fijadas sí se respetan.
        guard var doc = document, photo != target, let place = location(of: target) else { return false }
        let index = place.spread
        let cells = doc.spreads[index].layout.cells
        // Solo las casillas sin foto fijada se corren.
        let free = cells.filter { !($0.locked && $0.photo != nil) }
        guard let slot = free.firstIndex(where: { $0.photo == target }) else { return false }
        var sequence: [String?] = free.map(\.photo)
        let source = location(of: photo)
        if source?.spread == index, let old = sequence.firstIndex(of: photo) {
            // Del mismo pliego: solo cambian de orden.
            sequence.remove(at: old)
            sequence.insert(photo, at: old < slot ? slot - 1 : slot)
        } else {
            sequence.insert(photo, at: slot)
            // Se aprovecha una casilla vacía (la primera detrás o, si no, cualquiera); si no hay,
            // la última foto se queda fuera.
            if let hole = sequence.indices.dropFirst(slot + 1).first(where: { sequence[$0] == nil })
                ?? sequence.indices.first(where: { sequence[$0] == nil }) {
                sequence.remove(at: hole)
            }
        }
        // La que se queda fuera (si se coló una foto y no había hueco).
        var displaced: String?
        if sequence.count > free.count { displaced = sequence.removeLast() ?? nil }
        var layout = doc.spreads[index].layout
        for (cell, newPhoto) in zip(free, sequence) where cell.photo != newPhoto {
            layout = layout.settingPhoto(newPhoto, in: cell.id)
        }
        doc.spreads[index].layout = layout
        doc.spreads[index].manualCount = nil
        if let source, source.spread != index {
            doc.spreads[source.spread].layout = doc.spreads[source.spread].layout.settingPhoto(nil, in: source.cell)
        }
        // La tira: la foto delante de la de destino; la que sale, detrás de las de este pliego.
        if !doc.photos.contains(photo) { doc.photos.append(photo) }
        doc.photos.removeAll { $0 == photo }
        doc.photos.insert(photo, at: doc.photos.firstIndex(of: target) ?? doc.photos.count)
        if let out = displaced {
            doc.photos.removeAll { $0 == out }
            let last = doc.spreads[index].photos.compactMap { doc.photos.firstIndex(of: $0) }.max()
            doc.photos.insert(out, at: last.map { $0 + 1 } ?? doc.photos.count)
        }
        if displaced != nil || source.map({ $0.spread != index }) ?? false { doc.pendingLayout = true }
        revision += 1
        document = doc
        refreshPhotoInfo()
        scheduleSave()
        return true
    }

    /// Intercambia dos fotos de la tira: su sitio en la tira y su casilla en los pliegos. Si una
    /// está sin colocar, ocupa la casilla de la otra, que queda sin colocar. Las fijadas no se tocan.
    func swapPhotos(_ a: String, _ b: String) {
        guard var doc = document, !isRelayouting, a != b,
              let ia = doc.photos.firstIndex(of: a), let ib = doc.photos.firstIndex(of: b) else { return }
        let la = location(of: a), lb = location(of: b)
        let cell = { (loc: (spread: Int, cell: UUID)?) in loc.flatMap { l in doc.spreads[l.spread].layout.cells.first { $0.id == l.cell } } }
        if cell(la)?.locked == true || cell(lb)?.locked == true { return }
        record(L("Intercambiar fotos"))
        doc.photos.swapAt(ia, ib)
        // Primero se vacían las dos casillas y luego se rellenan cruzadas (pueden estar en el mismo pliego).
        if let la { doc.spreads[la.spread].layout = doc.spreads[la.spread].layout.settingPhoto(nil, in: la.cell) }
        if let lb { doc.spreads[lb.spread].layout = doc.spreads[lb.spread].layout.settingPhoto(nil, in: lb.cell) }
        if let la { doc.spreads[la.spread].layout = doc.spreads[la.spread].layout.settingPhoto(b, in: la.cell) }
        if let lb { doc.spreads[lb.spread].layout = doc.spreads[lb.spread].layout.settingPhoto(a, in: lb.cell) }
        revision += 1
        // Si una estaba sin colocar: a mano, la otra sale del álbum; en automático, se reparte
        // desde donde está.
        if la == nil || lb == nil {
            if !isManual {
                document = doc
                redistribute(from: autoStart((la ?? lb)?.spread ?? 0))
                return
            }
        }
        document = doc
        scheduleSave()
    }

    /// Fotos que no se pueden arrastrar en la tira: las de pliegos con candado y las fijadas.
    var fixedPhotos: Set<String> {
        Set(document?.spreads.flatMap { $0.locked ? $0.photos : $0.lockedPhotos } ?? [])
    }

    /// La tira ha cambiado: se rehace desde el primer pliego afectado y se analiza lo nuevo. A mano,
    /// no se mueve nada: las fotos nuevas quedan sin colocar y las que salen dejan su casilla vacía.
    private func stripChanged(_ doc: AlbumDocument) {
        let old = document?.spreads.flatMap(\.photos) ?? []
        var doc = doc
        // Álbum creado desde una plantilla: las primeras fotos se colocan con ella.
        if let template = doc.pendingTemplate, !doc.photos.isEmpty {
            doc.pendingTemplate = nil
            let result = template.apply(to: doc)
            doc.spreads = result.spreads
            doc.photos = result.photos
            revision += 1
            document = Self.withCover(doc)
            refreshPhotoInfo()
            scheduleSave()
            analyzePending()
            return
        }
        if isManual {
            let inAlbum = Set(doc.photos)
            // Si alguna casilla se queda vacía (fotos que salen), hay algo que repartir.
            var emptied = false
            for i in doc.spreads.indices {
                for cell in doc.spreads[i].layout.cells {
                    guard let photo = cell.photo, !inAlbum.contains(photo) else { continue }
                    doc.spreads[i].layout = doc.spreads[i].layout.settingPhoto(nil, in: cell.id)
                    emptied = true
                }
            }
            // Las que entran: primero a las casillas vacías (por orden de pliegos, a la que mejor
            // encaja) y, si sobran, se reparte desde el primer pliego afectado, como «Repartir».
            let incoming = doc.photos.filter { doc.unplacedPhotos.contains($0) }
            var leftovers: [String] = []
            for photo in incoming {
                let aspect = doc.info[photo]?.aspect ?? folderFiles[photo]?.size?.aspectRatio
                if let index = doc.spreads.indices.first(where: { i in doc.spreads[i].layout.cells.contains { $0.photo == nil } }),
                   let cell = doc.spreads[index].layout.bestEmptyCell(for: aspect, spec: doc.spec.forSpread(doc.spreads[index])) {
                    doc.spreads[index].layout = doc.spreads[index].layout.settingPhoto(photo, in: cell)
                } else {
                    leftovers.append(photo)
                }
            }
            if let first = leftovers.first, let at = doc.photos.firstIndex(of: first) {
                // Se marca el reparto antes de guardar el documento: si no, esas fotos saldrían.
                isRelayouting = true
                document = Self.withCover(doc)
                refreshPhotoInfo()
                redistribute(from: spreadIndex(ofPhotoAt: at))
                analyzePending()
                return
            }
            doc.pendingLayout = doc.pendingLayout || emptied
            document = Self.withCover(doc)
            refreshPhotoInfo()
            scheduleSave()
            analyzePending()
            return
        }
        // Las fotos que ya no están en el álbum pierden su candado de casilla (pasa con «Ninguna»,
        // o al sacar fotos sueltas). El del pliego no se toca: lo quita solo el usuario.
        let inAlbum = Set(doc.photos)
        for i in doc.spreads.indices where doc.spreads[i].photos.contains(where: { !inAlbum.contains($0) }) {
            for cell in doc.spreads[i].layout.cells where cell.locked && !(cell.photo.map(inAlbum.contains) ?? false) {
                doc.spreads[i].layout = doc.spreads[i].layout.updatingCell(cell.id) { $0.locked = false }
            }
        }
        document = Self.withCover(doc)
        refreshPhotoInfo()
        // Primer sitio donde la tira ya no coincide con lo maquetado.
        let firstDiff = zip(old, doc.photos).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(old.count, doc.photos.count)
        redistribute(from: autoStart(spreadIndex(ofPhotoAt: firstDiff)))
        analyzePending()
    }

    /// Pliego desde el que rehacer si la tira cambia en la foto número `index`: el que la tiene
    /// y, si delante hay pliegos en blanco sin candado, desde el primero de ellos (si no, se
    /// quedarían en blanco: pasaba al marcar «Todas» después de «Ninguna»).
    private func spreadIndex(ofPhotoAt index: Int) -> Int {
        guard let doc = document else { return 0 }
        var count = 0
        var found = doc.spreads.count
        for (i, spread) in doc.spreads.enumerated() {
            count += spread.photos.count
            if index < count { found = i; break }
        }
        while found > 0, doc.spreads[found - 1].photos.isEmpty, !doc.spreads[found - 1].locked { found -= 1 }
        return found
    }

    /// Completa formato y fecha de las fotos de la tira con lo que dice la carpeta (sin tocar
    /// las caras ya analizadas). El análisis de las que salen del álbum se conserva mientras la
    /// foto siga en la carpeta: si se deshace, no hay que volver a buscar sus caras.
    private func refreshPhotoInfo() {
        guard var doc = document else { return }
        scanOtherFiles(doc)
        let files = folderFiles
        var info = doc.info.filter { files[$0.key] != nil }
        for photo in doc.allPhotos {
            var entry = doc.info[photo] ?? AlbumPhotoInfo(aspect: 1.5, captureDate: .distantPast)
            if let file = files[photo] {
                entry.aspect = file.size?.aspectRatio ?? entry.aspect
                entry.captureDate = file.captureDate
            }
            info[photo] = entry
        }
        doc.info = info
        if doc != document { document = doc }
    }

    // MARK: - Pliegos

    /// Rehace el reparto desde un pliego, en segundo plano (con muchas fotos tarda). Los pliegos
    /// con candado no se tocan. `clearingManual` olvida los números pedidos a mano.
    func redistribute(from start: Int, clearingManual: Bool = false, variation: UInt64? = nil) {
        guard var doc = document else { return }
        if clearingManual {
            for i in doc.spreads.indices { doc.spreads[i].manualCount = nil }
        }
        // Antes de tocar el documento: así las fotos que va a colocar no salen del álbum.
        isRelayouting = true
        document = doc
        revision += 1
        let current = revision
        let snapshot = doc
        relayoutTask?.cancel()
        relayoutTask = Task { [weak self] in
            let spreads = await Task.detached(priority: .userInitiated) {
                AlbumAutoLayout.redistribute(snapshot, from: start, variation: variation, newSpreads: AlbumSpreadDivision.forNewSpreads)
            }.value
            guard let self, !Task.isCancelled, self.revision == current, var doc = self.document else { return }
            doc.spreads = spreads
            doc.pendingLayout = false
            // Con número fijo de pliegos, las que no caben se quedan sin colocar: salen del álbum
            // (siguen en la lista, sin check) y se avisa de cuántas son.
            let left = doc.unplacedPhotos.count
            if left > 0 {
                doc = doc.withoutUnplaced()
                if let total = doc.spec.spreads {
                    self.notice = L("\(left) fotos no caben en los \(total) pliegos del álbum (máximo \(doc.spec.photosPerSpread) por pliego) y se han quedado fuera. Sube el máximo de fotos por pliego o el número de pliegos en «Ajustes del álbum».")
                }
            }
            self.document = Self.withStripInAlbumOrder(doc)
            self.isRelayouting = false
            self.selectedSpread = min(self.selectedSpread, max(0, spreads.count - 1))
            self.scheduleSave()
        }
    }

    /// «Otra distribución»: reparte de nuevo con algo de azar, desde el principio o desde el pliego
    /// que se ve. Respeta los candados y se deshace con ⌘Z; cada vez sale otra distinta.
    func anotherDistribution(mode: AlbumShuffle.Mode, mixing: AlbumShuffle.Mixing, fromCurrent: Bool) {
        guard var doc = document, !doc.spreads.isEmpty else { return }
        record(L("Otra distribución"))
        let start = fromCurrent ? max(0, selectedSpread) : 0
        let seed = UInt64.random(in: .min ... .max)
        switch mode {
        case .layoutsOnly:
            // Cada pliego con sus fotos: solo cambia cómo se colocan (en segundo plano, como el reparto).
            revision += 1
            let current = revision
            let snapshot = doc
            relayoutTask?.cancel()
            isRelayouting = true
            relayoutTask = Task { [weak self] in
                let spreads = await Task.detached(priority: .userInitiated) {
                    AlbumShuffle.reshuffledLayouts(snapshot, from: start, seed: seed)
                }.value
                guard let self, !Task.isCancelled, self.revision == current, var doc = self.document else { return }
                doc.spreads = spreads
                self.document = doc
                self.isRelayouting = false
                self.scheduleSave()
            }
        case .cutsAndLayouts:
            redistribute(from: start, variation: seed)
        case .order:
            doc.photos = AlbumShuffle.shuffledStrip(doc, from: start, mixing: mixing, seed: seed)
            document = doc
            redistribute(from: start, variation: seed)
        }
    }

    /// Desde dónde se recalcula en automático: desde el pliego en el que se está hacia delante (los
    /// de antes no se tocan) o, si el cambio cae antes, desde ahí. Así, estando en el pliego 1
    /// mientras se eligen fotos, se ve el álbum entero tal como quedará.
    private func autoStart(_ change: Int) -> Int {
        max(0, min(change, selectedSpread))
    }

    /// Después de cada cambio, la tira sigue el orden del álbum (si están las mismas fotos).
    private static func withStripInAlbumOrder(_ doc: AlbumDocument) -> AlbumDocument {
        var doc = doc
        let order = doc.spreads.flatMap(\.photos)
        if order.count == doc.photos.count, Set(order) == Set(doc.photos) { doc.photos = order }
        return doc
    }

    /// A mano y sin estar repartiendo: fuera del álbum las fotos que no están en ningún pliego.
    private func dropUnplacedIfManual() {
        guard isManual, !isRelayouting, let doc = document, !doc.unplacedPhotos.isEmpty else { return }
        document = doc.withoutUnplaced()
    }

    /// Reparto a mano: con la casilla «Reparto automático» desmarcada y el álbum ya repartido una
    /// vez, nada se recoloca solo hasta pulsar «Repartir». (Un álbum sin pliegos se reparte solo
    /// la primera vez, para tener ya una primera versión).
    var isManual: Bool {
        guard let doc = document else { return false }
        return !doc.autoLayout && !doc.spreads.isEmpty
    }

    /// «Repartir»: todo el álbum con los pliegos que tenga, respetando candados, fotos fijadas y
    /// las fotos pedidas en cada pliego.
    func autoLayoutAll() {
        guard document != nil else { return }
        record(L("Repartir"))
        redistribute(from: 0)
    }

    /// «Quitar los números de fotos fijados a mano»: el siguiente reparto decide en todos los pliegos.
    func forgetRequestedCounts() {
        guard var doc = document else { return }
        record(L("Quitar los números fijados a mano"))
        for i in doc.spreads.indices { doc.spreads[i].manualCount = nil }
        if isManual { doc.pendingLayout = true }
        document = doc
        if isManual { scheduleSave() } else { redistribute(from: 0) }
    }

    /// Marca o desmarca «Reparto automático». Al marcarla con cambios pendientes, reparte ya.
    func setAutoLayout(_ on: Bool) {
        guard var doc = document, doc.autoLayout != on else { return }
        record(L("Reparto automático"))
        doc.autoLayout = on
        document = doc
        if on && doc.pendingLayout { redistribute(from: 0) } else { scheduleSave() }
    }

    /// El usuario pide `count` fotos en un pliego: lo recoloca y las demás corren por los siguientes.
    /// Con `leftCount`, también cuántas van en la página izquierda (las demás, a la derecha).
    func setPhotoCount(_ count: Int, forSpread index: Int, leftCount: Int? = nil) {
        guard var doc = document, doc.spreads.indices.contains(index), count >= 1 else { return }
        record(L("Número de fotos"))
        doc.spreads[index].leftCount = leftCount
        // Pliego vacío: se le hace al momento una rejilla con ese número de casillas vacías, para
        // maquetarlo a mano y luego soltarle fotos.
        if doc.spreads[index].photos.isEmpty {
            let side = doc.singleSide(ofSpread: index)
            doc.spreads[index].layout = AlbumAutoLayout.emptyLayouts(count: min(count, side == nil ? doc.spec.photosPerSpread : doc.spec.photosPerPage), spec: doc.spec.forSpread(doc.spreads[index]), side: side,
                                                                     limit: 1, leftCount: leftCount, division: doc.spreads[index].division).first ?? .empty
            doc.spreads[index].manualCount = nil
            revision += 1
            document = doc
            scheduleSave()
            return
        }
        // Fotos que podría coger este pliego: las suyas y las de la tira que van detrás de los
        // pliegos anteriores. Si se piden más, se ponen casillas en blanco (en automático también).
        let before = Set(doc.spreads.prefix(index).flatMap(\.photos))
        let available = doc.photos.filter { !before.contains($0) }.count
        if isManual || count > available {
            // A mano se aplica ya a este pliego: se recompone con ese número de casillas y sus fotos
            // en orden. Si hay más casillas, las de más quedan vacías; si hay menos, las fotos que
            // sobran quedan sin colocar (y entonces hay cambios pendientes). Los demás no se tocan.
            let spread = doc.spreads[index]
            let photos = spread.photos
            doc.spreads[index].layout = AlbumAutoLayout.composed(photos, cells: count, document: doc, keeping: spread,
                                                                 side: doc.singleSide(ofSpread: index), leftCount: leftCount, division: spread.division)
            // Pedido por página: la página que sigue con las mismas fotos se queda como estaba.
            if leftCount != nil {
                doc.spreads[index].layout = doc.spreads[index].layout.keepingUnchangedSides(
                    from: spread.layout, spec: doc.spec.forSpread(spread), division: spread.division, info: doc.info)
            }
            doc.spreads[index].manualCount = nil
            // Las que ya no caben salen del álbum (no se quedan sin colocar).
            if photos.count > count {
                let gone = Set(photos.dropFirst(count))
                doc.photos.removeAll { gone.contains($0) }
            }
            revision += 1
            document = doc
            scheduleSave()
            return
        }
        doc.spreads[index].manualCount = count
        document = doc
        redistribute(from: autoStart(index))
    }

    // MARK: - Mover y duplicar pliegos

    func canMoveSpread(from index: Int, to destination: Int) -> Bool {
        document?.canMoveSpread(from: index, to: destination) ?? false
    }

    /// Lleva el pliego `index` delante del que está en `destination`, con sus fotos. Los demás no se
    /// tocan (ni su candado).
    func moveSpread(from index: Int, to destination: Int) {
        guard let doc = document, !isRelayouting, let moved = doc.movingSpread(from: index, to: destination) else { return }
        record(L("Mover pliego"))
        revision += 1
        document = moved
        selectedSpread = destination > index ? destination - 1 : destination
        scheduleSave()
    }

    /// Un pliego detrás de este con la misma composición, vacío y sin candado.
    func duplicateSpread(_ index: Int) {
        guard let doc = document, !isRelayouting, let copy = doc.duplicatingSpread(at: index) else { return }
        record(L("Duplicar pliego"))
        revision += 1
        document = copy
        selectedSpread = index + 1
        scheduleSave()
    }

    /// «Vaciar pliego»: sus fotos salen del álbum y se queda en blanco, sin casillas (ni números
    /// pedidos) y sin candado. Conserva su división, sus textos y sus opciones (sangre, separación,
    /// proporciones, estirar). No se reparte al momento: el siguiente reparto puede volver a llenarlo.
    func clearSpread(_ index: Int) {
        guard var doc = document, !isRelayouting, doc.spreads.indices.contains(index) else { return }
        record(L("Vaciar pliego"))
        let photos = Set(doc.spreads[index].photos)
        doc.photos.removeAll { photos.contains($0) }
        doc.spreads[index].layout = .empty
        doc.spreads[index].leftCount = nil
        doc.spreads[index].manualCount = nil
        doc.spreads[index].reason = nil
        doc.spreads[index].locked = false
        revision += 1
        document = doc
        refreshPhotoInfo()
        scheduleSave()
    }

    // MARK: - Por página (las pastillas sobre el pliego)

    /// Cuántas casillas tiene cada página de un pliego compuesto página a página (`nil` si cruza el
    /// lomo). En un pliego de una sola página, la otra es 0.
    func pageCounts(ofSpread index: Int) -> (left: Int, right: Int)? {
        guard let spread = piece(index) else { return nil }
        if spread.division?.isAsymmetric == true, let parts = spread.layout.divisionParts {
            return (parts.left.cells.count, parts.right.cells.count)
        }
        guard case .pages(let left, let right) = spread.layout else { return nil }
        return (left?.cells.count ?? 0, right?.cells.count ?? 0)
    }

    /// Los cortes casi alineados de un pliego, alineados. Con `place` (una página), solo se mueven
    /// los de esa página, que se alinean a los de la otra; la otra no se toca.
    private func aligned(_ layout: AlbumSpreadLayout, place: AlbumBlockPlace?, in spread: AlbumSpread, spec: AlbumSpec) -> AlbumSpreadLayout {
        let movable: Set<AlbumBlockPlace>? = place.flatMap { $0 == .full || spread.division?.isAsymmetric == true ? nil : [$0] }
        return layout.aligningCuts(spec, tolerance: spec.alignToleranceMM, info: document?.info ?? [:],
                                   movable: movable, division: spread.division)
    }

    /// Lo mismo, para la pieza `index` (no hace nada en la portada).
    private func alignedPiece(_ layout: AlbumSpreadLayout, place: AlbumBlockPlace, index: Int) -> AlbumSpreadLayout {
        guard index != AlbumExport.coverIndex, let spread = piece(index), let spec = spec(ofPiece: index) else { return layout }
        return aligned(layout, place: place, in: spread, spec: spec)
    }

    /// Lo que hay en un lado del pliego: su página o, en ⅓-⅔ y ⅔-⅓, su parte.
    private func sideBlock(_ side: AlbumPageSide, of spread: AlbumSpread) -> AlbumBlock? {
        if spread.division?.isAsymmetric == true, let parts = spread.layout.divisionParts {
            return AlbumBlock(node: side == .left ? parts.left : parts.right)
        }
        if case .pages(let left, let right) = spread.layout { return side == .left ? left : right }
        return nil
    }

    /// Una foto del pliego soltada en un punto de él (mm): si cae en la otra página (o parte de un
    /// ⅓-⅔), pasa a esa página y las dos se recomponen con sus fotos (en el orden de la tira). Las
    /// casillas vacías de las dos páginas se pierden. `false` si no hay nada que mover (pliego que
    /// cruza el lomo, libre o de una página, misma página, o la página se pasaría de fotos).
    @discardableResult
    func movePhoto(_ photo: String, to point: CGPoint, inSpread index: Int) -> Bool {
        guard var doc = document, !isRelayouting, doc.spreads.indices.contains(index), doc.singleSide(ofSpread: index) == nil else { return false }
        let spread = doc.spreads[index]
        let spec = doc.spec.forSpread(spread)
        let asymmetric = spread.division.flatMap { $0.isAsymmetric && spread.layout.divisionParts != nil ? $0 : nil }
        guard asymmetric != nil || { if case .pages = spread.layout { return true }; return false }() else { return false }
        // A qué lado se suelta: la parte (en ⅓-⅔) o la página.
        let side: AlbumPageSide = {
            if let asymmetric { return spec.partRects(asymmetric).left.contains(point) ? .left : .right }
            return point.x < spec.spineCenter ? .left : .right
        }()
        let left = sideBlock(.left, of: spread)?.cells.compactMap(\.photo) ?? []
        let right = sideBlock(.right, of: spread)?.cells.compactMap(\.photo) ?? []
        guard side == .left ? right.contains(photo) : left.contains(photo) else { return false }
        let strip = Dictionary(doc.photos.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let inOrder = { (names: [String]) in names.sorted { (strip[$0] ?? .max) < (strip[$1] ?? .max) } }
        let newLeft = inOrder(side == .left ? left + [photo] : left.filter { $0 != photo })
        let newRight = inOrder(side == .right ? right + [photo] : right.filter { $0 != photo })
        guard newLeft.count <= doc.spec.photosPerPage, newRight.count <= doc.spec.photosPerPage else { return false }
        record(L("Pasar foto a la otra página"))
        let order = newLeft + newRight
        doc.spreads[index].layout = AlbumAutoLayout.composed(order, cells: order.count, document: doc, keeping: spread, spec: spec,
                                                             leftCount: newLeft.count, division: spread.division)
        doc.spreads[index].leftCount = newLeft.count
        doc.spreads[index].manualCount = nil
        // En la tira, las fotos del pliego en su orden nuevo (izquierda y luego derecha).
        let names = Set(order)
        let positions = doc.photos.indices.filter { names.contains(doc.photos[$0]) }
        for (position, name) in zip(positions, order) { doc.photos[position] = name }
        revision += 1
        document = doc
        scheduleSave()
        return true
    }

    /// El pliego con otro contenido en un lado (página o parte); el otro, igual.
    private func replacingSide(_ side: AlbumPageSide, with block: AlbumBlock, in spread: AlbumSpread, spec: AlbumSpec) -> AlbumSpreadLayout? {
        if let division = spread.division, division.isAsymmetric, spread.layout.divisionParts != nil {
            return spread.layout.replacingPart(side, with: block.node, division: division, spec: spec)
        }
        if case .pages = spread.layout { return AlbumAutoLayout.replacingPage(spread.layout, side: side, with: block) }
        return nil
    }

    /// «División» del pliego (hoja entera, dos páginas, ⅓-⅔, ⅔-⅓, o `nil`, automática): se guarda
    /// conservando la composición de ahora si se puede (dos páginas unidas en hoja entera, cada
    /// parte con su composición en ⅓-⅔…). Si no se puede (una que cruza el lomo, a dos páginas),
    /// se recompone con la mejor que la cumpla. Después, ‹ ›, al azar, el número de fotos y el
    /// reparto ya salen con ella.
    func setDivision(_ division: AlbumSpreadDivision?, forSpread index: Int) {
        guard var doc = document, !isRelayouting, doc.spreads.indices.contains(index), doc.spreads[index].division != division else { return }
        record(L("División del pliego"))
        let spec = doc.spec.forSpread(doc.spreads[index])
        doc.spreads[index].division = division
        // Pliego vacío: solo se guarda la división; las fotos que entren (con + o soltándolas, o el
        // reparto) se colocan con ella. Sin candado, para que el reparto lo pueda llenar.
        if doc.spreads[index].layout.cells.isEmpty, !doc.spreads[index].layout.isFree {
            doc.spreads[index].leftCount = nil
            revision += 1
            document = doc
            scheduleSave()
            return
        }
        if let kept = doc.spreads[index].layout.converted(to: division, spec: spec) {
            doc.spreads[index].layout = kept
            document = doc
        } else {
            // El reparto de fotos entre las páginas de antes ya no vale.
            doc.spreads[index].leftCount = nil
            document = doc
            if let layout = alternatives(forSpread: index, limit: 400).first(where: { $0.fits(division) }) {
                doc.spreads[index].layout = layout
            }
        }
        revision += 1
        document = doc
        scheduleSave()
    }

    /// «− N +» de una página: el pliego gana o pierde una foto (sale del siguiente o pasa a él; a
    /// mano, casilla vacía) y la otra página se queda con las suyas.
    func setPageCount(_ count: Int, side: AlbumPageSide, forSpread index: Int) {
        guard let doc = document, doc.spreads.indices.contains(index) else { return }
        let count = min(max(count, 0), doc.spec.photosPerPage)
        // Pliego de una sola página: es el número del pliego.
        if doc.singleSide(ofSpread: index) != nil {
            if count >= 1 { setPhotoCount(count, forSpread: index) }
            return
        }
        let current = pageCounts(ofSpread: index) ?? (0, 0)
        let left = side == .left ? count : current.left
        let right = side == .right ? count : current.right
        guard left + right >= 1 else { return }
        setPhotoCount(left + right, forSpread: index, leftCount: left)
    }

    /// Otras composiciones de una página, con sus mismas fotos (de mejor a peor).
    func pageOptions(forSpread index: Int, side: AlbumPageSide) -> [AlbumBlock] {
        guard let doc = document, let spread = piece(index), let spec = spec(ofPiece: index) else { return [] }
        if spread.division?.isAsymmetric == true {
            return AlbumAutoLayout.partOptions(spread, side: side, document: doc, spec: spec).map { AlbumBlock(node: $0) }
        }
        return AlbumAutoLayout.pageOptions(spread, side: side, document: doc, spec: spec)
    }

    /// Pone otra composición en una página (o parte); la otra no se toca.
    func setPage(_ block: AlbumBlock, side: AlbumPageSide, forSpread index: Int) {
        guard let spread = piece(index), let spec = spec(ofPiece: index),
              let layout = replacingSide(side, with: block, in: spread, spec: spec) else { return }
        setLayout(aligned(layout, place: side == .left ? .left : .right, in: spread, spec: spec), forSpread: index,
                  action: L("Otra composición de la página"))
    }

    /// Composiciones del pliego que cruzan el lomo, de mejor a peor.
    /// Se buscan entre todas: en las 24 mejores casi todas van página a página y quedaban muy
    /// pocas que crucen.
    func spineOptions(forSpread index: Int) -> [AlbumSpreadLayout] {
        Array(AlbumAutoLayout.spineOptions(alternatives(forSpread: index, limit: 400)).prefix(24))
    }

    /// Añade un pliego al álbum (o quita el que se ve) y reparte de nuevo todo el álbum con ese
    /// número, sin tocar los pliegos con candado. Con eso el álbum pasa a tener número fijo de
    /// pliegos. (Repartir solo desde el que se ve no valía: si ese tenía candado o era el último,
    /// las fotos no tenían dónde ir y no cambiaba nada).
    func changeSpreadCount(by delta: Int) {
        guard var doc = document, !isRelayouting else { return }
        let current = doc.spreads.count
        let target = max(1, current + delta)
        guard target != current else { return }
        record(delta > 0 ? L("Añadir pliego") : L("Quitar pliego"))
        doc.spec.spreads = target
        if isManual {
            // A mano: uno en blanco detrás del que se ve (queda por repartir), o fuera el que se ve
            // (sus fotos salen del álbum).
            if delta > 0 {
                let at = min(max(selectedSpread + 1, 0), doc.spreads.count)
                var blank = AlbumSpread()
                blank.division = AlbumSpreadDivision.forNewSpreads
                doc.spreads.insert(blank, at: at)
                selectedSpread = at
            } else if doc.spreads.indices.contains(selectedSpread) {
                doc.spreads.remove(at: selectedSpread)
                selectedSpread = min(selectedSpread, doc.spreads.count - 1)
            }
            if delta > 0 { doc.pendingLayout = true }
            document = doc
            scheduleSave()
            return
        }
        if delta < 0, doc.spreads.indices.contains(selectedSpread) {
            // Se quita el pliego que se ve (aunque tuviera candado): sus fotos se reparten.
            doc.spreads.remove(at: selectedSpread)
        }
        document = doc
        if delta > 0 { selectedSpread = target - 1 }
        // Desde el pliego en el que se está hacia delante (los anteriores no se tocan).
        redistribute(from: autoStart(min(selectedSpread, doc.spreads.count)))
    }

    // MARK: - Portada (fase 4)

    /// Hay portada que maquetar (el álbum la lleva y ya está creada).
    var hasCover: Bool { document?.spec.cover != nil && document?.cover != nil }
    /// Primera pieza de la fila: la portada (`AlbumExport.coverIndex`) o el pliego 1.
    var firstPiece: Int { hasCover ? AlbumExport.coverIndex : 0 }

    /// Si el álbum lleva portada y aún no tiene, la crea con la primera foto a sangre en la tapa;
    /// si la tiene vacía (sin candado), le pone la primera foto en cuanto la haya.
    private static func withCover(_ doc: AlbumDocument) -> AlbumDocument {
        guard doc.spec.cover != nil else { return doc }
        var doc = doc
        if doc.cover == nil {
            doc.cover = AlbumDocument.initialCover(photo: doc.photos.first)
        } else if var cover = doc.cover, cover.photos.isEmpty, !cover.locked,
                  let first = doc.photos.first, let cell = cover.layout.cells.first {
            cover.layout = cover.layout.settingPhoto(first, in: cell.id)
            cover.layout = cover.layout.updatingCell(cell.id) { $0.bleed = true }
            doc.cover = cover
        }
        return doc
    }

    /// Una pieza del álbum: un pliego o, con `AlbumExport.coverIndex`, la portada.
    func piece(_ index: Int) -> AlbumSpread? {
        guard let doc = document else { return nil }
        if index == AlbumExport.coverIndex { return hasCover ? doc.cover : nil }
        return doc.spreads.indices.contains(index) ? doc.spreads[index] : nil
    }

    /// Medidas con las que se maqueta una pieza: la portada tiene las suyas, y cada pliego las del
    /// álbum con su «a sangre» o no (si se ha cambiado en ese pliego).
    func spec(ofPiece index: Int) -> AlbumSpec? {
        guard let doc = document else { return nil }
        if index == AlbumExport.coverIndex { return doc.spec.coverSpec }
        return doc.spec.forSpread(piece(index))
    }

    /// Página útil si la pieza es un pliego de una página (el primero o el último).
    func singleSide(ofPiece index: Int) -> AlbumPageSide? {
        document?.singleSide(ofSpread: index)
    }

    /// Cambia una pieza dentro del documento. `false` si no existe.
    private func update(_ index: Int, in doc: inout AlbumDocument, _ change: (inout AlbumSpread) -> Void) -> Bool {
        if index == AlbumExport.coverIndex {
            guard var cover = doc.cover else { return false }
            change(&cover)
            doc.cover = cover
            return true
        }
        guard doc.spreads.indices.contains(index) else { return false }
        change(&doc.spreads[index])
        return true
    }

    // MARK: - Textos

    /// Los textos de una pieza (pliego o portada).
    func texts(ofPiece index: Int) -> [AlbumText] { piece(index)?.texts ?? [] }

    /// Pone una caja de texto nueva centrada en `center` (mm del pliego; si no, en el centro), la
    /// elige y empieza a escribir en ella.
    func addText(toPiece index: Int, at center: CGPoint? = nil) {
        guard var doc = document, let spec = spec(ofPiece: index) else { return }
        record(L("Añadir texto"))
        let size = CGSize(width: spec.pageWidthMM * 0.6, height: spec.pageHeightMM * 0.12)
        let middle = center ?? CGPoint(x: spec.spreadSize.width / 2, y: spec.spreadSize.height / 2)
        // Por defecto, el estilo del último texto que se puso (si hay alguno en el pliego).
        let style = texts(ofPiece: index).last?.style ?? AlbumTextStyle()
        let text = AlbumText(text: L("Texto"), rect: CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2,
                                                            width: size.width, height: size.height), style: style)
        guard update(index, in: &doc, { $0.texts.append(text) }) else { return }
        revision += 1
        document = doc
        selectedText = text.id
        editingText = text.id
        scheduleSave()
    }

    /// Cambia una caja de texto (su texto, su sitio, su estilo o su giro).
    func updateText(_ id: UUID, inPiece index: Int, action: String, _ change: (inout AlbumText) -> Void) {
        guard var doc = document, let current = texts(ofPiece: index).first(where: { $0.id == id }) else { return }
        var changed = current
        change(&changed)
        guard changed != current else { return }
        record(action)
        guard update(index, in: &doc, { spread in
            if let i = spread.texts.firstIndex(where: { $0.id == id }) { spread.texts[i] = changed }
        }) else { return }
        revision += 1
        document = doc
        scheduleSave()
    }

    /// Borra una caja de texto.
    func removeText(_ id: UUID, inPiece index: Int) {
        guard var doc = document else { return }
        record(L("Borrar texto"))
        guard update(index, in: &doc, { $0.texts.removeAll { $0.id == id } }) else { return }
        if selectedText == id { selectedText = nil }
        if editingText == id { editingText = nil }
        revision += 1
        document = doc
        scheduleSave()
    }

    /// Una copia de la caja, un poco desplazada, encima de todo.
    func duplicateText(_ id: UUID, inPiece index: Int) {
        guard var doc = document, var copy = texts(ofPiece: index).first(where: { $0.id == id }) else { return }
        record(L("Duplicar texto"))
        copy.id = UUID()
        copy.rect = copy.rect.offsetBy(dx: 5, dy: 5)
        guard update(index, in: &doc, { $0.texts.append(copy) }) else { return }
        selectedText = copy.id
        revision += 1
        document = doc
        scheduleSave()
    }

    /// «Traer al frente» (encima de los demás textos) o «Enviar al fondo».
    func reorderText(_ id: UUID, inPiece index: Int, toFront: Bool) {
        guard var doc = document else { return }
        record(toFront ? L("Traer al frente") : L("Enviar al fondo"))
        guard update(index, in: &doc, { spread in
            guard let i = spread.texts.firstIndex(where: { $0.id == id }) else { return }
            let text = spread.texts.remove(at: i)
            if toFront { spread.texts.append(text) } else { spread.texts.insert(text, at: 0) }
        }) else { return }
        revision += 1
        document = doc
        scheduleSave()
    }

    /// La portada es una sola foto en la tapa (de partida, o tal como se deja con «Una sola foto
    /// en la tapa»).
    var coverIsSinglePhoto: Bool {
        guard let cover = document?.cover, case .pages(nil, let right?) = cover.layout,
              case .cell = right.node, right.area == AlbumBlock.wholeArea else { return false }
        return true
    }

    /// «Una sola foto en la tapa»: deja la portada como al principio, con su primera foto (o la
    /// primera del álbum) a sangre en la tapa. Para portadas con otra rejilla de antes.
    func resetCover() {
        guard var doc = document, doc.cover != nil else { return }
        record(L("Portada"))
        let photo = doc.cover?.photos.first ?? doc.photos.first
        doc.cover = AlbumDocument.initialCover(photo: photo)
        revision += 1
        document = doc
        scheduleSave()
    }

    /// Pone una foto en una casilla de la portada (o la quita con `nil`). Las fotos de la portada
    /// son libres: no tocan la tira ni la cascada.
    func setCoverPhoto(_ photo: String?, inCell id: UUID) {
        guard let cover = document?.cover else { return }
        setLayout(cover.layout.settingPhoto(photo, in: id), forSpread: AlbumExport.coverIndex, action: L("Portada"))
        refreshPhotoInfo()
        analyzePending()
    }

    // MARK: - Retoques a mano (fase 2)

    /// Cambia la composición de una pieza a mano (guía, encuadre, otra composición, plantilla…).
    /// No pone candado: lo pone solo el usuario (sin él, el reparto puede rehacerlo).
    func setLayout(_ layout: AlbumSpreadLayout, forSpread index: Int, action: String? = nil) {
        guard var doc = document, !isRelayouting, piece(index) != nil else { return }
        record(action ?? L("Retocar el pliego"))
        let albumSpec = doc.spec
        guard update(index, in: &doc, { spread in
            spread.layout = layout
            // ⅓-⅔: la línea entre las partes vuelve a su tercio (igualar o ajustar la movían). Si la
            // composición no cumple la división, se deja: la división se aplica en la siguiente.
            if let division = spread.division, division.isAsymmetric, let parts = layout.divisionParts {
                spread.layout = .divided(division, left: parts.left, right: parts.right, spec: albumSpec.forSpread(spread))
            }
        }) else { return }
        revision += 1
        document = doc
        scheduleSave()
    }

    /// Cambia la separación entre fotos de este pliego. Si queda igual que la del álbum, se olvida
    /// el cambio.
    func setSpreadGap(_ value: Double, forSpread index: Int) {
        guard let doc = document, index != AlbumExport.coverIndex, doc.spreads.indices.contains(index) else { return }
        let value = min(max((value * 2).rounded() / 2, AlbumSpec.gapRange.lowerBound), AlbumSpec.gapRange.upperBound)
        guard value != doc.spec.forSpread(doc.spreads[index]).gapMM else { return }
        record(L("Separación entre fotos"))
        guard var updated = document, update(index, in: &updated, { spread in
            spread.gapMM = value == doc.spec.gapMM ? nil : value
        }) else { return }
        revision += 1
        document = updated
        scheduleSave()
    }

    /// Activa o desactiva «mantener las proporciones» en este pliego y lo recompone con su mejor
    /// composición así. Si queda como el álbum, se olvida el cambio.
    func toggleSpreadPrintRatios(_ index: Int) {
        guard let doc = document, index != AlbumExport.coverIndex, doc.spreads.indices.contains(index),
              !doc.spreads[index].layout.isFree else { return }
        let wanted = !doc.spec.forSpread(doc.spreads[index]).keepPrintRatios
        record(L("Mantener proporciones"))
        guard var updated = document else { return }
        var spread = updated.spreads[index]
        spread.keepPrintRatios = wanted == doc.spec.keepPrintRatios ? nil : wanted
        let spec = updated.spec.forSpread(spread)
        // Con sus mismas fotos, la mejor composición con la opción nueva (si tiene casillas vacías,
        // se queda la rejilla: no hay proporciones que mantener).
        if !spread.photos.isEmpty, !spread.layout.cells.contains(where: { $0.photo == nil }),
           let best = AlbumAutoLayout.alternatives(for: spread, document: updated, spec: spec, side: updated.singleSide(ofSpread: index), limit: 1).first {
            spread.layout = best
        }
        updated.spreads[index] = spread
        revision += 1
        document = updated
        scheduleSave()
    }

    /// Pasa el pliego a libre: cada casilla, un marco suelto en el mismo sitio. El reparto
    /// no toca los pliegos libres, tengan candado o no. Se vuelve a rejilla con «Otras composiciones» o una plantilla.
    func makeFree(_ index: Int) {
        guard let spread = piece(index), index != AlbumExport.coverIndex, !spread.layout.isFree,
              let spec = spec(ofPiece: index) else { return }
        setLayout(spread.layout.freed(spec), forSpread: index, action: L("Pliego libre"))
        // Un número de fotos pedido para la rejilla ya no tiene sentido (en un pliego vacío dejaría
        // «pendiente»): cuentan los marcos que haya.
        if var doc = document, doc.spreads.indices.contains(index), doc.spreads[index].manualCount != nil {
            doc.spreads[index].manualCount = nil
            document = doc
            scheduleSave()
        }
    }

    func toggleSpreadLock(_ index: Int) {
        guard piece(index) != nil else { return }
        record(L("Candado"))
        guard var doc = document, update(index, in: &doc, { $0.locked.toggle() }) else { return }
        revision += 1
        document = doc
        scheduleSave()
    }

    /// Cambia este pliego entre fotos a sangre y con margen blanco. Si queda como diga el álbum, se
    /// olvida el cambio.
    func toggleSpreadBleed(_ index: Int) {
        guard let doc = document, index != AlbumExport.coverIndex, doc.spreads.indices.contains(index) else { return }
        let wanted = !doc.spec.forSpread(doc.spreads[index]).fullBleed
        record(wanted ? L("A sangre") : L("Con margen"))
        guard var updated = document, update(index, in: &updated, { spread in
            spread.fullBleed = wanted == doc.spec.fullBleed ? nil : wanted
        }) else { return }
        revision += 1
        document = updated
        scheduleSave()
    }

    /// Fija o suelta una foto en su casilla. El candado del pliego no se toca.
    func togglePhotoLock(cell id: UUID, inSpread index: Int) {
        guard let spread = piece(index), let cell = spread.layout.cells.first(where: { $0.id == id }) else { return }
        let layout = spread.layout.updatingCell(id) { $0.locked.toggle() }
        setLayout(layout, forSpread: index, action: L("Fijar foto"))
    }

    /// Quita los candados de todos los pliegos y fotos.
    func unlockAll() {
        guard var doc = document else { return }
        record(L("Quitar candados"))
        for i in doc.spreads.indices {
            doc.spreads[i].locked = false
            for cell in doc.spreads[i].layout.cells where cell.locked {
                doc.spreads[i].layout = doc.spreads[i].layout.updatingCell(cell.id) { $0.locked = false }
            }
        }
        revision += 1
        document = doc
        scheduleSave()
    }

    /// Dónde está una foto: su pliego y su casilla.
    // MARK: - Soltar entre dos fotos de la tira

    /// A qué pliegos puede ir una foto soltada en el hueco `gap` de la tira (delante de la foto
    /// `gap`): el de las fotos de los dos lados. Si son distintos, hay que preguntar. Las fotos sin
    /// colocar y la propia foto que se mueve no cuentan.
    func stripGapSpreads(_ gap: Int, moving photo: String) -> (before: Int?, after: Int?) {
        guard let doc = document else { return (nil, nil) }
        let strip = doc.photos
        let before = strip[..<min(gap, strip.count)].last(where: { $0 != photo }).flatMap { location(of: $0)?.spread }
        let after = strip[min(gap, strip.count)...].first(where: { $0 != photo }).flatMap { location(of: $0)?.spread }
        return (before, after)
    }

    /// Mete `photo` en el pliego `target` en el sitio del hueco `gap` de la tira. Ese pliego pasa a
    /// tener una foto más (fijada a mano) y el de donde venía, una menos (en blanco si se queda sin
    /// ninguna). Los dos se recomponen (sin tocar su candado); los demás pliegos no se mueven.
    func insertFromStrip(_ photo: String, gap: Int, into target: Int) {
        guard var doc = document, !isRelayouting, doc.spreads.indices.contains(target) else { return }
        record(L("Llevar foto al pliego"))
        // La tira con la foto en su sitio nuevo (si no estaba en el álbum, entra ahí).
        doc.order = list(of: doc)
        var strip = doc.photos
        if let from = strip.firstIndex(of: photo) {
            strip.remove(at: from)
            strip.insert(photo, at: min(gap > from ? gap - 1 : gap, strip.count))
        } else {
            strip.insert(photo, at: min(gap, strip.count))
        }
        doc.photos = strip
        let source = location(of: photo)?.spread

        // El pliego que la recibe: sus fotos (con la nueva) en el orden de la tira.
        var wanted = Set(doc.spreads[target].photos)
        wanted.insert(photo)
        let photos = strip.filter(wanted.contains)
        recompose(&doc, target, with: photos, adding: photo)

        // El de donde venía, si es otro: sin ella.
        if let source, source != target {
            let rest = doc.spreads[source].photos.filter { $0 != photo }
            recompose(&doc, source, with: strip.filter(Set(rest).contains), removing: photo)
        }
        revision += 1
        document = doc
        selectedSpread = target
        refreshPhotoInfo()
        scheduleSave()
        analyzePending()
    }

    /// Rehace un pliego con estas fotos (en este orden), con su número fijado a mano.
    /// Un pliego libre no se recompone: gana o pierde el marco de la foto.
    private func recompose(_ doc: inout AlbumDocument, _ index: Int, with photos: [String], adding added: String? = nil, removing removed: String? = nil) {
        var spread = doc.spreads[index]
        let spec = doc.spec.forSpread(spread)
        if spread.layout.isFree {
            if let removed, let cell = spread.layout.cells.first(where: { $0.photo == removed }) {
                spread.layout = spread.layout.removing(cell.id)?.layout ?? spread.layout
            }
            if let added, !spread.layout.cells.contains(where: { $0.photo == added }) {
                let page = spec.pageRect(.left)
                spread.layout = spread.layout.addingFreePhoto(added, aspect: doc.info[added]?.aspect ?? folderFiles[added]?.size?.aspectRatio ?? 1.5,
                                                              at: CGPoint(x: page.midX, y: page.midY), spec: spec)
            }
        } else if photos.isEmpty {
            spread.layout = .empty
        } else {
            spread.layout = AlbumAutoLayout.composed(photos, cells: photos.count, document: doc, keeping: spread,
                                                     spec: spec, side: doc.singleSide(ofSpread: index))
        }
        spread.manualCount = photos.isEmpty ? nil : photos.count
        spread.reason = photos.isEmpty ? nil : .manualCount
        doc.spreads[index] = spread
    }

    func location(of photo: String) -> (spread: Int, cell: UUID)? {
        guard let doc = document else { return nil }
        for (i, spread) in doc.spreads.enumerated() {
            if let cell = spread.layout.cells.first(where: { $0.photo == photo }) { return (i, cell.id) }
        }
        return nil
    }

    /// Qué hacer al soltar una foto sobre una casilla que ya tiene otra.
    enum DropAction {
        /// Las dos cambian de sitio (aunque estén en pliegos distintos); no corre nada.
        case swap
        /// La nueva entra y la de antes vuelve a la tira justo detrás; los siguientes se rehacen.
        case replaceAndFlow
        /// La nueva entra y la de antes sale del álbum.
        case replaceAndRemove
    }

    /// Suelta `photo` en la casilla `cell` del pliego `index`. Si la casilla está vacía, entra sin más.
    func drop(_ photo: String, onCell cell: UUID, inSpread index: Int, action: DropAction) {
        guard var doc = document, !isRelayouting, doc.spreads.indices.contains(index),
              let target = doc.spreads[index].layout.cells.first(where: { $0.id == cell }), target.photo != photo else { return }
        record(L("Cambiar fotos de casilla"))
        let source = location(of: photo)
        let previous = target.photo
        if action == .swap, let source, let previous {
            // Las dos fotos cambian de casilla; los dos pliegos quedan retocados.
            doc.spreads[index].layout = doc.spreads[index].layout.settingPhoto(photo, in: cell)
            doc.spreads[source.spread].layout = doc.spreads[source.spread].layout.settingPhoto(previous, in: source.cell)
            revision += 1
            document = Self.withStripInAlbumOrder(doc)
            scheduleSave()
            return
        }
        if isManual {
            // A mano: la nueva entra en la casilla; la de antes sale del álbum y la casilla de donde
            // venía la nueva se queda vacía (eso sí queda por repartir).
            if !doc.photos.contains(photo) {
                let at = previous.flatMap { doc.photos.firstIndex(of: $0) }.map { $0 + 1 } ?? doc.photos.count
                doc.photos.insert(photo, at: at)
            }
            if action == .replaceAndRemove, let previous { doc.photos.removeAll { $0 == previous } }
            doc.spreads[index].layout = doc.spreads[index].layout.settingPhoto(photo, in: cell)
            if let source {
                doc.spreads[source.spread].layout = doc.spreads[source.spread].layout.settingPhoto(nil, in: source.cell)
                doc.pendingLayout = true
            }
            revision += 1
            document = doc
            refreshPhotoInfo()
            scheduleSave()
            analyzePending()
            return
        }
        // Sustituir: la tira pasa a tener la nueva en el sitio de la de antes.
        var strip = doc.spreads.flatMap(\.photos)
        strip.removeAll { $0 == photo }
        if let previous, let at = strip.firstIndex(of: previous) {
            strip[at] = photo
            // La de antes vuelve a la tira justo detrás de este pliego: así los anteriores no se tocan.
            if action == .replaceAndFlow {
                let last = doc.spreads[index].photos.last { $0 != photo && $0 != previous }
                let after = max(at, last.flatMap { strip.firstIndex(of: $0) } ?? at)
                strip.insert(previous, at: after + 1)
            }
        } else {
            // Casilla vacía: la foto va detrás de la última del pliego (o al principio).
            let before = doc.spreads.prefix(index + 1).flatMap(\.photos).last { $0 != photo }
            strip.insert(photo, at: before.flatMap { strip.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        // Lo que no estuviera en el álbum se conserva al final (no debería quedar nada).
        doc.photos = strip + doc.photos.filter { !strip.contains($0) && $0 != previous && $0 != photo }
        doc.spreads[index].layout = doc.spreads[index].layout.settingPhoto(photo, in: cell)
        // La casilla de donde venía se queda vacía hasta que el reparto la rehaga.
        var from = index + 1
        if let source {
            doc.spreads[source.spread].layout = doc.spreads[source.spread].layout.settingPhoto(nil, in: source.cell)
            from = min(from, source.spread)
        }
        document = doc
        refreshPhotoInfo()
        redistribute(from: autoStart(from))
        analyzePending()
    }

    /// Suelta una foto sobre un pliego (en una zona libre del pliego grande o en su miniatura): va a
    /// la primera casilla vacía o, si no hay, el pliego se recompone con una foto más. En la
    /// portada, la pone en la tapa.
    func dropOnSpread(_ photo: String, index: Int, at point: CGPoint? = nil) {
        guard var doc = document, !isRelayouting, let target = piece(index) else { return }
        if index == AlbumExport.coverIndex {
            if let cell = target.layout.cells.first { setCoverPhoto(photo, inCell: cell.id) }
            return
        }
        guard !target.photos.contains(photo) else { return }
        // En un pliego libre, la foto se queda donde se suelta (sin buscar casillas vacías).
        // Con casillas vacías, a la que mejor encaja con la proporción de la foto.
        if !target.layout.isFree, let spec = spec(ofPiece: index),
           let empty = target.layout.bestEmptyCell(for: doc.info[photo]?.aspect ?? folderFiles[photo]?.size?.aspectRatio, spec: spec) {
            drop(photo, onCell: empty, inSpread: index, action: .replaceAndFlow)
            return
        }
        record(L("Llevar foto al pliego"))
        let source = location(of: photo)
        // La foto pasa en la tira detrás de las de este pliego.
        doc.photos.removeAll { $0 == photo }
        let last = target.photos.last.flatMap { doc.photos.firstIndex(of: $0) }
        doc.photos.insert(photo, at: last.map { $0 + 1 } ?? min(doc.photos.count, doc.spreads.prefix(index).flatMap(\.photos).count))
        if target.layout.isFree {
            let spec = doc.spec.forSpread(target)
            // Sin punto (soltada en la miniatura): en el centro de la página con menos fotos, no en el lomo.
            let onLeft = target.layout.freeItems.filter { $0.rect.midX < spec.spineCenter }.count
            let onRight = target.layout.freeItems.count - onLeft
            let page = spec.pageRect(onLeft <= onRight ? .left : .right)
            // Si esa página ya tiene fotos, en cascada (12 mm más abajo y a la derecha por cada una)
            // para que no caiga justo encima de otra y la tape.
            let cascade = Double(min(onLeft, onRight)) * 12
            let center = point ?? CGPoint(x: page.midX + cascade, y: page.midY + cascade)
            // La proporción de la foto: la del análisis o, si aún no está (recién elegida), la del
            // fichero según la carpeta. Si no, el marco nacería en 3:2 aunque la foto sea vertical.
            let aspect = doc.info[photo]?.aspect ?? folderFiles[photo]?.size?.aspectRatio ?? 1.5
            doc.spreads[index].layout = target.layout.addingFreePhoto(photo, aspect: aspect, at: center, spec: spec)
        } else {
            doc.spreads[index].layout = AlbumAutoLayout.recomposed(target, adding: photo, document: doc, side: doc.singleSide(ofSpread: index))
        }
        doc.spreads[index].manualCount = nil
        if let source, source.spread != index {
            doc.spreads[source.spread].layout = doc.spreads[source.spread].layout.settingPhoto(nil, in: source.cell)
        }
        revision += 1
        if isManual || source == nil {
            if isManual { doc.pendingLayout = doc.pendingLayout || source != nil }
            document = doc
            refreshPhotoInfo()
            scheduleSave()
            analyzePending()
        } else if let source {
            // En automático, el pliego de donde venía se rehace (y lo que corra detrás).
            document = doc
            refreshPhotoInfo()
            redistribute(from: autoStart(source.spread))
            analyzePending()
        }
    }

    // MARK: - Casillas como las de una tabla

    /// Qué se le hace a una casilla.
    enum CellAction {
        case splitColumns, splitRows, merge(AlbumMergeSide), remove
    }

    /// Si se puede fusionar una casilla por ese lado (para encender o apagar la opción).
    func canMerge(cell id: UUID, side: AlbumMergeSide, inSpread index: Int) -> Bool {
        piece(index)?.layout.merging(id, side: side) != nil
    }

    /// Si la columna (o fila) de esta casilla se puede mover un paso hacia ese lado.
    func canMoveBranch(cell id: UUID, axis: AlbumSplitAxis, step: Int, inSpread index: Int) -> Bool {
        piece(index)?.layout.movingBranch(of: id, axis: axis, step: step) != nil
    }

    /// «Mover columna a la izquierda / a la derecha», «Mover fila arriba / abajo»: la columna (o
    /// fila) entera de la casilla, con su ancho (o su alto). Se deshace con ⌘Z.
    func moveBranch(cell id: UUID, axis: AlbumSplitAxis, step: Int, inSpread index: Int) {
        guard index != AlbumExport.coverIndex, let layout = piece(index)?.layout.movingBranch(of: id, axis: axis, step: step) else { return }
        setLayout(layout, forSpread: index, action: axis == .columns ? L("Mover columna") : L("Mover fila"))
    }

    /// ⌥ + arrastrar una foto sobre otra del mismo pliego: intercambia sus columnas o filas enteras
    /// (o las páginas). `false` si no se puede (y entonces se hace lo de siempre).
    @discardableResult
    func swapBranches(_ a: UUID, _ b: UUID, inSpread index: Int) -> Bool {
        guard index != AlbumExport.coverIndex, let layout = piece(index)?.layout.swappingBranches(a, b) else { return false }
        setLayout(layout, forSpread: index, action: L("Intercambiar columnas"))
        return true
    }

    func canRemove(cell id: UUID, inSpread index: Int) -> Bool {
        piece(index)?.layout.removing(id) != nil
    }

    /// Divide, fusiona o quita una casilla. El pliego queda con las casillas que se
    /// ven (sin número pendiente). La foto que sale del pliego sigue en el álbum: sin colocar en
    /// manual, o se reparte desde el pliego siguiente en automático.
    func cellAction(_ action: CellAction, cell id: UUID, inSpread index: Int) {
        guard var doc = document, !isRelayouting, index != AlbumExport.coverIndex, doc.spreads.indices.contains(index) else { return }
        let layout = doc.spreads[index].layout
        let result: (layout: AlbumSpreadLayout, displaced: String?)?
        let name: String
        switch action {
        case .splitColumns: result = (layout.splitting(id, axis: .columns), nil); name = L("Dividir casilla")
        case .splitRows: result = (layout.splitting(id, axis: .rows), nil); name = L("Dividir casilla")
        case .merge(let side): result = layout.merging(id, side: side); name = L("Fusionar casillas")
        case .remove: result = layout.removing(id); name = L("Quitar casilla")
        }
        guard let result else { return }
        record(name)
        doc.spreads[index].layout = result.layout
        doc.spreads[index].manualCount = nil
        revision += 1
        if result.displaced != nil && !isManual {
            document = doc
            redistribute(from: autoStart(index + 1))
            return
        }
        document = doc
        scheduleSave()
    }

    /// «Otras composiciones» del pliego, de mejor a peor (con las mismas fotos).
    /// `limit`: cuántas como mucho (más, para sacar de ellas las que cruzan el lomo).
    func alternatives(forSpread index: Int, limit: Int = 24) -> [AlbumSpreadLayout] {
        guard let doc = document, let spread = piece(index), let spec = spec(ofPiece: index) else { return [] }
        // Pliego con casillas vacías y sin fotos: otras rejillas vacías con el mismo número.
        if spread.photos.isEmpty {
            return AlbumAutoLayout.emptyLayouts(count: spread.layout.cells.count, spec: spec, side: singleSide(ofPiece: index), limit: limit)
        }
        // Con fotos y alguna casilla vacía: otras con el mismo número de casillas (las vacías se mantienen).
        if spread.layout.cells.contains(where: { $0.photo == nil }) {
            return AlbumAutoLayout.composedOptions(spread.photos, cells: spread.layout.cells.count, document: doc,
                                                   keeping: spread, spec: spec, side: singleSide(ofPiece: index), limit: limit)
        }
        return AlbumAutoLayout.alternatives(for: spread, document: doc, spec: spec, side: singleSide(ofPiece: index), limit: limit)
    }

    /// «Ajustar a las fotos»: con «Mantener las proporciones», cada casilla en la proporción de
    /// copia de su foto y una adaptándose para llenar; si no cabe (o sin la opción), cada casilla
    /// con la proporción exacta de su foto, como siempre.
    /// Con `place` (una página), solo esa página; la otra se queda como estaba.
    /// Con `recordingUndo: false`, va en el mismo paso de deshacer que el cambio de antes (al
    /// ajustar solo tras cambiar de composición).
    func fitToPhotos(forSpread index: Int, place: AlbumBlockPlace = .full, recordingUndo: Bool = true) {
        guard let result = fittedLayout(forSpread: index, place: place) else { return }
        if recordingUndo {
            setLayout(result, forSpread: index, action: L("Ajustar a las fotos"))
            return
        }
        guard var doc = document, !isRelayouting, update(index, in: &doc, { spread in
            spread.layout = result
        }) else { return }
        revision += 1
        document = doc
        scheduleSave()
    }

    /// Borrar con una casilla con foto elegida: la foto sale del álbum y la casilla se queda vacía.
    /// A mano y con «Mantener las proporciones», después se ajusta esa parte (en el mismo paso de
    /// deshacer): las fotos que quedan vuelven a su proporción y es la casilla vacía la que se adapta.
    func removePhoto(inCell id: UUID, inSpread index: Int) {
        guard let photo = piece(index)?.layout.cells.first(where: { $0.id == id })?.photo else { return }
        toggle(photo)
        guard isManual, spec(ofPiece: index)?.keepPrintRatios == true, let layout = piece(index)?.layout,
              layout.cells.contains(where: { $0.id == id }) else { return }
        let place: AlbumBlockPlace = {
            if let parts = layout.divisionParts, piece(index)?.division?.isAsymmetric == true {
                return parts.left.cells.contains { $0.id == id } ? .left : .right
            }
            if case .pages(let left, _) = layout { return left?.cells.contains { $0.id == id } == true ? .left : .right }
            return .full
        }()
        fitToPhotos(forSpread: index, place: place, recordingUndo: false)
    }

    /// «Estirar» de una parte del pliego (con «Mantener las proporciones»): encendido, esa parte
    /// llena su zona aunque una foto se aleje mucho de su proporción; apagado, solo dentro de un
    /// límite y, si no, con blanco alrededor. Se guarda en el pliego y la parte se rehace al
    /// momento con su misma rejilla (como «Ajustar a las fotos»). Un solo paso de deshacer.
    func setStretch(_ on: Bool, place: AlbumBlockPlace, forSpread index: Int) {
        guard var doc = document, !isRelayouting, doc.spreads.indices.contains(index) else { return }
        record(on ? L("Estirar") : L("No estirar"))
        var places = Set(doc.spreads[index].stretch ?? [])
        if on { places.insert(place) } else { places.remove(place) }
        doc.spreads[index].stretch = places.isEmpty ? nil : places.sorted { $0.rawValue < $1.rawValue }
        document = doc
        if var updated = document, var layout = fittedLayout(forSpread: index, place: place) {
            // Encendido: si la rejilla no llena ni dejando que una foto se adapte mucho, se estira
            // tal cual hasta ocupar toda su zona (es lo que se pide: el 100 %).
            if on { layout = Self.filling(layout, place: place) }
            updated.spreads[index].layout = layout
            document = updated
        }
        revision += 1
        scheduleSave()
    }

    /// La composición con el bloque de esa parte ocupando toda su zona (sin blanco alrededor).
    private static func filling(_ layout: AlbumSpreadLayout, place: AlbumBlockPlace) -> AlbumSpreadLayout {
        func whole(_ block: AlbumBlock?) -> AlbumBlock? { block.map { AlbumBlock(node: $0.node) } }
        switch (layout, place) {
        case (.full(let block), _): return .full(AlbumBlock(node: block.node))
        case (.pages(let left, let right), .left): return .pages(left: whole(left), right: right)
        case (.pages(let left, let right), .right): return .pages(left: left, right: whole(right))
        case (.pages(let left, let right), .full): return .pages(left: whole(left), right: whole(right))
        default: return layout
        }
    }

    /// Lo que deja «Ajustar a las fotos» en el pliego (o en una de sus partes), sin aplicarlo.
    private func fittedLayout(forSpread index: Int, place: AlbumBlockPlace) -> AlbumSpreadLayout? {
        guard let doc = document, let spread = piece(index), let spec = spec(ofPiece: index) else { return nil }
        let fitted = AlbumAutoLayout.printFitted(spread.layout, document: doc, spec: spec)
            ?? spread.layout.fittedToPhotos({ doc.info[$0]?.aspect }, spec: spec)
        var result = fitted
        // Solo una página: se coge esa del pliego ajustado y la otra, la de antes.
        if place != .full, case .pages(let left, let right) = spread.layout, case .pages(let fl, let fr) = fitted {
            result = place == .left ? .pages(left: fl, right: right) : .pages(left: left, right: fr)
        }
        // ⅓-⅔: solo esa parte, cada casilla con la proporción de su foto.
        if place != .full, let division = spread.division, division.isAsymmetric {
            result = spread.layout.fittingPart(place == .left ? .left : .right, division: division,
                                               aspect: { doc.info[$0]?.aspect }, spec: spec)
        }
        return aligned(result, place: place, in: spread, spec: spec)
    }

    /// Aplica una plantilla de collage a una página o al pliego entero, con sus fotos en orden.
    /// Con «Mantener las proporciones», sus medidas se reajustan a las proporciones de copia (sin
    /// cambiar su forma); si no cabe, queda con las de la plantilla.
    func apply(_ template: AlbumTemplates.Entry, to place: AlbumBlockPlace, inSpread index: Int) {
        guard let doc = document, let layout = piece(index)?.layout, let spec = spec(ofPiece: index) else { return }
        // Las fotos de esa parte, en orden (con casillas vacías, la plantilla también las deja vacías).
        let block = { (photos: [String], place: AlbumBlockPlace) -> AlbumBlock in
            let raw = AlbumBlock(node: template.node(with: photos))
            return AlbumAutoLayout.printFitted(raw, place: place, document: doc, spec: spec) ?? raw
        }
        // ⅓-⅔: en esa parte, con sus fotos.
        if place != .full, let spread = piece(index), spread.division?.isAsymmetric == true {
            let side: AlbumPageSide = place == .left ? .left : .right
            guard let current = sideBlock(side, of: spread),
                  let result = replacingSide(side, with: AlbumBlock(node: template.node(with: current.cells.compactMap(\.photo))), in: spread, spec: spec)
            else { return }
            setLayout(aligned(result, place: place, in: spread, spec: spec), forSpread: index, action: L("Plantilla"))
            return
        }
        switch (place, layout) {
        case (.full, _):
            setLayout(alignedPiece(.full(block(layout.cells.compactMap(\.photo), .full)), place: .full, index: index), forSpread: index, action: L("Plantilla"))
        case (.left, .pages(let left, let right)):
            setLayout(alignedPiece(.pages(left: block(left?.cells.compactMap(\.photo) ?? [], .left), right: right), place: .left, index: index),
                      forSpread: index, action: L("Plantilla"))
        case (.right, .pages(let left, let right)):
            setLayout(alignedPiece(.pages(left: left, right: block(right?.cells.compactMap(\.photo) ?? [], .right)), place: .right, index: index),
                      forSpread: index, action: L("Plantilla"))
        default:
            break
        }
    }

    /// Proporciones de las casillas de esa parte del pliego, en el orden en que una plantilla les
    /// pone las fotos (`nil` = casilla vacía o foto sin datos). Para ordenar las plantillas.
    func photoAspects(of place: AlbumBlockPlace, inSpread index: Int) -> [Double?] {
        guard let doc = document, let layout = piece(index)?.layout else { return [] }
        let cells: [AlbumCell]
        switch (place, layout) {
        case (.full, let layout): cells = layout.cells
        case (.left, _): cells = piece(index).flatMap { sideBlock(.left, of: $0) }?.cells ?? []
        case (.right, _): cells = piece(index).flatMap { sideBlock(.right, of: $0) }?.cells ?? []
        }
        // Las fotos van primero y en orden (`apply` les pone las fotos así); las vacías, al final.
        let photos = cells.compactMap(\.photo)
        return photos.map { doc.info[$0]?.aspect ?? folderFiles[$0]?.size?.aspectRatio } + Array(repeating: nil, count: cells.count - photos.count)
    }

    /// Fotos que tiene cada parte del pliego, para filtrar las plantillas.
    func photoCount(of place: AlbumBlockPlace, inSpread index: Int) -> Int {
        guard let layout = piece(index)?.layout else { return 0 }
        // Se cuentan las casillas (también las vacías), para que un pliego vacío tenga plantillas.
        switch (place, layout) {
        case (.full, let layout): return layout.cells.count
        case (.left, _): return piece(index).flatMap { sideBlock(.left, of: $0) }?.cells.count ?? 0
        case (.right, _): return piece(index).flatMap { sideBlock(.right, of: $0) }?.cells.count ?? 0
        }
    }

    // MARK: - Plantillas propias

    /// Guarda como plantilla la composición de esa parte (una página o el pliego entero).
    func saveComposition(named name: String, place: AlbumBlockPlace, inSpread index: Int) {
        guard let layout = piece(index)?.layout, let spec = spec(ofPiece: index) else { return }
        let name = name.trimmingCharacters(in: .whitespaces).isEmpty ? L("Mi composición") : name.trimmingCharacters(in: .whitespaces)
        guard let spread = piece(index) else { return }
        switch place {
        case .full:
            AlbumTemplateStore.shared.add(AlbumCompositionTemplate(name: name, spread: layout, spec: spec, division: spread.division,
                                                                   texts: spread.texts))
        case .left, .right:
            // Una página, o una parte de un pliego ⅓-⅔.
            if let block = sideBlock(place == .left ? .left : .right, of: spread) {
                AlbumTemplateStore.shared.add(AlbumCompositionTemplate(name: name, page: block, spec: spec))
            }
        }
    }

    /// Aplica una composición guardada a esa parte, con sus fotos en orden. También pone la
    /// separación y la sangre con las que se guardó.
    func applyComposition(_ template: AlbumCompositionTemplate, place: AlbumBlockPlace, inSpread index: Int) {
        guard var doc = document, doc.spreads.indices.contains(index), let layout = piece(index)?.layout else { return }
        record(L("Plantilla"))
        let spread = doc.spreads[index]
        switch (place, layout) {
        case (.full, _):
            doc.spreads[index].layout = template.spreadLayout(with: layout.cells.map(\.photo), spec: doc.spec.forSpread(spread))
            doc.spreads[index].division = template.division
            // Sus textos se suman a los que ya tenía el pliego.
            doc.spreads[index].texts += template.texts(for: doc.spec.forSpread(spread))
        case (.left, _) where spread.division?.isAsymmetric == true, (.right, _) where spread.division?.isAsymmetric == true:
            let side: AlbumPageSide = place == .left ? .left : .right
            guard let current = sideBlock(side, of: spread), let block = template.block(with: current.cells.map(\.photo)),
                  let result = replacingSide(side, with: block, in: spread, spec: doc.spec.forSpread(spread)) else { return }
            doc.spreads[index].layout = result
        case (.left, .pages(let left, let right)):
            doc.spreads[index].layout = .pages(left: template.block(with: left?.cells.map(\.photo) ?? []), right: right)
        case (.right, .pages(let left, let right)):
            doc.spreads[index].layout = .pages(left: left, right: template.block(with: right?.cells.map(\.photo) ?? []))
        default:
            return
        }
        // Los cortes casi alineados, alineados (solo en la parte que cambia).
        doc.spreads[index].layout = aligned(doc.spreads[index].layout, place: place, in: doc.spreads[index],
                                            spec: doc.spec.forSpread(doc.spreads[index]))
        // Separación y sangre de la plantilla (si coinciden con las del álbum, nada aparte).
        doc.spreads[index].fullBleed = template.fullBleed == doc.spec.fullBleed ? nil : template.fullBleed
        doc.spreads[index].gapMM = template.gapMM == doc.spec.gapMM ? nil : template.gapMM
        revision += 1
        document = doc
        scheduleSave()
    }

    /// Guarda el álbum abierto como plantilla de álbum.
    func saveAlbumTemplate(named name: String) {
        guard let doc = document else { return }
        let name = name.trimmingCharacters(in: .whitespaces).isEmpty ? (self.name ?? L("Mi álbum")) : name.trimmingCharacters(in: .whitespaces)
        AlbumTemplateStore.shared.add(AlbumTemplate(name: name, document: doc))
    }

    /// Aplica una plantilla de álbum al abierto: rehace los pliegos sin candado con ella.
    func applyAlbumTemplate(_ template: AlbumTemplate) {
        guard var doc = document, !isRelayouting else { return }
        record(L("Aplicar plantilla de álbum"))
        let result = template.apply(to: doc)
        doc.spreads = result.spreads
        doc.photos = result.photos
        doc.cover = result.cover ?? doc.cover
        doc.pendingTemplate = nil
        doc.pendingLayout = false
        revision += 1
        document = doc
        selectedSpread = 0
        refreshPhotoInfo()
        scheduleSave()
        analyzePending()
    }

    // MARK: - Exportación (fase 3)

    /// Carpeta del álbum abierto, donde van los pliegos exportados (junto a su `.caobaalbum`).
    var exportFolder: URL? {
        guard let library, let name else { return nil }
        return library.folder(of: name)
    }

    /// Tamaño real de cada foto de la carpeta, para los ppp efectivos.
    var pixelSizes: [String: PixelSize] {
        folderFiles.compactMapValues(\.size)
    }

    /// Fotos que se amplían demasiado en estos pliegos (todos si es `nil`).
    func resolutionIssues(spreads: [Int]? = nil) -> [AlbumExport.Issue] {
        guard let document else { return [] }
        return AlbumExport.issues(in: document, pixels: pixelSizes, spreads: spreads)
    }

    /// La sesión de las fotos, para `{sesion}` y `{fecha_sesion}` de los textos.
    var photoSession: RenameSession? {
        guard let window else { return nil }
        let layout = window.sessions.layout
        return window.sourceFolder.flatMap { layout.session(containing: $0) }
            .map { RenameSession(name: $0.name, dateText: layout.dateText($0.date)) }
    }

    /// La revisión antes de exportar: todo lo que conviene mirar en esos pliegos (todos si es `nil`).
    func review(spreads: [Int]? = nil) -> [AlbumReview.Item] {
        guard let document else { return [] }
        return AlbumReview.items(in: document, missing: missingPhotos, pixels: pixelSizes, spreads: spreads)
    }

    /// Lleva a un aviso de la revisión: su pliego en grande y, si tiene, su casilla elegida.
    func goTo(_ item: AlbumReview.Item) {
        showAllSpreads = false
        if let spread = item.spread { selectedSpread = spread }
        cellToSelect = item.cell
    }

    /// Fotos con una cara cerca del corte o en el lomo, para avisar antes de exportar.
    func faceIssues(spreads: [Int]? = nil) -> [AlbumExport.FaceIssue] {
        guard let document else { return [] }
        return AlbumExport.faceIssues(in: document, spreads: spreads)
    }

    /// Exporta el álbum entero o, con `only`, un pliego. Se guarda antes, y va con la hoja de
    /// progreso de siempre (que se puede cancelar).
    func export(only: Int? = nil) {
        guard let window, let document, let folder = exportFolder, let source = window.sourceFolder,
              !document.spreads.isEmpty, !isRelayouting else { return }
        flushSave()
        let session = photoSession
        window.jobRunner.run(openURL: folder) { progress in
            try await AlbumExport.export(document, photos: source, to: folder, only: only, session: session, progress: progress)
        }
    }

    // MARK: - Análisis de caras

    /// Analiza en segundo plano las fotos de la tira que aún no tienen caras. Al terminar,
    /// rehace el reparto desde el primer pliego que tenía alguna sin analizar.
    private func analyzePending() {
        analysisTask?.cancel()
        guard let doc = document, let source = window?.sourceFolder else { pendingAnalysis = 0; return }
        let pending = doc.allPhotos.filter { !(doc.info[$0]?.isAnalyzed ?? false) }
        pendingAnalysis = pending.count
        guard !pending.isEmpty else { return }
        let firstPending = doc.photos.firstIndex(of: pending[0]) ?? 0
        let albumName = name
        analysisTask = Task { [weak self] in
            await withTaskGroup(of: (String, AlbumPhotoInfo).self) { group in
                var queue = pending[...]
                let parallel = max(2, ProcessInfo.processInfo.activeProcessorCount / 2)
                func addNext() {
                    guard let photo = queue.popFirst() else { return }
                    let info = doc.info[photo] ?? AlbumPhotoInfo(aspect: 1.5, captureDate: .distantPast)
                    let url = AlbumPhotoRef.url(photo, base: source)
                    group.addTask { (photo, AlbumAnalyzer.analyze(url, info: info)) }
                }
                for _ in 0..<parallel { addNext() }
                for await (photo, info) in group {
                    guard !Task.isCancelled else { group.cancelAll(); return }
                    self?.store(info, for: photo, album: albumName)
                    addNext()
                }
            }
            guard !Task.isCancelled, let self, self.name == albumName else { return }
            // A mano no se recoloca nada al acabar de analizar: se aprovechará en el siguiente reparto.
            guard !self.isManual else { return }
            self.redistribute(from: self.autoStart(self.spreadIndex(ofPhotoAt: firstPending)))
        }
    }

    private func store(_ info: AlbumPhotoInfo, for photo: String, album: String?) {
        guard name == album, var doc = document, doc.photos.contains(photo) else { return }
        var analyzed = info
        // La fecha y el formato son los de la carpeta, por si cambiaron mientras tanto.
        if let current = doc.info[photo] { analyzed.aspect = current.aspect; analyzed.captureDate = current.captureDate }
        doc.info[photo] = analyzed
        document = doc
        pendingAnalysis = max(0, pendingAnalysis - 1)
    }

    // MARK: - Deshacer (con el deshacer de la ventana: ⌘Z, ⇧⌘Z y Edición › Deshacer)

    /// El deshacer de la ventana (lo pone la vista del álbum). Guarda hasta 50 pasos.
    @ObservationIgnored weak var undoManager: UndoManager? {
        didSet { undoManager?.levelsOfUndo = 50 }
    }
    /// Sube con cada paso, deshacer o rehacer, para que los botones ↶ ↷ se refresquen.
    private(set) var undoToken = 0
    /// Último paso apuntado, para juntar en uno los cambios seguidos de lo mismo (teclear una
    /// medida en los ajustes, pulsar varias veces el número de fotos).
    @ObservationIgnored private var lastRecord: (action: String, date: Date)?

    /// Lo que se deshace: todo el álbum menos las caras analizadas (no cambian el álbum).
    private struct Snapshot: Sendable {
        var photos: [String]
        var spreads: [AlbumSpread]
        var spec: AlbumSpec
        var cover: AlbumSpread?
        var autoLayout: Bool
        var pendingLayout: Bool
    }

    private var snapshot: Snapshot? {
        document.map { Snapshot(photos: $0.photos, spreads: $0.spreads, spec: $0.spec, cover: $0.cover,
                                autoLayout: $0.autoLayout, pendingLayout: $0.pendingLayout) }
    }

    /// Apunta un paso antes de cambiar el álbum. Lo llama cada acción del usuario (no el reparto,
    /// que va en el mismo paso que lo provocó, ni el análisis de caras).
    private func record(_ action: String) {
        guard let undoManager, let before = snapshot else { return }
        // Lo mismo otra vez en menos de un segundo es el mismo paso.
        if let last = lastRecord, last.action == action, Date().timeIntervalSince(last.date) < 1, undoManager.canUndo {
            lastRecord = (action, Date())
            return
        }
        lastRecord = (action, Date())
        register(before, action: action, album: name)
        undoToken += 1
    }

    private func register(_ state: Snapshot, action: String, album: String?) {
        undoManager?.registerUndo(withTarget: self) { workspace in
            MainActor.assumeIsolated { workspace.restore(state, action: action, album: album) }
        }
        undoManager?.setActionName(action)
    }

    /// Vuelve a un estado guardado y deja el de ahora para rehacer (o deshacer otra vez).
    private func restore(_ state: Snapshot, action: String, album: String?) {
        guard name == album, let current = snapshot, var doc = document else { return }
        register(current, action: action, album: album)
        // Si se estaba calculando un reparto, ya no vale.
        relayoutTask?.cancel()
        isRelayouting = false
        revision += 1
        lastRecord = nil
        doc.photos = state.photos
        doc.spreads = state.spreads
        doc.spec = state.spec
        doc.cover = state.cover
        doc.autoLayout = state.autoLayout
        doc.pendingLayout = state.pendingLayout
        document = doc
        selectedSpread = max(firstPiece, min(selectedSpread, max(0, doc.spreads.count - 1)))
        refreshPhotoInfo()
        analyzePending()
        scheduleSave()
        undoToken += 1
    }

    func undo() { undoManager?.undo() }
    func redo() { undoManager?.redo() }

    /// Olvida el historial de este álbum (al abrir otro o cambiar de carpeta).
    func clearUndo() {
        undoManager?.removeAllActions(withTarget: self)
        lastRecord = nil
        undoToken += 1
    }

    // MARK: - Guardado

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.flushSave()
        }
    }

    /// Guarda ya lo pendiente (al cambiar de álbum o de carpeta).
    func flushSave() {
        saveTask?.cancel()
        saveTask = nil
        guard let document, let name else { return }
        write(document, as: name)
    }

    private func write(_ doc: AlbumDocument, as albumName: String) {
        guard let library else { return }
        // Se guarda la lista del panel tal como se ve (con las fotos nuevas de la carpeta en su sitio).
        var doc = doc
        doc.order = list(of: doc)
        do {
            try doc.save(to: library.file(of: albumName))
        } catch {
            lastError = L("No se puede guardar el álbum: \(error.localizedDescription)")
        }
    }
}
