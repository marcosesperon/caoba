import XCTest
@testable import CaobaCore

/// «Mantener las proporciones» en Collage: las plantillas de rejilla se ajustan a las proporciones
/// de copia de sus fotos (como en el álbum) y las demás no se tocan.
final class CollagePrintFitTests: XCTestCase {
    private let portrait = 2.0 / 3
    private let landscape = 1.5

    /// Proporción de una casilla (ancho / alto) en el lienzo de esa plantilla.
    private func cellAspect(_ cell: CollageCell, in template: CollageTemplate) -> Double {
        (cell.w * template.aspectRatio) / cell.h
    }

    func testGridTemplatesBecomeATreeAndTheRestDoNot() {
        let all = CollageTemplates.all
        let fittable = all.filter(CollagePrintFit.canFit)
        // Buena parte del catálogo son rejillas; ninguna de las superpuestas, redondas o giradas.
        print("Plantillas ajustables: \(fittable.count) de \(all.count)")
        XCTAssertGreaterThan(fittable.count, all.count / 4)
        XCTAssertTrue(fittable.allSatisfy { !$0.overlap && !$0.isRound && !$0.isRotated && !$0.isPolygon })
        // El árbol tiene tantas casillas como la plantilla y cada una una sola vez.
        for template in fittable.prefix(200) {
            let tree = CollagePrintFit.tree(of: template)
            XCTAssertEqual(Set(tree?.cells.compactMap(\.photo) ?? []), Set(template.cells.indices.map(String.init)), template.id)
        }
    }

    func testOnlyOnePhotoAdaptsAndTheCanvasKeepsItsRatio() throws {
        // Un tríptico apaisado con tres verticales: dos con su 2:3 y una que se adapta para llenar.
        let template = try XCTUnwrap(CollageTemplates.all.first { CollagePrintFit.canFit($0) && $0.photos == 3 && $0.aspectRatio > 1 })
        let aspects = [portrait, portrait, portrait]
        let result = try XCTUnwrap(CollagePrintFit.fitted(template, aspects: aspects, gap: 0.004))
        XCTAssertEqual(result.template.aspect, template.aspect, "el lienzo no cambia")
        if result.fills {
            let exact = result.template.cells.filter { AlbumPrintRatios.rank(of: cellAspect($0, in: template), for: portrait) != nil }
            XCTAssertGreaterThanOrEqual(exact.count, 2, "como mucho una se adapta")
        }
    }

    func testWhenItCannotFillTheGridIsCenteredWithABorder() throws {
        // Un díptico cuadrado con dos apaisadas no puede llenar sin pasarse del 30 %: queda centrado.
        let template = CollageTemplate(id: "prueba", name: "Díptico 1:1", photos: 2, aspect: [1, 1],
                                       cells: [CollageCell(x: 0, y: 0, w: 0.5, h: 1), CollageCell(x: 0.5, y: 0, w: 0.5, h: 1)])
        let result = try XCTUnwrap(CollagePrintFit.fitted(template, aspects: [landscape, landscape], gap: 0))
        XCTAssertFalse(result.fills)
        let top = result.template.cells.map(\.y).min() ?? 0
        let bottom = result.template.cells.map { $0.y + $0.h }.max() ?? 1
        XCTAssertGreaterThan(top, 0.05, "borde arriba")
        XCTAssertEqual(top, 1 - bottom, accuracy: 0.01, "centrada")
        for cell in result.template.cells {
            XCTAssertNotNil(AlbumPrintRatios.rank(of: cellAspect(cell, in: template), for: landscape), "todas con su proporción")
        }
        // Estirando, llena: aquí ninguna puede quedarse con su proporción, así que vuelve la plantilla tal cual.
        let stretched = try XCTUnwrap(CollagePrintFit.fitted(template, aspects: [landscape, landscape], gap: 0, stretch: true))
        XCTAssertTrue(stretched.fills)
        XCTAssertEqual(stretched.template, template)
        // Con una vertical y una apaisada en un 3:2 sí llena manteniendo una de las dos.
        let wide = CollageTemplate(id: "prueba2", name: "Díptico 3:2", photos: 2, aspect: [3, 2],
                                   cells: [CollageCell(x: 0, y: 0, w: 0.5, h: 1), CollageCell(x: 0.5, y: 0, w: 0.5, h: 1)])
        let mixed = try XCTUnwrap(CollagePrintFit.fitted(wide, aspects: [portrait, portrait], gap: 0))
        XCTAssertTrue(mixed.fills, "dos verticales llenan un 3:2 (cada una 3:4 o 2:3)")
    }

    func testTemplatesThatCannotFitAreLeftAlone() throws {
        let round = try XCTUnwrap(CollageTemplates.all.first { $0.isRound || $0.overlap })
        XCTAssertNil(CollagePrintFit.fitted(round, aspects: Array(repeating: portrait, count: round.photos), gap: 0.004))
    }

    func testComposePrefersTemplatesThatFillWhenKeepingRatios() throws {
        // Dos verticales: un díptico 3:2 (llena con 2:3 y 3:4), uno 1:1 (no llena: borde) y uno redondo.
        let wide = CollageTemplate(id: "ancho", name: "Díptico 3:2", photos: 2, aspect: [3, 2],
                                   cells: [CollageCell(x: 0, y: 0, w: 0.5, h: 1), CollageCell(x: 0.5, y: 0, w: 0.5, h: 1)])
        let square = CollageTemplate(id: "cuadrado", name: "Díptico 1:1", photos: 2, aspect: [1, 1],
                                     cells: [CollageCell(x: 0, y: 0, w: 1, h: 0.5), CollageCell(x: 0, y: 0.5, w: 1, h: 0.5)])
        let round = CollageTemplate(id: "redondo", name: "Redondo", photos: 2, aspect: [1, 1],
                                    cells: [CollageCell(x: 0, y: 0, w: 0.5, h: 1, shape: .circle), CollageCell(x: 0.5, y: 0, w: 0.5, h: 1, shape: .circle)])
        let profiles = [PhotoProfile(aspectRatio: portrait), PhotoProfile(aspectRatio: portrait)]
        let kept = ContentComposer.compose(profiles: profiles, templates: [square, round, wide], allowReorder: false, fitGap: 0.004)
        XCTAssertEqual(kept.rows.first?.template.id, "ancho", "con la opción, gana la que llena")
    }

    // MARK: - Tramos de carrusel

    /// Un tramo de dos diapositivas 4:5 con cuatro columnas iguales (dos en cada diapositiva).
    private var fourColumns: CollageTemplate {
        CollageTemplate(id: "cuatro", name: "Cuatro", photos: 4, aspect: [8, 5],
                        cells: (0..<4).map { CollageCell(x: Double($0) * 0.25, y: 0, w: 0.25, h: 1) }, slides: 2)
    }

    func testRespectingCutsKeepsTheAxisOnTheCut() throws {
        // Tres verticales y una apaisada: sin respetar los cortes, el eje del medio puede moverse.
        let aspects = [portrait, portrait, portrait, landscape]
        let kept = try XCTUnwrap(CollagePrintFit.fitted(fourColumns, aspects: aspects, gap: 0, stretch: true, respectCuts: true))
        // Las dos primeras casillas no pasan del corte (0,5) y las dos últimas empiezan en él.
        XCTAssertEqual(kept.template.cells[1].x + kept.template.cells[1].w, 0.5, accuracy: 0.002)
        XCTAssertEqual(kept.template.cells[2].x, 0.5, accuracy: 0.002)
        XCTAssertEqual(CollagePrintFit.pieces(of: fourColumns, slides: 2).count, 2)
    }

    func testACellThatCrossesTheCutByDesignStaysInOnePiece() {
        // Una casilla ancha en medio cruza el corte: no hay corte libre, el tramo es un solo trozo.
        let crossing = CollageTemplate(id: "cruza", name: "Cruza", photos: 3, aspect: [8, 5],
                                       cells: [CollageCell(x: 0, y: 0, w: 0.25, h: 1), CollageCell(x: 0.25, y: 0, w: 0.5, h: 1),
                                               CollageCell(x: 0.75, y: 0, w: 0.25, h: 1)], slides: 2)
        XCTAssertEqual(CollagePrintFit.pieces(of: crossing, slides: 2).count, 1)
        let result = CollagePrintFit.fitted(crossing, aspects: [portrait, landscape, portrait], gap: 0, respectCuts: true)
        let plain = CollagePrintFit.fitted(crossing, aspects: [portrait, landscape, portrait], gap: 0)
        XCTAssertEqual(result, plain, "sin cortes libres, como sin respetarlos")
    }

    func testCarouselCardsOverABackgroundAreLeftAlone() throws {
        // Los tramos con tarjetas encima de un fondo (superpuestas) no son de rejilla.
        let cards = try XCTUnwrap(CarouselTemplates.all.first { t in t.cells.contains { $0.framed == true } })
        XCTAssertFalse(CollagePrintFit.canFitSomehow(cards))
        XCTAssertNil(CollagePrintFit.fitted(cards, aspects: Array(repeating: portrait, count: cards.photos), gap: 0, respectCuts: true))
    }
}
