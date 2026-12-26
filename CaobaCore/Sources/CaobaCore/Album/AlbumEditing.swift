import Foundation
import CoreGraphics

// Retoques a mano de un pliego (fase 2): guías que se arrastran, imán, igualar, ajustar a las
// fotos y cambios de casilla. Todo trabaja en mm sobre el pliego, como `cellRects`.

/// Dónde está una composición dentro del pliego.
public enum AlbumBlockPlace: String, Sendable, Hashable, Codable {
    case full, left, right
}

/// Una guía que se puede arrastrar.
public struct AlbumGuide: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable, Hashable {
        /// Entre el hijo `index` y el `index + 1` del corte en `path` (índices de hijo desde la raíz).
        case split(place: AlbumBlockPlace, path: [Int], index: Int)
        /// Un borde del bloque (cuando la composición no llena su zona y queda blanco alrededor).
        case edge(place: AlbumBlockPlace, side: Side)
        /// El lomo de un pliego hecho página a página: al moverlo pasa a ser una sola composición.
        case spine
    }

    public enum Side: String, Sendable, Hashable {
        case left, right, top, bottom
    }

    public var kind: Kind
    /// `.columns` = guía vertical (se mueve en horizontal); `.rows` = horizontal.
    public var axis: AlbumSplitAxis
    /// Dónde está la línea, en mm (x para las verticales, y para las horizontales).
    public var position: Double
    /// Hasta dónde se puede llevar sin que ninguna casilla baje del mínimo.
    public var range: ClosedRange<Double>
    /// Tramo que ocupa la línea en la otra dirección (para dibujarla y para acertar con el ratón).
    public var span: ClosedRange<Double>

    public var id: String { "\(kind)" }
}

/// Resultado de mover una guía: el pliego nuevo y la medida de las dos casillas vecinas (mm).
public struct AlbumGuideMove: Sendable, Equatable {
    public var layout: AlbumSpreadLayout
    public var position: Double
    public var before: Double
    public var after: Double
}

extension AlbumNode {
    /// Lo mínimo que puede medir este trozo a lo largo de `axis` con casillas de al menos `minCell`.
    func minLength(_ axis: AlbumSplitAxis, gap: Double, minCell: Double) -> Double {
        switch self {
        case .cell:
            return minCell
        case .split(let own, _, let children):
            let mins = children.map { $0.minLength(axis, gap: gap, minCell: minCell) }
            return own == axis ? mins.reduce(0, +) + gap * Double(children.count - 1) : (mins.max() ?? minCell)
        }
    }

    /// Rectángulos de los hijos de un corte (en el mismo orden).
    static func childRects(axis: AlbumSplitAxis, fractions: [Double], count: Int, in rect: CGRect, gap: Double) -> [CGRect] {
        let total = fractions.reduce(0, +)
        guard total > 0, count > 0 else { return [] }
        let length = (axis == .columns ? rect.width : rect.height) - gap * Double(count - 1)
        var offset = axis == .columns ? rect.minX : rect.minY
        return fractions.map { fraction in
            let size = length * fraction / total
            defer { offset += size + gap }
            return axis == .columns
                ? CGRect(x: offset, y: rect.minY, width: size, height: rect.height)
                : CGRect(x: rect.minX, y: offset, width: rect.width, height: size)
        }
    }

    /// Las guías de los cortes de este árbol dentro de `rect`.
    func guides(in rect: CGRect, gap: Double, minCell: Double, place: AlbumBlockPlace, path: [Int] = []) -> [AlbumGuide] {
        guard case .split(let axis, let fractions, let children) = self else { return [] }
        let rects = Self.childRects(axis: axis, fractions: fractions, count: children.count, in: rect, gap: gap)
        guard rects.count == children.count else { return [] }
        var result: [AlbumGuide] = []
        for i in 0..<(children.count - 1) {
            let a = rects[i], b = rects[i + 1]
            let minA = children[i].minLength(axis, gap: gap, minCell: minCell)
            let minB = children[i + 1].minLength(axis, gap: gap, minCell: minCell)
            let (start, end, position) = axis == .columns
                ? (a.minX + minA + gap / 2, b.maxX - minB - gap / 2, a.maxX + gap / 2)
                : (a.minY + minA + gap / 2, b.maxY - minB - gap / 2, a.maxY + gap / 2)
            let span: ClosedRange<Double> = axis == .columns ? Double(rect.minY)...Double(rect.maxY) : Double(rect.minX)...Double(rect.maxX)
            result.append(AlbumGuide(kind: .split(place: place, path: path, index: i), axis: axis, position: position,
                                     range: min(start, position)...max(end, position), span: span))
        }
        for (i, child) in children.enumerated() {
            result += child.guides(in: rects[i], gap: gap, minCell: minCell, place: place, path: path + [i])
        }
        return result
    }

    /// Mueve la guía `index` del corte en `path` para que quede en `position` (mm).
    func movingGuide(path: [Int], index: Int, to position: Double, in rect: CGRect, gap: Double) -> AlbumNode {
        guard case .split(let axis, let fractions, let children) = self else { return self }
        let rects = Self.childRects(axis: axis, fractions: fractions, count: children.count, in: rect, gap: gap)
        guard rects.count == children.count else { return self }
        if let next = path.first {
            guard children.indices.contains(next) else { return self }
            var newChildren = children
            newChildren[next] = children[next].movingGuide(path: Array(path.dropFirst()), index: index, to: position, in: rects[next], gap: gap)
            return .split(axis: axis, fractions: fractions, children: newChildren)
        }
        guard index >= 0, index + 1 < children.count else { return self }
        let a = rects[index], b = rects[index + 1]
        // Lo que miden juntas las dos casillas vecinas no cambia: solo dónde va la línea entre ellas.
        let (startA, endB) = axis == .columns ? (a.minX, b.maxX) : (a.minY, b.maxY)
        let sizeA = max(1, position - gap / 2 - startA)
        let sizeB = max(1, endB - (position + gap / 2))
        let length = (axis == .columns ? rect.width : rect.height) - gap * Double(children.count - 1)
        let total = fractions.reduce(0, +)
        var newFractions = fractions
        newFractions[index] = sizeA / length * total
        newFractions[index + 1] = sizeB / length * total
        return .split(axis: axis, fractions: newFractions, children: children)
    }

    /// Ruta (índices de hijo) del corte que contiene directamente la casilla `id`.
    func parentPath(of id: UUID, path: [Int] = []) -> [Int]? {
        guard case .split(_, _, let children) = self else { return nil }
        for (i, child) in children.enumerated() {
            if case .cell(let cell) = child, cell.id == id { return path }
            if let found = child.parentPath(of: id, path: path + [i]) { return found }
        }
        return nil
    }

    /// Reparte a partes iguales el corte en `path`.
    func equalizing(path: [Int]) -> AlbumNode {
        guard case .split(let axis, let fractions, let children) = self else { return self }
        if let next = path.first, children.indices.contains(next) {
            var newChildren = children
            newChildren[next] = children[next].equalizing(path: Array(path.dropFirst()))
            return .split(axis: axis, fractions: fractions, children: newChildren)
        }
        return .split(axis: axis, fractions: Array(repeating: 1, count: children.count), children: children)
    }

    /// Proporción natural (ancho / alto) de este trozo si cada casilla tuviera la de su foto, y
    /// el árbol con las partes que la consiguen (galería justificada, sin contar los huecos).
    func fittedToPhotos(_ aspect: (String) -> Double?) -> (node: AlbumNode, aspect: Double) {
        switch self {
        case .cell(let cell):
            return (self, max(cell.photo.flatMap(aspect) ?? 1, 0.05))
        case .split(let axis, _, let children):
            let fitted = children.map { $0.fittedToPhotos(aspect) }
            if axis == .columns {
                // Mismo alto: los anchos van como las proporciones.
                let aspects = fitted.map(\.aspect)
                return (.split(axis: axis, fractions: aspects, children: fitted.map(\.node)), aspects.reduce(0, +))
            } else {
                // Mismo ancho: los altos van como la inversa.
                let inverse = fitted.map { 1 / $0.aspect }
                return (.split(axis: axis, fractions: inverse, children: fitted.map(\.node)), 1 / inverse.reduce(0, +))
            }
        }
    }

    /// Cambia una casilla (por su id).
    func updatingCell(_ id: UUID, _ change: (inout AlbumCell) -> Void) -> AlbumNode {
        switch self {
        case .cell(var cell):
            guard cell.id == id else { return self }
            change(&cell)
            return .cell(cell)
        case .split(let axis, let fractions, let children):
            return .split(axis: axis, fractions: fractions, children: children.map { $0.updatingCell(id, change) })
        }
    }
}

extension AlbumBlock {
    func guides(in content: CGRect, gap: Double, minCell: Double, place: AlbumBlockPlace) -> [AlbumGuide] {
        let frame = frame(in: content)
        var result = node.guides(in: frame, gap: gap, minCell: minCell, place: place)
        // Bordes del bloque, solo si no llena su zona en esa dirección.
        let minW = node.minLength(.columns, gap: gap, minCell: minCell)
        let minH = node.minLength(.rows, gap: gap, minCell: minCell)
        if area.width < 0.999 {
            result.append(AlbumGuide(kind: .edge(place: place, side: .left), axis: .columns, position: frame.minX,
                                     range: Double(content.minX)...Double(max(content.minX, frame.maxX - minW)), span: Double(frame.minY)...Double(frame.maxY)))
            result.append(AlbumGuide(kind: .edge(place: place, side: .right), axis: .columns, position: frame.maxX,
                                     range: Double(min(content.maxX, frame.minX + minW))...Double(content.maxX), span: Double(frame.minY)...Double(frame.maxY)))
        }
        if area.height < 0.999 {
            result.append(AlbumGuide(kind: .edge(place: place, side: .top), axis: .rows, position: frame.minY,
                                     range: Double(content.minY)...Double(max(content.minY, frame.maxY - minH)), span: Double(frame.minX)...Double(frame.maxX)))
            result.append(AlbumGuide(kind: .edge(place: place, side: .bottom), axis: .rows, position: frame.maxY,
                                     range: Double(min(content.maxY, frame.minY + minH))...Double(content.maxY), span: Double(frame.minX)...Double(frame.maxX)))
        }
        return result
    }

    /// Mueve un borde del bloque a `position` (mm).
    func movingEdge(_ side: AlbumGuide.Side, to position: Double, in content: CGRect) -> AlbumBlock {
        var frame = frame(in: content)
        switch side {
        case .left: frame = CGRect(x: position, y: frame.minY, width: frame.maxX - position, height: frame.height)
        case .right: frame.size.width = position - frame.minX
        case .top: frame = CGRect(x: frame.minX, y: position, width: frame.width, height: frame.maxY - position)
        case .bottom: frame.size.height = position - frame.minY
        }
        let area = CGRect(x: (frame.minX - content.minX) / content.width, y: (frame.minY - content.minY) / content.height,
                          width: frame.width / content.width, height: frame.height / content.height)
        return AlbumBlock(node: node, area: area.intersection(AlbumBlock.wholeArea))
    }
}

extension AlbumSpreadLayout {
    /// Casilla mínima al arrastrar guías (mm).
    public static let minCellMM = 15.0
    /// Distancia a la que una guía se pega a algo (mm).
    public static let snapMM = 3.0

    /// Todas las guías que se pueden arrastrar en este pliego.
    /// Con una división ⅓-⅔ o ⅔-⅓, la línea entre las dos partes no se arrastra (queda en su tercio).
    public func guides(_ spec: AlbumSpec, division: AlbumSpreadDivision? = nil) -> [AlbumGuide] {
        let minCell = Self.minCellMM
        switch self {
        case .full(let block):
            let all = block.guides(in: spec.spreadContent, gap: spec.gapMM, minCell: minCell, place: .full)
            guard division?.isAsymmetric == true else { return all }
            return all.filter { $0.kind != .split(place: .full, path: [], index: 0) }
        case .pages(let left, let right):
            var result = (left?.guides(in: spec.pageContent(.left), gap: spec.gapMM, minCell: minCell, place: .left) ?? [])
                + (right?.guides(in: spec.pageContent(.right), gap: spec.gapMM, minCell: minCell, place: .right) ?? [])
            // El lomo hace de guía si hay fotos a los dos lados: al moverlo se juntan las páginas.
            if let left, let right {
                let content = spec.spreadContent
                let minL = left.node.minLength(.columns, gap: spec.gapMM, minCell: minCell)
                let minR = right.node.minLength(.columns, gap: spec.gapMM, minCell: minCell)
                result.append(AlbumGuide(kind: .spine, axis: .columns, position: spec.spineCenter,
                                         range: Double(content.minX + minL)...Double(content.maxX - minR), span: Double(content.minY)...Double(content.maxY)))
            }
            return result
        case .free:
            // Sin rejilla no hay guías entre casillas: los marcos se mueven y se estiran sueltos.
            return []
        }
    }

    /// Mueve una guía. Devuelve el pliego nuevo y la medida de las dos casillas de los lados.
    public func moving(_ guide: AlbumGuide, to requested: Double, spec: AlbumSpec) -> AlbumGuideMove {
        let position = min(max(requested, guide.range.lowerBound), guide.range.upperBound)
        let gap = spec.gapMM
        var layout = self
        switch guide.kind {
        case .spine:
            // Las dos páginas pasan a ser una sola composición que cruza el lomo.
            if case .pages(let left?, let right?) = self {
                let content = spec.spreadContent
                let leftWidth = position - gap / 2 - content.minX
                let rightWidth = content.maxX - position - gap / 2
                layout = .full(AlbumBlock(node: .split(axis: .columns, fractions: [leftWidth, rightWidth], children: [left.node, right.node])))
            }
        case .split(let place, let path, let index):
            layout = updatingBlock(place, spec: spec) { block, content in
                AlbumBlock(node: block.node.movingGuide(path: path, index: index, to: position, in: block.frame(in: content), gap: gap), area: block.area)
            }
        case .edge(let place, let side):
            layout = updatingBlock(place, spec: spec) { block, content in block.movingEdge(side, to: position, in: content) }
        }
        // Medidas de las casillas a cada lado de la línea, para enseñarlas mientras se arrastra.
        let rects = layout.cellRects(spec).map(\.rect)
        let near = rects.filter { r in
            let (lo, hi) = guide.axis == .columns ? (r.minY, r.maxY) : (r.minX, r.maxX)
            return hi > guide.span.lowerBound && lo < guide.span.upperBound
        }
        let before = near.filter { (guide.axis == .columns ? $0.maxX : $0.maxY) <= position + 0.5 }
            .max { (guide.axis == .columns ? $0.maxX : $0.maxY) < (guide.axis == .columns ? $1.maxX : $1.maxY) }
        let after = near.filter { (guide.axis == .columns ? $0.minX : $0.minY) >= position - 0.5 }
            .min { (guide.axis == .columns ? $0.minX : $0.minY) < (guide.axis == .columns ? $1.minX : $1.minY) }
        let size = { (r: CGRect?) -> Double in r.map { guide.axis == .columns ? $0.width : $0.height } ?? 0 }
        return AlbumGuideMove(layout: layout, position: position, before: size(before), after: size(after))
    }

    /// A qué se pega una guía: lomo, centro de cada página, bordes útiles y las demás guías paralelas.
    public func snapTargets(for guide: AlbumGuide, spec: AlbumSpec) -> [Double] {
        var targets: [Double] = []
        if guide.axis == .columns {
            targets += [spec.spineCenter, spec.pageRect(.left).midX, spec.pageRect(.right).midX,
                        spec.spreadContent.minX, spec.spreadContent.maxX,
                        spec.pageContent(.left).maxX, spec.pageContent(.right).minX]
        } else {
            let content = spec.spreadContent
            targets += [spec.pageHeightMM / 2, content.minY, content.maxY]
        }
        targets += guides(spec).filter { $0.axis == guide.axis && $0.kind != guide.kind }.map(\.position)
        return targets
    }

    /// Posición con imán: si hay algo a menos de `snapMM`, se pega a lo más cercano.
    public func snapped(_ position: Double, for guide: AlbumGuide, spec: AlbumSpec) -> (position: Double, snapped: Bool) {
        let nearest = snapTargets(for: guide, spec: spec).min { abs($0 - position) < abs($1 - position) }
        if let nearest, abs(nearest - position) <= Self.snapMM, guide.range.contains(nearest) { return (nearest, true) }
        return (position, false)
    }

    /// Cambia un bloque (el del pliego entero o el de una página).
    func updatingBlock(_ place: AlbumBlockPlace, spec: AlbumSpec, _ change: (AlbumBlock, CGRect) -> AlbumBlock) -> AlbumSpreadLayout {
        switch (self, place) {
        case (.full(let block), .full):
            return .full(change(block, spec.spreadContent))
        case (.pages(let left?, let right), .left):
            return .pages(left: change(left, spec.pageContent(.left)), right: right)
        case (.pages(let left, let right?), .right):
            return .pages(left: left, right: change(right, spec.pageContent(.right)))
        default:
            return self
        }
    }

    /// Cambia una casilla (por su id) esté donde esté.
    public func updatingCell(_ id: UUID, _ change: (inout AlbumCell) -> Void) -> AlbumSpreadLayout {
        switch self {
        case .full(let block):
            return .full(AlbumBlock(node: block.node.updatingCell(id, change), area: block.area))
        case .pages(let left, let right):
            return .pages(left: left.map { AlbumBlock(node: $0.node.updatingCell(id, change), area: $0.area) },
                          right: right.map { AlbumBlock(node: $0.node.updatingCell(id, change), area: $0.area) })
        case .free(let items):
            return .free(items.map { item in
                guard item.cell.id == id else { return item }
                var copy = item
                change(&copy.cell)
                return copy
            })
        }
    }

    /// Bloque donde está una casilla.
    func place(of id: UUID) -> AlbumBlockPlace? {
        switch self {
        case .full(let block): return block.cells.contains { $0.id == id } ? .full : nil
        case .pages(let left, let right):
            if left?.cells.contains(where: { $0.id == id }) == true { return .left }
            if right?.cells.contains(where: { $0.id == id }) == true { return .right }
            return nil
        case .free:
            return nil
        }
    }

    /// «Igualar tamaños»: reparte a partes iguales la fila o columna de la casilla `id`.
    public func equalizing(around id: UUID, spec: AlbumSpec) -> AlbumSpreadLayout {
        guard let place = place(of: id) else { return self }
        return updatingBlock(place, spec: spec) { block, _ in
            guard let path = block.node.parentPath(of: id) else { return block }
            return AlbumBlock(node: block.node.equalizing(path: path), area: block.area)
        }
    }

    /// «Ajustar a las fotos»: cada casilla con la proporción de su foto, sin cambiar la rejilla ni
    /// lo que ocupa cada bloque.
    public func fittedToPhotos(_ aspect: (String) -> Double?, spec: AlbumSpec) -> AlbumSpreadLayout {
        func fit(_ block: AlbumBlock) -> AlbumBlock { AlbumBlock(node: block.node.fittedToPhotos(aspect).node, area: block.area) }
        switch self {
        case .full(let block): return .full(fit(block))
        case .pages(let left, let right): return .pages(left: left.map { fit($0) }, right: right.map { fit($0) })
        case .free: return self
        }
    }

    /// Cambia la foto de una casilla (y le quita el encuadre a mano, que era de la otra foto).
    public func settingPhoto(_ photo: String?, in id: UUID) -> AlbumSpreadLayout {
        updatingCell(id) { cell in
            cell.photo = photo
            cell.focus = nil
            cell.zoom = nil
            cell.locked = false
        }
    }
}

// MARK: - Dividir, fusionar y quitar casillas (como las celdas de una tabla)

/// Lado de una casilla con el que se fusiona.
public enum AlbumMergeSide: String, Sendable, CaseIterable {
    case left, right, top, bottom

    /// Las vecinas a izquierda y derecha están en un corte en columnas; arriba y abajo, en filas.
    var axis: AlbumSplitAxis { self == .left || self == .right ? .columns : .rows }
    var offset: Int { self == .left || self == .top ? -1 : 1 }
}

extension AlbumNode {
    func contains(_ id: UUID) -> Bool { cells.contains { $0.id == id } }

    /// Un corte con un solo hijo es ese hijo.
    private static func simplified(axis: AlbumSplitAxis, fractions: [Double], children: [AlbumNode]) -> AlbumNode? {
        switch children.count {
        case 0: return nil
        case 1: return children[0]
        default: return .split(axis: axis, fractions: fractions, children: children)
        }
    }

    /// Parte la casilla `id` en dos (la nueva, vacía, a la derecha o debajo). Si ya está en un
    /// corte del mismo sentido, la nueva se añade a él y se reparten su parte a medias.
    func splitting(_ id: UUID, axis: AlbumSplitAxis) -> AlbumNode {
        switch self {
        case .cell(let cell):
            guard cell.id == id else { return self }
            return .split(axis: axis, fractions: [1, 1], children: [self, .cell(AlbumCell(photo: nil))])
        case .split(let own, var fractions, var children):
            if own == axis, let i = children.firstIndex(where: { if case .cell(let c) = $0 { return c.id == id }; return false }) {
                let half = fractions[i] / 2
                fractions[i] = half
                fractions.insert(half, at: i + 1)
                children.insert(.cell(AlbumCell(photo: nil)), at: i + 1)
                return .split(axis: own, fractions: fractions, children: children)
            }
            return .split(axis: own, fractions: fractions, children: children.map { $0.splitting(id, axis: axis) })
        }
    }

    /// Fusiona la casilla `id` con la vecina de ese lado, si comparten todo el lado. Se queda la foto
    /// de `id` o, si está vacía, la de la vecina; si las dos tenían, la de la vecina queda desplazada.
    /// Primero se mira la vecina del mismo corte; si no la hay, una de otra rama (otra columna u otra
    /// fila) que comparta el lado, aunque esté algo descuadrada. `frame` y `gap` son dónde se dibuja
    /// el árbol (mm), para que al rehacerlo nada se mueva. `nil` si no se puede (o se perdería una
    /// foto fijada).
    func merging(_ id: UUID, side: AlbumMergeSide, in frame: CGRect, gap: Double) -> (node: AlbumNode, displaced: String?)? {
        mergingSibling(id, side: side) ?? mergingAcross(id, side: side, in: frame, gap: gap)
    }

    /// La casilla que queda al juntar `keep` (la elegida) con `other`, y la foto que sobra.
    /// `nil` si sobraría una foto fijada.
    private static func joined(_ keep: AlbumCell, with other: AlbumCell) -> (cell: AlbumCell, displaced: String?)? {
        if keep.photo == nil {
            // La elegida está vacía: se queda la foto de la vecina (con su encuadre y su candado).
            var cell = other
            cell.id = keep.id
            return (cell, nil)
        }
        guard let photo = other.photo else { return (keep, nil) }
        guard !other.locked else { return nil }
        return (keep, photo)
    }

    /// La fusión de siempre: con la vecina del mismo corte.
    private func mergingSibling(_ id: UUID, side: AlbumMergeSide) -> (node: AlbumNode, displaced: String?)? {
        guard case .split(let own, var fractions, var children) = self else { return nil }
        if own == side.axis, let i = children.firstIndex(where: { if case .cell(let c) = $0 { return c.id == id }; return false }) {
            let j = i + side.offset
            guard children.indices.contains(j), case .cell(let other) = children[j], case .cell(let keep) = children[i],
                  let joined = Self.joined(keep, with: other) else { return nil }
            children[i] = .cell(joined.cell)
            fractions[i] += fractions[j]
            fractions.remove(at: j)
            children.remove(at: j)
            guard let node = Self.simplified(axis: own, fractions: fractions, children: children) else { return nil }
            return (node, joined.displaced)
        }
        for (index, child) in children.enumerated() where child.contains(id) {
            guard let merged = child.mergingSibling(id, side: side) else { return nil }
            children[index] = merged.node
            return (.split(axis: own, fractions: fractions, children: children), merged.displaced)
        }
        return nil
    }

    // MARK: Fusionar con una vecina de otra rama

    /// Lo que pueden descuadrarse los extremos del lado común: un 3 % del lado del bloque.
    private static let mergeTolerance = 0.03

    /// Fusión con una casilla de otra rama que toca todo el lado (con hasta un 3 % de descuadre).
    /// Si está descuadrada, se mueven sus bordes hasta los de la elegida, y luego se rehace el árbol
    /// a partir de las posiciones. `nil` si no hay vecina así o el reparto que queda no se puede
    /// hacer con cortes rectos de lado a lado.
    private func mergingAcross(_ id: UUID, side: AlbumMergeSide, in frame: CGRect, gap: Double) -> (node: AlbumNode, displaced: String?)? {
        // Margen de redondeo para decir que dos bordes coinciden.
        let eps = 0.001 * max(frame.width, frame.height)
        guard let chosen = cellRects(in: frame, gap: gap).first(where: { $0.cell.id == id }),
              let neighbour = neighbourCell(of: chosen.rect, side: side, in: frame, gap: gap, eps: eps) else { return nil }

        // Igualar los dos extremos de la vecina con los de la elegida (la guía va en medio de la separación).
        let vertical = side.axis == .columns
        var node = self
        let ends: [(AlbumGuide.Side, Double)] = vertical
            ? [(.top, chosen.rect.minY), (.bottom, chosen.rect.maxY)]
            : [(.left, chosen.rect.minX), (.right, chosen.rect.maxX)]
        // Dos pasadas: si el borde de abajo está en un corte más alto que el de arriba, al moverlo se
        // estira lo de dentro y el de arriba, ya igualado, se descoloca; la segunda lo vuelve a poner.
        for (edge, target) in ends + ends {
            guard let current = node.cellRects(in: frame, gap: gap).first(where: { $0.cell.id == neighbour.id })?.rect else { return nil }
            let leading = edge == .top || edge == .left
            let now = edge == .top ? current.minY : edge == .bottom ? current.maxY : edge == .left ? current.minX : current.maxX
            guard abs(now - target) > eps else { continue }
            guard let cut = node.edgeCut(of: neighbour.id, edge: edge) else { return nil }
            node = node.movingGuide(path: cut.path, index: cut.index, to: leading ? target - gap / 2 : target + gap / 2, in: frame, gap: gap)
        }

        // Tras igualar: la elegida sigue igual, la vecina encaja justo y ninguna casilla que haya
        // cambiado baja del mínimo de las guías (o de lo que ya medía, si era menos).
        let before = Dictionary(uniqueKeysWithValues: cellRects(in: frame, gap: gap).map { ($0.cell.id, $0.rect) })
        let rects = node.cellRects(in: frame, gap: gap)
        let roomy = rects.allSatisfy { entry in
            guard let old = before[entry.cell.id], !Self.same(old, entry.rect, eps) else { return true }
            let minCell = AlbumSpreadLayout.minCellMM
            return entry.rect.width >= min(minCell, old.width) - eps && entry.rect.height >= min(minCell, old.height) - eps
        }
        guard roomy, let a = rects.first(where: { $0.cell.id == id }), let b = rects.first(where: { $0.cell.id == neighbour.id }),
              Self.same(a.rect, chosen.rect, eps) else { return nil }
        let aligned = vertical
            ? abs(a.rect.minY - b.rect.minY) < eps && abs(a.rect.maxY - b.rect.maxY) < eps
            : abs(a.rect.minX - b.rect.minX) < eps && abs(a.rect.maxX - b.rect.maxX) < eps
        guard aligned, let joined = Self.joined(a.cell, with: b.cell) else { return nil }

        // La casilla nueva ocupa las dos y la separación de en medio.
        let kept = rects.filter { $0.cell.id != id && $0.cell.id != neighbour.id } + [(cell: joined.cell, rect: a.rect.union(b.rect))]
        // Para buscar los cortes, cada casilla se estira media separación por cada lado (así se tocan)
        // y todo se pasa a partes de 1.
        let area = frame.insetBy(dx: -gap / 2, dy: -gap / 2)
        let unit = { (r: CGRect) in
            CGRect(x: (r.minX - gap / 2 - area.minX) / area.width, y: (r.minY - gap / 2 - area.minY) / area.height,
                   width: (r.width + gap) / area.width, height: (r.height + gap) / area.height)
        }
        // Se empieza por el sentido que ya tenía el bloque, para que cambie lo menos posible (el orden
        // de las casillas, lo que agrupa «Mover columna / fila»).
        var rootAxis = AlbumSplitAxis.columns
        if case .split(let axis, _, _) = self { rootAxis = axis }
        guard let rebuilt = Self.guillotine(kept.map { (cell: $0.cell, rect: unit($0.rect)) },
                                            in: CGRect(x: 0, y: 0, width: 1, height: 1), first: rootAxis) else { return nil }
        // Y las partes de cada corte, con lo que mide de verdad cada trozo: así nada se mueve.
        return (rebuilt.refitted(to: Dictionary(uniqueKeysWithValues: kept.map { ($0.cell.id, $0.rect) })), joined.displaced)
    }

    /// La casilla que toca el lado `side` de `rect` de punta a punta (con el descuadre permitido).
    /// Si hay varias, la que menos se descuadra.
    private func neighbourCell(of rect: CGRect, side: AlbumMergeSide, in frame: CGRect, gap: Double, eps: Double) -> AlbumCell? {
        let tolerance = Self.mergeTolerance * (side.axis == .columns ? frame.height : frame.width)
        let candidates = cellRects(in: frame, gap: gap).compactMap { entry -> (cell: AlbumCell, miss: Double)? in
            let r = entry.rect
            let touches: Bool
            switch side {
            case .left: touches = abs(rect.minX - gap - r.maxX) < eps
            case .right: touches = abs(r.minX - gap - rect.maxX) < eps
            case .top: touches = abs(rect.minY - gap - r.maxY) < eps
            case .bottom: touches = abs(r.minY - gap - rect.maxY) < eps
            }
            guard touches else { return nil }
            let (startMiss, endMiss) = side.axis == .columns
                ? (abs(r.minY - rect.minY), abs(r.maxY - rect.maxY))
                : (abs(r.minX - rect.minX), abs(r.maxX - rect.maxX))
            guard startMiss <= tolerance, endMiss <= tolerance else { return nil }
            return (entry.cell, startMiss + endMiss)
        }
        return candidates.min { $0.miss < $1.miss }?.cell
    }

    /// El mismo árbol con las partes de cada corte sacadas de lo que mide cada trozo en `rects`.
    private func refitted(to rects: [UUID: CGRect]) -> AlbumNode {
        guard case .split(let axis, _, let children) = self else { return self }
        let sizes = children.map { child -> Double in
            let box = child.cells.compactMap { rects[$0.id] }.reduce(CGRect.null) { $0.union($1) }
            return axis == .columns ? box.width : box.height
        }
        return .split(axis: axis, fractions: sizes, children: children.map { $0.refitted(to: rects) })
    }

    /// El corte que hace de borde `edge` de la casilla `id`: el más hondo en esa dirección en el que
    /// la casilla no está en la punta de ese lado. `nil` si ese borde es el del bloque.
    private func edgeCut(of id: UUID, edge: AlbumGuide.Side, path: [Int] = []) -> (path: [Int], index: Int)? {
        guard case .split(let axis, _, let children) = self,
              let k = children.firstIndex(where: { $0.contains(id) }) else { return nil }
        let deeper = children[k].edgeCut(of: id, edge: edge, path: path + [k])
        guard axis == ((edge == .left || edge == .right) ? .columns : .rows) else { return deeper }
        let leading = edge == .left || edge == .top
        if let deeper { return deeper }
        if leading { return k > 0 ? (path, k - 1) : nil }
        return k < children.count - 1 ? (path, k) : nil
    }

    /// Monta el árbol de un grupo de casillas (en partes de 1) por los cortes que lo cruzan de lado a
    /// lado: primero en el sentido `first` (columnas, si no se dice) y, si así no sale, en el otro.
    /// Lo usan el collage y la fusión del álbum. `nil` si quedan casillas que no se pueden separar o huecos.
    static func guillotine(_ boxes: [(cell: AlbumCell, rect: CGRect)], in area: CGRect, first: AlbumSplitAxis = .columns) -> AlbumNode? {
        let eps = 0.004
        if boxes.count == 1 {
            // Una casilla tiene que ocupar todo su trozo (si no, habría huecos que no se pueden ajustar).
            let r = boxes[0].rect
            guard abs(r.minX - area.minX) < eps, abs(r.minY - area.minY) < eps,
                  abs(r.maxX - area.maxX) < eps, abs(r.maxY - area.maxY) < eps else { return nil }
            return .cell(boxes[0].cell)
        }
        axes: for axis in first == .columns ? [AlbumSplitAxis.columns, .rows] : [.rows, .columns] {
            let start = { (r: CGRect) in axis == .columns ? r.minX : r.minY }
            let end = { (r: CGRect) in axis == .columns ? r.maxX : r.maxY }
            // Los cortes posibles: donde acaba alguna casilla y ninguna lo cruza.
            let cuts = Set(boxes.map { (end($0.rect) * 1000).rounded() / 1000 })
                .filter { c in c < (axis == .columns ? area.maxX : area.maxY) - eps }
                .filter { c in boxes.allSatisfy { end($0.rect) <= c + eps || start($0.rect) >= c - eps } }
                .sorted()
            guard !cuts.isEmpty else { continue }
            var parts: [(boxes: [(cell: AlbumCell, rect: CGRect)], area: CGRect)] = []
            var from = axis == .columns ? area.minX : area.minY
            for c in cuts + [axis == .columns ? area.maxX : area.maxY] {
                let inside = boxes.filter { start($0.rect) >= from - eps && end($0.rect) <= c + eps }
                let piece = axis == .columns
                    ? CGRect(x: from, y: area.minY, width: c - from, height: area.height)
                    : CGRect(x: area.minX, y: from, width: area.width, height: c - from)
                // Un trozo vacío (dos cortes casi juntos): en este sentido no sale; se prueba el otro.
                guard !inside.isEmpty else { continue axes }
                parts.append((inside, piece))
                from = c
            }
            var children: [AlbumNode] = []
            for part in parts {
                guard let child = guillotine(part.boxes, in: part.area) else { continue axes }
                children.append(child)
            }
            let fractions = parts.map { Double(axis == .columns ? $0.area.width : $0.area.height) }
            return .split(axis: axis, fractions: fractions, children: children)
        }
        return nil
    }

    private static func same(_ a: CGRect, _ b: CGRect, _ eps: Double) -> Bool {
        abs(a.minX - b.minX) < eps && abs(a.minY - b.minY) < eps && abs(a.maxX - b.maxX) < eps && abs(a.maxY - b.maxY) < eps
    }

    /// Quita la casilla `id`: su parte se la quedan las vecinas. Devuelve el árbol que queda (`nil`
    /// si no queda nada) y la foto que tenía.
    func removing(_ id: UUID) -> (node: AlbumNode?, displaced: String?) {
        switch self {
        case .cell(let cell):
            return cell.id == id ? (nil, cell.photo) : (self, nil)
        case .split(let own, var fractions, var children):
            guard let i = children.firstIndex(where: { $0.contains(id) }) else { return (self, nil) }
            let removed = children[i].removing(id)
            if let node = removed.node {
                children[i] = node
            } else {
                children.remove(at: i)
                fractions.remove(at: i)
            }
            return (Self.simplified(axis: own, fractions: fractions, children: children), removed.displaced)
        }
    }
}

extension AlbumSpreadLayout {
    /// Cambia el árbol del bloque donde está la casilla `id` (o `nil` si el bloque se queda vacío).
    private func changingBlock(of id: UUID, _ change: (AlbumNode) -> AlbumNode?) -> AlbumSpreadLayout {
        switch self {
        case .full(let block):
            return change(block.node).map { .full(AlbumBlock(node: $0, area: block.area)) } ?? .empty
        case .pages(let left, let right):
            if let left, left.node.contains(id) {
                return .pages(left: change(left.node).map { AlbumBlock(node: $0, area: left.area) }, right: right)
            }
            if let right, right.node.contains(id) {
                return .pages(left: left, right: change(right.node).map { AlbumBlock(node: $0, area: right.area) })
            }
            return self
        case .free:
            // Sin rejilla no se divide ni se fusiona (quitar va aparte, en `removing`).
            return self
        }
    }

    /// «Dividir en columnas / en filas»: sale una casilla vacía a la derecha o debajo.
    public func splitting(_ id: UUID, axis: AlbumSplitAxis) -> AlbumSpreadLayout {
        changingBlock(of: id) { $0.splitting(id, axis: axis) }
    }

    /// «Fusionar con la de…». `nil` si no hay vecina con la que fusionar por ese lado. `spec` hace
    /// falta para saber dónde cae cada casilla (la vecina puede estar en otra rama).
    public func merging(_ id: UUID, side: AlbumMergeSide, spec: AlbumSpec) -> (layout: AlbumSpreadLayout, displaced: String?)? {
        let frame: CGRect
        switch self {
        case .full(let block): frame = block.frame(in: spec.spreadContent)
        case .pages(let left, let right):
            if let left, left.node.contains(id) { frame = left.frame(in: spec.pageContent(.left)) }
            else if let right { frame = right.frame(in: spec.pageContent(.right)) }
            else { return nil }
        case .free: return nil
        }
        var displaced: String?
        var possible = false
        let layout = changingBlock(of: id) { node in
            guard let merged = node.merging(id, side: side, in: frame, gap: spec.gapMM) else { return node }
            possible = true
            displaced = merged.displaced
            return merged.node
        }
        return possible ? (layout, displaced) : nil
    }

    /// «Quitar casilla»: su sitio se lo quedan las vecinas. `nil` si tiene una foto fijada.
    public func removing(_ id: UUID) -> (layout: AlbumSpreadLayout, displaced: String?)? {
        guard let cell = cells.first(where: { $0.id == id }), !(cell.locked && cell.photo != nil) else { return nil }
        // Pliego libre: se quita el marco con su foto.
        if case .free(let items) = self {
            return (.free(items.filter { $0.cell.id != id }), cell.photo)
        }
        var displaced: String?
        let layout = changingBlock(of: id) { node in
            let removed = node.removing(id)
            displaced = removed.displaced
            return removed.node
        }
        return (layout, displaced)
    }
}

// MARK: - Mover columnas o filas enteras

extension AlbumNode {
    /// Mueve un paso (`step` = -1 o 1) la rama donde está la casilla `id` dentro del corte más
    /// cercano de ese sentido que la contiene: su columna (o su fila) entera, con su ancho (o su
    /// alto). `nil` si no hay hacia dónde.
    func movingBranch(of id: UUID, axis: AlbumSplitAxis, step: Int) -> AlbumNode? {
        guard case .split(let own, var fractions, var children) = self,
              let i = children.firstIndex(where: { $0.contains(id) }) else { return nil }
        // Primero lo más cercano a la casilla: si dentro hay un corte del mismo sentido, manda él.
        if let inner = children[i].movingBranch(of: id, axis: axis, step: step) {
            children[i] = inner
            return .split(axis: own, fractions: fractions, children: children)
        }
        let j = i + step
        guard own == axis, children.indices.contains(j) else { return nil }
        children.swapAt(i, j)
        fractions.swapAt(i, j)
        return .split(axis: own, fractions: fractions, children: children)
    }

    /// Intercambia las ramas donde están `a` y `b` en el corte que tienen en común más cerca:
    /// sus columnas enteras si ese corte es de columnas, sus filas si es de filas. Cada una se lleva
    /// su ancho (o su alto). `nil` si no comparten corte (o son la misma casilla).
    func swappingBranches(_ a: UUID, _ b: UUID) -> AlbumNode? {
        guard case .split(let own, var fractions, var children) = self,
              let i = children.firstIndex(where: { $0.contains(a) }),
              let j = children.firstIndex(where: { $0.contains(b) }) else { return nil }
        if i == j {
            // Las dos están en la misma rama: el corte común está más abajo.
            guard let inner = children[i].swappingBranches(a, b) else { return nil }
            children[i] = inner
            return .split(axis: own, fractions: fractions, children: children)
        }
        children.swapAt(i, j)
        fractions.swapAt(i, j)
        return .split(axis: own, fractions: fractions, children: children)
    }
}

extension AlbumSpreadLayout {
    /// «Mover columna a la izquierda / a la derecha» (`axis` columnas) o «Mover fila arriba /
    /// abajo» (filas). Las columnas no pasan de una página a otra. `nil` si no hay hacia dónde.
    public func movingBranch(of id: UUID, axis: AlbumSplitAxis, step: Int) -> AlbumSpreadLayout? {
        guard !isFree else { return nil }
        var possible = false
        let layout = changingBlock(of: id) { node in
            guard let moved = node.movingBranch(of: id, axis: axis, step: step) else { return node }
            possible = true
            return moved
        }
        return possible ? layout : nil
    }

    /// ⌥ + arrastrar una foto sobre otra: intercambia sus columnas o filas enteras (o, si están en
    /// páginas distintas de un pliego página a página, las dos páginas). `nil` si no se puede.
    public func swappingBranches(_ a: UUID, _ b: UUID) -> AlbumSpreadLayout? {
        guard a != b else { return nil }
        switch self {
        case .full(let block):
            return block.node.swappingBranches(a, b).map { .full(AlbumBlock(node: $0, area: block.area)) }
        case .pages(let left, let right):
            let aLeft = left?.node.contains(a) == true, bLeft = left?.node.contains(b) == true
            if aLeft != bLeft {
                // Una en cada página: se cambian las páginas enteras.
                return .pages(left: right, right: left)
            }
            if aLeft, let left {
                return left.node.swappingBranches(a, b).map { .pages(left: AlbumBlock(node: $0, area: left.area), right: right) }
            }
            if let right {
                return right.node.swappingBranches(a, b).map { .pages(left: left, right: AlbumBlock(node: $0, area: right.area)) }
            }
            return nil
        case .free:
            return nil
        }
    }
}
