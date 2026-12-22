import UIKit

final class SearchViewController: UIViewController, UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate {
    private let searchBar = UISearchBar()
    private let filterControl = UISegmentedControl(items: InnerTubeSearchFilter.allCases.map { $0.rawValue })
    private let tableView = UITableView(frame: .zero, style: .grouped)
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private let emptyLabel = UILabel()

    private var externalTracks: [Track] = []
    private var tracks: [Track] = []
    private var collections: [MusicCollection] = []
    private var currentFilter: InnerTubeSearchFilter = .all

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.t("Search", "Buscar")
        view.backgroundColor = Theme.background
        navigationController?.navigationBar.prefersLargeTitles = true
        setupUI()
        NotificationCenter.default.addObserver(self, selector: #selector(reloadTable), name: .playerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyLanguage), name: .languageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: .themeDidChange, object: nil)
    }

    @objc private func applyTheme() {
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        searchBar.barStyle = Theme.isLight ? .default : .black
        spinner.style = Theme.isLight ? .gray : .whiteLarge
        emptyLabel.textColor = Theme.textSecondary
        tableView.reloadData()
    }

    @objc private func applyLanguage() {
        title = L10n.t("Search", "Buscar")
        searchBar.placeholder = L10n.t("Songs, artists, albums...", "Canciones, artistas, álbumes...")
        emptyLabel.text = L10n.t("Search music on YouTube Music and your configured servers.", "Busca música en YouTube Music y tus servidores configurados.")
        tableView.reloadData()
    }

    private func setupUI() {
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.delegate = self
        searchBar.placeholder = "Songs, artists, albums..."
        searchBar.barStyle = .black
        searchBar.searchBarStyle = .minimal
        searchBar.tintColor = Theme.accent
        searchBar.returnKeyType = .search

        filterControl.translatesAutoresizingMaskIntoConstraints = false
        filterControl.selectedSegmentIndex = 0
        filterControl.tintColor = Theme.accent
        filterControl.addTarget(self, action: #selector(filterChanged), for: .valueChanged)

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        tableView.keyboardDismissMode = .onDrag
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)
        tableView.register(TrackTableViewCell.self, forCellReuseIdentifier: TrackTableViewCell.reuseId)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "CollectionCell")

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true

        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        emptyLabel.textColor = Theme.textSecondary
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.text = "Search music on YouTube Music and your configured servers."

        view.addSubview(searchBar)
        view.addSubview(filterControl)
        view.addSubview(tableView)
        view.addSubview(spinner)
        view.addSubview(emptyLabel)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: safe.topAnchor),
            searchBar.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 8),
            searchBar.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -8),

            filterControl.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 6),
            filterControl.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            filterControl.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),

            tableView.topAnchor.constraint(equalTo: filterControl.bottomAnchor, constant: 8),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            spinner.centerXAnchor.constraint(equalTo: tableView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: tableView.centerYAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: tableView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: tableView.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28)
        ])
    }

    @objc private func reloadTable() {
        tableView.reloadData()
    }

    @objc private func filterChanged() {
        let all = InnerTubeSearchFilter.allCases
        let idx = max(0, min(filterControl.selectedSegmentIndex, all.count - 1))
        currentFilter = all[idx]
        if let q = searchBar.text, !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            performSearch(query: q)
        }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        guard let q = searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty else { return }
        performSearch(query: q)
    }

    private func performSearch(query: String) {
        spinner.startAnimating()
        emptyLabel.isHidden = true
        externalTracks = []
        tracks = []
        collections = []
        tableView.reloadData()

        let group = DispatchGroup()

        group.enter()
        InnerTubeClient.shared.search(query: query, filter: currentFilter) { [weak self] results, _ in
            self?.tracks = results.tracks
            self?.collections = results.collections
            group.leave()
        }

        if currentFilter == .all || currentFilter == .songs {
            group.enter()
            ExternalSourceService.shared.searchEnabledSources(query: query) { [weak self] ext in
                self?.externalTracks = ext
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            let nothing = self.externalTracks.isEmpty && self.tracks.isEmpty && self.collections.isEmpty
            self.emptyLabel.isHidden = !nothing
            if nothing {
                self.emptyLabel.text = "No results for \"\(query)\"."
            }
            self.tableView.reloadData()
        }
    }

    // MARK: - Table

    private enum SectionKind {
        case external
        case tracks
        case collections
    }

    private var activeSections: [SectionKind] {
        var s: [SectionKind] = []
        if !externalTracks.isEmpty { s.append(.external) }
        if !tracks.isEmpty { s.append(.tracks) }
        if !collections.isEmpty { s.append(.collections) }
        return s
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return activeSections.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch activeSections[section] {
        case .external: return L10n.t("Lossless Servers & Addons", "Servidores Lossless y Addons")
        case .tracks: return L10n.t("Songs (YouTube Music)", "Canciones (YouTube Music)")
        case .collections: return L10n.t("Albums, Artists & Playlists", "Álbumes, Artistas y Playlists")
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
        case .external: return externalTracks.count
        case .tracks: return tracks.count
        case .collections: return collections.count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch activeSections[indexPath.section] {
        case .external:
            let track = externalTracks[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: TrackTableViewCell.reuseId, for: indexPath) as! TrackTableViewCell
            cell.configure(with: track, isActive: AudioPlayerManager.shared.currentTrack?.id == track.id) { [weak self] in
                guard let self = self else { return }
                TrackMenuHelper.presentMenu(for: track, from: self)
            }
            return cell

        case .tracks:
            let track = tracks[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: TrackTableViewCell.reuseId, for: indexPath) as! TrackTableViewCell
            cell.configure(with: track, isActive: AudioPlayerManager.shared.currentTrack?.id == track.id) { [weak self] in
                guard let self = self else { return }
                TrackMenuHelper.presentMenu(for: track, from: self)
            }
            return cell

        case .collections:
            let col = collections[indexPath.row]
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "CollectionCell")
            cell.backgroundColor = .clear
            cell.textLabel?.text = col.title
            cell.textLabel?.textColor = Theme.textPrimary
            cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
            cell.detailTextLabel?.text = col.subtitle
            cell.detailTextLabel?.textColor = Theme.textSecondary
            cell.accessoryType = .disclosureIndicator
            return cell
        }
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return activeSections[indexPath.section] == .collections ? 58 : 64
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch activeSections[indexPath.section] {
        case .external:
            AudioPlayerManager.shared.play(track: externalTracks[indexPath.row], queue: externalTracks, startIndex: indexPath.row)
        case .tracks:
            AudioPlayerManager.shared.play(track: tracks[indexPath.row], queue: tracks, startIndex: indexPath.row)
        case .collections:
            let col = collections[indexPath.row]
            if col.kind == .artist || col.id.hasPrefix("UC") {
                let vc = ArtistDetailViewController(browseId: col.id, name: col.title, artworkURL: col.artworkURL)
                navigationController?.pushViewController(vc, animated: true)
            } else {
                let detail = CollectionDetailViewController(collection: col)
                navigationController?.pushViewController(detail, animated: true)
            }
        }
    }

    func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        switch activeSections[indexPath.section] {
        case .external:
            guard indexPath.row < externalTracks.count else { return nil }
            return TrackMenuHelper.makeLeadingSwipeConfiguration(for: externalTracks[indexPath.row])
        case .tracks:
            guard indexPath.row < tracks.count else { return nil }
            return TrackMenuHelper.makeLeadingSwipeConfiguration(for: tracks[indexPath.row])
        case .collections:
            return nil
        }
    }
}
