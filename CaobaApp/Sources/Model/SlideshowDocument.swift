import SwiftUI
import Observation
import CaobaCore

/// Efecto elegido para una foto en la interfaz: ninguno, al azar o uno concreto.
/// Transición elegida para la entrada de un elemento: una concreta o «Aleatorio».
enum TransitionChoice: Hashable, Codable {
    case kind(TransitionKind)
    case random

    var rawValue: String {
        switch self {
        case .kind(let k): return k.rawValue
        case .random: return "random"
        }
    }

    init(rawValue: String) {
        if rawValue == "random" { self = .random } else { self = TransitionKind(rawValue: rawValue).map { .kind($0) } ?? .kind(.crossfade) }
    }

    var title: LocalizedStringKey {
        switch self {
        case .random: return "Aleatorio"
        case .kind(let k):
            switch k {
            case .crossfade: return "Fundido cruzado"
            case .fadeToBlack: return "Fundido a negro"
            case .cut: return "Corte seco"
            case .slideLeft: return "Deslizar a la izquierda"
            case .slideRight: return "Deslizar a la derecha"
            case .slideUp: return "Deslizar hacia arriba"
            case .slideDown: return "Deslizar hacia abajo"
            case .zoomCross: return "Zoom cruzado"
            case .wipeLeft: return "Barrido a la izquierda"
            case .wipeRight: return "Barrido a la derecha"
            }
        }
    }

    /// El corte no tiene duración.
    var hasDuration: Bool { self != .kind(.cut) }

    static let all: [TransitionChoice] = TransitionKind.allCases.map { .kind($0) } + [.random]
}

enum EffectChoice: Hashable, Codable {
    case none, random
    case effect(KenBurnsEffect)

    var rawValue: String {
        switch self {
        case .none: return "none"
        case .random: return "random"
        case .effect(let e): return e.rawValue
        }
    }

    init(rawValue: String) {
        switch rawValue {
        case "none", "default": self = .none
        case "random": self = .random
        default: self = KenBurnsEffect(rawValue: rawValue).map { .effect($0) } ?? .none
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .none: return "Ninguno"
        case .random: return "Aleatorio"
        case .effect(let e):
            switch e {
            case .zoomIn: return "Zoom in"
            case .zoomOut: return "Zoom out"
            case .panLeft: return "Pan izquierda"
            case .panRight: return "Pan derecha"
            case .panUp: return "Pan arriba"
            case .panDown: return "Pan abajo"
            case .panUpLeft: return "Pan arriba-izq."
            case .panUpRight: return "Pan arriba-der."
            case .panDownLeft: return "Pan abajo-izq."
            case .panDownRight: return "Pan abajo-der."
            case .custom: return "Personalizado"
            }
        }
    }

    /// Etiqueta corta para la tarjeta del timeline.
    /// La marca de «Aleatorio»: en el timeline se pinta con el icono de azar (`shuffle`).
    static let randomBadge = "?"

    var badge: String? {
        switch self {
        case .none: return nil
        case .random: return Self.randomBadge
        case .effect(let e):
            switch e {
            case .zoomIn: return "Z+"
            case .zoomOut: return "Z−"
            case .panLeft: return "←"
            case .panRight: return "→"
            case .panUp: return "↑"
            case .panDown: return "↓"
            case .panUpLeft: return "↖"
            case .panUpRight: return "↗"
            case .panDownLeft: return "↙"
            case .panDownRight: return "↘"
            case .custom: return "✎"
            }
        }
    }

    static let all: [EffectChoice] = [.none, .random] + KenBurnsEffect.allCases.map { .effect($0) }
}

extension VideoFormat {
    /// Para qué sirve cada formato, como lo describía la app antigua.
    var usageTitle: LocalizedStringKey {
        switch self {
        case .landscape16x9: return "Horizontal panorámico · TV, YouTube"
        case .portrait9x16: return "Vertical · Reels, Shorts, TikTok, Stories"
        case .portrait4x5: return "Vertical · Publicación de Instagram"
        case .landscape5x4: return "Horizontal · Publicación apaisada"
        case .portrait2x3: return "Vertical clásico"
        case .landscape3x2: return "Horizontal clásico"
        }
    }
}

/// Qué hay seleccionado en el timeline.
enum TimelineSelection: Equatable {
    case none
    case cover
    case credits
    case text(UUID)
    case photo(String)
    case track(UUID)
    case collage(UUID)
}

/// Un elemento del timeline con su posición en el tiempo.
struct TimelineItem: Identifiable, Equatable {
    enum Kind: Equatable {
        case cover(URL)
        case credits(URL)
        case photo(URL)
        case collage(CollageRow)
        /// Tarjeta de texto: pantalla propia o texto superpuesto al elemento siguiente.
        case text(TextCard)
    }

    var id: String
    var kind: Kind
    var start: Double
    var duration: Double

    var end: Double { start + duration }

    var selection: TimelineSelection {
        switch kind {
        case .cover: return .cover
        case .credits: return .credits
        case .photo(let url): return .photo(url.lastPathComponent)
        case .collage(let row): return .collage(row.id)
        case .text(let card): return .text(card.id)
        }
    }

    var isText: Bool { kind.isTextKind }
}

extension TimelineItem.Kind {
    var isTextKind: Bool { if case .text = self { return true } else { return false } }
}

/// Estado y lógica de un slideshow con nombre (`Slideshows/<nombre>/`). Las vistas solo pintan
/// y llaman aquí; también lo lee y lo guarda en su fichero. Lo abre y lo cierra
/// `SlideshowWorkspace`; su lista de fotos está en `SlideshowDocument+List.swift`.
@MainActor
@Observable
final class SlideshowDocument {
    enum Mode: String, CaseIterable, Identifiable {
        case photos, collage
        var id: String { rawValue }
    }

    unowned let app: AppState

    // Vídeo
    var mode: Mode = .photos
    var format: VideoFormat = .landscape16x9 {
        didSet {
            // Los filtros de proporción que seguían al formato anterior pasan al nuevo.
            if composeSheet.filters.aspect == oldValue.label { composeSheet.filters.aspect = format.label }
            if addFilters.aspect == oldValue.label { addFilters.aspect = format.label }
        }
    }
    var durationPerPhoto = 4.0
    /// Transición por defecto y su duración; y las propias por elemento (nombre de foto, id de collage, "cover", "credits").
    var transitionChoice: TransitionChoice = .kind(.crossfade)
    var transitionDuration = SlideshowSpec.transitionSeconds
    var itemTransitions: [String: TransitionChoice] = [:]
    var itemTransitionDurations: [String: Double] = [:]
    // Texto
    /// Tarjetas de texto del timeline (título, cierre, títulos de sección…).
    var textCards: [TextCard] = []
    var captionStyle: TextStyle = .caption
    /// Patrón de pie para todas las fotos; vacío = sin pies.
    var captionPattern = ""
    /// Pie propio por elemento; cadena vacía = sin pie para ese elemento.
    var itemCaptions: [String: String] = [:]
    var coverURL: URL?
    var coverDuration = 4.0
    var creditsURL: URL?
    var creditsDuration = 4.0
    var watermarkURL: URL?
    var wmPosition: OverlayPosition = .bottomRight
    var wmSize = 30.0
    var wmOpacity = 80.0
    /// Duración propia por nombre de fichero.
    var photoDurations: [String: Double] = [:]
    // Música
    var tracks: [AudioTrack] = []
    var trackDurations: [UUID: Double] = [:]
    // Ritmo (bajo demanda: nada se analiza hasta pulsar «Ajustar al ritmo»)
    /// Golpes de cada pista, por ruta del fichero.
    var beatTracks: [String: BeatTrack] = [:]
    /// Golpes por foto elegidos; `nil` = automático por tramo.
    var beatsPerCut: Int?
    /// Elementos cuya duración la fijó el ritmo: si el usuario los toca, pasan a propios.
    var rhythmItems: Set<String> = []
    var isAnalyzingRhythm = false
    var rhythmMessage: String?
    /// Resultado de «Cuadrar cruces».
    var crossfadeMessage: String?
    /// Aviso tras cambiar el fichero de una pista (recorte ajustado o fichero ilegible).
    var trackFileNotice: String?
    var fadeOut = true
    var normalize = false
    var loopPlaylist = true
    /// Segundos del cruce entre pistas (0 = corte seco) y del fundido final.
    var crossfade = AudioOptions.crossfadeSeconds
    var fadeOutDuration = AudioOptions.fadeOutSeconds
    // Ken Burns (por nombre de fichero)
    var kbSettings = KenBurnsSettings()
    var kbChoices: [String: EffectChoice] = [:]
    var kbPoints: [String: KenBurnsPoints] = [:]
    // Collages
    /// Slideshow de Collages: los collages se montan con el editor del Collage, incrustado aquí.
    /// `collageState` es su copia (lo que se guarda y lo que mira el deshacer); la pone al día el
    /// propio editor con cada cambio.
    let collageEditor = CollageWorkspace()
    var collageState: CollageDocument?
    /// Segundos que se mantiene cada collage (por su id), si no es el general.
    var collageHolds: [String: Double] = [:]
    var selectedTemplates: Set<String> = [] { didSet { if selectedTemplates != oldValue { scheduleSave() } } }
    /// Reparto, reordenar y filtros de la hoja de Componer; se guardan en el preset de la carpeta.
    var composeSheet = ComposeSheetState() { didSet { if composeSheet != oldValue { scheduleSave() } } }
    /// Filtros de la hoja de Añadir (no se guardan).
    var addFilters = TemplateFilterState()
    var composeProgress: ComposeProgress?
    private var composeTask: Task<Void, Never>?
    var reveal = 1.5
    var hold = 3.0
    var csBackground: CanvasColor = .white
    var csGap = 10.0
    var csRadius = 0.0
    var csShadow = 50.0
    /// «Mantener las proporciones de las fotos» en los collages del vídeo (activa por defecto).
    var csKeepPrintRatios = true
    // Pantalla
    var selection: TimelineSelection = .none
    var pixelsPerSecond = 40.0
    var showPhotoPanel = false
    var isAssigning = false
    var previewURL: URL?
    private var pendingPreviewURL: URL?
    private var saveTask: Task<Void, Never>?
    private var suppressSave = false
    /// El fichero del slideshow (`Slideshows/<nombre>/<nombre>.caobaslideshow`) y su vídeo.
    /// Sin fichero no se guarda nada (lo pone `SlideshowWorkspace` al abrirlo).
    var fileURL: URL?
    var videoURL: URL?
    let detector = FocusDetector()

    // Lista de fotos (ver `SlideshowDocument+List.swift`).
    /// Lo que se guarda de la lista: fotos, si sigue a la carpeta, de dónde salen y su orden.
    var photoListState = SlideshowPhotoList()
    /// La lista tal como se ve (y, en Fotos, el orden del vídeo).
    var photoList: [String] = []
    /// Las fotos de la lista que se encuentran, en su orden: lo que entra en el vídeo.
    var files: [URL] = []
    /// Fotos de la lista cuyo fichero no se encuentra.
    var missingPhotos: Set<String> = []
    /// Formato y fecha de las fotos de otras carpetas ya leídas (por su ruta guardada).
    @ObservationIgnored var otherFiles: [String: ScannedFile] = [:]
    /// Sube cada vez que se elige un frame desde fuera de la lista: la lista va hasta su foto.
    var cellTapCount = 0
    var listFocused = false
    var lastError: String?
    /// «Recomponer» (fecha + variedad) en marcha: se puede cancelar.
    @ObservationIgnored var recomposeTask: Task<Void, Never>?
    /// Al abrirlo se ha convertido algo de antes (la secuencia de collages): se guarda enseguida.
    @ObservationIgnored private var convertedOnLoad = false

    // Deshacer (ver «Deshacer y rehacer»).
    /// El de la ventana (lo pone la vista).
    @ObservationIgnored weak var undoManager: UndoManager? {
        didSet { undoManager?.levelsOfUndo = 50 }
    }
    /// Cambia con cada paso que se apunta, se deshace o se rehace: los botones ↶ ↷ lo miran.
    private(set) var undoToken = 0
    /// Cómo estaba el slideshow tras el último cambio apuntado.
    @ObservationIgnored private var undoBase: SlideshowPreset?
    @ObservationIgnored private var lastUndoDate: Date?

    init(app: AppState) {
        self.app = app
    }

    // MARK: - Derivados

    func duration(of url: URL) -> Double {
        photoDurations[url.lastPathComponent] ?? durationPerPhoto
    }

    /// De dónde sale el tiempo de una foto o un collage, para marcarlo en el timeline.
    enum DurationSource { case general, manual, rhythm }

    /// `nil` para portada, créditos y textos: siempre llevan su propio tiempo, no hay nada que distinguir.
    func durationSource(of item: TimelineItem) -> DurationSource? {
        let own: Bool
        switch item.kind {
        case .photo(let url): own = photoDurations[url.lastPathComponent] != nil
        case .collage(let row): own = row.hold != nil
        case .cover, .credits, .text: return nil
        }
        // Con tiempo propio, la lista del ritmo dice si lo puso «Ajustar al ritmo» o el usuario.
        guard own else { return .general }
        return rhythmItems.contains(item.id) ? .rhythm : .manual
    }

    /// Cuántas fotos (o collages, según el modo) tienen tiempo manual y cuántas al ritmo.
    var ownDurationCounts: (manual: Int, rhythm: Int) {
        let ids: [String] = mode == .photos
            ? files.map(\.lastPathComponent).filter { photoDurations[$0] != nil }
            : rows.filter { $0.hold != nil }.map(\.id.uuidString)
        let rhythm = ids.filter { rhythmItems.contains($0) }.count
        return (ids.count - rhythm, rhythm)
    }

    /// Duración de una foto desde su inspector: es un cambio a mano (o, con `nil`, vuelve a la general),
    /// así que deja de contar como ajustada al ritmo.
    func setPhotoDuration(_ seconds: Double?, for name: String) {
        rhythmItems.remove(name)
        photoDurations[name] = seconds
    }

    /// Los collages del vídeo (los que tienen alguna foto), con su tiempo propio.
    var rows: [CollageRow] {
        guard mode == .collage, collageState != nil else { return [] }
        return collageEditor.rows
            .filter { $0.emptyCells.count < $0.template.photos }
            .map { row in
                var row = row
                row.hold = collageHolds[row.id.uuidString]
                return row
            }
    }

    /// Un collage tal como lo edita «Frame», aunque aún no tenga fotos (recién añadido): esos no
    /// salen en el vídeo ni en el timeline, pero se pueden llenar.
    func editorRow(_ id: UUID) -> CollageRow? {
        guard mode == .collage, var row = collageEditor.rows.first(where: { $0.id == id }) else { return nil }
        row.hold = collageHolds[row.id.uuidString]
        return row
    }

    /// Ids de los collages, en orden.
    private var collageIDs: [UUID] { collageState?.collages.map(\.id) ?? [] }

    /// «Mantener las proporciones»: la separación en partes del lado mayor, o `nil` si está apagada.
    var fitGap: Double? { csKeepPrintRatios ? CollagePrintFit.relativeGap(collageOptions.collage) : nil }

    var collageOptions: CollageSlideshow.Options {
        let longest = max(format.size.width, format.size.height)
        return CollageSlideshow.Options(reveal: reveal, hold: hold,
                                        collage: CollageOptions(longestSide: longest, gap: csGap, background: csBackground, cornerRadius: csRadius, shadowIntensity: csShadow, quality: 95))
    }

    /// Las mismas opciones dibujando los collages al tamaño de la vista previa.
    private var collageOptionsForPreview: CollageSlideshow.Options {
        var options = collageOptions
        options.collage = options.collage.scaled(toLongestSide: SlideshowSpec.previewLongestSide)
        return options
    }

    /// Elementos del timeline en orden, sin tiempos todavía.
    private var orderedKinds: [(id: String, kind: TimelineItem.Kind, duration: Double)] {
        var base: [(String, TimelineItem.Kind, Double)] = []
        if let coverURL { base.append(("cover", .cover(coverURL), coverDuration)) }
        switch mode {
        case .photos:
            for url in files { base.append((url.lastPathComponent, .photo(url), duration(of: url))) }
        case .collage:
            for row in rows {
                base.append((row.id.uuidString, .collage(row), CollageSlideshow.duration(of: row, options: collageOptions)))
            }
        }
        if let creditsURL { base.append(("credits", .credits(creditsURL), creditsDuration)) }
        // Las tarjetas de texto se intercalan ante el elemento al que están ancladas;
        // las que estén ante un elemento que ya no existe van al final.
        let knownIds = Set(base.map(\.0))
        func cards(at anchor: String) -> [(String, TimelineItem.Kind, Double)] {
            textCards.filter { $0.anchor == anchor }.map { ($0.id.uuidString, .text($0), $0.background == nil ? 0 : $0.duration) }
        }
        var result = cards(at: TextCard.startAnchor)
        for element in base {
            result.append(contentsOf: cards(at: element.0))
            result.append(element)
        }
        result.append(contentsOf: textCards.filter { $0.anchor != TextCard.startAnchor && !knownIds.contains($0.anchor) }
            .map { ($0.id.uuidString, .text($0), $0.background == nil ? 0 : $0.duration) })
        return result
    }

    // MARK: - Tarjetas de texto

    func textCard(_ id: UUID) -> TextCard? { textCards.first { $0.id == id } }

    func updateTextCard(_ card: TextCard) {
        guard let i = textCards.firstIndex(where: { $0.id == card.id }) else { return }
        textCards[i] = card
    }

    /// Nueva tarjeta antes o después del elemento seleccionado (si lo hay) o al final; queda seleccionada.
    @discardableResult
    func addTextCard(after: Bool = false) -> UUID {
        var card = TextCard(text: L("Título"), anchor: TextCard.endAnchor)
        let list = items
        if let index = list.firstIndex(where: { $0.selection == selection }) {
            let item = list[index]
            if after {
                // Ante el siguiente elemento que no sea tarjeta; si no hay, al final.
                card.anchor = list[(index + 1)...].first { !$0.isText }?.id ?? TextCard.endAnchor
            } else if case .text(let selected) = item.kind {
                card.anchor = selected.anchor   // en el mismo sitio que la tarjeta seleccionada
            } else {
                card.anchor = item.id
            }
        }
        if after, case .text(let selected) = list.first(where: { $0.selection == selection })?.kind {
            // Tras otra tarjeta: mismo ancla, justo detrás de ella.
            card.anchor = selected.anchor
            textCards.append(card)
            moveTextCard(card.id, afterCard: selected.id)
        } else {
            textCards.append(card)
        }
        // Cada tarjeta lleva su estilo: la nueva copia el de la tarjeta de texto vecina.
        if let i = textCards.firstIndex(where: { $0.id == card.id }) { textCards[i].style = inheritedStyle(for: card.id) }
        selection = .text(card.id)
        return card.id
    }

    /// Estilo de la tarjeta de texto anterior en el timeline, si no de la siguiente, y si no hay
    /// ninguna, el de la app.
    private func inheritedStyle(for id: UUID) -> TextStyle {
        let texts = items.compactMap { item -> TextCard? in if case .text(let c) = item.kind { return c } else { return nil } }
        guard let index = texts.firstIndex(where: { $0.id == id }) else { return .title }
        let previous = texts[..<index].last { $0.style != nil }
        let next = texts[(index + 1)...].first { $0.style != nil }
        return previous?.style ?? next?.style ?? .title
    }

    /// Copia el estilo de una tarjeta (letra, colocación y animaciones) a todas las demás.
    func applyStyleToAllCards(from id: UUID) {
        guard let style = textCard(id)?.style else { return }
        for i in textCards.indices { textCards[i].style = style }
    }

    /// Coloca la tarjeta justo después de otra tarjeta (mismo ancla, detrás de ella).
    func moveTextCard(_ id: UUID, afterCard targetId: UUID) {
        guard id != targetId, let from = textCards.firstIndex(where: { $0.id == id }), let target = textCards.first(where: { $0.id == targetId }) else { return }
        var card = textCards.remove(at: from)
        card.anchor = target.anchor
        let to = (textCards.firstIndex(where: { $0.id == targetId }) ?? textCards.count - 1) + 1
        textCards.insert(card, at: min(to, textCards.count))
    }

    func removeTextCard(_ id: UUID) {
        textCards.removeAll { $0.id == id }
        if selection == .text(id) { selection = .none }
    }

    /// Coloca la tarjeta ante un elemento del timeline (foto, collage, portada o créditos).
    func moveTextCard(_ id: UUID, beforeElement elementId: String) {
        guard let i = textCards.firstIndex(where: { $0.id == id }) else { return }
        textCards[i].anchor = elementId
        textCards.append(textCards.remove(at: i))   // la última ante ese elemento
    }

    /// Coloca la tarjeta justo antes de otra tarjeta (mismo ancla, delante de ella).
    func moveTextCard(_ id: UUID, beforeCard targetId: UUID) {
        guard id != targetId, let from = textCards.firstIndex(where: { $0.id == id }), let target = textCards.first(where: { $0.id == targetId }) else { return }
        var card = textCards.remove(at: from)
        card.anchor = target.anchor
        let to = textCards.firstIndex(where: { $0.id == targetId }) ?? textCards.count
        textCards.insert(card, at: to)
    }

    // MARK: - Texto

    /// Pie de un elemento: propio, del patrón, o ninguno.
    func caption(for id: String, index: Int, total: Int, info: RenameSourceInfo?, name: String? = nil) -> String? {
        if let own = itemCaptions[id] { return own.isEmpty ? nil : own }
        let pattern = captionPattern.trimmingCharacters(in: .whitespaces)
        guard !pattern.isEmpty else { return nil }
        var text = pattern.replacingOccurrences(of: "{total}", with: String(total))
        if let info {
            let date = info.date.map { Self.captionDateFormatter.string(from: $0) } ?? ""
            text = text.replacingOccurrences(of: "{fecha}", with: date)
            text = Renamer.expand(pattern: text, info: info, sequence: String(index))
        } else {
            // Collages: no hay fichero; {nombre} es la plantilla y el resto se queda vacío.
            text = text.replacingOccurrences(of: "{fecha}", with: "").replacingOccurrences(of: "{n}", with: String(index))
            text = text.replacingOccurrences(of: "{nombre}", with: name ?? "").replacingOccurrences(of: "{camara}", with: "").replacingOccurrences(of: "{objetivo}", with: "")
        }
        // Sin separadores colgando por variables vacías ("1 de 10 ·").
        var clean = text.trimmingCharacters(in: .whitespaces)
        while let last = clean.last, "·-–—|,;:/".contains(last) { clean = String(clean.dropLast()).trimmingCharacters(in: .whitespaces) }
        while let first = clean.first, "·-–—|,;:/".contains(first) { clean = String(clean.dropFirst()).trimmingCharacters(in: .whitespaces) }
        return clean.isEmpty ? nil : clean
    }

    private static let captionDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd/MM/yyyy"
        return f
    }()

    /// Fondo liso de una tarjeta de título o cierre como imagen temporal; el texto
    /// va aparte, como texto superpuesto, para poder animarlo.
    private func renderCardBackground(_ background: CanvasBackground) throws -> URL {
        let image = try TextRenderer.card(lines: [], style: .title, background: background.fill, canvas: format.size)
        let url = try TempFiles.makeFileURL(extension: "jpg")
        try ImageWriter.write(image, to: url, encoding: ImageEncoding(format: .jpeg, quality: 95))
        return url
    }

    /// «Aleatorio» se convierte en una animación concreta al generar.
    private func resolved(_ style: TextStyle, generator: inout some RandomNumberGenerator) -> TextStyle {
        var copy = style
        if copy.animation == .random { copy.animation = TextAnimation.randomPool.randomElement(using: &generator) ?? .fade }
        if copy.exitAnimation == .random { copy.exitAnimation = TextAnimation.randomPool.randomElement(using: &generator) ?? .fade }
        return copy
    }

    /// Tarjeta de título o cierre: fondo liso y el texto entrando cuando la tarjeta ya está en pantalla
    /// (tras su transición de entrada) y saliendo antes de que la tarjeta se vaya.
    private func textCardPhoto(lines: [String], duration: Double, id: String, background: CanvasBackground, style: TextStyle, delayed: Bool, generator: inout some RandomNumberGenerator) throws -> SlideshowPhoto {
        let entry = entryDuration(for: id)
        let delay = (delayed && entry < duration) ? entry : 0
        // Sin salida, el texto debe seguir mientras la tarjeta se funde con lo siguiente: se alarga más que cualquier transición.
        let extra = style.resolvedExit == .none ? Self.carryOverExtra : 0
        var photo = SlideshowPhoto(url: try renderCardBackground(background), duration: duration,
                                   transition: resolvedTransition(for: id, generator: &generator), transitionDuration: entry,
                                   overlay: TextOverlay(lines: lines, style: style, duration: duration - delay + extra, delay: delay))
        // El fondo es un fichero temporal: en el progreso se enseña el texto de la tarjeta.
        photo.label = lines.first.map { L("Texto · \($0)") } ?? L("Texto")
        return photo
    }

    /// Margen con el que se alarga un texto sin salida para que siga durante la transición al elemento siguiente.
    private static let carryOverExtra = 5.0

    /// Mismo estilo sin animación de entrada (el texto ya estaba) o sin salida (sigue en el siguiente elemento).
    private func style(_ base: TextStyle, entry: Bool, exit: Bool) -> TextStyle {
        var copy = base
        if !entry { copy.animation = .none }
        if !exit { copy.exitAnimation = .none }
        return copy
    }

    /// Pone un texto superpuesto sobre un grupo de fotos consecutivas (los pasos de un collage), encadenando el desfase.
    private func spread(_ overlay: TextOverlay, over photos: inout [SlideshowPhoto], range: Range<Int>) {
        var offset = 0.0
        for i in range {
            var copy = overlay
            copy.offset = offset
            photos[i].overlay = copy
            offset += photos[i].duration
        }
    }


    /// Transición de entrada de un elemento (propia o por defecto).
    func transitionChoice(for id: String) -> TransitionChoice { itemTransitions[id] ?? transitionChoice }

    /// Duración de entrada efectiva de un elemento (0 si es un corte).
    func entryDuration(for id: String) -> Double {
        guard transitionChoice(for: id).hasDuration else { return 0 }
        return itemTransitionDurations[id] ?? transitionDuration
    }

    /// Resuelve «Aleatorio» a una transición concreta.
    func resolvedTransition(for id: String, generator: inout some RandomNumberGenerator) -> TransitionKind {
        switch transitionChoice(for: id) {
        case .kind(let k): return k
        case .random: return TransitionKind.randomPool.randomElement(using: &generator) ?? .crossfade
        }
    }

    var timeline: SlideshowTimeline {
        let kinds = orderedKinds
        return SlideshowTimeline(durations: kinds.map(\.duration), transitions: kinds.map { entryDuration(for: $0.id) })
    }

    var items: [TimelineItem] {
        let tl = timeline
        return orderedKinds.enumerated().map { index, entry in
            TimelineItem(id: entry.id, kind: entry.kind, start: tl.startTime(ofPhoto: index), duration: entry.duration)
        }
    }

    var totalDuration: Double { timeline.totalDuration }

    /// Segmentos de audio tal como los calculará el motor (para dibujar los carriles, con sus
    /// rampas de volumen, y para escuchar un cruce).
    var audioSegments: [AudioSegment] {
        let durations = tracks.map(timelineDuration(of:))
        return AudioPlan.build(tracks: tracks, durations: durations, gains: nil, timeline: timeline, fadeOutAtEnd: fadeOut, loopPlaylist: loopPlaylist,
                               crossfade: crossfade, fadeOutDuration: fadeOutDuration)
    }

    /// Duración del fichero de una pista para dibujarla. Si no se encuentra (o aún no se ha leído),
    /// hasta su Hasta o, sin Hasta, lo que dure el vídeo desde su Desde.
    func timelineDuration(of track: AudioTrack) -> Double {
        trackDurations[track.id] ?? track.trimEnd ?? (track.trimStart + totalDuration)
    }

    // MARK: Ficheros que no se encuentran

    /// Un fichero de fuera de la carpeta que el proyecto recuerda y ya no está en su sitio.
    static func isMissing(_ url: URL) -> Bool { !FileManager.default.fileExists(atPath: url.path) }

    /// El fichero si está en su sitio; `nil` si no está puesto o no se encuentra.
    private func available(_ url: URL?) -> URL? { url.flatMap { Self.isMissing($0) ? nil : $0 } }

    /// Ficheros que no se encuentran (pistas, portada, créditos, marca de agua), sin repetir.
    var missingFiles: [URL] {
        var seen: Set<String> = []
        let all = tracks.map(\.url) + [coverURL, creditsURL, watermarkURL].compactMap { $0 }
        return all.filter { Self.isMissing($0) && seen.insert($0.path).inserted }
    }

    /// Pone `newURL` donde estaba `oldURL` (sin tocar el resto de ajustes) y busca en la misma
    /// carpeta los demás ficheros que falten con el mismo nombre. Devuelve cuántos más ha encontrado.
    @discardableResult
    func relocate(_ oldURL: URL, to newURL: URL) -> Int {
        replace(oldURL, with: newURL)
        let folder = newURL.deletingLastPathComponent()
        var found = 0
        for missing in missingFiles {
            let candidate = folder.appendingPathComponent(missing.lastPathComponent)
            if !Self.isMissing(candidate) { replace(missing, with: candidate); found += 1 }
        }
        return found
    }

    /// Cambia una ruta en todas sus referencias y lee la duración de las pistas afectadas.
    private func replace(_ oldURL: URL, with newURL: URL) {
        for i in tracks.indices where tracks[i].url.path == oldURL.path {
            tracks[i].url = newURL
            let id = tracks[i].id
            Task { if let d = try? await AudioPlan.duration(of: newURL) { trackDurations[id] = d } }
        }
        if coverURL?.path == oldURL.path { coverURL = newURL }
        if creditsURL?.path == oldURL.path { creditsURL = newURL }
        if watermarkURL?.path == oldURL.path { watermarkURL = newURL }
    }

    /// Inicio efectivo de una pista (resolviendo "tras la anterior").
    func effectiveStart(of track: AudioTrack) -> Double {
        audioSegments.first { $0.trackID == track.id }?.start ?? 0
    }

    /// Puntos a los que se imanta un bloque de música al arrastrarlo.
    var snapPoints: [Double] {
        var points: [Double] = [0, totalDuration]
        points.append(contentsOf: items.map(\.start))
        for track in tracks {
            let start = effectiveStart(of: track)
            let duration = track.effectiveDuration(assetDuration: timelineDuration(of: track))
            points.append(start + duration)
        }
        return points
    }

    var canGenerate: Bool {
        guard videoURL != nil else { return false }
        switch mode {
        case .photos: return !files.isEmpty
        case .collage: return !rows.isEmpty
        }
    }

    var canPreview: Bool {
        switch mode {
        case .photos: return !files.isEmpty
        case .collage: return !rows.isEmpty
        }
    }

    // MARK: - Edición

    func setDuration(_ seconds: Double, for item: TimelineItem) {
        // Un cambio a mano convierte la duración en propia: el ritmo ya no la pisa.
        rhythmItems.remove(item.id)
        let value = max(0.5, min(60, (seconds * 2).rounded() / 2))
        // Las fotos admiten tiempos muy cortos (desde 0,1 s, en décimas); lo demás sigue de medio en medio segundo.
        let photoValue = max(0.1, min(60, (seconds * 10).rounded() / 10))
        switch item.kind {
        case .cover: coverDuration = value
        case .credits: creditsDuration = value
        case .text(let card):
            if var updated = textCard(card.id) { updated.duration = value; updateTextCard(updated) }
        case .photo(let url): photoDurations[url.lastPathComponent] = photoValue
        case .collage(let row):
            // La duración total de un collage se ajusta a través de su "mantener":
            // lo que no es aparición de fotos ni lienzo vacío.
            let fixed = CollageSlideshow.emptyFrameSeconds + reveal * Double(row.template.photos)
            setHold(max(0, value - fixed), for: row.id)
        }
    }

    func setHold(_ seconds: Double?, for id: UUID) {
        // Tocar el Mantener a mano (o quitarlo) hace que el ritmo ya no lo cuente como suyo.
        rhythmItems.remove(id.uuidString)
        collageHolds[id.uuidString] = seconds.map { max(0, min(60, ($0 * 2).rounded() / 2)) }
    }

    /// Antes, los collages estrenaban identificador cada vez que se abría la carpeta y en el
    /// fichero se apuntaban por su posición («collage:3»). Ahora su id se guarda con ellos y va tal cual.
    private static let savedCollagePrefix = "collage:"

    private var savedRhythmItems: [String] { rhythmItems.sorted() }

    /// Al cargar: «collage:3» (ficheros de antes) vuelve a ser el id del cuarto collage. Lo que
    /// apunte a un collage que ya no existe se descarta.
    private func restoredRhythmItems(_ saved: Set<String>) -> Set<String> {
        let ids = collageIDs
        let known = Set(ids.map(\.uuidString))
        return Set(saved.compactMap { id in
            if id.hasPrefix(Self.savedCollagePrefix) {
                guard let i = Int(id.dropFirst(Self.savedCollagePrefix.count)), ids.indices.contains(i) else { return nil }
                return ids[i].uuidString
            }
            return UUID(uuidString: id) == nil || known.contains(id) ? id : nil
        })
    }

    func equalizeDurations() {
        photoDurations = [:]
        collageHolds = [:]
        rhythmItems = []
    }

    // MARK: - Ritmo

    /// Golpes en el tiempo del vídeo según lo que suena en cada momento (para la regla y el ajuste).
    var videoBeats: [VideoBeat] {
        guard !beatTracks.isEmpty else { return [] }
        return RhythmPlanner.videoBeats(segments: audioSegments, tracks: beatTracks)
    }

    /// Analiza las pistas que falten y ajusta las duraciones para que cada
    /// cambio caiga en un golpe. Respeta las duraciones propias del usuario.
    func adjustToRhythm() async {
        guard !tracks.isEmpty else { rhythmMessage = L("Añade una pista de música para ajustar al ritmo."); return }
        isAnalyzingRhythm = true
        rhythmMessage = nil
        defer { isAnalyzingRhythm = false }
        await analyzePendingBeats()
        guard tracks.contains(where: { beatTracks[$0.url.path]?.isReliable == true }) else {
            rhythmMessage = L("No se ha encontrado un ritmo claro en la música.")
            return
        }
        // Dos pasadas: las pistas que empiezan en una foto se mueven con las duraciones nuevas.
        applyRhythm()
        applyRhythm()
    }

    /// Analiza el ritmo de las pistas que aún no lo tienen (se guarda por ruta).
    private func analyzePendingBeats() async {
        let pending = Array(Set(tracks.filter { !Self.isMissing($0.url) }.map(\.url.path))).filter { beatTracks[$0] == nil }
        guard !pending.isEmpty else { return }
        await withTaskGroup(of: (String, BeatTrack?).self) { group in
            for path in pending {
                group.addTask { (path, try? await BeatDetector.analyze(url: URL(fileURLWithPath: path))) }
            }
            for await (path, track) in group { if let track { beatTracks[path] = track } }
        }
    }

    /// «Cuadrar cruces»: en cada cambio de pista, el cruce empieza en un golpe de la que sale
    /// y la que entra arranca en uno de sus golpes, para que sus golpes caigan juntos. Mueve el
    /// inicio (que pasa a fijo) y el Desde de la que entra, como mucho medio golpe cada uno.
    /// Va en el orden en que suenan y recalcula tras cada ajuste, porque mover una pista cambia
    /// lo que viene detrás. Las repeticiones de la lista no se tocan: se colocan solas.
    func alignCrossfades() async {
        guard tracks.count > 1 else { crossfadeMessage = L("Hace falta más de una pista para cuadrar cruces."); return }
        isAnalyzingRhythm = true
        crossfadeMessage = nil
        defer { isAnalyzingRhythm = false }
        await analyzePendingBeats()

        var done: Set<UUID> = []
        var aligned = 0
        var problems: [String] = []
        while let pair = nextCrossfade(skipping: done) {
            let (outgoing, incoming, index) = pair
            done.insert(tracks[index].id)
            let name = { (url: URL) in url.deletingPathExtension().lastPathComponent }
            let label = "«\(name(outgoing.url))» → «\(name(incoming.url))»"
            guard !Self.isMissing(outgoing.url), !Self.isMissing(incoming.url) else {
                problems.append(L("\(label): falta el fichero")); continue
            }
            let track = tracks[index]
            let outAsset = trackDurations[outgoing.trackID ?? UUID()] ?? 0
            let inAsset = trackDurations[track.id] ?? 0
            let crossfade = CrossfadeAligner.Crossfade(
                outgoing: outgoing, outgoingUsable: min(outAsset, outgoing.trimEnd ?? outAsset) - outgoing.trimStart,
                outgoingBeats: beatTracks[outgoing.url.path],
                incomingStart: incoming.start, incomingTrimStart: track.trimStart, incomingTrimEnd: min(inAsset, track.trimEnd ?? inAsset),
                incomingFade: incoming.fadeInSeconds, incomingBeats: beatTracks[track.url.path])
            switch CrossfadeAligner.align(crossfade) {
            case .aligned(let start, let trimStart):
                tracks[index].startMode = .atTime(start)
                tracks[index].trimStart = trimStart
                aligned += 1
            case .noRhythm: problems.append(L("\(label): sin ritmo claro"))
            case .tempoMismatch(let a, let b): problems.append(L("\(label): tempos muy distintos (\(Int(a.rounded())) y \(Int(b.rounded())) ppm)"))
            case .cut: problems.append(L("\(label): es un corte seco"))
            case .tooShort: problems.append(L("\(label): no queda canción antes del Hasta"))
            }
        }
        var message = aligned == 1 ? L("1 cruce cuadrado con el ritmo.") : L("\(aligned) cruces cuadrados con el ritmo.")
        if !problems.isEmpty { message += " " + L("Sin cuadrar: ") + problems.joined(separator: "; ") + "." }
        crossfadeMessage = message
    }

    /// Siguiente cambio de pista por cuadrar, en el orden en que suenan: el tramo que sale,
    /// el que entra y el índice de la pista que entra. Solo la primera vez que suena cada pista.
    private func nextCrossfade(skipping done: Set<UUID>) -> (AudioSegment, AudioSegment, Int)? {
        let segments = audioSegments
        for n in segments.indices.dropFirst() {
            guard let id = segments[n].trackID, !done.contains(id),
                  segments.firstIndex(where: { $0.trackID == id }) == n,
                  let index = tracks.firstIndex(where: { $0.id == id }) else { continue }
            return (segments[n - 1], segments[n], index)
        }
        return nil
    }

    private func applyRhythm() {
        let beats = videoBeats
        let entries = orderedKinds
        let items: [RhythmItem] = entries.map { entry in
            switch entry.kind {
            case .cover, .credits, .text:
                return RhythmItem(fixedDuration: entry.duration)
            case .photo(let url):
                let own = photoDurations[url.lastPathComponent] != nil && !rhythmItems.contains(entry.id)
                // Desde 0,1 s: así «1 golpe por foto» cambia de verdad en cada golpe.
                return RhythmItem(fixedDuration: own ? entry.duration : nil, minimum: 0.1, maximum: 15)
            case .collage(let row):
                let own = row.hold != nil && !rhythmItems.contains(entry.id)
                // Un collage no puede durar menos que su aparición de fotos, y su referencia es lo que
                // duraría sin ritmo (según sus fotos): uno de 1 foto queda corto y uno de 5, largo.
                let fixed = CollageSlideshow.emptyFrameSeconds + reveal * Double(row.template.photos)
                return RhythmItem(fixedDuration: own ? entry.duration : nil, minimum: max(1, fixed), maximum: max(15, fixed + 15),
                                  target: fixed + hold, photos: row.template.photos)
            }
        }
        let target = mode == .collage ? CollageSlideshow.emptyFrameSeconds + reveal * 3 + hold : durationPerPhoto
        let durations = RhythmPlanner.plan(beats: beats, items: items, target: target, beatsPerCut: beatsPerCut,
                                           entryTransitions: entries.map { entryDuration(for: $0.id) })
        for (entry, duration) in zip(entries, durations) where items[entries.firstIndex { $0.id == entry.id }!].fixedDuration == nil {
            switch entry.kind {
            case .photo(let url):
                photoDurations[url.lastPathComponent] = (duration * 100).rounded() / 100
            case .collage(let row):
                let fixed = CollageSlideshow.emptyFrameSeconds + reveal * Double(row.template.photos)
                collageHolds[row.id.uuidString] = max(0, ((duration - fixed) * 100).rounded() / 100)
            case .cover, .credits, .text:
                break
            }
            rhythmItems.insert(entry.id)
        }
        scheduleSave()
    }

    /// Saca una foto del vídeo (la × del timeline): sigue en la lista, con fondo rojo.
    func removePhoto(_ url: URL) {
        if let photo = photoRef(for: url.lastPathComponent) { setInVideo(photo, false) }
    }

    /// Mueve una foto delante de otra (arrastrando en el timeline): la lista pasa a orden manual.
    func movePhoto(named moved: String, before target: String) {
        guard let from = photoRef(for: moved), let to = photoRef(for: target) else { return }
        var order = photoList
        guard let i = order.firstIndex(of: from) else { return }
        order.remove(at: i)
        let j = order.firstIndex(of: to) ?? order.count
        order.insert(from, at: i <= j ? j + 1 : j)
        setManualOrder(order)
    }

    func choice(for url: URL) -> EffectChoice { kbChoices[url.lastPathComponent] ?? .none }

    func setChoice(_ choice: EffectChoice, for url: URL) { kbChoices[url.lastPathComponent] = choice }

    func assignAll(_ choice: EffectChoice) {
        for url in files { kbChoices[url.lastPathComponent] = choice }
    }

    /// Efecto según la proporción de cada foto y foco detectado con Vision.
    func assignAuto(_ focusMode: FocusMode) {
        isAssigning = true
        let snapshot = files
        let videoAspect = format.aspectRatio
        Task {
            var generator = SystemRandomNumberGenerator()
            for url in snapshot {
                let name = url.lastPathComponent
                let aspect = ImageIOHelpers.displaySize(of: url)?.aspectRatio ?? 1
                let focus = await detector.focus(for: url, mode: focusMode).point
                kbChoices[name] = .effect(KenBurns.suggestedEffect(imageAspect: aspect, videoAspect: videoAspect, generator: &generator))
                var points = kbPoints[name] ?? KenBurnsPoints()
                points.startFocus = focus
                points.endFocus = focus
                kbPoints[name] = points
            }
            isAssigning = false
        }
    }

    // MARK: Música

    func addTracks(_ urls: [URL]) {
        for url in urls {
            let track = AudioTrack(url: url)
            tracks.append(track)
            Task { if let d = try? await AudioPlan.duration(of: url) { trackDurations[track.id] = d } }
        }
    }

    func removeTrack(_ id: UUID) {
        tracks.removeAll { $0.id == id }
        if case .track(let selected) = selection, selected == id { selection = .none }
    }

    /// Pone otro fichero en una pista sin tocar el resto: inicio en el vídeo, recorte y orden.
    /// Si la canción nueva es más corta que el recorte, ajusta lo que no quepa y deja
    /// el aviso en `trackFileNotice` para que la vista lo enseñe.
    func replaceTrackFile(_ id: UUID, with url: URL) async {
        guard let duration = try? await AudioPlan.duration(of: url) else {
            trackFileNotice = String(localized: "No se ha podido leer «\(url.lastPathComponent)»: la pista sigue con su fichero.")
            return
        }
        // Mientras se leía la duración la pista pudo quitarse.
        guard let i = tracks.firstIndex(where: { $0.id == id }) else { return }
        tracks[i].url = url
        trackDurations[id] = duration

        var adjusted: [String] = []
        // «Hasta» más allá del final: pasa a «hasta el final» del fichero nuevo.
        if let end = tracks[i].trimEnd, end > duration {
            tracks[i].trimEnd = nil
            adjusted.append(String(localized: "«Hasta» pasa al final del fichero (\(TimecodeField.format(duration)))"))
        }
        // «Desde» tan tarde que no quedaría ni un segundo: se adelanta lo justo.
        let latestStart = max(0, duration - 1)
        if tracks[i].trimStart > latestStart {
            tracks[i].trimStart = latestStart
            adjusted.append(String(localized: "«Desde» se adelanta a \(TimecodeField.format(latestStart))"))
        }
        if !adjusted.isEmpty {
            trackFileNotice = String(localized: "La canción nueva dura \(TimecodeField.format(duration)) y no cabía el recorte: ") + adjusted.joined(separator: "; ") + "."
        }
    }

    /// Mueve una pista al sitio de otra (arrastrar en la lista de Música). Cada una conserva
    /// su forma de empezar: las fijas no se mueven y las de «tras la anterior» siguen el orden nuevo.
    func moveTrack(_ moved: UUID, onto target: UUID) {
        moveItem(&tracks, moved: moved, onto: target)
    }

    func setStart(_ seconds: Double, for id: UUID) {
        guard let i = tracks.firstIndex(where: { $0.id == id }) else { return }
        tracks[i].startMode = .atTime(max(0, min(totalDuration, seconds)))
    }

    /// Arrastre del borde izquierdo: cambia el punto de entrada de la canción y
    /// mueve el inicio para que el borde derecho se quede donde estaba.
    func trimLeading(by delta: Double, for id: UUID) {
        guard let i = tracks.firstIndex(where: { $0.id == id }), let asset = trackDurations[id] else { return }
        let track = tracks[i]
        let maxStart = (track.trimEnd ?? asset) - 1
        let newTrim = max(0, min(maxStart, track.trimStart + delta))
        let applied = newTrim - track.trimStart
        let currentStart = effectiveStart(of: track)
        tracks[i].trimStart = newTrim
        tracks[i].startMode = .atTime(max(0, currentStart + applied))
    }

    func trimTrailing(by delta: Double, for id: UUID) {
        guard let i = tracks.firstIndex(where: { $0.id == id }), let asset = trackDurations[id] else { return }
        let track = tracks[i]
        let current = track.trimEnd ?? asset
        let newEnd = max(track.trimStart + 1, min(asset, current + delta))
        tracks[i].trimEnd = newEnd >= asset - 0.25 ? nil : newEnd
    }

    // MARK: Collages

    /// Plantillas para «Añadir»: las de la proporción del vídeo, también las superpuestas (las
    /// casillas pueden quedar vacías).
    var visibleTemplatesForAdd: [CollageTemplate] {
        CollageTemplates.filter(aspectLabel: format.label, includeOverlap: true)
    }

    /// Plantillas de partida si no se marca ninguna: las de rejilla de 1 a 4 fotos con la
    /// proporción del vídeo (o, si no hay, las de siempre).
    var defaultCollageTemplates: [CollageTemplate] {
        let own = CollageTemplates.filter(aspectLabel: format.label).filter { (1...4).contains($0.photos) }
        return own.isEmpty ? CollageWorkspace.defaultTemplates : own
    }

    /// «Componer»: el editor reparte en collages (al azar o según el contenido, con las plantillas
    /// marcadas) **todas** las fotos de la lista, como hacía siempre el Slideshow: también las que
    /// aún no están en ninguno. Los collages con candado y los libres no se tocan.
    func compose() {
        selection = .none
        collageEditor.updateCompose(composeSheet.settings(selectedTemplates: selectedTemplates))
        let used = collageEditor.usedPhotos
        collageEditor.recompose(from: 0, adding: collageEditor.photoList.filter { !used.contains($0) },
                                mode: composeSheet.mode, action: L("Componer"))
    }

    func cancelCompose() { collageEditor.cancelCompose() }

    /// Un collage vacío con esta plantilla, siempre al final del vídeo (se llena soltando fotos).
    func addTemplate(_ template: CollageTemplate) {
        // El editor añade detrás del elegido: se elige antes el último.
        collageEditor.selectedItem = max(0, collageIDs.count - 1)
        collageEditor.addCollage(template)
        let ids = collageIDs
        if ids.indices.contains(collageEditor.selectedItem) { selection = .collage(ids[collageEditor.selectedItem]) }
    }

    /// Quita un collage: sus fotos vuelven a la lista.
    func removeCollage(_ id: UUID) {
        if let index = collageIDs.firstIndex(of: id) { collageEditor.removeCollage(at: index) }
        if case .collage(let selected) = selection, selected == id { selection = .none }
    }

    func moveCollage(_ moved: UUID, before target: UUID) {
        collageEditor.moveCollage(moved, onto: target)
    }

    /// Mueve un collage delante o detrás de otro (soltándolo en el timeline).
    func moveCollage(_ moved: UUID, to target: UUID, after: Bool) {
        collageEditor.moveCollage(moved, to: target, after: after)
    }

    /// Prepara el editor de collages con estos collages (al abrir el slideshow o al deshacer).
    private func attachCollages(_ collages: CollageDocument) {
        collageState = collages
        if collageEditor.isEmbedded {
            collageEditor.replaceEmbedded(collages)
            return
        }
        collageEditor.embeddedDefaultTemplates = { [weak self] in self?.defaultCollageTemplates ?? CollageWorkspace.defaultTemplates }
        collageEditor.embeddedAspectLabel = { [weak self] in self?.format.label ?? VideoFormat.landscape16x9.label }
        let folder = fileURL?.deletingLastPathComponent()
        collageEditor.attachEmbedded(collages, window: app, root: folder?.deletingLastPathComponent().deletingLastPathComponent(),
                                     folder: folder) { [weak self] changed in
            guard let self else { return }
            self.collageState = changed
            self.refreshList()
        }
    }

    /// Lo del vídeo que el editor necesita para dibujar igual (fondo, separación, esquinas,
    /// sombra y «Mantener las proporciones»). La vista lo llama con cada cambio.
    func syncCollageSettings() {
        guard mode == .collage, var settings = collageEditor.document?.settings else { return }
        settings.gap = csGap
        settings.background = csBackground
        settings.cornerRadius = csRadius
        settings.shadow = csShadow > 0
        settings.keepPrintRatios = csKeepPrintRatios
        collageEditor.updateSettings(settings)
    }

    // MARK: Teclado

    func deleteSelection() {
        switch selection {
        case .none: break
        case .cover: coverURL = nil; selection = .none
        case .credits: creditsURL = nil; selection = .none
        case .text(let id): removeTextCard(id)
        case .photo(let name): if let url = files.first(where: { $0.lastPathComponent == name }) { removePhoto(url) }; selection = .none
        case .track(let id): removeTrack(id)
        case .collage(let id): removeCollage(id)
        }
    }

    func moveSelection(_ delta: Int) {
        let list = items
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.selection == selection } ?? (delta > 0 ? -1 : list.count)
        let next = min(list.count - 1, max(0, current + delta))
        selection = list[next].selection
    }

    // MARK: - Generación

    /// Fotos del vídeo (modo fotos) y, en paralelo, el id del elemento del timeline al que pertenece cada una.
    private func makePhotos() -> (photos: [SlideshowPhoto], owners: [String]) {
        var generator = SystemRandomNumberGenerator()
        let list = files
        // Datos de cada foto solo si el patrón de pie los necesita.
        let infos = captionPattern.isEmpty ? [] : Renamer.gatherInfo(files: list, pattern: captionPattern.replacingOccurrences(of: "{fecha}", with: "{YYYY}"), needsDates: captionPattern.contains("{fecha}"))
        var photos: [SlideshowPhoto] = list.enumerated().map { index, url in
            let name = url.lastPathComponent
            let effect: KenBurnsEffect?
            switch kbChoices[name] ?? .none {
            case .none: effect = nil
            case .random: effect = KenBurnsEffect.randomPool.randomElement(using: &generator)
            case .effect(let e): effect = e
            }
            return SlideshowPhoto(url: url, duration: duration(of: url), kenBurns: effect, points: kbPoints[name],
                                  transition: resolvedTransition(for: name, generator: &generator), transitionDuration: entryDuration(for: name),
                                  caption: caption(for: name, index: index + 1, total: list.count, info: infos.indices.contains(index) ? infos[index] : nil))
        }
        var owners = list.map(\.lastPathComponent)
        if let coverURL = available(coverURL) { photos.insert(coverPhoto(coverURL, duration: coverDuration, id: "cover", generator: &generator), at: 0); owners.insert("cover", at: 0) }
        if let creditsURL = available(creditsURL) { photos.append(coverPhoto(creditsURL, duration: creditsDuration, id: "credits", generator: &generator)); owners.append("credits") }
        return (photos, owners)
    }

    /// Tarjetas de texto sobre la lista ya montada (fotos o collages).
    /// `owners[i]` es el id del elemento del timeline al que pertenece `photos[i]` (los pasos
    /// de un collage comparten dueño). Devuelve la lista final con las tarjetas intercaladas.
    private func applyText(to photos: [SlideshowPhoto], owners: [String], generator: inout some RandomNumberGenerator) throws -> [SlideshowPhoto] {
        var photos = photos
        // Rango de fotos de cada elemento.
        var ranges: [String: Range<Int>] = [:]
        for (i, owner) in owners.enumerated() {
            if let r = ranges[owner] { ranges[owner] = r.lowerBound..<(i + 1) } else { ranges[owner] = i..<(i + 1) }
        }
        let kinds = orderedKinds
        func available(_ r: Range<Int>) -> Double { photos[r].reduce(0) { $0 + $1.duration } }

        var cardPhotos: [UUID: SlideshowPhoto] = [:]
        for (i, kind) in kinds.enumerated() {
            guard case .text(let card) = kind.kind, !card.lines.isEmpty else { continue }
            let style = resolved(card.style ?? .title, generator: &generator)
            let next = kinds[(i + 1)...].first { !$0.kind.isTextKind }.flatMap { ranges[$0.id] }
            let previous = kinds[..<i].last { !$0.kind.isTextKind }.flatMap { ranges[$0.id] }
            guard let background = card.background else {
                // Sin pantalla propia: el texto va sobre el elemento siguiente (o el anterior si es la última).
                guard let r = next ?? previous else { continue }
                let total = min(TextPhase.totalDuration(style: style, hold: card.duration), available(r))
                spread(TextOverlay(lines: card.lines, style: style, duration: total), over: &photos, range: r)
                continue
            }
            let carryNext = card.carryNext && next != nil
            let carryPrevious = card.carryPrevious && previous != nil
            cardPhotos[card.id] = try textCardPhoto(lines: card.lines, duration: card.duration, id: card.id.uuidString, background: background,
                                                    style: self.style(style, entry: !carryPrevious, exit: !carryNext), delayed: !carryPrevious, generator: &generator)
            if carryNext, let r = next {
                // El texto no sale de la tarjeta: sigue quieto mientras se funde con el siguiente y sale después sobre él.
                let continued = self.style(style, entry: false, exit: true)
                let total = min(TextPhase.totalDuration(style: continued, hold: card.carryNextSeconds), available(r))
                spread(TextOverlay(lines: card.lines, style: continued, duration: total), over: &photos, range: r)
            }
            if carryPrevious, let r = previous {
                // El texto aparece sobre el anterior y se queda mientras este se funde con la tarjeta.
                let starting = self.style(style, entry: true, exit: false)
                let wanted = (starting.animation != .none ? starting.animationDuration : 0) + card.carryPreviousSeconds
                let delay = max(0, available(r) - wanted)
                spread(TextOverlay(lines: card.lines, style: starting, duration: available(r) - delay + Self.carryOverExtra, delay: delay), over: &photos, range: r)
            }
        }

        // Lista final: cada elemento con sus fotos y cada tarjeta con pantalla en su sitio
        // (en la vista previa solo entran las tarjetas pegadas a algún elemento incluido).
        var result: [SlideshowPhoto] = []
        for (i, kind) in kinds.enumerated() {
            if case .text(let card) = kind.kind {
                let next = kinds[(i + 1)...].first { !$0.kind.isTextKind }.flatMap { ranges[$0.id] }
                let previous = kinds[..<i].last { !$0.kind.isTextKind }.flatMap { ranges[$0.id] }
                if let photo = cardPhotos[card.id], next != nil || previous != nil { result.append(photo) }
            } else if let r = ranges[kind.id] {
                result.append(contentsOf: photos[r])
            }
        }
        // Pies con animación aleatoria: una distinta por foto (o por collage: sus pasos comparten la del primero).
        if captionStyle.animation == .random {
            var current: TextAnimation?
            for i in result.indices where result[i].caption != nil && result[i].captionAnimation == nil {
                if result[i].captionEntry || current == nil { current = TextAnimation.randomPool.randomElement(using: &generator) }
                result[i].captionAnimation = current
            }
        }
        return result
    }

    /// Portada o créditos como foto del vídeo, con su transición resuelta.
    private func coverPhoto(_ url: URL, duration: Double, id: String, generator: inout some RandomNumberGenerator) -> SlideshowPhoto {
        SlideshowPhoto(url: url, duration: duration, transition: resolvedTransition(for: id, generator: &generator), transitionDuration: entryDuration(for: id))
    }

    private func makeSpec(output: URL, preview: Bool) -> SlideshowSpec {
        // Lo que no se encuentra no entra en el vídeo (se avisa antes de generar).
        var audio = AudioOptions(tracks: tracks.filter { !Self.isMissing($0.url) }, fadeOut: fadeOut, normalize: normalize, loopPlaylist: loopPlaylist,
                                 crossfade: crossfade, fadeOutDuration: fadeOutDuration)
        if preview { audio.normalize = false }
        var spec = SlideshowSpec(photos: [], format: format, transition: transitionChoice.hasDuration,
                                 watermark: available(watermarkURL).map { VideoWatermark(url: $0, position: wmPosition, sizePercent: wmSize, opacity: wmOpacity) },
                                 audio: audio, kenBurns: kbSettings, output: output, preview: preview)
        // Cada foto lleva ya su transición resuelta; esto cubre lo que no la tenga (p. ej. pasos de collage).
        if case .kind(let k) = transitionChoice { spec.defaultTransition = k }
        spec.defaultTransitionDuration = transitionDuration
        spec.captionStyle = captionStyle
        spec.metadata = VideoMetadata(author: Preferences.author, comment: L("Creado con CAOBA — https://caobafoto.com"))
        if spec.captionStyle.animation == .random { spec.captionStyle.animation = .fade }   // las fotos llevan la suya resuelta
        if spec.captionStyle.exitAnimation == .random { spec.captionStyle.exitAnimation = TextAnimation.randomPool.randomElement() ?? .fade }
        return spec
    }

    func preview() {
        guard let url = try? TempFiles.makeFileURL(extension: "mp4") else { return }
        pendingPreviewURL = url
        launch(output: url, preview: true)
    }

    /// El vídeo final pasa por la cola: si otra ventana está generando el suyo, espera su turno.
    /// Se guarda en la carpeta del slideshow (`<nombre>.mp4`), sin preguntar: el de la vez
    /// anterior va a la Papelera justo antes de empezar.
    func generate() {
        guard let output = videoURL else { return }
        app.app.videoQueue.submit(app) { [weak self] in
            if FileManager.default.fileExists(atPath: output.path) {
                try? FileManager.default.trashItem(at: output, resultingItemURL: nil)
            }
            self?.launch(output: output, preview: false)
        }
    }

    /// Solo para pruebas desde línea de comandos: vista previa a un fichero concreto.
    func generateForTest(to url: URL) {
        launch(output: url, preview: true)
    }

    private func launch(output: URL, preview: Bool) {
        let mode = mode
        let fixedRows = rows
        // La vista previa es el vídeo entero, pero pequeño: los pasos de cada collage se dibujan
        // ya al tamaño de la vista previa (separación y esquinas en proporción).
        let csOptions = preview ? collageOptionsForPreview : collageOptions
        let (photoList, photoOwners) = makePhotos()
        let coverURL = available(coverURL), creditsURL = available(creditsURL), coverDuration = coverDuration, creditsDuration = creditsDuration
        let baseSpec = makeSpec(output: output, preview: preview)
        // Transiciones de entrada de cada collage, portada y créditos, resueltas aquí (estado del documento).
        var generator = SystemRandomNumberGenerator()
        let collageEntries = fixedRows.map { (resolvedTransition(for: $0.id.uuidString, generator: &generator), entryDuration(for: $0.id.uuidString)) }
        let coverEntry = (resolvedTransition(for: "cover", generator: &generator), entryDuration(for: "cover"))
        let creditsEntry = (resolvedTransition(for: "credits", generator: &generator), entryDuration(for: "credits"))
        let collageLabels = fixedRows.enumerated().map { L("Collage \($0 + 1) · \($1.template.name)") }
        let collageCaptions = fixedRows.enumerated().map { caption(for: $1.id.uuidString, index: $0 + 1, total: fixedRows.count, info: nil, name: $1.template.name) }
        // Las tarjetas de texto se resuelven en el hilo principal cuando la lista está montada.
        let textApplier: @Sendable ([SlideshowPhoto], [String]) async throws -> [SlideshowPhoto] = { list, owners in
            try await MainActor.run {
                var generator = SystemRandomNumberGenerator()
                return try self.applyText(to: list, owners: owners, generator: &generator)
            }
        }
        app.jobRunner.run(openURL: preview ? nil : output, quietOnSuccess: preview) { progress in
            var photos = photoList
            var owners = photoOwners
            var frameDir: URL?
            if mode == .collage {
                let dir = try TempFiles.makeJobDirectory(prefix: "csshow")
                frameDir = dir
                photos = try await CollageSlideshow.makePhotos(rows: fixedRows, options: csOptions, directory: dir, progress: progress)
                owners = fixedRows.flatMap { row in Array(repeating: row.id.uuidString, count: row.template.photos + 1) }
                // El primer paso de cada collage entra con la transición del collage.
                var index = 0
                for (r, row) in fixedRows.enumerated() where photos.indices.contains(index) {
                    photos[index].transition = collageEntries[r].0
                    photos[index].transitionDuration = collageEntries[r].1
                    index += row.template.photos + 1
                }
                // Pie de cada collage en todos sus pasos: entra en el primero y sale en el último.
                // Cada paso es un fichero temporal: en el progreso sale «Collage n · plantilla».
                var step = 0
                for (r, row) in fixedRows.enumerated() {
                    let text = collageCaptions[r]
                    let label = collageLabels[r]
                    let steps = row.template.photos + 1
                    for k in 0..<steps where photos.indices.contains(step) {
                        photos[step].label = label
                        photos[step].caption = text
                        photos[step].captionEntry = k == 0
                        photos[step].captionExit = k == steps - 1
                        step += 1
                    }
                }
                if let coverURL { photos.insert(SlideshowPhoto(url: coverURL, duration: coverDuration, transition: coverEntry.0, transitionDuration: coverEntry.1), at: 0); owners.insert("cover", at: 0) }
                if let creditsURL { photos.append(SlideshowPhoto(url: creditsURL, duration: creditsDuration, transition: creditsEntry.0, transitionDuration: creditsEntry.1)); owners.append("credits") }
            }
            photos = try await textApplier(photos, owners)
            defer { if let frameDir { TempFiles.remove(frameDir) } }
            var spec = baseSpec
            spec.photos = photos
            try await SlideshowRenderer.generate(spec, progress: progress)
            return BatchSummary(processed: photos.count)
        }
    }

    /// La vista lo llama cuando termina el trabajo, para abrir la preview si la había.
    func jobFinished() {
        if let url = pendingPreviewURL, FileManager.default.fileExists(atPath: url.path) {
            previewURL = url
        }
        pendingPreviewURL = nil
    }

    static func formatDuration(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: - Deshacer y rehacer

    /// La vista lo llama con cada cambio del montaje (`snapshot`). Apunta en el deshacer cómo
    /// estaba antes; los cambios seguidos en menos de 1 s (arrastrar un deslizador, teclear)
    /// cuentan como un solo paso.
    func noteChange() {
        let now = makePreset()
        guard let before = undoBase else { undoBase = now; return }
        guard before != now else { return }
        undoBase = now
        // El encuadre automático de los collages (que se calcula solo) no es un paso que deshacer.
        guard Self.undoKey(before) != Self.undoKey(now) else { return }
        if let last = lastUndoDate, Date().timeIntervalSince(last) < 1, undoManager?.canUndo == true {
            lastUndoDate = Date()
            return
        }
        lastUndoDate = Date()
        registerUndo(restoring: before)
    }

    /// Lo que cuenta para el deshacer: todo menos el encuadre automático y lo analizado de las fotos.
    private static func undoKey(_ preset: SlideshowPreset) -> SlideshowPreset {
        var key = preset
        key.collage?.collages?.autoFocus = [:]
        key.collage?.collages?.photoInfo = [:]
        return key
    }

    /// Apunta cómo volver a `state`. Al deshacer, se apunta lo de ahora para poder rehacer.
    private func registerUndo(restoring state: SlideshowPreset) {
        undoManager?.registerUndo(withTarget: self) { doc in
            let current = doc.makePreset()
            doc.restore(state)
            doc.registerUndo(restoring: current)
        }
        undoToken += 1
    }

    /// Vuelve a un estado guardado sin perder el frame elegido (si sigue existiendo).
    private func restore(_ state: SlideshowPreset) {
        let selected = selection
        load(state)
        undoBase = makePreset()
        lastUndoDate = nil
        if items.contains(where: { $0.selection == selected }) { selection = selected }
        undoToken += 1
        // `load` deja el guardado en pausa hasta la siguiente vuelta: se guarda justo después.
        Task { @MainActor [weak self] in self?.scheduleSave() }
    }

    func undo() { undoManager?.undo(); undoToken += 1 }
    func redo() { undoManager?.redo(); undoToken += 1 }

    /// Al abrir otro slideshow, su historial empieza de cero.
    private func clearUndo() {
        undoManager?.removeAllActions(withTarget: self)
        undoBase = nil
        lastUndoDate = nil
        undoToken += 1
    }

    // MARK: - Guardado en su fichero

    /// Todo lo que se guarda, en un valor comparable para detectar cambios.
    struct Snapshot: Equatable {
        var mode: Mode; var format: VideoFormat; var duration: Double
        var transition: TransitionChoice; var transitionDuration: Double; var itemTransitions: [String: TransitionChoice]; var itemTransitionDurations: [String: Double]
        var cover: URL?; var coverDuration: Double; var credits: URL?; var creditsDuration: Double
        var textCards: [TextCard]
        var captionStyle: TextStyle; var captionPattern: String; var itemCaptions: [String: String]
        var watermark: URL?; var wmPosition: OverlayPosition; var wmSize: Double; var wmOpacity: Double
        var durations: [String: Double]
        var tracks: [AudioTrack]; var fadeOut: Bool; var normalize: Bool; var loopPlaylist: Bool; var crossfade: Double; var fadeOutDuration: Double
        var kb: KenBurnsSettings; var choices: [String: EffectChoice]; var points: [String: KenBurnsPoints]
        var collages: CollageDocument?; var holds: [String: Double]; var reveal: Double; var hold: Double; var bg: CanvasColor; var gap: Double; var radius: Double; var shadow: Double
        var keepPrintRatios: Bool
        var list: SlideshowPhotoList
    }

    var snapshot: Snapshot {
        Snapshot(mode: mode, format: format, duration: durationPerPhoto, transition: transitionChoice, transitionDuration: transitionDuration,
                 itemTransitions: itemTransitions, itemTransitionDurations: itemTransitionDurations, cover: coverURL, coverDuration: coverDuration,
                 credits: creditsURL, creditsDuration: creditsDuration,
                 textCards: textCards,
                 captionStyle: captionStyle, captionPattern: captionPattern, itemCaptions: itemCaptions,
                 watermark: watermarkURL, wmPosition: wmPosition, wmSize: wmSize, wmOpacity: wmOpacity,
                 durations: photoDurations, tracks: tracks, fadeOut: fadeOut, normalize: normalize, loopPlaylist: loopPlaylist, crossfade: crossfade, fadeOutDuration: fadeOutDuration,
                 kb: kbSettings, choices: kbChoices, points: kbPoints,
                 collages: collageState, holds: collageHolds, reveal: reveal, hold: hold, bg: csBackground, gap: csGap, radius: csRadius, shadow: csShadow,
                 keepPrintRatios: csKeepPrintRatios,
                 list: photoListState)
    }

    /// Guarda a los 2 s del último cambio (los cambios seguidos se juntan en uno).
    func scheduleSave() {
        guard !suppressSave, let file = fileURL else { return }
        saveTask?.cancel()
        let preset = makePreset()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.write(preset, to: file)
        }
    }

    /// Guarda ya lo pendiente (al cerrar el slideshow o cambiar de sesión).
    func flushSave() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        saveTask = nil
        guard let file = fileURL else { return }
        write(makePreset(), to: file)
    }

    private func write(_ preset: SlideshowPreset, to file: URL) {
        do {
            try preset.save(to: file)
        } catch {
            lastError = L("No se puede guardar el slideshow: \(error.localizedDescription)")
        }
    }

    /// Al cerrar: lo pendiente se guarda y lo que va en segundo plano se corta, para que nada
    /// acabe tarde sobre otro slideshow.
    func close() {
        flushSave()
        composeTask?.cancel()
        recomposeTask?.cancel()
        collageEditor.detachEmbedded()
        clearUndo()
        fileURL = nil
    }

    private func makePreset() -> SlideshowPreset {
        var p = SlideshowPreset()
        p.mode = mode.rawValue
        p.photoList = photoListState
        p.videoFormat = format.rawValue
        p.durationPerPhoto = durationPerPhoto
        p.durations = photoDurations
        var text = SlideshowPreset.TextSection()
        text.cards = textCards
        text.captionStyle = captionStyle; text.captionPattern = captionPattern; text.captions = itemCaptions
        p.text = text
        p.beatsPerCut = beatsPerCut
        p.rhythmItems = savedRhythmItems
        p.useTransition = transitionChoice.hasDuration
        p.transitionKind = transitionChoice.rawValue
        p.transitionDuration = transitionDuration
        p.transitionsByItem = itemTransitions.mapValues(\.rawValue)
        p.transitionDurationsByItem = itemTransitionDurations
        p.cover = coverURL.map { SlideshowPreset.ImageWithDuration(path: $0.path, duration: coverDuration) }
        p.credits = creditsURL.map { SlideshowPreset.ImageWithDuration(path: $0.path, duration: creditsDuration) }
        p.watermark = watermarkURL.map { SlideshowPreset.Watermark(path: $0.path, position: wmPosition.rawValue, size: wmSize, opacity: wmOpacity) }
        p.audio = SlideshowPreset.Audio(fadeout: fadeOut, normalize: normalize, loopPlaylist: loopPlaylist, crossfade: crossfade, fadeoutDuration: fadeOutDuration)
        p.musicTracks = tracks.map { t in
            switch t.startMode {
            case .atTime(let s): return SlideshowPreset.MusicTrack(path: t.url.path, mode: "time", trimStart: t.trimStart, trimEnd: t.trimEnd, startTime: s, crossfade: t.crossfade)
            case .atPhoto(let i): return SlideshowPreset.MusicTrack(path: t.url.path, mode: "manual", startPhoto: i, trimStart: t.trimStart, trimEnd: t.trimEnd, crossfade: t.crossfade)
            case .automatic: return SlideshowPreset.MusicTrack(path: t.url.path, mode: "auto", trimStart: t.trimStart, trimEnd: t.trimEnd, crossfade: t.crossfade)
            }
        }
        var kb = SlideshowPreset.KenBurnsSection()
        kb.intensity = kbSettings.intensity.rawValue
        kb.easing = kbSettings.easing.rawValue
        kb.durationPct = kbSettings.durationPercent
        kb.byFile = kbChoices.mapValues(\.rawValue)
        kb.pointsByFile = kbPoints.mapValues { SlideshowPreset.Points($0) }
        p.kenBurns = kb
        var cs = SlideshowPreset.CollageSection()
        cs.templateMode = "sequential"
        cs.revealDuration = reveal
        cs.holdDuration = hold
        cs.bgColor = csBackground.rawValue
        cs.gap = csGap
        cs.borderRadius = csRadius
        cs.shadowIntensity = csShadow
        // Se guarda siempre (también apagada): sin el campo, vale activa.
        cs.keepPrintRatios = csKeepPrintRatios
        // Los collages van con el editor del Collage (con su lista); la secuencia de antes ya no.
        cs.collages = collageState
        cs.holdByCollage = collageHolds.isEmpty ? nil : collageHolds
        cs.compose = composeSheet.settings(selectedTemplates: selectedTemplates)
        p.collage = cs
        return p
    }

    /// Abre un slideshow guardado. Con `template` (recién creado con una plantilla elegida en
    /// «Nuevo slideshow…»), se le aplica; no cambia ni el tipo ni el formato, que ya vienen puestos.
    func open(_ preset: SlideshowPreset, file: URL, video: URL, template: SlideshowPreset? = nil) {
        fileURL = file
        videoURL = video
        selection = .none
        convertedOnLoad = false
        load(preset)
        if let template { apply(template: template) }
        // Lo convertido se guarda ya: así el fichero queda en la forma nueva aunque no se toque nada.
        if convertedOnLoad, let file = fileURL { write(makePreset(), to: file) }
        // El punto de partida del deshacer: lo recién abierto.
        undoBase = makePreset()
    }

    // MARK: - Plantillas

    /// Sesión del estudio de las fotos, para `{sesion}` y `{fecha_sesion}` de los textos.
    private var photoSession: RenameSession? {
        let layout = app.sessions.layout
        return app.sourceFolder.flatMap { layout.session(containing: $0) }
            .map { RenameSession(name: $0.name, dateText: layout.dateText($0.date)) }
    }

    /// El montaje de ahora como plantilla (sin lo de las fotos).
    /// Con fotos de una sesión, su nombre y su fecha vuelven a ser `{sesion}` y `{fecha_sesion}`:
    /// así se guarda bien y el menú reconoce la plantilla recién aplicada.
    var currentTemplate: SlideshowPreset { makePreset().templated(session: photoSession).template }

    /// Tarjetas de texto que van delante de una foto concreta y no entrarían en una plantilla.
    var cardsOutsideTemplate: Int { makePreset().templated().droppedCards }

    /// Aplica una plantilla: lo general sale de ella y lo de las fotos se queda. Los textos con
    /// `{sesion}` y `{fecha_sesion}` se rellenan con la sesión de las fotos.
    func apply(template: SlideshowPreset) {
        var merged = makePreset().applying(template: template, session: photoSession)
        // Fotos o Collages y el formato se eligen al crear el slideshow: una plantilla no los cambia.
        merged.mode = mode.rawValue
        merged.videoFormat = format.rawValue
        load(merged)
        // `load` deja el guardado en pausa hasta la siguiente vuelta: se guarda justo después.
        Task { @MainActor [weak self] in self?.scheduleSave() }
    }


    /// Pone en el documento un montaje guardado (o uno con una plantilla aplicada).
    private func load(_ preset: SlideshowPreset) {
        suppressSave = true
        defer { Task { @MainActor [weak self] in self?.suppressSave = false } }
        resetToDefaults()
        mode = preset.mode.flatMap(Mode.init(rawValue:)) ?? .photos
        // La lista va primero: lo demás (collages, pistas que empiezan en una foto) la necesita.
        photoListState = preset.photoList ?? SlideshowPhotoList()
        otherFiles = [:]
        refreshList()
        if let f = preset.videoFormat.flatMap(VideoFormat.init(rawValue:)) { format = f }
        if let d = preset.durationPerPhoto { durationPerPhoto = d }
        photoDurations = preset.durations ?? [:]
        if let t = preset.text {
            captionStyle = t.captionStyle ?? .caption
            captionPattern = t.captionPattern ?? ""; itemCaptions = t.captions ?? [:]
            if let cards = t.cards {
                textCards = cards
            } else {
                // Proyectos anteriores: el título y el cierre fijos pasan a tarjetas al principio y al final.
                var migrated: [TextCard] = []
                let background = t.background.flatMap(CanvasBackground.init(rawValue:)) ?? .black
                if let mode = t.titleMode, mode != "none", let title = t.title, !title.isEmpty {
                    let isCard = mode == "card"
                    migrated.append(TextCard(text: title, subtitle: t.subtitle ?? "", background: isCard ? background : nil,
                                             duration: isCard ? (t.titleDuration ?? 4) : (t.overlaySeconds ?? 4),
                                             carryNext: isCard && (t.titleCarryOver ?? false), carryNextSeconds: t.overlaySeconds ?? 4,
                                             anchor: TextCard.startAnchor))
                }
                if t.closingEnabled == true, let closing = t.closingText, !closing.isEmpty {
                    migrated.append(TextCard(text: closing, subtitle: t.closingSubtitle ?? "", background: background, duration: t.closingDuration ?? 4,
                                             carryPrevious: t.closingCarryOver ?? false, carryPreviousSeconds: t.closingOverlaySeconds ?? 3,
                                             anchor: TextCard.endAnchor))
                }
                textCards = migrated
            }
            // Ya no hay estilo común de títulos: las tarjetas que lo usaban se quedan con una
            // copia del que tenía guardado el proyecto, así se ven igual que antes.
            let legacyTitleStyle = t.titleStyle ?? .title
            for i in textCards.indices where textCards[i].style == nil { textCards[i].style = legacyTitleStyle }
        }
        beatsPerCut = preset.beatsPerCut
        rhythmItems = Set(preset.rhythmItems ?? [])
        if let kind = preset.transitionKind {
            transitionChoice = TransitionChoice(rawValue: kind)
            transitionDuration = preset.transitionDuration ?? SlideshowSpec.transitionSeconds
            itemTransitions = (preset.transitionsByItem ?? [:]).mapValues(TransitionChoice.init(rawValue:))
            itemTransitionDurations = preset.transitionDurationsByItem ?? [:]
        } else if let t = preset.useTransition {
            // Proyectos antiguos: interruptor activo → fundido de 1 s; apagado → corte.
            transitionChoice = t ? .kind(.crossfade) : .kind(.cut)
        }
        // Los ficheros de fuera de la carpeta se cargan aunque ya no estén en su sitio: se marcan
        // como no encontrados (`missingFiles`) y se pueden localizar sin perder sus ajustes.
        if let c = preset.cover, let path = c.path { coverURL = URL(fileURLWithPath: path); coverDuration = c.duration ?? 4 }
        if let c = preset.credits, let path = c.path { creditsURL = URL(fileURLWithPath: path); creditsDuration = c.duration ?? 4 }
        if let w = preset.watermark, let path = w.path {
            watermarkURL = URL(fileURLWithPath: path)
            wmPosition = w.position.flatMap(OverlayPosition.init(rawValue:)) ?? .bottomRight
            wmSize = w.size ?? 30
            wmOpacity = w.opacityPercent ?? 80
        }
        fadeOut = preset.audio?.fadeout ?? true
        normalize = preset.audio?.normalize ?? false
        loopPlaylist = preset.audio?.loopPlaylist ?? true
        crossfade = preset.audio?.crossfade ?? AudioOptions.crossfadeSeconds
        fadeOutDuration = preset.audio?.fadeoutDuration ?? AudioOptions.fadeOutSeconds
        if let kb = preset.kenBurns {
            kbSettings = KenBurnsSettings(intensity: kb.intensity.flatMap(KenBurnsIntensity.init(rawValue:)) ?? .normal,
                                          easing: kb.easing.flatMap(KenBurnsEasing.init(rawValue:)) ?? .easeInOut,
                                          durationPercent: kb.durationPct ?? 50)
            if let byFile = kb.byFile {
                kbChoices = byFile.mapValues(EffectChoice.init(rawValue:))
            } else if let perPhoto = kb.perPhoto, let order = preset.fileOrder {
                for (key, value) in perPhoto { if let i = Int(key), order.indices.contains(i) { kbChoices[order[i]] = EffectChoice(rawValue: value) } }
            }
            if let byFile = kb.pointsByFile {
                kbPoints = byFile.mapValues(\.kenBurnsPoints)
            } else if let points = kb.points, let order = preset.fileOrder {
                for (key, value) in points { if let i = Int(key), order.indices.contains(i) { kbPoints[order[i]] = value.kenBurnsPoints } }
            }
        }
        if let cs = preset.collage {
            reveal = cs.revealDuration ?? 1.5
            hold = cs.holdDuration ?? 3
            csBackground = cs.bgColor.flatMap(CanvasColor.init(rawValue:)) ?? .white
            csGap = cs.gap ?? 10
            csRadius = cs.borderRadius ?? 0
            csShadow = cs.shadowIntensity ?? 50
            composeSheet = ComposeSheetState(cs.compose)
            if cs.compose == nil { composeSheet.filters.aspect = format.label }
            selectedTemplates = Set(cs.compose?.selectedTemplates ?? [])
            csKeepPrintRatios = cs.keepPrintRatios ?? true
            collageHolds = cs.holdByCollage ?? [:]
        }
        // Slideshow de Collages: sus collages (o la secuencia de antes, convertida) al editor.
        if mode == .collage {
            let list = photoListState
            var collages: CollageDocument
            if let saved = preset.collage?.collages {
                collages = saved
            } else if let legacy = preset.legacyCollages(photos: photoList) {
                collages = legacy.document
                collageHolds = legacy.holds
                convertedOnLoad = true
            } else {
                collages = CollageDocument(compose: preset.collage?.compose ?? ComposeSettings())
                collages.order = list.order
                collages.listFollowsFolder = list.followsFolder
                collages.listOrigin = list.origin
                collages.listSortByDate = list.sort == .date
            }
            attachCollages(collages)
            // Los de antes podían tener otra proporción que la del vídeo: se pasan a la suya.
            if (collages.collages.contains { $0.template?.aspectLabel != format.label }) {
                collageEditor.changeAspect(to: format.label)
                convertedOnLoad = true
            }
            syncCollageSettings()
            rhythmItems = restoredRhythmItems(rhythmItems)
            refreshList()
        }
        // Pistas: el inicio por foto de los ficheros antiguos se convierte a tiempo del vídeo.
        let tl = timeline
        let photoOffset = coverURL != nil ? 1 : 0
        tracks = (preset.musicTracks ?? []).map { t in
            let startMode: AudioTrack.StartMode
            if let s = t.startTime, t.mode == "time" { startMode = .atTime(s) }
            else if t.mode == "manual", let p = t.startPhoto { startMode = .atTime(tl.startTime(ofPhoto: p + photoOffset)) }
            else { startMode = .automatic }
            return AudioTrack(url: URL(fileURLWithPath: t.path), startMode: startMode, trimStart: t.trimStart ?? 0, trimEnd: t.trimEnd, crossfade: t.crossfade)
        }
        for track in tracks where !Self.isMissing(track.url) { Task { if let d = try? await AudioPlan.duration(of: track.url) { trackDurations[track.id] = d } } }
    }

    /// Todo a sus valores de partida menos el tipo (Fotos o Collages) y la lista de fotos, que son
    /// del slideshow y no de sus ajustes.
    func resetToDefaults() {
        format = .landscape16x9; durationPerPhoto = 4; photoDurations = [:]
        transitionChoice = .kind(.crossfade); transitionDuration = SlideshowSpec.transitionSeconds; itemTransitions = [:]; itemTransitionDurations = [:]
        coverURL = nil; coverDuration = 4; creditsURL = nil; creditsDuration = 4
        textCards = []
        captionStyle = .caption; captionPattern = ""; itemCaptions = [:]
        watermarkURL = nil; wmPosition = .bottomRight; wmSize = 30; wmOpacity = 80
        tracks = []; trackDurations = [:]; fadeOut = true; normalize = false; loopPlaylist = true
        crossfade = AudioOptions.crossfadeSeconds; fadeOutDuration = AudioOptions.fadeOutSeconds
        beatTracks = [:]; beatsPerCut = nil; rhythmItems = []; rhythmMessage = nil; crossfadeMessage = nil
        kbSettings = KenBurnsSettings(); kbChoices = [:]; kbPoints = [:]
        reveal = 1.5; hold = 3; csBackground = .white; csGap = 10; csRadius = 0; csShadow = 50; csKeepPrintRatios = true
        composeSheet = ComposeSheetState(); selectedTemplates = []; addFilters = TemplateFilterState()
        // Por defecto, plantillas de la proporción del vídeo.
        composeSheet.filters.aspect = format.label; addFilters.aspect = format.label
        selection = .none
    }
}
