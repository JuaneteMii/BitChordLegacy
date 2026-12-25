import UIKit

/// Dual-mode Apple Music iPad root container (100% UIKit, iOS 12.0–18+):
/// - **Modern (iPadOS 14+):** Apple Music left sidebar (rounded red active pills, Library & Playlists sections) + right content + full-width bottom MiniPlayer + full-screen split Now Playing.
/// - **Classic (iOS 12 / iOS 13):** Full-width content + unified bottom bar (horizontal 5 tabs on left, docked MiniPlayer on bottom-right) + right-side expanding Now Playing sheet (iOS 12 classic or iOS 13 with Lyrics).
final class IPadRootViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    // Modern iPadOS Sidebar
    private let sidebarView = UIView()
    private let sidebarTitleLabel = UILabel()
    private let sidebarTableView = UITableView(frame: .zero, style: .grouped)
    private let dividerView = UIView()
    private var sidebarWidthConstraint: NSLayoutConstraint?

    // Content area
    private let contentContainer = UIView()
    private var contentBottomConstraint: NSLayoutConstraint?

    // Modern bottom MiniPlayer (full width of right pane)
    private let modernMiniPlayer = MiniPlayerBar()

    // Classic iOS 12/13 unified bottom bar (tabs on left + docked MiniPlayer on bottom-right)
    private let classicBottomBar = UIView()
    private let classicTopHairline = UIView()
    private let classicTabStack = UIStackView()
    private var classicTabButtons: [UIButton] = []
    private let classicVerticalDivider = UIView()
    private let classicMiniPlayer = MiniPlayerBar()

    // Classic iOS 12/13 Right-Side Expanding Player Sheet
    private let sideSheetDimView = UIView()
    private let sideSheetContainer = UIView()
    private var activeSideSheetVC: UIViewController?

    // 5 shared tabs: 0=Library, 1=For You, 2=Explore, 3=BitChord(Settings), 4=Search
    private var navControllers: [UINavigationController] = []
    private var activeTabIndex: Int = 1
    private var ytPlaylists: [MusicCollection] = []

    private var isClassicLayout: Bool {
        return LibraryStore.shared.playerStyle != .modern
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return Theme.isLight ? .default : .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        navControllers = [
            UINavigationController(rootViewController: LibraryViewController()),
            UINavigationController(rootViewController: HomeViewController(isExplore: false)),
            UINavigationController(rootViewController: HomeViewController(isExplore: true)),
            UINavigationController(rootViewController: SettingsViewController()),
            UINavigationController(rootViewController: SearchViewController())
        ]

        setupLayout()
        applyThemeAndLayout()
        showTab(index: 1)
        observeNotifications()
        loadSidebarPlaylists()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !LibraryStore.shared.hasCompletedOnboarding && presentedViewController == nil {
            let welcome = WelcomeSetupViewController()
            welcome.modalPresentationStyle = .formSheet
            welcome.preferredContentSize = CGSize(width: 540, height: 640)
            if #available(iOS 13.0, *) {
                welcome.isModalInPresentation = true
            }
            present(welcome, animated: true)
        }
    }

    private func setupLayout() {
        // 1. Modern Left Sidebar
        sidebarView.translatesAutoresizingMaskIntoConstraints = false
        sidebarView.clipsToBounds = true

        sidebarTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        sidebarTitleLabel.text = "BitChord"
        sidebarTitleLabel.font = UIFont.systemFont(ofSize: 30, weight: .bold)

        sidebarTableView.translatesAutoresizingMaskIntoConstraints = false
        sidebarTableView.backgroundColor = .clear
        sidebarTableView.separatorStyle = .none
        sidebarTableView.dataSource = self
        sidebarTableView.delegate = self
        sidebarTableView.showsVerticalScrollIndicator = false
        sidebarTableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 24, right: 0)

        dividerView.translatesAutoresizingMaskIntoConstraints = false

        sidebarView.addSubview(sidebarTitleLabel)
        sidebarView.addSubview(sidebarTableView)

        // 2. Main Content Container
        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        // 3. Modern MiniPlayer (docked at bottom of right content pane)
        modernMiniPlayer.translatesAutoresizingMaskIntoConstraints = false
        modernMiniPlayer.onTap = { [weak self] in
            let nowPlaying = NowPlayingViewController()
            nowPlaying.modalPresentationStyle = .fullScreen
            self?.present(nowPlaying, animated: true)
        }

        // 4. Classic iOS 12/13 Unified Bottom Bar (Tabs left + MiniPlayer right)
        classicBottomBar.translatesAutoresizingMaskIntoConstraints = false
        classicTopHairline.translatesAutoresizingMaskIntoConstraints = false
        classicVerticalDivider.translatesAutoresizingMaskIntoConstraints = false

        classicTabStack.translatesAutoresizingMaskIntoConstraints = false
        classicTabStack.axis = .horizontal
        classicTabStack.distribution = .fillEqually
        classicTabStack.alignment = .fill

        for i in 0..<5 {
            let btn = UIButton(type: .system)
            btn.tag = i
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .medium)
            btn.titleEdgeInsets = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 0)
            btn.imageEdgeInsets = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 4)
            btn.addTarget(self, action: #selector(handleClassicTabTap(_:)), for: .touchUpInside)
            classicTabButtons.append(btn)
            classicTabStack.addArrangedSubview(btn)
        }

        classicMiniPlayer.translatesAutoresizingMaskIntoConstraints = false
        classicMiniPlayer.onTap = { [weak self] in
            self?.presentRightSidePlayerSheet()
        }

        classicBottomBar.addSubview(classicTopHairline)
        classicBottomBar.addSubview(classicTabStack)
        classicBottomBar.addSubview(classicVerticalDivider)
        classicBottomBar.addSubview(classicMiniPlayer)

        // 5. Right-Side Expanding Player Sheet overlay (for Classic iOS 12 / iOS 13 iPad modes)
        sideSheetDimView.translatesAutoresizingMaskIntoConstraints = false
        sideSheetDimView.backgroundColor = UIColor(white: 0, alpha: 0.35)
        sideSheetDimView.alpha = 0
        sideSheetDimView.isHidden = true
        let dimTap = UITapGestureRecognizer(target: self, action: #selector(dismissRightSidePlayerSheet))
        sideSheetDimView.addGestureRecognizer(dimTap)

        sideSheetContainer.translatesAutoresizingMaskIntoConstraints = false
        sideSheetContainer.isHidden = true
        sideSheetContainer.layer.shadowColor = UIColor.black.cgColor
        sideSheetContainer.layer.shadowOpacity = 0.28
        sideSheetContainer.layer.shadowRadius = 22
        sideSheetContainer.layer.shadowOffset = CGSize(width: -6, height: 0)

        view.addSubview(sidebarView)
        view.addSubview(dividerView)
        view.addSubview(contentContainer)
        view.addSubview(modernMiniPlayer)
        view.addSubview(classicBottomBar)
        view.addSubview(sideSheetDimView)
        view.addSubview(sideSheetContainer)

        let safe = view.safeAreaLayoutGuide
        let sbWidth = sidebarView.widthAnchor.constraint(equalToConstant: 276)
        sidebarWidthConstraint = sbWidth
        let cBottom = contentContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        contentBottomConstraint = cBottom

        NSLayoutConstraint.activate([
            sidebarView.topAnchor.constraint(equalTo: view.topAnchor),
            sidebarView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sidebarView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sbWidth,

            sidebarTitleLabel.topAnchor.constraint(equalTo: safe.topAnchor, constant: 18),
            sidebarTitleLabel.leadingAnchor.constraint(equalTo: sidebarView.leadingAnchor, constant: 20),
            sidebarTitleLabel.trailingAnchor.constraint(equalTo: sidebarView.trailingAnchor, constant: -16),

            sidebarTableView.topAnchor.constraint(equalTo: sidebarTitleLabel.bottomAnchor, constant: 8),
            sidebarTableView.leadingAnchor.constraint(equalTo: sidebarView.leadingAnchor),
            sidebarTableView.trailingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            sidebarTableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            dividerView.topAnchor.constraint(equalTo: view.topAnchor),
            dividerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            dividerView.leadingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            dividerView.widthAnchor.constraint(equalToConstant: 0.5),

            contentContainer.topAnchor.constraint(equalTo: view.topAnchor),
            cBottom,
            contentContainer.leadingAnchor.constraint(equalTo: dividerView.trailingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            // Modern MiniPlayer
            modernMiniPlayer.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            modernMiniPlayer.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            modernMiniPlayer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            modernMiniPlayer.heightAnchor.constraint(equalToConstant: 64),

            // Classic Bottom Bar (tabs left + miniplayer right)
            classicBottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            classicBottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            classicBottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            classicBottomBar.heightAnchor.constraint(equalToConstant: 58),

            classicTopHairline.topAnchor.constraint(equalTo: classicBottomBar.topAnchor),
            classicTopHairline.leadingAnchor.constraint(equalTo: classicBottomBar.leadingAnchor),
            classicTopHairline.trailingAnchor.constraint(equalTo: classicBottomBar.trailingAnchor),
            classicTopHairline.heightAnchor.constraint(equalToConstant: 0.5),

            classicMiniPlayer.trailingAnchor.constraint(equalTo: classicBottomBar.trailingAnchor),
            classicMiniPlayer.topAnchor.constraint(equalTo: classicTopHairline.bottomAnchor),
            classicMiniPlayer.bottomAnchor.constraint(equalTo: classicBottomBar.bottomAnchor),
            classicMiniPlayer.widthAnchor.constraint(equalToConstant: 380),

            classicVerticalDivider.trailingAnchor.constraint(equalTo: classicMiniPlayer.leadingAnchor),
            classicVerticalDivider.topAnchor.constraint(equalTo: classicBottomBar.topAnchor, constant: 8),
            classicVerticalDivider.bottomAnchor.constraint(equalTo: classicBottomBar.bottomAnchor, constant: -8),
            classicVerticalDivider.widthAnchor.constraint(equalToConstant: 0.5),

            classicTabStack.leadingAnchor.constraint(equalTo: classicBottomBar.leadingAnchor, constant: 8),
            classicTabStack.trailingAnchor.constraint(equalTo: classicVerticalDivider.leadingAnchor, constant: -8),
            classicTabStack.topAnchor.constraint(equalTo: classicTopHairline.bottomAnchor),
            classicTabStack.bottomAnchor.constraint(equalTo: classicBottomBar.bottomAnchor),

            // Right-Side Expanding Player Sheet
            sideSheetDimView.topAnchor.constraint(equalTo: view.topAnchor),
            sideSheetDimView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sideSheetDimView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sideSheetDimView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            sideSheetContainer.topAnchor.constraint(equalTo: view.topAnchor),
            sideSheetContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sideSheetContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            sideSheetContainer.widthAnchor.constraint(equalToConstant: 390)
        ])
    }

    private func observeNotifications() {
        NotificationCenter.default.addObserver(self, selector: #selector(reloadChrome), name: .libraryDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadChrome), name: .languageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyThemeAndLayout), name: .themeDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(loadSidebarPlaylists), name: .authStateDidChange, object: nil)
        NotificationCenter.default.addObserver(forName: .playerErrorDidOccur, object: nil, queue: .main) { [weak self] note in
            let message = (note.object as? String) ?? "Playback error"
            let alert = UIAlertController(title: L10n.t("Playback Error", "Error de reproducción"), message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self?.present(alert, animated: true)
        }
    }

    @objc private func applyThemeAndLayout() {
        let light = Theme.isLight
        let classic = isClassicLayout

        view.backgroundColor = Theme.background
        contentContainer.backgroundColor = Theme.background
        sidebarView.backgroundColor = light ? UIColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1.0) : UIColor(red: 0.09, green: 0.09, blue: 0.10, alpha: 1.0)
        sidebarTitleLabel.textColor = Theme.textPrimary
        dividerView.backgroundColor = Theme.separator

        // Switch between Modern Sidebar and Classic iOS 12/13 Bottom Bar
        sidebarWidthConstraint?.constant = classic ? 0 : 276
        dividerView.isHidden = classic
        modernMiniPlayer.alpha = classic ? 0 : 1
        modernMiniPlayer.isUserInteractionEnabled = !classic
        classicBottomBar.isHidden = !classic
        contentBottomConstraint?.constant = classic ? -58 : 0

        classicBottomBar.backgroundColor = light ? UIColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1.0) : UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1.0)
        classicTopHairline.backgroundColor = Theme.separator
        classicVerticalDivider.backgroundColor = Theme.separator

        for nav in navControllers {
            nav.navigationBar.barStyle = light ? .default : .black
            nav.navigationBar.barTintColor = Theme.background
            nav.navigationBar.titleTextAttributes = [.foregroundColor: Theme.textPrimary]
            nav.navigationBar.largeTitleTextAttributes = [.foregroundColor: Theme.textPrimary]
        }

        if !classic && activeSideSheetVC != nil {
            dismissRightSidePlayerSheet()
        }

        updateClassicTabButtons()
        setNeedsStatusBarAppearanceUpdate()
        sidebarTableView.reloadData()
        view.layoutIfNeeded()
    }

    @objc private func reloadChrome() {
        updateClassicTabButtons()
        sidebarTableView.reloadData()
    }

    private func updateClassicTabButtons() {
        let specs: [(String, IconFactory.Name)] = [
            (L10n.t("Library", "Biblioteca"), .library),
            (L10n.t("For You", "Para ti"), .heartFilled),
            (L10n.t("Explore", "Explorar"), .musicNote),
            ("BitChord", .profile),
            (L10n.t("Search", "Buscar"), .search)
        ]
        let unselectedColor: UIColor = Theme.isLight ? UIColor(white: 0.52, alpha: 1.0) : UIColor(white: 0.56, alpha: 1.0)
        let iconStyle: IconFactory.StyleOverride = (LibraryStore.shared.playerStyle == .ios12) ? .classicIOS12 : .automatic

        for (i, btn) in classicTabButtons.enumerated() {
            let active = (i == activeTabIndex)
            let tint = active ? Theme.accent : unselectedColor
            btn.setTitle(specs[i].0, for: .normal)
            btn.setTitleColor(tint, for: .normal)
            btn.setImage(IconFactory.image(specs[i].1, size: 19, color: tint, style: iconStyle), for: .normal)
            btn.tintColor = tint
        }
    }

    @objc private func handleClassicTabTap(_ sender: UIButton) {
        showTab(index: sender.tag)
    }

    @objc private func loadSidebarPlaylists() {
        InnerTubeClient.shared.fetchAccountPlaylists { [weak self] cols in
            self?.ytPlaylists = cols
            self?.sidebarTableView.reloadData()
        }
    }

    private func showTab(index: Int) {
        guard index >= 0, index < navControllers.count else { return }
        for child in children where child !== activeSideSheetVC {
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
        updateClassicTabButtons()
        sidebarTableView.reloadData()
    }

    // MARK: - Right-Side Expanding Player Sheet (Classic iOS 12 / iOS 13 iPad)

    private func presentRightSidePlayerSheet() {
        guard activeSideSheetVC == nil else { return }
        let playerVC: UIViewController
        if LibraryStore.shared.playerStyle == .ios12 {
            let classic = ClassicIOS12PlayerViewController()
            classic.embeddedInSideSheet = true
            classic.onCustomDismiss = { [weak self] in
                self?.dismissRightSidePlayerSheet()
            }
            playerVC = classic
        } else {
            let legacy13 = NowPlayingViewController()
            legacy13.forceCompactPhoneLayout = true
            legacy13.onCustomDismiss = { [weak self] in
                self?.dismissRightSidePlayerSheet()
            }
            playerVC = legacy13
        }

        activeSideSheetVC = playerVC
        addChild(playerVC)
        playerVC.view.translatesAutoresizingMaskIntoConstraints = false
        sideSheetContainer.addSubview(playerVC.view)
        NSLayoutConstraint.activate([
            playerVC.view.topAnchor.constraint(equalTo: sideSheetContainer.topAnchor),
            playerVC.view.bottomAnchor.constraint(equalTo: sideSheetContainer.bottomAnchor),
            playerVC.view.leadingAnchor.constraint(equalTo: sideSheetContainer.leadingAnchor),
            playerVC.view.trailingAnchor.constraint(equalTo: sideSheetContainer.trailingAnchor)
        ])
        playerVC.didMove(toParent: self)

        sideSheetDimView.isHidden = false
        sideSheetContainer.isHidden = false
        sideSheetDimView.alpha = 0
        sideSheetContainer.transform = CGAffineTransform(translationX: 0, y: view.bounds.height)

        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.90, initialSpringVelocity: 0.25, options: [.curveEaseOut]) {
            self.sideSheetDimView.alpha = 1
            self.sideSheetContainer.transform = .identity
        }
    }

    @objc private func dismissRightSidePlayerSheet() {
        guard let playerVC = activeSideSheetVC else { return }
        UIView.animate(withDuration: 0.30, delay: 0, options: [.curveEaseIn], animations: {
            self.sideSheetDimView.alpha = 0
            self.sideSheetContainer.transform = CGAffineTransform(translationX: 0, y: self.view.bounds.height)
        }) { _ in
            playerVC.willMove(toParent: nil)
            playerVC.view.removeFromSuperview()
            playerVC.removeFromParent()
            self.activeSideSheetVC = nil
            self.sideSheetDimView.isHidden = true
            self.sideSheetContainer.isHidden = true
            self.sideSheetContainer.transform = .identity
        }
    }

    // MARK: - Modern iPadOS Sidebar Table

    func numberOfSections(in tableView: UITableView) -> Int {
        return 3
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return nil
        case 1: return L10n.t("Library", "Biblioteca")
        default: return L10n.t("Playlists", "Playlists")
        }
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.font = UIFont.systemFont(ofSize: 18, weight: .bold)
            header.textLabel?.textColor = Theme.textPrimary
        }
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return section == 0 ? 4 : 34
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 4
        case 1: return 3
        default: return ytPlaylists.count + LibraryStore.shared.playlists.count + 1
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: "IPadSidebarCell")
        cell.backgroundColor = .clear
        cell.selectionStyle = .none
        cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .regular)

        let pillBg = UIView()
        pillBg.translatesAutoresizingMaskIntoConstraints = false
        pillBg.layer.cornerRadius = 10
        pillBg.layer.masksToBounds = true
        cell.contentView.insertSubview(pillBg, at: 0)
        NSLayoutConstraint.activate([
            pillBg.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 2),
            pillBg.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -2),
            pillBg.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 12),
            pillBg.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -12)
        ])

        if indexPath.section == 0 {
            // 0: For You (tab 1), 1: Explore (tab 2), 2: Search (tab 4), 3: BitChord Settings (tab 3)
            let items: [(String, IconFactory.Name, Int)] = [
                (L10n.t("Listen Now", "Escuchar"), .heartFilled, 1),
                (L10n.t("Explore", "Explorar"), .musicNote, 2),
                (L10n.t("Search", "Buscar"), .search, 4),
                ("BitChord", .profile, 3)
            ]
            let item = items[indexPath.row]
            let isSelected = (item.2 == activeTabIndex)
            cell.textLabel?.text = item.0
            cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: isSelected ? .semibold : .regular)
            cell.textLabel?.textColor = isSelected ? .white : Theme.textPrimary
            cell.imageView?.image = IconFactory.image(item.1, size: 19, color: isSelected ? .white : Theme.accent)
            cell.imageView?.tintColor = isSelected ? .white : Theme.accent
            pillBg.backgroundColor = isSelected ? Theme.accent : .clear
            return cell
        }

        if indexPath.section == 1 {
            let isLibSelected = (indexPath.row == 0 && activeTabIndex == 0)
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = L10n.t("Recently Added", "Añadido recientemente")
                cell.imageView?.image = IconFactory.image(.library, size: 18, color: isLibSelected ? .white : Theme.accent)
                cell.imageView?.tintColor = isLibSelected ? .white : Theme.accent
                cell.textLabel?.textColor = isLibSelected ? .white : Theme.textPrimary
                pillBg.backgroundColor = isLibSelected ? Theme.accent : .clear
            case 1:
                cell.textLabel?.text = L10n.t("Favorites", "Favoritos")
                cell.imageView?.image = IconFactory.image(.heartFilled, size: 18, color: Theme.accent)
                cell.imageView?.tintColor = Theme.accent
                cell.textLabel?.textColor = Theme.textPrimary
                pillBg.backgroundColor = .clear
            default:
                cell.textLabel?.text = L10n.t("Downloaded", "Descargadas")
                cell.imageView?.image = IconFactory.image(.download, size: 18, color: Theme.accent)
                cell.imageView?.tintColor = Theme.accent
                cell.textLabel?.textColor = Theme.textPrimary
                pillBg.backgroundColor = .clear
            }
            return cell
        }

        let totalPlaylists = ytPlaylists.count + LibraryStore.shared.playlists.count
        if indexPath.row == totalPlaylists {
            cell.textLabel?.text = L10n.t("New Playlist", "Nueva playlist")
            cell.textLabel?.textColor = Theme.accent
            cell.imageView?.image = IconFactory.image(.plus, size: 18, color: Theme.accent)
            cell.imageView?.tintColor = Theme.accent
            pillBg.backgroundColor = .clear
            return cell
        }

        cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .regular)
        cell.textLabel?.textColor = Theme.textPrimary
        cell.imageView?.image = IconFactory.image(.musicNote, size: 16, color: Theme.accent)
        cell.imageView?.tintColor = Theme.accent
        pillBg.backgroundColor = .clear

        if indexPath.row < ytPlaylists.count {
            cell.textLabel?.text = ytPlaylists[indexPath.row].title
        } else {
            let localIdx = indexPath.row - ytPlaylists.count
            cell.textLabel?.text = LibraryStore.shared.playlists[localIdx].name
        }
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return 42
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if indexPath.section == 0 {
            let tabMap = [1, 2, 4, 3]
            showTab(index: tabMap[indexPath.row])
            return
        }

        if indexPath.section == 1 {
            if indexPath.row == 0 {
                showTab(index: 0)
                return
            }
            let nav = navControllers[activeTabIndex]
            if indexPath.row == 1 {
                nav.pushViewController(CollectionDetailViewController(title: L10n.t("Favorites", "Favoritos"), tracks: LibraryStore.shared.favorites), animated: true)
            } else {
                let tracks = LibraryStore.shared.downloads.map { $0.track }
                nav.pushViewController(CollectionDetailViewController(title: L10n.t("Downloaded", "Descargadas"), tracks: tracks), animated: true)
            }
            return
        }

        let totalPlaylists = ytPlaylists.count + LibraryStore.shared.playlists.count
        if indexPath.row == totalPlaylists {
            let alert = UIAlertController(
                title: L10n.t("New Playlist", "Nueva playlist"),
                message: L10n.t("Enter a name for your local playlist", "Escribe un nombre para tu playlist local"),
                preferredStyle: .alert
            )
            alert.addTextField { $0.placeholder = L10n.t("My Favorites", "Mis favoritas") }
            alert.addAction(UIAlertAction(title: L10n.t("Cancel", "Cancelar"), style: .cancel))
            alert.addAction(UIAlertAction(title: L10n.t("Create", "Crear"), style: .default) { _ in
                if let name = alert.textFields?.first?.text, !name.isEmpty {
                    LibraryStore.shared.createPlaylist(name: name)
                }
            })
            present(alert, animated: true)
            return
        }

        let nav = navControllers[activeTabIndex]
        if indexPath.row < ytPlaylists.count {
            nav.pushViewController(CollectionDetailViewController(collection: ytPlaylists[indexPath.row]), animated: true)
        } else {
            let pl = LibraryStore.shared.playlists[indexPath.row - ytPlaylists.count]
            nav.pushViewController(CollectionDetailViewController(title: pl.name, tracks: pl.tracks), animated: true)
        }
    }
}
