import Foundation
import LivePhotoCore

struct SubprocessResult: Sendable {
    let terminationStatus: Int32
    let wasCancelled: Bool
    let lastErrorLine: String?
}

enum SubprocessRunner {
    static func sanitizedEnvironment(extra: [String: String] = [:]) -> [String: String] {
        SubprocessHelpers.sanitizedEnvironment(extra: extra)
    }

    private final class OutputState: @unchecked Sendable {
        let lock = NSLock()
        var buffer = ""
        var recentLines: [String] = []
    }

    @MainActor
    static func runWithProgress(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        onProcessCreated: @MainActor (Process) -> Void,
        onProgress: @escaping @Sendable @MainActor (Double, String) -> Void,
        onComplete: @escaping @Sendable @MainActor (Result<SubprocessResult, Error>) -> Void
    ) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executablePath)
        proc.arguments = arguments
        proc.environment = environment

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        // Assign process reference synchronously on @MainActor BEFORE launching so fast exits never race.
        onProcessCreated(proc)

        let state = OutputState()
        let readHandle = pipe.fileHandleForReading
        let writeHandle = pipe.fileHandleForWriting

        @Sendable func ingestLine(_ rawLine: String) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return }
            if let upd = SubprocessHelpers.parseProgressLine(line) {
                Task { @MainActor in
                    onProgress(upd.fraction, upd.message)
                }
            } else {
                state.recentLines.append(line)
                if state.recentLines.count > 25 {
                    state.recentLines.removeFirst(state.recentLines.count - 25)
                }
            }
        }

        readHandle.readabilityHandler = { fh in
            let data = fh.availableData
            if data.isEmpty {
                fh.readabilityHandler = nil
                return
            }
            guard let chunk = String(data: data, encoding: .utf8) else { return }
            state.lock.lock()
            state.buffer += chunk
            while let nl = state.buffer.firstIndex(of: "\n") {
                let line = String(state.buffer[..<nl])
                state.buffer.removeSubrange(...nl)
                ingestLine(line)
            }
            state.lock.unlock()
        }

        // Non-blocking terminationHandler avoids parking a GCD thread in waitUntilExit().
        proc.terminationHandler = { finishedProc in
            readHandle.readabilityHandler = nil
            // Drain any already-buffered bytes without blocking on leaked child FDs.
            let tailData = (try? readHandle.readToEnd()) ?? Data()
            try? readHandle.close()

            state.lock.lock()
            if !tailData.isEmpty, let tailStr = String(data: tailData, encoding: .utf8) {
                state.buffer += tailStr
            }
            if !state.buffer.isEmpty {
                for line in state.buffer.components(separatedBy: .newlines) {
                    ingestLine(line)
                }
                state.buffer = ""
            }
            let lastErr = state.recentLines.last
            let fullTail = state.recentLines.joined(separator: " | ")
            state.lock.unlock()

            let code = finishedProc.terminationStatus
            let wasCancelled = SubprocessHelpers.isCancellation(
                terminationStatus: code,
                isUncaughtSignal: finishedProc.terminationReason == .uncaughtSignal
            )
            if code != 0 && !wasCancelled {
                DiagnosticsLogger.shared.error("Subprocess failed (\(code)): \(fullTail)")
            }
            let result = SubprocessResult(
                terminationStatus: code,
                wasCancelled: wasCancelled,
                lastErrorLine: lastErr
            )
            Task { @MainActor in
                onComplete(.success(result))
            }
        }

        do {
            try proc.run()
            // Close parent's write handle immediately after launch so EOF arrives cleanly on child exit.
            try? writeHandle.close()
        } catch {
            readHandle.readabilityHandler = nil
            try? readHandle.close()
            try? writeHandle.close()
            DiagnosticsLogger.shared.error("Subprocess launch error: \(error.localizedDescription)")
            Task { @MainActor in
                onComplete(.failure(error))
            }
        }
    }
}
