import AVFoundation
import CoreImage
import Foundation
import UIKit

// MARK: - CA Playground editor: export to PosterBoard
//
// Turns a CAPGProject into a PosterBoard wallpaper descriptor
// (the same folder layout PosterBoardMaker builds for photos and
// videos) and hands it to PosterBoardManager.installBuiltDescriptor
// — the same grant / copy / verify / receipt path as a .tendies
// import.
//
// Descriptor layout (mirrors PosterBoardMaker.buildDescriptor):
// versions/1/contents/<id>.Custom-<screenClass>.wallpaper/
//   <id>.Custom_Background-<screenClass>.ca/
//     main.caml, index.xml, assetManifest.caml, assets/
//   <id>.Custom_Floating-<screenClass>.ca/  (blank, from template)
//   Wallpaper.plist
// com.apple.posterkit.provider.descriptor.identifier, role,
// providerInfo.plist, contents userInfo.
//
// CAML mapping (layer model -> Core Animation Markup Language):
//   - Basic  -> CALayer (backgroundColor / border / cornerRadius)
//   - Text   -> CATextLayer (string / fontSize / foregroundColor /
//               alignmentMode)
//   - Image  -> CALayer with <contents type="CGImage" src="..."/>
//   - Video  -> CALayer + CAKeyframeAnimation on "contents" with
//               sampled JPEG frames (same 12 s / 30 fps limits as
//               the photo/video maker)
//   - Emitter -> CAEmitterLayer + CAEmitterCell (snow / rain /
//               sparkles presets)
//   - Replicator -> the source layer emitted N times with offsets
//   - Liquid Glass -> translucent white CALayer (live refraction
//               is NOT in v1: PosterBoard has no documented CAML
//               refraction filter, so the glass is a frosted tile)
//   - Transform (Gyro) -> CATransformLayer holding its children
//   - Animation -> CABasicAnimation (opacity, position.x/y,
//               transform.rotation.z, transform.scale)
//   - States -> the root LKState block ships with empty elements,
//               exactly like the proven maker: per-state overrides
//               are modelled and previewed in the editor but NOT
//               serialized yet (LKState element syntax is
//               unverified against a real CAPlayground .tendies).
//
// Baked layers: gradients and rotated layers are rendered to a
// JPEG asset with a real CALayer tree (CAML has no verified
// gradient-colors or static-rotation syntax), then referenced as
// plain CALayer contents — so what you see in the preview is
// what lands on the device.
//
// NOT serialized in v1 (preview only, stored in the model):
// blend modes and per-layer blur filters — same reason, no
// verified CAML syntax. Both are listed as remaining work.

enum CAPGExportError: LocalizedError {
    case noLayers
    case imageUnreadable
    case videoUnreadable
    case bakeFailed
    case templateMissing

    var errorDescription: String? {
        switch self {
        case .noLayers: return "Add at least one layer first."
        case .imageUnreadable: return "An image layer could not be read."
        case .videoUnreadable: return "A video layer could not be read."
        case .bakeFailed: return "A layer could not be rendered for export."
        case .templateMissing: return "The wallpaper template is missing from the app."
        }
    }
}

enum CAPGExport {
    static let maxVideoDuration = 12.0
    static let maxSampleFPS = 30.0

    // MARK: Build

    static func buildDescriptor(
        project: CAPGProject,
        progress: @escaping (String) -> Void
    ) throws -> URL {
        guard !project.layers.isEmpty else { throw CAPGExportError.noLayers }
        let displayName = project.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = displayName.isEmpty ? "Custom" : displayName
        let wallpaperID = Int.random(in: 9999...99999)
        let screenClass = PosterBoardMaker.screenClass()
        let wallpaperFolderName = "\(wallpaperID).Custom-\(screenClass).wallpaper"
        let backgroundName = "\(wallpaperID).Custom_Background-\(screenClass).ca"
        let floatingName = "\(wallpaperID).Custom_Floating-\(screenClass).ca"

        let fm = FileManager.default
        let descriptor = fm.temporaryDirectory
            .appendingPathComponent("wallpaper-capg-\(UUID().uuidString)", isDirectory: true)
        let contents = descriptor
            .appendingPathComponent("versions/1/contents", isDirectory: true)
        let wallpaperDir = contents.appendingPathComponent(wallpaperFolderName, isDirectory: true)
        let backgroundDir = wallpaperDir.appendingPathComponent(backgroundName, isDirectory: true)
        let floatingDir = wallpaperDir.appendingPathComponent(floatingName, isDirectory: true)
        let assetsDir = backgroundDir.appendingPathComponent("assets", isDirectory: true)
        try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: floatingDir, withIntermediateDirectories: true)

        // Assets first: every layer that needs a file gets one,
        // and the CAML below references it by name.
        var assets: [UUID: String] = [:] // layer id -> asset file
        var bakedSizes: [UUID: CGSize] = [:]
        var videoFrames: [UUID: (files: [String], width: Int, height: Int, duration: Double)] = [:]
        var dotWritten = false

        let flat = flatten(project.layers)
        for layer in flat {
            // Honest-export log lines: what the preview shows but
            // the CAML cannot carry yet (see the header comment).
            if layer.rotation != 0 && (layer.kind == .video || layer.kind == .emitter) {
                print("[PosterBoard] CA Playground: rotation on a \(layer.kind.rawValue) layer is preview-only, not exported")
            }
            if layer.blur > 0 || layer.blendMode != .normal {
                print("[PosterBoard] CA Playground: blend mode / blur on “\(layer.name)” is preview-only, not exported")
            }
            switch layer.kind {
            case .image:
                guard let data = layer.imageData,
                      let file = try writeImageAsset(data, prefix: "img", to: assetsDir) else {
                    throw CAPGExportError.imageUnreadable
                }
                assets[layer.id] = file
            case .video:
                guard let path = layer.videoPath else { continue }
                let sampled = try writeVideoFrames(videoURL: URL(fileURLWithPath: path), prefix: "v\(shortID(layer.id))", to: assetsDir, progress: progress)
                videoFrames[layer.id] = sampled
                if let first = sampled.files.first { assets[layer.id] = first }
            case .emitter:
                if !dotWritten {
                    try writeDotAsset(to: assetsDir)
                    dotWritten = true
                }
            default:
                break
            }
            if needsBaking(layer) {
                guard let baked = bake(layer: layer) else { throw CAPGExportError.bakeFailed }
                let file = "baked-\(shortID(layer.id)).jpg"
                try baked.data.write(to: assetsDir.appendingPathComponent(file))
                assets[layer.id] = file
                bakedSizes[layer.id] = baked.size
            }
        }

        let canvas = project.canvasSize
        let caml = mainCaml(project: project, assets: assets, bakedSizes: bakedSizes, videoFrames: videoFrames)
        try caml.data(using: .utf8)?.write(to: backgroundDir.appendingPathComponent("main.caml"))
        try indexXml(width: Double(canvas.width), height: Double(canvas.height))
            .data(using: .utf8)?.write(to: backgroundDir.appendingPathComponent("index.xml"))
        try PosterBoardTemplate.assetManifestCaml.data(using: .utf8)?
            .write(to: backgroundDir.appendingPathComponent("assetManifest.caml"))

        // Blank Floating layer, verbatim from the template.
        try PosterBoardTemplate.floatingMainCaml.data(using: .utf8)?
            .write(to: floatingDir.appendingPathComponent("main.caml"))
        try PosterBoardTemplate.floatingIndexXml.data(using: .utf8)?
            .write(to: floatingDir.appendingPathComponent("index.xml"))
        try PosterBoardTemplate.assetManifestCaml.data(using: .utf8)?
            .write(to: floatingDir.appendingPathComponent("assetManifest.caml"))

        // Descriptor identity files.
        try String(wallpaperID).data(using: .utf8)?
            .write(to: descriptor.appendingPathComponent("com.apple.posterkit.provider.descriptor.identifier"))
        try "PRPosterRoleLockScreen".data(using: .utf8)?
            .write(to: descriptor.appendingPathComponent("com.apple.posterkit.role.identifier"))
        guard let providerInfo = Data(base64Encoded: PosterBoardTemplate.providerInfoBase64) else {
            throw CAPGExportError.templateMissing
        }
        try providerInfo.write(to: descriptor.appendingPathComponent("providerInfo.plist"))

        let wallpaperPlist: [String: Any] = [
            "appearanceAware": true,
            "assets": ["lockAndHome": ["default": [
                "backgroundAnimationFileName": backgroundName,
                "floatingAnimationFileNameKey": floatingName,
                "identifier": wallpaperID,
                "name": name,
                "type": "LayeredAnimation",
            ]]],
            "contentVersion": 2.01,
            "family": "Custom",
            "identifier": wallpaperID,
            "logicalScreenClass": screenClass,
            "name": name,
            "preferredProminentColor": ["dark": "#00000", "default": "#FFFFFF"],
            "version": 1,
        ]
        let wallpaperData = try PropertyListSerialization.data(fromPropertyList: wallpaperPlist, format: .xml, options: 0)
        try wallpaperData.write(to: wallpaperDir.appendingPathComponent("Wallpaper.plist"))

        let userInfo: [String: Any] = [
            "posterEnvironmentOverrides": Data("{}".utf8),
            "wallpaperRepresentingFileName": wallpaperFolderName,
            "wallpaperRepresentingIdentifier": wallpaperID,
        ]
        let userInfoData = try PropertyListSerialization.data(fromPropertyList: userInfo, format: .xml, options: 0)
        try userInfoData.write(to: contents.appendingPathComponent("com.apple.posterkit.provider.contents.userInfo"))

        print("[PosterBoard] built CA Playground wallpaper “\(name)” (\(flat.count) layer(s), id \(wallpaperID))")
        return descriptor
    }

    // MARK: Baking (gradients + rotated layers -> JPEG asset)

    /// A layer is baked when CAML cannot express it directly:
    /// gradients (no verified CAML colors syntax) and any rotated
    /// layer (no verified static-transform syntax). A replicator
    /// with a rotation step is baked as one image too. Video and
    /// emitter layers are never baked: a rotated video would bake
    /// to an empty tile, and rotating a full-canvas emitter is
    /// meaningless — their rotation is ignored at export (logged).
    static func needsBaking(_ layer: CAPGLayer) -> Bool {
        if layer.kind == .gradient { return true }
        if layer.kind == .replicator && layer.rotationStep != 0 { return true }
        if layer.rotation != 0 && layer.kind != .video && layer.kind != .emitter { return true }
        return false
    }

    private static func shortID(_ id: UUID) -> String {
        String(id.uuidString.prefix(8)).lowercased()
    }

    private static func flatten(_ layers: [CAPGLayer]) -> [CAPGLayer] {
        var out: [CAPGLayer] = []
        for layer in layers {
            out.append(layer)
            out.append(contentsOf: flatten(layer.children))
        }
        return out
    }

    /// Renders a layer (with its children) through a real CALayer
    /// tree into a JPEG, at 2x. The returned size is the rotated
    /// bounding box when the layer is rotated.
    static func bake(layer: CAPGLayer) -> (data: Data, size: CGSize)? {
        let w = CGFloat(layer.width)
        let h = CGFloat(layer.height)
        let radians = CGFloat(layer.rotation) * .pi / 180
        let size: CGSize
        if layer.rotation != 0 {
            let cosA = abs(cos(radians)), sinA = abs(sin(radians))
            size = CGSize(width: w * cosA + h * sinA, height: w * sinA + h * cosA)
        } else {
            size = CGSize(width: w, height: h)
        }
        guard size.width > 0, size.height > 0 else { return nil }
        let content = makeCALayer(layer)
        content.frame = CGRect(x: 0, y: 0, width: w, height: h)
        content.position = CGPoint(x: size.width / 2, y: size.height / 2)
        if layer.rotation != 0 {
            content.transform = CATransform3DMakeRotation(radians, 0, 0, 1)
        }
        let container = CALayer()
        container.frame = CGRect(origin: .zero, size: size)
        container.addSublayer(content)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            container.render(in: ctx.cgContext)
        }
        guard let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        return (data, size)
    }

    /// The real CALayer tree for a model layer — shared by the
    /// bake path and (in the editor) the video first-frame render.
    /// Positions are canvas coordinates; children are placed
    /// relative to their parent's center.
    static func makeCALayer(_ layer: CAPGLayer) -> CALayer {
        let w = CGFloat(layer.width)
        let h = CGFloat(layer.height)
        let base: CALayer
        switch layer.kind {
        case .text:
            let textLayer = CATextLayer()
            textLayer.string = layer.text
            textLayer.fontSize = CGFloat(layer.fontSize)
            textLayer.font = CTFontCreateWithName(fontNameForWeight(layer.fontWeight) as CFString, CGFloat(layer.fontSize), nil)
            textLayer.foregroundColor = UIColor(capgHex: layer.textColorHex).cgColor
            textLayer.alignmentMode = alignmentMode(layer.alignment)
            textLayer.isWrapped = true
            textLayer.contentsScale = 2
            base = textLayer
        case .gradient:
            let gradient = CAGradientLayer()
            gradient.colors = layer.gradientStops.map { UIColor(capgHex: $0.colorHex).cgColor }
            gradient.locations = layer.gradientStops.map { NSNumber(value: $0.location) }
            switch layer.gradientType {
            case "radial":
                gradient.type = .radial
                gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
                gradient.endPoint = CGPoint(x: 1, y: 0.5)
            case "conic":
                gradient.type = .conic
                gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
                gradient.endPoint = CGPoint(x: 1, y: 0.5)
            default:
                gradient.type = .axial
                let angle = CGFloat(layer.gradientAngle) * .pi / 180
                gradient.startPoint = CGPoint(x: 0.5 - 0.5 * sin(angle), y: 0.5 - 0.5 * cos(angle))
                gradient.endPoint = CGPoint(x: 0.5 + 0.5 * sin(angle), y: 0.5 + 0.5 * cos(angle))
            }
            base = gradient
        case .image:
            let imageLayer = CALayer()
            if let data = layer.imageData, let cgImage = UIImage(data: data)?.cgImage {
                imageLayer.contents = cgImage
                imageLayer.contentsGravity = .resizeAspectFill
            }
            base = imageLayer
        case .glass:
            let glass = CALayer()
            let alpha = 0.12 + 0.25 * CGFloat(layer.glassStrength)
            glass.backgroundColor = UIColor(white: 1, alpha: alpha).cgColor
            glass.cornerRadius = 24
            glass.borderColor = UIColor(white: 1, alpha: 0.4).cgColor
            glass.borderWidth = 1
            base = glass
        case .emitter:
            base = CALayer() // emitters are native CAML; baking one is a no-op tile
        case .replicator:
            base = CALayer()
        case .transform, .video, .basic:
            let shape = CALayer()
            if layer.kind == .basic {
                shape.backgroundColor = UIColor(capgHex: layer.fillHex).cgColor
                shape.borderColor = UIColor(capgHex: layer.borderHex).cgColor
                shape.borderWidth = CGFloat(layer.borderWidth)
                shape.cornerRadius = layer.shape == "circle" ? min(w, h) / 2 : CGFloat(layer.cornerRadius)
            }
            base = shape
        }
        base.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        base.position = CGPoint(x: w / 2, y: h / 2)
        base.opacity = Float(layer.opacity)
        base.isHidden = layer.hidden
        base.name = layer.name

        if layer.kind == .replicator, let source = layer.children.first {
            for i in 0..<max(1, layer.instanceCount) {
                let copy = makeCALayer(source)
                let scale = 1 + CGFloat(layer.scaleStep) * CGFloat(i)
                let cw = CGFloat(source.width) * scale
                let ch = CGFloat(source.height) * scale
                copy.bounds = CGRect(x: 0, y: 0, width: cw, height: ch)
                copy.position = CGPoint(
                    x: w / 2 + CGFloat(layer.offsetX) * CGFloat(i),
                    y: h / 2 + CGFloat(layer.offsetY) * CGFloat(i))
                if layer.rotationStep != 0 {
                    copy.transform = CATransform3DMakeRotation(CGFloat(layer.rotationStep * Double(i)) * .pi / 180, 0, 0, 1)
                }
                base.addSublayer(copy)
            }
        } else {
            for child in layer.children {
                let sub = makeCALayer(child)
                sub.position = CGPoint(
                    x: CGFloat(child.x - layer.x) + w / 2,
                    y: CGFloat(child.y - layer.y) + h / 2)
                base.addSublayer(sub)
            }
        }
        return base
    }

    private static func fontNameForWeight(_ weight: String) -> String {
        switch weight {
        case "bold", "semibold": return "Helvetica-Bold"
        case "light": return "Helvetica-Light"
        default: return "Helvetica"
        }
    }

    private static func alignmentMode(_ alignment: String) -> CATextLayerAlignmentMode {
        switch alignment {
        case "left": return .left
        case "right": return .right
        default: return .center
        }
    }

    // MARK: Assets

    private static func writeImageAsset(_ data: Data, prefix: String, to assetsDir: URL) throws -> String? {
        guard let image = UIImage(data: data), let cgImage = image.cgImage else { return nil }
        let scaled = scaledImage(cgImage, maxLongEdge: PosterBoardMaker.maxLongEdge)
        guard let jpg = UIImage(cgImage: scaled).jpegData(compressionQuality: 0.9) else { return nil }
        let file = "\(prefix)-\(UUID().uuidString.prefix(8)).jpg"
        try jpg.write(to: assetsDir.appendingPathComponent(file))
        return file
    }

    private static func scaledImage(_ image: CGImage, maxLongEdge: Int) -> CGImage {
        let scale = min(1.0, CGFloat(maxLongEdge) / CGFloat(max(image.width, image.height)))
        guard scale < 1.0 else { return image }
        let width = Int((CGFloat(image.width) * scale).rounded())
        let height = Int((CGFloat(image.height) * scale).rounded())
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    /// Soft white dot for emitter cells (snow / rain / sparkles).
    private static func writeDotAsset(to assetsDir: URL) throws {
        let size = CGSize(width: 64, height: 64)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor(white: 1, alpha: 0).cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [UIColor(white: 1, alpha: 1).cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray,
                locations: [0, 1])!
            cg.drawRadialGradient(gradient, startCenter: CGPoint(x: 32, y: 32), startRadius: 0, endCenter: CGPoint(x: 32, y: 32), endRadius: 32, options: [])
        }
        guard let png = image.pngData() else { return }
        try png.write(to: assetsDir.appendingPathComponent("dot.png"))
    }

    /// Video layers: first 12 seconds, sampled at most 30 fps,
    /// frames as JPEGs — the same limits as the photo/video maker.
    private static func writeVideoFrames(videoURL: URL, prefix: String, to assetsDir: URL, progress: @escaping (String) -> Void) throws -> (files: [String], width: Int, height: Int, duration: Double) {
        let asset = AVURLAsset(url: videoURL)
        guard let track = asset.tracks(withMediaType: .video).first else { throw CAPGExportError.videoUnreadable }
        let preferredTransform = track.preferredTransform
        let fps = Double(track.nominalFrameRate)
        guard fps > 0 else { throw CAPGExportError.videoUnreadable }
        let keepEvery = max(1, Int(ceil(fps / maxSampleFPS)))
        let sampleFPS = fps / Double(keepEvery)
        let maxFrames = Int(maxVideoDuration * sampleFPS)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
        ])
        reader.add(output)
        reader.startReading()
        let context = CIContext()
        var frameIndex = 0
        var written = 0
        var outWidth = 0
        var outHeight = 0
        var files: [String] = []
        while let sample = output.copyNextSampleBuffer(),
              let pixelBuffer = CMSampleBufferGetImageBuffer(sample) {
            let timestamp = CMSampleBufferGetPresentationTimeStamp(sample)
            if CMTimeGetSeconds(timestamp) > maxVideoDuration { break }
            if written >= maxFrames { break }
            defer { frameIndex += 1 }
            guard frameIndex % keepEvery == 0 else { continue }
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer).transformed(by: preferredTransform)
            let scale = min(1.0, CGFloat(PosterBoardMaker.maxLongEdge) / max(ciImage.extent.width, ciImage.extent.height))
            let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let cgImage = context.createCGImage(scaled, from: scaled.extent),
                  let jpg = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.7) else { continue }
            let file = "\(prefix)-\(written).jpg"
            try jpg.write(to: assetsDir.appendingPathComponent(file))
            files.append(file)
            outWidth = cgImage.width
            outHeight = cgImage.height
            written += 1
            if written % 30 == 0 { progress("Frame \(written)…") }
        }
        guard written > 0 else { throw CAPGExportError.videoUnreadable }
        return (files, outWidth, outHeight, Double(written) / sampleFPS)
    }

    // MARK: CAML

    private static func fmt(_ value: Double) -> String {
        String(format: "%g", value)
    }

    private static func xmlEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func mainCaml(
        project: CAPGProject,
        assets: [UUID: String],
        bakedSizes: [UUID: CGSize],
        videoFrames: [UUID: (files: [String], width: Int, height: Int, duration: Double)]
    ) -> String {
        let canvas = project.canvasSize
        let w = fmt(Double(canvas.width))
        let h = fmt(Double(canvas.height))
        let halfW = fmt(Double(canvas.width / 2))
        let halfH = fmt(Double(canvas.height / 2))
        var body = ""
        for layer in project.layers {
            body += camlLayer(layer, assets: assets, bakedSizes: bakedSizes, videoFrames: videoFrames, depth: 3)
        }
        return """
        <?xml version="1.0" encoding="UTF-8"?>

        <caml xmlns="http://www.apple.com/CoreAnimation/1.0">
        <CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(w) \(h)" contentsFormat="RGBA8" cornerCurve="circular" hidden="0" name="_FLOATING" position="\(halfW) \(halfH)">
        <sublayers>
        <CATransformLayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" allowsHitTesting="1" bounds="0 0 \(w) \(h)" contentsFormat="RGBA8" cornerCurve="circular" name="Chip" position="\(halfW) \(halfH)">
        <sublayers>
        \(body)</sublayers>
        </CATransformLayer>
        </sublayers>
        <states>
        <LKState name="Locked">
        <elements/>
        </LKState>
        <LKState name="Unlock">
        <elements/>
        </LKState>
        <LKState name="Sleep">
        <elements/>
        </LKState>
        </states>
        <stateTransitions>
        <LKStateTransition fromState="*" toState="Unlock">
        <elements/>
        </LKStateTransition>
        <LKStateTransition fromState="Unlock" toState="*">
        <elements/>
        </LKStateTransition>
        <LKStateTransition fromState="*" toState="Locked">
        <elements/>
        </LKStateTransition>
        <LKStateTransition fromState="Locked" toState="*">
        <elements/>
        </LKStateTransition>
        <LKStateTransition fromState="*" toState="Sleep">
        <elements/>
        </LKStateTransition>
        <LKStateTransition fromState="Sleep" toState="*">
        <elements/>
        </LKStateTransition>
        </stateTransitions>
        </CALayer>
        </caml>
        """
    }

    private static func camlLayer(
        _ layer: CAPGLayer,
        assets: [UUID: String],
        bakedSizes: [UUID: CGSize],
        videoFrames: [UUID: (files: [String], width: Int, height: Int, duration: Double)],
        depth: Int
    ) -> String {
        let pad = String(repeating: " ", count: depth)
        let name = xmlEscape(layer.name)
        let opacity = fmt(layer.opacity)
        let hidden = layer.hidden ? "1" : "0"

        // Baked layers (gradient / rotated) ship as one JPEG.
        // A rotation animation is dropped here: the static
        // rotation is already baked into the image.
        if let file = assets[layer.id], needsBaking(layer) {
            let size = bakedSizes[layer.id] ?? CGSize(width: layer.width, height: layer.height)
            let animations = layer.animation?.keyPath == .rotation ? "" : camlAnimations(layer, depth: depth + 1)
            return """
            \(pad)<CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(fmt(Double(size.width))) \(fmt(Double(size.height)))" contentsFormat="RGBA8" cornerCurve="circular" hidden="\(hidden)" name="\(name)" opacity="\(opacity)" position="\(fmt(layer.x)) \(fmt(layer.y))">
            \(pad)<contents type="CGImage" src="assets/\(file)"/>
            \(pad)\(animations)</CALayer>
            """
        }

        switch layer.kind {
        case .text:
            let color = UIColor(capgHex: layer.textColorHex).capgCamlComponents
            let fontName: String
            switch layer.fontWeight {
            case "bold": fontName = "Helvetica-Bold"
            case "semibold": fontName = "Helvetica-Bold"
            case "light": fontName = "Helvetica-Light"
            default: fontName = "Helvetica"
            }
            return """
            \(pad)<CATextLayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(fmt(layer.width)) \(fmt(layer.height))" contentsFormat="RGBA8" cornerCurve="circular" hidden="\(hidden)" name="\(name)" opacity="\(opacity)" position="\(fmt(layer.x)) \(fmt(layer.y))" alignmentMode="\(xmlEscape(layer.alignment))" font="\(fontName)" fontSize="\(fmt(layer.fontSize))" foregroundColor="\(color)" string="\(xmlEscape(layer.text))" wrapped="1">
            \(pad)\(camlAnimations(layer, depth: depth + 1))</CATextLayer>
            """
        case .basic:
            let fill = UIColor(capgHex: layer.fillHex).capgCamlComponents
            let border = UIColor(capgHex: layer.borderHex).capgCamlComponents
            let radius = layer.shape == "circle" ? min(layer.width, layer.height) / 2 : layer.cornerRadius
            return """
            \(pad)<CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" backgroundColor="\(fill)" borderColor="\(border)" borderWidth="\(fmt(layer.borderWidth))" bounds="0 0 \(fmt(layer.width)) \(fmt(layer.height))" contentsFormat="RGBA8" cornerCurve="circular" cornerRadius="\(fmt(radius))" hidden="\(hidden)" name="\(name)" opacity="\(opacity)" position="\(fmt(layer.x)) \(fmt(layer.y))">
            \(pad)\(camlAnimations(layer, depth: depth + 1))</CALayer>
            """
        case .image:
            let contents = assets[layer.id].map { "\(pad)<contents type=\"CGImage\" src=\"assets/\($0)\"/>\n" } ?? ""
            return """
            \(pad)<CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(fmt(layer.width)) \(fmt(layer.height))" contentsFormat="RGBA8" cornerCurve="circular" hidden="\(hidden)" name="\(name)" opacity="\(opacity)" position="\(fmt(layer.x)) \(fmt(layer.y))">
            \(contents)\(pad)\(camlAnimations(layer, depth: depth + 1))</CALayer>
            """
        case .video:
            guard let video = videoFrames[layer.id] else {
                // No frames sampled (e.g. the video was removed):
                // fall back to a still first frame if one was
                // written, otherwise an empty tile.
                let contents = assets[layer.id].map { "\(pad)<contents type=\"CGImage\" src=\"assets/\($0)\"/>\n" } ?? ""
                return """
                \(pad)<CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(fmt(layer.width)) \(fmt(layer.height))" contentsFormat="RGBA8" cornerCurve="circular" hidden="\(hidden)" name="\(name)" opacity="\(opacity)" position="\(fmt(layer.x)) \(fmt(layer.y))">
                \(contents)\(pad)</CALayer>
                """
            }
            var values = ""
            for file in video.files {
                values += "\(pad)\t\t\t<CGImage src=\"assets/\(file)\"/>\n"
            }
            return """
            \(pad)<CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(fmt(layer.width)) \(fmt(layer.height))" contentsFormat="RGBA8" cornerCurve="circular" hidden="\(hidden)" name="\(name)" opacity="\(opacity)" position="\(fmt(layer.x)) \(fmt(layer.y))">
            \(pad)<contents type="CGImage" src="assets/\(video.files[0])"/>
            \(pad)<animations>
            \(pad)<animation type="CAKeyframeAnimation" calculationMode="linear" keyPath="contents" beginTime="1e-100" duration="\(fmt(video.duration))" removedOnCompletion="0" repeatCount="inf" repeatDuration="0" speed="1" timeOffset="0" autoreverses="1">
            \(pad)<values>
            \(values)\(pad)</values>
            \(pad)</animation>
            \(camlAnimationElement(layer, depth: depth + 1))\(pad)</animations>
            \(pad)</CALayer>
            """
        case .emitter:
            let color = UIColor(capgHex: layer.emitterColorHex).capgCamlComponents
            // emitterPosition is in the layer's own coordinate
            // space (bounds origin top-left), not the canvas.
            let shape: String
            let size: String
            let position: String
            let longitude: Double
            switch layer.emitterPreset {
            case "rain":
                shape = "line"; size = "\(fmt(layer.width)) 1"
                position = "\(fmt(layer.width / 2)) 0"; longitude = .pi
            case "sparkles":
                shape = "rectangle"; size = "\(fmt(layer.width)) \(fmt(layer.height))"
                position = "\(fmt(layer.width / 2)) \(fmt(layer.height / 2))"; longitude = 0
            default: // snow
                shape = "line"; size = "\(fmt(layer.width)) 1"
                position = "\(fmt(layer.width / 2)) 0"; longitude = .pi
            }
            return """
            \(pad)<CAEmitterLayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(fmt(layer.width)) \(fmt(layer.height))" contentsFormat="RGBA8" cornerCurve="circular" hidden="\(hidden)" name="\(name)" opacity="\(opacity)" position="\(fmt(layer.x)) \(fmt(layer.y))" emitterPosition="\(position)" emitterShape="\(shape)" emitterSize="\(size)">
            \(pad)<emitterCells>
            \(pad)<CAEmitterCell name="cell" birthRate="\(fmt(layer.birthRate))" lifetime="\(fmt(layer.lifetime))" velocity="\(fmt(layer.velocity))" velocityRange="\(fmt(layer.velocity * 0.5))" emissionLongitude="\(fmt(longitude))" emissionRange="\(fmt(0.5))" scale="\(fmt(layer.emitterScale))" scaleRange="\(fmt(0.5))" color="\(color)">
            \(pad)<contents type="CGImage" src="assets/dot.png"/>
            \(pad)</CAEmitterCell>
            \(pad)</emitterCells>
            \(pad)\(camlAnimations(layer, depth: depth + 1))</CAEmitterLayer>
            """
        case .replicator:
            // Rotation-step replicators are baked above; here the
            // copies are literal layers with position offsets.
            guard let source = layer.children.first else {
                return "\(pad)<CALayer hidden=\"1\" name=\"\(name)\"/>\n"
            }
            var out = ""
            for i in 0..<max(1, layer.instanceCount) {
                var copy = source
                copy.x = layer.x + layer.offsetX * Double(i)
                copy.y = layer.y + layer.offsetY * Double(i)
                let scale = 1 + layer.scaleStep * Double(i)
                copy.width = source.width * scale
                copy.height = source.height * scale
                copy.name = "\(source.name) \(i + 1)"
                out += camlLayer(copy, assets: assets, bakedSizes: bakedSizes, videoFrames: videoFrames, depth: depth)
            }
            return out
        case .glass:
            let alpha = 0.12 + 0.25 * layer.glassStrength
            return """
            \(pad)<CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" backgroundColor="1 1 1 \(fmt(alpha))" borderColor="1 1 1 0.4" borderWidth="1" bounds="0 0 \(fmt(layer.width)) \(fmt(layer.height))" contentsFormat="RGBA8" cornerCurve="circular" cornerRadius="24" hidden="\(hidden)" name="\(name)" opacity="\(opacity)" position="\(fmt(layer.x)) \(fmt(layer.y))">
            \(pad)\(camlAnimations(layer, depth: depth + 1))</CALayer>
            """
        case .transform:
            var children = ""
            for child in layer.children {
                children += camlLayer(child, assets: assets, bakedSizes: bakedSizes, videoFrames: videoFrames, depth: depth + 2)
            }
            return """
            \(pad)<CATransformLayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(fmt(layer.width)) \(fmt(layer.height))" contentsFormat="RGBA8" cornerCurve="circular" hidden="\(hidden)" name="\(name)" opacity="\(opacity)" position="\(fmt(layer.x)) \(fmt(layer.y))">
            \(pad)<sublayers>
            \(children)\(pad)</sublayers>
            \(pad)\(camlAnimations(layer, depth: depth + 1))</CATransformLayer>
            """
        case .gradient:
            // Gradients are baked above; this is unreachable.
            return "\(pad)<CALayer hidden=\"1\" name=\"\(name)\"/>\n"
        }
    }

    private static func camlAnimations(_ layer: CAPGLayer, depth: Int) -> String {
        let element = camlAnimationElement(layer, depth: depth + 1)
        guard !element.isEmpty else { return "" }
        let pad = String(repeating: " ", count: depth)
        return """
        <animations>
        \(element)\(pad)</animations>
        """
    }

    /// One <animation .../> element (no wrapping <animations>),
    /// so the video case can share its block with the contents
    /// keyframe animation.
    private static func camlAnimationElement(_ layer: CAPGLayer, depth: Int) -> String {
        guard let animation = layer.animation else { return "" }
        let pad = String(repeating: " ", count: depth)
        let from: String
        let to: String
        switch animation.keyPath {
        case .rotation:
            from = fmt(animation.fromValue * .pi / 180)
            to = fmt(animation.toValue * .pi / 180)
        default:
            from = fmt(animation.fromValue)
            to = fmt(animation.toValue)
        }
        return "\(pad)<animation type=\"CABasicAnimation\" keyPath=\"\(animation.keyPath.camlKeyPath)\" fromValue=\"\(from)\" toValue=\"\(to)\" beginTime=\"1e-100\" duration=\"\(fmt(animation.duration))\" removedOnCompletion=\"0\" repeatCount=\"\(animation.loop ? "inf" : "1")\" autoreverses=\"\(animation.autoreverses ? 1 : 0)\"/>\n"
    }

    private static func indexXml(width: Double, height: Double) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>assetManifest</key>
            <string>assetManifest.caml</string>
            <key>documentHeight</key>
            <real>\(fmt(height))</real>
            <key>documentResizesToView</key>
            <true/>
            <key>documentWidth</key>
            <real>\(fmt(width))</real>
            <key>dynamicGuidesEnabled</key>
            <true/>
            <key>geometryFlipped</key>
            <false/>
            <key>guidesEnabled</key>
            <true/>
            <key>interactiveMouseEventsEnabled</key>
            <true/>
            <key>interactiveShowsCursor</key>
            <true/>
            <key>interactiveTouchEventsEnabled</key>
            <false/>
            <key>loopEnd</key>
            <real>0.0</real>
            <key>loopStart</key>
            <real>0.0</real>
            <key>loopingEnabled</key>
            <false/>
            <key>multitouchDisablesMouse</key>
            <false/>
            <key>multitouchEnabled</key>
            <false/>
            <key>presentationMouseEventsEnabled</key>
            <true/>
            <key>presentationShowsCursor</key>
            <true/>
            <key>presentationTouchEventsEnabled</key>
            <false/>
            <key>rootDocument</key>
            <string>main.caml</string>
            <key>savesWindowFrame</key>
            <false/>
            <key>scalesToFitInPlayer</key>
            <true/>
            <key>showsTouches</key>
            <true/>
            <key>snappingEnabled</key>
            <true/>
            <key>timelineMarkers</key>
            <string>[(null)]</string>
            <key>touchesColor</key>
            <string>1 1 0 0.8</string>
            <key>unitsInPixelsInPlayer</key>
            <true/>
        </dict>
        </plist>
        """
    }
}
