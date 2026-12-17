import AppKit
import Foundation
import LivePhotoCore

extension MediaViewModel {

    // MARK: - Export Actions

    func exportPVTWithSavePanel() {
        guard let source else { return }
        let panel = NSSavePanel()
        panel.title = "Als Apple Live Photo (.pvt) speichern"
        panel.nameFieldStringValue = "LivePhoto_\(editState.resolution.label).pvt"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, var url = panel.url else { return }
        if url.pathExtension.lowercased() != "pvt" {
            url = url.appendingPathExtension("pvt")
        }

        let targetURL = url
        runExportTask {
            try await LivePhotoExporter.shared.exportAsPVT(
                source: source,
                state: self.editState,
                keyTimeSeconds: self.keyTimeSeconds,
                destinationPVT: targetURL
            ) { p in
                Task { @MainActor in self.exportProgress = p }
            }
            return ("Gespeichert: \(targetURL.lastPathComponent)", targetURL)
        }
    }

    func exportLoosePairWithPanel() {
        guard let source else { return }
        let panel = NSOpenPanel()
        panel.title = "Zielordner für .HEIC + .MOV Paar wählen"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        let baseName = "IMG_LIVE_\(editState.resolution.label)"
        let heicTarget = folder.appendingPathComponent("\(baseName).HEIC")
        runExportTask {
            try await LivePhotoExporter.shared.exportAsLoosePair(
                source: source,
                state: self.editState,
                keyTimeSeconds: self.keyTimeSeconds,
                folderURL: folder,
                baseName: baseName
            ) { p in
                Task { @MainActor in self.exportProgress = p }
            }
            return ("Paar gespeichert: \(baseName).HEIC + .MOV", heicTarget)
        }
    }

    func importDirectlyToApplePhotos() {
        guard let source else { return }
        runExportTask {
            let assetId = try await LivePhotoExporter.shared.importToApplePhotos(
                source: source,
                state: self.editState,
                keyTimeSeconds: self.keyTimeSeconds
            ) { p in
                Task { @MainActor in self.exportProgress = p }
            }
            return ("Direkt in Apple Fotos importiert (ID: \(assetId.prefix(8))…)", nil)
        }
    }

    func cancelExport() {
        exportTask?.cancel()
        exportTask = nil
        isExporting = false
        showStatus("Export abgebrochen.", isError: false)
    }

    private func runExportTask(_ operation: @escaping @Sendable () async throws -> (String, URL?)) {
        exportTask?.cancel()
        stopPlayback()
        isExporting = true
        exportProgress = 0.0
        clearStatusBanner()

        exportTask = Task {
            do {
                let (msg, exportedURL) = try await operation()
                guard !Task.isCancelled else { return }
                self.isExporting = false
                self.exportProgress = 1.0
                self.exportTask = nil
                self.showStatus(msg, isError: false, exportedURL: exportedURL)
                DiagnosticsLogger.shared.info("Export succeeded: \(msg)")
            } catch is CancellationError {
                self.isExporting = false
                self.exportTask = nil
                self.showStatus("Export abgebrochen.", isError: false)
            } catch {
                self.isExporting = false
                self.exportTask = nil
                let denied: Bool
                if case ExportError.photosPermissionDenied = error {
                    denied = true
                } else {
                    denied = false
                }
                DiagnosticsLogger.shared.error("Export failed: \(error.localizedDescription)")
                self.showStatus(error.localizedDescription, isError: true, photosPermissionDenied: denied)
            }
        }
    }
}
