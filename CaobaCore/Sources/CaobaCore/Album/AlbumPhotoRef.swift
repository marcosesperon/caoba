import Foundation

/// Cómo se guarda cada foto de un álbum: un texto con su ruta respecto a la carpeta de JPG de la
/// sesión (`base`). Una foto de esa carpeta es solo su nombre (como siempre: los álbumes de antes
/// valen tal cual); una de una subcarpeta u otra carpeta de la sesión, `Selección/foto.jpg` o
/// `../Otra/foto.jpg`; y una enlazada fuera de la sesión, su ruta completa (empieza por «/»).
public enum AlbumPhotoRef {
    /// El fichero de una foto del álbum.
    public static func url(_ ref: String, base: URL) -> URL {
        ref.hasPrefix("/") ? URL(fileURLWithPath: ref) : base.appendingPathComponent(ref).standardizedFileURL
    }

    /// Lo que se guarda para un fichero: su ruta respecto a `base` si está dentro de `root` (la
    /// carpeta de la sesión); si no, la ruta completa.
    public static func ref(for url: URL, base: URL, root: URL) -> String {
        let file = components(url), from = components(base), session = components(root)
        guard file.count > session.count, Array(file.prefix(session.count)) == session else { return path(url) }
        // Lo que comparten la foto y la carpeta de JPG; desde ahí, subir lo que falte y bajar.
        var common = 0
        while common < min(file.count - 1, from.count), file[common] == from[common] { common += 1 }
        let ups = Array(repeating: "..", count: from.count - common)
        return (ups + file[common...]).joined(separator: "/")
    }

    /// El nombre que se enseña: el del fichero.
    public static func displayName(_ ref: String) -> String {
        (ref as NSString).lastPathComponent
    }

    /// Enlazada fuera de la sesión (ruta completa).
    public static func isLinked(_ ref: String) -> Bool { ref.hasPrefix("/") }

    /// Las partes de la ruta, sin enlaces simbólicos (en macOS `/tmp` es `/private/tmp`) ni «..».
    private static func components(_ url: URL) -> [String] {
        Array(URL(fileURLWithPath: path(url)).pathComponents.dropFirst())
    }

    private static func path(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}
