import LivePhotoCore
import SwiftUI
import UIKit

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case dark = "Dunkel"
    case light = "Hell"
    case system = "System"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

struct AppSettings: Equatable {
    var appearance: AppAppearanceMode = .dark
    var exportPlatform: ExportPlatformTarget = .general
    var enableForced8K: Bool = false
    var showResolutionMismatchHint: Bool = true
    var showStereoWaveformLR: Bool = false

    private static let kAppearance = "LPS.iOS.appearanceMode"
    private static let kExportPlatform = "LPS.iOS.exportPlatform"
    private static let kForced8K = "LPS.iOS.enableForced8K"
    private static let kMismatchHint = "LPS.iOS.showResolutionMismatchHint"
    private static let kStereoWaveform = "LPS.iOS.showStereoWaveformLR"

    static func load() -> AppSettings {
        let d = UserDefaults.standard
        var s = AppSettings()
        if let rawApp = d.string(forKey: kAppearance), let mode = AppAppearanceMode(rawValue: rawApp) {
            s.appearance = mode
        }
        if let rawPlat = d.string(forKey: kExportPlatform), let plat = ExportPlatformTarget(rawValue: rawPlat) {
            s.exportPlatform = plat
        }
        if d.object(forKey: kForced8K) != nil { s.enableForced8K = d.bool(forKey: kForced8K) }
        if d.object(forKey: kMismatchHint) != nil { s.showResolutionMismatchHint = d.bool(forKey: kMismatchHint) }
        if d.object(forKey: kStereoWaveform) != nil { s.showStereoWaveformLR = d.bool(forKey: kStereoWaveform) }
        return s
    }

    func save() {
        let d = UserDefaults.standard
        d.set(appearance.rawValue, forKey: Self.kAppearance)
        d.set(exportPlatform.rawValue, forKey: Self.kExportPlatform)
        d.set(enableForced8K, forKey: Self.kForced8K)
        d.set(showResolutionMismatchHint, forKey: Self.kMismatchHint)
        d.set(showStereoWaveformLR, forKey: Self.kStereoWaveform)
    }
}

enum MobileInspectorTab: String, CaseIterable, Identifiable {
    case adjust = "Anpassen"
    case crop = "Frames & Crop"
    case audio = "Audio"
    case export = "Export"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .adjust: return "slider.horizontal.3"
        case .crop: return "crop"
        case .audio: return "waveform"
        case .export: return "square.and.arrow.up"
        }
    }
}

enum FramePickerLayout: String, CaseIterable, Identifiable {
    case grid = "Grid"
    case list = "Liste"

    var id: String { rawValue }
}

struct FrameItem: Identifiable {
    let id: Int
    var timeSec: Double
    var thumbnail: UIImage?
}
