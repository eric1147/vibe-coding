import SwiftUI
import UIKit
import WebKit

struct PetWebView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView { context.coordinator.web }
    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        static let host = "eric1147.github.io"
        static let page = URL(string: "https://eric1147.github.io/vibe-coding/pet.html")!

        let web: WKWebView
        private let tracker = WalkTracker()
        private var sending = false
        private var round = 0
        private var pendingError: Int?

        override init() {
            let config = WKWebViewConfiguration()
            config.allowsInlineMediaPlayback = true
            config.mediaTypesRequiringUserActionForPlayback = []   // 영상을 누르면 바로 소리와 함께 재생한다
            web = WKWebView(frame: .zero, configuration: config)
            super.init()
            web.isOpaque = false
            web.backgroundColor = .clear
            web.navigationDelegate = self
            web.uiDelegate = self
            config.userContentController.add(self, name: "latteWalk")
            tracker.onPoint = { [weak self] in self?.deliver() }
            tracker.onError = { [weak self] code in self?.report(code) }
            NotificationCenter.default.addObserver(self, selector: #selector(active),
                                                   name: UIApplication.didBecomeActiveNotification, object: nil)
            load()
        }

        private func load() {
            sending = false
            round += 1
            guard let url = Bundle.main.url(forResource: "geolocation", withExtension: "js"),
                  let js = try? String(contentsOf: url, encoding: .utf8) else { fatalError("geolocation.js 없음") }
            let last = Int(tracker.queue.last?.ts ?? 0)
            let c = web.configuration.userContentController
            c.removeAllUserScripts()
            c.addUserScript(WKUserScript(source: js.replacingOccurrences(of: "/*LAST_QUEUED_TS*/0", with: "\(last)"),
                                         injectionTime: .atDocumentStart, forMainFrameOnly: true))
            web.load(URLRequest(url: Self.page))
        }

        // MARK: 위치 전달

        @objc private func active() {
            sending = false   // 화면이 꺼질 때 답을 받지 못한 전달이 있으면 다시 보낸다(중복은 페이지 쪽에서 거른다)
            round += 1
            if let code = pendingError { pendingError = nil; report(code) }
            deliver()
        }

        /// 화면이 켜져 있을 때만 순서대로 보내고, 페이지가 처리한 번호까지만 지운다.
        private func deliver() {
            guard !sending, UIApplication.shared.applicationState == .active else { return }
            let batch = Array(tracker.queue.prefix(200))
            guard !batch.isEmpty, let data = try? JSONEncoder().encode(batch),
                  let json = String(data: data, encoding: .utf8) else { return }
            sending = true
            let mine = round
            web.evaluateJavaScript("window.__latteWalk ? window.__latteWalk.deliver(\(json)) : 0") { [weak self] value, _ in
                guard let self, mine == self.round else { return }
                self.sending = false
                let done = (value as? NSNumber)?.intValue ?? 0
                guard done > 0 else { return }
                self.tracker.remove(through: done)
                self.deliver()
            }
        }

        private func report(_ code: Int) {
            guard UIApplication.shared.applicationState == .active else { pendingError = code; return }
            web.evaluateJavaScript("window.__latteWalk && window.__latteWalk.fail(\(code)); 0")
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == Self.host else { return }
            switch message.body as? String {
            case "start": tracker.start(); deliver()
            case "stop": tracker.stop()
            default: break
            }
        }

        // MARK: 페이지 이동

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.shouldPerformDownload {
                decisionHandler(.cancel)
                show("시험 앱에서는 파일 저장을 지원하지 않습니다. Safari에서 이용해 주세요.")
                return
            }
            if let url = action.request.url, action.targetFrame?.isMainFrame ?? true,
               ["http", "https"].contains(url.scheme ?? ""), url.host != Self.host {
                decisionHandler(.cancel)
                UIApplication.shared.open(url)
                return
            }
            decisionHandler(.allow)
        }

        /// 새 창으로 여는 링크. 다른 사이트는 위에서 이미 Safari로 보냈다.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if action.targetFrame == nil, action.request.url?.host == Self.host { webView.load(action.request) }
            return nil
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let e = error as NSError
            if e.domain == NSURLErrorDomain, e.code == NSURLErrorCancelled { return }
            if e.domain == "WebKitErrorDomain", e.code == 102 { return }   // 위에서 막은 이동
            let a = UIAlertController(title: nil, message: "페이지를 열지 못했습니다. 인터넷 연결을 확인해 주세요.", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "다시 열기", style: .default) { [weak self] _ in self?.load() })
            if !present(a) { DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.load() } }
        }

        /// 우리 페이지의 카메라는 웹에서 또 묻지 않는다. 아이폰의 카메라 허용은 처음에 한 번 그대로 묻는다.
        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                     decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            decisionHandler(frame.isMainFrame && origin.host == Self.host && type == .camera ? .grant : .prompt)
        }

        // MARK: 페이지의 alert·confirm (앱이 직접 띄워야 보인다)

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "확인", style: .default) { _ in completionHandler() })
            if !present(a) { completionHandler() }
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "취소", style: .cancel) { _ in completionHandler(false) })
            a.addAction(UIAlertAction(title: "확인", style: .default) { _ in completionHandler(true) })
            if !present(a) { completionHandler(false) }
        }

        private func show(_ text: String) {
            let a = UIAlertController(title: nil, message: text, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "확인", style: .default))
            _ = present(a)
        }

        private func present(_ alert: UIAlertController) -> Bool {
            guard var top = web.window?.rootViewController else { return false }
            while let next = top.presentedViewController { top = next }
            if top is UIAlertController { return false }
            top.present(alert, animated: true)
            return true
        }
    }
}
