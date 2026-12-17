import LivePhotoCore
import SwiftUI

struct CropAndFramesTabView: View {
    @ObservedObject var vm: MediaViewModel
    let theme: StudioTheme

    var body: some View {
        let crop = vm.activeCropTransform()

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Anwendungsbereich")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(theme.textSecondary)

                HStack(spacing: 4) {
                    let isGlobalScope = !vm.isEditingFrameGroup
                    Button {
                        vm.clearFrameSelection()
                    } label: {
                        Text("Alle Frames")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(isGlobalScope ? .white : theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(isGlobalScope ? StudioTheme.appleBlue : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    let selCount = vm.selectedFrameIndices.count
                    let targetFrame = vm.primaryPreviewFrameForEdit ?? vm.currentFrameIndex
                    let scopeLabel = selCount > 1 ? "Einzelne Frames (\(selCount))" : "Einzelne Frames"
                    Button {
                        vm.enterPerFrameScope(defaultFrame: targetFrame)
                    } label: {
                        Text(scopeLabel)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(!isGlobalScope ? .white : theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(!isGlobalScope ? StudioTheme.appleBlue : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.frameItems.isEmpty)
                }
                .padding(3)
                .background(theme.surfaceRaised)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .padding(12)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Seitenverhältnis")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Button("Zurücksetzen") { vm.resetActiveCrop() }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(theme.textSecondary)
                        .buttonStyle(.plain)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 6)], spacing: 6) {
                    ForEach(AspectRatioPreset.allCases) { ratio in
                        let active = (crop.aspectPreset == ratio)
                        Button {
                            vm.updateActiveCrop { $0.aspectPreset = ratio }
                        } label: {
                            Text(ratio.rawValue)
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
                                .foregroundColor(active ? .white : theme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(active ? StudioTheme.appleBlue : theme.surfaceRaised)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if crop.aspectPreset == .free {
                    VStack(spacing: 8) {
                        cropSlider("Links", val: crop.cropLeft, range: 0.0...0.45, def: 0.0, fmt: "%.0f%%", scale: 100) { v in vm.updateActiveCrop { $0.cropLeft = v } }
                        cropSlider("Rechts", val: crop.cropRight, range: 0.0...0.45, def: 0.0, fmt: "%.0f%%", scale: 100) { v in vm.updateActiveCrop { $0.cropRight = v } }
                        cropSlider("Oben", val: crop.cropTop, range: 0.0...0.45, def: 0.0, fmt: "%.0f%%", scale: 100) { v in vm.updateActiveCrop { $0.cropTop = v } }
                        cropSlider("Unten", val: crop.cropBottom, range: 0.0...0.45, def: 0.0, fmt: "%.0f%%", scale: 100) { v in vm.updateActiveCrop { $0.cropBottom = v } }
                    }
                    .padding(.top, 2)
                } else {
                    VStack(spacing: 8) {
                        cropSlider("Ausschnitt (Zoom)", val: crop.zoom, range: 1.0...3.0, def: 1.0, fmt: "%.2fx") { v in vm.updateActiveCrop { $0.zoom = v } }
                        if crop.zoom > 1.01 || crop.aspectPreset != .original {
                            cropSlider("Versatz X", val: crop.offsetX, range: -0.5...0.5, def: 0.0, fmt: "%+.2f") { v in vm.updateActiveCrop { $0.offsetX = v } }
                            cropSlider("Versatz Y", val: crop.offsetY, range: -0.5...0.5, def: 0.0, fmt: "%+.2f") { v in vm.updateActiveCrop { $0.offsetY = v } }
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(12)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(spacing: 8) {
                cropSlider("Drehen", val: crop.rotationDeg, range: -45.0...45.0, def: 0.0, fmt: "%+.1f°") { v in vm.updateActiveCrop { $0.rotationDeg = v } }
                HStack(spacing: 6) {
                    Button { vm.updateActiveCrop { $0.quarterTurns = ($0.quarterTurns + 3) % 4 } } label: {
                        Label("90°", systemImage: "rotate.left").font(.system(size: 11)).frame(maxWidth: .infinity).padding(.vertical, 6).background(theme.surfaceRaised).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("90 Grad nach links drehen")
                    Button { vm.updateActiveCrop { $0.quarterTurns = ($0.quarterTurns + 1) % 4 } } label: {
                        Label("90°", systemImage: "rotate.right").font(.system(size: 11)).frame(maxWidth: .infinity).padding(.vertical, 6).background(theme.surfaceRaised).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("90 Grad nach rechts drehen")
                    Button { vm.updateActiveCrop { $0.flipHorizontal.toggle() } } label: {
                        Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right").font(.system(size: 11)).frame(width: 34, height: 26).background(crop.flipHorizontal ? StudioTheme.appleBlue : theme.surfaceRaised).foregroundColor(crop.flipHorizontal ? .white : theme.textPrimary).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Horizontal spiegeln")
                    Button { vm.updateActiveCrop { $0.flipVertical.toggle() } } label: {
                        Image(systemName: "arrow.up.and.down.righttriangle.up.righttriangle.down").font(.system(size: 11)).frame(width: 34, height: 26).background(crop.flipVertical ? StudioTheme.appleBlue : theme.surfaceRaised).foregroundColor(crop.flipVertical ? .white : theme.textPrimary).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Vertikal spiegeln")
                }

                cropSlider("Blickwinkel Horizontal", val: crop.tiltX, range: -30.0...30.0, def: 0.0, fmt: "%+.0f°") { v in vm.updateActiveCrop { $0.tiltX = v } }
                cropSlider("Blickwinkel Vertikal", val: crop.tiltY, range: -30.0...30.0, def: 0.0, fmt: "%+.0f°") { v in vm.updateActiveCrop { $0.tiltY = v } }
            }
            .padding(12)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            if vm.cropScopeIsPerFrame || vm.isFramesSource {
                framePickerSection
            }
        }
        .opacity(vm.source == nil ? 0.52 : 1.0)
        .disabled(vm.source == nil)
    }

    private var framePickerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label("Frames (\(vm.displayedFrameItems.count)/\(vm.frameItems.count))", systemImage: "film.stack")
                    .font(.system(size: 12, weight: .semibold))
                if vm.isFramesSource {
                    let summary = vm.sequenceTimelineSummary
                    Text("\(summary.totalFrames)f · \(String(format: "%.2fs", summary.totalDurationSec))")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundColor(theme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.surface)
                        .clipShape(Capsule())
                }
                Spacer()

                if vm.isFramesSource {
                    Button {
                        vm.appendFramesPanel()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .bold))
                            .frame(width: 24, height: 24)
                            .background(theme.surface)
                            .clipShape(Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Weitere Bilder zur Sequenz hinzufügen")
                    .accessibilityLabel("Weitere Bilder hinzufügen")
                }

                Button {
                    vm.showOnlySelectedFrames.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: vm.showOnlySelectedFrames ? "checkmark.circle.fill" : "line.3.horizontal.decrease.circle")
                        Text("Auswahl")
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(vm.showOnlySelectedFrames ? .white : theme.textPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(vm.showOnlySelectedFrames ? StudioTheme.appleBlue : theme.surface)
                    .clipShape(Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(vm.selectedFrameIndices.isEmpty && !vm.showOnlySelectedFrames)
                .help("Nur ausgewählte Frames anzeigen")

                HStack(spacing: 2) {
                    Button {
                        vm.framePickerLayout = .grid
                    } label: {
                        Image(systemName: "square.grid.2x2.fill")
                            .font(.system(size: 10.5))
                            .foregroundColor(vm.framePickerLayout == .grid ? .white : theme.textSecondary)
                            .frame(width: 24, height: 24)
                            .background(vm.framePickerLayout == .grid ? StudioTheme.appleBlue : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Grid-Ansicht")
                    .accessibilityLabel("Grid-Ansicht")

                    Button {
                        vm.framePickerLayout = .list
                    } label: {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(vm.framePickerLayout == .list ? .white : theme.textSecondary)
                            .frame(width: 24, height: 24)
                            .background(vm.framePickerLayout == .list ? StudioTheme.appleBlue : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Listenansicht")
                    .accessibilityLabel("Listenansicht")
                }
                .padding(2)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }

            if !vm.selectedFrameIndices.isEmpty {
                HStack(spacing: 6) {
                    Text("\(vm.selectedFrameIndices.count) gewählt")
                        .font(.system(size: 10.5, weight: .bold))
                        .monospacedDigit()
                    Spacer()
                    Button("Löschen") { vm.deleteSelectedFrames() }
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.85))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    Button("Behalten") { vm.restoreSelectedFrames() }
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(StudioTheme.yellowCTA)
                        .foregroundColor(.black)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    Button {
                        vm.clearFrameSelection()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .frame(width: 24, height: 24)
                            .background(theme.textPrimary.opacity(0.08))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Auswahl aufheben")
                    .accessibilityLabel("Auswahl aufheben")
                }
                .padding(7)
                .background(theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if vm.frameItems.isEmpty {
                Text(vm.source == nil ? "Lade ein Video oder Bilder." : "Lade Frame-Vorschau…")
                    .font(.system(size: 11))
                    .foregroundColor(theme.textSecondary)
            } else if vm.displayedFrameItems.isEmpty {
                VStack(spacing: 6) {
                    Text("Keine ausgewählten Frames.")
                        .font(.system(size: 11))
                        .foregroundColor(theme.textSecondary)
                    Button("Alle anzeigen") { vm.showOnlySelectedFrames = false }
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(theme.surface)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                frameCollectionView
            }

            if vm.isFramesSource, let fIdx = vm.primaryPreviewFrameForEdit ?? (vm.frameItems.isEmpty ? nil : vm.currentFrameIndex) {
                holdFramesInspectorCard(for: fIdx)
            }

            if let fIdx = vm.primaryPreviewFrameForEdit {
                perFrameFilterCard(for: fIdx)
            }
        }
    }

    private var frameCollectionView: some View {
        ScrollView(showsIndicators: false) {
            if vm.framePickerLayout == .grid {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(vm.displayedFrameItems) { item in
                        frameGridCard(item: item)
                    }
                }
            } else {
                LazyVStack(spacing: 5) {
                    ForEach(vm.displayedFrameItems) { item in
                        frameListRow(item: item)
                    }
                }
            }
        }
        .frame(maxHeight: 320)
        .scrollIndicators(.hidden)
    }

    private func frameGridCard(item: FrameItem) -> some View {
        let ov = vm.editState.frameOverrides[item.id]
        let isDel = ov?.isDeleted ?? false
        let isInGroup = vm.selectedFrameIndices.contains(item.id)
        let isMainPreview = (vm.selectedFrameIndex == item.id)
        let hasFilter = (ov?.filterPreset != nil && ov?.filterPreset != .original) || ov?.brightness != nil || ov?.contrast != nil || ov?.saturation != nil
        let hasCrop = (ov?.crop != nil)

        return VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Group {
                    if let img = item.thumbnail {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Rectangle().fill(theme.surface)
                    }
                }
                .frame(height: 92)
                .clipped()
                .opacity(isDel ? 0.28 : 1.0)

                HStack(spacing: 4) {
                    Text("#\(item.id + 1)")
                        .font(.system(size: 9.5, weight: .bold))
                        .monospacedDigit()
                        .strikethrough(isDel)
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.68))
                        .clipShape(Capsule())

                    if isMainPreview {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 9))
                            .foregroundColor(.black)
                            .padding(3)
                            .background(StudioTheme.yellowCTA)
                            .clipShape(Circle())
                    }

                    Spacer()

                    if hasFilter && !isDel {
                        Circle().fill(StudioTheme.yellowCTA).frame(width: 6, height: 6)
                    }
                    if hasCrop && !isDel {
                        Circle().fill(StudioTheme.appleBlue).frame(width: 6, height: 6)
                    }

                    Image(systemName: isInGroup ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(isInGroup ? StudioTheme.appleBlue : .white.opacity(0.75))
                        .background(Color.black.opacity(0.35).clipShape(Circle()))
                }
                .padding(5)
            }

            VStack(spacing: 4) {
                HStack(spacing: 3) {
                    Text(String(format: "%.2fs", item.timeSec))
                        .font(.system(size: 9.5))
                        .monospacedDigit()
                        .foregroundColor(isDel ? .red.opacity(0.85) : theme.textSecondary)

                    Spacer()

                    if vm.isFramesSource && vm.frameItems.count > 1 {
                        Button {
                            vm.moveFrame(from: item.id, delta: -1)
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 9, weight: .bold))
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(StudioPlainButtonStyle())
                        .disabled(item.id == 0)
                        .help("Bild nach vorne verschieben")
                        .accessibilityLabel("Nach vorne")

                        Button {
                            vm.moveFrame(from: item.id, delta: 1)
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(StudioPlainButtonStyle())
                        .disabled(item.id >= vm.frameItems.count - 1)
                        .help("Bild nach hinten verschieben")
                        .accessibilityLabel("Nach hinten")
                    }

                    Button {
                        vm.setPreviewFrame(item.id)
                    } label: {
                        Image(systemName: isMainPreview ? "eye.fill" : "eye")
                            .font(.system(size: 10.5))
                            .foregroundColor(isMainPreview ? StudioTheme.yellowCTA : theme.textSecondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Als Hauptbild in der Vorschau anzeigen")
                    .accessibilityLabel("Als Hauptbild anzeigen")

                    Button {
                        vm.toggleDeleteFrame(item.id)
                    } label: {
                        Image(systemName: isDel ? "arrow.uturn.backward.circle.fill" : "trash")
                            .font(.system(size: 10.5))
                            .foregroundColor(isDel ? StudioTheme.yellowCTA : Color.red.opacity(0.85))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(isDel ? "Frame wiederherstellen" : "Frame löschen")
                    .accessibilityLabel(isDel ? "Frame wiederherstellen" : "Frame löschen")
                }

                if vm.isFramesSource {
                    frameHoldStepper(for: item.id, compact: false)
                        .opacity(isDel ? 0.35 : 1.0)
                        .disabled(isDel)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(isInGroup ? StudioTheme.appleBlue.opacity(0.24) : theme.surface)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(
                    isMainPreview ? StudioTheme.yellowCTA : (isInGroup ? StudioTheme.appleBlue : (isDel ? Color.red.opacity(0.5) : Color.clear)),
                    lineWidth: (isMainPreview || isInGroup) ? 2 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            vm.toggleFrameSelection(item.id)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Frame \(item.id + 1)\(isDel ? ", gelöscht" : "")")
    }

    private func frameListRow(item: FrameItem) -> some View {
        let ov = vm.editState.frameOverrides[item.id]
        let isDel = ov?.isDeleted ?? false
        let isInGroup = vm.selectedFrameIndices.contains(item.id)
        let isMainPreview = (vm.selectedFrameIndex == item.id)
        let hasFilter = (ov?.filterPreset != nil && ov?.filterPreset != .original) || ov?.brightness != nil || ov?.contrast != nil || ov?.saturation != nil
        let hasCrop = (ov?.crop != nil)

        return HStack(spacing: 6) {
            Image(systemName: isInGroup ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 13))
                .foregroundColor(isInGroup ? StudioTheme.appleBlue : theme.textSecondary)

            Group {
                if let img = item.thumbnail {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(theme.surface)
                }
            }
            .frame(width: 44, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .opacity(isDel ? 0.30 : 1.0)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text("#\(item.id + 1)")
                        .font(.system(size: 11, weight: .semibold))
                        .strikethrough(isDel)
                        .foregroundColor(isDel ? .red.opacity(0.9) : theme.textPrimary)

                    if let fp = ov?.filterPreset, fp != .original, !isDel {
                        Text(fp.shortLabel.uppercased())
                            .font(.system(size: 7.5, weight: .bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(StudioTheme.yellowCTA)
                            .foregroundColor(.black)
                            .clipShape(Capsule())
                    } else if hasFilter && !isDel {
                        Text("FARBE")
                            .font(.system(size: 7.5, weight: .bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(StudioTheme.yellowCTA)
                            .foregroundColor(.black)
                            .clipShape(Capsule())
                    }

                    if hasCrop && !isDel {
                        Text("CROP")
                            .font(.system(size: 7.5, weight: .bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(StudioTheme.appleBlue)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                }
                Text(String(format: "%.2fs", item.timeSec))
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .foregroundColor(theme.textSecondary)
            }

            Spacer()

            if vm.isFramesSource && !isDel {
                frameHoldStepper(for: item.id, compact: true)
            }

            if vm.isFramesSource && vm.frameItems.count > 1 {
                HStack(spacing: 2) {
                    Button {
                        vm.moveFrame(from: item.id, delta: -1)
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 24, height: 24)
                            .background(theme.chrome)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(StudioPlainButtonStyle())
                    .disabled(item.id == 0)
                    .help("Bild nach vorne verschieben")
                    .accessibilityLabel("Bild \(item.id + 1) nach vorne")

                    Button {
                        vm.moveFrame(from: item.id, delta: 1)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 24, height: 24)
                            .background(theme.chrome)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(StudioPlainButtonStyle())
                    .disabled(item.id >= vm.frameItems.count - 1)
                    .help("Bild nach hinten verschieben")
                    .accessibilityLabel("Bild \(item.id + 1) nach hinten")
                }
            }

            Button {
                vm.setPreviewFrame(item.id)
            } label: {
                Image(systemName: isMainPreview ? "eye.fill" : "eye")
                    .font(.system(size: 10.5))
                    .foregroundColor(isMainPreview ? .black : theme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(isMainPreview ? StudioTheme.yellowCTA : theme.chrome)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudioPlainButtonStyle())
            .help("Als Hauptbild in der Vorschau anzeigen")
            .accessibilityLabel("Als Hauptbild anzeigen")

            Button {
                vm.toggleDeleteFrame(item.id)
            } label: {
                Image(systemName: isDel ? "arrow.uturn.backward.circle.fill" : "trash")
                    .font(.system(size: 11))
                    .foregroundColor(isDel ? StudioTheme.yellowCTA : theme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(theme.chrome)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudioPlainButtonStyle())
            .help(isDel ? "Frame wiederherstellen" : "Frame löschen")
            .accessibilityLabel(isDel ? "Frame wiederherstellen" : "Frame löschen")
        }
        .padding(6)
        .background(isInGroup ? StudioTheme.appleBlue.opacity(0.22) : theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(
                    isMainPreview ? StudioTheme.yellowCTA : (isInGroup ? StudioTheme.appleBlue : Color.clear),
                    lineWidth: (isMainPreview || isInGroup) ? 1.5 : 0
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            vm.toggleFrameSelection(item.id)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bild \(item.id + 1), \(vm.holdFrames(for: item.id)) Frames, \(vm.formattedFrameDuration(for: item.id))\(isDel ? ", gelöscht" : "")")
    }

    private func holdFramesInspectorCard(for fIdx: Int) -> some View {
        let targetCount = max(1, vm.activeTargetFrameIndices.count)
        let scopeTitle = targetCount > 1 ? "\(targetCount) Bilder" : "Bild #\(fIdx + 1)"
        let curHold = vm.holdFrames(for: fIdx)
        let curDurStr = vm.formattedFrameDuration(for: fIdx)
        let fpsBinding = Binding<Double>(
            get: { vm.editState.sequenceFPS },
            set: { vm.updateSequenceFPS($0) }
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Anzeigedauer (\(scopeTitle))", systemImage: "timer")
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(curHold) Frames")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                    Text("\(curDurStr) @ \(Int(vm.editState.sequenceFPS.rounded())) fps")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundColor(theme.textSecondary)
                }
            }

            HStack(spacing: 6) {
                Button {
                    vm.setHoldFramesForActiveSelection(curHold - 1)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 26, height: 24)
                        .background(theme.surfaceRaised)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(StudioPlainButtonStyle())
                .disabled(curHold <= 1)
                .accessibilityLabel("Frames verringern")

                Slider(
                    value: Binding(
                        get: { Double(curHold) },
                        set: { vm.setHoldFramesForActiveSelection(Int($0.rounded())) }
                    ),
                    in: 1...240,
                    step: 1
                )
                .controlSize(.small)
                .accessibilityLabel("Anzeigedauer in Frames")
                .accessibilityValue("\(curHold) Frames, \(curDurStr)")

                Button {
                    vm.setHoldFramesForActiveSelection(curHold + 1)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 26, height: 24)
                        .background(theme.surfaceRaised)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(StudioPlainButtonStyle())
                .disabled(curHold >= 240)
                .accessibilityLabel("Frames erhöhen")
            }

            HStack(spacing: 5) {
                ForEach([1, 6, 12, 24, 48], id: \.self) { preset in
                    let active = (curHold == preset)
                    Button {
                        vm.setHoldFramesForActiveSelection(preset)
                    } label: {
                        VStack(spacing: 0) {
                            Text("\(preset)f")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            Text(String(format: "%.2fs", Double(preset) / max(1.0, vm.editState.sequenceFPS)))
                                .font(.system(size: 8, design: .monospaced))
                                .opacity(0.8)
                        }
                        .foregroundColor(active ? .white : theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(active ? StudioTheme.appleBlue : theme.surfaceRaised)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(StudioPlainButtonStyle())
                }
            }

            Divider().overlay(theme.hairline)

            InspectorSlider(
                label: "Sequenz-Framerate",
                value: fpsBinding,
                range: 1...60,
                defaultVal: 24.0,
                theme: theme,
                format: "%.0f fps"
            )
        }
        .padding(10)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func perFrameFilterCard(for fIdx: Int) -> some View {
        let targetCount = max(1, vm.activeTargetFrameIndices.count)
        let scopeTitle = targetCount > 1 ? "\(targetCount) Frames" : "Frame #\(fIdx + 1)"

        return VStack(spacing: 0) {
            Divider().overlay(theme.hairline).padding(.bottom, 8)
            StudioDisclosureSection(
                isExpanded: $vm.openFrameAdjust,
                icon: "camera.filters",
                title: "Filter & Farbe (\(scopeTitle))",
                theme: theme,
                onReset: { vm.resetFrameOverride(fIdx) }
            ) {
                VStack(spacing: 8) {
                    HStack {
                        Text("Filter (\(scopeTitle))").font(.system(size: 11))
                        Spacer()
                        Menu {
                            ForEach(FilterPreset.allCases) { p in
                                Button(p.label) { vm.setFrameFilterPreset(p, for: fIdx) }
                            }
                        } label: {
                            Text(vm.activeFrameFilterPreset(for: fIdx).shortLabel)
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(theme.surface)
                                .clipShape(Capsule())
                        }
                        .menuStyle(.borderlessButton)
                    }

                    cropSlider("Intensität", val: vm.activeFrameFilterIntensity(for: fIdx), range: 0.0...1.0, def: 1.0, fmt: "%.0f%%", scale: 100) {
                        vm.setFrameFilterIntensity($0, for: fIdx)
                    }
                    cropSlider("Helligkeit", val: vm.activeFrameBrightness(for: fIdx), range: -0.4...0.4, def: 0.0, fmt: "%+.2f") {
                        vm.setFrameBrightness($0, for: fIdx)
                    }
                    cropSlider("Kontrast", val: vm.activeFrameContrast(for: fIdx), range: 0.6...1.6, def: 1.0, fmt: "%.2f") {
                        vm.setFrameContrast($0, for: fIdx)
                    }
                    cropSlider("Sättigung", val: vm.activeFrameSaturation(for: fIdx), range: 0.0...2.0, def: 1.0, fmt: "%.2f") {
                        vm.setFrameSaturation($0, for: fIdx)
                    }
                }
            }
            .padding(12)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func frameHoldStepper(for frameIndex: Int, compact: Bool) -> some View {
        let holds = vm.holdFrames(for: frameIndex)
        let durText = vm.formattedFrameDuration(for: frameIndex)

        return HStack(spacing: compact ? 3 : 4) {
            Button {
                vm.setHoldFrames(holds - 1, for: frameIndex)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: compact ? 8.5 : 9, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(theme.chrome)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudioPlainButtonStyle())
            .disabled(holds <= 1)
            .help("Frames verringern")
            .accessibilityLabel("Frames für Bild \(frameIndex + 1) verringern")

            VStack(spacing: 0) {
                Text(compact ? "\(holds)f" : "\(holds) \(holds == 1 ? "Frame" : "Frames")")
                    .font(.system(size: compact ? 9.5 : 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(holds > 1 ? StudioTheme.appleBlue : theme.textPrimary)
                Text(durText)
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundColor(theme.textSecondary)
            }
            .frame(minWidth: compact ? 36 : 52)

            Button {
                vm.setHoldFrames(holds + 1, for: frameIndex)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: compact ? 8.5 : 9, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(theme.chrome)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(StudioPlainButtonStyle())
            .disabled(holds >= 240)
            .help("Frames erhöhen")
            .accessibilityLabel("Frames für Bild \(frameIndex + 1) erhöhen")
        }
        .padding(.horizontal, compact ? 3 : 5)
        .padding(.vertical, 2)
        .background(theme.surfaceRaised.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func cropSlider(_ label: String, val: Double, range: ClosedRange<Double>, def: Double, fmt: String, scale: Double = 1.0, onChange: @escaping (Double) -> Void) -> some View {
        let binding = Binding<Double>(get: { val }, set: { onChange($0) })
        return InspectorSlider(label: label, value: binding, range: range, defaultVal: def, theme: theme, format: fmt, scale: scale)
    }
}
