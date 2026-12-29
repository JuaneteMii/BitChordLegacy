import UIKit

final class MainTabBarController: UITabBarController {
    private let miniPlayer = MiniPlayerBar()
    private let playerTransition = NowPlayingTransitionDelegate()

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

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !LibraryStore.shared.hasCompletedOnboarding && presentedViewController == nil {
            let welcome = WelcomeSetupViewController()
            if #available(iOS 13.0, *) {
                welcome.modalPresentationStyle = .pageSheet
                welcome.isModalInPresentation = true
            } else {
                welcome.modalPresentationStyle = .fullScreen
            }
            present(welcome, animated: true)
        }
    }

    @objc private func applyTheme() {
        view.backgroundColor = Theme.background
        let solidTabBg: UIColor = Theme.isLight ? .white : UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1.0)
        tabBar.barStyle = Theme.isLight ? .default : .black
        tabBar.isTranslucent = false
        tabBar.barTintColor = solidTabBg
        tabBar.unselectedItemTintColor = Theme.isLight ? UIColor(white: 0.58, alpha: 1.0) : UIColor(white: 0.55, alpha: 1.0)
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
        updateTabIcons()
        setNeedsStatusBarAppearanceUpdate()
    }

    private func updateTabIcons() {
        guard let vcs = viewControllers, vcs.count == 5 else { return }
        let iconSize: CGFloat
        if LibraryStore.shared.classicIOS12Icons {
            iconSize = 25
        } else if #available(iOS 13.0, *) {
            iconSize = 20
        } else {
            iconSize = 27
        }

        let specs: [(IconFactory.Name, CGFloat)] = [
            (.library, iconSize),
            (.heartFilled, iconSize),
            (.musicNote, iconSize),
            (.profile, iconSize),
            (.search, iconSize)
        ]
        for (idx, spec) in specs.enumerated() {
            vcs[idx].tabBarItem.image = IconFactory.image(spec.0, size: spec.1, color: Theme.textSecondary)
            vcs[idx].tabBarItem.selectedImage = IconFactory.image(spec.0, size: spec.1, color: Theme.accent)
        }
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
        // Exact Apple Music iOS 12 tab order: Library, For You (Heart), Explore (Music Note), BitChord (Profile), Search
        let library = UINavigationController(rootViewController: LibraryViewController())
        library.tabBarItem = UITabBarItem(title: L10n.t("Library", "Biblioteca"), image: nil, selectedImage: nil)

        let forYou = UINavigationController(rootViewController: HomeViewController(isExplore: false))
        forYou.tabBarItem = UITabBarItem(title: L10n.t("For You", "Para ti"), image: nil, selectedImage: nil)

        let explore = UINavigationController(rootViewController: HomeViewController(isExplore: true))
        explore.tabBarItem = UITabBarItem(title: L10n.t("Explore", "Explorar"), image: nil, selectedImage: nil)

        let bitchord = UINavigationController(rootViewController: SettingsViewController())
        bitchord.tabBarItem = UITabBarItem(title: "BitChord", image: nil, selectedImage: nil)

        let search = UINavigationController(rootViewController: SearchViewController())
        search.tabBarItem = UITabBarItem(title: L10n.t("Search", "Buscar"), image: nil, selectedImage: nil)

        viewControllers = [library, forYou, explore, bitchord, search]
        updateTabIcons()
        selectedIndex = 1 // Open on "Para ti / For You" by default
    }

    private func setupMiniPlayer() {
        miniPlayer.translatesAutoresizingMaskIntoConstraints = false
        miniPlayer.onTap = { [weak self] in
            guard let self = self else { return }
            self.playerTransition.presentingRootView = self.view
            self.playerTransition.tabBarView = self.tabBar
            self.playerTransition.miniPlayerView = self.miniPlayer
            self.playerTransition.miniPlayerFrame = self.miniPlayer.frame
            switch LibraryStore.shared.playerStyle {
            case .ios12:
                let classic = ClassicIOS12PlayerViewController()
                if #available(iOS 13.0, *) {
                    classic.modalPresentationStyle = .pageSheet
                } else {
                    classic.modalPresentationStyle = .custom
                    classic.transitioningDelegate = self.playerTransition
                }
                self.present(classic, animated: true)
            case .ios13:
                let nowPlaying = NowPlayingViewController()
                if #available(iOS 13.0, *) {
                    nowPlaying.modalPresentationStyle = .pageSheet
                } else {
                    nowPlaying.modalPresentationStyle = .custom
                    nowPlaying.transitioningDelegate = self.playerTransition
                }
                self.present(nowPlaying, animated: true)
            case .modern:
                let nowPlaying = NowPlayingViewController()
                nowPlaying.modalPresentationStyle = .custom
                nowPlaying.transitioningDelegate = self.playerTransition
                self.present(nowPlaying, animated: true)
            }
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
