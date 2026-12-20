import UIKit

final class LibraryViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Biblioteca"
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
    }

    @objc private func reloadData() {
        tableView.reloadData()
    }

    @objc private func handleCreatePlaylist() {
        let alert = UIAlertController(title: "Nueva Playlist", message: "Escribe un nombre para tu playlist local", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "Mis favoritas" }
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        alert.addAction(UIAlertAction(title: "Crear", style: .default) { _ in
            if let name = alert.textFields?.first?.text, !name.isEmpty {
                LibraryStore.shared.createPlaylist(name: name)
            }
        })
        present(alert, animated: true)
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 3
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "Tu colección"
        case 1: return "Tus Playlists"
        default: return "Reproducidas recientemente"
        }
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.textColor = Theme.textPrimary
            header.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 2
        case 1: return max(1, LibraryStore.shared.playlists.count)
        default: return LibraryStore.shared.recentlyPlayed.count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = UITableViewCell(style: .value1, reuseIdentifier: "SmartCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.textColor = Theme.textPrimary
            cell.detailTextLabel?.textColor = Theme.textSecondary
            cell.accessoryType = .disclosureIndicator
            if indexPath.row == 0 {
                cell.imageView?.image = IconFactory.image(.heartFilled, size: 22, color: Theme.accent)
                cell.imageView?.tintColor = Theme.accent
                cell.textLabel?.text = "Favoritos"
                cell.detailTextLabel?.text = "\(LibraryStore.shared.favorites.count)"
            } else {
                cell.imageView?.image = IconFactory.image(.download, size: 22, color: Theme.losslessBadge)
                cell.imageView?.tintColor = Theme.losslessBadge
                cell.textLabel?.text = "Descargas Offline"
                cell.detailTextLabel?.text = "\(LibraryStore.shared.downloads.count)"
            }
            return cell
        }

        if indexPath.section == 1 {
            let playlists = LibraryStore.shared.playlists
            if playlists.isEmpty {
                let cell = UITableViewCell(style: .default, reuseIdentifier: "EmptyPlaylist")
                cell.backgroundColor = .clear
                cell.textLabel?.text = "Toca + arriba para crear una playlist"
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
        return indexPath.section == 2 ? 64 : 52
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                let vc = CollectionDetailViewController(title: "Favoritos", tracks: LibraryStore.shared.favorites)
                navigationController?.pushViewController(vc, animated: true)
            } else {
                let downloadedTracks = LibraryStore.shared.downloads.map { $0.track }
                let vc = CollectionDetailViewController(title: "Descargas Offline", tracks: downloadedTracks)
                navigationController?.pushViewController(vc, animated: true)
            }
        } else if indexPath.section == 1 {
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
        return indexPath.section == 1 && !LibraryStore.shared.playlists.isEmpty
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete && indexPath.section == 1 {
            let pl = LibraryStore.shared.playlists[indexPath.row]
            LibraryStore.shared.deletePlaylist(id: pl.id)
        }
    }
}
