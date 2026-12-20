import UIKit

final class HomeViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)
    private let refreshControl = UIRefreshControl()
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private let emptyLabel = UILabel()

    private var shelves: [HomeShelf] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.t("Home", "Inicio")
        view.backgroundColor = Theme.background
        navigationController?.navigationBar.prefersLargeTitles = true

        setupTable()
        NotificationCenter.default.addObserver(self, selector: #selector(reloadVisible), name: .libraryDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadVisible), name: .playerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(loadHome), name: .authStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadVisible), name: .languageDidChange, object: nil)
        loadHome()
    }

    private func setupTable() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)
        tableView.register(TrackTableViewCell.self, forCellReuseIdentifier: TrackTableViewCell.reuseId)
        tableView.register(CollectionShelfTableCell.self, forCellReuseIdentifier: CollectionShelfTableCell.reuseId)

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
        emptyLabel.text = "Pull down to load recommendations or use Search."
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

    @objc private func reloadVisible() {
        title = L10n.t("Home", "Inicio")
        emptyLabel.text = L10n.t("Pull down to load recommendations or use Search.", "Desliza hacia abajo para cargar recomendaciones o usa Buscar.")
        tableView.reloadData()
    }

    @objc private func loadHome() {
        if shelves.isEmpty {
            spinner.startAnimating()
        }
        InnerTubeClient.shared.fetchHome { [weak self] fetched, _ in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            self.refreshControl.endRefreshing()
            self.shelves = fetched
            self.emptyLabel.isHidden = !fetched.isEmpty || !LibraryStore.shared.recentlyPlayed.isEmpty
            self.tableView.reloadData()
        }
    }

    private var hasRecentSection: Bool {
        return !LibraryStore.shared.recentlyPlayed.isEmpty
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return (hasRecentSection ? 1 : 0) + shelves.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if hasRecentSection && section == 0 {
            return L10n.t("Recently Played", "Escuchado recientemente")
        }
        let idx = hasRecentSection ? section - 1 : section
        return shelves[idx].title
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.textColor = Theme.textPrimary
            header.textLabel?.font = UIFont.systemFont(ofSize: 18, weight: .bold)
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if hasRecentSection && section == 0 {
            return min(LibraryStore.shared.recentlyPlayed.count, 5)
        }
        let shelf = shelves[hasRecentSection ? section - 1 : section]
        if !shelf.collections.isEmpty && shelf.tracks.isEmpty {
            return 1
        }
        return min(shelf.tracks.count, 6) + (shelf.collections.isEmpty ? 0 : 1)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if hasRecentSection && indexPath.section == 0 {
            let tracks = LibraryStore.shared.recentlyPlayed
            let track = tracks[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: TrackTableViewCell.reuseId, for: indexPath) as! TrackTableViewCell
            cell.configure(with: track, isActive: AudioPlayerManager.shared.currentTrack?.id == track.id) { [weak self] in
                guard let self = self else { return }
                TrackMenuHelper.presentMenu(for: track, from: self)
            }
            return cell
        }

        let shelf = shelves[hasRecentSection ? indexPath.section - 1 : indexPath.section]
        let trackCount = min(shelf.tracks.count, 6)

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

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if hasRecentSection && indexPath.section == 0 { return 64 }
        let shelf = shelves[hasRecentSection ? indexPath.section - 1 : indexPath.section]
        let trackCount = min(shelf.tracks.count, 6)
        return indexPath.row < trackCount ? 64 : 196
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if hasRecentSection && indexPath.section == 0 {
            let tracks = LibraryStore.shared.recentlyPlayed
            AudioPlayerManager.shared.play(track: tracks[indexPath.row], queue: tracks, startIndex: indexPath.row)
            return
        }
        let shelf = shelves[hasRecentSection ? indexPath.section - 1 : indexPath.section]
        let trackCount = min(shelf.tracks.count, 6)
        if indexPath.row < trackCount {
            AudioPlayerManager.shared.play(track: shelf.tracks[indexPath.row], queue: shelf.tracks, startIndex: indexPath.row)
        }
    }
}

// MARK: - Horizontal Collection Shelf Cell

private final class CollectionShelfTableCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegate {
    static let reuseId = "CollectionShelfTableCell"

    private let collectionView: UICollectionView
    private var items: [MusicCollection] = []
    private var onSelect: ((MusicCollection) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: 138, height: 184)
        layout.minimumLineSpacing = 12
        layout.sectionInset = UIEdgeInsets(top: 6, left: 16, bottom: 6, right: 16)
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
        collectionView.register(CollectionCardCell.self, forCellWithReuseIdentifier: CollectionCardCell.reuseId)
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
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: CollectionCardCell.reuseId, for: indexPath) as! CollectionCardCell
        cell.configure(with: items[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(items[indexPath.item])
    }
}

private final class CollectionCardCell: UICollectionViewCell {
    static let reuseId = "CollectionCardCell"

    private let imageView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private var task: URLSessionDataTask?

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 10
        imageView.backgroundColor = Theme.surface

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = UIFont.systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.textColor = Theme.textSecondary

        contentView.addSubview(imageView)
        contentView.addSubview(titleLabel)
        contentView.addSubview(subtitleLabel)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            imageView.heightAnchor.constraint(equalToConstant: 138),

            titleLabel.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: 6),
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

    func configure(with col: MusicCollection) {
        titleLabel.text = col.title
        subtitleLabel.text = col.subtitle
        imageView.image = IconFactory.image(.musicNote, size: 28, color: Theme.textTertiary)
        task = ImageLoader.shared.load(col.artworkURL) { [weak self] img in
            if let img = img { self?.imageView.image = img }
        }
    }
}
