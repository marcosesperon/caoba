import Foundation
import Observation
import CaobaCore

/// Las plantillas propias del usuario: composiciones (de una página o de un pliego) y álbumes
/// enteros. Valen para cualquier sesión y álbum, así que se guardan en las preferencias, como los
/// tipos de álbum. Se pueden exportar e importar en un fichero para pasarlas a otro Mac.
@MainActor
@Observable
final class AlbumTemplateStore {
    static let shared = AlbumTemplateStore()
    static let key = "caoba.album.userTemplates"

    /// Un estilo de texto guardado con nombre («Título», «Pie»…).
    struct TextStyle: Codable, Identifiable, Equatable {
        var id = UUID()
        var name: String
        var style: AlbumTextStyle
    }

    /// Lo que se guarda (y lo que va en el fichero de exportar). Se lee con valores por defecto
    /// para que lo guardado antes de añadir un apartado (p. ej. los estilos) no se pierda.
    struct Saved: Codable {
        var compositions: [AlbumCompositionTemplate] = []
        var albums: [AlbumTemplate] = []
        var textStyles: [TextStyle] = []

        init(compositions: [AlbumCompositionTemplate], albums: [AlbumTemplate], textStyles: [TextStyle]) {
            self.compositions = compositions
            self.albums = albums
            self.textStyles = textStyles
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            compositions = try c.decodeIfPresent([AlbumCompositionTemplate].self, forKey: .compositions) ?? []
            albums = try c.decodeIfPresent([AlbumTemplate].self, forKey: .albums) ?? []
            textStyles = try c.decodeIfPresent([TextStyle].self, forKey: .textStyles) ?? []
        }
    }

    private(set) var compositions: [AlbumCompositionTemplate] = []
    private(set) var albums: [AlbumTemplate] = []
    private(set) var textStyles: [TextStyle] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            compositions = saved.compositions
            albums = saved.albums
            textStyles = saved.textStyles
        }
    }

    // MARK: - Estilos de texto

    func addTextStyle(named name: String, style: AlbumTextStyle) {
        let clean = name.trimmingCharacters(in: .whitespaces)
        textStyles.append(TextStyle(name: uniqueName(clean.isEmpty ? L("Estilo") : clean, taken: textStyles.map(\.name)), style: style))
        save()
    }

    func renameTextStyle(_ id: UUID, to name: String) {
        guard let index = textStyles.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        textStyles[index].name = name
        save()
    }

    func deleteTextStyle(_ id: UUID) {
        textStyles.removeAll { $0.id == id }
        save()
    }

    // MARK: - Composiciones

    /// Las de esa parte (una página o el pliego entero) con ese número de fotos (o marcos).
    func compositions(scope: AlbumCompositionTemplate.Scope, photos: Int) -> [AlbumCompositionTemplate] {
        compositions.filter { $0.scope == scope && $0.photoCount == photos }
    }

    func add(_ template: AlbumCompositionTemplate) {
        var template = template
        template.name = uniqueName(template.name, taken: compositions.map(\.name))
        compositions.append(template)
        save()
    }

    func renameComposition(_ id: UUID, to name: String) {
        guard let index = compositions.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        compositions[index].name = name
        save()
    }

    func deleteComposition(_ id: UUID) {
        compositions.removeAll { $0.id == id }
        save()
    }

    // MARK: - Álbumes

    func add(_ template: AlbumTemplate) {
        var template = template
        template.name = uniqueName(template.name, taken: albums.map(\.name))
        albums.append(template)
        save()
    }

    func renameAlbum(_ id: UUID, to name: String) {
        guard let index = albums.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        albums[index].name = name
        save()
    }

    func deleteAlbum(_ id: UUID) {
        albums.removeAll { $0.id == id }
        save()
    }

    func album(id: UUID?) -> AlbumTemplate? { albums.first { $0.id == id } }

    // MARK: - Exportar e importar

    /// Todas las plantillas en un fichero (JSON).
    func exportData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Saved(compositions: compositions, albums: albums, textStyles: textStyles))
    }

    /// Añade las de un fichero exportado (las que ya están, por su id, no se duplican). Devuelve
    /// cuántas ha añadido.
    @discardableResult
    func importData(_ data: Data) throws -> Int {
        let saved = try JSONDecoder().decode(Saved.self, from: data)
        let knownC = Set(compositions.map(\.id)), knownA = Set(albums.map(\.id)), knownS = Set(textStyles.map(\.id))
        let newC = saved.compositions.filter { !knownC.contains($0.id) }
        let newA = saved.albums.filter { !knownA.contains($0.id) }
        let newS = saved.textStyles.filter { !knownS.contains($0.id) }
        compositions += newC
        albums += newA
        textStyles += newS
        save()
        return newC.count + newA.count + newS.count
    }

    // MARK: -

    private func uniqueName(_ base: String, taken names: [String]) -> String {
        let taken = Set(names.map { $0.lowercased() })
        guard taken.contains(base.lowercased()) else { return base }
        var number = 2
        while taken.contains("\(base) \(number)".lowercased()) { number += 1 }
        return "\(base) \(number)"
    }

    private func save() {
        if let data = try? JSONEncoder().encode(Saved(compositions: compositions, albums: albums, textStyles: textStyles)) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
