import AppKit
@preconcurrency import AVFoundation
@preconcurrency import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import LivePhotoCore
import Photos
import UniformTypeIdentifiers

enum ExportError: LocalizedError {
    case invalidSource(String)
    case renderFailed(String)
    case writeFailed(String)
    case photosPermissionDenied

    var errorDescription: String? {
        switch self {
        case .invalidSource(let msg): return "Ungültige Quelle: \(msg)"
        case .renderFailed(let msg): return "Render-Fehler: \(msg)"
        case .writeFailed(let msg): return "Export-Fehler: \(msg)"
        case .photosPermissionDenied: return "Zugriff auf Apple Fotos verweigert. Bitte unter Systemeinstellungen > Datenschutz & Sicherheit > Fotos erlauben."
        }
    }
}

private final class SendableBox<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}

private final class VideoPumpState: @unchecked Sendable {
    var srcIdx = 0
    var skippedAccumSec = 0.0
    var lastWrittenPts = CMTime(value: -1, timescale: 600)
}

private final class FramePumpState: @unchecked Sendable {
    var frameIdx = 0
    var cachedKey: String?
    var cachedPixelBuffer: CVPixelBuffer?
}

final class LivePhotoExporter: @unchecked Sendable {
    static let shared = LivePhotoExporter()
    private let formatterLock = NSLock()
    private let exifDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f
    }()

    private func formatEXIFDate(_ date: Date) -> String {
        formatterLock.lock()
        defer { formatterLock.unlock() }
        return exifDateFormatter.string(from: date)
    }

    private func formatISODate(_ date: Date) -> String {
        date.ISO8601Format()
    }

    private init() {}

    /// Exports an official Apple `.pvt` Live Photo bundle at `destinationPVT`.
    func exportAsPVT(
        source: MediaSource,
        state: EditState,
        keyTimeSeconds: Double,
        destinationPVT: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("LivePhotoStudio_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let heicURL = tempDir.appendingPathComponent("IMG_LIVE.HEIC")
        let movURL = tempDir.appendingPathComponent("IMG_LIVE.MOV")
        try await generatePair(source: source, state: state, keyTimeSeconds: keyTimeSeconds, heicURL: heicURL, movURL: movURL, progress: progress)

        try Task.checkCancellation()
        if fm.fileExists(atPath: destinationPVT.path) {
            try fm.removeItem(at: destinationPVT)
        }
        try fm.createDirectory(at: destinationPVT, withIntermediateDirectories: true)

        try fm.copyItem(at: heicURL, to: destinationPVT.appendingPathComponent("IMG_LIVE.HEIC"))
        try fm.copyItem(at: movURL, to: destinationPVT.appendingPathComponent("IMG_LIVE.MOV"))

        let plistXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
        \t<key>PFVideoComplementMetadataVersionKey</key>
        \t<string>1</string>
        </dict>
        </plist>
        """
        try plistXML.write(to: destinationPVT.appendingPathComponent("metadata.plist"), atomically: true, encoding: .utf8)
        progress(1.0)
    }

    /// Exports a matching `<baseName>.HEIC` + `<baseName>.MOV` pair into `folderURL` atomically.
    func exportAsLoosePair(
        source: MediaSource,
        state: EditState,
        keyTimeSeconds: Double,
        folderURL: URL,
        baseName: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        let tempDir = fm.temporaryDirectory.appendingPathComponent("LivePhotoPair_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let tmpHeic = tempDir.appendingPathComponent("\(baseName).HEIC")
        let tmpMov = tempDir.appendingPathComponent("\(baseName).MOV")
        try await generatePair(source: source, state: state, keyTimeSeconds: keyTimeSeconds, heicURL: tmpHeic, movURL: tmpMov, progress: progress)

        try Task.checkCancellation()
        let heicURL = folderURL.appendingPathComponent("\(baseName).HEIC")
        let movURL = folderURL.appendingPathComponent("\(baseName).MOV")
        try replaceOrMove(from: tmpHeic, to: heicURL, fileManager: fm)
        try replaceOrMove(from: tmpMov, to: movURL, fileManager: fm)
        progress(1.0)
    }

    private func replaceOrMove(from src: URL, to dst: URL, fileManager: FileManager) throws {
        if fileManager.fileExists(atPath: dst.path) {
            _ = try fileManager.replaceItemAt(dst, withItemAt: src, backupItemName: nil, options: .usingNewMetadataOnly)
        } else {
            try fileManager.moveItem(at: src, to: dst)
        }
    }

    /// Exports to a temporary pair and imports directly into Apple Photos via PHAssetCreationRequest.
    func importToApplePhotos(
        source: MediaSource,
        state: EditState,
        keyTimeSeconds: Double,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> String {
        let authStatus: PHAuthorizationStatus = await withCheckedContinuation { cont in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                cont.resume(returning: status)
            }
        }
        guard authStatus == .authorized || authStatus == .limited else {
            throw ExportError.photosPermissionDenied
        }

        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("LivePhotoImport_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let heicURL = tempDir.appendingPathComponent("IMG_LIVE.HEIC")
        let movURL = tempDir.appendingPathComponent("IMG_LIVE.MOV")
        try await generatePair(source: source, state: state, keyTimeSeconds: keyTimeSeconds, heicURL: heicURL, movURL: movURL) { p in
            progress(p * 0.9)
        }
        try Task.checkCancellation()

        let localIdBox = LockedBox<String?>(nil)
        let assetId: String = try await withCheckedThrowingContinuation { cont in
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                req.creationDate = Date()
                let pOpts = PHAssetResourceCreationOptions()
                pOpts.originalFilename = "IMG_LIVE.HEIC"
                req.addResource(with: .photo, fileURL: heicURL, options: pOpts)

                let vOpts = PHAssetResourceCreationOptions()
                vOpts.originalFilename = "IMG_LIVE.MOV"
                req.addResource(with: .pairedVideo, fileURL: movURL, options: vOpts)
                localIdBox.set(req.placeholderForCreatedAsset?.localIdentifier)
            }) { success, error in
                if success {
                    cont.resume(returning: localIdBox.get() ?? "OK")
                } else {
                    cont.resume(throwing: error ?? ExportError.writeFailed("PhotoKit Import fehlgeschlagen"))
                }
            }
        }
        progress(1.0)
        return assetId
    }

    // MARK: - Core Pair Generation

    private func generatePair(
        source: MediaSource,
        state: EditState,
        keyTimeSeconds: Double,
        heicURL: URL,
        movURL: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let assetIdentifier = UUID().uuidString.uppercased()
        let now = Date()

        switch source {
        case .video(let videoURL):
            try await exportVideoSource(
                videoURL: videoURL,
                state: state,
                keyTimeSeconds: keyTimeSeconds,
                assetIdentifier: assetIdentifier,
                creationDate: now,
                heicURL: heicURL,
                movURL: movURL,
                progress: progress
            )
        case .frames(let frameURLs):
            try await exportFramesSource(
                frameURLs: frameURLs,
                state: state,
                keyTimeSeconds: keyTimeSeconds,
                assetIdentifier: assetIdentifier,
                creationDate: now,
                heicURL: heicURL,
                movURL: movURL,
                progress: progress
            )
        }
    }

    // MARK: - Video Source Export (supports per-frame overrides, deleted frames, geometry & audio fade/cut)

    private func exportVideoSource(
        videoURL: URL,
        state: EditState,
        keyTimeSeconds: Double,
        assetIdentifier: String,
        creationDate: Date,
        heicURL: URL,
        movURL: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let cancelFlag = LockedBox(false)
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let asset = AVURLAsset(url: videoURL)
            let vTracks = try await asset.loadTracks(withMediaType: .video)
            guard let vTrack = vTracks.first else {
                throw ExportError.invalidSource("Keine Videospur gefunden.")
            }
            let aTracks = try await asset.loadTracks(withMediaType: .audio)
            let aTrack = state.audio.includeAudio ? aTracks.first : nil

            let naturalSize = try await vTrack.load(.naturalSize)
            let prefTransform = try await vTrack.load(.preferredTransform)
            let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(prefTransform)
            let orientedSize = CGSize(width: abs(transformedRect.width), height: abs(transformedRect.height))
            let targetSize = FilterEngine.shared.outputSize(for: orientedSize, crop: state.crop, resolution: state.resolution)

            let duration = try await asset.load(.duration)
            let durSec = max(CMTimeGetSeconds(duration), 0.1)
            let nominalFPS = try await vTrack.load(.nominalFrameRate)
            let targetFPS = max(12.0, min(120.0, Double(nominalFPS > 1 ? nominalFPS : 30)))
            let fallbackStep = 1.0 / targetFPS

            // Pre-scan real frame timestamps (header-only, no pixel decode) for VFR & audio-sync accuracy
            let scannedFrames = await scanVideoFrameTimeline(asset: asset, track: vTrack, fallbackStep: fallbackStep)
            try Task.checkCancellation()
            let actualFrameCount = max(1, scannedFrames.isEmpty ? Int((durSec * targetFPS).rounded()) : scannedFrames.count)

            let desiredRawIdx: Int
            if !scannedFrames.isEmpty {
                var best = 0
                var bestDist = Double.greatestFiniteMagnitude
                for (idx, f) in scannedFrames.enumerated() {
                    let d = abs(f.ptsSec - keyTimeSeconds)
                    if d < bestDist {
                        bestDist = d
                        best = idx
                    }
                }
                desiredRawIdx = best
            } else {
                desiredRawIdx = max(0, min(actualFrameCount - 1, Int((keyTimeSeconds * targetFPS).rounded())))
            }
            let keyRawIdx = nearestKeptIndex(around: desiredRawIdx, totalCount: actualFrameCount, overrides: state.frameOverrides)

            var deletedRanges: [CMTimeRange] = []
            var totalDeleted = 0
            var totalDeletedSec = 0.0
            var compactedStillSec = 0.0
            var sourceStillSec = min(max(0.0, Double(keyRawIdx) * fallbackStep), max(0.0, durSec - 0.02))

            if !scannedFrames.isEmpty {
                sourceStillSec = min(max(0.0, scannedFrames[keyRawIdx].ptsSec), max(0.0, durSec - 0.01))
                var accumKept = 0.0
                for idx in 0..<scannedFrames.count {
                    let f = scannedFrames[idx]
                    let isDel = (state.frameOverrides[idx]?.isDeleted == true) && idx < max(1, scannedFrames.count - 1)
                    if isDel {
                        totalDeleted += 1
                        totalDeletedSec += f.durSec
                        let r = CMTimeRange(
                            start: CMTime(seconds: f.ptsSec, preferredTimescale: 600),
                            duration: CMTime(seconds: f.durSec, preferredTimescale: 600)
                        )
                        if let last = deletedRanges.last, abs(CMTimeGetSeconds(last.end) - f.ptsSec) < 0.004 {
                            deletedRanges[deletedRanges.count - 1] = CMTimeRange(start: last.start, end: r.end)
                        } else {
                            deletedRanges.append(r)
                        }
                    } else {
                        if idx == keyRawIdx {
                            compactedStillSec = accumKept
                        }
                        accumKept += f.durSec
                    }
                }
            } else {
                let deletedBeforeKey = (0..<keyRawIdx).reduce(0) { $0 + ((state.frameOverrides[$1]?.isDeleted == true) ? 1 : 0) }
                let keptKeyIdx = max(0, keyRawIdx - deletedBeforeKey)
                totalDeleted = state.frameOverrides.values.filter { $0.isDeleted }.count
                totalDeletedSec = Double(totalDeleted) / targetFPS
                compactedStillSec = Double(keptKeyIdx) / targetFPS
            }

            let compactedDurSec = max(0.2, durSec - totalDeletedSec)
            compactedStillSec = min(max(0.0, compactedStillSec), max(0.0, compactedDurSec - 0.02))
            let stillTime = CMTime(seconds: compactedStillSec, preferredTimescale: 600)

            // 1. Render keyframe HEIC using effective per-frame state
            let keyEffectiveState = state.effectiveState(forFrame: keyRawIdx)
            let rawGen = AVAssetImageGenerator(asset: asset)
            rawGen.appliesPreferredTrackTransform = true
            rawGen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 600)
            rawGen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 600)
            let (rawKeyCG, _) = try await rawGen.image(at: CMTime(seconds: sourceStillSec, preferredTimescale: 600))
            let keyFiltered = FilterEngine.shared.scale(
                FilterEngine.shared.apply(to: CIImage(cgImage: rawKeyCG), state: keyEffectiveState),
                to: targetSize
            )
            guard let keyCG = FilterEngine.shared.renderCGImage(keyFiltered) else {
                throw ExportError.renderFailed("Schlüsselfoto-Render fehlgeschlagen.")
            }
            try writeHEIC(cgImage: keyCG, assetIdentifier: assetIdentifier, creationDate: creationDate, to: heicURL)
            progress(0.15)
            try Task.checkCancellation()

            // 2. Setup native AVAssetReaderTrackOutput (orients track directly in FilterEngine, avoiding extra compositor pass)
            let videoReader = try AVAssetReader(asset: asset)
            let vReaderOut = AVAssetReaderTrackOutput(
                track: vTrack,
                outputSettings: [
                    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
                ]
            )
            vReaderOut.alwaysCopiesSampleData = false
            guard videoReader.canAdd(vReaderOut) else {
                throw ExportError.writeFailed("VideoReaderOutput konnte nicht hinzugefügt werden.")
            }
            videoReader.add(vReaderOut)

            // 3. Setup audio reader (re-encoded with Fade/Cut/Volume against compacted duration, or direct passthrough)
            var audioReader: AVAssetReader?
            var audioOutput: AVAssetReaderOutput?
            var audioFormatDesc: CMFormatDescription?
            let usesAudioMix = aTrack != nil && (state.audio.needsAudioMix(duration: durSec) || !deletedRanges.isEmpty)

            if let at = aTrack {
                if usesAudioMix {
                    let comp = AVMutableComposition()
                    if let compTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                        let fullRange = CMTimeRange(start: .zero, duration: duration)
                        try compTrack.insertTimeRange(fullRange, of: at, at: .zero)
                        for range in deletedRanges.reversed() {
                            let clampedStart = max(.zero, range.start)
                            let clampedEnd = min(duration, range.end)
                            if CMTimeCompare(clampedEnd, clampedStart) > 0 {
                                compTrack.removeTimeRange(CMTimeRange(start: clampedStart, end: clampedEnd))
                            }
                        }

                        // Compute fade/cut times against compacted duration after frame deletions
                        let audioDurSec = max(0.05, min(compactedDurSec, CMTimeGetSeconds(comp.duration)))
                        let cutStart = max(0.0, min(audioDurSec - 0.05, state.audio.cutStartSec))
                        let rawCutEnd = state.audio.cutEndSec > cutStart + 0.02 ? min(audioDurSec, state.audio.cutEndSec) : audioDurSec
                        let activeLen = max(0.05, rawCutEnd - cutStart)
                        let fadeIn = min(state.audio.fadeInSec, activeLen * 0.48)
                        let fadeOut = min(state.audio.fadeOutSec, activeLen * 0.48)
                        let vol = Float(max(0.0, min(2.0, state.audio.volume)))

                        let params = AVMutableAudioMixInputParameters(track: compTrack)
                        if cutStart > 0.01 {
                            params.setVolume(0.0, at: .zero)
                        }
                        let tStart = CMTime(seconds: cutStart, preferredTimescale: 600)
                        let tEnd = CMTime(seconds: rawCutEnd, preferredTimescale: 600)

                        if fadeIn > 0.01 {
                            let steps = 16
                            for i in 0..<steps {
                                let f0 = Double(i) / Double(steps)
                                let f1 = Double(i + 1) / Double(steps)
                                let v0 = vol * Float(state.audio.fadeInCurve.gain(at: f0))
                                let v1 = vol * Float(state.audio.fadeInCurve.gain(at: f1))
                                let rStart = CMTime(seconds: cutStart + f0 * fadeIn, preferredTimescale: 600)
                                let rEnd = CMTime(seconds: cutStart + f1 * fadeIn, preferredTimescale: 600)
                                params.setVolumeRamp(fromStartVolume: v0, toEndVolume: v1, timeRange: CMTimeRange(start: rStart, end: rEnd))
                            }
                        } else {
                            params.setVolume(vol, at: tStart)
                        }

                        if fadeOut > 0.01 {
                            let steps = 16
                            let fadeStart = rawCutEnd - fadeOut
                            for i in 0..<steps {
                                let f0 = Double(i) / Double(steps)
                                let f1 = Double(i + 1) / Double(steps)
                                let v0 = vol * Float(state.audio.fadeOutCurve.gain(at: 1.0 - f0))
                                let v1 = vol * Float(state.audio.fadeOutCurve.gain(at: 1.0 - f1))
                                let rStart = CMTime(seconds: fadeStart + f0 * fadeOut, preferredTimescale: 600)
                                let rEnd = CMTime(seconds: fadeStart + f1 * fadeOut, preferredTimescale: 600)
                                params.setVolumeRamp(fromStartVolume: v0, toEndVolume: v1, timeRange: CMTimeRange(start: rStart, end: rEnd))
                            }
                        }

                        if rawCutEnd < audioDurSec - 0.01 {
                            params.setVolume(0.0, at: tEnd)
                        }

                        let mix = AVMutableAudioMix()
                        mix.inputParameters = [params]

                        let pcmSettings: [String: Any] = [
                            AVFormatIDKey: kAudioFormatLinearPCM,
                            AVSampleRateKey: 44100,
                            AVNumberOfChannelsKey: 2,
                            AVLinearPCMBitDepthKey: 16,
                            AVLinearPCMIsBigEndianKey: false,
                            AVLinearPCMIsFloatKey: false,
                            AVLinearPCMIsNonInterleaved: false
                        ]
                        let aReader = try AVAssetReader(asset: comp)
                        let mixOut = AVAssetReaderAudioMixOutput(audioTracks: [compTrack], audioSettings: pcmSettings)
                        mixOut.audioMix = mix
                        mixOut.alwaysCopiesSampleData = false
                        if aReader.canAdd(mixOut) {
                            aReader.add(mixOut)
                            audioReader = aReader
                            audioOutput = mixOut
                        }
                    }
                } else {
                    let fds = try await at.load(.formatDescriptions)
                    audioFormatDesc = fds.first
                    let aReader = try AVAssetReader(asset: asset)
                    let trackOut = AVAssetReaderTrackOutput(track: at, outputSettings: nil)
                    trackOut.alwaysCopiesSampleData = false
                    if aReader.canAdd(trackOut) {
                        aReader.add(trackOut)
                        audioReader = aReader
                        audioOutput = trackOut
                    }
                }
            }

            // 4. Write MOV with AVAssetWriter
            let writer = try AVAssetWriter(outputURL: movURL, fileType: .mov)
            writer.metadata = makeMovieMetadata(assetIdentifier: assetIdentifier, creationDate: creationDate)

            let vWriterIn = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: makeVideoSettings(size: targetSize, fps: targetFPS, bitrateMbps: state.bitrateMbps)
            )
            vWriterIn.expectsMediaDataInRealTime = false
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: vWriterIn,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                    kCVPixelBufferWidthKey as String: Int(targetSize.width),
                    kCVPixelBufferHeightKey as String: Int(targetSize.height)
                ]
            )
            guard writer.canAdd(vWriterIn) else {
                throw ExportError.writeFailed("VideoWriterInput konnte nicht hinzugefügt werden.")
            }
            writer.add(vWriterIn)

            var aWriterIn: AVAssetWriterInput?
            if audioOutput != nil {
                if usesAudioMix {
                    let aacSettings: [String: Any] = [
                        AVFormatIDKey: kAudioFormatMPEG4AAC,
                        AVSampleRateKey: 44100,
                        AVNumberOfChannelsKey: 2,
                        AVEncoderBitRateKey: 128_000
                    ]
                    let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: aacSettings)
                    aIn.expectsMediaDataInRealTime = false
                    if writer.canAdd(aIn) {
                        writer.add(aIn)
                        aWriterIn = aIn
                    }
                } else if let aFmt = audioFormatDesc {
                    let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: aFmt)
                    aIn.expectsMediaDataInRealTime = false
                    if writer.canAdd(aIn) {
                        writer.add(aIn)
                        aWriterIn = aIn
                    }
                }
            }

            let metaInput = try makeStillImageTimeMetadataInput()
            let metaAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metaInput)
            guard writer.canAdd(metaInput) else {
                throw ExportError.writeFailed("MetadataWriterInput konnte nicht hinzugefügt werden.")
            }
            writer.add(metaInput)
            metaInput.addTrackAssociation(withTrackOf: vWriterIn, type: AVAssetTrack.AssociationType.metadataReferent.rawValue)

            guard videoReader.startReading() else {
                throw ExportError.writeFailed(videoReader.error?.localizedDescription ?? "VideoReader start failed.")
            }
            if let ar = audioReader, !ar.startReading() {
                throw ExportError.writeFailed(ar.error?.localizedDescription ?? "AudioReader start failed.")
            }
            guard writer.startWriting() else {
                throw ExportError.writeFailed(writer.error?.localizedDescription ?? "AVAssetWriter start failed.")
            }
            writer.startSession(atSourceTime: .zero)

            let metaGroups = makeStillImageTimeGroups(stillTime: stillTime, duration: CMTime(value: 1, timescale: 60))

            let writerBox = SendableBox(writer)
            let vReaderBox = SendableBox(videoReader)
            let vOutBox = SendableBox(vReaderOut)
            let vInBox = SendableBox(vWriterIn)
            let adaptorBox = SendableBox(adaptor)
            let mInBox = SendableBox(metaInput)
            let mAdaptorBox = SendableBox(metaAdaptor)
            let aReaderBox = SendableBox(audioReader)
            let aOutBox = SendableBox(audioOutput)
            let aInBox = SendableBox(aWriterIn)

            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                let group = DispatchGroup()
                let writeErrBox = LockedBox<Error?>(nil)
                let metaIdxBox = SendableBox(0)
                let vPump = VideoPumpState()

                @Sendable func setError(_ e: Error) {
                    writeErrBox.withLock {
                        if $0 == nil { $0 = e }
                    }
                }

                let mQueue = DispatchQueue(label: "livephotostudio.vid.meta")
                group.enter()
                mInBox.value.requestMediaDataWhenReady(on: mQueue) {
                    while mInBox.value.isReadyForMoreMediaData && metaIdxBox.value < metaGroups.count {
                        if cancelFlag.get() {
                            setError(CancellationError())
                            mInBox.value.markAsFinished()
                            group.leave()
                            return
                        }
                        if !mAdaptorBox.value.append(metaGroups[metaIdxBox.value]) {
                            setError(writerBox.value.error ?? ExportError.writeFailed("Metadaten-Append fehlgeschlagen."))
                            mInBox.value.markAsFinished()
                            group.leave()
                            return
                        }
                        metaIdxBox.value += 1
                    }
                    if metaIdxBox.value >= metaGroups.count {
                        mInBox.value.markAsFinished()
                        group.leave()
                    }
                }

                let vQueue = DispatchQueue(label: "livephotostudio.vid.video")
                group.enter()
                vInBox.value.requestMediaDataWhenReady(on: vQueue) {
                    while vInBox.value.isReadyForMoreMediaData {
                        if cancelFlag.get() {
                            setError(CancellationError())
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }
                        guard let sample = vOutBox.value.copyNextSampleBuffer() else {
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }

                        let rawPts = CMSampleBufferGetPresentationTimeStamp(sample)
                        let rawSec = CMTimeGetSeconds(rawPts)
                        var rawDurSec = CMTimeGetSeconds(CMSampleBufferGetDuration(sample))
                        if !rawDurSec.isFinite || rawDurSec <= 0 {
                            rawDurSec = fallbackStep
                        }
                        let idx = vPump.srcIdx
                        vPump.srcIdx += 1

                        let isDel = state.frameOverrides[idx]?.isDeleted ?? false
                        if isDel && idx < max(1, actualFrameCount - 1) {
                            vPump.skippedAccumSec += rawDurSec
                            continue
                        }

                        guard let srcPB = CMSampleBufferGetImageBuffer(sample),
                              let pool = adaptorBox.value.pixelBufferPool else {
                            setError(ExportError.renderFailed("PixelBuffer Pool nicht verfügbar."))
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }

                        let effState = state.effectiveState(forFrame: idx)
                        let oriented = FilterEngine.shared.orientVideoImage(CIImage(cvPixelBuffer: srcPB), preferredTransform: prefTransform)
                        let filtered = FilterEngine.shared.apply(to: oriented, state: effState)
                        let scaled = FilterEngine.shared.scale(filtered, to: targetSize)

                        guard let outPB = self.renderToPixelBuffer(scaled, pool: pool, size: targetSize) else {
                            setError(ExportError.renderFailed("Frame \(idx) konnte nicht gerendert werden."))
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }

                        var outPtsSec = max(0.0, rawSec - vPump.skippedAccumSec)
                        var outPts = CMTime(seconds: outPtsSec, preferredTimescale: 600)
                        if CMTimeCompare(outPts, vPump.lastWrittenPts) <= 0 {
                            outPts = CMTimeAdd(vPump.lastWrittenPts, CMTime(value: 1, timescale: 600))
                            outPtsSec = CMTimeGetSeconds(outPts)
                        }
                        vPump.lastWrittenPts = outPts

                        if !adaptorBox.value.append(outPB, withPresentationTime: outPts) {
                            setError(writerBox.value.error ?? ExportError.writeFailed("Video-Append fehlgeschlagen."))
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }

                        if compactedDurSec > 0 {
                            progress(0.15 + 0.80 * min(1.0, max(0.0, outPtsSec / compactedDurSec)))
                        }
                    }
                }

                let hasDeletedFrames = totalDeleted > 0
                if aOutBox.value != nil && aInBox.value != nil {
                    let aQueue = DispatchQueue(label: "livephotostudio.vid.audio")
                    group.enter()
                    aInBox.value?.requestMediaDataWhenReady(on: aQueue) {
                        while let aIn = aInBox.value, let aOut = aOutBox.value, aIn.isReadyForMoreMediaData {
                            if cancelFlag.get() {
                                setError(CancellationError())
                                aIn.markAsFinished()
                                group.leave()
                                return
                            }
                            guard let sample = aOut.copyNextSampleBuffer() else {
                                aIn.markAsFinished()
                                group.leave()
                                return
                            }
                            let aPtsSec = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
                            if hasDeletedFrames && aPtsSec > compactedDurSec + 0.05 {
                                aIn.markAsFinished()
                                group.leave()
                                return
                            }
                            if !aIn.append(sample) {
                                setError(writerBox.value.error ?? ExportError.writeFailed("Audio-Append fehlgeschlagen."))
                                aIn.markAsFinished()
                                group.leave()
                                return
                            }
                        }
                    }
                }

                group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                    if cancelFlag.get() {
                        vReaderBox.value.cancelReading()
                        aReaderBox.value?.cancelReading()
                        writerBox.value.cancelWriting()
                        cont.resume(throwing: CancellationError())
                        return
                    }
                    if vReaderBox.value.status == .failed {
                        setError(vReaderBox.value.error ?? ExportError.writeFailed("VideoReader fehlgeschlagen."))
                    }
                    if let ar = aReaderBox.value, ar.status == .failed {
                        setError(ar.error ?? ExportError.writeFailed("AudioReader fehlgeschlagen."))
                    }
                    if let err = writeErrBox.get() {
                        writerBox.value.cancelWriting()
                        cont.resume(throwing: err)
                        return
                    }
                    writerBox.value.finishWriting {
                        if writerBox.value.status == .completed {
                            cont.resume(returning: ())
                        } else {
                            cont.resume(throwing: writerBox.value.error ?? ExportError.writeFailed("AVAssetWriter nicht abgeschlossen."))
                        }
                    }
                }
            }
        } onCancel: {
            cancelFlag.set(true)
        }
    }

    // MARK: - Frame Sequence Source Export (supports per-frame overrides, holdFrames & deleted frames)

    private func exportFramesSource(
        frameURLs: [URL],
        state: EditState,
        keyTimeSeconds: Double,
        assetIdentifier: String,
        creationDate: Date,
        heicURL: URL,
        movURL: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard !frameURLs.isEmpty else {
            throw ExportError.invalidSource("Keine Bilder ausgewählt.")
        }

        let cancelFlag = LockedBox(false)
        try await withTaskCancellationHandler {
            try Task.checkCancellation()

            var keptFrames: [(origIndex: Int, url: URL)] = []
            for (i, u) in frameURLs.enumerated() {
                if state.frameOverrides[i]?.isDeleted == true { continue }
                keptFrames.append((origIndex: i, url: u))
            }
            if keptFrames.isEmpty {
                keptFrames = [(origIndex: 0, url: frameURLs[0])]
            }

            guard let firstCI = loadOrientedCIImage(from: keptFrames[0].url) else {
                throw ExportError.invalidSource("Startbild konnte nicht gelesen werden.")
            }
            let targetSize = FilterEngine.shared.outputSize(for: firstCI.extent.size, crop: state.crop, resolution: state.resolution)
            let effectiveFPS = max(1.0, min(60.0, state.sequenceFPS))

            let effectiveFrames: [(origIndex: Int, url: URL)] = keptFrames.flatMap { item in
                repeatElement(item, count: state.holdFrames(forFrame: item.origIndex))
            }

            let totalFrames = effectiveFrames.count
            let frameDur = CMTime(value: 1, timescale: CMTimeScale(effectiveFPS.rounded()))
            let keyIdx = max(0, min(totalFrames - 1, Int(floor(max(0.0, keyTimeSeconds) * effectiveFPS))))
            let stillTime = CMTimeMultiply(frameDur, multiplier: Int32(keyIdx))

            // Render keyframe HEIC using effective per-frame state
            let keyItem = effectiveFrames[keyIdx]
            guard let keyCI = loadOrientedCIImage(from: keyItem.url) else {
                throw ExportError.renderFailed("Schlüsselfoto konnte nicht geladen werden.")
            }
            let keyEffective = state.effectiveState(forFrame: keyItem.origIndex)
            let keyFiltered = FilterEngine.shared.scale(FilterEngine.shared.apply(to: keyCI, state: keyEffective), to: targetSize)
            guard let keyCG = FilterEngine.shared.renderCGImage(keyFiltered) else {
                throw ExportError.renderFailed("Schlüsselfoto-Render fehlgeschlagen.")
            }
            try writeHEIC(cgImage: keyCG, assetIdentifier: assetIdentifier, creationDate: creationDate, to: heicURL)
            progress(0.15)
            try Task.checkCancellation()

            let writer = try AVAssetWriter(outputURL: movURL, fileType: .mov)
            writer.metadata = makeMovieMetadata(assetIdentifier: assetIdentifier, creationDate: creationDate)

            let vWriterIn = AVAssetWriterInput(mediaType: .video, outputSettings: makeVideoSettings(size: targetSize, fps: effectiveFPS, bitrateMbps: state.bitrateMbps))
            vWriterIn.expectsMediaDataInRealTime = false
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: vWriterIn,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                    kCVPixelBufferWidthKey as String: Int(targetSize.width),
                    kCVPixelBufferHeightKey as String: Int(targetSize.height)
                ]
            )
            guard writer.canAdd(vWriterIn) else {
                throw ExportError.writeFailed("Video-Input konnte nicht hinzugefügt werden.")
            }
            writer.add(vWriterIn)

            let metaInput = try makeStillImageTimeMetadataInput()
            let metaAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metaInput)
            guard writer.canAdd(metaInput) else {
                throw ExportError.writeFailed("Metadaten-Input konnte nicht hinzugefügt werden.")
            }
            writer.add(metaInput)
            metaInput.addTrackAssociation(withTrackOf: vWriterIn, type: AVAssetTrack.AssociationType.metadataReferent.rawValue)

            guard writer.startWriting() else {
                throw ExportError.writeFailed(writer.error?.localizedDescription ?? "Writer konnte nicht gestartet werden.")
            }
            writer.startSession(atSourceTime: .zero)

            let metaGroups = makeStillImageTimeGroups(stillTime: stillTime, duration: frameDur)
            let writerBox = SendableBox(writer)
            let vInBox = SendableBox(vWriterIn)
            let adaptorBox = SendableBox(adaptor)
            let mInBox = SendableBox(metaInput)
            let mAdaptorBox = SendableBox(metaAdaptor)

            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                let group = DispatchGroup()
                let writeErrBox = LockedBox<Error?>(nil)
                let metaIdxBox = SendableBox(0)
                let fPump = FramePumpState()

                @Sendable func setError(_ err: Error) {
                    writeErrBox.withLock {
                        if $0 == nil { $0 = err }
                    }
                }

                let mQueue = DispatchQueue(label: "livephotostudio.frames.meta")
                group.enter()
                mInBox.value.requestMediaDataWhenReady(on: mQueue) {
                    while mInBox.value.isReadyForMoreMediaData && metaIdxBox.value < metaGroups.count {
                        if cancelFlag.get() {
                            setError(CancellationError())
                            mInBox.value.markAsFinished()
                            group.leave()
                            return
                        }
                        if !mAdaptorBox.value.append(metaGroups[metaIdxBox.value]) {
                            setError(writerBox.value.error ?? ExportError.writeFailed("Metadaten-Append fehlgeschlagen."))
                            mInBox.value.markAsFinished()
                            group.leave()
                            return
                        }
                        metaIdxBox.value += 1
                    }
                    if metaIdxBox.value >= metaGroups.count {
                        mInBox.value.markAsFinished()
                        group.leave()
                    }
                }

                let vQueue = DispatchQueue(label: "livephotostudio.frames.video")
                group.enter()
                vInBox.value.requestMediaDataWhenReady(on: vQueue) {
                    while vInBox.value.isReadyForMoreMediaData && fPump.frameIdx < totalFrames {
                        if cancelFlag.get() {
                            setError(CancellationError())
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }
                        let idx = fPump.frameIdx
                        let item = effectiveFrames[idx]
                        let cacheKey = "\(item.url.path)#\(item.origIndex)"
                        let pb: CVPixelBuffer?
                        if cacheKey == fPump.cachedKey, let existing = fPump.cachedPixelBuffer {
                            pb = existing
                        } else if let pool = adaptorBox.value.pixelBufferPool,
                                  let ci = self.loadOrientedCIImage(from: item.url) {
                            let eff = state.effectiveState(forFrame: item.origIndex)
                            let filtered = FilterEngine.shared.scale(FilterEngine.shared.apply(to: ci, state: eff), to: targetSize)
                            pb = self.renderToPixelBuffer(filtered, pool: pool, size: targetSize)
                            fPump.cachedKey = cacheKey
                            fPump.cachedPixelBuffer = pb
                        } else {
                            pb = nil
                        }

                        guard let validPB = pb else {
                            setError(ExportError.renderFailed("Frame \(idx) konnte nicht gerendert werden."))
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }

                        let pts = CMTimeMultiply(frameDur, multiplier: Int32(idx))
                        if !adaptorBox.value.append(validPB, withPresentationTime: pts) {
                            setError(writerBox.value.error ?? ExportError.writeFailed("Frame \(idx) konnte nicht geschrieben werden."))
                            vInBox.value.markAsFinished()
                            group.leave()
                            return
                        }
                        fPump.frameIdx += 1
                        progress(0.15 + 0.80 * (Double(fPump.frameIdx) / Double(totalFrames)))
                    }
                    if fPump.frameIdx >= totalFrames {
                        vInBox.value.markAsFinished()
                        group.leave()
                    }
                }

                group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                    if cancelFlag.get() {
                        writerBox.value.cancelWriting()
                        cont.resume(throwing: CancellationError())
                        return
                    }
                    if let err = writeErrBox.get() {
                        writerBox.value.cancelWriting()
                        cont.resume(throwing: err)
                        return
                    }
                    writerBox.value.finishWriting {
                        if writerBox.value.status == .completed {
                            cont.resume(returning: ())
                        } else {
                            cont.resume(throwing: writerBox.value.error ?? ExportError.writeFailed("MOV-Abschluss fehlgeschlagen."))
                        }
                    }
                }
            }
        } onCancel: {
            cancelFlag.set(true)
        }
    }

    // MARK: - Helpers

    private func nearestKeptIndex(around target: Int, totalCount: Int, overrides: [Int: FrameOverride]) -> Int {
        if overrides[target]?.isDeleted != true { return target }
        for offset in 1..<totalCount {
            if target + offset < totalCount && overrides[target + offset]?.isDeleted != true {
                return target + offset
            }
            if target - offset >= 0 && overrides[target - offset]?.isDeleted != true {
                return target - offset
            }
        }
        return 0
    }

    private func scanVideoFrameTimeline(asset: AVURLAsset, track: AVAssetTrack, fallbackStep: Double) async -> [(ptsSec: Double, durSec: Double)] {
        await Task.detached(priority: .userInitiated) {
            guard let reader = try? AVAssetReader(asset: asset) else { return [] }
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            out.alwaysCopiesSampleData = false
            guard reader.canAdd(out) else { return [] }
            reader.add(out)
            guard reader.startReading() else { return [] }
            var entries: [(ptsSec: Double, durSec: Double)] = []
            while let sample = out.copyNextSampleBuffer() {
                let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
                var dur = CMTimeGetSeconds(CMSampleBufferGetDuration(sample))
                if !dur.isFinite || dur <= 0 { dur = fallbackStep }
                entries.append((pts.isFinite ? pts : Double(entries.count) * fallbackStep, dur))
            }
            return entries.sorted { $0.ptsSec < $1.ptsSec }
        }.value
    }

    private func writeHEIC(cgImage: CGImage, assetIdentifier: String, creationDate: Date, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil) else {
            throw ExportError.writeFailed("HEIC-Ziel konnte nicht erstellt werden.")
        }
        let dateStr = formatEXIFDate(creationDate)

        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.95,
            kCGImagePropertyOrientation: 1,
            kCGImagePropertyMakerAppleDictionary: ["17": assetIdentifier],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: dateStr,
                kCGImagePropertyExifDateTimeDigitized: dateStr,
                kCGImagePropertyExifPixelXDimension: cgImage.width,
                kCGImagePropertyExifPixelYDimension: cgImage.height
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFDateTime: dateStr
            ]
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ExportError.writeFailed("HEIC konnte nicht finalisiert werden.")
        }
    }

    private func makeVideoSettings(size: CGSize, fps: Double, bitrateMbps: Double) -> [String: Any] {
        [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(max(0.5, bitrateMbps) * 1_000_000),
                AVVideoExpectedSourceFrameRateKey: Int(fps.rounded())
            ],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ]
        ]
    }

    private func makeMovieMetadata(assetIdentifier: String, creationDate: Date) -> [AVMetadataItem] {
        let cid = AVMutableMetadataItem()
        cid.key = AVMetadataKey.quickTimeMetadataKeyContentIdentifier as NSString
        cid.keySpace = .quickTimeMetadata
        cid.value = assetIdentifier as NSString
        cid.dataType = kCMMetadataBaseDataType_UTF8 as String

        let cdate = AVMutableMetadataItem()
        cdate.key = AVMetadataKey.quickTimeMetadataKeyCreationDate as NSString
        cdate.keySpace = .quickTimeMetadata
        cdate.value = formatISODate(creationDate) as NSString
        cdate.dataType = kCMMetadataBaseDataType_UTF8 as String

        let autoLive = AVMutableMetadataItem()
        autoLive.key = "com.apple.quicktime.live-photo.auto" as NSString
        autoLive.keySpace = .quickTimeMetadata
        autoLive.value = NSNumber(value: Int8(1))
        autoLive.dataType = kCMMetadataBaseDataType_SInt8 as String

        return [cid, cdate, autoLive]
    }

    private func makeStillImageTimeMetadataInput() throws -> AVAssetWriterInput {
        let spec: [String: Any] = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/com.apple.quicktime.still-image-time",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_SInt8 as String
        ]
        var desc: CMFormatDescription?
        let status = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault,
            metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [spec] as CFArray,
            formatDescriptionOut: &desc
        )
        guard status == noErr, let validDesc = desc else {
            throw ExportError.writeFailed("CMMetadataFormatDescription fehlgeschlagen (\(status)).")
        }
        let input = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: validDesc)
        input.expectsMediaDataInRealTime = false
        return input
    }

    private func makeStillImageTimeGroups(stillTime: CMTime, duration: CMTime) -> [AVTimedMetadataGroup] {
        let stillItem = AVMutableMetadataItem()
        stillItem.key = "com.apple.quicktime.still-image-time" as NSString
        stillItem.keySpace = .quickTimeMetadata
        stillItem.dataType = kCMMetadataBaseDataType_SInt8 as String
        stillItem.value = NSNumber(value: Int8(0))

        let stillGroup = AVTimedMetadataGroup(items: [stillItem], timeRange: CMTimeRange(start: stillTime, duration: duration))
        if CMTimeCompare(stillTime, .zero) > 0 {
            let preGroup = AVTimedMetadataGroup(items: [], timeRange: CMTimeRange(start: .zero, duration: stillTime))
            return [preGroup, stillGroup]
        }
        return [stillGroup]
    }

    private func loadOrientedCIImage(from url: URL) -> CIImage? {
        guard let ci = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
            return nil
        }
        return ci.transformed(by: CGAffineTransform(translationX: -ci.extent.origin.x, y: -ci.extent.origin.y))
    }

    private func renderToPixelBuffer(_ image: CIImage, pool: CVPixelBufferPool, size: CGSize) -> CVPixelBuffer? {
        var pbOut: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOut) == kCVReturnSuccess,
              let pb = pbOut else {
            return nil
        }
        FilterEngine.shared.ciContext.render(
            image,
            to: pb,
            bounds: CGRect(origin: .zero, size: size),
            colorSpace: FilterEngine.shared.srgbColorSpace
        )
        return pb
    }
}
