import SwiftUI
import CaobaCore

/// El lienzo de un collage (o tramo) libre, como el pliego libre del álbum: cada foto en un marco
/// suelto. Arrastrar un marco lo mueve y sus tiradores lo estiran, con imán a los bordes, al
/// centro, a los otros marcos y a los cortes de las diapositivas (⌘ para no imantar). Doble clic
/// (o «Encuadrar») abre el encuadre de la foto del marco, como en el álbum (`CellFramingOverlay`). Soltar una foto de la lista en un
/// hueco crea un marco; sobre un marco, cambia su foto. Borrar quita el marco elegido.
struct CollageFreeCanvas: View {
    @Environment(AppState.self) private var appState
    let row: CollageRow
    let item: CollageItem
    let index: Int
    let options: CollageOptions

    /// Marco cuya foto se está encuadrando (doble clic); mientras, el marco no se mueve.
    @State private var framing: Int?
    /// Cómo va quedando el encuadre (se guarda al acabar).
    @State private var framingDraft: (focus: CGPoint, zoom: Double)?
    /// Al empezar a mover o estirar: qué marco y dónde estaba.
    @State private var dragStart: (frame: Int, rect: CGRect)?
    @State private var snapLines = CollageFreeSnap.Lines()
    @State private var dropTarget: Int?
    @FocusState private var focused: Bool

    /// El del entorno si va dentro de un slideshow; si no, el del módulo Collage de la ventana.
    @Environment(\.collageWorkspace) private var embeddedCollage
    private var collage: CollageWorkspace { embeddedCollage ?? appState.collage }
    private static let side = 1000
    /// A cuántos puntos de pantalla se imanta un borde.
    private static let snapPoints = 6.0

    /// Cómo pasar de partes del lienzo a puntos de la vista: tamaño y dónde empieza la zona de fotos.
    private struct Geometry {
        var size: CGSize
        var top: CGFloat
        var areaHeight: CGFloat

        func rect(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX * size.width, y: top + r.minY * areaHeight, width: r.width * size.width, height: r.height * areaHeight)
        }

        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x / size.width, y: (p.y - top) / max(1, areaHeight))
        }
    }

    var body: some View {
        let opts = options.scaled(toLongestSide: Self.side)
        let base = row.template.canvasSize(longestSide: opts.longestSide)
        let titleH = CollageRenderer.titleHeight(for: base, title: opts.title)
        let canvas = PixelSize(width: base.width, height: base.height + Int(titleH))
        let frames = item.free ?? []
        GeometryReader { geo in
            let scale = min(geo.size.width / CGFloat(canvas.width), geo.size.height / CGFloat(canvas.height))
            let size = CGSize(width: CGFloat(canvas.width) * scale, height: CGFloat(canvas.height) * scale)
            let g = Geometry(size: size, top: CGFloat(titleH) * scale, areaHeight: CGFloat(base.height) * scale)
            ZStack(alignment: .topLeading) {
                // El fondo: soltar aquí una foto crea un marco.
                Rectangle().fill(Color(cgColor: opts.background.fill))
                    .contentShape(Rectangle())
                    .onTapGesture { collage.selectedCell = nil; framing = nil }
                    .dropDestination(for: String.self) { items, location in
                        guard let payload = items.first else { return false }
                        return dropOnEmpty(payload, at: g.point(location))
                    }
                // Los marcos, en su orden (el último encima), recortados al lienzo como al generar.
                ZStack(alignment: .topLeading) {
                    ForEach(Array(frames.enumerated()), id: \.element.id) { cell, frame in
                        frameView(cell, frame: frame, g: g)
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()
                // Los cortes de las diapositivas de un tramo de carrusel.
                if let slides = row.template.slides {
                    let first = (collage.document?.collages.prefix(index).reduce(0) { $0 + ($1.template?.slides ?? 1) } ?? 0) + 1
                    CarouselCuts(slides: slides, slideWidth: size.width / CGFloat(slides), height: size.height, firstNumber: first)
                }
                // Encima de todo y sin recortar: el contorno y los tiradores del elegido, y las guías.
                selectionLayer(frames: frames, g: g)
                snapLinesView(g: g)
            }
            .frame(width: size.width, height: size.height)
            // La sombra, solo alrededor del lienzo: sin agruparlo, SwiftUI se la pone a cada foto.
            .compositingGroup()
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            // La pastilla del marco elegido (mientras no se mueve ni se estira).
            .overlay(alignment: .topLeading) {
                if let cell = collage.selectedCell, frames.indices.contains(cell), dragStart == nil, framing == nil {
                    CollageCellToolbar(ref: CollageCellRef(item: index, cell: cell), rect: g.rect(frames[cell].rect),
                                       canvasHeight: size.height, onFrame: { framing = cell }, frame: frames[cell])
                        .frame(width: size.width, height: size.height, alignment: .topLeading)
                }
            }
            // El encuadre de la foto del marco, como en el álbum.
            .overlay(alignment: .topLeading) {
                if let cell = framing, frames.indices.contains(cell), item.photos.indices.contains(cell), let photo = item.photos[cell] {
                    let ref = CollageCellRef(item: index, cell: cell)
                    CellFramingOverlay(photo: collage.url(of: photo), rect: g.rect(frames[cell].rect), canvas: size,
                                       photoAspect: collage.photoAspect(photo) ?? 1.5,
                                       focus: row.focusPoints.indices.contains(cell) ? (row.focusPoints[cell] ?? CGPoint(x: 0.5, y: 0.5)) : CGPoint(x: 0.5, y: 0.5),
                                       zoom: item.zoom.indices.contains(cell) ? item.zoom[cell] : 1, maxZoom: CollageWorkspace.maxZoom,
                                       onChange: { framingDraft = ($0, $1) },
                                       onFinish: {
                                           if let draft = framingDraft { collage.setFraming(focus: draft.focus, zoom: draft.zoom, at: ref) }
                                           framingDraft = nil
                                           framing = nil
                                       },
                                       onCancel: { framingDraft = nil; framing = nil })
                        .frame(width: size.width, height: size.height, alignment: .topLeading)
                }
            }
            .coordinateSpace(name: "freeCanvas")
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onDeleteCommand {
            guard !collage.listFocused else { return }
            collage.removeSelectedFrame()
        }
        .onChange(of: collage.selectedCell) { if collage.selectedCell != framing { framing = nil; framingDraft = nil } }
    }

    // MARK: - Marcos

    private func frameView(_ cell: Int, frame: CollageFreeFrame, g: Geometry) -> some View {
        let rect = g.rect(frame.rect)
        let photo = item.photos.indices.contains(cell) ? item.photos[cell] : nil
        let ref = CollageCellRef(item: index, cell: cell)
        let isFraming = framing == cell
        return content(cell: cell, photo: photo, size: rect.size)
            .frame(width: max(1, rect.width), height: max(1, rect.height))
            .clipped()
            // Marco blanco (si lo lleva) y, con «Sombra en las fotos», sombra (como lo dibuja el motor).
            .padding(frame.framed ? max(2, min(rect.width, rect.height) * 0.02) : 0)
            .background(frame.framed ? Color.white : .clear)
            .shadow(color: .black.opacity(options.shadowIntensity > 0 ? 0.3 : 0), radius: 4, x: 2, y: 2)
            .overlay {
                if dropTarget == cell { Rectangle().stroke(Color.accentColor, lineWidth: 3) }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                guard photo != nil else { return }
                collage.selectedCell = cell
                framing = cell
            }
            .onTapGesture {
                select(cell)
            }
            .gesture(isFraming ? nil : moveGesture(cell, frame: frame, g: g))
            .dropDestination(for: String.self) { items, _ in
                guard let payload = items.first else { return false }
                if payload.hasPrefix("list:") { collage.drop(String(payload.dropFirst(5)), on: ref); return true }
                if let from = CollageCellPayload.parse(payload, in: collage.document) { collage.swap(from, ref); return true }
                return false
            } isTargeted: { inside in dropTarget = inside ? cell : (dropTarget == cell ? nil : dropTarget) }
            .offset(x: rect.minX - (frame.framed ? max(2, min(rect.width, rect.height) * 0.02) : 0),
                    y: rect.minY - (frame.framed ? max(2, min(rect.width, rect.height) * 0.02) : 0))
    }

    /// La foto del marco (se encuadra en `CellFramingOverlay`, con doble clic o «Encuadrar»).
    @ViewBuilder
    private func content(cell: Int, photo: String?, size: CGSize) -> some View {
        if let photo, let url = collage.url(of: photo) {
            let focus = row.focusPoints.indices.contains(cell) ? (row.focusPoints[cell] ?? CGPoint(x: 0.5, y: 0.5)) : CGPoint(x: 0.5, y: 0.5)
            CellPhotoView(url: url, focus: focus, size: size, zoom: item.zoom.indices.contains(cell) ? item.zoom[cell] : 1,
                          onFocusChange: nil)
        } else {
            ZStack {
                Rectangle().fill(Color.secondary.opacity(0.22))
                Image(systemName: "photo.badge.plus").foregroundStyle(.secondary)
            }
        }
    }

    private func select(_ cell: Int) {
        collage.selectedCell = cell
        collage.cellTapCount += 1
        collage.listFocused = false
        focused = true
    }

    // MARK: - Mover y estirar

    private func moveGesture(_ cell: Int, frame: CollageFreeFrame, g: Geometry) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("freeCanvas"))
            .onChanged { value in
                if dragStart?.frame != cell {
                    dragStart = (cell, frame.rect)
                    if collage.selectedCell != cell { select(cell) }
                }
                guard let start = dragStart?.rect else { return }
                var rect = start.offsetBy(dx: value.translation.width / g.size.width, dy: value.translation.height / max(1, g.areaHeight))
                if !NSEvent.modifierFlags.contains(.command) {
                    let snapped = CollageFreeSnap.move(rect, guides: guides(excluding: cell), thresholdX: Self.snapPoints / g.size.width,
                                                       thresholdY: Self.snapPoints / max(1, g.areaHeight))
                    rect = snapped.rect
                    snapLines = snapped.lines
                } else {
                    snapLines = CollageFreeSnap.Lines()
                }
                collage.setFrame(rect, item: index, frame: cell)
            }
            .onEnded { _ in
                dragStart = nil
                snapLines = CollageFreeSnap.Lines()
            }
    }

    /// Las guías del imán: el lienzo, los otros marcos y los cortes.
    private func guides(excluding cell: Int) -> (x: [Double], y: [Double]) {
        let others = (item.free ?? []).enumerated().filter { $0.offset != cell }.map(\.element.rect)
        return CollageFreeSnap.guides(others: others, slides: row.template.slides)
    }

    /// El contorno del marco elegido y sus ocho tiradores (sin recortar al lienzo).
    @ViewBuilder
    private func selectionLayer(frames: [CollageFreeFrame], g: Geometry) -> some View {
        if let cell = collage.selectedCell, frames.indices.contains(cell) {
            let rect = g.rect(frames[cell].rect)
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: framing == cell ? [5, 3] : []))
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .allowsHitTesting(false)
                if framing != cell {
                    ForEach(AlbumFreeHandle.allCases, id: \.self) { handle in
                        let anchor = handle.anchor
                        Rectangle()
                            .fill(Color.white)
                            .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 1.5))
                            .frame(width: 9, height: 9)
                            .contentShape(Rectangle().inset(by: -4))
                            .position(x: rect.minX + rect.width * anchor.x, y: rect.minY + rect.height * anchor.y)
                            .gesture(resizeGesture(cell, handle: handle, frame: frames[cell], g: g))
                    }
                }
            }
        }
    }

    private func resizeGesture(_ cell: Int, handle: AlbumFreeHandle, frame: CollageFreeFrame, g: Geometry) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("freeCanvas"))
            .onChanged { value in
                if dragStart?.frame != cell { dragStart = (cell, frame.rect) }
                guard let start = dragStart?.rect else { return }
                let dx = Int((handle.anchor.x * 2 - 1).rounded()), dy = Int((handle.anchor.y * 2 - 1).rounded())
                let tx = value.translation.width / g.size.width, ty = value.translation.height / max(1, g.areaHeight)
                var minX = start.minX, maxX = start.maxX, minY = start.minY, maxY = start.maxY
                if dx < 0 { minX = min(start.minX + tx, maxX - 0.02) } else if dx > 0 { maxX = max(start.maxX + tx, minX + 0.02) }
                if dy < 0 { minY = min(start.minY + ty, maxY - 0.02) } else if dy > 0 { maxY = max(start.maxY + ty, minY + 0.02) }
                var rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                if !NSEvent.modifierFlags.contains(.command) {
                    let snapped = CollageFreeSnap.resize(rect, dx: dx, dy: dy, guides: guides(excluding: cell),
                                                         thresholdX: Self.snapPoints / g.size.width, thresholdY: Self.snapPoints / max(1, g.areaHeight))
                    rect = snapped.rect
                    snapLines = snapped.lines
                }
                collage.setFrame(rect, item: index, frame: cell)
            }
            .onEnded { _ in
                dragStart = nil
                snapLines = CollageFreeSnap.Lines()
            }
    }

    /// Las líneas del imán mientras se arrastra.
    private func snapLinesView(g: Geometry) -> some View {
        ZStack(alignment: .topLeading) {
            if let x = snapLines.x {
                Rectangle().fill(Color.accentColor).frame(width: 1, height: g.size.height).offset(x: x * g.size.width)
            }
            if let y = snapLines.y {
                Rectangle().fill(Color.accentColor).frame(width: g.size.width, height: 1).offset(y: g.top + y * g.areaHeight)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Soltar

    /// Una foto (de la lista o de otra casilla) soltada en un hueco: marco nuevo ahí.
    private func dropOnEmpty(_ payload: String, at point: CGPoint) -> Bool {
        let photo: String?
        if payload.hasPrefix("list:") {
            photo = String(payload.dropFirst(5))
        } else {
            photo = CollageCellPayload.parse(payload, in: collage.document).flatMap { collage.document?.photo(at: $0) }
        }
        guard let photo else { return false }
        collage.addFrame(photo, item: index, center: point)
        return true
    }
}
