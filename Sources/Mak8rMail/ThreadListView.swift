import MailCore
import SwiftUI

/// Full-width, Notion Mail-style list: date groups, one line per thread, side peek on the right.
struct ThreadListView: View {
    @Environment(AppModel.self) private var app
    let store: MailStore
    @AppStorage("peekFraction") private var peekFraction = 0.55

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .trailing) {
                list
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if store.isPeekOpen {
                    PeekView(store: store, width: peekWidth(total: geo.size.width)) { newWidth in
                        peekFraction = min(0.85, max(0.35, newWidth / geo.size.width))
                    }
                    .transition(.move(edge: .trailing))
                }
            }
            .animation(.easeOut(duration: 0.18), value: store.isPeekOpen)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Text(store.activeTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.leading, 12)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarSpacer(.flexible)
            ToolbarItem {
                if !store.checkedIDs.isEmpty {
                    BulkToolbar(store: store)
                } else if store.isPeekOpen {
                    PeekToolbar(store: store)
                } else if store.isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Button {
                        Task { await app.refreshNow() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Päivitä (⌘R)")
                }
            }
        }
    }

    /// ⌘-click toggles, ⇧-click extends the multi-selection, a plain click opens the thread.
    private func tap(_ id: String) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            store.toggleChecked(id)
        } else if flags.contains(.shift) {
            store.checkRange(to: id)
        } else {
            store.clearChecked()
            Task { await store.select(threadID: id) }
        }
    }

    private func peekWidth(total: CGFloat) -> CGFloat {
        max(420, total * peekFraction)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                    let groups = ThreadGrouping.groups(store.threads)
                    ForEach(groups) { group in
                        Text(group.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.top, group.id == groups.first?.id ? 4 : 22)
                            .padding(.bottom, 8)
                            .padding(.horizontal, 12)
                        Divider().padding(.horizontal, 12)
                        ForEach(group.threads) { thread in
                            ThreadRow(
                                thread: thread,
                                selected: thread.id == store.selectedThreadID,
                                checked: store.checkedIDs.contains(thread.id),
                                selecting: !store.checkedIDs.isEmpty,
                                onToggleCheck: { store.toggleChecked(thread.id) }
                            )
                            .id(thread.id)
                            .onTapGesture { tap(thread.id) }
                                .onAppear {
                                    if thread.id == store.threads.last?.id, store.canLoadMore {
                                        Task { await store.loadMore() }
                                    }
                                }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
            .overlay {
                if store.threads.isEmpty {
                    if store.isLoading {
                        ProgressView()
                    } else {
                        ContentUnavailableView("Ei viestejä", systemImage: "tray")
                    }
                }
            }
            .onChange(of: store.selectedThreadID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }
}

struct ThreadRow: View {
    let thread: ThreadSummary
    let selected: Bool
    var checked = false
    var selecting = false
    var onToggleCheck: () -> Void = {}
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            leading
            HStack(spacing: 5) {
                Text(thread.sender)
                    .fontWeight(thread.isUnread ? .semibold : .regular)
                    .lineLimit(1)
                if thread.messageCount > 1 {
                    Text("\(thread.messageCount)").foregroundStyle(.tertiary)
                }
            }
            .frame(width: 210, alignment: .leading)
            Text(thread.subject.isEmpty ? "(ei aihetta)" : thread.subject)
                .foregroundStyle(thread.isUnread ? .primary : .secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if thread.hasAttachments {
                Image(systemName: "paperclip").foregroundStyle(.tertiary)
            }
            if thread.isStarred {
                Image(systemName: "star.fill").foregroundStyle(.yellow).font(.system(size: 11))
            }
            Text(RelativeDate.format(thread.date))
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 52, alignment: .trailing)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .background(
            checked || selected ? AnyShapeStyle(Color.accentColor.opacity(checked ? 0.16 : 0.12)) : hovering ? AnyShapeStyle(.quinary) : AnyShapeStyle(.clear),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .onHover { hovering = $0 }
    }

    /// Unread dot normally; a selection circle on hover, while selecting, or when checked.
    @ViewBuilder
    private var leading: some View {
        if checked || selecting || hovering {
            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 14))
                .foregroundStyle(checked ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
                .onTapGesture(perform: onToggleCheck)
                .help("Valitse (x)")
        } else {
            Circle()
                .fill(thread.isUnread ? Color.accentColor : .clear)
                .frame(width: 6, height: 6)
                .frame(width: 16, height: 16)
        }
    }
}

/// Actions for the multi-selection, shown in the toolbar.
struct BulkToolbar: View {
    let store: MailStore

    var body: some View {
        HStack(spacing: 2) {
            Text(store.checkedIDs.count == 1 ? "1 valittu" : "\(store.checkedIDs.count) valittu")
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 8)
            button("archivebox", "Arkistoi (e)") { await store.archive() }
            button("trash", "Roskakoriin (#)") { await store.trash() }
            button("star", "Tähti (s)") { await store.toggleStar() }
            button("envelope.open", "Merkitse luetuksi (⇧I)") { await store.markRead() }
            button("envelope.badge", "Merkitse lukemattomaksi (⇧U)") { await store.markUnread() }
            Divider().frame(height: 16).padding(.horizontal, 6)
            button("xmark", "Tyhjennä valinta (esc)") { store.clearChecked() }
        }
    }

    private func button(_ symbol: String, _ help: String, action: @escaping @MainActor () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}

enum RelativeDate {
    static func format(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        if calendar.isDate(date, inSameDayAs: now) {
            return String(format: "%d.%02d", c.hour ?? 0, c.minute ?? 0)
        }
        if calendar.component(.year, from: now) == c.year {
            return "\(c.day ?? 0).\(c.month ?? 0)."
        }
        return "\(c.day ?? 0).\(c.month ?? 0).\(c.year ?? 0)"
    }
}
