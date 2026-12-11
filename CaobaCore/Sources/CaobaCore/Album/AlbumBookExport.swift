import Foundation
import CoreGraphics
import CoreImage
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// La prueba del álbum para el cliente: un PDF con el álbum en cada posición (cerrado, cada pliego,
/// la contraportada) y un vídeo del álbum pasando páginas, los dos con el fondo liso y las sombras
/// del hojeador.
public enum AlbumBookExport {
    /// Nombre de los ficheros de prueba en la carpeta del álbum: «Novios - Prueba.pdf».
    public static func proofName(album: String, extension ext: String) -> String {
        "\(album) - Prueba.\(ext)"
    }

    // MARK: - PDF

    /// Ancho en píxeles de cada página del PDF (la imagen de dentro). Con esto se ve bien a
    /// pantalla completa y el fichero no pesa demasiado.
    public static let pdfPixelWidth = 3000

    /// El lienzo de una página del PDF: lo justo para el álbum abierto con su margen.
    public static func pdfCanvas(for book: AlbumBook, width: Int = pdfPixelWidth, margin: Double = AlbumBookScene.Style().margin) -> PixelSize {
        let leaf = book.maxLeafSizeMM
        // El margen se mide sobre el lado corto (el alto, con el álbum abierto).
        let ratio = (leaf.height * (1 + margin * 2)) / (leaf.width * 2 + leaf.height * margin * 2)
        return PixelSize(width: width, height: max(1, Int((Double(width) * ratio).rounded())))
    }

    /// Escribe el PDF: una página por posición del álbum (sin portada ni contraportada si
    /// `covers` es `false`). Cada página es una imagen JPEG, así pesa poco aunque el álbum tenga
    /// muchas fotos.
    public static func writePDF(_ pages: AlbumBookPages, to url: URL, angle: Double = 0, covers: Bool = true,
                                style: AlbumBookScene.Style = .init(), progress: ProgressHandler? = nil) throws {
        let book = pages.book
        let scene = AlbumBookScene(book: book, style: style) { try? pages.image($0, sizeMM: $1) }
        let canvas = pdfCanvas(for: book, margin: style.margin)
        // Las páginas, a la mitad en puntos (3000 px → 1500 pt): se ve nítido con zoom.
        var box = CGRect(x: 0, y: 0, width: Double(canvas.width) / 2, height: Double(canvas.height) / 2)
        TempFiles.remove(url)
        guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { throw CaobaError.cannotWriteImage(url.lastPathComponent) }
        let range = book.positions(covers: covers)
        let total = range.count
        for position in range {
            try Task.checkCancellation()
            progress?(JobProgress(phase: .exportingAlbum, fraction: Double(position - range.lowerBound) / Double(total)))
            try autoreleasepool {
                let frame = try scene.render(.init(position: position, angle: angle), size: canvas)
                // Pasado por JPEG: el PDF guarda la imagen comprimida tal cual.
                guard let jpeg = jpegImage(frame) else { throw CaobaError.cannotWriteImage("PDF") }
                pdf.beginPDFPage(nil)
                pdf.draw(jpeg, in: box)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        progress?(JobProgress(phase: .exportingAlbum, fraction: 1))
    }

    private static func jpegImage(_ image: CGImage, quality: Double = 0.88) -> CGImage? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest), let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    // MARK: - Vídeo

    /// Ajustes del vídeo de prueba.
    public struct VideoOptions: Sendable, Equatable {
        public enum Resolution: String, Sendable, Codable, CaseIterable { case hd1080, uhd4k }
        public enum Shape: String, Sendable, Codable, CaseIterable { case landscape, square }

        /// Segundos que se queda quieto cada pliego (y la portada y la contraportada).
        public var secondsPerSpread: Double
        public var resolution: Resolution
        public var shape: Shape
        /// Canción (opcional). Si dura menos que el vídeo, se acaba antes; si dura más, se baja al final.
        public var music: URL?
        /// Segundos que tarda en pasar una hoja.
        public var turnSeconds: Double
        /// Inclinación de la cámara (grados, 0 cenital), la del hojeador.
        public var angle: Double
        /// Con portada y contraportada (abre y cierra el álbum) o solo el interior.
        public var covers: Bool
        public var fps: Int

        public static let secondsRange = 1.0...10.0

        public init(secondsPerSpread: Double = 3, resolution: Resolution = .hd1080, shape: Shape = .landscape,
                    music: URL? = nil, turnSeconds: Double = 1.2, fps: Int = 30, angle: Double = 0,
                    covers: Bool = true) {
            self.angle = angle
            self.covers = covers
            self.secondsPerSpread = secondsPerSpread
            self.resolution = resolution
            self.shape = shape
            self.music = music
            self.turnSeconds = turnSeconds
            self.fps = fps
        }

        public var size: PixelSize {
            let side = resolution == .hd1080 ? 1080 : 2160
            return shape == .square ? PixelSize(width: side, height: side) : PixelSize(width: side * 16 / 9, height: side)
        }
    }

    /// Qué se ve en cada momento del vídeo: cada posición quieta sus segundos y, entre una y otra,
    /// el giro de la hoja.
    public struct VideoTimeline: Sendable, Equatable {
        public let positions: Int
        public let hold: Double
        public let turn: Double
        /// La posición del álbum con la que empieza (1 si no se enseña la portada).
        public let first: Int

        public init(positions: Int, hold: Double, turn: Double, first: Int = 0) {
            self.positions = positions
            self.first = first
            self.hold = hold
            self.turn = turn
        }

        public var totalDuration: Double {
            Double(positions) * hold + Double(max(0, positions - 1)) * turn
        }

        /// La posición y lo girada que está la hoja siguiente en el instante `t`.
        public func state(at t: Double) -> (position: Int, turn: Double) {
            let step = hold + turn
            let index = max(0, Int(t / step))
            guard index < positions - 1 else { return (first + max(0, positions - 1), 0) }
            let local = t - Double(index) * step
            return local <= hold ? (first + index, 0) : (first + index, min(1, (local - hold) / turn))
        }
    }

    /// Escribe el vídeo (y, si hay canción, la mezcla con ella).
    public static func writeVideo(_ pages: AlbumBookPages, to url: URL, options: VideoOptions,
                                  style: AlbumBookScene.Style = .init(), progress: ProgressHandler? = nil) async throws {
        let range = pages.book.positions(covers: options.covers)
        let timeline = VideoTimeline(positions: range.count, hold: options.secondsPerSpread, turn: options.turnSeconds,
                                     first: range.lowerBound)
        let jobDir = try TempFiles.makeJobDirectory(prefix: "albumvideo")
        defer { TempFiles.remove(jobDir) }
        let videoOnly = options.music == nil ? url : jobDir.appendingPathComponent("video.mp4")
        try await writeFrames(pages, to: videoOnly, options: options, timeline: timeline, style: style, progress: progress)

        if let music = options.music {
            try Task.checkCancellation()
            let songLength = try await AudioPlan.duration(of: music)
            let segment = musicSegment(song: music, songLength: songLength, videoLength: timeline.totalDuration)
            try await AudioMuxer.mux(videoURL: videoOnly, segments: [segment], totalDuration: timeline.totalDuration,
                                     output: url, progress: progress)
        }
        progress?(JobProgress(phase: .encodingVideo, fraction: 1))
    }

    /// Fundidos de la música: entra subiendo en 2 s y sale bajando en 3 s.
    public static let musicFadeIn = 2.0
    public static let musicFadeOut = 3.0

    /// El tramo de la canción que suena en el vídeo, con sus fundidos para que no empiece ni acabe
    /// de golpe. Suena lo que dure menos (la canción o el vídeo) y baja al final de eso: si la
    /// canción es más corta, el resto del vídeo queda en silencio. Con muy poco que sonar, cada
    /// fundido se queda en una cuarta parte como mucho.
    public static func musicSegment(song: URL, songLength: Double, videoLength: Double) -> AudioSegment {
        let end = max(0, min(videoLength, songLength))
        return AudioSegment(url: song, start: 0, end: end, gain: 1,
                            fadeInSeconds: min(musicFadeIn, end / 4), fadeOutSeconds: min(musicFadeOut, end / 4))
    }

    private static func writeFrames(_ pages: AlbumBookPages, to url: URL, options: VideoOptions, timeline: VideoTimeline,
                                    style: AlbumBookScene.Style, progress: ProgressHandler?) async throws {
        let size = options.size
        TempFiles.remove(url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: size.width,
            AVVideoHeightKey: size.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: VideoWriter.bitrate(for: size),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: options.fps,
                AVVideoMaxKeyFrameIntervalKey: options.fps * 2,
            ],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: size.width,
            kCVPixelBufferHeightKey as String: size.height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
        ])
        guard writer.canAdd(input) else { throw CaobaError.cannotWriteImage("video input") }
        writer.add(input)
        guard writer.startWriting() else { throw CaobaError.cannotWriteImage(writer.error?.localizedDescription ?? "startWriting") }
        writer.startSession(atSourceTime: .zero)

        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CIContext(options: [.workingColorSpace: srgb, .outputColorSpace: srgb, .cacheIntermediates: false])
        let totalFrames = Int((timeline.totalDuration * Double(options.fps)).rounded())
        let frameDuration = CMTime(value: 1, timescale: CMTimeScale(options.fps))
        // Las posiciones quietas se dibujan una vez y se repiten.
        var stillFrames: [Int: CIImage] = [:]
        let scene = AlbumBookScene(book: pages.book, style: style) { try? pages.image($0, sizeMM: $1) }

        for frame in 0..<totalFrames {
            if Task.isCancelled {
                writer.cancelWriting()
                throw CaobaError.cancelled
            }
            let state = timeline.state(at: Double(frame) / Double(options.fps))
            let image: CIImage = try autoreleasepool {
                if state.turn == 0 {
                    if let cached = stillFrames[state.position] { return cached }
                    let still = CIImage(cgImage: try scene.render(.init(position: state.position, angle: options.angle), size: size))
                    stillFrames = [state.position: still]
                    return still
                }
                return CIImage(cgImage: try scene.render(.init(position: state.position, turn: state.turn, angle: options.angle), size: size))
            }
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
            }
            guard let pool = adaptor.pixelBufferPool else { throw CaobaError.cannotWriteImage("pixel pool") }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw CaobaError.cannotWriteImage("pixel buffer") }
            context.render(image, to: buffer, bounds: CGRect(x: 0, y: 0, width: size.width, height: size.height), colorSpace: srgb)
            guard adaptor.append(buffer, withPresentationTime: CMTimeMultiply(frameDuration, multiplier: Int32(frame))) else {
                throw CaobaError.cannotWriteImage(writer.error?.localizedDescription ?? "append")
            }
            if frame % 5 == 0 {
                progress?(JobProgress(phase: .encodingVideo, fraction: Double(frame) / Double(max(1, totalFrames))))
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed {
            throw CaobaError.cannotWriteImage(writer.error?.localizedDescription ?? "finishWriting")
        }
    }
}
