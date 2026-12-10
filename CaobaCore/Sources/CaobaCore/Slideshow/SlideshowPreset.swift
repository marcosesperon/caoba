import Foundation
import CoreGraphics

/// Sección `slideshow` del fichero `.caoba`. Las claves son las de la app
/// antigua (v1) para poder leer sus ficheros; lo nuevo se añade sin romperlas.
public struct SlideshowPreset: Codable, Sendable, Equatable {
    public struct ImageWithDuration: Codable, Sendable, Equatable {
        public var path: String?
        public var duration: Double?
        public init(path: String? = nil, duration: Double? = nil) { self.path = path; self.duration = duration }
    }

    public struct Watermark: Codable, Sendable, Equatable {
        public var path: String?
        public var position: String?
        public var size: Double?
        public var opacity: Double?
        public init(path: String? = nil, position: String? = nil, size: Double? = nil, opacity: Double? = nil) {
            self.path = path; self.position = position; self.size = size; self.opacity = opacity
        }
        /// La app antigua guardaba la opacidad a veces en fracción (0,8) y a veces en porcentaje (80).
        public var opacityPercent: Double? { opacity.map { $0 <= 1 ? $0 * 100 : $0 } }
    }

    public struct Audio: Codable, Sendable, Equatable {
        public var fadeout: Bool?
        public var normalize: Bool?
        /// Nuevo: repetir la lista de pistas si el vídeo es más largo.
        public var loopPlaylist: Bool?
        /// Nuevo: segundos del cruce entre pistas y del fundido final (sin ellos, 3 s).
        public var crossfade: Double?
        public var fadeoutDuration: Double?
        public init(fadeout: Bool? = nil, normalize: Bool? = nil, loopPlaylist: Bool? = nil, crossfade: Double? = nil, fadeoutDuration: Double? = nil) {
            self.fadeout = fadeout; self.normalize = normalize; self.loopPlaylist = loopPlaylist
            self.crossfade = crossfade; self.fadeoutDuration = fadeoutDuration
        }
    }

    public struct MusicTrack: Codable, Sendable, Equatable {
        public var path: String
        /// "auto" o "manual".
        public var mode: String?
        public var startPhoto: Int?
        /// Nuevo: recorte de la canción en segundos.
        public var trimStart: Double?
        public var trimEnd: Double?
        /// Nuevo: inicio en segundos del vídeo (modo "time"). Sustituye a `startPhoto`.
        public var startTime: Double?
        /// Nuevo: segundos de su entrada (cruce con la anterior); sin él, el general.
        public var crossfade: Double?
        public init(path: String, mode: String? = nil, startPhoto: Int? = nil, trimStart: Double? = nil, trimEnd: Double? = nil, startTime: Double? = nil, crossfade: Double? = nil) {
            self.path = path; self.mode = mode; self.startPhoto = startPhoto; self.trimStart = trimStart; self.trimEnd = trimEnd; self.startTime = startTime
            self.crossfade = crossfade
        }
    }

    public struct Points: Codable, Sendable, Equatable {
        public var startFx: Double?, startFy: Double?, startZoom: Double?
        public var endFx: Double?, endFy: Double?, endZoom: Double?
        public var fit: String?
        public var delayPct: Double?

        public init(_ p: KenBurnsPoints) {
            startFx = p.startFocus.x; startFy = p.startFocus.y; startZoom = p.startZoom
            endFx = p.endFocus.x; endFy = p.endFocus.y; endZoom = p.endZoom
            fit = p.fit.rawValue; delayPct = p.delayPercent
        }

        public var kenBurnsPoints: KenBurnsPoints {
            KenBurnsPoints(startFocus: CGPoint(x: startFx ?? 0.5, y: startFy ?? 0.5), startZoom: startZoom ?? 1,
                           endFocus: CGPoint(x: endFx ?? 0.5, y: endFy ?? 0.5), endZoom: endZoom ?? 1,
                           fit: KenBurnsPoints.Fit(rawValue: fit ?? "cover") ?? .cover, delayPercent: delayPct ?? 0)
        }
    }

    public struct KenBurnsSection: Codable, Sendable, Equatable {
        public var intensity: String?
        public var easing: String?
        public var durationPct: Double?
        /// v1: efecto por índice de foto. Nuevo: por nombre de fichero (`byFile`), que no se desalinea al excluir fotos.
        public var perPhoto: [String: String]?
        public var points: [String: Points]?
        public var byFile: [String: String]?
        public var pointsByFile: [String: Points]?
        public init() {}
    }

    public struct FocusPoint: Codable, Sendable, Equatable {
        public var file: String?
        public var fx: Double?
        public var fy: Double?
        public init(file: String? = nil, fx: Double? = nil, fy: Double? = nil) { self.file = file; self.fx = fx; self.fy = fy }
    }

    public struct CollageSection: Codable, Sendable, Equatable {
        public var templateMode: String?
        public var revealDuration: Double?
        public var holdDuration: Double?
        public var bgColor: String?
        public var gap: Double?
        public var borderRadius: Double?
        public var shadowIntensity: Double?
        /// v1: foco por fila ("0", "1"...) con la lista de celdas.
        public var focusPoints: [String: [FocusPoint]]?
        /// Nuevo: identificadores de plantilla en orden (la app antigua no lo guardaba).
        public var sequence: [String]?
        /// Nuevo: "mantener" propio por fila ("0", "1"...), en segundos.
        public var holdByRow: [String: Double]?
        /// Nuevo: ajustes de la hoja «Componer secuencia».
        public var compose: ComposeSettings?
        /// Nuevo: «Mantener las proporciones de las fotos» en los collages.
        public var keepPrintRatios: Bool?
        /// Nuevo: collages (por su posición) que se estiran para llenar.
        public var stretchRows: [Int]?
        /// Nuevo (slideshows con nombre de Collages): los collages hechos con el editor del Collage,
        /// con su lista de fotos. Sustituye a `sequence`, `focusPoints`, `holdByRow` y `stretchRows`.
        public var collages: CollageDocument?
        /// Nuevo: segundos que se mantiene cada collage (por su id), si no es el general.
        public var holdByCollage: [String: Double]?
        public init() {}
    }

    /// Nuevo: título, cierre, pies y sus estilos.
    public struct TextSection: Codable, Sendable, Equatable {
        public var titleMode: String?
        public var title: String?
        public var subtitle: String?
        public var background: String?
        public var titleDuration: Double?
        public var overlaySeconds: Double?
        public var closingEnabled: Bool?
        public var closingText: String?
        public var closingSubtitle: String?
        public var closingDuration: Double?
        public var titleCarryOver: Bool?
        public var closingCarryOver: Bool?
        public var closingOverlaySeconds: Double?
        public var titleStyle: TextStyle?
        public var captionStyle: TextStyle?
        public var captionPattern: String?
        public var captions: [String: String]?
        /// Nuevo: tarjetas de texto del timeline (sustituyen a título y cierre; los campos de arriba solo se leen para migrar).
        public var cards: [TextCard]?
        public init() {}
    }

    public var text: TextSection?
    public var mode: String?
    public var sortMode: String?
    public var orientationFilter: String?
    public var fileOrder: [String]?
    public var excludedFiles: [String]?
    public var videoFormat: String?
    public var durationPerPhoto: Double?
    public var useTransition: Bool?
    /// Nuevo: transición por defecto ("crossfade", "cut", "random"…) y su duración.
    public var transitionKind: String?
    public var transitionDuration: Double?
    /// Nuevo: transición y duración propias por elemento (nombre de foto, id de collage, "cover", "credits").
    public var transitionsByItem: [String: String]?
    public var transitionDurationsByItem: [String: Double]?
    public var cover: ImageWithDuration?
    public var credits: ImageWithDuration?
    public var watermark: Watermark?
    public var audio: Audio?
    public var musicTracks: [MusicTrack]?
    public var kenBurns: KenBurnsSection?
    public var collage: CollageSection?
    /// Nuevo: duración propia por nombre de fichero (las demás usan `durationPerPhoto`).
    public var durations: [String: Double]?
    /// Nuevo: golpes por foto elegidos para «Ajustar al ritmo» (`nil` = automático).
    public var beatsPerCut: Int?
    /// Nuevo: elementos (nombre de foto o id de collage) cuya duración la puso el ritmo.
    public var rhythmItems: [String]?
    /// Nuevo (slideshows con nombre): la lista de fotos propia del slideshow. En los `.caoba` de
    /// antes no está: allí las fotos eran las marcadas de la carpeta (`fileOrder`/`excludedFiles`).
    public var photoList: SlideshowPhotoList?

    public init() {}

    public static let sectionName = "slideshow"

    public static func load(from folder: URL) -> SlideshowPreset? {
        CaobaConfig.readSection(sectionName, as: SlideshowPreset.self, from: folder)
    }

    public func save(in folder: URL) throws {
        try CaobaConfig.writeSection(Self.sectionName, value: self, in: folder)
    }
}
