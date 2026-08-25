import Foundation
import os

struct ProcessResult: Sendable {
    let stdout: String
    let stderr: String
    let exitCode: Int32

    var combinedOutput: String {
        [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

enum ProcessRunnerError: LocalizedError {
    case launchFailed(String)
    case timedOut
    case cancelled

    var errorDescription: String? {
        switch self {
        case .launchFailed(let message): message
        case .timedOut: "The ADB command timed out."
        case .cancelled: "The command was cancelled."
        }
    }
}

nonisolated private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func string() -> String {
        lock.lock()
        defer { lock.unlock() }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

nonisolated private final class ProcessCompletionState: @unchecked Sendable {
    private let lock = NSLock()
    private var didFinish = false
    private var timeoutWorkItem: DispatchWorkItem?

    func claimCompletion() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !didFinish else { return false }
        didFinish = true
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        return true
    }

    func setTimeoutWorkItem(_ item: DispatchWorkItem) {
        lock.lock()
        if didFinish {
            item.cancel()
        } else {
            timeoutWorkItem = item
        }
        lock.unlock()
    }
}

final class ProcessRunner {
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ADBTransfer", category: "ProcessRunner")

    func run(
        executable: URL,
        arguments: [String],
        timeout: TimeInterval? = nil,
        onLaunch: ((Process) -> Void)? = nil,
        onOutput: ((String) -> Void)? = nil
    ) async throws -> ProcessResult {
        let process = Process()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        let stdoutBuffer = OutputBuffer()
        let stderrBuffer = OutputBuffer()

        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        func installHandler(_ handle: FileHandle, buffer: OutputBuffer) {
            handle.readabilityHandler = { fileHandle in
                let chunk = fileHandle.availableData
                guard !chunk.isEmpty else { return }
                buffer.append(chunk)
                if let text = String(data: chunk, encoding: .utf8), !text.isEmpty {
                    onOutput?(text)
                }
            }
        }

        installHandler(stdoutPipe.fileHandleForReading, buffer: stdoutBuffer)
        installHandler(stderrPipe.fileHandleForReading, buffer: stderrBuffer)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let completionState = ProcessCompletionState()

                @Sendable func finish(_ result: Result<ProcessResult, Error>) {
                    guard completionState.claimCompletion() else { return }
                    stdoutPipe.fileHandleForReading.readabilityHandler = nil
                    stderrPipe.fileHandleForReading.readabilityHandler = nil
                    stdoutBuffer.append(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
                    stderrBuffer.append(stderrPipe.fileHandleForReading.readDataToEndOfFile())
                    continuation.resume(with: result)
                }

                process.terminationHandler = { process in
                    finish(.success(ProcessResult(
                        stdout: stdoutBuffer.string(),
                        stderr: stderrBuffer.string(),
                        exitCode: process.terminationStatus
                    )))
                }

                do {
                    try process.run()
                    onLaunch?(process)
                    self.logger.debug("ADB launched with \(arguments.count, privacy: .public) arguments")
                } catch {
                    finish(.failure(ProcessRunnerError.launchFailed(error.localizedDescription)))
                    return
                }

                if let timeout {
                    let item = DispatchWorkItem {
                        guard process.isRunning else { return }
                        process.terminate()
                        finish(.failure(ProcessRunnerError.timedOut))
                    }
                    completionState.setTimeoutWorkItem(item)
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: item)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
