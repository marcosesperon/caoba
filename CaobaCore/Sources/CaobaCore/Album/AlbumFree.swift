import Foundation
import CoreGraphics

// Pliego libre: fotos en marcos sueltos que se mueven y se estiran a mano, sin rejilla. Todo en mm
// del pliego (origen arriba-izquierda del corte); los marcos pueden salirse del pliego.

/// Tirador de un marco: las cuatro esquinas y los cuatro lados.
public enum AlbumFreeHandle: String, Sendable, CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    /// Qué bordes mueve: -1 el de la izquierda (o arriba), 1 el de la derecha (o abajo), 0 ninguno.
    var dx: Int { [.topLeft, .left, .bottomLeft].contains(self) ? -1 : ([.topRight, .right, .bottomRight].contains(self) ? 1 : 0) }
    var dy: Int { [.topLeft, .top, .topRight].contains(self) ? -1 : ([.bottomLeft, .bottom, .bottomRight].contains(self) ? 1 : 0) }

    /// Dónde va el tirador sobre el marco (0-1).
    public var anchor: CGPoint { CGPoint(x: Double(dx + 1) / 2, y: Double(dy + 1) / 2) }
}

/// Dónde se ha imantado un marco, para dibujar la línea que lo indica.
public struct AlbumFreeSnap: Sendable, Equatable {
    /// Posiciones (mm) de las líneas verticales y horizontales que han imantado.
    public var x: Double?
    public var y: Double?

    public init(x: Double? = nil, y: Double? = nil) {
        self.x = x
        self.y = y
    }
}

extension AlbumSpreadLayout {
    /// Marco más pequeño al estirar (mm).
    public static let minFreeMM = 10.0

    public var isFree: Bool {
        if case .free = self { return true }
        return false
    }

    /// Los marcos de un pliego libre (vacío si no lo es).
    public var freeItems: [AlbumFreeItem] {
        if case .free(let items) = self { return items }
        return []
    }

    /// El pliego pasado a libre: cada casilla, un marco en el mismo sitio con su foto y su encuadre
    /// (las que iban a sangre, con lo que se veía de ellas).
    public func freed(_ spec: AlbumSpec) -> AlbumSpreadLayout {
        if isFree { return self }
        return .free(drawRects(spec).map { AlbumFreeItem(cell: $0.cell, rect: $0.rect) })
    }

    /// Cambia dónde está un marco.
    public func settingFreeRect(_ id: UUID, _ rect: CGRect) -> AlbumSpreadLayout {
        guard case .free(let items) = self else { return self }
        return .free(items.map { item in
            guard item.cell.id == id else { return item }
            return AlbumFreeItem(cell: item.cell, rect: rect)
        })
    }

    /// «Traer al frente» (al final de la lista) o «Enviar al fondo» (al principio).
    public func reordering(_ id: UUID, toFront: Bool) -> AlbumSpreadLayout {
        guard case .free(var items) = self, let i = items.firstIndex(where: { $0.cell.id == id }) else { return self }
        let item = items.remove(at: i)
        if toFront { items.append(item) } else { items.insert(item, at: 0) }
        return .free(items)
    }

    /// Una foto nueva en un pliego libre, centrada en `center`: un cuarto de página de superficie,
    /// con la proporción de la foto. Va encima de las demás.
    public func addingFreePhoto(_ photo: String, aspect: Double, at center: CGPoint, spec: AlbumSpec) -> AlbumSpreadLayout {
        guard case .free(var items) = self else { return self }
        let area = spec.pageWidthMM * spec.pageHeightMM / 4
        let aspect = max(aspect, 0.05)
        let width = (area * aspect).squareRoot()
        let height = width / aspect
        items.append(AlbumFreeItem(cell: AlbumCell(photo: photo),
                                   rect: CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)))
        return .free(items)
    }

    // MARK: - Imán

    /// Líneas a las que se pegan los bordes y centros de un marco: corte, sangrado, margen de
    /// seguridad, lomo, centro de cada página y los bordes y centros de los demás marcos.
    public func freeSnapLines(excluding id: UUID, spec: AlbumSpec) -> (x: [Double], y: [Double]) {
        let size = spec.spreadSize
        let bleed = spec.bleedMM, safety = spec.safetyMM
        var xs = [-bleed, 0, safety, size.width - safety, size.width, size.width + bleed,
                  spec.spineStart, spec.spineEnd, spec.spineStart - safety, spec.spineEnd + safety,
                  spec.pageRect(.left).midX, spec.pageRect(.right).midX]
        var ys = [-bleed, 0, safety, size.height / 2, size.height - safety, size.height, size.height + bleed]
        for item in freeItems where item.cell.id != id {
            xs += [item.rect.minX, item.rect.midX, item.rect.maxX]
            ys += [item.rect.minY, item.rect.midY, item.rect.maxY]
        }
        return (xs, ys)
    }

    /// El marco movido a `rect`, pegado a la línea más cercana (a menos de `threshold` mm) por su
    /// borde o su centro, en cada sentido.
    public func snappingMove(_ id: UUID, rect: CGRect, spec: AlbumSpec, threshold: Double) -> (rect: CGRect, snap: AlbumFreeSnap) {
        Self.snapping(rect, lines: freeSnapLines(excluding: id, spec: spec), threshold: threshold)
    }

    /// Un rectángulo movido a `rect`, pegado a la línea más cercana de `lines` (a menos de
    /// `threshold` mm) por su borde o su centro, en cada sentido. Vale para marcos y textos.
    public static func snapping(_ rect: CGRect, lines: (x: [Double], y: [Double]), threshold: Double) -> (rect: CGRect, snap: AlbumFreeSnap) {
        let dx = Self.nearest([rect.minX, rect.midX, rect.maxX], to: lines.x, threshold: threshold)
        let dy = Self.nearest([rect.minY, rect.midY, rect.maxY], to: lines.y, threshold: threshold)
        let moved = rect.offsetBy(dx: dx?.delta ?? 0, dy: dy?.delta ?? 0)
        return (moved, AlbumFreeSnap(x: dx?.line, y: dy?.line))
    }

    /// Lo que hay que mover para que alguno de `values` caiga en la línea más cercana, si está a
    /// menos de `threshold`.
    static func nearest(_ values: [Double], to lines: [Double], threshold: Double) -> (delta: Double, line: Double)? {
        var best: (delta: Double, line: Double)?
        for value in values {
            for line in lines where abs(line - value) <= threshold {
                if best == nil || abs(line - value) < abs(best!.delta) { best = (line - value, line) }
            }
        }
        return best
    }

    // MARK: - Estirar

    /// El marco `original` estirado desde `handle` hasta `point` (mm). Con `keepAspect` conserva la
    /// proporción del marco (desde una esquina, crece en los dos sentidos y la esquina contraria no
    /// se mueve; desde un lado, el otro sentido crece por igual a cada lado). Con imán
    /// (`threshold` > 0), el borde que se mueve se pega a la línea más cercana; manteniendo la
    /// proporción, se elige el borde (de lado o de arriba/abajo) que quede más cerca de una línea y
    /// el tamaño se ajusta para que caiga justo en ella.
    public func resizingFree(_ id: UUID, from original: CGRect, handle: AlbumFreeHandle, to point: CGPoint,
                             keepAspect: Bool, spec: AlbumSpec, threshold: Double) -> (rect: CGRect, snap: AlbumFreeSnap) {
        Self.resizing(original, handle: handle, to: point, keepAspect: keepAspect,
                      lines: threshold > 0 ? freeSnapLines(excluding: id, spec: spec) : (x: [], y: []), threshold: threshold)
    }

    /// Estirar un rectángulo desde un tirador con el imán de `lines` (ver `resizingFree`). Vale
    /// para marcos y textos.
    public static func resizing(_ original: CGRect, handle: AlbumFreeHandle, to point: CGPoint, keepAspect: Bool,
                                lines: (x: [Double], y: [Double]), threshold: Double) -> (rect: CGRect, snap: AlbumFreeSnap) {
        let raw = Self.resized(original, handle: handle, to: point, keepAspect: keepAspect)
        guard threshold > 0 else { return (raw, AlbumFreeSnap()) }
        // Los bordes que se mueven, tal como han quedado.
        let edgeX: Double? = handle.dx < 0 ? raw.minX : (handle.dx > 0 ? raw.maxX : nil)
        let edgeY: Double? = handle.dy < 0 ? raw.minY : (handle.dy > 0 ? raw.maxY : nil)
        let hitX = edgeX.flatMap { Self.nearest([$0], to: lines.x, threshold: threshold) }
        let hitY = edgeY.flatMap { Self.nearest([$0], to: lines.y, threshold: threshold) }
        if !keepAspect {
            // Sin proporción, cada borde se pega por su cuenta.
            var target = point
            if let hitX, let edgeX { target.x = edgeX + hitX.delta }
            if let hitY, let edgeY { target.y = edgeY + hitY.delta }
            return (Self.resized(original, handle: handle, to: target, keepAspect: false), AlbumFreeSnap(x: hitX?.line, y: hitY?.line))
        }
        // Con proporción, solo puede mandar un borde: el que esté más cerca de su línea.
        let useX: Bool
        switch (hitX, hitY) {
        case (nil, nil): return (raw, AlbumFreeSnap())
        case (.some, nil): useX = true
        case (nil, .some): useX = false
        case (.some(let x), .some(let y)): useX = abs(x.delta) <= abs(y.delta)
        }
        var target = CGPoint(x: handle.dx < 0 ? raw.minX : raw.maxX, y: handle.dy < 0 ? raw.minY : raw.maxY)
        if useX, let hitX, let edgeX { target.x = edgeX + hitX.delta } else if let hitY, let edgeY { target.y = edgeY + hitY.delta }
        // Se recalcula forzando el sentido del imán (el otro sale de la proporción).
        let snapped = Self.resized(original, handle: handle, to: target, keepAspect: true, driveByWidth: useX)
        return (snapped, useX ? AlbumFreeSnap(x: hitX?.line) : AlbumFreeSnap(y: hitY?.line))
    }

    /// Estirar sin imán. `driveByWidth` fuerza qué sentido manda desde una esquina (si no, el que
    /// más ha crecido).
    static func resized(_ original: CGRect, handle: AlbumFreeHandle, to target: CGPoint, keepAspect: Bool,
                        driveByWidth: Bool? = nil) -> CGRect {
        let minSize = minFreeMM
        var minX = original.minX, maxX = original.maxX, minY = original.minY, maxY = original.maxY
        if handle.dx < 0 { minX = min(target.x, maxX - minSize) }
        if handle.dx > 0 { maxX = max(target.x, minX + minSize) }
        if handle.dy < 0 { minY = min(target.y, maxY - minSize) }
        if handle.dy > 0 { maxY = max(target.y, minY + minSize) }
        let rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        guard keepAspect, original.width > 0, original.height > 0 else { return rect }
        let aspect = original.width / original.height
        if handle.dx != 0 && handle.dy != 0 {
            // Esquina: la esquina contraria no se mueve.
            let byWidth = driveByWidth ?? (rect.width / original.width >= rect.height / original.height)
            let scale = byWidth ? rect.width / original.width : rect.height / original.height
            let width = original.width * scale, height = original.height * scale
            let x = handle.dx < 0 ? original.maxX - width : original.minX
            let y = handle.dy < 0 ? original.maxY - height : original.minY
            return CGRect(x: x, y: y, width: width, height: height)
        } else if handle.dx != 0 {
            // Lado izquierdo o derecho: el alto acompaña, centrado.
            let height = rect.width / aspect
            return CGRect(x: rect.minX, y: original.midY - height / 2, width: rect.width, height: height)
        } else {
            let width = rect.height * aspect
            return CGRect(x: original.midX - width / 2, y: rect.minY, width: width, height: rect.height)
        }
    }
}

extension AlbumSpread {
    /// Líneas a las que se pegan los textos: corte, sangrado, margen de seguridad, lomo, centros de
    /// página, los bordes y centros de las casillas y los de los demás textos.
    public func textSnapLines(excluding id: UUID, spec: AlbumSpec) -> (x: [Double], y: [Double]) {
        let size = spec.spreadSize
        let bleed = spec.bleedMM, safety = spec.safetyMM
        var xs = [-bleed, 0, safety, size.width / 2, size.width - safety, size.width, size.width + bleed,
                  spec.spineStart, spec.spineEnd, spec.spineStart - safety, spec.spineEnd + safety,
                  spec.pageRect(.left).midX, spec.pageRect(.right).midX]
        var ys = [-bleed, 0, safety, size.height / 2, size.height - safety, size.height, size.height + bleed]
        let rects = layout.drawRects(spec).map(\.rect) + texts.filter { $0.id != id }.map(\.rect)
        for rect in rects {
            xs += [rect.minX, rect.midX, rect.maxX]
            ys += [rect.minY, rect.midY, rect.maxY]
        }
        return (xs, ys)
    }
}
