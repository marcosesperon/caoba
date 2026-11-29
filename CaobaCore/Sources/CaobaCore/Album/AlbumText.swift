import Foundation
import CoreGraphics
import CoreText

// Textos en el pliego: cajas sueltas encima de las fotos (títulos, nombres, fechas), en mm del
// pliego como los marcos libres. Se dibujan con Core Text, igual en pantalla que al exportar.

/// Un color sRGB (0-1).
public struct AlbumColor: Codable, Sendable, Equatable, Hashable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let black = AlbumColor(red: 0, green: 0, blue: 0)
    public static let white = AlbumColor(red: 1, green: 1, blue: 1)

    public var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}

/// El aspecto de un texto: tipo de letra, tamaño en puntos de imprenta, color, alineación, negrita,
/// cursiva e interlineado.
public struct AlbumTextStyle: Codable, Sendable, Equatable, Hashable {
    public enum Alignment: String, Codable, Sendable, CaseIterable {
        case left, center, right
    }

    /// Nombre de la familia del tipo de letra (como sale en el Mac, p. ej. «Helvetica Neue»).
    public var fontFamily: String
    /// Puntos de imprenta: lo que mide impreso (1 pt = 0,353 mm).
    public var sizePt: Double
    public var color: AlbumColor
    public var alignment: Alignment
    public var bold: Bool
    public var italic: Bool
    /// Interlineado, en veces el normal (1 = el de la fuente).
    public var lineSpacing: Double

    public init(fontFamily: String = "Helvetica Neue", sizePt: Double = 24, color: AlbumColor = .black,
                alignment: Alignment = .center, bold: Bool = false, italic: Bool = false, lineSpacing: Double = 1) {
        self.fontFamily = fontFamily
        self.sizePt = sizePt
        self.color = color
        self.alignment = alignment
        self.bold = bold
        self.italic = italic
        self.lineSpacing = lineSpacing
    }
}

/// Una caja de texto del pliego.
public struct AlbumText: Codable, Sendable, Equatable, Identifiable {
    /// Giro: horizontal, o vertical leyendo de abajo arriba (`up`) o de arriba abajo (`down`),
    /// como en los lomos de los libros.
    public enum Rotation: String, Codable, Sendable, CaseIterable {
        case none, up, down
    }

    public var id: UUID
    public var text: String
    /// Dónde va (mm del pliego, origen arriba-izquierda del corte). Si va girado, es la caja ya girada.
    public var rect: CGRect
    public var style: AlbumTextStyle
    public var rotation: Rotation

    public init(id: UUID = UUID(), text: String, rect: CGRect, style: AlbumTextStyle = AlbumTextStyle(), rotation: Rotation = .none) {
        self.id = id
        self.text = text
        self.rect = rect
        self.style = style
        self.rotation = rotation
    }

    /// Milímetros de un punto de imprenta.
    public static let mmPerPoint = 25.4 / 72

    /// El texto con `{sesion}` y `{fecha_sesion}` cambiados por los de la sesión (si la hay).
    public func resolved(session: RenameSession?) -> String {
        guard let session else { return text }
        return text.replacingOccurrences(of: "{sesion}", with: session.name)
            .replacingOccurrences(of: "{fecha_sesion}", with: session.dateText)
    }

    /// El mismo texto llevado de un pliego de `from` mm a otro de `to` mm (en proporción).
    public func scaled(from: CGSize, to: CGSize) -> AlbumText {
        guard from.width > 0, from.height > 0, from != to else { return self }
        var copy = self
        let sx = to.width / from.width, sy = to.height / from.height
        copy.rect = CGRect(x: rect.minX * sx, y: rect.minY * sy, width: rect.width * sx, height: rect.height * sy)
        return copy
    }
}

/// Dibujo de los textos con Core Text: en pantalla y al exportar, igual.
public enum AlbumTextRenderer {
    /// La fuente del estilo a `pointSize` (en las unidades de dibujo), con negrita y cursiva si las
    /// tiene esa familia. Si la familia no está en el Mac, la del sistema.
    public static func font(_ style: AlbumTextStyle, pointSize: Double) -> CTFont {
        var traits: CTFontSymbolicTraits = []
        if style.bold { traits.insert(.traitBold) }
        if style.italic { traits.insert(.traitItalic) }
        let attributes: [CFString: Any] = [
            kCTFontFamilyNameAttribute: style.fontFamily,
            kCTFontTraitsAttribute: [kCTFontSymbolicTrait: traits.rawValue],
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        let base = CTFontCreateWithFontDescriptor(descriptor, pointSize, nil)
        // Si la familia no tiene esa variante, Core Text devuelve otra: se intenta forzar el rasgo.
        if !traits.isEmpty, let withTraits = CTFontCreateCopyWithSymbolicTraits(base, pointSize, nil, traits, traits) {
            return withTraits
        }
        return base
    }

    /// El texto con su estilo, a `scale` unidades de dibujo por mm.
    public static func attributed(_ text: AlbumText, session: RenameSession?, scale: Double) -> NSAttributedString {
        let pointSize = text.style.sizePt * AlbumText.mmPerPoint * scale
        let font = font(text.style, pointSize: pointSize)
        var alignment: CTTextAlignment = .center
        switch text.style.alignment {
        case .left: alignment = .left
        case .center: alignment = .center
        case .right: alignment = .right
        }
        var multiple = CGFloat(max(text.style.lineSpacing, 0.5))
        let paragraph = withUnsafePointer(to: &alignment) { alignPtr in
            withUnsafePointer(to: &multiple) { spacingPtr in
                let settings = [
                    CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: alignPtr),
                    CTParagraphStyleSetting(spec: .lineHeightMultiple, valueSize: MemoryLayout<CGFloat>.size, value: spacingPtr),
                ]
                return CTParagraphStyleCreate(settings, settings.count)
            }
        }
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): text.style.color.cgColor,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraph,
        ]
        return NSAttributedString(string: text.resolved(session: session), attributes: attributes)
    }

    /// Dibuja el texto en `rect` (unidades de dibujo, con el origen abajo-izquierda como Core
    /// Graphics), a `scale` unidades por mm, centrado en vertical y girado si toca. Lo que no cabe
    /// se corta.
    public static func draw(_ text: AlbumText, in ctx: CGContext, rect: CGRect, scale: Double, session: RenameSession?) {
        let string = attributed(text, session: session, scale: scale)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // Al centro de la caja y girado: el texto se compone en una caja con el ancho y el alto
        // cambiados si va vertical.
        ctx.translateBy(x: rect.midX, y: rect.midY)
        let box: CGSize
        switch text.rotation {
        case .none: box = rect.size
        case .up: ctx.rotate(by: .pi / 2); box = CGSize(width: rect.height, height: rect.width)
        case .down: ctx.rotate(by: -.pi / 2); box = CGSize(width: rect.height, height: rect.width)
        }
        let framesetter = CTFramesetterCreateWithAttributedString(string as CFAttributedString)
        let fitted = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRange(location: 0, length: 0), nil,
                                                                  CGSize(width: box.width, height: .greatestFiniteMagnitude), nil)
        // Centrado en vertical (si cabe; si no, desde arriba).
        let height = min(fitted.height, box.height)
        let frameRect = CGRect(x: -box.width / 2, y: -box.height / 2 + (box.height - height) / 2, width: box.width, height: max(height, 1))
        ctx.textMatrix = .identity
        let path = CGPath(rect: frameRect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
        CTFrameDraw(frame, ctx)
    }
}
