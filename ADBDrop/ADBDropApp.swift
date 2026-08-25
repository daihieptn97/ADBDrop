import SwiftUI

@main
struct ADBDropApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup { ContentView(model: model) }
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
