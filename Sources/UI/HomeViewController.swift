import UIKit

/// BitChord / Apple Music-style Home screen with mood chips, signed-in YouTube Music shelves,
/// horizontal square artwork carousels, and clean borderless dark sections (iOS 12+ iPhone & iPad).
final class HomeViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let isExplore: Bool
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let refreshControl = UIRefreshControl()
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private let emptyLabel = UILabel()
    private let profileAvatarButton = UIButton(type: .custom)

    private var shelves: [HomeShelf] = []
    private var moodShelves: [HomeShelf] = []
    private var accountPlaylists: [MusicCollection] = []
    private var accountHistory: [Track] = []
    private var youtubeProfiles: [YouTubeProfile] = []

    init(isExplore: Bool = false) {
        self.isExplore = isExplore
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        self.isExplore = false
        super.init(coder: coder)
    }

    private var moods: [(en: String, es: String, query: String)] {
        return [
            ("Relax", "Relax", "chill relaxing music"),
            ("Energize", "Energía", "upbeat energetic pop hits"),
            ("Focus", "Concentración", "deep focus instrumental study")
        ]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = isExplore ? L10n.t("Explore", "Explorar") : L10n.t("For You", "Para ti")
        view.backgroundColor = Theme.background
        navigationController?.navigationBar.prefersLargeTitles = true

        if !isExplore {
            setupProfileAvatarButton()
        }
        setupTable()
        NotificationCenter.default.addObserver(self, selector: #selector(reloadVisible), name: .libraryDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadVisible), name: .playerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(loadHome), name: .authStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleLanguageChanged), name: .languageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: .themeDidChange, object: nil)
        loadHome()
    }

    private func setupProfileAvatarButton() {
        profileAvatarButton.frame = CGRect(x: 0, y: 0, width: 34, height: 34)
        profileAvatarButton.layer.cornerRadius = 17
        profileAvatarButton.clipsToBounds = true
        profileAvatarButton.imageView?.contentMode = .scaleAspectFill
        profileAvatarButton.backgroundColor = Theme.surface
        profileAvatarButton.tintColor = Theme.accent
        profileAvatarButton.setImage(IconFactory.image(.profile, size: 30, color: Theme.accent), for: .normal)
        profileAvatarButton.addTarget(self, action: #selector(handleProfileAvatarTap), for: .touchUpInside)

        let container = UIView(frame: CGRect(x: 0, y: 0, width: 34, height: 34))
        container.addSubview(profileAvatarButton)
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: container)
        refreshProfileAvatar()
    }

    private func refreshProfileAvatar() {
        guard !isExplore else { return }
        if let avatarStr = AuthStore.shared.session?.accountAvatarURL,
           let url = ArtworkURLUpgrader.upgrade(avatarStr, size: 200) {
            ImageLoader.shared.load(url) { [weak self] img in
                if let img = img {
                    self?.profileAvatarButton.setImage(img.withRenderingMode(.alwaysOriginal), for: .normal)
                }
            }
        } else {
            profileAvatarButton.setImage(IconFactory.image(.profile, size: 30, color: Theme.accent), for: .normal)
        }
    }

    @objc private func handleProfileAvatarTap() {
        if !AuthStore.shared.isSignedIn {
            let loginVC = YouTubeLoginViewController()
            let nav = UINavigationController(rootViewController: loginVC)
            nav.modalPresentationStyle = .fullScreen
            present(nav, animated: true)
            return
        }

        if youtubeProfiles.isEmpty {
            InnerTubeClient.shared.fetchYouTubeProfiles { [weak self] profiles in
                self?.youtubeProfiles = profiles
                self?.refreshProfileAvatar()
                self?.presentProfileSwitcher(profiles: profiles)
            }
        } else {
            presentProfileSwitcher(profiles: youtubeProfiles)
        }
    }

    private func presentProfileSwitcher(profiles: [YouTubeProfile]) {
        let currentName = AuthStore.shared.session?.accountName ?? "YouTube Music"
        let sheet = UIAlertController(
            title: L10n.t("YouTube Profile", "Perfil de YouTube"),
            message: L10n.t("Active: \(currentName)", "Activo: \(currentName)"),
            preferredStyle: .actionSheet
        )

        let activePageId = AuthStore.shared.session?.pageId
        let activeSyncId = AuthStore.shared.session?.dataSyncId

        for prof in profiles {
            let isCurrent: Bool
            if let pid = activePageId, !pid.isEmpty {
                isCurrent = (prof.pageId == pid)
            } else if let dsid = activeSyncId, !dsid.isEmpty {
                isCurrent = (prof.dataSyncId == dsid)
            } else {
                isCurrent = !prof.isBrandAccount
            }
            let handleSuffix = (prof.handle?.isEmpty == false) ? " (\(prof.handle!))" : ""
            let label = (isCurrent ? "✓ " : "") + prof.name + handleSuffix
            sheet.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
                AuthStore.shared.switchProfile(prof)
                self?.refreshProfileAvatar()
            })
        }

        sheet.addAction(UIAlertAction(title: L10n.t("Switch Google Account...", "Cambiar cuenta de Google..."), style: .default) { [weak self] _ in
            let loginVC = YouTubeLoginViewController()
            let nav = UINavigationController(rootViewController: loginVC)
            nav.modalPresentationStyle = .fullScreen
            self?.present(nav, animated: true)
        })
        sheet.addAction(UIAlertAction(title: L10n.t("Sign Out", "Cerrar sesión"), style: .destructive) { _ in
            AuthStore.shared.signOut()
        })
        sheet.addAction(UIAlertAction(title: L10n.t("Cancel", "Cancelar"), style: .cancel))

        if let pop = sheet.popoverPresentationController {
            pop.sourceView = profileAvatarButton
            pop.sourceRect = profileAvatarButton.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func applyTheme() {
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        profileAvatarButton.backgroundColor = Theme.surface
        tableView.reloadData()
    }

    private func setupTable() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorStyle = .none
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 100, right: 0)
        tableView.tableFooterView = UIView()
        tableView.register(TrackTableViewCell.self, forCellReuseIdentifier: TrackTableViewCell.reuseId)
        tableView.register(CollectionShelfTableCell.self, forCellReuseIdentifier: CollectionShelfTableCell.reuseId)
        tableView.register(TrackCarouselTableCell.self, forCellReuseIdentifier: TrackCarouselTableCell.reuseId)
        tableView.register(HeroTopPicksTableCell.self, forCellReuseIdentifier: HeroTopPicksTableCell.reuseId)

        refreshControl.tintColor = Theme.accent
        refreshControl.addTarget(self, action: #selector(loadHome), for: .valueChanged)
        tableView.refreshControl = refreshControl

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true

        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        emptyLabel.textColor = Theme.textSecondary
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.text = L10n.t("Pull down to load recommendations or use Search.", "Desliza hacia abajo para cargar recomendaciones o usa Buscar.")
        emptyLabel.isHidden = true

        view.addSubview(tableView)
        view.addSubview(spinner)
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28)
        ])
    }

    @objc private func handleLanguageChanged() {
        title = isExplore ? L10n.t("Explore", "Explorar") : L10n.t("For You", "Para ti")
        emptyLabel.text = L10n.t("Pull down to load recommendations or use Search.", "Desliza hacia abajo para cargar recomendaciones o usa Buscar.")
        tableView.reloadData()
    }

    @objc private func reloadVisible() {
        tableView.reloadData()
    }

    @objc private func loadHome() {
        if shelves.isEmpty {
            spinner.startAnimating()
        }

        if isExplore {
            // Global unpersonalized Explore feed (no account cookies, no personal playlists/history)
            InnerTubeClient.shared.fetchExplore { [weak self] fetched, _ in
                guard let self = self else { return }
                self.shelves = fetched
                self.accountPlaylists = []
                self.accountHistory = []
                self.spinner.stopAnimating()
                self.refreshControl.endRefreshing()
                self.emptyLabel.isHidden = !self.shelves.isEmpty
                self.tableView.reloadData()
                self.loadMoodShelvesIfNeeded()
            }
            return
        }

        refreshProfileAvatar()
        let group = DispatchGroup()

        group.enter()
        InnerTubeClient.shared.fetchHome { [weak self] fetched, _ in
            self?.shelves = fetched
            group.leave()
        }

        if AuthStore.shared.isSignedIn {
            group.enter()
            InnerTubeClient.shared.fetchAccountLibrary { [weak self] lib in
                self?.accountPlaylists = lib.playlists
                self?.accountHistory = lib.history
                group.leave()
            }
            InnerTubeClient.shared.fetchYouTubeProfiles { [weak self] profiles in
                self?.youtubeProfiles = profiles
                self?.refreshProfileAvatar()
            }
        } else {
            accountPlaylists = []
            accountHistory = []
            youtubeProfiles = []
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            self.refreshControl.endRefreshing()
            self.emptyLabel.isHidden = !self.shelves.isEmpty || !self.accountPlaylists.isEmpty || !LibraryStore.shared.recentlyPlayed.isEmpty
            self.tableView.reloadData()
            self.loadMoodShelvesIfNeeded()
        }
    }

    private func loadMoodShelvesIfNeeded() {
        guard moodShelves.isEmpty else { return }
        let moodGroup = DispatchGroup()
        var loaded: [(Int, HomeShelf)] = []
        for (idx, mood) in moods.enumerated() {
            moodGroup.enter()
            InnerTubeClient.shared.search(query: mood.query, filter: .all) { results, _ in
                let cols = results.collections.filter { $0.kind != .artist }
                if !cols.isEmpty {
                    loaded.append((idx, HomeShelf(title: L10n.isSpanish ? mood.es : mood.en, tracks: [], collections: Array(cols.prefix(10)))))
                } else if !results.tracks.isEmpty {
                    loaded.append((idx, HomeShelf(title: L10n.isSpanish ? mood.es : mood.en, tracks: Array(results.tracks.prefix(10)), collections: [])))
                }
                moodGroup.leave()
            }
        }
        moodGroup.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.moodShelves = loaded.sorted { $0.0 < $1.0 }.map { $0.1 }
            self.tableView.reloadData()
        }
    }

    // MARK: - Sections Model

    private enum HomeSection {
        case topPicksHero([MusicCollection])
        case recentCarousel([Track])
        case accountPlaylists([MusicCollection])
        case remoteShelf(HomeShelf)
    }

    private var sections: [HomeSection] {
        var list: [HomeSection] = []
        if isExplore {
            if let firstCols = shelves.first(where: { !$0.collections.isEmpty })?.collections, !firstCols.isEmpty {
                list.append(.topPicksHero(Array(firstCols.prefix(10))))
            }
            for shelf in shelves {
                list.append(.remoteShelf(shelf))
            }
            for shelf in moodShelves {
                list.append(.remoteShelf(shelf))
            }
            return list
        }

        let heroCandidates = !accountPlaylists.isEmpty ? accountPlaylists : (shelves.first(where: { !$0.collections.isEmpty })?.collections ?? [])
        if !heroCandidates.isEmpty {
            list.append(.topPicksHero(Array(heroCandidates.prefix(10))))
        }
        let combinedRecent = !accountHistory.isEmpty ? accountHistory : LibraryStore.shared.recentlyPlayed
        if !combinedRecent.isEmpty {
            list.append(.recentCarousel(Array(combinedRecent.prefix(12))))
        }
        if !accountPlaylists.isEmpty {
            list.append(.accountPlaylists(accountPlaylists))
        }
        for shelf in shelves {
            list.append(.remoteShelf(shelf))
        }
        for shelf in moodShelves {
            list.append(.remoteShelf(shelf))
        }
        return list
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return sections.count
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let container = UIView()
        container.backgroundColor = Theme.background

        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = UIFont.systemFont(ofSize: 21, weight: .bold)
        label.textColor = Theme.textPrimary

        switch sections[section] {
        case .topPicksHero:
            label.text = L10n.t("Top Picks", "Selección destacada")
        case .recentCarousel:
            label.text = L10n.t("Recently Played", "Escuchado recientemente")
        case .accountPlaylists:
            label.text = L10n.t("Your YouTube Music", "Tu YouTube Music")
        case .remoteShelf(let shelf):
            label.text = shelf.title
        }

        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 14)
        ])
        return container
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return 46
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch sections[section] {
        case .topPicksHero: return 1
        case .recentCarousel: return 1
        case .accountPlaylists: return 1
        case .remoteShelf(let shelf):
            if !shelf.collections.isEmpty && shelf.tracks.isEmpty {
                return 1
            }
            return min(shelf.tracks.count, 5) + (shelf.collections.isEmpty ? 0 : 1)
        }
    }

    private func openCollection(_ col: MusicCollection) {
        if col.kind == .artist || col.id.hasPrefix("UC") {
            let vc = ArtistDetailViewController(browseId: col.id, name: col.title, artworkURL: col.artworkURL)
            navigationController?.pushViewController(vc, animated: true)
        } else {
            let detail = CollectionDetailViewController(collection: col)
            navigationController?.pushViewController(detail, animated: true)
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch sections[indexPath.section] {
        case .topPicksHero(let cols):
            let cell = tableView.dequeueReusableCell(withIdentifier: HeroTopPicksTableCell.reuseId, for: indexPath) as! HeroTopPicksTableCell
            cell.configure(with: cols) { [weak self] col in
                self?.openCollection(col)
            }
            return cell

        case .recentCarousel(let tracks):
            let cell = tableView.dequeueReusableCell(withIdentifier: TrackCarouselTableCell.reuseId, for: indexPath) as! TrackCarouselTableCell
            cell.configure(with: tracks) { idx in
                AudioPlayerManager.shared.play(track: tracks[idx], queue: tracks, startIndex: idx)
            }
            return cell

        case .accountPlaylists(let cols):
            let cell = tableView.dequeueReusableCell(withIdentifier: CollectionShelfTableCell.reuseId, for: indexPath) as! CollectionShelfTableCell
            cell.configure(with: cols) { [weak self] col in
                self?.openCollection(col)
            }
            return cell

        case .remoteShelf(let shelf):
            let trackCount = min(shelf.tracks.count, 5)
            if indexPath.row < trackCount {
                let track = shelf.tracks[indexPath.row]
                let cell = tableView.dequeueReusableCell(withIdentifier: TrackTableViewCell.reuseId, for: indexPath) as! TrackTableViewCell
                cell.configure(with: track, isActive: AudioPlayerManager.shared.currentTrack?.id == track.id) { [weak self] in
                    guard let self = self else { return }
                    TrackMenuHelper.presentMenu(for: track, from: self)
                }
                return cell
            }
            let cell = tableView.dequeueReusableCell(withIdentifier: CollectionShelfTableCell.reuseId, for: indexPath) as! CollectionShelfTableCell
            cell.configure(with: shelf.collections) { [weak self] col in
                self?.openCollection(col)
            }
            return cell
        }
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let cardHeight: CGFloat = isPad ? 236 : 210
        let heroHeight: CGFloat = isPad ? 330 : 284
        switch sections[indexPath.section] {
        case .topPicksHero: return heroHeight
        case .recentCarousel: return cardHeight
        case .accountPlaylists: return cardHeight
        case .remoteShelf(let shelf):
            let trackCount = min(shelf.tracks.count, 5)
            return indexPath.row < trackCount ? 64 : cardHeight
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if case .remoteShelf(let shelf) = sections[indexPath.section] {
            let trackCount = min(shelf.tracks.count, 5)
            if indexPath.row < trackCount {
                AudioPlayerManager.shared.play(track: shelf.tracks[indexPath.row], queue: shelf.tracks, startIndex: indexPath.row)
            }
        }
    }
}

// MARK: - Apple Music "Top Picks" Tall Hero Cards

private final class HeroTopPicksTableCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegate {
    static let reuseId = "HeroTopPicksTableCell"

    private let collectionView: UICollectionView
    private var items: [MusicCollection] = []
    private var onSelect: ((MusicCollection) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = isPad ? CGSize(width: 248, height: 314) : CGSize(width: 214, height: 270)
        layout.minimumLineSpacing = 14
        layout.sectionInset = UIEdgeInsets(top: 4, left: 16, bottom: 8, right: 16)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none

        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(HeroCardCell.self, forCellWithReuseIdentifier: HeroCardCell.reuseId)
        contentView.addSubview(collectionView)

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: contentView.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(with collections: [MusicCollection], onSelect: @escaping (MusicCollection) -> Void) {
        self.items = collections
        self.onSelect = onSelect
        collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: HeroCardCell.reuseId, for: indexPath) as! HeroCardCell
        cell.configure(with: items[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(items[indexPath.item])
    }
}

private final class HeroCardCell: UICollectionViewCell {
    static let reuseId = "HeroCardCell"

    private let imageView = UIImageView()
    private let captionBlur = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private var task: URLSessionDataTask?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 14
        contentView.clipsToBounds = true
        contentView.backgroundColor = Theme.surface

        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true

        captionBlur.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 15, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        subtitleLabel.textColor = UIColor(white: 1.0, alpha: 0.78)
        subtitleLabel.textAlignment = .center

        contentView.addSubview(imageView)
        contentView.addSubview(captionBlur)
        captionBlur.contentView.addSubview(titleLabel)
        captionBlur.contentView.addSubview(subtitleLabel)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            captionBlur.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            captionBlur.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            captionBlur.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            captionBlur.heightAnchor.constraint(equalToConstant: 62),

            titleLabel.topAnchor.constraint(equalTo: captionBlur.contentView.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: captionBlur.contentView.leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: captionBlur.contentView.trailingAnchor, constant: -12),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        imageView.image = IconFactory.artworkPlaceholder
    }

    func configure(with col: MusicCollection) {
        titleLabel.text = col.title
        subtitleLabel.text = col.subtitle
        imageView.image = IconFactory.artworkPlaceholder
        task = ImageLoader.shared.load(col.artworkURL) { [weak self] img in
            if let img = img { self?.imageView.image = img }
        }
    }
}

// MARK: - Horizontal Track Carousel (Apple Music "Listen Again" Square Cards)

private final class TrackCarouselTableCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegate {
    static let reuseId = "TrackCarouselTableCell"

    private let collectionView: UICollectionView
    private var tracks: [Track] = []
    private var onSelect: ((Int) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let w: CGFloat = isPad ? 180 : 154
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: w, height: w + 48)
        layout.minimumLineSpacing = 14
        layout.sectionInset = UIEdgeInsets(top: 4, left: 16, bottom: 8, right: 16)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none

        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(SquareArtworkCardCell.self, forCellWithReuseIdentifier: SquareArtworkCardCell.reuseId)
        contentView.addSubview(collectionView)

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: contentView.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(with tracks: [Track], onSelect: @escaping (Int) -> Void) {
        self.tracks = tracks
        self.onSelect = onSelect
        collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return tracks.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: SquareArtworkCardCell.reuseId, for: indexPath) as! SquareArtworkCardCell
        let t = tracks[indexPath.item]
        cell.configure(title: t.title, subtitle: t.artist, artworkURL: t.highResArtworkURL ?? t.artworkURL)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(indexPath.item)
    }
}

// MARK: - Horizontal Collection Shelf Cell (BitChord / Apple Music Cards)

private final class CollectionShelfTableCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegate {
    static let reuseId = "CollectionShelfTableCell"

    private let collectionView: UICollectionView
    private var items: [MusicCollection] = []
    private var onSelect: ((MusicCollection) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let w: CGFloat = isPad ? 180 : 154
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: w, height: w + 48)
        layout.minimumLineSpacing = 14
        layout.sectionInset = UIEdgeInsets(top: 4, left: 16, bottom: 8, right: 16)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none

        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(SquareArtworkCardCell.self, forCellWithReuseIdentifier: SquareArtworkCardCell.reuseId)
        contentView.addSubview(collectionView)

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: contentView.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(with collections: [MusicCollection], onSelect: @escaping (MusicCollection) -> Void) {
        self.items = collections
        self.onSelect = onSelect
        collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: SquareArtworkCardCell.reuseId, for: indexPath) as! SquareArtworkCardCell
        let c = items[indexPath.item]
        cell.configure(title: c.title, subtitle: c.subtitle, artworkURL: c.artworkURL)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(items[indexPath.item])
    }
}

private final class SquareArtworkCardCell: UICollectionViewCell {
    static let reuseId = "SquareArtworkCardCell"

    private let imageView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private var task: URLSessionDataTask?

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 12
        imageView.backgroundColor = Theme.surface

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = UIFont.systemFont(ofSize: 12, weight: .regular)
        subtitleLabel.textColor = Theme.textSecondary

        contentView.addSubview(imageView)
        contentView.addSubview(titleLabel)
        contentView.addSubview(subtitleLabel)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor),

            titleLabel.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        imageView.image = IconFactory.artworkPlaceholder
    }

    func configure(title: String, subtitle: String, artworkURL: URL?) {
        titleLabel.text = title
        titleLabel.textColor = Theme.textPrimary
        subtitleLabel.text = subtitle
        subtitleLabel.textColor = Theme.textSecondary
        imageView.backgroundColor = Theme.surface
        imageView.image = IconFactory.artworkPlaceholder
        task = ImageLoader.shared.load(artworkURL) { [weak self] img in
            if let img = img { self?.imageView.image = img }
        }
    }
}
