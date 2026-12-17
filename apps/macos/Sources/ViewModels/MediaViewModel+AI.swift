import CryptoKit
import Foundation
import LivePhotoCore

extension MediaViewModel {

    // MARK: - Portable AI Runtime Discovery

    private static func resolveProjectRoot() -> String? {
        if let envRoot = ProcessInfo.processInfo.environment["LIVEPHOTO_STUDIO_ROOT"],
           FileManager.default.fileExists(atPath: envRoot) {
            return envRoot
        }
        // When running from <ProjectRoot>/build/LivePhoto Studio.app
        let bundleParent = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().path
        if FileManager.default.fileExists(atPath: "\(bundleParent)/ai/scripts/ai_pipeline.py") {
            return bundleParent
        }
        return nil
    }

    private static var appSupportRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("LivePhotoStudio", isDirectory: true)
    }

    private var aiPythonPath: String {
        let appSupPy = Self.appSupportRoot.appendingPathComponent("ai_runtime/.venv/bin/python").path
        var candidates: [String] = [
            Bundle.main.resourceURL?.appendingPathComponent("ai_venv/bin/python").path ?? "",
            appSupPy
        ]
        if let root = Self.resolveProjectRoot() {
            candidates.append("\(root)/ai/.venv/bin/python")
        }
        return candidates.first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath: $0) } ?? appSupPy
    }

    private var aiRifeBinPath: String {
        var candidates: [String] = [
            Bundle.main.resourceURL?.appendingPathComponent("rife/rife-ncnn-vulkan").path ?? "",
            Self.appSupportRoot.appendingPathComponent("ai_runtime/rife/rife-ncnn-vulkan").path
        ]
        if let root = Self.resolveProjectRoot() {
            candidates.append("\(root)/ai/tools/rife/rife-ncnn-vulkan")
        }
        return candidates.first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath: $0) }
            ?? (Bundle.main.resourceURL?.appendingPathComponent("rife/rife-ncnn-vulkan").path ?? "")
    }

    private var aiRifeModelPath: String {
        var candidates: [String] = [
            Bundle.main.resourceURL?.appendingPathComponent("rife/rife-v4.26").path ?? "",
            Self.appSupportRoot.appendingPathComponent("ai_runtime/rife/rife-v4.26").path
        ]
        if let root = Self.resolveProjectRoot() {
            candidates.append("\(root)/ai/tools/rife/rife-v4.26")
        }
        return candidates.first { !$0.isEmpty && FileManager.default.fileExists(atPath: $0) }
            ?? (Bundle.main.resourceURL?.appendingPathComponent("rife/rife-v4.26").path ?? "")
    }

    private func resolveAIPipelineScript() -> String? {
        if let resURL = Bundle.main.resourceURL?.appendingPathComponent("ai_pipeline.py"),
           FileManager.default.fileExists(atPath: resURL.path) {
            return resURL.path
        }
        if let root = Self.resolveProjectRoot() {
            let p = "\(root)/ai/scripts/ai_pipeline.py"
            if FileManager.default.fileExists(atPath: p) { return p }
        }
        return nil
    }

    private func resolveStemSplitterScript() -> String? {
        if let resURL = Bundle.main.resourceURL?.appendingPathComponent("stem_splitter.py"),
           FileManager.default.fileExists(atPath: resURL.path) {
            return resURL.path
        }
        if let root = Self.resolveProjectRoot() {
            let p = "\(root)/ai/scripts/stem_splitter.py"
            if FileManager.default.fileExists(atPath: p) { return p }
        }
        return nil
    }

    private func resolveToolBinary(named tool: String) -> String? {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("bin/\(tool)").path ?? "",
            Self.appSupportRoot.appendingPathComponent("ai_runtime/bin/\(tool)").path,
            "/opt/homebrew/bin/\(tool)",
            "/usr/local/bin/\(tool)",
            "/usr/bin/\(tool)"
        ]
        return candidates.first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func aiEnvironment() -> [String: String] {
        var extra: [String: String] = [
            "LIVEPHOTO_RIFE_BIN": aiRifeBinPath,
            "LIVEPHOTO_RIFE_MODEL": aiRifeModelPath
        ]
        if let ffmpeg = resolveToolBinary(named: "ffmpeg") {
            extra["LIVEPHOTO_FFMPEG_BIN"] = ffmpeg
        }
        if let ffprobe = resolveToolBinary(named: "ffprobe") {
            extra["LIVEPHOTO_FFPROBE_BIN"] = ffprobe
        }
        if let root = Self.resolveProjectRoot() {
            extra["LIVEPHOTO_STUDIO_ROOT"] = root
        }
        return SubprocessRunner.sanitizedEnvironment(extra: extra)
    }

    func installManagedAIRuntimeIfNeeded(onComplete: @escaping @MainActor (Bool, String) -> Void) {
        if let urlStr = ProcessInfo.processInfo.environment["LIVEPHOTO_AI_RUNTIME_URL"],
           let expectedSHA = ProcessInfo.processInfo.environment["LIVEPHOTO_AI_RUNTIME_SHA256"],
           let archiveURL = URL(string: urlStr) {
            aiInstallerBusy = true
            aiInstallerStatus = "Lade lokales KI-Runtime Paket (SHA-256 verifiziert)…"
            Task {
                do {
                    let (tempFile, _) = try await URLSession.shared.download(from: archiveURL)
                    let data = try Data(contentsOf: tempFile)
                    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                    guard digest.caseInsensitiveCompare(expectedSHA) == .orderedSame else {
                        try? FileManager.default.removeItem(at: tempFile)
                        self.aiInstallerBusy = false
                        onComplete(false, "SHA-256 Prüfsummenfehler bei KI-Runtime-Download.")
                        return
                    }
                    let runtimeDir = Self.appSupportRoot.appendingPathComponent("ai_runtime", isDirectory: true)
                    let exitCode: Int32 = try await Task.detached(priority: .userInitiated) {
                        try FileManager.default.createDirectory(at: runtimeDir, withIntermediateDirectories: true)
                        let proc = Process()
                        proc.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
                        proc.arguments = ["-xzf", tempFile.path, "-C", runtimeDir.path]
                        try proc.run()
                        proc.waitUntilExit()
                        try? FileManager.default.removeItem(at: tempFile)
                        return proc.terminationStatus
                    }.value
                    self.aiInstallerBusy = false
                    if exitCode == 0 {
                        onComplete(true, "KI-Runtime installiert.")
                    } else {
                        onComplete(false, "Entpacken der KI-Runtime fehlgeschlagen.")
                    }
                } catch {
                    self.aiInstallerBusy = false
                    onComplete(false, "KI-Runtime Download fehlgeschlagen: \(error.localizedDescription)")
                }
            }
            return
        }

        if let root = Self.resolveProjectRoot() {
            let setupScript = "\(root)/scripts/setup_ai_env.sh"
            if FileManager.default.isExecutableFile(atPath: setupScript) {
                aiInstallerBusy = true
                aiInstallerStatus = "Initialisiere lokale KI-Runtime & Modelle…"
                SubprocessRunner.runWithProgress(
                    executablePath: "/bin/zsh",
                    arguments: [setupScript],
                    environment: aiEnvironment(),
                    onProcessCreated: { _ in },
                    onProgress: { _, msg in
                        if !msg.isEmpty { self.aiInstallerStatus = msg }
                    },
                    onComplete: { [weak self] res in
                        guard let self else { return }
                        self.aiInstallerBusy = false
                        switch res {
                        case .success(let r) where r.terminationStatus == 0:
                            onComplete(true, "Lokale KI-Runtime eingerichtet.")
                        case .success(let r):
                            onComplete(false, r.lastErrorLine ?? "Setup-Code \(r.terminationStatus)")
                        case .failure(let err):
                            onComplete(false, err.localizedDescription)
                        }
                    }
                )
                return
            }
        }

        onComplete(false, "KI-Runtime fehlt unter ~/Library/Application Support/LivePhotoStudio/ai_runtime. Optional mit LIVEPHOTO_AI_RUNTIME_URL oder scripts/build_ai_runtime.sh bereitstellen.")
    }

    func checkAIAvailability() {
        let fm = FileManager.default
        let videoRuntimeOK = fm.isExecutableFile(atPath: aiPythonPath) &&
                             fm.isExecutableFile(atPath: aiRifeBinPath) &&
                             fm.fileExists(atPath: aiRifeModelPath) &&
                             (resolveAIPipelineScript() != nil)
        let stemRuntimeOK = fm.isExecutableFile(atPath: aiPythonPath) &&
                            (resolveStemSplitterScript() != nil)

        // On first launch, reflect actual disk detection automatically
        if !AppSettings.hasExplicitVideoAIPreference() && videoRuntimeOK {
            appSettings.videoAIInstalled = true
        }
        if !AppSettings.hasExplicitStemAIPreference() && stemRuntimeOK {
            appSettings.audioStemAIInstalled = true
        }

        aiAvailable = appSettings.videoAIInstalled && videoRuntimeOK
        stemAvailable = appSettings.audioStemAIInstalled && stemRuntimeOK
    }

    func uninstallVideoAI() {
        aiProcess?.terminate()
        aiProcess = nil
        aiRunning = false
        appSettings.videoAIInstalled = false
        aiSettings.enableDeblur = false
        aiSettings.enableInterpolate = false
        let outDir = Self.appSupportRoot.appendingPathComponent("ai_outputs", isDirectory: true)
        try? FileManager.default.removeItem(at: outDir)
        checkAIAvailability()
        aiInstallerStatus = "Video-KI deaktiviert & Ausgabecache gelöscht."
    }

    func installVideoAI() {
        guard !aiInstallerBusy else { return }
        guard let scriptPath = resolveAIPipelineScript() else {
            aiInstallerStatus = "Video-KI Pipeline-Skript im App-Bundle nicht gefunden."
            return
        }
        guard FileManager.default.isExecutableFile(atPath: aiPythonPath) else {
            installManagedAIRuntimeIfNeeded { [weak self] ok, msg in
                guard let self else { return }
                if ok {
                    self.installVideoAI()
                } else {
                    self.aiInstallerStatus = msg
                }
            }
            return
        }
        aiInstallerBusy = true
        aiInstallerStatus = "Prüfe Video-KI (RIFE + RL-TV)…"
        let py = aiPythonPath
        let env = aiEnvironment()

        SubprocessRunner.runWithProgress(
            executablePath: py,
            arguments: [scriptPath, "--check"],
            environment: env,
            onProcessCreated: { _ in },
            onProgress: { _, _ in },
            onComplete: { [weak self] res in
                guard let self else { return }
                self.aiInstallerBusy = false
                switch res {
                case .success(let r) where r.terminationStatus == 0:
                    self.appSettings.videoAIInstalled = true
                    self.checkAIAvailability()
                    self.aiInstallerStatus = self.aiAvailable
                        ? "Video-KI verifiziert & bereit."
                        : "Video-KI Check OK, aber RIFE-Dateien fehlen."
                case .success(let r):
                    self.aiInstallerStatus = "Video-KI Check fehlgeschlagen: \(r.lastErrorLine ?? "Code \(r.terminationStatus)")"
                case .failure(let err):
                    self.aiInstallerStatus = "Startfehler: \(err.localizedDescription)"
                }
            }
        )
    }

    func uninstallAudioStemAI() {
        stemProcess?.terminate()
        stemProcess = nil
        stemRunning = false
        appSettings.audioStemAIInstalled = false
        stemsReadyForCurrentSource = false
        currentStemsDir = nil
        stemStatusText = ""
        let stemsDir = Self.appSupportRoot.appendingPathComponent("stems", isDirectory: true)
        try? FileManager.default.removeItem(at: stemsDir)
        checkAIAvailability()
        aiInstallerStatus = "Audio Stem-Splitter deaktiviert & Cache gelöscht."
    }

    func installAudioStemAI() {
        guard !aiInstallerBusy else { return }
        guard let scriptPath = resolveStemSplitterScript() else {
            aiInstallerStatus = "Audio Stem-Splitter Skript im App-Bundle nicht gefunden."
            return
        }
        guard FileManager.default.isExecutableFile(atPath: aiPythonPath) else {
            installManagedAIRuntimeIfNeeded { [weak self] ok, msg in
                guard let self else { return }
                if ok {
                    self.installAudioStemAI()
                } else {
                    self.aiInstallerStatus = msg
                }
            }
            return
        }
        aiInstallerBusy = true
        aiInstallerStatus = "Prüfe Audio Stem-Splitter (Demucs)…"
        let py = aiPythonPath
        let env = aiEnvironment()

        SubprocessRunner.runWithProgress(
            executablePath: py,
            arguments: [scriptPath, "--check"],
            environment: env,
            onProcessCreated: { _ in },
            onProgress: { _, _ in },
            onComplete: { [weak self] res in
                guard let self else { return }
                self.aiInstallerBusy = false
                switch res {
                case .success(let r) where r.terminationStatus == 0:
                    self.appSettings.audioStemAIInstalled = true
                    self.checkAIAvailability()
                    self.aiInstallerStatus = self.stemAvailable
                        ? "Audio Stem-Splitter verifiziert & bereit."
                        : "Stem-Splitter Check OK, Runtime unvollständig."
                case .success(let r):
                    self.aiInstallerStatus = "Stem-Splitter Check fehlgeschlagen: \(r.lastErrorLine ?? "Code \(r.terminationStatus)")"
                case .failure(let err):
                    self.aiInstallerStatus = "Startfehler: \(err.localizedDescription)"
                }
            }
        )
    }

    // MARK: - AI Tab Runner (RIFE v4.26 + RL-TV Lens-Blur Removal)

    func runAIPipeline() {
        guard case .video(let inputURL) = source else {
            showStatus("KI-Verarbeitung benötigt ein geladenes Video (.mov / .mp4).", isError: true)
            return
        }
        guard !aiRunning else { return }
        guard let scriptPath = resolveAIPipelineScript() else {
            showStatus("KI-Pipeline-Skript nicht gefunden.", isError: true)
            return
        }

        stopPlayback()
        if originalBackupURL == nil {
            originalBackupURL = inputURL
        }

        let appSup = Self.appSupportRoot.appendingPathComponent("ai_outputs", isDirectory: true)
        try? FileManager.default.createDirectory(at: appSup, withIntermediateDirectories: true)
        pruneDirectory(appSup, keepingNewest: 8)
        let outURL = appSup.appendingPathComponent("AI_\(UUID().uuidString.prefix(8)).mp4")

        var args = [
            scriptPath,
            "--input", inputURL.path,
            "--output", outURL.path,
            "--profile", appSettings.aiProfile.cliArg,
            "--ram-gb", "\(appSettings.ramTier.effectiveGB)"
        ]
        if aiSettings.enableDeblur {
            args.append("--deblur")
            args.append(contentsOf: ["--deblur-strength", aiSettings.deblurStrength.cliArg])
        }
        if aiSettings.enableInterpolate {
            args.append("--interpolate")
            args.append(contentsOf: ["--target-fps", "\(effectiveTargetInterpolationFPS)"])
        }

        aiRunning = true
        aiProgress = 0.02
        aiStatusText = "Starte lokale KI-Engine…"
        clearStatusBanner()

        SubprocessRunner.runWithProgress(
            executablePath: aiPythonPath,
            arguments: args,
            environment: aiEnvironment(),
            onProcessCreated: { [weak self] proc in
                self?.aiProcess = proc
            },
            onProgress: { [weak self] pct, msg in
                self?.aiProgress = pct
                if !msg.isEmpty { self?.aiStatusText = msg }
            },
            onComplete: { [weak self] res in
                guard let self else { return }
                self.aiRunning = false
                self.aiProcess = nil
                switch res {
                case .success(let r):
                    if r.wasCancelled {
                        self.aiStatusText = "KI-Verarbeitung abgebrochen."
                        return
                    }
                    if r.terminationStatus == 0 && FileManager.default.fileExists(atPath: outURL.path) {
                        self.aiProgress = 1.0
                        self.aiStatusText = "KI-Video geladen!"
                        self.stemMixTargetURL = outURL
                        self.loadURLs([outURL], preserveEdits: true)
                        self.showStatus("KI-Verarbeitung fertig & in Vorschau geladen.", isError: false)
                    } else {
                        self.aiStatusText = "KI-Fehler (Exit \(r.terminationStatus))"
                        let detail = r.lastErrorLine ?? "Code \(r.terminationStatus)"
                        self.showStatus("KI-Pipeline fehlgeschlagen: \(detail)", isError: true)
                    }
                case .failure(let err):
                    self.aiStatusText = "Start fehlgeschlagen: \(err.localizedDescription)"
                    self.showStatus(err.localizedDescription, isError: true)
                }
            }
        )
    }

    func cancelAIPipeline() {
        aiProcess?.terminate()
        aiStatusText = "Wird abgebrochen…"
    }

    func restoreOriginalBeforeAI() {
        guard let orig = originalBackupURL else { return }
        originalBackupURL = nil
        stemMixTargetURL = nil
        loadURLs([orig], preserveEdits: true)
        showStatus("Originalvideo wiederhergestellt.", isError: false)
    }

    // MARK: - Local Logic-Style Stem Splitter Runner

    func runStemSplit() {
        guard case .video(let currentURL) = source else {
            showStatus("Stem-Splitter benötigt ein geladenes Video mit Audiospur.", isError: true)
            return
        }
        guard hasAudio else {
            showStatus("Dieses Video enthält keine Audiospur.", isError: true)
            return
        }
        guard !stemRunning else { return }
        guard let scriptPath = resolveStemSplitterScript() else {
            showStatus("Stem-Splitter-Skript nicht gefunden.", isError: true)
            return
        }

        stopPlayback()
        if originalBackupURL == nil {
            originalBackupURL = currentURL
        }
        let sourceForSplit = currentURL
        stemMixTargetURL = sourceForSplit

        let appSup = Self.appSupportRoot.appendingPathComponent("stems", isDirectory: true)
        try? FileManager.default.createDirectory(at: appSup, withIntermediateDirectories: true)
        pruneDirectory(appSup, keepingNewest: 4)
        let stemsDir = appSup.appendingPathComponent("Split_\(UUID().uuidString.prefix(8))", isDirectory: true)
        try? FileManager.default.createDirectory(at: stemsDir, withIntermediateDirectories: true)
        self.currentStemsDir = stemsDir

        let args = [
            scriptPath,
            "--split",
            "--input", sourceForSplit.path,
            "--stems-dir", stemsDir.path,
            "--ram-gb", "\(appSettings.ramTier.effectiveGB)",
            "--profile", appSettings.aiProfile.cliArg
        ]

        stemRunning = true
        stemProgress = 0.03
        stemStatusText = "Starte lokalen Stem-Splitter…"
        stemsReadyForCurrentSource = false

        SubprocessRunner.runWithProgress(
            executablePath: aiPythonPath,
            arguments: args,
            environment: aiEnvironment(),
            onProcessCreated: { [weak self] proc in
                self?.stemProcess = proc
            },
            onProgress: { [weak self] pct, msg in
                self?.stemProgress = pct
                if !msg.isEmpty { self?.stemStatusText = msg }
            },
            onComplete: { [weak self] res in
                guard let self else { return }
                self.stemRunning = false
                self.stemProcess = nil
                switch res {
                case .success(let r):
                    if r.wasCancelled {
                        self.stemStatusText = "Stem-Splitting abgebrochen."
                        return
                    }
                    if r.terminationStatus == 0 {
                        self.stemProgress = 1.0
                        self.stemsReadyForCurrentSource = true
                        self.stemStatusText = "3 Spuren lokal bereit (Hauptperson, Nebenstimmen / Raum, Musik / Sonstiges)."
                    } else {
                        self.stemStatusText = "Stem-Fehler (Exit \(r.terminationStatus))"
                        let detail = r.lastErrorLine ?? "Code \(r.terminationStatus)"
                        self.showStatus("Stem-Splitter fehlgeschlagen: \(detail)", isError: true)
                    }
                case .failure(let err):
                    self.stemStatusText = "Start fehlgeschlagen: \(err.localizedDescription)"
                    self.showStatus(err.localizedDescription, isError: true)
                }
            }
        )
    }

    func applyStemMixToVideo() {
        guard case .video(let currentURL) = source else { return }
        guard let stemsDir = currentStemsDir, stemsReadyForCurrentSource else {
            showStatus("Bitte zuerst Audio in Stems zerlegen.", isError: true)
            return
        }
        guard !stemRunning else { return }
        guard let scriptPath = resolveStemSplitterScript() else { return }

        stopPlayback()
        let baseVideo = stemMixTargetURL ?? currentURL

        let appSup = Self.appSupportRoot.appendingPathComponent("ai_outputs", isDirectory: true)
        try? FileManager.default.createDirectory(at: appSup, withIntermediateDirectories: true)
        pruneDirectory(appSup, keepingNewest: 8)
        let outURL = appSup.appendingPathComponent("StemMix_\(UUID().uuidString.prefix(8)).mp4")

        let otherGain = stemMix.effectiveGain(for: "other")
        let args = [
            scriptPath,
            "--mix",
            "--input", baseVideo.path,
            "--stems-dir", stemsDir.path,
            "--output", outURL.path,
            "--lead", String(format: "%.3f", stemMix.effectiveGain(for: "lead")),
            "--bg-voices", String(format: "%.3f", stemMix.effectiveGain(for: "bg")),
            "--drums", String(format: "%.3f", otherGain),
            "--bass", String(format: "%.3f", otherGain),
            "--other", String(format: "%.3f", otherGain),
            "--denoise", String(format: "%.3f", stemMix.denoiseAmount)
        ]

        stemRunning = true
        stemProgress = 0.1
        stemStatusText = "Mische Stems & wende Rauschunterdrückung an…"

        SubprocessRunner.runWithProgress(
            executablePath: aiPythonPath,
            arguments: args,
            environment: aiEnvironment(),
            onProcessCreated: { [weak self] proc in
                self?.stemProcess = proc
            },
            onProgress: { [weak self] pct, msg in
                self?.stemProgress = pct
                if !msg.isEmpty { self?.stemStatusText = msg }
            },
            onComplete: { [weak self] res in
                guard let self else { return }
                self.stemRunning = false
                self.stemProcess = nil
                switch res {
                case .success(let r):
                    if r.wasCancelled {
                        self.stemStatusText = "Abgebrochen."
                        return
                    }
                    if r.terminationStatus == 0 && FileManager.default.fileExists(atPath: outURL.path) {
                        self.stemProgress = 1.0
                        self.stemStatusText = "Bereinigtes Audio ins Video übernommen!"
                        self.loadURLs([outURL], preserveEdits: true)
                        self.showStatus("Stem-Mix & Störgeräusch-KI aktiv!", isError: false)
                    } else {
                        self.stemStatusText = "Mix-Fehler (Exit \(r.terminationStatus))"
                        let detail = r.lastErrorLine ?? "Code \(r.terminationStatus)"
                        self.showStatus("Stem-Mix fehlgeschlagen: \(detail)", isError: true)
                    }
                case .failure(let err):
                    self.stemStatusText = "Start fehlgeschlagen: \(err.localizedDescription)"
                    self.showStatus(err.localizedDescription, isError: true)
                }
            }
        )
    }

    func cancelStemProcess() {
        stemProcess?.terminate()
        stemStatusText = "Wird abgebrochen…"
    }

    private func pruneDirectory(_ dir: URL, keepingNewest limit: Int) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ), items.count > limit else { return }

        let sorted = items.sorted { a, b in
            let dA = (try? a.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            let dB = (try? b.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return dA > dB
        }
        for stale in sorted.dropFirst(limit) {
            try? fm.removeItem(at: stale)
        }
    }
}
