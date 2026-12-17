import LivePhotoCore
import SwiftUI

struct TimelineScrubberView: View {
    @ObservedObject var vm: MediaViewModel
    @ObservedObject var playback: PlaybackProgressState
    let theme: StudioTheme

    var body: some View {
        VStack(spacing: 6) {
            appleClipPreviewBar
            if vm.hasAudio && (vm.selectedTab == .adjust || vm.selectedTab == .audio) {
                audioTimelineBar
            }
        }
    }

    private var appleClipPreviewBar: some View {
        HStack(spacing: 0) {
            Button {
                vm.togglePlayback()
            } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 52, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudioPlainButtonStyle())
            .help("Live-Vorschau abspielen (Leertaste)")
            .accessibilityLabel(playback.isPlaying ? "Wiedergabe pausieren" : "Live-Vorschau abspielen")

            Rectangle()
                .fill(Color.white.opacity(0.18))
                .frame(width: 1, height: 34)

            Button {
                vm.stepKeyFrame(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.92))
                    .frame(width: 26, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudioPlainButtonStyle())
            .disabled(vm.source == nil)
            .help("1 Frame zurück (←)")
            .accessibilityLabel("Vorheriger Frame")

            GeometryReader { geo in
                let barW = max(geo.size.width, 40)
                let norm = vm.durationSeconds > 0 ? min(1.0, max(0.0, vm.keyTimeSeconds / vm.durationSeconds)) : 0.5
                let playheadX = norm * max(0, barW - 6)

                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        if vm.filmstripThumbnails.isEmpty {
                            Rectangle().fill(Color.white.opacity(0.08))
                        } else {
                            ForEach(Array(vm.filmstripThumbnails.enumerated()), id: \.offset) { _, thumb in
                                Image(nsImage: thumb)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(maxWidth: .infinity, maxHeight: 38)
                                    .clipped()
                            }
                        }
                    }
                    .frame(height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 5))

                    if let hTime = playback.hoverTime, vm.durationSeconds > 0 {
                        let hx = min(1.0, max(0.0, hTime / vm.durationSeconds)) * barW
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(StudioTheme.yellowCTA.opacity(0.92))
                            .frame(width: 3, height: 40)
                            .offset(x: max(0, min(barW - 3, hx - 1.5)))
                            .allowsHitTesting(false)
                    }

                    // Key Photo (Schlüsselfoto) Playhead Bar
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(Color.white)
                        .frame(width: 5, height: 42)
                        .shadow(color: .black.opacity(0.45), radius: 2, x: 0, y: 1)
                        .offset(x: playheadX)
                        .allowsHitTesting(false)
                }
                .frame(height: 48)
                .contentShape(Rectangle())
                .help("Klicken oder ziehen, um das Live Photo Schlüsselfoto (Titelbild) zu wählen")
                .accessibilityElement()
                .accessibilityLabel("Schlüsselfoto-Zeitstrahl")
                .accessibilityValue(String(format: "%.2f von %.2f Sekunden", vm.keyTimeSeconds, vm.durationSeconds))
                .accessibilityAdjustableAction { dir in
                    vm.stepKeyFrame(by: dir == .increment ? 1 : -1)
                }
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc):
                        let frac = min(1.0, max(0.0, loc.x / barW))
                        vm.hoverScrub(to: frac * vm.durationSeconds)
                    case .ended:
                        vm.hoverScrub(to: nil)
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            let frac = min(1.0, max(0.0, val.location.x / barW))
                            vm.hoverTime = nil
                            vm.scrubKeyTime(to: frac * vm.durationSeconds)
                        }
                )
            }
            .frame(height: 48)

            Button {
                vm.stepKeyFrame(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.92))
                    .frame(width: 26, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudioPlainButtonStyle())
            .disabled(vm.source == nil)
            .help("1 Frame vor (→)")
            .accessibilityLabel("Nächster Frame")

            VStack(alignment: .trailing, spacing: 0) {
                Text(String(format: "%.1fs", vm.durationSeconds))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(.white.opacity(0.92))
                Text("Titelbild")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.65))
            }
            .padding(.trailing, 12)
            .frame(width: 58, alignment: .trailing)
        }
        .frame(height: 48)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(theme.appleClipBarBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        )
    }

    private var audioTimelineBar: some View {
        let premiereMint = Color(red: 0.19, green: 0.90, blue: 0.61)
        let premiereHeaderBg = Color(red: 0.09, green: 0.36, blue: 0.27)
        let premiereTealBg = Color(red: 0.08, green: 0.34, blue: 0.25)
        let premierePlayhead = Color(red: 0.22, green: 0.62, blue: 1.0)
        let amberGrid = Color(red: 0.88, green: 0.56, blue: 0.18)

        let dur = max(vm.durationSeconds, 0.1)
        let cutStart = max(0.0, min(dur, vm.editState.audio.cutStartSec))
        let rawEnd = vm.editState.audio.cutEndSec > cutStart ? min(dur, vm.editState.audio.cutEndSec) : dur
        let startFrac = cutStart / dur
        let endFrac = rawEnd / dur
        let fadeInFrac = min(0.48, vm.editState.audio.fadeInSec / dur)
        let fadeOutFrac = min(0.48, vm.editState.audio.fadeOutSec / dur)
        let playFrac = min(1.0, max(0.0, (playback.hoverTime ?? vm.keyTimeSeconds) / dur))
        let clipName = vm.source?.displayName ?? "Audio.wav"
        let isMuted = !vm.editState.audio.includeAudio

        return HStack(spacing: 10) {
            Button {
                vm.recordUndoCheckpoint()
                vm.editState.audio.includeAudio.toggle()
                vm.onEditStateChanged()
            } label: {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 13))
                    .foregroundColor(isMuted ? .red.opacity(0.85) : theme.textPrimary)
                    .frame(width: 52, height: 68)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(StudioPlainButtonStyle())
            .help("Audio ein / aus")
            .accessibilityLabel(isMuted ? "Audio aktivieren" : "Audio stummschalten")

            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text("fx")
                        .font(.system(size: 8.5, weight: .bold, design: .serif))
                        .italic()
                        .foregroundColor(.black)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(isMuted ? Color.gray : premiereMint.opacity(0.95))
                        .clipShape(RoundedRectangle(cornerRadius: 2))

                    Text(clipName)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)

                    if abs(vm.editState.audio.volume - 1.0) > 0.02 || isMuted {
                        Text(isMuted ? "STUMM" : "\(Int((vm.editState.audio.volume * 100).rounded()))%")
                            .font(.system(size: 8.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(.black)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(isMuted ? Color.red.opacity(0.85) : StudioTheme.yellowCTA)
                            .clipShape(Capsule())
                    }

                    Spacer()

                    Text(String(format: "00:00:%02d.%d", Int(dur), Int((dur.truncatingRemainder(dividingBy: 1)) * 10)))
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundColor(.white.opacity(0.9))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(isMuted ? Color(white: 0.25) : premiereHeaderBg)

                Canvas { ctx, size in
                    let fullRect = CGRect(origin: .zero, size: size)
                    ctx.fill(Path(fullRect), with: .color(isMuted ? Color(white: 0.15) : premiereTealBg))

                    let peaksL = vm.audioWaveformLeft.isEmpty ? Array(repeating: Float(0.32), count: 140) : vm.audioWaveformLeft
                    let peaksR = vm.audioWaveformRight.isEmpty ? peaksL : vm.audioWaveformRight
                    let gain = CGFloat(isMuted ? 0.0 : max(0.0, vm.editState.audio.volume))

                    func drawChannelBars(peaks: [Float], in rect: CGRect, baseColor: Color) {
                        var normalPath = Path()
                        var clipCapPath = Path()
                        let n = peaks.count
                        guard n > 0 else { return }
                        let stepW = rect.width / CGFloat(n)
                        let w = max(1.0, stepW * 0.92)
                        for i in 0..<n {
                            let x = rect.minX + CGFloat(i) * stepW
                            let scaled = CGFloat(peaks[i]) * gain
                            let clampedNorm = min(1.05, max(0.0, scaled))
                            let h = gain <= 0.005 ? 1.5 : max(1.5, clampedNorm * rect.height * 0.90)
                            normalPath.addRect(CGRect(x: x, y: rect.maxY - h, width: w, height: h))
                            if scaled > 1.0 && !isMuted {
                                clipCapPath.addRect(CGRect(x: x, y: rect.maxY - h, width: w, height: min(2.5, h)))
                            }
                        }
                        ctx.fill(normalPath, with: .color(baseColor))
                        if !clipCapPath.isEmpty {
                            ctx.fill(clipCapPath, with: .color(Color.orange))
                        }
                    }

                    let waveColor = isMuted ? Color.white.opacity(0.22) : premiereMint

                    if vm.appSettings.showStereoWaveformLR {
                        let midY = size.height * 0.5
                        let topRect = CGRect(x: 0, y: 0, width: size.width, height: max(4, midY - 0.5))
                        let botRect = CGRect(x: 0, y: midY + 0.5, width: size.width, height: max(4, size.height - midY - 0.5))

                        for f in [0.25, 0.5, 0.75] {
                            var gTop = Path()
                            gTop.move(to: CGPoint(x: 0, y: topRect.maxY - topRect.height * CGFloat(f)))
                            gTop.addLine(to: CGPoint(x: size.width, y: topRect.maxY - topRect.height * CGFloat(f)))
                            ctx.stroke(gTop, with: .color(amberGrid.opacity(0.24)), style: StrokeStyle(lineWidth: 0.7, dash: [4, 4]))

                            var gBot = Path()
                            gBot.move(to: CGPoint(x: 0, y: botRect.maxY - botRect.height * CGFloat(f)))
                            gBot.addLine(to: CGPoint(x: size.width, y: botRect.maxY - botRect.height * CGFloat(f)))
                            ctx.stroke(gBot, with: .color(amberGrid.opacity(0.24)), style: StrokeStyle(lineWidth: 0.7, dash: [4, 4]))
                        }

                        drawChannelBars(peaks: peaksL, in: topRect, baseColor: waveColor)
                        drawChannelBars(peaks: peaksR, in: botRect, baseColor: waveColor)

                        var divider = Path()
                        divider.move(to: CGPoint(x: 0, y: midY))
                        divider.addLine(to: CGPoint(x: size.width, y: midY))
                        ctx.stroke(divider, with: .color(Color.white.opacity(0.65)), lineWidth: 1)

                        for (lbl, rect) in [("L", topRect), ("R", botRect)] {
                            let tagRect = CGRect(x: 5, y: rect.maxY - 14, width: 12, height: 12)
                            ctx.fill(RoundedRectangle(cornerRadius: 2).path(in: tagRect), with: .color(Color.black.opacity(0.55)))
                            ctx.draw(Text(lbl).font(.system(size: 7.5, weight: .bold)).foregroundColor(.white), at: CGPoint(x: tagRect.midX, y: tagRect.midY))
                        }
                    } else {
                        for f in [0.25, 0.5, 0.75] {
                            var gLine = Path()
                            gLine.move(to: CGPoint(x: 0, y: fullRect.maxY - fullRect.height * CGFloat(f)))
                            gLine.addLine(to: CGPoint(x: size.width, y: fullRect.maxY - fullRect.height * CGFloat(f)))
                            ctx.stroke(gLine, with: .color(amberGrid.opacity(0.24)), style: StrokeStyle(lineWidth: 0.7, dash: [4, 4]))
                        }

                        let monoCombined = zip(peaksL, peaksR).map { max($0, $1) }
                        drawChannelBars(peaks: monoCombined, in: fullRect, baseColor: waveColor)
                    }

                    let sX = CGFloat(startFrac) * size.width
                    let eX = CGFloat(endFrac) * size.width
                    let activeW = max(0, eX - sX)

                    if sX > 1 {
                        ctx.fill(Path(CGRect(x: 0, y: 0, width: sX, height: size.height)), with: .color(Color.black.opacity(0.55)))
                    }
                    if size.width - eX > 1 {
                        ctx.fill(Path(CGRect(x: eX, y: 0, width: size.width - eX, height: size.height)), with: .color(Color.black.opacity(0.55)))
                    }

                    let fiW = min(activeW * 0.48, CGFloat(fadeInFrac) * size.width)
                    if fiW > 2 {
                        let curve = vm.editState.audio.fadeInCurve
                        let steps = 24
                        var fillPath = Path()
                        var slope = Path()
                        slope.move(to: CGPoint(x: sX, y: size.height))
                        fillPath.move(to: CGPoint(x: sX, y: size.height))
                        for i in 1...steps {
                            let f = Double(i) / Double(steps)
                            let g = CGFloat(curve.gain(at: f))
                            let pt = CGPoint(x: sX + fiW * CGFloat(f), y: size.height * (1.0 - g))
                            slope.addLine(to: pt)
                            fillPath.addLine(to: pt)
                        }
                        fillPath.addLine(to: CGPoint(x: sX, y: 0))
                        fillPath.closeSubpath()
                        ctx.fill(fillPath, with: .color(StudioTheme.yellowCTA.opacity(0.24)))
                        ctx.stroke(slope, with: .color(StudioTheme.yellowCTA.opacity(0.95)), lineWidth: 1.6)
                    }

                    let foW = min(activeW * 0.48, CGFloat(fadeOutFrac) * size.width)
                    if foW > 2 {
                        let curve = vm.editState.audio.fadeOutCurve
                        let steps = 24
                        var fillPath = Path()
                        var slope = Path()
                        let startPt = CGPoint(x: eX - foW, y: 0)
                        slope.move(to: startPt)
                        fillPath.move(to: startPt)
                        for i in 1...steps {
                            let f = Double(i) / Double(steps)
                            let g = CGFloat(curve.gain(at: 1.0 - f))
                            let pt = CGPoint(x: (eX - foW) + foW * CGFloat(f), y: size.height * (1.0 - g))
                            slope.addLine(to: pt)
                            fillPath.addLine(to: pt)
                        }
                        fillPath.addLine(to: CGPoint(x: eX, y: 0))
                        fillPath.closeSubpath()
                        ctx.fill(fillPath, with: .color(StudioTheme.yellowCTA.opacity(0.24)))
                        ctx.stroke(slope, with: .color(StudioTheme.yellowCTA.opacity(0.95)), lineWidth: 1.6)
                    }

                    let px = CGFloat(playFrac) * size.width
                    var needle = Path()
                    needle.move(to: CGPoint(x: px, y: 0))
                    needle.addLine(to: CGPoint(x: px, y: size.height))
                    ctx.stroke(needle, with: .color(premierePlayhead), lineWidth: 1.6)
                    ctx.fill(RoundedRectangle(cornerRadius: 1.5).path(in: CGRect(x: px - 3.5, y: 0, width: 7, height: 5)), with: .color(premierePlayhead))
                }
            }
            .frame(height: 68)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(theme.hairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                vm.selectedTab = .audio
            }
            .accessibilityElement()
            .accessibilityLabel("Audio-Wellenform im Inspector öffnen")
            .accessibilityAddTraits(.isButton)
        }
    }
}
