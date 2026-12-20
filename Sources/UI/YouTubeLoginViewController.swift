import UIKit
import WebKit

/// Google / YouTube Music sign-in flow.
/// Uses an OS-matched Desktop Safari User-Agent (e.g. Version/14.1.2 on iOS 14) so Google:
/// 1) accepts WKWebView (no "Mobile/" token), AND
/// 2) serves ES2020-compatible JS that iOS 12-14 WebKit can execute without the "Next" button freezing!
final class YouTubeLoginViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    var onSignedIn: (() -> Void)?

    private var webView: WKWebView!
    private let bannerLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .white)
    private var useProfileButton: UIBarButtonItem!
    private var hasCaptured = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.t("Sign In", "Iniciar sesión")
        view.backgroundColor = Theme.background

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: L10n.t("Close", "Cerrar"),
            style: .plain,
            target: self,
            action: #selector(handleClose)
        )

        let pasteBtn = UIBarButtonItem(
            title: L10n.t("Cookie", "Cookie"),
            style: .plain,
            target: self,
            action: #selector(handlePasteCookie)
        )
        useProfileButton = UIBarButtonItem(
            title: L10n.t("Save", "Guardar"),
            style: .done,
            target: self,
            action: #selector(handleManualCapture)
        )
        useProfileButton.isEnabled = false
        navigationItem.rightBarButtonItems = [useProfileButton, pasteBtn]

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.preferences.javaScriptEnabled = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.backgroundColor = Theme.background
        webView.customUserAgent = osMatchedDesktopSafariUA()

        bannerLabel.translatesAutoresizingMaskIntoConstraints = false
        bannerLabel.backgroundColor = Theme.surface
        bannerLabel.textColor = Theme.textSecondary
        bannerLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        bannerLabel.textAlignment = .center
        bannerLabel.numberOfLines = 2
        bannerLabel.text = L10n.t(
            "Sign in with Google. Once YouTube Music loads, tap \"Save\" (or use \"Cookie\").",
            "Inicia sesión con Google. Cuando cargue YouTube Music, toca «Guardar» (o usa «Cookie»)."
        )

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

    /// On iOS 12-14, uses Google's supported legacy Trident/11 UA so accounts.google.com serves
    /// `flowName=WebLiteSignIn` (lightweight HTML/ES5 login that never turns blank white on iOS 12 WebKit).
    /// On iOS 15+, uses Desktop Safari UA for modern GlifWebSignIn.
    private func osMatchedDesktopSafariUA() -> String {
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        if major <= 14 {
            return "Mozilla/5.0 (Windows NT 6.1; WOW64; Trident/7.0; rv:11.0) like Gecko"
        }
        let safariVer: String
        switch major {
        case 15: safariVer = "15.6"
        case 16: safariVer = "16.6"
        default: safariVer = "17.6"
        }
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(safariVer) Safari/605.1.15"
    }

    @objc private func handleClose() {
        dismiss(animated: true)
    }

    @objc private func handleManualCapture() {
        captureSession(autoDismiss: true)
    }

    @objc private func handlePasteCookie() {
        let alert = UIAlertController(
            title: L10n.t("Import YouTube Music Cookie", "Importar Cookie de YouTube Music"),
            message: L10n.t(
                "Paste your Cookie header from music.youtube.com (must include SAPISID=...).",
                "Pega tu cabecera Cookie de music.youtube.com (debe incluir SAPISID=...)."
            ),
            preferredStyle: .alert
        )
        alert.addTextField {
            $0.placeholder = "SAPISID=...; SID=...; HSID=..."
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: L10n.t("Cancel", "Cancelar"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.t("Save", "Guardar"), style: .default) { [weak self] _ in
            guard let raw = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { return }
            let sapisid = AuthStore.extractCookieValue(named: "SAPISID", from: raw)
                ?? AuthStore.extractCookieValue(named: "__Secure-3PAPISID", from: raw)
            guard let sapisid = sapisid, !sapisid.isEmpty else {
                let err = UIAlertController(
                    title: L10n.t("Invalid Cookie", "Cookie inválida"),
                    message: L10n.t("The cookie must contain SAPISID= or __Secure-3PAPISID=.", "La cookie debe contener SAPISID= o __Secure-3PAPISID=."),
                    preferredStyle: .alert
                )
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
                accountName: "YouTube Music",
                accountHandle: nil
            )
            AuthStore.shared.saveSession(session)
            self?.onSignedIn?()
            self?.dismiss(animated: true)
        })
        present(alert, animated: true)
    }

    // Handle Google popup windows in the same WKWebView
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        spinner.startAnimating()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        spinner.stopAnimating()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        spinner.stopAnimating()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        spinner.stopAnimating()
        guard let host = webView.url?.host?.lowercased() else { return }
        if host.contains("youtube.com") {
            useProfileButton.isEnabled = true
            bannerLabel.text = L10n.t(
                "YouTube detected. Tap \"Save\" above to finish.",
                "YouTube detectado. Toca «Guardar» arriba para terminar."
            )
            bannerLabel.textColor = Theme.textPrimary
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
                // Only keep youtube.com cookies and deduplicate by name so Google never rejects duplicate SID/SAPISID headers
                var byName: [String: String] = [:]
                for c in cookies where c.domain.lowercased().contains("youtube.com") {
                    byName[c.name] = c.value
                }
                let cookieHeader = byName.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
                let sapisid = byName["SAPISID"] ?? byName["__Secure-3PAPISID"] ?? byName["__Secure-1PAPISID"]

                // SAPISID only exists in youtube.com cookies after a real Google sign-in,
                // so accept it even when WebLiteSignIn lands on a minimal YouTube page without window.ytcfg.
                guard let sapisid = sapisid, !sapisid.isEmpty else {
                    if autoDismiss {
                        DispatchQueue.main.async {
                            let alert = UIAlertController(
                                title: L10n.t("Not Signed In Yet", "Aún no has iniciado sesión"),
                                message: L10n.t(
                                    "Complete Google sign-in until YouTube Music loads, or use \"Cookie\".",
                                    "Completa el inicio de sesión hasta que cargue YouTube Music, o usa «Cookie»."
                                ),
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
                    accountName: "YouTube Music",
                    accountHandle: nil
                )
                AuthStore.shared.saveSession(session)

                DispatchQueue.main.async {
                    self.onSignedIn?()
                    if autoDismiss {
                        self.dismiss(animated: true)
                    } else {
                        self.bannerLabel.text = L10n.t("✓ Session saved! You can close this window.", "✓ ¡Sesión guardada! Puedes cerrar esta ventana.")
                        self.bannerLabel.textColor = Theme.losslessBadge
                    }
                }
            }
        }
    }
}
