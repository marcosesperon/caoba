import XCTest
import CoreGraphics
@testable import CaobaCore

final class AlbumTests: XCTestCase {
    private let spec = AlbumSpec(pageWidthMM: 300, pageHeightMM: 300, bleedMM: 3, safetyMM: 10, spineMM: 10)
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Foto de prueba: proporción, segundos desde el principio y caras (alto de cada una, 0-1).
    private func photo(_ name: String, _ aspect: Double, at seconds: Double, faces: [Double] = [], faceX: Double = 0.5) -> AlbumAutoLayout.Photo {
        let boxes = faces.enumerated().map { i, h in
            CGRect(x: min(0.95 - h, faceX - h / 2 + Double(i) * 0.001), y: 0.3, width: h * 0.8, height: h)
        }
        let focus = boxes.isEmpty ? CGPoint(x: 0.5, y: 0.5) : CGPoint(x: faceX, y: 0.3 + (faces.max() ?? 0) / 2)
        return .init(name: name, info: AlbumPhotoInfo(aspect: aspect, captureDate: start.addingTimeInterval(seconds), faces: boxes, focus: focus))
    }

    // MARK: - Medidas

    func testExportPixelSizeIncludesBleed() {
        // (600 + 2·3) mm y (300 + 2·3) mm a 300 ppp.
        XCTAssertEqual(spec.exportPixelSize, PixelSize(width: 7157, height: 3614))
        var hi = spec
        hi.ppi = 600
        XCTAssertEqual(hi.exportPixelSize.width, 14315)
    }

    func testContentAreasRespectSafetyAndSpine() {
        XCTAssertEqual(spec.pageContent(.left), CGRect(x: 10, y: 10, width: 280, height: 280))
        XCTAssertEqual(spec.pageContent(.right), CGRect(x: 310, y: 10, width: 280, height: 280))
        XCTAssertEqual(spec.spreadContent, CGRect(x: 10, y: 10, width: 580, height: 280))
        XCTAssertEqual(spec.spineStrip, CGRect(x: 290, y: 0, width: 20, height: 300))
        XCTAssertTrue(spec.isValid)
        XCTAssertFalse(AlbumSpec(pageWidthMM: 30, pageHeightMM: 300).isValid)
    }

    // MARK: - Árbol de cortes

    func testCellRectsSplitWithGap() {
        let a = AlbumCell(photo: "a.jpg"), b = AlbumCell(photo: "b.jpg"), c = AlbumCell(photo: "c.jpg")
        let node = AlbumNode.split(axis: .columns, fractions: [2, 1], children: [
            .cell(a),
            .split(axis: .rows, fractions: [1, 1], children: [.cell(b), .cell(c)]),
        ])
        let rects = node.cellRects(in: CGRect(x: 0, y: 0, width: 304, height: 104), gap: 4)
        XCTAssertEqual(rects.map(\.cell.photo), ["a.jpg", "b.jpg", "c.jpg"])
        XCTAssertEqual(rects[0].rect, CGRect(x: 0, y: 0, width: 200, height: 104))
        XCTAssertEqual(rects[1].rect, CGRect(x: 204, y: 0, width: 100, height: 50))
        XCTAssertEqual(rects[2].rect, CGRect(x: 204, y: 54, width: 100, height: 50))
    }

    func testCompositionsKeepOrder() {
        XCTAssertEqual(AlbumAutoLayout.compositions(3), [[1, 1, 1], [1, 2], [2, 1], [3]])
        XCTAssertEqual(AlbumAutoLayout.compositions(5).count, 16)
    }

    func testVisibleRegionStaysInsidePhoto() {
        let r = AlbumAutoLayout.visibleRegion(photoAspect: 1.5, cellAspect: 1, focus: CGPoint(x: 0.95, y: 0.5))
        XCTAssertEqual(r.width, 1 / 1.5, accuracy: 0.0001)
        XCTAssertEqual(r.maxX, 1, accuracy: 0.0001)
        XCTAssertEqual(r.height, 1)
    }

    // MARK: - Reparto automático

    func testKeepsEveryPhotoInOrder() {
        let photos = (0..<23).map { photo("p\($0).jpg", $0 % 3 == 0 ? 2 / 3 : 1.5, at: Double($0) * 40) }
        let spreads = AlbumAutoLayout.distribute(photos, spec: spec)
        XCTAssertEqual(spreads.flatMap(\.photos), photos.map(\.name))
        XCTAssertTrue(spreads.allSatisfy { !$0.photos.isEmpty })
    }

    func testCountDependsOnPhotosNotOnAFixedNumber() {
        // Mismas 12 fotos: retratos de cerca aguantan casillas pequeñas; grupos grandes no.
        let close = (0..<12).map { photo("c\($0).jpg", 2 / 3, at: Double($0) * 300, faces: [0.25]) }
        let groups = (0..<12).map { photo("g\($0).jpg", 1.5, at: Double($0) * 300, faces: Array(repeating: 0.035, count: 12)) }
        let closeSpreads = AlbumAutoLayout.distribute(close, spec: spec).count
        let groupSpreads = AlbumAutoLayout.distribute(groups, spec: spec).count
        XCTAssertGreaterThan(groupSpreads, closeSpreads)
    }

    func testPanoramaGetsTheWholeSpread() {
        let photos = [photo("a.jpg", 1.5, at: 0), photo("b.jpg", 1.5, at: 30),
                      photo("pano.jpg", 3.2, at: 600),
                      photo("c.jpg", 1.5, at: 1200), photo("d.jpg", 2 / 3, at: 1230)]
        let spreads = AlbumAutoLayout.distribute(photos, spec: spec)
        // La panorámica cruza el lomo a todo lo ancho (sola o con otras fotos encima o debajo).
        let pano = spreads.first { $0.photos.contains("pano.jpg") }
        if case .full = pano?.layout {} else { XCTFail("La panorámica debería cruzar el lomo") }
        let rect = pano?.layout.cellRects(spec).first { $0.cell.photo == "pano.jpg" }?.rect
        XCTAssertGreaterThan(rect?.width ?? 0, spec.spreadContent.width * 0.85)
    }

    func testBigGroupGetsRoomOfItsOwn() {
        var photos = (0..<4).map { photo("p\($0).jpg", 2 / 3, at: Double($0) * 20, faces: [0.2]) }
        photos.append(photo("grupo.jpg", 1.5, at: 2000, faces: Array(repeating: 0.03, count: 14), faceX: 0.25))
        photos += (5..<9).map { photo("p\($0).jpg", 2 / 3, at: 4000 + Double($0) * 20, faces: [0.2]) }
        let spreads = AlbumAutoLayout.distribute(photos, spec: spec)
        let group = spreads.first { $0.photos.contains("grupo.jpg") }
        XCTAssertEqual(group?.photos, ["grupo.jpg"])
    }

    func testFaceOnTheSpineAvoidsFullSpread() {
        // Una apaisada con la cara justo en el centro no cruza el lomo.
        let spread = AlbumAutoLayout.bestSpread([photo("a.jpg", 1.9, at: 0, faces: [0.2], faceX: 0.5)], spec: spec).spread
        if case .full = spread.layout { XCTFail("La cara caería en el lomo") }
        // Con las caras a un lado, sí.
        let side = AlbumAutoLayout.bestSpread([photo("b.jpg", 1.9, at: 0, faces: [0.2], faceX: 0.2)], spec: spec).spread
        if case .full = side.layout {} else { XCTFail("Debería ir a pliego completo") }
    }

    func testFixedSpreadCountIsExact() {
        let photos = (0..<20).map { photo("p\($0).jpg", 1.5, at: Double($0) * 60) }
        let spreads = AlbumAutoLayout.distribute(photos, spec: spec, spreadCount: 7)
        XCTAssertEqual(spreads.count, 7)
        XCTAssertEqual(spreads.flatMap(\.photos), photos.map(\.name))
    }

    func testCutsAtSceneChanges() {
        // Dos ráfagas de 4 separadas una hora: con 2 pliegos, el corte va entre ellas.
        let photos = (0..<4).map { photo("a\($0).jpg", 1.5, at: Double($0) * 5) }
            + (0..<4).map { photo("b\($0).jpg", 1.5, at: 3600 + Double($0) * 5) }
        let spreads = AlbumAutoLayout.distribute(photos, spec: spec, spreadCount: 2)
        XCTAssertEqual(spreads.map(\.photos.count), [4, 4])
        XCTAssertEqual(spreads[0].reason, .sameMoment(seconds: 15))
    }

    func testPortraitsGoInPortraitCells() {
        let photos = [photo("v1.jpg", 2 / 3, at: 0), photo("v2.jpg", 2 / 3, at: 10)]
        let spread = AlbumAutoLayout.bestSpread(photos, spec: spec).spread
        for entry in spread.layout.cellRects(spec) {
            XCTAssertLessThan(entry.rect.width / entry.rect.height, 1, "Una vertical en casilla apaisada")
        }
    }

    func testRedistributeRespectsManualCountAndKeepsEarlierSpreads() {
        let names = (0..<12).map { "p\($0).jpg" }
        var doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: names)
        for (i, name) in names.enumerated() { doc.info[name] = AlbumPhotoInfo(aspect: 1.5, captureDate: start.addingTimeInterval(Double(i) * 60), faces: []) }
        doc.spreads = AlbumAutoLayout.redistribute(doc)
        let first = doc.spreads[0]
        // El segundo pliego pasa a llevar 5 fotos; el primero no se toca.
        doc.spreads[1].manualCount = 5
        let after = AlbumAutoLayout.redistribute(doc, from: 1)
        XCTAssertEqual(after[0], first)
        XCTAssertEqual(after[1].photos.count, 5)
        XCTAssertEqual(after[1].reason, .manualCount)
        XCTAssertEqual(after.flatMap(\.photos), names)
    }

    func testFixedCountWithFewPhotosLeavesBlankSpreads() {
        var s = spec
        s.spreads = 5
        var doc = AlbumDocument(typeName: "Prueba", spec: s, photos: ["a.jpg", "b.jpg"])
        doc.info = ["a.jpg": AlbumPhotoInfo(aspect: 1.5, captureDate: start, faces: []),
                    "b.jpg": AlbumPhotoInfo(aspect: 1.5, captureDate: start, faces: [])]
        let spreads = AlbumAutoLayout.redistribute(doc)
        XCTAssertEqual(spreads.count, 5)
        XCTAssertEqual(spreads.flatMap(\.photos), ["a.jpg", "b.jpg"])
    }

    // MARK: - Guardado

    func testDocumentRoundTrip() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("caoba-album-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = AlbumLibrary(folder: folder)
        let photos = (0..<6).map { photo("p\($0).jpg", 1.5, at: Double($0) * 60, faces: [0.1]) }
        var doc = AlbumDocument(typeName: "30x30", spec: spec, photos: photos.map(\.name))
        for p in photos { doc.info[p.name] = p.info }
        doc.spreads = AlbumAutoLayout.redistribute(doc)
        try doc.save(to: library.file(of: "Boda"))
        XCTAssertEqual(try AlbumDocument.load(from: library.file(of: "Boda")), doc)
        XCTAssertEqual(library.albumNames(), ["Boda"])
        XCTAssertEqual(library.uniqueName("boda"), "boda 2")
        try library.rename("Boda", to: "Boda novios")
        XCTAssertEqual(library.albumNames(), ["Boda novios"])
        XCTAssertNoThrow(try AlbumDocument.load(from: library.file(of: "Boda novios")))
        // Solo mayúsculas: también en discos que no las distinguen.
        try library.rename("Boda novios", to: "Boda Novios")
        XCTAssertEqual(library.albumNames(), ["Boda Novios"])
        XCTAssertNoThrow(try AlbumDocument.load(from: library.file(of: "Boda Novios")))
    }

    func testOldSpecDecodesWithDefaults() throws {
        let spec = try JSONDecoder().decode(AlbumSpec.self, from: Data(#"{"pageWidthMM": 250}"#.utf8))
        XCTAssertEqual(spec.pageWidthMM, 250)
        XCTAssertEqual(spec.ppi, 300)
        XCTAssertNil(spec.spreads)
    }

    // MARK: - Fase 2: plantillas

    func testCollageTemplatesBecomeGuillotineTrees() {
        XCTAssertEqual(AlbumTemplates.all.count, 666)
        for entry in AlbumTemplates.all {
            XCTAssertEqual(entry.node.cells.count, entry.photos, entry.id)
        }
        let three = AlbumTemplates.templates(photos: 3)
        XCTAssertFalse(three.isEmpty)
        let node = three[0].node(with: ["a.jpg", "b.jpg", "c.jpg"])
        XCTAssertEqual(node.cells.compactMap(\.photo), ["a.jpg", "b.jpg", "c.jpg"])
    }

    // MARK: - Fase 2: guías

    private func twoColumnsPage() -> AlbumSpreadLayout {
        let node = AlbumNode.split(axis: .columns, fractions: [1, 1], children: [.cell(AlbumCell(photo: "a.jpg")), .cell(AlbumCell(photo: "b.jpg"))])
        return .pages(left: AlbumBlock(node: node), right: AlbumBlock(node: .cell(AlbumCell(photo: "c.jpg"))))
    }

    func testMovingAGuideResizesOnlyItsNeighbours() throws {
        let layout = twoColumnsPage()
        let guide = try XCTUnwrap(layout.guides(spec).first { if case .split(.left, [], 0) = $0.kind { return true }; return false })
        XCTAssertEqual(guide.position, 150, accuracy: 0.001)
        // Entre 10 + 15 + 2 y 290 - 15 - 2.
        XCTAssertEqual(guide.range.lowerBound, 27, accuracy: 0.001)
        XCTAssertEqual(guide.range.upperBound, 273, accuracy: 0.001)
        let move = layout.moving(guide, to: 100, spec: spec)
        let rects = move.layout.cellRects(spec)
        XCTAssertEqual(rects[0].rect.width, 88, accuracy: 0.001)
        XCTAssertEqual(rects[1].rect.minX, 102, accuracy: 0.001)
        XCTAssertEqual(rects[1].rect.maxX, 290, accuracy: 0.001)
        XCTAssertEqual(move.before, 88, accuracy: 0.001)
        XCTAssertEqual(move.after, 188, accuracy: 0.001)
        // Nunca por debajo del mínimo.
        let squeezed = layout.moving(guide, to: 0, spec: spec)
        XCTAssertEqual(squeezed.layout.cellRects(spec)[0].rect.width, AlbumSpreadLayout.minCellMM, accuracy: 0.001)
    }

    func testDraggingTheSpineJoinsBothPages() throws {
        let layout = twoColumnsPage()
        let spine = try XCTUnwrap(layout.guides(spec).first { $0.kind == .spine })
        let move = layout.moving(spine, to: 400, spec: spec)
        guard case .full = move.layout else { return XCTFail("Debería ser una sola composición") }
        let rects = move.layout.cellRects(spec)
        XCTAssertEqual(rects.map(\.cell.photo), ["a.jpg", "b.jpg", "c.jpg"])
        // La segunda foto ya cruza el lomo.
        XCTAssertGreaterThan(rects[1].rect.maxX, 300)
        XCTAssertEqual(rects[2].rect.minX, 402, accuracy: 0.001)
    }

    func testGuidesSnapToTheSpineAndPageCentres() throws {
        let layout = twoColumnsPage()
        let guide = try XCTUnwrap(layout.guides(spec).first { if case .split = $0.kind { return true }; return false })
        XCTAssertEqual(layout.snapped(148.5, for: guide, spec: spec).position, 150)
        XCTAssertTrue(layout.snapped(148.5, for: guide, spec: spec).snapped)
        XCTAssertFalse(layout.snapped(120, for: guide, spec: spec).snapped)
    }

    func testEqualizeAndFitToPhotos() throws {
        let a = AlbumCell(photo: "a.jpg"), b = AlbumCell(photo: "b.jpg")
        let layout = AlbumSpreadLayout.pages(left: AlbumBlock(node: .split(axis: .columns, fractions: [3, 1], children: [.cell(a), .cell(b)])), right: nil)
        let equal = layout.equalizing(around: b.id, spec: spec).cellRects(spec)
        XCTAssertEqual(equal[0].rect.width, equal[1].rect.width, accuracy: 0.001)
        // Una vertical y una apaisada: el ancho va como la proporción.
        let fitted = layout.fittedToPhotos({ $0 == "a.jpg" ? 2.0 / 3 : 1.5 }, spec: spec).cellRects(spec)
        XCTAssertEqual(fitted[0].rect.width / fitted[1].rect.width, (2.0 / 3) / 1.5, accuracy: 0.01)
    }

    func testZoomShrinksTheVisibleRegion() {
        let r = AlbumAutoLayout.visibleRegion(photoAspect: 1, cellAspect: 1, focus: CGPoint(x: 0.5, y: 0.5), zoom: 2)
        XCTAssertEqual(r, CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
    }

    // MARK: - Fase 2: candados y alternativas

    private func document(_ count: Int, gap: Double = 60) -> AlbumDocument {
        let names = (0..<count).map { "p\($0).jpg" }
        var doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: names)
        for (i, name) in names.enumerated() {
            doc.info[name] = AlbumPhotoInfo(aspect: i % 3 == 0 ? 2.0 / 3 : 1.5, captureDate: start.addingTimeInterval(Double(i) * gap), faces: [])
        }
        doc.spreads = AlbumAutoLayout.redistribute(doc)
        return doc
    }

    func testLockedSpreadSurvivesTheCascade() {
        var doc = document(20)
        XCTAssertGreaterThan(doc.spreads.count, 3)
        doc.spreads[2].locked = true
        let locked = doc.spreads[2]
        // Se cambia el número de fotos del primero: todo corre, salvo el pliego con candado.
        doc.spreads[0].manualCount = 1
        let after = AlbumAutoLayout.redistribute(doc, from: 0)
        XCTAssertTrue(after.contains(locked))
        XCTAssertEqual(after.flatMap(\.photos).sorted(), doc.photos.sorted())
        XCTAssertEqual(after[0].photos.count, 1)
    }

    func testLockedPhotoKeepsItsCellWhenItsSpreadIsRebuilt() throws {
        var doc = document(20)
        let spread = doc.spreads[2]
        let target = try XCTUnwrap(spread.layout.cells.last)
        let oldRect = try XCTUnwrap(spread.layout.cellRects(spec).first { $0.cell.id == target.id }?.rect)
        doc.spreads[2].layout = spread.layout.updatingCell(target.id) { $0.locked = true; $0.zoom = 1.5 }
        // Un pliego antes cambia de número: las fotos corren, pero la fijada sigue en su pliego y casilla.
        doc.spreads[1].manualCount = doc.spreads[1].photos.count + 1
        let after = AlbumAutoLayout.redistribute(doc, from: 1)
        let holder = try XCTUnwrap(after.first { $0.photos.contains(target.photo!) })
        XCTAssertEqual(holder.id, spread.id)
        let entry = try XCTUnwrap(holder.layout.cellRects(spec).first { $0.cell.photo == target.photo })
        XCTAssertTrue(entry.cell.locked)
        XCTAssertEqual(entry.cell.zoom, 1.5)
        XCTAssertEqual(entry.rect.minX, oldRect.minX, accuracy: 30)
        XCTAssertEqual(after.flatMap(\.photos).sorted(), doc.photos.sorted())
    }

    func testAlternativesAreDistinctAndIncludeCrossSpineOnes() {
        let photos = [photo("a.jpg", 1.5, at: 0), photo("b.jpg", 2.0 / 3, at: 5), photo("c.jpg", 2.0 / 3, at: 10)]
        var doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: photos.map(\.name))
        for p in photos { doc.info[p.name] = p.info }
        let spread = AlbumAutoLayout.bestSpread(photos, spec: spec).spread
        let options = AlbumAutoLayout.alternatives(for: spread, document: doc)
        XCTAssertGreaterThan(options.count, 10)
        let shapes = options.map { $0.cellRects(spec).map { $0.rect.integral } }
        XCTAssertEqual(Set(shapes.map { "\($0)" }).count, shapes.count)
        XCTAssertTrue(options.contains { if case .full = $0, $0.cells.count > 1 { return true }; return false })
    }

    func testCrossSpineMultiPhotoLayoutWhenItFitsBest() {
        // Una apaisada muy ancha (sin ser panorámica) con las caras a un lado y dos detalles:
        // lo mejor es que la grande cruce el lomo y los detalles vayan al lado.
        let photos = [photo("grande.jpg", 1.9, at: 0, faces: [0.15, 0.15], faceX: 0.2),
                      photo("d1.jpg", 1, at: 5), photo("d2.jpg", 1, at: 10)]
        let spread = AlbumAutoLayout.bestSpread(photos, spec: spec).spread
        guard case .full = spread.layout else { return XCTFail("Debería cruzar el lomo: \(spread.layout)") }
        let big = spread.layout.cellRects(spec).first { $0.cell.photo == "grande.jpg" }!.rect
        XCTAssertGreaterThan(big.maxX, spec.spineStrip.maxX)
    }

    func testLargeAlbumIsQuick() {
        let photos = (0..<150).map { photo("p\($0).jpg", $0 % 3 == 0 ? 2.0 / 3 : 1.5, at: Double($0) * 30) }
        let clock = Date()
        let spreads = AlbumAutoLayout.distribute(photos, spec: spec)
        print("ÁLBUM: 150 fotos en \(spreads.count) pliegos, \(Date().timeIntervalSince(clock)) s")
        XCTAssertEqual(spreads.flatMap(\.photos).count, 150)
    }

    // MARK: - Fase 3: a sangre y exportación

    /// Pliego pequeño para que la exportación vaya rápida: páginas de 10 × 10 cm.
    private let small = AlbumSpec(pageWidthMM: 100, pageHeightMM: 100, bleedMM: 3, safetyMM: 10, spineMM: 5, ppi: 300)

    func testBleedExtendsOnlyTheSidesThatTouchTheMargin() {
        let cell = AlbumCell(photo: "a.jpg", bleed: true)
        // Página izquierda entera: arriba, abajo e izquierda hasta el sangrado; el lado del lomo,
        // hasta media separación antes del lomo (2 mm), para no juntarse con la otra página.
        let page = AlbumSpreadLayout.pages(left: AlbumBlock(node: .cell(cell)), right: nil)
        XCTAssertEqual(page.drawRects(small)[0].rect, CGRect(x: -3, y: -3, width: 101, height: 106))
        XCTAssertEqual(page.cellRects(small)[0].rect, CGRect(x: 10, y: 10, width: 80, height: 80))
        XCTAssertTrue(page.touchesMargin(cell.id, spec: small))
        // Pliego entero: hasta el sangrado por los cuatro lados.
        let full = AlbumSpreadLayout.full(AlbumBlock(node: .cell(cell)))
        XCTAssertEqual(full.drawRects(small)[0].rect, CGRect(x: -3, y: -3, width: 206, height: 106))
        // Una casilla en medio (bloque con blanco alrededor) no toca ningún margen.
        let inner = AlbumSpreadLayout.pages(left: AlbumBlock(node: .cell(cell), area: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)), right: nil)
        XCTAssertFalse(inner.touchesMargin(cell.id, spec: small))
        XCTAssertEqual(inner.drawRects(small)[0].rect, inner.cellRects(small)[0].rect)
    }

    func testEffectivePPI() {
        // 3000 px a lo ancho en 254 mm (10 pulgadas) = 300 ppp; ampliada al doble, 150.
        let rect = CGRect(x: 0, y: 0, width: 254, height: 254 / 1.5)
        let size = PixelSize(width: 3000, height: 2000)
        let centre = CGPoint(x: 0.5, y: 0.5)
        XCTAssertEqual(AlbumExport.effectivePPI(pixels: size, cell: AlbumCell(photo: "a"), rect: rect, focus: centre), 300, accuracy: 0.5)
        XCTAssertEqual(AlbumExport.effectivePPI(pixels: size, cell: AlbumCell(photo: "a", zoom: 2), rect: rect, focus: centre), 150, accuracy: 0.5)
        XCTAssertEqual(AlbumExport.level(for: 180), .low)
        XCTAssertEqual(AlbumExport.level(for: 120), .veryLow)
        XCTAssertEqual(AlbumExport.level(for: 260), .ok)
    }

    func testIssuesListsOnlyTheLowOnes() {
        var doc = AlbumDocument(typeName: "Prueba", spec: small, photos: ["grande.jpg", "chica.jpg"])
        doc.spreads = [AlbumSpread(layout: .pages(left: AlbumBlock(node: .cell(AlbumCell(photo: "grande.jpg"))),
                                                  right: AlbumBlock(node: .cell(AlbumCell(photo: "chica.jpg")))))]
        // 80 mm son 3,15 pulgadas: 3000 px dan de sobra; 400 px, unos 127 ppp.
        let issues = AlbumExport.issues(in: doc, pixels: ["grande.jpg": PixelSize(width: 3000, height: 3000), "chica.jpg": PixelSize(width: 400, height: 400)])
        XCTAssertEqual(issues.map(\.photo), ["chica.jpg"])
        XCTAssertEqual(issues.first?.level, .veryLow)
    }

    func testRenderDrawsPhotosBleedAndWhite() throws {
        let folder = try TestImages.makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try TestImages.write(TestImages.solid(width: 600, height: 600, r: 1, g: 0, b: 0), to: folder.appendingPathComponent("rojo.jpg"))
        var doc = AlbumDocument(typeName: "Prueba", spec: small, photos: ["rojo.jpg"])
        doc.spreads = [AlbumSpread(layout: .pages(left: AlbumBlock(node: .cell(AlbumCell(photo: "rojo.jpg"))), right: nil))]
        let image = try AlbumExport.render(doc.spreads[0], document: doc, folder: folder)
        XCTAssertEqual(image.width, small.exportPixelSize.width)
        XCTAssertEqual(image.height, small.exportPixelSize.height)
        let mm = 300 / 25.4
        let px = { (x: Double, y: Double) in TestImages.pixel(image, x: Int((x + 3) * mm), y: Int((y + 3) * mm)) }
        XCTAssertTrue(TestImages.isRed(px(50, 50)), "Centro de la página izquierda")
        XCTAssertTrue(TestImages.isWhite(px(-2, 50)), "Sangrado sin «a sangre»")
        XCTAssertTrue(TestImages.isWhite(px(150, 50)), "Página derecha en blanco")
        // A sangre: el sangrado también lleva foto.
        doc.spreads[0].layout = doc.spreads[0].layout.updatingCell(doc.spreads[0].layout.cells[0].id) { $0.bleed = true }
        let bled = try AlbumExport.render(doc.spreads[0], document: doc, folder: folder)
        XCTAssertTrue(TestImages.isRed(TestImages.pixel(bled, x: 3, y: Int(53 * mm))))
    }

    func testExportWritesNumberedFilesAndReplacesThePreviousOnes() async throws {
        let photos = try TestImages.makeTempFolder()
        let out = try TestImages.makeTempFolder()
        defer { try? FileManager.default.removeItem(at: photos); try? FileManager.default.removeItem(at: out) }
        for name in ["a.jpg", "b.jpg", "c.jpg"] { try TestImages.makePhoto(in: photos, name: name) }
        var doc = AlbumDocument(typeName: "Prueba", spec: small, photos: ["a.jpg", "b.jpg", "c.jpg"])
        doc.spreads = ["a.jpg", "b.jpg", "c.jpg"].map { AlbumSpread(layout: .pages(left: AlbumBlock(node: .cell(AlbumCell(photo: $0))), right: nil)) }
        doc.spreads.append(AlbumSpread())   // uno en blanco: también sale, para no saltar números
        // Lo de una exportación anterior con más pliegos, y un fichero que no es nuestro.
        try Data("viejo".utf8).write(to: out.appendingPathComponent("07.jpg"))
        try Data("mío".utf8).write(to: out.appendingPathComponent("portada.jpg"))
        let remove: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
        let summary = try await AlbumExport.export(doc, photos: photos, to: out, trash: remove)
        XCTAssertEqual(summary.processed, 4)
        let names = try FileManager.default.contentsOfDirectory(atPath: out.path).sorted()
        XCTAssertEqual(names, ["01.jpg", "02.jpg", "03.jpg", "04.jpg", "portada.jpg"])
        // Ppp, medida y perfil sRGB dentro del JPEG.
        let props = try XCTUnwrap(ImageIOHelpers.properties(of: out.appendingPathComponent("01.jpg")))
        XCTAssertEqual((props[kCGImagePropertyDPIWidth] as? NSNumber)?.intValue, 300)
        XCTAssertEqual((props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, small.exportPixelSize.width)
        XCTAssertTrue(((props[kCGImagePropertyProfileName] as? String) ?? "").contains("sRGB"))
        // Exportar solo un pliego no toca los demás.
        let before = try FileManager.default.attributesOfItem(atPath: out.appendingPathComponent("01.jpg").path)[.modificationDate] as? Date
        try await Task.sleep(for: .milliseconds(1100))
        _ = try await AlbumExport.export(doc, photos: photos, to: out, only: 1, trash: remove)
        let after = try FileManager.default.attributesOfItem(atPath: out.appendingPathComponent("01.jpg").path)[.modificationDate] as? Date
        XCTAssertEqual(before, after)
        XCTAssertEqual(AlbumExport.fileName(4, of: 120), "005.jpg")
    }

    // MARK: - Fase 4: páginas sueltas y portada

    func testCoverGeometryHasARealSpine() throws {
        var album = spec
        album.cover = AlbumCover(widthMM: 310, heightMM: 310, spineWidthMM: 20, bleedMM: 15)
        let cover = try XCTUnwrap(album.coverSpec)
        XCTAssertEqual(cover.spreadSize, CGSize(width: 640, height: 310))
        XCTAssertEqual(cover.spineCenter, 320)
        XCTAssertEqual(cover.pageContent(.right).minX, 340)
        XCTAssertEqual(cover.spineStrip, CGRect(x: 300, y: 0, width: 40, height: 310))
        // 670 × 340 mm a 300 ppp.
        XCTAssertEqual(cover.exportPixelSize, PixelSize(width: 7913, height: 4016))
        // La portada de partida: la primera foto a sangre en la tapa (página derecha).
        let start = AlbumDocument.initialCover(photo: "a.jpg")
        let rect = start.layout.drawRects(cover)[0].rect
        XCTAssertEqual(rect, CGRect(x: 330, y: -15, width: 325, height: 340))
    }

    func testFirstAndLastSpreadsUseASinglePage() {
        var s = spec
        s.singleFirstLast = true
        let photos = (0..<16).map { photo("p\($0).jpg", $0 % 3 == 0 ? 2.0 / 3 : 1.5, at: Double($0) * 60) }
        for count in [nil, 5] as [Int?] {
            let spreads = AlbumAutoLayout.distribute(photos, spec: s, spreadCount: count)
            XCTAssertEqual(spreads.flatMap(\.photos), photos.map(\.name))
            guard case .pages(nil, .some) = spreads.first?.layout else { return XCTFail("El primero solo con la derecha") }
            guard case .pages(.some, nil) = spreads.last?.layout else { return XCTFail("El último solo con la izquierda") }
            for spread in spreads.dropFirst().dropLast() {
                if case .pages(nil, _) = spread.layout { XCTFail("Un pliego de en medio sin página izquierda") }
            }
        }
        var doc = AlbumDocument(typeName: "Prueba", spec: s, photos: photos.map(\.name))
        for p in photos { doc.info[p.name] = p.info }
        doc.spreads = AlbumAutoLayout.redistribute(doc)
        XCTAssertEqual(doc.singleSide(ofSpread: 0), .right)
        XCTAssertEqual(doc.singleSide(ofSpread: doc.spreads.count - 1), .left)
        XCTAssertNil(doc.singleSide(ofSpread: 1))
        // Otras composiciones del primero, también solo con la derecha.
        for option in AlbumAutoLayout.alternatives(for: doc.spreads[0], document: doc, side: .right) {
            guard case .pages(nil, .some) = option else { return XCTFail("Alternativa con la izquierda") }
        }
    }

    func testExportWithSinglePagesAndCover() async throws {
        let photos = try TestImages.makeTempFolder()
        let out = try TestImages.makeTempFolder()
        defer { try? FileManager.default.removeItem(at: photos); try? FileManager.default.removeItem(at: out) }
        for name in ["a.jpg", "b.jpg", "c.jpg"] { try TestImages.makePhoto(in: photos, name: name) }
        var s = small
        s.singleFirstLast = true
        s.singlePageExport = .pageOnly
        s.cover = AlbumCover(widthMM: 105, heightMM: 105, spineWidthMM: 8, bleedMM: 12)
        var doc = AlbumDocument(typeName: "Prueba", spec: s, photos: ["a.jpg", "b.jpg", "c.jpg"])
        let cell = { (name: String) in AlbumBlock(node: .cell(AlbumCell(photo: name, bleed: true))) }
        doc.spreads = [AlbumSpread(layout: .pages(left: nil, right: cell("a.jpg"))),
                       AlbumSpread(layout: .pages(left: cell("b.jpg"), right: nil)),
                       AlbumSpread(layout: .pages(left: cell("c.jpg"), right: nil))]
        doc.cover = AlbumDocument.initialCover(photo: "a.jpg")
        let remove: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
        let summary = try await AlbumExport.export(doc, photos: photos, to: out, trash: remove)
        XCTAssertEqual(summary.processed, 4)
        let width = { (name: String) in (ImageIOHelpers.properties(of: out.appendingPathComponent(name))?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue }
        XCTAssertEqual(width("00.jpg"), s.coverSpec?.exportPixelSize.width)
        XCTAssertEqual(width("01.jpg"), s.pagePixelSize.width)
        XCTAssertEqual(width("02.jpg"), s.exportPixelSize.width)
        XCTAssertEqual(width("03.jpg"), s.pagePixelSize.width)
        // La página sola a sangre por el lado del lomo: también ahí llega la foto (no queda blanco).
        let first = try ImageIOHelpers.loadImage(from: out.appendingPathComponent("01.jpg"))
        XCTAssertFalse(TestImages.isWhite(TestImages.pixel(first, x: 2, y: first.height / 2)))
        // Solo la portada.
        try FileManager.default.removeItem(at: out.appendingPathComponent("00.jpg"))
        _ = try await AlbumExport.export(doc, photos: photos, to: out, only: AlbumExport.coverIndex, trash: remove)
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent("00.jpg").path))
    }

    func testChangingTheSpreadCountKeepsItAndTheLocks() {
        var doc = document(20)
        let count = doc.spreads.count
        doc.spreads[count - 1].locked = true
        let locked = doc.spreads[count - 1]
        // Un pliego más: todo el álbum con uno más, y el del candado igual.
        doc.spec.spreads = count + 1
        let more = AlbumAutoLayout.redistribute(doc, from: 0)
        XCTAssertEqual(more.count, count + 1)
        XCTAssertTrue(more.contains(locked))
        XCTAssertTrue(more.allSatisfy { !$0.photos.isEmpty })
        // Uno menos quitando uno de en medio: sus fotos se reparten y no sale otro pliego.
        doc.spec.spreads = count - 1
        doc.spreads.remove(at: 1)
        let fewer = AlbumAutoLayout.redistribute(doc, from: 0)
        XCTAssertEqual(fewer.count, count - 1)
        XCTAssertTrue(fewer.contains(locked))
        XCTAssertEqual(fewer.flatMap(\.photos).sorted(), doc.photos.sorted())
    }

    // MARK: - Reparto a mano

    func testRequestedCountsAreKeptInEverySpread() {
        // Número fijo: el 2.º con 2 fotos y el 4.º con 6.
        var doc = document(24)
        let count = doc.spreads.count
        doc.spec.spreads = count
        doc.spreads[1].manualCount = 2
        doc.spreads[3].manualCount = 6
        let fixed = AlbumAutoLayout.redistribute(doc, from: 0)
        XCTAssertEqual(fixed.count, count)
        XCTAssertEqual(fixed[1].photos.count, 2)
        XCTAssertEqual(fixed[3].photos.count, 6)
        XCTAssertEqual(fixed[3].manualCount, 6)
        XCTAssertEqual(fixed.flatMap(\.photos), doc.photos)
        // Número libre: también se respetan.
        doc.spec.spreads = nil
        let free = AlbumAutoLayout.redistribute(doc, from: 0)
        XCTAssertEqual(free[1].photos.count, 2)
        XCTAssertEqual(free[3].photos.count, 6)
        XCTAssertEqual(free.flatMap(\.photos), doc.photos)
    }

    func testUnplacedPhotosAndEmptyCellsGetLaidOut() {
        var doc = document(12)
        // A mano: entra una foto nueva (sin colocar) y otra sale dejando su casilla vacía.
        let leaving = doc.spreads[0].photos[0]
        doc.spreads[0].layout = doc.spreads[0].layout.settingPhoto(nil, in: doc.spreads[0].layout.cells[0].id)
        doc.photos.removeAll { $0 == leaving }
        doc.photos.insert("nueva.jpg", at: 3)
        doc.info["nueva.jpg"] = AlbumPhotoInfo(aspect: 1.5, captureDate: start.addingTimeInterval(130), faces: [])
        XCTAssertEqual(doc.unplacedPhotos, ["nueva.jpg"])
        let spreads = AlbumAutoLayout.redistribute(doc, from: 0)
        XCTAssertEqual(spreads.flatMap(\.photos), doc.photos)
        XCTAssertTrue(spreads.allSatisfy { $0.layout.cells.allSatisfy { $0.photo != nil } })
    }

    func testOldAlbumsOpenInManualWithNothingPending() throws {
        let doc = try JSONDecoder().decode(AlbumDocument.self, from: Data(#"{"typeName": "Viejo", "photos": ["a.jpg"]}"#.utf8))
        XCTAssertFalse(doc.autoLayout)
        XCTAssertFalse(doc.pendingLayout)
    }

    // MARK: - Pliego vacío

    func testEmptyLayoutsHaveEmptyCells() {
        let layouts = AlbumAutoLayout.emptyLayouts(count: 3, spec: spec)
        XCTAssertGreaterThan(layouts.count, 5)
        XCTAssertTrue(layouts.allSatisfy { $0.cells.count == 3 && $0.cells.allSatisfy { $0.photo == nil } })
        XCTAssertTrue(layouts.contains { if case .full = $0 { return true }; return false })
        // La de partida no cruza el lomo.
        if case .full = layouts[0] { XCTFail("La rejilla de partida cruza el lomo") }
        // Tampoco cuando se pide solo una (la de partida de un pliego vacío).
        if case .full = AlbumAutoLayout.emptyLayouts(count: 3, spec: spec, limit: 1)[0] { XCTFail("Con limit 1 cruza el lomo") }
        // Pliego de una página: solo la derecha.
        for layout in AlbumAutoLayout.emptyLayouts(count: 2, spec: spec, side: .right) {
            guard case .pages(nil, .some) = layout else { return XCTFail("Con la izquierda") }
        }
    }

    func testRecomposedAddsAPhotoKeepingThePinnedOne() throws {
        var doc = document(12)
        let spread = doc.spreads[0]
        let pinned = try XCTUnwrap(spread.layout.cells.first)
        doc.spreads[0].layout = spread.layout.updatingCell(pinned.id) { $0.locked = true }
        let extra = doc.photos.last!
        let layout = AlbumAutoLayout.recomposed(doc.spreads[0], adding: extra, document: doc)
        XCTAssertEqual(Set(layout.cells.compactMap(\.photo)), Set(spread.photos + [extra]))
        XCTAssertTrue(layout.cells.contains { $0.photo == pinned.photo && $0.locked })
    }

    func testLockedEmptySpreadSurvivesLayingOut() {
        var doc = document(12)
        doc.spec.spreads = doc.spreads.count + 1
        let empty = AlbumSpread(layout: AlbumAutoLayout.emptyLayouts(count: 3, spec: spec)[0], locked: true)
        doc.spreads.insert(empty, at: 1)
        let after = AlbumAutoLayout.redistribute(doc, from: 0)
        XCTAssertEqual(after[1], empty)
        XCTAssertEqual(after.flatMap(\.photos).sorted(), doc.photos.sorted())
    }

    // MARK: - Dividir, fusionar y quitar casillas

    /// Página izquierda: columna con una vacía encima de una foto, y al lado otra foto.
    private func tableLayout() -> (layout: AlbumSpreadLayout, empty: AlbumCell, below: AlbumCell, side: AlbumCell) {
        let empty = AlbumCell(photo: nil), below = AlbumCell(photo: "b.jpg"), side = AlbumCell(photo: "c.jpg")
        let column = AlbumNode.split(axis: .rows, fractions: [1, 1], children: [.cell(empty), .cell(below)])
        let node = AlbumNode.split(axis: .columns, fractions: [1, 1], children: [column, .cell(side)])
        return (.pages(left: AlbumBlock(node: node), right: nil), empty, below, side)
    }

    func testMergingAnEmptyCellKeepsTheOtherPhoto() throws {
        let t = tableLayout()
        // La vacía con la de abajo: la foto ocupa toda la columna.
        let merged = try XCTUnwrap(t.layout.merging(t.empty.id, side: .bottom, spec: spec))
        XCTAssertNil(merged.displaced)
        let rects = merged.layout.cellRects(spec)
        XCTAssertEqual(rects.map(\.cell.photo), ["b.jpg", "c.jpg"])
        XCTAssertEqual(rects[0].rect.height, spec.pageContent(.left).height, accuracy: 0.01)
        // No hay vecina arriba ni a la izquierda de la vacía.
        XCTAssertNil(t.layout.merging(t.empty.id, side: .top, spec: spec))
        XCTAssertNil(t.layout.merging(t.empty.id, side: .left, spec: spec))
    }

    func testMergingTwoPhotosDisplacesTheOther() throws {
        let t = tableLayout()
        let full = t.layout.settingPhoto("a.jpg", in: t.empty.id)
        let merged = try XCTUnwrap(full.merging(t.empty.id, side: .bottom, spec: spec))
        XCTAssertEqual(merged.displaced, "b.jpg")
        XCTAssertEqual(merged.layout.cells.compactMap(\.photo), ["a.jpg", "c.jpg"])
        // Con la de abajo fijada, no se fusiona (se perdería).
        let pinned = full.updatingCell(t.below.id) { $0.locked = true }
        XCTAssertNil(pinned.merging(t.empty.id, side: .bottom, spec: spec))
    }

    // MARK: Fusionar con una vecina de otra rama

    /// Una página de 300 × 300 mm con 4 mm de separación entre casillas.
    private let page = CGRect(x: 0, y: 0, width: 300, height: 300)
    private let gap = 4.0

    /// Dos columnas, cada una con una vacía arriba y una foto abajo (el alto de las de arriba, a elegir).
    private func twoColumns(left: Double = 0.5, right: Double = 0.5) -> (node: AlbumNode, e1: AlbumCell, p1: AlbumCell, e2: AlbumCell, p2: AlbumCell) {
        let e1 = AlbumCell(photo: nil), p1 = AlbumCell(photo: "p1.jpg"), e2 = AlbumCell(photo: nil), p2 = AlbumCell(photo: "p2.jpg")
        let node = AlbumNode.split(axis: .columns, fractions: [1, 1], children: [
            .split(axis: .rows, fractions: [left, 1 - left], children: [.cell(e1), .cell(p1)]),
            .split(axis: .rows, fractions: [right, 1 - right], children: [.cell(e2), .cell(p2)]),
        ])
        return (node, e1, p1, e2, p2)
    }

    private func rect(_ node: AlbumNode, _ id: UUID) -> CGRect? {
        node.cellRects(in: page, gap: gap).first { $0.cell.id == id }?.rect
    }

    /// Que una casilla no se ha movido (con margen de redondeo).
    private func assertSameRect(_ a: CGRect?, _ b: CGRect?, file: StaticString = #filePath, line: UInt = #line) {
        guard let a, let b else { return XCTFail("Falta la casilla", file: file, line: line) }
        for (x, y) in [(a.minX, b.minX), (a.minY, b.minY), (a.width, b.width), (a.height, b.height)] {
            XCTAssertEqual(x, y, accuracy: 0.001, file: file, line: line)
        }
    }

    func testMergingAcrossColumnsWhenTheSideMatches() throws {
        let t = twoColumns()
        for (id, side) in [(t.e2.id, AlbumMergeSide.left), (t.e1.id, .right)] {
            let merged = try XCTUnwrap(t.node.merging(id, side: side, in: page, gap: gap))
            XCTAssertNil(merged.displaced)
            let cells = merged.node.cellRects(in: page, gap: gap)
            XCTAssertEqual(cells.count, 3)
            let top = try XCTUnwrap(rect(merged.node, id))
            XCTAssertEqual(top.width, 300, accuracy: 0.01)
            XCTAssertEqual(top.height, 148, accuracy: 0.01)
            // Las de abajo no se mueven.
            XCTAssertEqual(rect(merged.node, t.p1.id), rect(t.node, t.p1.id))
            XCTAssertEqual(rect(merged.node, t.p2.id), rect(t.node, t.p2.id))
            XCTAssertEqual(Set(cells.compactMap(\.cell.photo)), ["p1.jpg", "p2.jpg"])
        }
        // Con la de abajo no hay que cambiar de rama: la de siempre.
        XCTAssertNotNil(t.node.merging(t.e2.id, side: .bottom, in: page, gap: gap))
    }

    func testMergingAcrossAlignsASlightlyOffNeighbour() throws {
        // La de arriba a la derecha mide un 2 % más: se iguala a la pulsada, que no cambia.
        let t = twoColumns(right: 0.52)
        let before = try XCTUnwrap(rect(t.node, t.e1.id))
        let merged = try XCTUnwrap(t.node.merging(t.e1.id, side: .right, in: page, gap: gap))
        let top = try XCTUnwrap(rect(merged.node, t.e1.id))
        XCTAssertEqual(top.minY, before.minY, accuracy: 0.01)
        XCTAssertEqual(top.maxY, before.maxY, accuracy: 0.01)
        XCTAssertEqual(top.width, 300, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(rect(merged.node, t.p2.id)).minY, 152, accuracy: 0.01)
    }

    func testMergingAcrossRefusesATooDifferentNeighbour() {
        let t = twoColumns(right: 0.55)
        XCTAssertNil(t.node.merging(t.e1.id, side: .right, in: page, gap: gap))
        XCTAssertNil(t.node.merging(t.e2.id, side: .left, in: page, gap: gap))
    }

    func testMergingAcrossKeepsPhotosAndLocks() throws {
        // Dos fotos: la de la vecina queda desplazada; si está fijada, no se fusiona.
        let t = twoColumns()
        let a = AlbumCell(id: t.e1.id, photo: "a.jpg")
        let b = AlbumCell(id: t.e2.id, photo: "b.jpg")
        let node = AlbumNode.split(axis: .columns, fractions: [1, 1], children: [
            .split(axis: .rows, fractions: [1, 1], children: [.cell(a), .cell(t.p1)]),
            .split(axis: .rows, fractions: [1, 1], children: [.cell(b), .cell(t.p2)]),
        ])
        let merged = try XCTUnwrap(node.merging(a.id, side: .right, in: page, gap: gap))
        XCTAssertEqual(merged.displaced, "b.jpg")
        XCTAssertEqual(merged.node.cells.first { $0.id == a.id }?.photo, "a.jpg")
        var lockedB = b
        lockedB.locked = true
        let pinned = AlbumNode.split(axis: .columns, fractions: [1, 1], children: [
            .split(axis: .rows, fractions: [1, 1], children: [.cell(a), .cell(t.p1)]),
            .split(axis: .rows, fractions: [1, 1], children: [.cell(lockedB), .cell(t.p2)]),
        ])
        XCTAssertNil(pinned.merging(a.id, side: .right, in: page, gap: gap))
    }

    func testMergingAcrossRefusesShrinkingACellBelowTheMinimum() {
        // A la derecha, debajo de la vecina hay una casilla de 10 mm: igualar (7 mm) la dejaría en 3.
        let e1 = AlbumCell(photo: nil), p1 = AlbumCell(photo: "p1.jpg")
        let e2 = AlbumCell(photo: nil), thin = AlbumCell(photo: "t.jpg"), p2 = AlbumCell(photo: "p2.jpg")
        let node = AlbumNode.split(axis: .columns, fractions: [1, 1], children: [
            .split(axis: .rows, fractions: [148, 148], children: [.cell(e1), .cell(p1)]),
            .split(axis: .rows, fractions: [141, 10, 141], children: [.cell(e2), .cell(thin), .cell(p2)]),
        ])
        XCTAssertNil(node.merging(e1.id, side: .right, in: page, gap: gap))
    }

    func testMergingAcrossAlignsBothEndsOnDifferentCuts() throws {
        // El borde de arriba de la vecina está en un corte más hondo que el de abajo: al igualar el de
        // abajo se descoloca el de arriba, y hay que volver a ponerlo.
        let x = AlbumCell(photo: "x.jpg"), e1 = AlbumCell(photo: nil), p1 = AlbumCell(photo: "p1.jpg")
        let y = AlbumCell(photo: "y.jpg"), e2 = AlbumCell(photo: nil), p2 = AlbumCell(photo: "p2.jpg")
        let node = AlbumNode.split(axis: .columns, fractions: [1, 1], children: [
            .split(axis: .rows, fractions: [96, 100, 96], children: [.cell(x), .cell(e1), .cell(p1)]),
            .split(axis: .rows, fractions: [202.4, 93.6], children: [
                .split(axis: .rows, fractions: [97.2, 101.2], children: [.cell(y), .cell(e2)]),
                .cell(p2),
            ]),
        ])
        let before = try XCTUnwrap(rect(node, e1.id))
        let merged = try XCTUnwrap(node.merging(e1.id, side: .right, in: page, gap: gap))
        let joined = try XCTUnwrap(rect(merged.node, e1.id))
        XCTAssertEqual(joined.minY, before.minY, accuracy: 0.01)
        XCTAssertEqual(joined.maxY, before.maxY, accuracy: 0.01)
        XCTAssertEqual(joined.width, 300, accuracy: 0.01)
    }

    /// Tres filas de dos: [A|B], [C|D], [E|F]. La de abajo, con su corte a `bottomLeft` mm del total.
    private func threeRows(bottomLeft: Double = 148) -> (node: AlbumNode, cells: [AlbumCell]) {
        let cells = ["a", "b", "c", "d", "e", "f"].map { AlbumCell(photo: "\($0).jpg") }
        let row = { (i: Int, left: Double) in
            AlbumNode.split(axis: .columns, fractions: [left, 296 - left], children: [.cell(cells[i]), .cell(cells[i + 1])])
        }
        return (.split(axis: .rows, fractions: [1, 1, 1], children: [row(0, 148), row(2, 148), row(4, bottomLeft)]), cells)
    }

    func testMergingAcrossKeepsTheOrderOfTheOtherCells() throws {
        // Fusionar A con C (abajo): la fila de E y F sigue siendo suya y el orden no se trastoca.
        let t = threeRows()
        let merged = try XCTUnwrap(t.node.merging(t.cells[0].id, side: .bottom, in: page, gap: gap))
        XCTAssertEqual(merged.displaced, "c.jpg")
        XCTAssertEqual(merged.node.cells.compactMap(\.photo), ["a.jpg", "b.jpg", "d.jpg", "e.jpg", "f.jpg"])
        for cell in [t.cells[1], t.cells[3], t.cells[4], t.cells[5]] {
            assertSameRect(rect(merged.node, cell.id), rect(t.node, cell.id))
        }
    }

    func testMergingAcrossIgnoresANearlyAlignedCutElsewhere() throws {
        // El corte de la fila de abajo, descuadrado 1 mm: no tiene nada que ver y no debe apagar la fusión.
        let t = threeRows(bottomLeft: 149)
        let merged = try XCTUnwrap(t.node.merging(t.cells[0].id, side: .bottom, in: page, gap: gap))
        assertSameRect(rect(merged.node, t.cells[4].id), rect(t.node, t.cells[4].id))
        assertSameRect(rect(merged.node, t.cells[5].id), rect(t.node, t.cells[5].id))
    }

    func testMergingAcrossRefusesAPinwheel() throws {
        // Rejilla de 3 × 3 en columnas: tras juntar arriba a la izquierda (a + c), juntar abajo
        // (d + f) dejaría un molinillo alrededor del centro, que no se hace con cortes rectos.
        let a = AlbumCell(photo: nil), b = AlbumCell(photo: nil), c = AlbumCell(photo: nil)
        let center = AlbumCell(photo: nil), d = AlbumCell(photo: nil), e = AlbumCell(photo: nil), f = AlbumCell(photo: nil)
        let node = AlbumNode.split(axis: .columns, fractions: [1, 1, 1], children: [
            .split(axis: .rows, fractions: [1, 2], children: [.cell(a), .cell(b)]),
            .split(axis: .rows, fractions: [1, 1, 1], children: [.cell(c), .cell(center), .cell(d)]),
            .split(axis: .rows, fractions: [2, 1], children: [.cell(e), .cell(f)]),
        ])
        // Por separado, las dos se pueden.
        XCTAssertNotNil(node.merging(d.id, side: .right, in: page, gap: gap))
        let first = try XCTUnwrap(node.merging(a.id, side: .right, in: page, gap: gap))
        XCTAssertNil(first.node.merging(d.id, side: .right, in: page, gap: gap))
    }

    func testSplittingAddsAnEmptyCell() {
        let t = tableLayout()
        // En la columna (filas): se añade a ella, a medias con la elegida.
        let rows = t.layout.splitting(t.below.id, axis: .rows)
        XCTAssertEqual(rows.cells.count, 4)
        let rects = rows.cellRects(spec)
        XCTAssertEqual(rects[1].rect.height, rects[2].rect.height, accuracy: 0.01)
        // La de al lado, en columnas: también se añade a su corte.
        let columns = t.layout.splitting(t.side.id, axis: .columns)
        XCTAssertEqual(columns.cells.map(\.photo), [nil, "b.jpg", "c.jpg", nil])
    }

    func testRemovingCellsSimplifiesAndCanEmptyThePage() throws {
        let t = tableLayout()
        let removed = try XCTUnwrap(t.layout.removing(t.empty.id))
        XCTAssertNil(removed.displaced)
        XCTAssertEqual(removed.layout.cells.compactMap(\.photo), ["b.jpg", "c.jpg"])
        let second = try XCTUnwrap(removed.layout.removing(t.below.id))
        XCTAssertEqual(second.displaced, "b.jpg")
        let last = try XCTUnwrap(second.layout.removing(t.side.id))
        guard case .pages(nil, nil) = last.layout else { return XCTFail("La página debería quedar en blanco") }
        // Una foto fijada no se quita.
        XCTAssertNil(t.layout.updatingCell(t.below.id) { $0.locked = true }.removing(t.below.id))
    }

    func testComposedWithMoreOrFewerCells() {
        let doc = document(12)
        let photos = Array(doc.photos.prefix(3))
        let more = AlbumAutoLayout.composed(photos, cells: 5, document: doc)
        XCTAssertEqual(more.cells.count, 5)
        XCTAssertEqual(more.cells.compactMap(\.photo).sorted(), photos.sorted())
        let fewer = AlbumAutoLayout.composed(photos, cells: 2, document: doc)
        XCTAssertEqual(fewer.cells.compactMap(\.photo).sorted(), Array(photos.prefix(2)).sorted())
    }

    // MARK: - Proporciones

    func testNoPhotoChangesOrientation() {
        // Mezcla de verticales (2:3, 4:5), apaisadas (3:2, 16:9) y cuadradas.
        let aspects = [2.0 / 3, 1.5, 0.8, 16.0 / 9, 1, 1.5, 2.0 / 3, 0.8, 1.5, 1.5, 2.0 / 3, 1.25, 0.8, 1.5, 2.0 / 3, 1.5]
        let photos = aspects.enumerated().map { i, a in photo("p\(i).jpg", a, at: Double(i) * 40, faces: [0.15], faceX: 0.45) }
        let info = Dictionary(uniqueKeysWithValues: photos.map { ($0.name, $0.info.aspect) })
        for count in [nil, 4] as [Int?] {
            for spread in AlbumAutoLayout.distribute(photos, spec: spec, spreadCount: count) {
                for entry in spread.layout.cellRects(spec) {
                    let photoAspect = info[entry.cell.photo!]!
                    let cellAspect = entry.rect.width / entry.rect.height
                    XCTAssertFalse(photoAspect < 0.9 && cellAspect > 1.1, "Vertical en casilla apaisada")
                    XCTAssertFalse(photoAspect > 1.1 && cellAspect < 0.9, "Apaisada en casilla vertical")
                }
            }
        }
    }

    func testNewAlbumsStartInAutomatic() {
        XCTAssertTrue(AlbumDocument(typeName: "Nuevo", spec: spec).autoLayout)
    }

    func testUnanalysedPhotoDoesNotPutItsCentreOnTheSpine() {
        // Sin analizar (sin caras conocidas), una vertical sola no se centra cruzando el lomo.
        let unknown = AlbumAutoLayout.Photo(name: "v.jpg", info: AlbumPhotoInfo(aspect: 2.0 / 3, captureDate: start))
        let spread = AlbumAutoLayout.bestSpread([unknown], spec: spec).spread
        for entry in spread.layout.cellRects(spec) {
            let crosses = entry.rect.minX < spec.spineStrip.minX && entry.rect.maxX > spec.spineStrip.maxX
            XCTAssertFalse(crosses && abs(entry.rect.midX - spec.spineCenter) < entry.rect.width * 0.2, "El centro de la foto cae en el lomo")
        }
    }

    func testVerticalPhotoIsNotFoldedThroughItsMiddle() {
        // Analizada, con las caras a los lados del centro: aun así no se dobla por la mitad.
        let v = photo("v.jpg", 2.0 / 3, at: 0, faces: [0.1, 0.1], faceX: 0.15)
        let spread = AlbumAutoLayout.bestSpread([v], spec: spec).spread
        for entry in spread.layout.cellRects(spec) where entry.rect.minX < spec.spineStrip.minX && entry.rect.maxX > spec.spineStrip.maxX {
            let fold = (spec.spineCenter - entry.rect.minX) / entry.rect.width
            XCTAssertFalse(fold > 0.3 && fold < 0.7, "La vertical se dobla por el centro")
        }
    }

    func testTemplatesHaveNoDuplicateGrids() {
        XCTAssertEqual(AlbumTemplates.templates(photos: 1).count, 1)
        XCTAssertGreaterThan(AlbumTemplates.templates(photos: 3).count, 5)
    }

    func testComposedEmptyCellsDoNotCrossTheSpine() {
        let doc = document(12)
        let layout = AlbumAutoLayout.composed(Array(doc.photos.prefix(2)), cells: 3, document: doc)
        for entry in layout.cellRects(spec) where entry.cell.photo == nil {
            XCTAssertFalse(entry.rect.intersects(spec.spineStrip), "La casilla vacía toca el lomo")
        }
    }

    func testComposedOptionsKeepTheEmptyCells() {
        let doc = document(12)
        let photos = Array(doc.photos.prefix(2))
        let options = AlbumAutoLayout.composedOptions(photos, cells: 4, document: doc)
        XCTAssertGreaterThan(options.count, 3)
        for layout in options {
            XCTAssertEqual(layout.cells.count, 4)
            XCTAssertEqual(layout.cells.compactMap(\.photo).sorted(), photos.sorted())
        }
    }

    // MARK: - Fotos a sangre

    private var bleedSpec: AlbumSpec {
        var copy = spec
        copy.fullBleed = true
        return copy
    }

    func testFullBleedLaysPhotosOutToTheTrim() {
        // A sangre, la zona de las casillas es la página al corte; la línea de seguridad no cambia.
        // Junto al lomo, media separación (2 mm) a cada lado: las fotos de las dos páginas no se juntan.
        XCTAssertEqual(bleedSpec.pageContent(.left), CGRect(x: 0, y: 0, width: 298, height: 300))
        XCTAssertEqual(bleedSpec.pageContent(.right), CGRect(x: 302, y: 0, width: 298, height: 300))
        XCTAssertEqual(bleedSpec.spreadContent, CGRect(x: 0, y: 0, width: 600, height: 300))
        XCTAssertEqual(bleedSpec.safeZone(.left), spec.pageContent(.left))
    }

    func testFullBleedCellsReachTheBleedButStopAtTheSpine() {
        let layout = AlbumSpreadLayout.pages(left: AlbumBlock(node: .cell(AlbumCell(photo: "a.jpg"))), right: nil)
        let rect = layout.drawRects(bleedSpec)[0].rect
        // Por fuera, hasta el filo del sangrado; junto al lomo, hasta media separación antes.
        XCTAssertEqual(rect, CGRect(x: -3, y: -3, width: 301, height: 306))
        // Las de las dos páginas quedan separadas lo mismo que el resto de la rejilla (4 mm).
        let both = AlbumSpreadLayout.pages(left: AlbumBlock(node: .cell(AlbumCell(photo: "a.jpg"))),
                                           right: AlbumBlock(node: .cell(AlbumCell(photo: "b.jpg")))).drawRects(bleedSpec)
        XCTAssertEqual(both[1].rect.minX - both[0].rect.maxX, 4, accuracy: 0.001)
        // Con margen blanco, la misma casilla se queda dentro del margen.
        XCTAssertEqual(layout.drawRects(spec)[0].rect, CGRect(x: 10, y: 10, width: 280, height: 280))
    }

    func testOldAlbumsAndSpreadsReadWithMargin() throws {
        let oldSpec = try JSONDecoder().decode(AlbumSpec.self, from: Data(#"{"pageWidthMM":300,"pageHeightMM":300}"#.utf8))
        XCTAssertFalse(oldSpec.fullBleed)
        let oldSpread = try JSONDecoder().decode(AlbumSpread.self, from: Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF"}"#.utf8))
        XCTAssertNil(oldSpread.fullBleed)
        // Y lo nuevo se guarda y se vuelve a leer.
        var spread = AlbumSpread()
        spread.fullBleed = true
        let again = try JSONDecoder().decode(AlbumSpread.self, from: JSONEncoder().encode(spread))
        XCTAssertEqual(again.fullBleed, true)
        XCTAssertTrue(try JSONDecoder().decode(AlbumSpec.self, from: JSONEncoder().encode(bleedSpec)).fullBleed)
    }

    func testSpreadCanOverrideTheAlbumBleed() {
        var spread = AlbumSpread()
        XCTAssertFalse(spec.forSpread(spread).fullBleed)
        spread.fullBleed = true
        XCTAssertTrue(spec.forSpread(spread).fullBleed)
        spread.fullBleed = false
        XCTAssertFalse(bleedSpec.forSpread(spread).fullBleed)
        XCTAssertTrue(bleedSpec.forSpread(nil).fullBleed)
    }

    func testFaceNearTheTrimIsFlagged() {
        // Una foto cuadrada en una casilla cuadrada que llena la página izquierda, a sangre.
        let face = CGRect(x: 0.01, y: 0.4, width: 0.1, height: 0.1)
        let info = ["a.jpg": AlbumPhotoInfo(aspect: 1, captureDate: start, faces: [face], focus: CGPoint(x: 0.5, y: 0.5))]
        let layout = AlbumSpreadLayout.pages(left: AlbumBlock(node: .cell(AlbumCell(photo: "a.jpg"))), right: nil)
        let entry = layout.drawRects(bleedSpec)[0]
        XCTAssertEqual(AlbumExport.faceRisk(cell: entry.cell, rect: entry.rect, spec: bleedSpec, info: info), .cut)
        // La misma cara en el centro no da aviso.
        let centred = ["a.jpg": AlbumPhotoInfo(aspect: 1, captureDate: start, faces: [CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1)])]
        XCTAssertNil(AlbumExport.faceRisk(cell: entry.cell, rect: entry.rect, spec: bleedSpec, info: centred))
        // Pegada al lomo (lado derecho de la página izquierda): cae en su franja.
        let byTheSpine = ["a.jpg": AlbumPhotoInfo(aspect: 1, captureDate: start, faces: [CGRect(x: 0.97, y: 0.45, width: 0.02, height: 0.1)])]
        XCTAssertEqual(AlbumExport.faceRisk(cell: entry.cell, rect: entry.rect, spec: bleedSpec, info: byTheSpine), .spine)
        // Y el aviso sale en la lista de antes de exportar.
        var document = AlbumDocument(typeName: "t", spec: bleedSpec, photos: ["a.jpg"], spreads: [AlbumSpread(layout: layout)], info: info)
        XCTAssertEqual(AlbumExport.faceIssues(in: document).map(\.risk), [.cut])
        // Si ese pliego se cambia a margen blanco, la cara ya queda dentro.
        document.spreads[0].fullBleed = false
        XCTAssertTrue(AlbumExport.faceIssues(in: document).isEmpty)
    }

    func testBleedLayoutPenalisesFacesInTheSafetyMargin() {
        let info = AlbumPhotoInfo(aspect: 1, captureDate: start, faces: [CGRect(x: 0.0, y: 0.4, width: 0.05, height: 0.1)])
        let rect = CGRect(x: 0, y: 0, width: 300, height: 300)
        let bleedPlanner = AlbumAutoLayout.Planner(photos: [], spec: bleedSpec)
        XCTAssertGreaterThan(bleedPlanner.edgeCost(info, rect: rect, zone: bleedSpec.safeZone(.left)), 0)
        // Con margen blanco no cuenta: las casillas ya van por dentro.
        let marginPlanner = AlbumAutoLayout.Planner(photos: [], spec: spec)
        XCTAssertEqual(marginPlanner.edgeCost(info, rect: rect, zone: spec.safeZone(.left)), 0)
    }

    // MARK: - Otra distribución

    /// Cómo quedan los pliegos: cuántas fotos lleva cada uno y la forma de sus casillas.
    private func fingerprint(_ spreads: [AlbumSpread]) -> [String] {
        spreads.map { spread in
            "\(spread.photos.count):" + spread.layout.cellRects(spec).map { "\(Int($0.rect.minX)),\(Int($0.rect.minY)),\(Int($0.rect.width))" }.joined(separator: ";")
        }
    }

    func testAnotherDistributionChangesSomethingAndKeepsEveryPhoto() {
        let doc = document(24)
        let base = fingerprint(doc.spreads)
        var different = 0
        for seed in UInt64(1)...6 {
            let spreads = AlbumAutoLayout.redistribute(doc, variation: seed)
            // Todas las fotos, una vez y en el orden de la tira.
            XCTAssertEqual(spreads.flatMap(\.photos), doc.photos)
            if fingerprint(spreads) != base { different += 1 }
            // Nunca una vertical en una casilla apaisada (ni al revés).
            for spread in spreads {
                for entry in spread.layout.cellRects(spec) {
                    guard let photo = entry.cell.photo, let aspect = doc.info[photo]?.aspect else { continue }
                    let cell = entry.rect.width / entry.rect.height
                    XCTAssertFalse(aspect < 0.9 && cell > 1.15, "vertical en casilla apaisada")
                    XCTAssertFalse(aspect > 1.15 && cell < 0.9, "apaisada en casilla vertical")
                }
            }
        }
        XCTAssertGreaterThanOrEqual(different, 4, "casi siempre tiene que salir otra")
        // La misma semilla da lo mismo (repetible).
        XCTAssertEqual(fingerprint(AlbumAutoLayout.redistribute(doc, variation: 7)), fingerprint(AlbumAutoLayout.redistribute(doc, variation: 7)))
    }

    func testAnotherDistributionRespectsLocks() {
        var doc = document(24)
        doc.spreads[1].locked = true
        let locked = doc.spreads[1]
        for seed in UInt64(1)...4 {
            let spreads = AlbumAutoLayout.redistribute(doc, variation: seed)
            XCTAssertTrue(spreads.contains(locked))
            let layouts = AlbumShuffle.reshuffledLayouts(doc, from: 0, seed: seed)
            XCTAssertEqual(layouts[1], locked)
        }
    }

    func testLayoutsOnlyKeepsEachSpreadsPhotos() {
        let doc = document(24)
        let spreads = AlbumShuffle.reshuffledLayouts(doc, from: 0, seed: 3)
        XCTAssertEqual(spreads.map { Set($0.photos) }, doc.spreads.map { Set($0.photos) })
        XCTAssertEqual(spreads.map(\.id), doc.spreads.map(\.id))
        XCTAssertNotEqual(fingerprint(spreads), fingerprint(doc.spreads))
        // Desde el pliego 2: los de antes no cambian.
        let later = AlbumShuffle.reshuffledLayouts(doc, from: 2, seed: 3)
        XCTAssertEqual(Array(later.prefix(2)), Array(doc.spreads.prefix(2)))
    }

    func testShuffledStripMixesOnlyWithinMoments() {
        // Tres momentos de 5 fotos, a 10 s entre ellas y una hora entre momentos.
        let names = (0..<15).map { "m\($0).jpg" }
        var doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: names)
        for (i, name) in names.enumerated() {
            doc.info[name] = AlbumPhotoInfo(aspect: 1.5, captureDate: start.addingTimeInterval(Double(i / 5) * 3600 + Double(i % 5) * 10), faces: [])
        }
        doc.spreads = AlbumAutoLayout.redistribute(doc)
        let strip = AlbumShuffle.shuffledStrip(doc, from: 0, mixing: .withinMoments, seed: 5)
        XCTAssertNotEqual(strip, names)
        for moment in 0..<3 {
            XCTAssertEqual(Set(strip[moment * 5..<moment * 5 + 5]), Set(names[moment * 5..<moment * 5 + 5]))
        }
        // Todo mezclado: mismas fotos, y alguna cambia de momento.
        let all = AlbumShuffle.shuffledStrip(doc, from: 0, mixing: .everything, seed: 5)
        XCTAssertEqual(Set(all), Set(names))
        XCTAssertTrue((0..<3).contains { Set(all[$0 * 5..<$0 * 5 + 5]) != Set(names[$0 * 5..<$0 * 5 + 5]) })
    }

    func testShuffledStripKeepsLockedPhotosInPlace() {
        var doc = document(20)
        doc.spreads[0].locked = true
        let pinned = doc.spreads[0].photos
        let strip = AlbumShuffle.shuffledStrip(doc, from: 0, mixing: .everything, seed: 9)
        XCTAssertEqual(Array(strip.prefix(pinned.count)), pinned)
        XCTAssertEqual(Set(strip), Set(doc.photos))
    }

    // MARK: - Pliego libre

    func testFreeingKeepsPhotosAndPlaces() {
        let doc = document(12)
        let grid = doc.spreads[1].layout
        let free = grid.freed(spec)
        XCTAssertTrue(free.isFree)
        XCTAssertEqual(free.cells.map(\.photo), grid.cells.map(\.photo))
        XCTAssertEqual(free.drawRects(spec).map(\.rect), grid.drawRects(spec).map(\.rect))
        // Sin rejilla no hay guías, ni se divide, ni se iguala.
        XCTAssertTrue(free.guides(spec).isEmpty)
        let id = free.cells[0].id
        XCTAssertEqual(free.splitting(id, axis: .columns), free)
        XCTAssertEqual(free.equalizing(around: id, spec: spec), free)
    }

    func testFreeLayoutRoundTripsAndOldFilesStillRead() throws {
        let free = AlbumSpreadLayout.free([AlbumFreeItem(cell: AlbumCell(photo: "a.jpg"), rect: CGRect(x: -40, y: 10, width: 120, height: 80))])
        let again = try JSONDecoder().decode(AlbumSpreadLayout.self, from: JSONEncoder().encode(free))
        XCTAssertEqual(again, free)
        let grid = document(6).spreads[0].layout
        XCTAssertEqual(try JSONDecoder().decode(AlbumSpreadLayout.self, from: JSONEncoder().encode(grid)), grid)
    }

    func testFreeMoveSnapsToTrimAndOtherFrames() {
        let a = AlbumFreeItem(cell: AlbumCell(photo: "a.jpg"), rect: CGRect(x: 50, y: 50, width: 100, height: 60))
        let b = AlbumFreeItem(cell: AlbumCell(photo: "b.jpg"), rect: CGRect(x: 200, y: 50, width: 80, height: 60))
        let layout = AlbumSpreadLayout.free([a, b])
        // A 2 mm del corte por la izquierda: se pega al 0.
        let moved = layout.snappingMove(a.cell.id, rect: CGRect(x: 2, y: 120, width: 100, height: 60), spec: spec, threshold: 3)
        XCTAssertEqual(moved.rect.minX, 0, accuracy: 0.001)
        XCTAssertEqual(moved.snap.x, 0)
        // Su borde derecho a 1 mm del izquierdo de la otra: se pegan.
        let near = layout.snappingMove(a.cell.id, rect: CGRect(x: 99, y: 123, width: 100, height: 60), spec: spec, threshold: 3)
        XCTAssertEqual(near.rect.maxX, 200, accuracy: 0.001)
        // Sin imán no se mueve nada.
        let free = layout.snappingMove(a.cell.id, rect: CGRect(x: 2, y: 123, width: 100, height: 60), spec: spec, threshold: 0)
        XCTAssertEqual(free.rect.minX, 2, accuracy: 0.001)
    }

    func testFreeResizeKeepsAspectUnlessAsked() {
        let item = AlbumFreeItem(cell: AlbumCell(photo: "a.jpg"), rect: CGRect(x: 100, y: 100, width: 90, height: 60))
        let layout = AlbumSpreadLayout.free([item])
        // Desde la esquina de abajo a la derecha, con proporción: 3:2 y la esquina contraria quieta.
        let kept = layout.resizingFree(item.cell.id, from: item.rect, handle: .bottomRight, to: CGPoint(x: 280, y: 200),
                                       keepAspect: true, spec: spec, threshold: 0).rect
        XCTAssertEqual(kept.origin, item.rect.origin)
        XCTAssertEqual(kept.width / kept.height, 1.5, accuracy: 0.001)
        XCTAssertEqual(kept.width, 180, accuracy: 0.001)
        // Sin proporción (Mayús): llega justo al punto.
        let stretched = layout.resizingFree(item.cell.id, from: item.rect, handle: .bottomRight, to: CGPoint(x: 280, y: 200),
                                            keepAspect: false, spec: spec, threshold: 0).rect
        XCTAssertEqual(stretched, CGRect(x: 100, y: 100, width: 180, height: 100))
        // Desde el lado izquierdo con proporción: el alto acompaña, centrado.
        let side = layout.resizingFree(item.cell.id, from: item.rect, handle: .left, to: CGPoint(x: 70, y: 0),
                                       keepAspect: true, spec: spec, threshold: 0).rect
        XCTAssertEqual(side.width, 120, accuracy: 0.001)
        XCTAssertEqual(side.height, 80, accuracy: 0.001)
        XCTAssertEqual(side.midY, item.rect.midY, accuracy: 0.001)
        // Nunca más pequeño que el mínimo.
        let tiny = layout.resizingFree(item.cell.id, from: item.rect, handle: .bottomRight, to: CGPoint(x: 0, y: 0),
                                       keepAspect: false, spec: spec, threshold: 0).rect
        XCTAssertEqual(tiny.width, AlbumSpreadLayout.minFreeMM, accuracy: 0.001)
    }

    func testFreeStackingAddingAndRemoving() {
        let a = AlbumFreeItem(cell: AlbumCell(photo: "a.jpg"), rect: CGRect(x: 0, y: 0, width: 50, height: 50))
        let b = AlbumFreeItem(cell: AlbumCell(photo: "b.jpg"), rect: CGRect(x: 20, y: 20, width: 50, height: 50))
        var layout = AlbumSpreadLayout.free([a, b])
        layout = layout.reordering(a.cell.id, toFront: true)
        XCTAssertEqual(layout.cells.map(\.photo), ["b.jpg", "a.jpg"])
        layout = layout.reordering(a.cell.id, toFront: false)
        XCTAssertEqual(layout.cells.map(\.photo), ["a.jpg", "b.jpg"])
        // Una foto nueva: un cuarto de página, con su proporción, centrada donde se suelta y encima.
        layout = layout.addingFreePhoto("c.jpg", aspect: 1.5, at: CGPoint(x: 400, y: 150), spec: spec)
        let added = layout.freeItems.last!
        XCTAssertEqual(added.cell.photo, "c.jpg")
        XCTAssertEqual(added.rect.width * added.rect.height, 300 * 300 / 4, accuracy: 0.5)
        XCTAssertEqual(added.rect.width / added.rect.height, 1.5, accuracy: 0.001)
        XCTAssertEqual(added.rect.midX, 400, accuracy: 0.001)
        // Quitar una foto se lleva su marco.
        let removed = layout.removing(b.cell.id)
        XCTAssertEqual(removed?.displaced, "b.jpg")
        XCTAssertEqual(removed?.layout.cells.map(\.photo), ["a.jpg", "c.jpg"])
    }

    func testFreeFrameOutsideTheSpreadIsFlaggedAndNotStretchedToBleed() {
        let face = CGRect(x: 0.1, y: 0.4, width: 0.1, height: 0.1)
        let info = ["a.jpg": AlbumPhotoInfo(aspect: 1.5, captureDate: start, faces: [face])]
        // Medio marco fuera por la izquierda: la cara cae fuera del pliego.
        let item = AlbumFreeItem(cell: AlbumCell(photo: "a.jpg"), rect: CGRect(x: -60, y: 50, width: 120, height: 80))
        var bleed = spec
        bleed.fullBleed = true
        let layout = AlbumSpreadLayout.free([item])
        // A sangre no se alarga: está donde se ha puesto.
        XCTAssertEqual(layout.drawRects(bleed)[0].rect, item.rect)
        XCTAssertEqual(AlbumExport.faceRisk(cell: item.cell, rect: item.rect, spec: spec, info: info), .cut)
    }

    func testFreeCornerResizeSnapsTheBottomToTheTrim() {
        // Un marco 3:2 que crece desde la esquina de abajo a la derecha; el ancho manda, pero el borde
        // de abajo queda a 1,5 mm del corte (300): se pega al corte y el ancho se ajusta.
        let item = AlbumFreeItem(cell: AlbumCell(photo: "a.jpg"), rect: CGRect(x: 0, y: 0, width: 300, height: 200))
        let layout = AlbumSpreadLayout.free([item])
        let result = layout.resizingFree(item.cell.id, from: item.rect, handle: .bottomRight, to: CGPoint(x: 447.75, y: 250),
                                         keepAspect: true, spec: spec, threshold: 3)
        XCTAssertEqual(result.rect.maxY, 300, accuracy: 0.001)
        XCTAssertEqual(result.rect.width / result.rect.height, 1.5, accuracy: 0.001)
        XCTAssertEqual(result.snap.y, 300)
        XCTAssertNil(result.snap.x)
        // Desde el lado de abajo, también.
        let side = layout.resizingFree(item.cell.id, from: item.rect, handle: .bottom, to: CGPoint(x: 0, y: 298.5),
                                       keepAspect: true, spec: spec, threshold: 3)
        XCTAssertEqual(side.rect.maxY, 300, accuracy: 0.001)
    }

    func testEmptyFreeSpreadSurvivesTheRelayout() {
        // Un álbum con su primer pliego libre y aún vacío: al repartir las fotos, ese pliego sigue
        // ahí (libre y vacío) y las fotos van a los de detrás. Sin candado: lo libre siempre es a
        // mano y el reparto no lo toca (el candado lo pone solo el usuario).
        var doc = document(8)
        doc.spreads.insert(AlbumSpread(layout: .free([])), at: 0)
        let spreads = AlbumAutoLayout.redistribute(doc)
        XCTAssertTrue(spreads[0].layout.isFree)
        XCTAssertTrue(spreads[0].photos.isEmpty)
        XCTAssertEqual(spreads.dropFirst().flatMap(\.photos), doc.photos)
    }

    // MARK: - Mover columnas y filas

    /// El caso del usuario: vertical | (dos horizontales apiladas) | vertical | vertical.
    private func columnsLayout() -> (layout: AlbumSpreadLayout, ids: [String: UUID]) {
        let cells = ["v1", "h1", "h2", "v2", "v3"].map { AlbumCell(photo: $0) }
        let ids = Dictionary(uniqueKeysWithValues: cells.map { ($0.photo!, $0.id) })
        let node = AlbumNode.split(axis: .columns, fractions: [3, 4, 2, 2], children: [
            .cell(cells[0]),
            .split(axis: .rows, fractions: [1, 1], children: [.cell(cells[1]), .cell(cells[2])]),
            .cell(cells[3]), .cell(cells[4]),
        ])
        return (.full(AlbumBlock(node: node)), ids)
    }

    /// Las fotos de izquierda a derecha y de arriba abajo, y el ancho de cada columna.
    private func columns(_ layout: AlbumSpreadLayout) -> (photos: [String], widths: [Double]) {
        guard case .full(let block) = layout, case .split(_, let fractions, let children) = block.node else { return ([], []) }
        let total = fractions.reduce(0, +)
        return (children.map { $0.cells.compactMap(\.photo).joined(separator: "+") }, fractions.map { $0 / total })
    }

    func testMovingAColumnTakesItsWidthAndItsStack() {
        let (layout, ids) = columnsLayout()
        // La vertical de la izquierda, una columna a la derecha: detrás de las horizontales.
        let moved = layout.movingBranch(of: ids["v1"]!, axis: .columns, step: 1)!
        XCTAssertEqual(columns(moved).photos, ["h1+h2", "v1", "v2", "v3"])
        XCTAssertEqual(columns(moved).widths, [4.0 / 11, 3.0 / 11, 2.0 / 11, 2.0 / 11])
        // Una horizontal mueve su columna entera (con las dos apiladas).
        let stack = layout.movingBranch(of: ids["h2"]!, axis: .columns, step: -1)!
        XCTAssertEqual(columns(stack).photos, ["h1+h2", "v1", "v2", "v3"])
        // Mover su fila la sube dentro de su columna.
        let row = layout.movingBranch(of: ids["h2"]!, axis: .rows, step: -1)!
        XCTAssertEqual(columns(row).photos, ["v1", "h2+h1", "v2", "v3"])
        // No hay hacia dónde.
        XCTAssertNil(layout.movingBranch(of: ids["v1"]!, axis: .columns, step: -1))
        XCTAssertNil(layout.movingBranch(of: ids["v1"]!, axis: .rows, step: 1))
    }

    func testOptionDragSwapsWholeColumnsOrPages() {
        let (layout, ids) = columnsLayout()
        // La vertical sobre una horizontal: se cambian sus columnas enteras.
        let swapped = layout.swappingBranches(ids["v1"]!, ids["h1"]!)!
        XCTAssertEqual(columns(swapped).photos, ["h1+h2", "v1", "v2", "v3"])
        // Dos de la misma columna apilada: se cambian sus filas.
        let rows = layout.swappingBranches(ids["h1"]!, ids["h2"]!)!
        XCTAssertEqual(columns(rows).photos, ["v1", "h2+h1", "v2", "v3"])
        // Página a página, una en cada página: se cambian las páginas.
        let a = AlbumCell(photo: "a"), b = AlbumCell(photo: "b")
        let pages = AlbumSpreadLayout.pages(left: AlbumBlock(node: .cell(a)), right: AlbumBlock(node: .cell(b)))
        XCTAssertEqual(pages.swappingBranches(a.id, b.id)?.cells.map(\.photo), ["b", "a"])
    }

    func testGridsCoverEveryColumnSplit() {
        let grids = AlbumTemplates.grids(photos: 5)
        let names = Set(grids.map(\.name))
        XCTAssertTrue(names.isSuperset(of: ["2 + 1 + 1 + 1", "1 + 2 + 1 + 1", "1 + 1 + 1 + 2", "3 + 2", "1 + 1 + 1 + 1 + 1"]))
        XCTAssertTrue(grids.allSatisfy { $0.node.cells.count == 5 })
        // Columnas y filas de cada reparto: 13 formas de sumar 5 con partes de 1 a 3, por dos.
        XCTAssertEqual(grids.count, 26)
        XCTAssertEqual(AlbumTemplates.grids(photos: 1).count, 1)
    }

    func testAllTemplatesJoinGridsAndCollageForEveryCount() {
        for count in 1...12 {
            let all = AlbumTemplates.all(photos: count)
            XCTAssertFalse(all.isEmpty, "\(count) fotos")
            XCTAssertTrue(all.allSatisfy { $0.node.cells.count == count })
            XCTAssertEqual(Set(all.map(\.id)).count, all.count, "sin repetidas")
            XCTAssertGreaterThanOrEqual(all.count, AlbumTemplates.grids(photos: count).count)
        }
    }

    // MARK: - Separación entre fotos

    func testGapComesFromTheAlbumOrTheSpread() throws {
        let node = AlbumNode.split(axis: .columns, fractions: [1, 1], children: [.cell(AlbumCell(photo: "a")), .cell(AlbumCell(photo: "b"))])
        let layout = AlbumSpreadLayout.pages(left: AlbumBlock(node: node), right: nil)
        // Con 4 mm (lo de siempre), la segunda empieza 4 mm después de la primera.
        let four = layout.cellRects(spec).map(\.rect)
        XCTAssertEqual(four[1].minX - four[0].maxX, 4, accuracy: 0.001)
        // Sin separación: pegadas, y las de borde siguen en el margen.
        var none = spec
        none.gapMM = 0
        let zero = layout.cellRects(none).map(\.rect)
        XCTAssertEqual(zero[1].minX, zero[0].maxX, accuracy: 0.001)
        XCTAssertEqual(zero[0].minX, four[0].minX, accuracy: 0.001)
        XCTAssertEqual(zero[1].maxX, four[1].maxX, accuracy: 0.001)
        // El pliego manda sobre el álbum.
        var spread = AlbumSpread(layout: layout)
        spread.gapMM = 1.5
        XCTAssertEqual(spec.forSpread(spread).gapMM, 1.5)
        // Lo de antes se lee con 4 mm, y lo nuevo se guarda.
        let old = try JSONDecoder().decode(AlbumSpec.self, from: Data(#"{"pageWidthMM":300}"#.utf8))
        XCTAssertEqual(old.gapMM, 4)
        XCTAssertEqual(try JSONDecoder().decode(AlbumSpread.self, from: JSONEncoder().encode(spread)).gapMM, 1.5)
    }

    func testTemplatesThatFitThePhotosComeFirst() {
        // El caso del usuario: vertical, dos apaisadas, dos verticales, en el pliego entero.
        let aspects: [Double?] = [2.0 / 3, 1.5, 1.5, 2.0 / 3, 2.0 / 3]
        let zone = spec.spreadContent
        let sorted = AlbumTemplates.sorted(AlbumTemplates.all(photos: 5), aspects: aspects, zone: zone, gap: 4)
        XCTAssertEqual(sorted.count, AlbumTemplates.all(photos: 5).count)
        // La primera deja cada foto en una casilla de su orientación.
        let first = sorted[0].node.cellRects(in: zone, gap: 4).map { $0.rect.width / $0.rect.height }
        for (photo, cell) in zip(aspects.compactMap { $0 }, first) {
            XCTAssertFalse(photo < 0.9 && cell > 1.1, "vertical en casilla apaisada")
            XCTAssertFalse(photo > 1.1 && cell < 0.9, "apaisada en casilla vertical")
        }
        // Sin datos de las fotos, el orden no cambia.
        let none = AlbumTemplates.sorted(AlbumTemplates.all(photos: 5), aspects: [nil, nil, nil, nil, nil], zone: zone, gap: 4)
        XCTAssertEqual(none.map(\.id), AlbumTemplates.all(photos: 5).map(\.id))
    }

    // MARK: - Mantener las proporciones de las fotos

    func testPrintRatioLadder() {
        XCTAssertEqual(AlbumPrintRatios.ladder(for: 2.0 / 3)[0], 2.0 / 3, accuracy: 0.0001)
        // Una 16:9 no está en la lista: empieza por 3:2 (sin cambiar de orientación).
        XCTAssertEqual(AlbumPrintRatios.ladder(for: 16.0 / 9)[0], 1.5, accuracy: 0.0001)
        XCTAssertEqual(AlbumPrintRatios.ladder(for: 1.5).count, 5)
        XCTAssertEqual(AlbumPrintRatios.rank(of: 5.0 / 4, for: 1.5), 2)
        XCTAssertNil(AlbumPrintRatios.rank(of: 2.2, for: 1.5))
    }

    func testKeepingPrintRatiosLeavesMostCellsExactAndFillsTheSpread() {
        // El caso del usuario: 20 × 20 a sangre, dos verticales 2:3 y dos apaisadas 3:2. Con
        // «Estirar» (llenar aunque una vertical quede cuadrada); sin él, no llenaría así.
        var spec = AlbumSpec(pageWidthMM: 200, pageHeightMM: 200, bleedMM: 3, safetyMM: 5, spineMM: 10, fullBleed: true)
        spec.keepPrintRatios = true
        spec.stretch = [.full, .left, .right]
        let photos = [photo("a", 2.0 / 3, at: 0), photo("b", 2.0 / 3, at: 10), photo("c", 1.5, at: 20), photo("d", 1.5, at: 30)]
        let spread = AlbumAutoLayout.bestSpread(photos, spec: spec).spread
        let aspects = Dictionary(uniqueKeysWithValues: photos.map { ($0.name, $0.info.aspect) })
        let rects = spread.layout.cellRects(spec)
        XCTAssertEqual(rects.count, 4)
        let exact = rects.filter { entry in
            guard let photo = entry.cell.photo, let aspect = aspects[photo] else { return false }
            return AlbumPrintRatios.rank(of: entry.rect.width / entry.rect.height, for: aspect) != nil
        }
        XCTAssertGreaterThanOrEqual(exact.count, 3, "casi todas en su proporción de copia")
        // Lleno: lo que ocupan las casillas más los huecos es todo el pliego.
        let area = rects.map { $0.rect.width * $0.rect.height }.reduce(0, +)
        XCTAssertGreaterThan(area, 400 * 200 * 0.93)
        // Ninguna foto cambia de orientación.
        for entry in rects {
            guard let photo = entry.cell.photo, let aspect = aspects[photo] else { continue }
            XCTAssertEqual(aspect > 1, entry.rect.width > entry.rect.height, photo)
        }
        // Y sin la opción, el reparto es el de siempre.
        spec.keepPrintRatios = false
        XCTAssertEqual(AlbumAutoLayout.bestSpread(photos, spec: spec).spread.layout.cellRects(spec).count, 4)
    }

    func testPrintRatioSolveRespectsTheGap() {
        // Dos fotos 2:3 en columnas en una zona de 100 × 100 con 4 mm de hueco: la primera 2:3 exacta
        // y la segunda se lleva lo que sobra.
        let a = AlbumCell(photo: "a"), b = AlbumCell(photo: "b")
        let node = AlbumNode.split(axis: .columns, fractions: [1, 1], children: [.cell(a), .cell(b)])
        let zone = CGRect(x: 0, y: 0, width: 100, height: 100)
        let variants = AlbumPrintRatios.variants(of: node, aspects: [2.0 / 3, 2.0 / 3], in: zone, gap: 4, minSize: 10)
        XCTAssertEqual(variants.count, 2)
        let rects = variants[1].node.cellRects(in: zone, gap: 4).map(\.rect)
        XCTAssertEqual(rects[0].width / rects[0].height, 2.0 / 3, accuracy: 0.001)
        XCTAssertEqual(rects[1].maxX, 100, accuracy: 0.001)
        XCTAssertEqual(rects[1].minX - rects[0].maxX, 4, accuracy: 0.001)
    }

    // MARK: - Mantener las proporciones al ajustar y con plantillas

    /// Un álbum de 20 × 20 con «mantener las proporciones» y estas fotos analizadas. Con
    /// `stretched` (lo de estos tests de antes), con «Estirar» en todas las partes.
    private func printRatioDocument(_ photos: [AlbumAutoLayout.Photo], stretched: Bool = true) -> (doc: AlbumDocument, spec: AlbumSpec) {
        var spec = AlbumSpec(pageWidthMM: 200, pageHeightMM: 200, bleedMM: 3, safetyMM: 5, spineMM: 10)
        spec.keepPrintRatios = true
        if stretched { spec.stretch = [.full, .left, .right] }
        var doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: photos.map(\.name))
        for p in photos { doc.info[p.name] = p.info }
        return (doc, spec)
    }

    private func aspect(_ rect: CGRect) -> Double { rect.width / rect.height }

    func testPrintFitKeepsTheGridAndFillsThePage() {
        // Una vertical 2:3 a la izquierda y dos 4:5 una encima de otra a la derecha.
        let (doc, spec) = printRatioDocument([photo("a", 2.0 / 3, at: 0), photo("b", 0.8, at: 10), photo("c", 0.8, at: 20)])
        let a = AlbumCell(photo: "a"), b = AlbumCell(photo: "b"), c = AlbumCell(photo: "c")
        let block = AlbumBlock(node: .split(axis: .columns, fractions: [1, 1],
                                            children: [.cell(a), .split(axis: .rows, fractions: [1, 1], children: [.cell(b), .cell(c)])]))
        let fitted = try! XCTUnwrap(AlbumAutoLayout.printFitted(block, place: .left, document: doc, spec: spec))
        // Misma rejilla: mismas casillas en el mismo orden, la derecha sigue en filas.
        XCTAssertEqual(fitted.cells.map(\.id), [a.id, b.id, c.id])
        guard case .split(.columns, _, let children) = fitted.node, case .split(.rows, _, _) = children[1] else {
            return XCTFail("ha cambiado la forma de la rejilla")
        }
        // Todas menos una en su proporción de copia, y la página llena.
        let content = spec.pageContent(.left)
        let rects = fitted.cellRects(in: content, gap: spec.gapMM)
        let exact = rects.filter { entry in
            let photo = doc.info[entry.cell.photo!]!.aspect
            return abs(log(aspect(entry.rect) / AlbumPrintRatios.ladder(for: photo)[0])) < 0.001
        }
        XCTAssertGreaterThanOrEqual(exact.count, 2)
        let bounds = rects.map(\.rect).reduce(CGRect.null) { $0.union($1) }
        XCTAssertEqual(bounds.width, content.width, accuracy: 0.01)
        XCTAssertEqual(bounds.height, content.height, accuracy: 0.01)
    }

    func testPrintFitAdaptsThePhotoThatLosesLeast() {
        // Dos verticales en columnas: no caben las dos en 2:3, una se estrecha. La de la cara
        // grande perdería parte de ella; la otra no tiene caras, así que se adapta esa.
        let (doc, spec) = printRatioDocument([photo("a", 2.0 / 3, at: 0, faces: [0.7]), photo("b", 2.0 / 3, at: 10)])
        let a = AlbumCell(photo: "a"), b = AlbumCell(photo: "b")
        let block = AlbumBlock(node: .split(axis: .columns, fractions: [1, 1], children: [.cell(a), .cell(b)]))
        let fitted = try! XCTUnwrap(AlbumAutoLayout.printFitted(block, place: .left, document: doc, spec: spec))
        let rects = fitted.cellRects(in: spec.pageContent(.left), gap: spec.gapMM)
        XCTAssertEqual(aspect(rects[0].rect), 2.0 / 3, accuracy: 0.001, "la de la cara, entera")
        XCTAssertLessThan(aspect(rects[1].rect), 0.6)
    }

    func testPrintFitTreatsEmptyCellsAsLandscape() {
        // Dos casillas vacías una encima de otra: una queda 3:2 y la otra llena lo que sobra.
        let (doc, spec) = printRatioDocument([])
        let block = AlbumBlock(node: .split(axis: .rows, fractions: [1, 1], children: [.cell(AlbumCell(photo: nil)), .cell(AlbumCell(photo: nil))]))
        let fitted = try! XCTUnwrap(AlbumAutoLayout.printFitted(block, place: .left, document: doc, spec: spec))
        let rects = fitted.cellRects(in: spec.pageContent(.left), gap: spec.gapMM)
        XCTAssertEqual(rects.filter { abs(aspect($0.rect) - 1.5) < 0.001 }.count, 1)
        XCTAssertTrue(fitted.cells.allSatisfy { $0.photo == nil })
    }

    func testPrintFitGivesUpWhenItDoesNotFitOrIsOff() {
        // Seis verticales en una fila: con 2:3 ya no queda sitio para la que se adapta.
        var (doc, spec) = printRatioDocument((0..<6).map { photo("p\($0)", 2.0 / 3, at: Double($0) * 10) })
        let cells = (0..<6).map { AlbumCell(photo: "p\($0)") }
        let block = AlbumBlock(node: .split(axis: .columns, fractions: Array(repeating: 1, count: 6), children: cells.map { .cell($0) }))
        XCTAssertNil(AlbumAutoLayout.printFitted(block, place: .left, document: doc, spec: spec))
        // Sin la opción, nunca.
        let pair = AlbumBlock(node: .split(axis: .columns, fractions: [1, 1], children: [.cell(cells[0]), .cell(cells[1])]))
        XCTAssertNotNil(AlbumAutoLayout.printFitted(pair, place: .left, document: doc, spec: spec))
        spec.keepPrintRatios = false
        doc.spec = spec
        XCTAssertNil(AlbumAutoLayout.printFitted(pair, place: .left, document: doc, spec: spec))
    }

    func testPrintFitWholeSpreadPageByPage() {
        // Página a página: cada una por su cuenta; la página en blanco se queda en blanco.
        let (doc, spec) = printRatioDocument([photo("a", 1.5, at: 0), photo("b", 1.5, at: 10)])
        let left = AlbumBlock(node: .split(axis: .rows, fractions: [1, 1], children: [.cell(AlbumCell(photo: "a")), .cell(AlbumCell(photo: "b"))]))
        let fitted = try! XCTUnwrap(AlbumAutoLayout.printFitted(.pages(left: left, right: nil), document: doc, spec: spec))
        guard case .pages(let l, let r) = fitted else { return XCTFail("ya no va página a página") }
        XCTAssertNotNil(l)
        XCTAssertNil(r)
        let rects = fitted.cellRects(spec)
        XCTAssertEqual(rects.filter { abs(aspect($0.rect) - 1.5) < 0.001 }.count, 1)
        // Un pliego libre no se ajusta.
        XCTAssertNil(AlbumAutoLayout.printFitted(.free([]), document: doc, spec: spec))
    }

    func testPrintFitRefusesStripsAndFlippedPhotos() {
        XCTAssertTrue(AlbumPrintRatios.isReasonable(cell: 0.81, photo: 2.0 / 3))
        XCTAssertFalse(AlbumPrintRatios.isReasonable(cell: 6.5, photo: 2.0 / 3), "vertical tumbada")
        XCTAssertFalse(AlbumPrintRatios.isReasonable(cell: 16, photo: 1.5), "apaisada hecha una tira")
        // El caso de la captura: plantilla «1 arriba + 2 abajo» en un pliego de 30 × 30 con dos
        // apaisadas y una vertical. La de arriba solo podría adaptarse como una tira: se queda la
        // plantilla tal cual. Con «2 a la izquierda + 1 a la derecha» sí se ajusta.
        var (doc, spec) = printRatioDocument([photo("a", 1.5, at: 0), photo("b", 1.5, at: 10), photo("c", 2.0 / 3, at: 20)])
        spec.pageWidthMM = 300
        spec.pageHeightMM = 300
        doc.spec = spec
        let templates = AlbumTemplates.all(photos: 3)
        let rows = templates.first { $0.id == "grid-rows-1 + 2" }!, columns = templates.first { $0.id == "grid-columns-1 + 2" }!
        XCTAssertNil(AlbumAutoLayout.printFitted(AlbumBlock(node: rows.node(with: ["a", "b", "c"])), place: .full, document: doc, spec: spec))
        let fitted = try! XCTUnwrap(AlbumAutoLayout.printFitted(AlbumBlock(node: columns.node(with: ["a", "b", "c"])), place: .full, document: doc, spec: spec))
        let aspects = fitted.cellRects(in: spec.spreadContent, gap: spec.gapMM).map { aspect($0.rect) }
        XCTAssertEqual(aspects.filter { abs($0 - 1.5) < 0.001 }.count, 2)
    }

    func testWithoutStretchTheGridKeepsEveryRatioAndIsCentered() {
        // El caso de la captura: «1 arriba + 2 abajo» con dos apaisadas y una vertical en 30 × 30.
        // Estirada, la de arriba sería una tira; sin estirar, todas con su proporción y la rejilla
        // centrada con blanco a los lados.
        var (doc, spec) = printRatioDocument([photo("a", 1.5, at: 0), photo("b", 1.5, at: 10), photo("c", 2.0 / 3, at: 20)], stretched: false)
        spec.pageWidthMM = 300
        spec.pageHeightMM = 300
        doc.spec = spec
        let rows = AlbumTemplates.all(photos: 3).first { $0.id == "grid-rows-1 + 2" }!
        let fitted = try! XCTUnwrap(AlbumAutoLayout.printFitted(AlbumBlock(node: rows.node(with: ["a", "b", "c"])), place: .full, document: doc, spec: spec))
        let content = spec.spreadContent
        for entry in fitted.cellRects(in: content, gap: spec.gapMM) {
            let photo = doc.info[entry.cell.photo!]!.aspect
            XCTAssertEqual(aspect(entry.rect), AlbumPrintRatios.ladder(for: photo)[0], accuracy: 0.01, "\(entry.cell.photo!) con su proporción")
        }
        // Centrada: el mismo blanco a cada lado, y llena a lo alto o a lo ancho.
        let frame = fitted.frame(in: content)
        XCTAssertEqual(frame.minX - content.minX, content.maxX - frame.maxX, accuracy: 0.01)
        XCTAssertEqual(frame.minY - content.minY, content.maxY - frame.maxY, accuracy: 0.01)
        XCTAssertTrue(abs(frame.width - content.width) < 0.01 || abs(frame.height - content.height) < 0.01)
        // Con «Estirar», como antes: no cabe sin hacer una tira.
        spec.stretch = [.full]
        XCTAssertNil(AlbumAutoLayout.printFitted(AlbumBlock(node: rows.node(with: ["a", "b", "c"])), place: .full, document: doc, spec: spec))
    }

    func testWithoutStretchItStillFillsWhenThePhotoAdaptsLittle() {
        // Dos verticales 2:3 en columnas en una página apaisada de 30 × 20: la que se adapta queda
        // algo más ancha (un 26 %, dentro del límite), así que sigue llenando la página entera.
        var (doc, spec) = printRatioDocument([photo("a", 2.0 / 3, at: 0), photo("b", 2.0 / 3, at: 10)], stretched: false)
        spec.pageWidthMM = 300
        doc.spec = spec
        let block = AlbumBlock(node: .split(axis: .columns, fractions: [1, 1], children: [.cell(AlbumCell(photo: "a")), .cell(AlbumCell(photo: "b"))]))
        let fitted = try! XCTUnwrap(AlbumAutoLayout.printFitted(block, place: .left, document: doc, spec: spec))
        XCTAssertEqual(fitted.area, AlbumBlock.wholeArea, "llena la página")
    }

    func testWithoutStretchNoAlternativeMakesAStrip() {
        // El caso del usuario: hoja entera de 20 × 20 con una vertical y tres apaisadas. Sin
        // «Estirar», ninguna de las otras composiciones aleja una foto más del límite (o, si no
        // llena, va a su tamaño natural); con «Estirar», sí puede haber alguna.
        let (doc, spec) = printRatioDocument([photo("a", 2.0 / 3, at: 0), photo("b", 1.5, at: 10), photo("c", 1.5, at: 20), photo("d", 1.5, at: 30)],
                                             stretched: false)
        var spread = AlbumSpread(layout: .full(AlbumBlock(node: .split(axis: .columns, fractions: [1, 1, 1, 1],
                                                                       children: ["a", "b", "c", "d"].map { .cell(AlbumCell(photo: $0)) }))))
        spread.division = .whole
        let options = AlbumAutoLayout.alternatives(for: spread, document: doc, spec: spec, limit: 400)
        XCTAssertFalse(options.isEmpty)
        for layout in options {
            for entry in layout.cellRects(spec) {
                let photo = doc.info[entry.cell.photo!]!.aspect
                XCTAssertTrue(AlbumPrintRatios.isReasonable(cell: entry.rect.width / entry.rect.height, photo: photo,
                                                            factor: AlbumPrintRatios.keepAdaptFactor + 0.01),
                              "\(entry.cell.photo!) demasiado lejos de su proporción")
            }
        }
    }

    func testStretchIsReadFromTheSpreadAndNotSavedWithTheSpec() throws {
        var spread = AlbumSpread()
        spread.stretch = [.left]
        let spec = AlbumSpec().forSpread(spread)
        XCTAssertEqual(spec.stretch, [.left])
        // Las medidas se guardan sin él; el pliego, con él.
        let saved = String(data: try JSONEncoder().encode(spec), encoding: .utf8)!
        XCTAssertFalse(saved.contains("stretch"))
        let again = try JSONDecoder().decode(AlbumSpread.self, from: JSONEncoder().encode(spread))
        XCTAssertEqual(again.stretch, [.left])
        // Un pliego de antes se lee sin nada estirado.
        let old = try JSONDecoder().decode(AlbumSpread.self, from: Data(#"{"id":"\#(UUID().uuidString)"}"#.utf8))
        XCTAssertNil(old.stretch)
    }

    // MARK: - Lista del panel de fotos (carpeta + tira)

    func testPhotoListStartsByNameAndKeepsOldAlbumsOrder() {
        // Álbum nuevo: todo por nombre (como Finder: la 2 antes que la 10).
        XCTAssertEqual(AlbumOrder.list(order: [], photos: [], folder: ["f10.jpg", "f2.jpg", "f1.jpg"]),
                       ["f1.jpg", "f2.jpg", "f10.jpg"])
        // Álbum de antes (sin `order`): la tira manda y las de fuera van por nombre entre ellas.
        let list = AlbumOrder.list(order: [], photos: ["c", "a"], folder: ["a", "b", "c", "d"])
        XCTAssertEqual(list.filter { ["a", "c"].contains($0) }, ["c", "a"])
        XCTAssertEqual(Set(list), ["a", "b", "c", "d"])
        XCTAssertEqual(list.last, "d")
    }

    func testPhotoListFollowsTheStripAndLeavesOthersInPlace() {
        // b y d están fuera del álbum, cada una detrás de una foto del álbum.
        let order = ["a", "b", "c", "d", "e"]
        // Al intercambiar a y e en la tira, b sigue a la a y d a la c.
        XCTAssertEqual(AlbumOrder.list(order: order, photos: ["e", "c", "a"], folder: order), ["e", "c", "d", "a", "b"])
        // Una foto que sale del álbum se queda donde estaba.
        XCTAssertEqual(AlbumOrder.list(order: order, photos: ["a", "e"], folder: order), order)
        // Las que ya no están en la carpeta desaparecen; las nuevas entran por nombre.
        XCTAssertEqual(AlbumOrder.list(order: order, photos: ["a", "c", "e"], folder: ["a", "c", "cc", "e"]), ["a", "c", "cc", "e"])
    }

    func testPhotoListMapsPlacesToTheStrip() {
        let list = ["a", "b", "c", "d", "e"], photos = ["a", "c", "e"]
        // Al meter la d entra detrás de la c (sitio 2 de la tira).
        XCTAssertEqual(AlbumOrder.stripIndex(of: "d", in: list, photos: photos), 2)
        XCTAssertEqual(AlbumOrder.stripIndex(of: "zz", in: list, photos: photos), 3)
        // El hueco delante de la d en la lista es el hueco delante de la e en la tira.
        XCTAssertEqual(AlbumOrder.stripGap(3, in: list, photos: photos), 2)
        XCTAssertEqual(AlbumOrder.stripGap(0, in: list, photos: photos), 0)
        XCTAssertEqual(AlbumOrder.stripGap(5, in: list, photos: photos), 3)
    }

    func testPhotoListSortingKeepsFixedPhotos() {
        // La «b» está en un pliego con candado: no se mueve de su sitio en la tira.
        let list = ["d", "b", "c", "a", "x"], photos = ["d", "b", "c", "a"]
        let byName = AlbumOrder.sorted(list, photos: photos, fixed: ["b"])
        XCTAssertEqual(byName.photos, ["a", "b", "c", "d"])
        XCTAssertEqual(byName.list.filter { $0 != "x" }, byName.photos)
        // Por fecha: la «x» (fuera del álbum) también se ordena.
        let dates = ["a": 4.0, "b": 1.0, "c": 3.0, "d": 2.0, "x": 0.0]
        let byDate = AlbumOrder.sorted(list, photos: photos, fixed: [], date: { Date(timeIntervalSince1970: dates[$0]!) })
        XCTAssertEqual(byDate.photos, ["b", "d", "c", "a"])
        XCTAssertEqual(byDate.list, ["x", "b", "d", "c", "a"])
    }

    func testAlbumDocumentReadsOldFilesWithoutOrder() throws {
        var doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: ["a", "b"])
        doc.order = ["a", "z", "b"]
        let data = try JSONEncoder().encode(doc)
        XCTAssertEqual(try JSONDecoder().decode(AlbumDocument.self, from: data).order, ["a", "z", "b"])
        // Uno guardado antes, sin el campo: lista vacía (se rehace al abrirlo).
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        json["order"] = nil
        let old = try JSONSerialization.data(withJSONObject: json)
        XCTAssertEqual(try JSONDecoder().decode(AlbumDocument.self, from: old).order, [])
    }

    // MARK: - De dónde salen las fotos (rutas)

    func testPhotoRefsAreRelativeInsideTheSessionAndFullOutside() {
        let session = URL(fileURLWithPath: "/Fotos/2026-11-15 Ana")
        let base = session.appendingPathComponent("JPG")
        // En la carpeta de JPG: solo el nombre (como en los álbumes de antes).
        XCTAssertEqual(AlbumPhotoRef.ref(for: base.appendingPathComponent("a.jpg"), base: base, root: session), "a.jpg")
        // En una subcarpeta o en otra carpeta de la sesión: ruta relativa.
        XCTAssertEqual(AlbumPhotoRef.ref(for: base.appendingPathComponent("Selección/b.jpg"), base: base, root: session), "Selección/b.jpg")
        XCTAssertEqual(AlbumPhotoRef.ref(for: session.appendingPathComponent("Álbum/Ana/Fotos añadidas/c.jpg"), base: base, root: session),
                       "../Álbum/Ana/Fotos añadidas/c.jpg")
        // Fuera de la sesión: la ruta completa.
        XCTAssertEqual(AlbumPhotoRef.ref(for: URL(fileURLWithPath: "/Otro/d.jpg"), base: base, root: session), "/Otro/d.jpg")
        // Y de vuelta al fichero.
        XCTAssertEqual(AlbumPhotoRef.url("../Álbum/Ana/x.jpg", base: base).path, "/Fotos/2026-11-15 Ana/Álbum/Ana/x.jpg")
        XCTAssertEqual(AlbumPhotoRef.url("/Otro/d.jpg", base: base).path, "/Otro/d.jpg")
        XCTAssertEqual(AlbumPhotoRef.displayName("Selección/b.jpg"), "b.jpg")
        XCTAssertTrue(AlbumPhotoRef.isLinked("/Otro/d.jpg"))
        XCTAssertFalse(AlbumPhotoRef.isLinked("Selección/b.jpg"))
    }

    func testPhotoListSortsByFileNameWhateverTheFolder() {
        XCTAssertTrue(AlbumOrder.byName("Selección/a2.jpg", "a10.jpg"))
        XCTAssertFalse(AlbumOrder.byName("b.jpg", "../Otra/a.jpg"))
    }

    func testAlbumDocumentFollowsTheFolderUnlessSaidOtherwise() throws {
        var doc = AlbumDocument(typeName: "Prueba", spec: spec)
        XCTAssertTrue(doc.listFollowsFolder)
        doc.listFollowsFolder = false
        let data = try JSONEncoder().encode(doc)
        XCTAssertFalse(try JSONDecoder().decode(AlbumDocument.self, from: data).listFollowsFolder)
        // Los de antes, sin el campo, siguen a la carpeta.
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        json["listFollowsFolder"] = nil
        XCTAssertTrue(try JSONDecoder().decode(AlbumDocument.self, from: JSONSerialization.data(withJSONObject: json)).listFollowsFolder)
        // Sin seguirla, la lista es la guardada (la carpeta no añade nada).
        XCTAssertEqual(AlbumOrder.list(order: ["b", "Sel/a"], photos: ["Sel/a"], folder: ["b", "Sel/a"]), ["b", "Sel/a"])
    }

    // MARK: - Fotos por página y otras composiciones de una página

    /// Un álbum con estas fotos analizadas (apaisadas, un minuto entre cada una), ya repartido.
    private func spreadDocument(_ count: Int) -> AlbumDocument {
        let names = (0..<count).map { "p\($0).jpg" }
        var doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: names)
        for (i, name) in names.enumerated() { doc.info[name] = AlbumPhotoInfo(aspect: 1.5, captureDate: start.addingTimeInterval(Double(i) * 60), faces: []) }
        doc.spreads = AlbumAutoLayout.redistribute(doc)
        return doc
    }

    func testRedistributeRespectsPhotosPerPage() {
        var doc = spreadDocument(12)
        // El segundo pliego: 5 fotos, 1 a la izquierda y 4 a la derecha.
        doc.spreads[1].manualCount = 5
        doc.spreads[1].leftCount = 1
        let after = AlbumAutoLayout.redistribute(doc, from: 1)
        guard case .pages(let left, let right) = after[1].layout else { return XCTFail("debería ir página a página") }
        XCTAssertEqual(left?.cells.count, 1)
        XCTAssertEqual(right?.cells.count, 4)
        XCTAssertEqual(after[1].leftCount, 1)
        XCTAssertEqual(after.flatMap(\.photos), doc.photos, "el orden de la tira no cambia")
        // Lo mismo a mano, con casillas: 2 a la izquierda y 3 a la derecha.
        let composed = AlbumAutoLayout.composed(after[1].photos, cells: 5, document: doc, leftCount: 2)
        guard case .pages(let l2, let r2) = composed else { return XCTFail("debería ir página a página") }
        XCTAssertEqual(l2?.cells.count, 2)
        XCTAssertEqual(r2?.cells.count, 3)
    }

    func testPageOptionsChangeOnlyThatPage() {
        let doc = spreadDocument(12)
        // Un pliego con 2 fotos a la izquierda y 3 a la derecha.
        let layout = AlbumAutoLayout.composed(Array(doc.photos.prefix(5)), cells: 5, document: doc, leftCount: 2)
        let spread = AlbumSpread(layout: layout)
        let options = AlbumAutoLayout.pageOptions(spread, side: .right, document: doc)
        XCTAssertGreaterThan(options.count, 1)
        guard case .pages(let left, let right) = layout else { return XCTFail("debería ir página a página") }
        for option in options {
            // Mismas fotos y en el mismo orden de lectura; la otra página, igual.
            XCTAssertEqual(option.cells.map(\.photo), right?.cells.map(\.photo))
            let changed = AlbumAutoLayout.replacingPage(layout, side: .right, with: option)
            guard case .pages(let newLeft, _) = changed else { return XCTFail("sigue página a página") }
            XCTAssertEqual(newLeft, left)
        }
        // Las casillas vacías siguen vacías.
        let empty = AlbumSpread(layout: AlbumAutoLayout.composed(Array(doc.photos.prefix(3)), cells: 5, document: doc, leftCount: 2))
        for option in AlbumAutoLayout.pageOptions(empty, side: .right, document: doc) {
            XCTAssertEqual(option.cells.filter { $0.photo == nil }.count, 2)
        }
        // Un pliego que cruza el lomo no tiene opciones de página.
        let full = AlbumSpread(layout: .full(AlbumBlock(node: .cell(AlbumCell(photo: doc.photos[0])))))
        XCTAssertTrue(AlbumAutoLayout.pageOptions(full, side: .left, document: doc).isEmpty)
    }

    func testSpineOptionsAndSplittingIntoPages() {
        let doc = spreadDocument(12)
        let options = AlbumAutoLayout.alternatives(for: doc.spreads[0], document: doc)
        let spine = AlbumAutoLayout.spineOptions(options)
        XCTAssertTrue(spine.allSatisfy { if case .full = $0 { return true }; return false })
        if let pages = AlbumAutoLayout.bestPages(options), case .pages = pages {} else { XCTFail("debería haber una página a página") }
    }

    // MARK: - Plantillas propias

    func testCompositionTemplateKeepsShapeAndTakesNewPhotos() throws {
        let doc = spreadDocument(12)
        let layout = AlbumAutoLayout.composed(Array(doc.photos.prefix(5)), cells: 5, document: doc, leftCount: 2)
        guard case .pages(_, let right?) = layout else { return XCTFail("debería ir página a página") }
        // Una página guardada: sin fotos, con su forma.
        let page = AlbumCompositionTemplate(name: "Tres", page: right, spec: spec)
        XCTAssertEqual(page.photoCount, 3)
        XCTAssertTrue(page.layout.cells.allSatisfy { $0.photo == nil })
        let applied = try XCTUnwrap(page.block(with: ["x", "y", nil]))
        XCTAssertEqual(applied.cells.map(\.photo), ["x", "y", nil])
        XCTAssertEqual(applied.cellRects(in: spec.pageContent(.left), gap: 4).map(\.rect),
                       right.cellRects(in: spec.pageContent(.left), gap: 4).map(\.rect), "misma forma")
        // Se guarda y se lee igual.
        let data = try JSONEncoder().encode(page)
        XCTAssertEqual(try JSONDecoder().decode(AlbumCompositionTemplate.self, from: data), page)
    }

    func testFreeTemplateAdaptsToAnotherSize() {
        let free = AlbumSpreadLayout.free([AlbumFreeItem(cell: AlbumCell(photo: "a"), rect: CGRect(x: 60, y: 30, width: 120, height: 90))])
        let template = AlbumCompositionTemplate(name: "Suelta", spread: free, spec: spec)
        // De un pliego de 600 × 300 a uno de 400 × 200: el marco, en proporción.
        let small = AlbumSpec(pageWidthMM: 200, pageHeightMM: 200)
        let layout = template.spreadLayout(with: ["b"], spec: small)
        XCTAssertEqual(layout.freeItems.first?.rect, CGRect(x: 40, y: 20, width: 80, height: 60))
        XCTAssertEqual(layout.freeItems.first?.cell.photo, "b")
    }

    func testAlbumTemplateAppliesCountsLayoutsAndOverflow() {
        let source = spreadDocument(12)
        let template = AlbumTemplate(name: "Boda", document: source)
        XCTAssertEqual(template.spreads.count, source.spreads.count)
        XCTAssertTrue(template.spreads.allSatisfy { $0.layout.cells.allSatisfy { $0.photo == nil } })
        // Otro álbum con más fotos: los pliegos de la plantilla, con sus números, y lo que sobra detrás.
        let target = spreadDocument(16)
        let result = template.apply(to: target)
        for (plan, spread) in zip(template.spreads, result.spreads) {
            XCTAssertEqual(spread.layout.cells.count, plan.layout.cells.count)
            XCTAssertFalse(spread.locked, "el candado lo pone solo el usuario")
        }
        XCTAssertGreaterThan(result.spreads.count, template.spreads.count, "las fotos que sobran, en pliegos nuevos")
        XCTAssertEqual(Set(result.spreads.flatMap(\.photos)), Set(target.photos))
        XCTAssertEqual(result.photos, result.spreads.flatMap(\.photos))
        // Con menos fotos: los últimos pliegos, con su composición y vacíos.
        let few = spreadDocument(4)
        let short = template.apply(to: few)
        XCTAssertEqual(short.spreads.count, template.spreads.count)
        XCTAssertTrue(short.spreads.last?.photos.isEmpty ?? false)
        XCTAssertEqual(short.spreads.last?.layout.cells.count, template.spreads.last?.layout.cells.count)
        // Un álbum recién creado desde la plantilla (pliegos vacíos): al aplicarla con fotos, esos
        // pliegos se rellenan, no se saltan.
        var created = spreadDocument(12)
        created.spreads = template.apply(to: AlbumDocument(typeName: "Prueba", spec: spec)).spreads
        XCTAssertTrue(created.spreads.allSatisfy { !$0.locked && $0.photos.isEmpty })
        let filled = template.apply(to: created)
        XCTAssertEqual(filled.spreads.count, template.spreads.count)
        XCTAssertEqual(filled.spreads.flatMap(\.photos).count, 12)
    }

    func testAlbumTemplateRecomposesWhenAPhotoDoesNotFit() {
        // Plantilla: un pliego con una casilla apaisada que cruza el lomo.
        var source = spreadDocument(1)
        source.spreads = [AlbumSpread(layout: .full(AlbumBlock(node: .cell(AlbumCell(photo: source.photos[0])))))]
        let template = AlbumTemplate(name: "Una", document: source)
        // Se aplica a una vertical: no encaja, así que toma otra composición de una foto.
        var target = AlbumDocument(typeName: "Prueba", spec: spec, photos: ["v.jpg"])
        target.info["v.jpg"] = AlbumPhotoInfo(aspect: 2.0 / 3, captureDate: start, faces: [])
        let result = template.apply(to: target)
        let rect = result.spreads[0].layout.cellRects(spec)[0].rect
        XCTAssertLessThan(rect.width / rect.height, 1.1, "la vertical no queda en una casilla apaisada")
    }

    // MARK: - Mover y duplicar pliegos

    func testMovingASpreadTakesItsPhotosAlong() throws {
        let doc = spreadDocument(24)
        XCTAssertGreaterThanOrEqual(doc.spreads.count, 3)
        let first = doc.spreads[0]
        // El primero, al final.
        let moved = try XCTUnwrap(doc.movingSpread(from: 0, to: doc.spreads.count))
        XCTAssertEqual(moved.spreads.last?.photos, first.photos)
        XCTAssertFalse(moved.spreads.last?.locked ?? true, "moverlo no le pone candado")
        // Si el usuario se lo había puesto, lo conserva.
        var lockedDoc = doc
        lockedDoc.spreads[0].locked = true
        XCTAssertTrue(lockedDoc.movingSpread(from: 0, to: doc.spreads.count)?.spreads.last?.locked ?? false)
        XCTAssertEqual(moved.photos, moved.spreads.flatMap(\.photos), "la tira sigue a los pliegos")
        XCTAssertEqual(Set(moved.photos), Set(doc.photos))
        // Los demás, iguales y en su orden.
        XCTAssertEqual(moved.spreads.dropLast().map(\.id), doc.spreads.dropFirst().map(\.id))
        // A su mismo sitio, no.
        XCTAssertNil(doc.movingSpread(from: 1, to: 1))
        XCTAssertNil(doc.movingSpread(from: 1, to: 2))
    }

    func testSinglePageSpreadsStayPut() {
        var doc = spreadDocument(16)
        doc.spec.singleFirstLast = true
        let last = doc.spreads.count - 1
        XCTAssertFalse(doc.canMoveSpread(from: 0, to: 2), "el primero, de una página, no se mueve")
        XCTAssertFalse(doc.canMoveSpread(from: last, to: 1), "el último tampoco")
        XCTAssertFalse(doc.canMoveSpread(from: 1, to: 0), "nadie va al sitio del primero")
        XCTAssertFalse(doc.canMoveSpread(from: 1, to: doc.spreads.count), "ni al del último")
        if last >= 3 { XCTAssertTrue(doc.canMoveSpread(from: 1, to: 3)) }
    }

    func testDuplicatingASpreadIsEmptyWithTheSameShape() throws {
        let doc = spreadDocument(12)
        let copy = try XCTUnwrap(doc.duplicatingSpread(at: 0))
        XCTAssertEqual(copy.spreads.count, doc.spreads.count + 1)
        let new = copy.spreads[1]
        XCTAssertTrue(new.photos.isEmpty)
        XCTAssertFalse(new.locked, "el candado lo pone solo el usuario")
        XCTAssertEqual(new.layout.cellRects(spec).map(\.rect), doc.spreads[0].layout.cellRects(spec).map(\.rect))
        XCTAssertEqual(copy.photos, doc.photos)
    }

    // MARK: - Revisión antes de exportar

    func testReviewFindsEverythingInOrder() {
        var doc = spreadDocument(12)
        doc.spec.spreads = doc.spreads.count + 1
        // Una foto que no está, una casilla vacía, un pliego en blanco y una foto sin colocar.
        let missing = doc.spreads[0].photos[0]
        doc.spreads[1].layout = doc.spreads[1].layout.updatingCell(doc.spreads[1].layout.cells[0].id) { $0.photo = nil }
        doc.spreads.append(AlbumSpread())
        let pixels = Dictionary(uniqueKeysWithValues: doc.photos.map { ($0, PixelSize(width: 6000, height: 4000)) })
        let items = AlbumReview.items(in: doc, missing: [missing], pixels: pixels)
        let kinds = items.map(\.kind)
        XCTAssertEqual(kinds.first, .missing, "lo más grave, primero")
        XCTAssertEqual(items.first?.photo, missing)
        XCTAssertEqual(items.first?.spread, 0)
        XCTAssertNotNil(items.first?.cell)
        XCTAssertTrue(kinds.contains(.emptyCells(1)))
        XCTAssertTrue(kinds.contains(.blankSpread))
        XCTAssertTrue(kinds.contains(.unplaced(1)), "la foto que se quitó del pliego 2 queda sin colocar")
        // Con el pliego en blanco añadido, el número coincide con el fijado: sin aviso de número.
        XCTAssertFalse(kinds.contains { if case .spreadCount = $0 { return true }; return false })
        doc.spec.spreads = doc.spreads.count + 2
        XCTAssertTrue(AlbumReview.items(in: doc, missing: [], pixels: pixels).map(\.kind)
            .contains(.spreadCount(expected: doc.spreads.count + 2, actual: doc.spreads.count)))
        // Solo un pliego: sin lo que es del álbum entero.
        let one = AlbumReview.items(in: doc, missing: [missing], pixels: pixels, spreads: [1])
        XCTAssertEqual(one.map(\.kind), [.emptyCells(1)])
    }

    func testReviewSkipsTheGluedPageAndIsEmptyWhenAllIsFine() {
        var doc = spreadDocument(12)
        let pixels = Dictionary(uniqueKeysWithValues: doc.photos.map { ($0, PixelSize(width: 6000, height: 4000)) })
        XCTAssertTrue(AlbumReview.items(in: doc, missing: [], pixels: pixels).filter {
            if case .face = $0.kind { return false }
            return true
        }.isEmpty, "todo bien (sin contar caras, que dependen de la composición)")
        // Primer pliego de una página: su página izquierda en blanco no es un aviso.
        doc.spec.singleFirstLast = true
        doc.spreads[0].layout = .pages(left: nil, right: AlbumBlock(node: .cell(AlbumCell(photo: doc.photos[0]))))
        let items = AlbumReview.items(in: doc, missing: [], pixels: pixels, spreads: [0])
        XCTAssertFalse(items.contains { $0.kind == .blankPage(.left) })
    }

    // MARK: - División del pliego

    func testOneThirdDivisionComposesEachPart() throws {
        var doc = spreadDocument(12)
        doc.spreads[1].division = .oneThird
        let after = AlbumAutoLayout.redistribute(doc, from: 1)
        let spread = after[1]
        XCTAssertEqual(spread.division, .oneThird)
        let parts = try XCTUnwrap(spread.layout.divisionParts, "dos partes en la raíz")
        XCTAssertGreaterThan(parts.left.cells.count, 0)
        XCTAssertGreaterThan(parts.right.cells.count, 0)
        // La parte izquierda mide un tercio del ancho útil (sin la separación).
        let rects = spec.partRects(.oneThird)
        XCTAssertEqual(rects.left.width, (spec.spreadContent.width - spec.gapMM) / 3, accuracy: 0.01)
        let leftCells = spread.layout.cellRects(spec).filter { entry in parts.left.cells.contains { $0.id == entry.cell.id } }
        XCTAssertEqual(leftCells.map(\.rect.maxX).max() ?? 0, rects.left.maxX, accuracy: 0.5)
        XCTAssertEqual(after.flatMap(\.photos), doc.photos, "el orden de la tira no cambia")
        // La línea entre las partes no se arrastra.
        XCTAssertFalse(spread.layout.guides(spec, division: .oneThird).contains { $0.kind == .split(place: .full, path: [], index: 0) })
    }

    func testWholeAndPagesDivisionsAreRespected() {
        var doc = spreadDocument(24)
        XCTAssertGreaterThanOrEqual(doc.spreads.count, 3)
        doc.spreads[1].division = .whole
        doc.spreads[2].division = .pages
        let after = AlbumAutoLayout.redistribute(doc, from: 1)
        if case .full = after[1].layout {} else { XCTFail("hoja entera: cruza el lomo") }
        if case .pages = after[2].layout {} else { XCTFail("dos páginas: página a página") }
    }

    func testPartOptionsChangeOnlyThatPart() throws {
        var doc = spreadDocument(12)
        doc.spreads[1].division = .twoThirds
        doc.spreads = AlbumAutoLayout.redistribute(doc, from: 1)
        let spread = doc.spreads[1]
        let parts = try XCTUnwrap(spread.layout.divisionParts)
        let options = AlbumAutoLayout.partOptions(spread, side: .left, document: doc)
        XCTAssertFalse(options.isEmpty)
        for option in options {
            XCTAssertEqual(option.cells.map(\.photo), parts.left.cells.map(\.photo))
            let changed = spread.layout.replacingPart(.left, with: option, division: .twoThirds, spec: spec)
            XCTAssertEqual(changed.divisionParts?.right, parts.right, "la otra parte, igual")
        }
    }

    func testChangingDivisionKeepsWhatItCan() throws {
        let left = AlbumBlock(node: .split(axis: .rows, fractions: [1, 1], children: [.cell(AlbumCell(photo: "a")), .cell(AlbumCell(photo: "b"))]))
        let right = AlbumBlock(node: .cell(AlbumCell(photo: "c")))
        let pages = AlbumSpreadLayout.pages(left: left, right: right)
        // Dos páginas a hoja entera: las dos composiciones, unidas tal cual.
        let whole = try XCTUnwrap(pages.converted(to: .whole, spec: spec))
        XCTAssertEqual(whole.divisionParts?.left, left.node)
        XCTAssertEqual(whole.divisionParts?.right, right.node)
        // A ⅓-⅔: cada página en su parte, la izquierda de un tercio.
        let third = try XCTUnwrap(pages.converted(to: .oneThird, spec: spec))
        XCTAssertEqual(third.divisionParts?.left, left.node)
        guard case .full(let block) = third, case .split(_, let fractions, _) = block.node else { return XCTFail("dos columnas") }
        XCTAssertEqual(fractions[1] / fractions[0], 2, accuracy: 0.001)
        // Una que cruza el lomo no se puede quedar como dos páginas: hay que recomponer.
        XCTAssertNil(AlbumSpreadLayout.full(AlbumBlock(node: .cell(AlbumCell(photo: "a")))).converted(to: .pages, spec: spec))
        // A automática, igual.
        XCTAssertEqual(pages.converted(to: nil, spec: spec), pages)
    }

    // MARK: - Cortes casi alineados

    /// Una página con dos columnas, cada una con dos fotos en filas, cortadas a estas alturas (en
    /// tantos por uno del alto de la columna).
    private func twoColumns(_ left: Double, _ right: Double) -> AlbumBlock {
        func column(_ cut: Double) -> AlbumNode {
            .split(axis: .rows, fractions: [cut, 1 - cut], children: [.cell(AlbumCell(photo: nil)), .cell(AlbumCell(photo: nil))])
        }
        return AlbumBlock(node: .split(axis: .columns, fractions: [1, 1], children: [column(left), column(right)]))
    }

    /// Alturas de los cortes horizontales (mm), de izquierda a derecha.
    private func horizontalCuts(_ layout: AlbumSpreadLayout) -> [Double] {
        layout.guides(spec).filter { $0.axis == .rows }.sorted { $0.span.lowerBound < $1.span.lowerBound }.map(\.position)
    }

    func testNearlyAlignedCutsAreAligned() {
        XCTAssertEqual(spec.alignToleranceMM, 12, accuracy: 0.001, "un 4 % de 300 mm")
        // Cortes a unos 5 mm: se alinean.
        let near = AlbumSpreadLayout.pages(left: twoColumns(0.5, 0.52), right: nil)
        let cuts = horizontalCuts(near.aligningCuts(spec, tolerance: spec.alignToleranceMM))
        XCTAssertEqual(cuts.count, 2)
        XCTAssertEqual(cuts[0], cuts[1], accuracy: 0.01)
        // A unos 30 mm: se dejan, son a propósito.
        let far = AlbumSpreadLayout.pages(left: twoColumns(0.4, 0.5), right: nil)
        XCTAssertEqual(horizontalCuts(far.aligningCuts(spec, tolerance: spec.alignToleranceMM)), horizontalCuts(far))
    }

    func testCutsAlignFromPageToPageAndOnlyTheMovablePage() {
        func page(_ cut: Double) -> AlbumBlock {
            AlbumBlock(node: .split(axis: .rows, fractions: [cut, 1 - cut], children: [.cell(AlbumCell(photo: nil)), .cell(AlbumCell(photo: nil))]))
        }
        let layout = AlbumSpreadLayout.pages(left: page(0.5), right: page(0.53))
        // De una página a la otra.
        let both = horizontalCuts(layout.aligningCuts(spec, tolerance: spec.alignToleranceMM))
        XCTAssertEqual(both[0], both[1], accuracy: 0.01)
        // Solo la derecha se mueve: la izquierda se queda donde estaba.
        let before = horizontalCuts(layout)
        let right = horizontalCuts(layout.aligningCuts(spec, tolerance: spec.alignToleranceMM, movable: [.right]))
        XCTAssertEqual(right[0], before[0], accuracy: 0.01)
        XCTAssertEqual(right[1], before[0], accuracy: 0.01)
    }

    func testAlignToleranceIsAnAlbumSetting() throws {
        var custom = spec
        custom.alignMM = 3
        // Con 3 mm, unos 5 mm ya no se alinean.
        let near = AlbumSpreadLayout.pages(left: twoColumns(0.5, 0.52), right: nil)
        XCTAssertEqual(horizontalCuts(near.aligningCuts(custom, tolerance: custom.alignToleranceMM)), horizontalCuts(near))
        // Se guarda; los de antes, sin ella, usan el 4 %.
        let data = try JSONEncoder().encode(custom)
        XCTAssertEqual(try JSONDecoder().decode(AlbumSpec.self, from: data).alignMM, 3)
        XCTAssertNil(try JSONDecoder().decode(AlbumSpec.self, from: JSONEncoder().encode(spec)).alignMM)
    }

    func testRedistributeLeavesNoNearlyAlignedCuts() {
        // Muchas fotos de proporciones variadas: ningún pliego con dos cortes a menos de la medida.
        let names = (0..<30).map { "p\($0).jpg" }
        var doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: names)
        for (i, name) in names.enumerated() {
            doc.info[name] = AlbumPhotoInfo(aspect: [1.5, 0.67, 1.33, 0.8, 1.0][i % 5], captureDate: start.addingTimeInterval(Double(i) * 60), faces: [])
        }
        for spread in AlbumAutoLayout.redistribute(doc) {
            let guides = spread.layout.guides(spec).filter { if case .split = $0.kind { return true }; return false }
            for (i, a) in guides.enumerated() {
                for b in guides[(i + 1)...] where a.axis == b.axis
                    && (a.span.upperBound <= b.span.lowerBound + 0.5 || b.span.upperBound <= a.span.lowerBound + 0.5) {
                    let d = abs(a.position - b.position)
                    XCTAssertFalse(d > 0.3 && d < spec.alignToleranceMM - 0.01, "cortes casi alineados a \(d) mm")
                }
            }
        }
    }

    func testChangingOnePageKeepsTheOther() throws {
        var doc = spreadDocument(24)
        // Un pliego con 3 a la izquierda y 3 a la derecha.
        doc.spreads[1].manualCount = 6
        doc.spreads[1].leftCount = 3
        doc.spreads = AlbumAutoLayout.redistribute(doc, from: 1)
        guard case .pages(let left?, _) = doc.spreads[1].layout else { return XCTFail("página a página") }
        // La derecha pasa a 2: la izquierda (mismas fotos) se queda igual, casilla por casilla.
        doc.spreads[1].manualCount = 5
        let after = AlbumAutoLayout.redistribute(doc, from: 1)
        guard case .pages(let newLeft?, let newRight?) = after[1].layout else { return XCTFail("página a página") }
        XCTAssertEqual(newLeft, left)
        XCTAssertEqual(newRight.cells.count, 2)
        // A mano, igual: la que no cambia, como estaba.
        let manual = AlbumAutoLayout.composed(Array(doc.spreads[1].photos.prefix(5)), cells: 5, document: doc, leftCount: 3)
            .keepingUnchangedSides(from: doc.spreads[1].layout, spec: spec)
        guard case .pages(let manualLeft?, _) = manual else { return XCTFail("página a página") }
        XCTAssertEqual(manualLeft, left)
    }

    // MARK: - Textos

    func testTextsAreSavedAndOldSpreadsHaveNone() throws {
        var spread = AlbumSpread()
        let style = AlbumTextStyle(fontFamily: "Helvetica Neue", sizePt: 36, color: .white, alignment: .left, bold: true)
        spread.texts = [AlbumText(text: "{sesion} · {fecha_sesion}", rect: CGRect(x: 20, y: 20, width: 200, height: 40), style: style, rotation: .up)]
        let data = try JSONEncoder().encode(spread)
        XCTAssertEqual(try JSONDecoder().decode(AlbumSpread.self, from: data), spread)
        // Uno guardado antes, sin textos.
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        json["texts"] = nil
        XCTAssertEqual(try JSONDecoder().decode(AlbumSpread.self, from: JSONSerialization.data(withJSONObject: json)).texts, [])
        // Sesión y fecha.
        XCTAssertEqual(spread.texts[0].resolved(session: RenameSession(name: "Ana y Luis", dateText: "2026-11-29")), "Ana y Luis · 2026-11-29")
        XCTAssertEqual(spread.texts[0].resolved(session: nil), "{sesion} · {fecha_sesion}")
        // 72 puntos son 25,4 mm.
        XCTAssertEqual(72 * AlbumText.mmPerPoint, 25.4, accuracy: 0.0001)
    }

    func testTextsAreDrawnWhenExporting() throws {
        // Un pliego en blanco con un texto negro grande en el centro.
        var small = AlbumSpec(pageWidthMM: 100, pageHeightMM: 100, bleedMM: 3, safetyMM: 5, spineMM: 10)
        small.ppi = 100
        var spread = AlbumSpread()
        spread.texts = [AlbumText(text: "███", rect: CGRect(x: 50, y: 30, width: 100, height: 40),
                                  style: AlbumTextStyle(sizePt: 60))]
        let doc = AlbumDocument(typeName: "Prueba", spec: small)
        let image = try AlbumExport.render(spread, document: doc, folder: FileManager.default.temporaryDirectory)
        // El centro del texto (100 mm, 50 mm del corte) es oscuro; una esquina, blanca.
        let scale = Double(small.ppi) / 25.4
        func brightness(_ xMM: Double, _ yMM: Double) -> Double {
            let x = Int((xMM + small.bleedMM) * scale), y = Int((yMM + small.bleedMM) * scale)
            guard let ctx = CGContext.rgba(width: 1, height: 1, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) else { return -1 }
            ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
            guard let data = ctx.data else { return -1 }
            let p = data.assumingMemoryBound(to: UInt8.self)
            return (Double(p[0]) + Double(p[1]) + Double(p[2])) / (3 * 255)
        }
        XCTAssertLessThan(brightness(100, 50), 0.3, "el texto se dibuja")
        XCTAssertGreaterThan(brightness(10, 90), 0.9, "fuera del texto, blanco")
    }

    func testReviewWarnsAboutTextsAtTheEdgeOrOnTheSpine() {
        var doc = spreadDocument(12)
        let content = spec.spreadContent
        doc.spreads[0].texts = [
            AlbumText(text: "Bien", rect: CGRect(x: content.minX + 20, y: content.minY + 20, width: 100, height: 30)),
            AlbumText(text: "En el corte", rect: CGRect(x: -2, y: 100, width: 60, height: 20)),
            AlbumText(text: "En el lomo", rect: CGRect(x: spec.spineCenter - 20, y: 100, width: 40, height: 20)),
        ]
        let pixels = Dictionary(uniqueKeysWithValues: doc.photos.map { ($0, PixelSize(width: 6000, height: 4000)) })
        let texts = AlbumReview.items(in: doc, missing: [], pixels: pixels, spreads: [0]).filter { $0.kind == .textOutside }
        XCTAssertEqual(Set(texts.compactMap(\.photo)), ["En el corte", "En el lomo"])
    }

    func testTemplatesKeepTheirTexts() {
        var source = spreadDocument(12)
        source.spreads[0].texts = [AlbumText(text: "Portada interior", rect: CGRect(x: 300, y: 150, width: 200, height: 40))]
        let template = AlbumTemplate(name: "Con texto", document: source)
        // A un álbum más pequeño: el texto, en proporción.
        var target = spreadDocument(12)
        target.spec.pageWidthMM = 150
        target.spec.pageHeightMM = 150
        let result = template.apply(to: target)
        XCTAssertEqual(result.spreads[0].texts.first?.text, "Portada interior")
        XCTAssertEqual(result.spreads[0].texts.first?.rect.minX ?? 0, 150, accuracy: 0.01)
    }

    func testTemplatesSavedBeforeTextsStillLoad() throws {
        // Plantillas como las guardaba la 3.37 (sin textos): se leen igual.
        let composition = AlbumCompositionTemplate(name: "Vieja", spread: .full(AlbumBlock(node: .cell(AlbumCell(photo: nil)))), spec: spec)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(composition)) as! [String: Any]
        json["texts"] = nil
        json["division"] = nil
        let read = try JSONDecoder().decode(AlbumCompositionTemplate.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(read.name, "Vieja")
        XCTAssertEqual(read.texts, [])
        let album = AlbumTemplate(name: "Álbum viejo", document: spreadDocument(12))
        var albumJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(album)) as! [String: Any]
        albumJSON["coverTexts"] = nil
        albumJSON["spreads"] = (albumJSON["spreads"] as! [[String: Any]]).map { var s = $0; s["texts"] = nil; return s }
        let readAlbum = try JSONDecoder().decode(AlbumTemplate.self, from: JSONSerialization.data(withJSONObject: albumJSON))
        XCTAssertEqual(readAlbum.spreads.count, album.spreads.count)
    }

    func testDroppedPhotoGoesToTheEmptyCellThatFitsBest() {
        // Una página con una casilla apaisada arriba y una vertical abajo a la derecha, vacías.
        let wide = AlbumCell(photo: nil), tall = AlbumCell(photo: nil), small = AlbumCell(photo: nil)
        let node = AlbumNode.split(axis: .rows, fractions: [1, 2], children: [
            .cell(wide), .split(axis: .columns, fractions: [2, 1], children: [.cell(small), .cell(tall)]),
        ])
        let layout = AlbumSpreadLayout.pages(left: AlbumBlock(node: node), right: nil)
        XCTAssertEqual(layout.bestEmptyCell(for: 0.6, spec: spec), tall.id, "una vertical, a la vertical")
        XCTAssertEqual(layout.bestEmptyCell(for: 2.5, spec: spec), wide.id, "una apaisada, a la apaisada")
        XCTAssertEqual(layout.bestEmptyCell(for: nil, spec: spec), wide.id, "sin datos, la primera")
    }

    func testAddingAPhotoKeepsTheWholeSheetDivision() {
        // Un pliego de «Hoja entera» con una foto en una página: al añadirle otra, sigue siendo
        // una sola composición que cruza el lomo (antes salía en dos páginas).
        let doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: ["a.jpg", "b.jpg"])
        var spread = AlbumSpread(layout: .pages(left: AlbumBlock(node: .cell(AlbumCell(photo: "a.jpg"))), right: nil))
        spread.division = .whole
        let layout = AlbumAutoLayout.recomposed(spread, adding: "b.jpg", document: doc)
        guard case .full = layout else { return XCTFail("debería ser de hoja entera: \(layout)") }
        XCTAssertEqual(Set(layout.cells.compactMap(\.photo)), ["a.jpg", "b.jpg"])
    }

    func testEmptyCellTakesTheSlackWhenFitting() {
        // El caso del usuario: hoja entera de 20 × 20 con tres columnas, dos verticales y la
        // tercera casilla vacía. Al ajustar sin estirar, las dos fotos quedan en 2:3 y la vacía se
        // lleva lo que sobra (aunque quede estrecha), llenando el pliego.
        let (doc, spec) = printRatioDocument([photo("a", 2.0 / 3, at: 0), photo("b", 2.0 / 3, at: 10)], stretched: false)
        let block = AlbumBlock(node: .split(axis: .columns, fractions: [1, 1, 1],
                                            children: [.cell(AlbumCell(photo: "a")), .cell(AlbumCell(photo: "b")), .cell(AlbumCell(photo: nil))]))
        let fitted = try! XCTUnwrap(AlbumAutoLayout.printFitted(block, place: .full, document: doc, spec: spec))
        XCTAssertEqual(fitted.area, AlbumBlock.wholeArea, "llena el pliego")
        for entry in fitted.cellRects(in: spec.spreadContent, gap: spec.gapMM) where entry.cell.photo != nil {
            XCTAssertEqual(aspect(entry.rect), 2.0 / 3, accuracy: 0.01, "\(entry.cell.photo!) en 2:3")
        }
    }

    // MARK: - Más composiciones que llenen (parámetro interno `extendedFits`)

    func testExtendedFitsUseAnotherPrintRatioToFill() {
        // Una vertical 2:3 a la izquierda y, a la derecha, una 3:2 encima de una 4:5, en una página
        // cuadrada: con la proporción más cercana de cada una no llena sin recortar de más; con
        // otra proporción de copia de su lista para alguna, sí. Todas en proporción de copia salvo una.
        var (_, spec) = printRatioDocument([], stretched: false)
        spec.extendedFits = true
        let items = [photo("a", 2.0 / 3, at: 0), photo("b", 1.5, at: 10), photo("c", 0.8, at: 20)]
        let content = spec.pageContent(.left)
        let node = AlbumNode.split(axis: .columns, fractions: [1, 1], children: [
            .cell(AlbumCell(photo: "a")), .split(axis: .rows, fractions: [1, 1], children: [.cell(AlbumCell(photo: "b")), .cell(AlbumCell(photo: "c"))]),
        ])
        let planner = AlbumAutoLayout.Planner(photos: items, spec: spec)
        XCTAssertFalse(planner.printFitted(AlbumBlock(node: node), items: items, content: content, place: .left)
            .contains { $0.block.area == AlbumBlock.wholeArea }, "sin otras proporciones no llena")
        let filled = planner.printFitted(AlbumBlock(node: node), items: items, content: content, place: .left, extended: true)
            .filter { $0.block.area == AlbumBlock.wholeArea }
        let best = try! XCTUnwrap(filled.min { $0.extra < $1.extra })
        let aspects = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.info.aspect) })
        let offList = best.block.cellRects(in: content, gap: spec.gapMM).filter { entry in
            AlbumPrintRatios.rank(of: entry.rect.width / entry.rect.height, for: aspects[entry.cell.photo!]!) == nil
        }
        XCTAssertLessThanOrEqual(offList.count, 1, "todas en proporción de copia salvo la que se adapta")
    }

    func testNestedShapesHaveThreeLevelsAndNoDuplicates() {
        let cells = (0..<4).map { AlbumCell(photo: "p\($0)") }
        let shapes = AlbumAutoLayout.nestedShapes(cells)
        XCTAssertFalse(shapes.isEmpty)
        // Todas con las casillas en orden y con algún grupo anidado (tres niveles).
        for shape in shapes {
            XCTAssertEqual(shape.cells.map(\.id), cells.map(\.id))
            guard case .split(_, _, let children) = shape else { return XCTFail("debería partirse") }
            XCTAssertTrue(children.contains { child in
                if case .split(_, _, let inner) = child { return inner.contains { if case .split = $0 { return true }; return false } }
                return false
            }, "algún grupo con otra rejilla dentro")
        }
        // Una grande a la izquierda y, a la derecha, una arriba y dos abajo: está.
        XCTAssertTrue(shapes.contains { shape in
            guard case .split(.columns, _, let top) = shape, top.count == 2, case .cell = top[0],
                  case .split(.rows, _, let right) = top[1], right.count == 2, case .cell = right[0],
                  case .split(.columns, _, let bottom) = right[1], bottom.count == 2 else { return false }
            return true
        })
        // Con 2 fotos no hay formas de tres niveles; con más de 6 no se prueban.
        XCTAssertTrue(AlbumAutoLayout.nestedShapes(Array(cells.prefix(2))).isEmpty)
    }

    func testExtendedFitsFillPagesBetterAndOffChangesNothing() {
        // 12 fotos mezcladas, página a página y con «Mantener las proporciones»: con el parámetro,
        // las páginas llenan más; sin él, el reparto es el de siempre.
        var (doc, _) = printRatioDocument([], stretched: false)
        let ratios = [2.0 / 3, 1.5, 1.5, 2.0 / 3, 1.5, 0.8]
        doc.photos = (0..<12).map { "p\($0)" }
        for (i, name) in doc.photos.enumerated() {
            doc.info[name] = AlbumPhotoInfo(aspect: ratios[i % ratios.count], captureDate: Date(timeIntervalSince1970: Double(i) * 300))
        }
        func fill(_ spreads: [AlbumSpread], _ spec: AlbumSpec) -> Double {
            let area = spreads.flatMap { $0.layout.cellRects(spec) }.map { $0.rect.width * $0.rect.height }.reduce(0, +)
            return area / (Double(spreads.count) * spec.spreadSize.width * spec.spreadSize.height)
        }
        let off = AlbumAutoLayout.redistribute(doc, newSpreads: .pages)
        doc.spec.extendedFits = true
        let on = AlbumAutoLayout.redistribute(doc, newSpreads: .pages)
        XCTAssertGreaterThan(fill(on, doc.spec), fill(off, doc.spec))
    }

    func testNewSpreadsComeAsWholeSheets() {
        // Sin pliegos: los que añade el reparto nacen de hoja entera (cruzando el lomo); un pliego
        // que ya estaba sin división se queda en automática.
        let names = (0..<8).map { "p\($0).jpg" }
        var doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: names)
        for (i, name) in names.enumerated() { doc.info[name] = AlbumPhotoInfo(aspect: i % 2 == 0 ? 1.5 : 2.0 / 3, captureDate: Date(timeIntervalSince1970: Double(i) * 600)) }
        let spreads = AlbumAutoLayout.redistribute(doc, newSpreads: .whole)
        XCTAssertFalse(spreads.isEmpty)
        for spread in spreads {
            XCTAssertEqual(spread.division, .whole)
            guard case .full = spread.layout else { return XCTFail("debería cruzar el lomo") }
        }
        doc.spreads = [AlbumSpread()]
        XCTAssertNil(AlbumAutoLayout.redistribute(doc, newSpreads: .whole).first?.division, "el que ya estaba, en automática")
    }

    func testPhotosOutsideEverySpreadLeaveTheAlbum() {
        // «b» está en la tira pero en ningún pliego: sale del álbum; las demás y los pliegos, igual.
        var doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: ["a.jpg", "b.jpg", "c.jpg"])
        doc.spreads = [AlbumSpread(layout: .pages(left: AlbumBlock(node: .cell(AlbumCell(photo: "a.jpg"))),
                                                  right: AlbumBlock(node: .cell(AlbumCell(photo: "c.jpg")))))]
        let clean = doc.withoutUnplaced()
        XCTAssertEqual(clean.photos, ["a.jpg", "c.jpg"])
        XCTAssertEqual(clean.spreads, doc.spreads)
        XCTAssertTrue(clean.unplacedPhotos.isEmpty)
        XCTAssertEqual(clean.withoutUnplaced(), clean, "sin fotos fuera, no cambia nada")
    }

    // MARK: - Máximo de fotos por pliego

    /// Un álbum con `count` fotos (dos verticales por cada apaisada) y el número de pliegos y el
    /// máximo por pliego dados, repartido desde pliegos en blanco.
    private func cappedDocument(_ count: Int, spreads: Int?, max: Int?) -> AlbumDocument {
        var spec = AlbumSpec(pageWidthMM: 200, pageHeightMM: 200, bleedMM: 3, safetyMM: 5, spineMM: 10)
        spec.spreads = spreads
        spec.maxPhotosPerSpread = max
        let names = (0..<count).map { String(format: "p%03d.jpg", $0) }
        var doc = AlbumDocument(typeName: "Prueba", spec: spec, photos: names)
        for (i, name) in names.enumerated() {
            doc.info[name] = AlbumPhotoInfo(aspect: i % 3 == 2 ? 1.5 : 2.0 / 3, captureDate: start.addingTimeInterval(Double(i) * 60), faces: [])
        }
        doc.spreads = (0..<(spreads ?? 1)).map { _ in AlbumSpread() }
        doc.spreads = AlbumAutoLayout.redistribute(doc)
        return doc
    }

    func testFixedSpreadCountIsKeptAndTheLastPhotosStayOut() {
        // 83 fotos en 6 pliegos de 12 como mucho: caben 72; las 11 últimas se quedan fuera.
        let doc = cappedDocument(83, spreads: 6, max: nil)
        XCTAssertEqual(doc.spreads.count, 6, "el número fijo se respeta")
        let placed = doc.spreads.flatMap(\.photos)
        XCTAssertEqual(placed.count, 72)
        XCTAssertEqual(Set(placed), Set(doc.photos.prefix(72)), "entran las primeras")
        XCTAssertTrue(doc.spreads.allSatisfy { $0.photos.count <= 12 })
    }

    func testAHigherMaximumFitsMorePhotosAndHalvesPerPage() {
        let doc = cappedDocument(83, spreads: 6, max: 16)
        XCTAssertEqual(doc.spreads.count, 6)
        XCTAssertEqual(doc.spreads.flatMap(\.photos).count, 83, "con 16 por pliego caben todas")
        for spread in doc.spreads {
            XCTAssertLessThanOrEqual(spread.photos.count, 16)
            if case .pages(let left, let right) = spread.layout {
                XCTAssertLessThanOrEqual(left?.node.cells.count ?? 0, 8, "cada página, la mitad")
                XCTAssertLessThanOrEqual(right?.node.cells.count ?? 0, 8)
            }
        }
    }

    func testWithoutAFixedCountNoSpreadPassesTheMaximum() {
        let doc = cappedDocument(40, spreads: nil, max: 4)
        XCTAssertEqual(doc.spreads.flatMap(\.photos).count, 40, "sin número fijo, entran todas")
        XCTAssertTrue(doc.spreads.allSatisfy { $0.photos.count <= 4 })
    }

    func testOldSpecsReadTheDefaultMaximum() throws {
        let old = #"{"pageWidthMM":200,"pageHeightMM":200,"bleedMM":3,"safetyMM":5,"spineMM":10,"singleFirstLast":false,"ppi":300}"#
        let spec = try JSONDecoder().decode(AlbumSpec.self, from: Data(old.utf8))
        XCTAssertNil(spec.maxPhotosPerSpread)
        XCTAssertEqual(spec.photosPerSpread, 12)
        XCTAssertEqual(spec.photosPerPage, 6)
        var custom = spec
        custom.maxPhotosPerSpread = 30
        XCTAssertEqual(custom.photosPerSpread, 24, "acotado al rango")
        let again = try JSONDecoder().decode(AlbumSpec.self, from: JSONEncoder().encode(custom))
        XCTAssertEqual(again.maxPhotosPerSpread, 30, "se guarda tal cual")
    }
}
