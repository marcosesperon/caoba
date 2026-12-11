import Foundation

/// Sección `contactSheet` del `.caoba` de la carpeta de fotos: la lista de fotos del Contact
/// Sheet (la misma que la del Slideshow: fotos, orden, cuáles se han quitado de la hoja y de dónde
/// salen). Sin ella, la lista sigue a la carpeta con todas las fotos dentro. No es protegida:
/// «Reiniciar» la quita con el resto.
public struct ContactSheetList: Codable, Sendable, Equatable {
    public static let sectionName = "contactSheet"

    /// La lista: `excluded` son las fotos que están en la lista pero no en la hoja.
    public var list: SlideshowPhotoList

    public init(list: SlideshowPhotoList = SlideshowPhotoList()) {
        self.list = list
    }

    public static func load(from folder: URL) -> ContactSheetList? {
        CaobaConfig.readSection(sectionName, as: ContactSheetList.self, from: folder)
    }

    public func save(in folder: URL) throws {
        try CaobaConfig.writeSection(Self.sectionName, value: self, in: folder)
    }

    /// Mueve una foto para que quede justo delante de `before` (o al final, con `nil`). Es lo que
    /// pasa al soltarla en la hoja: el resto conserva su orden. Si la foto no estaba, entra.
    public static func move(_ photo: String, before: String?, in order: [String]) -> [String] {
        guard photo != before else { return order }
        var result = order.filter { $0 != photo }
        let index = before.flatMap { result.firstIndex(of: $0) } ?? result.endIndex
        result.insert(photo, at: index)
        return result
    }

    /// Soltar `photo` encima de `target`: las dos se cambian de sitio en la lista. Si `photo` no
    /// estaba en la lista, ocupa el sitio de `target` y `target` pasa al final. Quién sale de la
    /// hoja (la de antes, si `photo` venía de la lista) lo decide quien llama.
    public static func replace(_ target: String, with photo: String, in order: [String]) -> [String] {
        guard photo != target, let t = order.firstIndex(of: target) else { return order }
        var result = order
        if let p = result.firstIndex(of: photo) {
            result.swapAt(p, t)
        } else {
            result[t] = photo
            result.append(target)
        }
        return result
    }
}
