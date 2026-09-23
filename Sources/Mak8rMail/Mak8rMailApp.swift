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
        .commands { MailCommands(app: app) }
    }
}
