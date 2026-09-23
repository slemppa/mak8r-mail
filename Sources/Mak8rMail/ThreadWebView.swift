import MailCore
import SwiftUI
import WebKit

/// Shows a rendered thread. Page JavaScript is off; remote loads are blocked unless allowed.
struct ThreadWebView: NSViewRepresentable {
    let html: String
    let allowRemoteContent: Bool
    let onAttachment: (ThreadHTML.AttachmentAction) -> Void
    let onMailto: (String) -> Void
    var focusRequest = 0

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addUserScript(WKUserScript(source: Self.resizeScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onAttachment = onAttachment
        coordinator.onMailto = onMailto
        if coordinator.focusRequest != focusRequest {
            coordinator.focusRequest = focusRequest
            webView.window?.makeFirstResponder(webView)
        }
        guard coordinator.loadedHTML != html || coordinator.loadedRemote != allowRemoteContent else { return }
        coordinator.loadedHTML = html
        coordinator.loadedRemote = allowRemoteContent
        let html = self.html
        let allowRemote = allowRemoteContent
        Task { @MainActor in
            let controller = webView.configuration.userContentController
            controller.removeAllContentRuleLists()
            if !allowRemote, let rules = await RemoteContentBlocker.ruleList() {
                controller.add(rules)
            }
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var loadedHTML: String?
        var loadedRemote = false
        var focusRequest = 0
        var onAttachment: (ThreadHTML.AttachmentAction) -> Void = { _ in }
        var onMailto: (String) -> Void = { _ in }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if let attachment = ThreadHTML.attachmentAction(from: url) {
                onAttachment(attachment)
                return .cancel
            }
            switch url.scheme?.lowercased() {
            case "about", "data":
                return .allow
            case "mailto":
                onMailto(url.absoluteString.dropFirst("mailto:".count).split(separator: "?").first.map { String($0).removingPercentEncoding ?? String($0) } ?? "")
                return .cancel
            case "http", "https":
                // Only frame content loads pass; user-clicked links open in the default browser.
                if action.navigationType == .linkActivated || action.targetFrame?.isMainFrame == true {
                    NSWorkspace.shared.open(url)
                    return .cancel
                }
                return .allow
            default:
                return .cancel
            }
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                NSWorkspace.shared.open(url)
            }
            return nil
        }
    }

    static let resizeScript = """
    (function () {
      function fit(f) {
        try { var d = f.contentDocument; if (d && d.documentElement) { f.style.height = d.documentElement.scrollHeight + 'px'; } } catch (e) {}
      }
      function all() { document.querySelectorAll('iframe.html').forEach(fit); }
      document.querySelectorAll('iframe.html').forEach(function (f) {
        f.addEventListener('load', function () { fit(f); setTimeout(function () { fit(f); }, 300); setTimeout(function () { fit(f); }, 1500); });
      });
      document.addEventListener('toggle', function () { setTimeout(all, 0); }, true);
      window.addEventListener('resize', all);
      all();
    })();
    """
}

@MainActor
enum RemoteContentBlocker {
    private static var cached: WKContentRuleList?

    static func ruleList() async -> WKContentRuleList? {
        if let cached { return cached }
        let rules = #"[{"trigger":{"url-filter":"^(https?|ftp)://"},"action":{"type":"block"}}]"#
        let list = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "mak8r-block-remote", encodedContentRuleList: rules)
        cached = list
        return list
    }
}
