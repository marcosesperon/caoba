import Foundation
import CaobaCore

/// Lo que hace falta para llenar la lista de fotos de Álbum y de Collage desde el disco: las fotos
/// de una carpeta (todas o las de una etiqueta de Finder), sus etiquetas, y los ficheros
/// arrastrados desde Finder (copiándolos a la sesión o enlazándolos).
///
/// Cada foto se guarda como ruta respecto a la carpeta de JPG (`base`) si está dentro de la
/// sesión (`root`); si no, con la ruta completa (ver `AlbumPhotoRef`).
struct PhotoListFiles {
    let base: URL
    let root: URL

    /// Las rutas guardadas de las fotos de una carpeta (solo esa carpeta, sin subcarpetas).
    func photos(inFolder folder: URL) -> [String] {
        Self.images(in: folder).map { AlbumPhotoRef.ref(for: $0, base: base, root: root) }
    }

    /// Las rutas guardadas de las fotos de una carpeta que llevan esa etiqueta de Finder.
    func photos(inFolder folder: URL, tag: String) -> [String] {
        Self.images(in: folder)
            .filter { Self.finderTags(of: $0).contains { $0.name == tag } }
            .map { AlbumPhotoRef.ref(for: $0, base: base, root: root) }
    }

    /// Ficheros arrastrados desde Finder: cuáles están fuera de la sesión (para preguntar si se
    /// copian o se enlazan). Solo cuentan las imágenes.
    func outside(_ urls: [URL]) -> [URL] {
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
        return urls.filter { !$0.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(rootPath + "/") }
    }

    /// Las rutas guardadas de unos ficheros arrastrados. Los de fuera de la sesión, con `copy`, se
    /// copian antes a `destination` (sin pisar ninguno); si no, se enlazan. Si alguno no se puede
    /// copiar, se salta y se devuelve el error para enseñarlo.
    func importFiles(_ urls: [URL], copy: Bool, into destination: URL?) -> (photos: [String], error: String?) {
        let images = urls.filter { SupportedFormats.isImage($0, includingRaw: false) }
        let outsideSet = Set(outside(images))
        var lastError: String?
        let photos = images.compactMap { url -> String? in
            guard copy, outsideSet.contains(url), let destination else { return AlbumPhotoRef.ref(for: url, base: base, root: root) }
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
        return (photos, lastError)
    }

    /// Las etiquetas de Finder de las fotos de una carpeta, con su color y cuántas fotos tiene
    /// cada una. Primero las de color, en el orden de Finder; luego las demás, por nombre.
    static func tags(inFolder folder: URL) -> [FinderTag] {
        var found: [String: FinderTag] = [:]
        for url in images(in: folder) {
            for tag in finderTags(of: url) {
                found[tag.name, default: FinderTag(name: tag.name, color: tag.color, count: 0)].count += 1
            }
        }
        return found.values.sorted { a, b in
            if (a.color == 0) != (b.color == 0) { return a.color != 0 }
            if a.color != b.color { return FinderTag.finderOrder(a.color) < FinderTag.finderOrder(b.color) }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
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

    private static func images(in folder: URL) -> [URL] {
        (try? FolderScanner().listImageURLs(in: folder)) ?? []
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
}
