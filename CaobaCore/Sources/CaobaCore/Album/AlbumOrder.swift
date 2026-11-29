import Foundation

/// La lista del panel de fotos: todas las fotos de la carpeta en un solo orden, estén o no en el
/// álbum. Las del álbum van en el orden de la tira (la que usa el reparto); las demás, en su
/// sitio entre ellas. Todo son funciones sin estado: la lista se rehace cada vez a partir de lo
/// guardado (`AlbumDocument.order`), la tira y lo que hay en la carpeta.
public enum AlbumOrder {
    /// Orden por nombre como en Finder («foto 2» antes que «foto 10»). Se mira el nombre del
    /// fichero (las fotos de otras carpetas llevan su ruta delante) y, si coincide, la ruta.
    public static func byName(_ a: String, _ b: String) -> Bool {
        let na = AlbumPhotoRef.displayName(a), nb = AlbumPhotoRef.displayName(b)
        let order = na.localizedStandardCompare(nb)
        return order == .orderedSame ? a.localizedStandardCompare(b) == .orderedAscending : order == .orderedAscending
    }

    /// La lista completa. Parte de `order` (lo guardado), pone las fotos del álbum en el orden de
    /// `photos` (las demás siguen pegadas a la foto que tenían delante) y coloca por nombre las que
    /// no estaban: las nuevas de la carpeta o todas, en un álbum de antes sin `order`. Las fotos
    /// que ya no están en la carpeta (ni en el álbum) desaparecen.
    public static func list(order: [String], photos: [String], folder: [String]) -> [String] {
        let known = Set(folder).union(photos)
        var seen = Set<String>()
        let base = order.filter { known.contains($0) && seen.insert($0).inserted }
        var result = following(photos, previous: base)
        let present = Set(result)
        var missing = Set<String>()
        for name in folder.sorted(by: byName) where !present.contains(name) && missing.insert(name).inserted {
            // Delante de la primera que vaya después por nombre (o al final).
            let at = result.firstIndex { byName(name, $0) } ?? result.count
            result.insert(name, at: at)
        }
        return result
    }

    /// `previous` con las fotos de `photos` en el orden de `photos`. Las que no están en el álbum
    /// siguen a la foto del álbum que tenían delante (las del principio, al principio); así, al
    /// mover o intercambiar fotos del álbum, las de fuera no se desordenan, y una foto que sale del
    /// álbum se queda donde estaba.
    static func following(_ photos: [String], previous: [String]) -> [String] {
        let album = Set(photos)
        var head: [String] = []
        var tails: [String: [String]] = [:]
        var anchor: String?
        for name in previous {
            if album.contains(name) {
                anchor = name
            } else if let anchor {
                tails[anchor, default: []].append(name)
            } else {
                head.append(name)
            }
        }
        var seen = Set<String>()
        var result = head
        for photo in photos where seen.insert(photo).inserted {
            result.append(photo)
            result += tails[photo] ?? []
        }
        return result
    }

    /// Dónde entra en la tira una foto que se mete en el álbum: detrás de las del álbum que tiene
    /// delante en la lista. Si no está en la lista, al final.
    public static func stripIndex(of photo: String, in list: [String], photos: [String]) -> Int {
        guard let position = list.firstIndex(of: photo) else { return photos.count }
        let album = Set(photos)
        return list[..<position].filter { album.contains($0) && $0 != photo }.count
    }

    /// El hueco de la tira que corresponde al hueco `gap` de la lista (delante de `list[gap]`):
    /// cuántas fotos del álbum hay antes.
    public static func stripGap(_ gap: Int, in list: [String], photos: [String]) -> Int {
        let album = Set(photos)
        return list[..<min(max(gap, 0), list.count)].filter(album.contains).count
    }

    /// La lista ordenada por nombre o por fecha (`date`), y la tira que sale de ella. Las fotos de
    /// `fixed` (de pliegos con candado o fijadas en su casilla) se quedan en su sitio de la tira;
    /// las demás del álbum ocupan los otros sitios en el orden nuevo.
    public static func sorted(_ list: [String], photos: [String], fixed: Set<String>,
                              date: ((String) -> Date)? = nil) -> (list: [String], photos: [String]) {
        let ordered = list.sorted { a, b in
            if let date {
                let da = date(a), db = date(b)
                if da != db { return da < db }
            }
            return byName(a, b)
        }
        let album = Set(photos)
        var movable = ordered.filter { album.contains($0) && !fixed.contains($0) }.makeIterator()
        let strip = photos.map { fixed.contains($0) ? $0 : (movable.next() ?? $0) }
        return (following(strip, previous: ordered), strip)
    }
}
