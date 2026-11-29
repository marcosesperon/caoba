import Foundation
import CoreGraphics

/// Cómo se divide un pliego. Automática (`nil` en el pliego) deja que el reparto elija entre
/// página a página y cruzar el lomo; las demás se guardan en el pliego y todo las respeta.
public enum AlbumSpreadDivision: String, Codable, Sendable, CaseIterable {
    /// La de los pliegos nuevos en la app (álbum nuevo, pliego añadido o que añade el reparto, con
    /// `redistribute(…, newSpreads:)`): hoja entera. Los de una sola página (primero y último) no
    /// llevan; los ya hechos se quedan como estaban.
    public static let forNewSpreads: AlbumSpreadDivision = .whole

    /// De lado a lado: solo composiciones que cruzan el lomo.
    case whole
    /// Dos páginas iguales (1:1): solo página a página.
    case pages
    /// Un tercio a la izquierda y dos tercios a la derecha (la grande cruza el lomo).
    case oneThird
    /// Dos tercios a la izquierda (cruzando el lomo) y uno a la derecha.
    case twoThirds

    /// Va en dos partes de distinto ancho.
    public var isAsymmetric: Bool { self == .oneThird || self == .twoThirds }

    /// La parte izquierda, en tantos por uno del ancho útil (sin la separación entre las dos).
    var leftShare: Double { self == .oneThird ? 1.0 / 3 : 2.0 / 3 }
}

extension AlbumSpec {
    /// Las dos partes de un pliego ⅓-⅔ o ⅔-⅓ (mm), dentro de la zona útil del pliego, con la
    /// separación entre fotos entre ellas.
    public func partRects(_ division: AlbumSpreadDivision) -> (left: CGRect, right: CGRect) {
        let content = spreadContent
        let usable = max(content.width - gapMM, 1)
        let leftWidth = usable * division.leftShare
        let left = CGRect(x: content.minX, y: content.minY, width: leftWidth, height: content.height)
        let right = CGRect(x: left.maxX + gapMM, y: content.minY, width: usable - leftWidth, height: content.height)
        return (left, right)
    }

    /// Una zona cruza el lomo.
    func crossesSpine(_ rect: CGRect) -> Bool {
        rect.minX < spineStrip.minX && rect.maxX > spineStrip.maxX
    }
}

extension AlbumSpreadLayout {
    /// Las dos partes de un pliego ⅓-⅔ o ⅔-⅓: la composición entera con dos columnas en la raíz.
    /// `nil` si no tiene esa forma.
    public var divisionParts: (left: AlbumNode, right: AlbumNode)? {
        guard case .full(let block) = self, case .split(.columns, _, let children) = block.node, children.count == 2 else { return nil }
        return (children[0], children[1])
    }

    /// El pliego ⅓-⅔ o ⅔-⅓ hecho con estas dos partes.
    public static func divided(_ division: AlbumSpreadDivision, left: AlbumNode, right: AlbumNode, spec: AlbumSpec) -> AlbumSpreadLayout {
        let parts = spec.partRects(division)
        return .full(AlbumBlock(node: .split(axis: .columns, fractions: [parts.left.width, parts.right.width], children: [left, right])))
    }

    /// El pliego con otra composición en una de sus dos partes; la otra no se toca.
    public func replacingPart(_ side: AlbumPageSide, with node: AlbumNode, division: AlbumSpreadDivision, spec: AlbumSpec) -> AlbumSpreadLayout {
        guard let parts = divisionParts else { return self }
        return .divided(division, left: side == .left ? node : parts.left, right: side == .right ? node : parts.right, spec: spec)
    }

    /// La composición llevada a otra división conservando lo que se pueda: dos páginas a hoja
    /// entera, unidas tal cual; páginas o partes a ⅓-⅔ (o al revés), cada una con su composición y
    /// su nuevo ancho; a automática, igual. `nil` si no se puede conservar (por ejemplo, una que
    /// cruza el lomo a dos páginas): entonces hay que recomponer.
    public func converted(to division: AlbumSpreadDivision?, spec: AlbumSpec) -> AlbumSpreadLayout? {
        guard let division else { return self }
        if isFree { return division == .pages ? nil : self }
        switch division {
        case .whole:
            if case .full = self { return self }
            if case .pages(let left?, let right?) = self {
                let width = spec.pageContent(.left).width
                return .full(AlbumBlock(node: .split(axis: .columns, fractions: [width, width], children: [left.node, right.node])))
            }
            return nil
        case .pages:
            if case .pages = self { return self }
            return nil
        case .oneThird, .twoThirds:
            if let parts = divisionParts { return .divided(division, left: parts.left, right: parts.right, spec: spec) }
            if case .pages(let left?, let right?) = self { return .divided(division, left: left.node, right: right.node, spec: spec) }
            return nil
        }
    }

    /// «Ajustar a las fotos» en una parte: cada casilla con la proporción de su foto, sin cambiar
    /// su rejilla; la otra parte y la línea del tercio, igual.
    public func fittingPart(_ side: AlbumPageSide, division: AlbumSpreadDivision, aspect: (String) -> Double?, spec: AlbumSpec) -> AlbumSpreadLayout {
        guard let parts = divisionParts else { return self }
        let node = (side == .left ? parts.left : parts.right).fittedToPhotos(aspect).node
        return replacingPart(side, with: node, division: division, spec: spec)
    }

    /// Tras cambiar las fotos de una página (o parte): las que siguen con las mismas fotos y en el
    /// mismo orden que en `old` se quedan con su composición y su encuadre de antes; solo cambia la
    /// otra, que alinea sus cortes con los de la que se queda.
    public func keepingUnchangedSides(from old: AlbumSpreadLayout, spec: AlbumSpec, division: AlbumSpreadDivision? = nil,
                                      info: [String: AlbumPhotoInfo] = [:]) -> AlbumSpreadLayout {
        // Dos páginas.
        if case .pages(let newLeft, let newRight) = self, case .pages(let oldLeft, let oldRight) = old {
            let keepLeft = Self.samePhotos(newLeft?.cells, oldLeft?.cells)
            let keepRight = Self.samePhotos(newRight?.cells, oldRight?.cells)
            guard keepLeft != keepRight else { return keepLeft ? old : self }
            let kept = AlbumSpreadLayout.pages(left: keepLeft ? oldLeft : newLeft, right: keepRight ? oldRight : newRight)
            return kept.aligningCuts(spec, tolerance: spec.alignToleranceMM, info: info, movable: [keepLeft ? .right : .left])
        }
        // Dos partes de un ⅓-⅔ con la misma división.
        if let division, division.isAsymmetric, let new = divisionParts, let before = old.divisionParts {
            let keepLeft = Self.samePhotos(new.left.cells, before.left.cells)
            let keepRight = Self.samePhotos(new.right.cells, before.right.cells)
            guard keepLeft != keepRight else { return keepLeft ? old : self }
            return .divided(division, left: keepLeft ? before.left : new.left, right: keepRight ? before.right : new.right, spec: spec)
        }
        return self
    }

    /// Las mismas fotos en el mismo orden (y alguna).
    private static func samePhotos(_ a: [AlbumCell]?, _ b: [AlbumCell]?) -> Bool {
        guard let a, let b, !a.isEmpty else { return false }
        return a.map(\.photo) == b.map(\.photo)
    }

    /// Si la composición cumple la división (para no tener que recomponer).
    public func fits(_ division: AlbumSpreadDivision?) -> Bool {
        switch division {
        case nil: return true
        case .whole?: if case .full = self { return true }; return isFree
        case .pages?: if case .pages = self { return true }; return false
        case let asymmetric?: return divisionParts != nil && asymmetric.isAsymmetric
        }
    }
}

extension AlbumAutoLayout {
    /// Otras composiciones de una parte de un pliego ⅓-⅔ o ⅔-⅓, con sus mismas fotos (y casillas
    /// vacías), de mejor a peor y sin repetidas. La otra parte no se toca.
    public static func partOptions(_ spread: AlbumSpread, side: AlbumPageSide, document: AlbumDocument,
                                   spec: AlbumSpec? = nil, limit: Int = 24) -> [AlbumNode] {
        let spec = spec ?? document.spec.forSpread(spread)
        guard let division = spread.division, division.isAsymmetric, let parts = spread.layout.divisionParts else { return [] }
        let node = side == .left ? parts.left : parts.right
        let rect = side == .left ? spec.partRects(division).left : spec.partRects(division).right
        let unknown = AlbumPhotoInfo(aspect: 1.5, captureDate: .distantPast)
        let photos = node.cells.enumerated().map { i, cell in
            cell.photo.map { Photo(name: $0, info: document.info[$0] ?? unknown) } ?? Photo(name: "·\(i)", info: unknown)
        }
        guard !photos.isEmpty else { return [] }
        let fillers = Set(photos.map(\.name).filter { $0.hasPrefix("·") })
        return Planner(photos: photos, spec: spec).part(start: 0, count: photos.count, rect: rect).prefix(limit).map { option in
            var node = option.block.node
            for cell in node.cells where cell.photo.map(fillers.contains) ?? false {
                node = node.updatingCell(cell.id) { $0.photo = nil }
            }
            return node
        }
    }
}

extension AlbumAutoLayout.Planner {
    /// Las mejores composiciones de `count` fotos desde `start` dentro de `rect` (una parte de un
    /// pliego ⅓-⅔ o ⅔-⅓), de mejor a peor y sin repetidas. Llenan la parte entera (sin blanco
    /// alrededor), y si la parte cruza el lomo cuentan sus caras y sus cortes en el pliegue.
    func part(start: Int, count: Int, rect: CGRect) -> [(block: AlbumBlock, cost: Double)] {
        guard count > 0 else { return [] }
        let items = Array(photos[start..<start + count])
        let crosses = spec.crossesSpine(rect)
        let pageHeight = spec.pageContent(.left).height
        var all: [(block: AlbumBlock, cost: Double)] = []
        for candidate in AlbumAutoLayout.candidates(items, content: rect, gap: spec.gapMM, templates: true)
        where candidate.area == AlbumBlock.wholeArea {
            // Las partes de un ⅓-⅔ llenan siempre su zona (no dejan blanco dentro): estiradas.
            for (block, extra) in printFitted(candidate, items: items, content: rect, place: nil) {
                var cost = extra
                for (i, entry) in block.cellRects(in: rect, gap: spec.gapMM).enumerated() where i < items.count {
                    cost += AlbumAutoLayout.cellCost(items[i].info, rect: entry.rect, pageHeight: pageHeight, spreadWidth: spec.spreadContent.width)
                        + edgeCost(items[i].info, rect: entry.rect, zone: spec.spreadSafeZone)
                    if crosses { cost += spineCost(items[i].info, rect: entry.rect) }
                }
                all.append((block, cost))
            }
        }
        all.sort { $0.cost < $1.cost }
        var seen = Set<[Int]>()
        var top: [(block: AlbumBlock, cost: Double)] = []
        for option in all {
            let shape = option.block.cellRects(in: rect, gap: spec.gapMM)
                .flatMap { [$0.rect.minX, $0.rect.minY, $0.rect.width, $0.rect.height].map { Int($0.rounded()) } }
            guard seen.insert(shape).inserted else { continue }
            top.append(option)
            if top.count >= 24 { break }
        }
        return top
    }

    /// Composiciones de un pliego ⅓-⅔ o ⅔-⅓: cada parte con sus fotos (con `leftCount`, ese número
    /// en la izquierda; si no, se prueban todos los repartos), de mejor a peor.
    func divided(start: Int, count: Int, division: AlbumSpreadDivision, leftCount: Int?) -> [(layout: AlbumSpreadLayout, cost: Double)] {
        guard count >= 2 else { return [] }
        let parts = spec.partRects(division)
        let lefts = leftCount.map { [$0] } ?? Array(1..<count)
        var result: [(layout: AlbumSpreadLayout, cost: Double)] = []
        for left in lefts where left >= 1 && count - left >= 1 && left <= AlbumAutoLayout.maxPerPage && count - left <= AlbumAutoLayout.maxPerPage {
            let lOptions = part(start: start, count: left, rect: parts.left).prefix(4)
            let rOptions = part(start: start + left, count: count - left, rect: parts.right).prefix(4)
            for l in lOptions {
                for r in rOptions {
                    result.append((.divided(division, left: l.block.node, right: r.block.node, spec: spec), l.cost + r.cost))
                }
            }
        }
        return result
    }
}

extension AlbumSpreadLayout {
    /// La casilla vacía cuya forma encaja mejor con una foto de proporción `aspect` (la más
    /// parecida); sin proporción, la primera vacía. `nil` si no hay ninguna vacía.
    public func bestEmptyCell(for aspect: Double?, spec: AlbumSpec) -> UUID? {
        let empty = cellRects(spec).filter { $0.cell.photo == nil }
        guard let aspect, aspect > 0 else { return empty.first?.cell.id }
        return empty.min { a, b in
            abs(log(a.rect.width / max(a.rect.height, 0.0001) / aspect)) < abs(log(b.rect.width / max(b.rect.height, 0.0001) / aspect))
        }?.cell.id
    }
}
