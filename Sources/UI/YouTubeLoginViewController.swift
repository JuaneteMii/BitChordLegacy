import UIKit
import WebKit

/// Google / YouTube Music sign-in flow using BitChord's Desktop Safari User-Agent
/// (so Google accepts WKWebView instead of showing "This browser or app may not be secure"),
/// plus a manual "Paste Cookie" option for older iOS 12–14 WebKit versions.
final class YouTubeLoginViewController: UIViewController, WKNavigationDelegate {
    var onSignedIn: (() -> Void)?

    private var webView: WKWebView!
    private let bannerLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .white)
    private var useProfileButton: UIBarButtonItem!
    private var hasCaptured = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Sign In"
        view.backgroundColor = Theme.background

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Close",
            style: .plain,
            target: self,
            action: #selector(handleClose)
        )

        let pasteBtn = UIBarButtonItem(
            title: "Paste Cookie",
            style: .plain,
            target: self,
            action: #selector(handlePasteCookie)
        )
        useProfileButton = UIBarButtonItem(
            title: "Save Session",
            style: .done,
            target: self,
            action: #selector(handleManualCapture)
        )
        useProfileButton.isEnabled = false
        navigationItem.rightBarButtonItems = [useProfileButton, pasteBtn]

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.backgroundColor = Theme.background
        // Exact desktop Safari UA from BitChord's SignInUserAgent.swift (no "Mobile/" token!)
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"

        bannerLabel.translatesAutoresizingMaskIntoConstraints = false
        bannerLabel.backgroundColor = Theme.surface
        bannerLabel.textColor = Theme.textSecondary
        bannerLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        bannerLabel.textAlignment = .center
        bannerLabel.numberOfLines = 2
        bannerLabel.text = "Sign in with Google. Once YouTube Music loads, tap \"Save Session\" (or use \"Paste Cookie\")."

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true

        view.addSubview(bannerLabel)
        view.addSubview(webView)
        view.addSubview(spinner)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            bannerLabel.topAnchor.constraint(equalTo: safe.topAnchor),
            bannerLabel.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            bannerLabel.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            bannerLabel.heightAnchor.constraint(equalToConstant: 44),

            webView.topAnchor.constraint(equalTo: bannerLabel.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            spinner.centerXAnchor.constraint(equalTo: webView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: webView.centerYAnchor)
        ])

        if let url = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F") {
            webView.load(URLRequest(url: url))
        }
    }

    @objc private func handleClose() {
        dismiss(animated: true)
    }

    @objc private func handleManualCapture() {
        captureSession(autoDismiss: true)
    }

    @objc private func handlePasteCookie() {
        let alert = UIAlertController(
            title: "Import YouTube Music Cookie",
            message: "Paste your Cookie header from music.youtube.com (must include SAPISID=...). Useful if older iOS WebKit cannot load Google's login page.",
            preferredStyle: .alert
        )
        alert.addTextField {
            $0.placeholder = "SAPISID=...; SID=...; HSID=..."
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self] _ in
            guard let raw = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { return }
            let sapisid = AuthStore.extractCookieValue(named: "SAPISID", from: raw)
                ?? AuthStore.extractCookieValue(named: "__Secure-3PAPISID", from: raw)
            guard let sapisid = sapisid, !sapisid.isEmpty else {
                let err = UIAlertController(title: "Invalid Cookie", message: "The cookie must contain SAPISID= or __Secure-3PAPISID=.", preferredStyle: .alert)
                err.addAction(UIAlertAction(title: "OK", style: .default))
                self?.present(err, animated: true)
                return
            }
            let session = YouTubeSession(
                cookie: raw,
                sapisid: sapisid,
                dataSyncId: nil,
                pageId: nil,
                authUser: "0",
                visitorData: nil,
                clientVersion: nil,
                accountName: "YouTube Music Account",
                accountHandle: nil
            )
            AuthStore.shared.saveSession(session)
            self?.onSignedIn?()
            self?.dismiss(animated: true)
        })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        spinner.startAnimating()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        spinner.stopAnimating()
        guard let host = webView.url?.host?.lowercased() else { return }
        if host.contains("music.youtube.com") {
            useProfileButton.isEnabled = true
            bannerLabel.text = "YouTube Music detected. Tap \"Save Session\" above to finish."
            bannerLabel.textColor = .white
            if !hasCaptured {
                captureSession(autoDismiss: false)
            }
        }
    }

    private func captureSession(autoDismiss: Bool) {
        let js = """
        (function() {
            var cfg = window.ytcfg;
            var get = function(k) { return (cfg && cfg.get) ? cfg.get(k) : null; };
            return {
                loggedIn: String(Boolean(get('LOGGED_IN'))),
                pageId: get('DELEGATED_SESSION_ID') || '',
                dataSyncId: get('DATASYNC_ID') || '',
                authUser: String(get('SESSION_INDEX') || '0'),
                visitorData: get('VISITOR_DATA') || '',
                clientVersion: get('INNERTUBE_CLIENT_VERSION') || ''
            };
        })();
        """

        webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self = self else { return }
            let dict = (result as? [String: Any]) ?? [:]
            let loggedIn = (dict["loggedIn"] as? String) == "true"

            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                let ytCookies = cookies.filter {
                    let d = $0.domain.lowercased()
                    return d.contains("youtube.com") || d.contains("google.com")
                }
                let cookieHeader = ytCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                let sapisid = ytCookies.first(where: { $0.name == "SAPISID" })?.value
                    ?? ytCookies.first(where: { $0.name == "__Secure-3PAPISID" })?.value

                guard let sapisid = sapisid, !sapisid.isEmpty, (loggedIn || autoDismiss) else {
                    if autoDismiss {
                        DispatchQueue.main.async {
                            let alert = UIAlertController(
                                title: "Not Signed In Yet",
                                message: "Complete Google sign-in until YouTube Music loads, or use \"Paste Cookie\".",
                                preferredStyle: .alert
                            )
                            alert.addAction(UIAlertAction(title: "OK", style: .default))
                            self.present(alert, animated: true)
                        }
                    }
                    return
                }

                self.hasCaptured = true
                let session = YouTubeSession(
                    cookie: cookieHeader,
                    sapisid: sapisid,
                    dataSyncId: AuthStore.normalizeDataSyncId(dict["dataSyncId"] as? String),
                    pageId: (dict["pageId"] as? String)?.isEmpty == false ? (dict["pageId"] as? String) : nil,
                    authUser: (dict["authUser"] as? String)?.isEmpty == false ? (dict["authUser"] as? String) : "0",
                    visitorData: (dict["visitorData"] as? String)?.isEmpty == false ? (dict["visitorData"] as? String) : nil,
                    clientVersion: (dict["clientVersion"] as? String)?.isEmpty == false ? (dict["clientVersion"] as? String) : nil,
                    accountName: "YouTube Music Account",
                    accountHandle: nil
                )
                AuthStore.shared.saveSession(session)

                DispatchQueue.main.async {
                    self.onSignedIn?()
                    if autoDismiss {
                        self.dismiss(animated: true)
                    } else {
                        self.bannerLabel.text = "✓ Session saved! You can close this window."
                        self.bannerLabel.textColor = Theme.losslessBadge
                    }
                }
            }
        }
    }
}
