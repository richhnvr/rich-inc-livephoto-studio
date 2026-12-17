import LivePhotoCore
import SwiftUI

struct ExportTabView: View {
    @ObservedObject var vm: MediaViewModel
    let theme: StudioTheme

    var body: some View {
        let resCases = ResolutionPreset.availableCases(include8K: vm.appSettings.enableForced8K)
        let maxResIdx = Double(max(0, resCases.count - 1))
        let maxBitrate: Double = vm.editState.resolution == .k8 ? 60.0 : 35.0

        return VStack(alignment: .leading, spacing: 10) {
            if vm.isFramesSource {
                let fpsBinding = Binding<Double>(
                    get: { vm.editState.sequenceFPS },
                    set: { vm.updateSequenceFPS($0) }
                )
                let summary = vm.sequenceTimelineSummary
                VStack(alignment: .leading, spacing: 6) {
                    InspectorSlider(label: "Sequenz-Framerate", value: fpsBinding, range: 1...60, defaultVal: 24.0, theme: theme, format: "%.0f fps")
                    Text("Gesamt: \(summary.totalFrames) Frames · \(String(format: "%.2f s", summary.totalDurationSec))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(theme.textSecondary)
                }
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Toggle("Live-Qualitätsvorschau anzeigen", isOn: $vm.showQualityPreview)
                .toggleStyle(.switch)
                .font(.system(size: 11.5, weight: .medium))
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Größe (Auflösung)")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("\(vm.editState.resolution.label) (\(Int(vm.targetResolutionSize.width))×\(Int(vm.targetResolutionSize.height)))")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundColor(theme.textSecondary)
                }

                Slider(
                    value: Binding(
                        get: { Double(min(vm.editState.resolution.rawValue, resCases.count - 1)) },
                        set: { idx in
                            let i = max(0, min(resCases.count - 1, Int(idx.rounded())))
                            vm.recordUndoCheckpoint(coalesce: true)
                            vm.editState.resolution = resCases[i]
                            vm.onEditStateChanged()
                        }
                    ),
                    in: 0...maxResIdx,
                    step: 1
                )
                .tint(StudioTheme.appleBlue)

                HStack(spacing: 2) {
                    ForEach(resCases) { preset in
                        let sel = (vm.editState.resolution == preset)
                        Button {
                            vm.recordUndoCheckpoint()
                            vm.editState.resolution = preset
                            vm.onEditStateChanged()
                        } label: {
                            Text(preset.label)
                                .font(.system(size: 9, weight: sel ? .bold : .regular))
                                .foregroundColor(sel ? StudioTheme.appleBlue : theme.textSecondary)
                                .frame(maxWidth: .infinity, minHeight: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let mismatch = vm.resolutionMismatchMessage {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.orange)
                            .padding(.top, 1)
                        Text(mismatch)
                            .font(.system(size: 10.5))
                            .foregroundColor(theme.textPrimary.opacity(0.9))
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(12)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                let pStatus = vm.exportPlatformStatus
                let highlightSize = (pStatus?.needsOptimization == true) || (vm.appSettings.exportPlatform == .general && vm.estimatedMovSizeMB > 28.0)

                HStack {
                    Text("Qualität (Bitrate)")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(String(format: "%.0f Mbps • ~%.1f MB", vm.editState.bitrateMbps, vm.estimatedMovSizeMB))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundColor(highlightSize ? .orange : theme.textSecondary)
                }

                Slider(
                    value: Binding(
                        get: { min(maxBitrate, vm.editState.bitrateMbps) },
                        set: {
                            vm.recordUndoCheckpoint(coalesce: true)
                            vm.editState.bitrateMbps = $0
                            vm.onEditStateChanged()
                        }
                    ),
                    in: 1...maxBitrate,
                    step: 1
                )
                .tint(StudioTheme.appleBlue)

                if let st = pStatus {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: st.needsOptimization ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundColor(st.needsOptimization ? .orange : .green)
                                .padding(.top, 1)
                            Text(st.message)
                                .font(.system(size: 10))
                                .foregroundColor(st.needsOptimization ? .orange.opacity(0.95) : theme.textSecondary)
                        }

                        if st.needsOptimization {
                            Button {
                                vm.applyPlatformOptimalExport()
                            } label: {
                                Text("Für \(vm.appSettings.exportPlatform.rawValue) optimieren")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(.black)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(StudioTheme.yellowCTA)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background((st.needsOptimization ? Color.orange : Color.green).opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else if vm.estimatedMovSizeMB > 28.0 {
                    Text("Hinweis: Datei über 28 MB — längere Uploads können stärker komprimiert werden.")
                        .font(.system(size: 10))
                        .foregroundColor(.orange.opacity(0.95))
                }
            }
            .padding(12)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text("AKTIVE BEARBEITUNGEN")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(theme.textSecondary)
                Text("• Filter: \(vm.editState.filterPreset.label)")
                    .font(.system(size: 11))
                if vm.editState.deletedFrameCount > 0 {
                    Text("• \(vm.editState.deletedFrameCount) Frame(s) entfernt")
                        .font(.system(size: 11))
                }
                if vm.editState.editedFrameCount > 0 {
                    Text("• \(vm.editState.editedFrameCount) Frame(s) individuell angepasst")
                        .font(.system(size: 11))
                }
                if vm.isFramesSource {
                    let customDurations = vm.editState.frameOverrides.values.filter { ($0.holdFrames ?? 1) > 1 }.count
                    let summary = vm.sequenceTimelineSummary
                    Text("• Sequenz: \(summary.totalFrames) Frames (\(String(format: "%.2f s", summary.totalDurationSec)))\(customDurations > 0 ? " • \(customDurations) Bild(er) angepasst" : "")")
                        .font(.system(size: 11))
                }
                if vm.hasAudio && vm.editState.audio.hasEdits {
                    Text("• Audio: \(vm.editState.audio.includeAudio ? String(format: "Fade %.1fs/%.1fs", vm.editState.audio.fadeInSec, vm.editState.audio.fadeOutSec) : "Stumm")")
                        .font(.system(size: 11))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(spacing: 8) {
                Button {
                    vm.exportPVTWithSavePanel()
                } label: {
                    HStack {
                        Image(systemName: "livephoto")
                        Text("Als Live Photo (.pvt) speichern")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(StudioTheme.yellowCTA)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(StudioPlainButtonStyle())
                .disabled(vm.source == nil || vm.isExporting)

                Button {
                    vm.importDirectlyToApplePhotos()
                } label: {
                    HStack {
                        Image(systemName: "photo.on.rectangle")
                        Text("Direkt in Apple Fotos importieren")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(StudioPlainButtonStyle())
                .disabled(vm.source == nil || vm.isExporting)

                Button {
                    vm.exportLoosePairWithPanel()
                } label: {
                    Text("Als .HEIC + .MOV Paar speichern")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(theme.surface.opacity(0.65))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(StudioPlainButtonStyle())
                .disabled(vm.source == nil || vm.isExporting)
            }

            if vm.isExporting {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: vm.exportProgress)
                        .tint(StudioTheme.yellowCTA)
                    HStack {
                        Text(String(format: "Exportiere… %.0f%%", vm.exportProgress * 100))
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundColor(theme.textSecondary)
                        Spacer()
                        Button("Abbrechen") {
                            vm.cancelExport()
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.red.opacity(0.9))
                        .buttonStyle(StudioPlainButtonStyle())
                    }
                }
            }
        }
        .opacity(vm.source == nil ? 0.52 : 1.0)
        .disabled(vm.source == nil)
    }
}
