import MailCore
import SwiftUI

/// Menu bar item: unread inbox mail and quick actions. Keeps the app alive when its window is closed.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if !app.sessions.isEmpty {
            let many = app.sessions.count > 1
            ForEach(app.sessions) { session in
                let monitor = session.monitor
                if many { Text(session.email).font(Theme.title) }
                if monitor.unread.isEmpty {
                    Text("Ei lukemattomia viestejä")
                } else {
                    Text(monitor.unreadCount == 1 ? "1 lukematon" : "\(monitor.unreadCount) lukematonta")
                    ForEach(monitor.unread.prefix(5)) { thread in
                        Button {
                            showMain()
                            Task { await app.openThread(thread.id, account: session.email) }
                        } label: {
                            Text("\(thread.sender) – \(thread.subject)")
                        }
                    }
                }
                if many { Divider() }
            }
            if !many { Divider() }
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
        let count = app.totalUnread
        if count > 0 {
            Label("\(count)", systemImage: "envelope.badge")
                .labelStyle(.titleAndIcon)
        } else {
            Image(systemName: "envelope")
        }
    }
}
