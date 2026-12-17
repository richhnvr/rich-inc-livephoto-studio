import AppKit
import CoreImage
import Foundation
import ImageIO
import LivePhotoCore
import UniformTypeIdentifiers

extension MediaViewModel {

    // MARK: - Frame Sequence Timeline & Per-Frame Helpers

    var isFramesSource: Bool {
        if case .frames = source { return true }
        return false
    }

    func holdFrames(for index: Int) -> Int {
        editState.holdFrames(forFrame: index)
    }

    func frameDurationSeconds(for index: Int) -> Double {
        editState.frameDurationSeconds(forFrame: index)
    }

    func formattedFrameDuration(for index: Int) -> String {
        String(format: "%.2f s", frameDurationSeconds(for: index))
    }

    var sequenceTimelineSummary: (totalFrames: Int, totalDurationSec: Double) {
        guard case .frames(let urls) = source else {
            return (0, 0)
        }
        let tl = editState.sequenceTimeline(frameCount: urls.count)
        return (tl.totalFrames, tl.totalDurationSec)
    }

    var currentFrameIndex: Int {
        let t = hoverTime ?? playheadSeconds
        switch source {
        case .video:
            guard totalFrameCount > 0 else { return 0 }
            let raw = Int((t * sourceFPS).rounded())
            return max(0, min(totalFrameCount - 1, raw))
        case .frames(let urls):
            if let sel = selectedFrameIndex, abs(t - playheadSeconds) < 0.001,
               editState.frameOverrides[sel]?.isDeleted == true {
                return sel
            }
            return editState.frameIndexForSequenceTime(t, frameCount: urls.count)
        case .none:
            return 0
        }
    }

    var activeEditFrameIndex: Int? {
        if selectedTab == .crop || isFramesSource {
            return selectedFrameIndex ?? currentFrameIndex
        }
        return currentFrameIndex
    }

    var isCurrentFrameDeleted: Bool {
        let idx = selectedFrameIndex ?? currentFrameIndex
        return editState.frameOverrides[idx]?.isDeleted ?? false
    }

    var currentFrameHasOverride: Bool {
        let idx = selectedFrameIndex ?? currentFrameIndex
        return editState.frameOverrides[idx]?.hasVisualChanges ?? false
    }

    var effectiveDurationForEstimate: Double {
        let fps = max(1.0, sourceFPS)
        let deletedSec = Double(editState.deletedFrameCount) / fps
        switch source {
        case .video:
            return max(0.2, durationSeconds - deletedSec)
        case .frames(let urls):
            let tl = editState.sequenceTimeline(frameCount: urls.count)
            return max(0.05, tl.totalDurationSec)
        case .none:
            return 5.0
        }
    }

    var estimatedMovSizeMB: Double {
        let videoMB = (editState.bitrateMbps * effectiveDurationForEstimate) / 8.0
        let audioMB = (hasAudio && editState.audio.includeAudio) ? (0.128 * effectiveDurationForEstimate) / 8.0 : 0.0
        return videoMB + audioMB
    }

    // MARK: - Active Crop / Multi-Frame Group Accessors

    var displayedFrameItems: [FrameItem] {
        if showOnlySelectedFrames {
            return frameItems.filter { selectedFrameIndices.contains($0.id) }
        }
        return frameItems
    }

    var activeTargetFrameIndices: [Int] {
        if !selectedFrameIndices.isEmpty {
            return selectedFrameIndices.sorted()
        }
        if let idx = selectedFrameIndex {
            return [idx]
        }
        return []
    }

    var isEditingFrameGroup: Bool {
        cropScopeIsPerFrame
    }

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
        recordUndoCheckpoint(coalesce: true)
        let targets = activeTargetFrameIndices
        if cropScopeIsPerFrame && !targets.isEmpty {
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
        recordUndoCheckpoint()
        let targets = activeTargetFrameIndices
        if cropScopeIsPerFrame && !targets.isEmpty {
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

    func activeFrameFilterPreset(for idx: Int) -> FilterPreset {
        editState.frameOverrides[idx]?.filterPreset ?? editState.filterPreset
    }

    func setFrameFilterPreset(_ preset: FilterPreset, for idx: Int) {
        recordUndoCheckpoint()
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            var ov = editState.frameOverrides[t] ?? FrameOverride()
            ov.filterPreset = preset
            editState.frameOverrides[t] = ov
        }
        onEditStateChanged()
    }

    func activeFrameFilterIntensity(for idx: Int) -> Double {
        editState.frameOverrides[idx]?.filterIntensity ?? editState.filterIntensity
    }

    func setFrameFilterIntensity(_ val: Double, for idx: Int) {
        recordUndoCheckpoint(coalesce: true)
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            var ov = editState.frameOverrides[t] ?? FrameOverride()
            ov.filterIntensity = val
            editState.frameOverrides[t] = ov
        }
        onEditStateChanged()
    }

    func activeFrameBrightness(for idx: Int) -> Double {
        editState.frameOverrides[idx]?.brightness ?? editState.brightness
    }

    func setFrameBrightness(_ val: Double, for idx: Int) {
        recordUndoCheckpoint(coalesce: true)
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            var ov = editState.frameOverrides[t] ?? FrameOverride()
            ov.brightness = val
            editState.frameOverrides[t] = ov
        }
        onEditStateChanged()
    }

    func activeFrameContrast(for idx: Int) -> Double {
        editState.frameOverrides[idx]?.contrast ?? editState.contrast
    }

    func setFrameContrast(_ val: Double, for idx: Int) {
        recordUndoCheckpoint(coalesce: true)
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            var ov = editState.frameOverrides[t] ?? FrameOverride()
            ov.contrast = val
            editState.frameOverrides[t] = ov
        }
        onEditStateChanged()
    }

    func activeFrameSaturation(for idx: Int) -> Double {
        editState.frameOverrides[idx]?.saturation ?? editState.saturation
    }

    func setFrameSaturation(_ val: Double, for idx: Int) {
        recordUndoCheckpoint(coalesce: true)
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            var ov = editState.frameOverrides[t] ?? FrameOverride()
            ov.saturation = val
            editState.frameOverrides[t] = ov
        }
        onEditStateChanged()
    }

    func resetFrameOverride(_ idx: Int) {
        recordUndoCheckpoint()
        let targets = activeTargetFrameIndices.isEmpty ? [idx] : activeTargetFrameIndices
        for t in targets {
            if let hold = editState.frameOverrides[t]?.holdFrames, hold != 1 {
                editState.frameOverrides[t] = FrameOverride(holdFrames: hold)
            } else {
                editState.frameOverrides[t] = nil
            }
        }
        onEditStateChanged()
    }

    func setHoldFrames(_ count: Int, for idx: Int) {
        recordUndoCheckpoint(coalesce: true)
        let clamped = max(1, min(240, count))
        var ov = editState.frameOverrides[idx] ?? FrameOverride()
        ov.holdFrames = clamped == 1 ? nil : clamped
        editState.frameOverrides[idx] = ov.hasEdits ? ov : nil
        recalculateSequenceTimeline()
        onEditStateChanged()
    }

    func setHoldFramesForActiveSelection(_ count: Int) {
        recordUndoCheckpoint(coalesce: true)
        let clamped = max(1, min(240, count))
        let targets = activeTargetFrameIndices.isEmpty
            ? [primaryPreviewFrameForEdit ?? currentFrameIndex]
            : activeTargetFrameIndices
        for idx in targets {
            var ov = editState.frameOverrides[idx] ?? FrameOverride()
            ov.holdFrames = clamped == 1 ? nil : clamped
            editState.frameOverrides[idx] = ov.hasEdits ? ov : nil
        }
        recalculateSequenceTimeline()
        onEditStateChanged()
    }

    func recalculateSequenceTimeline() {
        guard case .frames(let urls) = source, !urls.isEmpty else { return }
        let tl = editState.sequenceTimeline(frameCount: urls.count)
        let spanByOrig = Dictionary(uniqueKeysWithValues: tl.spans.map { ($0.origIndex, $0) })
        var lastStartSec = 0.0
        for i in 0..<frameItems.count {
            if let span = spanByOrig[frameItems[i].id] {
                frameItems[i].timeSec = span.startSec
                lastStartSec = span.startSec
            } else {
                frameItems[i].timeSec = lastStartSec
            }
        }
        let newDur = max(0.05, tl.totalDurationSec)
        let prevDur = durationSeconds
        let ratio = prevDur > 0 ? (keyTimeSeconds / prevDur) : 0.5
        durationSeconds = newDur
        keyTimeSeconds = max(0.0, min(max(newDur - 0.01, 0.0), newDur * ratio))
        playheadSeconds = keyTimeSeconds
    }

    func moveFrame(from sourceIndex: Int, delta: Int) {
        guard case .frames = source else { return }
        let destIndex = sourceIndex + delta
        guard sourceIndex >= 0, sourceIndex < frameURLs.count,
              destIndex >= 0, destIndex < frameURLs.count,
              sourceIndex != destIndex else { return }

        recordUndoCheckpoint()
        frameURLs.swapAt(sourceIndex, destIndex)
        source = .frames(frameURLs)

        let imgA = frameItems[sourceIndex].thumbnail
        let imgB = frameItems[destIndex].thumbnail
        frameItems[sourceIndex].thumbnail = imgB
        frameItems[destIndex].thumbnail = imgA

        let ovA = editState.frameOverrides[sourceIndex]
        let ovB = editState.frameOverrides[destIndex]
        editState.frameOverrides[sourceIndex] = ovB
        editState.frameOverrides[destIndex] = ovA

        if selectedFrameIndex == sourceIndex { selectedFrameIndex = destIndex }
        else if selectedFrameIndex == destIndex { selectedFrameIndex = sourceIndex }

        let hasA = selectedFrameIndices.contains(sourceIndex)
        let hasB = selectedFrameIndices.contains(destIndex)
        if hasA != hasB {
            if hasA {
                selectedFrameIndices.remove(sourceIndex)
                selectedFrameIndices.insert(destIndex)
            } else {
                selectedFrameIndices.remove(destIndex)
                selectedFrameIndices.insert(sourceIndex)
            }
        }

        recalculateSequenceTimeline()
        refreshFilmstripFromFrameItems()
        loadFrameAtTime(keyTimeSeconds, refreshFilterSwatches: false)
    }

    func restoreFrameSequenceOrder(urls: [URL]) {
        var existingThumbs: [URL: NSImage] = [:]
        for (i, u) in frameURLs.enumerated() where i < frameItems.count {
            if let img = frameItems[i].thumbnail {
                existingThumbs[u] = img
            }
        }
        frameURLs = urls
        source = .frames(urls)
        totalFrameCount = urls.count
        frameItems = urls.enumerated().map { idx, u in
            FrameItem(id: idx, timeSec: 0, thumbnail: existingThumbs[u])
        }
        if let sel = selectedFrameIndex, sel >= urls.count {
            selectedFrameIndex = urls.isEmpty ? nil : urls.count - 1
        }
        selectedFrameIndices = selectedFrameIndices.filter { $0 < urls.count }
        let missingURLs = urls.enumerated().filter { existingThumbs[$0.element] == nil }
        if !missingURLs.isEmpty {
            let snapshot = missingURLs.map { ($0.offset, $0.element) }
            Task {
                for (slot, url) in snapshot {
                    let decoded = await decodeThumbnails(for: [url], startIndex: slot)
                    if let img = decoded[slot], slot < self.frameItems.count {
                        self.frameItems[slot].thumbnail = img
                    }
                }
                self.refreshFilmstripFromFrameItems()
            }
        }
    }

    func appendFramesPanel() {
        guard isFramesSource else {
            openFramesPanel()
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Weitere Bilder zur Sequenz hinzufügen"
        panel.allowedContentTypes = [.image, .png, .jpeg, .heic]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }

        recordUndoCheckpoint()
        let existingCount = frameURLs.count
        let added = panel.urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        // If starting from a 1-image 72f default, convert it to 12f so sequence flows cleanly or keep user choice
        frameURLs.append(contentsOf: added)
        source = .frames(frameURLs)
        totalFrameCount = frameURLs.count

        for offset in 0..<added.count {
            frameItems.append(FrameItem(id: existingCount + offset, timeSec: 0, thumbnail: nil))
        }
        recalculateSequenceTimeline()

        let addedSnapshot = added
        Task {
            let decoded = await decodeThumbnails(for: addedSnapshot, startIndex: existingCount)
            if Task.isCancelled { return }
            for (idx, img) in decoded where idx < self.frameItems.count {
                self.frameItems[idx].thumbnail = img
            }
            self.refreshFilmstripFromFrameItems()
        }
    }

    func toggleDeleteFrame(_ idx: Int) {
        recordUndoCheckpoint()
        var ov = editState.frameOverrides[idx] ?? FrameOverride()
        ov.isDeleted.toggle()
        editState.frameOverrides[idx] = ov.hasEdits ? ov : nil
        recalculateSequenceTimeline()
        onEditStateChanged()
    }

    func deleteSelectedFrames() {
        recordUndoCheckpoint()
        for idx in selectedFrameIndices {
            var ov = editState.frameOverrides[idx] ?? FrameOverride()
            ov.isDeleted = true
            editState.frameOverrides[idx] = ov
        }
        recalculateSequenceTimeline()
        onEditStateChanged()
    }

    func restoreSelectedFrames() {
        recordUndoCheckpoint()
        for idx in selectedFrameIndices {
            var ov = editState.frameOverrides[idx] ?? FrameOverride()
            ov.isDeleted = false
            editState.frameOverrides[idx] = ov.hasEdits ? ov : nil
        }
        recalculateSequenceTimeline()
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
            if selectedFrameIndices.isEmpty {
                showOnlySelectedFrames = false
            }
        } else {
            cropScopeIsPerFrame = true
            selectedFrameIndices.insert(idx)
            setPreviewFrame(idx)
        }
    }

    func setPreviewFrame(_ idx: Int) {
        selectedFrameIndex = idx
        if isFramesSource && idx >= 0 && idx < frameURLs.count {
            if let item = frameItems.first(where: { $0.id == idx }),
               editState.frameOverrides[idx]?.isDeleted != true {
                keyTimeSeconds = item.timeSec
                playheadSeconds = item.timeSec
            }
            loadSpecificFrameImage(atIndex: idx, refreshFilterSwatches: false)
        } else if let item = frameItems.first(where: { $0.id == idx }) {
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

    func selectFrameInPicker(_ idx: Int?) {
        guard let idx else {
            clearFrameSelection()
            return
        }
        cropScopeIsPerFrame = true
        selectedFrameIndices.insert(idx)
        setPreviewFrame(idx)
    }

    // MARK: - Frame Sequence Loading & Thumbnailing

    func loadFrames(_ urls: [URL]) {
        loadTask?.cancel()
        scrubTask?.cancel()
        frameLoadTask?.cancel()
        previewImageGenerator = nil
        source = .frames(urls)
        videoAsset = nil
        avPlayer = nil
        frameURLs = urls
        framePreviewCache.removeAll()
        framePreviewOrder.removeAll()
        scrubCache = []
        audioWaveformLeft = []
        audioWaveformRight = []
        cropScopeIsPerFrame = true
        selectedFrameIndex = urls.isEmpty ? nil : 0
        selectedFrameIndices = urls.isEmpty ? [] : [0]
        showOnlySelectedFrames = false
        hoverTime = nil
        editState.frameOverrides.removeAll()
        clearUndoHistory()
        hasAudio = false
        clearStatusBanner()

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

        if let first = urls.first, let headerSize = Self.imageHeaderPixelSize(at: first) {
            naturalSize = headerSize
        }

        let spanByOrig = Dictionary(uniqueKeysWithValues: tl.spans.map { ($0.origIndex, $0) })
        frameItems = urls.enumerated().map { i, _ in
            FrameItem(id: i, timeSec: spanByOrig[i]?.startSec ?? 0.0, thumbnail: nil)
        }
        filmstripThumbnails = []

        loadFrameAtTime(keyTimeSeconds, refreshFilterSwatches: true)

        let urlSnapshot = urls
        loadTask = Task {
            let decoded = await decodeThumbnails(for: urlSnapshot, startIndex: 0)
            if Task.isCancelled { return }
            for i in 0..<self.frameItems.count {
                if let img = decoded[self.frameItems[i].id] {
                    self.frameItems[i].thumbnail = img
                }
            }
            self.refreshFilmstripFromFrameItems()
        }
    }

    private nonisolated static func imageHeaderPixelSize(at url: URL) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let h = props[kCGImagePropertyPixelHeight] as? CGFloat else {
            return nil
        }
        let orientation = (props[kCGImagePropertyOrientation] as? Int) ?? 1
        return orientation >= 5 ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    private func decodeThumbnails(for urls: [URL], startIndex: Int) async -> [Int: NSImage] {
        let cgs: [Int: CGImage] = await Task.detached(priority: .utility) {
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 256
            ]
            var result: [Int: CGImage] = [:]
            for (offset, u) in urls.enumerated() {
                if Task.isCancelled { break }
                if let src = CGImageSourceCreateWithURL(u as CFURL, nil),
                   let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                    result[startIndex + offset] = cg
                }
            }
            return result
        }.value
        var imgs: [Int: NSImage] = [:]
        for (idx, cg) in cgs {
            imgs[idx] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        return imgs
    }

    func refreshFilmstripFromFrameItems() {
        let count = frameItems.count
        guard count > 0 else { filmstripThumbnails = []; return }
        let slots = min(18, count)
        var strip: [NSImage] = []
        for s in 0..<slots {
            let idx = slots == 1 ? 0 : (s * (count - 1)) / (slots - 1)
            if let img = frameItems[idx].thumbnail {
                strip.append(img)
            }
        }
        filmstripThumbnails = strip
    }

    func updateSequenceFPS(_ newFPS: Double) {
        recordUndoCheckpoint(coalesce: true)
        editState.sequenceFPS = newFPS
        sourceFPS = newFPS
        recalculateSequenceTimeline()
    }

    func loadFrameAtTime(_ seconds: Double, refreshFilterSwatches: Bool) {
        guard !frameURLs.isEmpty else { return }
        let idx = editState.frameIndexForSequenceTime(seconds, frameCount: frameURLs.count)
        loadSpecificFrameImage(atIndex: idx, refreshFilterSwatches: refreshFilterSwatches)
    }

    private func cachedFramePreview(for url: URL) -> CIImage? {
        guard let ci = framePreviewCache[url] else { return nil }
        framePreviewOrder.removeAll { $0 == url }
        framePreviewOrder.append(url)
        return ci
    }

    private func storeFramePreview(_ ci: CIImage, for url: URL) {
        framePreviewOrder.removeAll { $0 == url }
        framePreviewOrder.append(url)
        framePreviewCache[url] = ci
        while framePreviewOrder.count > 48 {
            let evicted = framePreviewOrder.removeFirst()
            framePreviewCache.removeValue(forKey: evicted)
        }
    }

    func loadSpecificFrameImage(atIndex idx: Int, refreshFilterSwatches: Bool) {
        guard idx >= 0, idx < frameURLs.count else { return }
        let url = frameURLs[idx]
        if let cached = cachedFramePreview(for: url) {
            currentBaseCI = cached
            if showOriginal {
                renderOriginalPreviewIfNeeded()
            } else {
                originalPreviewImage = nil
            }
            renderFilteredPreview(frameIndex: idx)
            if refreshFilterSwatches || filterThumbnails.isEmpty {
                regenerateFilterThumbnails()
            }
            return
        }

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
            self.storeFramePreview(previewCI, for: url)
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
}
