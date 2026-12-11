import SwiftUI

/// La lista de fotos a la izquierda y el resto del módulo a la derecha, con un separador que se
/// arrastra para cambiar el ancho de la lista. Empieza con 300 puntos y recuerda lo que se deje
/// (el mismo ancho en todos los módulos que la usan: Contact Sheet, Procesador, Marca de agua,
/// Metadatos y Renombrador).
///
/// Se hace a mano y no con `HSplitView` porque este no respeta el ancho de partida que se le
/// pide: reparte el sitio a su manera y la lista salía casi siempre demasiado ancha.
struct PhotoListSplit<List: View, Content: View>: View {
    @ViewBuilder let list: List
    @ViewBuilder let content: Content

    /// Ancho de la lista, en puntos.
    @AppStorage("photoList.width") private var width = PhotoListSplitMetrics.defaultWidth
    /// El ancho al empezar a arrastrar (el gesto da el desplazamiento desde ahí).
    @State private var dragStart: Double?

    var body: some View {
        GeometryReader { geo in
            // La lista nunca deja al resto con menos de su mínimo.
            let maxWidth = max(PhotoListSplitMetrics.minWidth, geo.size.width - PhotoListSplitMetrics.minContent)
            let listWidth = min(max(width, PhotoListSplitMetrics.minWidth), maxWidth)
            HStack(spacing: 0) {
                list
                    .frame(width: listWidth)
                handle(maxWidth: maxWidth)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// El separador: una raya fina con margen a los lados para cogerla bien.
    private func handle(maxWidth: Double) -> some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1)
            .padding(.horizontal, 6)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let start = dragStart ?? min(max(width, PhotoListSplitMetrics.minWidth), maxWidth)
                        dragStart = start
                        width = min(max(start + value.translation.width, PhotoListSplitMetrics.minWidth), maxWidth)
                    }
                    .onEnded { _ in dragStart = nil }
            )
            // Doble clic: vuelve al ancho de partida.
            .onTapGesture(count: 2) { width = PhotoListSplitMetrics.defaultWidth }
            .help("Arrastra para cambiar el ancho de la lista; doble clic para dejarlo como al principio")
    }
}

/// Medidas de `PhotoListSplit` (fuera del genérico: un tipo genérico no puede tener propiedades estáticas guardadas).
enum PhotoListSplitMetrics {
    static let defaultWidth = 300.0
    static let minWidth = 220.0
    /// Lo mínimo que se deja a la derecha de la lista.
    static let minContent = 420.0
}
