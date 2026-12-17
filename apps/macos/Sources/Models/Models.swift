import AppKit
import Foundation
import LivePhotoCore
import SwiftUI

extension AppAppearanceMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    @MainActor
    func applyToNSApplication() {
        switch self {
        case .system:
            NSApp?.appearance = nil
        case .dark:
            NSApp?.appearance = NSAppearance(named: .darkAqua)
        case .light:
            NSApp?.appearance = NSAppearance(named: .aqua)
        }
    }
}

struct FrameItem: Identifiable {
    let id: Int
    var timeSec: Double
    var thumbnail: NSImage?
}

struct AppSettings: Equatable {
    var appearance: AppAppearanceMode = .system
    var aiProfile: AIProfileMode = .fast
    var ramTier: RAMTier = .auto
    var exportPlatform: ExportPlatformTarget = .general
    var enableForced8K: Bool = true
    var showResolutionMismatchHint: Bool = true
    var showStereoWaveformLR: Bool = false
    var videoAIInstalled: Bool = false
    var audioStemAIInstalled: Bool = false

    private static let kAppearance = "LPS.appearanceMode"
    private static let kAIProfile = "LPS.aiProfileMode"
    private static let kRAMTier = "LPS.ramTier"
    private static let kExportPlatform = "LPS.exportPlatform"
    private static let kForced8K = "LPS.enableForced8K"
    private static let kMismatchHint = "LPS.showResolutionMismatchHint"
    private static let kStereoWaveform = "LPS.showStereoWaveformLR"
    private static let kVideoAIInstalled = "LPS.videoAIInstalled"
    private static let kAudioStemAIInstalled = "LPS.audioStemAIInstalled"

    static func hasExplicitVideoAIPreference() -> Bool {
        UserDefaults.standard.object(forKey: kVideoAIInstalled) != nil
    }

    static func hasExplicitStemAIPreference() -> Bool {
        UserDefaults.standard.object(forKey: kAudioStemAIInstalled) != nil
    }

    static func load() -> AppSettings {
        let d = UserDefaults.standard
        var s = AppSettings()
        if let rawApp = d.string(forKey: kAppearance), let mode = AppAppearanceMode(rawValue: rawApp) {
            s.appearance = mode
        }
        if let rawAI = d.string(forKey: kAIProfile), let prof = AIProfileMode(rawValue: rawAI) {
            s.aiProfile = prof
        }
        if let rawRAM = d.string(forKey: kRAMTier), let tier = RAMTier(rawValue: rawRAM) {
            s.ramTier = tier
        }
        if let rawPlat = d.string(forKey: kExportPlatform), let plat = ExportPlatformTarget(rawValue: rawPlat) {
            s.exportPlatform = plat
        }
        if d.object(forKey: kForced8K) != nil {
            s.enableForced8K = d.bool(forKey: kForced8K)
        }
        if d.object(forKey: kMismatchHint) != nil {
            s.showResolutionMismatchHint = d.bool(forKey: kMismatchHint)
        }
        if d.object(forKey: kStereoWaveform) != nil {
            s.showStereoWaveformLR = d.bool(forKey: kStereoWaveform)
        }
        if d.object(forKey: kVideoAIInstalled) != nil {
            s.videoAIInstalled = d.bool(forKey: kVideoAIInstalled)
        }
        if d.object(forKey: kAudioStemAIInstalled) != nil {
            s.audioStemAIInstalled = d.bool(forKey: kAudioStemAIInstalled)
        }
        return s
    }

    func save() {
        let d = UserDefaults.standard
        d.set(appearance.rawValue, forKey: Self.kAppearance)
        d.set(aiProfile.rawValue, forKey: Self.kAIProfile)
        d.set(ramTier.rawValue, forKey: Self.kRAMTier)
        d.set(exportPlatform.rawValue, forKey: Self.kExportPlatform)
        d.set(enableForced8K, forKey: Self.kForced8K)
        d.set(showResolutionMismatchHint, forKey: Self.kMismatchHint)
        d.set(showStereoWaveformLR, forKey: Self.kStereoWaveform)
        d.set(videoAIInstalled, forKey: Self.kVideoAIInstalled)
        d.set(audioStemAIInstalled, forKey: Self.kAudioStemAIInstalled)
    }
}
