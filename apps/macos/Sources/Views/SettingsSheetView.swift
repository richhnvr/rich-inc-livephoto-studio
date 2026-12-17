import LivePhotoCore
import SwiftUI

struct SettingsSheetView: View {
    @ObservedObject var vm: MediaViewModel
    @ObservedObject var updateManager: AppUpdateManager
    let theme: StudioTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Einstellungen", systemImage: "gearshape.fill")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button {
                    vm.showSettingsSheet = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(theme.textPrimary.opacity(0.85))
                        .frame(width: 34, height: 34)
                        .background(theme.surface)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(theme.hairline, lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("Schließen (Esc)")
                .accessibilityLabel("Einstellungen schließen")
            }

            Divider().overlay(theme.hairline)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Erscheinungsbild (Hell / Dunkel)")
                            .font(.system(size: 12, weight: .semibold))
                        HStack(spacing: 6) {
                            ForEach(AppAppearanceMode.allCases) { mode in
                                let sel = (vm.appSettings.appearance == mode)
                                Button {
                                    vm.appSettings.appearance = mode
                                } label: {
                                    Text(mode.rawValue)
                                        .font(.system(size: 12, weight: sel ? .semibold : .medium))
                                        .foregroundColor(sel ? .white : theme.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(sel ? StudioTheme.appleBlue : theme.surfaceRaised)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(14)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Lokales KI-Profil")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Text("100% Lokal auf diesem Mac")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.green)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.green.opacity(0.14))
                                .clipShape(Capsule())
                        }

                        HStack(spacing: 6) {
                            ForEach(AIProfileMode.allCases) { prof in
                                let sel = (vm.appSettings.aiProfile == prof)
                                Button {
                                    vm.appSettings.aiProfile = prof
                                } label: {
                                    Text(prof.rawValue)
                                        .font(.system(size: 12, weight: sel ? .semibold : .medium))
                                        .foregroundColor(sel ? .white : theme.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(sel ? StudioTheme.appleBlue : theme.surfaceRaised)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Text(vm.appSettings.aiProfile.descriptionText)
                            .font(.system(size: 10.5))
                            .foregroundColor(theme.textSecondary)
                    }
                    .padding(14)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("System-RAM & KI-Optimierung")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Text("Erkannt: \(RAMTier.detectedSystemGB) GB")
                                .font(.system(size: 10, weight: .semibold))
                                .monospacedDigit()
                                .foregroundColor(StudioTheme.appleBlue)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(StudioTheme.appleBlue.opacity(0.14))
                                .clipShape(Capsule())
                        }

                        HStack(spacing: 4) {
                            ForEach(RAMTier.allCases) { tier in
                                let sel = (vm.appSettings.ramTier == tier)
                                Button {
                                    vm.appSettings.ramTier = tier
                                } label: {
                                    Text(tier.rawValue)
                                        .font(.system(size: 10.5, weight: sel ? .semibold : .medium))
                                        .foregroundColor(sel ? .white : theme.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(sel ? StudioTheme.appleBlue : theme.surfaceRaised)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Text(vm.appSettings.ramTier.optimizationSummary)
                            .font(.system(size: 10.5))
                            .foregroundColor(theme.textSecondary)
                    }
                    .padding(14)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("KI-Module (Prüfen / Deaktivieren)")
                            .font(.system(size: 12, weight: .semibold))

                        aiModuleRow(
                            title: "Video-KI (OIS Lens-Blur & RIFE)",
                            subtitle: "Frame-Interpolation bis 240 fps & Bewegungsunschärfe",
                            isInstalled: vm.appSettings.videoAIInstalled,
                            onInstall: { vm.installVideoAI() },
                            onUninstall: { vm.pendingAIUninstallTarget = "video" }
                        )

                        aiModuleRow(
                            title: "Audio Stem-Splitter (Demucs & Denoise)",
                            subtitle: "Stimmen- & Hintergrundtrennung inkl. Rauschfilter",
                            isInstalled: vm.appSettings.audioStemAIInstalled,
                            onInstall: { vm.installAudioStemAI() },
                            onUninstall: { vm.pendingAIUninstallTarget = "stem" }
                        )

                        if vm.aiInstallerBusy || !vm.aiInstallerStatus.isEmpty {
                            HStack(spacing: 6) {
                                if vm.aiInstallerBusy {
                                    ProgressView().controlSize(.small)
                                }
                                Text(vm.aiInstallerStatus)
                                    .font(.system(size: 10.5))
                                    .foregroundColor(theme.textSecondary)
                            }
                        }
                    }
                    .padding(14)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Export-Intention (Zielplattform)")
                            .font(.system(size: 12, weight: .semibold))

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], spacing: 6) {
                            ForEach(ExportPlatformTarget.allCases) { target in
                                let sel = (vm.appSettings.exportPlatform == target)
                                Button {
                                    vm.appSettings.exportPlatform = target
                                } label: {
                                    Text(target.rawValue)
                                        .font(.system(size: 11, weight: sel ? .semibold : .medium))
                                        .foregroundColor(sel ? .white : theme.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(sel ? StudioTheme.appleBlue : theme.surfaceRaised)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Text(vm.appSettings.exportPlatform.summaryText)
                            .font(.system(size: 10.5))
                            .foregroundColor(theme.textSecondary)
                    }
                    .padding(14)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Export, Auflösung & Audio")
                            .font(.system(size: 12, weight: .semibold))

                        Toggle("8K-Export erzwingen aktivieren (bis 4320p)", isOn: $vm.appSettings.enableForced8K)
                            .toggleStyle(.switch)
                            .font(.system(size: 12))

                        Toggle("Hinweis anzeigen, wenn Export-Auflösung vom Original abweicht", isOn: $vm.appSettings.showResolutionMismatchHint)
                            .toggleStyle(.switch)
                            .font(.system(size: 12))

                        Toggle("Audio Links / Rechts getrennt anzeigen (L / R)", isOn: $vm.appSettings.showStereoWaveformLR)
                            .toggleStyle(.switch)
                            .font(.system(size: 12))
                    }
                    .padding(14)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    updateCard

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Datenschutz & Diagnose")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Text("Version \(updateManager.currentVersion) (\(updateManager.buildNumber))")
                                .font(.system(size: 10.5))
                                .monospacedDigit()
                                .foregroundColor(theme.textSecondary)
                        }
                        Text("100 % lokale Verarbeitung auf diesem Mac — es werden keine Fotos, Videos, Audiodaten oder Nutzungsstatistiken erhoben. Eine Internetverbindung entsteht nur, wenn du aktiv nach Updates suchst.")
                            .font(.system(size: 10.5))
                            .foregroundColor(theme.textSecondary)

                        HStack(spacing: 8) {
                            Button("Diagnose-Log im Finder zeigen") {
                                DiagnosticsLogger.shared.openLogsInFinder()
                            }
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(theme.surfaceRaised)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .buttonStyle(.plain)

                            Button("Quellcode auf GitHub (MIT)") {
                                NSWorkspace.shared.open(updateManager.repositoryWebURL)
                            }
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(theme.surfaceRaised)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .background(theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(24)
        .frame(width: 520, height: 660)
        .background(theme.chrome)
        .foregroundColor(theme.textPrimary)
        .preferredColorScheme(vm.appSettings.appearance.colorScheme)
        .confirmationDialog(
            "KI-Modul deaktivieren & Cache löschen?",
            isPresented: Binding(
                get: { vm.pendingAIUninstallTarget != nil },
                set: { if !$0 { vm.pendingAIUninstallTarget = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Deaktivieren & Cache löschen", role: .destructive) {
                if vm.pendingAIUninstallTarget == "video" {
                    vm.uninstallVideoAI()
                } else if vm.pendingAIUninstallTarget == "stem" {
                    vm.uninstallAudioStemAI()
                }
                vm.pendingAIUninstallTarget = nil
            }
            Button("Abbrechen", role: .cancel) {
                vm.pendingAIUninstallTarget = nil
            }
        } message: {
            Text("Dadurch werden die zwischengespeicherten KI-Ausgabedateien auf diesem Mac entfernt.")
        }
    }

    private var updateCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Software-Update", systemImage: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("v\(updateManager.currentVersion)")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(StudioTheme.appleBlue)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(StudioTheme.appleBlue.opacity(0.14))
                    .clipShape(Capsule())
            }

            switch updateManager.state {
            case .idle:
                Text("Prüft GitHub Releases auf neue Versionen, verifiziert SHA-256 & Signatur und aktualisiert die App direkt.")
                    .font(.system(size: 10.5))
                    .foregroundColor(theme.textSecondary)

            case .checking:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Suche nach neuen Updates…")
                        .font(.system(size: 11))
                        .foregroundColor(theme.textSecondary)
                }

            case .upToDate:
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("LivePhoto Studio \(updateManager.currentVersion) ist auf dem neuesten Stand.")
                        .font(.system(size: 11, weight: .medium))
                }

            case .available(let release):
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .foregroundColor(StudioTheme.appleBlue)
                        Text("Neue Version \(release.tagName) verfügbar!")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    if !release.notes.isEmpty {
                        Text(release.notes)
                            .font(.system(size: 10.5))
                            .foregroundColor(theme.textSecondary)
                            .lineLimit(4)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.surfaceRaised)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }

            case .downloading(let progress, let status):
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress)
                        .tint(StudioTheme.appleBlue)
                    Text(status)
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.textSecondary)
                }

            case .installing(let status):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(status)
                        .font(.system(size: 11))
                        .foregroundColor(theme.textSecondary)
                }

            case .failed(let message):
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                        .font(.system(size: 11))
                    Text(message)
                        .font(.system(size: 10.5))
                        .foregroundColor(theme.textSecondary)
                }
            }

            HStack(spacing: 8) {
                if let release = updateManager.state.availableRelease {
                    Button {
                        updateManager.installAvailableUpdate()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("Jetzt aktualisieren (\(release.version.description))")
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(StudioTheme.appleBlue)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button("Release ansehen") {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(theme.surfaceRaised)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .buttonStyle(.plain)
                } else if updateManager.state.isBusy {
                    Button("Abbrechen") {
                        updateManager.cancelActiveOperation()
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.red)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .buttonStyle(.plain)
                } else {
                    Button {
                        updateManager.checkForUpdates(userInitiated: true)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text("Nach Updates suchen")
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(StudioTheme.appleBlue)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button("Releases öffnen") {
                        NSWorkspace.shared.open(updateManager.releasesPageURL)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(theme.surfaceRaised)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .buttonStyle(.plain)
                }
            }

            Toggle("Beim Start automatisch nach Updates suchen", isOn: $updateManager.autoCheckEnabled)
                .toggleStyle(.switch)
                .font(.system(size: 11.5))
        }
        .padding(14)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func aiModuleRow(title: String, subtitle: String, isInstalled: Bool, onInstall: @escaping () -> Void, onUninstall: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(isInstalled ? "Aktiv" : "Inaktiv")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(isInstalled ? .green : theme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background((isInstalled ? Color.green : theme.textPrimary).opacity(0.12))
                        .clipShape(Capsule())
                }
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(theme.textSecondary)
            }
            Spacer()
            if isInstalled {
                Button {
                    onUninstall()
                } label: {
                    Text("Deaktivieren")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.red)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.red.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(vm.aiInstallerBusy)
            } else {
                Button {
                    onInstall()
                } label: {
                    Text("Prüfen & Aktivieren")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(StudioTheme.appleBlue)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(vm.aiInstallerBusy)
            }
        }
        .padding(10)
        .background(theme.surfaceRaised)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
