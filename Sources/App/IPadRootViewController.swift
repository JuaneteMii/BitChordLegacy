import UIKit

/// Apple Music / BitChord-style iPad Left Sidebar container (100% UIKit, iOS 12.0+ iPad Air compatible).
final class IPadRootViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let sidebarView = UIView()
    private let sidebarTitleLabel = UILabel()
    private let sidebarTableView = UITableView(frame: .zero, style: .plain)
    private let dividerView = UIView()
    private let contentContainer = UIView()
    private let miniPlayer = MiniPlayerBar()

    private var navControllers: [UINavigationController] = []
    private var activeTabIndex: Int = 0
    private var ytPlaylists: [MusicCollection] = []

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return Theme.isLight ? .default : .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        navControllers = [
            UINavigationController(rootViewController: HomeViewController()),
            UINavigationController(rootViewController: SearchViewController()),
            UINavigationController(rootViewController: LibraryViewController()),
            UINavigationController(rootViewController: SettingsViewController())
        ]

        setupLayout()
        applyTheme()
        showTab(index: 0)
        observeNotifications()
        loadSidebarPlaylists()
    }

    private func setupLayout() {
        sidebarView.translatesAutoresizingMaskIntoConstraints = false
        sidebarView.backgroundColor = UIColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1.0)

        sidebarTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        sidebarTitleLabel.text = "BitChord"
        sidebarTitleLabel.font = UIFont.systemFont(ofSize: 26, weight: .bold)
        sidebarTitleLabel.textColor = Theme.accent

        sidebarTableView.translatesAutoresizingMaskIntoConstraints = false
        sidebarTableView.backgroundColor = .clear
        sidebarTableView.separatorStyle = .none
        sidebarTableView.dataSource = self
        sidebarTableView.delegate = self
        sidebarTableView.tableFooterView = UIView()

        dividerView.translatesAutoresizingMaskIntoConstraints = false
        dividerView.backgroundColor = Theme.separator

        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.backgroundColor = Theme.background

        miniPlayer.translatesAutoresizingMaskIntoConstraints = false
        miniPlayer.onTap = { [weak self] in
            if LibraryStore.shared.playerStyle == .ios12 {
                let classic = ClassicIOS12PlayerViewController()
                classic.modalPresentationStyle = .pageSheet
                self?.present(classic, animated: true)
            } else {
                let nowPlaying = NowPlayingViewController()
                nowPlaying.modalPresentationStyle = LibraryStore.shared.legacyPlayerStyle ? .pageSheet : .fullScreen
                self?.present(nowPlaying, animated: true)
            }
        }

        sidebarView.addSubview(sidebarTitleLabel)
        sidebarView.addSubview(sidebarTableView)
        view.addSubview(sidebarView)
        view.addSubview(dividerView)
        view.addSubview(contentContainer)
        view.addSubview(miniPlayer)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            sidebarView.topAnchor.constraint(equalTo: view.topAnchor),
            sidebarView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sidebarView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sidebarView.widthAnchor.constraint(equalToConstant: 248),

            sidebarTitleLabel.topAnchor.constraint(equalTo: safe.topAnchor, constant: 18),
            sidebarTitleLabel.leadingAnchor.constraint(equalTo: sidebarView.leadingAnchor, constant: 20),
            sidebarTitleLabel.trailingAnchor.constraint(equalTo: sidebarView.trailingAnchor, constant: -16),

            sidebarTableView.topAnchor.constraint(equalTo: sidebarTitleLabel.bottomAnchor, constant: 14),
            sidebarTableView.leadingAnchor.constraint(equalTo: sidebarView.leadingAnchor),
            sidebarTableView.trailingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            sidebarTableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            dividerView.topAnchor.constraint(equalTo: view.topAnchor),
            dividerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            dividerView.leadingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            dividerView.widthAnchor.constraint(equalToConstant: 0.5),

            contentContainer.topAnchor.constraint(equalTo: view.topAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            contentContainer.leadingAnchor.constraint(equalTo: dividerView.trailingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            miniPlayer.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            miniPlayer.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            miniPlayer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            miniPlayer.heightAnchor.constraint(equalToConstant: 64)
        ])
    }

    private func observeNotifications() {
        NotificationCenter.default.addObserver(self, selector: #selector(reloadSidebar), name: .libraryDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadSidebar), name: .languageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: .themeDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(loadSidebarPlaylists), name: .authStateDidChange, object: nil)
        NotificationCenter.default.addObserver(forName: .playerErrorDidOccur, object: nil, queue: .main) { [weak self] note in
            let message = (note.object as? String) ?? "Playback error"
            let alert = UIAlertController(title: L10n.t("Playback Error", "Error de reproducción"), message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self?.present(alert, animated: true)
        }
    }

    @objc private func applyTheme() {
        view.backgroundColor = Theme.background
        contentContainer.backgroundColor = Theme.background
        sidebarView.backgroundColor = Theme.isLight ? UIColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1.0) : UIColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1.0)
        dividerView.backgroundColor = Theme.separator
        for nav in navControllers {
            nav.navigationBar.barStyle = Theme.isLight ? .default : .black
            nav.navigationBar.barTintColor = Theme.background
            nav.navigationBar.titleTextAttributes = [.foregroundColor: Theme.textPrimary]
            nav.navigationBar.largeTitleTextAttributes = [.foregroundColor: Theme.textPrimary]
        }
        setNeedsStatusBarAppearanceUpdate()
        sidebarTableView.reloadData()
    }

    @objc private func reloadSidebar() {
        sidebarTableView.reloadData()
    }

    @objc private func loadSidebarPlaylists() {
        InnerTubeClient.shared.fetchAccountPlaylists { [weak self] cols in
            self?.ytPlaylists = cols
            self?.sidebarTableView.reloadData()
        }
    }

    private func showTab(index: Int) {
        guard index >= 0, index < navControllers.count else { return }
        for child in children {
            child.willMove(toParent: nil)
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        activeTabIndex = index
        let target = navControllers[index]
        addChild(target)
        target.view.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(target.view)
        NSLayoutConstraint.activate([
            target.view.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            target.view.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
            target.view.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            target.view.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor)
        ])
        target.didMove(toParent: self)
        sidebarTableView.reloadData()
    }

    // MARK: - Sidebar Table

    func numberOfSections(in tableView: UITableView) -> Int {
        return 3
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return nil
        case 1: return L10n.t("LIBRARY", "BIBLIOTECA")
        default: return L10n.t("PLAYLISTS", "PLAYLISTS")
        }
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.contentView.backgroundColor = Theme.isLight ? UIColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1.0) : UIColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1.0)
            header.textLabel?.font = UIFont.systemFont(ofSize: 11, weight: .bold)
            header.textLabel?.textColor = Theme.textSecondary
        }
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return section == 0 ? 0 : 28
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 4
        case 1: return 2
        default: return ytPlaylists.count + LibraryStore.shared.playlists.count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: "SidebarCell")
        cell.backgroundColor = .clear
        cell.selectionStyle = .none
        cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)

        if indexPath.section == 0 {
            let items: [(String, IconFactory.Name)] = [
                (L10n.t("Home", "Inicio"), .home),
                (L10n.t("Search", "Buscar"), .search),
                (L10n.t("Library", "Biblioteca"), .library),
                (L10n.t("Settings", "Ajustes"), .settings)
            ]
            let item = items[indexPath.row]
            let isSelected = (indexPath.row == activeTabIndex)
            cell.textLabel?.text = item.0
            cell.textLabel?.textColor = isSelected ? .white : Theme.textSecondary
            cell.imageView?.image = IconFactory.image(item.1, size: 19, color: isSelected ? .white : Theme.accent)
            cell.imageView?.tintColor = isSelected ? .white : Theme.accent
            cell.contentView.backgroundColor = isSelected ? Theme.accent : .clear
            cell.contentView.layer.cornerRadius = 10
            return cell
        }

        if indexPath.section == 1 {
            if indexPath.row == 0 {
                cell.textLabel?.text = L10n.t("Favorites", "Favoritos")
                cell.imageView?.image = IconFactory.image(.heartFilled, size: 18, color: Theme.accent)
                cell.imageView?.tintColor = Theme.accent
            } else {
                cell.textLabel?.text = L10n.t("Downloads", "Descargas")
                cell.imageView?.image = IconFactory.image(.download, size: 18, color: Theme.losslessBadge)
                cell.imageView?.tintColor = Theme.losslessBadge
            }
            cell.textLabel?.textColor = Theme.textPrimary
            return cell
        }

        cell.textLabel?.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        cell.textLabel?.textColor = Theme.textSecondary
        cell.imageView?.image = IconFactory.image(.musicNote, size: 16, color: Theme.textTertiary)
        cell.imageView?.tintColor = Theme.textTertiary

        if indexPath.row < ytPlaylists.count {
            cell.textLabel?.text = ytPlaylists[indexPath.row].title
        } else {
            let localIdx = indexPath.row - ytPlaylists.count
            cell.textLabel?.text = LibraryStore.shared.playlists[localIdx].name
        }
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return indexPath.section == 0 ? 44 : 40
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if indexPath.section == 0 {
            showTab(index: indexPath.row)
            return
        }

        let nav = navControllers[activeTabIndex]
        if indexPath.section == 1 {
            if indexPath.row == 0 {
                nav.pushViewController(CollectionDetailViewController(title: L10n.t("Favorites", "Favoritos"), tracks: LibraryStore.shared.favorites), animated: true)
            } else {
                let tracks = LibraryStore.shared.downloads.map { $0.track }
                nav.pushViewController(CollectionDetailViewController(title: L10n.t("Offline Downloads", "Descargas Offline"), tracks: tracks), animated: true)
            }
        } else {
            if indexPath.row < ytPlaylists.count {
                nav.pushViewController(CollectionDetailViewController(collection: ytPlaylists[indexPath.row]), animated: true)
            } else {
                let pl = LibraryStore.shared.playlists[indexPath.row - ytPlaylists.count]
                nav.pushViewController(CollectionDetailViewController(title: pl.name, tracks: pl.tracks), animated: true)
            }
        }
    }
}
