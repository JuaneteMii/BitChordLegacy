import AVKit
import MediaPlayer
import UIKit

/// Apple Music / BitChord-inspired full-screen Now Playing view controller (100% UIKit, iOS 12.0+).
final class NowPlayingViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, NowPlayingArtworkMorphTarget {
    var morphArtworkView: UIImageView {
        return (mode == .artwork || isPad) ? artworkImageView : compactArtwork
    }
    var morphArtworkShadowContainer: UIView? {
        return (mode == .artwork || isPad) ? artworkContainer : nil
    }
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
    private var isLyricsControlsHidden = false
    private var isUserScrollingLyrics = false
    private var lyricsAutoHideTimer: Timer?
    private var lyricsScrollResyncTimer: Timer?
    private var overlayBottomToSliderConstraint: NSLayoutConstraint?
    private var overlayBottomToSafeConstraint: NSLayoutConstraint?
    private var lyricsTopToCompactHeaderConstraint: NSLayoutConstraint?
    private var lyricsTopToQueueHeaderConstraint: NSLayoutConstraint?
    private let lyricsView = FluidAppleLyricsView()
    private let lyricsContainerView = UIView()
    private let lyricsBottomTapZone = UIView()
    private var transportStackRef: UIStackView?
    private var bottomBarRef: UIStackView?
    private var routePickerRef: AVRoutePickerView?
    private let legacyDimView = UIView()
    private let legacyCardView = UIView()

    var forceCompactPhoneLayout: Bool = false
    var onCustomDismiss: (() -> Void)?
    var onCustomInteractiveDrag: ((CGFloat) -> Void)?
    var onCustomInteractiveEnd: ((Bool, CGFloat) -> Void)?

    private var isLegacyPlayer: Bool {
        return LibraryStore.shared.legacyPlayerStyle
    }

    private var isUsingLegacyChrome: Bool {
        return isLegacyPlayer && (mode != .lyrics)
    }

    private var usesCustomIOS12Card: Bool {
        if forceCompactPhoneLayout { return false }
        if #available(iOS 13.0, *) {
            return false
        }
        return isLegacyPlayer && !isPad
    }

    // Ambient BitChord / Apple Music radial mesh backdrop (4 luminous color blobs sampled from artwork)
    private let meshBackdrop = ArtworkMeshBackdropView()
    private let vignetteLayer = CAGradientLayer()

    // Top grabber & compact header (visible in Lyrics / Queue modes)
    private let grabberPill = UIView()
    private let compactHeader = UIView()
    private let compactArtwork = UIImageView()
    private let compactTitle = UILabel()
    private let compactArtist = UILabel()
    private let compactMoreButton = UIButton(type: .system)

    // Main artwork stage (+ Apple Music animated cover layer)
    private let artworkContainer = UIView()
    private let artworkImageView = UIImageView()
    private var motionPlayer: AVQueuePlayer?
    private var motionLooper: AVPlayerLooper?
    private var motionLayer: AVPlayerLayer?

    // Queue controls bar (Shuffle / Repeat / Autoplay Infinity pills, Apple Music iOS 13 style)
    private let queueHeaderBar = UIView()
    private let queueTitleLabel = UILabel()
    private let shufflePill = UIButton(type: .system)
    private let repeatPill = UIButton(type: .system)
    private let autoplayPill = UIButton(type: .system)

    // Lyrics / Queue table
    private let overlayTableView = UITableView(frame: .zero, style: .plain)
    private let emptyOverlayLabel = UILabel()

    // Track info row (Apple Music layout)
    private let trackInfoStack = UIView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let favoriteButton = UIButton(type: .system)
    private let moreCircleButton = UIButton(type: .system)

    // Apple Music slim scrubber + tappable centered quality/source pill
    private let progressSlider = SlimScrubberSlider()
    private let elapsedLabel = UILabel()
    private let qualityPillButton = UIButton(type: .system)
    private let remainingLabel = UILabel()

    // Transport controls
    private let prevButton = UIButton(type: .system)
    private let playPauseButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let loadingSpinner = UIActivityIndicatorView(style: .whiteLarge)

    // Volume + bottom bar (Lyrics / AirPlay / Queue)
    private let volumeView = MPVolumeView()
    private let lyricsToggleButton = UIButton(type: .system)
    private let routePickerContainer = UIView()
    private let queueToggleButton = UIButton(type: .system)

    override var preferredStatusBarStyle: UIStatusBarStyle {
        if usesCustomIOS12Card { return .lightContent }
        return (isUsingLegacyChrome && Theme.isLight) ? .default : .lightContent
    }

    /// True only for iPad Landscape full-screen split layout (artwork/controls left + lyrics right).
    /// In iPad Portrait, Now Playing uses the big single-column layout where tapping Lyrics replaces the stage (just like Apple Music iPadOS).
    private var isPad: Bool {
        guard !forceCompactPhoneLayout && UIDevice.current.userInterfaceIdiom == .pad else { return false }
        let b = UIScreen.main.bounds
        return b.width > b.height
    }

    private var isPadPortraitFullScreen: Bool {
        guard !forceCompactPhoneLayout && UIDevice.current.userInterfaceIdiom == .pad else { return false }
        let b = UIScreen.main.bounds
        return b.height >= b.width
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        if isPad {
            mode = .lyrics
        }
        setupUI()
        setupSwipeToDismiss()
        observePlayer()
        refreshPlayerState()
        refreshTime()
        applyLegacyPlayerStyling(animated: false)
        if isPad {
            updateOverlayVisibility()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        vignetteLayer.frame = view.bounds
        motionLayer?.frame = artworkImageView.bounds
    }

    deinit {
        lyricsAutoHideTimer?.invalidate()
        lyricsScrollResyncTimer?.invalidate()
        stopAnimatedCover()
        NotificationCenter.default.removeObserver(self)
    }

    private func stopAnimatedCover() {
        motionPlayer?.pause()
        motionLayer?.removeFromSuperlayer()
        motionLayer = nil
        motionLooper = nil
        motionPlayer = nil
    }

    private func startAnimatedCover(url: URL) {
        stopAnimatedCover()
        let item = AVPlayerItem(url: url)
        let queuePlayer = AVQueuePlayer(playerItem: item)
        queuePlayer.isMuted = true
        queuePlayer.actionAtItemEnd = .none
        let looper = AVPlayerLooper(player: queuePlayer, templateItem: item)

        let layer = AVPlayerLayer(player: queuePlayer)
        layer.videoGravity = .resizeAspectFill
        layer.frame = artworkImageView.bounds
        layer.opacity = 0
        artworkImageView.layer.addSublayer(layer)

        motionPlayer = queuePlayer
        motionLooper = looper
        motionLayer = layer

        if AudioPlayerManager.shared.isPlaying {
            queuePlayer.play()
        }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.45)
        layer.opacity = 1.0
        CATransaction.commit()
    }

    private enum PanAxis { case none, verticalDismiss, horizontalArtwork }
    private var activePanAxis: PanAxis = .none
    private var adjacentArtworkContainer: UIView?
    private var adjacentArtworkImageView: UIImageView?
    private var adjacentImageTask: URLSessionDataTask?
    private var adjacentDirection: Int = 0 // +1 = next (swiping left), -1 = prev (swiping right)
    private var adjacentHasTarget: Bool = false

    private func setupSwipeToDismiss() {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePlayerPan(_:)))
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
    }

    private func adjacentTrack(forDirection dir: Int) -> Track? {
        let pm = AudioPlayerManager.shared
        let q = pm.queue
        guard !q.isEmpty else { return nil }
        let idx = pm.currentIndex + dir
        if idx >= 0 && idx < q.count { return q[idx] }
        if pm.repeatMode == .all {
            return dir > 0 ? q.first : q.last
        }
        return nil
    }

    private func prepareAdjacentArtwork(direction dir: Int) {
        if adjacentDirection == dir, adjacentArtworkContainer != nil { return }
        cleanupAdjacentArtwork()
        adjacentDirection = dir
        guard let target = adjacentTrack(forDirection: dir) else {
            adjacentHasTarget = false
            return
        }
        adjacentHasTarget = true

        let artParent = artworkContainer.superview ?? view!
        let wrap = UIView(frame: artworkContainer.frame)
        wrap.layer.shadowColor = UIColor.black.cgColor
        wrap.layer.shadowOpacity = 0.45
        wrap.layer.shadowRadius = 22
        wrap.layer.shadowOffset = CGSize(width: 0, height: 14)

        let img = UIImageView(frame: wrap.bounds)
        img.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        img.contentMode = .scaleAspectFill
        img.clipsToBounds = true
        img.layer.cornerRadius = 12
        img.image = IconFactory.artworkPlaceholder
        wrap.addSubview(img)

        let slideW = isPad ? max(artworkContainer.bounds.width + 64, 340) : max(artParent.bounds.width, 320)
        let offset = (dir > 0 ? slideW : -slideW)
        wrap.transform = CGAffineTransform(translationX: offset, y: 0).scaledBy(x: 0.90, y: 0.90)
        wrap.alpha = 0.65
        artParent.insertSubview(wrap, aboveSubview: artworkContainer)

        adjacentArtworkContainer = wrap
        adjacentArtworkImageView = img
        adjacentImageTask = ImageLoader.shared.load(target.highResArtworkURL ?? target.artworkURL) { [weak img] loaded in
            if let loaded = loaded { img?.image = loaded }
        }
    }

    private func cleanupAdjacentArtwork() {
        adjacentImageTask?.cancel()
        adjacentImageTask = nil
        adjacentArtworkContainer?.removeFromSuperview()
        adjacentArtworkContainer = nil
        adjacentArtworkImageView = nil
        adjacentDirection = 0
        adjacentHasTarget = false
    }

    @objc private func handlePlayerPan(_ pan: UIPanGestureRecognizer) {
        let coordView = view.window ?? view.superview ?? view
        let tr = pan.translation(in: coordView)
        let vel = pan.velocity(in: coordView)

        switch pan.state {
        case .began:
            activePanAxis = .none
        case .changed:
            if activePanAxis == .none {
                if abs(tr.x) < 6 && abs(tr.y) < 6 { return }
                let artParent = artworkContainer.superview ?? view!
                let touchInArt = artworkContainer.frame.insetBy(dx: -24, dy: -24).contains(pan.location(in: artParent))
                let canSwipeArt = (mode == .artwork || isPad)
                if canSwipeArt && touchInArt && abs(tr.x) > abs(tr.y) {
                    activePanAxis = .horizontalArtwork
                } else if tr.y > 0 && abs(tr.y) >= abs(tr.x) {
                    activePanAxis = .verticalDismiss
                    if let td = transitioningDelegate as? NowPlayingTransitionDelegate {
                        td.beginInteractiveDismiss(from: self)
                    }
                } else {
                    return
                }
            }

            if activePanAxis == .verticalDismiss {
                let progress = min(max(tr.y / 300.0, 0.0), 1.0)
                if let td = transitioningDelegate as? NowPlayingTransitionDelegate, td.isInteractiveDismissActive {
                    td.updateInteractiveDismiss(progress: progress)
                } else if let onDrag = onCustomInteractiveDrag {
                    onDrag(max(0, tr.y))
                } else {
                    let dy = max(0, tr.y)
                    let scale = max(0.92, 1.0 - dy / 1400.0)
                    view.transform = CGAffineTransform(translationX: 0, y: dy).scaledBy(x: scale, y: scale)
                }
            } else if activePanAxis == .horizontalArtwork {
                let dir = tr.x < 0 ? 1 : -1
                if dir != adjacentDirection {
                    prepareAdjacentArtwork(direction: dir)
                }
                let artParent = artworkContainer.superview ?? view!
                let w = isPad ? max(artworkContainer.bounds.width + 64, 340) : max(artParent.bounds.width, 320)
                if adjacentHasTarget {
                    let ratio = min(abs(tr.x) / w, 1.0)
                    let curScale = 1.0 - ratio * 0.10
                    artworkContainer.transform = CGAffineTransform(translationX: tr.x, y: 0).scaledBy(x: curScale, y: curScale)
                    artworkContainer.alpha = 1.0 - ratio * 0.35
                    trackInfoStack.alpha = max(0.35, 1.0 - ratio * 0.85)
                    let startOffset = (dir > 0 ? w : -w)
                    let adjScale = 0.90 + ratio * 0.10
                    adjacentArtworkContainer?.transform = CGAffineTransform(translationX: startOffset + tr.x, y: 0).scaledBy(x: adjScale, y: adjScale)
                    adjacentArtworkContainer?.alpha = 0.65 + ratio * 0.35
                } else {
                    // Rubber-band resistance when there is no next/previous song in the queue
                    let resisted = max(-48, min(48, tr.x * 0.24))
                    artworkContainer.transform = CGAffineTransform(translationX: resisted, y: 0)
                }
            }

        case .ended, .cancelled:
            if activePanAxis == .verticalDismiss {
                let progress = min(max(tr.y / 300.0, 0.0), 1.0)
                let shouldFinish = (pan.state == .ended) && (progress > 0.28 || vel.y > 420)
                if let td = transitioningDelegate as? NowPlayingTransitionDelegate, td.isInteractiveDismissActive {
                    td.finishInteractiveDismiss(shouldDismiss: shouldFinish, velocityY: vel.y)
                } else if let onEnd = onCustomInteractiveEnd {
                    onEnd(shouldFinish, vel.y)
                } else if shouldFinish {
                    if let custom = onCustomDismiss { custom() } else { dismiss(animated: true) }
                } else {
                    UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.5, animations: {
                        self.view.transform = .identity
                    })
                }
            } else if activePanAxis == .horizontalArtwork {
                let artParent = artworkContainer.superview ?? view!
                let w = isPad ? max(artworkContainer.bounds.width + 64, 340) : max(artParent.bounds.width, 320)
                let dir = adjacentDirection
                let shouldCommit = (pan.state == .ended) && adjacentHasTarget && (abs(tr.x) > w * 0.28 || (dir > 0 ? vel.x < -450 : vel.x > 450))
                if shouldCommit {
                    let exitX = (dir > 0 ? -w : w)
                    UIView.animate(
                        withDuration: 0.36,
                        delay: 0,
                        usingSpringWithDamping: 0.88,
                        initialSpringVelocity: 0.45,
                        animations: {
                            self.artworkContainer.transform = CGAffineTransform(translationX: exitX, y: 0).scaledBy(x: 0.88, y: 0.88)
                            self.artworkContainer.alpha = 0
                            self.adjacentArtworkContainer?.transform = .identity
                            self.adjacentArtworkContainer?.alpha = 1
                            self.trackInfoStack.alpha = 0.2
                        },
                        completion: { _ in
                            if let newImg = self.adjacentArtworkImageView?.image {
                                self.artworkImageView.image = newImg
                                self.compactArtwork.image = newImg
                                self.meshBackdrop.update(from: newImg)
                            }
                            self.artworkContainer.transform = .identity
                            self.artworkContainer.alpha = 1
                            self.cleanupAdjacentArtwork()
                            if dir > 0 { AudioPlayerManager.shared.nextTrack() }
                            else { AudioPlayerManager.shared.previousTrack() }
                            UIView.animate(withDuration: 0.25) {
                                self.trackInfoStack.alpha = 1
                            }
                        }
                    )
                } else {
                    // Smooth spring snap-back (or rubber-band bounce at queue boundary)
                    let startOffset = (dir > 0 ? w : -w)
                    UIView.animate(
                        withDuration: 0.42,
                        delay: 0,
                        usingSpringWithDamping: adjacentHasTarget ? 0.85 : 0.58,
                        initialSpringVelocity: adjacentHasTarget ? 0.4 : 0.75,
                        animations: {
                            self.artworkContainer.transform = .identity
                            self.artworkContainer.alpha = 1
                            self.trackInfoStack.alpha = 1
                            self.adjacentArtworkContainer?.transform = CGAffineTransform(translationX: startOffset, y: 0).scaledBy(x: 0.90, y: 0.90)
                            self.adjacentArtworkContainer?.alpha = 0
                        },
                        completion: { _ in
                            self.cleanupAdjacentArtwork()
                        }
                    )
                }
            }
            activePanAxis = .none
        default:
            break
        }
    }

    private func setupUI() {
        // 1. Dynamic BitChord 4-blob radial mesh backdrop
        meshBackdrop.translatesAutoresizingMaskIntoConstraints = false

        vignetteLayer.colors = [
            UIColor(white: 0.0, alpha: 0.14).cgColor,
            UIColor(white: 0.0, alpha: 0.28).cgColor,
            UIColor(white: 0.0, alpha: 0.56).cgColor
        ]
        vignetteLayer.locations = [0.0, 0.55, 1.0]

        view.addSubview(meshBackdrop)
        view.layer.addSublayer(vignetteLayer)

        // 2. Top Apple Music grabber pill
        grabberPill.translatesAutoresizingMaskIntoConstraints = false
        grabberPill.backgroundColor = UIColor(white: 1.0, alpha: 0.35)
        grabberPill.layer.cornerRadius = 2.5
        let grabTap = UITapGestureRecognizer(target: self, action: #selector(handleDismiss))
        grabberPill.isUserInteractionEnabled = true
        grabberPill.addGestureRecognizer(grabTap)

        // 3. Compact header for Lyrics / Queue modes
        compactHeader.translatesAutoresizingMaskIntoConstraints = false
        compactHeader.isHidden = true

        compactArtwork.translatesAutoresizingMaskIntoConstraints = false
        compactArtwork.contentMode = .scaleAspectFill
        compactArtwork.clipsToBounds = true
        compactArtwork.layer.cornerRadius = 8
        compactArtwork.backgroundColor = Theme.surface
        compactArtwork.isUserInteractionEnabled = true
        let artTap = UITapGestureRecognizer(target: self, action: #selector(handleCompactArtworkTap))
        compactArtwork.addGestureRecognizer(artTap)

        compactTitle.translatesAutoresizingMaskIntoConstraints = false
        compactTitle.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        compactTitle.textColor = .white

        compactArtist.translatesAutoresizingMaskIntoConstraints = false
        compactArtist.font = UIFont.systemFont(ofSize: 14, weight: .regular)
        compactArtist.textColor = UIColor(white: 1.0, alpha: 0.72)

        compactMoreButton.translatesAutoresizingMaskIntoConstraints = false
        compactMoreButton.setImage(IconFactory.image(.more, size: 18, color: .white, style: .modern), for: .normal)
        compactMoreButton.tintColor = .white
        compactMoreButton.backgroundColor = UIColor(white: 1.0, alpha: 0.14)
        compactMoreButton.layer.cornerRadius = 15
        compactMoreButton.addTarget(self, action: #selector(handleMore), for: .touchUpInside)

        compactHeader.addSubview(compactArtwork)
        compactHeader.addSubview(compactTitle)
        compactHeader.addSubview(compactArtist)
        compactHeader.addSubview(compactMoreButton)

        // 4. Main Artwork stage
        artworkContainer.translatesAutoresizingMaskIntoConstraints = false
        artworkContainer.layer.shadowColor = UIColor.black.cgColor
        artworkContainer.layer.shadowOpacity = 0.55
        artworkContainer.layer.shadowRadius = 26
        artworkContainer.layer.shadowOffset = CGSize(width: 0, height: 14)

        artworkImageView.translatesAutoresizingMaskIntoConstraints = false
        artworkImageView.contentMode = .scaleAspectFill
        artworkImageView.clipsToBounds = true
        artworkImageView.layer.cornerRadius = 12
        artworkImageView.backgroundColor = Theme.surface
        artworkImageView.image = IconFactory.artworkPlaceholder
        artworkImageView.tintColor = Theme.textTertiary
        artworkContainer.addSubview(artworkImageView)

        // 5. Queue Header Bar (Apple Music Shuffle & Repeat pills)
        queueHeaderBar.translatesAutoresizingMaskIntoConstraints = false
        queueHeaderBar.isHidden = true

        queueTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        queueTitleLabel.text = L10n.t("Playing Next", "A continuación")
        queueTitleLabel.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        queueTitleLabel.textColor = .white

        shufflePill.translatesAutoresizingMaskIntoConstraints = false
        shufflePill.setImage(IconFactory.image(.shuffle, size: 18, color: .white, style: .modern), for: .normal)
        shufflePill.layer.cornerRadius = 10
        shufflePill.addTarget(self, action: #selector(handleShuffle), for: .touchUpInside)

        repeatPill.translatesAutoresizingMaskIntoConstraints = false
        repeatPill.setImage(IconFactory.image(.repeatMode, size: 18, color: .white, style: .modern), for: .normal)
        repeatPill.layer.cornerRadius = 10
        repeatPill.addTarget(self, action: #selector(handleRepeat), for: .touchUpInside)

        autoplayPill.translatesAutoresizingMaskIntoConstraints = false
        autoplayPill.setTitle("∞", for: .normal)
        autoplayPill.titleLabel?.font = UIFont.systemFont(ofSize: 21, weight: .bold)
        autoplayPill.layer.cornerRadius = 10
        autoplayPill.addTarget(self, action: #selector(handleToggleAutoplay), for: .touchUpInside)

        queueHeaderBar.addSubview(queueTitleLabel)
        queueHeaderBar.addSubview(shufflePill)
        queueHeaderBar.addSubview(repeatPill)
        queueHeaderBar.addSubview(autoplayPill)

        // 6. Fluid Apple Music Lyrics View + Queue Table inside shared container
        lyricsContainerView.translatesAutoresizingMaskIntoConstraints = false
        lyricsContainerView.backgroundColor = .clear
        lyricsContainerView.isHidden = true

        lyricsView.translatesAutoresizingMaskIntoConstraints = false
        lyricsView.isHidden = true
        lyricsView.onSeek = { time in
            AudioPlayerManager.shared.seek(to: time)
        }

        overlayTableView.translatesAutoresizingMaskIntoConstraints = false
        overlayTableView.backgroundColor = .clear
        overlayTableView.separatorStyle = .none
        overlayTableView.showsVerticalScrollIndicator = false
        overlayTableView.dataSource = self
        overlayTableView.delegate = self
        overlayTableView.register(TrackTableViewCell.self, forCellReuseIdentifier: TrackTableViewCell.reuseId)
        overlayTableView.isHidden = true
        overlayTableView.tableFooterView = UIView()

        lyricsContainerView.addSubview(lyricsView)
        lyricsContainerView.addSubview(overlayTableView)
        NSLayoutConstraint.activate([
            lyricsView.topAnchor.constraint(equalTo: lyricsContainerView.topAnchor),
            lyricsView.bottomAnchor.constraint(equalTo: lyricsContainerView.bottomAnchor),
            lyricsView.leadingAnchor.constraint(equalTo: lyricsContainerView.leadingAnchor),
            lyricsView.trailingAnchor.constraint(equalTo: lyricsContainerView.trailingAnchor),

            overlayTableView.topAnchor.constraint(equalTo: lyricsContainerView.topAnchor),
            overlayTableView.bottomAnchor.constraint(equalTo: lyricsContainerView.bottomAnchor),
            overlayTableView.leadingAnchor.constraint(equalTo: lyricsContainerView.leadingAnchor),
            overlayTableView.trailingAnchor.constraint(equalTo: lyricsContainerView.trailingAnchor)
        ])

        lyricsBottomTapZone.translatesAutoresizingMaskIntoConstraints = false
        lyricsBottomTapZone.backgroundColor = .clear
        lyricsBottomTapZone.isHidden = true
        let bottomTap = UITapGestureRecognizer(target: self, action: #selector(handleLyricsBottomZoneTap))
        bottomTap.cancelsTouchesInView = false
        lyricsBottomTapZone.addGestureRecognizer(bottomTap)

        emptyOverlayLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyOverlayLabel.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        emptyOverlayLabel.textColor = UIColor(white: 1.0, alpha: 0.65)
        emptyOverlayLabel.textAlignment = .center
        emptyOverlayLabel.numberOfLines = 0
        emptyOverlayLabel.isHidden = true

        // 7. Track Info Row
        trackInfoStack.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = .white

        artistLabel.translatesAutoresizingMaskIntoConstraints = false
        artistLabel.font = UIFont.systemFont(ofSize: 18, weight: .regular)
        artistLabel.textColor = UIColor(white: 1.0, alpha: 0.72)

        favoriteButton.translatesAutoresizingMaskIntoConstraints = false
        favoriteButton.tintColor = .white
        favoriteButton.backgroundColor = UIColor(white: 1.0, alpha: 0.14)
        favoriteButton.layer.cornerRadius = 15
        favoriteButton.addTarget(self, action: #selector(handleFavorite), for: .touchUpInside)

        moreCircleButton.translatesAutoresizingMaskIntoConstraints = false
        moreCircleButton.setImage(IconFactory.image(.more, size: 18, color: .white, style: .modern), for: .normal)
        moreCircleButton.tintColor = .white
        moreCircleButton.backgroundColor = UIColor(white: 1.0, alpha: 0.14)
        moreCircleButton.layer.cornerRadius = 15
        moreCircleButton.addTarget(self, action: #selector(handleMore), for: .touchUpInside)

        trackInfoStack.addSubview(titleLabel)
        trackInfoStack.addSubview(artistLabel)
        trackInfoStack.addSubview(favoriteButton)
        trackInfoStack.addSubview(moreCircleButton)

        // 8. Slim Apple Music Scrubber + Timestamps + Centered Lossless/AAC Pill
        progressSlider.translatesAutoresizingMaskIntoConstraints = false
        progressSlider.minimumTrackTintColor = UIColor(white: 1.0, alpha: 0.85)
        progressSlider.maximumTrackTintColor = UIColor(white: 1.0, alpha: 0.24)
        progressSlider.addTarget(self, action: #selector(sliderTouchDown), for: .touchDown)
        progressSlider.addTarget(self, action: #selector(sliderValueChanged), for: .valueChanged)
        progressSlider.addTarget(self, action: #selector(sliderTouchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])

        elapsedLabel.translatesAutoresizingMaskIntoConstraints = false
        elapsedLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        elapsedLabel.textColor = UIColor(white: 1.0, alpha: 0.65)
        elapsedLabel.text = "0:00"

        qualityPillButton.translatesAutoresizingMaskIntoConstraints = false
        qualityPillButton.titleLabel?.font = UIFont.systemFont(ofSize: 10, weight: .bold)
        qualityPillButton.setTitleColor(UIColor(white: 1.0, alpha: 0.92), for: .normal)
        qualityPillButton.backgroundColor = UIColor(white: 1.0, alpha: 0.14)
        qualityPillButton.layer.cornerRadius = 6
        qualityPillButton.layer.masksToBounds = true
        qualityPillButton.contentEdgeInsets = UIEdgeInsets(top: 2, left: 8, bottom: 2, right: 8)
        qualityPillButton.addTarget(self, action: #selector(handleQualityPillTap), for: .touchUpInside)

        remainingLabel.translatesAutoresizingMaskIntoConstraints = false
        remainingLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        remainingLabel.textColor = UIColor(white: 1.0, alpha: 0.65)
        remainingLabel.text = "-0:00"

        // 9. Transport Controls (Apple Music big bold centered buttons)
        prevButton.translatesAutoresizingMaskIntoConstraints = false
        prevButton.setImage(IconFactory.image(.previous, size: 36, color: .white, style: .modern), for: .normal)
        prevButton.tintColor = .white
        prevButton.addTarget(self, action: #selector(handlePrev), for: .touchUpInside)

        playPauseButton.translatesAutoresizingMaskIntoConstraints = false
        playPauseButton.setImage(IconFactory.image(.play, size: 50, color: .white, style: .modern), for: .normal)
        playPauseButton.tintColor = .white
        playPauseButton.addTarget(self, action: #selector(handlePlayPause), for: .touchUpInside)

        loadingSpinner.translatesAutoresizingMaskIntoConstraints = false
        loadingSpinner.hidesWhenStopped = true

        nextButton.translatesAutoresizingMaskIntoConstraints = false
        nextButton.setImage(IconFactory.image(.next, size: 36, color: .white, style: .modern), for: .normal)
        nextButton.tintColor = .white
        nextButton.addTarget(self, action: #selector(handleNext), for: .touchUpInside)

        let transportStack: UIStackView
        if isPad {
            transportStack = UIStackView(arrangedSubviews: [shufflePill, prevButton, playPauseButton, nextButton, repeatPill])
            transportStack.distribution = .equalSpacing
        } else {
            transportStack = UIStackView(arrangedSubviews: [prevButton, playPauseButton, nextButton])
            transportStack.distribution = .equalCentering
        }
        transportStack.translatesAutoresizingMaskIntoConstraints = false
        transportStack.axis = .horizontal
        transportStack.alignment = .center

        // 10. Volume + Bottom Apple Music Bar (Lyrics · AirPlay · Queue)
        volumeView.translatesAutoresizingMaskIntoConstraints = false
        volumeView.tintColor = UIColor(white: 1.0, alpha: 0.85)
        volumeView.showsRouteButton = false

        lyricsToggleButton.translatesAutoresizingMaskIntoConstraints = false
        lyricsToggleButton.setImage(IconFactory.image(.lyrics, size: 22, color: .white, style: .modern), for: .normal)
        lyricsToggleButton.tintColor = UIColor(white: 1.0, alpha: 0.65)
        lyricsToggleButton.layer.cornerRadius = 8
        lyricsToggleButton.addTarget(self, action: #selector(handleToggleLyrics), for: .touchUpInside)

        routePickerContainer.translatesAutoresizingMaskIntoConstraints = false
        let routePicker = AVRoutePickerView()
        routePicker.translatesAutoresizingMaskIntoConstraints = false
        routePicker.tintColor = UIColor(white: 1.0, alpha: 0.72)
        routePicker.activeTintColor = Theme.accent
        if #available(iOS 13.0, *) {
            routePicker.transform = CGAffineTransform(scaleX: 1.24, y: 1.24)
        }
        self.routePickerRef = routePicker
        routePickerContainer.addSubview(routePicker)
        let routeSize: CGFloat
        if #available(iOS 13.0, *) {
            routeSize = 36
        } else {
            routeSize = 28
        }
        NSLayoutConstraint.activate([
            routePicker.centerXAnchor.constraint(equalTo: routePickerContainer.centerXAnchor),
            routePicker.centerYAnchor.constraint(equalTo: routePickerContainer.centerYAnchor),
            routePicker.widthAnchor.constraint(equalToConstant: routeSize),
            routePicker.heightAnchor.constraint(equalToConstant: routeSize)
        ])

        queueToggleButton.translatesAutoresizingMaskIntoConstraints = false
        queueToggleButton.setImage(IconFactory.image(.queue, size: 22, color: .white, style: .modern), for: .normal)
        queueToggleButton.tintColor = UIColor(white: 1.0, alpha: 0.65)
        queueToggleButton.layer.cornerRadius = 8
        queueToggleButton.addTarget(self, action: #selector(handleToggleQueue), for: .touchUpInside)

        let bottomBar = UIStackView(arrangedSubviews: isPad ? [lyricsToggleButton, queueToggleButton] : [lyricsToggleButton, routePickerContainer, queueToggleButton])
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.axis = .horizontal
        bottomBar.distribution = isPad ? .fillEqually : .equalSpacing
        bottomBar.spacing = isPad ? 14 : 0
        bottomBar.alignment = .center
        self.transportStackRef = transportStack
        self.bottomBarRef = bottomBar

        if usesCustomIOS12Card {
            view.backgroundColor = .clear
            legacyDimView.translatesAutoresizingMaskIntoConstraints = false
            legacyDimView.backgroundColor = UIColor.black.withAlphaComponent(0.45)
            let dimTap = UITapGestureRecognizer(target: self, action: #selector(handleDismiss))
            legacyDimView.addGestureRecognizer(dimTap)

            legacyCardView.translatesAutoresizingMaskIntoConstraints = false
            legacyCardView.clipsToBounds = true
            legacyCardView.layer.cornerRadius = 14
            legacyCardView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

            view.insertSubview(legacyDimView, at: 0)
            view.insertSubview(legacyCardView, aboveSubview: legacyDimView)
            NSLayoutConstraint.activate([
                legacyDimView.topAnchor.constraint(equalTo: view.topAnchor),
                legacyDimView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                legacyDimView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                legacyDimView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

                legacyCardView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
                legacyCardView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                legacyCardView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                legacyCardView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
            ])
            meshBackdrop.removeFromSuperview()
            legacyCardView.addSubview(meshBackdrop)
            vignetteLayer.removeFromSuperlayer()
            legacyCardView.layer.addSublayer(vignetteLayer)
        }

        let hostView = usesCustomIOS12Card ? legacyCardView : view!
        for v in [grabberPill, compactHeader, artworkContainer, queueHeaderBar, lyricsContainerView, emptyOverlayLabel,
                  lyricsBottomTapZone, trackInfoStack, progressSlider, elapsedLabel, qualityPillButton, remainingLabel,
                  transportStack, loadingSpinner, volumeView, bottomBar] as [UIView] {
            hostView.addSubview(v)
        }
        if isPad {
            hostView.addSubview(routePickerContainer)
        }

        let safe = usesCustomIOS12Card ? legacyCardView.safeAreaLayoutGuide : view.safeAreaLayoutGuide
        // Common constraints
        NSLayoutConstraint.activate([
            meshBackdrop.topAnchor.constraint(equalTo: hostView.topAnchor),
            meshBackdrop.bottomAnchor.constraint(equalTo: hostView.bottomAnchor),
            meshBackdrop.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
            meshBackdrop.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),

            grabberPill.topAnchor.constraint(equalTo: safe.topAnchor, constant: 10),
            grabberPill.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            grabberPill.widthAnchor.constraint(equalToConstant: 38),
            grabberPill.heightAnchor.constraint(equalToConstant: 5),

            artworkImageView.topAnchor.constraint(equalTo: artworkContainer.topAnchor),
            artworkImageView.bottomAnchor.constraint(equalTo: artworkContainer.bottomAnchor),
            artworkImageView.leadingAnchor.constraint(equalTo: artworkContainer.leadingAnchor),
            artworkImageView.trailingAnchor.constraint(equalTo: artworkContainer.trailingAnchor),

            moreCircleButton.trailingAnchor.constraint(equalTo: trackInfoStack.trailingAnchor),
            moreCircleButton.centerYAnchor.constraint(equalTo: trackInfoStack.centerYAnchor),
            moreCircleButton.widthAnchor.constraint(equalToConstant: 30),
            moreCircleButton.heightAnchor.constraint(equalToConstant: 30),

            favoriteButton.trailingAnchor.constraint(equalTo: moreCircleButton.leadingAnchor, constant: -10),
            favoriteButton.centerYAnchor.constraint(equalTo: trackInfoStack.centerYAnchor),
            favoriteButton.widthAnchor.constraint(equalToConstant: 30),
            favoriteButton.heightAnchor.constraint(equalToConstant: 30),

            titleLabel.leadingAnchor.constraint(equalTo: trackInfoStack.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: favoriteButton.leadingAnchor, constant: -12),
            titleLabel.topAnchor.constraint(equalTo: trackInfoStack.topAnchor, constant: 2),

            artistLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            artistLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            artistLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),

            loadingSpinner.centerXAnchor.constraint(equalTo: playPauseButton.centerXAnchor),
            loadingSpinner.centerYAnchor.constraint(equalTo: playPauseButton.centerYAnchor),

            emptyOverlayLabel.centerXAnchor.constraint(equalTo: overlayTableView.centerXAnchor),
            emptyOverlayLabel.centerYAnchor.constraint(equalTo: overlayTableView.centerYAnchor),
            emptyOverlayLabel.leadingAnchor.constraint(equalTo: overlayTableView.leadingAnchor, constant: 24),
            emptyOverlayLabel.trailingAnchor.constraint(equalTo: overlayTableView.trailingAnchor, constant: -24),

            lyricsToggleButton.widthAnchor.constraint(equalToConstant: 40),
            lyricsToggleButton.heightAnchor.constraint(equalToConstant: 36),
            routePickerContainer.widthAnchor.constraint(equalToConstant: 40),
            routePickerContainer.heightAnchor.constraint(equalToConstant: 36),
            queueToggleButton.widthAnchor.constraint(equalToConstant: 40),
            queueToggleButton.heightAnchor.constraint(equalToConstant: 36)
        ])

        if isPad {
            // iPad Two-Column Apple Music Layout: Artwork & Controls on Left, Lyrics / Queue on Right
            let leftGuide = UILayoutGuide()
            view.addLayoutGuide(leftGuide)
            let toSlider = lyricsContainerView.bottomAnchor.constraint(equalTo: progressSlider.topAnchor, constant: -14)
            let toSafe = lyricsContainerView.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8)
            toSafe.isActive = false
            self.overlayBottomToSliderConstraint = toSlider
            self.overlayBottomToSafeConstraint = toSafe

            let topToQueue = lyricsContainerView.topAnchor.constraint(equalTo: queueHeaderBar.bottomAnchor, constant: 8)
            let topToCompact = lyricsContainerView.topAnchor.constraint(equalTo: compactHeader.bottomAnchor, constant: 2)
            topToCompact.isActive = false
            self.lyricsTopToQueueHeaderConstraint = topToQueue
            self.lyricsTopToCompactHeaderConstraint = topToCompact

            NSLayoutConstraint.activate([
                leftGuide.topAnchor.constraint(equalTo: grabberPill.bottomAnchor, constant: 24),
                leftGuide.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -24),
                leftGuide.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 44),
                leftGuide.widthAnchor.constraint(equalTo: safe.widthAnchor, multiplier: 0.39),

                artworkContainer.topAnchor.constraint(equalTo: leftGuide.topAnchor, constant: 8),
                artworkContainer.leadingAnchor.constraint(equalTo: leftGuide.leadingAnchor),
                artworkContainer.trailingAnchor.constraint(equalTo: leftGuide.trailingAnchor),
                artworkContainer.heightAnchor.constraint(equalTo: artworkContainer.widthAnchor),
                artworkContainer.heightAnchor.constraint(lessThanOrEqualTo: leftGuide.heightAnchor, multiplier: 0.56),

                trackInfoStack.topAnchor.constraint(equalTo: artworkContainer.bottomAnchor, constant: 22),
                trackInfoStack.leadingAnchor.constraint(equalTo: leftGuide.leadingAnchor),
                trackInfoStack.trailingAnchor.constraint(equalTo: leftGuide.trailingAnchor),
                trackInfoStack.heightAnchor.constraint(equalToConstant: 52),

                progressSlider.topAnchor.constraint(equalTo: trackInfoStack.bottomAnchor, constant: 14),
                progressSlider.leadingAnchor.constraint(equalTo: leftGuide.leadingAnchor),
                progressSlider.trailingAnchor.constraint(equalTo: leftGuide.trailingAnchor),
                progressSlider.heightAnchor.constraint(equalToConstant: 24),

                elapsedLabel.topAnchor.constraint(equalTo: progressSlider.bottomAnchor, constant: 4),
                elapsedLabel.leadingAnchor.constraint(equalTo: leftGuide.leadingAnchor),

                qualityPillButton.centerXAnchor.constraint(equalTo: leftGuide.centerXAnchor),
                qualityPillButton.centerYAnchor.constraint(equalTo: elapsedLabel.centerYAnchor),
                qualityPillButton.heightAnchor.constraint(equalToConstant: 20),

                remainingLabel.trailingAnchor.constraint(equalTo: leftGuide.trailingAnchor),
                remainingLabel.centerYAnchor.constraint(equalTo: elapsedLabel.centerYAnchor),

                transportStack.topAnchor.constraint(equalTo: elapsedLabel.bottomAnchor, constant: 20),
                transportStack.leadingAnchor.constraint(equalTo: leftGuide.leadingAnchor),
                transportStack.trailingAnchor.constraint(equalTo: leftGuide.trailingAnchor),
                transportStack.heightAnchor.constraint(equalToConstant: 54),

                shufflePill.widthAnchor.constraint(equalToConstant: 36),
                shufflePill.heightAnchor.constraint(equalToConstant: 32),
                repeatPill.widthAnchor.constraint(equalToConstant: 36),
                repeatPill.heightAnchor.constraint(equalToConstant: 32),

                volumeView.topAnchor.constraint(equalTo: transportStack.bottomAnchor, constant: 20),
                volumeView.leadingAnchor.constraint(equalTo: leftGuide.leadingAnchor),
                volumeView.trailingAnchor.constraint(equalTo: leftGuide.trailingAnchor),
                volumeView.heightAnchor.constraint(equalToConstant: 28),

                routePickerContainer.leadingAnchor.constraint(equalTo: leftGuide.leadingAnchor),
                routePickerContainer.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -20),

                // Right Column: Full-height Lyrics / Queue
                lyricsContainerView.topAnchor.constraint(equalTo: grabberPill.bottomAnchor, constant: 24),
                lyricsContainerView.leadingAnchor.constraint(equalTo: leftGuide.trailingAnchor, constant: 48),
                lyricsContainerView.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -44),
                lyricsContainerView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -16),

                bottomBar.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -44),
                bottomBar.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -20),
                bottomBar.widthAnchor.constraint(equalToConstant: 96),
                bottomBar.heightAnchor.constraint(equalToConstant: 38)
            ])
        } else {
            // iPhone Portrait & iPad Portrait Apple Music Layout
            let artworkStage = UILayoutGuide()
            hostView.addLayoutGuide(artworkStage)
            let artInset: CGFloat = isPadPortraitFullScreen ? -140 : -52
            let preferredArtWidth = artworkContainer.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: artInset)
            preferredArtWidth.priority = UILayoutPriority(999)

            let toSlider = lyricsContainerView.bottomAnchor.constraint(equalTo: progressSlider.topAnchor, constant: -14)
            let toSafe = lyricsContainerView.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8)
            toSafe.isActive = false
            self.overlayBottomToSliderConstraint = toSlider
            self.overlayBottomToSafeConstraint = toSafe

            let topToQueue = lyricsContainerView.topAnchor.constraint(equalTo: queueHeaderBar.bottomAnchor, constant: 8)
            let topToCompact = lyricsContainerView.topAnchor.constraint(equalTo: compactHeader.bottomAnchor, constant: 2)
            topToCompact.isActive = false
            self.lyricsTopToQueueHeaderConstraint = topToQueue
            self.lyricsTopToCompactHeaderConstraint = topToCompact

            NSLayoutConstraint.activate([
                compactHeader.topAnchor.constraint(equalTo: grabberPill.bottomAnchor, constant: 12),
                compactHeader.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
                compactHeader.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),
                compactHeader.heightAnchor.constraint(equalToConstant: 52),

                compactArtwork.leadingAnchor.constraint(equalTo: compactHeader.leadingAnchor),
                compactArtwork.centerYAnchor.constraint(equalTo: compactHeader.centerYAnchor),
                compactArtwork.widthAnchor.constraint(equalToConstant: 48),
                compactArtwork.heightAnchor.constraint(equalToConstant: 48),

                compactMoreButton.trailingAnchor.constraint(equalTo: compactHeader.trailingAnchor),
                compactMoreButton.centerYAnchor.constraint(equalTo: compactHeader.centerYAnchor),
                compactMoreButton.widthAnchor.constraint(equalToConstant: 30),
                compactMoreButton.heightAnchor.constraint(equalToConstant: 30),

                compactTitle.leadingAnchor.constraint(equalTo: compactArtwork.trailingAnchor, constant: 12),
                compactTitle.trailingAnchor.constraint(equalTo: compactMoreButton.leadingAnchor, constant: -10),
                compactTitle.topAnchor.constraint(equalTo: compactHeader.topAnchor, constant: 6),

                compactArtist.leadingAnchor.constraint(equalTo: compactTitle.leadingAnchor),
                compactArtist.trailingAnchor.constraint(equalTo: compactTitle.trailingAnchor),
                compactArtist.topAnchor.constraint(equalTo: compactTitle.bottomAnchor, constant: 2),

                artworkStage.topAnchor.constraint(equalTo: grabberPill.bottomAnchor, constant: 16),
                artworkStage.bottomAnchor.constraint(equalTo: trackInfoStack.topAnchor, constant: -18),
                artworkStage.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                artworkStage.trailingAnchor.constraint(equalTo: safe.trailingAnchor),

                artworkContainer.centerXAnchor.constraint(equalTo: artworkStage.centerXAnchor),
                artworkContainer.centerYAnchor.constraint(equalTo: artworkStage.centerYAnchor),
                preferredArtWidth,
                artworkContainer.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -52),
                artworkContainer.heightAnchor.constraint(equalTo: artworkContainer.widthAnchor),
                artworkContainer.heightAnchor.constraint(lessThanOrEqualTo: artworkStage.heightAnchor),

                queueHeaderBar.topAnchor.constraint(equalTo: compactHeader.bottomAnchor, constant: 12),
                queueHeaderBar.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
                queueHeaderBar.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),
                queueHeaderBar.heightAnchor.constraint(equalToConstant: 36),

                queueTitleLabel.leadingAnchor.constraint(equalTo: queueHeaderBar.leadingAnchor),
                queueTitleLabel.centerYAnchor.constraint(equalTo: queueHeaderBar.centerYAnchor),

                autoplayPill.trailingAnchor.constraint(equalTo: queueHeaderBar.trailingAnchor),
                autoplayPill.centerYAnchor.constraint(equalTo: queueHeaderBar.centerYAnchor),
                autoplayPill.widthAnchor.constraint(equalToConstant: 42),
                autoplayPill.heightAnchor.constraint(equalToConstant: 32),

                repeatPill.trailingAnchor.constraint(equalTo: autoplayPill.leadingAnchor, constant: -8),
                repeatPill.centerYAnchor.constraint(equalTo: queueHeaderBar.centerYAnchor),
                repeatPill.widthAnchor.constraint(equalToConstant: 42),
                repeatPill.heightAnchor.constraint(equalToConstant: 32),

                shufflePill.trailingAnchor.constraint(equalTo: repeatPill.leadingAnchor, constant: -8),
                shufflePill.centerYAnchor.constraint(equalTo: queueHeaderBar.centerYAnchor),
                shufflePill.widthAnchor.constraint(equalToConstant: 42),
                shufflePill.heightAnchor.constraint(equalToConstant: 32),

                topToQueue,
                lyricsContainerView.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
                lyricsContainerView.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
                toSlider,

                lyricsBottomTapZone.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
                lyricsBottomTapZone.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),
                lyricsBottomTapZone.topAnchor.constraint(equalTo: progressSlider.topAnchor, constant: -8),
                lyricsBottomTapZone.bottomAnchor.constraint(equalTo: hostView.bottomAnchor),

                trackInfoStack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 26),
                trackInfoStack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -26),
                trackInfoStack.bottomAnchor.constraint(equalTo: progressSlider.topAnchor, constant: -18),
                trackInfoStack.heightAnchor.constraint(equalToConstant: 52),

                progressSlider.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 26),
                progressSlider.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -26),
                progressSlider.bottomAnchor.constraint(equalTo: elapsedLabel.topAnchor, constant: -6),
                progressSlider.heightAnchor.constraint(equalToConstant: 24),

                elapsedLabel.leadingAnchor.constraint(equalTo: progressSlider.leadingAnchor),
                elapsedLabel.bottomAnchor.constraint(equalTo: transportStack.topAnchor, constant: -22),

                qualityPillButton.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
                qualityPillButton.centerYAnchor.constraint(equalTo: elapsedLabel.centerYAnchor),
                qualityPillButton.heightAnchor.constraint(equalToConstant: 20),

                remainingLabel.trailingAnchor.constraint(equalTo: progressSlider.trailingAnchor),
                remainingLabel.centerYAnchor.constraint(equalTo: elapsedLabel.centerYAnchor),

                transportStack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 54),
                transportStack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -54),
                transportStack.bottomAnchor.constraint(equalTo: volumeView.topAnchor, constant: -22),
                transportStack.heightAnchor.constraint(equalToConstant: 56),

                volumeView.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 26),
                volumeView.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -26),
                volumeView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -14),
                volumeView.heightAnchor.constraint(equalToConstant: 28),

                bottomBar.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 52),
                bottomBar.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -52),
                bottomBar.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -14),
                bottomBar.heightAnchor.constraint(equalToConstant: 40)
            ])
        }
    }

    private func observePlayer() {
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPlayerState), name: .playerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshTime), name: .playerTimeDidUpdate, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPlayerState), name: .libraryDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleThemeDidChange), name: .themeDidChange, object: nil)
    }

    @objc private func handleThemeDidChange() {
        applyLegacyPlayerStyling(animated: true)
    }

    /// Applies the classic Apple Music iOS 13 solid white/dark card look in Artwork & Queue modes,
    /// while smoothly revealing the dynamic colored ambient backdrop when switching to Lyrics!
    private func applyLegacyPlayerStyling(animated: Bool) {
        let legacy = isUsingLegacyChrome
        let light = Theme.isLight
        let hostView = usesCustomIOS12Card ? legacyCardView : view!

        let solidBg: UIColor = light ? .white : UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1.0)
        let primaryInk: UIColor = legacy ? (light ? .black : .white) : .white
        let secondaryInk: UIColor = legacy ? (light ? UIColor(white: 0.50, alpha: 1.0) : UIColor(white: 0.62, alpha: 1.0)) : UIColor(white: 1.0, alpha: 0.62)
        let artistInk: UIColor = legacy ? Theme.accent : UIColor(white: 1.0, alpha: 0.72)
        let circleBg: UIColor = legacy
            ? (light ? UIColor(red: 0.97, green: 0.92, blue: 0.93, alpha: 1.0) : UIColor(white: 1.0, alpha: 0.12))
            : UIColor(white: 1.0, alpha: 0.14)
        let moreInk: UIColor = legacy ? Theme.accent : .white
        let bottomIdleInk: UIColor = legacy ? Theme.accent : UIColor(white: 1.0, alpha: 0.72)

        let applyBlock = {
            hostView.backgroundColor = legacy ? solidBg : Theme.background
            self.meshBackdrop.alpha = legacy ? 0.0 : 1.0
            self.vignetteLayer.opacity = legacy ? 0.0 : 1.0

            self.grabberPill.backgroundColor = legacy
                ? (light ? UIColor(white: 0.80, alpha: 1.0) : UIColor(white: 1.0, alpha: 0.25))
                : UIColor(white: 1.0, alpha: 0.32)

            self.titleLabel.textColor = primaryInk
            self.artistLabel.textColor = artistInk
            self.compactTitle.textColor = primaryInk
            self.compactArtist.textColor = artistInk

            self.favoriteButton.backgroundColor = circleBg
            self.moreCircleButton.backgroundColor = circleBg
            self.moreCircleButton.tintColor = moreInk
            self.compactMoreButton.backgroundColor = circleBg
            self.compactMoreButton.tintColor = moreInk

            self.prevButton.tintColor = primaryInk
            self.playPauseButton.tintColor = primaryInk
            self.nextButton.tintColor = primaryInk
            self.loadingSpinner.color = primaryInk

            self.elapsedLabel.textColor = secondaryInk
            self.remainingLabel.textColor = secondaryInk
            self.progressSlider.minimumTrackTintColor = legacy
                ? (light ? UIColor(white: 0.52, alpha: 1.0) : UIColor(white: 0.74, alpha: 1.0))
                : UIColor(white: 1.0, alpha: 0.90)
            self.progressSlider.maximumTrackTintColor = legacy
                ? (light ? UIColor(white: 0.88, alpha: 1.0) : UIColor(white: 1.0, alpha: 0.20))
                : UIColor(white: 1.0, alpha: 0.25)

            self.qualityPillButton.backgroundColor = legacy
                ? (light ? UIColor(white: 0.94, alpha: 1.0) : UIColor(white: 1.0, alpha: 0.12))
                : UIColor(white: 1.0, alpha: 0.14)

            self.volumeView.tintColor = legacy
                ? (light ? UIColor(white: 0.52, alpha: 1.0) : UIColor(white: 0.75, alpha: 1.0))
                : UIColor(white: 1.0, alpha: 0.85)

            self.routePickerRef?.tintColor = bottomIdleInk
            self.lyricsToggleButton.backgroundColor = (self.mode == .lyrics) ? UIColor.white : .clear
            self.lyricsToggleButton.tintColor = (self.mode == .lyrics) ? .black : bottomIdleInk
            self.queueToggleButton.backgroundColor = (self.mode == .queue) ? (legacy ? Theme.accent : UIColor.white) : .clear
            self.queueToggleButton.tintColor = (self.mode == .queue) ? (legacy ? .white : .black) : bottomIdleInk

            self.queueTitleLabel.textColor = primaryInk
            self.artworkContainer.layer.shadowOpacity = legacy ? (light ? 0.22 : 0.45) : 0.55
        }

        if animated && !LibraryStore.shared.reduceAnimations {
            UIView.animate(withDuration: 0.30, animations: applyBlock)
        } else {
            applyBlock()
        }
        setNeedsStatusBarAppearanceUpdate()
    }

    @objc private func refreshPlayerState() {
        let pm = AudioPlayerManager.shared
        guard let track = pm.currentTrack else { return }

        titleLabel.text = track.title
        artistLabel.text = track.artist
        compactTitle.text = track.title
        compactArtist.text = track.artist

        let badge = pm.activeQualityLabel.isEmpty ? "AAC" : pm.activeQualityLabel.uppercased()
        qualityPillButton.setTitle(badge, for: .normal)
        let pillColor = pm.isLosslessActive || pm.isUsingExternalAudio
            ? Theme.losslessBadge
            : (isUsingLegacyChrome ? Theme.textSecondary : UIColor(white: 1.0, alpha: 0.92))
        qualityPillButton.setTitleColor(pillColor, for: .normal)
        qualityPillButton.isHidden = !LibraryStore.shared.showTechnicalSpecs
        volumeView.isHidden = LibraryStore.shared.hideVolumeBar

        let isFav = LibraryStore.shared.isFavorite(track)
        let favIdleInk: UIColor = isUsingLegacyChrome ? Theme.accent : .white
        favoriteButton.setImage(IconFactory.image(isFav ? .heartFilled : .heart, size: 16, color: isFav ? Theme.accent : favIdleInk, style: .modern), for: .normal)
        favoriteButton.tintColor = isFav ? Theme.accent : favIdleInk

        let transportInk: UIColor = isUsingLegacyChrome ? (Theme.isLight ? .black : .white) : .white
        if pm.isLoading {
            playPauseButton.alpha = 0
            playPauseButton.isUserInteractionEnabled = false
            loadingSpinner.startAnimating()
        } else {
            loadingSpinner.stopAnimating()
            playPauseButton.alpha = 1
            playPauseButton.isUserInteractionEnabled = true
            playPauseButton.setImage(IconFactory.image(pm.isPlaying ? .pause : .play, size: 50, color: transportInk, style: .modern), for: .normal)
            playPauseButton.tintColor = transportInk
        }

        let pillIdleBg: UIColor = isUsingLegacyChrome
            ? (Theme.isLight ? UIColor(white: 0.93, alpha: 1.0) : UIColor(white: 1.0, alpha: 0.14))
            : UIColor(white: 1.0, alpha: 0.14)
        let pillActiveBg: UIColor = isUsingLegacyChrome ? Theme.accent : UIColor.white
        let pillActiveInk: UIColor = isUsingLegacyChrome ? .white : .black
        let pillIdleInk: UIColor = isUsingLegacyChrome ? Theme.accent : .white

        shufflePill.backgroundColor = pm.isShuffleEnabled ? pillActiveBg : pillIdleBg
        shufflePill.tintColor = pm.isShuffleEnabled ? pillActiveInk : pillIdleInk

        repeatPill.backgroundColor = (pm.repeatMode != .off) ? pillActiveBg : pillIdleBg
        repeatPill.tintColor = (pm.repeatMode == .one) ? (isUsingLegacyChrome ? .white : Theme.accent) : (pm.repeatMode == .all ? pillActiveInk : pillIdleInk)

        let autoOn = LibraryStore.shared.autoplayEnabled
        autoplayPill.backgroundColor = autoOn ? pillActiveBg : pillIdleBg
        autoplayPill.setTitleColor(autoOn ? pillActiveInk : pillIdleInk, for: .normal)

        // Apple Music spring scale on artwork (respects Reduce Animations)
        let targetTransform = pm.isPlaying ? CGAffineTransform.identity : CGAffineTransform(scaleX: 0.80, y: 0.80)
        if LibraryStore.shared.reduceAnimations {
            self.artworkContainer.transform = targetTransform
        } else {
            UIView.animate(
                withDuration: 0.45,
                delay: 0,
                usingSpringWithDamping: 0.76,
                initialSpringVelocity: 0.4,
                options: [.allowUserInteraction],
                animations: {
                    self.artworkContainer.transform = targetTransform
                }
            )
        }

        if pm.isPlaying {
            motionPlayer?.play()
        } else {
            motionPlayer?.pause()
        }

        if lastTrackId != track.id {
            lastTrackId = track.id
            lyricsResult = nil
            activeLyricIndex = -1
            lyricsView.setLyrics(nil)
            artworkImageView.image = IconFactory.artworkPlaceholder
            compactArtwork.image = IconFactory.artworkPlaceholder
            stopAnimatedCover()
            imageTask?.cancel()
            imageTask = ImageLoader.shared.load(track.highResArtworkURL ?? track.artworkURL) { [weak self] img in
                guard let self = self, let img = img else { return }
                self.artworkImageView.image = img
                self.compactArtwork.image = img
                self.meshBackdrop.update(from: img)
            }
            if LibraryStore.shared.animatedCoversEnabled {
                let targetId = track.id
                AppleMusicArtworkService.shared.fetchAnimatedCoverURL(for: track) { [weak self] motionURL in
                    guard let self = self, self.lastTrackId == targetId, let url = motionURL else { return }
                    self.startAnimatedCover(url: url)
                }
            }
            LyricsService.shared.fetchLyrics(for: track) { [weak self] res in
                guard let self = self else { return }
                self.lyricsResult = res
                self.lyricsView.setLyrics(res)
                if self.mode == .lyrics {
                    self.updateOverlayVisibility()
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

        if mode == .lyrics {
            lyricsView.updatePlaybackTime(pm.currentTime)
        }
    }

    private func animateBounce(_ button: UIView, scale: CGFloat = 0.84) {
        UIView.animate(withDuration: 0.10, animations: {
            button.transform = CGAffineTransform(scaleX: scale, y: scale)
        }) { _ in
            UIView.animate(
                withDuration: 0.35,
                delay: 0,
                usingSpringWithDamping: 0.55,
                initialSpringVelocity: 0.8,
                options: [.allowUserInteraction],
                animations: {
                    button.transform = .identity
                }
            )
        }
    }

    private func updateOverlayVisibility() {
        if isPad {
            // On iPad, artwork & controls ALWAYS stay visible on the left; right pane toggles between Lyrics & Queue
            if mode == .artwork { mode = .lyrics }
            artworkContainer.isHidden = false
            trackInfoStack.isHidden = false
            compactHeader.isHidden = true
            queueHeaderBar.isHidden = true
            lyricsContainerView.isHidden = false
            lyricsView.isHidden = (mode != .lyrics)
            overlayTableView.isHidden = (mode != .queue)

            UIView.animate(withDuration: 0.25) {
                self.lyricsToggleButton.backgroundColor = (self.mode == .lyrics) ? UIColor.white : .clear
                self.lyricsToggleButton.tintColor = (self.mode == .lyrics) ? .black : UIColor(white: 1.0, alpha: 0.72)
                self.queueToggleButton.backgroundColor = (self.mode == .queue) ? UIColor.white : .clear
                self.queueToggleButton.tintColor = (self.mode == .queue) ? .black : UIColor(white: 1.0, alpha: 0.72)
            }
            if mode == .lyrics {
                let empty = (lyricsResult?.lines.isEmpty ?? true)
                emptyOverlayLabel.isHidden = !empty
                emptyOverlayLabel.text = L10n.t("No lyrics found for this song.", "No se encontraron letras para esta canción.")
                lyricsView.refreshStyles()
            } else {
                emptyOverlayLabel.isHidden = !AudioPlayerManager.shared.queue.isEmpty
                emptyOverlayLabel.text = L10n.t("Queue is empty.", "La cola está vacía.")
                overlayTableView.reloadData()
            }
            return
        }

        let showingOverlay = (mode != .artwork)
        let showQueueHeader = (mode == .queue)

        lyricsTopToCompactHeaderConstraint?.isActive = (mode == .lyrics)
        lyricsTopToQueueHeaderConstraint?.isActive = (mode != .lyrics)

        if mode != .lyrics {
            setLyricsControlsHidden(false, animated: true)
            cancelLyricsAutoHideTimer()
        } else {
            scheduleLyricsAutoHideTimer()
        }

        let reduceAnim = LibraryStore.shared.reduceAnimations
        let animDuration: TimeInterval = reduceAnim ? 0.01 : 0.46
        var morphWrapper: UIView?
        var morphView: UIImageView?
        if !reduceAnim {
            view.layoutIfNeeded()
            let largeFrame = artworkImageView.convert(artworkImageView.bounds, to: view)
            let smallFrame = compactArtwork.convert(compactArtwork.bounds, to: view)
            if largeFrame.width > 20 && smallFrame.width > 20 {
                let wrap = UIView(frame: showingOverlay ? largeFrame : smallFrame)
                wrap.layer.shadowColor = UIColor.black.cgColor
                wrap.layer.shadowRadius = 22
                wrap.layer.shadowOffset = CGSize(width: 0, height: 14)
                let startShadow: Float = showingOverlay ? 0.55 : 0.0
                let endShadow: Float = showingOverlay ? 0.0 : 0.55
                wrap.layer.shadowOpacity = startShadow

                let mv = UIImageView(frame: wrap.bounds)
                mv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                mv.image = artworkImageView.image ?? compactArtwork.image
                mv.contentMode = .scaleAspectFill
                mv.clipsToBounds = true
                mv.layer.cornerRadius = showingOverlay ? 12 : 8
                wrap.addSubview(mv)
                view.addSubview(wrap)

                // Smooth progressive shadow fade during the morph (no sudden pop!)
                let shadowAnim = CABasicAnimation(keyPath: "shadowOpacity")
                shadowAnim.fromValue = startShadow
                shadowAnim.toValue = endShadow
                shadowAnim.duration = animDuration * 0.85
                shadowAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                wrap.layer.add(shadowAnim, forKey: "bclOverlayShadowFade")
                wrap.layer.shadowOpacity = endShadow

                morphWrapper = wrap
                morphView = mv
                artworkImageView.alpha = 0
                artworkContainer.layer.shadowOpacity = 0
                compactArtwork.alpha = 0
            }
        }

        if showingOverlay {
            lyricsContainerView.isHidden = false
            lyricsView.isHidden = (mode != .lyrics)
            overlayTableView.isHidden = (mode != .queue)
            compactHeader.isHidden = false
            queueHeaderBar.isHidden = !showQueueHeader
            lyricsContainerView.alpha = 0
            compactHeader.alpha = 0
            queueHeaderBar.alpha = 0
        } else {
            artworkContainer.isHidden = false
            trackInfoStack.isHidden = false
            artworkContainer.alpha = 0
            trackInfoStack.alpha = 0
        }

        UIView.animate(
            withDuration: animDuration,
            delay: 0,
            usingSpringWithDamping: 0.88,
            initialSpringVelocity: 0.35,
            options: [.allowUserInteraction],
            animations: {
                self.artworkContainer.alpha = showingOverlay ? 0 : 1
                self.trackInfoStack.alpha = showingOverlay ? 0 : 1
                self.lyricsContainerView.alpha = showingOverlay ? 1 : 0
                self.compactHeader.alpha = showingOverlay ? 1 : 0
                self.queueHeaderBar.alpha = showQueueHeader ? 1 : 0

                if let wrap = morphWrapper, let mv = morphView {
                    let targetFrame = showingOverlay
                        ? self.compactArtwork.convert(self.compactArtwork.bounds, to: self.view)
                        : self.artworkImageView.convert(self.artworkImageView.bounds, to: self.view)
                    wrap.frame = targetFrame
                    mv.layer.cornerRadius = showingOverlay ? 8 : 12
                }

                self.lyricsToggleButton.backgroundColor = (self.mode == .lyrics) ? UIColor.white : .clear
                self.lyricsToggleButton.tintColor = (self.mode == .lyrics) ? .black : UIColor(white: 1.0, alpha: 0.72)

                self.queueToggleButton.backgroundColor = (self.mode == .queue) ? UIColor.white : .clear
                self.queueToggleButton.tintColor = (self.mode == .queue) ? .black : UIColor(white: 1.0, alpha: 0.72)
            },
            completion: { _ in
                morphWrapper?.removeFromSuperview()
                self.artworkImageView.alpha = 1
                self.artworkContainer.layer.shadowOpacity = showingOverlay ? 0 : 0.55
                self.compactArtwork.alpha = 1
                self.artworkContainer.isHidden = showingOverlay
                self.trackInfoStack.isHidden = showingOverlay
                self.compactHeader.isHidden = !showingOverlay
                self.queueHeaderBar.isHidden = !showQueueHeader
                self.lyricsContainerView.isHidden = !showingOverlay
                self.lyricsView.isHidden = (self.mode != .lyrics)
                self.overlayTableView.isHidden = (self.mode != .queue)
            }
        )

        if mode == .lyrics {
            let empty = (lyricsResult?.lines.isEmpty ?? true)
            emptyOverlayLabel.isHidden = !empty
            emptyOverlayLabel.text = L10n.t("No lyrics found for this song.", "No se encontraron letras para esta canción.")
            lyricsView.refreshStyles()
            lyricsView.updatePlaybackTime(AudioPlayerManager.shared.currentTime)
        } else if mode == .queue {
            emptyOverlayLabel.isHidden = !AudioPlayerManager.shared.queue.isEmpty
            emptyOverlayLabel.text = L10n.t("Queue is empty.", "La cola está vacía.")
            overlayTableView.reloadData()
        } else {
            emptyOverlayLabel.isHidden = true
        }
        applyLegacyPlayerStyling(animated: true)
    }

    private func formatTime(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: - Apple Music Lyrics Auto-Hide Controls & Scroll Unblur

    private func scheduleLyricsAutoHideTimer() {
        cancelLyricsAutoHideTimer()
        guard !isPad, mode == .lyrics else { return }
        lyricsAutoHideTimer = Timer.scheduledTimer(withTimeInterval: 3.5, repeats: false) { [weak self] _ in
            guard let self = self, self.mode == .lyrics, !self.isScrubbing else { return }
            self.setLyricsControlsHidden(true, animated: true)
        }
    }

    private func cancelLyricsAutoHideTimer() {
        lyricsAutoHideTimer?.invalidate()
        lyricsAutoHideTimer = nil
    }

    private func setLyricsControlsHidden(_ hidden: Bool, animated: Bool) {
        guard !isPad else { return }
        isLyricsControlsHidden = hidden
        lyricsBottomTapZone.isHidden = !hidden

        let controls: [UIView?] = [
            progressSlider, elapsedLabel, qualityPillButton, remainingLabel,
            transportStackRef, volumeView, bottomBarRef
        ]
        overlayBottomToSliderConstraint?.isActive = !hidden
        overlayBottomToSafeConstraint?.isActive = hidden

        let duration = (animated && !LibraryStore.shared.reduceAnimations) ? 0.42 : 0.0
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut, .allowUserInteraction], animations: {
            for c in controls {
                c?.alpha = hidden ? 0.0 : 1.0
            }
            self.view.layoutIfNeeded()
        })
    }

    @objc private func handleLyricsBottomZoneTap() {
        guard mode == .lyrics, isLyricsControlsHidden else { return }
        setLyricsControlsHidden(false, animated: true)
        scheduleLyricsAutoHideTimer()
    }

    @objc private func handleCompactArtworkTap() {
        guard mode == .lyrics else { return }
        if isLyricsControlsHidden {
            setLyricsControlsHidden(false, animated: true)
            scheduleLyricsAutoHideTimer()
        } else {
            mode = .artwork
            updateOverlayVisibility()
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === overlayTableView, mode == .lyrics else { return }
        lyricsScrollResyncTimer?.invalidate()
        if !isUserScrollingLyrics {
            isUserScrollingLyrics = true
            overlayTableView.reloadData()
        }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            scheduleLyricsScrollResync()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        scheduleLyricsScrollResync()
    }

    private func scheduleLyricsScrollResync() {
        guard mode == .lyrics else { return }
        lyricsScrollResyncTimer?.invalidate()
        lyricsScrollResyncTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            guard let self = self, self.mode == .lyrics else { return }
            self.isUserScrollingLyrics = false
            self.overlayTableView.reloadData()
            if let lines = self.lyricsResult?.lines,
               self.activeLyricIndex >= 0,
               self.activeLyricIndex < lines.count {
                self.overlayTableView.scrollToRow(
                    at: IndexPath(row: self.activeLyricIndex, section: 0),
                    at: .middle,
                    animated: !LibraryStore.shared.reduceAnimations
                )
            }
        }
    }

    // MARK: - Actions

    @objc private func handleDismiss() {
        if let custom = onCustomDismiss {
            custom()
        } else {
            dismiss(animated: true)
        }
    }

    @objc private func handlePlayPause() {
        animateBounce(playPauseButton, scale: 0.80)
        AudioPlayerManager.shared.togglePlayPause()
    }

    @objc private func handleNext() {
        animateBounce(nextButton, scale: 0.80)
        AudioPlayerManager.shared.nextTrack()
    }

    @objc private func handlePrev() {
        animateBounce(prevButton, scale: 0.80)
        AudioPlayerManager.shared.previousTrack()
    }

    @objc private func handleShuffle() {
        animateBounce(shufflePill)
        AudioPlayerManager.shared.toggleShuffle()
    }

    @objc private func handleRepeat() {
        animateBounce(repeatPill)
        AudioPlayerManager.shared.cycleRepeatMode()
    }

    @objc private func handleToggleAutoplay() {
        animateBounce(autoplayPill)
        LibraryStore.shared.autoplayEnabled.toggle()
        refreshPlayerState()
    }

    @objc private func handleFavorite() {
        animateBounce(favoriteButton, scale: 1.25)
        if let track = AudioPlayerManager.shared.currentTrack {
            LibraryStore.shared.toggleFavorite(track)
        }
    }

    @objc private func handleQualityPillTap() {
        animateBounce(qualityPillButton)
        let pm = AudioPlayerManager.shared
        guard let track = pm.currentTrack, track.source == .youtubeMusic else { return }

        let sheet = UIAlertController(
            title: L10n.t("Audio Source", "Fuente de audio"),
            message: "\(pm.activeSourceName) • \(pm.activeQualityLabel)",
            preferredStyle: .actionSheet
        )
        let ignoresJioSaavn = LibraryStore.shared.prefersOriginalAudio(for: track.id)
        if ignoresJioSaavn {
            sheet.addAction(UIAlertAction(
                title: L10n.t("Allow JioSaavn for This Song Again", "Volver a usar JioSaavn en esta canción"),
                style: .default
            ) { _ in
                AudioPlayerManager.shared.reloadCurrentTrackWithAddonAudio()
            })
        } else {
            sheet.addAction(UIAlertAction(
                title: L10n.t("Ignore JioSaavn for This Song (Always)", "Ignorar JioSaavn en esta canción (siempre)"),
                style: .default
            ) { _ in
                AudioPlayerManager.shared.reloadCurrentTrackWithOriginalAudio()
            })
        }
        sheet.addAction(UIAlertAction(title: L10n.t("Cancel", "Cancelar"), style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = qualityPillButton
            pop.sourceRect = qualityPillButton.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func handleMore() {
        animateBounce(moreCircleButton)
        if let track = AudioPlayerManager.shared.currentTrack {
            TrackMenuHelper.presentMenu(for: track, from: self)
        }
    }

    @objc private func handleToggleLyrics() {
        animateBounce(lyricsToggleButton)
        mode = (mode == .lyrics) ? .artwork : .lyrics
        updateOverlayVisibility()
    }

    @objc private func handleToggleQueue() {
        animateBounce(queueToggleButton)
        mode = (mode == .queue) ? .artwork : .queue
        updateOverlayVisibility()
    }

    @objc private func sliderTouchDown() {
        isScrubbing = true
        UIView.animate(withDuration: 0.18) {
            self.progressSlider.transform = CGAffineTransform(scaleX: 1.0, y: 1.45)
        }
    }

    @objc private func sliderValueChanged() {
        let val = TimeInterval(progressSlider.value)
        elapsedLabel.text = formatTime(val)
        remainingLabel.text = "-\(formatTime(max(0, AudioPlayerManager.shared.duration - val)))"
    }

    @objc private func sliderTouchUp() {
        isScrubbing = false
        UIView.animate(withDuration: 0.22) {
            self.progressSlider.transform = .identity
        }
        AudioPlayerManager.shared.seek(to: TimeInterval(progressSlider.value))
    }

    // MARK: - UITableViewDataSource / Delegate

    private var queueDisplayStartIndex: Int {
        let pm = AudioPlayerManager.shared
        if LibraryStore.shared.showQueueHistory || pm.currentIndex < 0 {
            return 0
        }
        return min(pm.currentIndex, max(0, pm.queue.count - 1))
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard mode == .queue else { return 0 }
        return max(0, AudioPlayerManager.shared.queue.count - queueDisplayStartIndex)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: TrackTableViewCell.reuseId, for: indexPath) as! TrackTableViewCell
        let pm = AudioPlayerManager.shared
        let realIdx = queueDisplayStartIndex + indexPath.row
        let track = pm.queue[realIdx]
        let isActive = (realIdx == pm.currentIndex)
        cell.configure(with: track, isActive: isActive) { [weak self] in
            guard let self = self else { return }
            TrackMenuHelper.presentMenu(for: track, from: self)
        }
        if !isUsingLegacyChrome {
            cell.applyOnDarkBackdrop(isActive: isActive)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return 64
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if mode == .queue {
            AudioPlayerManager.shared.jumpToQueueIndex(queueDisplayStartIndex + indexPath.row)
        }
    }
}

/// BitChord-style 4-blob radial color wash sampled from the album artwork (works natively on iOS 12+).
private final class ArtworkMeshBackdropView: UIView {
    private let bgImageView = UIImageView()
    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let blobImageView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.08, green: 0.06, blue: 0.10, alpha: 1.0)

        bgImageView.translatesAutoresizingMaskIntoConstraints = false
        bgImageView.contentMode = .scaleAspectFill
        bgImageView.clipsToBounds = true
        bgImageView.alpha = 0.65

        blurView.translatesAutoresizingMaskIntoConstraints = false

        blobImageView.translatesAutoresizingMaskIntoConstraints = false
        blobImageView.contentMode = .scaleAspectFill
        blobImageView.clipsToBounds = true
        blobImageView.alpha = 0.85

        addSubview(bgImageView)
        addSubview(blurView)
        addSubview(blobImageView)

        NSLayoutConstraint.activate([
            bgImageView.topAnchor.constraint(equalTo: topAnchor),
            bgImageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            bgImageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            bgImageView.trailingAnchor.constraint(equalTo: trailingAnchor),

            blurView.topAnchor.constraint(equalTo: topAnchor),
            blurView.bottomAnchor.constraint(equalTo: bottomAnchor),
            blurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: trailingAnchor),

            blobImageView.topAnchor.constraint(equalTo: topAnchor),
            blobImageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            blobImageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            blobImageView.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(from artwork: UIImage) {
        let colors = sampleQuadrantColors(from: artwork)
        let meshImage = renderBlobs(colors: colors, size: CGSize(width: 240, height: 420))
        if LibraryStore.shared.reduceAnimations {
            self.bgImageView.image = artwork
            self.blobImageView.image = meshImage
        } else {
            UIView.transition(with: self, duration: 0.55, options: .transitionCrossDissolve, animations: {
                self.bgImageView.image = artwork
                self.blobImageView.image = meshImage
            })
        }
    }

    private func sampleQuadrantColors(from image: UIImage) -> [UIColor] {
        guard let cg = image.cgImage else {
            return [Theme.accent, .purple, .blue, .darkGray]
        }
        let w = 2, h = 2
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return [Theme.accent, .purple, .blue, .darkGray]
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        var out: [UIColor] = []
        for i in 0..<4 {
            let r = CGFloat(pixels[i * 4]) / 255.0
            let g = CGFloat(pixels[i * 4 + 1]) / 255.0
            let b = CGFloat(pixels[i * 4 + 2]) / 255.0
            var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, alpha: CGFloat = 0
            UIColor(red: r, green: g, blue: b, alpha: 1.0).getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha)
            let boosted = UIColor(hue: hue, saturation: min(1.0, max(0.35, sat * 1.25)), brightness: min(0.75, max(0.28, bri * 0.95)), alpha: 1.0)
            out.append(boosted)
        }
        return out
    }

    private func renderBlobs(colors: [UIColor], size: CGSize) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let anchors: [CGPoint] = [
                CGPoint(x: size.width * 0.20, y: size.height * 0.22),
                CGPoint(x: size.width * 0.82, y: size.height * 0.26),
                CGPoint(x: size.width * 0.78, y: size.height * 0.76),
                CGPoint(x: size.width * 0.22, y: size.height * 0.74)
            ]
            let radius = max(size.width, size.height) * 0.68
            for i in 0..<min(4, colors.count) {
                let c = colors[i]
                let gradColors = [c.withAlphaComponent(0.85).cgColor, c.withAlphaComponent(0.0).cgColor] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: gradColors, locations: [0.0, 1.0]) {
                    cg.drawRadialGradient(gradient, startCenter: anchors[i], startRadius: 0, endCenter: anchors[i], endRadius: radius, options: [])
                }
            }
        }
    }
}

/// Apple Music-style thin pill scrubber without a bulky circular thumb.
private final class SlimScrubberSlider: UISlider {
    override init(frame: CGRect) {
        super.init(frame: frame)
        let tinyThumb = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { ctx in
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: 8, height: 8)).fill()
        }
        setThumbImage(tinyThumb, for: .normal)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func trackRect(forBounds bounds: CGRect) -> CGRect {
        var r = super.trackRect(forBounds: bounds)
        r.size.height = 5
        r.origin.y = (bounds.height - 5) / 2
        return r
    }
}
