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

            stackView.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 44),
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
        edgeMask.locations = [0.0, 0.07, 0.78, 1.0]
        layer.mask = edgeMask
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        resyncTimer?.invalidate()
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
        guard isSynced, !lines.isEmpty else { return }
        var newIdx = -1
        for (i, line) in lines.enumerated() {
            if let t = line.time, t <= currentTime + 0.30 {
                newIdx = i
            } else {
                break
            }
        }
        if newIdx != activeIndex {
            setActiveIndex(newIdx, animated: true)
        }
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

    private static let blurQueue = DispatchQueue(label: "app.bitchord.legacy.lyricblur", qos: .userInitiated)
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    init(text: String, isPad: Bool) {
        super.init(frame: .zero)
        backgroundColor = .clear

        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = text
        label.font = UIFont.systemFont(ofSize: isPad ? 34 : 30, weight: .heavy)
        label.textColor = .white
        label.numberOfLines = 0
        label.textAlignment = .left
        label.layer.anchorPoint = CGPoint(x: 0.0, y: 0.5)
        label.layer.shadowColor = UIColor.white.cgColor
        label.layer.shadowOffset = .zero

        blurredImageView.translatesAutoresizingMaskIntoConstraints = false
        blurredImageView.contentMode = .center
        blurredImageView.alpha = 0
        blurredImageView.isUserInteractionEnabled = false

        addSubview(blurredImageView)
        addSubview(label)

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),

            blurredImageView.centerXAnchor.constraint(equalTo: label.centerXAnchor),
            blurredImageView.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            blurredImageView.widthAnchor.constraint(equalTo: label.widthAnchor, constant: 24),
            blurredImageView.heightAnchor.constraint(equalTo: label.heightAnchor, constant: 24)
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

    func applyStyle(state: LineState, animated: Bool) {
        let labelAlpha: CGFloat
        let blurAlpha: CGFloat
        let scale: CGFloat
        let glowOpacity: Float
        let needsBlurImage: Bool

        switch state {
        case .active:
            labelAlpha = 1.0
            blurAlpha = 0.0
            scale = 1.0
            glowOpacity = 0.45
            needsBlurImage = false
        case .plain:
            labelAlpha = 0.92
            blurAlpha = 0.0
            scale = 0.98
            glowOpacity = 0.0
            needsBlurImage = false
        case .browsing:
            labelAlpha = 0.86
            blurAlpha = 0.0
            scale = 0.96
            glowOpacity = 0.0
            needsBlurImage = false
        case .past(let blur):
            scale = 0.94
            glowOpacity = 0.0
            needsBlurImage = blur
            labelAlpha = blur ? 0.08 : 0.26
            blurAlpha = blur ? 0.28 : 0.0
        case .upcoming(let distance, let blur):
            glowOpacity = 0.0
            needsBlurImage = blur
            if distance == 1 {
                scale = 0.95
                labelAlpha = blur ? 0.16 : 0.44
                blurAlpha = blur ? 0.46 : 0.0
            } else if distance == 2 {
                scale = 0.93
                labelAlpha = blur ? 0.06 : 0.30
                blurAlpha = blur ? 0.34 : 0.0
            } else {
                scale = 0.91
                labelAlpha = blur ? 0.02 : 0.20
                blurAlpha = blur ? 0.22 : 0.0
            }
        }

        if needsBlurImage && !didRenderBlur && label.bounds.width > 40 && label.bounds.height > 10 {
            renderBlurredSnapshot()
        }

        let applyBlock = {
            self.label.alpha = (needsBlurImage && self.blurredImageView.image != nil) ? labelAlpha : max(labelAlpha, blurAlpha)
            self.blurredImageView.alpha = (needsBlurImage && self.blurredImageView.image != nil) ? blurAlpha : 0.0
            let t = CGAffineTransform(scaleX: scale, y: scale)
            self.transform = t
            self.label.layer.shadowRadius = glowOpacity > 0 ? 8 : 0
            self.label.layer.shadowOpacity = glowOpacity
        }

        if animated {
            UIView.animate(
                withDuration: 0.44,
                delay: 0,
                usingSpringWithDamping: 0.86,
                initialSpringVelocity: 0.15,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: applyBlock
            )
        } else {
            applyBlock()
        }
    }

    private func renderBlurredSnapshot() {
        didRenderBlur = true
        let text = label.text ?? ""
        let font = label.font ?? UIFont.systemFont(ofSize: 30, weight: .heavy)
        let size = label.bounds.size
        guard size.width > 20, size.height > 10 else { return }

        let pad: CGFloat = 12
        let canvasSize = CGSize(width: size.width + pad * 2, height: size.height + pad * 2)
        let renderer = UIGraphicsImageRenderer(size: canvasSize)
        let rawImg = renderer.image { _ in
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .left
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: UIColor.white,
                .paragraphStyle: paragraph
            ]
            (text as NSString).draw(in: CGRect(x: pad, y: pad, width: size.width, height: size.height), withAttributes: attrs)
        }

        FluidLyricLineView.blurQueue.async { [weak self] in
            guard let ciInput = CIImage(image: rawImg),
                  let filter = CIFilter(name: "CIGaussianBlur") else { return }
            filter.setValue(ciInput, forKey: kCIInputImageKey)
            filter.setValue(4.2, forKey: kCIInputRadiusKey)
            guard let output = filter.outputImage,
                  let cgImg = FluidLyricLineView.ciContext.createCGImage(output, from: ciInput.extent) else { return }
            let blurred = UIImage(cgImage: cgImg, scale: rawImg.scale, orientation: .up)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.blurredImageView.image = blurred
                if self.blurredImageView.alpha == 0 && self.label.alpha < 0.5 {
                    self.blurredImageView.alpha = self.label.alpha
                    self.label.alpha = 0.08
                }
            }
        }
    }
}
