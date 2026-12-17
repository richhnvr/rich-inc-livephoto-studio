import Foundation

/// Thread-safe lock-protected value box for `@Sendable` callbacks under strict concurrency.
public final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value

    public init(_ initialValue: Value) {
        self.storage = initialValue
    }

    public func get() -> Value {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    public func set(_ newValue: Value) {
        lock.lock()
        storage = newValue
        lock.unlock()
    }

    @discardableResult
    public func withLock<Result>(_ body: (inout Value) -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body(&storage)
    }
}

public enum SubprocessHelpers {
    public struct ProgressUpdate: Equatable, Sendable {
        public let fraction: Double
        public let message: String

        public init(fraction: Double, message: String) {
            self.fraction = fraction
            self.message = message
        }
    }

    public static func sanitizedEnvironment(
        base: [String: String] = ProcessInfo.processInfo.environment,
        extra: [String: String] = [:]
    ) -> [String: String] {
        var env = base
        for key in Array(env.keys) {
            if key == "PYTHONPATH" || key == "PYTHONHOME" || key.hasPrefix("DYLD_") {
                env.removeValue(forKey: key)
            }
        }
        let currentPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let requiredBins = ["/opt/homebrew/bin", "/usr/local/bin"]
        var parts = currentPath.split(separator: ":").map(String.init)
        for p in requiredBins where !parts.contains(p) {
            parts.insert(p, at: 0)
        }
        env["PATH"] = parts.joined(separator: ":")
        for (k, v) in extra {
            env[k] = v
        }
        return env
    }

    public static func parseProgressLine(_ rawLine: String) -> ProgressUpdate? {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("PROGRESS ") else { return nil }
        let parts = line.dropFirst(9).split(separator: " ", maxSplits: 1)
        guard let pct = Double(parts.first ?? "0") else { return nil }
        let msg = parts.count > 1 ? String(parts[1]) : ""
        let clamped = min(1.0, max(0.0, pct / 100.0))
        return ProgressUpdate(fraction: clamped, message: msg)
    }

    public static func isCancellation(terminationStatus: Int32, isUncaughtSignal: Bool) -> Bool {
        isUncaughtSignal || terminationStatus == 143 || terminationStatus == 130
    }
}
