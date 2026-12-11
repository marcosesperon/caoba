import XCTest
@testable import CaobaCore

/// Collages con nombre: retoques a mano, recomponer respetando candados, dibujo y fichero.
final class CollageDocumentTests: XCTestCase {
    private func template(_ photos: Int) throws -> CollageTemplate {
        try XCTUnwrap(CollageTemplates.all.first { $0.photos == photos && !$0.overlap && CollagePrintFit.canFit($0) })
    }

    /// Dos collages: [a, b] y [c, d].
    private func sample() throws -> CollageDocument {
        let t2 = try template(2)
        var doc = CollageDocument()
        doc.collages = [CollageItem(templateID: t2.id, photos: ["a", "b"]), CollageItem(templateID: t2.id, photos: ["c", "d"])]
        return doc
    }

    func testItemAlwaysHasOneEntryPerCell() throws {
        let t3 = try template(3)
        let item = CollageItem(templateID: t3.id, photos: ["a"])
        XCTAssertEqual(item.photos, ["a", nil, nil])
        XCTAssertEqual(item.focus.count, 3)
        XCTAssertEqual(item.zoom, [1, 1, 1])
    }

    func testDropFromListReplacesOrSwaps() throws {
        var doc = try sample()
        // Una de fuera ocupa la casilla y la que estaba sale.
        doc.drop("x", on: CollageCellRef(item: 0, cell: 1))
        XCTAssertEqual(doc.collages[0].photos, ["a", "x"])
        XCTAssertFalse(doc.usedPhotos.contains("b"))
        // Una que ya estaba en otro collage se intercambia.
        doc.drop("d", on: CollageCellRef(item: 0, cell: 0))
        XCTAssertEqual(doc.collages[0].photos, ["d", "x"])
        XCTAssertEqual(doc.collages[1].photos, ["c", "a"])
    }

    func testSwapResetsFramingAndMovesIntoEmptyCells() throws {
        var doc = try sample()
        doc.collages[0].focus[0] = CGPoint(x: 0.1, y: 0.1)
        doc.collages[0].zoom[0] = 2
        doc.swap(CollageCellRef(item: 0, cell: 0), CollageCellRef(item: 1, cell: 1))
        XCTAssertEqual(doc.collages[0].photos, ["d", "b"])
        XCTAssertEqual(doc.collages[1].photos, ["c", "a"])
        XCTAssertNil(doc.collages[0].focus[0], "el encuadre a mano era de la otra foto")
        XCTAssertEqual(doc.collages[0].zoom[0], 1)
        // Con una casilla vacía, la foto se mueve.
        doc.removePhotos(["c"])
        doc.swap(CollageCellRef(item: 0, cell: 1), CollageCellRef(item: 1, cell: 0))
        XCTAssertEqual(doc.collages[0].photos, ["d", nil])
        XCTAssertEqual(doc.collages[1].photos, ["b", "a"])
    }

    func testChangeTemplateKeepsPhotosInOrder() throws {
        var doc = try sample()
        doc.collages[0].focus[1] = CGPoint(x: 0.2, y: 0.3)
        doc.changeTemplate(at: 0, to: try template(3))
        XCTAssertEqual(doc.collages[0].photos, ["a", "b", nil])
        XCTAssertEqual(doc.collages[0].focus[1], CGPoint(x: 0.2, y: 0.3), "el encuadre sigue a su foto")
        doc.changeTemplate(at: 0, to: try template(1))
        XCTAssertEqual(doc.collages[0].photos, ["a"], "la que no cabe sale")
        XCTAssertFalse(doc.usedPhotos.contains("b"))
    }

    func testRecomposePoolFollowsTheListAndSkipsLocked() throws {
        var doc = try sample()
        let t2 = try template(2)
        doc.collages.append(CollageItem(templateID: t2.id, photos: ["e", "f"]))
        doc.collages[1].locked = true
        let list = ["f", "e", "d", "c", "b", "a", "x"]
        // Desde el primero: los del candado (c, d) no entran; el resto, en el orden de la lista.
        XCTAssertEqual(doc.recomposePool(from: 0, adding: ["x"], list: list), ["f", "e", "b", "a", "x"])
        // Desde el tercero: los de antes se quedan.
        XCTAssertEqual(doc.recomposePool(from: 2, adding: ["x", "a"], list: list), ["f", "e", "x"])
    }

    func testReplaceUnlockedKeepsLockedInPlace() throws {
        var doc = try sample()
        let t2 = try template(2)
        doc.collages.append(CollageItem(templateID: t2.id, photos: ["e", "f"]))
        doc.collages[1].locked = true
        let locked = doc.collages[1]
        let n1 = CollageItem(templateID: t2.id, photos: ["1", "2"])
        let n2 = CollageItem(templateID: t2.id, photos: ["3", "4"])
        let n3 = CollageItem(templateID: t2.id, photos: ["5", "6"])
        doc.replaceUnlocked(from: 0, with: [n1, n2, n3])
        XCTAssertEqual(doc.collages.map(\.id), [n1.id, locked.id, n2.id, n3.id])
        // Menos nuevos que sitios: los que sobran desaparecen (el del candado, no).
        doc.replaceUnlocked(from: 0, with: [n1])
        XCTAssertEqual(doc.collages.map(\.id), [n1.id, locked.id])
    }

    func testRowsMarkEmptyCellsAndUseManualOrAutomaticFocus() throws {
        var doc = try sample()
        doc.removePhotos(["b"])
        doc.autoFocus["a"] = CGPoint(x: 0.3, y: 0.4)
        doc.collages[1].focus[0] = CGPoint(x: 0.9, y: 0.9)
        doc.autoFocus["c"] = CGPoint(x: 0.1, y: 0.1)
        doc.collages[1].zoom[0] = 1.5
        doc.settings.keepPrintRatios = false
        let rows = doc.rows(url: { URL(fileURLWithPath: "/fotos/\($0).jpg") }, aspect: { _ in 1.5 })
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].emptyCells, [1])
        XCTAssertEqual(rows[0].focusPoints[0], CGPoint(x: 0.3, y: 0.4))
        XCTAssertEqual(rows[1].focusPoints[0], CGPoint(x: 0.9, y: 0.9), "el puesto a mano manda")
        XCTAssertEqual(rows[1].zooms, [1.5, 1])
        XCTAssertEqual(rows[1].files[1].lastPathComponent, "d.jpg")
    }

    func testSaveAndLoad() throws {
        var doc = try sample()
        doc.collages[0].locked = true
        doc.collages[1].zoom[1] = 2
        doc.order = ["a", "b", "c", "d"]
        doc.listOrigin = .tag("Boda", color: 6)
        doc.settings.gap = 24
        doc.autoFocus["a"] = CGPoint(x: 0.25, y: 0.75)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = AlbumLibrary.collages(folder: folder)
        try doc.save(to: library.file(of: "Paseo"))
        XCTAssertEqual(library.albumNames(), ["Paseo"])
        XCTAssertEqual(library.file(of: "Paseo").pathExtension, "caobacollage")
        XCTAssertEqual(try CollageDocument.load(from: library.file(of: "Paseo")), doc)
    }

    func testZoomMakesTheCropSmallerAroundTheFocus() {
        let size = PixelSize(width: 3000, height: 2000)
        let full = CropGeometry.rect(in: size, ratio: 1.5, focus: CGPoint(x: 0.5, y: 0.5))
        let zoomed = CropGeometry.rect(in: size, ratio: 1.5, focus: CGPoint(x: 0.5, y: 0.5), zoom: 2)
        XCTAssertEqual(full.width, 3000)
        XCTAssertEqual(zoomed.width, 1500)
        XCTAssertEqual(zoomed.midX, 1500, accuracy: 1)
    }

    // MARK: - Carrusel con nombre

    private func segment(slides: Int, format: CarouselFormat = .portrait4x5) throws -> CollageTemplate {
        try XCTUnwrap(CarouselTemplates.templates(for: format).first { $0.slides == slides })
    }

    func testCarouselKeepsTenSlidesAndLockedSegmentsFirst() throws {
        let three = try segment(slides: 3)
        var doc = CollageDocument(carouselFormat: .portrait4x5)
        XCTAssertTrue(doc.isCarousel)
        // Cuatro tramos de 3 diapositivas = 12: el último, con candado, se queda; sale uno de los otros.
        doc.collages = (0..<4).map { i in CollageItem(templateID: three.id, photos: (0..<three.photos).map { "f\(i)_\($0)" }) }
        doc.collages[3].locked = true
        let dropped = doc.limitSlides()
        XCTAssertEqual(doc.slideCount, 9)
        XCTAssertTrue(doc.collages.last?.locked == true)
        XCTAssertEqual(dropped, three.photos)
        // En un collage normal no se quita nada.
        var plain = try sample()
        XCTAssertEqual(plain.limitSlides(), 0)
    }

    func testCarouselChangesFormatKeepingPhotos() throws {
        let two = try segment(slides: 2)
        var doc = CollageDocument(carouselFormat: .portrait4x5)
        doc.collages = [CollageItem(templateID: two.id, photos: ["a"])]
        doc.changeFormat(to: .square)
        XCTAssertEqual(doc.carouselFormat, .square)
        let template = try XCTUnwrap(doc.collages[0].template)
        XCTAssertEqual(CarouselTemplates.format(of: template), .square)
        XCTAssertEqual(CarouselTemplates.baseID(of: template), CarouselTemplates.baseID(of: two))
        XCTAssertEqual(doc.collages[0].photos.first, "a")
    }

    func testCombineCarriesZoomAndEmptyCells() throws {
        let one = try segment(slides: 1)
        var a = CollageRow(template: one, files: Array(repeating: URL(fileURLWithPath: "/a.jpg"), count: one.photos))
        a.zooms = Array(repeating: 2, count: one.photos)
        var b = CollageRow(template: one, files: Array(repeating: URL(fileURLWithPath: "/b.jpg"), count: one.photos))
        b.emptyCells = [0]
        let combined = try XCTUnwrap(Carousel.combine([a, b], format: .portrait4x5))
        XCTAssertEqual(combined.zooms.prefix(one.photos).allSatisfy { $0 == 2 }, true)
        XCTAssertEqual(combined.emptyCells, [one.photos])
    }

    func testNamedCarouselFilesUseTheName() throws {
        let one = try segment(slides: 1, format: .square)
        let photo = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder); try? FileManager.default.removeItem(at: photo) }
        let image = try Drawing.makeCanvas(PixelSize(width: 300, height: 200), background: CanvasColor.gray.fill).makeImage()!
        try ImageWriter.write(image, to: photo, encoding: ImageEncoding(format: .jpeg, quality: 80))
        let row = CollageRow(template: one, files: Array(repeating: photo, count: one.photos))
        let written = try Carousel.generateNamed([row, row], format: .square, options: CollageOptions(), folder: folder, name: "Paseo", panoramaWord: "panorámica")
        XCTAssertEqual(written.map(\.lastPathComponent), ["Paseo 01.jpg", "Paseo 02.jpg", "Paseo panorámica.jpg"])
    }

    // MARK: - Libre

    func testMakeFreeKeepsWhereEachPhotoWasAndDrawsExactly() throws {
        var doc = try sample()
        let template = try XCTUnwrap(doc.collages[0].template)
        doc.settings.gap = 0
        doc.makeFree(at: 0, drawn: template)
        let item = doc.collages[0]
        XCTAssertTrue(item.isFree && item.isFixed)
        XCTAssertEqual(item.free?.count, 2)
        // Sin separación, cada marco es su casilla.
        for (frame, cell) in zip(item.free ?? [], template.cells) {
            XCTAssertEqual(frame.rect.minX, cell.x, accuracy: 0.002)
            XCTAssertEqual(frame.rect.width, cell.w, accuracy: 0.002)
        }
        let row = try XCTUnwrap(doc.rows(url: { URL(fileURLWithPath: "/\($0).jpg") }, aspect: { _ in 1.5 }).first)
        XCTAssertTrue(row.template.cells.allSatisfy { $0.exact == true })
        XCTAssertEqual(row.template.aspect, template.aspect, "mismo lienzo")
        // Recomponer no toca los libres.
        XCTAssertEqual(doc.recomposePool(from: 0, adding: [], list: ["a", "b", "c", "d"]), ["c", "d"])
    }

    func testFreeFramesAddRemoveAndRestack() throws {
        var doc = try sample()
        doc.makeFree(at: 0, drawn: try XCTUnwrap(doc.collages[0].template))
        // Una foto que estaba en el otro collage pasa a un marco nuevo, encima de todo.
        doc.addFrame(photo: "c", to: 0, center: CGPoint(x: 0.5, y: 0.5), photoAspect: 1.5)
        XCTAssertEqual(doc.collages[0].photos, ["a", "b", "c"])
        XCTAssertEqual(doc.collages[1].photos, [nil, "d"])
        let frame = try XCTUnwrap(doc.collages[0].free?.last)
        XCTAssertEqual(frame.rect.midX, 0.5, accuracy: 0.001)
        // Al fondo y otra vez arriba.
        XCTAssertEqual(doc.collages[0].restack(2, toFront: false), 0)
        XCTAssertEqual(doc.collages[0].photos, ["c", "a", "b"])
        // Quitar la foto quita su marco.
        doc.removePhotos(["a"])
        XCTAssertEqual(doc.collages[0].photos, ["c", "b"])
        XCTAssertEqual(doc.collages[0].free?.count, 2)
        // Volver a una plantilla: las fotos en orden.
        doc.changeTemplate(at: 0, to: try template(2))
        XCTAssertFalse(doc.collages[0].isFree)
        XCTAssertEqual(doc.collages[0].photos, ["c", "b"])
    }

    func testFreeSnapPullsToGuidesAndCuts() {
        let guides = CollageFreeSnap.guides(others: [], slides: 2)
        let moved = CollageFreeSnap.move(CGRect(x: 0.51, y: 0.2, width: 0.2, height: 0.3), guides: guides, thresholdX: 0.02, thresholdY: 0.02)
        XCTAssertEqual(moved.rect.minX, 0.5, accuracy: 0.0001, "se pega al corte")
        XCTAssertEqual(moved.lines.x, 0.5)
        let stretched = CollageFreeSnap.resize(CGRect(x: 0.1, y: 0.1, width: 0.88, height: 0.3), dx: 1, dy: 0, guides: guides, thresholdX: 0.03, thresholdY: 0.03)
        XCTAssertEqual(stretched.rect.maxX, 1, accuracy: 0.0001)
    }

    func testFirstEmptyCellPrefersTheCollageOnScreen() throws {
        var doc = try sample()
        XCTAssertFalse(doc.autoRecompose, "por defecto no recompone")
        XCTAssertNil(doc.firstEmptyCell(preferring: 0))
        doc.removePhotos(["a", "d"])
        XCTAssertEqual(doc.firstEmptyCell(preferring: 1), CollageCellRef(item: 1, cell: 1))
        XCTAssertEqual(doc.firstEmptyCell(preferring: 0), CollageCellRef(item: 0, cell: 0))
        // Los libres no cuentan (en ellos se añade un marco).
        doc.makeFree(at: 0, drawn: try XCTUnwrap(doc.collages[0].template))
        XCTAssertEqual(doc.firstEmptyCell(preferring: 0), CollageCellRef(item: 1, cell: 1))
    }

    func testFreeGoesBackToTheTemplateItCameFrom() throws {
        var doc = try sample()
        let original = try XCTUnwrap(doc.collages[0].template)
        doc.makeFree(at: 0, drawn: original)
        doc.changeTemplate(at: 0, to: original)
        XCTAssertFalse(doc.collages[0].isFree)
        XCTAssertEqual(doc.collages[0].photos, ["a", "b"])
    }

    func testShadowOnAllPhotosOnlyWhenAsked() throws {
        // Una foto gris en medio de un lienzo blanco con mucha separación: con la sombra, debajo y
        // a la derecha de la foto el blanco se oscurece; sin ella, sigue blanco.
        let photo = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: photo) }
        let image = try Drawing.makeCanvas(PixelSize(width: 300, height: 300), background: CanvasColor.gray.fill).makeImage()!
        try ImageWriter.write(image, to: photo, encoding: ImageEncoding(format: .jpeg, quality: 90))
        let template = CollageTemplate(id: "una", name: "Una", photos: 1, aspect: [1, 1], cells: [CollageCell(x: 0, y: 0, w: 1, h: 1)])
        let row = CollageRow(template: template, files: [photo])
        func brightness(below options: CollageOptions) throws -> Int {
            let rendered = try CollageRenderer.render(row, options: options)
            // Justo debajo de la foto (que acaba a 400 - 60 = 340 px), un poco a la derecha.
            let data = try XCTUnwrap(rendered.dataProvider?.data as Data?)
            let x = 250, y = 346
            let offset = y * rendered.bytesPerRow + x * (rendered.bitsPerPixel / 8)
            return Int(data[offset]) + Int(data[offset + 1]) + Int(data[offset + 2])
        }
        var options = CollageOptions(longestSide: 400, gap: 60, background: .white, shadowIntensity: 100)
        let plain = try brightness(below: options)
        options.shadowOnAll = true
        let shadowed = try brightness(below: options)
        XCTAssertGreaterThan(plain, shadowed + 15, "con «Sombra en las fotos» se nota debajo de la foto")
    }

    // MARK: - Otras composiciones y − N +

    func testAlternativesKeepTheFormat() throws {
        let t2 = try template(2)
        let same = CollageAlternatives.candidates(like: t2, count: 2)
        XCTAssertTrue(same.contains(t2))
        XCTAssertTrue(same.allSatisfy { $0.photos == 2 && abs($0.aspectRatio - t2.aspectRatio) < 0.001 && !$0.overlap })
        let three = CollageAlternatives.candidates(like: t2, count: 3)
        XCTAssertTrue(three.allSatisfy { $0.photos == 3 && abs($0.aspectRatio - t2.aspectRatio) < 0.001 })
        // En un carrusel: su formato y las mismas diapositivas.
        let segment = try XCTUnwrap(CarouselTemplates.templates(for: .square).first { $0.slides == 2 })
        let segments = CollageAlternatives.candidates(like: segment, count: segment.photos)
        XCTAssertFalse(segments.isEmpty)
        XCTAssertTrue(segments.allSatisfy { CarouselTemplates.format(of: $0) == .square && $0.slides == 2 })
    }

    func testRankedPutsEachPhotoWhereItFitsAndApplyKeepsPhotos() throws {
        // Una plantilla de 2 cuya proporción también tiene plantillas de 3.
        let t2 = try XCTUnwrap(CollageTemplates.all.first { $0.photos == 2 && !$0.overlap && !CollageAlternatives.candidates(like: $0, count: 3).isEmpty })
        let profiles = [PhotoProfile(aspectRatio: 1.5), PhotoProfile(aspectRatio: 2.0 / 3)]
        let ranked = CollageAlternatives.ranked(CollageAlternatives.candidates(like: t2, count: 2), profiles: profiles, fitGap: nil, respectCuts: false)
        XCTAssertFalse(ranked.isEmpty)
        XCTAssertTrue(zip(ranked, ranked.dropFirst()).allSatisfy { $0.score >= $1.score }, "de mejor a peor")
        var doc = CollageDocument()
        doc.collages = [CollageItem(templateID: t2.id, photos: ["a", "b"])]
        doc.collages[0].focus[1] = CGPoint(x: 0.1, y: 0.2)
        doc.applyAlternative(ranked[0], at: 0)
        XCTAssertEqual(Set(doc.collages[0].placedPhotos), ["a", "b"])
        XCTAssertEqual(doc.collages[0].templateID, ranked[0].template.id)
        let bCell = try XCTUnwrap(doc.collages[0].photos.firstIndex(of: "b"))
        XCTAssertEqual(doc.collages[0].focus[bCell], CGPoint(x: 0.1, y: 0.2), "el encuadre a mano sigue a su foto")
        // − N +: con una foto más, de la lista.
        let three = CollageAlternatives.ranked(CollageAlternatives.candidates(like: t2, count: 3),
                                               profiles: profiles + [PhotoProfile(aspectRatio: 1.5)], fitGap: nil, respectCuts: false)
        doc.applyAlternative(try XCTUnwrap(three.first), photos: ["a", "b", "x"], at: 0)
        XCTAssertEqual(Set(doc.collages[0].placedPhotos), ["a", "b", "x"])
    }

    /// Al cambiar de proporción, cada collage pasa a la misma plantilla en la nueva, con sus fotos en su sitio.
    func testChangesAspect() throws {
        let single = try XCTUnwrap(CollageTemplates.template(id: "single_16_9"))
        XCTAssertEqual(CollageTemplates.equivalent(of: single, aspectLabel: "9:16")?.id, "single_9_16")
        let split = try XCTUnwrap(CollageTemplates.all.first { $0.aspectLabel == "16:9" && $0.photos == 3 && !$0.overlap })
        var doc = CollageDocument()
        doc.collages = [CollageItem(templateID: single.id, photos: ["a.jpg"], focus: [CGPoint(x: 0.2, y: 0.3)], locked: true),
                        CollageItem(templateID: split.id, photos: ["b.jpg", nil, "c.jpg"])]
        XCTAssertEqual(doc.changeAspect(to: "9:16"), 2)
        XCTAssertTrue(doc.collages.allSatisfy { $0.template?.aspectLabel == "9:16" })
        XCTAssertEqual(doc.collages[0].focus, [CGPoint(x: 0.2, y: 0.3)])
        XCTAssertTrue(doc.collages[0].locked)
        // Las casillas vacías se quedan donde estaban.
        XCTAssertEqual(doc.collages[1].photos, ["b.jpg", nil, "c.jpg"])
        XCTAssertEqual(doc.collages[1].template?.photos, 3)
        // Ya en la proporción: no cambia nada.
        XCTAssertEqual(doc.changeAspect(to: "9:16"), 0)
    }

    // MARK: - Dividir un tramo

    func testSplitOptions() {
        XCTAssertEqual(CollageDocument.splitOptions(slides: 2), [[1, 1]])
        XCTAssertEqual(CollageDocument.splitOptions(slides: 3), [[1, 1, 1], [1, 2], [2, 1]].sorted { $0.lexicographicallyPrecedes($1) })
        XCTAssertEqual(CollageDocument.splitOptions(slides: 1), [])
    }

    func testSplitSendsEachPhotoWhereItsCenterIs() throws {
        // Un tramo de 3 diapositivas con 3 columnas iguales (una por diapositiva).
        let template = try XCTUnwrap(CarouselTemplates.albumTemplates(for: .square, photos: 3, slides: 3)
            .first { t in t.cells.allSatisfy { abs($0.w - 1.0 / 3) < 0.001 && $0.h > 0.99 } })
        var doc = CollageDocument(carouselFormat: .square)
        doc.insertCollage(template, at: 0)
        doc.collages[0].photos = ["a", "b", "c"]
        doc.collages[0].zoom = [1, 2, 1]
        doc.collages[0].locked = true
        let order = template.cells.enumerated().sorted { $0.element.x < $1.element.x }.map { doc.collages[0].photos[$0.offset]! }
        XCTAssertTrue(doc.split(at: 0, into: [1, 2]) { _ in 1 })
        XCTAssertEqual(doc.collages.count, 2)
        XCTAssertEqual(doc.slideCount, 3)
        XCTAssertEqual(doc.collages.map { $0.template?.slides }, [1, 2])
        XCTAssertEqual(doc.collages[0].placedPhotos, [order[0]])
        XCTAssertEqual(Set(doc.collages[1].placedPhotos), Set(order[1...]))
        XCTAssertTrue(doc.collages.allSatisfy(\.locked))
        // El zoom sigue a su foto.
        let withZoom = doc.collages.flatMap { item in zip(item.photos, item.zoom).filter { $0.0 == "b" }.map(\.1) }
        XCTAssertEqual(withZoom, [2])
    }

    func testSplitLeavesAnEmptyCellWhereThereAreNoPhotos() throws {
        // Una sola foto en la primera diapositiva de un tramo de 2.
        let template = try XCTUnwrap(CarouselTemplates.albumTemplates(for: .square, photos: 2, slides: 2)
            .first { t in t.cells.allSatisfy { abs($0.w - 0.5) < 0.001 } })
        var doc = CollageDocument(carouselFormat: .square)
        doc.insertCollage(template, at: 0)
        let left = template.cells.firstIndex { $0.x < 0.25 }!
        doc.collages[0].photos[left] = "a"
        XCTAssertTrue(doc.split(at: 0, into: [1, 1]) { _ in nil })
        XCTAssertEqual(doc.collages.map(\.placedPhotos), [["a"], []])
        XCTAssertEqual(doc.collages[1].photos, [nil])
        // Un tramo de 1 diapositiva o unas partes que no suman no se dividen.
        XCTAssertFalse(doc.split(at: 0, into: [1]) { _ in nil })
        XCTAssertFalse(doc.split(at: 0, into: [1, 1]) { _ in nil })
    }
}
