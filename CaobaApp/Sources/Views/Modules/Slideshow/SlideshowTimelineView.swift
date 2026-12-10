import SwiftUI
import CaobaCore

/// Timeline del slideshow: regla de tiempo, tarjetas proporcionales a su
/// duración (portada, fotos o collages, créditos) y carriles de música.
struct SlideshowTimelineView: View {
    @Bindable var doc: SlideshowDocument

    private let cardHeight: CGFloat = 96
    private let laneHeight: CGFloat = 26

    private var pps: CGFloat { CGFloat(doc.pixelsPerSecond) }
    /// Sitio que ocupa el texto «Fin del vídeo» a la izquierda de su línea.
    private static let endLabelWidth: CGFloat = 80
    /// El timeline acaba donde acaba el vídeo: la música que siga después no va a sonar.
    private var totalWidth: CGFloat { max(200, CGFloat(doc.totalDuration) * pps) }

    var body: some View {
        VStack(spacing: 4) {
            header
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 6) {
                    ruler
                    cards
                    lanes
                }
                // Sin contenido no hay vídeo que termine: la marca sobra.
                .overlay(alignment: .topLeading) { if doc.totalDuration > 0 { videoEndMarker } }
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
                .frame(minWidth: totalWidth + 16, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { doc.selection = .none }
            }
        }
        .caobaPanel(padding: 0, fill: Color(nsColor: .controlBackgroundColor).opacity(0.5))
        // Los globos de ayuda de las tarjetas (p. ej. el efecto de cada foto), por fuera del recorte.
        .caobaTipHost()
        .overlay {
            if doc.items.isEmpty {
                ContentUnavailableView(doc.mode == .photos ? "Sin fotos" : "Sin collages", systemImage: "film",
                                       description: Text(doc.mode == .photos ? "Añade fotos a la lista de la izquierda: todas entran en el vídeo." : "Pulsa Componer o Añadir para empezar."))
            }
        }
    }

    /// Cabecera del timeline: duración total y zoom.
    private var header: some View {
        HStack(spacing: 8) {
            Label("Timeline", systemImage: "film.stack").font(.headline)
            Text("· \(SlideshowDocument.formatDuration(doc.totalDuration))").monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
            Slider(value: $doc.pixelsPerSecond, in: 12...120).frame(width: 140)
            Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
    }

    /// Línea vertical donde termina el vídeo (y el timeline). El texto va a su izquierda,
    /// porque a la derecha ya no hay sitio.
    private var videoEndMarker: some View {
        let x = CGFloat(doc.totalDuration) * pps
        let labelWidth: CGFloat = 120   // caja del marcador; el texto ocupa menos (endLabelWidth)
        return ZStack(alignment: .topTrailing) {
            Rectangle().fill(Color.accentColor).frame(width: 1.5)
            Text("Fin del vídeo").font(.caption2).foregroundStyle(Color.accentColor).padding(.trailing, 4)
        }
        .frame(width: labelWidth, height: 18 + 6 + cardHeight + 6 + CGFloat(doc.tracks.count) * (laneHeight + 3), alignment: .topTrailing)
        .offset(x: x - labelWidth + 1.5)
        .allowsHitTesting(false)
    }

    // MARK: Regla

    private var ruler: some View {
        let step: Double = pps >= 60 ? 1 : (pps >= 30 ? 5 : 10)
        let total = doc.totalDuration
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.quaternary).frame(height: 1).offset(y: 14)
            // Las marcas que caerían bajo el texto «Fin del vídeo» se omiten para que no se monten.
            let ticks = stride(from: 0.0, through: total, by: step).filter { doc.totalDuration <= 0 || CGFloat(total - $0) * pps > Self.endLabelWidth }
            ForEach(ticks, id: \.self) { t in
                VStack(spacing: 1) {
                    Text(SlideshowDocument.formatDuration(t)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    Rectangle().fill(.secondary).frame(width: 1, height: 4)
                }
                .offset(x: CGFloat(t) * pps)
            }
            // Golpes de la música (solo tras «Ajustar al ritmo»): marcas finas bajo la regla.
            ForEach(Array(doc.videoBeats.filter { $0.time <= total }.enumerated()), id: \.offset) { _, beat in
                Rectangle().fill(Color.accentColor.opacity(0.55)).frame(width: 1, height: 5)
                    .offset(x: CGFloat(beat.time) * pps, y: 13)
            }
        }
        .frame(width: totalWidth, height: 18, alignment: .topLeading)
    }

    // MARK: Tarjetas

    private var cards: some View {
        ZStack(alignment: .topLeading) {
            ForEach(doc.items) { item in
                TimelineCard(doc: doc, item: item, height: cardHeight)
                    .frame(width: max(24, CGFloat(item.duration) * pps - 2), height: cardHeight)
                    .offset(x: CGFloat(item.start) * pps)
            }
        }
        .frame(width: totalWidth, height: cardHeight, alignment: .topLeading)
    }

    // MARK: Música

    /// Un carril por pista: el bloque principal mide lo que dura la canción
    /// recortada; lo que la rellena (la propia canción repitiéndose o las
    /// vueltas de la lista) se dibuja atenuado y no se puede tocar.
    private var lanes: some View {
        let segments = doc.audioSegments
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(doc.tracks) { track in
                let effective = trackLength(track)
                let primaryStart = doc.effectiveStart(of: track)
                ZStack(alignment: .leading) {
                    Rectangle().fill(.quaternary.opacity(0.4)).frame(height: laneHeight)
                    ForEach(Array(fillerRanges(for: track, segments: segments, effective: effective, primaryStart: primaryStart).enumerated()), id: \.offset) { _, range in
                        RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.15))
                            .frame(width: max(3, CGFloat(range.upperBound - range.lowerBound) * pps), height: laneHeight)
                            .offset(x: CGFloat(range.lowerBound) * pps)
                            .allowsHitTesting(false)
                    }
                    TrackBlock(doc: doc, track: track, start: primaryStart, length: effective, height: laneHeight,
                               silentRanges: silentRanges(for: track, segments: segments, effective: effective, primaryStart: primaryStart))
                        .frame(width: max(12, CGFloat(effective) * pps))
                        .offset(x: CGFloat(primaryStart) * pps)
                    // Volumen de cada tramo de la pista: sube en su entrada y baja en su salida.
                    ForEach(Array(segments.filter { $0.trackID == track.id }.enumerated()), id: \.offset) { _, segment in
                        let fades = TimelineFades.seconds(segment)
                        if fades.fadeIn > 0 || fades.fadeOut > 0 {
                            VolumeRamps(fadeIn: CGFloat(fades.fadeIn) * pps, fadeOut: CGFloat(fades.fadeOut) * pps)
                                .frame(width: CGFloat(segment.duration) * pps, height: laneHeight)
                                .offset(x: CGFloat(segment.start) * pps)
                                .allowsHitTesting(false)
                        }
                    }
                }
                .frame(width: totalWidth, height: laneHeight, alignment: .leading)
                // Lo que pase del fin del vídeo no suena: se corta ahí (el Hasta, desde el editor).
                .clipped()
            }
            HStack(spacing: 16) {
                Button {
                    addTracks()
                } label: {
                    Label("Añadir pista", systemImage: "music.note.list")
                }
                // Tarjeta de texto tras el elemento seleccionado (o al final); queda seleccionada para editarla.
                Button {
                    doc.addTextCard(after: true)
                } label: {
                    Label("Añadir texto", systemImage: "textformat")
                }
                .disabled(doc.items.isEmpty)
                .help("Añade una tarjeta de texto tras el elemento seleccionado, o al final si no hay ninguno")
            }
            .buttonStyle(.link)
            .padding(.top, 2)
        }
    }

    /// Duración real de la canción recortada (o la del vídeo si aún no se sabe).
    private func trackLength(_ track: AudioTrack) -> Double {
        track.effectiveDuration(assetDuration: doc.timelineDuration(of: track))
    }

    /// Tramos de relleno: dentro de cada segmento de esta pista, todo lo que va
    /// más allá de una vuelta de la canción, troceado por vueltas; y los
    /// segmentos posteriores al principal (repetición de la lista).
    private func fillerRanges(for track: AudioTrack, segments: [AudioSegment], effective: Double, primaryStart: Double) -> [ClosedRange<Double>] {
        var ranges: [ClosedRange<Double>] = []
        let own = segments.filter { $0.trackID == track.id }
        for (n, segment) in own.enumerated() {
            var cursor = segment.start + (n == 0 ? effective : 0)
            while cursor < segment.end - 0.05 {
                let end = min(segment.end, cursor + effective)
                ranges.append(cursor...end)
                cursor = end + 0.0001
            }
        }
        return ranges
    }

    /// Tramos del bloque principal de una pista (relativos a su inicio) en los que no suena:
    /// lo que queda del bloque fuera de sus tramos de la mezcla, p. ej. tras el cruce con la siguiente.
    private func silentRanges(for track: AudioTrack, segments: [AudioSegment], effective: Double, primaryStart: Double) -> [ClosedRange<Double>] {
        let blockEnd = primaryStart + effective
        let sounding = segments.filter { $0.trackID == track.id && $0.end > primaryStart && $0.start < blockEnd }
            .sorted { $0.start < $1.start }
        var ranges: [ClosedRange<Double>] = []
        var cursor = primaryStart
        for segment in sounding {
            if segment.start > cursor + 0.05 { ranges.append((cursor - primaryStart)...(segment.start - primaryStart)) }
            cursor = max(cursor, segment.end)
        }
        if blockEnd > cursor + 0.05 { ranges.append((cursor - primaryStart)...effective) }
        return ranges
    }

    private func addTracks() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = audioFileTypes
        panel.allowsMultipleSelection = true
        guard panel.runFromStartFolder() == .OK else { return }
        doc.addTracks(panel.urls)
    }
}

/// Tarjeta de portada, foto, collage o créditos.
struct TimelineCard: View {
    @Bindable var doc: SlideshowDocument
    let item: TimelineItem
    let height: CGFloat
    @State private var hovering = false
    @State private var stretchStart: Double?

    private var isSelected: Bool { doc.selection == item.selection }
    private var pps: CGFloat { CGFloat(doc.pixelsPerSecond) }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                thumbnail(size: geo.size)
                LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading) {
                    HStack {
                        if case .photo(let url) = item.kind, hovering || isSelected {
                            // Quita la foto de la lista (y así del vídeo); se deshace con ⌘Z.
                            Button { doc.removePhoto(url) } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white)
                                    .frame(width: 18, height: 18)
                                    .background(Color.black.opacity(0.6), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .caobaTip("Quitar del vídeo")
                        }
                        Spacer()
                        if let badge = badge {
                            // «Aleatorio» con el icono de azar; los demás efectos, con su marca de texto.
                            Group {
                                if badge == EffectChoice.randomBadge { Image(systemName: "shuffle") } else { Text(badge) }
                            }
                            .font(.caption2.bold()).padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.85)).clipShape(Capsule()).foregroundStyle(.white)
                                // El globo rojo de CAOBA (sale enseguida); lo dibuja el timeline (`caobaTipHost`).
                                .caobaTip(badgeHelp)
                        }
                    }
                    Spacer()
                    HStack {
                        Text(label).font(.caption2).lineLimit(1).foregroundStyle(.white.opacity(0.9))
                        Spacer()
                        // Mano o metrónomo: de dónde sale este tiempo (sin icono = la duración general).
                        if let source = doc.durationSource(of: item), source != .general {
                            Image(systemName: source.symbol).font(.caption2).foregroundStyle(.white).help(source.help)
                        }
                        Text("\(item.duration, specifier: "%.1f") s").font(.caption2.monospacedDigit()).foregroundStyle(.white)
                    }
                }
                .padding(4)
                // Asa para estirar la duración: solo los 6 px del borde derecho
                // responden; el resto de la tarjeta queda libre para reordenar.
                if canStretch {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Rectangle().fill(isSelected || hovering ? Color.accentColor : .clear)
                            .frame(width: 6)
                            .contentShape(Rectangle().inset(by: -3))
                            // Medido respecto a la ventana: el asa se mueve con el borde al estirar,
                            // y medido respecto a ella misma cada cambio de anchura falseaba el siguiente (saltos).
                            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                .onChanged { value in
                                    if stretchStart == nil { stretchStart = item.duration }
                                    doc.setDuration((stretchStart ?? item.duration) + Double(value.translation.width / pps), for: item)
                                }
                                .onEnded { _ in stretchStart = nil })
                            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? Color.accentColor : Color.white.opacity(0.15), lineWidth: isSelected ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture { doc.selection = item.selection }
        .onHover { hovering = $0 }
        .contextMenu { contextMenu }
        .modifier(ReorderModifier(doc: doc, item: item))
    }

    private var canStretch: Bool { true }

    private var badge: String? {
        if case .photo(let url) = item.kind { return doc.choice(for: url).badge }
        return nil
    }

    /// Lo que dice la marca al pasar el ratón: el efecto Ken Burns de la foto (y, si es
    /// «Aleatorio», que se sortea al generar).
    private var badgeHelp: Text {
        guard case .photo(let url) = item.kind else { return Text(verbatim: "") }
        let choice = doc.choice(for: url)
        let effect = Text("Efecto: ") + Text(choice.title)
        return choice == .random ? effect + Text(" · se sortea al generar el vídeo") : effect
    }

    private var label: String {
        switch item.kind {
        case .cover: return String(localized: "Portada")
        case .credits: return String(localized: "Créditos")
        case .photo(let url): return url.lastPathComponent
        case .collage(let row): return row.template.name
        case .text: return String(localized: "Texto")
        }
    }

    @ViewBuilder
    private func thumbnail(size: CGSize) -> some View {
        switch item.kind {
        case .text(let card):
            // Tarjeta de texto: su fondo (o rayada si va superpuesta al siguiente) y el texto en Doto.
            ZStack {
                if let background = card.background {
                    Color(cgColor: background.fill)
                } else {
                    Color.secondary.opacity(0.25)
                    Image(systemName: "textformat").font(.title2).foregroundStyle(.secondary).offset(y: -10)
                }
                Text(card.text.isEmpty ? "…" : card.text).font(.caobaTitle(12)).lineLimit(2).multilineTextAlignment(.center)
                    .foregroundStyle(card.background.map { Color(cgColor: $0.text) } ?? .primary).padding(6)
            }
            .frame(width: size.width, height: size.height)
        case .cover(let url), .credits(let url):
            if SlideshowDocument.isMissing(url) {
                // No se encuentra: rayada y con aviso, para localizarla desde su editor.
                ZStack {
                    MissingStripes()
                    Image(systemName: "exclamationmark.triangle.fill").font(.title2).foregroundStyle(.red).offset(y: -10)
                }
                .frame(width: size.width, height: size.height)
                .help("No se encuentra el fichero: \(url.path)")
            } else {
                CellPhotoView(url: url, focus: CGPoint(x: 0.5, y: 0.5), size: size)
            }
        case .photo(let url):
            let points = doc.kbPoints[url.lastPathComponent]
            CellPhotoView(url: url, focus: points?.startFocus ?? CGPoint(x: 0.5, y: 0.5), size: size, zoom: points?.startZoom ?? 1)
        case .collage(let row):
            TemplateView(template: row.template, files: row.files, focusPoints: row.focusPoints, gap: 1)
                .frame(width: size.width, height: size.height)
                .background(Color.secondary.opacity(0.2))
        }
    }

    @ViewBuilder
    private var contextMenu: some View {
        switch item.kind {
        case .photo(let url):
            Button("Quitar del vídeo") { doc.removePhoto(url) }
            Menu("Efecto") {
                ForEach(EffectChoice.all, id: \.self) { choice in Button(choice.title) { doc.setChoice(choice, for: url) } }
            }
        case .collage(let row):
            Button("Quitar", role: .destructive) { doc.removeCollage(row.id) }
        case .cover:
            Button("Quitar portada") { doc.coverURL = nil }
        case .credits:
            Button("Quitar créditos") { doc.creditsURL = nil }
        case .text(let card):
            Button("Quitar texto", role: .destructive) { doc.removeTextCard(card.id) }
        }
        Divider()
        Button("Añadir texto antes") { doc.selection = item.selection; doc.addTextCard() }
        Button("Añadir texto después") { doc.selection = item.selection; doc.addTextCard(after: true) }
    }
}

/// Arrastrar y soltar para reordenar fotos, collages y textos. Mientras se arrastra encima, una
/// barra roja marca dónde va a caer: en la mitad izquierda de la tarjeta, delante de ella; en la
/// derecha, detrás.
private struct ReorderModifier: ViewModifier {
    @Bindable var doc: SlideshowDocument
    let item: TimelineItem
    /// El lado de la tarjeta donde caería lo que se arrastra (`nil`: no se arrastra nada encima).
    @State private var dropSide: HorizontalEdge?
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .modifier(DragSource(item: item))
            .background(GeometryReader { geo in
                Color.clear.onAppear { width = geo.size.width }.onChange(of: geo.size.width) { width = geo.size.width }
            })
            .onDrop(of: [.text], delegate: TimelineDropDelegate(width: width, side: $dropSide) { payload, after in
                drop(payload, after: after)
            })
            // La barra, en el hueco entre esta tarjeta y la de al lado.
            .overlay(alignment: dropSide == .trailing ? .trailing : .leading) {
                if dropSide != nil {
                    Capsule().fill(Color.accentColor)
                        .frame(width: 4)
                        .padding(.vertical, -4)
                        .offset(x: dropSide == .trailing ? 4 : -4)
                        .allowsHitTesting(false)
                }
            }
    }

    /// Coloca lo soltado delante o detrás de esta tarjeta. Devuelve si se ha podido.
    private func drop(_ payload: String, after: Bool) -> Bool {
        if payload.hasPrefix("text:"), let id = UUID(uuidString: String(payload.dropFirst(5))) {
            dropText(id, after: after)
            return true
        }
        switch item.kind {
        case .photo(let url):
            // Otra foto del timeline o una de la lista.
            guard let moved = doc.droppedPhoto(payload) else { return false }
            doc.movePhoto(URL(fileURLWithPath: moved).lastPathComponent, to: url.lastPathComponent, after: after)
            return true
        case .collage(let row):
            guard payload.hasPrefix("collage:"), let id = UUID(uuidString: String(payload.dropFirst(8))) else { return false }
            doc.moveCollage(id, to: row.id, after: after)
            return true
        default:
            return false
        }
    }

    /// Una tarjeta de texto: delante de esta tarjeta o, con `after`, delante de la siguiente
    /// (al final del vídeo si no hay más).
    private func dropText(_ id: UUID, after: Bool) {
        var target = item
        if after {
            let items = doc.items
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
            guard items.indices.contains(index + 1) else {
                doc.moveTextCard(id, beforeElement: TextCard.endAnchor)
                return
            }
            target = items[index + 1]
        }
        if case .text(let card) = target.kind { doc.moveTextCard(id, beforeCard: card.id) } else { doc.moveTextCard(id, beforeElement: target.id) }
    }
}

/// Lo que se puede arrastrar de cada tarjeta (como texto: «photo:», «collage:» o «text:»).
private struct DragSource: ViewModifier {
    let item: TimelineItem

    func body(content: Content) -> some View {
        switch item.kind {
        case .photo(let url): content.draggable("photo:" + url.lastPathComponent)
        case .collage(let row): content.draggable("collage:" + row.id.uuidString)
        case .text(let card): content.draggable("text:" + card.id.uuidString)
        default: content
        }
    }
}

/// Sigue el ratón mientras se arrastra encima de una tarjeta (para la barra) y, al soltar, lee el
/// texto arrastrado.
private struct TimelineDropDelegate: DropDelegate {
    let width: CGFloat
    @Binding var side: HorizontalEdge?
    let perform: @MainActor (String, Bool) -> Bool

    func dropEntered(info: DropInfo) { update(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { side = nil }

    func performDrop(info: DropInfo) -> Bool {
        let after = info.location.x > width / 2
        side = nil
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? NSString else { return }
            let payload = String(text)
            Task { @MainActor in _ = perform(payload, after) }
        }
        return true
    }

    private func update(_ info: DropInfo) {
        let wanted: HorizontalEdge = info.location.x > width / 2 ? .trailing : .leading
        if side != wanted { side = wanted }
    }
}

/// Rampas tal como las aplica el mezclador (más cortas si el tramo no da para ellas).
enum TimelineFades {
    static func seconds(_ segment: AudioSegment) -> (fadeIn: Double, fadeOut: Double) {
        let fadeIn = min(segment.fadeInSeconds, segment.duration / 2)
        return (fadeIn, max(0, min(segment.fadeOutSeconds, segment.duration - fadeIn)))
    }
}

/// Rampas de volumen de un tramo de música: oscurece lo que queda por encima del volumen
/// (silencio al empezar la entrada y al acabar la salida) y marca la rampa con una línea.
struct VolumeRamps: View {
    /// Anchos en puntos de la entrada y de la salida.
    let fadeIn: CGFloat
    let fadeOut: CGFloat

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let top: CGFloat = 3, bottom = h - 2
            ZStack {
                Path { p in
                    if fadeIn > 0 { p.addLines([CGPoint(x: 0, y: top), CGPoint(x: fadeIn, y: top), CGPoint(x: 0, y: bottom)]) }
                    if fadeOut > 0 { p.addLines([CGPoint(x: w - fadeOut, y: top), CGPoint(x: w, y: top), CGPoint(x: w, y: bottom)]) }
                }
                .fill(.black.opacity(0.35))
                Path { p in
                    if fadeIn > 0 { p.move(to: CGPoint(x: 0, y: bottom)); p.addLine(to: CGPoint(x: fadeIn, y: top)) }
                    if fadeOut > 0 { p.move(to: CGPoint(x: w - fadeOut, y: top)); p.addLine(to: CGPoint(x: w, y: bottom)) }
                }
                .stroke(.white.opacity(0.8), lineWidth: 1)
            }
        }
    }
}

/// Bloque de una pista en su carril: se arrastra para el inicio (con imán) y
/// se estira por los bordes para el recorte.
struct TrackBlock: View {
    @Bindable var doc: SlideshowDocument
    let track: AudioTrack
    let start: Double
    let length: Double
    let height: CGFloat
    /// Tramos del bloque (en segundos desde su inicio) que no suenan: van rayados.
    var silentRanges: [ClosedRange<Double>] = []
    @State private var dragOrigin: Double?
    @State private var trimAccumulated: Double = 0

    private var pps: CGFloat { CGFloat(doc.pixelsPerSecond) }
    private var isSelected: Bool { doc.selection == .track(track.id) }
    private var isMissing: Bool { SlideshowDocument.isMissing(track.url) }

    var body: some View {
        ZStack {
            // Cuerpo: mover el inicio. El gesto va en esta vista y no en el
            // contenedor, para que las asas (hermanas por encima) reciban los suyos.
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.accentColor.opacity(isSelected ? 0.55 : 0.35))
                // Pista que no se encuentra: rayada en rojo (se localiza desde su editor).
                .overlay { if isMissing { MissingStripes().clipShape(RoundedRectangle(cornerRadius: 5)).allowsHitTesting(false) } }
                .overlay(alignment: .leading) {
                    ZStack(alignment: .leading) {
                        ForEach(Array(silentRanges.enumerated()), id: \.offset) { _, range in
                            SilentStripes()
                                .frame(width: CGFloat(range.upperBound - range.lowerBound) * pps)
                                .offset(x: CGFloat(range.lowerBound) * pps)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)   // del tamaño del bloque, para redondear sus esquinas
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .allowsHitTesting(false)
                }
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 1.5))
                .overlay(alignment: .leading) {
                    HStack(spacing: 4) {
                        Image(systemName: isMissing ? "exclamationmark.triangle.fill" : "music.note").font(.caption2)
                        Text(track.url.deletingPathExtension().lastPathComponent).font(.caption2).lineLimit(1)
                        Text(TimecodeField.format(length)).font(.caption2.monospacedDigit()).opacity(0.8)
                    }
                    .padding(.horizontal, 10)
                    .foregroundStyle(.white)
                }
                .contentShape(Rectangle())
                .onTapGesture { doc.selection = .track(track.id) }
                .contextMenu {
                    Button("Cambiar fichero…") { chooseTrackFile(for: track, doc: doc) }
                    Divider()
                    Button("Quitar pista", role: .destructive) { doc.removeTrack(track.id) }
                }
                .highPriorityGesture(moveGesture)
                .help(isMissing ? "No se encuentra el fichero: \(track.url.path)" : "Arrastra para mover el inicio; estira los bordes para recortar")
            HStack {
                handle(isLeading: true)
                Spacer()
                handle(isLeading: false)
            }
        }
        .frame(height: height)
    }

    private var moveGesture: some Gesture {
        // Respecto a la ventana: la pista se mueve bajo el ratón y, medida respecto a sí misma, daba saltos.
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                if dragOrigin == nil { dragOrigin = start; doc.selection = .track(track.id) }
                let candidate = (dragOrigin ?? start) + Double(value.translation.width / pps)
                doc.setStart(snapped(candidate), for: track.id)
            }
            .onEnded { _ in dragOrigin = nil }
    }

    /// Imán a los inicios de foto, al final de la pista anterior y al 0, dentro de 8 píxeles.
    private func snapped(_ t: Double) -> Double {
        let threshold = 8 / Double(pps)
        let points = doc.snapPoints
        if let near = points.min(by: { abs($0 - t) < abs($1 - t) }), abs(near - t) <= threshold { return near }
        return max(0, t)
    }

    private func handle(isLeading: Bool) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(Color.white.opacity(isSelected ? 0.7 : 0.4))
            .frame(width: 6, height: height - 8)
            .padding(.horizontal, 2)
            .contentShape(Rectangle().inset(by: -4))
            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)   // el asa se mueve al recortar
                .onChanged { value in
                    let delta = Double(value.translation.width / pps) - trimAccumulated
                    trimAccumulated += delta
                    if isLeading { doc.trimLeading(by: delta, for: track.id) } else { doc.trimTrailing(by: delta, for: track.id) }
                }
                .onEnded { _ in trimAccumulated = 0 })
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .help(isLeading ? "Desde (recorte del principio)" : "Hasta (recorte del final)")
    }
}

extension SlideshowDocument.DurationSource {
    /// Icono que marca el tiempo en el timeline y en el recuento del inspector.
    var symbol: String {
        switch self {
        case .general: return "clock"
        case .manual: return "hand.raised.fill"
        case .rhythm: return "metronome"
        }
    }

    var help: String {
        switch self {
        case .general: return String(localized: "Duración general")
        case .manual: return String(localized: "Duración puesta a mano: «Ajustar al ritmo» no la cambia")
        case .rhythm: return String(localized: "Duración ajustada al ritmo de la música")
        }
    }
}
