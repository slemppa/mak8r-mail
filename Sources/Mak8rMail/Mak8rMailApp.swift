import MailCore
import SwiftUI

@main
struct Mak8rMailApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        Window("Mak8r Mail", id: "main") {
            RootView()
                .environment(app)
        }
        .defaultSize(width: 1240, height: 780)
        .windowStyle(.hiddenTitleBar)
        .commands { MailCommands(app: app) }

        WindowGroup("Uusi viesti", id: "compose", for: UUID.self) { $draftID in
            ComposeWindow(draftID: draftID)
                .environment(app)
                .tint(Theme.accent)
        }
        .defaultSize(width: 680, height: 560)
        .restorationBehavior(.disabled)

        MenuBarExtra {
            MenuBarContent()
                .environment(app)
        } label: {
            MenuBarLabel()
                .environment(app)
        }

        Settings {
            SettingsView()
                .environment(app)
                .tint(Theme.accent)
        }
    }
}
