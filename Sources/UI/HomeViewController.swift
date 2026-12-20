import UIKit

/// BitChord / Apple Music-style Home screen with mood chips, signed-in YouTube Music shelves,
/// horizontal square artwork carousels, and clean borderless dark sections (iOS 12+ iPhone & iPad).
final class HomeViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let refreshControl = UIRefreshControl()
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private let emptyLabel = UILabel()

    private let moodScrollView = UIScrollView()
    private let moodStack = UIStackView()
    private var moodButtons: [UIButton] = []
    private var selectedMoodIndex: Int = 0

    private var shelves: [HomeShelf] = []
    private var accountPlaylists: [MusicCollection] = []

    private var moods: [(en: String, es: String, query: String?)] {
        return [
            ("For You", "Para ti", nil),
            ("Relax", "Relax", "chill relaxing music"),
            ("Energize", "Energía", "upbeat energetic pop hits"),
            ("Workout", "Entreno", "workout gym music"),
            ("Focus", "Concentración", "deep focus instrumental study"),
            ("Party", "Fiesta", "party dance hits")
        ]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.t("Home", "Inicio")
        view.backgroundColor = Theme.background
        navigationController?.navigationBar.prefersLargeTitles = true

        setupMoodHeader()
        setupTable()
        NotificationCenter.default.addObserver(self, selector: #selector(reloadVisible), name: .libraryDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadVisible), name: .playerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(loadHome), name: .authStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleLanguageChanged), name: .languageDidChange, object: nil)
        loadHome()
    }

    private func setupMoodHeader() {
        let headerContainer = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 54))
        headerContainer.backgroundColor = Theme.background

        moodScrollView.translatesAutoresizingMaskIntoConstraints = false
        moodScrollView.showsHorizontalScrollIndicator = false
        moodScrollView.alwaysBounceHorizontal = true

        moodStack.translatesAutoresizingMaskIntoConstraints = false
        moodStack.axis = .horizontal
        moodStack.spacing = 10
        moodStack.alignment = .center

        moodScrollView.addSubview(moodStack)
        headerContainer.addSubview(moodScrollView)

        NSLayoutConstraint.activate([
            moodScrollView.topAnchor.constraint(equalTo: headerContainer.topAnchor),
            moodScrollView.bottomAnchor.constraint(equalTo: headerContainer.bottomAnchor),
            moodScrollView.leadingAnchor.constraint(equalTo: headerContainer.leadingAnchor),
            moodScrollView.trailingAnchor.constraint(equalTo: headerContainer.trailingAnchor),

            moodStack.topAnchor.constraint(equalTo: moodScrollView.topAnchor, constant: 8),
            moodStack.bottomAnchor.constraint(equalTo: moodScrollView.bottomAnchor, constant: -8),
            moodStack.leadingAnchor.constraint(equalTo: moodScrollView.leadingAnchor, constant: 16),
            moodStack.trailingAnchor.constraint(equalTo: moodScrollView.trailingAnchor, constant: -16),
            moodStack.heightAnchor.constraint(equalToConstant: 36)
        ])

        rebuildMoodButtons()
        tableView.tableHeaderView = headerContainer
    }

    private func rebuildMoodButtons() {
        for v in moodStack.arrangedSubviews {
            moodStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        moodButtons = []
        for (idx, m) in moods.enumerated() {
            let btn = UIButton(type: .system)
            btn.setTitle(L10n.isSpanish ? m.es : m.en, for: .normal)
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
            btn.layer.cornerRadius = 17
            btn.contentEdgeInsets = UIEdgeInsets(top: 7, left: 16, bottom: 7, right: 16)
            btn.tag = idx
            btn.addTarget(self, action: #selector(handleMoodTap(_:)), for: .touchUpInside)
            moodStack.addArrangedSubview(btn)
            moodButtons.append(btn)
        }
        styleMoodButtons()
    }

    private func styleMoodButtons() {
        for (idx, btn) in moodButtons.enumerated() {
            let active = (idx == selectedMoodIndex)
            btn.backgroundColor = active ? UIColor.white : Theme.surface
            btn.setTitleColor(active ? UIColor.black : Theme.textPrimary, for: .normal)
        }
    }

    @objc private func handleMoodTap(_ sender: UIButton) {
        selectedMoodIndex = sender.tag
        styleMoodButtons()
        UIView.animate(withDuration: 0.10, animations: {
            sender.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        }) { _ in
            UIView.animate(withDuration: 0.25) { sender.transform = .identity }
        }

        let mood = moods[selectedMoodIndex]
        if let query = mood.query {
            spinner.startAnimating()
            InnerTubeClient.shared.search(query: query, filter: .all) { [weak self] results, _ in
                guard let self = self else { return }
                self.spinner.stopAnimating()
                var filtered: [HomeShelf] = []
                if !results.tracks.isEmpty {
                    filtered.append(HomeShelf(title: L10n.isSpanish ? mood.es : mood.en, tracks: results.tracks, collections: []))
                }
                if !results.collections.isEmpty {
                    filtered.append(HomeShelf(title: L10n.t("Playlists & Albums", "Playlists y Álbumes"), tracks: [], collections: results.collections))
                }
                self.shelves = filtered
                self.tableView.reloadData()
            }
        } else {
            loadHome()
        }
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
        title = L10n.t("Home", "Inicio")
        emptyLabel.text = L10n.t("Pull down to load recommendations or use Search.", "Desliza hacia abajo para cargar recomendaciones o usa Buscar.")
        rebuildMoodButtons()
        tableView.reloadData()
    }

    @objc private func reloadVisible() {
        tableView.reloadData()
    }

    @objc private func loadHome() {
        if shelves.isEmpty {
            spinner.startAnimating()
        }

        let group = DispatchGroup()

        group.enter()
        InnerTubeClient.shared.fetchHome { [weak self] fetched, _ in
            self?.shelves = fetched
            group.leave()
        }

        if AuthStore.shared.isSignedIn {
            group.enter()
            InnerTubeClient.shared.fetchAccountPlaylists { [weak self] cols in
                self?.accountPlaylists = cols
                group.leave()
            }
        } else {
            accountPlaylists = []
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            self.refreshControl.endRefreshing()
            self.emptyLabel.isHidden = !self.shelves.isEmpty || !self.accountPlaylists.isEmpty || !LibraryStore.shared.recentlyPlayed.isEmpty
            self.tableView.reloadData()
        }
    }

    // MARK: - Sections Model

    private enum HomeSection {
        case recentCarousel([Track])
        case accountPlaylists([MusicCollection])
        case remoteShelf(HomeShelf)
    }

    private var sections: [HomeSection] {
        var list: [HomeSection] = []
        if !LibraryStore.shared.recentlyPlayed.isEmpty {
            list.append(.recentCarousel(Array(LibraryStore.shared.recentlyPlayed.prefix(12))))
        }
        if !accountPlaylists.isEmpty {
            list.append(.accountPlaylists(accountPlaylists))
        }
        for shelf in shelves {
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
        case .recentCarousel:
            label.text = L10n.t("Listen Again", "Volver a escuchar")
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
        case .recentCarousel: return 1
        case .accountPlaylists: return 1
        case .remoteShelf(let shelf):
            if !shelf.collections.isEmpty && shelf.tracks.isEmpty {
                return 1
            }
            return min(shelf.tracks.count, 5) + (shelf.collections.isEmpty ? 0 : 1)
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch sections[indexPath.section] {
        case .recentCarousel(let tracks):
            let cell = tableView.dequeueReusableCell(withIdentifier: TrackCarouselTableCell.reuseId, for: indexPath) as! TrackCarouselTableCell
            cell.configure(with: tracks) { idx in
                AudioPlayerManager.shared.play(track: tracks[idx], queue: tracks, startIndex: idx)
            }
            return cell

        case .accountPlaylists(let cols):
            let cell = tableView.dequeueReusableCell(withIdentifier: CollectionShelfTableCell.reuseId, for: indexPath) as! CollectionShelfTableCell
            cell.configure(with: cols) { [weak self] col in
                let detail = CollectionDetailViewController(collection: col)
                self?.navigationController?.pushViewController(detail, animated: true)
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
                let detail = CollectionDetailViewController(collection: col)
                self?.navigationController?.pushViewController(detail, animated: true)
            }
            return cell
        }
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let cardHeight: CGFloat = isPad ? 236 : 210
        switch sections[indexPath.section] {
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
        imageView.image = IconFactory.image(.musicNote, size: 28, color: Theme.textTertiary)
    }

    func configure(title: String, subtitle: String, artworkURL: URL?) {
        titleLabel.text = title
        subtitleLabel.text = subtitle
        imageView.image = IconFactory.image(.musicNote, size: 28, color: Theme.textTertiary)
        task = ImageLoader.shared.load(artworkURL) { [weak self] img in
            if let img = img { self?.imageView.image = img }
        }
    }
}
