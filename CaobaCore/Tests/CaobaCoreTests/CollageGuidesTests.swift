import XCTest
@testable import CaobaCore

/// Guías del collage: salen de las rejillas de cortes rectos, se mueven dentro de sus límites y
/// lo movido se guarda con el collage.
final class CollageGuidesTests: XCTestCase {
    /// Dos columnas: la izquierda entera y la derecha partida en dos filas.
    private let template = CollageTemplate(id: "prueba", name: "prueba", photos: 3, aspect: [1, 1], cells: [
        CollageCell(x: 0, y: 0, w: 0.5, h: 1),
        CollageCell(x: 0.5, y: 0, w: 0.5, h: 0.5),
        CollageCell(x: 0.5, y: 0.5, w: 0.5, h: 0.5),
    ])

    func testGuidesOfAGrid() throws {
        let guides = CollageGuides.guides(of: template)
        XCTAssertEqual(guides.count, 2)
        let vertical = try XCTUnwrap(guides.first { $0.axis == .columns })
        XCTAssertEqual(vertical.position, 0.5, accuracy: 0.0001)
        XCTAssertEqual(vertical.span.lowerBound, 0, accuracy: 0.0001)
        XCTAssertEqual(vertical.span.upperBound, 1, accuracy: 0.0001)
        // No se puede dejar ninguna casilla por debajo del mínimo.
        XCTAssertEqual(vertical.range.lowerBound, CollageGuides.minimumCell, accuracy: 0.0001)
        XCTAssertEqual(vertical.range.upperBound, 1 - CollageGuides.minimumCell, accuracy: 0.0001)
        let horizontal = try XCTUnwrap(guides.first { $0.axis == .rows })
        // La horizontal solo cruza la columna de la derecha.
        XCTAssertEqual(horizontal.span.lowerBound, 0.5, accuracy: 0.0001)
    }

    func testMovingAGuideResizesBothSides() throws {
        let vertical = try XCTUnwrap(CollageGuides.guides(of: template).first { $0.axis == .columns })
        let moved = try XCTUnwrap(CollageGuides.moving(vertical, to: 0.7, in: template))
        XCTAssertEqual(moved.cells[0].w, 0.7, accuracy: 0.0001)
        XCTAssertEqual(moved.cells[1].x, 0.7, accuracy: 0.0001)
        XCTAssertEqual(moved.cells[1].w, 0.3, accuracy: 0.0001)
        // Las dos filas de la derecha siguen partidas por la mitad.
        XCTAssertEqual(moved.cells[2].y, 0.5, accuracy: 0.0001)
        // Más allá del límite, se queda en el límite.
        let far = try XCTUnwrap(CollageGuides.moving(vertical, to: 0.99, in: template))
        XCTAssertEqual(far.cells[1].w, CollageGuides.minimumCell, accuracy: 0.0001)
    }

    func testNoGuidesWhenItIsNotAGrid() {
        let round = CollageTemplate(id: "r", name: "r", photos: 1, aspect: [1, 1], cells: [CollageCell(x: 0, y: 0, w: 1, h: 1, shape: .circle)])
        XCTAssertTrue(CollageGuides.guides(of: round).isEmpty)
    }

    func testAdjustedCellsAreSavedAndSkipTheAutomaticFit() throws {
        let base = try XCTUnwrap(CollageTemplates.all.first { $0.photos == 2 && CollagePrintFit.canFit($0) })
        let guide = try XCTUnwrap(CollageGuides.guides(of: base).first)
        let moved = try XCTUnwrap(CollageGuides.moving(guide, to: guide.range.lowerBound, in: base))
        var doc = CollageDocument()
        doc.insertCollage(base, at: 0)
        doc.collages[0].photos = ["a", "b"]
        doc.collages[0].adjustedCells = moved.cells
        XCTAssertEqual(doc.collages[0].template?.cells, moved.cells)
        // Con «Mantener las proporciones», las casillas no se recolocan solas.
        let rows = doc.rows(url: { URL(fileURLWithPath: "/tmp/\($0)") }, aspect: { _ in 0.5 })
        XCTAssertEqual(rows.first?.template.cells, moved.cells)
        // Se guarda y se lee.
        let data = try JSONEncoder().encode(doc)
        XCTAssertEqual(try JSONDecoder().decode(CollageDocument.self, from: data).collages[0].adjustedCells, moved.cells)
        // Cambiar de plantilla lo quita.
        doc.changeTemplate(at: 0, to: try XCTUnwrap(CollageTemplates.all.first { $0.photos == 2 && $0.id != base.id }))
        XCTAssertNil(doc.collages[0].adjustedCells)
    }

    func testGuidesWhenTheGridIsCenteredWithABorder() throws {
        // Como deja «Mantener las proporciones» un tramo que no llena: las fotos en el centro.
        let centered = CollageTemplate(id: "c", name: "c", photos: 2, aspect: [2, 1], cells: [
            CollageCell(x: 0.25, y: 0, w: 0.25, h: 1),
            CollageCell(x: 0.5, y: 0, w: 0.25, h: 1),
        ])
        let guide = try XCTUnwrap(CollageGuides.guides(of: centered).first)
        XCTAssertEqual(guide.position, 0.5, accuracy: 0.0001)
        let moved = try XCTUnwrap(CollageGuides.moving(guide, to: 0.6, in: centered))
        // El borde se queda como estaba; solo cambian las dos casillas.
        XCTAssertEqual(moved.cells[0].x, 0.25, accuracy: 0.0001)
        XCTAssertEqual(moved.cells[0].w, 0.35, accuracy: 0.0001)
        XCTAssertEqual(moved.cells[1].x + moved.cells[1].w, 0.75, accuracy: 0.0001)
    }
}
