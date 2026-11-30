import SwiftUI
import CaobaCore

/// Una parte del pliego con sus acciones en la fila: una página (o parte de un ⅓-⅔) o el pliego entero.
enum AlbumPillZone: Hashable {
    /// Una página (sus fotos y sus composiciones).
    case page(AlbumPageSide)
    /// El lomo: el pliego entero (composiciones que lo cruzan).
    case spine
}

/// Un atajo de teclado de composición (lo hace la parte activa, como su botón).
struct AlbumPillCommand: Equatable {
    enum Action: Equatable {
        case more, fewer, previous, next, shuffle, fit, templates
    }

    let action: Action
    /// Para que dos pulsaciones seguidas de la misma tecla cuenten como dos.
    let id = UUID()

    /// La orden de una tecla: + / − (también =), [ / ], R, A, T. `nil` si no es ninguna.
    init?(key: String) {
        switch key.lowercased() {
        case "+", "=": action = .more
        case "-", "−": action = .fewer
        case "[": action = .previous
        case "]": action = .next
        case "r": action = .shuffle
        case "a": action = .fit
        case "t": action = .templates
        default: return nil
        }
    }
}

/// Las acciones del pliego en su fila, debajo del pliego (antes iban en pastillas encima):
/// - tras el botón «Pliego»: Añadir texto y el menú División; al final, Plantilla… del pliego entero;
/// - en el centro, en modo pliego (cruza el lomo, hoja entera o libre): cuántas fotos lleva, otras
///   composiciones (‹ › en orden y al azar) y «Ajustar a las fotos»;
/// - en modo páginas (o ⅓-⅔): lo mismo, en una sección por página o parte, cada una con su Plantilla….
/// También hace los atajos de teclado, sobre la página de la casilla elegida o el pliego entero.
struct AlbumSpreadActions: View {
    @Environment(AppState.self) private var appState
    let spreadIndex: Int
    let spread: AlbumSpread
    let spec: AlbumSpec
    /// Página pegada a la tapa en un pliego de una página (no tiene acciones).
    let glued: AlbumPageSide?
    /// Cuánto texto cabe: nombres de las páginas enteros o cortos, «2 fotos» o «2»…
    var density: AlbumRowDensity = .full

    /// Las otras composiciones que se están recorriendo, de qué parte y del pliego cómo estaba.
    @State private var optionsKey = ""
    @State private var options: [Option] = []
    @State private var optionIndex = -1
    /// Parte de la que están abiertas las plantillas (el pliego entero o una página).
    @State private var templatesFor: AlbumPillZone?
    /// Lo que miden las herramientas de la izquierda y cada sección, para que no se pisen.
    @State private var toolsWidth: CGFloat = 0
    @State private var trailingWidth: CGFloat = 0
    @State private var sectionWidths: [AlbumPillZone: CGFloat] = [:]

    enum Option {
        case page(AlbumBlock)
        case layout(AlbumSpreadLayout)
    }

    private var album: AlbumWorkspace { appState.album }
    private var layout: AlbumSpreadLayout { spread.layout }
    /// Pliego en dos partes de distinto ancho (⅓-⅔ o ⅔-⅓): cada parte tiene su sección.
    private var asymmetric: AlbumSpreadDivision? {
        spread.division?.isAsymmetric == true && layout.divisionParts != nil ? spread.division : nil
    }

    var body: some View {
        HStack(spacing: 10) {
            tools
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { toolsWidth = $0 }
            Spacer(minLength: 0)
            // A la derecha, la plantilla del pliego entero.
            templatesButton(for: .spine)
                .buttonStyle(AlbumRowButtonStyle())
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { trailingWidth = $0 }
        }
        .frame(maxWidth: .infinity, minHeight: 26)
        // Cada sección, centrada bajo su página (o bajo el pliego), sin pisar las herramientas
        // ni salirse de la fila.
        .overlay {
            GeometryReader { row in
                let frame = row.frame(in: .global)
                ForEach(Self.zones(of: spread, glued: glued), id: \.self) { zone in
                    section(for: zone)
                        .fixedSize()
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { sectionWidths[zone] = $0 }
                        .position(x: centerX(of: zone, rowFrame: frame), y: row.size.height / 2)
                }
            }
        }
        .disabled(album.isRelayouting)
        // Un atajo de teclado: lo hace la parte activa.
        .onChange(of: album.pillCommand) {
            guard let command = album.pillCommand else { return }
            album.pillCommand = nil
            perform(command.action, on: activeZone)
        }
    }

    /// Las partes con sección en el centro: el pliego entero si cruza el lomo (o es libre o de hoja
    /// entera); si no, sus dos páginas (o partes de un ⅓-⅔); en un pliego de una página, solo esa.
    static func zones(of spread: AlbumSpread, glued: AlbumPageSide?) -> [AlbumPillZone] {
        if let glued { return [.page(glued == .left ? .right : .left)] }
        // De hoja entera (aunque ahora mismo esté en dos páginas o vacío): se maqueta como un solo pliego.
        if !spread.layout.isFree, spread.division == .whole { return [.spine] }
        let asymmetric = spread.division?.isAsymmetric == true && spread.layout.divisionParts != nil
        if case .pages = spread.layout { return [.page(.left), .page(.right)] }
        return asymmetric ? [.page(.left), .page(.right)] : [.spine]
    }

    /// Dónde va el centro de la sección de esa parte (en la fila): bajo el centro de su página o del
    /// pliego en el lienzo de arriba, apartada si pisaría las herramientas o se saldría por la derecha.
    private func centerX(of zone: AlbumPillZone, rowFrame: CGRect) -> CGFloat {
        let width = sectionWidths[zone] ?? 200
        let canvas = album.canvasFrame
        var center = rowFrame.width / 2
        if canvas.width > 0 {
            let g = SpreadGeometry(spec: spec, size: canvas.size)
            let rect: CGRect
            switch zone {
            case .page(let side):
                if let asymmetric {
                    let parts = spec.partRects(asymmetric)
                    rect = g.rect(side == .left ? parts.left : parts.right)
                } else {
                    rect = g.rect(spec.pageRect(side))
                }
            case .spine: rect = g.trim
            }
            center = canvas.minX + rect.midX - rowFrame.minX
        }
        let lowest = toolsWidth + 10 + width / 2
        let highest = rowFrame.width - trailingWidth - 10 - width / 2
        return max(lowest, min(center, highest))
    }

    /// La parte sobre la que actúan los atajos: la página de la casilla elegida y, si no hay, el
    /// pliego entero.
    private var activeZone: AlbumPillZone {
        if let id = album.selectedCell {
            for side in [AlbumPageSide.left, .right] {
                let cells: [AlbumCell] = {
                    if let parts = layout.divisionParts, asymmetric != nil { return (side == .left ? parts.left : parts.right).cells }
                    if case .pages(let left, let right) = layout { return (side == .left ? left : right)?.cells ?? [] }
                    return []
                }()
                if cells.contains(where: { $0.id == id }) { return .page(side) }
            }
        }
        if let glued { return .page(glued == .left ? .right : .left) }
        return .spine
    }

    /// Lo que hace un atajo en una parte (lo mismo que su botón).
    private func perform(_ action: AlbumPillCommand.Action, on zone: AlbumPillZone) {
        guard !album.isRelayouting else { return }
        switch action {
        case .more: changeCount(zone, by: 1)
        case .fewer: changeCount(zone, by: -1)
        case .previous: browse(-1, zone: zone)
        case .next: browse(1, zone: zone)
        case .shuffle: shuffle(zone: zone)
        case .fit: if !layout.isFree { album.fitToPhotos(forSpread: spreadIndex, place: place(of: zone)) }
        case .templates: if !layout.cells.isEmpty { templatesFor = zone }
        }
    }

    /// Cuántas fotos puede llevar esa parte.
    private func countRange(_ zone: AlbumPillZone) -> ClosedRange<Int> {
        switch zone {
        // Lo que admite el álbum: «Máximo de fotos por pliego» (cada página, la mitad).
        case .page: return (glued != nil ? 1 : 0)...spec.photosPerPage
        case .spine: return 1...spec.photosPerSpread
        }
    }

    /// Una foto más o menos en esa parte (sin salirse de lo que puede llevar).
    private func changeCount(_ zone: AlbumPillZone, by step: Int) {
        guard !layout.isFree else { return }
        let value = cells(of: zone) + step
        guard countRange(zone).contains(value) else { return }
        switch zone {
        case .page(let side): album.setPageCount(value, side: side, forSpread: spreadIndex)
        case .spine: album.setPhotoCount(value, forSpread: spreadIndex)
        }
    }

    // MARK: - Lo de la fila

    /// Tras el botón «Pliego»: Añadir texto y División (la plantilla del pliego va a la derecha).
    private var tools: some View {
        HStack(spacing: 4) {
            Button { album.addText(toPiece: spreadIndex) } label: { Image(systemName: "textformat") }
                .caobaTip(pillTip("Añadir texto", "Una caja de texto en el centro del pliego: doble clic para escribir, arrastra para moverla"))
            if !layout.isFree, glued == nil {
                divisionMenu
            }
        }
        .buttonStyle(AlbumRowButtonStyle())
        .fixedSize()
    }

    /// La sección de una parte: su nombre (si hay dos), − N +, composiciones, ajustar y, en una
    /// página, su Plantilla….
    private func section(for zone: AlbumPillZone) -> some View {
        HStack(spacing: 6) {
            if case .page(let side) = zone {
                Group {
                    switch density {
                    case .full:
                        if side == .left { asymmetric == nil ? Text("Página izquierda") : Text("Parte izquierda") }
                        else { asymmetric == nil ? Text("Página derecha") : Text("Parte derecha") }
                    case .compact:
                        side == .left ? Text("Izq.") : Text("Dcha.")
                    case .minimal:
                        Image(systemName: side == .left ? "rectangle.lefthalf.filled" : "rectangle.righthalf.filled")
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .help(side == .left ? (asymmetric == nil ? "Página izquierda" : "Parte izquierda")
                                    : (asymmetric == nil ? "Página derecha" : "Parte derecha"))
            }
            if !layout.isFree {
                counter(for: zone)
                if density != .minimal { AlbumRowDivider() }
            }
            browser(for: zone)
            if !layout.isFree {
                if density != .minimal { AlbumRowDivider() }
                Button { album.fitToPhotos(forSpread: spreadIndex, place: place(of: zone)) } label: {
                    Image(systemName: "rectangle.arrowtriangle.2.inward")
                }
                .disabled(cells(of: zone) == 0)
                .caobaTip(pillTip("Ajustar a las fotos (A)", spec.keepPrintRatios
                    ? "Coloca las guías para que cada casilla tenga una proporción de copia (2:3, 3:4, 4:5, 5:7 o 1:1) y una foto se adapte para llenar, sin cambiar la rejilla"
                    : "Coloca las guías para que cada casilla tenga la proporción de su foto, sin cambiar la rejilla"))
            }
            // Con «Mantener las proporciones»: estirar para llenar (no en las partes de un ⅓-⅔, que
            // siempre llenan).
            if spec.keepPrintRatios, !layout.isFree, zone == .spine || asymmetric == nil {
                stretchButton(for: zone)
            }
            if case .page = zone { templatesButton(for: zone) }
        }
        .buttonStyle(AlbumRowButtonStyle())
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
    }

    /// «Estirar»: interruptor de esa parte; encendido, se ve resaltado.
    private func stretchButton(for zone: AlbumPillZone) -> some View {
        let place = place(of: zone)
        let on = spec.stretch.contains(place)
        return Button { album.setStretch(!on, place: place, forSpread: spreadIndex) } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .padding(.horizontal, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(on ? Color.accentColor.opacity(0.35) : .clear))
        }
        .disabled(cells(of: zone) == 0)
        .caobaTip(pillTip(on ? "Estirar (encendido)" : "Estirar", zone == .spine
            ? "Llena el pliego entero aunque alguna foto pierda mucho su proporción. Apagado, solo se recorta dentro de un límite y, si no cabe, queda blanco alrededor"
            : "Llena la página entera aunque alguna foto pierda mucho su proporción. Apagado, solo se recorta dentro de un límite y, si no cabe, queda blanco alrededor"))
    }

    /// «Plantilla…» de esa parte, con su selector en un globo.
    private func templatesButton(for zone: AlbumPillZone) -> some View {
        Button { templatesFor = zone } label: { Image(systemName: "square.grid.3x2") }
            .disabled(layout.cells.isEmpty)
            .caobaTip(pillTip("Plantilla… (T)", zone == .spine
                ? "Elige una plantilla de collage para el pliego entero con este número de fotos"
                : "Elige una plantilla de collage para esta página con este número de fotos"))
            .popover(isPresented: Binding(get: { templatesFor == zone }, set: { if !$0 { templatesFor = nil } }), arrowEdge: .top) {
                AlbumTemplatePicker(spread: spread, index: spreadIndex, spec: spec,
                                    single: glued.map { $0 == .left ? .right : .left },
                                    initialPlace: place(of: zone)) { templatesFor = nil }
            }
    }

    /// Menú «División»: cada opción con su icono y una marca en la que tiene el pliego.
    private var divisionMenu: some View {
        // Sin «Automática»: un pliego sin división elegida la decide el reparto, pero en el menú
        // solo se elige una forma concreta.
        let options: [(AlbumSpreadDivision?, LocalizedStringKey, String)] = [
            (.whole, "Hoja entera", "rectangle"),
            (.pages, "Dos páginas iguales (1:1)", "rectangle.split.2x1"),
            (.oneThird, "⅓ a la izquierda, ⅔ a la derecha", "rectangle.leadingthird.inset.filled"),
            (.twoThirds, "⅔ a la izquierda, ⅓ a la derecha", "rectangle.trailingthird.inset.filled"),
        ]
        // El icono del botón es la forma que tiene el pliego: la división elegida o, en automática,
        // la que ha salido (hoja entera si cruza el lomo, dos páginas si no).
        let shown: AlbumSpreadDivision = spread.division ?? {
            if case .pages = layout { return .pages }
            return .whole
        }()
        let icon = options.first { $0.0 == shown }?.2 ?? "rectangle"
        return Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Button { album.setDivision(option.0, forSpread: spreadIndex) } label: {
                    Label(option.1, systemImage: spread.division == option.0 ? "checkmark" : option.2)
                }
            }
        } label: {
            Image(systemName: icon)
        }
        .menuIndicator(.hidden)
        .menuStyle(.borderlessButton)
        .fixedSize()
        .caobaTip(pillTip("División", "Cómo se divide el pliego: hoja entera, dos páginas, o un tercio y dos tercios. Se conserva la composición de ahora si se puede"))
    }

    /// «− N +»: cuántas fotos lleva la página (o el pliego entero, si cruza el lomo).
    private func counter(for zone: AlbumPillZone) -> some View {
        let count = cells(of: zone)
        let range = countRange(zone)
        return HStack(spacing: 4) {
            Button { changeCount(zone, by: -1) } label: { Image(systemName: "minus") }
                .disabled(count <= range.lowerBound)
            // Con poco sitio, solo el número. Siempre el ancho del más largo: los botones no se
            // mueven al ir pulsando.
            if density == .full {
                Text(count == 1 ? LocalizedStringKey("1 foto") : LocalizedStringKey("\(count) fotos"))
                    .font(.caption).monospacedDigit()
                    .fixedWidth(like: Text("\(24) fotos").font(.caption).monospacedDigit())
            } else {
                Text(verbatim: "\(count)")
                    .font(.caption).monospacedDigit()
                    .fixedWidth(like: Text(verbatim: "24").font(.caption).monospacedDigit())
            }
            Button { changeCount(zone, by: 1) } label: { Image(systemName: "plus") }
                .disabled(count >= range.upperBound)
        }
        .caobaTip(pillTip(zone == .spine ? "Fotos del pliego (+ −)" : "Fotos de la página (+ −)", document.autoLayout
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
                .caobaTip(pillTip("Composición anterior ([)", zone == .spine
                    ? "Otras formas de componer este pliego con las mismas fotos, de mejor a peor"
                    : "Otras formas de componer esta página con las mismas fotos, de mejor a peor"))
            Group {
                if browsing {
                    Text(verbatim: "\(optionIndex + 1)/\(options.count)")
                } else {
                    Image(systemName: "square.on.square").foregroundStyle(.secondary)
                }
            }
            .font(.caption).monospacedDigit()
            .fixedWidth(like: Text(verbatim: "24/24").font(.caption).monospacedDigit())
            Button { browse(1, zone: zone) } label: { Image(systemName: "chevron.forward") }
                .caobaTip(pillTip("Composición siguiente (])", zone == .spine
                    ? "Otras formas de componer este pliego con las mismas fotos, de mejor a peor"
                    : "Otras formas de componer esta página con las mismas fotos, de mejor a peor"))
            Button { shuffle(zone: zone) } label: { Image(systemName: "shuffle") }
                .caobaTip(pillTip("Al azar (R)", zone == .spine ? "Otra composición del pliego entero, al azar" : "Otra composición de esta página, al azar"))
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

    /// La lista vale mientras no cambien las fotos, el número de casillas de esa parte, la división,
    /// ni «Mantener las proporciones» o «Estirar» (que cambian qué composiciones valen).
    private func key(for zone: AlbumPillZone) -> String {
        let stretch = spec.stretch.map(\.rawValue).sorted().joined(separator: ",")
        return "\(spread.id)|\(zone)|\(spread.division?.rawValue ?? "auto")|\(spec.keepPrintRatios)|\(stretch)|"
            + spread.photos.joined(separator: "|") + "#\(cells(of: zone))"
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
            // Con «Mantener las proporciones», cada una ya ajustada (como quedará tras el ajuste
            // automático): así no salen dos seguidas que acaban siendo la misma.
            let place: AlbumBlockPlace = side == .left ? .left : .right
            var seen: Set<[Int]> = current.map { [$0] } ?? []
            options = album.pageOptions(forSpread: spreadIndex, side: side)
                .map { spec.keepPrintRatios ? AlbumAutoLayout.printFitted($0, place: place, document: document, spec: spec) ?? $0 : $0 }
                .filter { seen.insert(Self.shape($0.cellRects(in: spec.pageContent(.left), gap: spec.gapMM).map(\.rect))).inserted }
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
            // Con «Mantener las proporciones», ya ajustadas y sin repetidas (ni la que se ve).
            var seen: Set<[Int]> = layout.isFree ? [] : [current]
            options = all
                .map { spec.keepPrintRatios && !$0.isFree ? AlbumAutoLayout.printFitted($0, document: document, spec: spec) ?? $0 : $0 }
                .filter { layout.isFree || seen.insert(Self.shape($0.cellRects(spec).map(\.rect))).inserted }
                .map(Option.layout)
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
        // Con «Mantener las proporciones», después se ajustan las fotos solas (en el mismo paso de
        // deshacer): cada casilla con su proporción de copia, sin cambiar la rejilla.
        if spec.keepPrintRatios, !layout.isFree {
            album.fitToPhotos(forSpread: spreadIndex, place: place(of: zone), recordingUndo: false)
        }
        // Al aplicarla cambian los ids de las casillas, pero no las fotos: la lista sigue valiendo.
        optionsKey = key
    }
}

/// La barra de la casilla elegida: «Igualar», el menú «Casilla» (dividir, fusionar, mover, quitar)
/// y «Encuadrar». Sale encima de la casilla (o debajo, o dentro arriba, si no cabe).
struct AlbumCellToolbar: View {
    @Environment(AppState.self) private var appState
    let cell: UUID
    /// Dónde está la casilla en el lienzo (puntos).
    let rect: CGRect
    /// Alto del lienzo, para no ponerla fuera.
    let canvasHeight: CGFloat
    let spreadIndex: Int
    let layout: AlbumSpreadLayout
    let spec: AlbumSpec
    let onCrop: () -> Void

    var body: some View {
        let album = appState.album
        // Encima de la casilla; si no cabe, debajo; y si tampoco (una casilla de todo el alto),
        // dentro de ella, arriba.
        let y = rect.minY > 34 ? rect.minY - 18 : (rect.maxY + 34 < canvasHeight ? rect.maxY + 18 : rect.minY + 22)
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

/// Un botón de icono de la fila del pliego: sin borde, con el color del texto y un fondo suave al pulsar.
struct AlbumRowButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.primary)
            .frame(minWidth: 20, minHeight: 20)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(configuration.isPressed ? 0.15 : 0)))
            .opacity(isEnabled ? 1 : 0.35)
    }
}

/// Separador fino entre grupos de una sección de la fila.
struct AlbumRowDivider: View {
    var body: some View {
        Rectangle().fill(Color.primary.opacity(0.2)).frame(width: 1, height: 12)
    }
}

/// Separador fino entre grupos de una pastilla.
struct AlbumPillDivider: View {
    var body: some View {
        Rectangle().fill(.white.opacity(0.3)).frame(width: 1, height: 14)
    }
}
