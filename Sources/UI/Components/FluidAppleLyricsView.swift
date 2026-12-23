import CoreImage
import UIKit

/// Fluid Apple Music / BitChord-style synced lyrics view built with UIScrollView + UIStackView
/// (zero UITableView reloadData jitter, 60fps spring scrolling to top anchor, real CIGaussianBlur
/// on distant lines, and instant unblur while manually scrolling). 100% iOS 12.0+ UIKit.
final class FluidAppleLyricsView: UIView, UIScrollViewDelegate {
    var onSeek: ((TimeInterval) -> Void)?

    private let scrollView = UIScrollView()
    private let stackView = UIStackView()
    private let edgeMask = CAGradientLayer()

    private var lines: [LyricLine] = []
    private var lineViews: [FluidLyricLineView] = []
    private var isSynced = false
    private var activeIndex: Int = -1
    private var isUserScrolling = false
    private var resyncTimer: Timer?
    private var sweepDisplayLink: CADisplayLink?
    private var lastSyncedPlaybackTime: TimeInterval = 0
    private var lastSyncedWallTime: CFTimeInterval = 0
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.backgroundColor = .clear
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        scrollView.delegate = self

        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .vertical
        stackView.alignment = .fill
        stackView.spacing = isPad ? 26 : 22

        scrollView.addSubview(stackView)
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),

            stackView.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 18),
            stackView.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -320),
            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 10),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -10),
            stackView.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -20)
        ])

        edgeMask.colors = [
            UIColor.clear.cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.clear.cgColor
        ]
        edgeMask.locations = [0.0, 0.11, 0.80, 1.0]
        layer.mask = edgeMask
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        resyncTimer?.invalidate()
        stopSweepDisplayLink()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopSweepDisplayLink()
        } else {
            startSweepDisplayLinkIfNeeded()
        }
    }

    private func startSweepDisplayLinkIfNeeded() {
        guard sweepDisplayLink == nil, window != nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(handleSweepTick))
        link.preferredFramesPerSecond = 30
        link.add(to: .main, forMode: .common)
        sweepDisplayLink = link
    }

    private func stopSweepDisplayLink() {
        sweepDisplayLink?.invalidate()
        sweepDisplayLink = nil
    }

    @objc private func handleSweepTick() {
        guard !isHidden,
              isSynced,
              LibraryStore.shared.wordByWordLyricsEnabled,
              !LibraryStore.shared.reduceAnimations,
              activeIndex >= 0,
              activeIndex < lines.count,
              activeIndex < lineViews.count,
              let lineStart = lines[activeIndex].time else { return }

        let pm = AudioPlayerManager.shared
        let nowWall = CACurrentMediaTime()
        let interpolatedTime: TimeInterval
        if pm.isPlaying && lastSyncedWallTime > 0 {
            interpolatedTime = lastSyncedPlaybackTime + min(0.5, nowWall - lastSyncedWallTime)
        } else {
            interpolatedTime = lastSyncedPlaybackTime
        }

        let lineEnd: TimeInterval
        if activeIndex + 1 < lines.count, let nextT = lines[activeIndex + 1].time, nextT > lineStart + 0.3 {
            lineEnd = min(nextT, lineStart + 8.0)
        } else {
            lineEnd = lineStart + 4.0
        }

        let duration = max(0.45, (lineEnd - lineStart) * 0.90)
        let progress = CGFloat(max(0.0, min(1.0, (interpolatedTime - lineStart) / duration)))
        lineViews[activeIndex].applySweepProgress(progress)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        edgeMask.frame = bounds
    }

    func setLyrics(_ result: LyricsResult?) {
        resyncTimer?.invalidate()
        isUserScrolling = false
        activeIndex = -1

        for v in lineViews {
            stackView.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        lineViews = []
        lines = result?.lines ?? []
        isSynced = result?.isSynced ?? false

        for (idx, line) in lines.enumerated() {
            let lv = FluidLyricLineView(text: line.text, isPad: isPad)
            lv.onTap = { [weak self] in
                guard let self = self else { return }
                if let t = line.time {
                    self.isUserScrolling = false
                    self.resyncTimer?.invalidate()
                    self.onSeek?(t)
                    self.setActiveIndex(idx, animated: true)
                }
            }
            stackView.addArrangedSubview(lv)
            lineViews.append(lv)
        }

        scrollView.setContentOffset(.zero, animated: false)
        layoutIfNeeded()
        updateAllLineStyles(animated: false)
    }

    func updatePlaybackTime(_ currentTime: TimeInterval) {
        lastSyncedPlaybackTime = currentTime
        lastSyncedWallTime = CACurrentMediaTime()
        guard isSynced, !lines.isEmpty else { return }
        var newIdx = -1
        for (i, line) in lines.enumerated() {
            if let t = line.time, t <= currentTime + 0.20 {
                newIdx = i
            } else {
                break
            }
        }
        if newIdx != activeIndex {
            setActiveIndex(newIdx, animated: true)
        }
        startSweepDisplayLinkIfNeeded()
    }

    func setActiveIndex(_ newIndex: Int, animated: Bool) {
        activeIndex = newIndex
        updateAllLineStyles(animated: animated)
        if !isUserScrolling {
            scrollToActiveLine(animated: animated)
        }
    }

    func refreshStyles() {
        updateAllLineStyles(animated: false)
    }

    private func updateAllLineStyles(animated: Bool) {
        let shouldBlur = LibraryStore.shared.dimInactiveLyrics && isSynced && !isUserScrolling
        let reduceAnim = LibraryStore.shared.reduceAnimations || !animated

        for (idx, view) in lineViews.enumerated() {
            if !isSynced {
                view.applyStyle(state: .plain, animated: !reduceAnim)
            } else if idx == activeIndex {
                view.applyStyle(state: .active, animated: !reduceAnim)
            } else if isUserScrolling || !LibraryStore.shared.dimInactiveLyrics {
                view.applyStyle(state: .browsing, animated: !reduceAnim)
            } else {
                let dist = (activeIndex >= 0) ? (idx - activeIndex) : idx
                if dist < 0 {
                    view.applyStyle(state: .past(blur: shouldBlur), animated: !reduceAnim)
                } else {
                    view.applyStyle(state: .upcoming(distance: dist, blur: shouldBlur), animated: !reduceAnim)
                }
            }
        }
    }

    private func scrollToActiveLine(animated: Bool) {
        guard activeIndex >= 0, activeIndex < lineViews.count, bounds.height > 40 else { return }
        layoutIfNeeded()
        let targetView = lineViews[activeIndex]
        let frameInScroll = stackView.convert(targetView.frame, to: scrollView)
        // Exact BitChord / Apple Music top anchor: active line sits near the top (~18% down on iPhone, ~28% on iPad)
        let anchorRatio: CGFloat = isPad ? 0.28 : 0.18
        let desiredY = frameInScroll.minY - (bounds.height * anchorRatio)
        let maxOffset = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let clampedY = max(0, min(desiredY, maxOffset))

        if animated && !LibraryStore.shared.reduceAnimations {
            UIView.animate(
                withDuration: 0.56,
                delay: 0,
                usingSpringWithDamping: 0.88,
                initialSpringVelocity: 0.18,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: {
                    self.scrollView.contentOffset = CGPoint(x: 0, y: clampedY)
                }
            )
        } else {
            scrollView.setContentOffset(CGPoint(x: 0, y: clampedY), animated: false)
        }
    }

    // MARK: - UIScrollViewDelegate (Unblur while manually scrolling, then smoothly re-sync)

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        resyncTimer?.invalidate()
        if !isUserScrolling {
            isUserScrolling = true
            updateAllLineStyles(animated: true)
        }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            scheduleResync()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        scheduleResync()
    }

    private func scheduleResync() {
        resyncTimer?.invalidate()
        resyncTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.isUserScrolling = false
            self.updateAllLineStyles(animated: true)
            self.scrollToActiveLine(animated: true)
        }
    }
}

// MARK: - Individual Fluid Lyric Line with Cached Optical Gaussian Blur

private final class FluidLyricLineView: UIView {
    enum LineState {
        case active
        case browsing
        case plain
        case past(blur: Bool)
        case upcoming(distance: Int, blur: Bool)
    }

    var onTap: (() -> Void)?

    private let label = UILabel()
    private let blurredImageView = UIImageView()
    private var didRenderBlur = false
    private var lastBlurWidth: CGFloat = 0

    private static let blurQueue = DispatchQueue(label: "app.bitchord.legacy.lyricblur", qos: .utility)
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: true])

    init(text: String, isPad: Bool) {
        super.init(frame: .zero)
        backgroundColor = .clear

        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = text
        label.font = UIFont.systemFont(ofSize: isPad ? 33 : 29, weight: .bold)
        label.textColor = .white
        label.numberOfLines = 0
        label.textAlignment = .left

        blurredImageView.translatesAutoresizingMaskIntoConstraints = false
        blurredImageView.contentMode = .scaleToFill
        blurredImageView.alpha = 0
        blurredImageView.isUserInteractionEnabled = false

        addSubview(blurredImageView)
        addSubview(label)

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),

            blurredImageView.topAnchor.constraint(equalTo: label.topAnchor, constant: -10),
            blurredImageView.bottomAnchor.constraint(equalTo: label.bottomAnchor, constant: 10),
            blurredImageView.leadingAnchor.constraint(equalTo: label.leadingAnchor, constant: -10),
            blurredImageView.trailingAnchor.constraint(equalTo: label.trailingAnchor, constant: 10)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func handleTap() {
        onTap?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width > 40 && abs(bounds.width - lastBlurWidth) > 8 {
            lastBlurWidth = bounds.width
            didRenderBlur = false
        }
    }

    private var targetVisualAlpha: CGFloat = 1.0
    private var wantsBlur: Bool = false

    func applyStyle(state: LineState, animated: Bool) {
        let visualAlpha: CGFloat
        let scale: CGFloat
        let needsBlurImage: Bool

        switch state {
        case .active:
            visualAlpha = 1.0
            scale = 1.0
            needsBlurImage = false
        case .plain:
            visualAlpha = 0.92
            scale = 0.98
            needsBlurImage = false
        case .browsing:
            visualAlpha = 0.86
            scale = 0.97
            needsBlurImage = false
        case .past(let blur):
            // Already-sung lines stay bright white & bold like Apple Music / BitChord, just softly blurred
            scale = 0.96
            needsBlurImage = blur
            visualAlpha = 0.80
        case .upcoming(let distance, let blur):
            needsBlurImage = blur
            if distance == 1 {
                scale = 0.96
                visualAlpha = 0.54
            } else if distance == 2 {
                scale = 0.95
                visualAlpha = 0.40
            } else {
                scale = 0.94
                visualAlpha = 0.26
            }
        }

        targetVisualAlpha = visualAlpha
        wantsBlur = needsBlurImage

        if needsBlurImage && !didRenderBlur && label.bounds.width > 40 && label.bounds.height > 10 {
            renderBlurredSnapshot()
        }

        // Reset attributed sweep when leaving active state or when word-by-word sweep is disabled
        if case .active = state {
            if !LibraryStore.shared.wordByWordLyricsEnabled || LibraryStore.shared.reduceAnimations {
                clearSweepHighlight()
            }
        } else {
            clearSweepHighlight()
        }

        let showBlurNow = needsBlurImage && (blurredImageView.image != nil)
        // Left-aligned scaling so the active line and inactive lines share the EXACT same left margin
        let dx = -bounds.width * (1.0 - scale) * 0.5
        let targetTransform = CGAffineTransform(translationX: dx, y: 0).scaledBy(x: scale, y: scale)

        let applyBlock = {
            // Never show BOTH label and blurredImageView simultaneously (eliminates double/ghost text)
            self.label.alpha = showBlurNow ? 0.0 : visualAlpha
            self.blurredImageView.alpha = showBlurNow ? visualAlpha : 0.0
            self.transform = targetTransform
        }

        if animated {
            UIView.animate(
                withDuration: 0.42,
                delay: 0,
                usingSpringWithDamping: 0.88,
                initialSpringVelocity: 0.15,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: applyBlock
            )
        } else {
            applyBlock()
        }
    }

    private var lastSweepStep: Int = -1

    /// Smooth character-by-character left-to-right karaoke sweep (works across single & multi-line lyrics on iOS 12+).
    func applySweepProgress(_ progress: CGFloat) {
        guard let text = label.text, !text.isEmpty else { return }
        let nsText = text as NSString
        let total = nsText.length
        guard total > 0 else { return }

        let headPos = progress * CGFloat(total + 4)
        let quant = Int(headPos * 3.0)
        if quant == lastSweepStep { return }
        lastSweepStep = quant

        let attr = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: label.font ?? UIFont.systemFont(ofSize: 29, weight: .bold),
                .foregroundColor: UIColor(white: 1.0, alpha: 0.38)
            ]
        )

        let fullEnd = max(0, min(total, Int(floor(headPos)) - 3))
        if fullEnd > 0 {
            attr.addAttribute(.foregroundColor, value: UIColor.white, range: NSRange(location: 0, length: fullEnd))
        }

        // Soft 4-character feathered transition edge so letters light up smoothly from left to right
        let featherStart = fullEnd
        let featherEnd = min(total, Int(ceil(headPos)) + 1)
        if featherEnd > featherStart {
            for i in featherStart..<featherEnd {
                let dist = CGFloat(i) - (headPos - 3.0)
                let t = max(0.0, min(1.0, 1.0 - dist / 4.0))
                let alpha = 0.38 + (0.62 * t)
                attr.addAttribute(.foregroundColor, value: UIColor(white: 1.0, alpha: alpha), range: NSRange(location: i, length: 1))
            }
        }

        label.attributedText = attr
    }

    private func clearSweepHighlight() {
        guard lastSweepStep != -1 else { return }
        lastSweepStep = -1
        let raw = label.text
        label.attributedText = nil
        label.text = raw
        label.textColor = .white
    }

    private func renderBlurredSnapshot() {
        didRenderBlur = true
        let size = label.bounds.size
        guard size.width > 20, size.height > 10 else { return }

        // Render the exact UILabel layout (identical line-wrapping, zero ghost mismatch!)
        let pad: CGFloat = 10
        let canvasSize = CGSize(width: size.width + pad * 2, height: size.height + pad * 2)
        let savedAlpha = label.alpha
        label.alpha = 1.0
        let renderer = UIGraphicsImageRenderer(size: canvasSize)
        let rawImg = renderer.image { ctx in
            ctx.cgContext.translateBy(x: pad, y: pad)
            label.layer.render(in: ctx.cgContext)
        }
        label.alpha = savedAlpha

        FluidLyricLineView.blurQueue.async { [weak self] in
            guard let ciInput = CIImage(image: rawImg),
                  let filter = CIFilter(name: "CIGaussianBlur") else { return }
            filter.setValue(ciInput, forKey: kCIInputImageKey)
            filter.setValue(2.0, forKey: kCIInputRadiusKey)
            guard let output = filter.outputImage,
                  let cgImg = FluidLyricLineView.ciContext.createCGImage(output, from: ciInput.extent) else { return }
            let blurred = UIImage(cgImage: cgImg, scale: rawImg.scale, orientation: .up)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.blurredImageView.image = blurred
                if self.wantsBlur {
                    self.blurredImageView.alpha = self.targetVisualAlpha
                    self.label.alpha = 0.0
                }
            }
        }
    }
}
