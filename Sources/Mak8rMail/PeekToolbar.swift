import MailCore
import SwiftUI

/// Side peek actions, shown in the window toolbar while a thread is open.
struct PeekToolbar: View {
    @Environment(AppModel.self) private var app
    let store: MailStore

    var body: some View {
        HStack(spacing: 2) {
            button("arrowshape.turn.up.left", "Vastaa (r)") { app.openCompose(.reply) }
            button("arrowshape.turn.up.left.2", "Vastaa kaikille (a)") { app.openCompose(.replyAll) }
            button("arrowshape.turn.up.right", "Välitä (f)") { app.openCompose(.forward) }
            Divider().frame(height: 16).padding(.horizontal, 6)
            button("archivebox", "Arkistoi (e)") { Task { await store.archive() } }
            button("trash", "Roskakoriin (#)") { Task { await store.trash() } }
            button(store.selectedSummary?.isStarred == true ? "star.fill" : "star", "Tähti (s)",
                   tint: store.selectedSummary?.isStarred == true ? .yellow : nil) {
                Task { await store.toggleStar() }
            }
            Divider().frame(height: 16).padding(.horizontal, 6)
            button("xmark", "Sulje (esc)") { store.closePeek() }
        }
    }

    private func button(_ symbol: String, _ help: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}
