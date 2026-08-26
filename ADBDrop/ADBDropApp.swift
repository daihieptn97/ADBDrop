import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let openAction = UNNotificationAction(identifier: "openADBDrop", title: "Open ADBDrop", options: [.foreground])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "finderNoDevice", actions: [openAction], intentIdentifiers: [])
        ])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == "openADBDrop" || response.notification.request.content.categoryIdentifier == "finderNoDevice" {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
        completionHandler()
    }
}

@main
struct ADBDropApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .onOpenURL { model.handleFinderURL($0) }
        }
            .defaultSize(width: 1080, height: 740)
            .windowResizability(.contentMinSize)
        Settings {
            Form {
                Toggle("Notify when transfers finish", isOn: $model.notificationsEnabled)
                Button("Restart ADB", action: model.restartADB)
            }.padding(24).frame(width: 380)
        }
    }
}
