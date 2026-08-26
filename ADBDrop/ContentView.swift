import AppKit
import CoreImage.CIFilterBuiltins
import FinderSync
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var showsFileImporter = false
    @State private var showsWireless = false
    @State private var showsSettings = false

    var body: some View {
        HStack(spacing: 0) {
            DeviceSidebar(model: model, showsWireless: $showsWireless).frame(width: 272)
            Divider()
            mainContent
        }
        .frame(minWidth: 920, minHeight: 620)
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { Task { await model.refreshDevices() } } label: { Label("Refresh Devices", systemImage: "arrow.clockwise") }
                    .disabled(model.isRefreshing || model.isTransferring)
                Button { showsSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                    .popover(isPresented: $showsSettings, arrowEdge: .bottom) { SettingsPopover(model: model) }
            }
        }
        .fileImporter(isPresented: $showsFileImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): model.addFiles(urls)
            case .failure(let error): model.bannerMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: $showsWireless) { WirelessConnectionView(model: model) }
        .task { model.start() }
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(spacing: 18) {
                    if case .unavailable(let message) = model.adbAvailability {
                        ADBErrorView(message: message, restart: model.retryStartup)
                    } else if model.selectedDevice == nil {
                        NoDeviceView(refresh: { Task { await model.refreshDevices() } }, wireless: { showsWireless = true })
                    } else if let device = model.selectedDevice, device.state != .connected {
                        DeviceBlockedView(device: device, refresh: { Task { await model.refreshDevices() } })
                    } else {
                        DropZone(isEnabled: !model.isTransferring, chooseFiles: { showsFileImporter = true }, addFiles: model.addFiles)
                        DestinationCard(model: model)
                    }
                    if !model.queue.isEmpty { TransferQueueView(model: model) }
                }
                .padding(24).frame(maxWidth: .infinity)
            }
            if !model.queue.isEmpty { transferBar }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(.blue.gradient)
                Image(systemName: "arrow.right.doc.on.clipboard").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
            }.frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("ADBTransfer").font(.title2.bold())
                Text(model.selectedDevice.map { "Ready to send to \($0.displayName)" } ?? "Mac → Android, directly over ADB")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if model.isRefreshing { ProgressView().controlSize(.small) }
        }.padding(.horizontal, 24).frame(height: 70)
    }

    private var transferBar: some View {
        VStack(spacing: 10) {
            if let message = model.bannerMessage {
                HStack(spacing: 8) {
                    Image(systemName: bannerSymbol)
                    Text(message).lineLimit(2)
                    Spacer()
                    Button { model.bannerMessage = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                }.font(.callout).foregroundStyle(bannerColor)
            }
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(sessionLabel).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(Int(model.sessionProgress * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    ProgressView(value: model.sessionProgress)
                }
                if model.isTransferring {
                    Button("Cancel", role: .destructive) { model.cancelTransfer() }.buttonStyle(.bordered)
                } else {
                    Button { model.beginTransfer() } label: {
                        Label("Send \(model.pendingCount) File\(model.pendingCount == 1 ? "" : "s")", systemImage: "paperplane.fill").frame(minWidth: 115)
                    }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!model.canSend)
                }
            }
        }.padding(16).background(.bar).overlay(alignment: .top) { Divider() }
    }

    private var sessionLabel: String {
        switch model.sessionState {
        case .idle: "Ready • \(model.totalSize.formattedFileSize)"
        case .preparing: "Preparing destination…"
        case .running: "Sending files…"
        case .completed: "Transfer complete"
        case .completedWithErrors: "Completed with errors"
        case .cancelled: "Transfer cancelled"
        case .failed: "Transfer could not start"
        }
    }
    private var bannerSymbol: String {
        switch model.sessionState {
        case .completed: "checkmark.circle.fill"
        case .completedWithErrors, .failed: "exclamationmark.triangle.fill"
        default: "info.circle.fill"
        }
    }
    private var bannerColor: Color {
        switch model.sessionState {
        case .completed: .green
        case .completedWithErrors, .failed: .orange
        default: .primary
        }
    }
}

private struct DeviceSidebar: View {
    @ObservedObject var model: AppModel
    @Binding var showsWireless: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("DEVICES").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 8)
            if model.devices.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "cable.connector.slash").font(.system(size: 28)).foregroundStyle(.tertiary)
                    Text(model.adbAvailability == .initializing ? "Looking for devices…" : "No devices found")
                        .font(.callout).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 28)
            } else {
                ForEach(model.devices) { device in
                    Button { model.selectDevice(device.serial) } label: {
                        HStack(spacing: 11) {
                            Image(systemName: device.isWireless ? "wifi" : "iphone.gen3").font(.system(size: 18)).frame(width: 24)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(device.displayName).lineLimit(1).font(.callout.weight(.medium))
                                HStack(spacing: 5) {
                                    Circle().fill(device.state.color).frame(width: 6, height: 6)
                                    Text(device.state.title).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if model.selectedSerial == device.serial { Image(systemName: "checkmark").foregroundStyle(.blue) }
                        }.padding(.horizontal, 12).padding(.vertical, 10).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background(model.selectedSerial == device.serial ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 9))
                    .padding(.horizontal, 8).disabled(model.isTransferring)
                }
            }
            Spacer()
            VStack(spacing: 2) {
                Button { showsWireless = true } label: { Label("Wireless ADB", systemImage: "wifi.badge.plus").frame(maxWidth: .infinity, alignment: .leading) }
                    .buttonStyle(.plain).padding(10)
                if case .ready(let version) = model.adbAvailability {
                    Label(version, systemImage: "checkmark.shield.fill").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        .padding(.horizontal, 10).padding(.bottom, 10)
                }
            }.padding(8).overlay(alignment: .top) { Divider() }
        }.background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }
}

private struct DropZone: View {
    let isEnabled: Bool
    let chooseFiles: () -> Void
    let addFiles: ([URL]) -> Void
    @State private var isTargeted = false
    var body: some View {
        VStack(spacing: 13) {
            Image(systemName: isTargeted ? "arrow.down.doc.fill" : "doc.on.doc").font(.system(size: 34)).foregroundStyle(isTargeted ? .blue : .secondary)
            VStack(spacing: 4) {
                Text(isTargeted ? "Drop to add files" : "Drop files here").font(.headline)
                Text("Drag one or more files from Finder").font(.callout).foregroundStyle(.secondary)
            }
            Button("Choose Files…", action: chooseFiles).buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .background(isTargeted ? Color.accentColor.opacity(0.10) : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(isTargeted ? Color.accentColor : Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: isTargeted ? 2 : 1, dash: [7])) }
        .opacity(isEnabled ? 1 : 0.55).allowsHitTesting(isEnabled)
        .onDrop(of: [UTType.fileURL], isTargeted: $isTargeted) { providers in
            for provider in providers {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                    else if let nsURL = item as? NSURL { url = nsURL as URL }
                    else { url = nil }
                    if let url { Task { @MainActor in addFiles([url]) } }
                }
            }
            return true
        }
    }
}

private struct DestinationCard: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label("Destination on Android", systemImage: "folder").font(.headline)
                Spacer()
                Text(model.resolvedDestination ?? "Invalid path").font(.caption.monospaced())
                    .foregroundStyle(model.resolvedDestination == nil ? .red : .secondary)
            }
            Picker("Destination", selection: $model.destinationPreset) {
                ForEach(DestinationPreset.allCases) { preset in Label(preset.rawValue, systemImage: preset.symbol).tag(preset) }
            }.pickerStyle(.segmented).disabled(model.isTransferring)
            if model.destinationPreset == .custom {
                TextField("/sdcard/My Folder", text: $model.customDestination).textFieldStyle(.roundedBorder).disabled(model.isTransferring)
            }
        }.padding(16).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct TransferQueueView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Transfer Queue").font(.headline)
                Text("\(model.queue.count)").font(.caption.bold()).foregroundStyle(.secondary)
                    .padding(.horizontal, 7).padding(.vertical, 2).background(.quaternary, in: Capsule())
                Spacer()
                if model.failedCount > 0 && !model.isTransferring { Button("Retry Failed") { model.retryAllFailed() } }
                Button("Clear") { model.clearQueue() }.disabled(model.isTransferring)
            }
            VStack(spacing: 0) {
                ForEach(Array(model.queue.enumerated()), id: \.element.id) { index, item in
                    TransferRow(item: item, isLocked: model.isTransferring, retry: { model.retryItem(id: item.id) }, remove: { model.removeItem(id: item.id) })
                    if index < model.queue.count - 1 { Divider().padding(.leading, 48) }
                }
            }.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
        }
    }
}

private struct TransferRow: View {
    let item: TransferItem
    let isLocked: Bool
    let retry: () -> Void
    let remove: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: fileSymbol).font(.system(size: 21)).foregroundStyle(.blue).frame(width: 30, height: 34)
                .background(.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(item.fileName).font(.callout.weight(.medium)).lineLimit(1)
                    Spacer()
                    Label(item.state.rawValue, systemImage: item.state.symbol).font(.caption).foregroundStyle(item.state.color)
                }
                HStack {
                    Text(item.sourceURL.deletingLastPathComponent().path(percentEncoded: false)).lineLimit(1).truncationMode(.middle)
                    Spacer(); Text(item.fileSize.formattedFileSize)
                }.font(.caption).foregroundStyle(.secondary)
                if item.state == .transferring || (item.progress > 0 && item.state != .completed) { ProgressView(value: item.progress).controlSize(.small) }
                if let failure = item.failure { Text(failure.userMessage).font(.caption).foregroundStyle(.red).lineLimit(2) }
            }
            if item.state == .failed && !isLocked { Button(action: retry) { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless).help("Retry") }
            if !isLocked { Button(action: remove) { Image(systemName: "xmark") }.buttonStyle(.borderless).foregroundStyle(.secondary).help("Remove") }
        }.padding(12)
    }
    private var fileSymbol: String {
        switch item.sourceURL.pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "heic", "gif": "photo"
        case "mp4", "mov", "mkv", "avi": "film"
        case "mp3", "m4a", "wav", "flac": "music.note"
        case "pdf": "doc.richtext"
        case "zip", "7z", "rar": "archivebox"
        default: "doc"
        }
    }
}

private struct NoDeviceView: View {
    let refresh: () -> Void
    let wireless: () -> Void
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "iphone.gen3.slash").font(.system(size: 48)).foregroundStyle(.secondary)
            VStack(spacing: 5) { Text("Connect an Android device").font(.title2.bold()); Text("ADBTransfer will detect it automatically.").foregroundStyle(.secondary) }
            HStack(alignment: .top, spacing: 24) {
                Instruction(number: 1, title: "Connect USB", detail: "Use a data-capable cable")
                Instruction(number: 2, title: "Enable debugging", detail: "Developer options → USB debugging")
                Instruction(number: 3, title: "Allow access", detail: "Unlock Android and tap Allow")
            }.padding(.vertical, 8)
            HStack { Button("Refresh Devices", action: refresh).buttonStyle(.borderedProminent); Button("Use Wireless ADB…", action: wireless).buttonStyle(.bordered) }
            Text("Still not visible? Try another cable or USB port, then reconnect the device.").font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).padding(.vertical, 44)
    }
}

private struct Instruction: View {
    let number: Int; let title: String; let detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Text("\(number)").font(.caption.bold()).foregroundStyle(.white).frame(width: 22, height: 22).background(.blue, in: Circle())
            VStack(alignment: .leading, spacing: 3) { Text(title).font(.callout.weight(.semibold)); Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }.frame(maxWidth: 180, alignment: .leading)
    }
}

private struct DeviceBlockedView: View {
    let device: AndroidDevice; let refresh: () -> Void
    var body: some View {
        VStack(spacing: 15) {
            Image(systemName: device.state == .unauthorized ? "lock.iphone" : "exclamationmark.triangle").font(.system(size: 44)).foregroundStyle(device.state.color)
            Text(device.state.title).font(.title2.bold())
            Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 480)
            Button("Check Again", action: refresh).buttonStyle(.borderedProminent)
        }.frame(maxWidth: .infinity).padding(.vertical, 50)
    }
    private var message: String {
        device.state == .unauthorized ? "Unlock your Android device and accept the “Allow USB debugging” prompt. This screen will update automatically." : "ADB can see this device but cannot communicate with it. Reconnect the cable or restart ADB, then try again."
    }
}

private struct ADBErrorView: View {
    let message: String; let restart: () -> Void
    var body: some View {
        ContentUnavailableView { Label("ADB is unavailable", systemImage: "exclamationmark.octagon") } description: { Text(message) } actions: { Button("Try Again", action: restart) }
            .frame(maxWidth: .infinity).padding(.vertical, 50)
    }
}

private struct SettingsPopover: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings").font(.headline)
            Toggle("Notify when transfers finish", isOn: $model.notificationsEnabled)
            Divider()
            HStack {
                Label("Finder Extension", systemImage: FIFinderSyncController.isExtensionEnabled ? "checkmark.circle.fill" : "exclamationmark.circle")
                Spacer()
                Text(FIFinderSyncController.isExtensionEnabled ? "Enabled" : "Disabled")
                    .foregroundStyle(FIFinderSyncController.isExtensionEnabled ? .green : .secondary)
            }
            Button("Manage Finder Extension…") {
                FIFinderSyncController.showExtensionManagementInterface()
            }
            Divider()
            Button("Restart ADB", action: model.restartADB).disabled(model.isTransferring)
        }.padding(16).frame(width: 280)
    }
}

private struct WirelessConnectionView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0
    @State private var host = ""
    @State private var connectPort = "5555"
    @State private var pairingPort = ""
    @State private var pairingCode = ""
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Wireless ADB").font(.title2.bold())
                    Text("Android → Developer options → Wireless debugging").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(); Button("Done") { model.cancelQRPairing(); dismiss() }
            }.padding(20)
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                Picker("Mode", selection: $mode) {
                    Text("Scan QR").tag(0)
                    Text("Pairing Code").tag(1)
                    Text("Direct Connect").tag(2)
                }.pickerStyle(.segmented)

                if mode == 0 {
                    QRPairingPanel(model: model)
                } else {
                    Form {
                        TextField("IP address or host", text: $host)
                        if mode == 1 {
                            TextField("Pairing port", text: $pairingPort)
                            SecureField("6-digit pairing code", text: $pairingCode)
                        }
                        TextField(mode == 1 ? "ADB connection port" : "Port", text: $connectPort)
                    }.formStyle(.grouped)
                    if let status = model.wirelessStatus {
                        Label(status, systemImage: status.localizedCaseInsensitiveContains("fail") ? "exclamationmark.triangle" : "info.circle")
                            .font(.callout).foregroundStyle(status.localizedCaseInsensitiveContains("fail") ? .red : .secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if !model.recentWirelessEndpoints.isEmpty && mode == 2 {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("RECENT").font(.caption2.bold()).foregroundStyle(.secondary)
                            ForEach(model.recentWirelessEndpoints) { endpoint in
                                Button(endpoint.id) { host = endpoint.host; connectPort = String(endpoint.port) }.buttonStyle(.plain).foregroundStyle(.blue)
                            }
                        }
                    }
                    Spacer()
                    HStack {
                        if model.isWirelessBusy { ProgressView().controlSize(.small) }
                        Spacer()
                        Button(mode == 1 ? "Pair & Connect" : "Connect") {
                            Task {
                                if mode == 2 { await model.connectWireless(host: host, portText: connectPort) }
                                else { await model.pairWireless(host: host, pairingPortText: pairingPort, code: pairingCode, connectPortText: connectPort); pairingCode = "" }
                            }
                        }.buttonStyle(.borderedProminent).disabled(model.isWirelessBusy)
                    }
                }
            }.padding(20)
        }
        .frame(width: 540, height: 570)
        .task {
            if model.qrPayload == nil && !model.isQRPairing { model.startQRPairing() }
        }
        .onChange(of: mode) { oldMode, newMode in
            if oldMode == 0 { model.cancelQRPairing() }
            if newMode == 0 { model.startQRPairing() }
        }
        .onDisappear { model.cancelQRPairing() }
    }
}

private struct QRPairingPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            if let payload = model.qrPayload, let image = makeQRCode(from: payload) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 230, height: 230)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14))
                    .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
                    .accessibilityLabel("ADB wireless pairing QR code")
            } else if model.isQRPairing {
                ProgressView().controlSize(.large).frame(height: 254)
            } else {
                Image(systemName: qrResultSymbol)
                    .font(.system(size: 50)).foregroundStyle(qrResultColor).frame(height: 254)
            }

            if let status = model.qrPairingStatus {
                HStack(alignment: .top, spacing: 8) {
                    if model.isQRPairing { ProgressView().controlSize(.small) }
                    Text(status).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }.font(.callout).foregroundStyle(qrResultColor)
            }

            VStack(spacing: 4) {
                Text("On Android 11 or later").font(.caption.weight(.semibold))
                Text("Wireless debugging → Pair device with QR code")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Keep the Mac and Android device on the same Wi-Fi network.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Button(model.isQRPairing ? "Generate New QR" : "Generate QR") {
                model.startQRPairing()
            }.buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var qrResultSymbol: String {
        let status = model.qrPairingStatus ?? ""
        return status.localizedCaseInsensitiveContains("connected") || status.localizedCaseInsensitiveContains("success")
            ? "checkmark.circle.fill" : "qrcode"
    }

    private var qrResultColor: Color {
        let status = model.qrPairingStatus ?? ""
        if status.localizedCaseInsensitiveContains("fail") || status.localizedCaseInsensitiveContains("expired") { return .red }
        if status.localizedCaseInsensitiveContains("connected") || status.localizedCaseInsensitiveContains("success") { return .green }
        return .secondary
    }

    private func makeQRCode(from payload: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        let representation = NSCIImageRep(ciImage: output)
        let image = NSImage(size: representation.size)
        image.addRepresentation(representation)
        return image
    }
}
