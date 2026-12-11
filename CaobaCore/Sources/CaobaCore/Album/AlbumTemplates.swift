import Foundation
import CoreGraphics

/// Plantillas de collage que sirven como rejilla de un pliego: las rectangulares que no se pisan
/// y que se pueden partir con cortes rectos de lado a lado (666 de las 1049). Se pasan a árbol
/// de cortes una sola vez; al aplicarlas se estiran a la página o al pliego y se retocan con las
/// guías como cualquier otra rejilla.
public enum AlbumTemplates {
    public struct Entry: Sendable, Identifiable {
        /// El id de la plantilla de collage.
        public var id: String
        public var name: String
        public var photos: Int
        /// Proporción con la que se diseñó (al aplicarla se estira).
        public var aspect: Double
        /// El árbol, con las casillas vacías.
        public var node: AlbumNode

        /// El árbol con estas fotos, en orden de lectura.
        public func node(with photos: [String]) -> AlbumNode {
            node.assigning(photos.map { AlbumCell(photo: $0) })
        }
    }

    public static let all: [Entry] = CollageTemplates.all.compactMap(convert)

    /// Una plantilla (de collage convertida o rejilla) por su id.
    public static func entry(id: String) -> Entry? {
        byID[id]
    }

    private static let byID: [String: Entry] = {
        var result: [String: Entry] = [:]
        for entry in all { result[entry.id] = result[entry.id] ?? entry }
        for photos in 1...12 { for grid in grids(photos: photos) { result[grid.id] = grid } }
        return result
    }()

    /// Todas las plantillas de ese número de fotos en una sola lista: primero las rejillas sencillas
    /// (`grids`) y luego las de collage que no tienen ya la misma forma que una rejilla.
    public static func all(photos: Int) -> [Entry] {
        let grids = grids(photos: photos)
        var seen = Set(grids.map { shape(of: $0.node) })
        return grids + templates(photos: photos).filter { seen.insert(shape(of: $0.node)).inserted }
    }

    /// Las plantillas ordenadas por lo bien que encajan estas fotos (por sus proporciones, en el
    /// orden en que se colocan) en sus casillas dentro de `zone`: primero las que dejan cada foto en
    /// una casilla de su misma orientación (vertical con vertical, apaisada con apaisada) y, a
    /// igualdad, las de proporciones más parecidas. Las demás se quedan en su orden. `nil` en una
    /// proporción = casilla vacía o foto sin datos (no cuenta).
    public static func sorted(_ entries: [Entry], aspects: [Double?], zone: CGRect, gap: Double) -> [Entry] {
        guard aspects.contains(where: { $0 != nil }) else { return entries }
        let scored = entries.enumerated().map { index, entry -> (entry: Entry, mismatches: Int, distance: Double, index: Int) in
            var mismatches = 0
            var distance = 0.0
            for (i, cell) in entry.node.cellRects(in: zone, gap: gap).enumerated() where i < aspects.count {
                guard let photo = aspects[i], cell.rect.width > 0, cell.rect.height > 0 else { continue }
                let aspect = cell.rect.width / cell.rect.height
                if AlbumAutoLayout.isVertical(photo) && AlbumAutoLayout.isHorizontal(aspect)
                    || AlbumAutoLayout.isHorizontal(photo) && AlbumAutoLayout.isVertical(aspect) { mismatches += 1 }
                distance += abs(log(aspect / max(photo, 0.01)))
            }
            return (entry, mismatches, distance, index)
        }
        return scored.sorted {
            if $0.mismatches != $1.mismatches { return $0.mismatches < $1.mismatches }
            if abs($0.distance - $1.distance) > 0.0001 { return $0.distance < $1.distance }
            return $0.index < $1.index
        }.map(\.entry)
    }

    /// Rejillas sencillas para `photos` fotos: columnas del mismo ancho con 1, 2 o 3 fotos apiladas
    /// en cada una (hasta 6 columnas) y lo mismo en filas. Para las distribuciones que no salen en
    /// las plantillas de collage (por ejemplo, 5 fotos en 2 + 1 + 1 + 1).
    public static func grids(photos: Int) -> [Entry] {
        guard photos >= 1 else { return [] }
        if photos == 1 { return [Entry(id: "grid-1", name: "1", photos: 1, aspect: 1, node: .cell(AlbumCell(photo: nil)))] }
        var result: [Entry] = []
        for parts in compositions(of: photos, maxPart: 3, maxParts: 6) {
            let name = parts.map(String.init).joined(separator: " + ")
            for axis in [AlbumSplitAxis.columns, .rows] {
                let across: AlbumSplitAxis = axis == .columns ? .rows : .columns
                let children: [AlbumNode] = parts.map { count in
                    count == 1 ? .cell(AlbumCell(photo: nil))
                        : .split(axis: across, fractions: Array(repeating: 1, count: count),
                                 children: (0..<count).map { _ in .cell(AlbumCell(photo: nil)) })
                }
                let node: AlbumNode = .split(axis: axis, fractions: Array(repeating: 1, count: parts.count), children: children)
                result.append(Entry(id: "grid-\(axis.rawValue)-\(name)", name: name, photos: photos, aspect: 1, node: node))
            }
        }
        // Todo en columnas de 1 y todo en filas de 1 son la misma rejilla girada: ya salen las dos.
        return result
    }

    /// Las formas de sumar `total` con partes de 1 a `maxPart`, en orden y con como mucho `maxParts`.
    static func compositions(of total: Int, maxPart: Int, maxParts: Int) -> [[Int]] {
        guard total > 0 else { return [[]] }
        guard maxParts > 0 else { return [] }
        var result: [[Int]] = []
        for first in 1...min(maxPart, total) {
            for rest in compositions(of: total - first, maxPart: maxPart, maxParts: maxParts - 1) {
                result.append([first] + rest)
            }
        }
        return result
    }

    /// Las plantillas con ese número de fotos, sin repetidas: muchas de collage solo cambian en la
    /// proporción del lienzo y, estiradas al pliego, son la misma rejilla (las de 1 foto, todas).
    public static func templates(photos: Int) -> [Entry] {
        byCount[photos] ?? []
    }

    private static let byCount: [Int: [Entry]] = Dictionary(grouping: all, by: \.photos).mapValues { entries in
        var seen = Set<String>()
        return entries.filter { seen.insert(shape(of: $0.node)).inserted }
    }

    /// La forma de un árbol (cortes y partes redondeadas), para reconocer las repetidas.
    private static func shape(of node: AlbumNode) -> String {
        switch node {
        case .cell: return "c"
        case .split(let axis, let fractions, let children):
            let total = fractions.reduce(0, +)
            let parts = fractions.map { String(format: "%.2f", $0 / max(total, 0.0001)) }.joined(separator: ",")
            return "\(axis.rawValue)[\(parts)](\(children.map(shape(of:)).joined(separator: ";")))"
        }
    }

    /// Pasa una plantilla a árbol de cortes, o `nil` si no se puede (solapes, círculos, giros,
    /// polígonos o casillas entrelazadas como un molinillo).
    static func convert(_ template: CollageTemplate) -> Entry? {
        guard !template.overlap, !template.cells.isEmpty,
              template.cells.allSatisfy({ $0.shape == nil && ($0.rotation ?? 0) == 0 && $0.points == nil }) else { return nil }
        let rects = template.cells.map { CGRect(x: $0.x, y: $0.y, width: $0.w, height: $0.h) }
        guard let node = split(rects, in: CGRect(x: 0, y: 0, width: 1, height: 1)) else { return nil }
        return Entry(id: template.id, name: template.name, photos: template.cells.count, aspect: template.aspectRatio, node: node)
    }

    /// Margen para dar por buena una línea de corte (las plantillas dejan huecos entre casillas).
    private static let tolerance = 0.012

    private static func split(_ cells: [CGRect], in bounds: CGRect) -> AlbumNode? {
        if cells.count == 1 { return .cell(AlbumCell(photo: nil)) }
        for axis in [AlbumSplitAxis.columns, .rows] {
            if let parts = cut(cells, axis: axis, bounds: bounds) {
                var children: [AlbumNode] = []
                var fractions: [Double] = []
                for (group, rect) in parts {
                    guard let child = split(group, in: rect) else { return nil }
                    children.append(child)
                    fractions.append(axis == .columns ? rect.width : rect.height)
                }
                return .split(axis: axis, fractions: fractions, children: children)
            }
        }
        return nil
    }

    /// Todas las líneas que cruzan el trozo de lado a lado en esa dirección, y los grupos que salen.
    private static func cut(_ cells: [CGRect], axis: AlbumSplitAxis, bounds: CGRect) -> [([CGRect], CGRect)]? {
        let start = { (r: CGRect) in axis == .columns ? r.minX : r.minY }
        let end = { (r: CGRect) in axis == .columns ? r.maxX : r.maxY }
        let sorted = cells.sorted { start($0) < start($1) }
        var groups: [[CGRect]] = []
        var current: [CGRect] = []
        var reach = -Double.infinity
        for cell in sorted {
            // Una casilla que empieza después de donde llega todo lo anterior abre un grupo nuevo.
            if !current.isEmpty, start(cell) >= reach - tolerance {
                groups.append(current)
                current = []
            }
            current.append(cell)
            reach = max(reach, end(cell))
        }
        if !current.isEmpty { groups.append(current) }
        guard groups.count > 1 else { return nil }
        // Cada grupo ocupa desde la mitad del hueco anterior hasta la mitad del siguiente.
        var result: [([CGRect], CGRect)] = []
        let lo = axis == .columns ? bounds.minX : bounds.minY
        let hi = axis == .columns ? bounds.maxX : bounds.maxY
        var edges = [lo]
        for i in 0..<(groups.count - 1) {
            let a = groups[i].map(end).max() ?? lo
            let b = groups[i + 1].map(start).min() ?? hi
            edges.append((a + b) / 2)
        }
        edges.append(hi)
        for (i, group) in groups.enumerated() {
            let rect = axis == .columns
                ? CGRect(x: edges[i], y: bounds.minY, width: edges[i + 1] - edges[i], height: bounds.height)
                : CGRect(x: bounds.minX, y: edges[i], width: bounds.width, height: edges[i + 1] - edges[i])
            result.append((group, rect))
        }
        return result
    }
}
