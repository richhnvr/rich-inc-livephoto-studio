import LivePhotoCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var vm: MediaViewModel
    @ObservedObject var updateManager: AppUpdateManager
    @Environment(\.colorScheme) private var colorScheme

    init(vm: MediaViewModel) {
        self.vm = vm
        self._updateManager = ObservedObject(wrappedValue: vm.updateManager)
    }

    private var theme: StudioTheme {
        switch vm.appSettings.appearance {
        case .dark: return StudioTheme(isDark: true)
        case .light: return StudioTheme(isDark: false)
        case .system: return StudioTheme(isDark: colorScheme == .dark)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
                .zIndex(10)
            Rectangle().fill(theme.hairline).frame(height: 1)

            HSplitView {
                MediaCanvasView(vm: vm, playback: vm.playback, theme: theme)
                    .frame(minWidth: 620, maxWidth: .infinity, maxHeight: .infinity)
                rightInspector
                    .frame(minWidth: 320, idealWidth: 356, maxWidth: 460, maxHeight: .infinity)
            }
        }
        .background(theme.canvas)
        .foregroundColor(theme.textPrimary)
        .preferredColorScheme(vm.appSettings.appearance.colorScheme)
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $vm.isDropTargeted) { providers in
            vm.handleDrop(providers: providers)
        }
        .sheet(isPresented: $vm.showSettingsSheet) {
            SettingsSheetView(vm: vm, updateManager: updateManager, theme: theme)
        }
        .confirmationDialog(
            "Visuelle Anpassungen zurücksetzen?",
            isPresented: $vm.showResetConfirm,
            titleVisibility: .visible
        ) {
            Button("Zurücksetzen", role: .destructive) {
                vm.performResetVisualEdits()
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Alle Filter, Farb- und Beschnitt-Änderungen werden zurückgesetzt (über ⌘Z rückgängig machbar).")
        }
    }

    private var topToolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Button {
                    vm.showOriginal.toggle()
                } label: {
                    Image(systemName: "rectangle.lefthalf.inset.filled")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 28, height: 28)
                        .background(vm.showOriginal ? StudioTheme.appleBlue : theme.surface)
                        .foregroundColor(vm.showOriginal ? .white : theme.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(StudioPlainButtonStyle())
                .help("Vorher / Nachher vergleichen (\\)")
                .accessibilityLabel("Vorher und Nachher vergleichen")
                .disabled(vm.source == nil)

                Button {
                    vm.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 28)
                        .background(theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(StudioPlainButtonStyle())
                .disabled(!vm.canUndo)
                .help("Rückgängig (⌘Z)")
                .accessibilityLabel("Rückgängig")

                Button {
                    vm.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 28)
                        .background(theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(StudioPlainButtonStyle())
                .disabled(!vm.canRedo)
                .help("Wiederholen (⇧⌘Z)")
                .accessibilityLabel("Wiederholen")

                Button("Reset") {
                    vm.showResetConfirm = true
                }
                .buttonStyle(StudioPillButtonStyle(surface: theme.surface))
                .disabled(!vm.editState.hasVisualEdits)
                .help("Visuelle Anpassungen zurücksetzen (⌘R)")

                HStack(spacing: 2) {
                    Button {
                        vm.zoomOut()
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 24, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(StudioPlainButtonStyle())
                    .help("Verkleinern (⌘-)")
                    .accessibilityLabel("Auszoomen")
                    .disabled(vm.source == nil || vm.zoom <= 0.51)

                    Slider(value: $vm.zoom, in: 0.5...4.0)
                        .frame(width: 56)
                        .tint(StudioTheme.appleBlue)
                        .disabled(vm.source == nil)
                        .accessibilityLabel("Arbeitszoom")

                    Button {
                        vm.zoomIn()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 24, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(StudioPlainButtonStyle())
                    .help("Vergrößern (⌘+)")
                    .accessibilityLabel("Einzoomen")
                    .disabled(vm.source == nil || vm.zoom >= 3.99)

                    Button {
                        vm.resetZoom()
                    } label: {
                        Text("\(Int((vm.zoom * 100).rounded()))%")
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .foregroundColor(abs(vm.zoom - 1.0) > 0.02 ? StudioTheme.appleBlue : theme.textSecondary)
                            .frame(width: 36, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(StudioPlainButtonStyle())
                    .help("Zoom zurücksetzen (⌘0)")
                    .accessibilityLabel("Zoom auf 100 Prozent zurücksetzen")
                    .disabled(vm.source == nil)
                }
                .padding(.horizontal, 4)
                .background(theme.surface)
                .clipShape(Capsule())
            }

            Spacer(minLength: 4)

            HStack(spacing: 2) {
                ForEach(InspectorTab.allCases) { tab in
                    let isSel = (vm.selectedTab == tab)
                    Button {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.9)) {
                            vm.selectedTab = tab
                        }
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 11.5, weight: isSel ? .semibold : .medium))
                            .tracking(-0.1)
                            .foregroundColor(isSel ? theme.textPrimary : theme.textSecondary)
                            .frame(minWidth: 74, minHeight: 28)
                            .background(
                                Capsule()
                                    .fill(isSel ? theme.activeTabFill : Color.white.opacity(0.001))
                                    .shadow(color: (!theme.isDark && isSel) ? Color.black.opacity(0.08) : .clear, radius: 2, y: 1)
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(theme.surface)
            .clipShape(Capsule())

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                Menu {
                    Button("Video öffnen… (⌘O)") { vm.openVideoPanel() }
                    Button("Einzelbilder / Frames öffnen… (⇧⌘O)") { vm.openFramesPanel() }
                    if vm.isFramesSource {
                        Button("Weitere Bilder zur Sequenz hinzufügen…") { vm.appendFramesPanel() }
                    }
                    Divider()
                    Button("Aus Zwischenablage einfügen (⌘⇧V)") { vm.pasteFromClipboard() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.square.on.square")
                        Text("Laden")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(theme.surface)
                    .clipShape(Capsule())
                    .contentShape(Capsule())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Medien laden")

                Button {
                    vm.selectedTab = .export
                    vm.exportPVTWithSavePanel()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "livephoto")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Export")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(StudioTheme.yellowCTA)
                    .clipShape(Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(StudioPlainButtonStyle())
                .disabled(vm.source == nil || vm.isExporting)
                .help("Als Apple Live Photo (.pvt) exportieren (⌘E)")

                if let release = updateManager.state.availableRelease {
                    Button {
                        vm.showSettingsSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Update \(release.version.description)")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(StudioTheme.appleBlue)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(StudioPlainButtonStyle())
                    .help("Neue Version \(release.tagName) verfügbar — zum Aktualisieren klicken")
                    .accessibilityLabel("Update verfügbar: Version \(release.version.description)")
                } else {
                    Button {
                        vm.showSettingsSheet = true
                        updateManager.checkForUpdates(userInitiated: true)
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 30, height: 30)
                            .background(theme.surface)
                            .clipShape(Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(StudioPlainButtonStyle())
                    .help("Nach Updates suchen")
                    .accessibilityLabel("Nach Updates suchen")
                }

                Button {
                    vm.showSettingsSheet = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13))
                        .frame(width: 30, height: 30)
                        .background(theme.surface)
                        .clipShape(Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(StudioPlainButtonStyle())
                .help("Einstellungen (⌘,)")
                .accessibilityLabel("Einstellungen öffnen")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
        .background(theme.chrome)
    }

    private var rightInspector: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(vm.selectedTab.rawValue.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.8)
                    .foregroundColor(theme.textSecondary)
                if vm.selectedTab == .ai {
                    Text("100% Lokal")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(.green)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.14))
                        .clipShape(Capsule())
                }
                Spacer()
                if vm.selectedTab == .adjust {
                    Button("Auto") {
                        vm.recordUndoCheckpoint()
                        vm.editState.applyAutoLight()
                        vm.onEditStateChanged()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(theme.surface)
                    .clipShape(Capsule())
                    .contentShape(Capsule())
                    .buttonStyle(StudioPlainButtonStyle())
                    .disabled(vm.source == nil)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    switch vm.selectedTab {
                    case .adjust:
                        AdjustTabView(vm: vm, theme: theme)
                    case .crop:
                        CropAndFramesTabView(vm: vm, theme: theme)
                    case .audio:
                        AudioTabView(vm: vm, theme: theme)
                    case .ai:
                        AITabView(vm: vm, theme: theme)
                    case .export:
                        ExportTabView(vm: vm, theme: theme)
                    }
                }
                .padding(14)
            }
            .scrollIndicators(.hidden)
        }
        .background(theme.chrome)
    }
}
