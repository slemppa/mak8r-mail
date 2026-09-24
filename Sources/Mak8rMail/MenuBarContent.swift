import MailCore
import SwiftUI

/// Menu bar item: unread inbox mail and quick actions. Keeps the app alive when its window is closed.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if app.phase == .ready, let monitor = app.monitor {
            if monitor.unread.isEmpty {
                Text("Ei lukemattomia viestejä")
            } else {
                Text(monitor.unreadCount == 1 ? "1 lukematon" : "\(monitor.unreadCount) lukematonta")
                ForEach(monitor.unread.prefix(5)) { thread in
                    Button {
                        showMain()
                        Task { await app.openThread(thread.id) }
                    } label: {
                        Text("\(thread.sender) – \(thread.subject)")
                    }
                }
            }
            Divider()
            Button("Päivitä") { Task { await app.refreshNow() } }
        }
        Button("Avaa Mak8r Mail") { showMain() }
            .keyboardShortcut("o")
        Divider()
        Button("Lopeta") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func showMain() {
        openWindow(id: "main")
        NSApp.activate()
    }
}

struct MenuBarLabel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let count = app.monitor?.unreadCount ?? 0
        if count > 0 {
            Label("\(count)", systemImage: "envelope.badge")
                .labelStyle(.titleAndIcon)
        } else {
            Image(systemName: "envelope")
        }
    }
}
