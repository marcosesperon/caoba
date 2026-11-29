import SwiftUI
import CaobaCore

/// Dónde está el ratón sobre el pliego, para saber qué pastilla enseñar.
enum AlbumPillZone: Hashable {
    /// Una página (sus fotos y sus composiciones).
    case page(AlbumPageSide)
    /// El lomo: el pliego entero (composiciones que lo cruzan).
    case spine
}

/// Las pastillas que salen sobre el pliego al pasar el ratón: una por página y otra en el lomo.
/// Cada una con lo que toca a esa parte: cuántas fotos lleva, otras composiciones (‹ › en orden y
/// al azar), «Ajustar a las fotos» y «Plantilla…». Así la fila de abajo no tiene que hacerlo todo.
struct AlbumPagePills: View {
    @Environment(AppState.self) private var appState
    let geometry: SpreadGeometry
    let spreadIndex: Int
    let spread: AlbumSpread
    let spec: AlbumSpec
    /// Página pegada a la tapa en un pliego de una página (no tiene pastilla).
    let glued: AlbumPageSide?
    /// Dónde está el ratón (en puntos del lienzo); `nil` si está fuera.
    let hover: CGPoint?

    /// Las otras composiciones que se están recorriendo, de qué parte y del pliego cómo estaba.
    @State private var optionsKey = ""
    @State private var options: [Option] = []
    @State private var optionIndex = -1
    /// Plantillas abiertas desde una pastilla (la pastilla se queda a la vista mientras).
    @State private var templatesFor: AlbumPillZone?
    /// La pastilla que se ve y lo que mide: mientras el ratón esté encima de ella, se queda,
    /// aunque por debajo pase a otra página (la del pliego entero es ancha y pisa las dos).
    @State private var shownZone: AlbumPillZone?
    @State private var pillSize: CGSize = .zero

    enum Option {
        case page(AlbumBlock)
        case layout(AlbumSpreadLayout)
    }

    private var album: AlbumWorkspace { appState.album }
    private var layout: AlbumSpreadLayout { spread.layout }
    /// Pliego en dos partes de distinto ancho (⅓-⅔ o ⅔-⅓): cada parte tiene su pastilla.
    private var asymmetric: AlbumSpreadDivision? {
        spread.division?.isAsymmetric == true && layout.divisionParts != nil ? spread.division : nil
    }

    private var crossesSpine: Bool {
        if asymmetric != nil { return false }
        if case .full = layout { return true }
        return layout.isFree
    }

    var body: some View {
        // Para capturas: `album.pills=left|right|spine` deja esa pastilla a la vista.
        let forced: AlbumPillZone? = switch appState.launchState["album.pills"] {
        case "left": .page(.left)
        case "right": .page(.right)
        case "spine": .spine
        default: nil
        }
        // La fijada desde la fila del pliego manda (si esa parte existe en el pliego); si no, la del ratón.
        let pinned = album.pinnedPill.flatMap { Self.zones(of: spread, glued: glued).contains($0) ? $0 : nil }
        if let zone = templatesFor ?? forced ?? pinned ?? hoveredZone {
            // La parte a la que afecta, marcada: un marco rojo fino y un velo muy suave.
            let area = area(of: zone)
            Rectangle()
                .fill(Color.accentColor.opacity(0.08))
                .overlay(Rectangle().strokeBorder(Color.accentColor, lineWidth: 2))
                .frame(width: area.width, height: area.height)
                .position(x: area.midX, y: area.midY)
                .allowsHitTesting(false)
            pill(for: zone)
                .fixedSize()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { pillSize = $0 }
                .position(position(of: zone))
                .onChange(of: hover) { shownZone = hoveredZone }
        }
    }

    /// Las partes con pastilla de un pliego: sus dos páginas (o partes de un ⅓-⅔) y el pliego
    /// entero; si cruza el lomo o es libre, solo el pliego entero; si es de una página, solo esa.
    static func zones(of spread: AlbumSpread, glued: AlbumPageSide?) -> [AlbumPillZone] {
        if let glued { return [.page(glued == .left ? .right : .left)] }
        let asymmetric = spread.division?.isAsymmetric == true && spread.layout.divisionParts != nil
        if case .pages = spread.layout { return [.page(.left), .spine, .page(.right)] }
        return asymmetric ? [.page(.left), .spine, .page(.right)] : [.spine]
    }

    /// La pastilla que toca con el ratón donde está: la que ya se ve si está encima de ella; si no,
    /// la de la parte que hay debajo.
    private var hoveredZone: AlbumPillZone? {
        guard let hover else { return nil }
        if let shownZone {
            let center = position(of: shownZone)
            let rect = CGRect(x: center.x - pillSize.width / 2, y: center.y - pillSize.height / 2,
                              width: pillSize.width, height: pillSize.height).insetBy(dx: -10, dy: -10)
            if rect.contains(hover) { return shownZone }
        }
        return zone(at: hover)
    }

    // MARK: - Dónde

    /// La parte del pliego que hay bajo el ratón. Si el pliego cruza el lomo (o es libre), todo es
    /// «lomo»; en uno de una página, la pegada a la tapa no tiene pastilla.
    private func zone(at point: CGPoint) -> AlbumPillZone? {
        let trim = geometry.trim
        guard trim.insetBy(dx: -8, dy: -8).contains(point) else { return nil }
        if crossesSpine { return glued == nil ? .spine : nil }
        // El lomo, con margen a cada lado: la franja del lomo es estrecha (unos 2 cm) y costaba
        // acertar. Así la pastilla del pliego entero sale en el centro, de una mano de ancho.
        let strip = geometry.rect(spec.spineStrip).insetBy(dx: -max(30, trim.width * 0.05), dy: 0)
        if let asymmetric {
            // ⅓-⅔: el lomo (dentro de la parte grande) es del pliego entero; lo demás, de cada parte.
            if strip.contains(CGPoint(x: point.x, y: strip.midY)) { return .spine }
            let boundary = geometry.x(spec.partRects(asymmetric).left.maxX + spec.gapMM / 2)
            return point.x < boundary ? .page(.left) : .page(.right)
        }
        let zone: AlbumPillZone = point.x < strip.minX ? .page(.left) : (point.x > strip.maxX ? .page(.right) : .spine)
        if let glued {
            // Pliego de una página: solo la suya (el lomo no se cruza).
            return zone == .page(glued) || zone == .spine ? .page(glued == .left ? .right : .left) : zone
        }
        return zone
    }

    /// La parte del pliego a la que afecta la pastilla (en puntos del lienzo): su página o el pliego entero.
    private func area(of zone: AlbumPillZone) -> CGRect {
        switch zone {
        case .page(let side):
            if let asymmetric {
                let parts = spec.partRects(asymmetric)
                return geometry.rect(side == .left ? parts.left : parts.right)
            }
            return geometry.rect(spec.pageRect(side))
        case .spine: return geometry.trim
        }
    }

    /// Abajo, en el centro de su página (o del pliego, la del lomo), por dentro del corte.
    private func position(of zone: AlbumPillZone) -> CGPoint {
        let trim = geometry.trim
        switch zone {
        case .page: return CGPoint(x: area(of: zone).midX, y: trim.maxY - 24)
        case .spine: return CGPoint(x: trim.midX, y: trim.maxY - 24)
        }
    }

    // MARK: - La pastilla

    @ViewBuilder
    private func pill(for zone: AlbumPillZone) -> some View {
        HStack(spacing: 8) {
            // Su nombre, para que quede claro a qué afecta.
            Group {
                switch zone {
                case .page(.left): asymmetric == nil ? Text("Página izquierda") : Text("Parte izquierda")
                case .page(.right): asymmetric == nil ? Text("Página derecha") : Text("Parte derecha")
                default: Text("Pliego entero")
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.75))
            AlbumPillDivider()
            if !layout.isFree {
                counter(for: zone)
                AlbumPillDivider()
            }
            browser(for: zone)
            if !layout.isFree {
                AlbumPillDivider()
                Button { album.fitToPhotos(forSpread: spreadIndex, place: place(of: zone)) } label: {
                    Image(systemName: "rectangle.arrowtriangle.2.inward")
                }
                .disabled(cells(of: zone) == 0)
                .caobaTip(pillTip("Ajustar a las fotos", spec.keepPrintRatios
                    ? "Coloca las guías para que cada casilla tenga una proporción de copia (2:3, 3:4, 4:5, 5:7 o 1:1) y una foto se adapte para llenar, sin cambiar la rejilla"
                    : "Coloca las guías para que cada casilla tenga la proporción de su foto, sin cambiar la rejilla"))
            }
            Button { templatesFor = zone } label: { Image(systemName: "square.grid.3x2") }
                .disabled(layout.cells.isEmpty)
                .caobaTip(pillTip("Plantilla…", "Elige una plantilla de collage con este número de fotos"))
                .popover(isPresented: Binding(get: { templatesFor == zone }, set: { if !$0 { templatesFor = nil } }), arrowEdge: .top) {
                    AlbumTemplatePicker(spread: spread, index: spreadIndex, spec: spec,
                                        single: glued.map { $0 == .left ? .right : .left },
                                        initialPlace: place(of: zone)) { templatesFor = nil }
                }
            // La división del pliego: automática, hoja entera, dos páginas, ⅓-⅔ o ⅔-⅓.
            if case .spine = zone, !layout.isFree, glued == nil {
                AlbumPillDivider()
                divisionMenu
            }
        }
        .albumPillStyle()
        .disabled(album.isRelayouting)
    }

    /// Menú «División»: cada opción con su icono y una marca en la que tiene el pliego.
    private var divisionMenu: some View {
        let options: [(AlbumSpreadDivision?, LocalizedStringKey, String)] = [
            (nil, "Automática", "wand.and.stars"),
            (.whole, "Hoja entera", "rectangle"),
            (.pages, "Dos páginas iguales (1:1)", "rectangle.split.2x1"),
            (.oneThird, "⅓ a la izquierda, ⅔ a la derecha", "rectangle.leadingthird.inset.filled"),
            (.twoThirds, "⅔ a la izquierda, ⅓ a la derecha", "rectangle.trailingthird.inset.filled"),
        ]
        let current = options.first { $0.0 == spread.division } ?? options[0]
        return Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button { album.setDivision(option.0, forSpread: spreadIndex) } label: {
                    Label(option.1, systemImage: spread.division == option.0 ? "checkmark" : option.2)
                }
            }
        } label: {
            Image(systemName: current.2)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(minWidth: 22, minHeight: 22)
                .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .menuStyle(.button)
        .buttonStyle(AlbumPillButtonStyle())
        .fixedSize()
        .disabled(layout.cells.isEmpty)
        .caobaTip(pillTip("División", "Cómo se divide el pliego: automática, hoja entera, dos páginas, o un tercio y dos tercios. Se conserva la composición de ahora si se puede"))
    }

    /// «− N +»: cuántas fotos lleva la página (o el pliego entero, si cruza el lomo).
    private func counter(for zone: AlbumPillZone) -> some View {
        let count = cells(of: zone)
        let single = glued != nil
        let range: ClosedRange<Int> = {
            switch zone {
            case .page: return (single ? 1 : 0)...AlbumAutoLayout.maxPerPage
            case .spine: return 1...12
            }
        }()
        let set: (Int) -> Void = { value in
            switch zone {
            case .page(let side): album.setPageCount(value, side: side, forSpread: spreadIndex)
            case .spine: album.setPhotoCount(value, forSpread: spreadIndex)
            }
        }
        return HStack(spacing: 4) {
            Button { set(count - 1) } label: { Image(systemName: "minus") }
                .disabled(count <= range.lowerBound)
            Text(count == 1 ? LocalizedStringKey("1 foto") : LocalizedStringKey("\(count) fotos"))
                .font(.caption).monospacedDigit()
                // Siempre el ancho del más largo: los botones no se mueven al ir pulsando.
                .fixedWidth(like: Text("\(12) fotos").font(.caption).monospacedDigit())
            Button { set(count + 1) } label: { Image(systemName: "plus") }
                .disabled(count >= range.upperBound)
        }
        .caobaTip(pillTip(zone == .spine ? "Fotos del pliego" : "Fotos de la página", document.autoLayout
              ? "Cuántas fotos lleva: el pliego gana o pierde una (de los siguientes o hacia ellos)"
              : "Cuántas fotos lleva: el pliego gana o pierde una casilla"))
    }

    /// ‹ › por sus mejores composiciones (con «2/8» mientras se recorren) y una al azar.
    private func browser(for zone: AlbumPillZone) -> some View {
        let key = key(for: zone)
        let browsing = optionsKey == key && optionIndex >= 0
        let noOptions = cells(of: zone) == 0 && !layout.isFree
        return HStack(spacing: 4) {
            Button { browse(-1, zone: zone) } label: { Image(systemName: "chevron.backward") }
                .caobaTip(pillTip("Composición anterior", zone == .spine
                    ? "Otras formas de componer este pliego con las mismas fotos, de mejor a peor"
                    : "Otras formas de componer esta página con las mismas fotos, de mejor a peor"))
            Group {
                if browsing {
                    Text(verbatim: "\(optionIndex + 1)/\(options.count)")
                } else {
                    Image(systemName: "square.on.square").foregroundStyle(.white.opacity(0.7))
                }
            }
            .font(.caption).monospacedDigit()
            .fixedWidth(like: Text(verbatim: "24/24").font(.caption).monospacedDigit())
            Button { browse(1, zone: zone) } label: { Image(systemName: "chevron.forward") }
                .caobaTip(pillTip("Composición siguiente", zone == .spine
                    ? "Otras formas de componer este pliego con las mismas fotos, de mejor a peor"
                    : "Otras formas de componer esta página con las mismas fotos, de mejor a peor"))
            Button { shuffle(zone: zone) } label: { Image(systemName: "shuffle") }
                .caobaTip(pillTip("Al azar", zone == .spine ? "Otra composición del pliego entero, al azar" : "Otra composición de esta página, al azar"))
        }
        .disabled(noOptions)
    }

    // MARK: - Acciones

    private var document: AlbumDocument { album.document ?? AlbumDocument(typeName: "", spec: spec) }

    /// Casillas de esa parte.
    private func cells(of zone: AlbumPillZone) -> Int {
        switch zone {
        case .page(let side):
            let counts = album.pageCounts(ofSpread: spreadIndex)
            return side == .left ? counts?.left ?? 0 : counts?.right ?? 0
        case .spine:
            return layout.cells.count
        }
    }

    private func place(of zone: AlbumPillZone) -> AlbumBlockPlace {
        switch zone {
        case .page(.left): return .left
        case .page(.right): return .right
        default: return .full
        }
    }

    /// La lista vale mientras no cambien las fotos ni el número de casillas de esa parte.
    private func key(for zone: AlbumPillZone) -> String {
        "\(spread.id)|\(zone)|\(spread.division?.rawValue ?? "auto")|" + spread.photos.joined(separator: "|") + "#\(cells(of: zone))"
    }

    private func loadOptions(for zone: AlbumPillZone) {
        let key = key(for: zone)
        guard optionsKey != key else { return }
        switch zone {
        case .page(let side):
            // Sin la que ya está puesta: así cada clic cambia algo.
            let current: [Int]? = {
                guard case .pages(let left, let right) = layout, let block = side == .left ? left : right else { return nil }
                return Self.shape(block.cellRects(in: spec.pageContent(.left), gap: spec.gapMM).map(\.rect))
            }()
            options = album.pageOptions(forSpread: spreadIndex, side: side)
                .filter { Self.shape($0.cellRects(in: spec.pageContent(.left), gap: spec.gapMM).map(\.rect)) != current }
                .map(Option.page)
        case .spine:
            // Libre: vuelve a una rejilla (cualquiera). Con una división elegida, las que la cumplen;
            // en automática, las que cruzan el lomo. Sin la que ya está puesta.
            let current = Self.shape(layout.cellRects(spec).map(\.rect))
            let all: [AlbumSpreadLayout]
            if layout.isFree {
                all = album.alternatives(forSpread: spreadIndex)
            } else if let division = spread.division {
                all = Array(album.alternatives(forSpread: spreadIndex, limit: 400).filter { $0.fits(division) }.prefix(24))
            } else {
                all = album.spineOptions(forSpread: spreadIndex)
            }
            options = all.filter { layout.isFree || Self.shape($0.cellRects(spec).map(\.rect)) != current }.map(Option.layout)
        }
        optionsKey = key
        optionIndex = -1
    }

    /// Dónde caen las casillas, redondeado a mm: para saber si dos composiciones son la misma.
    private static func shape(_ rects: [CGRect]) -> [Int] {
        rects.flatMap { [$0.minX, $0.minY, $0.width, $0.height].map { Int($0.rounded()) } }
    }

    private func browse(_ step: Int, zone: AlbumPillZone) {
        loadOptions(for: zone)
        guard !options.isEmpty else { return }
        optionIndex = optionIndex < 0 ? (step > 0 ? 0 : options.count - 1) : (optionIndex + step + options.count) % options.count
        apply(options[optionIndex], zone: zone)
    }

    /// Una de las mejores al azar (entre las 8 primeras), distinta de la que se ve.
    private func shuffle(zone: AlbumPillZone) {
        loadOptions(for: zone)
        guard !options.isEmpty else { return }
        let pool = Array(0..<min(8, options.count)).filter { $0 != optionIndex }
        optionIndex = pool.randomElement() ?? 0
        apply(options[optionIndex], zone: zone)
    }

    private func apply(_ option: Option, zone: AlbumPillZone) {
        let key = optionsKey
        switch (option, zone) {
        case (.page(let block), .page(let side)): album.setPage(block, side: side, forSpread: spreadIndex)
        case (.layout(let layout), _): album.setLayout(layout, forSpread: spreadIndex, action: L("Otra composición"))
        default: break
        }
        // Al aplicarla cambian los ids de las casillas, pero no las fotos: la lista sigue valiendo.
        optionsKey = key
    }
}

/// La barra de la casilla elegida: «Igualar», el menú «Casilla» (dividir, fusionar, mover, quitar)
/// y «Encuadrar». Sale encima de la casilla (o debajo, si no cabe).
struct AlbumCellToolbar: View {
    @Environment(AppState.self) private var appState
    let cell: UUID
    /// Dónde está la casilla en el lienzo (puntos).
    let rect: CGRect
    let spreadIndex: Int
    let layout: AlbumSpreadLayout
    let spec: AlbumSpec
    let onCrop: () -> Void

    var body: some View {
        let album = appState.album
        let y = rect.minY > 34 ? rect.minY - 18 : rect.maxY + 18
        HStack(spacing: 8) {
            Button {
                album.setLayout(layout.equalizing(around: cell, spec: spec), forSpread: spreadIndex, action: L("Igualar"))
            } label: { Image(systemName: "equal.square") }
                .caobaTip(pillTip("Igualar", "Reparte a partes iguales la fila o columna de la casilla elegida"))
            Menu {
                AlbumCellMenuItems(cell: cell, spreadIndex: spreadIndex)
            } label: {
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(minWidth: 22, minHeight: 22)
                    .contentShape(Rectangle())
            }
                .menuIndicator(.hidden)
                .menuStyle(.button)
                .buttonStyle(AlbumPillButtonStyle())
                .fixedSize()
                .caobaTip(pillTip("Casilla", "Dividir, fusionar o quitar la casilla elegida (como las celdas de una tabla)"))
            Button(action: onCrop) { Image(systemName: "crop") }
                .caobaTip(pillTip("Encuadrar", "Mueve y amplía la foto dentro de su casilla (también con doble clic)"))
        }
        .albumPillStyle()
        .fixedSize()
        .position(x: rect.midX, y: y)
        .disabled(album.isRelayouting)
    }
}

/// El globo de un botón de pastilla, como los de la fila del pliego: su nombre y, detrás, lo que
/// hace (dos textos ya traducidos).
func pillTip(_ name: LocalizedStringKey, _ detail: LocalizedStringKey) -> Text {
    Text(name).bold() + Text(verbatim: " — ") + Text(detail)
}

// MARK: - Aspecto de las pastillas

/// Las pastillas y la barra de la casilla van sobre las fotos: fondo oscuro e iconos blancos, para
/// que se vean sobre cualquier foto (clara u oscura).
private struct AlbumPillStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .buttonStyle(AlbumPillButtonStyle())
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.78), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
            .environment(\.colorScheme, .dark)
    }
}

extension View {
    func albumPillStyle() -> some View { modifier(AlbumPillStyle()) }
}

/// Un botón de pastilla: icono blanco, más claro al pulsarlo y atenuado si no se puede usar.
struct AlbumPillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(minWidth: 22, minHeight: 22)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(configuration.isPressed ? 0.25 : 0)))
            .opacity(isEnabled ? 1 : 0.35)
    }
}

/// Separador fino entre grupos de una pastilla.
struct AlbumPillDivider: View {
    var body: some View {
        Rectangle().fill(.white.opacity(0.3)).frame(width: 1, height: 14)
    }
}
