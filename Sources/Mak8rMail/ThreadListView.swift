import MailCore
import SwiftUI

struct ThreadListView: View {
    @Environment(AppModel.self) private var app
    let store: MailStore
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: selection) {
                ForEach(store.threads) { thread in
                    ThreadRow(thread: thread)
                        .tag(thread.id)
                        .onAppear {
                            if thread.id == store.threads.last?.id, store.canLoadMore {
                                Task { await store.loadMore() }
                            }
                        }
                }
                if store.isLoading, !store.threads.isEmpty {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                }
            }
            .listStyle(.inset)
            .focused($focused)
            .onChange(of: app.listFocusRequest) { focused = true }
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
                if let id { withAnimation(.easeOut(duration: 0.1)) { proxy.scrollTo(id) } }
            }
        }
    }

    private var selection: Binding<String?> {
        Binding(
            get: { store.selectedThreadID },
            set: { id in
                guard id != store.selectedThreadID else { return }
                Task { await store.select(threadID: id) }
            }
        )
    }
}

struct ThreadRow: View {
    let thread: ThreadSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Circle()
                    .fill(thread.isUnread ? Color.accentColor : .clear)
                    .frame(width: 7, height: 7)
                Text(thread.sender)
                    .fontWeight(thread.isUnread ? .semibold : .regular)
                    .lineLimit(1)
                if thread.messageCount > 1 {
                    Text("\(thread.messageCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if thread.hasAttachments {
                    Image(systemName: "paperclip").font(.caption).foregroundStyle(.secondary)
                }
                if thread.isStarred {
                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                }
                Text(RelativeDate.format(thread.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(thread.subject.isEmpty ? "(ei aihetta)" : thread.subject)
                .fontWeight(thread.isUnread ? .medium : .regular)
                .lineLimit(1)
                .padding(.leading, 13)
            Text(thread.snippet)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .padding(.leading, 13)
        }
        .padding(.vertical, 5)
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
