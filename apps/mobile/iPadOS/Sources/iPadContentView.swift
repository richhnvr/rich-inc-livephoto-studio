import AVFoundation
import LivePhotoCore
import PhotosUI
import SwiftUI
import UIKit

private struct iPadStudioTheme {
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
        isDark ? Color.white.opacity(0.065) : Color.black.opacity(0.07)
    }
    var textPrimary: Color {
        isDark ? Color.white.opacity(0.94) : Color(red: 0.08, green: 0.08, blue: 0.10)
    }
    var textSecondary: Color {
        isDark ? Color.white.opacity(0.54) : Color.black.opacity(0.52)
    }
    var activeTabFill: Color {
        isDark ? Color(red: 0.20, green: 0.20, blue: 0.23) : Color.white
    }
    var appleClipBarBg: Color {
        isDark ? Color(white: 0.28, opacity: 0.56) : Color(white: 0.52, opacity: 0.34)
    }

    static let yellowCTA = Color(red: 1.0, green: 0.839, blue: 0.039)
    static let appleBlue = Color(red: 0.039, green: 0.518, blue: 1.0)
}

/// iPadOS 4:3 Split-Studio mit dickeren Touch-Buttons (>= 44 pt) und Sidebar-Inspector.
struct iPadContentView: View {
    @ObservedObject var vm: iOSMediaViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var theme: iPadStudioTheme {
        switch vm.appSettings.appearance {
        case .dark: return iPadStudioTheme(isDark: true)
        case .light: return iPadStudioTheme(isDark: false)
        case .system: return iPadStudioTheme(isDark: colorScheme == .dark)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
                .zIndex(10)

            Rectangle().fill(theme.hairline).frame(height: 1)

            HStack(spacing: 0) {
                centerCanvas
                    .zIndex(1)
                Rectangle().fill(theme.hairline).frame(width: 1)
                rightInspector
                    .zIndex(2)
            }
        }
        .background(theme.canvas.ignoresSafeArea())
        .foregroundColor(theme.textPrimary)
        .preferredColorScheme(vm.appSettings.appearance.colorScheme)
        .onChange(of: vm.pickerSelection) { _, items in
            vm.handlePhotosSelection(items)
        }
        .sheet(isPresented: $vm.showSettingsSheet) {
            iPadSettingsSheetView(vm: vm, theme: theme)
        }
    }

    // MARK: - Top 4:3 Studio Toolbar (Chunky Touch Targets)

    private var topToolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    vm.showOriginal.toggle()
                } label: {
                    Image(systemName: "rectangle.lefthalf.inset.filled")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 44, height: 42)
                        .background(vm.showOriginal ? iPadStudioTheme.appleBlue : theme.surface)
                        .foregroundColor(vm.showOriginal ? .white : theme.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                }
                .disabled(vm.source == nil)

                Button {
                    vm.editState.resetVisualEdits()
                } label: {
                    Text("Original")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 42)
                        .background(theme.surface)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .disabled(!vm.editState.hasVisualEdits)

                HStack(spacing: 2) {
                    Button {
                        vm.zoom = max(0.5, (Double(vm.zoom) - 0.25))
                        vm.pinchBaseZoom = vm.zoom
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 13, weight: .bold))
                            .frame(width: 36, height: 38)
                            .contentShape(Rectangle())
                    }
                    .disabled(vm.source == nil || vm.zoom <= 0.51)

                    Slider(value: $vm.zoom, in: 0.5...4.0)
                        .frame(width: 78)
                        .tint(iPadStudioTheme.appleBlue)
                        .disabled(vm.source == nil)

                    Button {
                        vm.zoom = min(4.0, (Double(vm.zoom) + 0.25))
                        vm.pinchBaseZoom = vm.zoom
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .bold))
                            .frame(width: 36, height: 38)
                            .contentShape(Rectangle())
                    }
                    .disabled(vm.source == nil || vm.zoom >= 3.99)

                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.9)) {
                            vm.zoom = 1.0
                            vm.pinchBaseZoom = 1.0
                        }
                    } label: {
                        Text("\(Int((vm.zoom * 100).rounded()))%")
                            .font(.system(size: 12, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(abs(vm.zoom - 1.0) > 0.02 ? iPadStudioTheme.appleBlue : theme.textSecondary)
                            .frame(width: 48, height: 38)
                            .contentShape(Rectangle())
                    }
                    .disabled(vm.source == nil)
                }
                .padding(.horizontal, 6)
                .frame(height: 42)
                .background(theme.surface)
                .clipShape(Capsule())
            }

            Spacer()

            HStack(spacing: 3) {
                ForEach(MobileInspectorTab.allCases) { tab in
                    let isSel = (vm.selectedTab == tab)
                    Button {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.9)) {
                            vm.selectedTab = tab
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(tab.rawValue)
                                .font(.system(size: 13, weight: isSel ? .semibold : .medium))
                        }
                        .foregroundColor(isSel ? theme.textPrimary : theme.textSecondary)
                        .frame(minWidth: 96, minHeight: 38)
                        .background(
                            Capsule()
                                .fill(isSel ? theme.activeTabFill : Color.clear)
                        )
                        .contentShape(Capsule())
                    }
                }
            }
            .padding(3)
            .background(theme.surface)
            .clipShape(Capsule())

            Spacer()

            HStack(spacing: 10) {
                PhotosPicker(
                    selection: $vm.pickerSelection,
                    maxSelectionCount: 60,
                    matching: .any(of: [.videos, .images])
                ) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 15))
                        Text("Laden")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 42)
                    .background(iPadStudioTheme.appleBlue)
                    .clipShape(Capsule())
                }

                Button {
                    vm.showSettingsSheet = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 16))
                        .frame(width: 44, height: 42)
                        .background(theme.surface)
                        .clipShape(Circle())
                        .contentShape(Circle())
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 62)
        .background(theme.chrome)
    }

    // MARK: - Left 4:3 Canvas + Timelines

    private var centerCanvas: some View {
        VStack(spacing: 0) {
            ZStack {
                theme.canvas

                if vm.source == nil {
                    VStack(spacing: 18) {
                        ZStack {
                            Circle()
                                .fill(theme.surfaceRaised)
                                .frame(width: 82, height: 82)
                            Image(systemName: "livephoto")
                                .font(.system(size: 40, weight: .light))
                        }
                        Text("Video oder Fotos auswählen")
                            .font(.system(size: 19, weight: .semibold))
                            .tracking(-0.3)
                        PhotosPicker(
                            selection: $vm.pickerSelection,
                            maxSelectionCount: 60,
                            matching: .any(of: [.videos, .images])
                        ) {
                            Text("Mediathek öffnen")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 26)
                                .frame(height: 48)
                                .background(iPadStudioTheme.yellowCTA)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(40)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(theme.surface.opacity(0.8))
                    )
                } else {
                    mediaPreviewArea
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .contentShape(Rectangle())

            if vm.source != nil {
                VStack(spacing: 8) {
                    clipBar
                    if vm.hasAudio && (vm.selectedTab == .adjust || vm.selectedTab == .audio) {
                        audioWaveBar
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                .padding(.top, 10)
            }
        }
        .background(theme.canvas)
    }

    private var mediaPreviewArea: some View {
        GeometryReader { geo in
            ZStack {
                if let img = (vm.showOriginal ? vm.originalPreviewImage : vm.previewImage) {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .opacity(vm.isCurrentFrameDeleted ? 0.35 : 1.0)
                        .frame(width: max(40, geo.size.width - 24), height: max(40, geo.size.height - 20))
                        .scaleEffect(vm.zoom)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .allowsHitTesting(false)
                } else if !vm.isPlaying {
                    ProgressView()
                }

                if vm.isPlaying, let player = vm.avPlayer {
                    iPadPlayerSurfaceView(player: player)
                        .frame(width: max(40, geo.size.width - 24), height: max(40, geo.size.height - 20))
                        .scaleEffect(vm.zoom)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .allowsHitTesting(false)
                }

                VStack {
                    HStack(spacing: 6) {
                        if vm.showOriginal {
                            statusBadge("ORIGINAL", bg: Color.black.opacity(0.72))
                        } else {
                            let eff = vm.editState.effectiveState(forFrame: vm.currentFrameIndex)
                            if eff.filterPreset != .original {
                                statusBadge(eff.filterPreset.shortLabel.uppercased(), bg: Color.black.opacity(0.72))
                            }
                        }
                        if vm.isCurrentFrameDeleted {
                            statusBadge("FRAME #\(vm.currentFrameIndex + 1) GELÖSCHT", bg: Color.red.opacity(0.85))
                        } else if vm.currentFrameHasOverride {
                            statusBadge("FRAME #\(vm.currentFrameIndex + 1) ANGEPASST", bg: iPadStudioTheme.appleBlue.opacity(0.85))
                        }
                        Spacer()
                    }
                    .padding(14)
                    Spacer()
                }
            }
            .gesture(
                MagnificationGesture()
                    .onChanged { val in
                        vm.zoom = max(0.5, min(4.0, vm.pinchBaseZoom * val))
                    }
                    .onEnded { _ in
                        vm.pinchBaseZoom = vm.zoom
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.9)) {
                    vm.zoom = 1.0
                    vm.pinchBaseZoom = 1.0
                }
            }
        }
    }

    private func statusBadge(_ text: String, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .tracking(0.6)
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(bg)
            .clipShape(Capsule())
    }

    private var clipBar: some View {
        HStack(spacing: 0) {
            Button { vm.togglePlayback() } label: {
                Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 52, height: 56)
                    .contentShape(Rectangle())
            }

            Button { vm.stepKeyFrame(by: -1) } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white.opacity(0.92))
                    .frame(width: 38, height: 56)
                    .contentShape(Rectangle())
            }

            GeometryReader { geo in
                let barW = max(geo.size.width, 40)
                let norm = vm.durationSeconds > 0 ? min(1.0, max(0.0, vm.keyTimeSeconds / vm.durationSeconds)) : 0.5
                let playheadX = norm * max(0, barW - 6)

                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        if vm.filmstripThumbnails.isEmpty {
                            Rectangle().fill(theme.surface)
                        } else {
                            ForEach(Array(vm.filmstripThumbnails.enumerated()), id: \.offset) { _, thumb in
                                Image(uiImage: thumb)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(maxWidth: .infinity, maxHeight: 44)
                                    .clipped()
                            }
                        }
                    }
                    .frame(height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.white)
                        .frame(width: 6, height: 48)
                        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                        .offset(x: playheadX)
                        .allowsHitTesting(false)
                }
                .frame(height: 56)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            let frac = min(1.0, max(0.0, val.location.x / barW))
                            vm.scrubKeyTime(to: frac * vm.durationSeconds)
                        }
                )
            }
            .frame(height: 56)

            Button { vm.stepKeyFrame(by: 1) } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white.opacity(0.92))
                    .frame(width: 38, height: 56)
                    .contentShape(Rectangle())
            }

            Text(String(format: "%.1fs", vm.durationSeconds))
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(.white.opacity(0.88))
                .padding(.trailing, 12)
                .frame(width: 50, alignment: .trailing)
        }
        .frame(height: 56)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.appleClipBarBg))
    }

    private var audioWaveBar: some View {
        let premiereMint = Color(red: 0.19, green: 0.90, blue: 0.61)
        let premiereTealBg = Color(red: 0.08, green: 0.34, blue: 0.25)
        let premierePlayhead = Color(red: 0.22, green: 0.62, blue: 1.0)
        let dur = max(vm.durationSeconds, 0.1)
        let cutStart = max(0.0, min(dur, vm.editState.audio.cutStartSec))
        let rawEnd = vm.editState.audio.cutEndSec > cutStart ? min(dur, vm.editState.audio.cutEndSec) : dur
        let startFrac = cutStart / dur
        let endFrac = rawEnd / dur
        let fadeInFrac = min(0.48, vm.editState.audio.fadeInSec / dur)
        let fadeOutFrac = min(0.48, vm.editState.audio.fadeOutSec / dur)
        let playFrac = min(1.0, max(0.0, vm.keyTimeSeconds / dur))
        let isMuted = !vm.editState.audio.includeAudio

        return HStack(spacing: 10) {
            Button { vm.editState.audio.includeAudio.toggle() } label: {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 16))
                    .foregroundColor(isMuted ? .red : theme.textPrimary)
                    .frame(width: 54, height: 64)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
            }

            Canvas { ctx, size in
                let bg = isMuted ? Color(white: 0.14) : premiereTealBg
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(bg))

                let waveColor = isMuted ? Color.gray.opacity(0.42) : premiereMint
                let peaksL = vm.audioWaveformLeft.isEmpty ? [Float](repeating: 0.3, count: 80) : vm.audioWaveformLeft
                let peaksR = vm.audioWaveformRight.isEmpty ? peaksL : vm.audioWaveformRight
                let volScale = isMuted ? 1.0 : max(0.0, min(2.0, vm.editState.audio.volume))

                func drawBars(_ peaks: [Float], rect: CGRect) {
                    let count = max(1, peaks.count)
                    let colW = rect.width / CGFloat(count)
                    var wf = Path()
                    for (i, p) in peaks.enumerated() {
                        let h = max(2.0, rect.height * 0.85 * CGFloat(p) * CGFloat(volScale))
                        let x = rect.minX + CGFloat(i) * colW
                        wf.addRect(CGRect(x: x, y: rect.maxY - h, width: max(1.0, colW - 0.8), height: h))
                    }
                    ctx.fill(wf, with: .color(waveColor))
                }

                if vm.appSettings.showStereoWaveformLR {
                    let halfH = size.height * 0.5
                    drawBars(peaksL, rect: CGRect(x: 0, y: 0, width: size.width, height: halfH - 1))
                    drawBars(peaksR, rect: CGRect(x: 0, y: halfH + 1, width: size.width, height: halfH - 1))
                } else {
                    let combined = zip(peaksL, peaksR).map { max($0, $1) }
                    drawBars(combined, rect: CGRect(origin: .zero, size: size))
                }

                let sX = CGFloat(startFrac) * size.width
                let eX = CGFloat(endFrac) * size.width
                let activeW = max(0, eX - sX)

                if sX > 1 { ctx.fill(Path(CGRect(x: 0, y: 0, width: sX, height: size.height)), with: .color(Color.black.opacity(0.55))) }
                if size.width - eX > 1 { ctx.fill(Path(CGRect(x: eX, y: 0, width: size.width - eX, height: size.height)), with: .color(Color.black.opacity(0.55))) }

                let fiW = min(activeW * 0.48, CGFloat(fadeInFrac) * size.width)
                if fiW > 2 {
                    let curve = vm.editState.audio.fadeInCurve
                    var fillPath = Path()
                    fillPath.move(to: CGPoint(x: sX, y: size.height))
                    for i in 1...20 {
                        let f = Double(i) / 20.0
                        let g = CGFloat(curve.gain(at: f))
                        fillPath.addLine(to: CGPoint(x: sX + fiW * CGFloat(f), y: size.height * (1.0 - g)))
                    }
                    fillPath.addLine(to: CGPoint(x: sX, y: 0))
                    fillPath.closeSubpath()
                    ctx.fill(fillPath, with: .color(iPadStudioTheme.yellowCTA.opacity(0.28)))
                }

                let foW = min(activeW * 0.48, CGFloat(fadeOutFrac) * size.width)
                if foW > 2 {
                    let curve = vm.editState.audio.fadeOutCurve
                    var fillPath = Path()
                    fillPath.move(to: CGPoint(x: eX - foW, y: 0))
                    for i in 1...20 {
                        let f = Double(i) / 20.0
                        let g = CGFloat(curve.gain(at: 1.0 - f))
                        fillPath.addLine(to: CGPoint(x: (eX - foW) + foW * CGFloat(f), y: size.height * (1.0 - g)))
                    }
                    fillPath.addLine(to: CGPoint(x: eX, y: 0))
                    fillPath.closeSubpath()
                    ctx.fill(fillPath, with: .color(iPadStudioTheme.yellowCTA.opacity(0.28)))
                }

                let px = CGFloat(playFrac) * size.width
                ctx.fill(Path(CGRect(x: px - 0.8, y: 0, width: 1.6, height: size.height)), with: .color(premierePlayhead))
            }
            .frame(height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onTapGesture { vm.selectedTab = .audio }
        }
    }

    // MARK: - Right 390pt Touch Inspector Sidebar

    private var rightInspector: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(vm.selectedTab.rawValue.uppercased())
                    .font(.system(size: 12, weight: .bold))
                    .tracking(0.8)
                    .foregroundColor(theme.textSecondary)
                Spacer()
                if vm.selectedTab == .adjust {
                    Button("Auto") { vm.editState.applyAutoLight() }
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(theme.surface)
                        .clipShape(Capsule())
                        .disabled(vm.source == nil)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    switch vm.selectedTab {
                    case .adjust: adjustTab
                    case .crop: cropTab
                    case .audio: audioTab
                    case .export: exportTab
                    }
                }
                .padding(14)
            }
            .scrollIndicators(.hidden)

            if vm.selectedTab == .adjust {
                Button("Anpassungen zurücksetzen") {
                    vm.editState.resetVisualEdits()
                }
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(theme.textPrimary.opacity(0.9))
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(!vm.editState.hasVisualEdits)
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
                .padding(.top, 4)
            }
        }
        .frame(width: 390)
        .background(theme.chrome)
    }

    // MARK: - Adjust Tab Sections

    private var adjustTab: some View {
        VStack(spacing: 12) {
            iPadDisclosureSection(
                isExpanded: $vm.openFilter,
                icon: "camera.filters",
                title: "Filter",
                theme: theme,
                onReset: {
                    vm.editState.filterPreset = .original
                    vm.editState.filterIntensity = 1.0
                }
            ) {
                VStack(spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(FilterPreset.allCases) { preset in
                                let sel = (vm.editState.filterPreset == preset)
                                Button { vm.editState.filterPreset = preset } label: {
                                    VStack(spacing: 5) {
                                        Group {
                                            if let img = vm.filterThumbnails[preset] {
                                                Image(uiImage: img).resizable().aspectRatio(contentMode: .fill)
                                            } else {
                                                Rectangle().fill(theme.surfaceRaised)
                                            }
                                        }
                                        .frame(width: 66, height: 66)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(sel ? iPadStudioTheme.yellowCTA : theme.hairline, lineWidth: sel ? 2.5 : 1)
                                        )
                                        Text(preset.shortLabel)
                                            .font(.system(size: 11, weight: sel ? .semibold : .regular))
                                            .foregroundColor(sel ? iPadStudioTheme.appleBlue : theme.textSecondary)
                                    }
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)

                    if vm.editState.filterPreset != .original {
                        iPadSlider("Filter-Intensität", value: $vm.editState.filterIntensity, range: 0...1, def: 1.0, theme: theme, fmt: "%.0f%%", scale: 100)
                    }
                }
            }
            .padding(14)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            iPadDisclosureSection(isExpanded: $vm.openLight, icon: "sun.max", title: "Licht", theme: theme, onReset: { vm.editState.resetLight() }) {
                VStack(spacing: 10) {
                    iPadSlider("Helligkeit", value: $vm.editState.brightness, range: -0.4...0.4, def: 0.0, theme: theme, fmt: "%+.2f")
                    iPadSlider("Belichtung", value: $vm.editState.exposure, range: -1.5...1.5, def: 0.0, theme: theme, fmt: "%+.2f EV")
                    iPadSlider("Kontrast", value: $vm.editState.contrast, range: 0.6...1.6, def: 1.0, theme: theme, fmt: "%.2f")
                    iPadSlider("Lichter", value: $vm.editState.highlights, range: 0.2...1.5, def: 1.0, theme: theme, fmt: "%.2f")
                    iPadSlider("Schatten", value: $vm.editState.shadows, range: -0.4...0.7, def: 0.0, theme: theme, fmt: "%+.2f")
                    iPadSlider("Schwarzpunkt", value: $vm.editState.blackPoint, range: 0...0.35, def: 0.0, theme: theme, fmt: "%.2f")
                }
            }
            .padding(14)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            iPadDisclosureSection(isExpanded: $vm.openColor, icon: "paintpalette", title: "Farbe", theme: theme, onReset: { vm.editState.resetColor() }) {
                VStack(spacing: 10) {
                    iPadSlider("Sättigung", value: $vm.editState.saturation, range: 0...2.0, def: 1.0, theme: theme, fmt: "%.2f")
                    iPadSlider("Dynamik", value: $vm.editState.vibrance, range: -1.0...1.0, def: 0.0, theme: theme, fmt: "%+.2f")
                    iPadSlider("Wärme", value: $vm.editState.warmth, range: -1.0...1.0, def: 0.0, theme: theme, fmt: "%+.2f")
                    iPadSlider("Tönung", value: $vm.editState.tint, range: -45...45, def: 0.0, theme: theme, fmt: "%+.0f")
                }
            }
            .padding(14)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            iPadDisclosureSection(isExpanded: $vm.openBW, icon: "circle.lefthalf.filled", title: "Schwarzweiß & Silbertöne", theme: theme, onReset: { vm.editState.resetBW() }) {
                VStack(spacing: 10) {
                    iPadSlider("S/W-Anteil", value: $vm.editState.bwMixIntensity, range: 0...1, def: 0.0, theme: theme, fmt: "%.0f%%", scale: 100)
                    iPadSlider("Silbertöne / Weiß", value: $vm.editState.silverTone, range: 0...1, def: 0.0, theme: theme, fmt: "%.0f%%", scale: 100)
                }
            }
            .padding(14)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            iPadDisclosureSection(isExpanded: $vm.openDetails, icon: "sparkles", title: "Details", theme: theme, onReset: { vm.editState.resetDetails() }) {
                VStack(spacing: 10) {
                    iPadSlider("Schärfe", value: $vm.editState.sharpness, range: 0...1.5, def: 0.0, theme: theme, fmt: "%.2f")
                    iPadSlider("Vignette", value: $vm.editState.vignette, range: 0...1.5, def: 0.0, theme: theme, fmt: "%.2f")
                }
            }
            .padding(14)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: - Crop & Frame Picker Tab

    private var cropTab: some View {
        let crop = vm.activeCropTransform()
        return VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Anwendungsbereich")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(theme.textSecondary)
                HStack(spacing: 4) {
                    let isGlobal = !vm.isEditingFrameGroup
                    Button { vm.clearFrameSelection() } label: {
                        Text("Alle Frames")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(isGlobal ? .white : theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(isGlobal ? iPadStudioTheme.appleBlue : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    let selCount = vm.selectedFrameIndices.count
                    let targetFrame = vm.primaryPreviewFrameForEdit ?? vm.currentFrameIndex
                    let scopeLabel = selCount > 1 ? "Einzelne Frames (\(selCount))" : "Einzelne Frames"
                    Button { vm.enterPerFrameScope(defaultFrame: targetFrame) } label: {
                        Text(scopeLabel)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(!isGlobal ? .white : theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(!isGlobal ? iPadStudioTheme.appleBlue : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .disabled(vm.frameItems.isEmpty)
                }
                .padding(4)
                .background(theme.surfaceRaised)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .padding(14)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Seitenverhältnis")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Button("Zurücksetzen") { vm.resetActiveCrop() }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.textSecondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                    ForEach(AspectRatioPreset.allCases) { ratio in
                        let active = (crop.aspectPreset == ratio)
                        Button { vm.updateActiveCrop { $0.aspectPreset = ratio } } label: {
                            Text(ratio.rawValue)
                                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                                .foregroundColor(active ? .white : theme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(active ? iPadStudioTheme.appleBlue : theme.surfaceRaised)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
                iPadSlider("Ausschnitt (Zoom)", value: Binding(get: { crop.zoom }, set: { v in vm.updateActiveCrop { $0.zoom = v } }), range: 1...3, def: 1.0, theme: theme, fmt: "%.2fx")
                iPadSlider("Drehen", value: Binding(get: { crop.rotationDeg }, set: { v in vm.updateActiveCrop { $0.rotationDeg = v } }), range: -45...45, def: 0.0, theme: theme, fmt: "%+.1f°")
                iPadSlider("Blickwinkel Horizontal", value: Binding(get: { crop.tiltX }, set: { v in vm.updateActiveCrop { $0.tiltX = v } }), range: -30...30, def: 0.0, theme: theme, fmt: "%+.0f°")
                iPadSlider("Blickwinkel Vertikal", value: Binding(get: { crop.tiltY }, set: { v in vm.updateActiveCrop { $0.tiltY = v } }), range: -30...30, def: 0.0, theme: theme, fmt: "%+.0f°")
            }
            .padding(14)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            if vm.cropScopeIsPerFrame {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Label("Frames (\(vm.displayedFrameItems.count)/\(vm.frameItems.count))", systemImage: "film.stack")
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        Button { vm.showOnlySelectedFrames.toggle() } label: {
                            Text("Auswahl")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(vm.showOnlySelectedFrames ? .white : theme.textPrimary)
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .background(vm.showOnlySelectedFrames ? iPadStudioTheme.appleBlue : theme.surfaceRaised)
                                .clipShape(Capsule())
                        }
                        .disabled(vm.selectedFrameIndices.isEmpty && !vm.showOnlySelectedFrames)
                    }

                    ScrollView(showsIndicators: false) {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(vm.displayedFrameItems) { item in
                                let ov = vm.editState.frameOverrides[item.id]
                                let isDel = ov?.isDeleted ?? false
                                let isInGroup = vm.selectedFrameIndices.contains(item.id)
                                let isMain = (vm.selectedFrameIndex == item.id)

                                VStack(spacing: 0) {
                                    ZStack(alignment: .topLeading) {
                                        if let img = item.thumbnail {
                                            Image(uiImage: img)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(height: 98)
                                                .clipped()
                                                .opacity(isDel ? 0.28 : 1.0)
                                        }
                                        HStack {
                                            Text("#\(item.id + 1)")
                                                .font(.system(size: 10, weight: .bold))
                                                .monospacedDigit()
                                                .foregroundColor(.white)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 3)
                                                .background(Color.black.opacity(0.68))
                                                .clipShape(Capsule())
                                            Spacer()
                                            Image(systemName: isInGroup ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 15))
                                                .foregroundColor(isInGroup ? iPadStudioTheme.appleBlue : .white)
                                        }
                                        .padding(6)
                                    }
                                    HStack(spacing: 4) {
                                        Button { vm.setPreviewFrame(item.id) } label: {
                                            Image(systemName: isMain ? "eye.fill" : "eye")
                                                .font(.system(size: 13))
                                                .foregroundColor(isMain ? iPadStudioTheme.yellowCTA : theme.textSecondary)
                                                .frame(maxWidth: .infinity, minHeight: 36)
                                                .contentShape(Rectangle())
                                        }
                                        Button { vm.toggleDeleteFrame(item.id) } label: {
                                            Image(systemName: isDel ? "arrow.uturn.backward" : "trash")
                                                .font(.system(size: 13))
                                                .foregroundColor(isDel ? iPadStudioTheme.yellowCTA : .red)
                                                .frame(maxWidth: .infinity, minHeight: 36)
                                                .contentShape(Rectangle())
                                        }
                                    }
                                    .background(isInGroup ? iPadStudioTheme.appleBlue.opacity(0.24) : theme.surfaceRaised)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(isMain ? iPadStudioTheme.yellowCTA : (isInGroup ? iPadStudioTheme.appleBlue : Color.clear), lineWidth: 2)
                                )
                                .onTapGesture { vm.toggleFrameSelection(item.id) }
                            }
                        }
                    }
                    .frame(height: 290)
                    .scrollIndicators(.hidden)
                }
                .padding(14)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    // MARK: - Audio Tab

    private var audioTab: some View {
        let maxDur = max(0.2, vm.durationSeconds)
        return VStack(spacing: 12) {
            if !vm.hasAudio {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Keine Audiospur vorhanden", systemImage: "speaker.slash")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("Nur Videos mit Tonspur unterstützen Audio-Cuts und Fades.")
                        .font(.system(size: 12))
                        .foregroundColor(theme.textSecondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Audio im Live Photo behalten", isOn: $vm.editState.audio.includeAudio)
                        .font(.system(size: 13.5, weight: .semibold))
                    iPadSlider("Lautstärke", value: $vm.editState.audio.volume, range: 0...2.0, def: 1.0, theme: theme, fmt: "%.0f%%", scale: 100)
                        .disabled(!vm.editState.audio.includeAudio)
                }
                .padding(14)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 12) {
                    Label("Audio-Fades & Kurven", systemImage: "waveform.path.ecg")
                        .font(.system(size: 13.5, weight: .semibold))
                    iPadSlider("Fade-In", value: $vm.editState.audio.fadeInSec, range: 0...2.5, def: 0.0, theme: theme, fmt: "%.2fs")
                    curveRow("Fade-In Kurve", selection: $vm.editState.audio.fadeInCurve)
                    iPadSlider("Fade-Out", value: $vm.editState.audio.fadeOutSec, range: 0...2.5, def: 0.0, theme: theme, fmt: "%.2fs")
                    curveRow("Fade-Out Kurve", selection: $vm.editState.audio.fadeOutCurve)
                }
                .padding(14)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .disabled(!vm.editState.audio.includeAudio)

                Button("Audio zurücksetzen") { vm.editState.audio.reset(duration: maxDur) }
                    .font(.system(size: 13.5, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func curveRow(_ title: String, selection: Binding<FadeCurveType>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(theme.textSecondary)
            HStack(spacing: 6) {
                ForEach(FadeCurveType.allCases) { curve in
                    let sel = (selection.wrappedValue == curve)
                    Button { selection.wrappedValue = curve } label: {
                        Text(curve.rawValue)
                            .font(.system(size: 11.5, weight: sel ? .semibold : .medium))
                            .foregroundColor(sel ? .white : theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(sel ? iPadStudioTheme.appleBlue : theme.surfaceRaised)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - Export Tab

    private var exportTab: some View {
        let resCases = ResolutionPreset.availableCases(include8K: vm.appSettings.enableForced8K)
        let maxResIdx = Double(max(0, resCases.count - 1))
        let maxBitrate: Double = vm.editState.resolution == .k8 ? 60.0 : 35.0
        let pStatus = vm.exportPlatformStatus

        return VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Größe (Auflösung)")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Text("\(vm.editState.resolution.label) (\(Int(vm.targetResolutionSize.width))×\(Int(vm.targetResolutionSize.height)))")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundColor(theme.textSecondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(min(vm.editState.resolution.rawValue, resCases.count - 1)) },
                        set: { idx in
                            let i = max(0, min(resCases.count - 1, Int(idx.rounded())))
                            vm.editState.resolution = resCases[i]
                        }
                    ),
                    in: 0...maxResIdx,
                    step: 1
                )
                .tint(iPadStudioTheme.appleBlue)

                if let mismatch = vm.resolutionMismatchMessage {
                    Text(mismatch)
                        .font(.system(size: 11))
                        .foregroundColor(.orange)
                }
            }
            .padding(14)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Qualität (Bitrate)")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Text(String(format: "%.0f Mbps • ~%.1f MB", vm.editState.bitrateMbps, vm.estimatedMovSizeMB))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundColor(pStatus?.needsOptimization == true ? .orange : theme.textSecondary)
                }
                Slider(
                    value: Binding(
                        get: { min(maxBitrate, vm.editState.bitrateMbps) },
                        set: { vm.editState.bitrateMbps = $0 }
                    ),
                    in: 1...maxBitrate,
                    step: 1
                )
                .tint(iPadStudioTheme.appleBlue)

                if let st = pStatus {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(st.message)
                            .font(.system(size: 11))
                            .foregroundColor(st.needsOptimization ? .orange : .green)
                        if st.needsOptimization {
                            Button("Für \(vm.appSettings.exportPlatform.rawValue) optimieren") { vm.applyPlatformOptimalExport() }
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(iPadStudioTheme.yellowCTA)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }
            .padding(14)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Button { vm.importDirectlyToApplePhotos() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "livephoto")
                    Text("In Apple Fotos speichern")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundColor(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(iPadStudioTheme.yellowCTA)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .disabled(vm.source == nil || vm.isExporting)

            if let shareURL = vm.exportedPVTShareURL {
                ShareLink(item: shareURL) {
                    Label("Live Photo (.pvt) teilen / AirDrop", systemImage: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            } else {
                Button { vm.preparePVTForSharing() } label: {
                    Label(".pvt Datei für AirDrop erzeugen", systemImage: "doc.badge.plus")
                        .font(.system(size: 14, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(vm.source == nil || vm.isExporting)
            }

            if vm.isExporting {
                ProgressView(value: vm.exportProgress)
                    .tint(iPadStudioTheme.yellowCTA)
            }

            if let msg = vm.statusMessage {
                Text(msg)
                    .font(.system(size: 12))
                    .foregroundColor(vm.isErrorStatus ? .red : .green)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background((vm.isErrorStatus ? Color.red : Color.green).opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}

private struct iPadDisclosureSection<Content: View>: View {
    @Binding var isExpanded: Bool
    let icon: String
    let title: String
    let theme: iPadStudioTheme
    var onReset: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.92)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(theme.textSecondary)
                            .frame(width: 16)
                        Image(systemName: icon)
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(title)
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                    }
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }

                if let onReset {
                    Button(action: onReset) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(theme.textSecondary)
                            .frame(width: 34, height: 34)
                            .background(theme.surfaceRaised.opacity(0.8))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            if isExpanded {
                content().padding(.top, 10)
            }
        }
    }
}

private struct iPadSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultVal: Double
    let theme: iPadStudioTheme
    let fmt: String
    var scale: Double = 1.0

    init(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, def: Double, theme: iPadStudioTheme, fmt: String = "%.2f", scale: Double = 1.0) {
        self.label = label
        self._value = value
        self.range = range
        self.defaultVal = def
        self.theme = theme
        self.fmt = fmt
        self.scale = scale
    }

    var body: some View {
        let isModified = abs(value - defaultVal) > 0.001
        VStack(spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 12.5, weight: isModified ? .medium : .regular))
                Spacer()
                Text(String(format: fmt, value * scale))
                    .font(.system(size: 11.5, weight: isModified ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundColor(isModified ? iPadStudioTheme.appleBlue : theme.textSecondary)
            }
            Slider(value: $value, in: range)
                .tint(isModified ? iPadStudioTheme.appleBlue : theme.textSecondary)
        }
    }
}

private struct iPadSettingsSheetView: View {
    @ObservedObject var vm: iOSMediaViewModel
    let theme: iPadStudioTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Einstellungen", systemImage: "gearshape.fill")
                    .font(.system(size: 19, weight: .bold))
                Spacer()
                Button {
                    vm.showSettingsSheet = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(theme.textPrimary.opacity(0.85))
                        .frame(width: 44, height: 44)
                        .background(theme.surface)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(theme.hairline, lineWidth: 1))
                }
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Erscheinungsbild (Hell / Dunkel)")
                            .font(.system(size: 13.5, weight: .semibold))
                        HStack(spacing: 8) {
                            ForEach(AppAppearanceMode.allCases) { mode in
                                let sel = (vm.appSettings.appearance == mode)
                                Button { vm.appSettings.appearance = mode } label: {
                                    Text(mode.rawValue)
                                        .font(.system(size: 13, weight: sel ? .semibold : .medium))
                                        .foregroundColor(sel ? .white : theme.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .background(sel ? iPadStudioTheme.appleBlue : theme.surfaceRaised)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Export-Intention (Zielplattform)")
                            .font(.system(size: 13.5, weight: .semibold))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                            ForEach(ExportPlatformTarget.allCases) { target in
                                let sel = (vm.appSettings.exportPlatform == target)
                                Button { vm.appSettings.exportPlatform = target } label: {
                                    Text(target.rawValue)
                                        .font(.system(size: 12.5, weight: sel ? .semibold : .medium))
                                        .foregroundColor(sel ? .white : theme.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .background(sel ? iPadStudioTheme.appleBlue : theme.surfaceRaised)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                        }
                        Text(vm.appSettings.exportPlatform.summaryText)
                            .font(.system(size: 12))
                            .foregroundColor(theme.textSecondary)
                    }
                    .padding(16)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("8K-Export aktivieren (bis 4320p)", isOn: $vm.appSettings.enableForced8K)
                            .font(.system(size: 13.5))
                        Toggle("Auflösungshinweis anzeigen", isOn: $vm.appSettings.showResolutionMismatchHint)
                            .font(.system(size: 13.5))
                        Toggle("Audio Links / Rechts getrennt anzeigen", isOn: $vm.appSettings.showStereoWaveformLR)
                            .font(.system(size: 13.5))
                    }
                    .padding(16)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Datenschutz & Info")
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer()
                            Text("Version 2.3")
                                .font(.system(size: 11.5))
                                .monospacedDigit()
                                .foregroundColor(theme.textSecondary)
                        }
                        Text("100 % Offline auf deinem iPad — alle Videos, Fotos und Live Photos bleiben lokal auf deinem Gerät. Keine Datenerfassung, kein Tracking.")
                            .font(.system(size: 12))
                            .foregroundColor(theme.textSecondary)
                    }
                    .padding(16)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(24)
        .frame(width: 580, height: 700)
        .background(theme.chrome)
        .foregroundColor(theme.textPrimary)
        .preferredColorScheme(vm.appSettings.appearance.colorScheme)
    }
}

private final class iPadPlayerLayerHostView: UIView {
    let playerLayer = AVPlayerLayer()
    private var readyObs: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = UIColor.clear.cgColor
        playerLayer.opacity = 0.0
        layer.addSublayer(playerLayer)

        readyObs = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            let ready = layer.isReadyForDisplay
            DispatchQueue.main.async {
                guard let self else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.playerLayer.opacity = ready ? 1.0 : 0.0
                CATransaction.commit()
            }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
}

private struct iPadPlayerSurfaceView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> iPadPlayerLayerHostView {
        let v = iPadPlayerLayerHostView()
        v.playerLayer.player = player
        return v
    }

    func updateUIView(_ uiView: iPadPlayerLayerHostView, context: Context) {
        if uiView.playerLayer.player !== player {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            uiView.playerLayer.opacity = uiView.playerLayer.isReadyForDisplay ? 1.0 : 0.0
            uiView.playerLayer.player = player
            CATransaction.commit()
        }
    }
}
