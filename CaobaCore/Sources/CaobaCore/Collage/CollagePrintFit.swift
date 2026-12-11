import Foundation
import CoreGraphics

/// «Mantener las proporciones de las fotos» en Collage: lo mismo que en el álbum
/// (`AlbumPrintRatios`). Cada casilla toma la proporción de copia de su foto y solo una se adapta
/// (como mucho un 30 %) para llenar el lienzo. Si no basta, la rejilla queda centrada con borde.
/// El lienzo no cambia de proporción.
///
/// Solo sirve para plantillas de rejilla: casillas rectangulares, sin girar ni superponer, que se
/// puedan partir con cortes rectos de lado a lado (como columnas y filas anidadas). Las demás
/// (círculos, polígonos, giradas, superpuestas) no se tocan.
public enum CollagePrintFit {
    /// Cómo queda una plantilla con unas fotos.
    public struct Result: Sendable, Equatable {
        /// La plantilla con las casillas recolocadas (mismo lienzo, mismas fotos y en el mismo orden).
        public var template: CollageTemplate
        /// Lo que cuesta: 0 si cada foto va en su primera proporción y llena; más si alguna baja de
        /// puesto o se adapta fuera de la lista; mucho (`AlbumPrintRatios.naturalCost`) si no llena.
        public var cost: Double
        /// Si llena el lienzo (si no, queda centrada con borde).
        public var fills: Bool
    }

    /// Si la plantilla se puede ajustar (es una rejilla de cortes rectos).
    public static func canFit(_ template: CollageTemplate) -> Bool {
        tree(of: template) != nil
    }

    /// La plantilla ajustada a estas fotos (`aspects`, ancho / alto de cada foto, en el orden de las
    /// casillas). `gap` es la separación en partes del lado mayor del lienzo (la de las opciones
    /// dividida entre su lado mayor). Con `stretch`, llena siempre aunque la foto que se adapta se
    /// aleje mucho de su proporción. `nil` si la plantilla no se puede ajustar.
    public static func fitted(_ template: CollageTemplate, aspects: [Double], gap: Double, stretch: Bool = false) -> Result? {
        guard aspects.count >= template.cells.count, let node = tree(of: template) else { return nil }
        // El lienzo con el lado mayor = 1. La separación va también por fuera (como al dibujar).
        let ratio = template.aspectRatio
        let size = ratio >= 1 ? CGSize(width: 1, height: 1 / ratio) : CGSize(width: ratio, height: 1)
        let content = CGRect(x: gap, y: gap, width: size.width - 2 * gap, height: size.height - 2 * gap)
        guard content.width > 0, content.height > 0 else { return nil }
        // Las fotos en el orden de las casillas del árbol (cada casilla lleva su número en `photo`).
        let order = node.cells.compactMap { $0.photo.flatMap(Int.init) }
        let treeAspects = order.map { aspects[$0] }
        let minSize = 0.02
        let variants = AlbumPrintRatios.variants(of: node, aspects: treeAspects, in: content, gap: gap, minSize: minSize)
        // Sin estirar, la foto que se adapta no se aleja más de un 30 %; estirando, hasta 2,5 veces.
        let factor = stretch ? AlbumPrintRatios.maxAdaptFactor : AlbumPrintRatios.keepAdaptFactor
        let valid = variants.filter { variant in
            zip(variant.node.cellRects(in: content, gap: gap), treeAspects).allSatisfy { entry, aspect in
                AlbumPrintRatios.isReasonable(cell: entry.rect.width / max(entry.rect.height, 0.0001), photo: aspect, factor: factor)
            }
        }
        if let best = valid.min(by: { $0.extra < $1.extra }) {
            return Result(template: rebuilt(template, cells: best.node.cellRects(in: content, gap: gap), canvas: size, gap: gap),
                          cost: best.extra, fills: true)
        }
        // Estirando y sin ninguna razonable: la que menos se aleja, para llenar igualmente.
        // Y si ni así: la plantilla tal cual, que llena recortando las fotos (como sin la opción).
        if stretch {
            if let any = variants.min(by: { $0.extra < $1.extra }) {
                return Result(template: rebuilt(template, cells: any.node.cellRects(in: content, gap: gap), canvas: size, gap: gap),
                              cost: any.extra + AlbumPrintRatios.offRatioCost, fills: true)
            }
            return Result(template: template, cost: AlbumPrintRatios.offRatioCost * 2, fills: true)
        }
        // Si no llena: todas con su proporción, a su tamaño natural y centrada (con borde).
        guard let natural = AlbumPrintRatios.natural(of: node, aspects: treeAspects, in: content, gap: gap, minSize: minSize) else { return nil }
        let frame = CGRect(x: content.minX + natural.area.minX * content.width, y: content.minY + natural.area.minY * content.height,
                           width: natural.area.width * content.width, height: natural.area.height * content.height)
        // El borde que queda (en parte del lienzo) se suma al coste: gana la que deja menos.
        let empty = 1 - (frame.width * frame.height) / (content.width * content.height)
        return Result(template: rebuilt(template, cells: natural.node.cellRects(in: frame, gap: gap), canvas: size, gap: gap),
                      cost: AlbumPrintRatios.naturalCost + empty, fills: false)
    }

    /// Un tramo de carrusel (o cualquier plantilla, con `respectCuts` apagado, como `fitted`). Con
    /// `respectCuts`, el tramo se parte por los cortes entre diapositivas que ninguna casilla cruza y
    /// cada trozo se ajusta por su cuenta: un eje que estaba en un corte no se mueve y ninguna foto
    /// que iba entera en una diapositiva acaba partida. Las casillas que ya cruzan un corte (por
    /// diseño) siguen cruzándolo. Un trozo que no se puede ajustar se queda tal cual; el tramo
    /// llena solo si llenan todos. `nil` si no se puede ajustar ningún trozo.
    public static func fitted(_ template: CollageTemplate, aspects: [Double], gap: Double, stretch: Bool = false, respectCuts: Bool) -> Result? {
        guard respectCuts, let slides = template.slides, slides > 1, aspects.count >= template.cells.count else {
            return fitted(template, aspects: aspects, gap: gap, stretch: stretch)
        }
        let parts = pieces(of: template, slides: slides)
        guard parts.count > 1 else { return fitted(template, aspects: aspects, gap: gap, stretch: stretch) }
        let ratio = template.aspectRatio
        let longest = max(ratio, 1)
        var copy = template
        var cost = 0.0
        var fills = true
        var anyFitted = false
        for part in parts {
            let width = part.to - part.from
            // El trozo como plantilla propia: sus casillas en 0-1 sobre él y su proporción.
            let cells = part.cells.map { index -> CollageCell in
                var cell = template.cells[index]
                cell.x = (cell.x - part.from) / width
                cell.w = cell.w / width
                return cell
            }
            let partRatio = ratio * width
            let sub = CollageTemplate(id: template.id + "-trozo", name: template.name, photos: cells.count,
                                      aspect: [Int((partRatio * 10_000).rounded()), 10_000], cells: cells)
            // La separación, en partes del lado mayor del trozo (es la misma en píxeles).
            let subGap = gap * longest / max(partRatio, 1)
            guard let result = fitted(sub, aspects: part.cells.map { aspects[$0] }, gap: subGap, stretch: stretch) else {
                fills = false
                cost += AlbumPrintRatios.naturalCost
                continue
            }
            anyFitted = true
            cost += result.cost
            fills = fills && result.fills
            // De vuelta al tramo entero.
            for (local, index) in part.cells.enumerated() {
                var cell = result.template.cells[local]
                cell.x = part.from + cell.x * width
                cell.w = cell.w * width
                copy.cells[index] = cell
            }
        }
        return anyFitted ? Result(template: copy, cost: cost, fills: fills) : nil
    }

    /// Si «Mantener las proporciones» puede hacer algo con esta plantilla: entera o, en un tramo de
    /// carrusel, alguno de sus trozos entre cortes. Para la marca de las miniaturas y «Estirar».
    public static func canFitSomehow(_ template: CollageTemplate) -> Bool {
        if canFit(template) { return true }
        guard let slides = template.slides, slides > 1 else { return false }
        return fitted(template, aspects: Array(repeating: 1, count: template.cells.count), gap: 0, stretch: true, respectCuts: true) != nil
    }

    /// Los trozos de un tramo entre los cortes de diapositiva que ninguna casilla cruza.
    static func pieces(of template: CollageTemplate, slides: Int) -> [(from: Double, to: Double, cells: [Int])] {
        let eps = 0.002
        let cuts = (1..<slides).map { Double($0) / Double(slides) }.filter { cut in
            template.cells.allSatisfy { $0.x + $0.w <= cut + eps || $0.x >= cut - eps }
        }
        let bounds = [0.0] + cuts + [1.0]
        return zip(bounds, bounds.dropFirst()).map { from, to in
            (from, to, template.cells.indices.filter { template.cells[$0].x >= from - eps && template.cells[$0].x + template.cells[$0].w <= to + eps })
        }.filter { !$0.cells.isEmpty }
    }

    /// La separación de unas opciones en partes del lado mayor (lo que piden `fitted` y el reparto).
    public static func relativeGap(_ options: CollageOptions) -> Double {
        options.gap / Double(max(1, options.longestSide))
    }

    /// La plantilla ajustada para una fila del collage, con sus fotos (lee la proporción de cada
    /// fichero). La fila tal cual si la plantilla no se puede ajustar.
    public static func fittedRow(_ row: CollageRow, gap: Double, stretch: Bool = false, respectCuts: Bool = false) -> CollageRow {
        let aspects = row.files.map(aspect(of:))
        guard let result = fitted(row.template, aspects: aspects, gap: gap, stretch: stretch, respectCuts: respectCuts) else { return row }
        var copy = row
        copy.template = result.template
        return copy
    }

    // MARK: - Proporción de cada foto

    /// Proporciones ya leídas (la vista previa reconstruye las filas a menudo y leer la cabecera
    /// de cada foto cada vez se notaría).
    private nonisolated(unsafe) static var aspects: [URL: Double] = [:]
    private static let lock = NSLock()

    /// Ancho / alto de una foto, ya girada (3:2 si no se puede leer).
    public static func aspect(of url: URL) -> Double {
        lock.lock()
        if let cached = aspects[url] { lock.unlock(); return cached }
        lock.unlock()
        let value = ImageIOHelpers.displaySize(of: url)?.aspectRatio ?? 1.5
        lock.lock(); aspects[url] = value; lock.unlock()
        return value
    }

    // MARK: - De plantilla a árbol y vuelta

    /// La plantilla como árbol de columnas y filas (el del álbum), con el número de cada casilla en
    /// `photo`. `nil` si no es una rejilla de cortes rectos.
    static func tree(of template: CollageTemplate) -> AlbumNode? {
        tree(of: template, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// Lo mismo, pero con las casillas llenando `area` (no todo el lienzo): las guías del collage
    /// lo usan con la zona que ocupan las fotos, que con «Mantener las proporciones» puede quedar
    /// centrada con borde.
    static func tree(of template: CollageTemplate, in area: CGRect) -> AlbumNode? {
        guard !template.overlap, !template.cells.isEmpty,
              template.cells.allSatisfy({ !$0.isCircle && $0.angle == 0 && $0.polygon == nil && $0.framed != true }) else { return nil }
        let boxes = template.cells.enumerated().map { (index: $0.offset, rect: CGRect(x: $0.element.x, y: $0.element.y, width: $0.element.w, height: $0.element.h)) }
        return split(boxes, in: area)
    }

    /// Parte un grupo de casillas por los cortes que lo cruzan de lado a lado (primero en columnas;
    /// si no hay, en filas). `nil` si quedan casillas que no se pueden separar o huecos.
    private static func split(_ boxes: [(index: Int, rect: CGRect)], in area: CGRect) -> AlbumNode? {
        let eps = 0.004
        if boxes.count == 1 {
            // Una casilla tiene que ocupar todo su trozo (si no, habría huecos que no se pueden ajustar).
            let r = boxes[0].rect
            guard abs(r.minX - area.minX) < eps, abs(r.minY - area.minY) < eps,
                  abs(r.maxX - area.maxX) < eps, abs(r.maxY - area.maxY) < eps else { return nil }
            return .cell(AlbumCell(photo: String(boxes[0].index)))
        }
        for axis in [AlbumSplitAxis.columns, .rows] {
            let start = { (r: CGRect) in axis == .columns ? r.minX : r.minY }
            let end = { (r: CGRect) in axis == .columns ? r.maxX : r.maxY }
            // Los cortes posibles: donde acaba alguna casilla y ninguna lo cruza.
            let cuts = Set(boxes.map { (end($0.rect) * 1000).rounded() / 1000 })
                .filter { c in c < (axis == .columns ? area.maxX : area.maxY) - eps }
                .filter { c in boxes.allSatisfy { end($0.rect) <= c + eps || start($0.rect) >= c - eps } }
                .sorted()
            guard !cuts.isEmpty else { continue }
            var parts: [(boxes: [(index: Int, rect: CGRect)], area: CGRect)] = []
            var from = axis == .columns ? area.minX : area.minY
            for c in cuts + [axis == .columns ? area.maxX : area.maxY] {
                let inside = boxes.filter { start($0.rect) >= from - eps && end($0.rect) <= c + eps }
                let piece = axis == .columns
                    ? CGRect(x: from, y: area.minY, width: c - from, height: area.height)
                    : CGRect(x: area.minX, y: from, width: area.width, height: c - from)
                guard !inside.isEmpty else { return nil }
                parts.append((inside, piece))
                from = c
            }
            var children: [AlbumNode] = []
            for part in parts {
                guard let child = split(part.boxes, in: part.area) else { return nil }
                children.append(child)
            }
            let fractions = parts.map { Double(axis == .columns ? $0.area.width : $0.area.height) }
            return .split(axis: axis, fractions: fractions, children: children)
        }
        return nil
    }

    /// La plantilla con las casillas en los sitios calculados (en el lienzo de lado mayor 1, ya sin
    /// la separación). Se guardan como las de siempre: hasta la mitad de la separación con sus
    /// vecinas y hasta el filo si tocan el borde, que es como `CollageRenderer.cellRect` las dibuja.
    private static func rebuilt(_ template: CollageTemplate, cells: [(cell: AlbumCell, rect: CGRect)], canvas: CGSize, gap: Double) -> CollageTemplate {
        var copy = template
        let half = gap / 2
        let touch = 0.0005
        for entry in cells {
            guard let index = entry.cell.photo.flatMap(Int.init), copy.cells.indices.contains(index) else { continue }
            let r = entry.rect
            let x0 = r.minX - gap <= touch ? 0 : (r.minX - half) / canvas.width
            let y0 = r.minY - gap <= touch ? 0 : (r.minY - half) / canvas.height
            let x1 = canvas.width - gap - r.maxX <= touch ? 1 : (r.maxX + half) / canvas.width
            let y1 = canvas.height - gap - r.maxY <= touch ? 1 : (r.maxY + half) / canvas.height
            copy.cells[index].x = x0
            copy.cells[index].y = y0
            copy.cells[index].w = x1 - x0
            copy.cells[index].h = y1 - y0
        }
        return copy
    }
}
