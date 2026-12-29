import UIKit

/// Dual-mode Apple Music iPad root container (100% UIKit, iOS 12.0–18+):
/// - **Modern (iPadOS 14+):**
///   - Landscape: Pinned Apple Music left sidebar (276pt) + content + bottom MiniPlayer + full-screen split Now Playing.
///   - Portrait: Full-width content with red `< BitChord` top-left button that slides the sidebar over the left side.
/// - **Classic (iOS 12 / iOS 13):**
///   - Unified bottom bar (5 horizontal tabs on left — icon+title in Landscape, symmetric centered icons in Portrait — + docked MiniPlayer on bottom-right) + right-side expanding Now Playing sheet.
final class IPadRootViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    // Modern iPadOS Sidebar (+ Portrait slide-over dim overlay)
    private let sidebarDimView = UIView()
    private let sidebarView = UIView()
    private let sidebarTitleLabel = UILabel()
    private let sidebarTableView = UITableView(frame: .zero, style: .grouped)
    private let dividerView = UIView()
    private var sidebarLeadingConstraint: NSLayoutConstraint?
    private var contentLeadingConstraint: NSLayoutConstraint?
    private var isPortraitSidebarOpen: Bool = false

    // Content area
    private let contentContainer = UIView()
    private var contentBottomConstraint: NSLayoutConstraint?

    // Modern bottom MiniPlayer (full width of content pane)
    private let modernMiniPlayer = MiniPlayerBar()
    private let playerTransition = NowPlayingTransitionDelegate()

    // Classic iOS 12/13 unified bottom bar (tabs on left + docked MiniPlayer on bottom-right)
    private let classicBottomBar = UIView()
    private let classicTopHairline = UIView()
    private let classicTabStack = UIStackView()
    private var classicTabButtons: [UIButton] = []
    private let classicVerticalDivider = UIView()
    private let classicMiniPlayer = MiniPlayerBar()
    private var classicMiniPlayerWidthConstraint: NSLayoutConstraint?

    // Classic iOS 12/13 Right-Side Expanding Player Sheet
    private let sideSheetDimView = UIView()
    private let sideSheetContainer = UIView()
    private var activeSideSheetVC: UIViewController?

    // 5 shared tabs: 0=Library, 1=For You, 2=Explore, 3=BitChord(Settings), 4=Search
    private var navControllers: [UINavigationController] = []
    private var activeTabIndex: Int = 1
    private var ytPlaylists: [MusicCollection] = []
    private var lastKnownPortrait: Bool?

    private var isClassicLayout: Bool {
        return LibraryStore.shared.playerStyle != .modern
    }

    private var isPortrait: Bool {
        return view.bounds.height > view.bounds.width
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

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let portrait = isPortrait
        if lastKnownPortrait != portrait {
            lastKnownPortrait = portrait
            if !portrait {
                isPortraitSidebarOpen = false
            }
            applyThemeAndLayout()
        }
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
        // 1. Main Content Container
        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        // 2. Modern MiniPlayer (docked at bottom of content pane)
        modernMiniPlayer.translatesAutoresizingMaskIntoConstraints = false
        modernMiniPlayer.onTap = { [weak self] in
            guard let self = self else { return }
            self.playerTransition.presentingRootView = self.view
            self.playerTransition.tabBarView = nil
            self.playerTransition.miniPlayerView = self.modernMiniPlayer
            self.playerTransition.miniPlayerFrame = self.modernMiniPlayer.frame
            let nowPlaying = NowPlayingViewController()
            nowPlaying.modalPresentationStyle = .custom
            nowPlaying.transitioningDelegate = self.playerTransition
            self.present(nowPlaying, animated: true)
        }

        // 3. Modern Left Sidebar + Portrait dim backdrop
        sidebarDimView.translatesAutoresizingMaskIntoConstraints = false
        sidebarDimView.backgroundColor = UIColor(white: 0, alpha: 0.42)
        sidebarDimView.alpha = 0
        sidebarDimView.isHidden = true
        let sbDimTap = UITapGestureRecognizer(target: self, action: #selector(closePortraitSidebar))
        sidebarDimView.addGestureRecognizer(sbDimTap)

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
        sidebarTableView.register(IPadSidebarCell.self, forCellReuseIdentifier: IPadSidebarCell.reuseId)

        dividerView.translatesAutoresizingMaskIntoConstraints = false

        sidebarView.addSubview(sidebarTitleLabel)
        sidebarView.addSubview(sidebarTableView)
        sidebarView.addSubview(dividerView)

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

        // Z-order: content & modernMiniPlayer -> classicBottomBar -> sidebarDimView -> sidebarView -> sideSheetDimView -> sideSheetContainer
        view.addSubview(contentContainer)
        view.addSubview(modernMiniPlayer)
        view.addSubview(classicBottomBar)
        view.addSubview(sidebarDimView)
        view.addSubview(sidebarView)
        view.addSubview(sideSheetDimView)
        view.addSubview(sideSheetContainer)

        let safe = view.safeAreaLayoutGuide
        let sbLeading = sidebarView.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        sidebarLeadingConstraint = sbLeading
        let cLeading = contentContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 276)
        contentLeadingConstraint = cLeading
        let cBottom = contentContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        contentBottomConstraint = cBottom
        let cMiniWidth = classicMiniPlayer.widthAnchor.constraint(equalToConstant: 380)
        classicMiniPlayerWidthConstraint = cMiniWidth

        NSLayoutConstraint.activate([
            contentContainer.topAnchor.constraint(equalTo: view.topAnchor),
            cBottom,
            cLeading,
            contentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            // Modern MiniPlayer
            modernMiniPlayer.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            modernMiniPlayer.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            modernMiniPlayer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            modernMiniPlayer.heightAnchor.constraint(equalToConstant: 64),

            // Sidebar dim backdrop (for Portrait slide-over)
            sidebarDimView.topAnchor.constraint(equalTo: view.topAnchor),
            sidebarDimView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sidebarDimView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sidebarDimView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            // Sidebar
            sidebarView.topAnchor.constraint(equalTo: view.topAnchor),
            sidebarView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            sbLeading,
            sidebarView.widthAnchor.constraint(equalToConstant: 276),

            sidebarTitleLabel.topAnchor.constraint(equalTo: safe.topAnchor, constant: 18),
            sidebarTitleLabel.leadingAnchor.constraint(equalTo: sidebarView.leadingAnchor, constant: 24),
            sidebarTitleLabel.trailingAnchor.constraint(equalTo: sidebarView.trailingAnchor, constant: -16),

            sidebarTableView.topAnchor.constraint(equalTo: sidebarTitleLabel.bottomAnchor, constant: 8),
            sidebarTableView.leadingAnchor.constraint(equalTo: sidebarView.leadingAnchor),
            sidebarTableView.trailingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            sidebarTableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            dividerView.topAnchor.constraint(equalTo: sidebarView.topAnchor),
            dividerView.bottomAnchor.constraint(equalTo: sidebarView.bottomAnchor),
            dividerView.trailingAnchor.constraint(equalTo: sidebarView.trailingAnchor),
            dividerView.widthAnchor.constraint(equalToConstant: 0.5),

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
            cMiniWidth,

            classicVerticalDivider.trailingAnchor.constraint(equalTo: classicMiniPlayer.leadingAnchor),
            classicVerticalDivider.topAnchor.constraint(equalTo: classicBottomBar.topAnchor, constant: 8),
            classicVerticalDivider.bottomAnchor.constraint(equalTo: classicBottomBar.bottomAnchor, constant: -8),
            classicVerticalDivider.widthAnchor.constraint(equalToConstant: 0.5),

            classicTabStack.leadingAnchor.constraint(equalTo: classicBottomBar.leadingAnchor, constant: 6),
            classicTabStack.trailingAnchor.constraint(equalTo: classicVerticalDivider.leadingAnchor, constant: -6),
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
        let portrait = isPortrait

        view.backgroundColor = Theme.background
        contentContainer.backgroundColor = Theme.background
        sidebarView.backgroundColor = light ? UIColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1.0) : UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)
        sidebarTitleLabel.textColor = Theme.textPrimary
        dividerView.backgroundColor = Theme.separator

        if classic {
            sidebarView.isHidden = true
            sidebarDimView.isHidden = true
            isPortraitSidebarOpen = false
            sidebarLeadingConstraint?.constant = -276
            contentLeadingConstraint?.constant = 0
        } else if portrait {
            // Modern iPad Portrait: full-width content + slide-over sidebar via top-left `< BitChord` button
            sidebarView.isHidden = false
            contentLeadingConstraint?.constant = 0
            sidebarLeadingConstraint?.constant = isPortraitSidebarOpen ? 0 : -276
            sidebarDimView.isHidden = !isPortraitSidebarOpen
            sidebarDimView.alpha = isPortraitSidebarOpen ? 1 : 0
        } else {
            // Modern iPad Landscape: permanently pinned left sidebar
            sidebarView.isHidden = false
            sidebarDimView.isHidden = true
            isPortraitSidebarOpen = false
            sidebarLeadingConstraint?.constant = 0
            contentLeadingConstraint?.constant = 276
        }

        modernMiniPlayer.alpha = classic ? 0 : 1
        modernMiniPlayer.isUserInteractionEnabled = !classic
        classicBottomBar.isHidden = !classic
        contentBottomConstraint?.constant = classic ? -58 : 0
        classicMiniPlayerWidthConstraint?.constant = portrait ? 300 : 380

        classicBottomBar.backgroundColor = light ? UIColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1.0) : UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1.0)
        classicTopHairline.backgroundColor = Theme.separator
        classicVerticalDivider.backgroundColor = Theme.separator

        let showPortraitMenuBtn = (!classic && portrait)
        for nav in navControllers {
            nav.navigationBar.barStyle = light ? .default : .black
            nav.navigationBar.barTintColor = Theme.background
            nav.navigationBar.titleTextAttributes = [.foregroundColor: Theme.textPrimary]
            nav.navigationBar.largeTitleTextAttributes = [.foregroundColor: Theme.textPrimary]
            if let root = nav.viewControllers.first {
                if showPortraitMenuBtn {
                    let btn = UIBarButtonItem(
                        title: "‹ BitChord",
                        style: .plain,
                        target: self,
                        action: #selector(openPortraitSidebar)
                    )
                    btn.tintColor = Theme.accent
                    btn.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: 17, weight: .semibold)], for: .normal)
                    root.navigationItem.leftBarButtonItem = btn
                } else {
                    root.navigationItem.leftBarButtonItem = nil
                }
            }
        }

        if !classic && activeSideSheetVC != nil {
            dismissRightSidePlayerSheet()
        }

        updateClassicTabButtons()
        setNeedsStatusBarAppearanceUpdate()
        sidebarTableView.reloadData()
        view.layoutIfNeeded()
    }

    @objc private func openPortraitSidebar() {
        guard !isClassicLayout && isPortrait else { return }
        isPortraitSidebarOpen = true
        sidebarDimView.isHidden = false
        sidebarDimView.alpha = 0
        sidebarLeadingConstraint?.constant = 0
        UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseOut]) {
            self.sidebarDimView.alpha = 1
            self.view.layoutIfNeeded()
        }
    }

    @objc private func closePortraitSidebar() {
        guard isPortraitSidebarOpen else { return }
        isPortraitSidebarOpen = false
        sidebarLeadingConstraint?.constant = -276
        UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseIn], animations: {
            self.sidebarDimView.alpha = 0
            self.view.layoutIfNeeded()
        }) { _ in
            if !self.isPortraitSidebarOpen {
                self.sidebarDimView.isHidden = true
            }
        }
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
        let unselectedColor: UIColor = Theme.isLight ? UIColor(white: 0.54, alpha: 1.0) : UIColor(white: 0.56, alpha: 1.0)
        let iconStyle: IconFactory.StyleOverride = (LibraryStore.shared.playerStyle == .ios12) ? .classicIOS12 : .automatic
        let portrait = isPortrait

        for (i, btn) in classicTabButtons.enumerated() {
            let active = (i == activeTabIndex)
            let tint = active ? Theme.accent : unselectedColor
            let iconSize: CGFloat
            if portrait {
                // Portrait: centered symmetric icons without text labels or gaps
                iconSize = 22
                btn.setTitle(nil, for: .normal)
                btn.titleEdgeInsets = .zero
                btn.imageEdgeInsets = .zero
            } else {
                // Landscape: icon + title side by side
                iconSize = 19
                btn.setTitle(specs[i].0, for: .normal)
                btn.titleEdgeInsets = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 0)
                btn.imageEdgeInsets = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 4)
            }
            btn.setTitleColor(tint, for: .normal)
            btn.setImage(IconFactory.image(specs[i].1, size: iconSize, color: tint, style: iconStyle), for: .normal)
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
        if isPortraitSidebarOpen {
            closePortraitSidebar()
        }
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
            legacy13.onCustomInteractiveDrag = { [weak self] dy in
                guard let self = self else { return }
                let clamped = max(0, dy)
                let h = max(self.view.bounds.height, 400)
                let p = min(clamped / h, 1.0)
                self.sideSheetContainer.transform = CGAffineTransform(translationX: 0, y: clamped)
                self.sideSheetDimView.alpha = max(0, 1.0 - p * 1.2)
            }
            legacy13.onCustomInteractiveEnd = { [weak self] shouldDismiss, _ in
                guard let self = self else { return }
                if shouldDismiss {
                    self.dismissRightSidePlayerSheet()
                } else {
                    UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0.4, options: [.curveEaseOut]) {
                        self.sideSheetContainer.transform = .identity
                        self.sideSheetDimView.alpha = 1
                    }
                }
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
        let cell = tableView.dequeueReusableCell(withIdentifier: IPadSidebarCell.reuseId, for: indexPath) as! IPadSidebarCell

        if indexPath.section == 0 {
            let items: [(String, IconFactory.Name, Int)] = [
                (L10n.t("Listen Now", "Escuchar"), .heartFilled, 1),
                (L10n.t("Explore", "Explorar"), .musicNote, 2),
                (L10n.t("Search", "Buscar"), .search, 4),
                ("BitChord", .profile, 3)
            ]
            let item = items[indexPath.row]
            let isSelected = (item.2 == activeTabIndex)
            cell.configure(title: item.0, icon: item.1, selected: isSelected, accentTitle: false)
            return cell
        }

        if indexPath.section == 1 {
            switch indexPath.row {
            case 0:
                cell.configure(title: L10n.t("Recently Added", "Añadido recientemente"), icon: .library, selected: activeTabIndex == 0, accentTitle: false)
            case 1:
                cell.configure(title: L10n.t("Favorites", "Favoritos"), icon: .heartFilled, selected: false, accentTitle: false)
            default:
                cell.configure(title: L10n.t("Downloaded", "Descargadas"), icon: .download, selected: false, accentTitle: false)
            }
            return cell
        }

        let totalPlaylists = ytPlaylists.count + LibraryStore.shared.playlists.count
        if indexPath.row == totalPlaylists {
            cell.configure(title: L10n.t("New Playlist", "Nueva playlist"), icon: .plus, selected: false, accentTitle: true)
            return cell
        }

        if indexPath.row < ytPlaylists.count {
            let col = ytPlaylists[indexPath.row]
            cell.configurePlaylist(title: col.title, artworkURL: col.artworkURL)
        } else {
            let pl = LibraryStore.shared.playlists[indexPath.row - ytPlaylists.count]
            cell.configurePlaylist(title: pl.name, artworkURL: pl.tracks.first?.artworkURL)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return 44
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
            if isPortraitSidebarOpen { closePortraitSidebar() }
            return
        }

        let totalPlaylists = ytPlaylists.count + LibraryStore.shared.playlists.count
        if indexPath.row == totalPlaylists {
            if isPortraitSidebarOpen { closePortraitSidebar() }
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
        if isPortraitSidebarOpen { closePortraitSidebar() }
    }
}

/// Custom Apple Music iPadOS sidebar cell with centered icon column nicely padded inside the rounded red active pill.
private final class IPadSidebarCell: UITableViewCell {
    static let reuseId = "IPadSidebarCell"

    private let pillBg = UIView()
    private let iconView = UIImageView()
    private let titleLbl = UILabel()
    private var imageTask: URLSessionDataTask?
    private var iconWidthConstraint: NSLayoutConstraint?
    private var iconHeightConstraint: NSLayoutConstraint?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none

        pillBg.translatesAutoresizingMaskIntoConstraints = false
        pillBg.layer.cornerRadius = 10
        pillBg.layer.masksToBounds = true

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit

        titleLbl.translatesAutoresizingMaskIntoConstraints = false
        titleLbl.lineBreakMode = .byTruncatingTail

        contentView.addSubview(pillBg)
        pillBg.addSubview(iconView)
        pillBg.addSubview(titleLbl)

        let iw = iconView.widthAnchor.constraint(equalToConstant: 24)
        let ih = iconView.heightAnchor.constraint(equalToConstant: 22)
        iconWidthConstraint = iw
        iconHeightConstraint = ih

        NSLayoutConstraint.activate([
            pillBg.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2),
            pillBg.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -2),
            pillBg.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            pillBg.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),

            iconView.leadingAnchor.constraint(equalTo: pillBg.leadingAnchor, constant: 14),
            iconView.centerYAnchor.constraint(equalTo: pillBg.centerYAnchor),
            iw,
            ih,

            titleLbl.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            titleLbl.trailingAnchor.constraint(equalTo: pillBg.trailingAnchor, constant: -12),
            titleLbl.centerYAnchor.constraint(equalTo: pillBg.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageTask?.cancel()
        imageTask = nil
    }

    func configure(title: String, icon: IconFactory.Name, selected: Bool, accentTitle: Bool) {
        imageTask?.cancel()
        imageTask = nil
        iconWidthConstraint?.constant = 24
        iconHeightConstraint?.constant = 22
        iconView.contentMode = .scaleAspectFit
        iconView.layer.cornerRadius = 0
        iconView.layer.masksToBounds = false
        let tint: UIColor = selected ? .white : Theme.accent
        iconView.image = IconFactory.image(icon, size: 18, color: tint)
        iconView.tintColor = tint
        titleLbl.text = title
        titleLbl.font = UIFont.systemFont(ofSize: 16, weight: selected ? .semibold : .regular)
        titleLbl.textColor = selected ? .white : (accentTitle ? Theme.accent : Theme.textPrimary)
        pillBg.backgroundColor = selected ? Theme.accent : .clear
    }

    func configurePlaylist(title: String, artworkURL: URL?) {
        imageTask?.cancel()
        imageTask = nil
        iconWidthConstraint?.constant = 26
        iconHeightConstraint?.constant = 26
        iconView.contentMode = .scaleAspectFill
        iconView.layer.cornerRadius = 5
        iconView.layer.masksToBounds = true
        iconView.image = IconFactory.artworkPlaceholder
        if let url = artworkURL {
            imageTask = ImageLoader.shared.load(url) { [weak self] img in
                if let img = img {
                    self?.iconView.image = img
                }
            }
        }
        titleLbl.text = title
        titleLbl.font = UIFont.systemFont(ofSize: 15, weight: .regular)
        titleLbl.textColor = Theme.textPrimary
        pillBg.backgroundColor = .clear
    }
}
