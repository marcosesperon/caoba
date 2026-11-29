import Foundation

// Mover y duplicar pliegos enteros.

extension AlbumDocument {
    /// Si el pliego `index` se puede mover a `destination` (delante del que está ahí ahora; el
    /// número de pliegos es el final). Con primer y último pliego de una página, esos dos no se
    /// mueven y ningún otro va a su sitio: perdería una página.
    public func canMoveSpread(from index: Int, to destination: Int) -> Bool {
        guard spreads.indices.contains(index), (0...spreads.count).contains(destination) else { return false }
        // Dónde queda, contando que sale de su sitio.
        let final = destination > index ? destination - 1 : destination
        guard final != index else { return false }
        if spec.singleFirstLast {
            let last = spreads.count - 1
            if index == 0 || index == last || final == 0 || final == last { return false }
        }
        return true
    }

    /// El álbum con el pliego `index` delante del que está en `destination`, entero (con sus fotos
    /// y su composición) y con candado. La tira cambia con él: va en el orden de los pliegos, y las
    /// fotos sin colocar, al final en su orden. `nil` si no se puede mover.
    public func movingSpread(from index: Int, to destination: Int) -> AlbumDocument? {
        guard canMoveSpread(from: index, to: destination) else { return nil }
        var doc = self
        var spread = doc.spreads.remove(at: index)
        spread.locked = true
        doc.spreads.insert(spread, at: destination > index ? destination - 1 : destination)
        let placed = doc.spreads.flatMap(\.photos)
        let inSpreads = Set(placed)
        doc.photos = placed + photos.filter { !inSpreads.contains($0) }
        return doc
    }

    /// El álbum con una copia del pliego `index` detrás: la misma composición y opciones, con las
    /// casillas vacías y candado (una foto no puede estar dos veces).
    public func duplicatingSpread(at index: Int) -> AlbumDocument? {
        guard spreads.indices.contains(index) else { return nil }
        var doc = self
        let original = spreads[index]
        var copy = AlbumSpread(layout: original.layout.withoutPhotos, locked: true, fullBleed: original.fullBleed)
        copy.gapMM = original.gapMM
        copy.keepPrintRatios = original.keepPrintRatios
        doc.spreads.insert(copy, at: index + 1)
        if let count = doc.spec.spreads { doc.spec.spreads = max(count, doc.spreads.count) }
        return doc
    }
}
