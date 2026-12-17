import LivePhotoCore
import SwiftUI

struct AdjustTabView: View {
    @ObservedObject var vm: MediaViewModel
    let theme: StudioTheme

    var body: some View {
        VStack(spacing: 10) {
            filterSection
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            lightSection
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            colorSection
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            bwSection
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            detailsSection
                .padding(12)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .opacity(vm.source == nil ? 0.52 : 1.0)
        .disabled(vm.source == nil)
    }

    private var filterSection: some View {
        StudioDisclosureSection(
            isExpanded: $vm.openFilter,
            icon: "camera.filters",
            title: "Filter",
            theme: theme,
            onReset: {
                vm.recordUndoCheckpoint()
                vm.editState.filterPreset = .original
                vm.editState.filterIntensity = 1.0
                vm.onEditStateChanged()
            }
        ) {
            VStack(spacing: 10) {
                Menu {
                    ForEach(FilterPreset.allCases) { preset in
                        Button {
                            vm.recordUndoCheckpoint()
                            vm.editState.filterPreset = preset
                            vm.onEditStateChanged()
                        } label: {
                            if vm.editState.filterPreset == preset {
                                Label(preset.label, systemImage: "checkmark")
                            } else {
                                Text(preset.label)
                            }
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: "camera.filters")
                            .foregroundColor(StudioTheme.yellowCTA)
                        Text(vm.editState.filterPreset.label)
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10))
                            .foregroundColor(theme.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(theme.surfaceRaised)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .menuStyle(.borderlessButton)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(FilterPreset.allCases) { preset in
                            let selected = (vm.editState.filterPreset == preset)
                            Button {
                                vm.recordUndoCheckpoint()
                                vm.editState.filterPreset = preset
                                vm.onEditStateChanged()
                            } label: {
                                VStack(spacing: 4) {
                                    Group {
                                        if let img = vm.filterThumbnails[preset] {
                                            Image(nsImage: img)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                        } else {
                                            Rectangle()
                                                .fill(theme.surface)
                                                .overlay(
                                                    Text(preset.shortLabel.prefix(2))
                                                        .font(.system(size: 12, weight: .bold))
                                                        .foregroundColor(theme.textSecondary)
                                                )
                                        }
                                    }
                                    .frame(width: 58, height: 58)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .strokeBorder(selected ? StudioTheme.yellowCTA : theme.hairline, lineWidth: selected ? 2.5 : 1)
                                    )

                                    Text(preset.shortLabel)
                                        .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                        .foregroundColor(selected ? StudioTheme.appleBlue : theme.textPrimary.opacity(0.8))
                                        .lineLimit(1)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Filter \(preset.label)")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)

                if vm.editState.filterPreset != .original {
                    InspectorSlider(label: "Filter-Intensität", value: vm.editBinding(\.filterIntensity), range: 0.0...1.0, defaultVal: 1.0, theme: theme, format: "%.0f%%", scale: 100)
                }
            }
        }
    }

    private var lightSection: some View {
        StudioDisclosureSection(
            isExpanded: $vm.openLight,
            icon: "sun.max",
            title: "Licht",
            theme: theme,
            onReset: {
                vm.recordUndoCheckpoint()
                vm.editState.resetLight()
                vm.onEditStateChanged()
            }
        ) {
            VStack(spacing: 10) {
                InspectorSlider(label: "Helligkeit", value: vm.editBinding(\.brightness), range: -0.4...0.4, defaultVal: 0.0, theme: theme, format: "%+.2f")
                InspectorSlider(label: "Belichtung", value: vm.editBinding(\.exposure), range: -1.5...1.5, defaultVal: 0.0, theme: theme, format: "%+.2f EV")
                InspectorSlider(label: "Kontrast", value: vm.editBinding(\.contrast), range: 0.6...1.6, defaultVal: 1.0, theme: theme, format: "%.2f")
                InspectorSlider(label: "Lichter", value: vm.editBinding(\.highlights), range: 0.2...1.5, defaultVal: 1.0, theme: theme, format: "%.2f")
                InspectorSlider(label: "Schatten", value: vm.editBinding(\.shadows), range: -0.4...0.7, defaultVal: 0.0, theme: theme, format: "%+.2f")
                InspectorSlider(label: "Schwarzpunkt", value: vm.editBinding(\.blackPoint), range: 0.0...0.35, defaultVal: 0.0, theme: theme, format: "%.2f")
            }
        }
    }

    private var colorSection: some View {
        StudioDisclosureSection(
            isExpanded: $vm.openColor,
            icon: "paintpalette",
            title: "Farbe",
            theme: theme,
            onReset: {
                vm.recordUndoCheckpoint()
                vm.editState.resetColor()
                vm.onEditStateChanged()
            }
        ) {
            VStack(spacing: 10) {
                InspectorSlider(label: "Sättigung", value: vm.editBinding(\.saturation), range: 0.0...2.0, defaultVal: 1.0, theme: theme, format: "%.2f")
                InspectorSlider(label: "Dynamik", value: vm.editBinding(\.vibrance), range: -1.0...1.0, defaultVal: 0.0, theme: theme, format: "%+.2f")
                InspectorSlider(label: "Wärme", value: vm.editBinding(\.warmth), range: -1.0...1.0, defaultVal: 0.0, theme: theme, format: "%+.2f")
                InspectorSlider(label: "Tönung", value: vm.editBinding(\.tint), range: -45...45, defaultVal: 0.0, theme: theme, format: "%+.0f")
            }
        }
    }

    private var bwSection: some View {
        StudioDisclosureSection(
            isExpanded: $vm.openBW,
            icon: "circle.lefthalf.filled",
            title: "Schwarzweiß & Silbertöne",
            theme: theme,
            onReset: {
                vm.recordUndoCheckpoint()
                vm.editState.resetBW()
                vm.onEditStateChanged()
            }
        ) {
            VStack(spacing: 10) {
                InspectorSlider(label: "S/W-Anteil", value: vm.editBinding(\.bwMixIntensity), range: 0.0...1.0, defaultVal: 0.0, theme: theme, format: "%.0f%%", scale: 100)
                InspectorSlider(label: "Silbertöne / Weiß", value: vm.editBinding(\.silverTone), range: 0.0...1.0, defaultVal: 0.0, theme: theme, format: "%.0f%%", scale: 100)
            }
        }
    }

    private var detailsSection: some View {
        StudioDisclosureSection(
            isExpanded: $vm.openDetails,
            icon: "sparkles",
            title: "Details",
            theme: theme,
            onReset: {
                vm.recordUndoCheckpoint()
                vm.editState.resetDetails()
                vm.onEditStateChanged()
            }
        ) {
            VStack(spacing: 10) {
                InspectorSlider(label: "Schärfe", value: vm.editBinding(\.sharpness), range: 0.0...1.5, defaultVal: 0.0, theme: theme, format: "%.2f")
                InspectorSlider(label: "Vignette", value: vm.editBinding(\.vignette), range: 0.0...1.5, defaultVal: 0.0, theme: theme, format: "%.2f")
            }
        }
    }
}
