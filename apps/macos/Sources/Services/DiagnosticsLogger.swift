import AppKit
import Foundation
import os

final class DiagnosticsLogger: @unchecked Sendable {
    static let shared = DiagnosticsLogger()

    private let osLog = Logger(subsystem: "com.richard.LivePhotoStudio", category: "Studio")
    private let lock = NSLock()
    private let logFileURL: URL
    private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private init() {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Logs/LivePhotoStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        logFileURL = dir.appendingPathComponent("livephotostudio.log")
        rotateIfNeededLocked()
    }

    var currentLogURL: URL { logFileURL }

    func info(_ message: String) {
        osLog.info("\(message, privacy: .public)")
        append(level: "INFO", message: message)
    }

    func error(_ message: String) {
        osLog.error("\(message, privacy: .public)")
        append(level: "ERROR", message: message)
    }

    func openLogsInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([logFileURL])
    }

    private func rotateIfNeededLocked() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: logFileURL.path),
              let size = attrs[.size] as? NSNumber,
              size.intValue > 2_000_000 else { return }
        let backup = logFileURL.deletingPathExtension().appendingPathExtension("prev.log")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: logFileURL, to: backup)
    }

    private func append(level: String, message: String) {
        lock.lock()
        defer { lock.unlock() }
        rotateIfNeededLocked()
        let stamp = isoFormatter.string(from: Date())
        let line = "[\(stamp)] [\(level)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if !FileManager.default.fileExists(atPath: logFileURL.path) {
            FileManager.default.createFile(atPath: logFileURL.path, contents: data)
            return
        }
        if let fh = try? FileHandle(forWritingTo: logFileURL) {
            _ = try? fh.seekToEnd()
            try? fh.write(contentsOf: data)
            try? fh.close()
        }
    }
}
