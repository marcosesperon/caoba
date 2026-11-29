import Foundation
import CoreGraphics

// Otras composiciones de una sola página (o del pliego entero cruzando el lomo), para las
// pastillas que salen sobre el pliego: ‹ › para recorrerlas y «al azar».

extension AlbumAutoLayout {
    /// Las mejores composiciones de una página de un pliego compuesto página a página, con sus
    /// mismas fotos en el mismo orden (y sus casillas vacías, que siguen vacías), de mejor a peor y
    /// sin repetidas. La otra página no se toca. Vacía si el pliego cruza el lomo o esa página no
    /// tiene nada.
    public static func pageOptions(_ spread: AlbumSpread, side: AlbumPageSide, document: AlbumDocument,
                                   spec: AlbumSpec? = nil, limit: Int = 24) -> [AlbumBlock] {
        let spec = spec ?? document.spec.forSpread(spread)
        guard case .pages(let left, let right) = spread.layout, let block = side == .left ? left : right else { return [] }
        let unknown = AlbumPhotoInfo(aspect: 1.5, captureDate: .distantPast)
        // Las casillas vacías, como fotos 3:2 de relleno (igual que en `composedOptions`).
        let photos = block.cells.enumerated().map { i, cell in
            cell.photo.map { Photo(name: $0, info: document.info[$0] ?? unknown) } ?? Photo(name: "·\(i)", info: unknown)
        }
        guard !photos.isEmpty else { return [] }
        let fillers = Set(photos.map(\.name).filter { $0.hasPrefix("·") })
        var seen = Set<[Int]>()
        var result: [AlbumBlock] = []
        for option in Planner(photos: photos, spec: spec).pages(start: 0, count: photos.count, place: side == .left ? .left : .right) {
            var node = option.block.node
            for cell in node.cells where cell.photo.map(fillers.contains) ?? false {
                node = node.updatingCell(cell.id) { $0.photo = nil }
            }
            // Los cortes casi alineados de la página, alineados.
            let info = Dictionary(photos.map { ($0.name, $0.info) }, uniquingKeysWith: { a, _ in a })
            let aligned = AlbumSpreadLayout.pages(left: AlbumBlock(node: node, area: option.block.area), right: nil)
                .aligningCuts(spec, tolerance: spec.alignToleranceMM, info: info)
            guard case .pages(let alignedBlock?, _) = aligned else { continue }
            let candidate = alignedBlock
            // Sin repetidas: dos árboles distintos pueden dejar las casillas en el mismo sitio.
            let shape = candidate.cellRects(in: spec.pageContent(.left), gap: spec.gapMM)
                .flatMap { [$0.rect.minX, $0.rect.minY, $0.rect.width, $0.rect.height].map { Int($0.rounded()) } }
            guard seen.insert(shape).inserted else { continue }
            result.append(candidate)
            if result.count >= limit { break }
        }
        return result
    }

    /// El pliego con otra composición en una página: `block` en `side` y la otra como estaba.
    public static func replacingPage(_ layout: AlbumSpreadLayout, side: AlbumPageSide, with block: AlbumBlock) -> AlbumSpreadLayout {
        guard case .pages(let left, let right) = layout else { return layout }
        return side == .left ? .pages(left: block, right: right) : .pages(left: left, right: block)
    }

    /// Las composiciones de un pliego que cruzan el lomo (una o varias fotos a doble página), de
    /// mejor a peor, a partir de sus «otras composiciones» (`options`).
    public static func spineOptions(_ options: [AlbumSpreadLayout]) -> [AlbumSpreadLayout] {
        options.filter { if case .full = $0 { return true }; return false }
    }

    /// «Separar en páginas»: la mejor de sus «otras composiciones» (`options`) que va página a página.
    public static func bestPages(_ options: [AlbumSpreadLayout]) -> AlbumSpreadLayout? {
        options.first { if case .pages = $0 { return true }; return false }
    }
}
