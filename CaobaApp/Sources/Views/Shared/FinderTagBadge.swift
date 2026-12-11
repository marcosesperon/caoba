import SwiftUI
import AppKit

/// Las etiquetas de color de Finder de una foto, como puntos solapados (igual que en Finder).
/// Va abajo a la izquierda de cada miniatura de las listas de fotos (`PhotoTile`).
///
/// Solo enseña: no pone ni quita etiquetas. Las etiquetas sin color no salen y, si la foto no
/// tiene ninguna de color, no se dibuja nada.
struct FinderTagBadge: View {
    let url: URL

    /// Las etiquetas de color de la foto, ya en el orden de Finder.
    @State private var tags: [(name: String, color: Int)] = []
    /// Sube cada vez que la app vuelve a primer plano (para releer lo que se haya cambiado en Finder).
    @State private var refresh = FinderTagRefresh.shared

    var body: some View {
        Group {
            if !tags.isEmpty {
                HStack(spacing: -4) {
                    ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in
                        Circle()
                            .fill(FinderTagDot.color(tag.color))
                            .frame(width: 10, height: 10)
                            // Un borde fino para que los puntos se distingan al solaparse, como en Finder.
                            .overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 1))
                    }
                }
                .shadow(radius: 1)
                .padding(5)
                .help(tags.map(\.name).joined(separator: ", "))
            }
        }
        // Se lee al aparecer, al cambiar de foto y al volver a la app.
        .task(id: TaskKey(url: url, generation: refresh.generation)) { load() }
    }

    private struct TaskKey: Equatable {
        let url: URL
        let generation: Int
    }

    private func load() {
        tags = PhotoListFiles.finderTags(of: url)
            .filter { $0.color != 0 }
            .sorted { FinderTag.finderOrder($0.color) < FinderTag.finderOrder($1.color) }
    }
}

/// Un contador que sube cada vez que CAOBA pasa a primer plano: así las miniaturas que se ven
/// releen sus etiquetas si se han cambiado en Finder mientras tanto.
@MainActor
@Observable
final class FinderTagRefresh {
    static let shared = FinderTagRefresh()

    private(set) var generation = 0

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { FinderTagRefresh.shared.generation += 1 }
        }
    }
}
