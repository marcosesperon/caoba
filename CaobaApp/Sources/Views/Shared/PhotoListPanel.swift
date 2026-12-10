import SwiftUI
import CaobaCore

/// Lo que necesita la lista de fotos de la izquierda, la misma en Álbum y en Collage: su lista
/// propia (cargada de una carpeta, de una etiqueta de Finder o arrastrada desde Finder), qué fotos
/// se usan y qué hacer al pulsarlas. Cada módulo la cumple con su modelo (`AlbumWorkspace`,
/// `CollageWorkspace`).
@MainActor
protocol PhotoListModel: AnyObject {
    /// La lista tal como se ve (ordenada por nombre o por fecha).
    var photoList: [String] { get }
    /// Las fotos que están en uso (en el álbum o en algún collage).
    var usedPhotos: Set<String> { get }
    /// De dónde sale la lista, para la cabecera.
    var listOrigin: AlbumListOrigin? { get }
    var listFollowsFolder: Bool { get }
    var listSortByDate: Bool { get }
    /// Fotos de la lista cuyo fichero no se encuentra.
    var missingPhotos: Set<String> { get }
    /// La foto de la casilla elegida (para marcarla y llevar la lista hasta ella).
    var selectedPhoto: String? { get }
    /// Sube cada vez que se pulsa una casilla: la lista va hasta su foto.
    var cellTapCount: Int { get }
    /// La lista tiene el foco (Borrar es para ella y no para la casilla).
    var listFocused: Bool { get set }
    /// Hay algo en marcha (análisis, reparto): la prueba de arranque espera a que acabe.
    var isListBusy: Bool { get }

    func url(of photo: String) -> URL?
    /// Pulsar una foto: si no está en uso, la mete; si lo está, lleva a su casilla.
    func pick(_ photo: String)
    /// Meter o sacar una foto (clic derecho, Borrar y el visor).
    func toggle(_ photo: String)
    /// «Todas» o «Ninguna».
    func toggleAll()
    func removeFromList(_ photos: [String])
    func clearList()
    func followSessionJPG()
    func sortList(byDate: Bool)

    // Para el diálogo de cargar.
    func photos(inFolder folder: URL) -> [String]
    func tags(inFolder folder: URL) -> [FinderTag]
    func photos(inFolder folder: URL, tag: String) -> [String]
    func outsideSession(_ urls: [URL]) -> [URL]
    func importFiles(_ urls: [URL], copy: Bool) -> [String]
    func addToList(_ photos: [String], replace: Bool, include: Bool, origin: AlbumListOrigin)

    /// La lista va en el orden guardado (hecho a mano), ni por nombre ni por fecha.
    var listSortManual: Bool { get }
    /// La lista de un slideshow de Fotos: lo de la lista entra en el vídeo salvo lo quitado. No
    /// hay «Todas o ninguna», Borrar la quita de la lista (no del vídeo) y al cargar fotos no se
    /// pregunta si meterlas. Las marcas son las mismas (check verde, fondo rojo).
    var listIsVideo: Bool { get }
}

extension PhotoListModel {
    var listSortManual: Bool { false }
    var listIsVideo: Bool { false }
}

/// Los textos que cambian entre Álbum y Collage.
struct PhotoListTexts {
    var title: LocalizedStringKey
    /// «12 de 40 en el álbum · JPG de la sesión».
    var count: (Int, Int, String) -> String
    var hint: LocalizedStringKey
    var include: LocalizedStringKey
    var exclude: LocalizedStringKey
    /// La casilla del visor y la del diálogo de cargar.
    var viewerToggle: LocalizedStringKey
    var loadInclude: LocalizedStringKey
    var copyHelp: LocalizedStringKey
    /// Para capturas: `--state <clave>=N` pulsa la foto N de la lista al arrancar.
    var launchPickKey: String

    @MainActor static let album = PhotoListTexts(
        title: "Fotos del álbum",
        count: { L("\($0) de \($1) en el álbum · \($2)") },
        hint: "Pulsa una foto para meterla o ir a su casilla; arrástrala a una casilla para ponerla ahí o a un pliego para añadírsela",
        include: "Meter en el álbum", exclude: "Quitar del álbum",
        viewerToggle: "En el álbum", loadInclude: "Meterlas también en el álbum",
        copyHelp: "Se copian a la carpeta del álbum: siguen ahí aunque desconectes el disco de origen.",
        launchPickKey: "album.listpick")

    @MainActor static let collage = PhotoListTexts(
        title: "Fotos del collage",
        count: { L("\($0) de \($1) en los collages · \($2)") },
        hint: "Pulsa una foto para meterla o ir a su casilla; arrástrala a una casilla para ponerla ahí",
        include: "Meter en los collages", exclude: "Quitar de los collages",
        viewerToggle: "En los collages", loadInclude: "Meterlas también en los collages",
        copyHelp: "Se copian a la carpeta del collage: siguen ahí aunque desconectes el disco de origen.",
        launchPickKey: "collage.listpick")

    @MainActor static let slideshow = PhotoListTexts(
        title: "Fotos del vídeo",
        count: { L("\($0) de \($1) en el vídeo · \($2)") },
        hint: "Pulsa una foto para ir a su frame, o para volver a meterla en el vídeo si está en rojo; Borrar la quita de la lista.",
        include: "Meter en el vídeo", exclude: "Quitar del vídeo",
        viewerToggle: "En el vídeo", loadInclude: "Meterlas también en el vídeo",
        copyHelp: "Se copian a la carpeta del slideshow: siguen ahí aunque desconectes el disco de origen.",
        launchPickKey: "slideshow.listpick")

    @MainActor static let slideshowCollages = PhotoListTexts(
        title: "Fotos del vídeo",
        count: { L("\($0) de \($1) en los collages · \($2)") },
        hint: "Pulsa una foto para meterla o ir a su casilla; arrástrala a una casilla para ponerla ahí",
        include: "Meter en los collages", exclude: "Quitar de los collages",
        viewerToggle: "En los collages", loadInclude: "Meterlas también en los collages",
        copyHelp: "Se copian a la carpeta del slideshow: siguen ahí aunque desconectes el disco de origen.",
        launchPickKey: "slideshow.listpick")

    @MainActor static let carousel = PhotoListTexts(
        title: "Fotos del carrusel",
        count: { L("\($0) de \($1) en el carrusel · \($2)") },
        hint: "Pulsa una foto para meterla o ir a su casilla; arrástrala a una casilla para ponerla ahí",
        include: "Meter en el carrusel", exclude: "Quitar del carrusel",
        viewerToggle: "En el carrusel", loadInclude: "Meterlas también en el carrusel",
        copyHelp: "Se copian a la carpeta del collage: siguen ahí aunque desconectes el disco de origen.",
        launchPickKey: "collage.listpick")
}

/// Todas las fotos de la lista: las que están en uso con un check verde y las demás con el
/// fondo rojo. Pulsar una de fuera la mete; pulsar una en uso lleva a su casilla. Borrar o el
/// clic derecho la sacan. Se arrastran a una casilla (`list:<foto>`). Abajo, el tamaño de las
/// miniaturas, como en Finder.
struct PhotoListPanel<Model: PhotoListModel & Observable>: View {
    @Environment(AppState.self) private var appState
    let model: Model
    let texts: PhotoListTexts
    /// Foto abierta en grande (con la lupa de la esquina de la miniatura).
    @State private var viewerTarget: PhotoViewerTarget?
    /// Miniatura con el ratón encima, para enseñar la lupa.
    @State private var hovered: String?
    /// Tamaño de las miniaturas (pt), con el control de abajo. Se recuerda (el mismo en los dos módulos).
    @AppStorage("album.thumbSize") private var thumbSize = 70.0
    static var thumbSizes: ClosedRange<Double> { 50.0...300.0 }
    /// Foto elegida en la lista (pulsando en ella): con la tecla Borrar sale.
    @State private var listSelected: String?
    @FocusState private var listFocused: Bool
    /// Lo que se va a cargar en la lista (abre el diálogo).
    @State private var pendingLoad: PhotoPendingLoad?
    /// Se están arrastrando ficheros desde Finder sobre la lista.
    @State private var finderTargeted = false

    var body: some View {
        let used = model.usedPhotos
        let list = model.photoList
        let usedCount = list.filter(used.contains).count
        let files = Dictionary(appState.files.enumerated().map { ($1.name, (index: $0, url: $1.url)) }, uniquingKeysWith: { a, _ in a })
        let selectedPhoto = model.selectedPhoto
        // Los botones de la cabecera: cargar, ordenar y todas o ninguna.
        let controls = HStack {
                // De dónde salen las fotos de la lista: cargar, volver a los JPG o vaciar.
                Menu {
                    Button("Cargar las fotos con la etiqueta…") { pendingLoad = PhotoPendingLoad(mode: .tag) }
                    Button("Cargar una carpeta…") { pendingLoad = PhotoPendingLoad(mode: .folder) }
                    Divider()
                    Button("Volver a los JPG de la sesión") { model.followSessionJPG() }
                        .disabled(model.listFollowsFolder)
                    Button("Vaciar la lista") { model.clearList() }
                        .disabled(list.isEmpty)
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Cargar fotos en la lista (una etiqueta de Finder o una carpeta), volver a los JPG de la sesión o vaciarla. También puedes arrastrar fotos desde Finder.")
                Menu {
                    // Cómo se ve la lista (no cambia el orden de lo montado).
                    // En orden manual (el Slideshow, tras mover fotos en el timeline) no va marcada ninguna.
                    let byDate = model.listSortByDate, manual = model.listSortManual
                    Button { model.sortList(byDate: false) } label: { Label("Ordenar por nombre", systemImage: byDate || manual ? "" : "checkmark") }
                    Button { model.sortList(byDate: true) } label: { Label("Ordenar por fecha de disparo", systemImage: byDate && !manual ? "checkmark" : "") }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(list.isEmpty)
                .help("Cómo se ordena la lista: por nombre o por fecha de disparo")
                if !model.listIsVideo {
                    Button(usedCount == list.count && !list.isEmpty ? "Ninguna" : "Todas") { model.toggleAll() }
                        .controlSize(.small)
                        .fixedSize()
                        .disabled(list.isEmpty)
                }
        }
        VStack(alignment: .leading, spacing: 6) {
            // Si el título no cabe en una línea junto a los botones, va arriba y los botones debajo.
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(texts.title).font(.headline).lineLimit(1).fixedSize()
                    Spacer()
                    controls
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(texts.title).font(.headline)
                    HStack {
                        controls
                        Spacer()
                    }
                }
            }
            HStack(spacing: 4) {
                Text(verbatim: texts.count(usedCount, list.count, originText(model.listOrigin)))
                // Cargada por una etiqueta de color: su punto, como en Finder.
                if case .tag(_, let color)? = model.listOrigin, color != 0 { FinderTagDot(color: color) }
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(texts.hint)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbSize + 14), spacing: 0)], spacing: 6) {
                        ForEach(list, id: \.self) { name in
                            HStack(spacing: 0) {
                                thumbnail(name, url: files[name]?.url, chosen: used.contains(name),
                                          selected: (listSelected ?? selectedPhoto) == name, viewerIndex: files[name]?.index)
                            }
                            .id(name)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .overlay {
                    if list.isEmpty {
                        Text("La lista está vacía. Carga una etiqueta o una carpeta con el botón de la carpeta, o arrastra fotos desde Finder.")
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .padding()
                    }
                }
                // Ficheros desde Finder: se añaden a la lista (con el diálogo).
                .dropDestination(for: URL.self) { urls, _ in
                    let files = urls.filter(\.isFileURL)
                    guard !files.isEmpty else { return false }
                    pendingLoad = PhotoPendingLoad(mode: .files(files))
                    return true
                } isTargeted: { finderTargeted = $0 }
                .overlay {
                    if finderTargeted {
                        RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 3)
                    }
                }
                // Con una foto en uso elegida en la lista, la tecla Borrar la saca (se queda en la
                // lista; «Quitar de la lista» está en el clic derecho).
                .focusable()
                .focused($listFocused)
                .focusEffectDisabled()
                .onDeleteCommand {
                    guard let photo = listSelected else { return }
                    // En el Slideshow, Borrar la quita de la lista (esté o no en el vídeo).
                    if model.listIsVideo {
                        listSelected = nil
                        model.removeFromList([photo])
                        return
                    }
                    guard model.usedPhotos.contains(photo) else { return }
                    model.toggle(photo)
                }
                // El editor lo mira para saber a quién va la tecla Borrar; y si el editor le quita el
                // foco (al pulsar una casilla), la lista lo suelta.
                .onChange(of: listFocused) { model.listFocused = listFocused }
                .onChange(of: model.listFocused) {
                    if !model.listFocused, listFocused { listFocused = false }
                }
                // Al elegir una casilla, la lista suelta su foto elegida y el foco (así solo queda un
                // borde, el de la foto de la casilla) y se desplaza hasta esa foto.
                .onChange(of: selectedPhoto) {
                    guard let selectedPhoto else { return }
                    // Si la casilla se ha elegido pulsando su foto en la lista, la lista sigue con el
                    // foco (para que Borrar la saque); si no, lo suelta.
                    if selectedPhoto != listSelected {
                        listSelected = nil
                        listFocused = false
                    }
                    scrollToPhoto(selectedPhoto, proxy: proxy)
                }
                // Pulsar otra vez la casilla ya elegida (tras mover la lista a mano) también lleva a su foto.
                .onChange(of: model.cellTapCount) {
                    if let selectedPhoto { scrollToPhoto(selectedPhoto, proxy: proxy) }
                }
            }
            // Abajo a la derecha, el tamaño de las miniaturas (como en Finder).
            HStack(spacing: 6) {
                Spacer()
                Image(systemName: "photo").font(.system(size: 9)).foregroundStyle(.secondary)
                Slider(value: $thumbSize, in: Self.thumbSizes)
                    .controlSize(.mini)
                    .frame(width: 110)
                    .help("Tamaño de las miniaturas")
                Image(systemName: "photo").font(.system(size: 14)).foregroundStyle(.secondary)
            }
        }
        // Para capturas: `--state <clave>=N` pulsa la foto N de la lista (cuando ya no hay nada en marcha).
        .task {
            guard let n = appState.launchState[texts.launchPickKey].flatMap(Int.init) else { return }
            try? await Task.sleep(for: .seconds(6))
            for _ in 0..<60 where model.isListBusy { try? await Task.sleep(for: .milliseconds(250)) }
            let list = model.photoList
            if list.indices.contains(n - 1) { pick(list[n - 1]) }
        }
        .sheet(item: $pendingLoad) { load in
            PhotoLoadSheet(model: model, load: load, texts: texts) { pendingLoad = nil }
        }
        .sheet(item: $viewerTarget) { target in
            // En el visor, la casilla mete o saca la foto.
            PhotoViewerSheet(target: target, inclusion: (texts.viewerToggle,
                                                         { model.usedPhotos.contains($0.name) },
                                                         { model.toggle($0.name) }))
        }
    }

    /// Lleva la lista hasta una foto. La rejilla es perezosa: si la foto está lejos aún no existe
    /// y el primer `scrollTo` puede quedarse corto, así que se repite cuando ya se ha dibujado.
    private func scrollToPhoto(_ name: String, proxy: ScrollViewProxy) {
        Task { @MainActor in
            withAnimation { proxy.scrollTo(name, anchor: .center) }
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation { proxy.scrollTo(name, anchor: .center) }
        }
    }

    /// Una miniatura con sus marcas: el check verde (arriba a la derecha) dice que está en uso y la
    /// lupa (con el ratón encima) abre el visor. Detrás, fondo rojo si no está en uso; con un borde
    /// del color de la app si es la de la casilla seleccionada.
    private func thumbnail(_ name: String, url: URL?, chosen: Bool, selected: Bool, viewerIndex: Int?) -> some View {
        let missing = model.missingPhotos.contains(name)
        return ThumbnailView(url: url ?? folderURL(name), maxPixelSize: thumbSize > 180 ? 640 : (thumbSize > 100 ? 400 : 200), displaySize: thumbSize)
            .overlay {
                // El fichero no está (disco desconectado, fichero movido…).
                if missing {
                    Image(systemName: "questionmark.folder.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white, .red)
                        .help(L("No se encuentra el fichero: \(name)"))
                }
            }
            .overlay(alignment: .topTrailing) {
                // Solo indica que está en uso (verde); las de fuera no llevan nada. No se pulsa.
                if chosen {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.white, Color.green)
                        .shadow(radius: 1)
                        .padding(3)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if hovered == name, let viewerIndex {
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
            .onHover { inside in hovered = inside ? name : (hovered == name ? nil : hovered) }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 5).fill(chosen ? Color.clear : Color.red.opacity(0.45)))
            .overlay {
                // La de la casilla seleccionada: borde del color de la app.
                if selected {
                    RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { pick(name) }
            .contextMenu {
                Button(chosen ? texts.exclude : texts.include) { model.toggle(name) }
                Button("Quitar de la lista") { model.removeFromList([name]) }
            }
            .draggable("list:" + name)
            .help(AlbumPhotoRef.displayName(name) == name ? name : "\(AlbumPhotoRef.displayName(name)) · \(name)")
    }

    /// Pulsar una foto: la queda elegida en la lista (para Borrar) y el modelo hace lo suyo.
    private func pick(_ name: String) {
        listSelected = name
        listFocused = true
        model.pick(name)
    }

    /// De dónde sale la lista, para la cabecera.
    private func originText(_ origin: AlbumListOrigin?) -> String {
        switch origin {
        case .sessionJPG?: return L("JPG de la sesión")
        case .folder(let name)?: return L("carpeta «\(name)»")
        case .tag(let tag, _)?: return L("etiqueta «\(tag)»")
        case .manual?: return L("fotos añadidas a mano")
        case .mixed?: return L("varias procedencias")
        case nil: return L("lista vacía")
        }
    }

    private func folderURL(_ name: String) -> URL {
        model.url(of: name) ?? URL(fileURLWithPath: "/").appendingPathComponent(name)
    }
}
