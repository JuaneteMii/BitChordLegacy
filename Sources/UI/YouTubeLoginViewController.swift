import UIKit
import WebKit

/// Google / YouTube Music sign-in flow using WKWebView (compatible with iOS 12.0+),
/// capturing cookies + ytcfg identity fields just like BitChord's YtMusicLoginView.
final class YouTubeLoginViewController: UIViewController, WKNavigationDelegate {
    var onSignedIn: (() -> Void)?

    private var webView: WKWebView!
    private let bannerLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .white)
    private var useProfileButton: UIBarButtonItem!
    private var hasCaptured = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Iniciar sesión en YouTube Music"
        view.backgroundColor = Theme.background

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Cerrar",
            style: .plain,
            target: self,
            action: #selector(handleClose)
        )
        useProfileButton = UIBarButtonItem(
            title: "Guardar sesión",
            style: .done,
            target: self,
            action: #selector(handleManualCapture)
        )
        useProfileButton.isEnabled = false
        navigationItem.rightBarButtonItem = useProfileButton

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.backgroundColor = Theme.background
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

        bannerLabel.translatesAutoresizingMaskIntoConstraints = false
        bannerLabel.backgroundColor = Theme.surface
        bannerLabel.textColor = Theme.textSecondary
        bannerLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        bannerLabel.textAlignment = .center
        bannerLabel.numberOfLines = 2
        bannerLabel.text = "Inicia sesión con tu cuenta de Google. Cuando cargue YouTube Music, toca «Guardar sesión»."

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

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        spinner.startAnimating()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        spinner.stopAnimating()
        guard let host = webView.url?.host?.lowercased() else { return }
        if host.contains("music.youtube.com") {
            useProfileButton.isEnabled = true
            bannerLabel.text = "Sesión detectada en YouTube Music. Pulsa «Guardar sesión» arriba."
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
                                title: "Aún no has iniciado sesión",
                                message: "Completa el inicio de sesión de Google hasta ver la página principal de YouTube Music.",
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
                    accountName: "Cuenta de YouTube Music",
                    accountHandle: nil
                )
                AuthStore.shared.saveSession(session)

                DispatchQueue.main.async {
                    self.onSignedIn?()
                    if autoDismiss {
                        self.dismiss(animated: true)
                    } else {
                        self.bannerLabel.text = "✓ Sesión guardada. Puedes cerrar o cambiar de canal."
                        self.bannerLabel.textColor = Theme.losslessBadge
                    }
                }
            }
        }
    }
}
