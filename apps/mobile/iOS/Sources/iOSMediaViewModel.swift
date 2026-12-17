import AVFoundation
import CoreImage
import ImageIO
import LivePhotoCore
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PickedMovieFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("LPS_PickedMovies", isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = dir.appendingPathComponent("\(UUID().uuidString).\(ext)")
            if fm.fileExists(atPath: dest.path) {
                try? fm.removeItem(at: dest)
            }
            try fm.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

@MainActor
final class iOSMediaViewModel: ObservableObject {
    @Published var source: MediaSource?
    @Published var selectedTab: MobileInspectorTab = .adjust {
        didSet {
            if selectedTab != oldValue {
                onEditStateChanged()
            }
        }
    }
    @Published var editState = EditState()
    @Published var appSettings: AppSettings = AppSettings.load() {
        didSet { appSettings.save() }
    }

    @Published var showOriginal: Bool = false {
        didSet {
            if showOriginal {
                renderOriginalPreviewIfNeeded()
            }
        }
    }
    @Published var showQualityPreview: Bool = false
    @Published var showSettingsSheet: Bool = false
    @Published var zoom: CGFloat = 1.0
    @Published var pinchBaseZoom: CGFloat = 1.0

    @Published var pickerSelection: [PhotosPickerItem] = []

    @Published var previewImage: UIImage?
    @Published var originalPreviewImage: UIImage?
    @Published var filterThumbnails: [FilterPreset: UIImage] = [:]
    @Published var filmstripThumbnails: [UIImage] = []

    @Published var frameItems: [FrameItem] = []
    @Published var selectedFrameIndex: Int? = nil
    @Published var selectedFrameIndices: Set<Int> = []
    @Published var showOnlySelectedFrames: Bool = false
    @Published var framePickerLayout: FramePickerLayout = .grid

    @Published var audioWaveformLeft: [Float] = []
    @Published var audioWaveformRight: [Float] = []

    @Published var durationSeconds: Double = 3.0
    @Published var keyTimeSeconds: Double = 1.5
    @Published var playheadSeconds: Double = 1.5
    @Published var sourceFPS: Double = 30.0
    @Published var totalFrameCount: Int = 1
    @Published var hasAudio: Bool = false
    @Published var naturalSize: CGSize = CGSize(width: 1080, height: 1920)
    @Published var isPlaying: Bool = false
    @Published var avPlayer: AVPlayer?

    @Published var isExporting: Bool = false
    @Published var exportProgress: Double = 0.0
    @Published var exportedPVTShareURL: URL?
    @Published var statusMessage: String?
    @Published var isErrorStatus: Bool = false

    @Published var openFilter: Bool = true
    @Published var openLight: Bool = true
    @Published var openColor: Bool = false
    @Published var openBW: Bool = false
    @Published var openDetails: Bool = false
    @Published var openFrameAdjust: Bool = false
    @Published var cropScopeIsPerFrame: Bool = false

    private var currentBaseCI: CIImage?
    private var scrubCache: [(time: Double, cgImage: CGImage)] = []
    private var videoAsset: AVURLAsset?
    private var previewImageGenerator: AVAssetImageGenerator?
    private var frameURLs: [URL] = []
    private var framePlayTimer: Timer?
    private var playerEndObserver: NSObjectProtocol?
    private var renderTask: Task<Void, Never>?
    private var renderGeneration: UInt64 = 0
    private var thumbRenderTask: Task<Void, Never>?
    private var frameLoadTask: Task<Void, Never>?
    private var frameLoadGeneration: UInt64 = 0
    private var scrubTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private let livePlaybackStateBox = LockedBox(EditState())
    private var livePlaybackRenderSize: CGSize = .zero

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

    var effectiveDurationForEstimate: Double {
        let dur = max(0.2, durationSeconds)
        if case .video = source, totalFrameCount > 0 {
            let deleted = editState.deletedFrameCount
            let fps = max(12.0, sourceFPS)
            return max(0.2, dur - (Double(deleted) / fps))
        }
        if case .frames(let urls) = source {
            let kept = max(1, urls.count - editState.deletedFrameCount)
            return max(0.5, Double(kept) / max(1.0, editState.sequenceFPS))
        }
        return dur
    }

    var estimatedMovSizeMB: Double {
        let videoMB = (editState.bitrateMbps * effectiveDurationForEstimate) / 8.0
        let audioMB = (hasAudio && editState.audio.includeAudio) ? (0.128 * effectiveDurationForEstimate) / 8.0 : 0.0
        return videoMB + audioMB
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
            issues.append("\(editState.resolution.label) > \(recRes.label)")
        }
        if editState.bitrateMbps > maxMbps + 0.5 {
            issues.append("\(Int(editState.bitrateMbps)) Mbps > \(Int(maxMbps)) Mbps")
        }
        if estimatedMovSizeMB > maxMB {
            issues.append(String(format: "~%.1f MB > %.0f MB", estimatedMovSizeMB, maxMB))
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
        let target = appSettings.exportPlatform
        guard target != .general else { return }
        if editState.resolution.rawValue > target.recommendedResolution.rawValue {
            editState.resolution = target.recommendedResolution
        }
        let dur = max(0.5, effectiveDurationForEstimate)
        let sizeCapMbps = floor((target.maxRecommendedSizeMB * 8.0) / dur)
        let cap = min(target.maxUsefulBitrateMbps, sizeCapMbps > 0 ? sizeCapMbps : target.maxUsefulBitrateMbps)
        editState.bitrateMbps = max(2.0, min(editState.bitrateMbps, cap))
    }

    var currentFrameIndex: Int {
        let t = playheadSeconds
        switch source {
        case .video:
            guard totalFrameCount > 0 else { return 0 }
            let raw = Int((t * sourceFPS).rounded())
            return max(0, min(totalFrameCount - 1, raw))
        case .frames(let urls):
            guard !urls.isEmpty else { return 0 }
            let raw = Int((t * max(1.0, editState.sequenceFPS)).rounded())
            return max(0, min(urls.count - 1, raw))
        case .none:
            return 0
        }
    }

    var isCurrentFrameDeleted: Bool {
        editState.frameOverrides[currentFrameIndex]?.isDeleted ?? false
    }

    var currentFrameHasOverride: Bool {
        editState.frameOverrides[currentFrameIndex]?.hasVisualChanges ?? false
    }

    // MARK: - Frame Group Helpers

    var displayedFrameItems: [FrameItem] {
        showOnlySelectedFrames ? frameItems.filter { selectedFrameIndices.contains($0.id) } : frameItems
    }

    var activeTargetFrameIndices: [Int] {
        if !selectedFrameIndices.isEmpty { return selectedFrameIndices.sorted() }
        if let idx = selectedFrameIndex { return [idx] }
        return []
    }

    var isEditingFrameGroup: Bool { cropScopeIsPerFrame }

    var primaryPreviewFrameForEdit: Int? {
        selectedFrameIndex ?? selectedFrameIndices.sorted().last
    }

    func activeCropTransform() -> CropTransform {
        if let idx = primaryPreviewFrameForEdit, let c = editState.frameOverrides[idx]?.crop {
            return c
        }
        return editState.crop
    }

    func updateActiveCrop(_ mutator: (inout CropTransform) -> Void) {
        let targets = activeTargetFrameIndices
        if !targets.isEmpty {
            for idx in targets {
                var ov = editState.frameOverrides[idx] ?? FrameOverride()
                var crop = ov.crop ?? editState.crop
                mutator(&crop)
                ov.crop = crop
                editState.frameOverrides[idx] = ov
            }
        } else {
            mutator(&editState.crop)
        }
        onEditStateChanged()
    }

    func resetActiveCrop() {
        let targets = activeTargetFrameIndices
        if !targets.isEmpty {
            for idx in targets {
                var ov = editState.frameOverrides[idx] ?? FrameOverride()
                ov.crop = nil
                editState.frameOverrides[idx] = ov.hasEdits ? ov : nil
            }
        } else {
            editState.crop.reset()
        }
        onEditStateChanged()
    }

    func activeFrameFilterPreset(for idx: Int) -> FilterPreset { editState.frameOverrides[idx]?.filterPreset ?? editState.filterPreset }
    func setFrameFilterPreset(_ preset: FilterPreset, for idx: Int) {
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            var ov = editState.frameOverrides[t] ?? FrameOverride()
            ov.filterPreset = preset
            editState.frameOverrides[t] = ov
        }
        onEditStateChanged()
    }

    func activeFrameFilterIntensity(for idx: Int) -> Double { editState.frameOverrides[idx]?.filterIntensity ?? editState.filterIntensity }
    func setFrameFilterIntensity(_ val: Double, for idx: Int) {
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            var ov = editState.frameOverrides[t] ?? FrameOverride()
            ov.filterIntensity = val
            editState.frameOverrides[t] = ov
        }
        onEditStateChanged()
    }

    func activeFrameBrightness(for idx: Int) -> Double { editState.frameOverrides[idx]?.brightness ?? editState.brightness }
    func setFrameBrightness(_ val: Double, for idx: Int) {
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            var ov = editState.frameOverrides[t] ?? FrameOverride()
            ov.brightness = val
            editState.frameOverrides[t] = ov
        }
        onEditStateChanged()
    }

    func activeFrameContrast(for idx: Int) -> Double { editState.frameOverrides[idx]?.contrast ?? editState.contrast }
    func setFrameContrast(_ val: Double, for idx: Int) {
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            var ov = editState.frameOverrides[t] ?? FrameOverride()
            ov.contrast = val
            editState.frameOverrides[t] = ov
        }
        onEditStateChanged()
    }

    func activeFrameSaturation(for idx: Int) -> Double { editState.frameOverrides[idx]?.saturation ?? editState.saturation }
    func setFrameSaturation(_ val: Double, for idx: Int) {
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            var ov = editState.frameOverrides[t] ?? FrameOverride()
            ov.saturation = val
            editState.frameOverrides[t] = ov
        }
        onEditStateChanged()
    }

    func resetFrameOverride(_ idx: Int) {
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            editState.frameOverrides[t] = nil
        }
        onEditStateChanged()
    }

    func toggleDeleteFrame(_ idx: Int) {
        var ov = editState.frameOverrides[idx] ?? FrameOverride()
        ov.isDeleted.toggle()
        editState.frameOverrides[idx] = ov.hasEdits ? ov : nil
        onEditStateChanged()
    }

    func deleteSelectedFrames() {
        for idx in selectedFrameIndices {
            var ov = editState.frameOverrides[idx] ?? FrameOverride()
            ov.isDeleted = true
            editState.frameOverrides[idx] = ov
        }
        onEditStateChanged()
    }

    func restoreSelectedFrames() {
        for idx in selectedFrameIndices {
            var ov = editState.frameOverrides[idx] ?? FrameOverride()
            ov.isDeleted = false
            editState.frameOverrides[idx] = ov.hasEdits ? ov : nil
        }
        onEditStateChanged()
    }

    func toggleFrameSelection(_ idx: Int) {
        if selectedFrameIndices.contains(idx) {
            selectedFrameIndices.remove(idx)
            if selectedFrameIndex == idx {
                if let fallback = selectedFrameIndices.sorted().last {
                    setPreviewFrame(fallback)
                } else {
                    selectedFrameIndex = nil
                    onEditStateChanged()
                }
            }
            if selectedFrameIndices.isEmpty { showOnlySelectedFrames = false }
        } else {
            cropScopeIsPerFrame = true
            selectedFrameIndices.insert(idx)
            setPreviewFrame(idx)
        }
    }

    func setPreviewFrame(_ idx: Int) {
        selectedFrameIndex = idx
        if let item = frameItems.first(where: { $0.id == idx }) {
            scrubKeyTime(to: item.timeSec)
        } else {
            onEditStateChanged()
        }
    }

    func enterPerFrameScope(defaultFrame idx: Int) {
        cropScopeIsPerFrame = true
        if selectedFrameIndices.isEmpty && selectedFrameIndex == nil && !frameItems.isEmpty {
            let clamped = max(0, min(frameItems.count - 1, idx))
            selectedFrameIndices.insert(clamped)
            setPreviewFrame(clamped)
        }
    }

    func clearFrameSelection() {
        cropScopeIsPerFrame = false
        selectedFrameIndices.removeAll()
        selectedFrameIndex = nil
        showOnlySelectedFrames = false
        onEditStateChanged()
    }

    // MARK: - PhotosPicker Loading

    func handlePhotosSelection(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        Task {
            if items.count == 1, let movie = try? await items[0].loadTransferable(type: PickedMovieFile.self) {
                loadVideo(movie.url)
                return
            }

            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("LPS_iOS_Frames_\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            var imageURLs: [URL] = []

            for (i, item) in items.enumerated() {
                if let movie = try? await item.loadTransferable(type: PickedMovieFile.self) {
                    loadVideo(movie.url)
                    return
                }
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let u = tempDir.appendingPathComponent(String(format: "frame_%04d.jpg", i))
                    if (try? data.write(to: u)) != nil {
                        imageURLs.append(u)
                    }
                }
            }
            if !imageURLs.isEmpty {
                loadFrames(imageURLs)
            }
        }
    }

    private func loadVideo(_ url: URL) {
        loadTask?.cancel()
        scrubTask?.cancel()
        stopPlayback()
        source = .video(url)
        frameURLs = []
        scrubCache = []
        frameItems = []
        audioWaveformLeft = []
        audioWaveformRight = []
        selectedFrameIndex = nil
        selectedFrameIndices.removeAll()
        showOnlySelectedFrames = false
        cropScopeIsPerFrame = false
        exportedPVTShareURL = nil
        editState.frameOverrides.removeAll()
        statusMessage = nil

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
                naturalSize = CGSize(width: abs(rect.width), height: abs(rect.height))
                sourceFPS = fps
                durationSeconds = durSec
                totalFrameCount = max(1, Int((durSec * fps).rounded()))
                hasAudio = !aTracks.isEmpty
                keyTimeSeconds = durSec * 0.5
                playheadSeconds = durSec * 0.5
                editState.audio.reset(duration: durSec)

                await extractPreviewFrame(at: keyTimeSeconds, refreshFilterSwatches: true)
                async let scrubJob: Void = generateVideoThumbnailsAndScrubCache(asset: asset, duration: durSec, fps: fps)
                async let pickerJob: Void = populateVideoFramePicker(asset: asset, duration: durSec, fps: fps)
                if let at = aTracks.first {
                    async let waveJob: Void = extractAudioWaveform(from: asset, audioTrack: at, bins: 140)
                    _ = await (scrubJob, pickerJob, waveJob)
                } else {
                    _ = await (scrubJob, pickerJob)
                }
            } catch {
                if !Task.isCancelled {
                    showStatus("Video konnte nicht geladen werden: \(error.localizedDescription)", isError: true)
                }
            }
        }
    }

    private func loadFrames(_ urls: [URL]) {
        loadTask?.cancel()
        scrubTask?.cancel()
        frameLoadTask?.cancel()
        previewImageGenerator = nil
        stopPlayback()
        source = .frames(urls)
        videoAsset = nil
        frameURLs = urls
        scrubCache = []
        audioWaveformLeft = []
        audioWaveformRight = []
        selectedFrameIndex = urls.isEmpty ? nil : 0
        selectedFrameIndices = urls.isEmpty ? [] : [0]
        showOnlySelectedFrames = false
        cropScopeIsPerFrame = !urls.isEmpty
        exportedPVTShareURL = nil
        editState.frameOverrides.removeAll()
        hasAudio = false
        statusMessage = nil

        let fps = max(1.0, editState.sequenceFPS)
        if urls.count == 1 {
            let defaultSingleHolds = max(1, min(240, Int((3.0 * fps).rounded())))
            editState.frameOverrides[0] = FrameOverride(holdFrames: defaultSingleHolds)
        }
        sourceFPS = fps
        totalFrameCount = urls.count
        let tl = editState.sequenceTimeline(frameCount: urls.count)
        let durSec = max(0.05, tl.totalDurationSec)
        durationSeconds = durSec
        keyTimeSeconds = durSec * 0.5
        playheadSeconds = keyTimeSeconds

        if let first = urls.first, let src = CGImageSourceCreateWithURL(first as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? CGFloat,
           let h = props[kCGImagePropertyPixelHeight] as? CGFloat {
            let ori = (props[kCGImagePropertyOrientation] as? Int) ?? 1
            naturalSize = ori >= 5 ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
        }

        let spanByOrig = Dictionary(uniqueKeysWithValues: tl.spans.map { ($0.origIndex, $0) })
        frameItems = urls.enumerated().map { i, _ in
            FrameItem(id: i, timeSec: spanByOrig[i]?.startSec ?? 0.0, thumbnail: nil)
        }
        filmstripThumbnails = []
        loadFrameAtTime(keyTimeSeconds, refreshFilterSwatches: true)

        let urlSnapshot = urls
        loadTask = Task {
            let cgs: [Int: CGImage] = await Task.detached(priority: .utility) {
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 256
                ]
                var result: [Int: CGImage] = [:]
                for (i, u) in urlSnapshot.enumerated() {
                    if Task.isCancelled { break }
                    if let src = CGImageSourceCreateWithURL(u as CFURL, nil),
                       let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                        result[i] = cg
                    }
                }
                return result
            }.value
            if Task.isCancelled { return }
            for i in 0..<self.frameItems.count {
                if let cg = cgs[i] {
                    self.frameItems[i].thumbnail = UIImage(cgImage: cg)
                }
            }
            let slots = min(14, self.frameItems.count)
            self.filmstripThumbnails = (0..<slots).compactMap { s in
                let idx = slots == 1 ? 0 : (s * (self.frameItems.count - 1)) / max(1, slots - 1)
                return self.frameItems[idx].thumbnail
            }
        }
    }

    private func generateVideoThumbnailsAndScrubCache(asset: AVAsset, duration: Double, fps: Double) async {
        let filmSlots = 14
        let cacheSlots = max(filmSlots, min(72, Int((duration * 14).rounded())))
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 480, height: 480)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 20)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 20)

        var newCache: [(Double, CGImage)] = []
        var strip: [UIImage] = []
        for i in 0..<cacheSlots {
            if Task.isCancelled { return }
            let sec = cacheSlots <= 1 ? 0.0 : (Double(i) / Double(cacheSlots - 1)) * max(duration - 0.02, 0.0)
            if let (cg, _) = try? await gen.image(at: CMTime(seconds: sec, preferredTimescale: 600)) {
                newCache.append((sec, cg))
                if i % max(1, cacheSlots / filmSlots) == 0 && strip.count < filmSlots {
                    strip.append(UIImage(cgImage: cg))
                }
            }
        }
        if !Task.isCancelled {
            scrubCache = newCache
            filmstripThumbnails = strip
        }
    }

    private func populateVideoFramePicker(asset: AVAsset, duration: Double, fps: Double) async {
        let estFrames = max(1, Int((duration * fps).rounded()))
        let targetCount = min(estFrames, 90)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 180, height: 180)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)

        var items: [FrameItem] = []
        items.reserveCapacity(targetCount)
        for i in 0..<targetCount {
            if Task.isCancelled { return }
            let rawIdx = targetCount == estFrames ? i : (i * (estFrames - 1)) / max(1, targetCount - 1)
            let t = min(max(0.0, Double(rawIdx) / max(fps, 1.0)), max(duration - 0.01, 0.0))
            let img: UIImage? = (try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600))).map { UIImage(cgImage: $0.image) }
            items.append(FrameItem(id: rawIdx, timeSec: t, thumbnail: img))
        }
        if !Task.isCancelled {
            frameItems = items
        }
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
            audioWaveformLeft = leftPeaks
            audioWaveformRight = rightPeaks
        }
    }

    func stepKeyFrame(by delta: Int) {
        guard source != nil, durationSeconds > 0 else { return }
        if isPlaying { stopPlayback() }
        let fps = max(1.0, sourceFPS)
        let maxIdx = max(0, totalFrameCount - 1)
        let nextIdx = max(0, min(maxIdx, currentFrameIndex + delta))
        let targetSec = frameItems.first(where: { $0.id == nextIdx })?.timeSec
            ?? min(durationSeconds, max(0.0, Double(nextIdx) / fps))
        scrubKeyTime(to: targetSec)
    }

    func scrubKeyTime(to seconds: Double) {
        let clamped = max(0.0, min(max(durationSeconds - 0.01, 0.0), seconds))
        keyTimeSeconds = clamped
        playheadSeconds = clamped
        if isPlaying { stopPlayback() }

        if case .video = source {
            if let cachedCG = nearestCachedCGImage(for: clamped) {
                let ci = CIImage(cgImage: cachedCG)
                currentBaseCI = ci
                if showOriginal {
                    originalPreviewImage = UIImage(cgImage: cachedCG)
                }
                renderFilteredPreview(frameIndex: currentFrameIndex)
            }
            scrubTask?.cancel()
            scrubTask = Task {
                try? await Task.sleep(nanoseconds: 55_000_000)
                if Task.isCancelled { return }
                await extractPreviewFrame(at: clamped, refreshFilterSwatches: false)
            }
        } else if case .frames = source {
            loadFrameAtTime(clamped, refreshFilterSwatches: false)
        }
    }

    private func nearestCachedCGImage(for seconds: Double) -> CGImage? {
        guard !scrubCache.isEmpty else { return nil }
        var lo = 0
        var hi = scrubCache.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if scrubCache[mid].time < seconds { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0 && abs(scrubCache[lo - 1].time - seconds) < abs(scrubCache[lo].time - seconds) {
            return scrubCache[lo - 1].cgImage
        }
        return scrubCache[lo].cgImage
    }

    func updateSequenceFPS(_ newFPS: Double) {
        editState.sequenceFPS = newFPS
        sourceFPS = newFPS
        guard case .frames(let urls) = source, !urls.isEmpty else { return }
        let tl = editState.sequenceTimeline(frameCount: urls.count)
        let ratio = durationSeconds > 0 ? keyTimeSeconds / durationSeconds : 0.5
        let durSec = max(0.05, tl.totalDurationSec)
        durationSeconds = durSec
        keyTimeSeconds = durSec * ratio
        playheadSeconds = keyTimeSeconds
    }

    private func extractPreviewFrame(at seconds: Double, refreshFilterSwatches: Bool) async {
        guard let gen = previewImageGenerator else { return }
        if let (cg, _) = try? await gen.image(at: CMTime(seconds: seconds, preferredTimescale: 600)) {
            if Task.isCancelled { return }
            currentBaseCI = CIImage(cgImage: cg)
            if showOriginal {
                originalPreviewImage = UIImage(cgImage: cg)
            } else {
                originalPreviewImage = nil
            }
            renderFilteredPreview(frameIndex: currentFrameIndex)
            if refreshFilterSwatches || filterThumbnails.isEmpty {
                regenerateFilterThumbnails()
            }
        }
    }

    private func loadFrameAtTime(_ seconds: Double, refreshFilterSwatches: Bool) {
        guard !frameURLs.isEmpty else { return }
        let idx = editState.frameIndexForSequenceTime(seconds, frameCount: frameURLs.count)
        let url = frameURLs[idx]
        frameLoadTask?.cancel()
        frameLoadGeneration &+= 1
        let gen = frameLoadGeneration
        frameLoadTask = Task { [weak self] in
            let previewCI: CIImage? = await Task.detached(priority: .userInitiated) {
                if Task.isCancelled { return nil }
                guard let ci = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { return nil }
                let normalized = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.origin.x, y: -ci.extent.origin.y))
                let maxDim = max(normalized.extent.width, normalized.extent.height)
                if maxDim > 1280 {
                    let s = 1280.0 / maxDim
                    return normalized.transformed(by: CGAffineTransform(scaleX: s, y: s))
                }
                return normalized
            }.value
            guard let self, !Task.isCancelled, self.frameLoadGeneration == gen, let previewCI else { return }
            self.currentBaseCI = previewCI
            if self.showOriginal {
                self.renderOriginalPreviewIfNeeded()
            } else {
                self.originalPreviewImage = nil
            }
            self.renderFilteredPreview(frameIndex: idx)
            if refreshFilterSwatches || self.filterThumbnails.isEmpty {
                self.regenerateFilterThumbnails()
            }
        }
    }

    func onEditStateChanged() {
        renderFilteredPreview(frameIndex: currentFrameIndex)
        if isPlaying, case .video = source {
            updateLivePlayerComposition()
        }
    }

    func renderOriginalPreviewIfNeeded() {
        guard showOriginal, let baseCI = currentBaseCI else { return }
        Task { [weak self] in
            let cg: CGImage? = await Task.detached(priority: .userInitiated) {
                FilterEngine.shared.renderCGImage(baseCI)
            }.value
            guard let self, self.showOriginal, let cg else { return }
            self.originalPreviewImage = UIImage(cgImage: cg)
        }
    }

    private func renderFilteredPreview(frameIndex: Int) {
        renderTask?.cancel()
        guard let baseCI = currentBaseCI else { return }
        renderGeneration &+= 1
        let gen = renderGeneration
        let eff = editState.effectiveState(forFrame: frameIndex)
        let simulateExport = (selectedTab == .export && showQualityPreview)
        let fps = sourceFPS

        renderTask = Task { [weak self] in
            if simulateExport {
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
            self.previewImage = UIImage(cgImage: cg)
        }
    }

    private func regenerateFilterThumbnails() {
        thumbRenderTask?.cancel()
        guard let baseCI = currentBaseCI else { return }
        let scaled = FilterEngine.shared.scale(baseCI, to: CGSize(width: 112, height: 112))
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
            var dict: [FilterPreset: UIImage] = [:]
            for (preset, cg) in rendered {
                dict[preset] = UIImage(cgImage: cg)
            }
            self.filterThumbnails = dict
        }
    }

    func togglePlayback() {
        if isPlaying { stopPlayback() } else { startPlayback() }
    }

    private func buildLiveVideoComposition(asset: AVAsset, renderSize: CGSize) -> AVMutableVideoComposition {
        let stateBox = livePlaybackStateBox
        let comp = AVMutableVideoComposition(asset: asset) { req in
            let filtered = FilterEngine.shared.apply(to: req.sourceImage, state: stateBox.get())
            let fitted = FilterEngine.shared.scale(filtered, to: renderSize)
            req.finish(with: fitted, context: FilterEngine.shared.ciContext)
        }
        comp.renderSize = renderSize
        comp.frameDuration = CMTime(value: 1, timescale: Int32(max(12, min(120, Int(sourceFPS.rounded())))))
        return comp
    }

    private func startPlayback() {
        guard source != nil else { return }
        isPlaying = true

        switch source {
        case .video:
            guard let asset = videoAsset else { return }
            livePlaybackStateBox.set(editState)
            let renderSize = FilterEngine.shared.croppedExtentSize(for: naturalSize, crop: editState.crop)
            livePlaybackRenderSize = renderSize

            let item = AVPlayerItem(asset: asset)
            item.videoComposition = buildLiveVideoComposition(asset: asset, renderSize: renderSize)

            let player = AVPlayer(playerItem: item)
            player.automaticallyWaitsToMinimizeStalling = false
            player.isMuted = !editState.audio.includeAudio
            player.volume = Float(min(1.0, max(0.0, editState.audio.volume)))
            avPlayer = player

            if let obs = playerEndObserver { NotificationCenter.default.removeObserver(obs) }
            playerEndObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.stopPlayback() }
            }
            player.play()

        case .frames:
            let tl = editState.sequenceTimeline(frameCount: frameURLs.count)
            guard tl.totalFrames > 1 else { isPlaying = false; return }
            let fps = max(1.0, editState.sequenceFPS)
            let outTickBox = LockedBox(0)
            let interval = 1.0 / fps
            framePlayTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.isPlaying else { return }
                    let tick = outTickBox.withLock { v -> Int in
                        let cur = v
                        v += 1
                        return cur
                    }
                    if tick >= tl.totalFrames {
                        self.stopPlayback()
                        self.loadFrameAtTime(self.keyTimeSeconds, refreshFilterSwatches: false)
                        return
                    }
                    let t = Double(tick) / fps
                    self.playheadSeconds = t
                    self.loadFrameAtTime(t, refreshFilterSwatches: false)
                }
            }
        case .none:
            isPlaying = false
        }
    }

    private func updateLivePlayerComposition() {
        livePlaybackStateBox.set(editState)
        guard let player = avPlayer else { return }
        player.isMuted = !editState.audio.includeAudio
        player.volume = Float(min(1.0, max(0.0, editState.audio.volume)))

        let desiredRenderSize = FilterEngine.shared.croppedExtentSize(for: naturalSize, crop: editState.crop)
        if abs(desiredRenderSize.width - livePlaybackRenderSize.width) > 1.0 ||
           abs(desiredRenderSize.height - livePlaybackRenderSize.height) > 1.0,
           let item = player.currentItem,
           let asset = videoAsset {
            livePlaybackRenderSize = desiredRenderSize
            item.videoComposition = buildLiveVideoComposition(asset: asset, renderSize: desiredRenderSize)
        }
    }

    func stopPlayback() {
        isPlaying = false
        avPlayer?.pause()
        avPlayer = nil
        livePlaybackRenderSize = .zero
        framePlayTimer?.invalidate()
        framePlayTimer = nil
        if let obs = playerEndObserver {
            NotificationCenter.default.removeObserver(obs)
            playerEndObserver = nil
        }
    }

    // MARK: - Exports (Apple Photos + .pvt ShareLink)

    func importDirectlyToApplePhotos() {
        guard let source else { return }
        isExporting = true
        exportProgress = 0
        statusMessage = nil

        Task {
            do {
                _ = try await LivePhotoExporter.shared.importToApplePhotos(
                    source: source,
                    state: editState,
                    keyTimeSeconds: keyTimeSeconds
                ) { p in
                    Task { @MainActor in self.exportProgress = p }
                }
                isExporting = false
                showStatus("Direkt als Live Photo in Apple Fotos gespeichert!", isError: false)
            } catch {
                isExporting = false
                showStatus(error.localizedDescription, isError: true)
            }
        }
    }

    func preparePVTForSharing() {
        guard let source else { return }
        isExporting = true
        exportProgress = 0
        statusMessage = nil
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("LivePhoto_\(editState.resolution.label)_\(UUID().uuidString.prefix(6)).pvt")

        Task {
            do {
                try await LivePhotoExporter.shared.exportAsPVT(
                    source: source,
                    state: editState,
                    keyTimeSeconds: keyTimeSeconds,
                    destinationPVT: outURL
                ) { p in
                    Task { @MainActor in self.exportProgress = p }
                }
                isExporting = false
                exportedPVTShareURL = outURL
                showStatus("Live Photo (.pvt) bereit zum Teilen via AirDrop / Dateien.", isError: false)
            } catch {
                isExporting = false
                showStatus(error.localizedDescription, isError: true)
            }
        }
    }

    private func showStatus(_ msg: String, isError: Bool) {
        statusMessage = msg
        isErrorStatus = isError
    }
}
