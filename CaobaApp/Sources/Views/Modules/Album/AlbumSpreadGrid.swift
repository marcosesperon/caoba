import SwiftUI
import CaobaCore

/// «Todo el álbum»: todos los pliegos en cuadrícula, en el sitio del pliego en grande, para
/// revisar el ritmo (repeticiones, pliegos muy cargados) y reordenar. Cada pliego con su número,
/// sus fotos, el candado y los avisos. Se arrastran para cambiarlos de sitio y se les sueltan
/// fotos; clic elige uno y doble clic vuelve al editor con él.
struct AlbumSpreadGrid: View {
    @Environment(AppState.self) private var appState
    let document: AlbumDocument
    /// Ancho de cada pliego (pt), con el control de abajo, como en Finder. Se recuerda.
    @AppStorage("album.gridSize") private var size = 260.0
    static let sizes = 160.0...520.0
    /// Pliego sobre el que se arrastra algo (para resaltarlo).
    @State private var targeted: Int?

    var body: some View {
        let album = appState.album
        // Peor aviso de ampliación y si hay caras en peligro, por pliego.
        let worst = Dictionary(album.resolutionIssues().map { ($0.spread, $0.level) }, uniquingKeysWith: { a, b in a == .veryLow ? a : b })
        let faces = Set(album.faceIssues().map(\.spread))
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Todo el álbum").font(.headline)
                Text(verbatim: "· \(document.spreads.count) " + L("pliegos") + " · \(document.photos.count) " + L("fotos"))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Arrastra un pliego sobre otro para ponerlo delante · doble clic para editarlo")
                    .font(.caption).foregroundStyle(.secondary)
                Button { album.showAllSpreads = false } label: { Label("Pliego", systemImage: "rectangle.split.2x1") }
                    .controlSize(.small)
                    .help("Volver al pliego en grande")
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: size, maximum: size * 1.4), spacing: 16)], spacing: 16) {
                        ForEach(Array(document.spreads.enumerated()), id: \.element.id) { index, spread in
                            cell(spread, index: index, worst: worst[index], faceRisk: faces.contains(index))
                                .id(spread.id)
                        }
                    }
                    .padding(4)
                }
                .onAppear {
                    if document.spreads.indices.contains(album.selectedSpread) {
                        proxy.scrollTo(document.spreads[album.selectedSpread].id, anchor: .center)
                    }
                }
            }
            // Abajo a la derecha, el tamaño de los pliegos (como en Finder).
            HStack(spacing: 6) {
                Spacer()
                Image(systemName: "rectangle.split.2x1").font(.system(size: 9)).foregroundStyle(.secondary)
                Slider(value: $size, in: Self.sizes)
                    .controlSize(.mini)
                    .frame(width: 120)
                    .help("Tamaño de los pliegos")
                Image(systemName: "rectangle.split.2x1").font(.system(size: 14)).foregroundStyle(.secondary)
            }
        }
    }

    private func cell(_ spread: AlbumSpread, index: Int, worst: AlbumExport.Level?, faceRisk: Bool) -> some View {
        let album = appState.album
        let spec = document.spec.forSpread(spread)
        let full = CGSize(width: spec.spreadSize.width + spec.bleedMM * 2, height: spec.spreadSize.height + spec.bleedMM * 2)
        let selected = index == album.selectedSpread
        let count = spread.photos.count
        let empty = spread.layout.cells.filter { $0.photo == nil }.count
        return VStack(spacing: 4) {
            SpreadCanvas(spec: spec, layout: spread.layout, info: document.info, folder: appState.sourceFolder,
                         showGuides: false, thumbnailSize: size > 300 ? 600 : 320,
                         glued: document.singleSide(ofSpread: index).map { $0 == .left ? AlbumPageSide.right : .left },
                         texts: spread.texts, session: album.photoSession)
                .aspectRatio(full.width / full.height, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if spread.locked {
                        Image(systemName: "lock.fill").font(.caption2)
                            .padding(4).background(.ultraThinMaterial, in: Circle()).padding(4)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 4) {
                        if let worst {
                            Circle().fill(worst == .veryLow ? Color.red : Color.orange)
                                .frame(width: 10, height: 10)
                                .overlay(Circle().stroke(.white, lineWidth: 1))
                                .help("Alguna foto se amplía demasiado en este pliego")
                        }
                        if faceRisk {
                            Image(systemName: "person.crop.circle.badge.exclamationmark")
                                .font(.caption).foregroundStyle(.white, .orange)
                                .help("Hay una cara en el corte o en el lomo")
                        }
                    }
                    .padding(5)
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 6).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
            HStack(spacing: 4) {
                Text(verbatim: "\(index + 1)").fontWeight(.semibold)
                Text(verbatim: "·").foregroundStyle(.secondary)
                Text(count == 1 ? LocalizedStringKey("1 foto") : LocalizedStringKey("\(count) fotos")).foregroundStyle(.secondary)
                // Casillas sin foto (un pliego duplicado o maquetado a mano).
                if empty > 0 {
                    Text(verbatim: "·").foregroundStyle(.secondary)
                    Text(empty == 1 ? LocalizedStringKey("1 vacía") : LocalizedStringKey("\(empty) vacías")).foregroundStyle(.orange)
                }
            }
            .font(.caption)
        }
        .contentShape(Rectangle())
        // Doble clic: a editarlo. Clic: elegirlo.
        .onTapGesture(count: 2) {
            album.selectedSpread = index
            album.showAllSpreads = false
        }
        .onTapGesture { album.selectedSpread = index }
        .modifier(SpreadDropTarget(index: index, targeted: $targeted,
                                   onDrop: { photo in album.dropOnSpread(photo, index: index) },
                                   onSpread: { moved in album.moveSpread(from: moved, to: index) }))
        .draggable(SpreadDropTarget.payload(index))
        .contextMenu {
            Button("Editar este pliego") { album.selectedSpread = index; album.showAllSpreads = false }
            Divider()
            Button("Añadir pliego detrás") { album.selectedSpread = index; album.changeSpreadCount(by: 1) }
            Button("Duplicar pliego") { album.duplicateSpread(index) }
            Button("Vaciar pliego") { album.clearSpread(index) }
                .disabled(spread.layout.cells.isEmpty)
            Button("Quitar pliego") { album.selectedSpread = index; album.changeSpreadCount(by: -1) }
                .disabled(document.spreads.count <= 1)
            Divider()
            Button(spread.locked ? "Quitar candado" : "Poner candado") { album.toggleSpreadLock(index) }
        }
        .disabled(album.isRelayouting)
    }
}
