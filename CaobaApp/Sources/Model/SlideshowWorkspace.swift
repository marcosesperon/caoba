import Foundation
import Observation
import CaobaCore

/// Los slideshows con nombre de la sesión de una ventana (`Slideshows/<nombre>/`) y el que está
/// abierto (`SlideshowDocument`). Crea, abre, duplica, renombra y borra, y pasa a uno con nombre el
/// slideshow que se guardaba en el `.caoba` de la carpeta.
///
/// Vive en `AppState` (no en la vista) para que el slideshow siga abierto al cambiar de módulo.
@MainActor
@Observable
final class SlideshowWorkspace {
    /// La ventana dueña (la pone `AppState` al crearse).
    @ObservationIgnored weak var window: AppState?

    /// La carpeta de slideshows de la sesión; `nil` sin origen.
    private(set) var library: AlbumLibrary?
    private(set) var names: [String] = []
    /// Slideshow abierto.
    private(set) var name: String?
    private(set) var document: SlideshowDocument?
    var lastError: String?

    /// Nombre del slideshow que sale al pasar el del `.caoba` de antes.
    static var convertedName: String { L("Slideshow") }

    // MARK: - Carpeta

    /// Con otra carpeta de origen, se buscan sus slideshows (y se pasa el de antes, si lo hay).
    /// La primera vez se abre el primero; al cambiar de sesión, el abierto se cierra y no se abre
    /// ninguno (como en el álbum y el Collage). Con la misma carpeta, solo se pone al día la lista.
    func folderChanged() {
        guard let window, let source = window.sourceFolder else {
            closeCurrent()
            library = nil; names = []
            return
        }
        let layout = window.sessions.layout
        let folder = layout.session(containing: source).map { layout.output(.slideshow, in: $0) }
            ?? source.appendingPathComponent(SessionLayout.defaultOutputs[.slideshow] ?? "Slideshows", isDirectory: true)
        guard library?.folder != folder else { document?.refreshList(); return }
        let firstTime = library == nil
        // Primero se cierra el abierto (guardado en SU carpeta) y luego se cambia de carpeta.
        closeCurrent()
        library = .slideshows(folder: folder)
        let converted = convertLegacy(from: source, window: window)
        reloadNames()
        open(converted ?? (firstTime ? names.first : nil))
    }

    /// El slideshow que se guardaba en el `.caoba` de la carpeta pasa a `Slideshows/Slideshow/`.
    /// Solo si aún no hay carpeta de slideshows: así se hace una vez. El `.caoba` no se toca (la
    /// versión de antes lo sigue leyendo). Devuelve el nombre del creado.
    private func convertLegacy(from source: URL, window: AppState) -> String? {
        guard let library, !FileManager.default.fileExists(atPath: library.folder.path),
              let legacy = SlideshowPreset.load(from: source) else { return nil }
        let folder = window.files.map { (name: $0.name, isLandscape: $0.size?.isLandscape) }
        let named = legacy.convertedToNamed(folder: folder)
        let name = Self.convertedName
        do {
            try named.save(to: library.file(of: name))
            return name
        } catch {
            lastError = L("No se puede pasar el slideshow de la sesión a «\(name)»: \(error.localizedDescription)")
            return nil
        }
    }

    /// Cierra el abierto: guarda lo pendiente donde estaba y corta lo que va en segundo plano.
    private func closeCurrent() {
        document?.close()
        document = nil
        name = nil
    }

    /// Antes de salir del módulo o de cerrar la ventana: se guarda ya lo pendiente.
    func flushSave() { document?.flushSave() }

    private func reloadNames() {
        names = library?.albumNames() ?? []
    }

    // MARK: - Abrir, crear, duplicar, renombrar, borrar

    func open(_ slideshowName: String?) {
        closeCurrent()
        guard let library, let window, let slideshowName else { return }
        do {
            let preset = try SlideshowPreset.load(fromFile: library.file(of: slideshowName))
            let doc = SlideshowDocument(app: window)
            doc.open(preset, file: library.file(of: slideshowName), video: videoURL(of: slideshowName))
            document = doc
            name = slideshowName
        } catch {
            lastError = L("No se puede abrir el slideshow «\(slideshowName)»: \(error.localizedDescription)")
        }
    }

    /// Slideshow nuevo de Fotos o de Collages y con su formato (ninguno de los dos se cambia
    /// después), con la lista de la sesión (los JPG, siguiendo a la carpeta) y, si se elige, una
    /// plantilla (su formato ya viene en `format`; no cambia el tipo).
    func create(named requested: String, mode: SlideshowDocument.Mode, format: VideoFormat = .landscape16x9, template: SlideshowPreset? = nil) {
        guard let library, let window else { return }
        let newName = library.uniqueName(requested.isEmpty ? L("Slideshow") : requested)
        var preset = SlideshowPreset()
        preset.mode = mode.rawValue
        preset.videoFormat = format.rawValue
        preset.photoList = SlideshowPhotoList()
        do {
            try preset.save(to: library.file(of: newName))
        } catch {
            lastError = L("No se puede crear el slideshow: \(error.localizedDescription)")
            return
        }
        reloadNames()
        closeCurrent()
        let doc = SlideshowDocument(app: window)
        doc.open(preset, file: library.file(of: newName), video: videoURL(of: newName), template: template)
        doc.flushSave()
        document = doc
        name = newName
    }

    /// Copia del abierto (para sacar otra versión). El vídeo generado no se copia.
    func duplicate() {
        guard let library, let name, let document else { return }
        document.flushSave()
        let copyName = library.uniqueName(L("\(name) copia"))
        do {
            try FileManager.default.createDirectory(at: library.folder(of: copyName), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: library.file(of: name), to: library.file(of: copyName))
        } catch {
            lastError = L("No se puede duplicar: \(error.localizedDescription)")
            return
        }
        reloadNames()
        open(copyName)
    }

    /// Cambia el nombre: su carpeta y su fichero (el vídeo ya generado se queda con su nombre).
    func rename(to requested: String) {
        guard let library, let name else { return }
        let target = AlbumLibrary.cleanName(requested)
        guard !target.isEmpty, target != name else { return }
        guard !names.contains(where: { $0.lowercased() == target.lowercased() && $0 != name }) else {
            lastError = L("Ya hay un slideshow que se llama «\(target)».")
            return
        }
        document?.flushSave()
        do {
            try library.rename(name, to: target)
            reloadNames()
            open(target)
        } catch {
            lastError = L("No se puede renombrar: \(error.localizedDescription)")
        }
    }

    /// Borra el abierto: su carpeta va a la Papelera (con el vídeo generado dentro).
    func deleteCurrent() {
        guard let library, let name else { return }
        document?.close()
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

    // MARK: - Vídeo

    /// El vídeo de un slideshow: `Slideshows/<nombre>/<nombre>.mp4`.
    private func videoURL(of slideshowName: String) -> URL {
        library?.folder(of: slideshowName).appendingPathComponent(slideshowName).appendingPathExtension("mp4")
            ?? URL(fileURLWithPath: "/")
    }

    /// Carpeta del abierto, donde va el vídeo (junto a su fichero).
    var outputFolder: URL? {
        guard let library, let name else { return nil }
        return library.folder(of: name)
    }
}
