import Foundation
import CoreGraphics

/// Lo que se sabe del contenido de una foto para elegir plantilla: su sujeto y cuántas caras tiene
/// (la proporción se lee del fichero). Se calcula a la vez que el encuadre automático y se guarda en
/// el collage (`CollageDocument.photoInfo`).
public struct CollagePhotoInfo: Codable, Sendable, Equatable {
    /// Caja del sujeto (0-1, origen arriba-izquierda); `nil` si no se encontró nada.
    public var subject: CGRect?
    public var faceCount: Int

    public init(subject: CGRect?, faceCount: Int) {
        self.subject = subject
        self.faceCount = faceCount
    }
}

/// Otras composiciones de un collage o tramo (‹ › y «al azar») y la mejor plantilla para otro
/// número de fotos (− N +), como en la fila del pliego del álbum.
public enum CollageAlternatives {
    /// Una plantilla posible y qué foto va en cada casilla (índices de las fotos que se le dan).
    public struct Candidate: Sendable, Equatable {
        public var template: CollageTemplate
        public var order: [Int]
        public var score: Double
    }

    /// Las plantillas del mismo formato con `count` fotos: en un carrusel, los tramos de su formato
    /// con las mismas diapositivas; en un collage, las de la misma proporción de lienzo (sin las
    /// superpuestas, que son del Slideshow).
    public static func candidates(like template: CollageTemplate, count: Int) -> [CollageTemplate] {
        if let format = CarouselTemplates.format(of: template) {
            return CarouselTemplates.templates(for: format).filter { $0.photos == count && ($0.slides ?? 1) == (template.slides ?? 1) }
        }
        return CollageTemplates.all.filter { !$0.overlap && $0.photos == count && abs($0.aspectRatio - template.aspectRatio) < 0.001 }
    }

    /// Las plantillas ordenadas de mejor a peor para estas fotos, con la misma puntuación que
    /// «Componer» (caras, sujeto y, con `fitGap`, si llenan manteniendo las proporciones).
    public static func ranked(_ templates: [CollageTemplate], profiles: [PhotoProfile], fitGap: Double?, respectCuts: Bool) -> [Candidate] {
        let photos = Array(profiles.indices)
        return templates.filter { $0.photos == profiles.count }.map { template in
            let (indices, total) = ContentComposer.groupScore(photos: photos, profiles: profiles, template: template, fitGap: fitGap, respectCuts: respectCuts)
            return Candidate(template: template, order: indices, score: total)
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.template.id < $1.template.id }
    }
}

extension CollageDocument {
    /// Pone otra plantilla en un collage con sus mismas fotos, cada una en la casilla que dice
    /// `order` (índices de sus fotos, en el orden en que están). Los encuadres a mano siguen a su foto.
    /// `photos` son las fotos que se reparten (por defecto, las que ya tiene; con − N +, una más o
    /// una menos).
    public mutating func applyAlternative(_ candidate: CollageAlternatives.Candidate, photos given: [String]? = nil, at index: Int) {
        guard collages.indices.contains(index) else { return }
        let old = collages[index]
        let photos = given ?? old.placedPhotos
        guard candidate.order.count == candidate.template.photos, candidate.order.allSatisfy(photos.indices.contains) else { return }
        var item = CollageItem(id: old.id, templateID: candidate.template.id, photos: candidate.order.map { photos[$0] },
                               locked: old.locked, stretch: old.stretch)
        item.respectCuts = old.respectCuts
        for (cell, photo) in item.photos.enumerated() {
            guard let photo, let was = old.photos.firstIndex(of: photo) else { continue }
            item.focus[cell] = old.focus[was]
            item.zoom[cell] = old.zoom[was]
        }
        collages[index] = item
    }
}
