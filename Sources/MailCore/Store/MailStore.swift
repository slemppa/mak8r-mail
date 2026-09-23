import Foundation
import Observation

/// App state: views, the active thread list, the open thread and optimistic mail actions.
@MainActor @Observable
public final class MailStore {
    private enum UndoAction {
        case archive(ThreadSummary, index: Int, removed: Bool)
        case trash(ThreadSummary, index: Int)
        case star(threadID: String, added: Bool)
        case unread(threadID: String)
    }

    @ObservationIgnored private let api: GmailAPI
    @ObservationIgnored private let viewsStore: ViewsConfigStore
    @ObservationIgnored private let pageSize: Int
    @ObservationIgnored private var cache: [String: MailThread] = [:]
    @ObservationIgnored private var nextPageToken: String?
    @ObservationIgnored private var listGeneration = 0
    @ObservationIgnored private var openGeneration = 0
    private var undoStack: [UndoAction] = []

    public private(set) var me: String?
    public private(set) var views: [MailView]
    public private(set) var activeViewID: MailView.ID?
    public private(set) var searchQuery: String?
    public private(set) var threads: [ThreadSummary] = []
    public private(set) var isLoading = false
    public private(set) var canLoadMore = false
    public private(set) var selectedThreadID: String?
    public private(set) var openThread: MailThread?
    public private(set) var unreadCounts: [MailView.ID: Int] = [:]
    public private(set) var isOffline = false
    public private(set) var needsSignIn = false
    public var toast: String?

    public init(api: GmailAPI, viewsStore: ViewsConfigStore, pageSize: Int = 50) {
        self.api = api
        self.viewsStore = viewsStore
        self.pageSize = pageSize
        self.views = viewsStore.load()
        self.activeViewID = views.first?.id
    }

    public var activeQuery: String? {
        searchQuery ?? views.first { $0.id == activeViewID }?.query
    }

    public var activeTitle: String {
        if let searchQuery { return "Haku: \(searchQuery)" }
        return views.first { $0.id == activeViewID }?.name ?? ""
    }

    public var canUndo: Bool { !undoStack.isEmpty }

    public var selectedSummary: ThreadSummary? {
        threads.first { $0.id == selectedThreadID }
    }

    // MARK: - Loading

    public func start() async {
        do {
            me = try await api.profileEmail()
            succeeded()
        } catch {
            handle(error, toast: nil)
            if needsSignIn { return }
        }
        await reloadList(keepSelection: false)
        await refreshCounts()
    }

    public func selectView(_ id: MailView.ID) async {
        activeViewID = id
        searchQuery = nil
        await reloadList(keepSelection: false)
    }

    public func search(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchQuery = trimmed.isEmpty ? nil : trimmed
        await reloadList(keepSelection: false)
    }

    public func saveSearchAsView(name: String) {
        guard let searchQuery else { return }
        let view = MailView(name: name, query: searchQuery)
        views.append(view)
        persistViews()
        activeViewID = view.id
        self.searchQuery = nil
    }

    public func updateViews(_ newViews: [MailView]) async {
        let previousQuery = activeQuery
        views = newViews
        persistViews()
        if searchQuery == nil, !views.contains(where: { $0.id == activeViewID }) {
            activeViewID = views.first?.id
        }
        if activeQuery != previousQuery { await reloadList(keepSelection: false) }
        await refreshCounts()
    }

    public func loadMore() async {
        guard let token = nextPageToken, let query = activeQuery, !isLoading else { return }
        let generation = listGeneration
        isLoading = true
        defer { if generation == listGeneration { isLoading = false } }
        do {
            let page = try await api.listThreads(query: query, pageToken: token, maxResults: pageSize)
            let summaries = try await fetchSummaries(page.ids)
            guard generation == listGeneration else { return }
            let existing = Set(threads.map(\.id))
            threads += summaries.filter { !existing.contains($0.id) }
            nextPageToken = page.nextPageToken
            canLoadMore = page.nextPageToken != nil
            succeeded()
        } catch {
            handle(error, toast: "Viestien lataus epäonnistui")
        }
    }

    public func refresh() async {
        await reloadList(keepSelection: true)
        await refreshCounts()
    }

    private func reloadList(keepSelection: Bool) async {
        guard let query = activeQuery else { return }
        listGeneration += 1
        let generation = listGeneration
        if !keepSelection {
            threads = []
            await select(threadID: nil)
        }
        isLoading = true
        defer { if generation == listGeneration { isLoading = false } }
        do {
            let page = try await api.listThreads(query: query, pageToken: nil, maxResults: pageSize)
            let summaries = try await fetchSummaries(page.ids)
            guard generation == listGeneration else { return }
            threads = summaries
            nextPageToken = page.nextPageToken
            canLoadMore = page.nextPageToken != nil
            succeeded()
            if let selected = selectedThreadID {
                if threads.contains(where: { $0.id == selected }) {
                    cache[selected] = nil
                    await reloadOpenThread(selected)
                } else {
                    await select(threadID: nil)
                }
            }
        } catch {
            handle(error, toast: "Viestien lataus epäonnistui")
        }
    }

    private func fetchSummaries(_ ids: [String]) async throws -> [ThreadSummary] {
        let api = self.api
        let me = self.me
        return try await withThrowingTaskGroup(of: (Int, ThreadSummary).self) { group in
            var results = [ThreadSummary?](repeating: nil, count: ids.count)
            var next = 0
            func enqueue() {
                let i = next
                next += 1
                group.addTask { (i, try await api.threadSummary(id: ids[i], me: me)) }
            }
            for _ in 0..<min(10, ids.count) { enqueue() }
            while let (i, summary) = try await group.next() {
                results[i] = summary
                if next < ids.count { enqueue() }
            }
            return results.compactMap { $0 }
        }
    }

    public func refreshCounts() async {
        let api = self.api
        let targets = views.map { ($0.id, $0.query) }
        let counts = await withTaskGroup(of: (MailView.ID, Int?).self) { group in
            for (id, query) in targets {
                group.addTask {
                    let count = query == "in:inbox"
                        ? try? await api.inboxUnreadCount()
                        : try? await api.unreadEstimate(query: query)
                    return (id, count)
                }
            }
            var acc: [MailView.ID: Int] = [:]
            for await (id, count) in group {
                if let count { acc[id] = count }
            }
            return acc
        }
        unreadCounts = counts
    }

    // MARK: - Selection

    public func select(threadID: String?) async {
        openGeneration += 1
        let generation = openGeneration
        selectedThreadID = threadID
        guard let threadID else {
            openThread = nil
            return
        }
        if let cached = cache[threadID] {
            openThread = cached
        } else {
            openThread = nil
            do {
                let thread = try await api.thread(id: threadID)
                guard generation == openGeneration else { return }
                cache[threadID] = thread
                openThread = thread
                succeeded()
            } catch {
                guard generation == openGeneration else { return }
                handle(error, toast: "Viestin avaaminen epäonnistui")
                return
            }
        }
        if openThread?.isUnread == true || threads.first(where: { $0.id == threadID })?.isUnread == true {
            await markRead(threadID)
        }
    }

    private func reloadOpenThread(_ id: String) async {
        let generation = openGeneration
        guard let thread = try? await api.thread(id: id), generation == openGeneration, selectedThreadID == id else { return }
        cache[id] = thread
        openThread = thread
    }

    public func selectNext() async {
        guard !threads.isEmpty else { return }
        guard let current = selectedIndex else {
            await select(threadID: threads[0].id)
            return
        }
        if current + 1 >= threads.count, canLoadMore {
            await loadMore()
        }
        if current + 1 < threads.count {
            await select(threadID: threads[current + 1].id)
        }
    }

    public func selectPrevious() async {
        guard !threads.isEmpty else { return }
        guard let current = selectedIndex else {
            await select(threadID: threads[0].id)
            return
        }
        if current > 0 { await select(threadID: threads[current - 1].id) }
    }

    private var selectedIndex: Int? {
        threads.firstIndex { $0.id == selectedThreadID }
    }

    public func cached(threadID: String) -> MailThread? { cache[threadID] }

    // MARK: - Actions

    private func markRead(_ id: String) async {
        applyLabels(id, add: [], remove: [GmailLabel.unread])
        do {
            try await api.modify(threadID: id, add: [], remove: [GmailLabel.unread])
        } catch {
            applyLabels(id, add: [GmailLabel.unread], remove: [])
            handle(error, toast: nil)
        }
    }

    public func archive() async {
        guard let id = selectedThreadID, let index = selectedIndex else { return }
        let summary = threads[index]
        let removes = activeQuery?.contains("in:inbox") ?? false
        if removes {
            removeRow(at: index)
            let op = Task { try await self.api.modify(threadID: id, add: [], remove: [GmailLabel.inbox]) }
            await selectAfterRemoval(at: index)
            do {
                try await op.value
                undoStack.append(.archive(summary, index: index, removed: true))
            } catch {
                insertRow(summary, at: index)
                await select(threadID: id)
                handle(error, toast: "Arkistointi epäonnistui")
            }
        } else {
            applyLabels(id, add: [], remove: [GmailLabel.inbox])
            do {
                try await api.modify(threadID: id, add: [], remove: [GmailLabel.inbox])
                undoStack.append(.archive(summary, index: index, removed: false))
            } catch {
                applyLabels(id, add: [GmailLabel.inbox], remove: [])
                handle(error, toast: "Arkistointi epäonnistui")
            }
        }
    }

    public func trash() async {
        guard let id = selectedThreadID, let index = selectedIndex else { return }
        let summary = threads[index]
        removeRow(at: index)
        let op = Task { try await self.api.trash(threadID: id) }
        await selectAfterRemoval(at: index)
        do {
            try await op.value
            undoStack.append(.trash(summary, index: index))
        } catch {
            insertRow(summary, at: index)
            await select(threadID: id)
            handle(error, toast: "Roskakoriin siirto epäonnistui")
        }
    }

    public func toggleStar() async {
        guard let id = selectedThreadID, let summary = selectedSummary else { return }
        let adding = !summary.isStarred
        let add = adding ? [GmailLabel.starred] : []
        let remove = adding ? [] : [GmailLabel.starred]
        applyLabels(id, add: add, remove: remove)
        do {
            try await api.modify(threadID: id, add: add, remove: remove)
            undoStack.append(.star(threadID: id, added: adding))
        } catch {
            applyLabels(id, add: remove, remove: add)
            handle(error, toast: "Tähden muutos epäonnistui")
        }
    }

    public func markUnread() async {
        guard let id = selectedThreadID else { return }
        applyLabels(id, add: [GmailLabel.unread], remove: [])
        do {
            try await api.modify(threadID: id, add: [GmailLabel.unread], remove: [])
            undoStack.append(.unread(threadID: id))
        } catch {
            applyLabels(id, add: [], remove: [GmailLabel.unread])
            handle(error, toast: "Merkintä epäonnistui")
        }
    }

    public func undo() async {
        guard let action = undoStack.popLast() else { return }
        do {
            switch action {
            case .archive(let summary, let index, let removed):
                try await api.modify(threadID: summary.id, add: [GmailLabel.inbox], remove: [])
                if removed {
                    insertRow(summary, at: index)
                } else {
                    applyLabels(summary.id, add: [GmailLabel.inbox], remove: [])
                }
                await select(threadID: summary.id)
            case .trash(let summary, let index):
                try await api.untrash(threadID: summary.id)
                insertRow(summary, at: index)
                await select(threadID: summary.id)
            case .star(let id, let added):
                let labels = [GmailLabel.starred]
                try await api.modify(threadID: id, add: added ? [] : labels, remove: added ? labels : [])
                applyLabels(id, add: added ? [] : labels, remove: added ? labels : [])
            case .unread(let id):
                try await api.modify(threadID: id, add: [], remove: [GmailLabel.unread])
                applyLabels(id, add: [], remove: [GmailLabel.unread])
            }
        } catch {
            handle(error, toast: "Kumoaminen epäonnistui")
        }
    }

    // MARK: - Helpers

    private func removeRow(at index: Int) {
        threads.remove(at: index)
    }

    private func insertRow(_ summary: ThreadSummary, at index: Int) {
        guard !threads.contains(where: { $0.id == summary.id }) else { return }
        threads.insert(summary, at: min(index, threads.count))
    }

    private func selectAfterRemoval(at index: Int) async {
        let next = index < threads.count ? threads[index] : threads.last
        await select(threadID: next?.id)
    }

    private func applyLabels(_ id: String, add: [String], remove: [String]) {
        if let i = threads.firstIndex(where: { $0.id == id }) {
            threads[i].labelIDs.formUnion(add)
            threads[i].labelIDs.subtract(remove)
        }
        func update(_ thread: inout MailThread) {
            for m in thread.messages.indices {
                thread.messages[m].labelIDs.subtract(remove)
                thread.messages[m].labelIDs.formUnion(add.filter { $0 != GmailLabel.unread })
            }
            // Marking unread applies to the latest message only, like Gmail.
            if add.contains(GmailLabel.unread), let last = thread.messages.indices.last {
                thread.messages[last].labelIDs.insert(GmailLabel.unread)
            }
        }
        if var cached = cache[id] {
            update(&cached)
            cache[id] = cached
        }
        if var open = openThread, open.id == id {
            update(&open)
            openThread = open
        }
    }

    private func persistViews() {
        do {
            try viewsStore.save(views)
        } catch {
            toast = "Näkymien tallennus epäonnistui"
        }
    }

    private func succeeded() {
        isOffline = false
    }

    private func handle(_ error: Error, toast message: String?) {
        if let e = error as? GmailError, e == .offline {
            isOffline = true
            if let message, message != "Viestien lataus epäonnistui" { toast = message }
            return
        }
        if let e = error as? AuthError, e == .invalidGrant || e == .notSignedIn {
            needsSignIn = true
            return
        }
        if let message { toast = message }
    }
}
