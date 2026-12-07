import Foundation

/// Ajustes de salida del Collage (logo incluido), tal como se guardan en los presets y dentro de
/// cada collage con nombre (`CollageDocument`). Las claves son las de siempre: los presets
/// guardados se siguen leyendo.
public struct CollageSettings: Codable, Equatable, Sendable {
    public var longestSide = 3000
    public var gap = 10.0
    public var background: CanvasColor = .white
    public var cornerRadius = 0.0
    public var shadow = true
    public var title = ""
    public var quality = 90.0
    public var logoPath: String?
    public var logoPosition: OverlayPosition = .bottomRight
    public var logoSize = 20.0
    public var logoOpacity = 80.0
    /// «Mantener las proporciones de las fotos» (opcional: los presets de antes no lo traen y
    /// entonces vale activa, que es lo de por defecto).
    public var keepPrintRatios: Bool? = true

    public init(longestSide: Int = 3000, gap: Double = 10, background: CanvasColor = .white, cornerRadius: Double = 0,
                shadow: Bool = true, title: String = "", quality: Double = 90, logoPath: String? = nil,
                logoPosition: OverlayPosition = .bottomRight, logoSize: Double = 20, logoOpacity: Double = 80,
                keepPrintRatios: Bool? = true) {
        self.longestSide = longestSide
        self.gap = gap
        self.background = background
        self.cornerRadius = cornerRadius
        self.shadow = shadow
        self.title = title
        self.quality = quality
        self.logoPath = logoPath
        self.logoPosition = logoPosition
        self.logoSize = logoSize
        self.logoOpacity = logoOpacity
        self.keepPrintRatios = keepPrintRatios
    }

    /// Las opciones con las que se dibuja. El logo, solo si su fichero existe.
    public var options: CollageOptions {
        let logo = logoPath.flatMap { path -> LogoOptions? in
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return LogoOptions(url: URL(fileURLWithPath: path), position: logoPosition, sizePercent: logoSize, opacity: logoOpacity)
        }
        var options = CollageOptions(longestSide: longestSide, gap: gap, background: background, cornerRadius: cornerRadius,
                                     shadowIntensity: shadow ? 100 : 0, title: title, quality: Int(quality), logo: logo)
        // En Collage, «Sombra» vale para todas las fotos (no solo las de marco).
        options.shadowOnAll = true
        return options
    }

    /// «Mantener las proporciones»: la separación en partes del lado mayor, o `nil` si está apagada.
    public var fitGap: Double? {
        (keepPrintRatios ?? true) ? CollagePrintFit.relativeGap(options) : nil
    }
}
