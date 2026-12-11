import XCTest
import CoreGraphics
import AVFoundation
@testable import CaobaCore

/// El álbum para hojear: las hojas, las caras cortadas, el PDF y el vídeo de prueba.
final class AlbumBookTests: XCTestCase {
    private let small = AlbumSpec(pageWidthMM: 100, pageHeightMM: 100, bleedMM: 3, safetyMM: 10, spineMM: 5, ppi: 300)

    /// Un pliego con una foto en cada página (o `nil` en blanco).
    private func spread(_ left: String?, _ right: String?) -> AlbumSpread {
        AlbumSpread(layout: .pages(left: left.map { AlbumBlock(node: .cell(AlbumCell(photo: $0, bleed: true))) },
                                   right: right.map { AlbumBlock(node: .cell(AlbumCell(photo: $0, bleed: true))) }))
    }

    private func document(spreads: Int, single: Bool = false, cover: Bool = false) -> AlbumDocument {
        var spec = small
        spec.singleFirstLast = single
        if cover { spec.cover = AlbumCover(widthMM: 110, heightMM: 110, spineWidthMM: 10, bleedMM: 5) }
        var doc = AlbumDocument(typeName: "Prueba", spec: spec)
        doc.spreads = (0..<spreads).map { _ in spread("a.jpg", "b.jpg") }
        if cover { doc.cover = AlbumDocument.initialCover(photo: "a.jpg") }
        return doc
    }

    // MARK: - Hojas

    func testLeavesChainSpreadsBetweenCovers() {
        let book = AlbumBook(document: document(spreads: 3))
        XCTAssertEqual(book.leaves.count, 4)
        XCTAssertEqual(book.positionCount, 5)
        XCTAssertEqual(book.leaves[0].front, .plainCover)
        XCTAssertEqual(book.leaves[0].back, .spread(0, .left))
        XCTAssertEqual(book.leaves[1].front, .spread(0, .right))
        XCTAssertEqual(book.leaves[1].back, .spread(1, .left))
        XCTAssertEqual(book.leaves[3].front, .spread(2, .right))
        XCTAssertEqual(book.leaves[3].back, .plainCover)
        // Cerrado por delante no hay nada a la izquierda; por detrás, nada a la derecha.
        XCTAssertNil(book.left(at: 0))
        XCTAssertEqual(book.right(at: 0)?.content, .plainCover)
        XCTAssertEqual(book.left(at: 2)?.content, .spread(1, .left))
        XCTAssertEqual(book.right(at: 2)?.content, .spread(1, .right))
        XCTAssertNil(book.right(at: 4))
        XCTAssertEqual(book.spreadIndex(at: 2), 1)
        XCTAssertNil(book.spreadIndex(at: 0))
        XCTAssertEqual(book.position(ofSpread: 2), 3)
    }

    func testSinglePageSpreadsLeaveTheUnusedSideBlank() {
        let book = AlbumBook(document: document(spreads: 3, single: true))
        XCTAssertEqual(book.leaves[0].back, .blank)
        XCTAssertEqual(book.right(at: 1)?.content, .spread(0, .right))
        XCTAssertEqual(book.left(at: 3)?.content, .spread(2, .left))
        XCTAssertEqual(book.right(at: 3)?.content, .blank)
    }

    func testCoverUsesItsOwnSizeAndPlainCoverOverhangs() {
        let withCover = AlbumBook(document: document(spreads: 2, cover: true))
        XCTAssertEqual(withCover.leaves.first?.front, .cover(.right))
        XCTAssertEqual(withCover.leaves.last?.back, .cover(.left))
        XCTAssertEqual(withCover.leaves.first?.sizeMM, CGSize(width: 110, height: 110))
        XCTAssertEqual(withCover.leaves[1].sizeMM, CGSize(width: 100, height: 100))
        // Sin portada, la tapa lisa sobresale un poco de las páginas.
        let plain = AlbumBook(document: document(spreads: 2))
        XCTAssertEqual(plain.leaves.first?.sizeMM, CGSize(width: 110, height: 110))
        XCTAssertEqual(plain.maxLeafSizeMM, CGSize(width: 110, height: 110))
    }

    func testEmptyAlbumIsJustTheTwoCovers() {
        let book = AlbumBook(document: document(spreads: 0))
        XCTAssertEqual(book.leaves.count, 2)
        XCTAssertEqual(book.leaves[0].back, .blank)
        XCTAssertEqual(book.leaves[1].front, .blank)
    }

    // MARK: - Caras cortadas

    func testFacesAreTrimmedWithoutBleed() throws {
        let folder = try TestImages.makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try TestImages.write(TestImages.solid(width: 600, height: 600, r: 1, g: 0, b: 0), to: folder.appendingPathComponent("a.jpg"))
        try TestImages.write(TestImages.solid(width: 600, height: 600, r: 0, g: 0, b: 1), to: folder.appendingPathComponent("b.jpg"))
        let pages = AlbumBookPages(document: document(spreads: 1), folder: folder, ppi: 100)
        let left = try pages.image(.spread(0, .left), sizeMM: CGSize(width: 100, height: 100))
        // 100 mm a 100 ppp: 394 px, sin el sangrado.
        XCTAssertEqual(left.width, 394)
        XCTAssertTrue(TestImages.isRed(TestImages.pixel(left, x: 2, y: 2)))
        XCTAssertTrue(TestImages.isRed(TestImages.pixel(left, x: 360, y: 390)))
        // Junto al lomo queda media separación en blanco (las fotos de las dos páginas no se juntan).
        XCTAssertTrue(TestImages.isWhite(TestImages.pixel(left, x: 392, y: 200)))
        let right = try pages.image(.spread(0, .right), sizeMM: CGSize(width: 100, height: 100))
        XCTAssertTrue(TestImages.isBlue(TestImages.pixel(right, x: 30, y: 200)))
        // Con sangrado: 3 mm más por cada lado.
        let bled = try XCTUnwrap(pages.imageWithBleed(.spread(0, .left)))
        XCTAssertEqual(bled.bleedMM, 3)
        XCTAssertEqual(bled.image.width, 417, accuracy: 1)
        // En blanco y tapa lisa.
        let blank = try pages.image(.blank, sizeMM: CGSize(width: 100, height: 100))
        XCTAssertTrue(TestImages.isWhite(TestImages.pixel(blank, x: 50, y: 50)))
        let plain = try pages.image(.plainCover, sizeMM: CGSize(width: 110, height: 110))
        XCTAssertFalse(TestImages.isWhite(TestImages.pixel(plain, x: 50, y: 50)))
    }

    // MARK: - Grosor y poses

    func testThicknessComesFromTheSpecWithDefaults() {
        var doc = document(spreads: 3)
        // Por defecto: 2 tapas de 3 mm y 2 hojas de 1,5 mm.
        XCTAssertEqual(AlbumBook(document: doc).thicknessMM, 9, accuracy: 0.001)
        doc.spec.leafThicknessMM = 2
        doc.spec.coverThicknessMM = 4
        XCTAssertEqual(AlbumBook(document: doc).thicknessMM, 12, accuracy: 0.001)
        // Se guarda y se lee; lo de antes, sin ellas, se lee con los de por defecto.
        let data = try! JSONEncoder().encode(doc.spec)
        XCTAssertEqual(try! JSONDecoder().decode(AlbumSpec.self, from: data).leafThicknessMM, 2)
        let old = try! JSONDecoder().decode(AlbumSpec.self, from: Data("{}".utf8))
        XCTAssertNil(old.leafThicknessMM)
        XCTAssertEqual(old.leafThickness, AlbumSpec.defaultLeafThicknessMM)
    }

    func testPosesStackLeavesOnEachSide() {
        let book = AlbumBook(document: document(spreads: 3))   // tapa, 2 hojas, contratapa: 3 + 1,5 + 1,5 + 3
        // Cerrado: todo a la derecha, la tapa arriba (sobre las demás) y la contratapa en la mesa.
        let closed = book.poses(position: 0, turn: 0)
        XCTAssertEqual(closed.map(\.angle), [0, 0, 0, 0])
        XCTAssertEqual(closed[0].z, 6, accuracy: 0.001)
        XCTAssertEqual(closed[3].z, 0, accuracy: 0.001)
        // Abierto en el pliego 2: tapa y una hoja a la izquierda (del revés), el resto a la derecha.
        let open = book.poses(position: 2, turn: 0)
        XCTAssertEqual(open[0].angle, .pi, accuracy: 0.001)
        XCTAssertEqual(open[0].z, 3, accuracy: 0.001)     // la arista del lomo, arriba de su grueso
        XCTAssertEqual(open[1].z, 4.5, accuracy: 0.001)
        XCTAssertEqual(open[2].angle, 0)
        XCTAssertEqual(open[2].z, 3, accuracy: 0.001)     // sobre la contratapa
        // A mitad de giro, la hoja va de canto y por encima de las dos pilas.
        let half = book.poses(position: 2, turn: 0.5)
        XCTAssertEqual(half[2].angle, .pi / 2, accuracy: 0.001)
        XCTAssertGreaterThan(half[2].z, 4.5)
    }

    func testBothPagesOfASpreadSitAtTheSameHeight() {
        let book = AlbumBook(document: document(spreads: 3))
        // En el pliego 1 a la izquierda solo está la tapa (3 mm) y a la derecha 6 mm: la pila baja
        // se estira para que las dos caras queden a la misma altura (sin escalón en el lomo).
        for position in 1...3 {
            let poses = book.poses(position: position, turn: 0)
            XCTAssertEqual(book.faceHeight(poses, index: position - 1, side: .left),
                           book.faceHeight(poses, index: position, side: .right), accuracy: 0.001)
        }
        let first = book.poses(position: 1, turn: 0)
        XCTAssertEqual(first[0].scale, 2, accuracy: 0.001)
        XCTAssertEqual(first[1].scale, 1, accuracy: 0.001)
        // Mientras gira la hoja la altura cambia suave: al final del giro coincide con la siguiente.
        let end = book.poses(position: 1, turn: 1), next = book.poses(position: 2, turn: 0)
        for (a, b) in zip(end, next) {
            XCTAssertEqual(a.z, b.z, accuracy: 0.001)
            XCTAssertEqual(a.scale, b.scale, accuracy: 0.001)
        }
    }

    // MARK: - Escena 3D

    func testSceneRendersBackgroundAndPagesFromAboveAndTilted() throws {
        let folder = try TestImages.makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try TestImages.write(TestImages.solid(width: 400, height: 400, r: 1, g: 0, b: 0), to: folder.appendingPathComponent("a.jpg"))
        try TestImages.write(TestImages.solid(width: 400, height: 400, r: 0, g: 0, b: 1), to: folder.appendingPathComponent("b.jpg"))
        let pages = AlbumBookPages(document: document(spreads: 2), folder: folder, ppi: 60)
        let scene = AlbumBookScene(book: pages.book) { try? pages.image($0, sizeMM: $1) }
        let canvas = PixelSize(width: 800, height: 400)
        let open = try scene.render(.init(position: 1), size: canvas)
        XCTAssertEqual(open.width, 800)
        let corner = TestImages.pixel(open, x: 2, y: 2)
        XCTAssertTrue(corner.r < 80 && corner.g < 80 && corner.b < 80, "Fondo oscuro: \(corner)")
        // Cenital: cada página con su foto, lejos del lomo.
        let left = TestImages.pixel(open, x: 250, y: 200), right = TestImages.pixel(open, x: 550, y: 200)
        XCTAssertTrue(left.r > 150 && left.b < 80, "Izquierda roja: \(left)")
        XCTAssertTrue(right.b > 150 && right.r < 80, "Derecha azul: \(right)")
        // Inclinado y a medio giro no se rompe; el punto de la página sigue cayendo dentro del lienzo.
        _ = try scene.render(.init(position: 1, turn: 0.5, angle: 40), size: canvas)
        _ = try scene.render(.init(position: 1, angle: 40), size: canvas)
        let point = try XCTUnwrap(scene.canvasPoint(side: .right, pageSize: CGSize(width: 100, height: 100), x: 50, y: 50))
        XCTAssertTrue((0...800).contains(point.x) && (0...400).contains(point.y))
        XCTAssertGreaterThan(point.x, 400)
        // Cerrado: la tapa lisa en el centro, no el fondo.
        let closed = try scene.render(.init(position: 0), size: canvas)
        let center = TestImages.pixel(closed, x: 400, y: 200)
        XCTAssertFalse(abs(center.r - corner.r) < 8 && abs(center.g - corner.g) < 8, "Tapa, no fondo: \(center)")
    }

    // MARK: - PDF y vídeo

    func testVideoTimelineHoldsThenTurns() {
        let timeline = AlbumBookExport.VideoTimeline(positions: 3, hold: 2, turn: 1)
        XCTAssertEqual(timeline.totalDuration, 8)
        XCTAssertEqual(timeline.state(at: 1).position, 0)
        XCTAssertEqual(timeline.state(at: 1).turn, 0)
        XCTAssertEqual(timeline.state(at: 2.5).position, 0)
        XCTAssertEqual(timeline.state(at: 2.5).turn, 0.5, accuracy: 0.001)
        XCTAssertEqual(timeline.state(at: 3.5).position, 1)
        XCTAssertEqual(timeline.state(at: 7.9).position, 2)
        XCTAssertEqual(timeline.state(at: 7.9).turn, 0)
        // Sin portada empieza en la posición 1.
        let inside = AlbumBookExport.VideoTimeline(positions: 3, hold: 2, turn: 1, first: 1)
        XCTAssertEqual(inside.state(at: 1).position, 1)
        XCTAssertEqual(inside.state(at: 7.9).position, 3)
    }

    func testPositionsWithAndWithoutCovers() {
        // 3 pliegos: tapa, 2 hojas, contratapa → posiciones 0 (cerrado) a 4 (cerrado por detrás).
        let book = AlbumBook(document: document(spreads: 3))
        XCTAssertEqual(book.positions(covers: true), 0...4)
        XCTAssertEqual(book.positions(covers: false), 1...3)
        // Sin pliegos queda la única vista abierta (en blanco).
        XCTAssertEqual(AlbumBook(document: document(spreads: 0)).positions(covers: false), 1...1)
    }

    func testMusicFadesInAndOutWhereverItEnds() {
        let song = URL(fileURLWithPath: "/tmp/cancion.m4a")
        // Canción más larga que el vídeo: suena todo el vídeo y baja al final.
        let long = AlbumBookExport.musicSegment(song: song, songLength: 200, videoLength: 30)
        XCTAssertEqual(long.end, 30)
        XCTAssertEqual(long.fadeInSeconds, 2)
        XCTAssertEqual(long.fadeOutSeconds, 3)
        // Más corta: baja al acabar la canción (el resto, en silencio).
        let short = AlbumBookExport.musicSegment(song: song, songLength: 20, videoLength: 60)
        XCTAssertEqual(short.end, 20)
        XCTAssertEqual(short.fadeOutSeconds, 3)
        // Muy poco que sonar: cada fundido, una cuarta parte como mucho.
        let tiny = AlbumBookExport.musicSegment(song: song, songLength: 200, videoLength: 6)
        XCTAssertEqual(tiny.fadeInSeconds, 1.5, accuracy: 0.001)
        XCTAssertEqual(tiny.fadeOutSeconds, 1.5, accuracy: 0.001)
    }

    func testVideoSizes() {
        XCTAssertEqual(AlbumBookExport.VideoOptions().size, PixelSize(width: 1920, height: 1080))
        XCTAssertEqual(AlbumBookExport.VideoOptions(resolution: .uhd4k, shape: .square).size, PixelSize(width: 2160, height: 2160))
        XCTAssertEqual(AlbumBookExport.proofName(album: "Novios", extension: "pdf"), "Novios - Prueba.pdf")
    }

    func testPDFHasOnePagePerPosition() throws {
        let folder = try TestImages.makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try TestImages.makePhoto(in: folder, name: "a.jpg")
        try TestImages.makePhoto(in: folder, name: "b.jpg")
        let pages = AlbumBookPages(document: document(spreads: 3, cover: true), folder: folder, ppi: 40)
        let url = folder.appendingPathComponent("prueba.pdf")
        try AlbumBookExport.writePDF(pages, to: url)
        let pdf = try XCTUnwrap(CGPDFDocument(url as CFURL))
        XCTAssertEqual(pdf.numberOfPages, 5)
        let box = try XCTUnwrap(pdf.page(at: 1)?.getBoxRect(.mediaBox))
        XCTAssertGreaterThan(box.width, box.height)
        // Sin portada ni contraportada, solo los 3 pliegos.
        try AlbumBookExport.writePDF(pages, to: url, covers: false)
        XCTAssertEqual(try XCTUnwrap(CGPDFDocument(url as CFURL)).numberOfPages, 3)
    }

    func testVideoIsWrittenWithItsDuration() async throws {
        let folder = try TestImages.makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try TestImages.makePhoto(in: folder, name: "a.jpg")
        try TestImages.makePhoto(in: folder, name: "b.jpg")
        let pages = AlbumBookPages(document: document(spreads: 1), folder: folder, ppi: 30)
        let url = folder.appendingPathComponent("prueba.mp4")
        let options = AlbumBookExport.VideoOptions(secondsPerSpread: 1, turnSeconds: 0.5, fps: 10)
        try await AlbumBookExport.writeVideo(pages, to: url, options: options)
        // 3 posiciones de 1 s y 2 giros de 0,5 s.
        let duration = try await AVURLAsset(url: url).load(.duration)
        XCTAssertEqual(CMTimeGetSeconds(duration), 4, accuracy: 0.2)
        // Solo el interior: el pliego quieto 1 s, sin abrir ni cerrar.
        var inside = options
        inside.covers = false
        try await AlbumBookExport.writeVideo(pages, to: url, options: inside)
        let insideDuration = try await AVURLAsset(url: url).load(.duration)
        XCTAssertEqual(CMTimeGetSeconds(insideDuration), 1, accuracy: 0.2)
    }
}
