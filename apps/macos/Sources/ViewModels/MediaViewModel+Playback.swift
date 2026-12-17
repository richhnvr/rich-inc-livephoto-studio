import AppKit
@preconcurrency import AVFoundation
@preconcurrency import CoreImage
import Foundation
import LivePhotoCore

extension MediaViewModel {

    // MARK: - Ultra-Fast Timeline Hover & Scrubbing

    func hoverScrub(to seconds: Double?) {
        hoverTime = seconds
        guard !isPlaying else { return }

        guard let sec = seconds else {
            if case .video = source {
                scrubTask?.cancel()
                scrubTask = Task { await extractPreviewFrame(at: self.keyTimeSeconds, refreshFilterSwatches: false) }
            } else if case .frames = source {
                loadFrameAtTime(keyTimeSeconds, refreshFilterSwatches: false)
            }
            return
        }

        let now = CFAbsoluteTimeGetCurrent()
        if now - lastHoverRenderTime < 0.022 { return }
        lastHoverRenderTime = now

        if case .video = source, let cachedCG = nearestCachedCGImage(for: sec) {
            let ci = CIImage(cgImage: cachedCG)
            self.currentBaseCI = ci
            if self.showOriginal {
                self.originalPreviewImage = NSImage(cgImage: cachedCG, size: NSSize(width: cachedCG.width, height: cachedCG.height))
            }
            renderFilteredPreview(frameIndex: currentFrameIndex)
        } else if case .frames = source {
            loadFrameAtTime(sec, refreshFilterSwatches: false)
        }
    }

    func stepKeyFrame(by delta: Int) {
        guard source != nil, durationSeconds > 0 else { return }
        if isPlaying {
            stopPlayback()
        }
        hoverTime = nil

        if case .frames(let urls) = source, !urls.isEmpty {
            let tl = editState.sequenceTimeline(frameCount: urls.count)
            guard !tl.spans.isEmpty else { return }
            let cur = currentFrameIndex
            let pos = tl.spans.firstIndex(where: { $0.origIndex == cur }) ?? 0
            let nextPos = max(0, min(tl.spans.count - 1, pos + delta))
            let span = tl.spans[nextPos]
            selectedFrameIndex = span.origIndex
            keyTimeSeconds = span.startSec
            playheadSeconds = span.startSec
            loadSpecificFrameImage(atIndex: span.origIndex, refreshFilterSwatches: false)
            return
        }

        let fps = max(1.0, sourceFPS)
        let maxIdx = max(0, totalFrameCount - 1)
        let nextIdx = max(0, min(maxIdx, currentFrameIndex + delta))
        let targetSec: Double
        if let item = frameItems.first(where: { $0.id == nextIdx }) {
            targetSec = item.timeSec
        } else {
            targetSec = min(durationSeconds, max(0.0, Double(nextIdx) / fps))
        }
        scrubKeyTime(to: targetSec)
    }

    func scrubKeyTime(to seconds: Double) {
        let clamped = max(0.0, min(max(durationSeconds - 0.01, 0.0), seconds))
        keyTimeSeconds = clamped
        playheadSeconds = clamped
        if isPlaying {
            stopPlayback()
        }

        if case .video = source {
            if let cachedCG = nearestCachedCGImage(for: clamped) {
                let ci = CIImage(cgImage: cachedCG)
                self.currentBaseCI = ci
                if self.showOriginal {
                    self.originalPreviewImage = NSImage(cgImage: cachedCG, size: NSSize(width: cachedCG.width, height: cachedCG.height))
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
            if scrubCache[mid].time < seconds {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        if lo > 0 && abs(scrubCache[lo - 1].time - seconds) < abs(scrubCache[lo].time - seconds) {
            return scrubCache[lo - 1].cgImage
        }
        return scrubCache[lo].cgImage
    }

    // MARK: - Live Playback

    func togglePlayback() {
        if isPlaying {
            stopPlayback()
        } else {
            startPlayback()
        }
    }

    private func buildLiveVideoComposition(asset: AVAsset, renderSize: CGSize) -> AVMutableVideoComposition {
        let stateBox = livePlaybackStateBox
        let targetFPS = Int32(max(12, min(120, Int(sourceFPS.rounded()))))
        let comp = AVMutableVideoComposition(asset: asset) { req in
            let liveState = stateBox.get()
            let filtered = FilterEngine.shared.apply(to: req.sourceImage, state: liveState)
            let fitted = FilterEngine.shared.scale(filtered, to: renderSize)
            req.finish(with: fitted, context: FilterEngine.shared.ciContext)
        }
        comp.renderSize = renderSize
        comp.frameDuration = CMTime(value: 1, timescale: targetFPS)
        return comp
    }

    private func startPlayback() {
        guard source != nil else { return }
        hoverTime = nil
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

            if let obs = playerEndObserver {
                NotificationCenter.default.removeObserver(obs)
            }
            playerEndObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.stopPlayback()
                }
            }
            player.play()

        case .frames:
            let tl = editState.sequenceTimeline(frameCount: frameURLs.count)
            guard tl.totalFrames > 1 else {
                isPlaying = false
                return
            }
            let fps = max(1.0, editState.sequenceFPS)
            let interval = 1.0 / fps
            let outTickBox = LockedBox(0)
            let lastLoadedIdxBox = LockedBox(-1)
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
                    let origIdx = self.editState.frameIndexForSequenceTime(t, frameCount: self.frameURLs.count)
                    let shouldLoad = lastLoadedIdxBox.withLock { prev -> Bool in
                        if prev != origIdx {
                            prev = origIdx
                            return true
                        }
                        return false
                    }
                    if shouldLoad {
                        self.loadSpecificFrameImage(atIndex: origIdx, refreshFilterSwatches: false)
                    }
                }
            }
        case .none:
            isPlaying = false
        }
    }

    func updateLivePlayerComposition() {
        livePlaybackStateBox.set(editState)
        guard let player = avPlayer else { return }
        player.isMuted = !editState.audio.includeAudio
        player.volume = Float(min(1.0, max(0.0, editState.audio.volume)))

        // Only rebuild composition when crop aspect/quarterTurns changes the output canvas dimensions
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
}
