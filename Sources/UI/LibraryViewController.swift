import UIKit

/// Classic Apple Music iOS 12 / 13 clean Library screen:
/// - Clean white/black `.plain` list of red category links (Playlists, Artists, Albums, Songs, History, Downloaded)
/// - Followed by a bold "Recently Added" 2-column square cover-art grid (3-4 columns on iPad).
final class LibraryViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let refreshControl = UIRefreshControl()
    private var accountLibrary = AccountLibraryData(playlists: [], albums: [], artists: [], likedSongs: [], history: [])

    private enum CategoryRow: Int, CaseIterable {
        case playlists
        case artists
        case albums
        case songs
        case history
        case downloaded

        var title: String {
            switch self {
            case .playlists: return L10n.t("Playlists", "Listas")
            case .artists: return L10n.t("Artists", "Artistas")
            case .albums: return L10n.t("Albums", "Álbumes")
            case .songs: return L10n.t("Songs", "Canciones")
            case .history: return L10n.t("History", "Historial")
            case .downloaded: return L10n.t("Downloaded", "Descargadas")
            }
        }
    }

    private enum RecentItem {
        case collection(MusicCollection)
        case track(Track)

        var title: String {
            switch self {
            case .collection(let c): return c.title
            case .track(let t): return t.title
            }
        }

        var subtitle: String {
            switch self {
            case .collection(let c): return c.subtitle
            case .track(let t): return t.artist
            }
        }

        var artworkURL: URL? {
            switch self {
            case .collection(let c): return c.artworkURL
            case .track(let t): return t.highResArtworkURL ?? t.artworkURL
            }
        }
    }

    private var recentItems: [RecentItem] {
        var items: [RecentItem] = []
        var seenIDs = Set<String>()
        for alb in accountLibrary.albums.prefix(6) {
            if seenIDs.insert("c:\(alb.id)").inserted { items.append(.collection(alb)) }
        }
        for pl in accountLibrary.playlists.prefix(6) {
            if seenIDs.insert("c:\(pl.id)").inserted { items.append(.collection(pl)) }
        }
        for tr in LibraryStore.shared.recentlyPlayed.prefix(12) {
            if seenIDs.insert("t:\(tr.id)").inserted { items.append(.track(tr)) }
        }
        for tr in accountLibrary.likedSongs.prefix(8) {
            if seenIDs.insert("t:\(tr.id)").inserted { items.append(.track(tr)) }
        }
        return Array(items.prefix(16))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.t("Library", "Biblioteca")
        view.backgroundColor = Theme.background
        navigationController?.navigationBar.prefersLargeTitles = true

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: IconFactory.image(.plus, size: 22, color: Theme.accent),
            style: .plain,
            target: self,
            action: #selector(handleCreatePlaylist)
        )

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 0)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 96, right: 0)
        tableView.tableFooterView = UIView()
        tableView.register(LibraryRecentGridTableCell.self, forCellReuseIdentifier: LibraryRecentGridTableCell.reuseId)

        refreshControl.tintColor = Theme.accent
        refreshControl.addTarget(self, action: #selector(loadAccountLibrary), for: .valueChanged)
        tableView.refreshControl = refreshControl

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(reloadData), name: .libraryDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadData), name: .downloadsDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(loadAccountLibrary), name: .authStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadData), name: .languageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: .themeDidChange, object: nil)
        loadAccountLibrary()
    }

    @objc private func applyTheme() {
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.reloadData()
    }

    @objc private func loadAccountLibrary() {
        InnerTubeClient.shared.fetchAccountLibrary { [weak self] data in
            self?.accountLibrary = data
            self?.refreshControl.endRefreshing()
            self?.tableView.reloadData()
        }
    }

    @objc private func reloadData() {
        title = L10n.t("Library", "Biblioteca")
        tableView.reloadData()
    }

    @objc private func handleCreatePlaylist() {
        let alert = UIAlertController(
            title: L10n.t("New Playlist", "Nueva Lista"),
            message: L10n.t("Enter a name for your local playlist", "Escribe un nombre para tu lista local"),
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
    }

    // MARK: - UITableViewDataSource / Delegate

    func numberOfSections(in tableView: UITableView) -> Int {
        return recentItems.isEmpty ? 1 : 2
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section == 0 ? CategoryRow.allCases.count : 1
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard section == 1 else { return nil }
        let container = UIView()
        container.backgroundColor = Theme.background
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = L10n.t("Recently Added", "Añadido recientemente")
        label.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        label.textColor = Theme.textPrimary
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 18),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -8)
        ])
        return container
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return section == 1 ? 54 : 0
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let row = CategoryRow.allCases[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: "AppleCatCell")
                ?? UITableViewCell(style: .default, reuseIdentifier: "AppleCatCell")
            cell.backgroundColor = Theme.background
            cell.textLabel?.text = row.title
            cell.textLabel?.font = UIFont.systemFont(ofSize: 21, weight: .regular)
            cell.textLabel?.textColor = Theme.accent
            cell.accessoryType = .disclosureIndicator
            return cell
        }

        let items = recentItems
        let cell = tableView.dequeueReusableCell(withIdentifier: LibraryRecentGridTableCell.reuseId, for: indexPath) as! LibraryRecentGridTableCell
        cell.separatorInset = UIEdgeInsets(top: 0, left: 9999, bottom: 0, right: 0)
        cell.configure(
            items: items.map { (title: $0.title, subtitle: $0.subtitle, artworkURL: $0.artworkURL) }
        ) { [weak self] idx in
            guard let self = self, idx < items.count else { return }
            switch items[idx] {
            case .collection(let col):
                if col.kind == .artist {
                    let vc = ArtistDetailViewController(browseId: col.id, name: col.title, artworkURL: col.artworkURL)
                    self.navigationController?.pushViewController(vc, animated: true)
                } else {
                    self.navigationController?.pushViewController(CollectionDetailViewController(collection: col), animated: true)
                }
            case .track(let track):
                let allTracks = items.compactMap { item -> Track? in
                    if case .track(let t) = item { return t }
                    return nil
                }
                AudioPlayerManager.shared.play(track: track, queue: allTracks.isEmpty ? [track] : allTracks)
            }
        }
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if indexPath.section == 0 {
            return 52
        }
        let cols: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 4 : 2
        let count = CGFloat(recentItems.count)
        let rows = max(1, ceil(count / cols))
        let totalW = max(view.bounds.width, 320)
        let horizontalPad: CGFloat = 20 * 2 + (cols - 1) * 16
        let itemW = floor((totalW - horizontalPad) / cols)
        let itemH = itemW + 46
        return rows * itemH + (rows - 1) * 16 + 24
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0 else { return }
        switch CategoryRow.allCases[indexPath.row] {
        case .playlists:
            let vc = LibraryCollectionListViewController(
                title: L10n.t("Playlists", "Listas"),
                collections: accountLibrary.playlists,
                localPlaylists: LibraryStore.shared.playlists,
                isArtists: false
            )
            navigationController?.pushViewController(vc, animated: true)

        case .artists:
            let vc = LibraryCollectionListViewController(
                title: L10n.t("Artists", "Artistas"),
                collections: accountLibrary.artists,
                localPlaylists: [],
                isArtists: true
            )
            navigationController?.pushViewController(vc, animated: true)

        case .albums:
            let vc = LibraryCollectionListViewController(
                title: L10n.t("Albums", "Álbumes"),
                collections: accountLibrary.albums,
                localPlaylists: [],
                isArtists: false
            )
            navigationController?.pushViewController(vc, animated: true)

        case .songs:
            var combined = LibraryStore.shared.favorites
            let existing = Set(combined.map { $0.id })
            for t in accountLibrary.likedSongs where !existing.contains(t.id) {
                combined.append(t)
            }
            let vc = CollectionDetailViewController(title: L10n.t("Songs", "Canciones"), tracks: combined)
            navigationController?.pushViewController(vc, animated: true)

        case .history:
            var combined = LibraryStore.shared.recentlyPlayed
            let existing = Set(combined.map { $0.id })
            for t in accountLibrary.history where !existing.contains(t.id) {
                combined.append(t)
            }
            let vc = CollectionDetailViewController(title: L10n.t("History", "Historial"), tracks: combined)
            navigationController?.pushViewController(vc, animated: true)

        case .downloaded:
            let tracks = LibraryStore.shared.downloads.map { $0.track }
            let vc = CollectionDetailViewController(title: L10n.t("Downloaded", "Descargadas"), tracks: tracks)
            navigationController?.pushViewController(vc, animated: true)
        }
    }
}

// MARK: - Apple Music-style Library Sub-list (Playlists / Artists / Albums WITH Cover Art)

final class LibraryCollectionListViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let screenTitle: String
    private let collections: [MusicCollection]
    private var localPlaylists: [UserPlaylist]
    private let isArtists: Bool
    private let tableView = UITableView(frame: .zero, style: .plain)

    init(title: String, collections: [MusicCollection], localPlaylists: [UserPlaylist], isArtists: Bool) {
        self.screenTitle = title
        self.collections = collections
        self.localPlaylists = localPlaylists
        self.isArtists = isArtists
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = screenTitle
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .always

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 82, bottom: 0, right: 0)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 96, right: 0)
        tableView.tableFooterView = UIView()
        tableView.register(LibraryArtRowCell.self, forCellReuseIdentifier: LibraryArtRowCell.reuseId)

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return max(1, localPlaylists.count + collections.count)
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return (localPlaylists.isEmpty && collections.isEmpty) ? 64 : 72
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if localPlaylists.isEmpty && collections.isEmpty {
            let cell = UITableViewCell(style: .default, reuseIdentifier: "EmptyLibCell")
            cell.backgroundColor = Theme.background
            cell.textLabel?.text = L10n.t("Nothing here yet. Sign in to YouTube Music in Settings to sync.", "Aún no hay nada aquí. Inicia sesión en Ajustes para sincronizar.")
            cell.textLabel?.textColor = Theme.textSecondary
            cell.textLabel?.numberOfLines = 0
            cell.selectionStyle = .none
            return cell
        }

        let cell = tableView.dequeueReusableCell(withIdentifier: LibraryArtRowCell.reuseId, for: indexPath) as! LibraryArtRowCell
        if indexPath.row < localPlaylists.count {
            let pl = localPlaylists[indexPath.row]
            let art = pl.tracks.first?.highResArtworkURL ?? pl.tracks.first?.artworkURL
            cell.configure(title: pl.name, subtitle: "\(pl.tracks.count) \(L10n.t("songs", "canciones"))", artworkURL: art, circular: false)
        } else {
            let col = collections[indexPath.row - localPlaylists.count]
            cell.configure(title: col.title, subtitle: col.subtitle, artworkURL: col.artworkURL, circular: isArtists)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !(localPlaylists.isEmpty && collections.isEmpty) else { return }
        if indexPath.row < localPlaylists.count {
            let pl = localPlaylists[indexPath.row]
            navigationController?.pushViewController(CollectionDetailViewController(title: pl.name, tracks: pl.tracks), animated: true)
        } else {
            let col = collections[indexPath.row - localPlaylists.count]
            if isArtists || col.kind == .artist {
                let vc = ArtistDetailViewController(browseId: col.id, name: col.title, artworkURL: col.artworkURL)
                navigationController?.pushViewController(vc, animated: true)
            } else {
                navigationController?.pushViewController(CollectionDetailViewController(collection: col), animated: true)
            }
        }
    }
}

private final class LibraryArtRowCell: UITableViewCell {
    static let reuseId = "LibraryArtRowCell"
    private let artView = UIImageView()
    private let titleLbl = UILabel()
    private let subLbl = UILabel()
    private var task: URLSessionDataTask?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.background
        accessoryType = .disclosureIndicator

        artView.translatesAutoresizingMaskIntoConstraints = false
        artView.contentMode = .scaleAspectFill
        artView.clipsToBounds = true
        artView.backgroundColor = Theme.surface

        titleLbl.translatesAutoresizingMaskIntoConstraints = false
        titleLbl.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        titleLbl.textColor = Theme.textPrimary

        subLbl.translatesAutoresizingMaskIntoConstraints = false
        subLbl.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        subLbl.textColor = Theme.textSecondary

        contentView.addSubview(artView)
        contentView.addSubview(titleLbl)
        contentView.addSubview(subLbl)

        NSLayoutConstraint.activate([
            artView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            artView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            artView.widthAnchor.constraint(equalToConstant: 54),
            artView.heightAnchor.constraint(equalToConstant: 54),

            titleLbl.leadingAnchor.constraint(equalTo: artView.trailingAnchor, constant: 12),
            titleLbl.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            titleLbl.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),

            subLbl.leadingAnchor.constraint(equalTo: titleLbl.leadingAnchor),
            subLbl.trailingAnchor.constraint(equalTo: titleLbl.trailingAnchor),
            subLbl.topAnchor.constraint(equalTo: titleLbl.bottomAnchor, constant: 3)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        artView.image = IconFactory.image(.musicNote, size: 22, color: Theme.textTertiary)
    }

    func configure(title: String, subtitle: String, artworkURL: URL?, circular: Bool) {
        backgroundColor = Theme.background
        titleLbl.textColor = Theme.textPrimary
        subLbl.textColor = Theme.textSecondary
        titleLbl.text = title
        subLbl.text = subtitle
        artView.layer.cornerRadius = circular ? 27 : 7
        artView.image = IconFactory.image(.musicNote, size: 22, color: Theme.textTertiary)
        task?.cancel()
        task = ImageLoader.shared.load(artworkURL) { [weak self] img in
            if let img = img { self?.artView.image = img }
        }
    }
}

// MARK: - Apple Music 2-Column "Recently Added" Artwork Grid

private final class LibraryRecentGridTableCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDelegateFlowLayout {
    static let reuseId = "LibraryRecentGridTableCell"

    private let collectionView: UICollectionView
    private var items: [(title: String, subtitle: String, artworkURL: URL?)] = []
    private var onSelect: ((Int) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumLineSpacing = 16
        layout.minimumInteritemSpacing = 16
        layout.sectionInset = UIEdgeInsets(top: 4, left: 20, bottom: 16, right: 20)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none

        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.isScrollEnabled = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(LibrarySquareCardCell.self, forCellWithReuseIdentifier: LibrarySquareCardCell.reuseId)

        contentView.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: contentView.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(items: [(title: String, subtitle: String, artworkURL: URL?)], onSelect: @escaping (Int) -> Void) {
        self.items = items
        self.onSelect = onSelect
        collectionView.reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: LibrarySquareCardCell.reuseId, for: indexPath) as! LibrarySquareCardCell
        let item = items[indexPath.item]
        cell.configure(title: item.title, subtitle: item.subtitle, artworkURL: item.artworkURL)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let cols: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 4 : 2
        let pad: CGFloat = 40 + (cols - 1) * 16
        let w = floor((max(collectionView.bounds.width, 320) - pad) / cols)
        return CGSize(width: w, height: w + 46)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(indexPath.item)
    }
}

private final class LibrarySquareCardCell: UICollectionViewCell {
    static let reuseId = "LibrarySquareCardCell"

    private let artView = UIImageView()
    private let titleLbl = UILabel()
    private let subLbl = UILabel()
    private var task: URLSessionDataTask?

    override init(frame: CGRect) {
        super.init(frame: frame)
        artView.translatesAutoresizingMaskIntoConstraints = false
        artView.contentMode = .scaleAspectFill
        artView.clipsToBounds = true
        artView.layer.cornerRadius = 8
        artView.backgroundColor = Theme.surface

        titleLbl.translatesAutoresizingMaskIntoConstraints = false
        titleLbl.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        titleLbl.textColor = Theme.textPrimary

        subLbl.translatesAutoresizingMaskIntoConstraints = false
        subLbl.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        subLbl.textColor = Theme.textSecondary

        contentView.addSubview(artView)
        contentView.addSubview(titleLbl)
        contentView.addSubview(subLbl)

        NSLayoutConstraint.activate([
            artView.topAnchor.constraint(equalTo: contentView.topAnchor),
            artView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            artView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            artView.heightAnchor.constraint(equalTo: artView.widthAnchor),

            titleLbl.topAnchor.constraint(equalTo: artView.bottomAnchor, constant: 6),
            titleLbl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            titleLbl.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            subLbl.topAnchor.constraint(equalTo: titleLbl.bottomAnchor, constant: 2),
            subLbl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            subLbl.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        artView.image = IconFactory.image(.musicNote, size: 32, color: Theme.textTertiary)
    }

    func configure(title: String, subtitle: String, artworkURL: URL?) {
        titleLbl.textColor = Theme.textPrimary
        subLbl.textColor = Theme.textSecondary
        titleLbl.text = title
        subLbl.text = subtitle
        artView.image = IconFactory.image(.musicNote, size: 32, color: Theme.textTertiary)
        task?.cancel()
        task = ImageLoader.shared.load(artworkURL) { [weak self] img in
            if let img = img { self?.artView.image = img }
        }
    }
}
