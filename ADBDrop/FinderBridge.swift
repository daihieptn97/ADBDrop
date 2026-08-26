import Foundation

struct FinderDeviceSnapshot: Codable, Sendable {
    let serial: String
    let name: String
    let isWireless: Bool
}

struct FinderDeviceCache: Codable, Sendable {
    let updatedAt: Date
    let devices: [FinderDeviceSnapshot]
}

struct FinderTransferRequest: Codable, Sendable {
    let id: UUID
    let targetSerial: String?
    let createdAt: Date
}

enum FinderBridge {
    static let appGroup = "group.com.hieptran.ADBDrop"
    static let deviceCacheKey = "finder.connectedDevices"
    static let pendingRequestKey = "finder.pendingTransferRequest"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroup)
    }

    static func publish(devices: [AndroidDevice]) {
        let snapshots = devices
            .filter { $0.state == .connected }
            .map { FinderDeviceSnapshot(serial: $0.serial, name: $0.displayName, isWireless: $0.isWireless) }
        let cache = FinderDeviceCache(updatedAt: Date(), devices: snapshots)
        guard let data = try? JSONEncoder().encode(cache) else { return }
        defaults?.set(data, forKey: deviceCacheKey)
    }

    static func consumeRequest() -> FinderTransferRequest? {
        guard let defaults, let data = defaults.data(forKey: pendingRequestKey) else { return nil }
        defaults.removeObject(forKey: pendingRequestKey)
        return try? JSONDecoder().decode(FinderTransferRequest.self, from: data)
    }
}
