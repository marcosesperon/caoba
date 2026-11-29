import SwiftUI
import CaobaCore

/// De mm del pliego (origen arriba-izquierda del corte) a puntos de una vista y al revés, con el
/// pliego entero (sangrado incluido) encajado y centrado en `size`.
struct SpreadGeometry {
    let spec: AlbumSpec
    let size: CGSize

    var bleed: Double { spec.bleedMM }
    /// El pliego con su sangrado, en mm.
    var full: CGSize { CGSize(width: spec.spreadSize.width + bleed * 2, height: spec.spreadSize.height + bleed * 2) }
    var scale: Double { min(size.width / max(full.width, 1), size.height / max(full.height, 1)) }
    var origin: CGPoint { CGPoint(x: (size.width - full.width * scale) / 2, y: (size.height - full.height * scale) / 2) }

    func rect(_ r: CGRect) -> CGRect {
        CGRect(x: origin.x + (r.minX + bleed) * scale, y: origin.y + (r.minY + bleed) * scale,
               width: r.width * scale, height: r.height * scale)
    }

    func x(_ mm: Double) -> Double { origin.x + (mm + bleed) * scale }
    /// Un punto de la vista en mm del pliego (para lo que se suelta o se arrastra).
    func millimetres(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - origin.x) / max(scale, 0.0001) - bleed, y: (point.y - origin.y) / max(scale, 0.0001) - bleed)
    }
    func y(_ mm: Double) -> Double { origin.y + (mm + bleed) * scale }
    /// Puntos de la vista → mm (para lo que se arrastra).
    func mm(_ points: Double) -> Double { points / max(scale, 0.0001) }

    var trim: CGRect { rect(CGRect(origin: .zero, size: spec.spreadSize)) }
    var bleedRect: CGRect { CGRect(x: origin.x, y: origin.y, width: full.width * scale, height: full.height * scale) }
}

/// Un pliego dibujado a escala: el sangrado por fuera, el corte, las fotos en sus casillas y,
/// si se piden, las guías (margen de seguridad discontinuo y franja del lomo sombreada).
/// Lo usan las miniaturas de la fila de pliegos; el pliego grande es `SpreadEditorCanvas`.
struct SpreadCanvas: View {
    let spec: AlbumSpec
    let layout: AlbumSpreadLayout
    let info: [String: AlbumPhotoInfo]
    /// Carpeta de las fotos (el origen de la ventana).
    let folder: URL?
    var showGuides = true
    /// Tamaño de las miniaturas que se cargan: más pequeño en la fila de pliegos.
    var thumbnailSize = 900
    /// En un pliego de una página, la que va pegada a la tapa.
    var glued: AlbumPageSide? = nil
    /// Los textos del pliego (encima de las fotos) y la sesión para `{sesion}` y `{fecha_sesion}`.
    var texts: [AlbumText] = []
    var session: RenameSession? = nil

    var body: some View {
        GeometryReader { geo in
            let g = SpreadGeometry(spec: spec, size: geo.size)
            ZStack(alignment: .topLeading) {
                SpreadBackground(geometry: g, showGuides: showGuides)
                // Las fotos, recortadas al borde del sangrado (en un pliego libre pueden salirse).
                ZStack(alignment: .topLeading) {
                    ForEach(layout.drawRects(spec), id: \.cell.id) { entry in
                        let rect = g.rect(entry.rect)
                        AlbumCellImage(url: entry.cell.photo.flatMap { photo in folder.map { AlbumPhotoRef.url(photo, base: $0) } },
                                       focus: Self.focus(of: entry.cell, info: info), zoom: entry.cell.scale,
                                       size: rect.size, maxPixelSize: thumbnailSize)
                            .frame(width: rect.width, height: rect.height)
                            .offset(x: rect.minX, y: rect.minY)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .mask(alignment: .topLeading) {
                    let bleed = g.bleedRect
                    Rectangle().frame(width: bleed.width, height: bleed.height).offset(x: bleed.minX, y: bleed.minY)
                }
                // Los textos, encima de las fotos.
                ForEach(texts) { text in
                    let rect = g.rect(text.rect)
                    AlbumTextView(text: text, scale: g.scale, session: session)
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                }
                if showGuides { SpreadGuidesOverlay(geometry: g) }
                SpineLine(geometry: g)
                if let glued { GluedPageOverlay(geometry: g, side: glued, showsText: showGuides) }
            }
        }
    }

    /// Punto de encuadre de una casilla: el que se puso a mano o el del análisis (las caras).
    static func focus(of cell: AlbumCell, info: [String: AlbumPhotoInfo]) -> CGPoint {
        cell.focus ?? cell.photo.flatMap { info[$0]?.focus } ?? CGPoint(x: 0.5, y: 0.5)
    }
}

/// Fondo del pliego: el sangrado (se imprime pero se corta), rayado en rojo claro como en los
/// editores de los laboratorios, y el blanco del corte.
struct SpreadBackground: View {
    let geometry: SpreadGeometry
    var showGuides = true

    var body: some View {
        let trim = geometry.trim
        let bleed = geometry.bleedRect
        ZStack(alignment: .topLeading) {
            Group {
                if showGuides {
                    Stripes(color: .red, fillOpacity: 0.05, strokeOpacity: 0.45, spacing: 4, lineWidth: 0.7)
                        .background(Color.white)
                } else {
                    Color.clear
                }
            }
            .frame(width: bleed.width, height: bleed.height)
            .offset(x: bleed.minX, y: bleed.minY)
            Rectangle().fill(Color.white)
                .frame(width: trim.width, height: trim.height)
                .offset(x: trim.minX, y: trim.minY)
                .shadow(color: .black.opacity(showGuides ? 0.15 : 0.1), radius: showGuides ? 4 : 1)
        }
        .allowsHitTesting(false)
    }
}

/// Margen de seguridad (discontinuo) y franja del lomo (sombreada). En un pliego a sangre, el
/// margen ya no es donde acaban las fotos sino la zona donde no deben quedar caras.
struct SpreadGuidesOverlay: View {
    let geometry: SpreadGeometry

    var body: some View {
        let spec = geometry.spec
        let strip = geometry.rect(spec.spineStrip)
        ZStack(alignment: .topLeading) {
            // El sangrado, rayado también por encima de las fotos: se ve qué parte se pierde al cortar.
            let bleed = geometry.bleedRect
            Stripes(color: .red, fillOpacity: 0.12, strokeOpacity: 0.55, spacing: 4, lineWidth: 0.7)
                .frame(width: bleed.width, height: bleed.height)
                .mask(BleedBand(trim: geometry.trim.offsetBy(dx: -bleed.minX, dy: -bleed.minY)).fill(style: FillStyle(eoFill: true)))
                .offset(x: bleed.minX, y: bleed.minY)
            Rectangle().fill(Color.red.opacity(0.10))
                .frame(width: strip.width, height: strip.height)
                .offset(x: strip.minX, y: strip.minY)
            ForEach([AlbumPageSide.left, .right], id: \.self) { side in
                let content = geometry.rect(spec.safeZone(side))
                // En gris y suave: es una referencia, no debe competir con las fotos ni con el sangrado.
                Rectangle().stroke(Color.gray.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
                    .frame(width: content.width, height: content.height)
                    .offset(x: content.minX, y: content.minY)
            }
        }
        .allowsHitTesting(false)
    }
}

/// La franja del sangrado: todo el rectángulo menos el corte (se rellena par-impar).
struct BleedBand: Shape {
    let trim: CGRect

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRect(trim)
        return path
    }
}

/// La página que va pegada a la tapa en el primer y el último pliego: rayada y sin fotos.
struct GluedPageOverlay: View {
    let geometry: SpreadGeometry
    let side: AlbumPageSide
    var showsText = true

    var body: some View {
        let rect = geometry.rect(geometry.spec.pageRect(side))
        ZStack {
            Stripes(color: .gray, fillOpacity: 0.12, strokeOpacity: 0.5)
            if showsText {
                Label("Pegada a la tapa", systemImage: "book.closed")
                    .font(.caption)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .frame(width: rect.width, height: rect.height)
        .offset(x: rect.minX, y: rect.minY)
        .allowsHitTesting(false)
    }
}

/// El lomo, siempre: es donde se dobla.
struct SpineLine: View {
    let geometry: SpreadGeometry

    var body: some View {
        let spec = geometry.spec
        let trim = geometry.trim
        // En la portada el lomo tiene ancho: dos líneas; en un pliego, una.
        ZStack(alignment: .topLeading) {
            ForEach(Array(Set([spec.spineStart, spec.spineEnd])).sorted(), id: \.self) { x in
                Rectangle().fill(Color.black.opacity(0.25))
                    .frame(width: 1, height: trim.height)
                    .offset(x: geometry.x(x), y: trim.minY)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Una foto recortada para su casilla, centrada en su punto de encuadre y con su ampliación.
struct AlbumCellImage: View {
    @Environment(AppState.self) private var appState
    let url: URL?
    let focus: CGPoint
    var zoom = 1.0
    let size: CGSize
    var maxPixelSize = 900

    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Color.gray.opacity(0.25))
            if let cropped {
                Image(decorative: cropped, scale: 1).resizable()
            } else if url == nil {
                Image(systemName: "photo").foregroundStyle(.tertiary)
            }
        }
        .clipped()
        .task(id: url) {
            guard let url else { image = nil; return }
            image = await appState.thumbnails.thumbnail(for: url, maxPixelSize: maxPixelSize)
        }
    }

    /// El trozo de la miniatura que entra en la casilla (la misma cuenta que en el reparto).
    private var cropped: CGImage? {
        guard let image, size.width > 0, size.height > 0 else { return nil }
        let region = AlbumAutoLayout.visibleRegion(photoAspect: Double(image.width) / Double(max(image.height, 1)),
                                                   cellAspect: size.width / size.height, focus: focus, zoom: zoom)
        let rect = CGRect(x: region.minX * Double(image.width), y: region.minY * Double(image.height),
                          width: region.width * Double(image.width), height: region.height * Double(image.height))
        return image.croppedTopLeft(rect)
    }
}

/// Reglas en cm arriba y a la izquierda del pliego, con el 0 en la línea de corte (el sangrado
/// queda en negativo). Se dibujan con la misma geometría que el pliego, que va desplazado
/// `thickness` puntos a la derecha y abajo para dejarles sitio.
struct SpreadRulers: View {
    static let thickness: CGFloat = 18
    static let preferenceKey = "album.rulers"
    let spec: AlbumSpec

    var body: some View {
        GeometryReader { geo in
            let band = Self.thickness
            let g = SpreadGeometry(spec: spec, size: CGSize(width: max(geo.size.width - band, 1), height: max(geo.size.height - band, 1)))
            Canvas { context, size in
                let background = Color(nsColor: .controlBackgroundColor)
                context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: band)), with: .color(background))
                context.fill(Path(CGRect(x: 0, y: 0, width: band, height: size.height)), with: .color(background))
                let steps = Self.steps(pointsPerMM: g.scale)
                let ink = GraphicsContext.Shading.color(.secondary)
                // Arriba: de un borde del sangrado al otro.
                var ticks = Path()
                for mm in Self.marks(from: -spec.bleedMM, to: spec.spreadSize.width + spec.bleedMM, every: steps.minor) {
                    let x = band + g.x(mm)
                    let long = Self.isMultiple(mm, of: steps.label)
                    ticks.move(to: CGPoint(x: x, y: band))
                    ticks.addLine(to: CGPoint(x: x, y: band - (long ? 8 : Self.isMultiple(mm, of: 10) ? 5 : 3)))
                    if long {
                        context.draw(Text(Self.label(mm)).font(.system(size: 8)).foregroundStyle(.secondary),
                                     at: CGPoint(x: x + 2, y: 1), anchor: .topLeading)
                    }
                }
                // Izquierda: de arriba abajo, con los números girados.
                for mm in Self.marks(from: -spec.bleedMM, to: spec.spreadSize.height + spec.bleedMM, every: steps.minor) {
                    let y = band + g.y(mm)
                    let long = Self.isMultiple(mm, of: steps.label)
                    ticks.move(to: CGPoint(x: band, y: y))
                    ticks.addLine(to: CGPoint(x: band - (long ? 8 : Self.isMultiple(mm, of: 10) ? 5 : 3), y: y))
                    if long {
                        var rotated = context
                        rotated.translateBy(x: 1, y: y + 2)
                        rotated.rotate(by: .degrees(-90))
                        rotated.draw(Text(Self.label(mm)).font(.system(size: 8)).foregroundStyle(.secondary),
                                     at: .zero, anchor: .topTrailing)
                    }
                }
                context.stroke(ticks, with: ink, lineWidth: 0.5)
                // Las líneas de separación con el pliego y la esquina con la unidad.
                var edges = Path()
                edges.move(to: CGPoint(x: 0, y: band)); edges.addLine(to: CGPoint(x: size.width, y: band))
                edges.move(to: CGPoint(x: band, y: 0)); edges.addLine(to: CGPoint(x: band, y: size.height))
                context.stroke(edges, with: .color(Color(nsColor: .separatorColor)), lineWidth: 1)
                context.draw(Text("cm").font(.system(size: 7)).foregroundStyle(.secondary), at: CGPoint(x: band / 2, y: band / 2))
            }
            .allowsHitTesting(false)
        }
    }

    /// Cada cuánto va una marca y cada cuánto un número (en mm), según lo grande que se vea.
    static func steps(pointsPerMM scale: Double) -> (minor: Double, label: Double) {
        let minor: Double = scale >= 2.5 ? 1 : (scale >= 0.8 ? 5 : 10)
        // Números con al menos ~30 puntos entre uno y otro: cada 1, 2, 5 o 10 cm.
        let label = [10.0, 20, 50, 100].first { $0 * scale >= 30 } ?? 200
        return (minor, label)
    }

    /// Las posiciones (en mm) múltiplos de `step` entre `from` y `to`.
    static func marks(from: Double, to: Double, every step: Double) -> [Double] {
        let first = (from / step).rounded(.up)
        let last = (to / step).rounded(.down)
        guard first <= last else { return [] }
        return stride(from: first, through: last, by: 1).map { $0 * step }
    }

    static func isMultiple(_ value: Double, of step: Double) -> Bool {
        abs(value / step - (value / step).rounded()) < 0.001
    }

    /// El número en cm («0», «12», «-1»…).
    static func label(_ mm: Double) -> String {
        String(Int((mm / 10).rounded()))
    }
}
