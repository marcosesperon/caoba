import Foundation

/// La revisión antes de exportar: todo lo que conviene mirar antes de mandar el álbum al
/// laboratorio, en una lista ordenada de más grave a menos. Ningún aviso impide exportar.
public enum AlbumReview {
    /// Qué pasa.
    public enum Kind: Sendable, Equatable {
        /// El fichero de la foto no está: saldría en blanco.
        case missing
        /// La foto se amplía demasiado (ppp efectivos y cuánto).
        case resolution(ppi: Double, level: AlbumExport.Level)
        /// Una cara en el corte o en el lomo.
        case face(AlbumExport.FaceRisk)
        /// Un texto fuera del margen de seguridad (la guillotina puede cortarlo) o en la franja del lomo.
        case textOutside
        /// Un pliego sin nada, o una de sus páginas.
        case blankSpread
        case blankPage(AlbumPageSide)
        /// Casillas sin foto en un pliego (cuántas).
        case emptyCells(Int)
        /// Fotos del álbum que no están en ningún pliego.
        case unplaced(Int)
        /// El álbum tiene un número de pliegos fijado y no coincide.
        case spreadCount(expected: Int, actual: Int)

        /// Orden: de más grave a menos.
        var severity: Int {
            switch self {
            case .missing: return 0
            case .resolution(_, let level): return level == .veryLow ? 1 : 2
            case .face, .textOutside: return 3
            case .blankSpread, .blankPage: return 4
            case .emptyCells: return 5
            case .unplaced: return 6
            case .spreadCount: return 7
            }
        }
    }

    /// Un aviso: qué pasa y dónde (el pliego, o `AlbumExport.coverIndex`; la foto y su casilla).
    public struct Item: Sendable, Equatable {
        public var kind: Kind
        public var spread: Int?
        public var photo: String?
        public var cell: UUID?
    }

    /// Los avisos de esos pliegos (todos si es `nil`; entonces también las fotos sin colocar y el
    /// número de pliegos). `missing` son las fotos cuyo fichero no está y `pixels`, el tamaño real
    /// de cada foto.
    public static func items(in document: AlbumDocument, missing: Set<String>, pixels: [String: PixelSize],
                             spreads: [Int]? = nil) -> [Item] {
        let pieces = spreads ?? AlbumExport.pieces(of: document)
        var result: [Item] = []
        // La casilla de una foto en su pieza, para llevar a ella.
        func cell(of photo: String, in index: Int) -> UUID? {
            AlbumExport.piece(index, of: document)?.spread.layout.cells.first { $0.photo == photo }?.id
        }
        for index in pieces {
            guard let piece = AlbumExport.piece(index, of: document) else { continue }
            let layout = piece.spread.layout
            for item in layout.cells {
                if let photo = item.photo, missing.contains(photo) {
                    result.append(Item(kind: .missing, spread: index, photo: photo, cell: item.id))
                }
            }
            // Textos fuera del margen de seguridad o en el lomo (`photo` lleva el texto, para verlo).
            let safe = piece.spec.spreadSafeZone
            let spine = piece.spec.spineStrip
            for text in piece.spread.texts where !safe.contains(text.rect) || (spine.width > 0 && text.rect.intersects(spine) && index != AlbumExport.coverIndex) {
                result.append(Item(kind: .textOutside, spread: index, photo: text.text))
            }
            // La portada no tiene pliegos en blanco ni casillas que rellenar del álbum.
            guard index != AlbumExport.coverIndex else { continue }
            let empty = layout.cells.filter { $0.photo == nil }
            if layout.cells.isEmpty {
                result.append(Item(kind: .blankSpread, spread: index))
            } else if case .pages(let left, let right) = layout {
                // En un pliego de una página, la pegada a la tapa va en blanco a propósito.
                let glued = document.singleSide(ofSpread: index).map { $0 == .left ? AlbumPageSide.right : .left }
                if (left?.cells.isEmpty ?? true) && glued != .left { result.append(Item(kind: .blankPage(.left), spread: index)) }
                if (right?.cells.isEmpty ?? true) && glued != .right { result.append(Item(kind: .blankPage(.right), spread: index)) }
            }
            if !empty.isEmpty {
                result.append(Item(kind: .emptyCells(empty.count), spread: index, cell: empty.first?.id))
            }
        }
        for issue in AlbumExport.issues(in: document, pixels: pixels, spreads: pieces) {
            result.append(Item(kind: .resolution(ppi: issue.ppi, level: issue.level), spread: issue.spread,
                               photo: issue.photo, cell: cell(of: issue.photo, in: issue.spread)))
        }
        for issue in AlbumExport.faceIssues(in: document, spreads: pieces) {
            result.append(Item(kind: .face(issue.risk), spread: issue.spread, photo: issue.photo,
                               cell: cell(of: issue.photo, in: issue.spread)))
        }
        // Lo que es del álbum entero, solo al revisarlo entero.
        if spreads == nil {
            let unplaced = document.unplacedPhotos.count
            if unplaced > 0 { result.append(Item(kind: .unplaced(unplaced))) }
            if let expected = document.spec.spreads, expected != document.spreads.count {
                result.append(Item(kind: .spreadCount(expected: expected, actual: document.spreads.count)))
            }
        }
        // De más grave a menos; dentro de cada tipo, por pliego (la portada, delante).
        return result.enumerated().sorted { a, b in
            if a.element.kind.severity != b.element.kind.severity { return a.element.kind.severity < b.element.kind.severity }
            let sa = a.element.spread ?? Int.max, sb = b.element.spread ?? Int.max
            return sa != sb ? sa < sb : a.offset < b.offset
        }.map(\.element)
    }
}
