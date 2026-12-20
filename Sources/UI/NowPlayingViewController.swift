import MediaPlayer
import UIKit

final class NowPlayingViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private enum OverlayMode {
        case artwork
        case lyrics
        case queue
    }

    private var mode: OverlayMode = .artwork
    private var isScrubbing = false
    private var lastTrackId: String?
    private var lyricsResult: LyricsResult?
    private var activeLyricIndex: Int = -1
    private var imageTask: URLSessionDataTask?

    private let backdropImageView = UIImageView()
    private let backdropBlur = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let dismissButton = UIButton(type: .system)
    private let sourceHeaderLabel = UILabel()
    private let moreButton = UIButton(type: .system)

    private let artworkContainer = UIView()
    private let artworkImageView = UIImageView()
    private let overlayTableView = UITableView(frame: .zero, style: .plain)
    private let emptyOverlayLabel = UILabel()

    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let qualityBadge = UILabel()
    private let favoriteButton = UIButton(type: .system)

    private let progressSlider = UISlider()
    private let elapsedLabel = UILabel()
    private let remainingLabel = UILabel()

    private let prevButton = UIButton(type: .system)
    private let playPauseButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let shuffleButton = UIButton(type: .system)
    private let repeatButton = UIButton(type: .system)
    private let loadingSpinner = UIActivityIndicatorView(style: .whiteLarge)

    private let volumeView = MPVolumeView()
    private let lyricsToggleButton = UIButton(type: .system)
    private let queueToggleButton = UIButton(type: .system)

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        setupUI()
        observePlayer()
        refreshPlayerState()
        refreshTime()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupUI() {
        backdropImageView.translatesAutoresizingMaskIntoConstraints = false
        backdropImageView.contentMode = .scaleAspectFill
        backdropImageView.clipsToBounds = true
        backdropImageView.alpha = 0.55

        backdropBlur.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(backdropImageView)
        view.addSubview(backdropBlur)

        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        dismissButton.setImage(IconFactory.image(.chevronDown, size: 24, color: .white), for: .normal)
        dismissButton.tintColor = .white
        dismissButton.addTarget(self, action: #selector(handleDismiss), for: .touchUpInside)

        sourceHeaderLabel.translatesAutoresizingMaskIntoConstraints = false
        sourceHeaderLabel.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        sourceHeaderLabel.textColor = Theme.textSecondary
        sourceHeaderLabel.textAlignment = .center

        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.setImage(IconFactory.image(.more, size: 22, color: .white), for: .normal)
        moreButton.tintColor = .white
        moreButton.addTarget(self, action: #selector(handleMore), for: .touchUpInside)

        artworkContainer.translatesAutoresizingMaskIntoConstraints = false
        artworkContainer.layer.shadowColor = UIColor.black.cgColor
        artworkContainer.layer.shadowOpacity = 0.55
        artworkContainer.layer.shadowRadius = 22
        artworkContainer.layer.shadowOffset = CGSize(width: 0, height: 12)

        artworkImageView.translatesAutoresizingMaskIntoConstraints = false
        artworkImageView.contentMode = .scaleAspectFill
        artworkImageView.clipsToBounds = true
        artworkImageView.layer.cornerRadius = 16
        artworkImageView.backgroundColor = Theme.surface
        artworkImageView.image = IconFactory.image(.musicNote, size: 64, color: Theme.textTertiary)
        artworkImageView.tintColor = Theme.textTertiary
        artworkContainer.addSubview(artworkImageView)

        overlayTableView.translatesAutoresizingMaskIntoConstraints = false
        overlayTableView.backgroundColor = UIColor(white: 0.0, alpha: 0.35)
        overlayTableView.layer.cornerRadius = 16
        overlayTableView.separatorColor = Theme.separator
        overlayTableView.dataSource = self
        overlayTableView.delegate = self
        overlayTableView.register(TrackTableViewCell.self, forCellReuseIdentifier: TrackTableViewCell.reuseId)
        overlayTableView.register(UITableViewCell.self, forCellReuseIdentifier: "LyricCell")
        overlayTableView.isHidden = true
        overlayTableView.tableFooterView = UIView()

        emptyOverlayLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyOverlayLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        emptyOverlayLabel.textColor = Theme.textSecondary
        emptyOverlayLabel.textAlignment = .center
        emptyOverlayLabel.numberOfLines = 0
        emptyOverlayLabel.isHidden = true

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 21, weight: .bold)
        titleLabel.textColor = .white

        artistLabel.translatesAutoresizingMaskIntoConstraints = false
        artistLabel.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        artistLabel.textColor = Theme.textSecondary

        qualityBadge.translatesAutoresizingMaskIntoConstraints = false
        qualityBadge.font = UIFont.systemFont(ofSize: 10, weight: .bold)
        qualityBadge.textColor = Theme.textPrimary
        qualityBadge.backgroundColor = UIColor(white: 1.0, alpha: 0.14)
        qualityBadge.layer.cornerRadius = 5
        qualityBadge.layer.masksToBounds = true
        qualityBadge.textAlignment = .center

        favoriteButton.translatesAutoresizingMaskIntoConstraints = false
        favoriteButton.tintColor = Theme.accent
        favoriteButton.addTarget(self, action: #selector(handleFavorite), for: .touchUpInside)

        progressSlider.translatesAutoresizingMaskIntoConstraints = false
        progressSlider.minimumTrackTintColor = .white
        progressSlider.maximumTrackTintColor = UIColor(white: 1.0, alpha: 0.25)
        progressSlider.thumbTintColor = .white
        progressSlider.addTarget(self, action: #selector(sliderTouchDown), for: .touchDown)
        progressSlider.addTarget(self, action: #selector(sliderValueChanged), for: .valueChanged)
        progressSlider.addTarget(self, action: #selector(sliderTouchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])

        elapsedLabel.translatesAutoresizingMaskIntoConstraints = false
        elapsedLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        elapsedLabel.textColor = Theme.textSecondary
        elapsedLabel.text = "0:00"

        remainingLabel.translatesAutoresizingMaskIntoConstraints = false
        remainingLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        remainingLabel.textColor = Theme.textSecondary
        remainingLabel.text = "-0:00"

        shuffleButton.translatesAutoresizingMaskIntoConstraints = false
        shuffleButton.setImage(IconFactory.image(.shuffle, size: 22, color: .white), for: .normal)
        shuffleButton.addTarget(self, action: #selector(handleShuffle), for: .touchUpInside)

        prevButton.translatesAutoresizingMaskIntoConstraints = false
        prevButton.setImage(IconFactory.image(.previous, size: 32, color: .white), for: .normal)
        prevButton.tintColor = .white
        prevButton.addTarget(self, action: #selector(handlePrev), for: .touchUpInside)

        playPauseButton.translatesAutoresizingMaskIntoConstraints = false
        playPauseButton.setImage(IconFactory.image(.play, size: 46, color: .white), for: .normal)
        playPauseButton.tintColor = .white
        playPauseButton.addTarget(self, action: #selector(handlePlayPause), for: .touchUpInside)

        loadingSpinner.translatesAutoresizingMaskIntoConstraints = false
        loadingSpinner.hidesWhenStopped = true

        nextButton.translatesAutoresizingMaskIntoConstraints = false
        nextButton.setImage(IconFactory.image(.next, size: 32, color: .white), for: .normal)
        nextButton.tintColor = .white
        nextButton.addTarget(self, action: #selector(handleNext), for: .touchUpInside)

        repeatButton.translatesAutoresizingMaskIntoConstraints = false
        repeatButton.setImage(IconFactory.image(.repeatMode, size: 22, color: .white), for: .normal)
        repeatButton.addTarget(self, action: #selector(handleRepeat), for: .touchUpInside)

        volumeView.translatesAutoresizingMaskIntoConstraints = false
        volumeView.tintColor = .white

        lyricsToggleButton.translatesAutoresizingMaskIntoConstraints = false
        lyricsToggleButton.setImage(IconFactory.image(.lyrics, size: 22, color: .white), for: .normal)
        lyricsToggleButton.setTitle(" Letras", for: .normal)
        lyricsToggleButton.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        lyricsToggleButton.tintColor = Theme.textSecondary
        lyricsToggleButton.addTarget(self, action: #selector(handleToggleLyrics), for: .touchUpInside)

        queueToggleButton.translatesAutoresizingMaskIntoConstraints = false
        queueToggleButton.setImage(IconFactory.image(.queue, size: 22, color: .white), for: .normal)
        queueToggleButton.setTitle(" Cola", for: .normal)
        queueToggleButton.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        queueToggleButton.tintColor = Theme.textSecondary
        queueToggleButton.addTarget(self, action: #selector(handleToggleQueue), for: .touchUpInside)

        let controlsStack = UIStackView(arrangedSubviews: [shuffleButton, prevButton, playPauseButton, nextButton, repeatButton])
        controlsStack.translatesAutoresizingMaskIntoConstraints = false
        controlsStack.axis = .horizontal
        controlsStack.distribution = .equalSpacing
        controlsStack.alignment = .center

        let bottomStack = UIStackView(arrangedSubviews: [lyricsToggleButton, queueToggleButton])
        bottomStack.translatesAutoresizingMaskIntoConstraints = false
        bottomStack.axis = .horizontal
        bottomStack.distribution = .fillEqually
        bottomStack.spacing = 16

        for v in [dismissButton, sourceHeaderLabel, moreButton, artworkContainer, overlayTableView, emptyOverlayLabel,
                  titleLabel, artistLabel, qualityBadge, favoriteButton, progressSlider, elapsedLabel, remainingLabel,
                  controlsStack, loadingSpinner, volumeView, bottomStack] as [UIView] {
            view.addSubview(v)
        }

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            backdropImageView.topAnchor.constraint(equalTo: view.topAnchor),
            backdropImageView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            backdropImageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backdropImageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            backdropBlur.topAnchor.constraint(equalTo: view.topAnchor),
            backdropBlur.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            backdropBlur.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backdropBlur.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            dismissButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            dismissButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            dismissButton.widthAnchor.constraint(equalToConstant: 36),
            dismissButton.heightAnchor.constraint(equalToConstant: 36),

            moreButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            moreButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            moreButton.widthAnchor.constraint(equalToConstant: 36),
            moreButton.heightAnchor.constraint(equalToConstant: 36),

            sourceHeaderLabel.centerYAnchor.constraint(equalTo: dismissButton.centerYAnchor),
            sourceHeaderLabel.leadingAnchor.constraint(equalTo: dismissButton.trailingAnchor, constant: 8),
            sourceHeaderLabel.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -8),

            artworkContainer.topAnchor.constraint(equalTo: dismissButton.bottomAnchor, constant: 16),
            artworkContainer.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            artworkContainer.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -48),
            artworkContainer.heightAnchor.constraint(equalTo: artworkContainer.widthAnchor),
            artworkContainer.heightAnchor.constraint(lessThanOrEqualTo: safe.heightAnchor, multiplier: 0.42),

            artworkImageView.topAnchor.constraint(equalTo: artworkContainer.topAnchor),
            artworkImageView.bottomAnchor.constraint(equalTo: artworkContainer.bottomAnchor),
            artworkImageView.leadingAnchor.constraint(equalTo: artworkContainer.leadingAnchor),
            artworkImageView.trailingAnchor.constraint(equalTo: artworkContainer.trailingAnchor),

            overlayTableView.topAnchor.constraint(equalTo: dismissButton.bottomAnchor, constant: 12),
            overlayTableView.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            overlayTableView.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            overlayTableView.bottomAnchor.constraint(equalTo: titleLabel.topAnchor, constant: -14),

            emptyOverlayLabel.centerXAnchor.constraint(equalTo: overlayTableView.centerXAnchor),
            emptyOverlayLabel.centerYAnchor.constraint(equalTo: overlayTableView.centerYAnchor),
            emptyOverlayLabel.leadingAnchor.constraint(equalTo: overlayTableView.leadingAnchor, constant: 24),
            emptyOverlayLabel.trailingAnchor.constraint(equalTo: overlayTableView.trailingAnchor, constant: -24),

            favoriteButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),
            favoriteButton.topAnchor.constraint(greaterThanOrEqualTo: artworkContainer.bottomAnchor, constant: 18),
            favoriteButton.widthAnchor.constraint(equalToConstant: 36),
            favoriteButton.heightAnchor.constraint(equalToConstant: 36),

            titleLabel.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
            titleLabel.trailingAnchor.constraint(equalTo: favoriteButton.leadingAnchor, constant: -12),
            titleLabel.centerYAnchor.constraint(equalTo: favoriteButton.centerYAnchor, constant: -8),

            artistLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            artistLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            artistLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),

            qualityBadge.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            qualityBadge.topAnchor.constraint(equalTo: artistLabel.bottomAnchor, constant: 8),
            qualityBadge.heightAnchor.constraint(equalToConstant: 20),

            progressSlider.topAnchor.constraint(equalTo: qualityBadge.bottomAnchor, constant: 14),
            progressSlider.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
            progressSlider.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),

            elapsedLabel.topAnchor.constraint(equalTo: progressSlider.bottomAnchor, constant: 4),
            elapsedLabel.leadingAnchor.constraint(equalTo: progressSlider.leadingAnchor),

            remainingLabel.topAnchor.constraint(equalTo: progressSlider.bottomAnchor, constant: 4),
            remainingLabel.trailingAnchor.constraint(equalTo: progressSlider.trailingAnchor),

            controlsStack.topAnchor.constraint(equalTo: elapsedLabel.bottomAnchor, constant: 16),
            controlsStack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 28),
            controlsStack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -28),
            controlsStack.heightAnchor.constraint(equalToConstant: 56),

            loadingSpinner.centerXAnchor.constraint(equalTo: playPauseButton.centerXAnchor),
            loadingSpinner.centerYAnchor.constraint(equalTo: playPauseButton.centerYAnchor),

            volumeView.topAnchor.constraint(equalTo: controlsStack.bottomAnchor, constant: 18),
            volumeView.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
            volumeView.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),
            volumeView.heightAnchor.constraint(equalToConstant: 32),

            bottomStack.topAnchor.constraint(equalTo: volumeView.bottomAnchor, constant: 10),
            bottomStack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
            bottomStack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),
            bottomStack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -14),
            bottomStack.heightAnchor.constraint(equalToConstant: 36)
        ])
    }

    private func observePlayer() {
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPlayerState), name: .playerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshTime), name: .playerTimeDidUpdate, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPlayerState), name: .libraryDidChange, object: nil)
    }

    @objc private func refreshPlayerState() {
        let pm = AudioPlayerManager.shared
        guard let track = pm.currentTrack else { return }

        titleLabel.text = track.title
        artistLabel.text = track.artist
        sourceHeaderLabel.text = pm.activeSourceName.uppercased()

        let badgeText = pm.activeQualityLabel.isEmpty ? "YOUTUBE MUSIC" : "  \(pm.activeQualityLabel.uppercased())  "
        qualityBadge.text = badgeText
        qualityBadge.textColor = pm.isLosslessActive ? Theme.losslessBadge : Theme.textPrimary

        let isFav = LibraryStore.shared.isFavorite(track)
        favoriteButton.setImage(IconFactory.image(isFav ? .heartFilled : .heart, size: 24, color: Theme.accent), for: .normal)

        if pm.isLoading {
            playPauseButton.isHidden = true
            loadingSpinner.startAnimating()
        } else {
            loadingSpinner.stopAnimating()
            playPauseButton.isHidden = false
            playPauseButton.setImage(IconFactory.image(pm.isPlaying ? .pause : .play, size: 46, color: .white), for: .normal)
        }

        shuffleButton.tintColor = pm.isShuffleEnabled ? Theme.accent : Theme.textSecondary
        switch pm.repeatMode {
        case .off: repeatButton.tintColor = Theme.textSecondary
        case .all: repeatButton.tintColor = Theme.accent
        case .one: repeatButton.tintColor = Theme.losslessBadge
        }

        UIView.animate(withDuration: 0.25) {
            self.artworkContainer.transform = pm.isPlaying ? .identity : CGAffineTransform(scaleX: 0.90, y: 0.90)
        }

        if lastTrackId != track.id {
            lastTrackId = track.id
            lyricsResult = nil
            activeLyricIndex = -1
            imageTask?.cancel()
            imageTask = ImageLoader.shared.load(track.highResArtworkURL ?? track.artworkURL) { [weak self] img in
                if let img = img {
                    self?.artworkImageView.image = img
                    self?.backdropImageView.image = img
                }
            }
            LyricsService.shared.fetchLyrics(for: track) { [weak self] res in
                self?.lyricsResult = res
                if self?.mode == .lyrics {
                    self?.updateOverlayVisibility()
                }
            }
        }

        if mode == .queue {
            overlayTableView.reloadData()
        }
    }

    @objc private func refreshTime() {
        let pm = AudioPlayerManager.shared
        if !isScrubbing {
            progressSlider.minimumValue = 0
            progressSlider.maximumValue = Float(max(pm.duration, 1))
            progressSlider.value = Float(pm.currentTime)
            elapsedLabel.text = formatTime(pm.currentTime)
            remainingLabel.text = "-\(formatTime(max(0, pm.duration - pm.currentTime)))"
        }

        if mode == .lyrics, let res = lyricsResult, res.isSynced {
            var newIdx = -1
            for (i, line) in res.lines.enumerated() {
                if let t = line.time, t <= pm.currentTime + 0.25 {
                    newIdx = i
                } else {
                    break
                }
            }
            if newIdx != activeLyricIndex {
                activeLyricIndex = newIdx
                overlayTableView.reloadData()
                if newIdx >= 0 && newIdx < res.lines.count {
                    overlayTableView.scrollToRow(at: IndexPath(row: newIdx, section: 0), at: .middle, animated: true)
                }
            }
        }
    }

    private func updateOverlayVisibility() {
        artworkContainer.isHidden = (mode != .artwork)
        overlayTableView.isHidden = (mode == .artwork)
        lyricsToggleButton.tintColor = (mode == .lyrics) ? Theme.accent : Theme.textSecondary
        queueToggleButton.tintColor = (mode == .queue) ? Theme.accent : Theme.textSecondary

        if mode == .lyrics {
            let empty = (lyricsResult?.lines.isEmpty ?? true)
            emptyOverlayLabel.isHidden = !empty
            emptyOverlayLabel.text = "No se encontraron letras para esta canción."
        } else if mode == .queue {
            emptyOverlayLabel.isHidden = !AudioPlayerManager.shared.queue.isEmpty
            emptyOverlayLabel.text = "La cola está vacía."
        } else {
            emptyOverlayLabel.isHidden = true
        }
        overlayTableView.reloadData()
    }

    private func formatTime(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: - Actions

    @objc private func handleDismiss() { dismiss(animated: true) }
    @objc private func handlePlayPause() { AudioPlayerManager.shared.togglePlayPause() }
    @objc private func handleNext() { AudioPlayerManager.shared.nextTrack() }
    @objc private func handlePrev() { AudioPlayerManager.shared.previousTrack() }
    @objc private func handleShuffle() { AudioPlayerManager.shared.toggleShuffle() }
    @objc private func handleRepeat() { AudioPlayerManager.shared.cycleRepeatMode() }

    @objc private func handleFavorite() {
        if let track = AudioPlayerManager.shared.currentTrack {
            LibraryStore.shared.toggleFavorite(track)
        }
    }

    @objc private func handleMore() {
        if let track = AudioPlayerManager.shared.currentTrack {
            TrackMenuHelper.presentMenu(for: track, from: self)
        }
    }

    @objc private func handleToggleLyrics() {
        mode = (mode == .lyrics) ? .artwork : .lyrics
        updateOverlayVisibility()
    }

    @objc private func handleToggleQueue() {
        mode = (mode == .queue) ? .artwork : .queue
        updateOverlayVisibility()
    }

    @objc private func sliderTouchDown() { isScrubbing = true }

    @objc private func sliderValueChanged() {
        let val = TimeInterval(progressSlider.value)
        elapsedLabel.text = formatTime(val)
        remainingLabel.text = "-\(formatTime(max(0, AudioPlayerManager.shared.duration - val)))"
    }

    @objc private func sliderTouchUp() {
        isScrubbing = false
        AudioPlayerManager.shared.seek(to: TimeInterval(progressSlider.value))
    }

    // MARK: - UITableViewDataSource / Delegate (Lyrics & Queue)

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch mode {
        case .artwork: return 0
        case .lyrics: return lyricsResult?.lines.count ?? 0
        case .queue: return AudioPlayerManager.shared.queue.count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if mode == .lyrics {
            let cell = tableView.dequeueReusableCell(withIdentifier: "LyricCell", for: indexPath)
            cell.backgroundColor = .clear
            cell.selectionStyle = .none
            if let line = lyricsResult?.lines[indexPath.row] {
                let isCurrent = (indexPath.row == activeLyricIndex)
                cell.textLabel?.text = line.text
                cell.textLabel?.numberOfLines = 0
                cell.textLabel?.textAlignment = .center
                cell.textLabel?.font = UIFont.systemFont(ofSize: isCurrent ? 21 : 17, weight: isCurrent ? .bold : .medium)
                cell.textLabel?.textColor = isCurrent ? .white : UIColor(white: 1.0, alpha: 0.45)
            }
            return cell
        }

        let cell = tableView.dequeueReusableCell(withIdentifier: TrackTableViewCell.reuseId, for: indexPath) as! TrackTableViewCell
        let pm = AudioPlayerManager.shared
        let track = pm.queue[indexPath.row]
        cell.configure(with: track, isActive: indexPath.row == pm.currentIndex) { [weak self] in
            guard let self = self else { return }
            TrackMenuHelper.presentMenu(for: track, from: self)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return mode == .queue ? 64 : UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if mode == .queue {
            AudioPlayerManager.shared.jumpToQueueIndex(indexPath.row)
        } else if mode == .lyrics, let time = lyricsResult?.lines[indexPath.row].time {
            AudioPlayerManager.shared.seek(to: time)
        }
    }
}
