import Testing
import Foundation
@testable import CaobaCore

@Suite("Recomponer el slideshow")
struct SlideshowRecomposeTests {
    private func photo(_ id: String, _ minute: Int?, landscape: Bool? = true) -> SlideshowRecompose.Photo {
        SlideshowRecompose.Photo(id: id, date: minute.map { Date(timeIntervalSince1970: Double($0) * 60) }, isLandscape: landscape)
    }

    @Test("Sin parecidos ni rachas, queda por fecha (las que no tienen fecha, al final)")
    func byDate() {
        let photos = [photo("c", 3), photo("a", 1), photo("x", nil), photo("b", 2)]
        #expect(SlideshowRecompose.order(photos, similarity: .init()) == ["a", "b", "c", "x"])
    }

    @Test("Dos casi iguales seguidas se separan con la siguiente que no se parece")
    func separatesNearDuplicates() {
        let photos = [photo("a", 1), photo("a2", 2), photo("b", 3), photo("c", 4)]
        // a y a2 casi iguales (0,3); lo demás, distinto.
        let similarity = SlideshowRecompose.Similarity(distances: [0: [1: 0.3, 2: 0.9, 3: 0.9], 1: [2: 0.9, 3: 0.9], 2: [3: 0.9]])
        #expect(SlideshowRecompose.order(photos, similarity: similarity) == ["a", "b", "a2", "c"])
    }

    @Test("Una racha de la misma orientación se rompe con la vertical que viene cerca")
    func alternatesOrientation() {
        let photos = [photo("h1", 1), photo("h2", 2), photo("h3", 3), photo("h4", 4), photo("v1", 5, landscape: false)]
        #expect(SlideshowRecompose.order(photos, similarity: .init()) == ["h1", "h2", "h3", "v1", "h4"])
    }

    @Test("Nada se aleja más de la ventana: si la vertical está lejos, no se adelanta")
    func keepsChronology() {
        let photos = (1...8).map { (n: Int) in photo("h\(n)", n) } + [photo("v", 9, landscape: false)]
        #expect(SlideshowRecompose.order(photos, similarity: .init()).prefix(4) == ["h1", "h2", "h3", "h4"])
    }

    @Test("Analiza fotos de verdad: una foto y su copia se parecen más que dos distintas")
    func analyzesRealFiles() async throws {
        let folder = try TestImages.makeTempFolder()
        let a = try TestImages.makePhoto(in: folder, name: "a.jpg")
        let copy = folder.appendingPathComponent("a2.jpg")
        try FileManager.default.copyItem(at: a, to: copy)
        let other = try TestImages.write(TestImages.solid(width: 300, height: 400, r: 0.1, g: 0.8, b: 0.2), to: folder.appendingPathComponent("b.jpg"))
        let photos = [photo("a.jpg", 1), photo("a2.jpg", 2), photo("b.jpg", 3)]
        let similarity = try await SlideshowRecompose.analyze(photos, urls: [a, copy, other]) { _ in }
        let same = try #require(similarity.distance(0, 1))
        let different = try #require(similarity.distance(0, 2))
        #expect(same < different)
        #expect(same < SlideshowRecompose.nearDuplicateDistance)
    }
}
