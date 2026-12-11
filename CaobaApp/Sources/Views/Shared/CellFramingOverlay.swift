import SwiftUI
import AppKit
import CaobaCore

/// Encuadre de una casilla (álbum y collage): la foto entera en tenue alrededor y la parte que
/// entra, nítida. Arrastrar mueve la foto; la rueda o el pellizco la amplían. Intro o clic fuera
/// guardan; Esc sale sin guardar. El encuadre es el centro de la foto (0-1) y la ampliación sobre
/// lo que llena la casilla, igual en el álbum y en el collage.
struct CellFramingOverlay: View {
    @Environment(AppState.self) private var appState
    /// La foto (`nil` = sin imagen, solo el marco).
    let photo: URL?
    /// La casilla en la vista y el tamaño de la vista entera (el clic fuera acaba).
    let rect: CGRect
    let canvas: CGSize
    let photoAspect: Double
    /// Cómo está al abrir.
    let focus: CGPoint
    let zoom: Double
    let maxZoom: Double
    let onChange: (CGPoint, Double) -> Void
    /// Acabar guardando (Intro o clic fuera).
    let onFinish: () -> Void
    /// Salir sin guardar (Esc): la foto vuelve como estaba.
    let onCancel: () -> Void

    @State private var image: CGImage?
    @State private var current: (focus: CGPoint, zoom: Double)?
    @State private var dragStart: CGPoint?
    @State private var zoomStart: Double?
    @State private var monitor: Any?

    private var state: (focus: CGPoint, zoom: Double) { current ?? (focus, zoom) }

    var body: some View {
        let region = AlbumAutoLayout.visibleRegion(photoAspect: photoAspect, cellAspect: rect.width / max(rect.height, 1),
                                                   focus: state.focus, zoom: state.zoom)
        // Dónde queda la foto entera si la parte visible ocupa justo la casilla.
        let fullFrame = CGRect(x: rect.minX - region.minX / region.width * rect.width,
                               y: rect.minY - region.minY / region.height * rect.height,
                               width: rect.width / region.width, height: rect.height / region.height)
        ZStack(alignment: .topLeading) {
            // Todo el lienzo recoge el clic de fuera para acabar.
            Color.black.opacity(0.25)
                .frame(width: canvas.width, height: canvas.height)
                .contentShape(Rectangle())
                .onTapGesture { onFinish() }
            if let image {
                Image(decorative: image, scale: 1).resizable()
                    .frame(width: fullFrame.width, height: fullFrame.height)
                    .opacity(0.35)
                    .offset(x: fullFrame.minX, y: fullFrame.minY)
                    .allowsHitTesting(false)
                Image(decorative: image, scale: 1).resizable()
                    .frame(width: fullFrame.width, height: fullFrame.height)
                    .offset(x: fullFrame.minX - rect.minX, y: fullFrame.minY - rect.minY)
                    .frame(width: rect.width, height: rect.height, alignment: .topLeading)
                    .clipped()
                    .offset(x: rect.minX, y: rect.minY)
                    .allowsHitTesting(false)
            }
            Rectangle()
                .stroke(Color.accentColor, lineWidth: 2)
                .frame(width: rect.width, height: rect.height)
                .contentShape(Rectangle())
                .offset(x: rect.minX, y: rect.minY)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let start = dragStart ?? state.focus
                            if dragStart == nil { dragStart = start }
                            // Arrastrar la foto a la derecha enseña lo que había a la izquierda.
                            let fx = start.x - value.translation.width / fullFrame.width
                            let fy = start.y - value.translation.height / fullFrame.height
                            update(focus: CGPoint(x: fx, y: fy), zoom: state.zoom)
                        }
                        .onEnded { _ in dragStart = nil }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let start = zoomStart ?? state.zoom
                            if zoomStart == nil { zoomStart = start }
                            update(focus: state.focus, zoom: start * value.magnification)
                        }
                        .onEnded { _ in zoomStart = nil }
                )
            Text("Arrastra para mover · rueda o pellizco para ampliar · Intro o clic fuera para guardar · Esc para cancelar")
                .font(.caption)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
                .fixedSize()
                .position(x: canvas.width / 2, y: canvas.height - 14)
                .allowsHitTesting(false)
        }
        .task(id: photo) {
            guard let photo else { return }
            image = await appState.thumbnails.thumbnail(for: photo, maxPixelSize: 1600)
        }
        .onAppear(perform: installMonitor)
        .onDisappear(perform: removeMonitor)
    }

    /// Guarda el encuadre sin salirse de la foto (el centro se ajusta para que la parte visible quepa).
    private func update(focus: CGPoint, zoom: Double) {
        let z = min(max(zoom, 1), maxZoom)
        let region = AlbumAutoLayout.visibleRegion(photoAspect: photoAspect, cellAspect: rect.width / max(rect.height, 1), focus: focus, zoom: z)
        let clamped = CGPoint(x: region.midX, y: region.midY)
        current = (clamped, z)
        onChange(clamped, z)
    }

    /// Mientras dura el encuadre: la rueda amplía, Intro acaba guardando y Esc sale sin guardar.
    private func installMonitor() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown]) { event in
            if event.type == .keyDown, event.keyCode == 53 {
                onCancel()
                return nil
            }
            // Intro (el del teclado principal o el del numérico).
            if event.type == .keyDown, event.keyCode == 36 || event.keyCode == 76 {
                onFinish()
                return nil
            }
            if event.type == .scrollWheel {
                let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.1
                update(focus: state.focus, zoom: state.zoom * (1 + delta))
                return nil
            }
            return event
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
