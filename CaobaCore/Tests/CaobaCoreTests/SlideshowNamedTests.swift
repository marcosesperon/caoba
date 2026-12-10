import Testing
import Foundation
@testable import CaobaCore

@Suite("Slideshows con nombre")
struct SlideshowNamedTests {
    @Test("Se guarda en su fichero y se lee igual, con su lista de fotos")
    func saveAndLoad() throws {
        let folder = try TestImages.makeTempFolder()
        let library = AlbumLibrary.slideshows(folder: folder.appendingPathComponent("Slideshows"))
        var preset = SlideshowPreset()
        preset.mode = "photos"
        preset.durationPerPhoto = 5
        preset.photoList = SlideshowPhotoList(order: ["b.jpg", "a.jpg"], followsFolder: false, origin: .tag("Boda", color: 2), sort: .manual)
        try preset.save(to: library.file(of: "Boda"))
        #expect(library.albumNames() == ["Boda"])
        #expect(library.file(of: "Boda").lastPathComponent == "Boda.caobaslideshow")
        #expect(try SlideshowPreset.load(fromFile: library.file(of: "Boda")) == preset)
    }

    @Test("Las fotos quitadas del vídeo se guardan y se leen; un fichero sin ellas se lee igual")
    func savesExcluded() throws {
        let folder = try TestImages.makeTempFolder()
        let file = folder.appendingPathComponent("X.caobaslideshow")
        var preset = SlideshowPreset()
        preset.photoList = SlideshowPhotoList(order: ["a.jpg", "b.jpg"], excluded: ["b.jpg"])
        try preset.save(to: file)
        #expect(try SlideshowPreset.load(fromFile: file).photoList?.excluded == ["b.jpg"])

        // De antes, sin el campo: entran todas.
        let old = #"{"photoList":{"order":["a.jpg"],"followsFolder":true,"sort":"name"}}"#
        try Data(old.utf8).write(to: file)
        #expect(try SlideshowPreset.load(fromFile: file).photoList?.excluded == nil)
    }

    @Test("El slideshow del .caoba pasa a uno con nombre: sus fotos en orden y las desmarcadas, quitadas del vídeo")
    func convertsMarkedPhotos() {
        var old = SlideshowPreset()
        old.mode = "photos"
        old.sortMode = "manual"
        old.fileOrder = ["c.jpg", "a.jpg", "b.jpg"]
        old.excludedFiles = ["a.jpg"]
        old.durations = ["c.jpg": 7]
        let named = old.convertedToNamed(folder: [("a.jpg", true), ("b.jpg", true), ("c.jpg", true)])
        #expect(named.photoList == SlideshowPhotoList(order: ["c.jpg", "a.jpg", "b.jpg"], followsFolder: true, origin: nil, sort: .manual, excluded: ["a.jpg"]))
        // Lo demás se queda y lo de la lista de la carpeta desaparece.
        #expect(named.durations == ["c.jpg": 7])
        #expect(named.fileOrder == nil && named.excludedFiles == nil && named.sortMode == nil)
    }

    @Test("Sigue a la carpeta; con filtro de orientación se queda con las que entraban")
    func convertsFollowingAndOrientation() {
        var old = SlideshowPreset()
        old.sortMode = "date"
        old.fileOrder = ["a.jpg", "b.jpg"]
        let following = old.convertedToNamed(folder: [("a.jpg", true), ("b.jpg", false)])
        #expect(following.photoList?.followsFolder == true)
        #expect(following.photoList?.sort == .date)

        old.orientationFilter = "vertical"
        let vertical = old.convertedToNamed(folder: [("a.jpg", true), ("b.jpg", false)])
        #expect(vertical.photoList?.order == ["b.jpg"])
        #expect(vertical.photoList?.followsFolder == false)

        // Muy antiguos, sin orden guardado: las fotos de la carpeta.
        let bare = SlideshowPreset().convertedToNamed(folder: [("x.jpg", nil), ("y.jpg", nil)])
        #expect(bare.photoList == SlideshowPhotoList(order: ["x.jpg", "y.jpg"], followsFolder: true, origin: nil, sort: .name))
    }

    @Test("Una plantilla no lleva la lista y al aplicarla la lista se queda")
    func templatesKeepListAndKind() {
        var montage = SlideshowPreset()
        montage.mode = "collage"
        montage.photoList = SlideshowPhotoList(order: ["a.jpg"])
        #expect(montage.templated().template.photoList == nil)

        var template = SlideshowPreset()
        template.mode = "photos"
        template.durationPerPhoto = 9
        let applied = montage.applying(template: template)
        #expect(applied.photoList == montage.photoList)
        #expect(applied.durationPerPhoto == 9)
    }

    @Test("La secuencia de collages de antes pasa a collages del editor, con sus fotos en orden, focos, tiempos y «Estirar»")
    func convertsLegacySequence() throws {
        var old = SlideshowPreset()
        old.mode = "collage"
        var cs = SlideshowPreset.CollageSection()
        let two = try #require(CollageTemplates.all.first { $0.photos == 2 && !$0.overlap })
        let one = try #require(CollageTemplates.all.first { $0.photos == 1 && !$0.overlap })
        cs.sequence = [two.id, one.id, two.id]
        cs.focusPoints = ["1": [SlideshowPreset.FocusPoint(file: "c.jpg", fx: 0.2, fy: 0.8)]]
        cs.holdByRow = ["0": 6]
        cs.stretchRows = [1]
        cs.gap = 20
        old.collage = cs
        let converted = try #require(old.legacyCollages(photos: ["a.jpg", "b.jpg", "c.jpg", "d.jpg"]))
        let items = converted.document.collages
        // El tercero (2 fotos) ya no cabía con 4 fotos: se queda fuera, como antes.
        #expect(items.map(\.templateID) == [two.id, one.id])
        #expect(items.map(\.placedPhotos) == [["a.jpg", "b.jpg"], ["c.jpg"]])
        #expect(items[1].focus == [CGPoint(x: 0.2, y: 0.8)])
        #expect(items[1].stretch && !items[0].stretch)
        #expect(converted.holds == [items[0].id.uuidString: 6])
        #expect(converted.document.settings.gap == 20)
        #expect(converted.document.order == ["a.jpg", "b.jpg", "c.jpg", "d.jpg"])

        // Con collages del editor ya guardados, no se vuelve a convertir.
        old.collage?.collages = converted.document
        #expect(old.legacyCollages(photos: ["a.jpg"]) == nil)
    }
}
