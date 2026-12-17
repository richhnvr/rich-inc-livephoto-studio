import LivePhotoCore
import SwiftUI

struct AITabView: View {
    @ObservedObject var vm: MediaViewModel
    let theme: StudioTheme

    private var isVideoSource: Bool {
        if case .video = vm.source { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(!vm.appSettings.videoAIInstalled ? Color.gray : (vm.aiAvailable ? Color.green : Color.orange))
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(!vm.appSettings.videoAIInstalled ? "Video-KI deaktiviert" : (vm.aiAvailable ? "KI-Engine bereit" : "KI-Werkzeuge nicht gefunden"))
                        .font(.system(size: 11, weight: .semibold))
                    Text(vm.appSettings.videoAIInstalled
                         ? "Profil: \(vm.appSettings.aiProfile.rawValue) • \(vm.appSettings.ramTier.rawValue) (max. \(vm.effectiveMaxAISafeFPS) fps)"
                         : "In den Einstellungen aktivierbar")
                        .font(.system(size: 10))
                        .foregroundColor(theme.textSecondary)
                }
                Spacer()
                Button("Profil") {
                    vm.showSettingsSheet = true
                }
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(theme.textPrimary.opacity(0.08))
                .clipShape(Capsule())
                .contentShape(Rectangle())
                .buttonStyle(.plain)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Bewegungsunschärfe reduzieren (OIS-Deblur)", isOn: $vm.aiSettings.enableDeblur)
                        .toggleStyle(.switch)
                        .font(.system(size: 12, weight: .semibold))

                    Text("Analysiert jeden Frame auf Linsen-Verwacklung und rekonstruiert Schärfe lokal per RL-TV Entfaltung.")
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.textSecondary)

                    if vm.aiSettings.enableDeblur {
                        HStack(spacing: 4) {
                            ForEach(DeblurStrength.allCases) { s in
                                let sel = (vm.aiSettings.deblurStrength == s)
                                Button {
                                    vm.aiSettings.deblurStrength = s
                                } label: {
                                    Text(s.rawValue)
                                        .font(.system(size: 11, weight: sel ? .semibold : .medium))
                                        .foregroundColor(sel ? .white : theme.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(sel ? StudioTheme.appleBlue : theme.textPrimary.opacity(0.06))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Flüssigere Bewegung (KI 60–240 fps)", isOn: $vm.aiSettings.enableInterpolate)
                        .toggleStyle(.switch)
                        .font(.system(size: 12, weight: .semibold))

                    Text("Erkennt echte Bewegungsframes und erzeugt flüssige Zwischenbilder komplett lokal per RIFE v4.26 auf Metal GPU.")
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.textSecondary)

                    if vm.aiSettings.enableInterpolate {
                        let maxFPS = vm.effectiveMaxAISafeFPS
                        HStack(spacing: 6) {
                            ForEach([30, 60], id: \.self) { fps in
                                let sel = (!vm.aiSettings.useCustomFPS && vm.aiSettings.targetFPS == fps)
                                Button {
                                    vm.aiSettings.useCustomFPS = false
                                    vm.aiSettings.targetFPS = fps
                                } label: {
                                    Text("\(fps) fps")
                                        .font(.system(size: 11, weight: sel ? .semibold : .medium))
                                        .foregroundColor(sel ? .white : theme.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(sel ? StudioTheme.appleBlue : theme.textPrimary.opacity(0.06))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }

                            let customSel = vm.aiSettings.useCustomFPS
                            Button {
                                vm.aiSettings.useCustomFPS = true
                                if vm.aiSettings.customTargetFPS > maxFPS {
                                    vm.aiSettings.customTargetFPS = maxFPS
                                }
                            } label: {
                                Text("Frei")
                                    .font(.system(size: 11, weight: customSel ? .semibold : .medium))
                                    .foregroundColor(customSel ? .white : theme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(customSel ? StudioTheme.appleBlue : theme.textPrimary.opacity(0.06))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        if vm.aiSettings.useCustomFPS {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Ziel-Framerate")
                                        .font(.system(size: 11))
                                        .foregroundColor(theme.textPrimary.opacity(0.84))
                                    Spacer()
                                    Text("\(vm.effectiveTargetInterpolationFPS) fps (max. \(maxFPS))")
                                        .font(.system(size: 10, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundColor(StudioTheme.appleBlue)
                                }
                                Slider(
                                    value: Binding(
                                        get: { Double(vm.effectiveTargetInterpolationFPS) },
                                        set: { val in
                                            vm.aiSettings.customTargetFPS = max(24, min(maxFPS, Int(val.rounded())))
                                        }
                                    ),
                                    in: 24...Double(max(30, maxFPS)),
                                    step: 1
                                )
                                .controlSize(.small)
                                .tint(StudioTheme.appleBlue)
                            }
                            .padding(.top, 2)
                        }
                    }
                }
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                if !isVideoSource && vm.source != nil {
                    Text("Hinweis: Video-KI benötigt ein geladenes Video (.mov / .mp4).")
                        .font(.system(size: 10.5))
                        .foregroundColor(.orange)
                        .padding(.horizontal, 4)
                }

                if vm.aiRunning {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: vm.aiProgress)
                            .tint(StudioTheme.yellowCTA)
                        Text(vm.aiStatusText)
                            .font(.system(size: 11))
                        Button {
                            vm.cancelAIPipeline()
                        } label: {
                            Text("Abbrechen")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(theme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(Color.red.opacity(0.28))
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Button {
                        vm.runAIPipeline()
                    } label: {
                        HStack {
                            Image(systemName: "wand.and.stars")
                            Text("Video-KI starten")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(StudioTheme.yellowCTA)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(StudioPlainButtonStyle())
                    .disabled(!vm.aiAvailable || !isVideoSource || (!vm.aiSettings.enableDeblur && !vm.aiSettings.enableInterpolate))

                    if vm.originalBackupURL != nil {
                        Button {
                            vm.restoreOriginalBeforeAI()
                        } label: {
                            Text("Originalvideo wiederherstellen")
                                .font(.system(size: 11, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(theme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .opacity(vm.appSettings.videoAIInstalled ? 1.0 : 0.36)
            .disabled(!vm.appSettings.videoAIInstalled)
            .allowsHitTesting(vm.appSettings.videoAIInstalled)

            Divider().overlay(theme.hairline)

            stemSplitterSection
        }
    }

    private var stemSplitterSection: some View {
        let isInstalled = vm.appSettings.audioStemAIInstalled
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Audio Stem-Splitter (Studio)", systemImage: "person.wave.2.fill")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if !isInstalled {
                    Text("Deaktiviert")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(theme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.textPrimary.opacity(0.08))
                        .clipShape(Capsule())
                }
            }

            Text("Trennt lokal Hauptperson, Nebenstimmen & Hintergrundmusik — inkl. Störgeräusch-Filter.")
                .font(.system(size: 10.5))
                .foregroundColor(theme.textSecondary)

            if vm.stemRunning {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: vm.stemProgress)
                        .tint(StudioTheme.appleBlue)
                    Text(vm.stemStatusText)
                        .font(.system(size: 11))
                    Button {
                        vm.cancelStemProcess()
                    } label: {
                        Text("Abbrechen")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Color.red.opacity(0.28))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Button {
                    vm.runStemSplit()
                } label: {
                    HStack {
                        Image(systemName: "waveform.badge.magnifyingglass")
                        Text(vm.stemsReadyForCurrentSource ? "Audio erneut zerlegen" : "Audio in Stems zerlegen")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(StudioTheme.appleBlue)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(StudioPlainButtonStyle())
                .disabled(!vm.stemAvailable || !isVideoSource || !vm.hasAudio)
            }

            if vm.stemsReadyForCurrentSource && !vm.stemRunning && isInstalled {
                HStack(spacing: 4) {
                    Button("Hauptperson") { vm.stemMix.applyOnlyLeadPerson() }
                        .font(.system(size: 10, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(theme.textPrimary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                    Button("Entrauschen") { vm.stemMix.applyRemoveNoiseAndBg() }
                        .font(.system(size: 10, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(theme.textPrimary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                    Button("Instrumental") { vm.stemMix.applyInstrumental() }
                        .font(.system(size: 10, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(theme.textPrimary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                    Button("Reset") { vm.stemMix.reset() }
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(theme.textPrimary.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                }

                stemChannelRow(title: "Hauptperson", icon: "person.fill", chKey: "lead", gain: $vm.stemMix.leadGain, muted: $vm.stemMix.leadMuted)
                stemChannelRow(title: "Nebenstimmen / Raum", icon: "person.2.fill", chKey: "bg", gain: $vm.stemMix.bgVoicesGain, muted: $vm.stemMix.bgVoicesMuted)
                stemChannelRow(title: "Musik / Sonstiges", icon: "music.note", chKey: "other", gain: $vm.stemMix.otherGain, muted: $vm.stemMix.otherMuted)

                InspectorSlider(label: "Störgeräusch-Entfernung", value: $vm.stemMix.denoiseAmount, range: 0.0...1.0, defaultVal: 0.0, theme: theme, format: "%.0f%%", scale: 100)

                Button {
                    vm.applyStemMixToVideo()
                } label: {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Stem-Mix & Rauschfilter anwenden")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(StudioTheme.appleBlue)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if !vm.stemStatusText.isEmpty && !vm.stemRunning {
                let isAdopted = vm.stemStatusText.contains("übernommen")
                if isAdopted {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                        Text(vm.stemStatusText)
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundColor(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.green.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    Text(vm.stemStatusText)
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.textSecondary)
                }
            }
        }
        .padding(12)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .opacity(isInstalled ? 1.0 : 0.36)
        .disabled(!isInstalled)
        .allowsHitTesting(isInstalled)
    }

    private func stemChannelRow(title: String, icon: String, chKey: String, gain: Binding<Double>, muted: Binding<Bool>) -> some View {
        let isSolo = (vm.stemMix.soloChannel == chKey)
        let hasOtherSolo = (vm.stemMix.soloChannel != nil && !isSolo)
        let isMuted = muted.wrappedValue
        let isInactive = isMuted || hasOtherSolo
        let eff = vm.stemMix.effectiveGain(for: chKey)
        let iconColor: Color = isSolo ? .orange : (isInactive ? theme.textSecondary : StudioTheme.appleBlue)

        return VStack(spacing: 4) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 10))
                        .foregroundColor(iconColor)
                    Text(title)
                        .font(.system(size: 11, weight: isSolo ? .semibold : .medium))
                        .foregroundColor(isSolo ? .orange : theme.textPrimary)
                    Spacer()
                    Text(String(format: "%.0f%%", eff * 100))
                        .font(.system(size: 10, weight: isSolo ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundColor(isSolo ? .orange : theme.textSecondary)
                }
                .opacity(isInactive ? 0.38 : 1.0)

                Button {
                    vm.stemMix.toggleSolo(chKey)
                } label: {
                    Text("S")
                        .font(.system(size: 9.5, weight: .bold))
                        .frame(width: 24, height: 24)
                        .background(isSolo ? Color.orange : theme.textPrimary.opacity(0.08))
                        .foregroundColor(isSolo ? .white : theme.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(isMuted && !isSolo ? 0.5 : 1.0)
                .accessibilityLabel("\(title) Solo")

                Button {
                    muted.wrappedValue.toggle()
                } label: {
                    Text("M")
                        .font(.system(size: 9.5, weight: .bold))
                        .frame(width: 24, height: 24)
                        .background(isMuted ? Color.red.opacity(0.85) : theme.textPrimary.opacity(0.08))
                        .foregroundColor(isMuted ? .white : theme.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title) Stummschalten")
            }

            Slider(value: gain, in: 0.0...2.0)
                .controlSize(.mini)
                .tint(isSolo ? .orange : (isInactive ? Color.gray.opacity(0.35) : StudioTheme.appleBlue))
                .saturation(isInactive ? 0.0 : 1.0)
                .opacity(isInactive ? 0.32 : 1.0)
        }
        .padding(.vertical, 2)
    }
}
