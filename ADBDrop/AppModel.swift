import AppKit
import Combine
import Foundation
import os
import UserNotifications

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var adbAvailability: ADBAvailability = .initializing
    @Published private(set) var devices: [AndroidDevice] = []
    @Published var selectedSerial: String?
    @Published private(set) var queue: [TransferItem] = []
    @Published var destinationPreset: DestinationPreset {
        didSet { UserDefaults.standard.set(destinationPreset.rawValue, forKey: Keys.destination) }
    }
    @Published var customDestination = "/sdcard/" {
        didSet { UserDefaults.standard.set(customDestination, forKey: Keys.customDestination) }
    }
    @Published private(set) var sessionState: SessionState = .idle
    @Published private(set) var sessionProgress: Double = 0
    @Published private(set) var isRefreshing = false
    @Published var bannerMessage: String?
    @Published var notificationsEnabled: Bool {
        didSet { UserDefaults.standard.set(notificationsEnabled, forKey: Keys.notifications) }
    }
    @Published private(set) var recentWirelessEndpoints: [WirelessEndpoint] = []
    @Published private(set) var wirelessStatus: String?
    @Published private(set) var isWirelessBusy = false
    @Published private(set) var qrPayload: String?
    @Published private(set) var qrPairingStatus: String?
    @Published private(set) var isQRPairing = false

    private enum Keys {
        static let lastSerial = "lastDeviceSerial"
        static let destination = "lastDestination"
        static let customDestination = "customDestination"
        static let notifications = "notificationsEnabled"
        static let wireless = "wirelessEndpoints"
    }

    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ADBTransfer", category: "AppModel")
    private var adb: ADBService?
    private var monitoringTask: Task<Void, Never>?
    private var transferTask: Task<Void, Never>?
    private var qrPairingTask: Task<Void, Never>?
    private var finderRequestTask: Task<Void, Never>?
    private var pendingFinderURLs: [URL] = []
    private var currentProcess: Process?
    private var cancellationRequested = false
    private var metadataCache: [String: AndroidDevice] = [:]
    private var isStarted = false

    var selectedDevice: AndroidDevice? {
        devices.first { $0.serial == selectedSerial }
    }

    var canSend: Bool {
        guard !isTransferring, selectedDevice?.state == .connected,
              queue.contains(where: { $0.state == .pending }) else { return false }
        return resolvedDestination != nil
    }

    var isTransferring: Bool {
        sessionState == .preparing || sessionState == .running
    }

    var resolvedDestination: String? {
        normalizeDestination(destinationPreset.path ?? customDestination)
    }

    var pendingCount: Int { queue.filter { $0.state == .pending }.count }
    var failedCount: Int { queue.filter { $0.state == .failed }.count }
    var completedCount: Int { queue.filter { $0.state == .completed }.count }
    var totalSize: Int64 { queue.reduce(0) { $0 + $1.fileSize } }

    init() {
        let savedDestination = UserDefaults.standard.string(forKey: Keys.destination)
        destinationPreset = DestinationPreset(rawValue: savedDestination ?? "") ?? .download
        customDestination = UserDefaults.standard.string(forKey: Keys.customDestination) ?? "/sdcard/"
        notificationsEnabled = UserDefaults.standard.object(forKey: Keys.notifications) as? Bool ?? true
        if let data = UserDefaults.standard.data(forKey: Keys.wireless),
           let endpoints = try? JSONDecoder().decode([WirelessEndpoint].self, from: data) {
            recentWirelessEndpoints = endpoints
        }
    }

    deinit {
        monitoringTask?.cancel()
        transferTask?.cancel()
        qrPairingTask?.cancel()
        finderRequestTask?.cancel()
        currentProcess?.terminate()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        logger.info("Application startup")
        Task { await initializeADB() }
    }

    func retryStartup() {
        isStarted = false
        start()
    }

    private func initializeADB() async {
        adbAvailability = .initializing
        do {
            let service = try ADBService()
            let version = try await service.validate()
            try await service.ensureServer()
            adb = service
            adbAvailability = .ready(version: version)
            await refreshDevices()
            startMonitoring()
        } catch {
            logger.error("ADB unavailable: \(error.localizedDescription, privacy: .public)")
            adbAvailability = .unavailable(message: error.localizedDescription)
        }
    }

    private func startMonitoring() {
        monitoringTask?.cancel()
        monitoringTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { break }
                await self?.refreshDevices(silent: true)
            }
        }
    }

    func refreshDevices(silent: Bool = false) async {
        guard let adb, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let previousSerials = Set(devices.map(\.serial))
            var discovered = try await adb.listDevices()
            for index in discovered.indices where discovered[index].state == .connected {
                let serial = discovered[index].serial
                if let cached = metadataCache[serial], cached.state == discovered[index].state {
                    var updated = cached
                    updated.transportID = discovered[index].transportID
                    discovered[index] = updated
                } else {
                    discovered[index] = await adb.metadata(for: discovered[index])
                    metadataCache[serial] = discovered[index]
                }
            }
            devices = discovered
            FinderBridge.publish(devices: discovered)
            restoreSelection()

            if isTransferring, let selectedSerial, !discovered.contains(where: { $0.serial == selectedSerial && $0.state == .connected }) {
                currentProcess?.terminate()
                bannerMessage = "The selected device disconnected. Reconnect it, then retry the failed file."
            }

            let newSerials = Set(discovered.map(\.serial)).subtracting(previousSerials)
            if !silent, let serial = newSerials.first,
               let device = discovered.first(where: { $0.serial == serial }) {
                bannerMessage = "\(device.displayName) is now \(device.state.title.lowercased())."
            }
        } catch {
            if !silent { bannerMessage = error.localizedDescription }
            logger.error("Device refresh failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func restoreSelection() {
        if let selectedSerial, devices.contains(where: { $0.serial == selectedSerial }) { return }
        let saved = UserDefaults.standard.string(forKey: Keys.lastSerial)
        if let saved, devices.contains(where: { $0.serial == saved && $0.state == .connected }) {
            selectDevice(saved)
        } else if devices.filter({ $0.state == .connected }).count == 1 {
            selectDevice(devices.first(where: { $0.state == .connected })?.serial)
        } else {
            selectedSerial = nil
        }
    }

    func selectDevice(_ serial: String?) {
        guard !isTransferring else { return }
        selectedSerial = serial
        if let serial { UserDefaults.standard.set(serial, forKey: Keys.lastSerial) }
    }

    func restartADB() {
        guard let adb, !isTransferring else { return }
        Task {
            isRefreshing = true
            do {
                try await adb.restartServer()
                isRefreshing = false
                bannerMessage = "ADB restarted successfully."
                await refreshDevices()
            } catch {
                isRefreshing = false
                bannerMessage = error.localizedDescription
            }
        }
    }

    func addFiles(_ urls: [URL]) {
        _ = enqueueFiles(urls, reusePendingItems: false)
    }

    private func enqueueFiles(_ urls: [URL], reusePendingItems: Bool) -> [UUID] {
        guard !isTransferring else { return [] }
        var errors: [String] = []
        var itemIDs: [UUID] = []
        for originalURL in urls {
            let url = originalURL.resolvingSymlinksInPath().standardizedFileURL
            let scoped = url.startAccessingSecurityScopedResource()
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
                if scoped { url.stopAccessingSecurityScopedResource() }
                errors.append("\(url.lastPathComponent): folders are not supported")
                continue
            }
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                if scoped { url.stopAccessingSecurityScopedResource() }
                errors.append("\(url.lastPathComponent): cannot be read")
                continue
            }
            if let existing = queue.first(where: { $0.canonicalPath == url.path && $0.state == .pending }) {
                if scoped { url.stopAccessingSecurityScopedResource() }
                if reusePendingItems {
                    itemIDs.append(existing.id)
                } else {
                    errors.append("\(url.lastPathComponent): already in the queue")
                }
                continue
            }
            do {
                let values = try url.resourceValues(forKeys: [.fileSizeKey, .totalFileAllocatedSizeKey])
                let size = Int64(values.fileSize ?? values.totalFileAllocatedSize ?? 0)
                let item = TransferItem(url: url, canonicalPath: url.path, fileSize: size, hasSecurityScope: scoped)
                queue.append(item)
                itemIDs.append(item.id)
            } catch {
                if scoped { url.stopAccessingSecurityScopedResource() }
                errors.append("\(url.lastPathComponent): cannot read file information")
            }
        }
        if !errors.isEmpty { bannerMessage = errors.joined(separator: "\n") }
        if !queue.isEmpty, sessionState != .idle { sessionState = .idle }
        return itemIDs
    }

    func handleFinderURL(_ url: URL) {
        guard url.isFileURL else { return }
        logger.info("Received Finder item: \(url.lastPathComponent, privacy: .public)")
        pendingFinderURLs.append(url)
        finderRequestTask?.cancel()
        finderRequestTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await self?.processFinderRequest()
        }
    }

    private func processFinderRequest() async {
        let urls = pendingFinderURLs
        pendingFinderURLs.removeAll()
        guard !urls.isEmpty else { return }

        let request = FinderBridge.consumeRequest()
        let targetSerial = request.flatMap { Date().timeIntervalSince($0.createdAt) < 30 ? $0.targetSerial : nil }
        let itemIDs = enqueueFiles(urls, reusePendingItems: true)
        guard !itemIDs.isEmpty else { return }

        for _ in 0..<20 where adb == nil {
            try? await Task.sleep(for: .milliseconds(500))
        }
        guard adb != nil else {
            await showFinderDeviceError("ADB is unavailable. Open ADBTransfer to review the error.")
            return
        }

        await refreshDevices(silent: true)
        if let targetSerial {
            guard devices.contains(where: { $0.serial == targetSerial && $0.state == .connected }) else {
                await showFinderDeviceError("The selected Android device is no longer connected.")
                return
            }
            selectDevice(targetSerial)
        } else {
            let connected = devices.filter { $0.state == .connected }
            guard connected.count == 1 else {
                let message = connected.isEmpty
                    ? "No Android device connected."
                    : "Choose an Android device in ADBTransfer before sending these files."
                await showFinderDeviceError(message)
                return
            }
            selectDevice(connected[0].serial)
        }

        beginTransfer(itemIDs: itemIDs)
    }

    private func showFinderDeviceError(_ message: String) async {
        bannerMessage = message
        NSApplication.shared.activate(ignoringOtherApps: true)
        await sendNotification(
            title: "ADBDrop",
            body: message,
            categoryIdentifier: "finderNoDevice"
        )
    }

    func removeItem(id: UUID) {
        guard !isTransferring, let index = queue.firstIndex(where: { $0.id == id }) else { return }
        if queue[index].hasSecurityScope { queue[index].sourceURL.stopAccessingSecurityScopedResource() }
        queue.remove(at: index)
        if queue.isEmpty { sessionState = .idle; sessionProgress = 0 }
    }

    func clearQueue() {
        guard !isTransferring else { return }
        for item in queue where item.hasSecurityScope { item.sourceURL.stopAccessingSecurityScopedResource() }
        queue.removeAll()
        sessionState = .idle
        sessionProgress = 0
    }

    func retryItem(id: UUID) {
        guard !isTransferring, let index = queue.firstIndex(where: { $0.id == id }), queue[index].state == .failed else { return }
        resetForRetry(at: index)
    }

    func retryAllFailed() {
        guard !isTransferring else { return }
        for index in queue.indices where queue[index].state == .failed || queue[index].state == .cancelled {
            resetForRetry(at: index)
        }
        sessionState = .idle
        sessionProgress = 0
    }

    private func resetForRetry(at index: Int) {
        queue[index].state = .pending
        queue[index].progress = 0
        queue[index].failure = nil
        queue[index].startedAt = nil
        queue[index].endedAt = nil
        sessionState = .idle
    }

    func beginTransfer(itemIDs requestedItemIDs: [UUID]? = nil) {
        guard !isTransferring, selectedDevice?.state == .connected, resolvedDestination != nil else { return }
        let itemIDs = requestedItemIDs ?? queue.filter { $0.state == .pending }.map(\.id)
        guard itemIDs.contains(where: { id in queue.contains(where: { $0.id == id && $0.state == .pending }) }) else { return }
        transferTask?.cancel()
        transferTask = Task { [weak self] in await self?.runTransfer(requestedItemIDs: itemIDs) }
    }

    private func runTransfer(requestedItemIDs: [UUID]) async {
        guard let adb, let serial = selectedSerial, let destination = resolvedDestination else { return }
        let requestedSet = Set(requestedItemIDs)
        let itemIDs = queue.filter { requestedSet.contains($0.id) && $0.state == .pending }.map(\.id)
        guard !itemIDs.isEmpty else { return }
        cancellationRequested = false
        sessionState = .preparing
        sessionProgress = 0
        bannerMessage = nil
        logger.info("Transfer session started with \(itemIDs.count, privacy: .public) items")

        do {
            let currentDevices = try await adb.listDevices()
            guard let current = currentDevices.first(where: { $0.serial == serial }) else {
                throw TransferFailure(category: .deviceNotFound, technicalMessage: "Serial missing", userMessage: "The selected device is no longer connected.", canRetry: true)
            }
            guard current.state == .connected else {
                throw failureForDeviceState(current.state)
            }
            try await adb.prepareDestination(serial: serial, path: destination)
        } catch {
            let failure = mapError(error, fallbackCategory: .destinationInvalid)
            for id in itemIDs { markFailed(id: id, failure: failure) }
            sessionState = .failed(failure.userMessage)
            await sendNotification(title: "Transfer could not start", body: failure.userMessage)
            return
        }

        sessionState = .running
        let totalBytes = max(itemIDs.compactMap { id in queue.first(where: { $0.id == id })?.fileSize }.reduce(0, +), 1)
        var completedBytes: Int64 = 0

        for id in itemIDs {
            guard !cancellationRequested, !Task.isCancelled else { break }
            guard let index = queue.firstIndex(where: { $0.id == id }) else { continue }
            queue[index].state = .preparing
            queue[index].startedAt = Date()
            let source = queue[index].sourceURL
            let size = queue[index].fileSize

            guard FileManager.default.fileExists(atPath: source.path) else {
                markFailed(id: id, failure: TransferFailure(category: .sourceMissing, technicalMessage: source.path, userMessage: "The source file was moved or deleted.", canRetry: true))
                continue
            }
            guard FileManager.default.isReadableFile(atPath: source.path) else {
                markFailed(id: id, failure: TransferFailure(category: .sourceAccessDenied, technicalMessage: source.path, userMessage: "ADBTransfer no longer has permission to read this file.", canRetry: true))
                continue
            }

            queue[index].state = .transferring
            do {
                try await adb.push(
                    serial: serial,
                    source: source,
                    destination: destination + "/" + source.lastPathComponent,
                    onLaunch: { [weak self] process in
                        Task { @MainActor in self?.currentProcess = process }
                    },
                    onProgress: { [weak self] progress in
                        Task { @MainActor in
                            guard let self, let liveIndex = self.queue.firstIndex(where: { $0.id == id }) else { return }
                            self.queue[liveIndex].progress = progress
                            self.sessionProgress = min(1, (Double(completedBytes) + Double(size) * progress) / Double(totalBytes))
                        }
                    }
                )
                currentProcess = nil
                if cancellationRequested {
                    markCancelled(id: id)
                    break
                }
                if let liveIndex = queue.firstIndex(where: { $0.id == id }) {
                    queue[liveIndex].state = .completed
                    queue[liveIndex].progress = 1
                    queue[liveIndex].endedAt = Date()
                }
                completedBytes += size
                sessionProgress = min(1, Double(completedBytes) / Double(totalBytes))
            } catch {
                currentProcess = nil
                if cancellationRequested {
                    markCancelled(id: id)
                    break
                }
                markFailed(id: id, failure: mapError(error, fallbackCategory: .pushFailed))
            }
        }

        if cancellationRequested {
            for id in itemIDs {
                if let index = queue.firstIndex(where: { $0.id == id }), queue[index].state == .pending {
                    queue[index].state = .cancelled
                    queue[index].failure = TransferFailure(category: .cancelled, technicalMessage: "User cancelled", userMessage: "Not sent because the transfer was cancelled.", canRetry: true)
                }
            }
            sessionState = .cancelled
            bannerMessage = "Transfer cancelled."
            return
        }

        let failures = itemIDs.compactMap { id in queue.first(where: { $0.id == id }) }.filter { $0.state == .failed }.count
        if failures == 0 {
            sessionState = .completed
            sessionProgress = 1
            let deviceName = devices.first(where: { $0.serial == serial })?.displayName ?? serial
            bannerMessage = "Sent \(itemIDs.count) file\(itemIDs.count == 1 ? "" : "s") to \(deviceName)."
            let notificationBody: String
            if itemIDs.count == 1, let fileName = queue.first(where: { $0.id == itemIDs[0] })?.fileName {
                notificationBody = "✓ \(fileName) sent to \(deviceName)"
            } else {
                notificationBody = bannerMessage ?? "All files were sent."
            }
            await sendNotification(title: "ADBDrop", body: notificationBody)
        } else {
            sessionState = .completedWithErrors
            bannerMessage = "\(itemIDs.count - failures) succeeded, \(failures) failed. You can retry the failed files."
            await sendNotification(title: "Transfer completed with errors", body: bannerMessage ?? "Some files failed.")
        }
    }

    func cancelTransfer() {
        guard isTransferring else { return }
        cancellationRequested = true
        currentProcess?.terminate()
    }

    private func markFailed(id: UUID, failure: TransferFailure) {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        queue[index].state = .failed
        queue[index].failure = failure
        queue[index].endedAt = Date()
    }

    private func markCancelled(id: UUID) {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        queue[index].state = .cancelled
        queue[index].failure = TransferFailure(category: .cancelled, technicalMessage: "User cancelled", userMessage: "Transfer cancelled.", canRetry: true)
        queue[index].endedAt = Date()
    }

    private func failureForDeviceState(_ state: DeviceState) -> TransferFailure {
        switch state {
        case .unauthorized:
            TransferFailure(category: .unauthorized, technicalMessage: state.rawValue, userMessage: "Unlock the Android device and allow USB debugging.", canRetry: true)
        case .offline:
            TransferFailure(category: .deviceOffline, technicalMessage: state.rawValue, userMessage: "The device is offline. Reconnect it and try again.", canRetry: true)
        default:
            TransferFailure(category: .deviceNotFound, technicalMessage: state.rawValue, userMessage: "The selected device is not available.", canRetry: true)
        }
    }

    private func mapError(_ error: Error, fallbackCategory: TransferErrorCategory) -> TransferFailure {
        if let failure = error as? TransferFailure { return failure }
        let raw = error.localizedDescription
        let lower = raw.lowercased()
        if lower.contains("unauthorized") {
            return TransferFailure(category: .unauthorized, technicalMessage: raw, userMessage: "Unlock the device and allow USB debugging.", canRetry: true)
        }
        if lower.contains("offline") {
            return TransferFailure(category: .deviceOffline, technicalMessage: raw, userMessage: "The Android device is offline.", canRetry: true)
        }
        if lower.contains("no devices") || lower.contains("device not found") || lower.contains("closed") {
            return TransferFailure(category: .connectionLost, technicalMessage: raw, userMessage: "Connection to the device was lost.", canRetry: true)
        }
        if lower.contains("permission denied") || lower.contains("read-only") {
            return TransferFailure(category: .destinationPermissionDenied, technicalMessage: raw, userMessage: "Android did not allow writing to this folder.", canRetry: true)
        }
        if lower.contains("no space left") || lower.contains("insufficient") {
            return TransferFailure(category: .insufficientStorage, technicalMessage: raw, userMessage: "The Android device does not have enough free storage.", canRetry: true)
        }
        return TransferFailure(category: fallbackCategory, technicalMessage: raw, userMessage: fallbackCategory == .destinationInvalid ? "The destination folder could not be prepared." : "ADB could not send this file.", canRetry: true)
    }

    func normalizeDestination(_ input: String) -> String? {
        var path = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }
        if path.hasPrefix("/storage/emulated/0/") {
            path = "/sdcard/" + path.dropFirst("/storage/emulated/0/".count)
        }
        while path.contains("//") { path = path.replacingOccurrences(of: "//", with: "/") }
        if path.count > 1, path.hasSuffix("/") { path.removeLast() }
        let allowedRoot = path == "/sdcard" || path.hasPrefix("/sdcard/")
        let forbidden = CharacterSet(charactersIn: ";|&`$<>(){}[]\n\r\0")
        guard allowedRoot, path.rangeOfCharacter(from: forbidden) == nil, !path.contains("..") else { return nil }
        return path
    }

    func connectWireless(host: String, portText: String) async {
        guard let adb, let endpoint = validateEndpoint(host: host, portText: portText) else {
            wirelessStatus = "Enter a valid IP address or host and port."
            return
        }
        isWirelessBusy = true
        wirelessStatus = "Connecting to \(endpoint.id)…"
        defer { isWirelessBusy = false }
        do {
            wirelessStatus = try await adb.connect(host: endpoint.host, port: endpoint.port)
            remember(endpoint)
            await refreshDevices()
            if devices.contains(where: { $0.serial == endpoint.id && $0.state == .connected }) {
                selectDevice(endpoint.id)
            }
        } catch {
            wirelessStatus = "Connection failed: \(error.localizedDescription)"
        }
    }

    func pairWireless(host: String, pairingPortText: String, code: String, connectPortText: String) async {
        guard let adb, let pairEndpoint = validateEndpoint(host: host, portText: pairingPortText),
              code.count == 6, code.allSatisfy(\.isNumber) else {
            wirelessStatus = "Enter a valid pairing endpoint and 6-digit code."
            return
        }
        isWirelessBusy = true
        wirelessStatus = "Pairing with \(pairEndpoint.id)…"
        defer { isWirelessBusy = false }
        do {
            _ = try await adb.pair(host: pairEndpoint.host, port: pairEndpoint.port, code: code)
            wirelessStatus = "Paired successfully. Connecting…"
            guard let connectEndpoint = validateEndpoint(host: host, portText: connectPortText) else {
                wirelessStatus = "Paired successfully. Enter the separate ADB connection port, then Connect."
                return
            }
            wirelessStatus = try await adb.connect(host: connectEndpoint.host, port: connectEndpoint.port)
            remember(connectEndpoint)
            await refreshDevices()
            selectDevice(connectEndpoint.id)
        } catch {
            wirelessStatus = "Pairing failed: \(error.localizedDescription)"
        }
    }

    func startQRPairing() {
        guard adb != nil else {
            qrPairingStatus = "ADB is not ready."
            return
        }
        qrPairingTask?.cancel()

        let serviceName = "studio-" + randomToken(length: 10)
        let password = randomToken(length: 16)
        qrPayload = "WIFI:T:ADB;S:\(serviceName);P:\(password);;"
        qrPairingStatus = "On Android, choose “Pair device with QR code” and scan this code."
        isQRPairing = true
        let existingSerials = Set(devices.map(\.serial))

        qrPairingTask = Task { [weak self] in
            await self?.discoverAndPairQR(serviceName: serviceName, password: password, existingSerials: existingSerials)
        }
    }

    func cancelQRPairing(clearStatus: Bool = false) {
        qrPairingTask?.cancel()
        qrPairingTask = nil
        isQRPairing = false
        qrPayload = nil
        if clearStatus { qrPairingStatus = nil }
    }

    private func discoverAndPairQR(serviceName: String, password: String, existingSerials: Set<String>) async {
        guard let adb else { return }
        do {
            _ = try await adb.checkMDNS()
            for _ in 0..<90 {
                try Task.checkCancellation()
                let services = try await adb.mdnsServices()
                if let pairingService = services.first(where: {
                    $0.name == serviceName && $0.type.hasPrefix("_adb-tls-pairing._tcp")
                }) {
                    qrPairingStatus = "Phone found. Establishing a secure ADB pairing…"
                    _ = try await adb.pair(host: pairingService.host, port: pairingService.port, code: password)
                    qrPayload = nil
                    qrPairingStatus = "Paired successfully. Waiting for Android to connect…"

                    for _ in 0..<12 {
                        try Task.checkCancellation()
                        await refreshDevices(silent: true)
                        if let newDevice = devices.first(where: {
                            $0.state == .connected && $0.isWireless && !existingSerials.contains($0.serial)
                        }) {
                            selectDevice(newDevice.serial)
                            qrPairingStatus = "Connected to \(newDevice.displayName)."
                            bannerMessage = "Wireless ADB connected to \(newDevice.displayName)."
                            isQRPairing = false
                            qrPairingTask = nil
                            return
                        }
                        try await Task.sleep(for: .seconds(1))
                    }

                    qrPairingStatus = "Paired successfully. The device will appear when Wireless debugging advertises its connection service."
                    isQRPairing = false
                    qrPairingTask = nil
                    await refreshDevices()
                    return
                }
                try await Task.sleep(for: .seconds(1))
            }
            qrPayload = nil
            qrPairingStatus = "QR code expired. Generate a new code and scan it again."
            isQRPairing = false
            qrPairingTask = nil
        } catch is CancellationError {
            // A new QR session or dismissal cancelled this session.
        } catch {
            qrPayload = nil
            qrPairingStatus = "QR pairing failed: \(error.localizedDescription)"
            isQRPairing = false
            qrPairingTask = nil
        }
    }

    private func randomToken(length: Int) -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789")
        return String((0..<length).compactMap { _ in alphabet.randomElement() })
    }

    private func validateEndpoint(host: String, portText: String) -> WirelessEndpoint? {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty, cleanHost.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              cleanHost.rangeOfCharacter(from: CharacterSet(charactersIn: ";|&`$<>()/\\")) == nil,
              let port = Int(portText), (1...65535).contains(port) else { return nil }
        return WirelessEndpoint(host: cleanHost, port: port)
    }

    private func remember(_ endpoint: WirelessEndpoint) {
        recentWirelessEndpoints.removeAll { $0 == endpoint }
        recentWirelessEndpoints.insert(endpoint, at: 0)
        recentWirelessEndpoints = Array(recentWirelessEndpoints.prefix(5))
        if let data = try? JSONEncoder().encode(recentWirelessEndpoints) {
            UserDefaults.standard.set(data, forKey: Keys.wireless)
        }
    }

    private func sendNotification(title: String, body: String, categoryIdentifier: String? = nil) async {
        guard notificationsEnabled else { return }
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            if let categoryIdentifier { content.categoryIdentifier = categoryIdentifier }
            try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        } catch {
            logger.warning("Notification failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
