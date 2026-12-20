import UIKit

final class LibraryViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)
    private var ytPlaylists: [MusicCollection] = []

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
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)
        tableView.register(TrackTableViewCell.self, forCellReuseIdentifier: TrackTableViewCell.reuseId)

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
        loadAccountLibrary()
    }

    @objc private func loadAccountLibrary() {
        InnerTubeClient.shared.fetchAccountPlaylists { [weak self] cols in
            self?.ytPlaylists = cols
            self?.tableView.reloadData()
        }
    }

    @objc private func reloadData() {
        title = L10n.t("Library", "Biblioteca")
        tableView.reloadData()
    }

    @objc private func handleCreatePlaylist() {
        let alert = UIAlertController(title: "New Playlist", message: "Enter a name for your local playlist", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "My Favorites" }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Create", style: .default) { _ in
            if let name = alert.textFields?.first?.text, !name.isEmpty {
                LibraryStore.shared.createPlaylist(name: name)
            }
        })
        present(alert, animated: true)
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return ytPlaylists.isEmpty ? 3 : 4
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if !ytPlaylists.isEmpty {
            switch section {
            case 0: return L10n.t("Your Collection", "Tu colección")
            case 1: return L10n.t("YouTube Music Playlists", "Playlists de YouTube Music")
            case 2: return L10n.t("Local Playlists", "Playlists locales")
            default: return L10n.t("Recently Played", "Escuchado recientemente")
            }
        }
        switch section {
        case 0: return L10n.t("Your Collection", "Tu colección")
        case 1: return L10n.t("Playlists", "Playlists")
        default: return L10n.t("Recently Played", "Escuchado recientemente")
        }
    }

    private func logicalSection(_ section: Int) -> Int {
        // 0 = smart, 1 = ytPlaylists, 2 = localPlaylists, 3 = recent
        if ytPlaylists.isEmpty {
            return section == 0 ? 0 : section + 1
        }
        return section
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.textColor = Theme.textPrimary
            header.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch logicalSection(section) {
        case 0: return 2
        case 1: return ytPlaylists.count
        case 2: return max(1, LibraryStore.shared.playlists.count)
        default: return LibraryStore.shared.recentlyPlayed.count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let sec = logicalSection(indexPath.section)
        if sec == 0 {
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
        }

        if sec == 1 {
            let col = ytPlaylists[indexPath.row]
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "YTPlaylistCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = col.title
            cell.textLabel?.textColor = Theme.textPrimary
            cell.detailTextLabel?.text = col.subtitle
            cell.detailTextLabel?.textColor = Theme.textSecondary
            cell.accessoryType = .disclosureIndicator
            return cell
        }

        if sec == 2 {
            let playlists = LibraryStore.shared.playlists
            if playlists.isEmpty {
                let cell = UITableViewCell(style: .default, reuseIdentifier: "EmptyPlaylist")
                cell.backgroundColor = .clear
                cell.textLabel?.text = "Tap + above to create a playlist"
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
        }

        let track = LibraryStore.shared.recentlyPlayed[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: TrackTableViewCell.reuseId, for: indexPath) as! TrackTableViewCell
        cell.configure(with: track, isActive: AudioPlayerManager.shared.currentTrack?.id == track.id) { [weak self] in
            guard let self = self else { return }
            TrackMenuHelper.presentMenu(for: track, from: self)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return logicalSection(indexPath.section) == 3 ? 64 : 52
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let sec = logicalSection(indexPath.section)
        if sec == 0 {
            if indexPath.row == 0 {
                let vc = CollectionDetailViewController(title: "Favorites", tracks: LibraryStore.shared.favorites)
                navigationController?.pushViewController(vc, animated: true)
            } else {
                let downloadedTracks = LibraryStore.shared.downloads.map { $0.track }
                let vc = CollectionDetailViewController(title: "Offline Downloads", tracks: downloadedTracks)
                navigationController?.pushViewController(vc, animated: true)
            }
        } else if sec == 1 {
            let col = ytPlaylists[indexPath.row]
            let vc = CollectionDetailViewController(collection: col)
            navigationController?.pushViewController(vc, animated: true)
        } else if sec == 2 {
            let playlists = LibraryStore.shared.playlists
            guard indexPath.row < playlists.count else { return }
            let pl = playlists[indexPath.row]
            let vc = CollectionDetailViewController(title: pl.name, tracks: pl.tracks)
            navigationController?.pushViewController(vc, animated: true)
        } else {
            let tracks = LibraryStore.shared.recentlyPlayed
            AudioPlayerManager.shared.play(track: tracks[indexPath.row], queue: tracks, startIndex: indexPath.row)
        }
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return logicalSection(indexPath.section) == 2 && !LibraryStore.shared.playlists.isEmpty
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete && logicalSection(indexPath.section) == 2 {
            let pl = LibraryStore.shared.playlists[indexPath.row]
            LibraryStore.shared.deletePlaylist(id: pl.id)
        }
    }
}
