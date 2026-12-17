import AppKit
import CoreImage
import Foundation
import LivePhotoCore
import Photos
import SwiftUI

@MainActor
final class StudioAppDelegate: NSObject, NSApplicationDelegate {
    weak var viewModel: MediaViewModel?
    private var pendingURLs: [URL] = []

    func attach(viewModel: MediaViewModel) {
        self.viewModel = viewModel
        if !pendingURLs.isEmpty {
            let urls = pendingURLs
            pendingURLs.removeAll()
            viewModel.originalBackupURL = nil
            viewModel.loadURLs(urls)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        if let vm = viewModel {
            vm.originalBackupURL = nil
            vm.loadURLs(urls)
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }
}

@main
struct LivePhotoStudioApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate
    @StateObject private var vm = MediaViewModel()

    init() {
        let args = CommandLine.arguments
        if args.count >= 4 && args[1] == "--self-test" {
            SelfTestRunner.runVideoTest(videoPath: args[2], outPVTPath: args[3])
            exit(0)
        }
        if args.count >= 4 && args[1] == "--self-test-frames" {
            SelfTestRunner.runFramesTest(framesDir: args[2], outPVTPath: args[3])
            exit(0)
        }
        if args.count >= 2 && args[1] == "--self-test-ai-check" {
            SelfTestRunner.runAICheck()
            exit(0)
        }
    }

    var body: some Scene {
        WindowGroup("LivePhoto Studio") {
            ContentView(vm: vm)
                .frame(minWidth: 1020, minHeight: 700)
                .preferredColorScheme(vm.appSettings.appearance.colorScheme)
                .onAppear {
                    appDelegate.attach(viewModel: vm)
                    if vm.updateManager.autoCheckEnabled {
                        vm.updateManager.checkForUpdates(userInitiated: false)
                    }
                }
                .onOpenURL { url in
                    vm.originalBackupURL = nil
                    vm.loadURLs([url])
                }
        }
        .defaultSize(width: 1320, height: 840)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Nach Updates suchen…") {
                    vm.showSettingsSheet = true
                    vm.updateManager.checkForUpdates(userInitiated: true)
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Einstellungen…") { vm.showSettingsSheet = true }
                    .keyboardShortcut(",", modifiers: [.command])
            }
            CommandGroup(replacing: .newItem) {
                Button("Video öffnen…") { vm.openVideoPanel() }
                    .keyboardShortcut("o", modifiers: [.command])
                Button("Einzelbilder öffnen…") { vm.openFramesPanel() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Rückgängig") { vm.undo() }
                    .keyboardShortcut("z", modifiers: [.command])
                    .disabled(!vm.canUndo)
                Button("Wiederholen") { vm.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!vm.canRedo)
            }
            CommandGroup(after: .pasteboard) {
                Button("Aus Zwischenablage einfügen") { vm.pasteFromClipboard() }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
            }
            CommandMenu("Bearbeiten") {
                Button("Vorher / Nachher") { vm.showOriginal.toggle() }
                    .keyboardShortcut("\\", modifiers: [])
                Button("Abspielen / Pause") { vm.togglePlayback() }
                    .keyboardShortcut(" ", modifiers: [])
                Button("1 Frame zurück") { vm.stepKeyFrame(by: -1) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Button("1 Frame vor") { vm.stepKeyFrame(by: 1) }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Divider()
                Button("Tab: Anpassen") { vm.selectedTab = .adjust }
                    .keyboardShortcut("1", modifiers: [.command])
                Button("Tab: Zuschneiden & Frames") { vm.selectedTab = .crop }
                    .keyboardShortcut("2", modifiers: [.command])
                Button("Tab: Audio") { vm.selectedTab = .audio }
                    .keyboardShortcut("3", modifiers: [.command])
                Button("Tab: KI") { vm.selectedTab = .ai }
                    .keyboardShortcut("4", modifiers: [.command])
                Button("Tab: Export") { vm.selectedTab = .export }
                    .keyboardShortcut("5", modifiers: [.command])
                Divider()
                Button("Einzoomen") { vm.zoomIn() }
                    .keyboardShortcut("+", modifiers: [.command])
                Button("Auszoomen") { vm.zoomOut() }
                    .keyboardShortcut("-", modifiers: [.command])
                Button("Zoom zurücksetzen") { vm.resetZoom() }
                    .keyboardShortcut("0", modifiers: [.command])
                Divider()
                Button("Zurück zum Original") { vm.showResetConfirm = true }
                    .keyboardShortcut("r", modifiers: [.command])
                    .disabled(!vm.editState.hasVisualEdits)
                Divider()
                Button("Als Live Photo (.pvt) exportieren…") {
                    vm.selectedTab = .export
                    vm.exportPVTWithSavePanel()
                }
                .keyboardShortcut("e", modifiers: [.command])
            }
        }
    }
}

enum SelfTestRunner {
    static func runVideoTest(videoPath: String, outPVTPath: String) {
        let finishedBox = LockedBox(false)
        let errBox = LockedBox<Error?>(nil)
        Task {
            do {
                var st = EditState()
                st.filterPreset = .rio
                st.blackPoint = 0.20
                st.crop.aspectPreset = .r4x5
                st.crop.rotationDeg = 3.5
                st.crop.tiltY = 5.0
                st.frameOverrides[2] = FrameOverride(isDeleted: false, crop: nil, filterPreset: .bw, filterIntensity: 1.0, brightness: 0.05)
                st.frameOverrides[5] = FrameOverride(isDeleted: true)
                st.audio.cutStartSec = 0.2
                st.audio.cutEndSec = 3.5
                st.audio.fadeInSec = 0.5
                st.audio.fadeOutSec = 0.5
                st.audio.fadeInCurve = .dramatic
                st.audio.fadeOutCurve = .logarithmic
                st.resolution = .p1080
                st.bitrateMbps = 12.0

                if RAMTier.gb8.maxRecommendedFPS(profile: .slow) >= RAMTier.gb64.maxRecommendedFPS(profile: .fast) {
                    throw ExportError.renderFailed("Dynamic RAM FPS scaling invalid")
                }
                if RAMTier.gb64.maxRecommendedFPS(profile: .fast) != 240 {
                    throw ExportError.renderFailed("240fps cap mismatch")
                }
                if FadeCurveType.dramatic.gain(at: 0.5) >= FadeCurveType.logarithmic.gain(at: 0.5) {
                    throw ExportError.renderFailed("Fade curve shape mismatch")
                }
                if ExportPlatformTarget.tiktok.recommendedResolution != .p1080 {
                    throw ExportError.renderFailed("Platform target preset mismatch")
                }

                let checker = CIFilter(name: "CICheckerboardGenerator", parameters: [
                    "inputColor0": CIColor.black,
                    "inputColor1": CIColor.white,
                    "inputWidth": 32.0
                ])!.outputImage!.cropped(to: CGRect(x: 0, y: 0, width: 320, height: 480))
                let appliedBase = FilterEngine.shared.apply(to: checker, state: EditState())
                var tiltState = EditState()
                tiltState.crop.tiltX = 18.0
                tiltState.crop.tiltY = 15.0
                let appliedTilt = FilterEngine.shared.apply(to: checker, state: tiltState)

                guard let cgBase = FilterEngine.shared.renderCGImage(appliedBase),
                      let cgTilt = FilterEngine.shared.renderCGImage(appliedTilt),
                      let dBase = cgBase.dataProvider?.data as Data?,
                      let dTilt = cgTilt.dataProvider?.data as Data? else {
                    throw ExportError.renderFailed("Perspective test render failed")
                }
                if dBase == dTilt {
                    throw ExportError.renderFailed("Blickwinkel transform produced identical pixels!")
                }

                try await LivePhotoExporter.shared.exportAsPVT(
                    source: .video(URL(fileURLWithPath: videoPath)),
                    state: st,
                    keyTimeSeconds: 2.5,
                    destinationPVT: URL(fileURLWithPath: outPVTPath)
                ) { _ in }
                await validatePVT(pvtPath: outPVTPath)
            } catch {
                errBox.set(error)
            }
            finishedBox.set(true)
        }
        while !finishedBox.get() {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        if let err = errBox.get() {
            fputs("SELF-TEST FAILED: \(err.localizedDescription)\n", stderr)
            exit(1)
        }
        print("VIDEO SELF-TEST PASSED!")
    }

    static func runFramesTest(framesDir: String, outPVTPath: String) {
        let finishedBox = LockedBox(false)
        let errBox = LockedBox<Error?>(nil)
        Task {
            do {
                let dirURL = URL(fileURLWithPath: framesDir)
                let files = try FileManager.default.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil)
                    .filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }
                var st = EditState()
                st.filterPreset = .silvertone
                st.resolution = .p720
                st.bitrateMbps = 8.0
                st.sequenceFPS = 2.0
                if files.count > 2 {
                    st.frameOverrides[1] = FrameOverride(isDeleted: true)
                    st.frameOverrides[0] = FrameOverride(isDeleted: false, holdFrames: 3, filterPreset: .rio, filterIntensity: 1.0)
                }
                try await LivePhotoExporter.shared.exportAsPVT(
                    source: .frames(files),
                    state: st,
                    keyTimeSeconds: 1.5,
                    destinationPVT: URL(fileURLWithPath: outPVTPath)
                ) { _ in }
                await validatePVT(pvtPath: outPVTPath)
            } catch {
                errBox.set(error)
            }
            finishedBox.set(true)
        }
        while !finishedBox.get() {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        if let err = errBox.get() {
            fputs("FRAMES SELF-TEST FAILED: \(err.localizedDescription)\n", stderr)
            exit(1)
        }
        print("FRAMES SELF-TEST PASSED!")
    }

    static func runAICheck() {
        let envRoot = ProcessInfo.processInfo.environment["LIVEPHOTO_STUDIO_ROOT"]
        let bundleParent = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().path
        let appSupPy = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("LivePhotoStudio/ai_runtime/.venv/bin/python").path ?? ""

        let resURL = Bundle.main.resourceURL
        let rawPyCandidates: [String?] = [
            resURL?.appendingPathComponent("ai_venv/bin/python").path,
            appSupPy,
            envRoot.map { "\($0)/ai/.venv/bin/python" },
            "\(bundleParent)/ai/.venv/bin/python"
        ]
        let pyCandidates = rawPyCandidates.compactMap { $0 }
        let py = pyCandidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? pyCandidates[0]

        let rawScriptCandidates: [String?] = [
            resURL?.appendingPathComponent("ai_pipeline.py").path,
            envRoot.map { "\($0)/ai/scripts/ai_pipeline.py" },
            "\(bundleParent)/ai/scripts/ai_pipeline.py"
        ]
        let scriptCandidates = rawScriptCandidates.compactMap { $0 }
        let script = scriptCandidates.first { FileManager.default.fileExists(atPath: $0) } ?? scriptCandidates[0]

        let rawRifeBinCandidates: [String?] = [
            resURL?.appendingPathComponent("rife/rife-ncnn-vulkan").path,
            envRoot.map { "\($0)/ai/tools/rife/rife-ncnn-vulkan" },
            "\(bundleParent)/ai/tools/rife/rife-ncnn-vulkan"
        ]
        let rifeBinCandidates = rawRifeBinCandidates.compactMap { $0 }

        let rawRifeModelCandidates: [String?] = [
            resURL?.appendingPathComponent("rife/rife-v4.26").path,
            envRoot.map { "\($0)/ai/tools/rife/rife-v4.26" },
            "\(bundleParent)/ai/tools/rife/rife-v4.26"
        ]
        let rifeModelCandidates = rawRifeModelCandidates.compactMap { $0 }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: py)
        p.arguments = [script, "--check"]
        var env = SubprocessRunner.sanitizedEnvironment()
        if let rb = rifeBinCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            env["LIVEPHOTO_RIFE_BIN"] = rb
        }
        if let rm = rifeModelCandidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            env["LIVEPHOTO_RIFE_MODEL"] = rm
        }
        p.environment = env

        do {
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus != 0 {
                fputs("AI CHECK FAILED with code \(p.terminationStatus)\n", stderr)
                exit(1)
            }
            print("AI CHECK PASSED!")
        } catch {
            fputs("AI CHECK ERROR: \(error)\n", stderr)
            exit(1)
        }
    }

    private static func validatePVT(pvtPath: String) async {
        let pvtURL = URL(fileURLWithPath: pvtPath)
        let heic = pvtURL.appendingPathComponent("IMG_LIVE.HEIC")
        let mov = pvtURL.appendingPathComponent("IMG_LIVE.MOV")

        let (liveSize, liveErr): (CGSize, Error?) = await withCheckedContinuation { cont in
            let resumedBox = LockedBox(false)
            PHLivePhoto.request(
                withResourceFileURLs: [heic, mov],
                placeholderImage: nil,
                targetSize: CGSize(width: 2160, height: 3840),
                contentMode: .aspectFit
            ) { lp, info in
                let isDegraded = (info[PHLivePhotoInfoIsDegradedKey] as? Bool) ?? false
                let shouldResume = !isDegraded && resumedBox.withLock { done -> Bool in
                    if done { return false }
                    done = true
                    return true
                }
                if shouldResume {
                    let err = info[PHLivePhotoInfoErrorKey] as? Error
                    cont.resume(returning: (lp?.size ?? .zero, err))
                }
            }
        }
        if let e = liveErr {
            fputs("PHLivePhoto validation error: \(e)\n", stderr)
            exit(1)
        }
        if liveSize.width <= 0 {
            fputs("PHLivePhoto validation failed (size=\(liveSize))\n", stderr)
            exit(1)
        }
        print("PHLivePhoto validation PASSED! size=\(liveSize)")
    }
}
