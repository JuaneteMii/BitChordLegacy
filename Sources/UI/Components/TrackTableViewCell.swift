import UIKit

final class TrackTableViewCell: UITableViewCell {
    static let reuseId = "TrackTableViewCell"

    private let artworkView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let durationLabel = UILabel()
    private let moreButton = UIButton(type: .system)
    private var imageTask: URLSessionDataTask?
    private var onMoreTap: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupUI()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageTask?.cancel()
        imageTask = nil
        artworkView.image = IconFactory.artworkPlaceholder
        onMoreTap = nil
        titleLabel.textColor = Theme.textPrimary
        subtitleLabel.textColor = Theme.textSecondary
        durationLabel.textColor = Theme.textTertiary
        moreButton.tintColor = Theme.textSecondary
    }

    func applyOnDarkBackdrop(isActive: Bool) {
        titleLabel.textColor = isActive ? Theme.accent : .white
        subtitleLabel.textColor = UIColor(white: 1.0, alpha: 0.70)
        durationLabel.textColor = UIColor(white: 1.0, alpha: 0.55)
        moreButton.tintColor = UIColor(white: 1.0, alpha: 0.70)
    }

    private func setupUI() {
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        let selectedBg = UIView()
        selectedBg.backgroundColor = Theme.elevated
        selectedBackgroundView = selectedBg

        artworkView.translatesAutoresizingMaskIntoConstraints = false
        artworkView.contentMode = .scaleAspectFill
        artworkView.clipsToBounds = true
        artworkView.layer.cornerRadius = 8
        artworkView.backgroundColor = Theme.surface
        artworkView.tintColor = Theme.textTertiary
        artworkView.image = IconFactory.artworkPlaceholder

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        subtitleLabel.textColor = Theme.textSecondary
        subtitleLabel.lineBreakMode = .byTruncatingTail

        durationLabel.translatesAutoresizingMaskIntoConstraints = false
        durationLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        durationLabel.textColor = Theme.textTertiary
        durationLabel.setContentHuggingPriority(.required, for: .horizontal)

        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.setImage(IconFactory.image(.more, size: 20, color: Theme.textSecondary), for: .normal)
        moreButton.tintColor = Theme.textSecondary
        moreButton.addTarget(self, action: #selector(handleMore), for: .touchUpInside)

        contentView.addSubview(artworkView)
        contentView.addSubview(titleLabel)
        contentView.addSubview(subtitleLabel)
        contentView.addSubview(durationLabel)
        contentView.addSubview(moreButton)

        NSLayoutConstraint.activate([
            artworkView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            artworkView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            artworkView.widthAnchor.constraint(equalToConstant: 48),
            artworkView.heightAnchor.constraint(equalToConstant: 48),

            moreButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            moreButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 36),
            moreButton.heightAnchor.constraint(equalToConstant: 36),

            durationLabel.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -4),
            durationLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            titleLabel.leadingAnchor.constraint(equalTo: artworkView.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: durationLabel.leadingAnchor, constant: -8),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: durationLabel.leadingAnchor, constant: -8),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3)
        ])
    }

    func configure(with track: Track, isActive: Bool = false, onMore: @escaping () -> Void) {
        self.onMoreTap = onMore
        titleLabel.text = track.title
        titleLabel.textColor = isActive ? Theme.accent : Theme.textPrimary
        subtitleLabel.textColor = Theme.textSecondary
        durationLabel.textColor = Theme.textTertiary
        artworkView.backgroundColor = Theme.surface
        selectedBackgroundView?.backgroundColor = Theme.elevated

        var subParts: [String] = [track.artist]
        if LibraryStore.shared.localFileURL(for: track.id) != nil {
            subParts.append("Offline")
        } else if let q = track.qualityLabel, !q.isEmpty {
            subParts.append(q)
        }
        subtitleLabel.text = subParts.joined(separator: " • ")
        durationLabel.text = track.formattedDuration

        imageTask?.cancel()
        if let url = track.artworkURL {
            imageTask = ImageLoader.shared.load(url) { [weak self] img in
                if let img = img {
                    self?.artworkView.image = img
                }
            }
        }
    }

    @objc private func handleMore() {
        onMoreTap?()
    }
}

enum TrackMenuHelper {
    static func presentMenu(for track: Track, from viewController: UIViewController) {
        let sheet = UIAlertController(title: track.title, message: track.artist, preferredStyle: .actionSheet)

        let pm = AudioPlayerManager.shared
        if track.source == .youtubeMusic {
            let ignoresJioSaavn = LibraryStore.shared.prefersOriginalAudio(for: track.id)
            if ignoresJioSaavn {
                sheet.addAction(UIAlertAction(
                    title: L10n.t("Allow JioSaavn for This Song Again", "Volver a usar JioSaavn en esta canción"),
                    style: .default
                ) { _ in
                    LibraryStore.shared.setPrefersOriginalAudio(false, for: track.id)
                    if pm.currentTrack?.id == track.id {
                        AudioPlayerManager.shared.reloadCurrentTrackWithAddonAudio()
                    }
                })
            } else {
                sheet.addAction(UIAlertAction(
                    title: L10n.t("Ignore JioSaavn for This Song (Always)", "Ignorar JioSaavn en esta canción (siempre)"),
                    style: .default
                ) { _ in
                    LibraryStore.shared.setPrefersOriginalAudio(true, for: track.id)
                    if pm.currentTrack?.id == track.id && pm.isUsingExternalAudio {
                        AudioPlayerManager.shared.reloadCurrentTrackWithOriginalAudio()
                    }
                })
            }
        }

        sheet.addAction(UIAlertAction(title: L10n.t("Play Next", "Reproducir a continuación"), style: .default) { _ in
            AudioPlayerManager.shared.playNext(track)
        })

        sheet.addAction(UIAlertAction(title: L10n.t("Add to Queue", "Añadir a la cola"), style: .default) { _ in
            AudioPlayerManager.shared.addToQueue(track)
        })

        let isFav = LibraryStore.shared.isFavorite(track)
        sheet.addAction(UIAlertAction(title: isFav ? L10n.t("Remove from Favorites", "Quitar de Favoritos") : L10n.t("Add to Favorites", "Añadir a Favoritos"), style: .default) { _ in
            LibraryStore.shared.toggleFavorite(track)
        })

        let isDownloaded = LibraryStore.shared.localFileURL(for: track.id) != nil
        if isDownloaded {
            sheet.addAction(UIAlertAction(title: L10n.t("Remove Offline Download", "Eliminar descarga offline"), style: .destructive) { _ in
                LibraryStore.shared.removeDownload(trackId: track.id)
            })
        } else {
            sheet.addAction(UIAlertAction(title: L10n.t("Download for Offline", "Descargar para escuchar offline"), style: .default) { _ in
                DownloadManager.shared.download(track: track) { _, msg in
                    let alert = UIAlertController(title: L10n.t("Download", "Descarga"), message: msg, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    viewController.present(alert, animated: true)
                }
            })
        }

        sheet.addAction(UIAlertAction(title: L10n.t("Add to Playlist...", "Añadir a una playlist..."), style: .default) { _ in
            presentPlaylistPicker(for: track, from: viewController)
        })

        if pm.currentTrack?.id == track.id {
            let timerLabel: String
            if let summary = pm.sleepTimerSummary {
                timerLabel = L10n.t("Sleep Timer (\(summary))", "Temporizador (\(summary))")
            } else {
                timerLabel = L10n.t("Sleep Timer", "Temporizador de apagado")
            }
            sheet.addAction(UIAlertAction(title: timerLabel, style: .default) { _ in
                presentSleepTimerMenu(from: viewController)
            })
        }

        sheet.addAction(UIAlertAction(title: L10n.t("Cancel", "Cancelar"), style: .cancel))

        if let pop = sheet.popoverPresentationController {
            pop.sourceView = viewController.view
            pop.sourceRect = CGRect(x: viewController.view.bounds.midX, y: viewController.view.bounds.midY, width: 1, height: 1)
        }
        viewController.present(sheet, animated: true)
    }

    private static func presentPlaylistPicker(for track: Track, from viewController: UIViewController) {
        let playlists = LibraryStore.shared.playlists
        let sheet = UIAlertController(title: "Add to Playlist", message: nil, preferredStyle: .actionSheet)
        for pl in playlists {
            sheet.addAction(UIAlertAction(title: pl.name, style: .default) { _ in
                LibraryStore.shared.addTrack(track, toPlaylistId: pl.id)
            })
        }
        sheet.addAction(UIAlertAction(title: "+ New Playlist", style: .default) { _ in
            let alert = UIAlertController(title: "New Playlist", message: "Playlist name", preferredStyle: .alert)
            alert.addTextField { $0.placeholder = "My Playlist" }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Create", style: .default) { _ in
                if let name = alert.textFields?.first?.text, !name.isEmpty {
                    LibraryStore.shared.createPlaylist(name: name, initialTrack: track)
                }
            })
            viewController.present(alert, animated: true)
        })
        sheet.addAction(UIAlertAction(title: L10n.t("Cancel", "Cancelar"), style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = viewController.view
            pop.sourceRect = CGRect(x: viewController.view.bounds.midX, y: viewController.view.bounds.midY, width: 1, height: 1)
        }
        viewController.present(sheet, animated: true)
    }

    static func presentSleepTimerMenu(from viewController: UIViewController) {
        let pm = AudioPlayerManager.shared
        let sheet = UIAlertController(
            title: L10n.t("Sleep Timer", "Temporizador de apagado"),
            message: pm.sleepTimerSummary.map { L10n.t("Active: \($0)", "Activo: \($0)") },
            preferredStyle: .actionSheet
        )
        for mins in [5, 15, 30, 45, 60] {
            sheet.addAction(UIAlertAction(title: "\(mins) \(L10n.t("minutes", "minutos"))", style: .default) { _ in
                pm.setSleepTimer(minutes: mins)
            })
        }
        sheet.addAction(UIAlertAction(title: L10n.t("When Current Track Ends", "Al terminar esta canción"), style: .default) { _ in
            pm.setSleepTimerAtEndOfTrack()
        })
        if pm.isSleepTimerActive {
            sheet.addAction(UIAlertAction(title: L10n.t("Turn Off Timer", "Desactivar temporizador"), style: .destructive) { _ in
                pm.cancelSleepTimer()
            })
        }
        sheet.addAction(UIAlertAction(title: L10n.t("Cancel", "Cancelar"), style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = viewController.view
            pop.sourceRect = CGRect(x: viewController.view.bounds.midX, y: viewController.view.bounds.midY, width: 1, height: 1)
        }
        viewController.present(sheet, animated: true)
    }

    /// Apple Music-style swipe-right action on track rows (respects `swipeToPlayNext` setting).
    static func makeLeadingSwipeConfiguration(for track: Track) -> UISwipeActionsConfiguration {
        let playNext = LibraryStore.shared.swipeToPlayNext
        let title = playNext
            ? L10n.t("Play Next", "Siguiente")
            : L10n.t("Play Last", "A la cola")
        let action = UIContextualAction(style: .normal, title: title) { _, _, completion in
            if playNext {
                AudioPlayerManager.shared.playNext(track)
            } else {
                AudioPlayerManager.shared.addToQueue(track)
            }
            completion(true)
        }
        action.backgroundColor = playNext
            ? UIColor(red: 0.35, green: 0.34, blue: 0.84, alpha: 1.0)
            : UIColor(red: 1.0, green: 0.58, blue: 0.0, alpha: 1.0)
        return UISwipeActionsConfiguration(actions: [action])
    }
}
