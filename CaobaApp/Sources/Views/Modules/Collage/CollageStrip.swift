import SwiftUI
import CaobaCore

/// La fila de abajo: los collages, cada uno dibujado de verdad con su número y su candado, o, en
/// un carrusel, los tramos de seguido con los cortes y el número de cada diapositiva. Pulsar elige
/// el que se ve en grande; arrastrarlo sobre otro cambia el orden; soltar encima una foto de la
/// lista (o de una casilla) la mete en una casilla vacía. Al pasar con algo arrastrado por encima,
/// se abre en grande para soltarlo en la casilla que quieras.
struct CollageStrip: View {
    @Environment(AppState.self) private var appState
    let document: CollageDocument

    @State private var dropTarget: UUID?
    @State private var showAdd = false
    @State private var addFilters = TemplateFilterState()

    /// El del entorno si va dentro de un slideshow; si no, el del módulo Collage de la ventana.
    @Environment(\.collageWorkspace) private var embeddedCollage
    private var collage: CollageWorkspace { embeddedCollage ?? appState.collage }
    /// Lado mayor de cada collage dibujado: de sobra para una fila de unos cientos de puntos.
    private static let side = 700
    /// Lo mismo por diapositiva en el carrusel.
    private static let slideSide = 500

    var body: some View {
        let rows = collage.rows
        let options = document.settings.options
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(document.isCarousel ? "Carrusel" : "Collages").font(.headline)
                Text(verbatim: document.isCarousel ? L("\(document.slideCount) de \(Carousel.maxSlides) diapositivas") : "\(document.collages.count)")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { addFilters = TemplateFilterState(); showAdd = true } label: {
                    Label(document.isCarousel ? "Añadir tramo" : "Añadir collage", systemImage: "plus")
                }
                .controlSize(.small)
                .disabled(document.isCarousel && document.slideCount >= Carousel.maxSlides)
                .popover(isPresented: $showAdd, arrowEdge: .top) { addPicker }
            }
            GeometryReader { geo in
                let height = max(50, geo.size.height - 22)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        if let format = document.carouselFormat {
                            carouselStrip(rows: rows, format: format, options: options, height: height)
                        } else {
                            LazyHStack(alignment: .top, spacing: 12) {
                                ForEach(Array(zip(document.collages.indices, document.collages)), id: \.1.id) { index, item in
                                    if let row = rows.first(where: { $0.id == item.id }) {
                                        tile(row: row, item: item, index: index, options: options, height: height)
                                            .id(item.id)
                                    }
                                }
                            }
                            .padding(.vertical, 4).padding(.horizontal, 3)
                        }
                    }
                    .onChange(of: collage.selectedItem) {
                        guard document.collages.indices.contains(collage.selectedItem) else { return }
                        withAnimation { proxy.scrollTo(document.collages[collage.selectedItem].id, anchor: .center) }
                    }
                }
            }
        }
    }

    /// Un collage de la fila con su número, su candado y el aviso de casillas vacías.
    private func tile(row: CollageRow, item: CollageItem, index: Int, options: CollageOptions, height: CGFloat) -> some View {
        let selected = collage.selectedItem == index
        let content = VStack(spacing: 3) {
            CollageResultView(row: row, options: options, framed: false, side: Self.side)
                .frame(width: height * aspect(of: row, options: options), height: height)
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(selected || dropTarget == item.id ? Color.accentColor : .clear, lineWidth: 3))
                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            HStack(spacing: 3) {
                if item.locked { Image(systemName: "lock.fill").font(.system(size: 9)) }
                if item.isFree { Image(systemName: "rectangle.on.rectangle.angled").font(.system(size: 9)).help("Libre") }
                Text("\(index + 1)").font(.caption2.monospacedDigit())
                if item.placedPhotos.count < item.photos.count {
                    // Casillas vacías: no se generan con foto.
                    Image(systemName: "square.dashed").font(.system(size: 9)).help("Tiene casillas vacías")
                }
            }
            .foregroundStyle(selected ? Color.accentColor : .secondary)
        }
        return withActions(content, row: row, item: item, index: index)
    }

    /// El carrusel de seguido, dibujado de una pieza (para que los cortes sean exactos), con los
    /// cortes y el número de cada diapositiva. Encima, una zona por tramo que recoge el clic, el
    /// arrastre, lo que se suelta y el menú.
    @ViewBuilder
    private func carouselStrip(rows: [CollageRow], format: CarouselFormat, options: CollageOptions, height: CGFloat) -> some View {
        if let combined = Carousel.combine(rows, format: format) {
            let total = combined.template.slides ?? 1
            let slideWidth = height * CGFloat(format.aspect.width) / CGFloat(format.aspect.height)
            ZStack(alignment: .topLeading) {
                CollageResultView(row: combined, options: CarouselPreviewOptions.make(options, format: format, slides: total),
                                  framed: false, side: Self.slideSide * total)
                CarouselCuts(slides: total, slideWidth: slideWidth, height: height)
                HStack(spacing: 0) {
                    ForEach(Array(zip(document.collages.indices, document.collages)), id: \.1.id) { index, item in
                        if let row = rows.first(where: { $0.id == item.id }) {
                            segment(row: row, item: item, index: index, width: slideWidth * CGFloat(row.template.slides ?? 1), height: height)
                                .id(item.id)
                        }
                    }
                }
            }
            .frame(width: slideWidth * CGFloat(total), height: height)
            .padding(.vertical, 4)
        } else {
            Text("Pulsa fotos de la lista, «Todas» o «Componer…» para empezar el carrusel.")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// La zona de un tramo sobre el carrusel dibujado: borde si está elegido y su candado.
    private func segment(row: CollageRow, item: CollageItem, index: Int, width: CGFloat, height: CGFloat) -> some View {
        let selected = collage.selectedItem == index
        let content = Color.clear
            .frame(width: width, height: height)
            .overlay(Rectangle().strokeBorder(selected || dropTarget == item.id ? Color.accentColor : .clear, lineWidth: 3))
            .overlay(alignment: .bottomTrailing) {
                // Candado y libre, cada uno con su icono.
                HStack(spacing: 3) {
                    if item.isFree { Image(systemName: "rectangle.on.rectangle.angled").help("Libre") }
                    if item.locked { Image(systemName: "lock.fill") }
                }
                .font(.system(size: 10)).foregroundStyle(.white)
                .padding(4)
                .background(.black.opacity(item.locked || item.isFree ? 0.55 : 0), in: Capsule())
                .padding(5)
            }
        return withActions(content, row: row, item: item, index: index)
    }

    /// Clic para verlo en grande, menú, arrastrar para reordenar y soltar encima.
    private func withActions(_ content: some View, row: CollageRow, item: CollageItem, index: Int) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture {
                collage.selectedItem = index
                collage.selectedCell = nil
            }
            .contextMenu {
                Button(item.locked ? "Quitar candado" : "Poner candado") { collage.setLocked(!item.locked, item: index) }
                CollageSplitMenu(document: document, item: item, index: index)
                if !document.isCarousel {
                    Button("Generar solo este") { collage.generate(only: index) }
                        .disabled(item.placedPhotos.isEmpty || appState.jobRunner.isBusy)
                }
                Divider()
                Button(document.isCarousel ? "Quitar tramo" : "Quitar collage", role: .destructive) { collage.removeCollage(at: index) }
            }
            .help("Clic para verlo en grande; arrastra para cambiar el orden; suelta encima una foto para meterla en una casilla vacía")
            .draggable(item.id.uuidString) { TemplateView(template: row.template).frame(height: 60) }
            .dropDestination(for: String.self) { items, _ in
                guard let payload = items.first else { return false }
                return handleDrop(payload, on: index, id: item.id)
            } isTargeted: { inside in
                dropTarget = inside ? item.id : (dropTarget == item.id ? nil : dropTarget)
                // Con algo encima un momento, se abre en grande para soltarlo en una casilla concreta.
                guard inside else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(700))
                    if dropTarget == item.id, let i = document.collages.firstIndex(where: { $0.id == item.id }) {
                        collage.selectedItem = i
                    }
                }
            }
    }

    /// Ancho entre alto del collage tal como sale, título incluido.
    private func aspect(of row: CollageRow, options: CollageOptions) -> CGFloat {
        let base = row.template.canvasSize(longestSide: 1000)
        let title = CollageRenderer.titleHeight(for: base, title: options.title)
        return CGFloat(base.width) / (CGFloat(base.height) + CGFloat(title))
    }

    /// Lo que se suelta encima de un collage de la fila: otro collage (cambia el orden), una foto
    /// de la lista o una casilla. Las fotos entran en la primera casilla vacía (en un libre, en un
    /// marco nuevo); si no hay, ver `CollageWorkspace.addToCollage`.
    private func handleDrop(_ payload: String, on index: Int, id: UUID) -> Bool {
        dropTarget = nil
        if let moved = UUID(uuidString: payload) {
            guard moved != id else { return false }
            collage.moveCollage(moved, onto: id)
            return true
        }
        let empty = document.collages[index].photos.firstIndex(where: { $0 == nil })
        if payload.hasPrefix("list:") {
            collage.addToCollage(String(payload.dropFirst(5)), item: index)
            return true
        }
        if let from = CollageCellPayload.parse(payload, in: document), let empty {
            collage.swap(from, CollageCellRef(item: index, cell: empty))
            return true
        }
        return false
    }

    /// Elegir la plantilla del collage nuevo (vacío, detrás del que se ve). En un carrusel, los
    /// tramos de su formato que caben en lo que queda hasta 10 diapositivas.
    private var addPicker: some View {
        let templates: [CollageTemplate]
        if let format = document.carouselFormat {
            let free = Carousel.maxSlides - document.slideCount
            templates = CarouselTemplates.templates(for: format).filter { ($0.slides ?? 1) <= free }
        } else {
            templates = CollageTemplates.filter(photos: addFilters.photos, aspectLabel: addFilters.aspect, includeOverlap: collage.includesOverlap, type: addFilters.type)
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text(document.isCarousel ? "Añadir tramo" : "Añadir collage").font(.headline)
            Text("Entra vacío detrás del que se ve; luego suelta fotos en sus casillas.")
                .font(.caption).foregroundStyle(.secondary)
            if !document.isCarousel { TemplateFilters(filters: $addFilters) }
            TemplatePicker(templates: templates, markUnfittable: document.fitGap != nil) { template in
                collage.addCollage(template)
                showAdd = false
            }
            .frame(height: 340)
        }
        .padding(14)
        .frame(width: 520)
    }
}

/// «Dividir» un tramo de varias diapositivas: un submenú con las formas de partirlo («1 + 2»…).
/// No sale en un collage ni en un tramo de una diapositiva.
struct CollageSplitMenu: View {
    @Environment(AppState.self) private var appState
    let document: CollageDocument
    let item: CollageItem
    let index: Int

    @Environment(\.collageWorkspace) private var embeddedCollage
    private var collage: CollageWorkspace { embeddedCollage ?? appState.collage }

    var body: some View {
        if document.isCarousel, let slides = item.template?.slides, slides > 1 {
            Menu {
                ForEach(CollageDocument.splitOptions(slides: slides), id: \.self) { parts in
                    Button(CollageWorkspace.splitLabel(parts)) { collage.splitCollage(at: index, into: parts) }
                }
            } label: {
                Label("Dividir", systemImage: "rectangle.split.3x1")
            }
            .help("Parte el tramo en tramos más cortos: cada foto va al que cae y cada uno toma la plantilla que mejor le encaja")
        }
    }
}
