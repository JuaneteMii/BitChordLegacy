import UIKit

final class CollectionDetailViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let collection: MusicCollection?
    private var localPlaylistTitle: String?
    private var tracks: [Track] = []

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let headerArtwork = UIImageView()
    private let headerTitleLabel = UILabel()
    private let headerSubtitleLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)

    init(collection: MusicCollection) {
        self.collection = collection
        super.init(nibName: nil, bundle: nil)
    }

    init(title: String, tracks: [Track]) {
        self.collection = nil
        self.localPlaylistTitle = title
        self.tracks = tracks
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never
        title = collection?.title ?? localPlaylistTitle ?? "Playlist"

        setupUI()
        if let col = collection {
            if AuthStore.shared.isSignedIn {
                navigationItem.rightBarButtonItem = UIBarButtonItem(
                    title: L10n.t("+ Add", "+ Añadir"),
                    style: .plain,
                    target: self,
                    action: #selector(handleSaveToYouTubeLibrary)
                )
            }
            loadRemoteCollection(col)
        } else {
            headerTitleLabel.text = localPlaylistTitle
            headerSubtitleLabel.text = "\(tracks.count) songs"
            if let firstURL = tracks.first?.highResArtworkURL ?? tracks.first?.artworkURL {
                ImageLoader.shared.load(firstURL) { [weak self] img in
                    if let img = img { self?.headerArtwork.image = img }
                }
            }
        }
    }

    private func setupUI() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)
        tableView.tableFooterView = UIView()
        tableView.register(TrackTableViewCell.self, forCellReuseIdentifier: TrackTableViewCell.reuseId)

        let header = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 360))
        header.backgroundColor = Theme.background

        let artShadow = UIView()
        artShadow.translatesAutoresizingMaskIntoConstraints = false
        artShadow.layer.shadowColor = UIColor.black.cgColor
        artShadow.layer.shadowOpacity = 0.28
        artShadow.layer.shadowRadius = 18
        artShadow.layer.shadowOffset = CGSize(width: 0, height: 10)

        headerArtwork.translatesAutoresizingMaskIntoConstraints = false
        headerArtwork.contentMode = .scaleAspectFill
        headerArtwork.clipsToBounds = true
        headerArtwork.layer.cornerRadius = 10
        headerArtwork.backgroundColor = Theme.surface
        headerArtwork.image = IconFactory.artworkPlaceholder
        artShadow.addSubview(headerArtwork)

        headerTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerTitleLabel.font = UIFont.systemFont(ofSize: 21, weight: .bold)
        headerTitleLabel.textColor = Theme.textPrimary
        headerTitleLabel.textAlignment = .center
        headerTitleLabel.numberOfLines = 2
        headerTitleLabel.text = collection?.title ?? localPlaylistTitle

        headerSubtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerSubtitleLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        headerSubtitleLabel.textColor = Theme.accent
        headerSubtitleLabel.textAlignment = .center
        headerSubtitleLabel.text = collection?.subtitle

        let playBtn = UIButton(type: .system)
        playBtn.translatesAutoresizingMaskIntoConstraints = false
        playBtn.setTitle("  \(L10n.t("Play", "Reproducir"))", for: .normal)
        playBtn.setImage(IconFactory.image(.play, size: 15, color: Theme.accent), for: .normal)
        playBtn.tintColor = Theme.accent
        playBtn.setTitleColor(Theme.accent, for: .normal)
        playBtn.backgroundColor = Theme.surface
        playBtn.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        playBtn.layer.cornerRadius = 10
        playBtn.addTarget(self, action: #selector(playAll), for: .touchUpInside)

        let shuffleBtn = UIButton(type: .system)
        shuffleBtn.translatesAutoresizingMaskIntoConstraints = false
        shuffleBtn.setTitle("  \(L10n.t("Shuffle", "Aleatorio"))", for: .normal)
        shuffleBtn.setImage(IconFactory.image(.shuffle, size: 15, color: Theme.accent), for: .normal)
        shuffleBtn.tintColor = Theme.accent
        shuffleBtn.setTitleColor(Theme.accent, for: .normal)
        shuffleBtn.backgroundColor = Theme.surface
        shuffleBtn.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        shuffleBtn.layer.cornerRadius = 10
        shuffleBtn.addTarget(self, action: #selector(shuffleAll), for: .touchUpInside)

        let btnStack = UIStackView(arrangedSubviews: [playBtn, shuffleBtn])
        btnStack.translatesAutoresizingMaskIntoConstraints = false
        btnStack.axis = .horizontal
        btnStack.distribution = .fillEqually
        btnStack.spacing = 14

        header.addSubview(artShadow)
        header.addSubview(headerTitleLabel)
        header.addSubview(headerSubtitleLabel)
        header.addSubview(btnStack)

        NSLayoutConstraint.activate([
            artShadow.topAnchor.constraint(equalTo: header.topAnchor, constant: 12),
            artShadow.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            artShadow.widthAnchor.constraint(equalToConstant: 204),
            artShadow.heightAnchor.constraint(equalToConstant: 204),

            headerArtwork.topAnchor.constraint(equalTo: artShadow.topAnchor),
            headerArtwork.bottomAnchor.constraint(equalTo: artShadow.bottomAnchor),
            headerArtwork.leadingAnchor.constraint(equalTo: artShadow.leadingAnchor),
            headerArtwork.trailingAnchor.constraint(equalTo: artShadow.trailingAnchor),

            headerTitleLabel.topAnchor.constraint(equalTo: artShadow.bottomAnchor, constant: 14),
            headerTitleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 20),
            headerTitleLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -20),

            headerSubtitleLabel.topAnchor.constraint(equalTo: headerTitleLabel.bottomAnchor, constant: 4),
            headerSubtitleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 20),
            headerSubtitleLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -20),

            btnStack.topAnchor.constraint(equalTo: headerSubtitleLabel.bottomAnchor, constant: 16),
            btnStack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 20),
            btnStack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -20),
            btnStack.heightAnchor.constraint(equalToConstant: 46)
        ])

        tableView.tableHeaderView = header

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true

        view.addSubview(tableView)
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    private func loadRemoteCollection(_ col: MusicCollection) {
        if let url = col.artworkURL {
            ImageLoader.shared.load(url) { [weak self] img in
                if let img = img { self?.headerArtwork.image = img }
            }
        }
        spinner.startAnimating()
        InnerTubeClient.shared.fetchCollection(browseId: col.id) { [weak self] title, subtitle, artwork, fetchedTracks, _ in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            if let t = title, !t.isEmpty { self.headerTitleLabel.text = t }
            if let s = subtitle, !s.isEmpty { self.headerSubtitleLabel.text = s }
            if let url = ArtworkURLUpgrader.upgrade(artwork, size: 1000) {
                ImageLoader.shared.load(url) { [weak self] img in
                    if let img = img { self?.headerArtwork.image = img }
                }
            }
            self.tracks = fetchedTracks
            self.tableView.reloadData()
        }
    }

    @objc private func handleSaveToYouTubeLibrary() {
        guard let col = collection else { return }
        navigationItem.rightBarButtonItem?.isEnabled = false
        InnerTubeClient.shared.setCollectionSaved(playlistId: col.id, saved: true) { [weak self] ok in
            self?.navigationItem.rightBarButtonItem?.title = ok ? "✓" : L10n.t("+ Add", "+ Añadir")
            self?.navigationItem.rightBarButtonItem?.isEnabled = !ok
        }
    }

    @objc private func playAll() {
        guard let first = tracks.first else { return }
        AudioPlayerManager.shared.play(track: first, queue: tracks, startIndex: 0)
    }

    @objc private func shuffleAll() {
        guard !tracks.isEmpty else { return }
        let shuffled = tracks.shuffled()
        AudioPlayerManager.shared.play(track: shuffled[0], queue: shuffled, startIndex: 0)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return tracks.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: TrackTableViewCell.reuseId, for: indexPath) as! TrackTableViewCell
        let track = tracks[indexPath.row]
        cell.configure(with: track, isActive: AudioPlayerManager.shared.currentTrack?.id == track.id) { [weak self] in
            guard let self = self else { return }
            TrackMenuHelper.presentMenu(for: track, from: self)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return 64
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        AudioPlayerManager.shared.play(track: tracks[indexPath.row], queue: tracks, startIndex: indexPath.row)
    }

    func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.row < tracks.count else { return nil }
        return TrackMenuHelper.makeLeadingSwipeConfiguration(for: tracks[indexPath.row])
    }
}
