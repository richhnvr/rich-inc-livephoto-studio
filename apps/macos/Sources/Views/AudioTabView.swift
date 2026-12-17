import LivePhotoCore
import SwiftUI

struct AudioTabView: View {
    @ObservedObject var vm: MediaViewModel
    let theme: StudioTheme

    var body: some View {
        let maxDur = max(0.2, vm.durationSeconds)
        return VStack(alignment: .leading, spacing: 10) {
            if !vm.hasAudio {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Keine Audiospur vorhanden", systemImage: "speaker.slash")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Nur Videos mit Tonspur unterstützen Audio-Cuts und Fades.")
                        .font(.system(size: 11))
                        .foregroundColor(theme.textSecondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Audio im Live Photo behalten", isOn: vm.editBinding(\.audio.includeAudio, coalesceUndo: false))
                        .toggleStyle(.switch)
                        .font(.system(size: 12, weight: .semibold))

                    InspectorSlider(label: "Lautstärke", value: vm.editBinding(\.audio.volume), range: 0.0...2.0, defaultVal: 1.0, theme: theme, format: "%.0f%%", scale: 100)
                        .disabled(!vm.editState.audio.includeAudio)
                }
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    Label("Audio-Cut (Trim)", systemImage: "scissors")
                        .font(.system(size: 12, weight: .semibold))

                    let startBinding = Binding<Double>(
                        get: { vm.editState.audio.cutStartSec },
                        set: { newVal in
                            vm.recordUndoCheckpoint(coalesce: true)
                            let endLim = vm.editState.audio.cutEndSec > 0 ? vm.editState.audio.cutEndSec : maxDur
                            vm.editState.audio.cutStartSec = min(newVal, max(0.0, endLim - 0.1))
                            vm.onEditStateChanged()
                        }
                    )
                    let endBinding = Binding<Double>(
                        get: { vm.editState.audio.cutEndSec > 0 ? vm.editState.audio.cutEndSec : maxDur },
                        set: { newVal in
                            vm.recordUndoCheckpoint(coalesce: true)
                            vm.editState.audio.cutEndSec = max(newVal, min(maxDur, vm.editState.audio.cutStartSec + 0.1))
                            vm.onEditStateChanged()
                        }
                    )
                    InspectorSlider(label: "Start-Cut", value: startBinding, range: 0.0...max(0.1, maxDur - 0.1), defaultVal: 0.0, theme: theme, format: "%.2fs")
                    InspectorSlider(label: "Ende-Cut", value: endBinding, range: 0.1...maxDur, defaultVal: maxDur, theme: theme, format: "%.2fs")
                }
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(!vm.editState.audio.includeAudio)

                VStack(alignment: .leading, spacing: 10) {
                    Label("Audio-Fades", systemImage: "waveform.path.ecg")
                        .font(.system(size: 12, weight: .semibold))

                    InspectorSlider(label: "Fade-In", value: vm.editBinding(\.audio.fadeInSec), range: 0.0...2.5, defaultVal: 0.0, theme: theme, format: "%.2fs")
                    fadeCurvePicker(title: "Fade-In Kurve", selection: vm.editBinding(\.audio.fadeInCurve, coalesceUndo: false))

                    InspectorSlider(label: "Fade-Out", value: vm.editBinding(\.audio.fadeOutSec), range: 0.0...2.5, defaultVal: 0.0, theme: theme, format: "%.2fs")
                    fadeCurvePicker(title: "Fade-Out Kurve", selection: vm.editBinding(\.audio.fadeOutCurve, coalesceUndo: false))
                }
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(!vm.editState.audio.includeAudio)

                Button("Audio zurücksetzen") {
                    vm.recordUndoCheckpoint()
                    vm.editState.audio.reset(duration: maxDur)
                    vm.onEditStateChanged()
                }
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
                .buttonStyle(StudioPlainButtonStyle())
            }
        }
        .opacity(vm.source == nil ? 0.52 : 1.0)
        .disabled(vm.source == nil)
    }

    private func fadeCurvePicker(title: String, selection: Binding<FadeCurveType>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10))
                .foregroundColor(theme.textSecondary)
            HStack(spacing: 4) {
                ForEach(FadeCurveType.allCases) { curve in
                    let sel = (selection.wrappedValue == curve)
                    Button {
                        selection.wrappedValue = curve
                    } label: {
                        Text(curve.rawValue)
                            .font(.system(size: 10, weight: sel ? .semibold : .medium))
                            .foregroundColor(sel ? .white : theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(sel ? StudioTheme.appleBlue : theme.surfaceRaised)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
