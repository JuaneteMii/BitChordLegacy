import UIKit

final class MiniPlayerBar: UIView {
    var onTap: (() -> Void)?
    var miniArtworkImageView: UIImageView { artworkView }

    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let topDivider = UIView()
    private let artworkView = UIImageView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let playPauseButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .white)
    private let progressBar = UIProgressView(progressViewStyle: .bar)

    private var imageTask: URLSessionDataTask?
    private var lastTrackId: String?
    private var didTriggerSwipeOpen = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
        observePlayer()
        refreshState()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupUI()
        observePlayer()
        refreshState()
    }

    private func setupUI() {
        layer.cornerRadius = 0
        layer.masksToBounds = true
        layer.borderWidth = 0

        blurView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(blurView)

        topDivider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topDivider)

        artworkView.translatesAutoresizingMaskIntoConstraints = false
        artworkView.contentMode = .scaleAspectFill
        artworkView.clipsToBounds = true
        artworkView.layer.cornerRadius = 7
        artworkView.backgroundColor = Theme.elevated
        artworkView.tintColor = Theme.textTertiary
        artworkView.image = IconFactory.artworkPlaceholder

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary

        artistLabel.translatesAutoresizingMaskIntoConstraints = false
        artistLabel.font = UIFont.systemFont(ofSize: 12, weight: .regular)
        artistLabel.textColor = Theme.textSecondary

        playPauseButton.translatesAutoresizingMaskIntoConstraints = false
        playPauseButton.tintColor = Theme.textPrimary
        playPauseButton.addTarget(self, action: #selector(handlePlayPause), for: .touchUpInside)

        nextButton.translatesAutoresizingMaskIntoConstraints = false
        nextButton.setImage(IconFactory.image(.next, size: 20, color: .white), for: .normal)
        nextButton.tintColor = Theme.textPrimary
        nextButton.addTarget(self, action: #selector(handleNext), for: .touchUpInside)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true

        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.progressTintColor = Theme.accent
        progressBar.trackTintColor = UIColor(white: 1.0, alpha: 0.12)

        addSubview(artworkView)
        addSubview(titleLabel)
        addSubview(artistLabel)
        addSubview(playPauseButton)
        addSubview(spinner)
        addSubview(nextButton)
        addSubview(progressBar)

        NSLayoutConstraint.activate([
            blurView.topAnchor.constraint(equalTo: topAnchor),
            blurView.bottomAnchor.constraint(equalTo: bottomAnchor),
            blurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: trailingAnchor),

            topDivider.topAnchor.constraint(equalTo: topAnchor),
            topDivider.leadingAnchor.constraint(equalTo: leadingAnchor),
            topDivider.trailingAnchor.constraint(equalTo: trailingAnchor),
            topDivider.heightAnchor.constraint(equalToConstant: 0.5),

            artworkView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            artworkView.centerYAnchor.constraint(equalTo: centerYAnchor),
            artworkView.widthAnchor.constraint(equalToConstant: 42),
            artworkView.heightAnchor.constraint(equalToConstant: 42),

            nextButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            nextButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            nextButton.widthAnchor.constraint(equalToConstant: 34),
            nextButton.heightAnchor.constraint(equalToConstant: 34),

            playPauseButton.trailingAnchor.constraint(equalTo: nextButton.leadingAnchor, constant: -4),
            playPauseButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            playPauseButton.widthAnchor.constraint(equalToConstant: 36),
            playPauseButton.heightAnchor.constraint(equalToConstant: 36),

            spinner.centerXAnchor.constraint(equalTo: playPauseButton.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: playPauseButton.centerYAnchor),

            titleLabel.leadingAnchor.constraint(equalTo: artworkView.trailingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(equalTo: playPauseButton.leadingAnchor, constant: -8),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 11),

            artistLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            artistLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            artistLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),

            progressBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            progressBar.bottomAnchor.constraint(equalTo: bottomAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleBarTap))
        addGestureRecognizer(tap)
        let swipeUpPan = UIPanGestureRecognizer(target: self, action: #selector(handleBarSwipeUp(_:)))
        addGestureRecognizer(swipeUpPan)
        applyTheme()
    }

    @objc private func applyTheme() {
        let light = Theme.isLight
        // Clear background so the frosted-glass UIVisualEffectView blur shines through cleanly (Apple Music style)
        backgroundColor = .clear
        if #available(iOS 13.0, *) {
            blurView.effect = UIBlurEffect(style: light ? .systemChromeMaterialLight : .systemChromeMaterialDark)
        } else {
            blurView.effect = UIBlurEffect(style: light ? .extraLight : .dark)
        }
        topDivider.backgroundColor = light ? UIColor(white: 0.0, alpha: 0.12) : UIColor(white: 1.0, alpha: 0.12)
        titleLabel.textColor = Theme.textPrimary
        artistLabel.textColor = Theme.textSecondary
        playPauseButton.tintColor = Theme.textPrimary
        nextButton.setImage(IconFactory.image(.next, size: 20, color: .white), for: .normal)
        nextButton.tintColor = Theme.textPrimary
        let pm = AudioPlayerManager.shared
        let icon: IconFactory.Name = pm.isPlaying ? .pause : .play
        playPauseButton.setImage(IconFactory.image(icon, size: 22, color: .white), for: .normal)
        spinner.style = light ? .gray : .white
        progressBar.trackTintColor = light ? UIColor(white: 0.0, alpha: 0.10) : UIColor(white: 1.0, alpha: 0.12)
    }

    private func observePlayer() {
        NotificationCenter.default.addObserver(self, selector: #selector(refreshState), name: .playerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshTime), name: .playerTimeDidUpdate, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: .themeDidChange, object: nil)
    }

    @objc private func refreshState() {
        let pm = AudioPlayerManager.shared
        guard let track = pm.currentTrack else {
            isHidden = true
            return
        }
        isHidden = false
        titleLabel.text = track.title
        artistLabel.text = pm.activeQualityLabel.isEmpty ? track.artist : "\(track.artist) • \(pm.activeQualityLabel)"

        if pm.isLoading {
            playPauseButton.isHidden = true
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
            playPauseButton.isHidden = false
            let icon: IconFactory.Name = pm.isPlaying ? .pause : .play
            playPauseButton.setImage(IconFactory.image(icon, size: 22, color: .white), for: .normal)
        }

        if lastTrackId != track.id {
            lastTrackId = track.id
            imageTask?.cancel()
            artworkView.image = IconFactory.artworkPlaceholder
            imageTask = ImageLoader.shared.load(track.artworkURL) { [weak self] img in
                if let img = img {
                    self?.artworkView.image = img
                }
            }
        }
    }

    @objc private func refreshTime() {
        let pm = AudioPlayerManager.shared
        if pm.duration > 0 {
            progressBar.setProgress(Float(pm.currentTime / pm.duration), animated: false)
        } else {
            progressBar.setProgress(0, animated: false)
        }
    }

    @objc private func handlePlayPause() {
        AudioPlayerManager.shared.togglePlayPause()
    }

    @objc private func handleNext() {
        AudioPlayerManager.shared.nextTrack()
    }

    @objc private func handleBarSwipeUp(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            didTriggerSwipeOpen = false
        case .changed:
            guard !didTriggerSwipeOpen else { return }
            let tr = pan.translation(in: self)
            if tr.y < -14 && abs(tr.y) > abs(tr.x) {
                didTriggerSwipeOpen = true
                onTap?()
            }
        case .ended, .cancelled, .failed:
            didTriggerSwipeOpen = false
        default:
            break
        }
    }

    @objc private func handleBarTap() {
        UIView.animate(withDuration: 0.08, animations: {
            self.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        }) { _ in
            UIView.animate(withDuration: 0.22) {
                self.transform = .identity
            }
            self.onTap?()
        }
    }
}
