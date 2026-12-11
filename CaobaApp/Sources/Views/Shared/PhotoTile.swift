import SwiftUI

/// Una miniatura de las listas de fotos, la misma en todos los módulos: fondo rojo si está fuera
/// (sin usar, desmarcada); borde del color de la app si es la elegida; lupa con el ratón encima
/// para verla en grande; aviso si el fichero no está; puntos de las etiquetas de color de Finder
/// abajo a la izquierda.
///
/// Lo que pasa al pulsarla, el clic derecho y el arrastre los pone quien la usa.
struct PhotoTile: View {
    let url: URL
    /// Lado de la miniatura, en puntos.
    let size: Double
    /// Dentro se ve tal cual; fuera, con fondo rojo.
    let chosen: Bool
    var selected = false
    /// El fichero no está (disco desconectado, fichero movido…).
    var missing = false
    var missingHelp = ""
    /// Punto de «cambios pendientes» (Metadatos).
    var marked = false
    /// Con esto, el círculo del check se puede pulsar para meterla o sacarla, y en las de fuera sale
    /// vacío con el ratón encima (Metadatos, donde pulsar la miniatura elige la ficha).
    var onToggleCheck: (() -> Void)? = nil
    /// Con esto sale la lupa al pasar el ratón.
    var onViewer: (() -> Void)? = nil

    @State private var hovering = false

    var body: some View {
        ThumbnailView(url: url, maxPixelSize: size > 180 ? 640 : (size > 100 ? 400 : 200), displaySize: size)
            .overlay {
                if missing {
                    Image(systemName: "questionmark.folder.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white, .red)
                        .help(missingHelp)
                }
            }
            .overlay(alignment: .topTrailing) { checkMark }
            .overlay(alignment: .topLeading) {
                if marked {
                    Circle().fill(Color.accentColor)
                        .frame(width: 9, height: 9)
                        .overlay(Circle().stroke(.white, lineWidth: 1))
                        .padding(5)
                        .help("Con cambios pendientes")
                }
            }
            // Las etiquetas de color de Finder, abajo a la izquierda.
            .overlay(alignment: .bottomLeading) { FinderTagBadge(url: url) }
            .overlay(alignment: .bottomTrailing) {
                if hovering, let onViewer {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(.black.opacity(0.55), in: Circle())
                        .contentShape(Circle())
                        .onTapGesture { onViewer() }
                        .help("Ver en grande")
                        .padding(3)
                }
            }
            .onHover { hovering = $0 }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 5).fill(chosen ? Color.clear : Color.red.opacity(0.45)))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
    }

    /// El check solo sale donde se puede pulsar (Metadatos): verde en las de dentro y, en las de
    /// fuera, un círculo vacío con el ratón encima, para meterlas.
    @ViewBuilder private var checkMark: some View {
        if let onToggleCheck {
            if chosen || hovering {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(.white, chosen ? Color.green : Color.clear)
                    .shadow(radius: 1)
                    .contentShape(Circle())
                    .onTapGesture { onToggleCheck() }
                    .help(chosen ? "Quitar de la selección" : "Incluir en la selección")
                    .padding(3)
            }
        }
        // Sin `onToggleCheck` no hay check: las de dentro se ven tal cual y las de fuera, en rojo.
    }
}
