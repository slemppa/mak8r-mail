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
                if store.isPeekOpen {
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
                            ThreadRow(thread: thread, selected: thread.id == store.selectedThreadID)
                                .id(thread.id)
                                .onTapGesture { Task { await store.select(threadID: thread.id) } }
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
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(thread.isUnread ? Color.accentColor : .clear)
                .frame(width: 6, height: 6)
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
            selected ? AnyShapeStyle(Color.accentColor.opacity(0.12)) : hovering ? AnyShapeStyle(.quinary) : AnyShapeStyle(.clear),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .onHover { hovering = $0 }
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
