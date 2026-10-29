import Foundation

/// Everything for one Gmail account: sign-in, API client, mail state, inbox monitor, sending and contacts.
@MainActor
public final class AccountSession: Identifiable {
    public let email: String
    public let auth: GoogleAuth?
    public let api: GmailAPI
    public let store: MailStore
    public let monitor: InboxMonitor
    public let composer: ComposeController
    public let contacts: ContactBook

    public nonisolated var id: String { email }

    public init(email: String, auth: GoogleAuth?, api: GmailAPI, viewsStore: ViewsConfigStore, drafts: DraftStore,
                contacts: ContactBook? = nil) {
        self.email = email.lowercased()
        self.auth = auth
        self.api = api
        let summaries = SummaryCache()
        self.store = MailStore(api: api, viewsStore: viewsStore, summaries: summaries)
        self.monitor = InboxMonitor(api: api, summaries: summaries)
        self.composer = ComposeController(api: api, drafts: drafts)
        self.contacts = contacts ?? ContactBook(me: email, api: api as? ContactsAPI, fileURL: nil)
    }

    /// Production wiring: token in the account's own Keychain entry, views in its own file.
    public static func live(email: String, config: OAuthConfig, drafts: DraftStore) -> AccountSession {
        let auth = GoogleAuth(config: config, store: KeychainTokenStore.forAccount(email), transport: URLSessionTransport())
        let api = LiveGmailClient(auth: auth)
        return AccountSession(
            email: email,
            auth: auth,
            api: api,
            viewsStore: ViewsConfigStore(fileURL: ViewsConfigStore.url(for: email)),
            drafts: drafts,
            contacts: ContactBook(me: email, api: api, fileURL: ContactBook.url(for: email))
        )
    }
}
