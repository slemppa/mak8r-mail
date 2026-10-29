import Foundation
import Observation
import os

/// App state: views, the active thread list, the open thread and optimistic mail actions.
@MainActor @Observable
public final class MailStore {
    private enum LocalChange {
        case removed(String)
        case restored(ThreadSummary, index: Int)
        case labels(String, add: [String], remove: [String])
    }

    private enum UndoAction {
        case archive(ThreadSummary, index: Int, removed: Bool)
        case trash(ThreadSummary, index: Int)
        case star(threadID: String, added: Bool)
        case unread(threadID: String)
        case read(threadID: String)
        /// A multi-select action; undone as one step.
        case bulk([UndoAction])
    }

    private struct UndoEntry {
        let id: Int
        let action: UndoAction
        /// The removal's Gmail call while it may still be running; undo waits for it.
        var operation: Task<Void, Error>?
    }

    /// The parts of a bulk undo that failed; they go back on the stack.
    private struct PartialUndo: Error {
        let remaining: [UndoAction]
        let error: Error
    }

    @ObservationIgnored private let api: GmailAPI
    @ObservationIgnored private let viewsStore: ViewsConfigStore
    @ObservationIgnored private let pageSize: Int
    @ObservationIgnored private let summaries: SummaryCache
    @ObservationIgnored private var cache: [String: MailThread] = [:]
    @ObservationIgnored private var nextPageToken: String?
    @ObservationIgnored private var listGeneration = 0
    @ObservationIgnored private var openGeneration = 0
    /// Local edits made while a refresh is in flight; replayed onto its (older) result.
    @ObservationIgnored private var changesDuringRefresh: [LocalChange]?
    /// Threads just taken out of a list: Gmail search keeps returning them for a few seconds.
    @ObservationIgnored private var recentlyRemoved: [String: (query: String, until: ContinuousClock.Instant)] = [:]
    @ObservationIgnored var removalGrace: Duration = .seconds(10)
    /// Changes when the list shows another view or search; a refresh does not change it.
    @ObservationIgnored private var listEpoch = 0
    /// Owner of the spinner: the newest load clears it, whatever refreshes ran meanwhile.
    @ObservationIgnored private var loadToken = 0
    private var undoStack: [UndoEntry] = []
    @ObservationIgnored private var nextUndoID = 0

    public private(set) var me: String?
    public private(set) var views: [MailView]
    public private(set) var activeViewID: MailView.ID?
    public private(set) var searchQuery: String?
    public private(set) var threads: [ThreadSummary] = []
    public private(set) var isLoading = false
    public private(set) var canLoadMore = false
    public private(set) var selectedThreadID: String?
    public private(set) var openThread: MailThread?
    /// Messages of the open thread that were unread when it was opened; the reading pane keeps
    /// them expanded after they are marked read.
    public private(set) var openUnreadIDs: Set<String> = []
    /// The selected thread is being fetched (not set when opening it failed).
    public private(set) var isOpeningThread = false
    /// Whether the side peek shows the selected thread. With it closed, j/k only move the highlight.
    public private(set) var isPeekOpen = false
    /// Multi-selected threads; when non-empty, actions apply to all of them.
    public private(set) var checkedIDs: Set<String> = []
    @ObservationIgnored private var checkAnchor: String?
    public private(set) var unreadCounts: [MailView.ID: Int] = [:]
    /// The filter bar's chips for the open view; differs from the view's saved filters until saved.
    public private(set) var draftFilters: [MailFilter] = []
    public private(set) var isOffline = false
    public private(set) var needsSignIn = false
    public var toast: String?
    public var markReadPolicy: MarkReadPolicy = .immediately
    public var afterArchive: AfterArchive = .next
    @ObservationIgnored public var markReadDelay: Duration = .seconds(2)
    @ObservationIgnored var pendingRead: Task<Void, Never>?
    /// Called when a thread is marked read (`false`) or unread (`true`) here, for badges kept elsewhere.
    @ObservationIgnored public var onUnreadChanged: ((_ threadID: String, _ unread: Bool) -> Void)?
    @ObservationIgnored private var countsTask: Task<Void, Never>?

    public init(api: GmailAPI, viewsStore: ViewsConfigStore, pageSize: Int = 50, summaries: SummaryCache = SummaryCache()) {
        self.api = api
        self.viewsStore = viewsStore
        self.pageSize = pageSize
        self.summaries = summaries
        self.views = viewsStore.load()
        self.activeViewID = views.first?.id
        self.draftFilters = views.first?.filters ?? []
    }

    private var activeView: MailView? {
        (views + MailView.folders).first { $0.id == activeViewID }
    }

    public var activeQuery: String? {
        searchQuery ?? activeView.map { MailFilter.query(base: $0.query, draftFilters) }
    }

    public var activeTitle: String {
        if let searchQuery { return "Haku: \(searchQuery)" }
        return activeView?.name ?? ""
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
        await reloadList()
        await refreshCounts()
    }

    public func selectView(_ id: MailView.ID) async {
        activeViewID = id
        searchQuery = nil
        draftFilters = activeView?.filters ?? []
        await reloadList()
    }

    // MARK: - Filters

    /// The chips differ from what the open view has saved.
    public var filtersChanged: Bool {
        searchQuery == nil && draftFilters != (activeView?.filters ?? [])
    }

    /// Whether the open view is one of the user's views, so its filters can be saved into it.
    public var canSaveFiltersToView: Bool {
        views.contains { $0.id == activeViewID }
    }

    public func addFilter(_ filter: MailFilter) async {
        await setFilters(draftFilters + [filter])
    }

    public func updateFilter(_ filter: MailFilter) async {
        await setFilters(draftFilters.map { $0.id == filter.id ? filter : $0 })
    }

    public func removeFilter(_ id: MailFilter.ID) async {
        await setFilters(draftFilters.filter { $0.id != id })
    }

    /// Reloads only when the Gmail query changes; a chip still without a value changes nothing.
    public func setFilters(_ filters: [MailFilter]) async {
        let previousQuery = activeQuery
        draftFilters = filters
        if activeQuery != previousQuery { await reloadList() }
    }

    /// Writes the chips into the open view.
    public func saveFilters() {
        guard let i = views.firstIndex(where: { $0.id == activeViewID }) else { return }
        views[i].filters = draftFilters
        persistViews()
        Task { await refreshCounts() }
    }

    public func resetFilters() async {
        await setFilters(activeView?.filters ?? [])
    }

    /// A new view with the open view's search and the chips; the open view stays as it was.
    public func saveFiltersAsView(name: String) {
        guard let base = activeView else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let view = MailView(name: trimmed.isEmpty ? base.name : trimmed, query: base.query, filters: draftFilters)
        views.append(view)
        persistViews()
        activeViewID = view.id
        Task { await refreshCounts() }
    }

    public func search(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchQuery = trimmed.isEmpty ? nil : trimmed
        await reloadList()
    }

    public func saveSearchAsView(name: String) {
        guard let searchQuery else { return }
        let view = MailView(name: name, query: searchQuery)
        views.append(view)
        persistViews()
        activeViewID = view.id
        self.searchQuery = nil
        draftFilters = []
    }

    public func updateViews(_ newViews: [MailView]) async {
        let previousQuery = activeQuery
        let previousSaved = activeView?.filters
        views = newViews
        persistViews()
        if searchQuery == nil, activeView == nil {
            activeViewID = views.first?.id
            draftFilters = activeView?.filters ?? []
        } else if activeView?.filters != previousSaved {
            draftFilters = activeView?.filters ?? []
        }
        if activeQuery != previousQuery { await reloadList() }
        await refreshCounts()
    }

    /// A new view on the inbox, opened so the filter bar can shape it.
    public func createView(name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let view = MailView(name: trimmed.isEmpty ? "Uusi näkymä" : trimmed, query: "in:inbox")
        await updateViews(views + [view])
        await selectView(view.id)
    }

    /// Copies the view right after the original; its filters get new ids.
    public func duplicateView(_ id: MailView.ID) async {
        guard let i = views.firstIndex(where: { $0.id == id }) else { return }
        let original = views[i]
        let copy = MailView(
            name: "\(original.name) (kopio)",
            query: original.query,
            icon: original.icon,
            filters: original.filters.map { MailFilter($0.kind, negated: $0.negated) }
        )
        var next = views
        next.insert(copy, at: i + 1)
        await updateViews(next)
    }

    /// Moves a view in front of `target`; nil moves it last.
    public func moveView(_ id: MailView.ID, before target: MailView.ID?) async {
        guard id != target, let view = views.first(where: { $0.id == id }) else { return }
        var next = views.filter { $0.id != id }
        let index = target.flatMap { t in next.firstIndex { $0.id == t } } ?? next.count
        next.insert(view, at: index)
        await updateViews(next)
    }

    public func editView(_ id: MailView.ID, _ change: (inout MailView) -> Void) async {
        guard let i = views.firstIndex(where: { $0.id == id }) else { return }
        var next = views
        change(&next[i])
        await updateViews(next)
    }

    /// The last view cannot be deleted.
    public func deleteView(_ id: MailView.ID) async {
        guard views.count > 1 else { return }
        await updateViews(views.filter { $0.id != id })
    }

    public func loadMore() async {
        guard let token = nextPageToken, let query = activeQuery, !isLoading else { return }
        let generation = listGeneration
        let done = beginLoading()
        defer { done() }
        do {
            let page = try await api.listThreads(query: query, pageToken: token, maxResults: pageSize)
            let summaries = try await fetchSummaries(page, generation: generation)
            guard generation == listGeneration else { return }
            let existing = Set(threads.map(\.id))
            let added = withoutRecentlyRemoved(summaries.filter { !existing.contains($0.id) }, query: query)
            dropStaleCache(added)
            threads += added
            nextPageToken = page.nextPageToken
            canLoadMore = page.nextPageToken != nil
            succeeded()
        } catch {
            handle(error, toast: "Viestien lataus epäonnistui")
        }
    }

    public func refresh() async {
        if me == nil { me = try? await api.profileEmail() }
        await mergeFirstPage()
        await refreshCounts()
    }

    /// Fetches page 1 and merges it into the loaded list: new mail appears on top, loaded older pages
    /// and the open thread stay put, and actions taken meanwhile are not overwritten.
    private func mergeFirstPage() async {
        guard let query = activeQuery else { return }
        listGeneration += 1
        let generation = listGeneration
        changesDuringRefresh = []
        defer { if generation == listGeneration { changesDuringRefresh = nil } }
        do {
            let page = try await api.listThreads(query: query, pageToken: nil, maxResults: pageSize)
            let fresh = try await fetchSummaries(page, generation: generation)
            guard generation == listGeneration else { return }
            succeeded()

            let freshIDs = Set(fresh.map(\.id))
            var tail: [ThreadSummary] = []
            if page.nextPageToken != nil {
                if let last = fresh.last, let k = threads.firstIndex(where: { $0.id == last.id }) {
                    tail = threads[(k + 1)...].filter { !freshIDs.contains($0.id) }
                } else {
                    tail = threads.dropFirst(pageSize).filter { !freshIDs.contains($0.id) }
                }
            }
            var merged = withoutRecentlyRemoved(fresh, query: query) + tail
            for change in changesDuringRefresh ?? [] {
                switch change {
                case .removed(let id):
                    merged.removeAll { $0.id == id }
                case .restored(let summary, let index):
                    if !merged.contains(where: { $0.id == summary.id }) {
                        merged.insert(summary, at: min(index, merged.count))
                    }
                case .labels(let id, let add, let remove):
                    if let i = merged.firstIndex(where: { $0.id == id }) {
                        merged[i].labelIDs.formUnion(add)
                        merged[i].labelIDs.subtract(remove)
                    }
                }
            }
            dropStaleCache(merged)
            threads = merged
            checkedIDs.formIntersection(merged.map(\.id))
            if tail.isEmpty {
                nextPageToken = page.nextPageToken
                canLoadMore = page.nextPageToken != nil
            }
            if let selected = selectedThreadID {
                if !threads.contains(where: { $0.id == selected }) {
                    await select(threadID: nil)
                } else if isPeekOpen, cache[selected] == nil {
                    await reloadOpenThread(selected)
                }
            }
        } catch {
            handle(error, toast: "Viestien lataus epäonnistui")
        }
    }

    private func reloadList() async {
        guard let query = activeQuery else { return }
        listGeneration += 1
        listEpoch += 1
        let generation = listGeneration
        threads = []
        clearChecked()
        // Undo would put rows back into the wrong list.
        undoStack = []
        await select(threadID: nil)
        let done = beginLoading()
        defer { done() }
        do {
            let page = try await api.listThreads(query: query, pageToken: nil, maxResults: pageSize)
            let summaries = withoutRecentlyRemoved(try await fetchSummaries(page, generation: generation), query: query)
            guard generation == listGeneration else { return }
            dropStaleCache(summaries)
            threads = summaries
            nextPageToken = page.nextPageToken
            canLoadMore = page.nextPageToken != nil
            succeeded()
        } catch {
            handle(error, toast: "Viestien lataus epäonnistui")
        }
    }

    /// Returns the call that ends this load; a later load takes the spinner over.
    private func beginLoading() -> () -> Void {
        loadToken += 1
        let token = loadToken
        isLoading = true
        return { [weak self] in
            guard let self, token == self.loadToken else { return }
            self.isLoading = false
        }
    }

    /// An open thread cached before it got new messages would show without them.
    private func dropStaleCache(_ summaries: [ThreadSummary]) {
        for summary in summaries {
            if let cached = cache[summary.id], cached.messages.count != summary.messageCount {
                cache[summary.id] = nil
            }
        }
    }

    private func withoutRecentlyRemoved(_ list: [ThreadSummary], query: String) -> [ThreadSummary] {
        let now = ContinuousClock.now
        recentlyRemoved = recentlyRemoved.filter { $0.value.until > now }
        return list.filter { recentlyRemoved[$0.id]?.query != query }
    }

    /// Unchanged threads come from the cache; a newer load stops this one from fetching more.
    private func fetchSummaries(_ page: ThreadPage, generation: Int) async throws -> [ThreadSummary] {
        try await summaries.summaries(for: page, me: me, api: api) { [weak self] in
            self?.listGeneration == generation
        }
    }

    /// Sidebar counts come from Gmail; refetch them shortly after a read/unread change.
    private func scheduleCountsRefresh() {
        countsTask?.cancel()
        countsTask = Task { [weak self] in
            // Gmail search lags label changes by a few seconds; the second pass catches up.
            for delay in [2, 8] {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                await self?.refreshCounts()
            }
        }
    }

    public func refreshCounts() async {
        let api = self.api
        let targets = views.map { ($0.id, $0.effectiveQuery) }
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
        pendingRead?.cancel()
        pendingRead = nil
        selectedThreadID = threadID
        isPeekOpen = threadID != nil
        isOpeningThread = false
        guard let threadID else {
            openThread = nil
            return
        }
        if let cached = cache[threadID] {
            show(cached)
        } else {
            openThread = nil
            isOpeningThread = true
            do {
                let thread = try await api.thread(id: threadID)
                guard generation == openGeneration else { return }
                isOpeningThread = false
                cache[threadID] = thread
                show(thread)
                succeeded()
            } catch {
                guard generation == openGeneration else { return }
                isOpeningThread = false
                handle(error, toast: "Viestin avaaminen epäonnistui")
                return
            }
        }
        if openThread?.isUnread == true || threads.first(where: { $0.id == threadID })?.isUnread == true {
            switch markReadPolicy {
            case .immediately:
                await markRead(threadID)
            case .never:
                break
            case .afterDelay:
                let delay = markReadDelay
                pendingRead = Task { [weak self] in
                    do { try await Task.sleep(for: delay) } catch { return }
                    guard let self, generation == self.openGeneration else { return }
                    await self.markRead(threadID)
                }
            }
        }
        await loadInlineImages(threadID)
    }

    /// Fetches the image parts the HTML bodies show with `cid:` URLs; the thread comes without them.
    private func loadInlineImages(_ threadID: String) async {
        guard let thread = cache[threadID] else { return }
        let wanted = thread.messages.flatMap { message in
            message.attachments.filter { a in
                guard a.inlineData == nil, a.attachmentID != nil, a.size <= 10_000_000,
                      let cid = a.contentID, let html = message.htmlBody else { return false }
                return html.localizedCaseInsensitiveContains("cid:\(cid)")
                    || html.localizedCaseInsensitiveContains("cid:\(cid.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cid)")
            }
        }
        guard !wanted.isEmpty else { return }
        let api = self.api
        let loaded = await withTaskGroup(of: (String, Data?).self) { group in
            for a in wanted {
                group.addTask { (a.id, try? await api.attachmentData(messageID: a.messageID, attachmentID: a.attachmentID ?? "")) }
            }
            var acc: [String: Data] = [:]
            for await (id, data) in group { if let data { acc[id] = data } }
            return acc
        }
        guard !loaded.isEmpty else { return }
        // Fill in place: labels may have changed (marked read) while the images loaded.
        func fill(_ thread: inout MailThread) {
            for m in thread.messages.indices {
                for i in thread.messages[m].attachments.indices {
                    let id = thread.messages[m].attachments[i].id
                    if let data = loaded[id] { thread.messages[m].attachments[i].inlineData = data }
                }
            }
        }
        if var cached = cache[threadID] {
            fill(&cached)
            cache[threadID] = cached
        }
        if var open = openThread, open.id == threadID {
            fill(&open)
            openThread = open
        }
    }

    /// Opens a thread from a notification or the menu bar: switches to the inbox view first.
    public func openInInbox(threadID: String) async {
        if activeQuery != "in:inbox", let inbox = views.first(where: { $0.query == "in:inbox" }) {
            await selectView(inbox.id)
        }
        await select(threadID: threadID)
    }

    private func show(_ thread: MailThread) {
        openUnreadIDs = Set(thread.messages.filter(\.isUnread).map(\.id))
        openThread = thread
    }

    /// Moves the highlight without opening the thread or marking it read.
    public func highlight(threadID: String?) {
        openGeneration += 1
        isOpeningThread = false
        selectedThreadID = threadID
        openThread = nil
        isPeekOpen = false
    }

    public func closePeek() {
        guard let selected = selectedThreadID else { return }
        highlight(threadID: selected)
    }

    /// Opens or highlights depending on whether the peek is open.
    private func move(to threadID: String?) async {
        if isPeekOpen, threadID != nil {
            await select(threadID: threadID)
        } else {
            highlight(threadID: threadID)
        }
    }

    private func reloadOpenThread(_ id: String) async {
        let generation = openGeneration
        guard let thread = try? await api.thread(id: id), generation == openGeneration, selectedThreadID == id else { return }
        cache[id] = thread
        // New replies that arrived unread open too; earlier ones keep their state.
        openUnreadIDs.formUnion(thread.messages.filter(\.isUnread).map(\.id))
        openThread = thread
        await loadInlineImages(id)
    }

    public func selectNext() async {
        guard !threads.isEmpty else { return }
        guard let current = selectedIndex else {
            await move(to: threads[0].id)
            return
        }
        if current + 1 >= threads.count, canLoadMore {
            await loadMore()
        }
        if current + 1 < threads.count {
            await move(to: threads[current + 1].id)
        }
    }

    public func selectPrevious() async {
        guard !threads.isEmpty else { return }
        guard let current = selectedIndex else {
            await move(to: threads[0].id)
            return
        }
        if current > 0 { await move(to: threads[current - 1].id) }
    }

    private var selectedIndex: Int? {
        threads.firstIndex { $0.id == selectedThreadID }
    }

    public func cached(threadID: String) -> MailThread? { cache[threadID] }

    // MARK: - Multi-select

    /// ⌘-click: like Finder, the highlighted (open) thread is part of the selection being extended.
    public func extendChecked(_ id: String) {
        if checkedIDs.isEmpty, let selected = selectedThreadID, selected != id, threads.contains(where: { $0.id == selected }) {
            checkedIDs.insert(selected)
        }
        toggleChecked(id)
    }

    public func toggleChecked(_ id: String) {
        if checkedIDs.contains(id) { checkedIDs.remove(id) } else { checkedIDs.insert(id) }
        checkAnchor = id
        if isPeekOpen { closePeek() }
    }

    /// Checks every thread between the last toggled (or highlighted) thread and `id`.
    public func checkRange(to id: String) {
        guard let end = threads.firstIndex(where: { $0.id == id }) else { return }
        let anchorID = checkAnchor ?? selectedThreadID ?? id
        let start = threads.firstIndex { $0.id == anchorID } ?? end
        checkedIDs.formUnion(threads[min(start, end)...max(start, end)].map(\.id))
        checkAnchor = id
        if isPeekOpen { closePeek() }
    }

    public func checkAll() {
        checkedIDs = Set(threads.map(\.id))
        if isPeekOpen { closePeek() }
    }

    public func clearChecked() {
        checkedIDs = []
        checkAnchor = nil
    }

    /// Checked threads in list order.
    private var checkedInOrder: [(summary: ThreadSummary, index: Int)] {
        threads.enumerated().filter { checkedIDs.contains($0.element.id) }.map { ($0.element, $0.offset) }
    }

    /// Runs `operation` for each thread, at most 10 at a time; returns the ids that failed.
    private func runEach(_ ids: [String], _ operation: @escaping @Sendable (GmailAPI, String) async throws -> Void) async -> Set<String> {
        let api = self.api
        var failed: Set<String> = []
        await withTaskGroup(of: (String, Error?).self) { group in
            var next = 0
            func enqueue() {
                let id = ids[next]
                next += 1
                group.addTask {
                    do { try await operation(api, id); return (id, nil) } catch { return (id, error) }
                }
            }
            for _ in 0..<min(10, ids.count) { enqueue() }
            while let (id, error) = await group.next() {
                if let error {
                    failed.insert(id)
                    handle(error, toast: nil)
                }
                if next < ids.count { enqueue() }
            }
        }
        return failed
    }

    private func reportPartialFailure(_ failed: Int, of total: Int) {
        if failed > 0 { toast = "\(failed)/\(total) epäonnistui" }
    }

    private func bulkRemove(trashing: Bool) async {
        let items = checkedInOrder
        guard !items.isEmpty else { return }
        let removes = trashing || listIsInbox
        clearChecked()
        if !removes {
            let ids = items.map(\.summary.id)
            for id in ids { applyLabels(id, add: [], remove: [GmailLabel.inbox]) }
            let failed = await runEach(ids) { api, id in try await api.modify(threadID: id, add: [], remove: [GmailLabel.inbox]) }
            for id in failed { applyLabels(id, add: [GmailLabel.inbox], remove: []) }
            // Threads already out of the inbox stay out on undo.
            let done = items.filter { !failed.contains($0.summary.id) && $0.summary.labelIDs.contains(GmailLabel.inbox) }
            if !done.isEmpty { pushUndo(.bulk(done.map { .archive($0.summary, index: $0.index, removed: false) })) }
            reportPartialFailure(failed.count, of: items.count)
            return
        }
        for item in items.reversed() { removeRow(at: item.index) }
        let firstIndex = items[0].index
        highlight(threadID: firstIndex < threads.count ? threads[firstIndex].id : threads.last?.id)
        let epoch = listEpoch
        let failed = await runEach(items.map(\.summary.id)) { api, id in
            if trashing {
                try await api.trash(threadID: id)
            } else {
                try await api.modify(threadID: id, add: [], remove: [GmailLabel.inbox])
            }
        }
        reportPartialFailure(failed.count, of: items.count)
        // Another list is open now: its rows and undo are not this one's.
        guard epoch == listEpoch else { return }
        for item in items where failed.contains(item.summary.id) { insertRow(item.summary, at: item.index) }
        let done = items.filter { !failed.contains($0.summary.id) }
        for item in done { extendRemoval(item.summary.id) }
        if !done.isEmpty {
            pushUndo(.bulk(done.map { trashing ? .trash($0.summary, index: $0.index) : .archive($0.summary, index: $0.index, removed: true) }))
        }
    }

    private func bulkLabels(add: [String], remove: [String], undo: (String) -> UndoAction) async {
        let items = checkedInOrder.map(\.summary)
        guard !items.isEmpty else { return }
        let ids = items.map(\.id)
        // Undo reverts only the threads this changed; ones already that way stay as they were.
        let changed = Set(items.filter { !$0.labelIDs.isSuperset(of: add) || !$0.labelIDs.isDisjoint(with: remove) }.map(\.id))
        for id in ids { applyLabels(id, add: add, remove: remove) }
        let failed = await runEach(ids) { api, id in try await api.modify(threadID: id, add: add, remove: remove) }
        for id in failed where changed.contains(id) { applyLabels(id, add: remove, remove: add) }
        let done = ids.filter { !failed.contains($0) && changed.contains($0) }
        if !done.isEmpty { pushUndo(.bulk(done.map(undo))) }
        reportPartialFailure(failed.count, of: ids.count)
    }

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

    /// Marks the checked threads, or the highlighted one, as read.
    public func markRead() async {
        if !checkedIDs.isEmpty {
            await bulkLabels(add: [], remove: [GmailLabel.unread]) { .read(threadID: $0) }
            return
        }
        guard let id = selectedThreadID else { return }
        applyLabels(id, add: [], remove: [GmailLabel.unread])
        do {
            try await api.modify(threadID: id, add: [], remove: [GmailLabel.unread])
            pushUndo(.read(threadID: id))
        } catch {
            applyLabels(id, add: [GmailLabel.unread], remove: [])
            handle(error, toast: "Merkintä epäonnistui")
        }
    }
    public func archive() async {
        if !checkedIDs.isEmpty { await bulkRemove(trashing: false); return }
        guard let id = selectedThreadID, let index = selectedIndex else { return }
        let summary = threads[index]
        if listIsInbox {
            let op = Task { try await self.api.modify(threadID: id, add: [], remove: [GmailLabel.inbox]) }
            await removeAndAdvance(summary, at: index, undo: .archive(summary, index: index, removed: true), operation: op, failure: "Arkistointi epäonnistui")
        } else {
            applyLabels(id, add: [], remove: [GmailLabel.inbox])
            do {
                try await api.modify(threadID: id, add: [], remove: [GmailLabel.inbox])
                pushUndo(.archive(summary, index: index, removed: false))
            } catch {
                applyLabels(id, add: [GmailLabel.inbox], remove: [])
                handle(error, toast: "Arkistointi epäonnistui")
            }
        }
    }

    public func trash() async {
        if !checkedIDs.isEmpty { await bulkRemove(trashing: true); return }
        guard let id = selectedThreadID, let index = selectedIndex else { return }
        let summary = threads[index]
        let op = Task { try await self.api.trash(threadID: id) }
        await removeAndAdvance(summary, at: index, undo: .trash(summary, index: index), operation: op, failure: "Roskakoriin siirto epäonnistui")
    }

    /// Takes the row out and moves on while Gmail is called; puts it back if the call fails.
    private func removeAndAdvance(_ summary: ThreadSummary, at index: Int, undo action: UndoAction, operation: Task<Void, Error>, failure: String) async {
        removeRow(at: index)
        let epoch = listEpoch
        // On the stack before moving on: opening the next thread takes a while and ⌘Z may come first.
        let entry = pushUndo(action, operation: operation)
        await selectAfterRemoval(at: index)
        do {
            try await operation.value
            extendRemoval(summary.id)
        } catch {
            undoStack.removeAll { $0.id == entry }
            handle(error, toast: failure)
            guard epoch == listEpoch else { return }
            insertRow(summary, at: index)
            await move(to: summary.id)
        }
    }

    public func toggleStar() async {
        if !checkedIDs.isEmpty {
            let allStarred = checkedInOrder.allSatisfy { $0.summary.isStarred }
            let labels = [GmailLabel.starred]
            await bulkLabels(add: allStarred ? [] : labels, remove: allStarred ? labels : []) { .star(threadID: $0, added: !allStarred) }
            return
        }
        guard let id = selectedThreadID, let summary = selectedSummary else { return }
        let adding = !summary.isStarred
        let add = adding ? [GmailLabel.starred] : []
        let remove = adding ? [] : [GmailLabel.starred]
        applyLabels(id, add: add, remove: remove)
        do {
            try await api.modify(threadID: id, add: add, remove: remove)
            pushUndo(.star(threadID: id, added: adding))
        } catch {
            applyLabels(id, add: remove, remove: add)
            handle(error, toast: "Tähden muutos epäonnistui")
        }
    }

    public func markUnread() async {
        if !checkedIDs.isEmpty {
            await bulkLabels(add: [GmailLabel.unread], remove: []) { .unread(threadID: $0) }
            return
        }
        guard let id = selectedThreadID else { return }
        applyLabels(id, add: [GmailLabel.unread], remove: [])
        do {
            try await api.modify(threadID: id, add: [GmailLabel.unread], remove: [])
            pushUndo(.unread(threadID: id))
        } catch {
            applyLabels(id, add: [], remove: [GmailLabel.unread])
            handle(error, toast: "Merkintä epäonnistui")
        }
    }

    public func undo() async {
        guard let entry = undoStack.popLast() else { return }
        if let operation = entry.operation {
            // A failed removal puts the row back itself; there is nothing to undo.
            guard (try? await operation.value) != nil else { return }
        }
        do {
            try await performUndo(entry.action, moveSelection: true)
        } catch let partial as PartialUndo {
            pushUndo(.bulk(partial.remaining))
            handle(partial.error, toast: "Kumoaminen epäonnistui")
        } catch {
            pushUndo(entry.action)
            handle(error, toast: "Kumoaminen epäonnistui")
        }
    }

    @discardableResult
    private func pushUndo(_ action: UndoAction, operation: Task<Void, Error>? = nil) -> Int {
        nextUndoID += 1
        undoStack.append(UndoEntry(id: nextUndoID, action: action, operation: operation))
        return nextUndoID
    }

    private func performUndo(_ action: UndoAction, moveSelection: Bool) async throws {
        switch action {
        case .archive(let summary, let index, let removed):
            try await api.modify(threadID: summary.id, add: [GmailLabel.inbox], remove: [])
            if removed {
                insertRow(summary, at: index)
            } else {
                applyLabels(summary.id, add: [GmailLabel.inbox], remove: [])
            }
            if moveSelection { await move(to: summary.id) }
        case .trash(let summary, let index):
            try await api.untrash(threadID: summary.id)
            insertRow(summary, at: index)
            if moveSelection { await move(to: summary.id) }
        case .star(let id, let added):
            let labels = [GmailLabel.starred]
            try await api.modify(threadID: id, add: added ? [] : labels, remove: added ? labels : [])
            applyLabels(id, add: added ? [] : labels, remove: added ? labels : [])
        case .unread(let id):
            try await api.modify(threadID: id, add: [], remove: [GmailLabel.unread])
            applyLabels(id, add: [], remove: [GmailLabel.unread])
        case .read(let id):
            try await api.modify(threadID: id, add: [GmailLabel.unread], remove: [])
            applyLabels(id, add: [GmailLabel.unread], remove: [])
        case .bulk(let actions):
            // Ascending list positions, so reinserted rows land where they were.
            // One failure does not stop the rest; the failed ones can be undone again.
            var failed: [UndoAction] = []
            var lastError: Error?
            for inner in actions {
                do { try await performUndo(inner, moveSelection: false) } catch { failed.append(inner); lastError = error }
            }
            if let lastError { throw PartialUndo(remaining: failed, error: lastError) }
        }
    }

    // MARK: - Helpers

    /// Whether the open list is the inbox, so archiving takes threads out of it.
    private var listIsInbox: Bool {
        activeQuery.map(Self.includesInbox) ?? false
    }

    /// `in:inbox` as a term of its own; `-in:inbox` excludes the inbox.
    static func includesInbox(_ query: String) -> Bool {
        query.split(whereSeparator: \.isWhitespace).contains {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: "()")).lowercased() == "in:inbox"
        }
    }

    private func removeRow(at index: Int) {
        let summary = threads.remove(at: index)
        changesDuringRefresh?.append(.removed(summary.id))
        if let query = activeQuery { recentlyRemoved[summary.id] = (query, .now + removalGrace) }
        if summary.isUnread { unreadRowChanged(summary.id, unread: false) }
    }

    private func insertRow(_ summary: ThreadSummary, at index: Int) {
        changesDuringRefresh?.append(.restored(summary, index: index))
        recentlyRemoved[summary.id] = nil
        guard !threads.contains(where: { $0.id == summary.id }) else { return }
        threads.insert(summary, at: min(index, threads.count))
        if summary.isUnread { unreadRowChanged(summary.id, unread: true) }
    }

    /// Gmail search lags the change by a few seconds from when it went through, not from when it was asked.
    private func extendRemoval(_ id: String) {
        guard let removal = recentlyRemoved[id] else { return }   // undone meanwhile
        recentlyRemoved[id] = (removal.query, .now + removalGrace)
    }

    /// An unread thread left or came back to the visible view.
    private func unreadRowChanged(_ id: String, unread: Bool) {
        if searchQuery == nil, let view = activeViewID, let count = unreadCounts[view] {
            unreadCounts[view] = max(0, count + (unread ? 1 : -1))
        }
        onUnreadChanged?(id, unread)
        scheduleCountsRefresh()
    }

    private func selectAfterRemoval(at index: Int) async {
        let target: ThreadSummary? = switch afterArchive {
        case .next: index < threads.count ? threads[index] : threads.last
        case .previous: index > 0 ? threads[index - 1] : threads.first
        case .list: nil
        }
        if let target { await move(to: target.id) } else { await select(threadID: nil) }
    }

    private func applyLabels(_ id: String, add: [String], remove: [String]) {
        changesDuringRefresh?.append(.labels(id, add: add, remove: remove))
        let touchesUnread = add.contains(GmailLabel.unread) || remove.contains(GmailLabel.unread)
        if let i = threads.firstIndex(where: { $0.id == id }) {
            let wasUnread = threads[i].isUnread
            threads[i].labelIDs.formUnion(add)
            threads[i].labelIDs.subtract(remove)
            // The thread is in the visible view, so its count changes by one right away.
            if searchQuery == nil, let view = activeViewID, let count = unreadCounts[view], wasUnread != threads[i].isUnread {
                unreadCounts[view] = max(0, count + (threads[i].isUnread ? 1 : -1))
            }
        }
        let touchesInbox = add.contains(GmailLabel.inbox) || remove.contains(GmailLabel.inbox)
        if touchesUnread {
            onUnreadChanged?(id, add.contains(GmailLabel.unread))
            scheduleCountsRefresh()
        } else if touchesInbox, threads.first(where: { $0.id == id })?.isUnread == true {
            // Archived (or back in the inbox) while unread: the inbox badge changes.
            onUnreadChanged?(id, add.contains(GmailLabel.inbox))
            scheduleCountsRefresh()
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
        Logger(subsystem: "fi.mak8r.mail", category: "store").error("\(message ?? "silent", privacy: .public): \(String(describing: error), privacy: .public)")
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
