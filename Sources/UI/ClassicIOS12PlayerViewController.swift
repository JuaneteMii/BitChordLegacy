import AVKit
import MediaPlayer
import UIKit

/// Authentic Apple Music iOS 12 Now Playing sheet:
/// - Rounded white/dark card sheet with chevron grabber
/// - Square artwork -> scrubber -> centered Title & red Artist — Album -> iOS 12 transport controls -> Volume -> Bottom bar (+/Download, AirPlay, •••)
/// - Always uses authentic iOS 12 Apple Music icons regardless of global icon setting
/// - Scroll down to reveal Shuffle / Repeat pills and "Up Next / A continuación" queue
/// - Plain scrollable Lyrics sheet accessible from the ••• menu (matching iOS 12 Apple Music)
final class ClassicIOS12PlayerViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, NowPlayingArtworkMorphTarget {
    var morphArtworkView: UIImageView { artworkImageView }
    var morphArtworkShadowContainer: UIView? { artworkShadowView }
    var embeddedInSideSheet: Bool = false
    var onCustomDismiss: (() -> Void)?

    private let dimBackgroundView = UIView()
    private let cardContainer = UIView()
    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let mainPageView = UIView()

    // Top page (main player)
    private let chevronButton = UIButton(type: .system)
    private let artworkShadowView = UIView()
    private let artworkImageView = UIImageView()
    private let progressSlider = UISlider()
    private let elapsedLabel = UILabel()
    private let remainingLabel = UILabel()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    private let prevButton = UIButton(type: .system)
    private let playPauseButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let loadingSpinner = UIActivityIndicatorView(style: .gray)

    private let volumeContainer = UIView()
    private let volumeView = MPVolumeView()
    private let volMinIcon = UIImageView()
    private let volMaxIcon = UIImageView()

    private let leftActionButton = UIButton(type: .system)
    private let airplayContainer = UIView()
    private let moreButton = UIButton(type: .system)

    // Scroll-down section (Shuffle / Repeat + Up Next)
    private let dividerView = UIView()
    private let shuffleButton = UIButton(type: .system)
    private let repeatButton = UIButton(type: .system)
    private let upNextHeaderLabel = UILabel()
    private let queueTableView = UITableView(frame: .zero, style: .plain)
    private var queueHeightConstraint: NSLayoutConstraint?

    private var isScrubbing = false
    private var lastTrackID: String?
    private var upcomingTracks: [(queueIndex: Int, track: Track)] = []

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        applyTheme()
        observePlayer()
        refreshState()
        refreshTime()
    }

    private func setupUI() {
        let isCardOverlay: Bool
        if embeddedInSideSheet {
            isCardOverlay = false
        } else if #available(iOS 13.0, *) {
            isCardOverlay = false
        } else {
            isCardOverlay = true
        }

        view.backgroundColor = isCardOverlay ? .clear : Theme.background

        if isCardOverlay {
            dimBackgroundView.translatesAutoresizingMaskIntoConstraints = false
            dimBackgroundView.backgroundColor = UIColor(white: 0, alpha: 0.52)
            let dismissTap = UITapGestureRecognizer(target: self, action: #selector(handleDismiss))
            dimBackgroundView.addGestureRecognizer(dismissTap)
            view.addSubview(dimBackgroundView)
            NSLayoutConstraint.activate([
                dimBackgroundView.topAnchor.constraint(equalTo: view.topAnchor),
                dimBackgroundView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                dimBackgroundView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                dimBackgroundView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
            ])
        }

        cardContainer.translatesAutoresizingMaskIntoConstraints = false
        cardContainer.layer.cornerRadius = isCardOverlay ? 14 : 0
        cardContainer.layer.masksToBounds = true
        if #available(iOS 11.0, *), isCardOverlay {
            cardContainer.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        }
        view.addSubview(cardContainer)

        let topOffset: CGFloat = isCardOverlay ? 30 : 0
        NSLayoutConstraint.activate([
            cardContainer.topAnchor.constraint(equalTo: view.topAnchor, constant: topOffset),
            cardContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            cardContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            cardContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        cardContainer.addSubview(scrollView)

        contentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: cardContainer.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: cardContainer.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: cardContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: cardContainer.trailingAnchor),

            contentView.topAnchor.constraint(equalTo: scrollView.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            contentView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            contentView.widthAnchor.constraint(equalTo: scrollView.widthAnchor)
        ])

        // Top chevron grabber
        chevronButton.translatesAutoresizingMaskIntoConstraints = false
        chevronButton.setImage(IconFactory.image(.chevronDown, size: 28, color: .gray, style: .modern), for: .normal)
        chevronButton.tintColor = UIColor(white: 0.72, alpha: 1.0)
        chevronButton.addTarget(self, action: #selector(handleDismiss), for: .touchUpInside)

        // Artwork with classic iOS 12 elevation shadow
        artworkShadowView.translatesAutoresizingMaskIntoConstraints = false
        artworkShadowView.backgroundColor = .clear
        artworkShadowView.layer.shadowColor = UIColor.black.cgColor
        artworkShadowView.layer.shadowOpacity = 0.22
        artworkShadowView.layer.shadowRadius = 18
        artworkShadowView.layer.shadowOffset = CGSize(width: 0, height: 10)

        artworkImageView.translatesAutoresizingMaskIntoConstraints = false
        artworkImageView.contentMode = .scaleAspectFill
        artworkImageView.layer.cornerRadius = 10
        artworkImageView.layer.masksToBounds = true
        artworkImageView.image = IconFactory.artworkPlaceholder
        artworkShadowView.addSubview(artworkImageView)
        NSLayoutConstraint.activate([
            artworkImageView.topAnchor.constraint(equalTo: artworkShadowView.topAnchor),
            artworkImageView.bottomAnchor.constraint(equalTo: artworkShadowView.bottomAnchor),
            artworkImageView.leadingAnchor.constraint(equalTo: artworkShadowView.leadingAnchor),
            artworkImageView.trailingAnchor.constraint(equalTo: artworkShadowView.trailingAnchor)
        ])

        // Scrubber right below artwork (classic iOS 12 layout)
        progressSlider.translatesAutoresizingMaskIntoConstraints = false
        progressSlider.minimumTrackTintColor = UIColor(white: 0.55, alpha: 1.0)
        progressSlider.maximumTrackTintColor = UIColor(white: 0.85, alpha: 1.0)
        progressSlider.setThumbImage(makeSmallThumb(diameter: 8, color: UIColor(white: 0.55, alpha: 1.0)), for: .normal)
        progressSlider.setThumbImage(makeSmallThumb(diameter: 14, color: Theme.accent), for: .highlighted)
        progressSlider.addTarget(self, action: #selector(sliderTouchDown), for: .touchDown)
        progressSlider.addTarget(self, action: #selector(sliderValueChanged), for: .valueChanged)
        progressSlider.addTarget(self, action: #selector(sliderTouchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])

        elapsedLabel.translatesAutoresizingMaskIntoConstraints = false
        elapsedLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        elapsedLabel.text = "0:00"

        remainingLabel.translatesAutoresizingMaskIntoConstraints = false
        remainingLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        remainingLabel.textAlignment = .right
        remainingLabel.text = "-0:00"

        // Centered Title & Red Subtitle
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 20, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 1

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = UIFont.systemFont(ofSize: 18, weight: .regular)
        subtitleLabel.textColor = Theme.accent
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 1

        // Authentic iOS 12 Transport Controls (always classic iOS 12 icons)
        prevButton.translatesAutoresizingMaskIntoConstraints = false
        prevButton.setImage(IconFactory.image(.previous, size: 34, color: .black, style: .classicIOS12), for: .normal)
        prevButton.addTarget(self, action: #selector(handlePrev), for: .touchUpInside)

        playPauseButton.translatesAutoresizingMaskIntoConstraints = false
        playPauseButton.setImage(IconFactory.image(.play, size: 42, color: .black, style: .classicIOS12), for: .normal)
        playPauseButton.addTarget(self, action: #selector(handlePlayPause), for: .touchUpInside)

        nextButton.translatesAutoresizingMaskIntoConstraints = false
        nextButton.setImage(IconFactory.image(.next, size: 34, color: .black, style: .classicIOS12), for: .normal)
        nextButton.addTarget(self, action: #selector(handleNext), for: .touchUpInside)

        loadingSpinner.translatesAutoresizingMaskIntoConstraints = false
        loadingSpinner.hidesWhenStopped = true

        let transportStack = UIStackView(arrangedSubviews: [prevButton, playPauseButton, nextButton])
        transportStack.translatesAutoresizingMaskIntoConstraints = false
        transportStack.axis = .horizontal
        transportStack.alignment = .center
        transportStack.distribution = .equalCentering

        // Volume row
        volumeContainer.translatesAutoresizingMaskIntoConstraints = false
        volumeContainer.isHidden = LibraryStore.shared.hideVolumeBar

        volumeView.translatesAutoresizingMaskIntoConstraints = false
        volumeView.showsRouteButton = false
        volumeView.tintColor = UIColor(white: 0.60, alpha: 1.0)
        volumeContainer.addSubview(volumeView)
        NSLayoutConstraint.activate([
            volumeView.leadingAnchor.constraint(equalTo: volumeContainer.leadingAnchor),
            volumeView.trailingAnchor.constraint(equalTo: volumeContainer.trailingAnchor),
            volumeView.centerYAnchor.constraint(equalTo: volumeContainer.centerYAnchor),
            volumeView.heightAnchor.constraint(equalToConstant: 28)
        ])

        // Bottom 3-icon bar (+ Add to Library, AirPlay, •••) — always classic iOS 12 icons
        leftActionButton.translatesAutoresizingMaskIntoConstraints = false
        leftActionButton.tintColor = Theme.accent
        leftActionButton.setImage(IconFactory.image(.plus, size: 22, color: Theme.accent, style: .classicIOS12), for: .normal)
        leftActionButton.addTarget(self, action: #selector(handleAddToLibraryTap), for: .touchUpInside)

        airplayContainer.translatesAutoresizingMaskIntoConstraints = false
        setupAirPlayButton()

        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.tintColor = Theme.accent
        moreButton.setImage(IconFactory.image(.more, size: 22, color: Theme.accent, style: .classicIOS12), for: .normal)
        moreButton.addTarget(self, action: #selector(handleMoreTap), for: .touchUpInside)

        let bottomBar = UIStackView(arrangedSubviews: [leftActionButton, airplayContainer, moreButton])
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.axis = .horizontal
        bottomBar.alignment = .center
        bottomBar.distribution = .equalSpacing

        // Divider + Shuffle / Repeat pills + Up Next queue (revealed when scrolling down!)
        dividerView.translatesAutoresizingMaskIntoConstraints = false

        configurePillButton(shuffleButton, title: L10n.t("Shuffle", "Aleatorio"), icon: .shuffle)
        shuffleButton.addTarget(self, action: #selector(handleShuffle), for: .touchUpInside)

        configurePillButton(repeatButton, title: L10n.t("Repeat", "Repetir"), icon: .repeatMode)
        repeatButton.addTarget(self, action: #selector(handleRepeat), for: .touchUpInside)

        let pillStack = UIStackView(arrangedSubviews: [shuffleButton, repeatButton])
        pillStack.translatesAutoresizingMaskIntoConstraints = false
        pillStack.axis = .horizontal
        pillStack.spacing = 14
        pillStack.distribution = .fillEqually

        upNextHeaderLabel.translatesAutoresizingMaskIntoConstraints = false
        upNextHeaderLabel.font = UIFont.systemFont(ofSize: 21, weight: .bold)
        upNextHeaderLabel.text = L10n.t("Up Next", "A continuación")

        queueTableView.translatesAutoresizingMaskIntoConstraints = false
        queueTableView.isScrollEnabled = false
        queueTableView.rowHeight = 60
        queueTableView.dataSource = self
        queueTableView.delegate = self
        queueTableView.tableFooterView = UIView()

        mainPageView.translatesAutoresizingMaskIntoConstraints = false
        mainPageView.backgroundColor = .clear
        contentView.addSubview(mainPageView)

        let pageSubviews: [UIView] = [
            chevronButton, artworkShadowView, progressSlider, elapsedLabel, remainingLabel,
            titleLabel, subtitleLabel, transportStack, loadingSpinner, volumeContainer, bottomBar
        ]
        pageSubviews.forEach { mainPageView.addSubview($0) }

        let belowFoldSubviews: [UIView] = [
            dividerView, pillStack, upNextHeaderLabel, queueTableView
        ]
        belowFoldSubviews.forEach { contentView.addSubview($0) }

        let screenBounds = UIScreen.main.bounds
        let effectiveWidth = embeddedInSideSheet ? CGFloat(390) : screenBounds.width
        let artSide = min(effectiveWidth - 56, max(220, screenBounds.height * 0.40))
        let qHeight = queueTableView.heightAnchor.constraint(equalToConstant: 200)
        queueHeightConstraint = qHeight

        let spacer1 = UILayoutGuide()
        let spacer2 = UILayoutGuide()
        let spacer3 = UILayoutGuide()
        let spacer4 = UILayoutGuide()
        [spacer1, spacer2, spacer3, spacer4].forEach { mainPageView.addLayoutGuide($0) }

        let bottomInset: CGFloat = screenBounds.height >= 800 ? 34 : 24

        NSLayoutConstraint.activate([
            // Main player page occupies EXACTLY 100% of the visible card viewport on every screen size
            mainPageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            mainPageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            mainPageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            mainPageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),

            chevronButton.topAnchor.constraint(equalTo: mainPageView.topAnchor, constant: 8),
            chevronButton.centerXAnchor.constraint(equalTo: mainPageView.centerXAnchor),
            chevronButton.widthAnchor.constraint(equalToConstant: 44),
            chevronButton.heightAnchor.constraint(equalToConstant: 24),

            artworkShadowView.topAnchor.constraint(equalTo: chevronButton.bottomAnchor, constant: 8),
            artworkShadowView.centerXAnchor.constraint(equalTo: mainPageView.centerXAnchor),
            artworkShadowView.widthAnchor.constraint(equalToConstant: artSide),
            artworkShadowView.heightAnchor.constraint(equalToConstant: artSide),

            spacer1.topAnchor.constraint(equalTo: artworkShadowView.bottomAnchor),
            spacer1.bottomAnchor.constraint(equalTo: progressSlider.topAnchor),
            spacer1.heightAnchor.constraint(greaterThanOrEqualToConstant: 10),

            progressSlider.leadingAnchor.constraint(equalTo: mainPageView.leadingAnchor, constant: 28),
            progressSlider.trailingAnchor.constraint(equalTo: mainPageView.trailingAnchor, constant: -28),

            elapsedLabel.topAnchor.constraint(equalTo: progressSlider.bottomAnchor, constant: 2),
            elapsedLabel.leadingAnchor.constraint(equalTo: progressSlider.leadingAnchor),

            remainingLabel.topAnchor.constraint(equalTo: progressSlider.bottomAnchor, constant: 2),
            remainingLabel.trailingAnchor.constraint(equalTo: progressSlider.trailingAnchor),

            spacer2.topAnchor.constraint(equalTo: elapsedLabel.bottomAnchor),
            spacer2.bottomAnchor.constraint(equalTo: titleLabel.topAnchor),
            spacer2.heightAnchor.constraint(equalTo: spacer1.heightAnchor, multiplier: 0.75),

            titleLabel.leadingAnchor.constraint(equalTo: mainPageView.leadingAnchor, constant: 24),
            titleLabel.trailingAnchor.constraint(equalTo: mainPageView.trailingAnchor, constant: -24),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            subtitleLabel.leadingAnchor.constraint(equalTo: mainPageView.leadingAnchor, constant: 24),
            subtitleLabel.trailingAnchor.constraint(equalTo: mainPageView.trailingAnchor, constant: -24),

            spacer3.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor),
            spacer3.bottomAnchor.constraint(equalTo: transportStack.topAnchor),
            spacer3.heightAnchor.constraint(equalTo: spacer1.heightAnchor, multiplier: 1.1),

            transportStack.leadingAnchor.constraint(equalTo: mainPageView.leadingAnchor, constant: 54),
            transportStack.trailingAnchor.constraint(equalTo: mainPageView.trailingAnchor, constant: -54),
            transportStack.heightAnchor.constraint(equalToConstant: 52),

            prevButton.widthAnchor.constraint(equalToConstant: 48),
            prevButton.heightAnchor.constraint(equalToConstant: 48),
            playPauseButton.widthAnchor.constraint(equalToConstant: 54),
            playPauseButton.heightAnchor.constraint(equalToConstant: 54),
            nextButton.widthAnchor.constraint(equalToConstant: 48),
            nextButton.heightAnchor.constraint(equalToConstant: 48),

            loadingSpinner.centerXAnchor.constraint(equalTo: playPauseButton.centerXAnchor),
            loadingSpinner.centerYAnchor.constraint(equalTo: playPauseButton.centerYAnchor),

            spacer4.topAnchor.constraint(equalTo: transportStack.bottomAnchor),
            spacer4.bottomAnchor.constraint(equalTo: volumeContainer.topAnchor),
            spacer4.heightAnchor.constraint(equalTo: spacer1.heightAnchor, multiplier: 1.0),

            volumeContainer.leadingAnchor.constraint(equalTo: mainPageView.leadingAnchor, constant: 28),
            volumeContainer.trailingAnchor.constraint(equalTo: mainPageView.trailingAnchor, constant: -28),
            volumeContainer.heightAnchor.constraint(equalToConstant: LibraryStore.shared.hideVolumeBar ? 0 : 30),

            bottomBar.topAnchor.constraint(equalTo: volumeContainer.bottomAnchor, constant: 12),
            bottomBar.leadingAnchor.constraint(equalTo: mainPageView.leadingAnchor, constant: 34),
            bottomBar.trailingAnchor.constraint(equalTo: mainPageView.trailingAnchor, constant: -34),
            bottomBar.heightAnchor.constraint(equalToConstant: 36),
            bottomBar.bottomAnchor.constraint(equalTo: mainPageView.safeAreaLayoutGuide.bottomAnchor, constant: -bottomInset),

            leftActionButton.widthAnchor.constraint(equalToConstant: 36),
            leftActionButton.heightAnchor.constraint(equalToConstant: 36),
            airplayContainer.widthAnchor.constraint(equalToConstant: 36),
            airplayContainer.heightAnchor.constraint(equalToConstant: 36),
            moreButton.widthAnchor.constraint(equalToConstant: 36),
            moreButton.heightAnchor.constraint(equalToConstant: 36),

            // Strictly below the fold (only visible when scrolling down!)
            dividerView.topAnchor.constraint(equalTo: mainPageView.bottomAnchor),
            dividerView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            dividerView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            dividerView.heightAnchor.constraint(equalToConstant: 0.5),

            pillStack.topAnchor.constraint(equalTo: dividerView.bottomAnchor, constant: 18),
            pillStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            pillStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            pillStack.heightAnchor.constraint(equalToConstant: 46),

            upNextHeaderLabel.topAnchor.constraint(equalTo: pillStack.bottomAnchor, constant: 24),
            upNextHeaderLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            upNextHeaderLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),

            queueTableView.topAnchor.constraint(equalTo: upNextHeaderLabel.bottomAnchor, constant: 8),
            queueTableView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            queueTableView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            queueTableView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -40),
            qHeight
        ])
    }

    private func setupAirPlayButton() {
        let iconView = UIImageView(image: IconFactory.image(.airplay, size: 24, color: Theme.accent, style: .classicIOS12))
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.tintColor = Theme.accent
        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        airplayContainer.addSubview(iconView)
        NSLayoutConstraint.activate([
            iconView.centerXAnchor.constraint(equalTo: airplayContainer.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: airplayContainer.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 26),
            iconView.heightAnchor.constraint(equalToConstant: 26)
        ])

        if #available(iOS 11.0, *) {
            let picker = AVRoutePickerView()
            picker.translatesAutoresizingMaskIntoConstraints = false
            picker.tintColor = .clear
            picker.activeTintColor = .clear
            picker.alpha = 0.02
            airplayContainer.addSubview(picker)
            NSLayoutConstraint.activate([
                picker.topAnchor.constraint(equalTo: airplayContainer.topAnchor),
                picker.bottomAnchor.constraint(equalTo: airplayContainer.bottomAnchor),
                picker.leadingAnchor.constraint(equalTo: airplayContainer.leadingAnchor),
                picker.trailingAnchor.constraint(equalTo: airplayContainer.trailingAnchor)
            ])
        }
    }

    private func configurePillButton(_ btn: UIButton, title: String, icon: IconFactory.Name) {
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.setImage(IconFactory.image(icon, size: 17, color: Theme.accent, style: .classicIOS12), for: .normal)
        btn.setTitle("  \(title)", for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        btn.layer.cornerRadius = 10
        btn.layer.masksToBounds = true
    }

    private func makeSmallThumb(diameter: CGFloat, color: UIColor) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        return UIGraphicsImageRenderer(size: size).image { _ in
            color.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
        }
    }

    private func applyTheme() {
        let light = Theme.isLight
        cardContainer.backgroundColor = light ? .white : UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1.0)
        titleLabel.textColor = Theme.textPrimary
        elapsedLabel.textColor = Theme.textSecondary
        remainingLabel.textColor = Theme.textSecondary
        prevButton.tintColor = Theme.textPrimary
        playPauseButton.tintColor = Theme.textPrimary
        nextButton.tintColor = Theme.textPrimary
        loadingSpinner.style = light ? .gray : .white
        dividerView.backgroundColor = Theme.separator
        upNextHeaderLabel.textColor = Theme.textPrimary
        queueTableView.backgroundColor = cardContainer.backgroundColor
        queueTableView.separatorColor = Theme.separator
        updatePillStyles()
    }

    private func updatePillStyles() {
        let pm = AudioPlayerManager.shared
        let pillBg = Theme.isLight ? UIColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1.0) : UIColor(red: 0.15, green: 0.15, blue: 0.17, alpha: 1.0)

        shuffleButton.backgroundColor = pm.isShuffleEnabled ? Theme.accent : pillBg
        shuffleButton.tintColor = pm.isShuffleEnabled ? .white : Theme.accent
        shuffleButton.setTitleColor(pm.isShuffleEnabled ? .white : Theme.accent, for: .normal)

        let repeatActive = pm.repeatMode != .off
        let repeatTitle = pm.repeatMode == .one ? L10n.t("Repeat 1", "Repetir 1") : L10n.t("Repeat", "Repetir")
        repeatButton.setTitle("  \(repeatTitle)", for: .normal)
        repeatButton.backgroundColor = repeatActive ? Theme.accent : pillBg
        repeatButton.tintColor = repeatActive ? .white : Theme.accent
        repeatButton.setTitleColor(repeatActive ? .white : Theme.accent, for: .normal)
    }

    private func observePlayer() {
        NotificationCenter.default.addObserver(self, selector: #selector(refreshState), name: .playerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshTime), name: .playerTimeDidUpdate, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshState), name: .downloadsDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshState), name: .libraryDidChange, object: nil)
    }

    @objc private func refreshState() {
        let pm = AudioPlayerManager.shared
        guard let track = pm.currentTrack else { return }

        titleLabel.text = track.title
        if let album = track.album, !album.isEmpty {
            subtitleLabel.text = "\(track.artist) — \(album)"
        } else {
            subtitleLabel.text = track.artist
        }

        if track.id != lastTrackID {
            lastTrackID = track.id
            artworkImageView.image = IconFactory.artworkPlaceholder
            ImageLoader.shared.load(track.highResArtworkURL ?? track.artworkURL) { [weak self] img in
                if let img = img, self?.lastTrackID == track.id {
                    self?.artworkImageView.image = img
                }
            }
        }

        if pm.isLoading {
            playPauseButton.isHidden = true
            loadingSpinner.startAnimating()
        } else {
            loadingSpinner.stopAnimating()
            playPauseButton.isHidden = false
            let icon: IconFactory.Name = pm.isPlaying ? .pause : .play
            playPauseButton.setImage(IconFactory.image(icon, size: 42, color: Theme.textPrimary, style: .classicIOS12), for: .normal)
        }

        // Subtle iOS 12 artwork scale when paused vs playing
        let targetTransform = pm.isPlaying ? CGAffineTransform.identity : CGAffineTransform(scaleX: 0.84, y: 0.84)
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.2, options: [.allowUserInteraction], animations: {
            self.artworkShadowView.transform = targetTransform
        })

        // Add to Library (+ / ✓) icon on bottom-left (classic Apple Music iOS 12)
        let inLibrary = LibraryStore.shared.isFavorite(track)
        let leftIcon: IconFactory.Name = inLibrary ? .checkmark : .plus
        leftActionButton.setImage(IconFactory.image(leftIcon, size: 22, color: Theme.accent, style: .classicIOS12), for: .normal)

        updatePillStyles()

        // Build Up Next list
        upcomingTracks = []
        if pm.currentIndex >= 0 && pm.currentIndex + 1 < pm.queue.count {
            for i in (pm.currentIndex + 1)..<pm.queue.count {
                upcomingTracks.append((i, pm.queue[i]))
            }
        }
        queueHeightConstraint?.constant = max(60, CGFloat(upcomingTracks.count) * 60)
        queueTableView.reloadData()
    }

    @objc private func refreshTime() {
        guard !isScrubbing else { return }
        let pm = AudioPlayerManager.shared
        let dur = max(pm.duration, 1)
        progressSlider.value = Float(min(max(pm.currentTime / dur, 0), 1))
        elapsedLabel.text = formatTime(pm.currentTime)
        remainingLabel.text = "-\(formatTime(max(0, pm.duration - pm.currentTime)))"
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: - Actions

    @objc private func handleDismiss() {
        if let custom = onCustomDismiss {
            custom()
        } else {
            dismiss(animated: true)
        }
    }
    @objc private func handlePrev() { AudioPlayerManager.shared.previousTrack() }
    @objc private func handlePlayPause() { AudioPlayerManager.shared.togglePlayPause() }
    @objc private func handleNext() { AudioPlayerManager.shared.nextTrack() }
    @objc private func handleShuffle() { AudioPlayerManager.shared.toggleShuffle() }
    @objc private func handleRepeat() { AudioPlayerManager.shared.cycleRepeatMode() }

    @objc private func sliderTouchDown() { isScrubbing = true }
    @objc private func sliderValueChanged() {
        let pm = AudioPlayerManager.shared
        let target = TimeInterval(progressSlider.value) * pm.duration
        elapsedLabel.text = formatTime(target)
        remainingLabel.text = "-\(formatTime(max(0, pm.duration - target)))"
    }
    @objc private func sliderTouchUp() {
        isScrubbing = false
        let pm = AudioPlayerManager.shared
        pm.seek(to: TimeInterval(progressSlider.value) * pm.duration)
    }

    @objc private func handleAddToLibraryTap() {
        guard let track = AudioPlayerManager.shared.currentTrack else { return }
        LibraryStore.shared.toggleFavorite(track)
        refreshState()
    }

    @objc private func handleDownloadTap() {
        guard let track = AudioPlayerManager.shared.currentTrack else { return }
        if LibraryStore.shared.localFileURL(for: track.id) != nil {
            let alert = UIAlertController(
                title: L10n.t("Downloaded", "Descargada"),
                message: L10n.t("This song is saved for offline playback.", "Esta canción está guardada para reproducirse sin conexión."),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }
        DownloadManager.shared.download(track: track) { [weak self] ok, msg in
            let alert = UIAlertController(title: ok ? L10n.t("Downloaded", "Descargada") : "Error", message: msg, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self?.present(alert, animated: true)
        }
    }

    @objc private func handleMoreTap() {
        guard let track = AudioPlayerManager.shared.currentTrack else { return }
        let sheet = UIAlertController(title: track.title, message: track.artist, preferredStyle: .actionSheet)

        // Classic iOS 12 Plain Lyrics modal!
        sheet.addAction(UIAlertAction(title: L10n.t("Lyrics", "Letras"), style: .default) { [weak self] _ in
            let lyricsVC = ClassicIOS12LyricsViewController(track: track)
            let nav = UINavigationController(rootViewController: lyricsVC)
            if #available(iOS 13.0, *) {
                nav.modalPresentationStyle = .pageSheet
            }
            self?.present(nav, animated: true)
        })

        let liked = LibraryStore.shared.isFavorite(track)
        sheet.addAction(UIAlertAction(
            title: liked ? L10n.t("Remove from Favorites", "Quitar de Me gusta") : L10n.t("Love", "Me gusta"),
            style: .default
        ) { _ in
            LibraryStore.shared.toggleFavorite(track)
        })

        if LibraryStore.shared.localFileURL(for: track.id) == nil {
            sheet.addAction(UIAlertAction(title: L10n.t("Download", "Descargar"), style: .default) { [weak self] _ in
                self?.handleDownloadTap()
            })
        }

        let prefersOrig = LibraryStore.shared.prefersOriginalAudio(for: track.id)
        sheet.addAction(UIAlertAction(
            title: prefersOrig
                ? L10n.t("Re-enable JioSaavn for This Song", "Volver a usar JioSaavn en esta canción")
                : L10n.t("Ignore JioSaavn for This Song (Always)", "Ignorar JioSaavn en esta canción (siempre)"),
            style: .default
        ) { _ in
            if prefersOrig {
                AudioPlayerManager.shared.reloadCurrentTrackWithAddonAudio()
            } else {
                AudioPlayerManager.shared.reloadCurrentTrackWithOriginalAudio()
            }
        })

        sheet.addAction(UIAlertAction(title: L10n.t("Share Song...", "Compartir canción..."), style: .default) { [weak self] _ in
            let urlStr = "https://music.youtube.com/watch?v=\(track.id)"
            let act = UIActivityViewController(activityItems: ["\(track.title) — \(track.artist)", urlStr], applicationActivities: nil)
            if let pop = act.popoverPresentationController, let self = self {
                pop.sourceView = self.moreButton
                pop.sourceRect = self.moreButton.bounds
            }
            self?.present(act, animated: true)
        })

        sheet.addAction(UIAlertAction(title: L10n.t("Cancel", "Cancelar"), style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = moreButton
            pop.sourceRect = moreButton.bounds
        }
        present(sheet, animated: true)
    }

    // MARK: - Up Next Queue TableView

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return upcomingTracks.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "IOS12QueueCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "IOS12QueueCell")
        let item = upcomingTracks[indexPath.row].track
        cell.backgroundColor = cardContainer.backgroundColor
        cell.textLabel?.text = item.title
        cell.textLabel?.textColor = Theme.textPrimary
        cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .regular)
        cell.detailTextLabel?.text = item.artist
        cell.detailTextLabel?.textColor = Theme.textSecondary
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        cell.imageView?.image = IconFactory.artworkPlaceholder
        cell.imageView?.layer.cornerRadius = 6
        cell.imageView?.layer.masksToBounds = true
        ImageLoader.shared.load(item.artworkURL) { [weak cell] img in
            guard let img = img else { return }
            let size = CGSize(width: 44, height: 44)
            cell?.imageView?.image = UIGraphicsImageRenderer(size: size).image { _ in
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 6).addClip()
                img.draw(in: CGRect(origin: .zero, size: size))
            }
            cell?.setNeedsLayout()
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let qIdx = upcomingTracks[indexPath.row].queueIndex
        AudioPlayerManager.shared.jumpToQueueIndex(qIdx)
    }
}

/// Classic iOS 12 Apple Music plain scrollable Lyrics modal sheet (opened from ••• -> Lyrics)
final class ClassicIOS12LyricsViewController: UIViewController {
    private let track: Track
    private let textView = UITextView()
    private let headerTitle = UILabel()
    private let headerSubtitle = UILabel()
    private let spinner = UIActivityIndicatorView(style: .gray)

    init(track: Track) {
        self.track = track
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: L10n.t("Done", "Listo"),
            style: .done,
            target: self,
            action: #selector(handleDone)
        )
        navigationItem.rightBarButtonItem?.tintColor = Theme.accent

        headerTitle.translatesAutoresizingMaskIntoConstraints = false
        headerTitle.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        headerTitle.textColor = Theme.textPrimary
        headerTitle.text = track.title
        headerTitle.numberOfLines = 2

        headerSubtitle.translatesAutoresizingMaskIntoConstraints = false
        headerSubtitle.font = UIFont.systemFont(ofSize: 15, weight: .regular)
        headerSubtitle.textColor = Theme.textSecondary
        headerSubtitle.text = track.album.map { "\(track.artist) — \($0)" } ?? track.artist

        let sep = UIView()
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.backgroundColor = Theme.separator

        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.backgroundColor = .clear
        textView.textColor = Theme.textPrimary
        textView.font = UIFont.systemFont(ofSize: 17, weight: .regular)
        textView.isEditable = false
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 32, right: 16)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.style = Theme.isLight ? .gray : .white
        spinner.startAnimating()

        view.addSubview(headerTitle)
        view.addSubview(headerSubtitle)
        view.addSubview(sep)
        view.addSubview(textView)
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            headerTitle.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            headerTitle.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            headerTitle.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            headerSubtitle.topAnchor.constraint(equalTo: headerTitle.bottomAnchor, constant: 4),
            headerSubtitle.leadingAnchor.constraint(equalTo: headerTitle.leadingAnchor),
            headerSubtitle.trailingAnchor.constraint(equalTo: headerTitle.trailingAnchor),

            sep.topAnchor.constraint(equalTo: headerSubtitle.bottomAnchor, constant: 14),
            sep.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            sep.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            sep.heightAnchor.constraint(equalToConstant: 0.5),

            textView.topAnchor.constraint(equalTo: sep.bottomAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            spinner.centerXAnchor.constraint(equalTo: textView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: textView.centerYAnchor)
        ])

        LyricsService.shared.fetchLyrics(for: track) { [weak self] result in
            DispatchQueue.main.async {
                self?.spinner.stopAnimating()
                if let res = result, !res.lines.isEmpty {
                    self?.textView.text = res.lines.map { $0.text }.joined(separator: "\n")
                } else {
                    self?.textView.text = L10n.t("No lyrics available for this song.", "No hay letras disponibles para esta canción.")
                }
            }
        }
    }

    @objc private func handleDone() { dismiss(animated: true) }
}
