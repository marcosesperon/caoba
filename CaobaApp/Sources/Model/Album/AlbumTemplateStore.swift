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

    /// Lo que se guarda (y lo que va en el fichero de exportar).
    struct Saved: Codable {
        var compositions: [AlbumCompositionTemplate] = []
        var albums: [AlbumTemplate] = []
    }

    private(set) var compositions: [AlbumCompositionTemplate] = []
    private(set) var albums: [AlbumTemplate] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            compositions = saved.compositions
            albums = saved.albums
        }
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
        return try encoder.encode(Saved(compositions: compositions, albums: albums))
    }

    /// Añade las de un fichero exportado (las que ya están, por su id, no se duplican). Devuelve
    /// cuántas ha añadido.
    @discardableResult
    func importData(_ data: Data) throws -> Int {
        let saved = try JSONDecoder().decode(Saved.self, from: data)
        let knownC = Set(compositions.map(\.id)), knownA = Set(albums.map(\.id))
        let newC = saved.compositions.filter { !knownC.contains($0.id) }
        let newA = saved.albums.filter { !knownA.contains($0.id) }
        compositions += newC
        albums += newA
        save()
        return newC.count + newA.count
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
        if let data = try? JSONEncoder().encode(Saved(compositions: compositions, albums: albums)) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
