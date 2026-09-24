import AppKit
import MailCore
import Observation
import ServiceManagement

@MainActor @Observable
final class AppModel {
    enum Phase: Equatable {
        case missingConfig
        case signedOut
        case signingIn
        case ready
    }

    private(set) var phase: Phase
    var signInError: String?
    private(set) var store: MailStore?
    private(set) var monitor: InboxMonitor?
    @ObservationIgnored let notifier = Notifier()
    private(set) var api: GmailAPI?
    private(set) var composer: ComposeController?
    let drafts = DraftStore(directory: DraftStore.defaultDirectory)

    /// Threads for which the user chose "Näytä kuvat".
    var remoteContentAllowed: Set<String> = []
    /// Incremented to ask the sidebar search field to take focus.
    var searchFocusRequest = 0
    /// Drafts opened in compose windows, keyed by draft id.
    var openDrafts: [UUID: Draft] = [:]

    var detailFocusRequest = 0
    /// Set by the main window so shortcuts can open compose windows.
    @ObservationIgnored var openComposeWindow: ((UUID) -> Void)?
    @ObservationIgnored weak var mainWindow: NSWindow?

    @ObservationIgnored private var auth: GoogleAuth?
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var activationObserver: NSObjectProtocol?
    @ObservationIgnored private var lastRefresh = Date.distantPast

    init() {
        guard let config = OAuthConfig.fromBundle() else {
            phase = .missingConfig
            return
        }
        let auth = GoogleAuth(config: config, store: KeychainTokenStore(), transport: URLSessionTransport())
        self.auth = auth
        let api = LiveGmailClient(auth: auth)
        self.api = api
        self.composer = ComposeController(api: api, drafts: drafts)
        phase = .signedOut
        notifier.onOpenThread = { [weak self] id in
            guard let self else { return }
            self.openMainWindow?()
            if !id.isEmpty { Task { await self.openThread(id) } }
        }
        Task {
            if await auth.isSignedIn { await startSession() }
        }
    }

    var me: String? { store?.me }

    func signIn() {
        guard let auth else { return }
        signInError = nil
        phase = .signingIn
        signInTask = Task {
            do {
                try await auth.signIn { url in
                    await MainActor.run { _ = NSWorkspace.shared.open(url) }
                }
                await startSession()
            } catch is CancellationError {
                phase = .signedOut
            } catch AuthError.denied {
                signInError = "Kirjautuminen peruttiin."
                phase = .signedOut
            } catch {
                signInError = "Kirjautuminen epäonnistui. Yritä uudelleen."
                phase = .signedOut
            }
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
    }

    func signOut(message: String? = nil) async {
        refreshTask?.cancel()
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = nil
        await auth?.signOut()
        store = nil
        monitor = nil
        NSApp.dockTile.badgeLabel = nil
        signInError = message
        phase = .signedOut
    }

    private func startSession() async {
        guard let api else { return }
        let store = MailStore(api: api, viewsStore: ViewsConfigStore(fileURL: ViewsConfigStore.defaultURL))
        self.store = store
        let monitor = InboxMonitor(api: api)
        self.monitor = monitor
        phase = .ready
        await store.start()
        _ = await monitor.check(me: store.me) // baseline: no notifications for mail already there
        updateDockBadge()
        await notifier.requestPermission()
        enableLaunchAtLoginOnce()
        // Launch argument for screenshots: `open "Mak8r Mail.app" --args -openFirstThread YES`
        if UserDefaults.standard.bool(forKey: "openFirstThread"), let first = store.threads.first {
            await store.select(threadID: first.id)
        }
        lastRefresh = Date()
        startAutoRefresh()
    }

    private func startAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                await self?.refreshNow()
            }
        }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, Date().timeIntervalSince(self.lastRefresh) > 10 else { return }
                await self.refreshNow()
            }
        }
    }

    func refreshNow() async {
        guard let store else { return }
        lastRefresh = Date()
        await store.refresh()
        if let monitor {
            notifier.post(await monitor.check(me: store.me))
            updateDockBadge()
        }
        if store.needsSignIn {
            await signOut(message: "Kirjautuminen on vanhentunut. Kirjaudu uudelleen.")
        }
    }

    // MARK: - Background: badge, notifications, login item

    /// Set by the main window so notifications and the menu bar can bring it back after it was closed.
    @ObservationIgnored var openMainWindow: (() -> Void)?

    func openThread(_ id: String) async {
        await store?.openInInbox(threadID: id)
    }

    private func updateDockBadge() {
        let count = monitor?.unreadCount ?? 0
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                store?.toast = "Kirjautumiskohteen muutos epäonnistui"
            }
        }
    }

    /// Launch at login defaults to on, set once; afterwards the Settings toggle decides.
    private func enableLaunchAtLoginOnce() {
        let key = "launchAtLoginConfigured"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        launchAtLogin = true
    }

    // MARK: - Commands

    func perform(_ command: MailCommand) async {
        guard let store else { return }
        switch command {
        case .next: await store.selectNext()
        case .previous: await store.selectPrevious()
        case .open:
            if let id = store.selectedThreadID {
                if store.isPeekOpen { detailFocusRequest += 1 } else { await store.select(threadID: id) }
            } else {
                await store.selectNext()
            }
        case .back:
            if store.isPeekOpen { store.closePeek() }
        case .archive: await store.archive()
        case .star: await store.toggleStar()
        case .trash: await store.trash()
        case .markUnread: await store.markUnread()
        case .reply: openCompose(.reply)
        case .replyAll: openCompose(.replyAll)
        case .forward: openCompose(.forward)
        case .compose: openCompose(.new)
        case .search: searchFocusRequest += 1
        case .undo: await store.undo()
        }
    }

    func openCompose(_ kind: ComposeKind) {
        guard let draft = draft(for: kind) else { return }
        openComposeWindow?(compose(draft))
    }

    // MARK: - Compose

    func compose(_ draft: Draft) -> UUID {
        openDrafts[draft.id] = draft
        return draft.id
    }

    func makeSession(id: UUID) -> ComposeSession? {
        let draft: Draft
        let restored: Bool
        if let open = openDrafts[id] {
            draft = open
            restored = false
        } else if let saved = drafts.all().first(where: { $0.id == id }) {
            draft = saved
            restored = true
        } else {
            return nil
        }
        return ComposeSession(draft: draft, store: drafts, keepOnClose: restored) { [weak self] draft in
            try await self?.send(draft)
        }
    }

    func send(_ draft: Draft) async throws {
        guard let composer, let me = store?.me else { throw GmailError.offline }
        try await composer.send(draft, from: me)
        store?.toast = "Viesti lähetetty"
        if draft.threadID != nil {
            Task { await store?.refresh() }
        }
    }

    /// Drafts left over from an earlier session that no window is showing.
    var unsentDrafts: [Draft] {
        drafts.all().filter { openDrafts[$0.id] == nil }
    }

    func restoreDrafts() {
        // Not registered in openDrafts, so makeSession treats them as restored from disk.
        for draft in unsentDrafts { openComposeWindow?(draft.id) }
    }

    func discardUnsentDrafts() {
        for draft in unsentDrafts { drafts.delete(id: draft.id) }
    }

    func draft(for kind: ComposeKind) -> Draft? {
        guard let store else { return nil }
        switch kind {
        case .new:
            return ComposeFactory.new()
        case .reply, .replyAll, .forward:
            guard let thread = store.openThread, let message = thread.messages.last else { return nil }
            let me = store.me ?? ""
            switch kind {
            case .reply: return ComposeFactory.reply(to: message, in: thread, me: me, all: false)
            case .replyAll: return ComposeFactory.reply(to: message, in: thread, me: me, all: true)
            default: return ComposeFactory.forward(message, in: thread)
            }
        }
    }
}

enum ComposeKind {
    case new, reply, replyAll, forward
}
