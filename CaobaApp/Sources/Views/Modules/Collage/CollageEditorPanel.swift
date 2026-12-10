import SwiftUI
import CaobaCore

extension EnvironmentValues {
    /// El modelo del Collage que usan el editor, el lienzo libre y la fila. Sin él, el del módulo
    /// Collage de la ventana; el Slideshow pone el suyo (los collages de un slideshow de Collages).
    @Entry var collageWorkspace: CollageWorkspace? = nil
}

/// El collage (o tramo) elegido en grande, para retocarlo, como el pliego del álbum: el lienzo y,
/// debajo, su fila en un bloque aparte (opciones del collage, encuadre o resultado, ‹ N de M › y
/// la plantilla). Lo de la casilla elegida va en su pastilla, sobre ella (`CollageCellToolbar`).
struct CollageEditorPanel: View {
    @Environment(AppState.self) private var appState
    let document: CollageDocument

    @State private var showResult = false
    @State private var showTemplates = false
    @State private var showOptions = false
    @State private var templateFilters = TemplateFilterState()

    /// El del entorno si va dentro de un slideshow; si no, el del módulo Collage de la ventana.
    @Environment(\.collageWorkspace) private var embeddedCollage
    private var collage: CollageWorkspace { embeddedCollage ?? appState.collage }

    var body: some View {
        let index = collage.selectedItem
        let rows = collage.rows
        let item = document.collages.indices.contains(index) ? document.collages[index] : nil
        let row = rows.first { $0.id == item?.id }
        VStack(spacing: 8) {
            if let item, let row {
                let options = Self.options(for: row, in: document)
                Group {
                    if showResult {
                        CollageResultView(row: row, options: options)
                    } else if item.isFree {
                        CollageFreeCanvas(row: row, item: item, index: index, options: options)
                    } else {
                        CollageEditorCanvas(row: row, item: item, index: index, options: options)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 8)
                // La fila del collage, en su propio bloque (otro fondo y borde), como la del pliego.
                itemRow(item: item, index: index)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .controlSize(.small)
                    .caobaPanel(padding: 8, fill: Color(nsColor: .underPageBackgroundColor), border: Color(nsColor: .separatorColor))
                    .caobaTipHost()
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ContentUnavailableView {
                    Label(document.isCarousel ? "Sin tramos" : "Sin collages", systemImage: "square.grid.2x2")
                } description: {
                    Text("Pulsa fotos de la lista para meterlas, «Todas» para usarlas todas o «Componer…» para repartirlas en collages.")
                }
            }
        }
        // ← → cambian de collage.
        .background {
            Button("") { move(-1) }.keyboardShortcut(.leftArrow, modifiers: []).hidden()
            Button("") { move(1) }.keyboardShortcut(.rightArrow, modifiers: []).hidden()
        }
    }

    /// Con qué opciones se dibuja: las de salida o, en un carrusel, las de sus diapositivas (sin
    /// título y a su tamaño), como sale de verdad.
    static func options(for row: CollageRow, in document: CollageDocument) -> CollageOptions {
        guard let format = document.carouselFormat else { return document.settings.options }
        return CarouselPreviewOptions.make(document.settings.options, format: format, slides: row.template.slides ?? 1)
    }

    /// Las plantillas que se pueden poner en lugar de la del collage: en un carrusel, los tramos de
    /// su formato que caben en lo que queda hasta 10 diapositivas.
    private func templateChoices(for item: CollageItem) -> [CollageTemplate] {
        guard let format = document.carouselFormat else {
            return CollageTemplates.filter(photos: templateFilters.photos, aspectLabel: collage.fixedAspectLabel ?? templateFilters.aspect,
                                           includeOverlap: collage.includesOverlap, type: templateFilters.type)
        }
        let free = Carousel.maxSlides - document.slideCount + (item.template?.slides ?? 1)
        return CarouselTemplates.templates(for: format).filter { ($0.slides ?? 1) <= free }
    }

    private func move(_ step: Int) {
        let next = collage.selectedItem + step
        guard document.collages.indices.contains(next) else { return }
        collage.selectedItem = next
        collage.selectedCell = nil
    }

    /// La ayuda de un botón: su nombre y, detrás, lo que hace (como en la fila del pliego).
    private func tip(_ name: LocalizedStringKey, _ detail: LocalizedStringKey) -> Text {
        Text(name).bold() + Text(verbatim: " — ") + Text(detail)
    }

    /// La fila: a la izquierda el botón del collage (sus opciones) y «Encuadre / Resultado»; en el
    /// centro, ‹ N de M ›; a la derecha, la plantilla y el estado (candado, libre).
    private func itemRow(item: CollageItem, index: Int) -> some View {
        let noun = document.isCarousel ? L("Tramo") : L("Collage")
        // Tres partes: opciones a la izquierda, plantilla y estado a la derecha y, en el centro,
        // dónde estamos (como en la fila del pliego). El centro no pisa los lados si falta ancho.
        return CenteredRow(spacing: 10) {
            HStack(spacing: 10) {
                Button { showOptions = true } label: {
                    Label(document.isCarousel ? "Tramo" : "Collage", systemImage: "slider.horizontal.3").labelStyle(.titleAndIcon)
                }
                .caobaTip(tip(document.isCarousel ? "Tramo" : "Collage", "Candado, estirar, cortes, libre, centrar encuadres y quitar"))
                .popover(isPresented: $showOptions, arrowEdge: .top) { optionsPanel(item: item, index: index) }
                CollageViewModePicker(showResult: $showResult)
            }
            .fixedSize()
            HStack(spacing: 8) {
                Button { move(-1) } label: { Image(systemName: "chevron.left") }
                    .disabled(index <= 0)
                    .caobaTip(document.isCarousel ? "Tramo anterior (←)" : "Collage anterior (←)")
                Text(verbatim: L("\(noun) \(index + 1) de \(document.collages.count)"))
                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .lineLimit(1).fixedSize()
                Button { move(1) } label: { Image(systemName: "chevron.right") }
                    .disabled(index >= document.collages.count - 1)
                    .caobaTip(document.isCarousel ? "Tramo siguiente (→)" : "Collage siguiente (→)")
                // Como en la fila del pliego: cuántas fotos (− N +) y otras composiciones (‹ › y al azar).
                if !item.isFree {
                    AlbumRowDivider()
                    compositionControls(item: item, index: index)
                }
            }
            .fixedSize()
            HStack(spacing: 10) {
                // A la derecha, la plantilla (en un libre, para volver a una) y el estado.
                if item.locked {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary)
                        .caobaTip("Con candado: «Componer» y «Aleatorio» no lo tocan")
                }
                if item.isFree {
                    Image(systemName: "rectangle.on.rectangle.angled").foregroundStyle(.secondary)
                        .caobaTip("Libre: «Componer» y «Aleatorio» no lo tocan; para volver, elige una plantilla")
                }
                Button { templateFilters = TemplateFilterState(photos: item.isFree ? nil : item.photos.count); showTemplates = true } label: {
                    Label(document.isCarousel ? "Tramo…" : "Plantilla…", systemImage: "rectangle.3.group").labelStyle(.titleAndIcon)
                }
                .caobaTip(tip(document.isCarousel ? "Tramo…" : "Plantilla…", "Cambiarla: las fotos se quedan en orden; si la nueva tiene menos casillas, las últimas salen"))
                .popover(isPresented: $showTemplates, arrowEdge: .top) { templatePanel(item: item, index: index) }
            }
            .fixedSize()
        }
        .buttonStyle(AlbumRowButtonStyle())
        .frame(maxWidth: .infinity, minHeight: 26)
    }

    /// − N + y ‹ composición › con el botón al azar.
    @ViewBuilder
    private func compositionControls(item: CollageItem, index: Int) -> some View {
        let found = collage.compositions(item: index)
        let count = found?.list.count ?? 0
        HStack(spacing: 6) {
            Button { collage.changePhotoCount(-1, item: index) } label: { Image(systemName: "minus") }
                .disabled(!collage.canChangePhotoCount(-1, item: index))
                .caobaTip(tip("Una foto menos", "La última vuelve a la lista y se elige la mejor plantilla del mismo formato"))
            Text(verbatim: "\(item.placedPhotos.count)")
                .font(.system(size: 12, weight: .medium)).monospacedDigit()
                .frame(minWidth: 16)
            Button { collage.changePhotoCount(1, item: index) } label: { Image(systemName: "plus") }
                .disabled(!collage.canChangePhotoCount(1, item: index))
                .caobaTip(tip("Una foto más", "Entra la siguiente foto libre de la lista y se elige la mejor plantilla del mismo formato"))
        }
        AlbumRowDivider()
        HStack(spacing: 6) {
            Button { collage.stepComposition(-1, item: index) } label: { Image(systemName: "chevron.left") }
                .disabled(count < 2)
                .caobaTip(tip("Composición anterior", "Otra plantilla del mismo formato con las mismas fotos"))
            Image(systemName: "square.on.square").foregroundStyle(.secondary)
                .caobaTip(Text(verbatim: found?.current.map { L("Composición \($0 + 1) de \(count)") } ?? L("\(count) composiciones")))
            Button { collage.stepComposition(1, item: index) } label: { Image(systemName: "chevron.right") }
                .disabled(count < 2)
                .caobaTip(tip("Composición siguiente", "Otra plantilla del mismo formato con las mismas fotos, de mejor a peor"))
            Button { collage.randomComposition(item: index) } label: { Image(systemName: "shuffle") }
                .disabled(count < 2)
                .caobaTip(tip("Al azar", "Una composición al azar con las mismas fotos"))
        }
    }

    /// El panel del botón del collage: candado, estirar, cortes, libre, centrar encuadres y quitar.
    private func optionsPanel(item: CollageItem, index: Int) -> some View {
        let fitGap = document.fitGap
        let canStretch = fitGap != nil && !item.isFree && (item.template.map(CollagePrintFit.canFitSomehow) ?? false)
        return VStack(alignment: .leading, spacing: 10) {
            Label(document.isCarousel ? "Tramo" : "Collage", systemImage: "slider.horizontal.3").font(.headline)
            Toggle(isOn: Binding(get: { item.locked }, set: { collage.setLocked($0, item: index) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Con candado")
                    Text(document.isCarousel
                         ? "«Componer», «Aleatorio» y meter fotos no tocan este tramo. Solo lo pones y lo quitas tú."
                         : "«Componer», «Aleatorio» y meter fotos no tocan este collage. Solo lo pones y lo quitas tú.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if canStretch {
                Toggle(isOn: Binding(get: { item.stretch }, set: { collage.setStretch($0, item: index) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Estirar")
                        Text("Llena todo aunque alguna foto se recorte más de la cuenta.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                // En un tramo de varias diapositivas: lo suyo de «Respetar los cortes» (o lo del carrusel).
                if document.isCarousel, (item.template?.slides ?? 1) > 1 {
                    Picker("Cortes", selection: Binding(get: { item.respectCuts }, set: { collage.setRespectCuts($0, item: index) })) {
                        Text("Como todo el carrusel (\(document.respectCuts ? L("sí") : L("no")))").tag(Bool?.none)
                        Text("Respetar los cortes").tag(Bool?.some(true))
                        Text("Los ejes pueden cruzar los cortes").tag(Bool?.some(false))
                    }
                }
            }
            Divider()
            if item.isFree {
                Label("Libre: para volver, elige una plantilla en «Plantilla…».", systemImage: "rectangle.on.rectangle.angled")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Button { collage.makeFree(item: index); showOptions = false } label: {
                    Label(document.isCarousel ? "Tramo libre" : "Collage libre", systemImage: "rectangle.on.rectangle.angled")
                }
                .help("Cada foto en un marco suelto que mueves y estiras a mano. «Componer» y «Aleatorio» ya no lo tocan; para volver, elige una plantilla.")
            }
            Button { collage.resetFraming(item: index) } label: { Label("Centrar encuadres", systemImage: "viewfinder") }
                .disabled(item.focus.allSatisfy { $0 == nil } && item.zoom.allSatisfy { $0 == 1 })
                .help("Vuelve todas las fotos al encuadre automático y sin zoom")
            Button(role: .destructive) { collage.removeCollage(at: index); showOptions = false } label: {
                Label(document.isCarousel ? "Quitar este tramo" : "Quitar este collage", systemImage: "trash")
            }
            .help("Sus fotos vuelven a la lista")
        }
        .buttonStyle(.borderless)
        .padding(14)
        .frame(width: 330)
    }

    /// Cambiar la plantilla (o el tramo); en un libre, volver a una.
    private func templatePanel(item: CollageItem, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(document.isCarousel ? "Cambiar el tramo" : "Cambiar la plantilla").font(.headline)
            Text("Las fotos se quedan en orden; si la nueva tiene menos casillas, las últimas salen.")
                .font(.caption).foregroundStyle(.secondary)
            if !document.isCarousel {
                TemplateFilters(filters: $templateFilters, showType: collage.includesOverlap, fixedAspect: collage.fixedAspectLabel)
            }
            TemplatePicker(templates: templateChoices(for: item),
                           selected: item.isFree ? [] : [item.templateID], markUnfittable: document.fitGap != nil) { template in
                collage.changeTemplate(item: index, to: template)
            }
            .frame(height: 340)
        }
        .padding(14)
        .frame(width: 520)
    }
}

/// La pastilla de la casilla elegida, sobre ella (como en el álbum): zoom, centrar el encuadre y
/// quitar la foto; en un libre, también encuadrar, marco y sombra, y traer delante o llevar detrás.
struct CollageCellToolbar: View {
    @Environment(AppState.self) private var appState
    let ref: CollageCellRef
    /// Dónde está la casilla en el lienzo (puntos).
    let rect: CGRect
    /// Alto del lienzo, para no ponerla fuera.
    let canvasHeight: CGFloat
    /// En un libre: el marco y qué hacer al pulsar «Encuadrar».
    var frame: CollageFreeFrame? = nil
    var onFrame: (() -> Void)? = nil

    /// El del entorno si va dentro de un slideshow; si no, el del módulo Collage de la ventana.
    @Environment(\.collageWorkspace) private var embeddedCollage
    private var collage: CollageWorkspace { embeddedCollage ?? appState.collage }

    var body: some View {
        // Encima de la casilla; si no cabe, debajo; y si tampoco, dentro de ella, arriba.
        let y = rect.minY > 34 ? rect.minY - 18 : (rect.maxY + 34 < canvasHeight ? rect.maxY + 18 : rect.minY + 22)
        let zoom = collage.document.flatMap { doc in
            doc.collages.indices.contains(ref.item) && doc.collages[ref.item].zoom.indices.contains(ref.cell) ? doc.collages[ref.item].zoom[ref.cell] : nil
        } ?? 1
        HStack(spacing: 8) {
            if let onFrame {
                Button(action: onFrame) { Image(systemName: "crop") }
                    .caobaTip(pillTip("Encuadrar", "Mueve y amplía la foto dentro de su marco (también con doble clic)"))
            }
            Button { collage.setZoom(zoom - 0.25, at: ref) } label: { Image(systemName: "minus.magnifyingglass") }
                .disabled(zoom <= 1)
                .caobaTip(pillTip("Alejar", "Menos zoom en la foto de la casilla"))
            Text(verbatim: "\(Int((zoom * 100).rounded())) %")
                .font(.system(size: 11, weight: .medium)).monospacedDigit()
                .frame(minWidth: 34)
            Button { collage.setZoom(zoom + 0.25, at: ref) } label: { Image(systemName: "plus.magnifyingglass") }
                .disabled(zoom >= 4)
                .caobaTip(pillTip("Acercar", "Más zoom en la foto de la casilla (también pellizcando)"))
            Button { collage.resetFraming(at: ref) } label: { Image(systemName: "viewfinder") }
                .caobaTip(pillTip("Centrar", "Vuelve la foto al encuadre automático y sin zoom"))
            if let frame {
                AlbumPillDivider()
                Button { collage.setFramed(!frame.framed) } label: { Image(systemName: frame.framed ? "square.on.square.fill" : "square.on.square.dashed") }
                    .caobaTip(pillTip("Marco", "Marco blanco y sombra"))
                Button { collage.restackSelected(toFront: true) } label: { Image(systemName: "square.3.layers.3d.top.filled") }
                    .caobaTip(pillTip("Delante", "Traer delante el marco"))
                Button { collage.restackSelected(toFront: false) } label: { Image(systemName: "square.3.layers.3d.bottom.filled") }
                    .caobaTip(pillTip("Detrás", "Llevar detrás el marco"))
            }
            AlbumPillDivider()
            Button { frame == nil ? collage.removeSelectedPhoto() : collage.removeSelectedFrame() } label: { Image(systemName: "trash") }
                .caobaTip(pillTip(frame == nil ? "Quitar foto" : "Quitar marco", "La foto vuelve a la lista (también con Borrar)"))
        }
        .albumPillStyle()
        .fixedSize()
        .position(x: rect.midX, y: y)
    }
}

/// El lienzo del collage en grande: cada casilla con su foto encuadrada, donde se sueltan fotos
/// de la lista (`list:<foto>`) o de otra casilla (`cell:<collage>:<casilla>`). La casilla elegida
/// se encuadra arrastrando la foto y se amplía pellizcando.
struct CollageEditorCanvas: View {
    @Environment(AppState.self) private var appState
    let row: CollageRow
    let item: CollageItem
    let index: Int
    let options: CollageOptions

    @State private var hovered: Int?
    @State private var dropTarget: Int?
    @State private var zoomStart: Double?
    @FocusState private var focused: Bool

    /// El del entorno si va dentro de un slideshow; si no, el del módulo Collage de la ventana.
    @Environment(\.collageWorkspace) private var embeddedCollage
    private var collage: CollageWorkspace { embeddedCollage ?? appState.collage }
    /// Lado mayor del lienzo de cálculo (como el render de la vista previa).
    private static let side = 1000

    var body: some View {
        // El lienzo como lo dibuja el motor (con el título encima), a escala de la vista.
        let opts = options.scaled(toLongestSide: Self.side)
        let base = row.template.canvasSize(longestSide: opts.longestSide)
        let titleH = CollageRenderer.titleHeight(for: base, title: opts.title)
        let canvas = PixelSize(width: base.width, height: base.height + Int(titleH))
        GeometryReader { geo in
            let scale = min(geo.size.width / CGFloat(canvas.width), geo.size.height / CGFloat(canvas.height))
            let size = CGSize(width: CGFloat(canvas.width) * scale, height: CGFloat(canvas.height) * scale)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color(cgColor: opts.background.fill))
                ForEach(Array(row.template.cells.enumerated()), id: \.offset) { cell, shape in
                    cellView(cell, shape: shape, canvas: canvas, titleH: titleH, opts: opts, scale: scale)
                }
                // Un tramo de carrusel: dónde se corta cada diapositiva y su número en el carrusel.
                if let slides = row.template.slides {
                    let first = (collage.document?.collages.prefix(index).reduce(0) { $0 + ($1.template?.slides ?? 1) } ?? 0) + 1
                    CarouselCuts(slides: slides, slideWidth: size.width / CGFloat(slides), height: size.height, firstNumber: first)
                }
            }
            .frame(width: size.width, height: size.height)
            // La sombra, solo alrededor del lienzo: sin agruparlo, SwiftUI se la pone a cada foto.
            .compositingGroup()
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            // La pastilla de la casilla elegida (si tiene foto), sobre ella.
            .overlay(alignment: .topLeading) {
                if let cell = collage.selectedCell, row.template.cells.indices.contains(cell),
                   item.photos.indices.contains(cell), item.photos[cell] != nil {
                    let shape = row.template.cells[cell]
                    let polygon = shape.polygon.map { CollageRenderer.polygonInPixels($0, canvas: canvas, imageAreaTop: titleH, gap: opts.gap) }
                    let r = Self.pixelRect(shape, polygon: polygon, canvas: canvas, titleH: titleH, gap: opts.gap,
                                           edge: row.template.overlap ? opts.gap * 2 : nil)
                    CollageCellToolbar(ref: CollageCellRef(item: index, cell: cell),
                                       rect: CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale),
                                       canvasHeight: size.height)
                        .frame(width: size.width, height: size.height, alignment: .topLeading)
                }
            }
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        // Borrar quita la foto de la casilla elegida (si el foco no lo tiene la lista).
        .onDeleteCommand {
            guard !collage.listFocused else { return }
            collage.removeSelectedPhoto()
        }
    }

    /// Una casilla en su sitio, con su forma (rectángulo, círculo, polígono o girada).
    @ViewBuilder
    private func cellView(_ cell: Int, shape: CollageCell, canvas: PixelSize, titleH: Double, opts: CollageOptions, scale: CGFloat) -> some View {
        let polygon = shape.polygon.map { CollageRenderer.polygonInPixels($0, canvas: canvas, imageAreaTop: titleH, gap: opts.gap) }
        let edge: Double? = row.template.overlap ? opts.gap * 2 : nil
        let pixelRect = Self.pixelRect(shape, polygon: polygon, canvas: canvas, titleH: titleH, gap: opts.gap, edge: edge)
        let rect = CGRect(x: pixelRect.minX * scale, y: pixelRect.minY * scale, width: pixelRect.width * scale, height: pixelRect.height * scale)
        let localPolygon = polygon?.map { CGPoint(x: ($0.x - pixelRect.minX) * scale, y: ($0.y - pixelRect.minY) * scale) }
        let ref = CollageCellRef(item: index, cell: cell)
        let photo = item.photos.indices.contains(cell) ? item.photos[cell] : nil
        let selected = collage.selectedCell == cell
        let clip = shape.isCircle ? AnyShape(Circle()) : AnyShape(PolygonShape(points: localPolygon))
        content(cell: cell, photo: photo, size: rect.size, rotation: shape.angle, selected: selected)
            .frame(width: max(1, rect.width), height: max(1, rect.height))
            .clipShape(clip)
            // «Sombra en las fotos», como al generar.
            .shadow(color: .black.opacity(options.shadowOnAll && options.shadowIntensity > 0 ? 0.3 : 0), radius: 3, x: 1.5, y: 1.5)
            .overlay {
                if selected || dropTarget == cell {
                    clip.stroke(Color.accentColor, lineWidth: 3)
                }
            }
            .overlay(alignment: .topTrailing) {
                // La proporción original de la foto, con el ratón encima o elegida.
                if let photo, hovered == cell || selected, let aspect = collage.photoAspect(photo) {
                    AlbumPhotoShapeBadge(aspect: aspect).padding(4)
                }
            }
            .contentShape(clip)
            .onHover { inside in hovered = inside ? cell : (hovered == cell ? nil : hovered) }
            .onTapGesture {
                collage.selectedCell = cell
                collage.cellTapCount += 1
                collage.listFocused = false
                focused = true
            }
            .modifier(CellDragModifier(enabled: photo != nil && !selected, payload: "cell:\(item.id.uuidString):\(cell)", url: photo.flatMap(collage.url(of:))))
            .dropDestination(for: String.self) { items, _ in
                guard let payload = items.first else { return false }
                return handleDrop(payload, on: ref)
            } isTargeted: { inside in dropTarget = inside ? cell : (dropTarget == cell ? nil : dropTarget) }
            .rotationEffect(.degrees(shape.angle))
            .offset(x: rect.minX, y: rect.minY)
    }

    /// Dónde va la casilla en el lienzo (en píxeles), como la coloca el motor: el polígono en su
    /// caja y el círculo en el cuadrado centrado de su celda.
    private static func pixelRect(_ shape: CollageCell, polygon: [CGPoint]?, canvas: PixelSize, titleH: Double, gap: Double, edge: Double?) -> CGRect {
        if let polygon { return CollageRenderer.boundingBox(polygon) }
        let rect = CollageRenderer.cellRect(shape, canvas: canvas, imageAreaTop: titleH, gap: gap, edgePadding: edge)
        return shape.isCircle ? CollageRenderer.squareInside(rect) : rect
    }

    /// Lo de dentro de la casilla: la foto encuadrada (que se mueve si está elegida) o el hueco.
    @ViewBuilder
    private func content(cell: Int, photo: String?, size: CGSize, rotation: Double, selected: Bool) -> some View {
        if let photo, let url = collage.url(of: photo) {
            let ref = CollageCellRef(item: index, cell: cell)
            let focus = row.focusPoints.indices.contains(cell) ? (row.focusPoints[cell] ?? CGPoint(x: 0.5, y: 0.5)) : CGPoint(x: 0.5, y: 0.5)
            CellPhotoView(url: url, focus: focus, size: size, zoom: item.zoom.indices.contains(cell) ? item.zoom[cell] : 1,
                          onFocusChange: selected ? { collage.setFocus($0, at: ref) } : nil, rotation: rotation)
                .simultaneousGesture(selected ? MagnifyGesture()
                    .onChanged { value in
                        let start = zoomStart ?? item.zoom[cell]
                        zoomStart = start
                        collage.setZoom(start * value.magnification, at: ref)
                    }
                    .onEnded { _ in zoomStart = nil } : nil)
        } else {
            ZStack {
                Rectangle().fill(Color.secondary.opacity(0.22))
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: min(28, max(12, min(size.width, size.height) / 4))))
                    .foregroundStyle(.secondary)
            }
            .help("Casilla vacía: suelta aquí una foto de la lista")
        }
    }

    /// Lo que se suelta en una casilla: una foto de la lista o una casilla (de este collage o de otro).
    private func handleDrop(_ payload: String, on ref: CollageCellRef) -> Bool {
        if payload.hasPrefix("list:") {
            collage.drop(String(payload.dropFirst(5)), on: ref)
            return true
        }
        if let from = CollageCellPayload.parse(payload, in: collage.document) {
            collage.swap(from, ref)
            return true
        }
        return false
    }
}

/// Arrastrar una casilla (solo si tiene foto y no está elegida: la elegida se encuadra al arrastrar).
private struct CellDragModifier: ViewModifier {
    let enabled: Bool
    let payload: String
    let url: URL?

    func body(content: Content) -> some View {
        if enabled {
            content.draggable(payload) {
                if let url { ThumbnailView(url: url, maxPixelSize: 200, displaySize: 70) }
            }
        } else {
            content
        }
    }
}

/// Lo que se arrastra desde una casilla: `cell:<id del collage>:<casilla>`.
enum CollageCellPayload {
    static func parse(_ payload: String, in document: CollageDocument?) -> CollageCellRef? {
        let parts = payload.split(separator: ":")
        guard parts.count == 3, parts[0] == "cell", let id = UUID(uuidString: String(parts[1])), let cell = Int(parts[2]),
              let item = document?.collages.firstIndex(where: { $0.id == id }) else { return nil }
        return CollageCellRef(item: item, cell: cell)
    }
}

/// Una fila de tres vistas: la primera a la izquierda, la última a la derecha y la del medio
/// centrada en la fila si cabe; si no, se corre lo justo para no pisar a las de los lados.
struct CenteredRow: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(0, sizes.count - 1))
        return CGSize(width: proposal.width ?? natural, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let y = bounds.midY
        subviews[0].place(at: CGPoint(x: bounds.minX, y: y), anchor: .leading, proposal: ProposedViewSize(sizes[0]))
        subviews[2].place(at: CGPoint(x: bounds.maxX, y: y), anchor: .trailing, proposal: ProposedViewSize(sizes[2]))
        // El centro: en medio, pero sin meterse en las de los lados.
        let lowest = bounds.minX + sizes[0].width + spacing
        let highest = bounds.maxX - sizes[2].width - spacing - sizes[1].width
        let x = min(max(bounds.midX - sizes[1].width / 2, lowest), max(lowest, highest))
        subviews[1].place(at: CGPoint(x: x, y: y), anchor: .leading, proposal: ProposedViewSize(sizes[1]))
    }
}
