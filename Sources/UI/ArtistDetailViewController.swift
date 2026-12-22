import UIKit

/// BitChord / Apple Music-style Artist Profile screen with banner artwork, subscriber count,
/// Play/Shuffle controls, Top Songs, Albums, Singles & EPs, and Related Artists.
final class ArtistDetailViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let browseId: String
    private let initialName: String
    private let initialArtworkURL: URL?

    private var profile: ArtistProfile?
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)

    private let bannerImageView = UIImageView()
    private let bannerGradient = CAGradientLayer()
    private let nameLabel = UILabel()
    private let subtitleLabel = UILabel()

    init(browseId: String, name: String, artworkURL: URL?) {
        self.browseId = browseId
        self.initialName = name
        self.initialArtworkURL = artworkURL
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never
        title = initialName

        setupUI()
        loadArtist()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        bannerGradient.frame = bannerImageView.bounds
    }

    private func setupUI() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorStyle = .none
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 100, right: 0)
        tableView.tableFooterView = UIView()
        tableView.register(TrackTableViewCell.self, forCellReuseIdentifier: TrackTableViewCell.reuseId)
        tableView.register(ArtistCollectionRowCell.self, forCellReuseIdentifier: ArtistCollectionRowCell.reuseId)

        let header = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 280))
        header.backgroundColor = Theme.background

        bannerImageView.translatesAutoresizingMaskIntoConstraints = false
        bannerImageView.contentMode = .scaleAspectFill
        bannerImageView.clipsToBounds = true
        bannerImageView.backgroundColor = Theme.surface

        bannerGradient.colors = [
            UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(0.45).cgColor,
            UIColor.black.withAlphaComponent(0.82).cgColor
        ]
        bannerGradient.locations = [0.30, 0.72, 1.0]
        bannerImageView.layer.addSublayer(bannerGradient)

        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.text = initialName
        nameLabel.font = UIFont.systemFont(ofSize: 32, weight: .bold)
        nameLabel.textColor = .white
        nameLabel.numberOfLines = 2

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        subtitleLabel.textColor = UIColor(white: 1.0, alpha: 0.80)

        // Classic Apple Music iOS 13 floating red circular Play button on bottom-right of hero banner
        let heroPlayCircle = UIButton(type: .system)
        heroPlayCircle.translatesAutoresizingMaskIntoConstraints = false
        heroPlayCircle.setImage(IconFactory.image(.play, size: 18, color: .white), for: .normal)
        heroPlayCircle.tintColor = .white
        heroPlayCircle.backgroundColor = Theme.accent
        heroPlayCircle.layer.cornerRadius = 22
        heroPlayCircle.layer.shadowColor = UIColor.black.cgColor
        heroPlayCircle.layer.shadowOpacity = 0.35
        heroPlayCircle.layer.shadowRadius = 8
        heroPlayCircle.layer.shadowOffset = CGSize(width: 0, height: 3)
        heroPlayCircle.addTarget(self, action: #selector(handlePlay), for: .touchUpInside)

        header.addSubview(bannerImageView)
        header.addSubview(nameLabel)
        header.addSubview(subtitleLabel)
        header.addSubview(heroPlayCircle)

        NSLayoutConstraint.activate([
            bannerImageView.topAnchor.constraint(equalTo: header.topAnchor),
            bannerImageView.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            bannerImageView.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            bannerImageView.bottomAnchor.constraint(equalTo: header.bottomAnchor),

            heroPlayCircle.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            heroPlayCircle.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -16),
            heroPlayCircle.widthAnchor.constraint(equalToConstant: 44),
            heroPlayCircle.heightAnchor.constraint(equalToConstant: 44),

            subtitleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            subtitleLabel.trailingAnchor.constraint(equalTo: heroPlayCircle.leadingAnchor, constant: -12),
            subtitleLabel.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -14),

            nameLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            nameLabel.trailingAnchor.constraint(equalTo: heroPlayCircle.leadingAnchor, constant: -12),
            nameLabel.bottomAnchor.constraint(equalTo: subtitleLabel.topAnchor, constant: -3)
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

    private func loadArtist() {
        if let url = initialArtworkURL {
            ImageLoader.shared.load(url) { [weak self] img in
                if let img = img { self?.bannerImageView.image = img }
            }
        }
        spinner.startAnimating()
        InnerTubeClient.shared.fetchArtistProfile(browseId: browseId) { [weak self] prof, _ in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            guard let prof = prof else { return }
            self.profile = prof
            self.title = prof.name
            self.nameLabel.text = prof.name
            self.subtitleLabel.text = prof.subscribers ?? prof.description ?? ""
            if let url = prof.artworkURL {
                ImageLoader.shared.load(url) { [weak self] img in
                    if let img = img { self?.bannerImageView.image = img }
                }
            }
            self.tableView.reloadData()
        }
    }

    @objc private func handlePlay() {
        guard let songs = profile?.topSongs, let first = songs.first else { return }
        AudioPlayerManager.shared.play(track: first, queue: songs, startIndex: 0)
    }

    @objc private func handleShuffle() {
        guard let songs = profile?.topSongs, !songs.isEmpty else { return }
        let shuffled = songs.shuffled()
        AudioPlayerManager.shared.play(track: shuffled[0], queue: shuffled, startIndex: 0)
    }

    // MARK: - Table

    private var hasTopSongs: Bool { !(profile?.topSongs.isEmpty ?? true) }

    func numberOfSections(in tableView: UITableView) -> Int {
        guard let prof = profile else { return 0 }
        return (hasTopSongs ? 1 : 0) + prof.shelves.count
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let container = UIView()
        container.backgroundColor = Theme.background
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = UIFont.systemFont(ofSize: 20, weight: .bold)
        label.textColor = Theme.textPrimary

        if hasTopSongs && section == 0 {
            label.text = L10n.t("Top Songs", "Canciones populares")
        } else if let prof = profile {
            let idx = hasTopSongs ? section - 1 : section
            label.text = prof.shelves[idx].title
        }

        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6)
        ])
        return container
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return 46
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if hasTopSongs && section == 0 {
            return min(profile?.topSongs.count ?? 0, 8)
        }
        return 1
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if hasTopSongs && indexPath.section == 0, let songs = profile?.topSongs {
            let track = songs[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: TrackTableViewCell.reuseId, for: indexPath) as! TrackTableViewCell
            cell.configure(with: track, isActive: AudioPlayerManager.shared.currentTrack?.id == track.id) { [weak self] in
                guard let self = self else { return }
                TrackMenuHelper.presentMenu(for: track, from: self)
            }
            return cell
        }

        let idx = hasTopSongs ? indexPath.section - 1 : indexPath.section
        let shelf = profile!.shelves[idx]
        let cell = tableView.dequeueReusableCell(withIdentifier: ArtistCollectionRowCell.reuseId, for: indexPath) as! ArtistCollectionRowCell
        cell.configure(with: shelf.collections) { [weak self] col in
            if col.kind == .artist {
                let vc = ArtistDetailViewController(browseId: col.id, name: col.title, artworkURL: col.artworkURL)
                self?.navigationController?.pushViewController(vc, animated: true)
            } else {
                let vc = CollectionDetailViewController(collection: col)
                self?.navigationController?.pushViewController(vc, animated: true)
            }
        }
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if hasTopSongs && indexPath.section == 0 { return 64 }
        return UIDevice.current.userInterfaceIdiom == .pad ? 236 : 210
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if hasTopSongs && indexPath.section == 0, let songs = profile?.topSongs {
            AudioPlayerManager.shared.play(track: songs[indexPath.row], queue: songs, startIndex: indexPath.row)
        }
    }

    func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard hasTopSongs && indexPath.section == 0, let songs = profile?.topSongs, indexPath.row < songs.count else {
            return nil
        }
        return TrackMenuHelper.makeLeadingSwipeConfiguration(for: songs[indexPath.row])
    }
}

private final class ArtistCollectionRowCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegate {
    static let reuseId = "ArtistCollectionRowCell"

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
        collectionView.register(ArtistCardCell.self, forCellWithReuseIdentifier: ArtistCardCell.reuseId)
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
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ArtistCardCell.reuseId, for: indexPath) as! ArtistCardCell
        cell.configure(with: items[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(items[indexPath.item])
    }
}

private final class ArtistCardCell: UICollectionViewCell {
    static let reuseId = "ArtistCardCell"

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

    func configure(with col: MusicCollection) {
        titleLabel.text = col.title
        subtitleLabel.text = col.subtitle
        imageView.layer.cornerRadius = (col.kind == .artist) ? (bounds.width / 2.0) : 12
        imageView.image = IconFactory.image(.musicNote, size: 28, color: Theme.textTertiary)
        task = ImageLoader.shared.load(col.artworkURL) { [weak self] img in
            if let img = img { self?.imageView.image = img }
        }
    }
}
