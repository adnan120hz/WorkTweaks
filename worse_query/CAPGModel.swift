import Foundation
import SwiftUI
import UIKit

// MARK: - CA Playground layer editor: project model
//
// Original Swift model of the layer system documented at
// https://caplayground.mintlify.app (CAPlayground, web editor for
// animated iOS wallpapers). No CAPlayground code is used anywhere
// here — the model is written from scratch from the documented
// layer types, properties, animations and states:
//
//   - 9 layer kinds: Text, Basic (shape), Gradient, Image, Video,
//     Emitter, Replicator, Liquid Glass, Transform (Gyro / 3D)
//   - Geometry + opacity + blend mode + filters per layer
//   - Groups / sublayers: every layer can hold children
//   - Keyframe animations per layer (keyPath, duration, loop)
//   - States: Locked / Unlock / Sleep overrides per layer
//   - Export: .tendies-style PosterBoard descriptor via
//     CAPGExport (main.caml + index.xml + assets), installed
//     through the app's existing PosterBoardManager path.
//
// Canvas coordinates are points in the device's screen bounds
// (origin top-left), the same space CAML uses. Layers are stored
// back-to-front: layers[0] is the backmost, like CAPlayground's
// list (top of the list = back).
//
// v1 scope (see CAPGExport for the export side): the model holds
// everything above, but the project itself lives in memory only
// (no save / load to disk yet) and video layers export their
// first frame as a still until frame-animation export lands.

enum CAPGLayerKind: String, Codable, CaseIterable {
    case text
    case basic
    case gradient
    case image
    case video
    case emitter
    case replicator
    case glass
    case transform

    var title: String {
        switch self {
        case .text: return "Text"
        case .basic: return "Basic"
        case .gradient: return "Gradient"
        case .image: return "Image"
        case .video: return "Video"
        case .emitter: return "Emitter"
        case .replicator: return "Replicator"
        case .glass: return "Liquid Glass"
        case .transform: return "Transform"
        }
    }

    var systemImage: String {
        switch self {
        case .text: return "textformat"
        case .basic: return "square.fill"
        case .gradient: return "rainbow"
        case .image: return "photo"
        case .video: return "video"
        case .emitter: return "sparkles"
        case .replicator: return "square.grid.3x3.fill"
        case .glass: return "square.on.square"
        case .transform: return "gyroscope"
        }
    }
}

enum CAPGBlendMode: String, Codable, CaseIterable {
    case normal
    case multiply
    case screen
    case overlay
    case softLight

    var title: String {
        switch self {
        case .normal: return "Normal"
        case .multiply: return "Multiply"
        case .screen: return "Screen"
        case .overlay: return "Overlay"
        case .softLight: return "Soft Light"
        }
    }

    /// SwiftUI blend mode for the canvas preview. Export does
    /// not serialize blend modes yet (see CAPGExport).
    var swiftUI: BlendMode {
        switch self {
        case .normal: return .normal
        case .multiply: return .multiply
        case .screen: return .screen
        case .overlay: return .overlay
        case .softLight: return .softLight
        }
    }
}

/// PosterBoard states. `base` is the canvas as edited; the other
/// three are the states CAPlayground transitions between.
enum CAPGState: String, Codable, CaseIterable {
    case base
    case locked
    case unlock
    case sleep

    var title: String {
        switch self {
        case .base: return "Base"
        case .locked: return "Locked"
        case .unlock: return "Unlock"
        case .sleep: return "Sleep"
        }
    }
}

enum CAPGAnimationKeyPath: String, Codable, CaseIterable {
    case opacity
    case positionX
    case positionY
    case rotation
    case scale

    var title: String {
        switch self {
        case .opacity: return "Opacity"
        case .positionX: return "Position X"
        case .positionY: return "Position Y"
        case .rotation: return "Rotation"
        case .scale: return "Scale"
        }
    }

    /// CAML keyPath, as used by CAPlayground's own tutorials
    /// (e.g. `transform.rotation.z` for a rotating square).
    var camlKeyPath: String {
        switch self {
        case .opacity: return "opacity"
        case .positionX: return "position.x"
        case .positionY: return "position.y"
        case .rotation: return "transform.rotation.z"
        case .scale: return "transform.scale"
        }
    }
}

/// One keyframe animation on a layer (v1: a single from -> to
/// animation per layer, like CAPlayground's Animations tab with
/// two key values).
struct CAPGAnimation: Codable, Equatable {
    var keyPath: CAPGAnimationKeyPath = .opacity
    var fromValue: Double = 0
    var toValue: Double = 1
    var duration: Double = 2
    var loop: Bool = true
    var autoreverses: Bool = false
}

/// Per-state override: what changes about a layer when the
/// device is in this state (opacity and/or offset). The preview
/// applies these; export of LKState elements is still pending
/// (CAPGExport).
struct CAPGStateOverride: Codable, Equatable {
    var opacity: Double?
    var offsetX: Double = 0
    var offsetY: Double = 0
}

struct CAPGGradientStop: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var colorHex: String
    var location: Double // 0...1

    init(colorHex: String, location: Double) {
        self.colorHex = colorHex
        self.location = location
    }
}

struct CAPGLayer: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var kind: CAPGLayerKind
    // Center + size in canvas points.
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var rotation: Double = 0 // degrees
    var opacity: Double = 1
    var hidden: Bool = false
    var blendMode: CAPGBlendMode = .normal
    var blur: Double = 0 // preview only in v1 (see CAPGExport)
    var children: [CAPGLayer] = []

    // Text
    var text: String = "Hello"
    var fontSize: Double = 34
    var fontWeight: String = "bold" // regular / semibold / bold / light
    var textColorHex: String = "#FFFFFF"
    var alignment: String = "center" // left / center / right

    // Basic (shape)
    var shape: String = "rounded" // rectangle / circle / rounded
    var fillHex: String = "#FF3B30"
    var borderHex: String = "#FFFFFF"
    var borderWidth: Double = 0
    var cornerRadius: Double = 24

    // Gradient
    var gradientType: String = "linear" // linear / radial / conic
    var gradientAngle: Double = 180 // degrees, linear only (0 = up)
    var gradientStops: [CAPGGradientStop] = [
        CAPGGradientStop(colorHex: "#0A84FF", location: 0),
        CAPGGradientStop(colorHex: "#BF5AF2", location: 1),
    ]

    // Image (JPEG data, kept in memory with the project)
    var imageData: Data?

    // Video (path of the session temp copy picked from Photos;
    // valid for this editing session only, not persisted)
    var videoPath: String?

    // Emitter
    var emitterPreset: String = "snow" // snow / rain / sparkles
    var birthRate: Double = 12
    var lifetime: Double = 8
    var velocity: Double = 40
    var emitterScale: Double = 1
    var emitterColorHex: String = "#FFFFFF"

    // Replicator (copies of children[0] at export)
    var instanceCount: Int = 5
    var offsetX: Double = 60
    var offsetY: Double = 0
    var rotationStep: Double = 0
    var scaleStep: Double = 0 // e.g. -0.1 shrinks each copy 10%

    // Liquid Glass
    var glassStrength: Double = 0.5 // 0...1

    // Transform (Gyro / 3D container)
    var gyroEnabled: Bool = true
    var gyroDepth: Double = 24 // preview parallax points at full tilt

    var animation: CAPGAnimation?
    var stateOverrides: [String: CAPGStateOverride] = [:]

    // MARK: Factories

    static func make(kind: CAPGLayerKind, canvas: CGSize) -> CAPGLayer {
        let cx = Double(canvas.width / 2)
        let cy = Double(canvas.height / 2)
        switch kind {
        case .text:
            return CAPGLayer(name: "Text", kind: kind, x: cx, y: cy, width: 320, height: 60)
        case .basic:
            return CAPGLayer(name: "Shape", kind: kind, x: cx, y: cy, width: 220, height: 220)
        case .gradient:
            return CAPGLayer(name: "Gradient", kind: kind, x: cx, y: cy, width: Double(canvas.width), height: Double(canvas.height))
        case .image:
            return CAPGLayer(name: "Image", kind: kind, x: cx, y: cy, width: 300, height: 300)
        case .video:
            return CAPGLayer(name: "Video", kind: kind, x: cx, y: cy, width: Double(canvas.width), height: Double(canvas.height))
        case .emitter:
            return CAPGLayer(name: "Snow", kind: kind, x: cx, y: cy, width: Double(canvas.width), height: Double(canvas.height))
        case .replicator:
            var layer = CAPGLayer(name: "Replicator", kind: kind, x: cx, y: cy, width: 300, height: 120)
            var source = CAPGLayer(name: "Shape", kind: .basic, x: 0, y: 0, width: 60, height: 60)
            source.fillHex = "#FF9F0A"
            source.cornerRadius = 14
            layer.children = [source]
            return layer
        case .glass:
            return CAPGLayer(name: "Glass", kind: kind, x: cx, y: cy, width: 300, height: 180)
        case .transform:
            var layer = CAPGLayer(name: "Gyro", kind: kind, x: cx, y: cy, width: Double(canvas.width), height: Double(canvas.height))
            var star = CAPGLayer(name: "Text", kind: .text, x: cx, y: cy, width: 320, height: 60)
            star.text = "Tilt me"
            layer.children = [star]
            return layer
        }
    }

    /// Effective opacity / offset for a preview state.
    func effectiveOpacity(for state: CAPGState) -> Double {
        if state == .base { return opacity }
        return stateOverrides[state.rawValue]?.opacity ?? opacity
    }

    func effectiveOffset(for state: CAPGState) -> CGSize {
        if state == .base { return .zero }
        let o = stateOverrides[state.rawValue]
        return CGSize(width: o?.offsetX ?? 0, height: o?.offsetY ?? 0)
    }
}

struct CAPGProject: Codable, Equatable {
    var name: String = "Custom"
    var canvasWidth: Double
    var canvasHeight: Double
    var backgroundHex: String = "#000000"
    var layers: [CAPGLayer] = []

    var canvasSize: CGSize { CGSize(width: canvasWidth, height: canvasHeight) }

    /// Starter project: a full-screen gradient, a rounded shape
    /// and a title — so the first open shows the editor working
    /// instead of an empty canvas.
    static func starter() -> CAPGProject {
        let screen = UIScreen.main.bounds.size
        var project = CAPGProject(name: "Custom", canvasWidth: Double(screen.width), canvasHeight: Double(screen.height))
        let gradient = CAPGLayer.make(kind: .gradient, canvas: screen)
        var shape = CAPGLayer.make(kind: .basic, canvas: screen)
        shape.fillHex = "#FF375F"
        shape.width = 200
        shape.height = 200
        shape.cornerRadius = 50
        shape.animation = CAPGAnimation(keyPath: .rotation, fromValue: 0, toValue: 360, duration: 12, loop: true, autoreverses: false)
        let text = CAPGLayer.make(kind: .text, canvas: screen)
        return project.with(layers: [gradient, shape, text])
    }

    private func with(layers: [CAPGLayer]) -> CAPGProject {
        var copy = self
        copy.layers = layers
        return copy
    }
}

// MARK: - Color helpers

extension UIColor {
    /// Parses "#RRGGBB" or "#RRGGBBAA". Falls back to white.
    convenience init(capgHex: String) {
        var hex = capgHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&value)
        let r, g, b, a: CGFloat
        if hex.count == 8 {
            r = CGFloat((value >> 24) & 0xFF) / 255
            g = CGFloat((value >> 16) & 0xFF) / 255
            b = CGFloat((value >> 8) & 0xFF) / 255
            a = CGFloat(value & 0xFF) / 255
        } else {
            r = CGFloat((value >> 16) & 0xFF) / 255
            g = CGFloat((value >> 8) & 0xFF) / 255
            b = CGFloat(value & 0xFF) / 255
            a = 1
        }
        self.init(red: r, green: g, blue: b, alpha: a)
    }

    var capgHexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        if a >= 0.999 {
            return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
        }
        return String(format: "#%02X%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255), Int(a * 255))
    }

    /// "r g b a" floats for CAML color attributes.
    var capgCamlComponents: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%.3f %.3f %.3f %.3f", r, g, b, a)
    }
}
