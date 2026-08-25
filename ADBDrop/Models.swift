import Foundation
import SwiftUI

enum ADBAvailability: Equatable {
    case initializing
    case ready(version: String)
    case unavailable(message: String)
}

enum DeviceState: String, Codable, CaseIterable {
    case connected
    case unauthorized
    case offline
    case disconnected
    case connecting
    case pairing
    case error

    var title: String {
        switch self {
        case .connected: "Connected"
        case .unauthorized: "Waiting for authorization"
        case .offline: "Offline"
        case .disconnected: "Disconnected"
        case .connecting: "Connecting"
        case .pairing: "Pairing"
        case .error: "Error"
        }
    }

    var color: Color {
        switch self {
        case .connected: .green
        case .unauthorized: .orange
        case .offline, .disconnected, .error: .red
        case .connecting, .pairing: .blue
        }
    }
}

struct AndroidDevice: Identifiable, Equatable, Sendable {
    var id: String { serial }
    let serial: String
    var state: DeviceState
    var manufacturer: String = ""
    var model: String = ""
    var product: String = ""
    var androidVersion: String = ""
    var transportID: String = ""

    var isWireless: Bool {
        serial.contains(":") || serial.localizedCaseInsensitiveContains("_adb-tls-connect")
    }
    var connectionTitle: String { isWireless ? "Wireless" : "USB" }
    var displayName: String {
        let name = [manufacturer, model].filter { !$0.isEmpty }.joined(separator: " ")
        return name.isEmpty ? serial : name
    }
}

enum TransferState: String, CaseIterable {
    case pending = "Pending"
    case preparing = "Preparing"
    case transferring = "Transferring"
    case completed = "Completed"
    case failed = "Failed"
    case cancelled = "Cancelled"

    var symbol: String {
        switch self {
        case .pending: "clock"
        case .preparing: "gearshape"
        case .transferring: "arrow.up.circle.fill"
        case .completed: "checkmark.circle.fill"
        case .failed: "exclamationmark.circle.fill"
        case .cancelled: "xmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .pending: .secondary
        case .preparing, .transferring: .blue
        case .completed: .green
        case .failed: .red
        case .cancelled: .orange
        }
    }
}

enum TransferErrorCategory: String {
    case adbUnavailable
    case deviceNotFound
    case unauthorized
    case deviceOffline
    case sourceMissing
    case sourceAccessDenied
    case destinationInvalid
    case destinationPermissionDenied
    case insufficientStorage
    case connectionLost
    case pushFailed
    case cancelled
}

struct TransferFailure: Error, Equatable {
    let category: TransferErrorCategory
    let technicalMessage: String
    let userMessage: String
    let canRetry: Bool
}

struct TransferItem: Identifiable {
    let id: UUID
    let sourceURL: URL
    let canonicalPath: String
    let fileName: String
    let fileSize: Int64
    var state: TransferState = .pending
    var progress: Double = 0
    var startedAt: Date?
    var endedAt: Date?
    var failure: TransferFailure?
    var hasSecurityScope: Bool = false

    init(url: URL, canonicalPath: String, fileSize: Int64, hasSecurityScope: Bool) {
        id = UUID()
        sourceURL = url
        self.canonicalPath = canonicalPath
        fileName = url.lastPathComponent
        self.fileSize = fileSize
        self.hasSecurityScope = hasSecurityScope
    }
}

enum DestinationPreset: String, CaseIterable, Identifiable {
    case download = "Download"
    case dcim = "DCIM"
    case pictures = "Pictures"
    case movies = "Movies"
    case music = "Music"
    case documents = "Documents"
    case custom = "Custom Path"

    var id: String { rawValue }

    var path: String? {
        switch self {
        case .download: "/sdcard/Download"
        case .dcim: "/sdcard/DCIM"
        case .pictures: "/sdcard/Pictures"
        case .movies: "/sdcard/Movies"
        case .music: "/sdcard/Music"
        case .documents: "/sdcard/Documents"
        case .custom: nil
        }
    }

    var symbol: String {
        switch self {
        case .download: "arrow.down.circle"
        case .dcim: "camera"
        case .pictures: "photo"
        case .movies: "film"
        case .music: "music.note"
        case .documents: "doc"
        case .custom: "folder.badge.gearshape"
        }
    }
}

enum SessionState: Equatable {
    case idle
    case preparing
    case running
    case completed
    case completedWithErrors
    case cancelled
    case failed(String)
}

struct WirelessEndpoint: Codable, Identifiable, Hashable {
    var id: String { "\(host):\(port)" }
    let host: String
    let port: Int
}

struct ADBMDNSService: Equatable, Sendable {
    let name: String
    let type: String
    let host: String
    let port: Int

    var endpoint: WirelessEndpoint {
        WirelessEndpoint(host: host, port: port)
    }
}

extension Int64 {
    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
