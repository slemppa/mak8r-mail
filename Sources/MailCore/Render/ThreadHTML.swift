import Foundation

/// Renders a thread as one HTML document. Mail HTML lives in sandboxed srcdoc iframes without
/// `allow-scripts`, and a Content-Security-Policy (inherited by those iframes) forbids scripts and,
/// unless allowed, remote images, fonts and media. WebKit only loads srcdoc iframes when page
/// JavaScript is enabled, so these two layers — not the WKWebView setting — keep mail scripts off.
public enum ThreadHTML {
    public static let attachmentScheme = "mak8r-attachment"

    /// WKContentRuleList blocking remote loads; a second layer under the CSP.
    /// WebKit's url-filter regex does not support disjunctions, so each scheme is its own rule.
    public static let remoteContentRules = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},{"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}}]"#

    static func contentSecurityPolicy(allowRemoteContent: Bool) -> String {
        var directives = ["script-src 'none'", "object-src 'none'", "base-uri 'none'", "form-action 'none'"]
        if !allowRemoteContent {
            directives += ["img-src data: cid:", "style-src 'unsafe-inline'", "font-src 'none'", "media-src 'none'"]
        }
        return directives.joined(separator: "; ")
    }

    public struct AttachmentAction: Equatable, Sendable {
        public enum Kind: String, Sendable { case preview, save }
        public var kind: Kind
        public var messageID: String
        public var partID: String
    }

    public static func attachmentAction(from url: URL) -> AttachmentAction? {
        guard url.scheme == attachmentScheme, let host = url.host(), let kind = AttachmentAction.Kind(rawValue: host) else { return nil }
        let parts = url.path().split(separator: "/", maxSplits: 1).map { String($0).removingPercentEncoding ?? String($0) }
        guard parts.count == 2 else { return nil }
        return AttachmentAction(kind: kind, messageID: parts[0], partID: parts[1])
    }

    /// - Parameter openMessageIDs: messages shown expanded besides the latest; nil opens the unread
    ///   ones. Pass the ids that were unread when the thread was opened so marking it read does not
    ///   change the document (and reload the reading pane).
    public static func document(
        for thread: MailThread, me: String?, timeZone: TimeZone = .current,
        allowRemoteContent: Bool = false, openMessageIDs: Set<String>? = nil
    ) -> String {
        let lastIndex = thread.messages.indices.last
        let body = thread.messages.enumerated().map { index, message in
            let open = index == lastIndex || (openMessageIDs.map { $0.contains(message.id) } ?? message.isUnread)
            return render(message, open: open, me: me, timeZone: timeZone)
        }.joined(separator: "\n")
        return """
        <!doctype html>
        <html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy(allowRemoteContent: allowRemoteContent))"><meta name="color-scheme" content="light dark"><style>\(css)</style></head>
        <body>\(body)</body></html>
        """
    }

    private static func render(_ m: Message, open: Bool, me: String?, timeZone: TimeZone) -> String {
        let isMe = me.map { m.from?.matches($0) ?? false } ?? false
        let name = isMe ? "Minä" : (m.from?.displayName ?? "Tuntematon")
        let address = isMe ? "" : (m.from.map { "&lt;\(HTMLText.escape($0.email))&gt;" } ?? "")
        var meta: [String] = []
        if !m.to.isEmpty { meta.append("Vastaanottaja: \(HTMLText.escape(m.to.map(\.displayName).joined(separator: ", ")))") }
        if !m.cc.isEmpty { meta.append("Kopio: \(HTMLText.escape(m.cc.map(\.displayName).joined(separator: ", ")))") }

        let content: String
        var embedded: Set<String> = []
        if let body = m.htmlBody {
            let resolved = embedInlineImages(body, attachments: m.attachments)
            embedded = resolved.embedded
            let html = fixProtocolRelativeURLs(resolved.html)
            content = "<iframe sandbox=\"allow-same-origin allow-popups allow-top-navigation-by-user-activation\" class=\"html\" scrolling=\"no\" srcdoc=\"\(HTMLText.escape(html))\"></iframe>"
        } else {
            content = "<div class=\"text\">\(linkify(HTMLText.escape(m.textBody ?? m.snippet)))</div>"
        }

        let listed = m.attachments.filter { !embedded.contains($0.id) }
        let attachments = listed.isEmpty ? "" : "<ul class=\"attachments\">" + listed.map { a in
            let path = "\(pathComponent(a.messageID))/\(pathComponent(a.partID))"
            return "<li><svg class=\"clip\" viewBox=\"0 0 16 16\" aria-hidden=\"true\"><path d=\"M10.5 4.5 5.8 9.2a1.4 1.4 0 0 0 2 2l5-5a2.8 2.8 0 0 0-4-4l-5 5a4.2 4.2 0 0 0 6 6l4.2-4.2\"/></svg><span class=\"name\">\(HTMLText.escape(a.filename))</span> <span class=\"size\">\(formatSize(a.size))</span> "
                + "<a href=\"\(attachmentScheme)://preview/\(path)\">Esikatsele</a> · <a href=\"\(attachmentScheme)://save/\(path)\">Tallenna</a></li>"
        }.joined() + "</ul>"

        return """
        <details\(open ? " open" : "") class="msg"><summary><span class="avatar">\(HTMLText.escape(String(name.prefix(1)).uppercased()))</span><span class="from">\(HTMLText.escape(name))</span> <span class="addr">\(address)</span><span class="date">\(ComposeFactory.finnishDate(m.date, timeZone: timeZone))</span><div class="snippet">\(HTMLText.escape(m.snippet))</div></summary>
        <div class="meta">\(meta.joined(separator: " · "))</div>\(content)\(attachments)</details>
        """
    }

    /// Replaces `cid:` references with data URLs of the loaded inline parts; returns the ids of the
    /// attachments now shown in the body, which the attachment list leaves out.
    static func embedInlineImages(_ html: String, attachments: [Attachment]) -> (html: String, embedded: Set<String>) {
        let byContentID = Dictionary(
            attachments.compactMap { a in a.contentID.map { ($0.lowercased(), a) } },
            uniquingKeysWith: { first, _ in first }
        )
        guard !byContentID.isEmpty else { return (html, []) }
        var embedded: Set<String> = []
        let result = html.replacing(/(?i)cid:([^"'\s)>]+)/) { match -> String in
            let raw = String(match.1)
            let key = (raw.removingPercentEncoding ?? raw).lowercased()
            guard let a = byContentID[key], let data = a.inlineData else { return String(match.0) }
            embedded.insert(a.id)
            let mime = a.mimeType.hasPrefix("image/") ? a.mimeType : "application/octet-stream"
            return "data:\(mime);base64,\(data.base64EncodedString())"
        }
        return (result, embedded)
    }

    /// `//host/path` resolves against the document, which has no http(s) origin here, so it never loads.
    static func fixProtocolRelativeURLs(_ html: String) -> String {
        html
            .replacing(/(?i)(\b(?:src|background|poster)\s*=\s*["']?)\/\//) { "\($0.1)https://" }
            .replacing(/(?i)(url\(\s*["']?)\/\//) { "\($0.1)https://" }
    }

    private static func pathComponent(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? s
    }

    static func linkify(_ escaped: String) -> String {
        escaped.replacing(/https?:\/\/(?:[^\s<>"&]|&amp;)+/) { match -> String in
            var url = String(match.0)
            var trailing = ""
            while let last = url.last, ".,!?;:)".contains(last) {
                trailing = String(last) + trailing
                url.removeLast()
            }
            return "<a href=\"\(url)\">\(url)</a>\(trailing)"
        }
    }

    static func formatSize(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) t" }
        if bytes < 1024 * 1024 { return "\(bytes / 1024) kt" }
        return String(format: "%.1f Mt", Double(bytes) / 1_048_576).replacingOccurrences(of: ".", with: ",")
    }

    static let css = """
    :root { color-scheme: light dark; --fg: #0A0A0A; --muted: #5F6368; --line: #E4E4E2; --bg: #FFFFFF; --link: #995146; --chip: #F5F5F4; }
    @media (prefers-color-scheme: dark) { :root { --fg: #F2F2F0; --muted: #9A9A96; --line: #242426; --bg: #0F0F10; --link: #C46A5A; --chip: #1B1B1D; } }
    html, body { margin: 0; background: var(--bg); color: var(--fg); font: 14px/1.55 -apple-system, BlinkMacSystemFont, sans-serif; -webkit-font-smoothing: antialiased; }
    body { padding: 4px 24px 40px; }
    a { color: var(--link); text-decoration: none; }
    a:hover { text-decoration: underline; }
    a:focus-visible { outline: 2px solid var(--link); outline-offset: 3px; border-radius: 2px; }
    details.msg { border-bottom: 1px solid var(--line); padding: 16px 0; }
    details.msg:last-child { border-bottom: none; }
    summary { list-style: none; cursor: default; border-radius: 6px; }
    summary:focus-visible { outline: 2px solid var(--link); outline-offset: 3px; }
    summary::-webkit-details-marker { display: none; }
    .avatar { display: inline-flex; align-items: center; justify-content: center; width: 24px; height: 24px; border-radius: 6px; background: var(--chip); color: var(--muted); font-size: 11px; font-weight: 600; margin-right: 12px; vertical-align: middle; }
    .from { font-weight: 500; }
    .addr { color: var(--muted); font-size: 12px; }
    .date { float: right; color: var(--muted); font-size: 12px; }
    .snippet { color: var(--muted); font-size: 13px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; margin: 4px 0 0 36px; }
    details[open] .snippet { display: none; }
    .meta { color: var(--muted); font-size: 12px; margin: 0 0 16px 36px; }
    .text { white-space: pre-wrap; word-wrap: break-word; }
    iframe.html { width: 100%; border: 0; min-height: 60px; background: #fff; border-radius: 6px; display: block; }
    ul.attachments { list-style: none; padding: 0; margin: 16px 0 0 36px; font-size: 13px; }
    ul.attachments li { display: flex; align-items: center; gap: 8px; padding: 8px 12px; border-top: 1px solid var(--line); }
    ul.attachments li:first-child { border-top: none; padding-top: 0; }
    .clip { width: 14px; height: 14px; flex: none; fill: none; stroke: var(--muted); stroke-width: 1.3; stroke-linecap: round; }
    .name { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .size { color: var(--muted); font-variant-numeric: tabular-nums; }
    """
}
