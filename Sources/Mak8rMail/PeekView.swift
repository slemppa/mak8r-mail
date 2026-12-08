import MailCore
import SwiftUI

/// Side peek: the open thread slides in from the right over the list.
struct PeekView: View {
    @Environment(AppModel.self) private var app
    let store: MailStore
    let width: CGFloat
    let onResize: (CGFloat) -> Void
    @State private var dragStart: CGFloat?
    @State private var rendered = RenderedThread()

    var body: some View {
        HStack(spacing: 0) {
            resizeHandle
            VStack(spacing: 0) {
                PeekToolbar(store: store)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                content
            }
            .background(Theme.background)
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .background(Theme.background)
    }

    private var resizeHandle: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(width: 1)
            .overlay(Color.clear.frame(width: 8).contentShape(Rectangle()).pointerStyle(.columnResize))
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

    @ViewBuilder
    private var content: some View {
        // While an uncached thread loads, the previous one stays (dimmed) so the web view and its
        // focus survive; a spinner replacing it would tear the WKWebView down.
        if store.openThread == nil, !store.isOpeningThread {
            ContentUnavailableView {
                Label("Viestin avaaminen epäonnistui", systemImage: "exclamationmark.triangle")
            } actions: {
                if let id = store.selectedThreadID {
                    Button("Yritä uudelleen") { Task { await store.select(threadID: id) } }
                        .buttonStyle(.ink)
                }
            }
        } else if let thread = store.openThread ?? rendered.thread {
            let loading = store.openThread == nil
            let allowImages = app.imagesAllowed(in: thread)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(thread.subject.isEmpty ? "(ei aihetta)" : thread.subject)
                        .font(Mak8rBrand.sans(16, weight: .semibold))
                        .textSelection(.enabled)
                    Spacer()
                    if !allowImages, thread.messages.contains(where: { $0.htmlBody != nil }) {
                        Button("Näytä kuvat") { app.remoteContentAllowed.insert(thread.id) }
                            .buttonStyle(.pressable)
                            .font(Theme.meta)
                            .foregroundStyle(Theme.accent)
                        if app.settings.app.remoteImages == .allowFromSenders, let sender = app.imageSender(of: thread) {
                            Button("Salli aina lähettäjältä \(sender)") { app.trustImages(from: sender) }
                                .buttonStyle(.pressable)
                                .font(Theme.meta)
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 12)
                ThreadWebView(
                    html: rendered.document(for: thread, me: store.me, allowRemoteContent: allowImages, unreadAtOpen: store.openUnreadIDs),
                    allowRemoteContent: allowImages,
                    onAttachment: { action in
                        Task { await AttachmentActions.perform(action, thread: thread, app: app) }
                    },
                    onMailto: { address in
                        guard var draft = app.draft(for: .new) else { return }
                        draft.to = address
                        app.presentCompose(draft)
                    },
                    focusRequest: app.detailFocusRequest
                )
            }
            .opacity(loading ? 0.4 : 1)
            .allowsHitTesting(!loading)
            .overlay { if loading { ProgressView() } }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The peek's last rendered document. Rebuilt only when the thread or image setting changes, not on
/// every body pass (each resize-drag frame). Messages unread when first shown stay expanded, so
/// marking the thread read leaves the HTML as it was and the reading pane does not reload.
@MainActor
final class RenderedThread {
    private(set) var thread: MailThread?
    private var seen: Set<String> = []
    private var open: Set<String> = []
    private var key: (thread: MailThread, me: String?, remote: Bool)?
    private var html = ""

    func document(for thread: MailThread, me: String?, allowRemoteContent: Bool, unreadAtOpen: Set<String>) -> String {
        if thread.id != self.thread?.id {
            seen = []
            open = []
        }
        self.thread = thread
        for message in thread.messages where !seen.contains(message.id) {
            seen.insert(message.id)
            if message.isUnread || unreadAtOpen.contains(message.id) { open.insert(message.id) }
        }
        if let key, key.thread == thread, key.me == me, key.remote == allowRemoteContent { return html }
        html = ThreadHTML.document(for: thread, me: me, allowRemoteContent: allowRemoteContent, openMessageIDs: open)
        key = (thread, me, allowRemoteContent)
        return html
    }
}
