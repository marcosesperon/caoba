import Testing
import Foundation
import CoreGraphics
@testable import CaobaCore

@Suite("Lista del Contact Sheet")
struct ContactSheetListTests {
    @Test("Se guarda en el .caoba sin tocar las demás secciones")
    func roundTrip() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileOrderSettings(names: ["b.jpg", "a.jpg"]).save(in: folder)

        #expect(ContactSheetList.load(from: folder) == nil)
        let saved = ContactSheetList(list: SlideshowPhotoList(order: ["a.jpg", "b.jpg", "c.jpg"], followsFolder: false,
                                                              origin: .tag("Elegidas", color: 2), sort: .manual, excluded: ["b.jpg"]))
        try saved.save(in: folder)
        #expect(ContactSheetList.load(from: folder) == saved)
        #expect(FileOrderSettings.load(from: folder)?.names == ["b.jpg", "a.jpg"])
    }

    @Test("Mover una foto delante de otra, al final o meter una nueva")
    func move() {
        let order = ["a", "b", "c", "d"]
        #expect(ContactSheetList.move("d", before: "b", in: order) == ["a", "d", "b", "c"])
        #expect(ContactSheetList.move("a", before: "d", in: order) == ["b", "c", "a", "d"])
        #expect(ContactSheetList.move("b", before: nil, in: order) == ["a", "c", "d", "b"])
        #expect(ContactSheetList.move("x", before: "c", in: order) == ["a", "b", "x", "c", "d"])
        #expect(ContactSheetList.move("c", before: "c", in: order) == order)
    }

    @Test("Soltar encima: se cambian de sitio, o la de fuera ocupa el sitio")
    func replace() {
        let order = ["a", "b", "c", "d"]
        #expect(ContactSheetList.replace("b", with: "d", in: order) == ["a", "d", "c", "b"])
        #expect(ContactSheetList.replace("a", with: "x", in: order) == ["x", "b", "c", "d", "a"])
        #expect(ContactSheetList.replace("b", with: "b", in: order) == order)
        #expect(ContactSheetList.replace("z", with: "a", in: order) == order)
    }

    @Test("Color del borde: el elegido o el automático del fondo")
    func borderColor() {
        var options = ContactSheetOptions(background: .black)
        #expect(options.resolvedBorderColor == CanvasColor.black.border)
        options.borderColor = RGBColor(red: 1, green: 0, blue: 0)
        #expect(options.resolvedBorderColor.components?.prefix(3).map { ($0 * 100).rounded() } == [100, 0, 0])
    }

    @Test("La posición del logo es la misma que usa la hoja")
    func logoRect() {
        let canvas = PixelSize(width: 1000, height: 800)
        let logo = LogoOptions(url: URL(fileURLWithPath: "/x.png"), position: .bottomRight, sizePercent: 20, opacity: 80)
        let rect = Drawing.logoRect(logo, logoSize: PixelSize(width: 400, height: 100), canvas: canvas)
        #expect(rect?.width == 200)
        #expect(rect?.height == 50)
        #expect(Drawing.logoRect(logo, logoSize: PixelSize(width: 0, height: 0), canvas: canvas) == nil)
    }
}
