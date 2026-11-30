import Foundation
import CoreGraphics

/// «Mantener las proporciones de las fotos»: que cada casilla tenga una proporción «de copia»
/// para su foto (2:3, 3:4, 4:5, 5:7 o 1:1, giradas si es apaisada) y que solo una foto por
/// composición se adapte (recortándose) para llenar la página o el pliego.
public enum AlbumPrintRatios {
    /// Las proporciones de copia en vertical, en el orden en que se prueban.
    public static let vertical: [Double] = [2.0 / 3, 3.0 / 4, 4.0 / 5, 5.0 / 7, 1]
    /// Cuánto se puede alejar una casilla de una proporción para contar como ella (2 %).
    static let tolerance = 0.02
    /// Coste por cada puesto que se baja en la lista (la primera, gratis).
    static let rankCost = 0.3
    /// Coste de la foto que se adapta si no cae en ninguna proporción de la lista.
    static let offRatioCost = 1.0

    /// Lo más que se puede alejar de su foto la casilla que se adapta con «Estirar» (2,5 veces más
    /// ancha o más alta).
    public static let maxAdaptFactor = 2.5
    /// Sin estirar (lo normal): la casilla que se adapta para llenar no se aleja más de un 30 % de
    /// la proporción de su foto (una 2:3 recortada a cuadrado, no: eso es «Estirar»). Si ninguna
    /// composición cabe así, la rejilla queda a su tamaño natural, centrada con blanco (`natural`).
    static let keepAdaptFactor = 1.3
    /// Lo que cuesta la rejilla a su tamaño natural con blanco: mucho, para que solo salga si
    /// ninguna composición puede llenar dentro de `keepAdaptFactor`.
    static let naturalCost = 10.0

    /// Si una casilla vale para su foto al ajustar: que no la gire (vertical en apaisada o al revés)
    /// ni se aleje de ella más de `factor` (por defecto, `maxAdaptFactor`: que no quede hecha una tira).
    public static func isReasonable(cell: Double, photo: Double, factor: Double = maxAdaptFactor) -> Bool {
        let flipped = AlbumAutoLayout.isVertical(photo) && AlbumAutoLayout.isHorizontal(cell)
            || AlbumAutoLayout.isHorizontal(photo) && AlbumAutoLayout.isVertical(cell)
        return !flipped && abs(log(cell / max(photo, 0.0001))) <= log(factor)
    }

    /// La lista para una foto, sin cambiar su orientación: primero la más cercana a la suya y
    /// luego las demás en su orden. Una 2:3 empieza por 2:3; una 16:9 (que no está), por 3:2.
    public static func ladder(for aspect: Double) -> [Double] {
        let base = aspect > 1 ? vertical.map { 1 / $0 } : vertical
        guard let closest = base.min(by: { abs(log($0 / aspect)) < abs(log($1 / aspect)) }) else { return base }
        return [closest] + base.filter { $0 != closest }
    }

    /// En qué puesto de la lista de la foto cae una casilla de esa proporción (`nil` si en ninguno).
    public static func rank(of cellAspect: Double, for photoAspect: Double) -> Int? {
        ladder(for: photoAspect).firstIndex { abs(log(cellAspect / $0)) <= tolerance }
    }

    // MARK: - Ajustar una rejilla

    /// Ancho de un trozo en función de su alto (`ancho = p · alto + q`) si todas sus casillas
    /// tienen su proporción fija: la de una casilla es `a · alto`; en columnas se suman; en filas
    /// se despeja (los huecos entran en `q`).
    struct Linear {
        var p: Double
        var q: Double

        func width(height: Double) -> Double { p * height + q }
        func height(width: Double) -> Double { (width - q) / max(p, 0.0001) }
    }

    static func linear(_ node: AlbumNode, targets: [UUID: Double], gap: Double) -> Linear {
        switch node {
        case .cell(let cell):
            return Linear(p: targets[cell.id] ?? 1, q: 0)
        case .split(let axis, _, let children):
            let parts = children.map { linear($0, targets: targets, gap: gap) }
            let gaps = gap * Double(children.count - 1)
            if axis == .columns {
                return Linear(p: parts.map(\.p).reduce(0, +), q: parts.map(\.q).reduce(0, +) + gaps)
            }
            let inverse = parts.map { 1 / max($0.p, 0.0001) }.reduce(0, +)
            let shift = parts.map { $0.q / max($0.p, 0.0001) }.reduce(0, +)
            return Linear(p: 1 / inverse, q: (shift - gaps) / inverse)
        }
    }

    /// El árbol con las partes que dejan cada casilla con su proporción de `targets`, salvo la
    /// casilla `free`, que se lleva lo que sobre de `rect` para llenarlo. `nil` si no cabe (lo que
    /// sobra es demasiado poco). Las partes se guardan en mm (las fracciones son relativas).
    static func solve(_ node: AlbumNode, in rect: CGRect, targets: [UUID: Double], free: UUID, gap: Double, minSize: Double) -> AlbumNode? {
        guard rect.width >= minSize, rect.height >= minSize else { return nil }
        guard case .split(let axis, _, let children) = node else { return node }
        let gaps = gap * Double(children.count - 1)
        let length = (axis == .columns ? rect.width : rect.height) - gaps
        // Lo que mide cada hijo sin la casilla libre; el que la tiene, lo que sobre.
        var sizes: [Double?] = children.map { child in
            guard !child.cells.contains(where: { $0.id == free }) else { return nil }
            let line = linear(child, targets: targets, gap: gap)
            return axis == .columns ? line.width(height: rect.height) : line.height(width: rect.width)
        }
        let fixed = sizes.compactMap { $0 }.reduce(0, +)
        if let i = sizes.firstIndex(where: { $0 == nil }) {
            sizes[i] = length - fixed
        } else if fixed > 0 {
            // Sin la casilla libre dentro: se reparte en proporción (ya debería cuadrar).
            sizes = sizes.map { ($0 ?? 0) * length / fixed }
        }
        var offset = axis == .columns ? rect.minX : rect.minY
        var solved: [AlbumNode] = []
        for (child, size) in zip(children, sizes) {
            guard let size, size >= minSize else { return nil }
            let part = axis == .columns
                ? CGRect(x: offset, y: rect.minY, width: size, height: rect.height)
                : CGRect(x: rect.minX, y: offset, width: rect.width, height: size)
            guard let inner = solve(child, in: part, targets: targets, free: free, gap: gap, minSize: minSize) else { return nil }
            solved.append(inner)
            offset += size + gap
        }
        return .split(axis: axis, fractions: sizes.map { $0 ?? 0 }, children: solved)
    }

    /// La rejilla con todas sus casillas en la proporción de copia de su foto (ninguna se adapta), a
    /// su tamaño natural: lo más grande que cabe en `rect`, centrada (el blanco, igual a cada lado).
    /// `nil` si alguna casilla quedaría demasiado pequeña.
    static func natural(of node: AlbumNode, aspects: [Double], in rect: CGRect, gap: Double, minSize: Double) -> AlbumBlock? {
        let cells = node.cells
        guard cells.count == aspects.count, !cells.isEmpty, rect.width > 0, rect.height > 0 else { return nil }
        var targets: [UUID: Double] = [:]
        for (cell, aspect) in zip(cells, aspects) { targets[cell.id] = ladder(for: aspect)[0] }
        // Ancho = p · alto + q: el alto más grande que cabe a lo ancho y a lo alto.
        let line = linear(node, targets: targets, gap: gap)
        let height = min(rect.height, line.height(width: rect.width))
        let width = line.width(height: height)
        guard height >= minSize, width >= minSize else { return nil }
        let frame = CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
        // Sin casilla que se adapte: todas con su proporción (`free` no está en el árbol).
        guard let solved = solve(node, in: frame, targets: targets, free: UUID(), gap: gap, minSize: minSize) else { return nil }
        let area = CGRect(x: (frame.minX - rect.minX) / rect.width, y: (frame.minY - rect.minY) / rect.height,
                          width: width / rect.width, height: height / rect.height)
        return AlbumBlock(node: solved, area: area)
    }

    /// Las formas de ajustar un árbol a las proporciones de copia de sus fotos (`aspects`, en orden
    /// de lectura), una por cada casilla que se adapta. Cada una con lo que cuesta su lista (los
    /// puestos que se bajan y la casilla que no cae en ninguna proporción).
    /// Con `rungs` (puesto de la lista de cada casilla, en orden; 0 = la más cercana), algunas fotos
    /// usan otra proporción de copia de su lista, y cada puesto que bajan cuesta `rankCost`.
    static func variants(of node: AlbumNode, aspects: [Double], in rect: CGRect, gap: Double, minSize: Double,
                         rungs: [Int]? = nil) -> [(node: AlbumNode, extra: Double)] {
        let cells = node.cells
        guard cells.count == aspects.count, !cells.isEmpty else { return [] }
        var targets: [UUID: Double] = [:]
        for (i, (cell, aspect)) in zip(cells, aspects).enumerated() {
            let list = ladder(for: aspect)
            targets[cell.id] = list[min(rungs?[i] ?? 0, list.count - 1)]
        }
        var result: [(node: AlbumNode, extra: Double)] = []
        for (index, free) in cells.enumerated() {
            guard let solved = solve(node, in: rect, targets: targets, free: free.id, gap: gap, minSize: minSize) else { continue }
            // Lo que cuesta: las fotos que bajan de puesto (menos la que se adapta) y la que se
            // adapta, según caiga o no en la lista de su foto.
            var extra = (rungs ?? []).enumerated().filter { $0.offset != index }.map { Double($0.element) * rankCost }.reduce(0, +)
            for (entry, aspect) in zip(solved.cellRects(in: rect, gap: gap), aspects) where entry.cell.id == free.id {
                let cellAspect = entry.rect.width / max(entry.rect.height, 0.0001)
                extra += rank(of: cellAspect, for: aspect).map { Double($0) * rankCost } ?? offRatioCost
            }
            result.append((solved, extra))
        }
        return result
    }
}
