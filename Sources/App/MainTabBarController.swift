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
        let solidTabBg: UIColor = Theme.isLight ? .white : UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1.0)
        tabBar.barStyle = Theme.isLight ? .default : .black
        tabBar.isTranslucent = false
        tabBar.barTintColor = solidTabBg
        tabBar.unselectedItemTintColor = Theme.textSecondary
        if #available(iOS 13.0, *) {
            let tabBarApp = UITabBarAppearance()
            tabBarApp.configureWithOpaqueBackground()
            tabBarApp.backgroundColor = solidTabBg
            tabBarApp.shadowColor = Theme.separator
            tabBar.standardAppearance = tabBarApp
            if #available(iOS 15.0, *) {
                tabBar.scrollEdgeAppearance = tabBarApp
            }
        }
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
        guard let vcs = viewControllers, vcs.count == 5 else { return }
        vcs[0].tabBarItem.title = L10n.t("Library", "Biblioteca")
        vcs[1].tabBarItem.title = L10n.t("For You", "Para ti")
        vcs[2].tabBarItem.title = L10n.t("Explore", "Explorar")
        vcs[3].tabBarItem.title = "BitChord"
        vcs[4].tabBarItem.title = L10n.t("Search", "Buscar")
    }

    private func setupTabs() {
        // Keep 27pt PNG icons on iOS 12 (matches Apple Music iOS 12), and standard 20pt SF Symbols on iOS 13+
        // music.note.square.stack.fill has a smaller optical box on iOS 13+, so give it 24pt there.
        let iconSize: CGFloat
        let libraryIconSize: CGFloat
        if #available(iOS 13.0, *) {
            iconSize = 20
            libraryIconSize = 24
        } else {
            iconSize = 27
            libraryIconSize = 27
        }

        // Exact Apple Music iOS 12 tab order: Library, For You (Heart), Explore (Music Note), BitChord (Profile), Search
        let library = UINavigationController(rootViewController: LibraryViewController())
        library.tabBarItem = UITabBarItem(
            title: L10n.t("Library", "Biblioteca"),
            image: IconFactory.image(.library, size: libraryIconSize, color: Theme.textSecondary),
            selectedImage: IconFactory.image(.library, size: libraryIconSize, color: Theme.accent)
        )

        let forYou = UINavigationController(rootViewController: HomeViewController(isExplore: false))
        forYou.tabBarItem = UITabBarItem(
            title: L10n.t("For You", "Para ti"),
            image: IconFactory.image(.heartFilled, size: iconSize, color: Theme.textSecondary),
            selectedImage: IconFactory.image(.heartFilled, size: iconSize, color: Theme.accent)
        )

        let explore = UINavigationController(rootViewController: HomeViewController(isExplore: true))
        explore.tabBarItem = UITabBarItem(
            title: L10n.t("Explore", "Explorar"),
            image: IconFactory.image(.musicNote, size: iconSize, color: Theme.textSecondary),
            selectedImage: IconFactory.image(.musicNote, size: iconSize, color: Theme.accent)
        )

        let bitchord = UINavigationController(rootViewController: SettingsViewController())
        bitchord.tabBarItem = UITabBarItem(
            title: "BitChord",
            image: IconFactory.image(.profile, size: iconSize, color: Theme.textSecondary),
            selectedImage: IconFactory.image(.profile, size: iconSize, color: Theme.accent)
        )

        let search = UINavigationController(rootViewController: SearchViewController())
        search.tabBarItem = UITabBarItem(
            title: L10n.t("Search", "Buscar"),
            image: IconFactory.image(.search, size: iconSize, color: Theme.textSecondary),
            selectedImage: IconFactory.image(.search, size: iconSize, color: Theme.accent)
        )

        viewControllers = [library, forYou, explore, bitchord, search]
        selectedIndex = 1 // Open on "Para ti / For You" by default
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
