import SwiftUI

struct StudioTheme {
    let isDark: Bool

    var canvas: Color {
        isDark ? Color(red: 0.063, green: 0.063, blue: 0.071) : Color(red: 0.949, green: 0.949, blue: 0.961)
    }
    var chrome: Color {
        isDark ? Color(red: 0.086, green: 0.086, blue: 0.098) : Color(red: 0.980, green: 0.980, blue: 0.988)
    }
    var surface: Color {
        isDark ? Color(red: 0.118, green: 0.118, blue: 0.133) : Color(red: 0.914, green: 0.918, blue: 0.933)
    }
    var surfaceRaised: Color {
        isDark ? Color(red: 0.165, green: 0.165, blue: 0.184) : Color.white
    }
    var hairline: Color {
        isDark ? Color.white.opacity(0.065) : Color.black.opacity(0.08)
    }
    var textPrimary: Color {
        isDark ? Color.white.opacity(0.94) : Color(red: 0.08, green: 0.08, blue: 0.10)
    }
    var textSecondary: Color {
        isDark ? Color.white.opacity(0.58) : Color.black.opacity(0.56)
    }
    var activeTabFill: Color {
        isDark ? Color(red: 0.20, green: 0.20, blue: 0.23) : Color.white
    }
    // Keep high-contrast dark media transport bar in both Dark & Light modes for >= 4.5:1 WCAG contrast
    var appleClipBarBg: Color {
        isDark ? Color(white: 0.22, opacity: 0.78) : Color(red: 0.14, green: 0.14, blue: 0.16, opacity: 0.88)
    }

    static let yellowCTA = Color(red: 1.0, green: 0.839, blue: 0.039)      // #FFD60A
    static let appleBlue = Color(red: 0.039, green: 0.518, blue: 1.0)      // #0A84FF
}
