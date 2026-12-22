import UIKit

final class MainTabBarController: UITabBarController {
    private let miniPlayer = MiniPlayerBar()

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return Theme.isLight ? .default : .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        setupTabs()
        setupMiniPlayer()
        observeErrors()
        NotificationCenter.default.addObserver(self, selector: #selector(updateTabTitles), name: .languageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: .themeDidChange, object: nil)
    }

    @objc private func applyTheme() {
        view.backgroundColor = Theme.background
        tabBar.barStyle = Theme.isLight ? .default : .black
        tabBar.barTintColor = Theme.isLight ? UIColor(white: 0.98, alpha: 0.96) : UIColor(red: 0.06, green: 0.06, blue: 0.08, alpha: 0.96)
        tabBar.unselectedItemTintColor = Theme.textSecondary
        for vc in viewControllers ?? [] {
            if let nav = vc as? UINavigationController {
                nav.navigationBar.barStyle = Theme.isLight ? .default : .black
                nav.navigationBar.barTintColor = Theme.background
                nav.navigationBar.titleTextAttributes = [.foregroundColor: Theme.textPrimary]
                nav.navigationBar.largeTitleTextAttributes = [.foregroundColor: Theme.textPrimary]
            }
        }
        setNeedsStatusBarAppearanceUpdate()
    }

    @objc private func updateTabTitles() {
        guard let vcs = viewControllers, vcs.count == 4 else { return }
        vcs[0].tabBarItem.title = L10n.t("Home", "Inicio")
        vcs[1].tabBarItem.title = L10n.t("Search", "Buscar")
        vcs[2].tabBarItem.title = L10n.t("Library", "Biblioteca")
        vcs[3].tabBarItem.title = L10n.t("Settings", "Ajustes")
    }

    private func setupTabs() {
        let iconSize: CGFloat = 27
        let home = UINavigationController(rootViewController: HomeViewController())
        home.tabBarItem = UITabBarItem(
            title: L10n.t("Home", "Inicio"),
            image: IconFactory.image(.home, size: iconSize, color: Theme.textSecondary),
            selectedImage: IconFactory.image(.home, size: iconSize, color: Theme.accent)
        )

        let search = UINavigationController(rootViewController: SearchViewController())
        search.tabBarItem = UITabBarItem(
            title: L10n.t("Search", "Buscar"),
            image: IconFactory.image(.search, size: iconSize, color: Theme.textSecondary),
            selectedImage: IconFactory.image(.search, size: iconSize, color: Theme.accent)
        )

        let library = UINavigationController(rootViewController: LibraryViewController())
        library.tabBarItem = UITabBarItem(
            title: L10n.t("Library", "Biblioteca"),
            image: IconFactory.image(.library, size: iconSize, color: Theme.textSecondary),
            selectedImage: IconFactory.image(.library, size: iconSize, color: Theme.accent)
        )

        let settings = UINavigationController(rootViewController: SettingsViewController())
        settings.tabBarItem = UITabBarItem(
            title: L10n.t("Settings", "Ajustes"),
            image: IconFactory.image(.settings, size: iconSize, color: Theme.textSecondary),
            selectedImage: IconFactory.image(.settings, size: iconSize, color: Theme.accent)
        )

        viewControllers = [home, search, library, settings]
    }

    private func setupMiniPlayer() {
        miniPlayer.translatesAutoresizingMaskIntoConstraints = false
        miniPlayer.onTap = { [weak self] in
            let nowPlaying = NowPlayingViewController()
            if LibraryStore.shared.legacyPlayerStyle {
                if #available(iOS 13.0, *) {
                    nowPlaying.modalPresentationStyle = .pageSheet
                } else {
                    nowPlaying.modalPresentationStyle = .overFullScreen
                }
            } else {
                nowPlaying.modalPresentationStyle = .fullScreen
            }
            self?.present(nowPlaying, animated: true)
        }

        view.addSubview(miniPlayer)
        NSLayoutConstraint.activate([
            miniPlayer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            miniPlayer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            miniPlayer.bottomAnchor.constraint(equalTo: tabBar.topAnchor),
            miniPlayer.heightAnchor.constraint(equalToConstant: 60)
        ])
    }

    private func observeErrors() {
        NotificationCenter.default.addObserver(
            forName: .playerErrorDidOccur,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let message = (note.object as? String) ?? "Playback error"
            let alert = UIAlertController(title: "Playback Error", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self?.present(alert, animated: true)
        }
    }
}
