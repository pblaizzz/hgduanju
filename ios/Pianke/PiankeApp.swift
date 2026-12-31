import SwiftUI
import WebKit

@main
struct PiankeApp: App {
    var body: some Scene {
        WindowGroup {
            TheaterView()
                .ignoresSafeArea(.container)
                .preferredColorScheme(.light)
        }
    }
}

private struct TheaterView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> TheaterController { TheaterController() }
    func updateUIViewController(_ controller: TheaterController, context: Context) {}
}

private final class TheaterController: UIViewController, WKNavigationDelegate {
    private let home = URL(string: "https://drama.pblai.cloud/")!
    private let spinner = UIActivityIndicatorView(style: .large)
    private let retry = UIButton(type: .system)
    private let webView: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isElementFullscreenEnabled = true
        return WKWebView(frame: .zero, configuration: configuration)
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.frame = view.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(webView)
        retry.titleLabel?.numberOfLines = 0
        retry.titleLabel?.textAlignment = .center
        retry.addTarget(self, action: #selector(loadPage), for: .touchUpInside)
        for control in [spinner, retry] as [UIView] {
            control.center = view.center
            control.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
            view.addSubview(control)
        }
        retry.bounds.size = CGSize(width: 290, height: 120)
        retry.tintColor = UIColor(red: 0.85, green: 0.21, blue: 0.13, alpha: 1)
        NotificationCenter.default.addObserver(self, selector: #selector(retryIfNeeded),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        loadPage()
    }

    @objc private func retryIfNeeded() {
        if !retry.isHidden { loadPage() }
    }

    @objc private func loadPage() {
        retry.isHidden = true
        spinner.startAnimating()
        webView.load(URLRequest(url: webView.url ?? home, timeoutInterval: 15))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-VerifyCatalog") {
            print("Pianke: page loaded", webView.url?.host ?? "-", webView.title ?? "-")
            webView.callAsyncJavaScript("""
                for (let i = 0; i < 60; i++) {
                    const cards = document.querySelectorAll('main article');
                    const loaded = [...cards].filter(c => c.querySelector('img')?.naturalWidth > 0);
                    if (loaded.length) return [cards.length, loaded.length];
                    await new Promise(resolve => setTimeout(resolve, 500));
                }
                return [document.querySelectorAll('main article').length, 0];
                """, arguments: [:], in: nil, in: .defaultClient) { result in
                print("Pianke: cards and loaded covers", result)
            }
        }
        #endif
        spinner.stopAnimating()
        retry.isHidden = true
    }

    private func failed(_ error: Error) {
        let failure = error as NSError
        if failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled { return }
        print("Pianke: navigation failed", failure.domain, failure.code, failure.localizedDescription)
        let reason: String
        switch failure.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed:
            reason = "请检查网络及片刻剧场的联网权限"
        case NSURLErrorTimedOut, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed:
            reason = "当前网络无法连接片刻剧场，请尝试切换网络"
        default:
            reason = failure.localizedDescription
        }
        retry.setTitle("\(reason)（\(failure.code)）\n点此重试", for: .normal)
        spinner.stopAnimating()
        retry.isHidden = false
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loadPage()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard action.targetFrame?.isMainFrame != false, let url = action.request.url,
              url.host != home.host || url.scheme != "https" else {
            decisionHandler(.allow)
            return
        }
        if action.navigationType == .linkActivated && url.scheme == "https" {
            UIApplication.shared.open(url)
        }
        decisionHandler(.cancel)
    }
}
