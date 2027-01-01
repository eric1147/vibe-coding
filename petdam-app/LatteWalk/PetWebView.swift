import SwiftUI
import UIKit
import WebKit

struct PetWebView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView { context.coordinator.web }
    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKScriptMessageHandlerWithReply,
                             WKDownloadDelegate {
        static let host = "eric1147.github.io"
        /// 본판은 pet.html, 테스트판은 pet-test.html (빌드 설정 PETDAM_PAGE)
        static let page = URL(string: "https://eric1147.github.io/vibe-coding/")!
            .appendingPathComponent(Bundle.main.object(forInfoDictionaryKey: "PetdamPage") as? String ?? "pet.html")

        let web: WKWebView
        private let tracker = WalkTracker()
        private var sending = false
        private var round = 0
        private var pendingError: Int?
        private var saved: [ObjectIdentifier: URL] = [:]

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
            config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "petdamPush")
            tracker.onPoint = { [weak self] in self?.deliver() }
            tracker.onError = { [weak self] code in self?.report(code) }
            NotificationCenter.default.addObserver(self, selector: #selector(active),
                                                   name: UIApplication.didBecomeActiveNotification, object: nil)
            load()
        }

        private func load() {
            sending = false
            round += 1
            PushCenter.onOpen = nil   // 새로 여는 동안 누른 알림은 다 열린 뒤에 보여 준다
            guard let url = Bundle.main.url(forResource: "geolocation", withExtension: "js"),
                  let js = try? String(contentsOf: url, encoding: .utf8) else { fatalError("geolocation.js 없음") }
            let last = Int(tracker.queue.last?.ts ?? 0)
            let c = web.configuration.userContentController
            c.removeAllUserScripts()
            c.addUserScript(WKUserScript(source: js.replacingOccurrences(of: "/*LAST_QUEUED_TS*/0", with: "\(last)"),
                                         injectionTime: .atDocumentStart, forMainFrameOnly: true))
            let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
            c.addUserScript(WKUserScript(source: "window.__petdamApp = {build: \(build)}", injectionTime: .atDocumentStart, forMainFrameOnly: true))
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
            if let job = message.body as? [String: Any], let title = job["print"] as? String { book(title); return }
            switch message.body as? String {
            case "start": tracker.start(); deliver()
            case "stop": tracker.stop()
            default: break
            }
        }

        // MARK: 새 사진 알림

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping (Any?, String?) -> Void) {
            guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == Self.host,
                  let what = message.body as? String, ["ask", "status"].contains(what) else { return replyHandler(nil, "거절") }
            PushCenter.token(ask: what == "ask") { replyHandler($0, nil) }
        }

        /// 누른 알림의 화면(예: #/pet/…/album)으로 간다. 우리 페이지 안의 주소만 연다.
        private func open(_ url: URL) {
            guard url.scheme == "https", url.host == Self.host, url.path == Self.page.path, let place = url.fragment,
                  let data = try? JSONEncoder().encode("#" + place), let text = String(data: data, encoding: .utf8) else { return }
            web.evaluateJavaScript("location.hash = \(text); 0")
        }

        // MARK: 페이지 이동

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            PushCenter.onOpen = { [weak self] in self?.open($0) }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.shouldPerformDownload {
                // 페이지가 직접 만든 파일(추억 내려받기)만 받는다
                let mine = action.sourceFrame.isMainFrame && action.request.url?.scheme == "blob"
                decisionHandler(mine ? .download : .cancel)
                return
            }
            if let url = action.request.url, action.targetFrame?.isMainFrame ?? true,
               ["http", "https"].contains(url.scheme ?? ""), url.host != Self.host {
                decisionHandler(.cancel)
                UIApplication.shared.open(url)
                return
            }
            if let url = action.request.url, ["itms-beta", "tel"].contains(url.scheme ?? "") {   // TestFlight 열기, 병원에 전화
                decisionHandler(.cancel)
                UIApplication.shared.open(url)
                return
            }
            decisionHandler(.allow)
        }

        // MARK: 추억 내려받기·추억 책: 파일로 만들어 아이폰의 공유 화면(파일에 저장, 프린트 등)에 넘긴다

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                      completionHandler: @escaping (URL?) -> Void) {
            let url = Self.place(suggestedFilename)
            saved[ObjectIdentifier(download)] = url
            completionHandler(url)
        }

        func downloadDidFinish(_ download: WKDownload) {
            if let url = saved.removeValue(forKey: ObjectIdentifier(download)) { share(url) }
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            if let url = saved.removeValue(forKey: ObjectIdentifier(download)) { Self.discard(url) }
            show("파일을 만들지 못했습니다. 저장 공간을 확인하고 다시 시도해 주세요.")
        }

        /// 겹치지 않는 임시 폴더 안의 자리
        private static func place(_ name: String) -> URL {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("share-" + UUID().uuidString)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let safe = name.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "_")
            return dir.appendingPathComponent(safe.isEmpty ? "펫담" : safe)
        }

        private static func discard(_ url: URL) { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        private func share(_ url: URL) {
            guard var top = web.window?.rootViewController else { return Self.discard(url) }
            while let next = top.presentedViewController { top = next }
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = web
            sheet.popoverPresentationController?.sourceRect = CGRect(x: web.bounds.midX, y: web.bounds.maxY - 1, width: 1, height: 1)
            sheet.completionWithItemsHandler = { kind, done, _, _ in if done || kind == nil { Self.discard(url) } }
            top.present(sheet, animated: true)
        }

        /// 인쇄용 화면을 A5 PDF로 만든다
        private func book(_ title: String) {
            let paper = A5Paper(), page = paper.paperRect
            paper.addPrintFormatter(web.viewPrintFormatter(), startingAtPageAt: 0)
            let count = paper.numberOfPages
            guard count > 0 else { return show("추억 책을 만들지 못했습니다. 다시 시도해 주세요.") }
            let data = UIGraphicsPDFRenderer(bounds: page).pdfData { pdf in
                paper.prepare(forDrawingPages: NSRange(location: 0, length: count))
                for i in 0..<count { pdf.beginPage(); paper.drawPage(at: i, in: page) }
            }
            let url = Self.place(title + ".pdf")
            do { try data.write(to: url); share(url) } catch {
                Self.discard(url)
                show("파일을 저장하지 못했습니다. 저장 공간을 확인해 주세요.")
            }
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

/// 추억 책의 종이. 페이지의 인쇄 설정(A5, 여백 12mm)과 같다.
private final class A5Paper: UIPrintPageRenderer {
    override var paperRect: CGRect { CGRect(x: 0, y: 0, width: 419.5, height: 595.3) }
    override var printableRect: CGRect { paperRect }   // 여백은 페이지의 @page가 넣는다
}
