import Foundation
import os

enum ADBServiceError: LocalizedError {
    case binaryMissing
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .binaryMissing:
            "ADB is missing from the application bundle. Reinstall ADBTransfer."
        case .commandFailed(let message):
            message.isEmpty ? "ADB command failed." : message
        }
    }
}

final class ADBService {
    private let runner = ProcessRunner()
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ADBTransfer", category: "ADB")

    let executableURL: URL

    init() throws {
        let candidates = [
            Bundle.main.url(forResource: "adb", withExtension: nil, subdirectory: "platform-tools"),
            Bundle.main.url(forResource: "adb", withExtension: nil)
        ]
        guard let url = candidates.compactMap({ $0 }).first,
              FileManager.default.isExecutableFile(atPath: url.path) else {
            throw ADBServiceError.binaryMissing
        }
        executableURL = url
    }

    func validate() async throws -> String {
        let result = try await runner.run(executable: executableURL, arguments: ["version"], timeout: 10)
        guard result.exitCode == 0 else { throw ADBServiceError.commandFailed(result.combinedOutput) }
        return result.stdout.split(separator: "\n").first.map(String.init) ?? "Android Debug Bridge"
    }

    func ensureServer() async throws {
        let result = try await runner.run(executable: executableURL, arguments: ["start-server"], timeout: 15)
        guard result.exitCode == 0 else { throw ADBServiceError.commandFailed(result.combinedOutput) }
    }

    func restartServer() async throws {
        _ = try await runner.run(executable: executableURL, arguments: ["kill-server"], timeout: 10)
        try await ensureServer()
    }

    func listDevices() async throws -> [AndroidDevice] {
        let result = try await runner.run(executable: executableURL, arguments: ["devices", "-l"], timeout: 10)
        guard result.exitCode == 0 else { throw ADBServiceError.commandFailed(result.combinedOutput) }

        return result.stdout.split(separator: "\n").dropFirst().compactMap { line in
            let columns = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard columns.count >= 2 else { return nil }
            let state: DeviceState
            switch columns[1] {
            case "device": state = .connected
            case "unauthorized": state = .unauthorized
            case "offline": state = .offline
            default: state = .error
            }
            var device = AndroidDevice(serial: columns[0], state: state)
            for field in columns.dropFirst(2) {
                let pair = field.split(separator: ":", maxSplits: 1).map(String.init)
                guard pair.count == 2 else { continue }
                switch pair[0] {
                case "model": device.model = pair[1].replacingOccurrences(of: "_", with: " ")
                case "product": device.product = pair[1]
                case "transport_id": device.transportID = pair[1]
                default: break
                }
            }
            return device
        }
    }

    func metadata(for device: AndroidDevice) async -> AndroidDevice {
        guard device.state == .connected else { return device }
        do {
            let result = try await runner.run(
                executable: executableURL,
                arguments: ["-s", device.serial, "shell", "getprop"],
                timeout: 10
            )
            guard result.exitCode == 0 else { return device }
            var enriched = device
            let properties = parseProperties(result.stdout)
            enriched.manufacturer = properties["ro.product.manufacturer"] ?? device.manufacturer
            enriched.model = properties["ro.product.model"] ?? device.model
            enriched.product = properties["ro.product.name"] ?? device.product
            enriched.androidVersion = properties["ro.build.version.release"] ?? ""
            return enriched
        } catch {
            logger.warning("Could not load device metadata: \(error.localizedDescription, privacy: .public)")
            return device
        }
    }

    private func parseProperties(_ output: String) -> [String: String] {
        var properties: [String: String] = [:]
        let regex = try? NSRegularExpression(pattern: #"^\[([^]]+)\]: \[(.*)\]$"#)
        for line in output.split(separator: "\n").map(String.init) {
            let range = NSRange(line.startIndex..., in: line)
            guard let match = regex?.firstMatch(in: line, range: range), match.numberOfRanges == 3,
                  let keyRange = Range(match.range(at: 1), in: line),
                  let valueRange = Range(match.range(at: 2), in: line) else { continue }
            properties[String(line[keyRange])] = String(line[valueRange])
        }
        return properties
    }

    func connect(host: String, port: Int) async throws -> String {
        let endpoint = "\(host):\(port)"
        let result = try await runner.run(executable: executableURL, arguments: ["connect", endpoint], timeout: 20)
        let output = result.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.exitCode == 0, !output.localizedCaseInsensitiveContains("failed"),
              !output.localizedCaseInsensitiveContains("cannot") else {
            throw ADBServiceError.commandFailed(output)
        }
        return output
    }

    func pair(host: String, port: Int, code: String) async throws -> String {
        let endpoint = "\(host):\(port)"
        let result = try await runner.run(executable: executableURL, arguments: ["pair", endpoint, code], timeout: 30)
        let output = result.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.exitCode == 0, output.localizedCaseInsensitiveContains("success") else {
            throw ADBServiceError.commandFailed(output)
        }
        return output
    }

    func disconnect(serial: String) async throws {
        let result = try await runner.run(executable: executableURL, arguments: ["disconnect", serial], timeout: 10)
        guard result.exitCode == 0 else { throw ADBServiceError.commandFailed(result.combinedOutput) }
    }

    func checkMDNS() async throws -> String {
        let result = try await runner.run(executable: executableURL, arguments: ["mdns", "check"], timeout: 10)
        let output = result.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.exitCode == 0 else { throw ADBServiceError.commandFailed(output) }
        return output
    }

    func mdnsServices() async throws -> [ADBMDNSService] {
        let result = try await runner.run(executable: executableURL, arguments: ["mdns", "services"], timeout: 10)
        guard result.exitCode == 0 else { throw ADBServiceError.commandFailed(result.combinedOutput) }

        return result.stdout.split(separator: "\n").compactMap { rawLine in
            let columns = rawLine.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard columns.count >= 3,
                  columns[1].hasPrefix("_adb"),
                  let endpoint = parseMDNSEndpoint(columns[2]) else { return nil }
            return ADBMDNSService(name: columns[0], type: columns[1], host: endpoint.host, port: endpoint.port)
        }
    }

    private func parseMDNSEndpoint(_ value: String) -> (host: String, port: Int)? {
        if value.hasPrefix("["), let closingBracket = value.lastIndex(of: "]") {
            let host = String(value[value.index(after: value.startIndex)..<closingBracket])
            let portStart = value.index(closingBracket, offsetBy: 2, limitedBy: value.endIndex) ?? value.endIndex
            guard portStart < value.endIndex, let port = Int(value[portStart...]) else { return nil }
            return (host, port)
        }
        guard let separator = value.lastIndex(of: ":"),
              let port = Int(value[value.index(after: separator)...]) else { return nil }
        return (String(value[..<separator]), port)
    }

    func prepareDestination(serial: String, path: String) async throws {
        let result = try await runner.run(
            executable: executableURL,
            arguments: ["-s", serial, "shell", "mkdir", "-p", path],
            timeout: 15
        )
        guard result.exitCode == 0 else { throw ADBServiceError.commandFailed(result.combinedOutput) }

        let check = try await runner.run(
            executable: executableURL,
            arguments: ["-s", serial, "shell", "test", "-d", path],
            timeout: 10
        )
        guard check.exitCode == 0 else { throw ADBServiceError.commandFailed(check.combinedOutput) }
    }

    func push(
        serial: String,
        source: URL,
        destination: String,
        onLaunch: @escaping (Process) -> Void,
        onProgress: @escaping (Double) -> Void
    ) async throws {
        let regex = try? NSRegularExpression(pattern: #"(\d{1,3})%"#)
        let result = try await runner.run(
            executable: executableURL,
            arguments: ["-s", serial, "push", "-p", source.path, destination],
            onLaunch: onLaunch,
            onOutput: { output in
                let range = NSRange(output.startIndex..., in: output)
                let matches = regex?.matches(in: output, range: range) ?? []
                guard let match = matches.last,
                      let valueRange = Range(match.range(at: 1), in: output),
                      let percent = Double(output[valueRange]) else { return }
                onProgress(min(max(percent / 100, 0), 1))
            }
        )
        guard result.exitCode == 0 else { throw ADBServiceError.commandFailed(result.combinedOutput) }
    }
}
