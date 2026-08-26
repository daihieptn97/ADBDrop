import AppKit
import FinderSync
import os

private struct FinderDeviceSnapshot: Codable {
    let serial: String
    let name: String
    let isWireless: Bool
}

private struct FinderDeviceCache: Codable {
    let updatedAt: Date
    let devices: [FinderDeviceSnapshot]
}

private struct FinderTransferRequest: Codable {
    let id: UUID
    let targetSerial: String?
    let createdAt: Date
}

final class FinderSync: FIFinderSync {
    private let logger = Logger(subsystem: "com.hieptran.ADBDrop.FinderExtension", category: "FinderSync")

    private enum Bridge {
        static let appGroup = "group.com.hieptran.ADBDrop"
        static let deviceCacheKey = "finder.connectedDevices"
        static let pendingRequestKey = "finder.pendingTransferRequest"
    }

    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
        logger.info("Finder Sync extension initialized")
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems || menuKind == .toolbarItemMenu else { return nil }

        // Finder already places this returned menu beneath the extension entry.
        // Returning another root submenu here makes the Send actions one level too
        // deep (and on some macOS versions they are not rendered at all).
        let menu = NSMenu(title: "ADBTransfer")
        let files = selectedFiles()
        let hasFiles = !files.isEmpty
        logger.info("Building Finder menu; kind=\(menuKind.rawValue), selected=\(files.count)")

        let devices = cachedDevices()
        if devices.isEmpty {
            let sendItem = NSMenuItem(title: "Send with ADBTransfer", action: #selector(sendGeneric(_:)), keyEquivalent: "")
            sendItem.target = self
            sendItem.isEnabled = hasFiles
            menu.addItem(sendItem)
        } else {
            for device in devices {
                let item = NSMenuItem(title: "Send to \(device.name)", action: #selector(sendToDevice(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = device.serial
                item.image = NSImage(systemSymbolName: device.isWireless ? "wifi" : "cable.connector", accessibilityDescription: nil)
                item.isEnabled = hasFiles
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        let openItem = NSMenuItem(title: "Open ADBTransfer…", action: #selector(openMainApp(_:)), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)
        return menu
    }

    @objc private func sendToDevice(_ sender: NSMenuItem) {
        guard let serial = sender.representedObject as? String else { return }
        send(files: selectedFiles(), targetSerial: serial, activatesApp: false)
    }

    @objc private func sendGeneric(_ sender: NSMenuItem) {
        send(files: selectedFiles(), targetSerial: nil, activatesApp: true)
    }

    @objc private func openMainApp(_ sender: Any?) {
        guard let appURL = containingAppURL() else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration, completionHandler: nil)
    }

    private func send(files: [URL], targetSerial: String?, activatesApp: Bool) {
        guard !files.isEmpty, let appURL = containingAppURL() else {
            logger.error("Send requested without selected files or containing app URL")
            openMainApp(nil)
            return
        }
        logger.info("Sending \(files.count) Finder item(s) to target \(targetSerial ?? "automatic", privacy: .private)")
        let request = FinderTransferRequest(id: UUID(), targetSerial: targetSerial, createdAt: Date())
        if let data = try? JSONEncoder().encode(request),
           let defaults = UserDefaults(suiteName: Bridge.appGroup) {
            defaults.set(data, forKey: Bridge.pendingRequestKey)
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activatesApp
        NSWorkspace.shared.open(files, withApplicationAt: appURL, configuration: configuration) { [logger] _, error in
            if let error {
                logger.error("Could not hand selected files to ADBTransfer: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func selectedFiles() -> [URL] {
        let controller = FIFinderSyncController.default()
        let selection = controller.selectedItemURLs() ?? controller.targetedURL().map { [$0] } ?? []
        // Do not probe these URLs with FileManager from the extension sandbox.
        // Finder owns the selection and already supplies valid URLs; probing can
        // fail for Desktop, Downloads, iCloud Drive and external volumes, which
        // previously disabled (or effectively hid) the Send command.
        return selection.filter(\.isFileURL)
    }

    private func cachedDevices() -> [FinderDeviceSnapshot] {
        guard let defaults = UserDefaults(suiteName: Bridge.appGroup),
              let data = defaults.data(forKey: Bridge.deviceCacheKey),
              let cache = try? JSONDecoder().decode(FinderDeviceCache.self, from: data),
              Date().timeIntervalSince(cache.updatedAt) < 15 else { return [] }
        return cache.devices
    }

    private func containingAppURL() -> URL? {
        var url = Bundle.main.bundleURL
        for _ in 0..<3 { url.deleteLastPathComponent() }
        return url.pathExtension == "app" ? url : nil
    }
}
