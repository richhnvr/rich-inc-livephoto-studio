@preconcurrency import AppKit
import CryptoKit
import Foundation
import LivePhotoCore
import SwiftUI

enum AppUpdateState: Equatable {
    case idle
    case checking
    case upToDate(checkedAt: Date)
    case available(AppReleaseInfo)
    case downloading(progress: Double, status: String)
    case installing(status: String)
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    var availableRelease: AppReleaseInfo? {
        if case .available(let release) = self { return release }
        return nil
    }
}

private final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var completedTempURL: URL?

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func waitForCompletion(task: URLSessionDownloadTask) async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                lock.lock()
                self.continuation = cont
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        onProgress(fraction)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Move downloaded file out of URLSession's ephemeral location before returning
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("LPS_Update_\(UUID().uuidString.prefix(8)).dmg")
        do {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: location, to: dest)
            lock.lock()
            completedTempURL = dest
            lock.unlock()
        } catch {
            finish(with: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(with: .failure(error))
            return
        }
        lock.lock()
        let url = completedTempURL
        lock.unlock()
        if let url {
            finish(with: .success(url))
        } else {
            finish(with: .failure(NSError(domain: "AppUpdateManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Heruntergeladene Update-Datei fehlt."])))
        }
    }

    private func finish(with result: Result<URL, Error>) {
        lock.lock()
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(with: result)
    }
}

@MainActor
final class AppUpdateManager: ObservableObject {
    @Published var state: AppUpdateState = .idle
    @Published var autoCheckEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoCheckEnabled, forKey: Self.kAutoCheckUpdates)
        }
    }

    private static let kAutoCheckUpdates = "LPS.autoCheckUpdates"
    private var activeTask: Task<Void, Never>?

    let currentVersion: String
    let buildNumber: String
    let repositorySlug: String

    var repositoryWebURL: URL {
        URL(string: "https://github.com/\(repositorySlug)")!
    }

    var releasesPageURL: URL {
        URL(string: "https://github.com/\(repositorySlug)/releases")!
    }

    init() {
        let info = Bundle.main.infoDictionary
        self.currentVersion = (info?["CFBundleShortVersionString"] as? String) ?? "2.4.0"
        self.buildNumber = (info?["CFBundleVersion"] as? String) ?? "6"

        if let envRepo = ProcessInfo.processInfo.environment["LIVEPHOTO_UPDATE_REPO"], !envRepo.isEmpty {
            self.repositorySlug = envRepo
        } else if let plistRepo = info?["LPSGitHubRepository"] as? String, !plistRepo.isEmpty {
            self.repositorySlug = plistRepo
        } else {
            self.repositorySlug = "richhnvr/rich-inc-livephoto-studio"
        }

        self.autoCheckEnabled = UserDefaults.standard.bool(forKey: Self.kAutoCheckUpdates)
    }

    func cancelActiveOperation() {
        activeTask?.cancel()
        activeTask = nil
        if state.isBusy {
            state = .idle
        }
    }

    func checkForUpdates(userInitiated: Bool = true) {
        if case .downloading = state { return }
        if case .installing = state { return }

        activeTask?.cancel()
        state = .checking

        let slug = repositorySlug
        let current = currentVersion
        let apiURLString = "https://api.github.com/repos/\(slug)/releases/latest"

        activeTask = Task { [weak self] in
            guard let self else { return }
            guard let url = URL(string: apiURLString) else {
                self.state = .failed("Ungültige Update-URL konfiguriert.")
                return
            }

            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("LivePhotoStudio/\(current)", forHTTPHeaderField: "User-Agent")

            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                try Task.checkCancellation()

                if let http = response as? HTTPURLResponse {
                    switch http.statusCode {
                    case 200:
                        break
                    case 404:
                        if userInitiated {
                            self.state = .failed("Auf GitHub (\(slug)) wurde noch kein Release veröffentlicht.")
                        } else {
                            self.state = .idle
                        }
                        return
                    case 403:
                        if userInitiated {
                            self.state = .failed("GitHub API-Limit erreicht. Bitte in wenigen Minuten erneut versuchen.")
                        } else {
                            self.state = .idle
                        }
                        return
                    default:
                        if userInitiated {
                            self.state = .failed("Update-Server antwortete mit Status \(http.statusCode).")
                        } else {
                            self.state = .idle
                        }
                        return
                    }
                }

                let release = try AppUpdateParser.parseGitHubRelease(data: data)
                if AppUpdateParser.isUpdateAvailable(currentVersion: current, remoteVersion: release.tagName) {
                    self.state = .available(release)
                    DiagnosticsLogger.shared.info("Update verfügbar: \(release.tagName) (aktuell: \(current))")
                } else {
                    self.state = .upToDate(checkedAt: Date())
                    DiagnosticsLogger.shared.info("App ist aktuell (\(current), GitHub: \(release.tagName))")
                }
            } catch is CancellationError {
                self.state = .idle
            } catch {
                if userInitiated {
                    self.state = .failed("Update-Prüfung fehlgeschlagen: \(error.localizedDescription)")
                } else {
                    self.state = .idle
                }
            }
        }
    }

    func installAvailableUpdate() {
        guard let release = state.availableRelease else { return }
        guard let dmgAsset = release.dmgAsset else {
            NSWorkspace.shared.open(release.htmlURL)
            return
        }

        activeTask?.cancel()
        state = .downloading(progress: 0.02, status: "Lade \(dmgAsset.name)…")

        let expectedBundleID = Bundle.main.bundleIdentifier ?? "com.richard.LivePhotoStudio"
        let currentBundleURL = Bundle.main.bundleURL

        activeTask = Task { [weak self] in
            guard let self else { return }
            var downloadedDMG: URL? = nil
            var mountPoint: String? = nil

            do {
                // 1. Download DMG with progress
                let delegate = UpdateDownloadDelegate { [weak self] fraction in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let pct = Int((fraction * 100).rounded())
                        self.state = .downloading(progress: fraction, status: "Lade \(dmgAsset.name)… \(pct) %")
                    }
                }
                let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
                defer { session.finishTasksAndInvalidate() }

                var dmgReq = URLRequest(url: dmgAsset.downloadURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 300)
                dmgReq.setValue("LivePhotoStudio/\(self.currentVersion)", forHTTPHeaderField: "User-Agent")
                let dlTask = session.downloadTask(with: dmgReq)
                let dmgURL = try await delegate.waitForCompletion(task: dlTask)
                downloadedDMG = dmgURL
                try Task.checkCancellation()

                // 2. Verify SHA-256 if checksum asset is present
                if let shaAsset = release.sha256Asset {
                    self.state = .installing(status: "Verifiziere SHA-256-Prüfsumme…")
                    var shaReq = URLRequest(url: shaAsset.downloadURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
                    shaReq.setValue("LivePhotoStudio/\(self.currentVersion)", forHTTPHeaderField: "User-Agent")
                    let (shaData, _) = try await URLSession.shared.data(for: shaReq)
                    guard let shaText = String(data: shaData, encoding: .utf8),
                          let expectedHash = AppUpdateParser.parseSHA256Checksum(from: shaText, expectedFileName: dmgAsset.name) else {
                        throw NSError(domain: "AppUpdateManager", code: -2, userInfo: [
                            NSLocalizedDescriptionKey: "SHA-256-Prüfsumme im Release konnte nicht gelesen werden."
                        ])
                    }

                    let actualHash = try await Task.detached(priority: .userInitiated) {
                        try Self.sha256Hex(of: dmgURL)
                    }.value

                    guard actualHash.caseInsensitiveCompare(expectedHash) == .orderedSame else {
                        throw NSError(domain: "AppUpdateManager", code: -3, userInfo: [
                            NSLocalizedDescriptionKey: "Sicherheitsprüfung fehlgeschlagen: SHA-256-Prüfsumme stimmt nicht überein."
                        ])
                    }
                }

                try Task.checkCancellation()

                // 3. Mount DMG read-only, validate bundle ID & signature, stage new .app
                self.state = .installing(status: "Öffne Update-Abbild & prüfe Signatur…")
                let stagedResult = try await Task.detached(priority: .userInitiated) { () -> (stagedApp: URL, stagingRoot: URL, mountedVolume: String) in
                    let volumePath = try Self.attachDMGReadOnly(at: dmgURL)
                    do {
                        let volumeURL = URL(fileURLWithPath: volumePath, isDirectory: true)
                        let items = try FileManager.default.contentsOfDirectory(
                            at: volumeURL,
                            includingPropertiesForKeys: [.isDirectoryKey],
                            options: [.skipsHiddenFiles]
                        )
                        guard let appInDMG = items.first(where: { $0.pathExtension.lowercased() == "app" }) else {
                            throw NSError(domain: "AppUpdateManager", code: -4, userInfo: [
                                NSLocalizedDescriptionKey: "Im Update-Abbild wurde keine .app-Datei gefunden."
                            ])
                        }

                        // Validate CFBundleIdentifier matches
                        let plistURL = appInDMG.appendingPathComponent("Contents/Info.plist")
                        if let plistData = try? Data(contentsOf: plistURL),
                           let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
                           let newBundleID = plist["CFBundleIdentifier"] as? String,
                           newBundleID != expectedBundleID {
                            throw NSError(domain: "AppUpdateManager", code: -5, userInfo: [
                                NSLocalizedDescriptionKey: "Bundle-ID stimmt nicht überein (\(newBundleID))."
                            ])
                        }

                        // Verify code signature integrity
                        let sigOK = Self.verifyCodeSignature(of: appInDMG)
                        guard sigOK else {
                            throw NSError(domain: "AppUpdateManager", code: -6, userInfo: [
                                NSLocalizedDescriptionKey: "Signaturprüfung der neuen App-Version fehlgeschlagen."
                            ])
                        }

                        // Copy into a temporary staging directory before detaching DMG
                        let stagingRoot = FileManager.default.temporaryDirectory
                            .appendingPathComponent("LPS_UpdateStage_\(UUID().uuidString.prefix(8))", isDirectory: true)
                        try FileManager.default.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
                        let stagedApp = stagingRoot.appendingPathComponent(appInDMG.lastPathComponent, isDirectory: true)
                        try FileManager.default.copyItem(at: appInDMG, to: stagedApp)

                        return (stagedApp, stagingRoot, volumePath)
                    } catch {
                        Self.detachDMG(at: volumePath)
                        throw error
                    }
                }.value

                mountPoint = stagedResult.mountedVolume
                Self.detachDMG(at: stagedResult.mountedVolume)
                mountPoint = nil
                try? FileManager.default.removeItem(at: dmgURL)
                downloadedDMG = nil

                // 4. Determine target .app path & launch atomic replacement helper
                self.state = .installing(status: "Installiere Update & starte LivePhoto Studio neu…")
                let targetAppURL = Self.resolveInstallTarget(currentBundleURL: currentBundleURL, appName: stagedResult.stagedApp.lastPathComponent)

                try Self.launchReplacementScript(
                    stagedApp: stagedResult.stagedApp,
                    stagingRoot: stagedResult.stagingRoot,
                    targetApp: targetAppURL,
                    currentPID: ProcessInfo.processInfo.processIdentifier
                )

                DiagnosticsLogger.shared.info("Update-Helfer gestartet für \(release.tagName) -> \(targetAppURL.path)")
                try? await Task.sleep(nanoseconds: 250_000_000)
                NSApp.terminate(nil)
            } catch is CancellationError {
                if let mp = mountPoint { Self.detachDMG(at: mp) }
                if let dmg = downloadedDMG { try? FileManager.default.removeItem(at: dmg) }
                self.state = .available(release)
            } catch {
                if let mp = mountPoint { Self.detachDMG(at: mp) }
                if let dmg = downloadedDMG { try? FileManager.default.removeItem(at: dmg) }
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: - Helpers (Non-isolated for detached execution)

    nonisolated private static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func attachDMGReadOnly(at dmgURL: URL) throws -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        proc.arguments = ["attach", "-nobrowse", "-readonly", "-plist", dmgURL.path]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        try proc.run()
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        guard proc.terminationStatus == 0,
              let plist = try? PropertyListSerialization.propertyList(from: outData, format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let mount = entities.compactMap({ $0["mount-point"] as? String }).first else {
            throw NSError(domain: "AppUpdateManager", code: -7, userInfo: [
                NSLocalizedDescriptionKey: "Update-DMG konnte nicht eingebunden werden."
            ])
        }
        return mount
    }

    nonisolated private static func detachDMG(at mountPoint: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        proc.arguments = ["detach", mountPoint, "-quiet"]
        try? proc.run()
        proc.waitUntilExit()
    }

    nonisolated private static func verifyCodeSignature(of appURL: URL) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        proc.arguments = ["--verify", "--deep", "--strict", appURL.path]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    nonisolated private static func resolveInstallTarget(currentBundleURL: URL, appName: String) -> URL {
        let path = currentBundleURL.path
        // If launched from a read-only DMG or AppTranslocation, install cleanly into /Applications
        if path.hasPrefix("/Volumes/") || path.contains("AppTranslocation") || currentBundleURL.pathExtension.lowercased() != "app" {
            return URL(fileURLWithPath: "/Applications", isDirectory: true).appendingPathComponent(appName, isDirectory: true)
        }
        return currentBundleURL
    }

    nonisolated private static func shellQuote(_ raw: String) -> String {
        "'" + raw.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    nonisolated private static func launchReplacementScript(
        stagedApp: URL,
        stagingRoot: URL,
        targetApp: URL,
        currentPID: Int32
    ) throws {
        let scriptURL = stagingRoot.appendingPathComponent("apply_update.sh")
        let parentDir = targetApp.deletingLastPathComponent().path
        let backupPath = targetApp.path + ".update-backup"

        let script = """
        #!/bin/sh
        set -eu
        PID=\(currentPID)
        STAGED=\(shellQuote(stagedApp.path))
        STAGING_ROOT=\(shellQuote(stagingRoot.path))
        TARGET=\(shellQuote(targetApp.path))
        PARENT=\(shellQuote(parentDir))
        BACKUP=\(shellQuote(backupPath))

        i=0
        while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 60 ]; do
          sleep 0.25
          i=$((i + 1))
        done

        swap_direct() {
          rm -rf "$BACKUP"
          if [ -e "$TARGET" ]; then
            mv "$TARGET" "$BACKUP"
          fi
          if mv "$STAGED" "$TARGET"; then
            rm -rf "$BACKUP"
          else
            if [ -e "$BACKUP" ]; then
              mv "$BACKUP" "$TARGET"
            fi
            exit 1
          fi
        }

        if [ -w "$PARENT" ]; then
          swap_direct
        else
          /usr/bin/osascript -e "do shell script \\"rm -rf '$BACKUP' && ([ ! -e '$TARGET' ] || mv '$TARGET' '$BACKUP') && mv '$STAGED' '$TARGET' && rm -rf '$BACKUP'\\" with administrator privileges"
        fi

        /usr/bin/open -n "$TARGET"
        rm -rf "$STAGING_ROOT"
        """

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [scriptURL.path]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
    }
}
