import MailCore
import SwiftUI

struct ThreadDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    let store: MailStore

    var body: some View {
        if let thread = store.openThread {
            VStack(spacing: 0) {
                header(thread)
                Divider()
                ThreadWebView(
                    html: ThreadHTML.document(for: thread, me: store.me),
                    allowRemoteContent: app.remoteContentAllowed.contains(thread.id),
                    onAttachment: { action in
                        Task { await AttachmentActions.perform(action, thread: thread, app: app) }
                    },
                    onMailto: { address in
                        openWindow(id: "compose", value: app.compose(Draft(to: address)))
                    }
                )
                Divider()
                actionBar
            }
        } else if store.selectedThreadID != nil {
            ProgressView()
        } else {
            ContentUnavailableView("Valitse viesti", systemImage: "envelope.open", description: Text("j / k liikkuu, e arkistoi, c uusi viesti"))
        }
    }

    private func header(_ thread: MailThread) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(thread.subject.isEmpty ? "(ei aihetta)" : thread.subject)
                .font(.title2.weight(.semibold))
                .textSelection(.enabled)
            Spacer()
            if !app.remoteContentAllowed.contains(thread.id), thread.messages.contains(where: { $0.htmlBody != nil }) {
                Button("Näytä kuvat") { app.remoteContentAllowed.insert(thread.id) }
                    .buttonStyle(.link)
            }
            Button {
                Task { await store.toggleStar() }
            } label: {
                Image(systemName: store.selectedSummary?.isStarred == true ? "star.fill" : "star")
                    .foregroundStyle(store.selectedSummary?.isStarred == true ? .yellow : .secondary)
            }
            .buttonStyle(.borderless)
            .help("Tähti (s)")
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            composeButton("Vastaa", key: "r", icon: "arrowshape.turn.up.left", kind: .reply)
            composeButton("Kaikille", key: "a", icon: "arrowshape.turn.up.left.2", kind: .replyAll)
            composeButton("Välitä", key: "f", icon: "arrowshape.turn.up.right", kind: .forward)
            Spacer()
            Button { Task { await store.archive() } } label: { Label("Arkistoi", systemImage: "archivebox") }
                .help("Arkistoi (e)")
            Button { Task { await store.trash() } } label: { Label("Roskakoriin", systemImage: "trash") }
                .help("Roskakoriin (#)")
        }
        .labelStyle(.titleAndIcon)
        .buttonStyle(.borderless)
        .padding(.horizontal, 28)
        .padding(.vertical, 12)
    }

    private func composeButton(_ title: String, key: String, icon: String, kind: ComposeKind) -> some View {
        Button {
            if let draft = app.draft(for: kind) {
                openWindow(id: "compose", value: app.compose(draft))
            }
        } label: {
            Label(title, systemImage: icon)
        }
        .help("\(title) (\(key))")
    }
}
