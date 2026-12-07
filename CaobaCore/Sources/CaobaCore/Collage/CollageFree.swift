import Foundation
import CoreGraphics

// Collage (o tramo de carrusel) libre: como el pliego libre del álbum, las fotos van en marcos
// sueltos que se mueven y se estiran a mano, sin plantilla. Cada marco es una «casilla» más del
// collage (sus fotos, encuadres y zoom siguen en `CollageItem.photos`, `focus` y `zoom`, en el
// mismo orden), así que soltar, intercambiar y quitar fotos funcionan igual. El orden es el de
// apilado: el último va encima. Todo en partes del lienzo (0-1, origen arriba-izquierda); los
// marcos pueden salirse del lienzo (lo de fuera no sale).

/// Un marco de un collage libre.
public struct CollageFreeFrame: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    /// Dónde está, en partes del lienzo (puede salirse).
    public var rect: CGRect
    /// Con marco blanco y sombra (como las tarjetas de los tramos de carrusel).
    public var framed: Bool

    public init(id: UUID = UUID(), rect: CGRect, framed: Bool = false) {
        self.id = id
        self.rect = rect
        self.framed = framed
    }
}

extension CollageItem {
    /// Marco más pequeño (en partes del lado menor del lienzo).
    public static let minFreeSize = 0.04

    public var isFree: Bool { free != nil }

    /// Ni «Componer» ni «Aleatorio» lo tocan: con candado o libre.
    public var isFixed: Bool { locked || isFree }

    /// La plantilla con la que se dibuja un libre: sus marcos como casillas exactas, en el lienzo
    /// de la plantilla de la que salió (mismo tamaño y, en un carrusel, mismas diapositivas).
    public func freeTemplate(base: CollageTemplate) -> CollageTemplate? {
        guard let free else { return nil }
        let cells = free.map { frame in
            CollageCell(x: frame.rect.minX, y: frame.rect.minY, w: frame.rect.width, h: frame.rect.height,
                        framed: frame.framed, exact: true)
        }
        return CollageTemplate(id: "libre-\(id.uuidString)", name: base.name, photos: cells.count, aspect: base.aspect,
                               overlap: false, cells: cells, slides: base.slides)
    }

    /// Pasa a libre: cada casilla, un marco justo donde se veía (`template` es la plantilla tal
    /// como se dibuja, ya ajustada; `gap`, la separación en partes del lado mayor). Las formas
    /// (círculos, polígonos, giros) pasan a ser su rectángulo.
    public mutating func makeFree(drawn template: CollageTemplate, gap: Double) {
        guard !isFree else { return }
        let side = 1000
        let canvas = template.canvasSize(longestSide: side)
        let pixels = gap * Double(side)
        free = template.cells.map { cell in
            var rect = CollageRenderer.cellRect(cell, canvas: canvas, imageAreaTop: 0, gap: pixels)
            if cell.isCircle { rect = CollageRenderer.squareInside(rect) }
            if let polygon = cell.polygon {
                rect = CollageRenderer.boundingBox(polygon.map { CGPoint(x: $0.x * Double(canvas.width), y: $0.y * Double(canvas.height)) })
            }
            return CollageFreeFrame(rect: CGRect(x: rect.minX / Double(canvas.width), y: rect.minY / Double(canvas.height),
                                                 width: rect.width / Double(canvas.width), height: rect.height / Double(canvas.height)),
                                    framed: cell.framed ?? template.overlap)
        }
    }

    /// Un marco nuevo con esta foto, centrado en `center` y con la proporción de la foto
    /// (`photoAspect`) en un lienzo de proporción `canvasAspect`. Ocupa un 45 % del alto, o del
    /// ancho si la foto es muy apaisada. Va encima de todo.
    public mutating func addFrame(photo: String, center: CGPoint, photoAspect: Double, canvasAspect: Double) {
        guard isFree else { return }
        var h = 0.45
        var w = h * photoAspect / canvasAspect
        if w > 0.6 { w = 0.6; h = w * canvasAspect / photoAspect }
        free?.append(CollageFreeFrame(rect: CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)))
        photos.append(photo)
        focus.append(nil)
        zoom.append(1)
    }

    /// Quita un marco (con su foto).
    public mutating func removeFrame(at index: Int) {
        guard isFree, photos.indices.contains(index) else { return }
        free?.remove(at: index)
        photos.remove(at: index)
        focus.remove(at: index)
        zoom.remove(at: index)
    }

    /// Cambia dónde está un marco (sin hacerlo más pequeño que el mínimo).
    public mutating func setFrame(_ rect: CGRect, at index: Int, canvasAspect: Double) {
        guard let free, free.indices.contains(index) else { return }
        let minW = Self.minFreeSize * min(1, 1 / canvasAspect), minH = Self.minFreeSize * min(1, canvasAspect)
        self.free?[index].rect = CGRect(x: rect.minX, y: rect.minY, width: max(minW, rect.width), height: max(minH, rect.height))
    }

    public mutating func setFramed(_ framed: Bool, at index: Int) {
        guard let free, free.indices.contains(index) else { return }
        self.free?[index].framed = framed
    }

    /// Lleva un marco encima de todos (`toFront`) o debajo. Devuelve dónde ha quedado.
    @discardableResult
    public mutating func restack(_ index: Int, toFront: Bool) -> Int {
        guard let free, free.indices.contains(index) else { return index }
        let target = toFront ? free.count - 1 : 0
        guard target != index else { return index }
        func move<T>(_ array: inout [T]) { let value = array.remove(at: index); array.insert(value, at: target) }
        var frames = free
        move(&frames)
        self.free = frames
        move(&photos)
        move(&focus)
        move(&zoom)
        return target
    }
}

/// El imán de los marcos libres: al moverlos o estirarlos se pegan a los bordes y al centro del
/// lienzo, a los bordes y centros de los otros marcos y, en un carrusel, a los cortes entre
/// diapositivas. Todo en partes del lienzo.
public enum CollageFreeSnap {
    /// Dónde se ha imantado (para dibujar la línea).
    public struct Lines: Sendable, Equatable {
        public var x: Double?
        public var y: Double?
        public init(x: Double? = nil, y: Double? = nil) { self.x = x; self.y = y }
    }

    /// Las líneas a las que se puede pegar un marco: las del lienzo, las de los otros marcos y los
    /// cortes de las diapositivas.
    public static func guides(others: [CGRect], slides: Int?) -> (x: [Double], y: [Double]) {
        var xs: [Double] = [0, 0.5, 1]
        var ys: [Double] = [0, 0.5, 1]
        if let slides, slides > 1 { xs += (1..<slides).map { Double($0) / Double(slides) } }
        for r in others {
            xs += [r.minX, r.midX, r.maxX]
            ys += [r.minY, r.midY, r.maxY]
        }
        return (xs, ys)
    }

    /// Mueve el marco para pegar el borde (o el centro) más cercano a una guía, si está a menos
    /// de `threshold` (`thresholdX` y `thresholdY` en partes del ancho y del alto).
    public static func move(_ rect: CGRect, guides: (x: [Double], y: [Double]), thresholdX: Double, thresholdY: Double) -> (rect: CGRect, lines: Lines) {
        var result = rect
        var lines = Lines()
        if let (offset, line) = nearest([rect.minX, rect.midX, rect.maxX], to: guides.x, within: thresholdX) {
            result.origin.x += offset
            lines.x = line
        }
        if let (offset, line) = nearest([rect.minY, rect.midY, rect.maxY], to: guides.y, within: thresholdY) {
            result.origin.y += offset
            lines.y = line
        }
        return (result, lines)
    }

    /// Al estirar: pega los bordes que se mueven (`dx`/`dy`: -1 el izquierdo o el de arriba, 1 el
    /// derecho o el de abajo, 0 ninguno).
    public static func resize(_ rect: CGRect, dx: Int, dy: Int, guides: (x: [Double], y: [Double]), thresholdX: Double, thresholdY: Double) -> (rect: CGRect, lines: Lines) {
        var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        var lines = Lines()
        if dx != 0, let (offset, line) = nearest([dx < 0 ? minX : maxX], to: guides.x, within: thresholdX) {
            if dx < 0 { minX += offset } else { maxX += offset }
            lines.x = line
        }
        if dy != 0, let (offset, line) = nearest([dy < 0 ? minY : maxY], to: guides.y, within: thresholdY) {
            if dy < 0 { minY += offset } else { maxY += offset }
            lines.y = line
        }
        return (CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY), lines)
    }

    /// De estos valores, el que más cerca queda de alguna guía: cuánto hay que moverlo y la guía.
    private static func nearest(_ values: [Double], to guides: [Double], within threshold: Double) -> (Double, Double)? {
        var best: (offset: Double, line: Double)?
        for value in values {
            for guide in guides {
                let offset = guide - value
                if abs(offset) <= threshold, abs(offset) < abs(best?.offset ?? .infinity) { best = (offset, guide) }
            }
        }
        return best
    }
}

extension CollageDocument {
    /// Pasa un collage a libre (ver `CollageItem.makeFree`). `drawn` es su plantilla tal como se
    /// dibuja ahora (ajustada a las proporciones si lo estaba).
    public mutating func makeFree(at index: Int, drawn template: CollageTemplate) {
        guard collages.indices.contains(index) else { return }
        let gap = settings.gap / Double(max(1, isCarousel ? max((template.slides ?? 1) * Carousel.slideWidth, carouselFormat?.slideSize.height ?? 0) : settings.longestSide))
        collages[index].makeFree(drawn: template, gap: gap)
    }

    /// Una foto de la lista en un hueco de un libre: marco nuevo ahí. Si la foto estaba en otro
    /// sitio, sale de allí (de un libre, con su marco).
    public mutating func addFrame(photo: String, to index: Int, center: CGPoint, photoAspect: Double) {
        guard collages.indices.contains(index), collages[index].isFree, let base = collages[index].template else { return }
        if let from = location(of: photo) {
            if collages[from.item].isFree { collages[from.item].removeFrame(at: from.cell) } else { collages[from.item].setPhoto(nil, at: from.cell) }
        }
        collages[index].addFrame(photo: photo, center: center, photoAspect: photoAspect, canvasAspect: base.aspectRatio)
    }
}
