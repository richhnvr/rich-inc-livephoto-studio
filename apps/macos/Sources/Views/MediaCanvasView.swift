import LivePhotoCore
import SwiftUI

struct MediaCanvasView: View {
    @ObservedObject var vm: MediaViewModel
    @ObservedObject var playback: PlaybackProgressState
    let theme: StudioTheme

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                theme.canvas

                if vm.source == nil {
                    emptyDropState
                } else {
                    mediaPreviewArea
                }

                if vm.isDropTargeted {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(StudioTheme.appleBlue, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                        .background(StudioTheme.appleBlue.opacity(0.08).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)))
                        .padding(16)
                }

                if let msg = vm.statusMessage {
                    VStack {
                        Spacer()
                        statusBanner(msg, isError: vm.isErrorStatus)
                            .frame(maxWidth: 560)
                            .shadow(color: Color.black.opacity(0.25), radius: 10, y: 4)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 14)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .contentShape(Rectangle())

            if vm.source != nil {
                TimelineScrubberView(vm: vm, playback: playback, theme: theme)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)
                    .padding(.top, 8)
            }
        }
        .background(theme.canvas)
    }

    private var emptyDropState: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(theme.surfaceRaised)
                    .frame(width: 74, height: 74)
                Image(systemName: "livephoto")
                    .font(.system(size: 36, weight: .light))
                    .foregroundColor(theme.textPrimary.opacity(0.85))
            }

            VStack(spacing: 6) {
                Text("Video oder Einzelbilder hierher ziehen")
                    .font(.system(size: 17, weight: .semibold))
                    .tracking(-0.3)
                Text("Unterstützt .MOV / .MP4 Videos, Bildsequenzen (.PNG, .JPG, .HEIC) oder Einfügen per ⌘⇧V")
                    .font(.system(size: 12))
                    .foregroundColor(theme.textSecondary)
            }

            HStack(spacing: 10) {
                Button("Video öffnen…") { vm.openVideoPanel() }
                    .buttonStyle(StudioPillButtonStyle(surface: theme.surfaceRaised))
                Button("Einzelbilder wählen…") { vm.openFramesPanel() }
                    .buttonStyle(StudioPillButtonStyle(surface: theme.surfaceRaised))
                Button("⌘⇧V Einfügen") { vm.pasteFromClipboard() }
                    .buttonStyle(StudioPillButtonStyle(surface: theme.surfaceRaised))
            }
            .padding(.top, 2)

            HStack(spacing: 16) {
                guideStep(num: "1", text: "Video oder Bilder laden")
                guideStep(num: "2", text: "Titelbild & Look wählen")
                guideStep(num: "3", text: "Als Live Photo sichern")
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 44)
        .padding(.vertical, 36)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(theme.surface.opacity(0.75))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(theme.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                )
        )
        .padding(48)
    }

    private func guideStep(num: String, text: String) -> some View {
        HStack(spacing: 6) {
            Text(num)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
                .frame(width: 18, height: 18)
                .background(StudioTheme.appleBlue)
                .clipShape(Circle())
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(theme.textSecondary)
        }
    }

    private var mediaPreviewArea: some View {
        GeometryReader { geo in
            ZStack {
                if let img = (vm.showOriginal ? vm.originalPreviewImage : vm.previewImage) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .opacity(vm.isCurrentFrameDeleted ? 0.35 : 1.0)
                        .frame(width: max(40, geo.size.width - 24), height: max(40, geo.size.height - 24))
                        .scaleEffect(vm.zoom)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .allowsHitTesting(false)
                } else if !playback.isPlaying {
                    ProgressView()
                        .controlSize(.regular)
                }

                if playback.isPlaying, let player = vm.avPlayer {
                    PlayerSurfaceView(player: player)
                        .frame(width: max(40, geo.size.width - 24), height: max(40, geo.size.height - 24))
                        .scaleEffect(vm.zoom)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .allowsHitTesting(false)
                }

                VStack {
                    HStack(spacing: 6) {
                        if vm.showOriginal {
                            overlayBadge("ORIGINAL", bg: Color.black.opacity(0.76))
                        } else {
                            let eff = vm.editState.effectiveState(forFrame: vm.currentFrameIndex)
                            if eff.filterPreset != .original {
                                overlayBadge(eff.filterPreset.shortLabel.uppercased(), bg: Color.black.opacity(0.76))
                            }
                        }

                        if vm.isCurrentFrameDeleted {
                            overlayBadge("FRAME #\(vm.currentFrameIndex + 1) GELÖSCHT", bg: Color.red.opacity(0.85))
                        } else if vm.currentFrameHasOverride {
                            overlayBadge("FRAME #\(vm.currentFrameIndex + 1) ANGEPASST", bg: StudioTheme.appleBlue.opacity(0.85))
                        }

                        if vm.selectedTab == .export && vm.showQualityPreview {
                            overlayBadge("\(vm.editState.resolution.label) • \(Int(vm.editState.bitrateMbps)) Mbps", bg: Color.black.opacity(0.76))
                        }

                        Spacer()
                    }
                    .padding(14)
                    Spacer()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        vm.updatePinchMagnification(value.magnification)
                    }
                    .onEnded { _ in
                        vm.endPinchMagnification()
                    }
            )
        }
    }

    private func overlayBadge(_ text: String, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.6)
            .foregroundColor(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(bg)
            .clipShape(Capsule())
    }

    private func statusBanner(_ msg: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundColor(isError ? .red : .green)
            Text(msg)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(theme.textPrimary)
                .lineLimit(3)
            Spacer(minLength: 4)

            if vm.lastExportedURL != nil {
                Button("Im Finder zeigen") {
                    vm.revealLastExportInFinder()
                }
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(StudioTheme.appleBlue)
                .clipShape(Capsule())
                .buttonStyle(.plain)
            } else if vm.showPhotosPermissionAction {
                Button("Systemeinstellungen") {
                    vm.openPhotosPrivacySettings()
                }
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(StudioTheme.appleBlue)
                .clipShape(Capsule())
                .buttonStyle(.plain)
            }

            Button {
                vm.clearStatusBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(theme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(theme.textPrimary.opacity(0.08))
                    .clipShape(Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Meldung schließen")
            .accessibilityLabel("Meldung schließen")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.surfaceRaised)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder((isError ? Color.red : Color.green).opacity(0.45), lineWidth: 1)
                )
        )
    }
}
