import MailCore
import SwiftUI

/// Side peek: the open thread slides in from the right over the list.
struct PeekView: View {
    @Environment(AppModel.self) private var app
    let store: MailStore
    let width: CGFloat
    let onResize: (CGFloat) -> Void
    @State private var dragStart: CGFloat?

    var body: some View {
        HStack(spacing: 0) {
            resizeHandle
            VStack(spacing: 0) {
                topBar
                Divider()
                content
            }
            .background(.background)
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .background(.background)
        .compositingGroup()
        .shadow(color: .black.opacity(0.12), radius: 18, x: -4)
    }

    private var resizeHandle: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1)
            .overlay(Color.clear.frame(width: 8).contentShape(Rectangle()))
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = dragStart ?? width
                        if dragStart == nil { dragStart = width }
                        onResize(start - value.translation.width)
                    }
                    .onEnded { _ in dragStart = nil }
            )
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button { store.closePeek() } label: { Image(systemName: "xmark") }
                .help("Sulje (esc)")
            Spacer()
            Button { Task { await store.archive() } } label: { Image(systemName: "archivebox") }
                .help("Arkistoi (e)")
            Button { Task { await store.trash() } } label: { Image(systemName: "trash") }
                .help("Roskakoriin (#)")
            Button { Task { await store.toggleStar() } } label: {
                Image(systemName: store.selectedSummary?.isStarred == true ? "star.fill" : "star")
                    .foregroundStyle(store.selectedSummary?.isStarred == true ? .yellow : .secondary)
            }
            .help("Tähti (s)")
            Button { app.openCompose(.reply) } label: { Image(systemName: "arrowshape.turn.up.left") }
                .help("Vastaa (r)")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        if let thread = store.openThread {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(thread.subject.isEmpty ? "(ei aihetta)" : thread.subject)
                        .font(.system(size: 20, weight: .semibold))
                        .textSelection(.enabled)
                    Spacer()
                    if !app.remoteContentAllowed.contains(thread.id), thread.messages.contains(where: { $0.htmlBody != nil }) {
                        Button("Näytä kuvat") { app.remoteContentAllowed.insert(thread.id) }
                            .buttonStyle(.link)
                            .font(.callout)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 18)
                .padding(.bottom, 4)
                ThreadWebView(
                    html: ThreadHTML.document(for: thread, me: store.me, allowRemoteContent: app.remoteContentAllowed.contains(thread.id)),
                    allowRemoteContent: app.remoteContentAllowed.contains(thread.id),
                    onAttachment: { action in
                        Task { await AttachmentActions.perform(action, thread: thread, app: app) }
                    },
                    onMailto: { address in
                        app.openComposeWindow?(app.compose(Draft(to: address)))
                    },
                    focusRequest: app.detailFocusRequest
                )
                Divider()
                HStack(spacing: 18) {
                    composeButton("Vastaa", "arrowshape.turn.up.left", .reply)
                    composeButton("Kaikille", "arrowshape.turn.up.left.2", .replyAll)
                    composeButton("Välitä", "arrowshape.turn.up.right", .forward)
                    Spacer()
                }
                .labelStyle(.titleAndIcon)
                .buttonStyle(.borderless)
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func composeButton(_ title: String, _ icon: String, _ kind: ComposeKind) -> some View {
        Button { app.openCompose(kind) } label: { Label(title, systemImage: icon) }
    }
}
