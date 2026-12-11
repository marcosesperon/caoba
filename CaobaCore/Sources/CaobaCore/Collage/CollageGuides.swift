import Foundation
import CoreGraphics

/// Guías de un collage (o tramo), como las del álbum: las líneas entre fotos que se arrastran para
/// cambiar el tamaño de las casillas. Solo hay en las plantillas que se parten con cortes rectos de
/// lado a lado (las mismas que admiten «Mantener las proporciones»); en las demás, ninguna.
///
/// Todo va en partes del lienzo (0-1 a lo ancho y a lo alto), como las casillas de las plantillas:
/// las casillas se tocan y la separación la pone el dibujo.
public struct CollageGuide: Sendable, Equatable, Identifiable {
    /// Por dónde se llega al corte en el árbol (índices de hijo desde la raíz) y entre qué dos
    /// trozos está (`index` y `index + 1`).
    public var path: [Int]
    public var index: Int
    /// `.columns` = guía vertical (se mueve a lo ancho); `.rows` = horizontal.
    public var axis: AlbumSplitAxis
    /// Dónde está la línea (x en las verticales, y en las horizontales).
    public var position: Double
    /// Lo que mide la línea a lo largo (y en las verticales, x en las horizontales).
    public var span: ClosedRange<Double>
    /// Hasta dónde se puede llevar sin que ninguna casilla baje del mínimo.
    public var range: ClosedRange<Double>

    public var id: String { path.map(String.init).joined(separator: ".") + "/\(index)" }
}

public enum CollageGuides {
    /// Lo mínimo que mide una casilla, en partes del lado corto del lienzo.
    public static let minimumCell = 0.06

    /// Las guías de una plantilla tal como se dibuja. Vacío si no es una rejilla de cortes rectos.
    public static func guides(of template: CollageTemplate) -> [CollageGuide] {
        let area = photoArea(of: template)
        guard let node = CollagePrintFit.tree(of: template, in: area) else { return [] }
        let minimum = minimumSize(for: template)
        var result: [CollageGuide] = []
        collect(node, in: area, path: [], minimum: minimum, into: &result)
        return result
    }

    /// La zona que ocupan las casillas juntas: todo el lienzo o, si «Mantener las proporciones»
    /// las ha dejado centradas con borde, solo lo de dentro (el borde no se toca al mover guías).
    static func photoArea(of template: CollageTemplate) -> CGRect {
        template.cells.reduce(CGRect.null) { $0.union(CGRect(x: $1.x, y: $1.y, width: $1.w, height: $1.h)) }
    }

    /// La plantilla con `guide` llevada a `position` (dentro de su `range`): los dos trozos de los
    /// lados crecen o encogen y lo de dentro de cada uno se estira con él. `nil` si la guía ya no
    /// está (la plantilla ha cambiado).
    public static func moving(_ guide: CollageGuide, to position: Double, in template: CollageTemplate) -> CollageTemplate? {
        let area = photoArea(of: template)
        guard let node = CollagePrintFit.tree(of: template, in: area),
              let moved = move(node, path: guide.path, index: guide.index, axis: guide.axis,
                               position: min(max(position, guide.range.lowerBound), guide.range.upperBound),
                               in: area) else { return nil }
        var copy = template
        for entry in moved.cellRects(in: area, gap: 0) {
            guard let index = entry.cell.photo.flatMap(Int.init), copy.cells.indices.contains(index) else { continue }
            copy.cells[index].x = entry.rect.minX
            copy.cells[index].y = entry.rect.minY
            copy.cells[index].w = entry.rect.width
            copy.cells[index].h = entry.rect.height
        }
        return copy
    }

    // MARK: - Por dentro

    /// El mínimo de una casilla a lo ancho y a lo alto, en partes del lienzo (el lado corto manda,
    /// para que en un tramo muy ancho no se quede en nada).
    private static func minimumSize(for template: CollageTemplate) -> CGSize {
        let ratio = template.aspectRatio
        let real = minimumCell * min(ratio, 1)
        return CGSize(width: real / ratio, height: real)
    }

    private static func collect(_ node: AlbumNode, in rect: CGRect, path: [Int], minimum: CGSize, into result: inout [CollageGuide]) {
        guard case let .split(axis, fractions, children) = node else { return }
        let parts = pieces(of: rect, axis: axis, fractions: fractions)
        for (i, child) in children.enumerated() {
            collect(child, in: parts[i], path: path + [i], minimum: minimum, into: &result)
        }
        for i in 0..<(children.count - 1) {
            let vertical = axis == .columns
            let position = vertical ? parts[i].maxX : parts[i].maxY
            let start = vertical ? parts[i].minX : parts[i].minY
            let end = vertical ? parts[i + 1].maxX : parts[i + 1].maxY
            let low = start + extent(children[i], axis: axis, minimum: minimum)
            let high = end - extent(children[i + 1], axis: axis, minimum: minimum)
            guard low <= high else { continue }
            let span: ClosedRange<Double> = vertical ? Double(rect.minY)...Double(rect.maxY) : Double(rect.minX)...Double(rect.maxX)
            result.append(CollageGuide(path: path, index: i, axis: axis, position: position, span: span,
                                       range: min(low, position)...max(high, position)))
        }
    }

    /// Lo mínimo que puede medir un trozo en esa dirección: lo que piden sus casillas puestas en
    /// fila (si se parte en la misma dirección) o la mayor de ellas (si se parte en la otra).
    private static func extent(_ node: AlbumNode, axis: AlbumSplitAxis, minimum: CGSize) -> Double {
        switch node {
        case .cell:
            return axis == .columns ? minimum.width : minimum.height
        case let .split(childAxis, _, children):
            let sizes = children.map { extent($0, axis: axis, minimum: minimum) }
            return childAxis == axis ? sizes.reduce(0, +) : (sizes.max() ?? 0)
        }
    }

    /// Los trozos de `rect` según las proporciones (sin separación).
    private static func pieces(of rect: CGRect, axis: AlbumSplitAxis, fractions: [Double]) -> [CGRect] {
        let total = max(fractions.reduce(0, +), 0.000001)
        var offset = axis == .columns ? rect.minX : rect.minY
        let length = axis == .columns ? rect.width : rect.height
        return fractions.map { fraction in
            let size = length * fraction / total
            defer { offset += size }
            return axis == .columns
                ? CGRect(x: offset, y: rect.minY, width: size, height: rect.height)
                : CGRect(x: rect.minX, y: offset, width: rect.width, height: size)
        }
    }

    /// El árbol con el corte de `path`/`index` en `position` (en partes del lienzo).
    private static func move(_ node: AlbumNode, path: [Int], index: Int, axis: AlbumSplitAxis, position: Double, in rect: CGRect) -> AlbumNode? {
        guard case let .split(nodeAxis, fractions, children) = node else { return nil }
        let parts = pieces(of: rect, axis: nodeAxis, fractions: fractions)
        if let first = path.first {
            guard children.indices.contains(first),
                  let child = move(children[first], path: Array(path.dropFirst()), index: index, axis: axis, position: position, in: parts[first])
            else { return nil }
            var copy = children
            copy[first] = child
            return .split(axis: nodeAxis, fractions: fractions, children: copy)
        }
        guard nodeAxis == axis, index + 1 < children.count else { return nil }
        // Los dos trozos de los lados se reparten lo que medían juntos; los demás, igual.
        var sizes = parts.map { Double(axis == .columns ? $0.width : $0.height) }
        let start = axis == .columns ? parts[index].minX : parts[index].minY
        let both = sizes[index] + sizes[index + 1]
        sizes[index] = min(max(position - start, 0), both)
        sizes[index + 1] = both - sizes[index]
        return .split(axis: nodeAxis, fractions: sizes, children: children)
    }
}
