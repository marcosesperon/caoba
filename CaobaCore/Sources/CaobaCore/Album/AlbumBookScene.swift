import Foundation
import AppKit
import SceneKit
import simd

/// El álbum en 3D (SceneKit), para hojearlo: cada hoja es una placa con su grueso que gira sobre
/// el lomo, las tapas algo mayores, el canto blanco del bloque de páginas, el lomo (curvo debajo
/// con el álbum abierto; con la franja del lomo de la portada, cerrado), luz suave y la sombra
/// sobre un fondo liso.
///
/// La misma escena la usa el hojeador (en vivo) y el PDF y el vídeo de prueba (`render`), así se
/// ve igual en todas partes. Unidades: mm. El álbum está tumbado en el plano XY (x a la derecha,
/// y hacia arriba de la página), con el lomo en x = 0 y el grueso hacia +z (hacia la cámara
/// cuando se mira cenital). Inclinar es bajar la cámara hacia el canto de abajo (y negativa).
///
/// No es para varios hilos a la vez: el hojeador la usa en el principal y cada exportación crea la suya.
public final class AlbumBookScene: @unchecked Sendable {
    /// El aspecto de alrededor.
    public struct Style: Sendable, Equatable {
        /// Fondo liso.
        public var background: CGColor
        /// Hueco alrededor del álbum abierto, en parte del lado más corto del lienzo.
        public var margin: Double

        public init(background: CGColor = Self.darkBackground, margin: Double = 0.07) {
            self.background = background
            self.margin = margin
        }

        public static let darkBackground = CGColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1)
        public static let lightBackground = CGColor(srgbRed: 0.9, green: 0.89, blue: 0.87, alpha: 1)
    }

    /// Desde dónde y en qué momento se mira.
    public struct Camera: Sendable, Equatable {
        /// Posición del hojeado (0 cerrado delante … `leaves.count` cerrado detrás).
        public var position: Int
        /// Lo girada que está la hoja siguiente (0-1, sin suavizar: se suaviza dentro).
        public var turn: Double
        /// Inclinación en grados: 0 cenital (desde encima), hasta `angleRange.upperBound`.
        public var angle: Double
        /// Puntos (o píxeles) por mm fijos: «Tamaño real» (se mira cenital). `nil` = que quepa.
        public var fixedScale: Double?
        /// Lo movido arrastrando con escala fija, en puntos del lienzo.
        public var pan: CGSize

        public init(position: Int, turn: Double = 0, angle: Double = 0, fixedScale: Double? = nil, pan: CGSize = .zero) {
            self.position = position
            self.turn = turn
            self.angle = angle
            self.fixedScale = fixedScale
            self.pan = pan
        }
    }

    /// Lo que se puede inclinar (grados).
    public static let angleRange = 0.0...55.0
    /// Lo que gira el álbum cerrado hacia un lado, para enseñar el lomo (grados, con la inclinación máxima).
    public static let closedYaw = 24.0
    /// Ángulo de visión de la cámara (vertical, grados): estrecho, para que cenital se vea casi plano.
    public static let fieldOfView = 16.0

    public let book: AlbumBook
    public let scene = SCNScene()
    public let cameraNode = SCNNode()
    private let style: Style
    /// Las caras dibujadas: el contenido y el tamaño de la hoja en mm. `nil` si aún no está (se
    /// pone en blanco y se vuelve a pedir con `refreshImages`).
    private let image: (AlbumBook.Content, CGSize) -> CGImage?

    private let albumNode = SCNNode()
    private var pivots: [SCNNode] = []
    private var faceMaterials: [(front: SCNMaterial, back: SCNMaterial)] = []
    private var assigned: [ObjectIdentifier: AnyObject] = [:]
    private let closedSpine = SCNNode()
    /// Los costados del lomo cerrado: la franja del lomo de la portada, si la hay.
    private var spineMaterial: SCNMaterial?
    private let openSpine = SCNNode()
    private var bleedNodes: [SCNNode] = []
    private var lastCamera: Camera?
    private var lastCanvas: CGSize = .zero

    public init(book: AlbumBook, style: Style = Style(), image: @escaping (AlbumBook.Content, CGSize) -> CGImage?) {
        self.book = book
        self.style = style
        self.image = image
        build()
    }

    // MARK: - Montaje

    private var coverEdgeColor: NSColor {
        book.hasCover ? NSColor(srgbRed: 0.24, green: 0.23, blue: 0.22, alpha: 1)
                      : NSColor(cgColor: AlbumBookPages.plainCoverColor)?.blended(withFraction: 0.25, of: .black) ?? .darkGray
    }

    private static func material(_ contents: Any) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = contents
        m.lightingModel = .lambert
        m.isDoubleSided = false
        return m
    }

    private func build() {
        scene.background.contents = NSColor(cgColor: style.background) ?? .darkGray
        scene.rootNode.addChildNode(albumNode)

        // Las hojas: una placa por hoja, con su arista del lomo en el pivote.
        for leaf in book.leaves {
            let box = SCNBox(width: leaf.sizeMM.width, height: leaf.sizeMM.height, length: leaf.thicknessMM, chamferRadius: 0)
            let front = Self.material(NSColor.white), back = Self.material(NSColor.white)
            let edge = Self.material(leaf.isCover ? coverEdgeColor : NSColor(white: 0.93, alpha: 1))
            // Orden de SCNBox: delante (+z), derecha, detrás (-z), izquierda, arriba, abajo.
            box.materials = [front, edge, back, edge, edge, edge]
            let geometry = SCNNode(geometry: box)
            geometry.position = SCNVector3(leaf.sizeMM.width / 2, 0, leaf.thicknessMM / 2)
            geometry.castsShadow = true
            let pivot = SCNNode()
            pivot.addChildNode(geometry)
            albumNode.addChildNode(pivot)
            pivots.append(pivot)
            faceMaterials.append((front, back))
        }

        // El lomo cerrado: una placa del grueso del álbum junto a la arista del lomo.
        let height = book.maxLeafSizeMM.height, thick = book.thicknessMM
        let spineBox = SCNBox(width: 1.2, height: height, length: thick, chamferRadius: 0.4)
        let spineSide = Self.material(coverEdgeColor)
        spineMaterial = spineSide
        spineBox.materials = [Self.material(coverEdgeColor), spineSide, Self.material(coverEdgeColor), spineSide,
                              Self.material(coverEdgeColor), Self.material(coverEdgeColor)]
        closedSpine.geometry = spineBox
        closedSpine.castsShadow = true
        albumNode.addChildNode(closedSpine)

        // Abierto, el lomo se dobla por debajo: medio cilindro bajo el pliegue.
        let radius = spineRadius
        let cylinder = SCNCylinder(radius: radius, height: height)
        cylinder.materials = [Self.material(coverEdgeColor)]
        openSpine.geometry = cylinder
        // Aplanado: una curva suave bajo el pliegue, no un tubo.
        openSpine.scale = SCNVector3(1, 1, 0.35)
        openSpine.position = SCNVector3(0, 0, coverThickness - radius * 0.35)
        albumNode.addChildNode(openSpine)

        // El fondo: solo recibe la sombra (lo demás es el color de fondo de la escena).
        let floor = SCNPlane(width: 20000, height: 20000)
        let floorMaterial = SCNMaterial()
        floorMaterial.lightingModel = .shadowOnly
        floor.materials = [floorMaterial]
        let floorNode = SCNNode(geometry: floor)
        floorNode.position = SCNVector3(0, 0, min(0, coverThickness - radius * 0.7) - 0.5)
        scene.rootNode.addChildNode(floorNode)

        // Luz: una suave de ambiente y una de delante-abajo que da en el canto y echa la sombra.
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 470
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 580
        sun.castsShadow = true
        sun.shadowMode = .deferred
        sun.shadowColor = NSColor(white: 0, alpha: 0.5)
        sun.shadowRadius = 10
        sun.shadowSampleCount = 16
        sun.shadowMapSize = CGSize(width: 4096, height: 4096)
        sun.automaticallyAdjustsShadowProjection = true
        let sunNode = SCNNode()
        sunNode.light = sun
        sunNode.simdPosition = SIMD3(-200, -350, 1000)
        sunNode.simdLook(at: SIMD3(0, 0, 0), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        scene.rootNode.addChildNode(sunNode)

        let camera = SCNCamera()
        camera.fieldOfView = Self.fieldOfView
        camera.projectionDirection = .vertical
        camera.zNear = 1
        camera.zFar = 100_000
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)

        refreshImages()
    }

    /// Lo que mide el lomo cerrado (el grueso del álbum por el alto), para pedir su imagen.
    public static func spineSize(_ book: AlbumBook) -> CGSize {
        CGSize(width: book.thicknessMM, height: book.maxLeafSizeMM.height)
    }

    private var coverThickness: Double { book.leaves.first?.thicknessMM ?? 3 }
    private var spineRadius: Double { max(1.5, min(book.thicknessMM / 2, 9)) }

    /// Vuelve a poner las caras (las que ya estén dibujadas).
    public func refreshImages() {
        if book.hasCover, let spineMaterial, let strip = image(.coverSpine, Self.spineSize(book)) {
            if assigned[ObjectIdentifier(spineMaterial)] !== strip {
                assigned[ObjectIdentifier(spineMaterial)] = strip
                spineMaterial.diffuse.contents = strip
            }
        }
        for (i, leaf) in book.leaves.enumerated() {
            set(faceMaterials[i].front, leaf.front, leaf.sizeMM)
            set(faceMaterials[i].back, leaf.back, leaf.sizeMM)
        }
    }

    private func set(_ material: SCNMaterial, _ content: AlbumBook.Content, _ size: CGSize) {
        let key = ObjectIdentifier(material)
        let value: AnyObject
        if content == .plainCover {
            value = NSColor(cgColor: AlbumBookPages.plainCoverColor) ?? .gray
        } else if let picture = image(content, size) {
            value = picture
        } else {
            value = NSColor.white
        }
        if let current = assigned[key], current === value { return }
        assigned[key] = value
        material.diffuse.contents = value
    }

    // MARK: - Posición

    /// Suaviza el giro: empieza y acaba despacio.
    public static func eased(_ t: Double) -> Double {
        let x = min(1, max(0, t))
        return x * x * (3 - 2 * x)
    }

    /// Lo cerrado que está el álbum por delante y por detrás (0-1) en un momento.
    private func closedness(_ camera: Camera) -> (front: Double, back: Double) {
        let n = book.leaves.count
        let e = Self.eased(camera.turn)
        let front = camera.position == 0 ? 1 - e : 0
        let back = camera.position >= n ? 1 : (camera.position == n - 1 ? e : 0)
        return (front, back)
    }

    /// Pone las hojas, el álbum y la cámara para ese momento y ese lienzo.
    public func update(_ camera: Camera, canvas: CGSize) {
        lastCamera = camera
        lastCanvas = canvas
        let poses = book.poses(position: camera.position, turn: camera.turn > 0 ? Self.eased(camera.turn) : 0)
        for (pivot, pose) in zip(pivots, poses) {
            pivot.simdPosition = SIMD3(0, 0, Float(pose.z))
            // Girar «hacia la cámara»: la arista de fuera sube por +z mientras pasa.
            pivot.simdEulerAngles = SIMD3(0, Float(-pose.angle), 0)
            // El grueso va en z (local): estirarlo deja las dos pilas a la misma altura.
            pivot.simdScale = SIMD3(1, 1, Float(pose.scale))
        }

        let closed = closedness(camera)
        let width = book.maxLeafSizeMM.width
        let thick = book.thicknessMM
        // Cerrado, el álbum se centra (está a un lado del lomo) y gira un poco para enseñar el lomo
        // (más cuanto más inclinado; cenital, nada).
        let offset = -width / 2 * closed.front + width / 2 * closed.back
        let tilt = camera.fixedScale == nil ? min(max(camera.angle, 0), Self.angleRange.upperBound) : 0
        let yawAmount = Self.closedYaw * min(1, tilt / 30) * .pi / 180
        let yaw = yawAmount * closed.front - yawAmount * closed.back
        albumNode.simdPosition = SIMD3(Float(offset), 0, 0)
        albumNode.simdEulerAngles = SIMD3(0, Float(yaw), 0)

        // El lomo: cerrado, la placa en el lado del lomo; abierto (o abriéndose), el medio cilindro.
        let fullyClosedFront = camera.position == 0 && camera.turn == 0
        let fullyClosedBack = camera.position >= book.leaves.count
        closedSpine.isHidden = !(fullyClosedFront || fullyClosedBack)
        closedSpine.simdPosition = SIMD3(fullyClosedFront ? -0.6 : 0.6, 0, Float(thick / 2))
        openSpine.isHidden = fullyClosedFront || fullyClosedBack

        // La cámara: mira al centro del álbum desde delante-abajo según la inclinación.
        let radians = tilt * .pi / 180
        let direction = SIMD3<Double>(0, -sin(radians), cos(radians))
        let halfFOV = Self.fieldOfView / 2 * .pi / 180
        var target = SIMD3<Double>(0, 0, thick / 2)
        let distance: Double
        if let scale = camera.fixedScale {
            // A escala fija: la distancia que hace que la página mida `scale` puntos por mm.
            distance = canvas.height / (2 * tan(halfFOV) * scale) + thick / 2
            target.x -= camera.pan.width / scale
            target.y += camera.pan.height / scale
        } else {
            let aspect = max(0.1, canvas.width / max(canvas.height, 1))
            let half = max(book.maxLeafSizeMM.height / 2, width / aspect) * (1 + style.margin * 2)
            distance = half / tan(halfFOV) + thick
        }
        let eye = target + direction * distance
        cameraNode.simdPosition = SIMD3<Float>(eye)
        cameraNode.simdLook(at: SIMD3<Float>(target), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    }

    // MARK: - Dibujar

    private static let device = MTLCreateSystemDefaultDevice()

    /// Una foto de la escena al tamaño pedido (para el PDF y el vídeo).
    public func render(_ camera: Camera, size: PixelSize) throws -> CGImage {
        let canvas = CGSize(width: size.width, height: size.height)
        update(camera, canvas: canvas)
        let renderer = SCNRenderer(device: Self.device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = cameraNode
        let picture = renderer.snapshot(atTime: 0, with: canvas, antialiasingMode: .multisampling4X)
        guard let cg = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw CaobaError.cannotWriteImage("hojeado")
        }
        // El snapshot puede salir a otra escala (pantallas Retina): se deja al tamaño pedido.
        if cg.width == size.width && cg.height == size.height { return cg }
        guard let ctx = CGContext.rgba(width: size.width, height: size.height) else { throw CaobaError.cannotWriteImage("hojeado") }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        guard let resized = ctx.makeImage() else { throw CaobaError.cannotWriteImage("hojeado") }
        return resized
    }

    // MARK: - Puntos de las páginas (para «Ver avisos»)

    /// Un punto de la página que se ve a un lado (en mm desde su esquina de arriba a la
    /// izquierda, al corte) llevado al lienzo (origen arriba-izquierda). `nil` si no hay página ahí.
    /// `pageSize` es el tamaño de la página al corte (va centrada en su hoja).
    public func canvasPoint(side: AlbumPageSide, pageSize: CGSize, x u: Double, y v: Double) -> CGPoint? {
        guard let camera = lastCamera else { return nil }
        let p = camera.position
        let poses = book.poses(position: p, turn: 0)
        let index = side == .left ? p - 1 : p
        guard book.leaves.indices.contains(index) else { return nil }
        let leaf = book.leaves[index]
        let top = book.faceHeight(poses, index: index, side: side)
        let content = side == .left ? leaf.back : leaf.front
        let minX = (side == .left ? -leaf.sizeMM.width : 0)
            + AlbumBook.pageInset(content, leafWidth: leaf.sizeMM.width, pageWidth: pageSize.width)
        let local = SIMD3<Float>(Float(minX + u), Float(pageSize.height / 2 - v), Float(top + 0.05))
        return project(albumNode.simdConvertPosition(local, to: nil))
    }

    /// De la escena al lienzo, con la cámara de la última `update`.
    private func project(_ world: SIMD3<Float>) -> CGPoint? {
        let view = cameraNode.simdWorldTransform.inverse
        let c = view * SIMD4<Float>(world, 1)
        guard c.z < 0 else { return nil }
        let f = Float(tan(Self.fieldOfView / 2 * .pi / 180))
        let aspect = Float(lastCanvas.width / max(lastCanvas.height, 1))
        let x = (c.x / -c.z) / (f * aspect)
        let y = (c.y / -c.z) / f
        return CGPoint(x: Double((x + 1) / 2) * lastCanvas.width, y: Double((1 - y) / 2) * lastCanvas.height)
    }

    /// «Ver avisos»: la página con su sangrado (por fuera; junto al lomo no hay corte) puesta
    /// encima de cada cara que se ve, para enseñar lo que se corta. `nil` la quita.
    public func showBleed(_ faces: [(side: AlbumPageSide, image: CGImage, bleedMM: Double, pageSize: CGSize)]?) {
        bleedNodes.forEach { $0.removeFromParentNode() }
        bleedNodes = []
        guard let faces, let camera = lastCamera, camera.turn == 0 else { return }
        let poses = book.poses(position: camera.position, turn: 0)
        for face in faces {
            let index = face.side == .left ? camera.position - 1 : camera.position
            guard book.leaves.indices.contains(index) else { continue }
            let leaf = book.leaves[index]
            // Fuera la franja de sangrado del lado del lomo.
            let perMM = Double(face.image.width) / (face.pageSize.width + face.bleedMM * 2)
            let cut = Int((face.bleedMM * perMM).rounded())
            let crop = face.side == .left
                ? CGRect(x: 0, y: 0, width: face.image.width - cut, height: face.image.height)
                : CGRect(x: cut, y: 0, width: face.image.width - cut, height: face.image.height)
            guard let picture = face.image.cropping(to: crop) else { continue }
            let plane = SCNPlane(width: face.pageSize.width + face.bleedMM, height: face.pageSize.height + face.bleedMM * 2)
            plane.materials = [Self.material(picture)]
            let node = SCNNode(geometry: plane)
            let top = book.faceHeight(poses, index: index, side: face.side)
            let content = face.side == .left ? leaf.back : leaf.front
            let pageMinX = (face.side == .left ? -leaf.sizeMM.width : 0)
                + AlbumBook.pageInset(content, leafWidth: leaf.sizeMM.width, pageWidth: face.pageSize.width)
            let pageCenter = pageMinX + face.pageSize.width / 2
            let x = pageCenter + (face.side == .left ? -face.bleedMM / 2 : face.bleedMM / 2)
            node.simdPosition = SIMD3(Float(x), 0, Float(top + 0.03))
            node.castsShadow = false
            albumNode.addChildNode(node)
            bleedNodes.append(node)
        }
    }
}
