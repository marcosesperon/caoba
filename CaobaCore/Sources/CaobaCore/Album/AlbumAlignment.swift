import Foundation
import CoreGraphics

// Cortes casi alineados: dos separaciones entre casillas (de columnas vecinas, o de una página a la
// otra) que quedan a unos milímetros parecen un error. Lo que genera CAOBA (reparto, otras
// composiciones, plantillas…) las alinea; si no se puede sin estropear una foto, las separa.

extension AlbumSpec {
    /// Por defecto, un 4 % del alto de la página.
    public static let defaultAlignShare = 0.04

    /// A menos de esto (mm), dos cortes se alinean: la medida del álbum o, si no se ha puesto, el
    /// 4 % del alto de la página (12 mm en un 30 × 30).
    public var alignToleranceMM: Double {
        alignMM ?? pageHeightMM * Self.defaultAlignShare
    }
}

extension AlbumSpreadLayout {
    /// Lo que se acepta como «ya alineados» (mm): por debajo, no se toca.
    static let alignedMM = 0.3

    /// La composición con los cortes casi alineados (a menos de `tolerance`) puestos a la misma
    /// altura, o en la misma vertical. Solo se mueven las guías de `movable` (todas si es `nil`) y
    /// nunca la línea entre las partes de un ⅓-⅔ (`division`). Si una guía no puede llegar (alguna
    /// casilla bajaría del mínimo) o una foto quedaría en una casilla de la orientación contraria
    /// (`info`), se separa hasta `tolerance` para que se vea que no van alineados.
    public func aligningCuts(_ spec: AlbumSpec, tolerance: Double, info: [String: AlbumPhotoInfo] = [:],
                             movable: Set<AlbumBlockPlace>? = nil, division: AlbumSpreadDivision? = nil) -> AlbumSpreadLayout {
        guard tolerance > Self.alignedMM, !isFree else { return self }
        var layout = self
        // Parejas que no se han podido arreglar (para no volver a ellas).
        var done = Set<String>()
        for _ in 0..<16 {
            let guides = layout.guides(spec, division: division).filter { if case .split = $0.kind { return true }; return false }
            guard let pair = Self.nearlyAligned(guides, tolerance: tolerance, movable: movable, skipping: done) else { break }
            let key = "\(pair.a.kind)|\(pair.b.kind)"
            done.insert(key)
            let canA = Self.canMove(pair.a, movable), canB = Self.canMove(pair.b, movable)
            // Las dos se mueven a la mitad; si solo puede una, a donde está la otra.
            let target = canA && canB ? (pair.a.position + pair.b.position) / 2 : (canA ? pair.b.position : pair.a.position)
            if let aligned = layout.moving([canA ? pair.a : nil, canB ? pair.b : nil].compactMap { $0 }, to: target, spec: spec, division: division),
               !aligned.flipsAnyPhoto(from: layout, spec: spec, info: info) {
                layout = aligned
                continue
            }
            // No se puede: la que se mueve se aleja hasta `tolerance` de la otra.
            let mover = canA ? pair.a : pair.b, other = canA ? pair.b : pair.a
            let away = mover.position >= other.position ? other.position + tolerance : other.position - tolerance
            if let apart = layout.moving([mover], to: away, spec: spec, division: division),
               !apart.flipsAnyPhoto(from: layout, spec: spec, info: info) {
                layout = apart
            }
        }
        return layout
    }

    /// La primera pareja de cortes del mismo sentido, uno al lado del otro (no en la misma fila o
    /// columna) y a menos de `tolerance` sin estar ya alineados.
    static func nearlyAligned(_ guides: [AlbumGuide], tolerance: Double, movable: Set<AlbumBlockPlace>?,
                              skipping done: Set<String>) -> (a: AlbumGuide, b: AlbumGuide)? {
        for (i, a) in guides.enumerated() {
            for b in guides[(i + 1)...] where a.axis == b.axis {
                let distance = abs(a.position - b.position)
                guard distance > alignedMM, distance < tolerance else { continue }
                // Uno al lado del otro: sus tramos no se pisan.
                guard a.span.upperBound <= b.span.lowerBound + 0.5 || b.span.upperBound <= a.span.lowerBound + 0.5 else { continue }
                guard canMove(a, movable) || canMove(b, movable), !done.contains("\(a.kind)|\(b.kind)") else { continue }
                return (a, b)
            }
        }
        return nil
    }

    static func canMove(_ guide: AlbumGuide, _ movable: Set<AlbumBlockPlace>?) -> Bool {
        guard let movable else { return true }
        if case .split(let place, _, _) = guide.kind { return movable.contains(place) }
        return false
    }

    /// Mueve estas guías (buscándolas de nuevo tras cada movimiento, porque mover una cambia las de
    /// dentro) a `target`. `nil` si alguna no puede llegar (su tope no lo deja).
    func moving(_ guides: [AlbumGuide], to target: Double, spec: AlbumSpec, division: AlbumSpreadDivision?) -> AlbumSpreadLayout? {
        var layout = self
        for guide in guides {
            guard let current = layout.guides(spec, division: division).first(where: { $0.kind == guide.kind }),
                  current.range.contains(target) else { return nil }
            layout = layout.moving(current, to: target, spec: spec).layout
        }
        return layout
    }

    /// Alguna foto ha pasado a una casilla de la orientación contraria (vertical en apaisada o al revés).
    func flipsAnyPhoto(from before: AlbumSpreadLayout, spec: AlbumSpec, info: [String: AlbumPhotoInfo]) -> Bool {
        guard !info.isEmpty else { return false }
        let old = Dictionary(before.cellRects(spec).map { ($0.cell.id, $0.rect) }, uniquingKeysWith: { a, _ in a })
        return cellRects(spec).contains { entry in
            guard let photo = entry.cell.photo, let aspect = info[photo]?.aspect else { return false }
            let flipped = { (rect: CGRect) -> Bool in
                let cell = rect.width / max(rect.height, 0.0001)
                return AlbumAutoLayout.isVertical(aspect) && AlbumAutoLayout.isHorizontal(cell)
                    || AlbumAutoLayout.isHorizontal(aspect) && AlbumAutoLayout.isVertical(cell)
            }
            // Solo cuenta si antes no lo estaba.
            return flipped(entry.rect) && !(old[entry.cell.id].map(flipped) ?? false)
        }
    }
}
