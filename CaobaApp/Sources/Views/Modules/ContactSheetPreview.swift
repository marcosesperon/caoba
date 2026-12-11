import SwiftUI
import CaobaCore

/// La hoja de contactos tal como saldrá, a escala: las posiciones las calcula el motor
/// (`ContactSheetRenderer.layout`), y encima van el título, los nombres o la numeración, el borde
/// y el logo, con las mismas medidas que al generarla.
///
/// En ella se montan las fotos (la lista pasa a orden manual):
/// - soltar una foto encima de otra la reemplaza: si viene de la hoja, se cambian de sitio; si
///   viene de la lista, la de antes sale de la hoja (sigue en la lista, en rojo);
/// - soltarla entre dos (en el hueco o en la franja del borde de una foto) la mete ahí; si estaba
///   fuera, entra;
/// - pulsar una la marca y la lista va hasta ella;
/// - Borrar o el clic derecho la quitan de la hoja (sigue en la lista, en rojo);
/// - con el ratón encima sale la lupa, que la abre en grande.
struct ContactSheetPreview: View {
    @Environment(AppState.self) private var appState
    let model: ContactSheetWorkspace
    let options: ContactSheetOptions

    /// Foto con el ratón encima (para la lupa).
    @State private var hovered: String?
    @State private var viewerTarget: PhotoViewerTarget?
    /// Tamaño del logo en píxeles (para colocarlo como en la hoja); se lee al cambiar de logo.
    @State private var logo: (url: URL, image: CGImage)?
    @FocusState private var focused: Bool

    /// Margen alrededor de la hoja.
    private static let margin: CGFloat = 12

    var body: some View {
        let photos = model.sheetPhotos
        let aspects = options.layout == .masonry ? photos.map(model.aspect(of:)) : []
        let layout = photos.isEmpty ? nil : try? ContactSheetRenderer.layout(fileCount: photos.count, aspects: aspects, options: options)
        GeometryReader { geo in
            if photos.isEmpty {
                ContentUnavailableView("Hoja vacía", systemImage: "square.grid.3x3",
                                       description: Text("Pulsa fotos de la lista para meterlas en la hoja, o arrástralas aquí."))
                    .frame(width: geo.size.width, height: geo.size.height)
                    .dropDestination(for: String.self) { items, _ in drop(items.first, on: nil, zone: .before) }
            } else if let layout {
                // Cabe a lo ancho; si es más alta que el hueco, se baja con el scroll.
                let width = max(1, CGFloat(layout.canvas.width))
                let scale = min(1.5, max(0.02, (geo.size.width - Self.margin * 2) / width))
                ScrollView(.vertical) {
                    sheet(photos, layout: layout, scale: scale)
                        .padding(Self.margin)
                        .frame(width: geo.size.width)
                }
            } else {
                ContentUnavailableView("La hoja es demasiado grande", systemImage: "exclamationmark.triangle",
                                       description: Text("Pasa de \(ContactSheetOptions.maxDimension) px. Baja la miniatura, cambia las columnas o saca fotos."))
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        // Borrar quita de la hoja la foto marcada (si la lista no tiene el foco).
        .onDeleteCommand {
            guard let photo = model.selectedPhoto else { return }
            model.setInSheet(photo, false)
        }
        // Si la lista coge el foco, la hoja lo suelta (Borrar es para la lista).
        .onChange(of: model.listFocused) {
            if model.listFocused, focused { focused = false }
        }
        .task(id: options.logo?.url) { loadLogo() }
        .sheet(item: $viewerTarget) { target in
            PhotoViewerSheet(target: target, inclusion: ("En la hoja",
                                                         { model.usedPhotos.contains($0.name) },
                                                         { model.toggle($0.name) }))
        }
    }

    // MARK: - La hoja

    private func sheet(_ photos: [String], layout: ContactSheetRenderer.LayoutResult, scale s: CGFloat) -> some View {
        let canvas = CGSize(width: CGFloat(layout.canvas.width) * s, height: CGFloat(layout.canvas.height) * s)
        let textColor = Color(cgColor: options.background.text)
        let viewerIndex = Dictionary(appState.files.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { a, _ in a })
        return ZStack(alignment: .topLeading) {
            Color(cgColor: options.background.fill)
                // Pulsar en un hueco quita la marca; soltar en un hueco lleva la foto al final.
                .contentShape(Rectangle())
                .onTapGesture { select(nil) }
                // En un hueco: entre las dos fotos más cercanas de esa fila (o al final si no hay ninguna).
                .dropDestination(for: String.self) { items, location in
                    let spot = Self.gap(at: CGPoint(x: location.x / s, y: location.y / s), photos: photos, frames: layout.frames)
                    return drop(items.first, on: spot?.photo, zone: spot?.after == true ? .after : .before)
                }
            if options.titleOffset > 0 {
                label(options.title.trimmingCharacters(in: .whitespaces), baseline: ContactSheetOptions.titleHeight - 12,
                      centerX: Double(layout.canvas.width) / 2, width: Double(layout.canvas.width) - 20,
                      fontSize: 18, bold: true, color: textColor, scale: s)
            }
            ForEach(Array(photos.enumerated()), id: \.element) { index, photo in
                cell(photo, index: index, frame: layout.frames[index], scale: s, viewerIndex: viewerIndex[photo])
                if let url = model.url(of: photo), let text = ContactSheetRenderer.label(for: url, index: index, options: options) {
                    let frame = layout.frames[index]
                    label(text, baseline: frame.maxY + 16, centerX: frame.midX, width: frame.width,
                          fontSize: 11, bold: false, color: textColor, scale: s)
                }
            }
            if let logoOptions = options.logo, let logo, logo.url == logoOptions.url,
               let rect = Drawing.logoRect(logoOptions, logoSize: PixelSize(width: logo.image.width, height: logo.image.height), canvas: layout.canvas) {
                Image(decorative: logo.image, scale: 1)
                    .resizable()
                    .frame(width: rect.width * s, height: rect.height * s)
                    .opacity(min(100, max(0, logoOptions.opacity)) / 100)
                    .offset(x: rect.minX * s, y: rect.minY * s)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .clipped()
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
    }

    /// Una foto en su sitio: entera centrada (rejilla «Entera») o rellenando la celda.
    private func cell(_ photo: String, index: Int, frame: CGRect, scale s: CGFloat, viewerIndex: Int?) -> some View {
        let fills = options.layout == .masonry || options.cropMode == .cover
        let target = fills ? frame : Self.fitted(aspect: model.aspect(of: photo), in: frame)
        let selected = model.selectedPhoto == photo
        return SheetPhoto(url: model.url(of: photo), fills: fills,
                          maxPixelSize: Int(max(target.width, target.height) * s * 2))
            .frame(width: target.width * s, height: target.height * s)
            .clipped()
            .overlay {
                if options.showBorder {
                    Rectangle().strokeBorder(Color(cgColor: options.resolvedBorderColor), lineWidth: max(0.5, options.borderWidth * s))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if hovered == photo, let viewerIndex {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(.black.opacity(0.55), in: Circle())
                        .contentShape(Circle())
                        .onTapGesture { viewerTarget = PhotoViewerTarget(index: viewerIndex) }
                        .help("Ver en grande")
                        .padding(3)
                }
            }
            .overlay {
                if selected { Rectangle().strokeBorder(Color.accentColor, lineWidth: 3) }
            }
            .modifier(SheetDropTarget(width: target.width * s) { payload, zone in drop(payload, on: photo, zone: zone) })
            .contentShape(Rectangle())
            .onHover { inside in hovered = inside ? photo : (hovered == photo ? nil : hovered) }
            .onTapGesture { select(photo) }
            .contextMenu {
                Button("Quitar de la hoja") { model.setInSheet(photo, false) }
            }
            .draggable("sheet:" + photo)
            .help(AlbumPhotoRef.displayName(photo))
            .offset(x: target.minX * s, y: target.minY * s)
    }

    /// Un texto centrado con su línea base donde la pone el motor.
    private func label(_ text: String, baseline: Double, centerX: Double, width: Double,
                       fontSize: Double, bold: Bool, color: Color, scale s: CGFloat) -> some View {
        Text(verbatim: text)
            .font(.system(size: max(1, fontSize * s), weight: bold ? .bold : .regular))
            .foregroundStyle(color)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: max(1, width * s), height: fontSize * 1.3 * s, alignment: .top)
            // La parte de arriba de las letras queda casi una vez el tamaño por encima de la base.
            .offset(x: (centerX - width / 2) * s, y: (baseline - fontSize * 0.95) * s)
            .allowsHitTesting(false)
    }

    // MARK: - Acciones

    private func select(_ photo: String?) {
        focused = true
        model.listFocused = false
        model.mark(photo)
    }

    /// Lo soltado en la hoja: una foto de la lista (`list:<ruta>`) o de la propia hoja
    /// (`sheet:<ruta>`). Encima de `target` la reemplaza; a un lado, la mete ahí; sin `target`, al final.
    private func drop(_ payload: String?, on target: String?, zone: SheetDropZone) -> Bool {
        guard let payload else { return false }
        let photo: String
        let fromSheet: Bool
        if payload.hasPrefix("list:") { photo = String(payload.dropFirst(5)); fromSheet = false }
        else if payload.hasPrefix("sheet:") { photo = String(payload.dropFirst(6)); fromSheet = true }
        else { return false }
        guard model.photoList.contains(photo) else { return false }
        if zone == .replace, let target {
            model.replace(target, with: photo, fromSheet: fromSheet)
        } else {
            model.move(photo, to: target, after: zone == .after)
        }
        focused = true
        model.listFocused = false
        model.cellTapCount += 1
        return true
    }

    /// El hueco más cercano a un punto de la hoja (en píxeles de la hoja): la foto de esa fila más
    /// cercana en horizontal y a qué lado. `nil` si el punto no cae a la altura de ninguna foto.
    static func gap(at point: CGPoint, photos: [String], frames: [CGRect]) -> (photo: String, after: Bool)? {
        let row = frames.indices.filter { frames[$0].minY - ContactSheetOptions.cellPadding <= point.y && point.y <= frames[$0].maxY + ContactSheetOptions.cellPadding }
        guard let nearest = row.min(by: { abs(frames[$0].midX - point.x) < abs(frames[$1].midX - point.x) }),
              photos.indices.contains(nearest) else { return nil }
        return (photos[nearest], point.x > frames[nearest].midX)
    }

    private func loadLogo() {
        guard let url = options.logo?.url else { logo = nil; return }
        logo = (try? ImageIOHelpers.loadImage(from: url)).map { (url, $0) }
    }

    /// La foto entera dentro de la celda, centrada (como «Entera» en la hoja de verdad).
    static func fitted(aspect: Double, in frame: CGRect) -> CGRect {
        let a = max(0.05, aspect)
        let scale = min(frame.width / a, frame.height)
        let w = (a * scale).rounded(), h = scale.rounded()
        return CGRect(x: frame.midX - w / 2, y: frame.midY - h / 2, width: w, height: h)
    }
}

/// Una foto de la hoja, de la caché de miniaturas, rellenando o encajada en su hueco.
private struct SheetPhoto: View {
    @Environment(AppState.self) private var appState
    let url: URL?
    let fills: Bool
    let maxPixelSize: Int
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: fills ? .fill : .fit)
            }
        }
        .task(id: "\(url?.path ?? "")|\(Self.bucket(maxPixelSize))") {
            guard let url else { image = nil; return }
            image = await appState.thumbnails.thumbnail(for: url, maxPixelSize: Self.bucket(maxPixelSize))
        }
    }

    /// Tamaños de miniatura por escalones, para no pedir una nueva con cada píxel de zoom.
    static func bucket(_ size: Int) -> Int {
        [200, 400, 640, 1024].first { $0 >= size } ?? 1024
    }
}

/// Dónde cae lo soltado sobre una foto de la hoja.
enum SheetDropZone: Equatable {
    /// En la franja izquierda o derecha: entre esta foto y la de al lado.
    case before, after
    /// En el centro: la reemplaza.
    case replace

    /// La franja de los bordes: el 20 % del ancho, como mucho 24 puntos.
    static func at(x: CGFloat, width: CGFloat) -> SheetDropZone {
        let band = min(24, width * 0.2)
        if x < band { return .before }
        if x > width - band { return .after }
        return .replace
    }
}

/// Soltar sobre una foto de la hoja: en el centro se resalta entera (reemplazar); en los bordes
/// sale la barra del lado (meter entre dos).
private struct SheetDropTarget: ViewModifier {
    let width: CGFloat
    let perform: @MainActor (String, SheetDropZone) -> Bool
    @State private var zone: SheetDropZone?

    func body(content: Content) -> some View {
        content
            .onDrop(of: [.text], delegate: SheetDropDelegate(width: width, zone: $zone, perform: perform))
            .overlay {
                if zone == .replace {
                    Rectangle().strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
                        .background(Color.accentColor.opacity(0.2))
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: zone == .after ? .trailing : .leading) {
                if zone == .before || zone == .after {
                    Capsule().fill(Color.accentColor)
                        .frame(width: 4)
                        .padding(.vertical, -2)
                        .offset(x: zone == .after ? 4 : -4)
                        .allowsHitTesting(false)
                }
            }
    }
}

private struct SheetDropDelegate: DropDelegate {
    let width: CGFloat
    @Binding var zone: SheetDropZone?
    let perform: @MainActor (String, SheetDropZone) -> Bool

    func dropEntered(info: DropInfo) { update(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { zone = nil }

    func performDrop(info: DropInfo) -> Bool {
        let dropZone = SheetDropZone.at(x: info.location.x, width: width)
        zone = nil
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? NSString else { return }
            let payload = String(text)
            Task { @MainActor in _ = perform(payload, dropZone) }
        }
        return true
    }

    private func update(_ info: DropInfo) {
        let wanted = SheetDropZone.at(x: info.location.x, width: width)
        if zone != wanted { zone = wanted }
    }
}
