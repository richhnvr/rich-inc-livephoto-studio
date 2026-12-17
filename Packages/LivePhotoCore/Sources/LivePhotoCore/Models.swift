import CoreGraphics
import Foundation

public enum AppAppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system = "System"
    case dark = "Dunkel"
    case light = "Hell"

    public var id: String { rawValue }
}

public enum AIProfileMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case fast = "Schnell"
    case slow = "Langsam (Max. Qualität)"

    public var id: String { rawValue }

    public var cliArg: String {
        switch self {
        case .fast: return "fast"
        case .slow: return "slow"
        }
    }

    public var descriptionText: String {
        switch self {
        case .fast: return "Optimiert auf Geschwindigkeit (1 ROI PSF, kompakte Iterationen, schnelles RIFE)."
        case .slow: return "Maximale Schärfe & Details (3 ROI FISTA PSF, volle RL-TV Iterationen, RIFE UHD)."
        }
    }
}

public enum RAMTier: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "Auto"
    case gb8 = "8 GB"
    case gb16 = "16 GB"
    case gb24 = "24 GB"
    case gb32 = "32 GB"
    case gb64 = "64+ GB"

    public var id: String { rawValue }

    public static var detectedSystemGB: Int {
        max(8, Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0).rounded()))
    }

    public var effectiveGB: Int {
        switch self {
        case .auto:
            let sys = Self.detectedSystemGB
            if sys <= 10 { return 8 }
            if sys <= 18 { return 16 }
            if sys <= 28 { return 24 }
            if sys <= 48 { return 32 }
            return 64
        case .gb8: return 8
        case .gb16: return 16
        case .gb24: return 24
        case .gb32: return 32
        case .gb64: return 64
        }
    }

    public var optimizationSummary: String {
        let gb = effectiveGB
        if gb <= 8 {
            return "Optimiert für \(gb) GB: Demucs 5.0s-Segmente (1 Job), 2 Deblur-Worker, RIFE 1:2:1 — kein Swap-Ruckeln."
        } else if gb <= 16 {
            return "Optimiert für \(gb) GB: Demucs 6.5s-Segmente (1 MPS-Job), 3 Deblur-Worker, RIFE 2:2:2 — ausgewogen & zügig."
        } else {
            return "Optimiert für \(gb) GB: Demucs 7.5s-Segmente (1 MPS-Job), 4 Deblur-Worker, RIFE 2:4:2 — maximaler Durchsatz."
        }
    }

    public func maxRecommendedFPS(profile: AIProfileMode) -> Int {
        let gb = effectiveGB
        if gb <= 8 {
            return profile == .fast ? 120 : 90
        } else if gb <= 16 {
            return profile == .fast ? 180 : 120
        } else if gb <= 24 {
            return profile == .fast ? 240 : 180
        } else {
            return 240
        }
    }
}

public enum ExportPlatformTarget: String, CaseIterable, Identifiable, Codable, Sendable {
    case general = "Standard"
    case tiktok = "Kurzvideo 9:16"
    case instagram = "Social Feed"
    case youtube = "Streaming 4K"
    case x = "Kompakt-Upload"
    case applePhotos = "Mediathek Archiv"

    public var id: String { rawValue }

    public var recommendedResolution: ResolutionPreset {
        switch self {
        case .general, .youtube, .applePhotos: return .k4
        case .tiktok, .instagram, .x: return .p1080
        }
    }

    public var maxUsefulBitrateMbps: Double {
        switch self {
        case .general: return 35.0
        case .tiktok: return 15.0
        case .instagram: return 12.0
        case .youtube: return 35.0
        case .x: return 10.0
        case .applePhotos: return 28.0
        }
    }

    public var maxRecommendedSizeMB: Double {
        switch self {
        case .general: return 28.0
        case .tiktok: return 20.0
        case .instagram: return 18.0
        case .youtube: return 80.0
        case .x: return 15.0
        case .applePhotos: return 50.0
        }
    }

    public var summaryText: String {
        switch self {
        case .general: return "Allgemeine Nutzung — dezenter Größenhinweis erst ab > 28 MB."
        case .tiktok: return "Ideal für vertikale Kurzvideos: max. 1080p • 15 Mbps • ≤ 20 MB."
        case .instagram: return "Optimiert für Social-Feeds: max. 1080p • 12 Mbps • ≤ 18 MB."
        case .youtube: return "Optimiert für High-Res Video-Streams: bis 4K • 35 Mbps."
        case .x: return "Maximale Kompatibilität für kompakte Uploads: max. 1080p • 10 Mbps • ≤ 15 MB."
        case .applePhotos: return "Originalgetreue Mediathek-Archivierung & AirDrop (4K bis ~28 Mbps)."
        }
    }
}

public enum FilterPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case original
    case bw
    case rio
    case silvertone
    case noir
    case vivid
    case dramatic

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .original: return "Original"
        case .bw: return "Schwarzweiß"
        case .rio: return "Rio Sunset"
        case .silvertone: return "Silbertöne / Weiß"
        case .noir: return "Noir"
        case .vivid: return "Strahlend"
        case .dramatic: return "Dramatisch"
        }
    }

    public var shortLabel: String {
        switch self {
        case .original: return "Original"
        case .bw: return "S/W"
        case .rio: return "Rio"
        case .silvertone: return "Silber"
        case .noir: return "Noir"
        case .vivid: return "Strahlend"
        case .dramatic: return "Dramat."
        }
    }
}

public enum ResolutionPreset: Int, CaseIterable, Identifiable, Codable, Sendable {
    case p240 = 0
    case p360 = 1
    case p480 = 2
    case p720 = 3
    case p1080 = 4
    case k4 = 5
    case k8 = 6

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .p240: return "240p"
        case .p360: return "360p"
        case .p480: return "480p"
        case .p720: return "720p"
        case .p1080: return "1080p"
        case .k4: return "4K"
        case .k8: return "8K"
        }
    }

    public var shortSide: Int {
        switch self {
        case .p240: return 240
        case .p360: return 360
        case .p480: return 480
        case .p720: return 720
        case .p1080: return 1080
        case .k4: return 2160
        case .k8: return 4320
        }
    }

    public static func availableCases(include8K: Bool) -> [ResolutionPreset] {
        include8K ? allCases : allCases.filter { $0 != .k8 }
    }

    public func matchesNaturalSize(_ naturalSize: CGSize) -> Bool {
        let srcShort = Double(min(naturalSize.width, naturalSize.height))
        let target = Double(shortSide)
        return abs(srcShort - target) <= max(24.0, target * 0.05)
    }

    /// Computes even pixel dimensions preserving the natural aspect ratio (capped within 8K HEVC bounds).
    public func targetSize(for naturalSize: CGSize) -> CGSize {
        let w = max(naturalSize.width, 2)
        let h = max(naturalSize.height, 2)
        let targetShort = CGFloat(shortSide)

        var outW: CGFloat
        var outH: CGFloat
        if w <= h {
            outW = targetShort
            outH = targetShort * (h / w)
        } else {
            outH = targetShort
            outW = targetShort * (w / h)
        }

        // Apple Silicon HEVC max hardware encode dimension safety cap (8192)
        let maxSide: CGFloat = 8192.0
        if outW > maxSide {
            let s = maxSide / outW
            outW *= s
            outH *= s
        }
        if outH > maxSide {
            let s = maxSide / outH
            outW *= s
            outH *= s
        }

        func makeEven(_ v: CGFloat) -> Int {
            let r = Int(v.rounded())
            return max(2, r - (r % 2))
        }
        return CGSize(width: makeEven(outW), height: makeEven(outH))
    }
}

public enum InspectorTab: String, CaseIterable, Identifiable, Codable, Sendable {
    case adjust = "Anpassen"
    case crop = "Frames & Crop"
    case audio = "Audio"
    case ai = "KI"
    case export = "Export"

    public var id: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if raw == "AI" {
            self = .ai
        } else if let value = InspectorTab(rawValue: raw) {
            self = value
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown InspectorTab: \(raw)")
        }
    }
}

public enum AspectRatioPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case original = "Original"
    case r9x16 = "9:16"
    case r4x5 = "4:5"
    case r1x1 = "1:1"
    case r16x9 = "16:9"
    case free = "Frei"

    public var id: String { rawValue }

    public var ratioValue: Double? {
        switch self {
        case .original, .free: return nil
        case .r9x16: return 9.0 / 16.0
        case .r4x5: return 4.0 / 5.0
        case .r1x1: return 1.0
        case .r16x9: return 16.0 / 9.0
        }
    }
}

public struct CropTransform: Equatable, Codable, Sendable {
    public var aspectPreset: AspectRatioPreset = .original
    public var zoom: Double = 1.0
    public var offsetX: Double = 0.0
    public var offsetY: Double = 0.0
    public var cropLeft: Double = 0.0
    public var cropRight: Double = 0.0
    public var cropTop: Double = 0.0
    public var cropBottom: Double = 0.0
    public var rotationDeg: Double = 0.0
    public var quarterTurns: Int = 0
    public var flipHorizontal: Bool = false
    public var flipVertical: Bool = false
    public var tiltX: Double = 0.0
    public var tiltY: Double = 0.0

    public init(
        aspectPreset: AspectRatioPreset = .original,
        zoom: Double = 1.0,
        offsetX: Double = 0.0,
        offsetY: Double = 0.0,
        cropLeft: Double = 0.0,
        cropRight: Double = 0.0,
        cropTop: Double = 0.0,
        cropBottom: Double = 0.0,
        rotationDeg: Double = 0.0,
        quarterTurns: Int = 0,
        flipHorizontal: Bool = false,
        flipVertical: Bool = false,
        tiltX: Double = 0.0,
        tiltY: Double = 0.0
    ) {
        self.aspectPreset = aspectPreset
        self.zoom = zoom
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.cropLeft = cropLeft
        self.cropRight = cropRight
        self.cropTop = cropTop
        self.cropBottom = cropBottom
        self.rotationDeg = rotationDeg
        self.quarterTurns = quarterTurns
        self.flipHorizontal = flipHorizontal
        self.flipVertical = flipVertical
        self.tiltX = tiltX
        self.tiltY = tiltY
    }

    public var isIdentity: Bool {
        aspectPreset == .original &&
        abs(zoom - 1.0) < 0.001 &&
        abs(offsetX) < 0.001 &&
        abs(offsetY) < 0.001 &&
        cropLeft < 0.001 &&
        cropRight < 0.001 &&
        cropTop < 0.001 &&
        cropBottom < 0.001 &&
        abs(rotationDeg) < 0.01 &&
        (quarterTurns % 4) == 0 &&
        !flipHorizontal &&
        !flipVertical &&
        abs(tiltX) < 0.01 &&
        abs(tiltY) < 0.01
    }

    public mutating func reset() {
        self = CropTransform()
    }
}

public struct FrameOverride: Equatable, Codable, Sendable {
    public var isDeleted: Bool = false
    public var holdFrames: Int? = nil
    public var crop: CropTransform? = nil
    public var filterPreset: FilterPreset? = nil
    public var filterIntensity: Double? = nil
    public var brightness: Double? = nil
    public var contrast: Double? = nil
    public var saturation: Double? = nil

    public init(
        isDeleted: Bool = false,
        holdFrames: Int? = nil,
        crop: CropTransform? = nil,
        filterPreset: FilterPreset? = nil,
        filterIntensity: Double? = nil,
        brightness: Double? = nil,
        contrast: Double? = nil,
        saturation: Double? = nil
    ) {
        self.isDeleted = isDeleted
        self.holdFrames = holdFrames
        self.crop = crop
        self.filterPreset = filterPreset
        self.filterIntensity = filterIntensity
        self.brightness = brightness
        self.contrast = contrast
        self.saturation = saturation
    }

    public var hasVisualChanges: Bool {
        crop != nil ||
        filterPreset != nil ||
        filterIntensity != nil ||
        brightness != nil ||
        contrast != nil ||
        saturation != nil
    }

    public var hasEdits: Bool {
        isDeleted || hasVisualChanges || (holdFrames != nil && holdFrames != 1)
    }
}

public enum FramePickerLayout: String, CaseIterable, Identifiable, Codable, Sendable {
    case grid = "Grid"
    case list = "Liste"

    public var id: String { rawValue }
}

public enum FadeCurveType: String, CaseIterable, Identifiable, Codable, Sendable {
    case linear = "Linear"
    case smooth = "Ruhig"
    case dramatic = "Dramatisch"
    case logarithmic = "Weich"

    public var id: String { rawValue }

    /// Evaluates normalized fade-in gain [0...1] for progress `t` in [0...1].
    public func gain(at t: Double) -> Double {
        let x = max(0.0, min(1.0, t))
        switch self {
        case .linear:
            return x
        case .smooth:
            return 0.5 - 0.5 * cos(.pi * x)
        case .dramatic:
            return pow(x, 3.0)
        case .logarithmic:
            return sqrt(x)
        }
    }
}

public struct AudioEditState: Equatable, Codable, Sendable {
    public var includeAudio: Bool = true
    public var volume: Double = 1.0
    public var cutStartSec: Double = 0.0
    public var cutEndSec: Double = 0.0
    public var fadeInSec: Double = 0.0
    public var fadeOutSec: Double = 0.0
    public var fadeInCurve: FadeCurveType = .smooth
    public var fadeOutCurve: FadeCurveType = .smooth

    public init(
        includeAudio: Bool = true,
        volume: Double = 1.0,
        cutStartSec: Double = 0.0,
        cutEndSec: Double = 0.0,
        fadeInSec: Double = 0.0,
        fadeOutSec: Double = 0.0,
        fadeInCurve: FadeCurveType = .smooth,
        fadeOutCurve: FadeCurveType = .smooth
    ) {
        self.includeAudio = includeAudio
        self.volume = volume
        self.cutStartSec = cutStartSec
        self.cutEndSec = cutEndSec
        self.fadeInSec = fadeInSec
        self.fadeOutSec = fadeOutSec
        self.fadeInCurve = fadeInCurve
        self.fadeOutCurve = fadeOutCurve
    }

    public var hasEdits: Bool {
        !includeAudio ||
        abs(volume - 1.0) > 0.005 ||
        cutStartSec > 0.005 ||
        cutEndSec > 0.005 ||
        fadeInSec > 0.005 ||
        fadeOutSec > 0.005
    }

    /// True if audio needs re-encoding / mix envelopes during export (when includeAudio is true).
    public func needsAudioMix(duration: Double) -> Bool {
        guard includeAudio else { return false }
        let effectiveEnd = cutEndSec > 0.005 ? min(cutEndSec, duration) : duration
        let isCutEnd = effectiveEnd < (duration - 0.02)
        return abs(volume - 1.0) > 0.005 ||
               cutStartSec > 0.01 ||
               isCutEnd ||
               fadeInSec > 0.01 ||
               fadeOutSec > 0.01
    }

    public mutating func reset(duration: Double) {
        includeAudio = true
        volume = 1.0
        cutStartSec = 0.0
        cutEndSec = duration
        fadeInSec = 0.0
        fadeOutSec = 0.0
    }
}

public enum DeblurStrength: String, CaseIterable, Identifiable, Codable, Sendable {
    case mild = "Sanft"
    case standard = "Standard"
    case strong = "Stark"

    public var id: String { rawValue }

    public var cliArg: String {
        switch self {
        case .mild: return "mild"
        case .standard: return "standard"
        case .strong: return "strong"
        }
    }
}

public struct AISettings: Equatable, Codable, Sendable {
    public var enableDeblur: Bool = true
    public var deblurStrength: DeblurStrength = .standard
    public var enableInterpolate: Bool = true
    public var targetFPS: Int = 60
    public var useCustomFPS: Bool = false
    public var customTargetFPS: Int = 90

    public init(
        enableDeblur: Bool = true,
        deblurStrength: DeblurStrength = .standard,
        enableInterpolate: Bool = true,
        targetFPS: Int = 60,
        useCustomFPS: Bool = false,
        customTargetFPS: Int = 90
    ) {
        self.enableDeblur = enableDeblur
        self.deblurStrength = deblurStrength
        self.enableInterpolate = enableInterpolate
        self.targetFPS = targetFPS
        self.useCustomFPS = useCustomFPS
        self.customTargetFPS = customTargetFPS
    }
}

public struct StemMixState: Equatable, Codable, Sendable {
    public var leadGain: Double = 1.0
    public var bgVoicesGain: Double = 1.0
    public var drumsGain: Double = 1.0
    public var bassGain: Double = 1.0
    public var otherGain: Double = 1.0

    public var leadMuted: Bool = false
    public var bgVoicesMuted: Bool = false
    public var drumsMuted: Bool = false
    public var bassMuted: Bool = false
    public var otherMuted: Bool = false

    public var soloChannel: String? = nil
    public var denoiseAmount: Double = 0.0

    public init() {}

    public func effectiveGain(for channel: String) -> Double {
        if let solo = soloChannel, solo != channel {
            return 0.0
        }
        switch channel {
        case "lead": return leadMuted ? 0.0 : leadGain
        case "bg": return bgVoicesMuted ? 0.0 : bgVoicesGain
        case "drums": return drumsMuted ? 0.0 : drumsGain
        case "bass": return bassMuted ? 0.0 : bassGain
        case "other": return otherMuted ? 0.0 : otherGain
        default: return 1.0
        }
    }

    public mutating func toggleSolo(_ channel: String) {
        soloChannel = (soloChannel == channel) ? nil : channel
    }

    public mutating func applyOnlyLeadPerson() {
        soloChannel = nil
        leadGain = 1.15
        bgVoicesGain = 0.0
        drumsGain = 0.0
        bassGain = 0.0
        otherGain = 0.0
        leadMuted = false
        bgVoicesMuted = true
        drumsMuted = true
        bassMuted = true
        otherMuted = true
        denoiseAmount = 0.35
    }

    public mutating func applyRemoveNoiseAndBg() {
        soloChannel = nil
        leadGain = 1.1
        bgVoicesGain = 0.15
        drumsGain = 0.65
        bassGain = 0.65
        otherGain = 0.65
        leadMuted = false
        bgVoicesMuted = false
        drumsMuted = false
        bassMuted = false
        otherMuted = false
        denoiseAmount = 0.65
    }

    public mutating func applyInstrumental() {
        soloChannel = nil
        leadGain = 0.0
        bgVoicesGain = 0.0
        drumsGain = 1.0
        bassGain = 1.0
        otherGain = 1.0
        leadMuted = true
        bgVoicesMuted = true
        drumsMuted = false
        bassMuted = false
        otherMuted = false
        denoiseAmount = 0.0
    }

    public mutating func reset() {
        self = StemMixState()
    }
}

public enum MediaSource: Equatable, Sendable {
    case video(URL)
    case frames([URL])

    public var displayName: String {
        switch self {
        case .video(let url):
            return url.lastPathComponent
        case .frames(let urls):
            if urls.count == 1 {
                return urls[0].lastPathComponent
            }
            return "\(urls.count) Einzelbilder"
        }
    }
}

public struct SequenceFrameSpan: Equatable, Codable, Sendable {
    public let origIndex: Int
    public let startFrame: Int
    public let holdFrames: Int
    public let startSec: Double
    public let durationSec: Double

    public init(origIndex: Int, startFrame: Int, holdFrames: Int, startSec: Double, durationSec: Double) {
        self.origIndex = origIndex
        self.startFrame = startFrame
        self.holdFrames = holdFrames
        self.startSec = startSec
        self.durationSec = durationSec
    }
}

public struct EditState: Equatable, Codable, Sendable {
    public var filterPreset: FilterPreset = .original
    public var filterIntensity: Double = 1.0

    public var brightness: Double = 0.0
    public var exposure: Double = 0.0
    public var contrast: Double = 1.0
    public var highlights: Double = 1.0
    public var shadows: Double = 0.0
    public var blackPoint: Double = 0.0

    public var saturation: Double = 1.0
    public var vibrance: Double = 0.0
    public var warmth: Double = 0.0
    public var tint: Double = 0.0

    public var bwMixIntensity: Double = 0.0
    public var silverTone: Double = 0.0

    public var sharpness: Double = 0.0
    public var vignette: Double = 0.0

    public var crop: CropTransform = CropTransform()
    public var frameOverrides: [Int: FrameOverride] = [:]
    public var audio: AudioEditState = AudioEditState()

    public var resolution: ResolutionPreset = .k4
    public var bitrateMbps: Double = 22.0
    public var sequenceFPS: Double = 24.0

    public init() {}

    public var includeAudio: Bool {
        get { audio.includeAudio }
        set { audio.includeAudio = newValue }
    }

    public var deletedFrameCount: Int {
        frameOverrides.values.filter { $0.isDeleted }.count
    }

    public var editedFrameCount: Int {
        frameOverrides.values.filter { $0.hasVisualChanges }.count
    }

    public func holdFrames(forFrame index: Int) -> Int {
        max(1, min(240, frameOverrides[index]?.holdFrames ?? 1))
    }

    public func frameDurationSeconds(forFrame index: Int) -> Double {
        Double(holdFrames(forFrame: index)) / max(1.0, sequenceFPS)
    }

    public func sequenceTimeline(frameCount: Int) -> (spans: [SequenceFrameSpan], totalFrames: Int, totalDurationSec: Double) {
        let fps = max(1.0, sequenceFPS)
        var spans: [SequenceFrameSpan] = []
        spans.reserveCapacity(frameCount)
        var accFrames = 0
        for i in 0..<frameCount {
            if frameOverrides[i]?.isDeleted == true { continue }
            let hold = holdFrames(forFrame: i)
            let startSec = Double(accFrames) / fps
            let durSec = Double(hold) / fps
            spans.append(SequenceFrameSpan(
                origIndex: i,
                startFrame: accFrames,
                holdFrames: hold,
                startSec: startSec,
                durationSec: durSec
            ))
            accFrames += hold
        }
        return (spans, accFrames, Double(accFrames) / fps)
    }

    public func frameIndexForSequenceTime(_ seconds: Double, frameCount: Int) -> Int {
        guard frameCount > 0 else { return 0 }
        let tl = sequenceTimeline(frameCount: frameCount)
        guard !tl.spans.isEmpty else { return 0 }
        let t = max(0.0, seconds)
        for span in tl.spans {
            if t < span.startSec + span.durationSec {
                return span.origIndex
            }
        }
        return tl.spans.last?.origIndex ?? 0
    }

    public var hasVisualEdits: Bool {
        filterPreset != .original ||
        abs(brightness) > 0.001 ||
        abs(exposure) > 0.001 ||
        abs(contrast - 1.0) > 0.001 ||
        abs(highlights - 1.0) > 0.001 ||
        abs(shadows) > 0.001 ||
        abs(blackPoint) > 0.001 ||
        abs(saturation - 1.0) > 0.001 ||
        abs(vibrance) > 0.001 ||
        abs(warmth) > 0.001 ||
        abs(tint) > 0.001 ||
        abs(bwMixIntensity) > 0.001 ||
        abs(silverTone) > 0.001 ||
        abs(sharpness) > 0.001 ||
        abs(vignette) > 0.001 ||
        !crop.isIdentity ||
        frameOverrides.values.contains { $0.isDeleted || $0.hasVisualChanges }
    }

    public var hasTimingEdits: Bool {
        frameOverrides.values.contains { ($0.holdFrames ?? 1) != 1 }
    }

    public func effectiveState(forFrame index: Int?) -> EditState {
        guard let idx = index, let ov = frameOverrides[idx] else {
            return self
        }
        var copy = self
        if let c = ov.crop { copy.crop = c }
        if let fp = ov.filterPreset { copy.filterPreset = fp }
        if let fi = ov.filterIntensity { copy.filterIntensity = fi }
        if let b = ov.brightness { copy.brightness = b }
        if let ct = ov.contrast { copy.contrast = ct }
        if let s = ov.saturation { copy.saturation = s }
        return copy
    }

    public mutating func resetVisualEdits() {
        filterPreset = .original
        filterIntensity = 1.0
        brightness = 0.0
        exposure = 0.0
        contrast = 1.0
        highlights = 1.0
        shadows = 0.0
        blackPoint = 0.0
        saturation = 1.0
        vibrance = 0.0
        warmth = 0.0
        tint = 0.0
        bwMixIntensity = 0.0
        silverTone = 0.0
        sharpness = 0.0
        vignette = 0.0
        crop.reset()
        // Preserve per-frame timing (holdFrames) while clearing visual overrides & deletions
        var nextOverrides: [Int: FrameOverride] = [:]
        for (idx, ov) in frameOverrides {
            if let hold = ov.holdFrames, hold != 1 {
                nextOverrides[idx] = FrameOverride(holdFrames: hold)
            }
        }
        frameOverrides = nextOverrides
    }

    public mutating func resetLight() {
        brightness = 0.0
        exposure = 0.0
        contrast = 1.0
        highlights = 1.0
        shadows = 0.0
        blackPoint = 0.0
    }

    public mutating func resetColor() {
        saturation = 1.0
        vibrance = 0.0
        warmth = 0.0
        tint = 0.0
    }

    public mutating func resetBW() {
        bwMixIntensity = 0.0
        silverTone = 0.0
    }

    public mutating func resetDetails() {
        sharpness = 0.0
        vignette = 0.0
    }

    public mutating func applyAutoLight() {
        exposure = 0.12
        contrast = 1.08
        highlights = 0.90
        shadows = 0.16
        vibrance = 0.18
        sharpness = 0.25
    }
}
