import AVKit
import SwiftUI

struct StudioDisclosureSection<Content: View>: View {
    @Binding var isExpanded: Bool
    let icon: String
    let title: String
    let theme: StudioTheme
    var onReset: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.92)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(theme.textSecondary)
                            .frame(width: 14)
                        Image(systemName: icon)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(theme.textPrimary)
                        Text(title)
                            .font(.system(size: 12, weight: .semibold))
                            .tracking(-0.15)
                            .foregroundColor(theme.textPrimary)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title) \(isExpanded ? "zuklappen" : "aufklappen")")

                if let onReset {
                    Button(action: onReset) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(theme.textSecondary)
                            .frame(width: 24, height: 24)
                            .background(theme.surfaceRaised.opacity(0.7))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("\(title) zurücksetzen")
                    .accessibilityLabel("\(title) zurücksetzen")
                }
            }

            if isExpanded {
                content()
                    .padding(.top, 8)
            }
        }
    }
}

struct InspectorSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultVal: Double
    let theme: StudioTheme
    var format: String = "%.2f"
    var scale: Double = 1.0

    var body: some View {
        let isModified = abs(value - defaultVal) > 0.001
        VStack(spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 11, weight: isModified ? .medium : .regular))
                    .foregroundColor(theme.textPrimary.opacity(isModified ? 0.96 : 0.80))
                Spacer()
                Text(String(format: format, value * scale))
                    .font(.system(size: 10, weight: isModified ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundColor(isModified ? StudioTheme.appleBlue : theme.textSecondary)
            }
            Slider(value: $value, in: range)
                .controlSize(.small)
                .tint(isModified ? StudioTheme.appleBlue : theme.textSecondary)
                .accessibilityLabel(label)
                .accessibilityValue(String(format: format, value * scale))
                .onTapGesture(count: 2) {
                    value = defaultVal
                }
        }
    }
}

struct StudioPlainButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1.0) : 0.42)
    }
}

struct StudioPillButtonStyle: ButtonStyle {
    let surface: Color
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(surface)
            .clipShape(Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1.0 : 0.42)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

final class PlayerLayerHostView: NSView {
    let playerLayer = AVPlayerLayer()
    private var readyObs: NSKeyValueObservation?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = NSColor.clear.cgColor
        playerLayer.opacity = 0.0
        layer?.addSublayer(playerLayer)

        readyObs = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            let ready = layer.isReadyForDisplay
            Task { @MainActor [weak self] in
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

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
}

struct PlayerSurfaceView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerLayerHostView {
        let v = PlayerLayerHostView()
        v.playerLayer.player = player
        return v
    }

    func updateNSView(_ nsView: PlayerLayerHostView, context: Context) {
        if nsView.playerLayer.player !== player {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            nsView.playerLayer.opacity = nsView.playerLayer.isReadyForDisplay ? 1.0 : 0.0
            nsView.playerLayer.player = player
            CATransaction.commit()
        }
    }
}
