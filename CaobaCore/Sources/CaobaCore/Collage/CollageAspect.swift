import Foundation

extension CollageTemplates {
    /// La misma plantilla en otra proporción: la que se llama igual sin la proporción («Single
    /// 16:9» → «Single 9:16»). Si no la hay, una del mismo tipo con las mismas fotos y, si tampoco,
    /// cualquiera con las mismas fotos. `nil` si no hay ninguna con esa proporción y esas fotos.
    public static func equivalent(of template: CollageTemplate, aspectLabel: String) -> CollageTemplate? {
        if template.aspectLabel == aspectLabel { return template }
        let base = baseName(template)
        let sameAspect = all.filter { $0.aspectLabel == aspectLabel && $0.photos == template.photos }
        return sameAspect.first { baseName($0) == base && $0.overlap == template.overlap }
            ?? sameAspect.first { type(of: $0) == type(of: template) }
            ?? sameAspect.first { $0.overlap == template.overlap }
            ?? sameAspect.first
    }

    /// El nombre sin la proporción («Columna 75 + 25 dividida»).
    private static func baseName(_ template: CollageTemplate) -> String {
        template.name.replacingOccurrences(of: template.aspectLabel, with: "").trimmingCharacters(in: .whitespaces)
    }
}

extension CollageDocument {
    /// Pasa cada collage que no tenga esta proporción a su plantilla equivalente (ver
    /// `CollageTemplates.equivalent`), con las mismas fotos en las mismas casillas, sus encuadres,
    /// el candado y «Estirar». Un libre conserva sus marcos (cambia solo la plantilla de la que
    /// salió). Devuelve cuántos ha cambiado. Lo usa el Slideshow al cambiar el formato del vídeo.
    @discardableResult
    public mutating func changeAspect(to aspectLabel: String) -> Int {
        var changed = 0
        for index in collages.indices {
            let old = collages[index]
            guard let template = old.template, template.aspectLabel != aspectLabel,
                  let equivalent = CollageTemplates.equivalent(of: template, aspectLabel: aspectLabel) else { continue }
            var item = CollageItem(id: old.id, templateID: equivalent.id, photos: old.photos, focus: old.focus,
                                   locked: old.locked, stretch: old.stretch)
            item.zoom = old.zoom
            item.respectCuts = old.respectCuts
            item.free = old.free
            collages[index] = item
            changed += 1
        }
        return changed
    }
}
