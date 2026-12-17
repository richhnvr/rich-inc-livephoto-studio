@preconcurrency import AppKit
@preconcurrency import AVFoundation
import Combine
@preconcurrency import CoreImage
@preconcurrency import Foundation
import ImageIO
import LivePhotoCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class PlaybackProgressState: ObservableObject {
    @Published var playheadSeconds: Double = 0.0
    @Published var hoverTime: Double? = nil
    @Published var isPlaying: Bool = false
}

struct UndoSnapshot: Equatable, Sendable {
    let editState: EditState
    let frameURLs: [URL]?
}

@MainActor
final class MediaViewModel: ObservableObject {
    @Published var source: MediaSource?
    @Published var editState = EditState()
    @Published var selectedTab: InspectorTab = .adjust {
        didSet {
            if selectedTab != oldValue {
                onEditStateChanged()
            }
        }
    }
    @Published var zoom: Double = 1.0
    @Published var showOriginal = false {
        didSet {
            if showOriginal {
                renderOriginalPreviewIfNeeded()
            }
        }
    }
    @Published var showQualityPreview: Bool = true {
        didSet {
            if selectedTab == .export {
                onEditStateChanged()
            }
        }
    }

    // Isolated high-frequency playback/hover state (prevents 45Hz inspector re-renders)
    let playback = PlaybackProgressState()

    // Isolated software update manager (GitHub Releases + SHA-256 verification + self-update)
    let updateManager = AppUpdateManager()

    // Timeline & keyframe state
    @Published var durationSeconds: Double = 0.0
    @Published var keyTimeSeconds: Double = 0.0
    @Published var naturalSize: CGSize = CGSize(width: 2160, height: 3840)
    @Published var sourceFPS: Double = 30.0
    @Published var totalFrameCount: Int = 0
    @Published var hasAudio: Bool = false

    var playheadSeconds: Double {
        get { playback.playheadSeconds }
        set { playback.playheadSeconds = newValue }
    }
    var hoverTime: Double? {
        get { playback.hoverTime }
        set { playback.hoverTime = newValue }
    }
    var isPlaying: Bool {
        get { playback.isPlaying }
        set { playback.isPlaying = newValue }
    }

    // Preview images
    @Published var previewImage: NSImage?
    @Published var originalPreviewImage: NSImage?
    @Published var filmstripThumbnails: [NSImage] = []
    @Published var filterThumbnails: [FilterPreset: NSImage] = [:]

    // Frame-Picker & Stereo Waveform
    @Published var frameItems: [FrameItem] = []
    @Published var selectedFrameIndex: Int? = nil
    @Published var selectedFrameIndices: Set<Int> = []
    @Published var showOnlySelectedFrames: Bool = false
    @Published var framePickerLayout: FramePickerLayout = .grid
    @Published var audioWaveformLeft: [Float] = []
    @Published var audioWaveformRight: [Float] = []

    // App Settings (UserDefaults backed)
    @Published var appSettings: AppSettings = AppSettings.load() {
        didSet {
            appSettings.save()
            appSettings.appearance.applyToNSApplication()
            if !appSettings.enableForced8K && editState.resolution == .k8 {
                editState.resolution = .k4
            }
        }
    }
    @Published var showSettingsSheet: Bool = false
    @Published var showResetConfirm: Bool = false
    @Published var pendingAIUninstallTarget: String? = nil // "video" | "stem"
    private var pinchBaseZoom: Double? = nil

    // Undo / Redo state
    @Published private(set) var undoStack: [UndoSnapshot] = []
    @Published private(set) var redoStack: [UndoSnapshot] = []
    private var lastUndoCommitTime: CFAbsoluteTime = 0

    // AI Pipeline State
    @Published var aiSettings = AISettings()
    @Published var aiRunning: Bool = false
    @Published var aiProgress: Double = 0.0
    @Published var aiStatusText: String = ""
    @Published var aiAvailable: Bool = false
    @Published var originalBackupURL: URL? = nil

    // Logic-Style Stem Splitter State
    @Published var stemAvailable: Bool = false
    @Published var stemRunning: Bool = false
    @Published var stemProgress: Double = 0.0
    @Published var stemStatusText: String = ""
    @Published var stemsReadyForCurrentSource: Bool = false
    @Published var stemMix = StemMixState()
    @Published var stemMixTargetURL: URL? = nil
    @Published var aiInstallerBusy: Bool = false
    @Published var aiInstallerStatus: String = ""
    var currentStemsDir: URL?

    // Video player for live playback
    @Published var avPlayer: AVPlayer?

    // Export status
    @Published var isExporting: Bool = false
    @Published var exportProgress: Double = 0.0
    @Published var statusMessage: String?
    @Published var isErrorStatus: Bool = false
    @Published var lastExportedURL: URL? = nil
    @Published var showPhotosPermissionAction: Bool = false

    // UI Inspector & drop state
    @Published var isDropTargeted: Bool = false
    @Published var openFilter: Bool = true
    @Published var openLight: Bool = true
    @Published var openColor: Bool = true
    @Published var openBW: Bool = false
    @Published var openDetails: Bool = false
    @Published var openFrameAdjust: Bool = false
    @Published var cropScopeIsPerFrame: Bool = false

    var currentBaseCI: CIImage?
    var scrubCache: [(time: Double, cgImage: CGImage)] = []
    var framePreviewCache: [URL: CIImage] = [:]
    var framePreviewOrder: [URL] = []
    var lastHoverRenderTime: CFAbsoluteTime = 0
    var videoAsset: AVURLAsset?
    var previewImageGenerator: AVAssetImageGenerator?
    var frameURLs: [URL] = []
    nonisolated(unsafe) var framePlayTimer: Timer?
    nonisolated(unsafe) var playerEndObserver: NSObjectProtocol?
    var renderTask: Task<Void, Never>?
    var renderGeneration: UInt64 = 0
    var thumbRenderTask: Task<Void, Never>?
    var frameLoadTask: Task<Void, Never>?
    var frameLoadGeneration: UInt64 = 0
    var exportTask: Task<Void, Never>?
    var scrubTask: Task<Void, Never>?
    var loadTask: Task<Void, Never>?
    nonisolated(unsafe) var aiProcess: Process?
    nonisolated(unsafe) var stemProcess: Process?
    let livePlaybackStateBox = LockedBox(EditState())
    var livePlaybackRenderSize: CGSize = .zero

    private let videoExtensions: Set<String> = ["mov", "mp4", "m4v"]
    private let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "bmp"]

    init() {
        appSettings.appearance.applyToNSApplication()
        cleanupStaleTempDirectories()
        checkAIAvailability()
    }

    deinit {
        framePlayTimer?.invalidate()
        if let obs = playerEndObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        loadTask?.cancel()
        scrubTask?.cancel()
        renderTask?.cancel()
        thumbRenderTask?.cancel()
        frameLoadTask?.cancel()
        exportTask?.cancel()
        aiProcess?.terminate()
        stemProcess?.terminate()
    }

    // MARK: - Undo / Redo

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    private func currentSnapshot() -> UndoSnapshot {
        UndoSnapshot(editState: editState, frameURLs: isFramesSource ? frameURLs : nil)
    }

    func recordUndoCheckpoint(coalesce: Bool = false) {
        let now = CFAbsoluteTimeGetCurrent()
        if coalesce && !undoStack.isEmpty && (now - lastUndoCommitTime) < 0.45 {
            lastUndoCommitTime = now
            return
        }
        let snap = currentSnapshot()
        if undoStack.last == snap { return }
        undoStack.append(snap)
        if undoStack.count > 40 {
            undoStack.removeFirst(undoStack.count - 40)
        }
        redoStack.removeAll()
        lastUndoCommitTime = now
    }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(currentSnapshot())
        applyUndoSnapshot(prev)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(currentSnapshot())
        applyUndoSnapshot(next)
    }

    private func applyUndoSnapshot(_ snapshot: UndoSnapshot) {
        if let snapURLs = snapshot.frameURLs, snapURLs != frameURLs {
            restoreFrameSequenceOrder(urls: snapURLs)
        }
        editState = snapshot.editState
        if isFramesSource {
            recalculateSequenceTimeline()
            refreshFilmstripFromFrameItems()
            loadFrameAtTime(keyTimeSeconds, refreshFilterSwatches: false)
        }
        onEditStateChanged()
    }

    func editBinding<T: Equatable>(_ keyPath: WritableKeyPath<EditState, T>, coalesceUndo: Bool = true) -> Binding<T> {
        Binding(
            get: { self.editState[keyPath: keyPath] },
            set: { newValue in
                guard self.editState[keyPath: keyPath] != newValue else { return }
                self.recordUndoCheckpoint(coalesce: coalesceUndo)
                self.editState[keyPath: keyPath] = newValue
                self.onEditStateChanged()
            }
        )
    }

    func clearUndoHistory() {
        undoStack.removeAll()
        redoStack.removeAll()
    }

    func performResetVisualEdits() {
        recordUndoCheckpoint()
        editState.resetVisualEdits()
        if isFramesSource {
            recalculateSequenceTimeline()
        }
        onEditStateChanged()
        showStatus("Visuelle Anpassungen zurückgesetzt.", isError: false)
    }

    // MARK: - Computed Properties & Platform Presets

    var targetResolutionSize: CGSize {
        FilterEngine.shared.outputSize(for: naturalSize, crop: editState.crop, resolution: editState.resolution)
    }

    var resolutionMismatchMessage: String? {
        guard source != nil, appSettings.showResolutionMismatchHint else { return nil }
        let cropped = FilterEngine.shared.croppedExtentSize(for: naturalSize, crop: editState.crop)
        if editState.resolution.matchesNaturalSize(cropped) {
            return nil
        }
        let target = targetResolutionSize
        let srcShort = Double(min(cropped.width, cropped.height))
        let tgtShort = Double(min(target.width, target.height))
        let verb = tgtShort > srcShort ? "hochskaliert" : "herunterskaliert"
        return "Quelle \(Int(cropped.width))×\(Int(cropped.height)) → Export \(Int(target.width))×\(Int(target.height)) (\(verb))."
    }

    var effectiveMaxAISafeFPS: Int {
        appSettings.ramTier.maxRecommendedFPS(profile: appSettings.aiProfile)
    }

    var effectiveTargetInterpolationFPS: Int {
        if aiSettings.useCustomFPS {
            return max(24, min(effectiveMaxAISafeFPS, aiSettings.customTargetFPS))
        }
        return aiSettings.targetFPS
    }

    struct ExportPlatformStatus {
        let message: String
        let needsOptimization: Bool
    }

    var exportPlatformStatus: ExportPlatformStatus? {
        guard source != nil else { return nil }
        let target = appSettings.exportPlatform
        guard target != .general else { return nil }

        let recRes = target.recommendedResolution
        let maxMbps = target.maxUsefulBitrateMbps
        let maxMB = target.maxRecommendedSizeMB
        var issues: [String] = []

        if editState.resolution.rawValue > recRes.rawValue {
            issues.append("\(editState.resolution.label) > \(recRes.label) (wird herunterskaliert)")
        }
        if editState.bitrateMbps > maxMbps + 0.5 {
            issues.append("\(Int(editState.bitrateMbps)) Mbps > \(Int(maxMbps)) Mbps Sweetspot")
        }
        if estimatedMovSizeMB > maxMB {
            issues.append(String(format: "~%.1f MB > %.0f MB Limit", estimatedMovSizeMB, maxMB))
        }

        if issues.isEmpty {
            return ExportPlatformStatus(
                message: "\(target.rawValue): Optimal im Limit (bis \(recRes.label) • ≤ \(Int(maxMbps)) Mbps • ≤ \(Int(maxMB)) MB).",
                needsOptimization: false
            )
        }
        return ExportPlatformStatus(
            message: "\(target.rawValue): " + issues.joined(separator: " • ") + ".",
            needsOptimization: true
        )
    }

    func applyPlatformOptimalExport() {
        recordUndoCheckpoint()
        let target = appSettings.exportPlatform
        guard target != .general else { return }
        if editState.resolution.rawValue > target.recommendedResolution.rawValue {
            editState.resolution = target.recommendedResolution
        }
        let dur = max(0.5, effectiveDurationForEstimate)
        let sizeCapMbps = floor((target.maxRecommendedSizeMB * 8.0) / dur)
        let cap = min(target.maxUsefulBitrateMbps, sizeCapMbps > 0 ? sizeCapMbps : target.maxUsefulBitrateMbps)
        editState.bitrateMbps = max(2.0, min(editState.bitrateMbps, cap))
        onEditStateChanged()
    }

    func zoomIn() {
        zoom = min(4.0, (zoom + 0.25).rounded(toPlaces: 2))
    }

    func zoomOut() {
        zoom = max(0.5, (zoom - 0.25).rounded(toPlaces: 2))
    }

    func resetZoom() {
        zoom = 1.0
        pinchBaseZoom = nil
    }

    func updatePinchMagnification(_ mag: CGFloat) {
        if pinchBaseZoom == nil {
            pinchBaseZoom = zoom
        }
        let base = pinchBaseZoom ?? zoom
        zoom = max(0.5, min(4.0, (base * Double(mag)).rounded(toPlaces: 2)))
    }

    func endPinchMagnification() {
        pinchBaseZoom = nil
    }

    // MARK: - Media Loading (Picker, Drag & Drop, Paste)

    func openVideoPanel() {
        let panel = NSOpenPanel()
        panel.title = "Video auswählen"
        panel.allowedContentTypes = [.quickTimeMovie, .mpeg4Movie, .movie]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            originalBackupURL = nil
            loadURLs([url])
        }
    }

    func openFramesPanel() {
        let panel = NSOpenPanel()
        panel.title = "Einzelne Frames / Bilder auswählen"
        panel.allowedContentTypes = [.image, .png, .jpeg, .heic]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            originalBackupURL = nil
            loadURLs(panel.urls)
        }
    }

    func handleDrop(providers: [NSItemProvider]) -> Bool {
        let matching = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) ||
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }
        guard !matching.isEmpty else { return false }

        Task {
            var collectedURLs: [URL] = []
            var rawImages: [NSImage] = []

            for provider in matching {
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    if let url = await loadFileURL(from: provider) {
                        collectedURLs.append(url)
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    if let imgData = await loadImageData(from: provider), let img = NSImage(data: imgData) {
                        rawImages.append(img)
                    }
                }
            }

            if !collectedURLs.isEmpty {
                originalBackupURL = nil
                loadURLs(collectedURLs)
            } else if !rawImages.isEmpty {
                originalBackupURL = nil
                loadRawImages(rawImages)
            }
        }
        return true
    }

    func pasteFromClipboard() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            originalBackupURL = nil
            loadURLs(urls)
            return
        }
        if let imgs = pb.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage], !imgs.isEmpty {
            originalBackupURL = nil
            loadRawImages(imgs)
            return
        }
        showStatus("Keine Video- oder Bilddatei in der Zwischenablage gefunden.", isError: true)
    }

    private func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    cont.resume(returning: url)
                } else if let url = item as? URL {
                    cont.resume(returning: url)
                } else {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    private func loadImageData(from provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { cont in
            provider.loadObject(ofClass: NSImage.self) { obj, _ in
                let data = (obj as? NSImage)?.tiffRepresentation
                cont.resume(returning: data)
            }
        }
    }

    private func loadRawImages(_ images: [NSImage]) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("LivePhotoStudio_Paste_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var urls: [URL] = []
        for (i, img) in images.enumerated() {
            guard let tiff = img.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { continue }
            let url = dir.appendingPathComponent(String(format: "paste_%04d.png", i))
            if (try? png.write(to: url)) != nil {
                urls.append(url)
            }
        }
        if !urls.isEmpty {
            loadURLs(urls)
        }
    }

    func loadURLs(_ urls: [URL], preserveEdits: Bool = false) {
        stopPlayback()
        let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let videos = sorted.filter { videoExtensions.contains($0.pathExtension.lowercased()) }
        let images = sorted.filter { imageExtensions.contains($0.pathExtension.lowercased()) }

        if let pvt = sorted.first(where: { $0.pathExtension.lowercased() == "pvt" }) {
            let contents = (try? FileManager.default.contentsOfDirectory(at: pvt, includingPropertiesForKeys: nil)) ?? []
            if let mov = contents.first(where: { $0.pathExtension.lowercased() == "mov" }) {
                loadVideo(mov, preserveEdits: preserveEdits)
                return
            }
        }

        if let firstVideo = videos.first {
            loadVideo(firstVideo, preserveEdits: preserveEdits)
        } else if !images.isEmpty {
            loadFrames(images)
        } else {
            showStatus("Nicht unterstütztes Format. Bitte .mov, .mp4 oder Bilddateien verwenden.", isError: true)
        }
    }

    private func loadVideo(_ url: URL, preserveEdits: Bool = false) {
        loadTask?.cancel()
        scrubTask?.cancel()
        previewImageGenerator?.cancelAllCGImageGeneration()
        source = .video(url)
        frameURLs = []
        framePreviewCache.removeAll()
        framePreviewOrder.removeAll()
        scrubCache = []
        frameItems = []
        audioWaveformLeft = []
        audioWaveformRight = []
        selectedFrameIndex = nil
        selectedFrameIndices.removeAll()
        showOnlySelectedFrames = false
        hoverTime = nil
        if !preserveEdits {
            cropScopeIsPerFrame = false
            editState.frameOverrides.removeAll()
            undoStack.removeAll()
            redoStack.removeAll()
            stemsReadyForCurrentSource = false
            currentStemsDir = nil
            stemMixTargetURL = nil
            stemMix.reset()
        }
        clearStatusBanner()

        let asset = AVURLAsset(url: url)
        videoAsset = asset
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 1280, height: 1280)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
        previewImageGenerator = gen

        loadTask = Task {
            do {
                let vTracks = try await asset.loadTracks(withMediaType: .video)
                guard let vTrack = vTracks.first else {
                    showStatus("Keine Videospur gefunden.", isError: true)
                    return
                }
                let aTracks = try await asset.loadTracks(withMediaType: .audio)
                let dur = try await asset.load(.duration)
                let durSec = max(CMTimeGetSeconds(dur), 0.1)
                let nat = try await vTrack.load(.naturalSize)
                let pref = try await vTrack.load(.preferredTransform)
                let nominalFPS = try await vTrack.load(.nominalFrameRate)
                let fps = max(12.0, min(120.0, Double(nominalFPS > 1 ? nominalFPS : 30)))
                let rect = CGRect(origin: .zero, size: nat).applying(pref)
                let orientedSize = CGSize(width: abs(rect.width), height: abs(rect.height))

                self.naturalSize = orientedSize
                self.sourceFPS = fps
                self.durationSeconds = durSec
                self.totalFrameCount = max(1, Int((durSec * fps).rounded()))
                self.hasAudio = !aTracks.isEmpty
                self.keyTimeSeconds = durSec * 0.5
                self.playheadSeconds = durSec * 0.5
                if !preserveEdits {
                    self.editState.audio.cutStartSec = 0.0
                    self.editState.audio.cutEndSec = durSec
                    self.editState.audio.fadeInSec = 0.0
                    self.editState.audio.fadeOutSec = 0.0
                } else {
                    self.editState.audio.cutEndSec = min(self.editState.audio.cutEndSec > 0 ? self.editState.audio.cutEndSec : durSec, durSec)
                }

                await extractPreviewFrame(at: self.keyTimeSeconds, refreshFilterSwatches: true)

                async let scrubJob: Void = generateVideoThumbnailsAndScrubCache(asset: asset, duration: durSec, fps: fps)
                async let pickerJob: Void = populateVideoFramePicker(asset: asset, duration: durSec, fps: fps)
                if let at = aTracks.first {
                    async let waveJob: Void = extractAudioWaveform(from: asset, audioTrack: at, bins: 180)
                    _ = await (scrubJob, pickerJob, waveJob)
                } else {
                    _ = await (scrubJob, pickerJob)
                }
            } catch {
                if !Task.isCancelled {
                    DiagnosticsLogger.shared.error("Video load error: \(error.localizedDescription)")
                    showStatus("Video konnte nicht geladen werden: \(error.localizedDescription)", isError: true)
                }
            }
        }
    }

    private func generateVideoThumbnailsAndScrubCache(asset: AVURLAsset, duration: Double, fps: Double) async {
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 480, height: 480)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)

        let cacheCount = min(72, max(18, Int((duration * 15.0).rounded())))
        var times: [NSValue] = []
        for i in 0..<cacheCount {
            let t = duration * (Double(i) + 0.5) / Double(cacheCount)
            times.append(NSValue(time: CMTime(seconds: t, preferredTimescale: 600)))
        }

        let collectedBox = LockedBox<[(Double, CGImage)]>([])
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let remainingBox = LockedBox(times.count)
            guard times.count > 0 else { cont.resume(); return }
            gen.generateCGImagesAsynchronously(forTimes: times) { requested, cg, _, _, _ in
                if let cg {
                    collectedBox.withLock { $0.append((CMTimeGetSeconds(requested), cg)) }
                }
                let done = remainingBox.withLock { rem -> Bool in
                    rem -= 1
                    return rem == 0
                }
                if done { cont.resume() }
            }
        }
        if Task.isCancelled { return }
        var collected = collectedBox.get()
        collected.sort { $0.0 < $1.0 }
        self.scrubCache = collected

        if !collected.isEmpty {
            let slots = min(18, collected.count)
            var strip: [NSImage] = []
            for s in 0..<slots {
                let idx = slots == 1 ? 0 : (s * (collected.count - 1)) / (slots - 1)
                let cg = collected[idx].1
                strip.append(NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)))
            }
            self.filmstripThumbnails = strip
        }
    }

    private func populateVideoFramePicker(asset: AVURLAsset, duration: Double, fps: Double) async {
        let rawTotal = max(1, Int((duration * fps).rounded()))
        let strideStep = max(1, (rawTotal + 179) / 180)
        var initialItems: [FrameItem] = []
        var sampleTimes: [NSValue] = []
        var msToItemIndex: [Int64: Int] = [:]

        var f = 0
        while f < rawTotal {
            let t = min(max(0.0, Double(f) / fps), max(0.0, duration - 0.005))
            initialItems.append(FrameItem(id: f, timeSec: t, thumbnail: nil))
            let cm = CMTime(seconds: t, preferredTimescale: 600)
            sampleTimes.append(NSValue(time: cm))
            let msKey = Int64((CMTimeGetSeconds(cm) * 1000.0).rounded())
            msToItemIndex[msKey] = initialItems.count - 1
            f += strideStep
        }
        self.frameItems = initialItems

        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 96, height: 96)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: CMTimeScale(max(12, Int(fps.rounded()))))
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: CMTimeScale(max(12, Int(fps.rounded()))))

        let msMapSnapshot = msToItemIndex
        let thumbsBox = LockedBox<[Int: CGImage]>([:])
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let remainingBox = LockedBox(sampleTimes.count)
            guard sampleTimes.count > 0 else { cont.resume(); return }
            gen.generateCGImagesAsynchronously(forTimes: sampleTimes) { requested, cg, _, _, _ in
                let msKey = Int64((CMTimeGetSeconds(requested) * 1000.0).rounded())
                if let cg, let itemIdx = msMapSnapshot[msKey] {
                    thumbsBox.withLock { $0[itemIdx] = cg }
                }
                let done = remainingBox.withLock { rem -> Bool in
                    rem -= 1
                    return rem == 0
                }
                if done { cont.resume() }
            }
        }
        if Task.isCancelled { return }
        for (itemIdx, cg) in thumbsBox.get() where itemIdx < initialItems.count {
            initialItems[itemIdx].thumbnail = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        self.frameItems = initialItems
    }

    private func extractAudioWaveform(from asset: AVAsset, audioTrack: AVAssetTrack, bins: Int) async {
        let (leftPeaks, rightPeaks): ([Float], [Float]) = await Task.detached(priority: .utility) {
            guard let reader = try? AVAssetReader(asset: asset) else { return ([], []) }
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 22050,
                AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
            let out = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: settings)
            out.alwaysCopiesSampleData = false
            guard reader.canAdd(out) else { return ([], []) }
            reader.add(out)
            guard reader.startReading() else { return ([], []) }

            var chL: [Float] = []
            var chR: [Float] = []
            while let sample = out.copyNextSampleBuffer(),
                  let block = CMSampleBufferGetDataBuffer(sample) {
                let len = CMBlockBufferGetDataLength(block)
                let count = len / MemoryLayout<Float>.size
                var ptr: UnsafeMutablePointer<Int8>?
                CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: nil, dataPointerOut: &ptr)
                if let base = ptr {
                    base.withMemoryRebound(to: Float.self, capacity: count) { fPtr in
                        var i = 0
                        while i + 1 < count {
                            chL.append(abs(fPtr[i]))
                            chR.append(abs(fPtr[i + 1]))
                            i += 8
                        }
                    }
                }
            }
            guard !chL.isEmpty else { return ([], []) }
            var lp = [Float](repeating: 0.06, count: bins)
            var rp = [Float](repeating: 0.06, count: bins)
            let step = max(1, chL.count / bins)
            var globalMax: Float = 0.001
            for b in 0..<bins {
                let s0 = b * step
                let s1 = min(chL.count, (b + 1) * step)
                if s0 < s1 {
                    var mxL: Float = 0
                    var mxR: Float = 0
                    for j in s0..<s1 {
                        if chL[j] > mxL { mxL = chL[j] }
                        if chR[j] > mxR { mxR = chR[j] }
                    }
                    lp[b] = mxL
                    rp[b] = mxR
                    globalMax = max(globalMax, mxL, mxR)
                }
            }
            for b in 0..<bins {
                lp[b] = max(0.05, min(1.0, lp[b] / globalMax))
                rp[b] = max(0.05, min(1.0, rp[b] / globalMax))
            }
            return (lp, rp)
        }.value
        if !Task.isCancelled {
            self.audioWaveformLeft = leftPeaks
            self.audioWaveformRight = rightPeaks
        }
    }

    // MARK: - Preview Rendering (Generation-Guarded, Cancellable)

    func onEditStateChanged() {
        renderFilteredPreview(frameIndex: activeEditFrameIndex ?? currentFrameIndex)
        if isPlaying, case .video = source {
            updateLivePlayerComposition()
        }
    }

    func toggleShowOriginal() {
        showOriginal.toggle()
    }

    func renderOriginalPreviewIfNeeded() {
        guard showOriginal, let baseCI = currentBaseCI else { return }
        Task { [weak self] in
            let cg: CGImage? = await Task.detached(priority: .userInitiated) {
                FilterEngine.shared.renderCGImage(baseCI)
            }.value
            guard let self, self.showOriginal, let cg else { return }
            self.originalPreviewImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
    }

    func renderFilteredPreview(frameIndex: Int) {
        renderTask?.cancel()
        guard let baseCI = currentBaseCI else { return }
        renderGeneration &+= 1
        let gen = renderGeneration
        let eff = editState.effectiveState(forFrame: frameIndex)
        let simulateExport = (selectedTab == .export && showQualityPreview)
        let fps = sourceFPS

        renderTask = Task { [weak self] in
            if simulateExport {
                // Coalesce rapid bitrate/resolution slider drags before JPEG encode/decode simulation
                try? await Task.sleep(nanoseconds: 65_000_000)
                if Task.isCancelled { return }
            }
            let cg: CGImage? = await Task.detached(priority: .userInitiated) {
                if Task.isCancelled { return nil }
                var processed = FilterEngine.shared.apply(to: baseCI, state: eff)
                if simulateExport {
                    processed = FilterEngine.shared.applyExportPreviewSimulation(to: processed, state: eff, fps: fps)
                }
                if Task.isCancelled { return nil }
                return FilterEngine.shared.renderCGImage(processed)
            }.value
            guard let self, !Task.isCancelled, self.renderGeneration == gen, let cg else { return }
            self.previewImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
    }

    func extractPreviewFrame(at seconds: Double, refreshFilterSwatches: Bool) async {
        guard let gen = previewImageGenerator else { return }
        let cm = CMTime(seconds: seconds, preferredTimescale: 600)
        if let (cg, _) = try? await gen.image(at: cm) {
            if Task.isCancelled { return }
            let ci = CIImage(cgImage: cg)
            self.currentBaseCI = ci
            if self.showOriginal {
                self.originalPreviewImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            } else {
                self.originalPreviewImage = nil
            }
            renderFilteredPreview(frameIndex: currentFrameIndex)
            if refreshFilterSwatches || filterThumbnails.isEmpty {
                regenerateFilterThumbnails()
            }
        }
    }

    func regenerateFilterThumbnails() {
        thumbRenderTask?.cancel()
        guard let baseCI = currentBaseCI else { return }
        let thumbSize = CGSize(width: 112, height: 112)
        let scaled = FilterEngine.shared.scale(baseCI, to: thumbSize)
        thumbRenderTask = Task { [weak self] in
            let rendered: [FilterPreset: CGImage] = await Task.detached(priority: .utility) {
                var dict: [FilterPreset: CGImage] = [:]
                for preset in FilterPreset.allCases {
                    if Task.isCancelled { break }
                    var st = EditState()
                    st.filterPreset = preset
                    st.filterIntensity = 1.0
                    let out = FilterEngine.shared.apply(to: scaled, state: st)
                    if let cg = FilterEngine.shared.renderCGImage(out) {
                        dict[preset] = cg
                    }
                }
                return dict
            }.value
            guard let self, !Task.isCancelled else { return }
            var imgs: [FilterPreset: NSImage] = [:]
            for (preset, cg) in rendered {
                imgs[preset] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
            self.filterThumbnails = imgs
        }
    }

    // MARK: - Status & Temp Cleanup

    func showStatus(_ msg: String, isError: Bool, exportedURL: URL? = nil, photosPermissionDenied: Bool = false) {
        statusMessage = msg
        isErrorStatus = isError
        lastExportedURL = isError ? nil : exportedURL
        showPhotosPermissionAction = photosPermissionDenied
    }

    func clearStatusBanner() {
        statusMessage = nil
        isErrorStatus = false
        lastExportedURL = nil
        showPhotosPermissionAction = false
    }

    func revealLastExportInFinder() {
        guard let url = lastExportedURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openPhotosPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
            NSWorkspace.shared.open(url)
        }
    }

    private func cleanupStaleTempDirectories() {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
        if let items = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: [.creationDateKey]) {
            let cutoff = Date().addingTimeInterval(-3600)
            for item in items {
                let name = item.lastPathComponent
                if name.hasPrefix("LivePhotoStudio_") || name.hasPrefix("LivePhotoPair_") || name.hasPrefix("LivePhotoImport_") {
                    if let created = (try? item.resourceValues(forKeys: [.creationDateKey]))?.creationDate, created < cutoff {
                        try? fm.removeItem(at: item)
                    }
                }
            }
        }
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let p = pow(10.0, Double(places))
        return (self * p).rounded() / p
    }
}
