import AVFoundation
import Combine
import CoreMotion
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - CA Playground layer editor
//
// On-device layer editor modelled on CAPlayground
// (https://caplayground.mintlify.app): layers panel, canvas
// preview, inspector, state switcher (Base / Locked / Unlock /
// Sleep), and Export & Apply through the app's existing
// PosterBoard path (CAPGExport -> installBuiltDescriptor).
//
// The preview renders the layer tree live (emitters animate,
// gyro layers parallax with device tilt, keyframe animations
// play). Export builds a real PosterBoard descriptor — see
// CAPGExport for what the CAML can and cannot carry yet.
//
// The project lives in memory for this editing session only
// (no save / load to disk yet).

struct CAPGEditorView: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @ObservedObject var manager: PosterBoardManager

    @State private var project: CAPGProject
    @State private var selectedID: UUID?
    @State private var previewState: CAPGState = .base
    @State private var isPlaying = true
    @State private var pickerKind: CAPGPickerKind?
    @State private var pendingLayerID: UUID?
    @State private var isBuilding = false
    @State private var progressText = ""
    @State private var errorMessage: String?
    @State private var showRespringChoice = false
    @State private var showManualRestartGuide = false
    @StateObject private var motion = CAPGMotionManager()

    init(manager: PosterBoardManager) {
        self.manager = manager
        _project = State(initialValue: CAPGProject.starter())
    }

    private var canvas: CGSize { project.canvasSize }

    private var flatLayers: [(layer: CAPGLayer, depth: Int)] {
        var out: [(CAPGLayer, Int)] = []
        func walk(_ layers: [CAPGLayer], depth: Int) {
            for layer in layers {
                out.append((layer, depth))
                walk(layer.children, depth: depth + 1)
            }
        }
        walk(project.layers, depth: 0)
        return out
    }

    private var hasGyroLayer: Bool {
        flatLayers.contains { $0.layer.kind == .transform && $0.layer.gyroEnabled }
    }

    var body: some View {
        WTGlassPage {
            WTSectionCard(header: wtLang.tr("Wallpaper"), footer: wtLang.tr("Layer editor modelled on CA Playground. Animations play on the lock screen after install.")) {
                TextField(wtLang.tr("Wallpaper name"), text: $project.name)
                    .disableAutocorrection(true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
            }

            WTSectionCard(header: wtLang.tr("Preview")) {
                VStack(spacing: 10) {
                    Picker(wtLang.tr("State"), selection: $previewState) {
                        ForEach(CAPGState.allCases, id: \.self) { state in
                            Text(wtLang.tr(state.title)).tag(state)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)

                    GeometryReader { geo in
                        let scale = min(geo.size.width / canvas.width, (geo.size.height) / canvas.height, 1)
                        ZStack(alignment: .topLeading) {
                            Color(UIColor(capgHex: project.backgroundHex))
                            ForEach(project.layers) { layer in
                                CAPGLayerPreview(
                                    layer: layer,
                                    state: previewState,
                                    tilt: motion.tilt,
                                    isPlaying: isPlaying,
                                    selectedID: selectedID,
                                    onSelect: { selectedID = $0 }
                                )
                            }
                        }
                        .frame(width: canvas.width, height: canvas.height)
                        .scaleEffect(scale, anchor: .topLeading)
                        .frame(width: canvas.width * scale, height: canvas.height * scale)
                        .clipped()
                        .cornerRadius(18)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    }
                    .frame(height: 420)

                    Toggle(wtLang.tr("Play animations"), isOn: $isPlaying)
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                        .simultaneousGesture(TapGesture().onEnded { _ in SoundEffects.playTap() })
                }
            }

            WTSectionCard(header: wtLang.tr("Layers")) {
                VStack(alignment: .leading, spacing: 0) {
                    if flatLayers.isEmpty {
                        Text(wtLang.tr("No layers yet — add one below."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    } else {
                        ForEach(Array(flatLayers.enumerated()), id: \.element.layer.id) { index, entry in
                            if index > 0 {
                                Divider().padding(.leading, 14)
                            }
                            layerRow(entry.layer, depth: entry.depth)
                        }
                    }
                    Divider().padding(.leading, 14)
                    Menu {
                        ForEach(CAPGLayerKind.allCases, id: \.self) { kind in
                            Button {
                                addLayer(kind: kind)
                            } label: {
                                Label(kind.title, systemImage: kind.systemImage)
                            }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Label(wtLang.tr("Add Layer…"), systemImage: "plus")
                                .font(.subheadline)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !progressText.isEmpty || manager.lastResult != nil {
                WTSectionCard {
                    VStack(alignment: .leading, spacing: 4) {
                        if !progressText.isEmpty {
                            Text(progressText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let result = manager.lastResult {
                            Text(result)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }

            WTSectionCard(footer: wtLang.tr("A respring is required before a new wallpaper appears in the gallery.")) {
                Button {
                    buildAndInstall()
                } label: {
                    HStack(spacing: 10) {
                        Label(wtLang.tr("Build & Install Wallpaper"), systemImage: "wand.and.stars")
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 0)
                        if isBuilding || manager.isBusy {
                            ProgressView()
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isBuilding || manager.isBusy || project.layers.isEmpty)
            }
        }
        .navigationTitle(wtLang.tr("CA Playground"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(
            get: { selectedID != nil },
            set: { if !$0 { selectedID = nil } }
        )) {
            if let id = selectedID {
                CAPGLayerInspector(layer: layerBinding(id: id), onDelete: {
                    project = project.removingLayer(id: id)
                    selectedID = nil
                }, onPickMedia: { kind in
                    pendingLayerID = id
                    pickerKind = kind
                })
            }
        }
        .sheet(item: $pickerKind) { kind in
            CAPGMediaPicker(filter: kind == .photo ? .images : .videos) { result in
                handlePicked(result, kind: kind)
            }
        }
        .alert(wtLang.tr("Could Not Build"), isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(wtLang.tr("OK")) { }
        } message: {
            Text(errorMessage ?? "")
        }
        .confirmationDialog(wtLang.tr("PosterBoard Updated"), isPresented: $showRespringChoice, titleVisibility: .visible) {
            Button(wtLang.tr("Respring")) { RespringCenter.shared.trigger() }
            Button(wtLang.tr("Restart Device")) { showManualRestartGuide = true }
            Button(wtLang.tr("Later"), role: .cancel) { }
        } message: {
            Text(wtLang.tr("SpringBoard loads the wallpaper store when it starts — respring or restart to see the change in the wallpaper gallery."))
        }
        .alert(ManualRestartGuide.title, isPresented: $showManualRestartGuide) {
            Button(wtLang.tr("OK")) { }
        } message: {
            Text(ManualRestartGuide.message)
        }
        .onAppear { updateMotion() }
        .onDisappear { motion.stop() }
        .onChange(of: project.layers) { _ in updateMotion() }
    }

    // MARK: Layer list

    private func layerRow(_ layer: CAPGLayer, depth: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: layer.kind.systemImage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            Button {
                selectedID = layer.id
            } label: {
                HStack(spacing: 6) {
                    Text(layer.name)
                        .font(.subheadline)
                        .lineLimit(1)
                    Text(layer.kind.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if layer.hidden {
                        Image(systemName: "eye.slash")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            Button {
                project = project.movingLayer(id: layer.id, forward: true)
            } label: {
                Image(systemName: "chevron.up")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            Button {
                project = project.movingLayer(id: layer.id, forward: false)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            Button {
                project = project.removingLayer(id: layer.id)
                if selectedID == layer.id { selectedID = nil }
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 14 + CGFloat(depth) * 16)
        .padding(.trailing, 14)
        .padding(.vertical, 9)
    }

    // MARK: Add / pick

    private func addLayer(kind: CAPGLayerKind) {
        if kind == .image {
            pickerKind = .photo
            return
        }
        if kind == .video {
            pickerKind = .video
            return
        }
        let layer = CAPGLayer.make(kind: kind, canvas: canvas)
        // A new layer goes on top when nothing is selected;
        // with a layer selected it becomes its sublayer, like
        // CAPlayground.
        if let selected = selectedID {
            project = project.addingSublayer(layer, to: selected)
        } else {
            project.layers.append(layer)
        }
        selectedID = layer.id
    }

    private func handlePicked(_ result: PHPickerResult, kind: CAPGPickerKind) {
        let provider = result.itemProvider
        if kind == .photo {
            guard provider.canLoadObject(ofClass: UIImage.self) else { return }
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                DispatchQueue.main.async {
                    guard let image = object as? UIImage else { return }
                    self.applyPickedPhoto(image)
                }
            }
        } else {
            guard provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) else { return }
            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, _ in
                guard let url else { return }
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent("capg-video-\(UUID().uuidString).mov")
                do {
                    try FileManager.default.copyItem(at: url, to: copy)
                } catch {
                    DispatchQueue.main.async { self.errorMessage = self.wtLang.tr("Could not read this video: %@", error.localizedDescription) }
                    return
                }
                let thumbnail = CAPGEditorView.firstFrameThumbnail(videoURL: copy)
                DispatchQueue.main.async {
                    self.applyPickedVideo(url: copy, thumbnail: thumbnail)
                }
            }
        }
    }

    private func applyPickedPhoto(_ image: UIImage) {
        // Replacing the photo of the layer the picker was opened
        // from (inspector), otherwise a new image layer.
        if let id = pendingLayerID, var layer = project.findLayer(id: id) {
            layer.imageData = image.jpegData(compressionQuality: 0.9)
            project = project.updatingLayer(id: id, with: layer)
            pendingLayerID = nil
            return
        }
        var layer = CAPGLayer.make(kind: .image, canvas: canvas)
        layer.imageData = image.jpegData(compressionQuality: 0.9)
        if image.size.width > 0 {
            layer.width = min(320, Double(canvas.width))
            layer.height = layer.width * Double(image.size.height / image.size.width)
        }
        project.layers.append(layer)
        selectedID = layer.id
    }

    private func applyPickedVideo(url: URL, thumbnail: UIImage?) {
        if let id = pendingLayerID, var layer = project.findLayer(id: id) {
            layer.videoPath = url.path
            if let thumbnail { layer.imageData = thumbnail.jpegData(compressionQuality: 0.9) }
            project = project.updatingLayer(id: id, with: layer)
            pendingLayerID = nil
            return
        }
        var layer = CAPGLayer.make(kind: .video, canvas: canvas)
        layer.videoPath = url.path
        if let thumbnail { layer.imageData = thumbnail.jpegData(compressionQuality: 0.9) }
        project.layers.append(layer)
        selectedID = layer.id
    }

    static func firstFrameThumbnail(videoURL: URL) -> UIImage? {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        guard let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    // MARK: Bindings + motion

    private func layerBinding(id: UUID) -> Binding<CAPGLayer> {
        Binding(
            get: { project.findLayer(id: id) ?? CAPGLayer.make(kind: .text, canvas: canvas) },
            set: { new in project = project.updatingLayer(id: id, with: new) }
        )
    }

    private func updateMotion() {
        if hasGyroLayer {
            motion.start()
        } else {
            motion.stop()
        }
    }

    // MARK: Build + install

    private func buildAndInstall() {
        guard !isBuilding, case .ready = manager.state, !manager.isBusy else { return }
        let project = project
        isBuilding = true
        errorMessage = nil
        progressText = wtLang.tr("Building wallpaper…")
        DispatchQueue.global(qos: .userInitiated).async {
            let folder: URL
            do {
                folder = try CAPGExport.buildDescriptor(project: project) { text in
                    DispatchQueue.main.async { self.progressText = text }
                }
            } catch {
                DispatchQueue.main.async {
                    self.isBuilding = false
                    self.progressText = ""
                    self.errorMessage = error.localizedDescription
                }
                return
            }
            DispatchQueue.main.async {
                self.progressText = wtLang.tr("Installing into PosterBoard…")
                let displayName = project.name.trimmingCharacters(in: .whitespacesAndNewlines)
                self.manager.installBuiltDescriptor(folder: folder, name: displayName.isEmpty ? "Custom" : displayName) { ok in
                    self.isBuilding = false
                    self.progressText = ""
                    try? FileManager.default.removeItem(at: folder)
                    if ok { self.showRespringChoice = true }
                }
            }
        }
    }
}

// MARK: - Project tree edits

private enum CAPGPickerKind: Identifiable {
    case photo, video
    var id: Int { self == .photo ? 0 : 1 }
}

extension CAPGProject {
    func findLayer(id: UUID) -> CAPGLayer? {
        func walk(_ layers: [CAPGLayer]) -> CAPGLayer? {
            for layer in layers {
                if layer.id == id { return layer }
                if let found = walk(layer.children) { return found }
            }
            return nil
        }
        return walk(layers)
    }

    func updatingLayer(id: UUID, with new: CAPGLayer) -> CAPGProject {
        func walk(_ layers: [CAPGLayer]) -> [CAPGLayer] {
            layers.map { layer in
                if layer.id == id { return new }
                var copy = layer
                copy.children = walk(layer.children)
                return copy
            }
        }
        var copy = self
        copy.layers = walk(layers)
        return copy
    }

    func removingLayer(id: UUID) -> CAPGProject {
        func walk(_ layers: [CAPGLayer]) -> [CAPGLayer] {
            layers.filter { $0.id != id }.map { layer in
                var copy = layer
                copy.children = walk(layer.children)
                return copy
            }
        }
        var copy = self
        copy.layers = walk(layers)
        return copy
    }

    /// Moves a layer one step toward the front (forward) or the
    /// back, inside the list that holds it.
    func movingLayer(id: UUID, forward: Bool) -> CAPGProject {
        func walk(_ layers: [CAPGLayer]) -> [CAPGLayer] {
            var list = layers.map { layer in
                var copy = layer
                copy.children = walk(layer.children)
                return copy
            }
            if let index = list.firstIndex(where: { $0.id == id }) {
                let target = forward ? index + 1 : index - 1
                if list.indices.contains(target) {
                    list.swapAt(index, target)
                }
            }
            return list
        }
        var copy = self
        copy.layers = walk(layers)
        return copy
    }

    func addingSublayer(_ layer: CAPGLayer, to parentID: UUID) -> CAPGProject {
        func walk(_ layers: [CAPGLayer]) -> [CAPGLayer] {
            layers.map { item in
                var copy = item
                if copy.id == parentID {
                    copy.children.append(layer)
                } else {
                    copy.children = walk(copy.children)
                }
                return copy
            }
        }
        var copy = self
        copy.layers = walk(layers)
        return copy
    }
}

// MARK: - Device motion (gyro preview)

final class CAPGMotionManager: ObservableObject {
    @Published var tilt = CGSize.zero
    private let manager = CMMotionManager()
    private var running = false

    func start() {
        guard !running, manager.isDeviceMotionAvailable else { return }
        running = true
        manager.deviceMotionUpdateInterval = 1 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            // Radians of tilt; the preview multiplies by the
            // layer's gyro depth (points per radian).
            self?.tilt = CGSize(width: CGFloat(motion.attitude.roll), height: CGFloat(motion.attitude.pitch))
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        running = false
        tilt = .zero
    }
}

// MARK: - Canvas preview

private struct CAPGLayerPreview: View {
    let layer: CAPGLayer
    let state: CAPGState
    let tilt: CGSize
    let isPlaying: Bool
    let selectedID: UUID?
    let onSelect: (UUID) -> Void
    /// False when a parent positions this layer itself (children
    /// of Transform / Replicator layers, whose coordinates are
    /// relative to the parent frame, not the canvas).
    var positioned: Bool = true

    @State private var animOn = false

    private var animation: CAPGAnimation? {
        isPlaying ? layer.animation : nil
    }

    private var animatedOpacity: Double {
        guard let animation, animation.keyPath == .opacity else { return 1 }
        return animOn ? animation.toValue : animation.fromValue
    }

    private var animatedRotation: Double {
        guard let animation, animation.keyPath == .rotation else { return 0 }
        return animOn ? animation.toValue : animation.fromValue
    }

    private var animatedOffset: CGSize {
        guard let animation else { return .zero }
        switch animation.keyPath {
        case .positionX:
            let value = animOn ? animation.toValue : animation.fromValue
            return CGSize(width: value - layer.x, height: 0)
        case .positionY:
            let value = animOn ? animation.toValue : animation.fromValue
            return CGSize(width: 0, height: value - layer.y)
        default:
            return .zero
        }
    }

    private var animatedScale: CGFloat {
        guard let animation, animation.keyPath == .scale else { return 1 }
        return CGFloat(animOn ? animation.toValue : animation.fromValue)
    }

    private var repeatAnimation: Animation? {
        guard let animation else { return nil }
        let base = Animation.linear(duration: animation.duration)
        if animation.loop {
            return base.repeatForever(autoreverses: animation.autoreverses)
        }
        return base
    }

    var body: some View {
        Group {
            if positioned {
                content
                    .frame(width: CGFloat(layer.width), height: CGFloat(layer.height))
                    .position(x: CGFloat(layer.x), y: CGFloat(layer.y))
            } else {
                content
                    .frame(width: CGFloat(layer.width), height: CGFloat(layer.height))
            }
        }
            .offset(stateOffset)
            .offset(animatedOffset)
            .rotationEffect(.degrees(layer.rotation + animatedRotation))
            .scaleEffect(animatedScale)
            .opacity(layer.effectiveOpacity(for: state) * animatedOpacity)
            .blendMode(layer.blendMode.swiftUI)
            .blur(radius: CGFloat(layer.blur))
            .animation(repeatAnimation, value: animOn)
            .onAppear { animOn = true }
            .onTapGesture { onSelect(layer.id) }
            .overlay {
                if selectedID == layer.id {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.accentColor, lineWidth: 2)
                        .frame(width: CGFloat(layer.width) + 6, height: CGFloat(layer.height) + 6)
                }
            }
    }

    private var stateOffset: CGSize {
        var offset = layer.effectiveOffset(for: state)
        if layer.kind == .transform && layer.gyroEnabled {
            offset.width += tilt.width * CGFloat(layer.gyroDepth)
            offset.height += tilt.height * CGFloat(layer.gyroDepth)
        }
        return offset
    }

    @ViewBuilder
    private var content: some View {
        switch layer.kind {
        case .text:
            Text(layer.text)
                .font(.system(size: CGFloat(layer.fontSize), weight: fontWeight(layer.fontWeight)))
                .foregroundColor(Color(UIColor(capgHex: layer.textColorHex)))
                .multilineTextAlignment(textAlignment(layer.alignment))
                .frame(width: CGFloat(layer.width), height: CGFloat(layer.height))
        case .basic:
            shapeView
        case .gradient:
            gradientView
                .frame(width: CGFloat(layer.width), height: CGFloat(layer.height))
                .clipped()
        case .image:
            if let data = layer.imageData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: CGFloat(layer.width), height: CGFloat(layer.height))
                    .clipped()
            } else {
                placeholder(systemImage: "photo")
            }
        case .video:
            if let data = layer.imageData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: CGFloat(layer.width), height: CGFloat(layer.height))
                    .clipped()
                    .overlay(alignment: .bottomLeading) {
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .padding(8)
                    }
            } else {
                placeholder(systemImage: "video")
            }
        case .emitter:
            CAPGEmitterPreview(layer: layer)
                .frame(width: CGFloat(layer.width), height: CGFloat(layer.height))
                .clipped()
        case .replicator:
            ZStack {
                if let source = layer.children.first {
                    ForEach(0..<max(1, layer.instanceCount), id: \.self) { i in
                        CAPGLayerPreview(
                            layer: replicatorCopy(of: source, at: i),
                            state: state,
                            tilt: tilt,
                            isPlaying: false,
                            selectedID: nil,
                            onSelect: { _ in }
                        )
                    }
                }
            }
            .frame(width: CGFloat(layer.width), height: CGFloat(layer.height))
        case .glass:
            RoundedRectangle(cornerRadius: 24)
                .fill(Color.white.opacity(0.12 + 0.25 * layer.glassStrength))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(Color.white.opacity(0.4), lineWidth: 1)
                )
        case .transform:
            ZStack {
                ForEach(layer.children) { child in
                    CAPGLayerPreview(
                        layer: child,
                        state: state,
                        tilt: tilt,
                        isPlaying: isPlaying,
                        selectedID: selectedID,
                        onSelect: onSelect,
                        positioned: false
                    )
                    .position(
                        x: CGFloat(child.x - layer.x + layer.width / 2),
                        y: CGFloat(child.y - layer.y + layer.height / 2)
                    )
                }
            }
            .frame(width: CGFloat(layer.width), height: CGFloat(layer.height))
        }
    }

    private func fontWeight(_ weight: String) -> Font.Weight {
        switch weight {
        case "bold": return .bold
        case "semibold": return .semibold
        case "light": return .light
        default: return .regular
        }
    }

    private func textAlignment(_ alignment: String) -> TextAlignment {
        switch alignment {
        case "left": return .leading
        case "right": return .trailing
        default: return .center
        }
    }

    /// One replicator instance: the source layer scaled, offset
    /// and rotated by `i` steps, centered in the replicator
    /// frame (coordinates are relative to that frame).
    private func replicatorCopy(of source: CAPGLayer, at i: Int) -> CAPGLayer {
        var copy = source
        let scale = 1 + layer.scaleStep * Double(i)
        copy.width = source.width * scale
        copy.height = source.height * scale
        copy.x = layer.width / 2 + layer.offsetX * Double(i)
        copy.y = layer.height / 2 + layer.offsetY * Double(i)
        copy.rotation = source.rotation + layer.rotationStep * Double(i)
        return copy
    }

    @ViewBuilder
    private var shapeView: some View {
        let fill = Color(UIColor(capgHex: layer.fillHex))
        let border = Color(UIColor(capgHex: layer.borderHex))
        let radius = layer.shape == "circle" ? min(layer.width, layer.height) / 2 : layer.cornerRadius
        Group {
            switch layer.shape {
            case "circle":
                Circle().fill(fill)
            default:
                RoundedRectangle(cornerRadius: CGFloat(radius)).fill(fill)
            }
        }
        .overlay {
            Group {
                switch layer.shape {
                case "circle":
                    Circle().stroke(border, lineWidth: CGFloat(layer.borderWidth))
                default:
                    RoundedRectangle(cornerRadius: CGFloat(radius)).stroke(border, lineWidth: CGFloat(layer.borderWidth))
                }
            }
        }
        .frame(width: CGFloat(layer.width), height: CGFloat(layer.height))
    }

    @ViewBuilder
    private var gradientView: some View {
        let stops = layer.gradientStops.sorted { $0.location < $1.location }
            .map { Gradient.Stop(color: Color(UIColor(capgHex: $0.colorHex)), location: CGFloat($0.location)) }
        switch layer.gradientType {
        case "radial":
            RadialGradient(gradient: Gradient(stops: stops), center: .center, startRadius: 0, endRadius: CGFloat(max(layer.width, layer.height) / 2))
        case "conic":
            AngularGradient(gradient: Gradient(stops: stops), center: .center)
        default:
            LinearGradient(gradient: Gradient(stops: stops), startPoint: gradientStart, endPoint: gradientEnd)
        }
    }

    private var gradientStart: UnitPoint {
        let angle = CGFloat(layer.gradientAngle) * .pi / 180
        return UnitPoint(x: 0.5 - 0.5 * sin(angle), y: 0.5 - 0.5 * cos(angle))
    }

    private var gradientEnd: UnitPoint {
        let angle = CGFloat(layer.gradientAngle) * .pi / 180
        return UnitPoint(x: 0.5 + 0.5 * sin(angle), y: 0.5 + 0.5 * cos(angle))
    }

    private func placeholder(systemImage: String) -> some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(Color.secondary.opacity(0.2))
            .overlay {
                Image(systemName: systemImage)
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
            }
            .frame(width: CGFloat(layer.width), height: CGFloat(layer.height))
    }
}

// MARK: - Emitter particle preview

private struct CAPGEmitterPreview: View {
    let layer: CAPGLayer

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<24, id: \.self) { i in
                    particle(i: i, t: t)
                }
            }
        }
    }

    private func particle(i: Int, t: Double) -> some View {
        let phase = Double(i) / 24
        // Deterministic pseudo-random spread per particle.
        let rx = Double((i * 7919) % 100) / 100
        let size = max(2, 7 * layer.emitterScale * (0.5 + rx * 0.5))
        let color = Color(UIColor(capgHex: layer.emitterColorHex))
        switch layer.emitterPreset {
        case "rain":
            let speed = 0.25 + layer.velocity / 400
            let progress = (t * speed + phase).truncatingRemainder(dividingBy: 1)
            return AnyView(
                RoundedRectangle(cornerRadius: 1)
                    .fill(color.opacity(0.7))
                    .frame(width: 2, height: 14 * layer.emitterScale)
                    .position(
                        x: CGFloat((rx + progress * 0.1).truncatingRemainder(dividingBy: 1)) * CGFloat(layer.width),
                        y: CGFloat(progress) * CGFloat(layer.height)
                    )
            )
        case "sparkles":
            let twinkle = 0.5 + 0.5 * sin(t * 2 + phase * 2 * .pi)
            return AnyView(
                Image(systemName: "sparkle")
                    .font(.system(size: size * 2))
                    .foregroundStyle(color)
                    .opacity(twinkle)
                    .position(
                        x: CGFloat(rx) * CGFloat(layer.width),
                        y: CGFloat(Double((i * 104729) % 100) / 100) * CGFloat(layer.height)
                    )
            )
        default: // snow
            let speed = 0.05 + layer.velocity / 2000
            let progress = (t * speed + phase).truncatingRemainder(dividingBy: 1)
            let drift = sin(t * 0.5 + phase * 2 * .pi) * 12
            return AnyView(
                Circle()
                    .fill(color.opacity(0.9))
                    .frame(width: size, height: size)
                    .position(
                        x: CGFloat(rx) * CGFloat(layer.width) + CGFloat(drift),
                        y: CGFloat(progress) * CGFloat(layer.height)
                    )
            )
        }
    }
}

// MARK: - Inspector

private struct CAPGLayerInspector: View {
    @EnvironmentObject private var wtLang: WTLangStore
    @Binding var layer: CAPGLayer
    var onDelete: () -> Void
    var onPickMedia: (CAPGPickerKind) -> Void

    var body: some View {
        NavigationStack {
            WTGlassPage {
                WTSectionCard(header: wtLang.tr("Layer")) {
                    TextField(wtLang.tr("Layer name"), text: $layer.name)
                        .disableAutocorrection(true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                }

                WTSectionCard(header: wtLang.tr("Geometry")) {
                    VStack(spacing: 0) {
                        Stepper(wtLang.tr("X: %.0f", layer.x), value: $layer.x, in: -1000...2000, step: 10)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                        Divider().padding(.leading, 14)
                        Stepper(wtLang.tr("Y: %.0f", layer.y), value: $layer.y, in: -1000...3000, step: 10)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                        Divider().padding(.leading, 14)
                        Stepper(wtLang.tr("Width: %.0f", layer.width), value: $layer.width, in: 10...2000, step: 10)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                        Divider().padding(.leading, 14)
                        Stepper(wtLang.tr("Height: %.0f", layer.height), value: $layer.height, in: 10...3000, step: 10)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                        Divider().padding(.leading, 14)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(wtLang.tr("Rotation: %.0f°", layer.rotation))
                                .font(.subheadline)
                            Slider(value: $layer.rotation, in: -180...180, step: 1)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        Divider().padding(.leading, 14)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(wtLang.tr("Opacity: %.0f%%", layer.opacity * 100))
                                .font(.subheadline)
                            Slider(value: $layer.opacity, in: 0...1, step: 0.05)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        Divider().padding(.leading, 14)
                        Picker(wtLang.tr("Blend Mode"), selection: $layer.blendMode) {
                            ForEach(CAPGBlendMode.allCases, id: \.self) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        Divider().padding(.leading, 14)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(wtLang.tr("Blur: %.0f", layer.blur))
                                .font(.subheadline)
                            Slider(value: $layer.blur, in: 0...20, step: 1)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        Divider().padding(.leading, 14)
                        Toggle(wtLang.tr("Hidden"), isOn: $layer.hidden)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                    }
                    .font(.subheadline)
                }

                kindSection

                WTSectionCard(header: wtLang.tr("Animation")) {
                    VStack(spacing: 0) {
                        Toggle(wtLang.tr("Animate this layer"), isOn: Binding(
                            get: { layer.animation != nil },
                            set: { on in
                                layer.animation = on ? CAPGEditorView.defaultAnimation(for: .opacity, layer: layer) : nil
                            }
                        ))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        if let animation = layer.animation {
                            Divider().padding(.leading, 14)
                            Picker(wtLang.tr("Animate"), selection: Binding(
                                get: { animation.keyPath },
                                set: { layer.animation = CAPGEditorView.defaultAnimation(for: $0, layer: layer) }
                            )) {
                                ForEach(CAPGAnimationKeyPath.allCases, id: \.self) { keyPath in
                                    Text(keyPath.title).tag(keyPath)
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            Divider().padding(.leading, 14)
                            let range = CAPGEditorView.animationRange(for: animation.keyPath)
                            Stepper(wtLang.tr("From: %.1f", animation.fromValue), value: Binding(
                                get: { animation.fromValue },
                                set: { newValue in
                                    var copy = layer.animation
                                    copy?.fromValue = newValue
                                    layer.animation = copy
                                }
                            ), in: range.0, step: range.1)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            Divider().padding(.leading, 14)
                            Stepper(wtLang.tr("To: %.1f", animation.toValue), value: Binding(
                                get: { animation.toValue },
                                set: { newValue in
                                    var copy = layer.animation
                                    copy?.toValue = newValue
                                    layer.animation = copy
                                }
                            ), in: range.0, step: range.1)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            Divider().padding(.leading, 14)
                            Stepper(wtLang.tr("Duration: %.1f s", animation.duration), value: Binding(
                                get: { animation.duration },
                                set: { newValue in
                                    var copy = layer.animation
                                    copy?.duration = newValue
                                    layer.animation = copy
                                }
                            ), in: 0.5...30, step: 0.5)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            Divider().padding(.leading, 14)
                            Toggle(wtLang.tr("Loop"), isOn: Binding(
                                get: { animation.loop },
                                set: { newValue in
                                    var copy = layer.animation
                                    copy?.loop = newValue
                                    layer.animation = copy
                                }
                            ))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            Divider().padding(.leading, 14)
                            Toggle(wtLang.tr("Auto-reverse"), isOn: Binding(
                                get: { animation.autoreverses },
                                set: { newValue in
                                    var copy = layer.animation
                                    copy?.autoreverses = newValue
                                    layer.animation = copy
                                }
                            ))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                        }
                    }
                    .font(.subheadline)
                }

                WTSectionCard(header: wtLang.tr("State Overrides"), footer: wtLang.tr("How this layer changes when the device locks, unlocks or sleeps. Preview it with the State switch above.")) {
                    VStack(spacing: 0) {
                        ForEach([CAPGState.locked, CAPGState.unlock, CAPGState.sleep], id: \.self) { state in
                            stateOverrideRow(state)
                        }
                    }
                    .font(.subheadline)
                }

                WTSectionCard {
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        HStack(spacing: 10) {
                            Label(wtLang.tr("Delete Layer"), systemImage: "trash")
                                .font(.subheadline)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle(layer.name)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func stateOverrideRow(_ state: CAPGState) -> some View {
        let hasOverride = layer.stateOverrides[state.rawValue] != nil
        return VStack(spacing: 0) {
            Toggle(state.title, isOn: Binding(
                get: { hasOverride },
                set: { on in
                    var overrides = layer.stateOverrides
                    if on {
                        overrides[state.rawValue] = CAPGStateOverride(opacity: layer.opacity)
                    } else {
                        overrides.removeValue(forKey: state.rawValue)
                    }
                    layer.stateOverrides = overrides
                }
            ))
            .padding(.horizontal, 14).padding(.vertical, 8)
            if hasOverride {
                Divider().padding(.leading, 14)
                VStack(alignment: .leading, spacing: 4) {
                    Text(wtLang.tr("Opacity in %@: %.0f%%", state.title, (layer.stateOverrides[state.rawValue]?.opacity ?? layer.opacity) * 100))
                        .font(.subheadline)
                    Slider(value: Binding(
                        get: { layer.stateOverrides[state.rawValue]?.opacity ?? layer.opacity },
                        set: { newValue in
                            var overrides = layer.stateOverrides
                            if var o = overrides[state.rawValue] {
                                o.opacity = newValue
                                overrides[state.rawValue] = o
                                layer.stateOverrides = overrides
                            }
                        }
                    ), in: 0...1, step: 0.05)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
            }
        }
    }

    @ViewBuilder
    private var kindSection: some View {
        switch layer.kind {
        case .text:
            WTSectionCard(header: wtLang.tr("Text")) {
                VStack(spacing: 0) {
                    TextField(wtLang.tr("Text"), text: $layer.text, axis: .vertical)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    Stepper(wtLang.tr("Font size: %.0f", layer.fontSize), value: $layer.fontSize, in: 8...200, step: 1)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    Picker(wtLang.tr("Weight"), selection: $layer.fontWeight) {
                        Text(wtLang.tr("Regular")).tag("regular")
                        Text(wtLang.tr("Semibold")).tag("semibold")
                        Text(wtLang.tr("Bold")).tag("bold")
                        Text(wtLang.tr("Light")).tag("light")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    ColorPicker(wtLang.tr("Color"), selection: hexBinding(\.textColorHex))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    Picker(wtLang.tr("Alignment"), selection: $layer.alignment) {
                        Text(wtLang.tr("Left")).tag("left")
                        Text(wtLang.tr("Center")).tag("center")
                        Text(wtLang.tr("Right")).tag("right")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                }
                .font(.subheadline)
            }
        case .basic:
            WTSectionCard(header: wtLang.tr("Shape")) {
                VStack(spacing: 0) {
                    Picker(wtLang.tr("Shape"), selection: $layer.shape) {
                        Text(wtLang.tr("Rectangle")).tag("rectangle")
                        Text(wtLang.tr("Circle")).tag("circle")
                        Text(wtLang.tr("Rounded")).tag("rounded")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    ColorPicker(wtLang.tr("Fill"), selection: hexBinding(\.fillHex))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    ColorPicker(wtLang.tr("Border"), selection: hexBinding(\.borderHex))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    Stepper(wtLang.tr("Border width: %.0f", layer.borderWidth), value: $layer.borderWidth, in: 0...20, step: 1)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    Stepper(wtLang.tr("Corner radius: %.0f", layer.cornerRadius), value: $layer.cornerRadius, in: 0...200, step: 2)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                }
                .font(.subheadline)
            }
        case .gradient:
            WTSectionCard(header: wtLang.tr("Gradient")) {
                VStack(spacing: 0) {
                    Picker(wtLang.tr("Type"), selection: $layer.gradientType) {
                        Text(wtLang.tr("Linear")).tag("linear")
                        Text(wtLang.tr("Radial")).tag("radial")
                        Text(wtLang.tr("Conic")).tag("conic")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    if layer.gradientType == "linear" {
                        Divider().padding(.leading, 14)
                        Stepper(wtLang.tr("Angle: %.0f°", layer.gradientAngle), value: $layer.gradientAngle, in: 0...360, step: 15)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                    }
                    Divider().padding(.leading, 14)
                    ForEach(Array(layer.gradientStops.enumerated()), id: \.element.id) { index, stop in
                        VStack(spacing: 0) {
                            HStack {
                                ColorPicker(wtLang.tr("Stop %d", index + 1), selection: Binding(
                                    get: { Color(UIColor(capgHex: stop.colorHex)) },
                                    set: { newColor in
                                        var stops = layer.gradientStops
                                        stops[index].colorHex = UIColor(newColor).capgHexString
                                        layer.gradientStops = stops
                                    }
                                ))
                                Spacer(minLength: 8)
                                Button {
                                    var stops = layer.gradientStops
                                    stops.remove(at: index)
                                    layer.gradientStops = stops
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .disabled(layer.gradientStops.count <= 2)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            Divider().padding(.leading, 14)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(wtLang.tr("Position: %.0f%%", stop.location * 100))
                                    .font(.subheadline)
                                Slider(value: Binding(
                                    get: { stop.location },
                                    set: { newValue in
                                        var stops = layer.gradientStops
                                        stops[index].location = newValue
                                        layer.gradientStops = stops
                                    }
                                ), in: 0...1, step: 0.05)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8)
                        }
                        Divider().padding(.leading, 14)
                    }
                    Button {
                        var stops = layer.gradientStops
                        stops.append(CAPGGradientStop(colorHex: "#FFFFFF", location: 1))
                        layer.gradientStops = stops
                    } label: {
                        HStack(spacing: 10) {
                            Label(wtLang.tr("Add Color Stop"), systemImage: "plus")
                                .font(.subheadline)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .font(.subheadline)
            }
        case .image:
            WTSectionCard(header: wtLang.tr("Image")) {
                Button {
                    onPickMedia(.photo)
                } label: {
                    HStack(spacing: 10) {
                        Label(wtLang.tr("Change Photo…"), systemImage: "photo")
                            .font(.subheadline)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        case .video:
            WTSectionCard(header: wtLang.tr("Video")) {
                Button {
                    onPickMedia(.video)
                } label: {
                    HStack(spacing: 10) {
                        Label(wtLang.tr("Change Video…"), systemImage: "video")
                            .font(.subheadline)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        case .emitter:
            WTSectionCard(header: wtLang.tr("Emitter")) {
                VStack(spacing: 0) {
                    Picker(wtLang.tr("Preset"), selection: $layer.emitterPreset) {
                        Text(wtLang.tr("Snow")).tag("snow")
                        Text(wtLang.tr("Rain")).tag("rain")
                        Text(wtLang.tr("Sparkles")).tag("sparkles")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    ColorPicker(wtLang.tr("Color"), selection: hexBinding(\.emitterColorHex))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(wtLang.tr("Birth rate: %.0f/s", layer.birthRate))
                            .font(.subheadline)
                        Slider(value: $layer.birthRate, in: 0...60, step: 1)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(wtLang.tr("Lifetime: %.1f s", layer.lifetime))
                            .font(.subheadline)
                        Slider(value: $layer.lifetime, in: 1...15, step: 0.5)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(wtLang.tr("Velocity: %.0f", layer.velocity))
                            .font(.subheadline)
                        Slider(value: $layer.velocity, in: 0...200, step: 5)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(wtLang.tr("Scale: %.1f", layer.emitterScale))
                            .font(.subheadline)
                        Slider(value: $layer.emitterScale, in: 0.2...3, step: 0.1)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                }
                .font(.subheadline)
            }
        case .replicator:
            WTSectionCard(header: wtLang.tr("Replicator"), footer: wtLang.tr("Duplicates the first sublayer. Add a sublayer by selecting this layer, then Add Layer.")) {
                VStack(spacing: 0) {
                    Stepper(wtLang.tr("Copies: %d", layer.instanceCount), value: $layer.instanceCount, in: 1...12, step: 1)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    Stepper(wtLang.tr("Offset X: %.0f", layer.offsetX), value: $layer.offsetX, in: -500...500, step: 10)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    Stepper(wtLang.tr("Offset Y: %.0f", layer.offsetY), value: $layer.offsetY, in: -500...500, step: 10)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    Stepper(wtLang.tr("Rotation step: %.0f°", layer.rotationStep), value: $layer.rotationStep, in: -90...90, step: 5)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(wtLang.tr("Scale step: %.2f", layer.scaleStep))
                            .font(.subheadline)
                        Slider(value: $layer.scaleStep, in: -0.5...0.5, step: 0.05)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                }
                .font(.subheadline)
            }
        case .glass:
            WTSectionCard(header: wtLang.tr("Liquid Glass")) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(wtLang.tr("Strength: %.0f%%", layer.glassStrength * 100))
                        .font(.subheadline)
                    Slider(value: $layer.glassStrength, in: 0...1, step: 0.05)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
            }
        case .transform:
            WTSectionCard(header: wtLang.tr("Transform")) {
                VStack(spacing: 0) {
                    Toggle(wtLang.tr("Gyro parallax"), isOn: $layer.gyroEnabled)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    Divider().padding(.leading, 14)
                    Stepper(wtLang.tr("Depth: %.0f", layer.gyroDepth), value: $layer.gyroDepth, in: 0...100, step: 4)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                }
                .font(.subheadline)
            }
        }
    }

    private func hexBinding(_ keyPath: WritableKeyPath<CAPGLayer, String>) -> Binding<Color> {
        Binding<Color>(
            get: { Color(UIColor(capgHex: layer[keyPath: keyPath])) },
            set: { layer[keyPath: keyPath] = UIColor($0).capgHexString }
        )
    }
}

// MARK: - Animation defaults

extension CAPGEditorView {
    static func defaultAnimation(for keyPath: CAPGAnimationKeyPath, layer: CAPGLayer) -> CAPGAnimation {
        switch keyPath {
        case .opacity:
            return CAPGAnimation(keyPath: keyPath, fromValue: 0, toValue: 1, duration: 2, loop: true, autoreverses: false)
        case .positionX:
            return CAPGAnimation(keyPath: keyPath, fromValue: layer.x, toValue: layer.x + 120, duration: 2, loop: true, autoreverses: true)
        case .positionY:
            return CAPGAnimation(keyPath: keyPath, fromValue: layer.y, toValue: layer.y + 120, duration: 2, loop: true, autoreverses: true)
        case .rotation:
            return CAPGAnimation(keyPath: keyPath, fromValue: 0, toValue: 360, duration: 6, loop: true, autoreverses: false)
        case .scale:
            return CAPGAnimation(keyPath: keyPath, fromValue: 1, toValue: 1.2, duration: 2, loop: true, autoreverses: true)
        }
    }

    static func animationRange(for keyPath: CAPGAnimationKeyPath) -> (ClosedRange<Double>, Double) {
        switch keyPath {
        case .opacity: return (0...1, 0.1)
        case .positionX, .positionY: return (-500...1500, 10)
        case .rotation: return (0...720, 15)
        case .scale: return (0...3, 0.1)
        }
    }
}

// MARK: - PHPicker wrapper

private struct CAPGMediaPicker: UIViewControllerRepresentable {
    var filter: PHPickerFilter
    var onPick: (PHPickerResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = filter
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        var onPick: (PHPickerResult) -> Void
        init(onPick: @escaping (PHPickerResult) -> Void) { self.onPick = onPick }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            if let first = results.first { onPick(first) }
        }
    }
}
