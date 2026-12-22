import UIKit

final class LibraryViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)
    private let refreshControl = UIRefreshControl()
    private var accountLibrary = AccountLibraryData(playlists: [], albums: [], artists: [], likedSongs: [], history: [])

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
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 96, right: 0)
        tableView.register(TrackTableViewCell.self, forCellReuseIdentifier: TrackTableViewCell.reuseId)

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
            title: L10n.t("New Playlist", "Nueva Playlist"),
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
    }

    // MARK: - Dynamic Sections

    private enum SectionKind {
        case smartLocal
        case ytMusicSmart
        case ytPlaylists
        case ytAlbums
        case ytArtists
        case localPlaylists
        case recent
    }

    private var activeSections: [SectionKind] {
        var s: [SectionKind] = [.smartLocal]
        if AuthStore.shared.isSignedIn {
            if !accountLibrary.likedSongs.isEmpty || !accountLibrary.history.isEmpty {
                s.append(.ytMusicSmart)
            }
            if !accountLibrary.playlists.isEmpty { s.append(.ytPlaylists) }
            if !accountLibrary.albums.isEmpty { s.append(.ytAlbums) }
            if !accountLibrary.artists.isEmpty { s.append(.ytArtists) }
        }
        s.append(.localPlaylists)
        if !LibraryStore.shared.recentlyPlayed.isEmpty {
            s.append(.recent)
        }
        return s
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return activeSections.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch activeSections[section] {
        case .smartLocal: return L10n.t("Your Collection", "Tu colección")
        case .ytMusicSmart: return "YouTube Music"
        case .ytPlaylists: return L10n.t("YouTube Music Playlists", "Playlists de YouTube Music")
        case .ytAlbums: return L10n.t("Saved Albums", "Álbumes guardados")
        case .ytArtists: return L10n.t("Subscribed Artists", "Artistas")
        case .localPlaylists: return L10n.t("Local Playlists", "Playlists locales")
        case .recent: return L10n.t("Recently Played", "Escuchado recientemente")
        }
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.textColor = Theme.textPrimary
            header.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch activeSections[section] {
        case .smartLocal: return 2
        case .ytMusicSmart: return 2
        case .ytPlaylists: return accountLibrary.playlists.count
        case .ytAlbums: return accountLibrary.albums.count
        case .ytArtists: return accountLibrary.artists.count
        case .localPlaylists: return max(1, LibraryStore.shared.playlists.count)
        case .recent: return LibraryStore.shared.recentlyPlayed.count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch activeSections[indexPath.section] {
        case .smartLocal:
            let cell = UITableViewCell(style: .value1, reuseIdentifier: "SmartCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.textColor = Theme.textPrimary
            cell.detailTextLabel?.textColor = Theme.textSecondary
            cell.accessoryType = .disclosureIndicator
            if indexPath.row == 0 {
                cell.imageView?.image = IconFactory.image(.heartFilled, size: 22, color: Theme.accent)
                cell.imageView?.tintColor = Theme.accent
                cell.textLabel?.text = L10n.t("Favorites", "Favoritos")
                cell.detailTextLabel?.text = "\(LibraryStore.shared.favorites.count)"
            } else {
                cell.imageView?.image = IconFactory.image(.download, size: 22, color: Theme.losslessBadge)
                cell.imageView?.tintColor = Theme.losslessBadge
                cell.textLabel?.text = L10n.t("Offline Downloads", "Descargas Offline")
                cell.detailTextLabel?.text = "\(LibraryStore.shared.downloads.count)"
            }
            return cell

        case .ytMusicSmart:
            let cell = UITableViewCell(style: .value1, reuseIdentifier: "YTSmartCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.textColor = Theme.textPrimary
            cell.detailTextLabel?.textColor = Theme.textSecondary
            cell.accessoryType = .disclosureIndicator
            if indexPath.row == 0 {
                cell.imageView?.image = IconFactory.image(.heartFilled, size: 22, color: Theme.accent)
                cell.imageView?.tintColor = Theme.accent
                cell.textLabel?.text = L10n.t("Liked Music (YT Music)", "Canciones que me gustan (YT)")
                cell.detailTextLabel?.text = "\(accountLibrary.likedSongs.count)"
            } else {
                cell.imageView?.image = IconFactory.image(.musicNote, size: 22, color: Theme.accent)
                cell.imageView?.tintColor = Theme.accent
                cell.textLabel?.text = L10n.t("Listening History (YT Music)", "Historial (YouTube Music)")
                cell.detailTextLabel?.text = "\(accountLibrary.history.count)"
            }
            return cell

        case .ytPlaylists:
            return collectionCell(accountLibrary.playlists[indexPath.row])

        case .ytAlbums:
            return collectionCell(accountLibrary.albums[indexPath.row])

        case .ytArtists:
            return collectionCell(accountLibrary.artists[indexPath.row])

        case .localPlaylists:
            let playlists = LibraryStore.shared.playlists
            if playlists.isEmpty {
                let cell = UITableViewCell(style: .default, reuseIdentifier: "EmptyPlaylist")
                cell.backgroundColor = .clear
                cell.textLabel?.text = L10n.t("Tap + above to create a playlist", "Toca + arriba para crear una playlist")
                cell.textLabel?.textColor = Theme.textSecondary
                cell.selectionStyle = .none
                return cell
            }
            let pl = playlists[indexPath.row]
            let cell = UITableViewCell(style: .value1, reuseIdentifier: "PlaylistCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = pl.name
            cell.textLabel?.textColor = Theme.textPrimary
            cell.detailTextLabel?.text = "\(pl.tracks.count)"
            cell.detailTextLabel?.textColor = Theme.textSecondary
            cell.accessoryType = .disclosureIndicator
            return cell

        case .recent:
            let track = LibraryStore.shared.recentlyPlayed[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: TrackTableViewCell.reuseId, for: indexPath) as! TrackTableViewCell
            cell.configure(with: track, isActive: AudioPlayerManager.shared.currentTrack?.id == track.id) { [weak self] in
                guard let self = self else { return }
                TrackMenuHelper.presentMenu(for: track, from: self)
            }
            return cell
        }
    }

    private func collectionCell(_ col: MusicCollection) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "YTColCell")
        cell.backgroundColor = Theme.surface
        cell.textLabel?.text = col.title
        cell.textLabel?.textColor = Theme.textPrimary
        cell.detailTextLabel?.text = col.subtitle
        cell.detailTextLabel?.textColor = Theme.textSecondary
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return activeSections[indexPath.section] == .recent ? 64 : 52
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch activeSections[indexPath.section] {
        case .smartLocal:
            if indexPath.row == 0 {
                let vc = CollectionDetailViewController(title: L10n.t("Favorites", "Favoritos"), tracks: LibraryStore.shared.favorites)
                navigationController?.pushViewController(vc, animated: true)
            } else {
                let tracks = LibraryStore.shared.downloads.map { $0.track }
                let vc = CollectionDetailViewController(title: L10n.t("Offline Downloads", "Descargas Offline"), tracks: tracks)
                navigationController?.pushViewController(vc, animated: true)
            }

        case .ytMusicSmart:
            if indexPath.row == 0 {
                let vc = CollectionDetailViewController(title: L10n.t("Liked Music", "Canciones que me gustan"), tracks: accountLibrary.likedSongs)
                navigationController?.pushViewController(vc, animated: true)
            } else {
                let vc = CollectionDetailViewController(title: L10n.t("YouTube Music History", "Historial de YouTube Music"), tracks: accountLibrary.history)
                navigationController?.pushViewController(vc, animated: true)
            }

        case .ytPlaylists:
            let col = accountLibrary.playlists[indexPath.row]
            navigationController?.pushViewController(CollectionDetailViewController(collection: col), animated: true)

        case .ytAlbums:
            let col = accountLibrary.albums[indexPath.row]
            navigationController?.pushViewController(CollectionDetailViewController(collection: col), animated: true)

        case .ytArtists:
            let col = accountLibrary.artists[indexPath.row]
            let vc = ArtistDetailViewController(browseId: col.id, name: col.title, artworkURL: col.artworkURL)
            navigationController?.pushViewController(vc, animated: true)

        case .localPlaylists:
            let playlists = LibraryStore.shared.playlists
            guard indexPath.row < playlists.count else { return }
            let pl = playlists[indexPath.row]
            navigationController?.pushViewController(CollectionDetailViewController(title: pl.name, tracks: pl.tracks), animated: true)

        case .recent:
            let tracks = LibraryStore.shared.recentlyPlayed
            AudioPlayerManager.shared.play(track: tracks[indexPath.row], queue: tracks, startIndex: indexPath.row)
        }
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return activeSections[indexPath.section] == .localPlaylists && !LibraryStore.shared.playlists.isEmpty
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete && activeSections[indexPath.section] == .localPlaylists {
            let pl = LibraryStore.shared.playlists[indexPath.row]
            LibraryStore.shared.deletePlaylist(id: pl.id)
        }
    }

    func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard activeSections[indexPath.section] == .recent,
              indexPath.row < LibraryStore.shared.recentlyPlayed.count else { return nil }
        return TrackMenuHelper.makeLeadingSwipeConfiguration(for: LibraryStore.shared.recentlyPlayed[indexPath.row])
    }
}
