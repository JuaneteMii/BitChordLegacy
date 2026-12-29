import UIKit

protocol NowPlayingArtworkMorphTarget: AnyObject {
    var morphArtworkView: UIImageView { get }
    var morphArtworkShadowContainer: UIView? { get }
}

final class NowPlayingTransitionDelegate: NSObject, UIViewControllerTransitioningDelegate {
    weak var presentingRootView: UIView?
    weak var tabBarView: UIView?
    weak var miniPlayerView: MiniPlayerBar?
    var miniPlayerFrame: CGRect = .zero

    // MARK: - Direct 1:1 Finger-Tracked Interactive Dismiss (Zero CALayer.speed=0 / Zero Black Screen)

    private struct InteractiveSession {
        weak var vc: UIViewController?
        weak var container: UIView?
        weak var dimView: UIView?
        weak var playerArtView: UIImageView?
        weak var playerShadowContainer: UIView?
        weak var miniArtView: UIImageView?
        var morphWrapper: UIView?
        var morphImage: UIImageView?
        var fullBounds: CGRect
        var targetMiniRect: CGRect
        var startArtRect: CGRect
        var miniArtRect: CGRect
        var startShadowOpacity: Float
        var isFinishing: Bool = false
    }

    private var activeSession: InteractiveSession?

    var isInteractiveDismissActive: Bool {
        activeSession != nil
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        return a + (b - a) * t
    }

    private func lerpRect(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
        return CGRect(
            x: lerp(a.origin.x, b.origin.x, t),
            y: lerp(a.origin.y, b.origin.y, t),
            width: lerp(a.size.width, b.size.width, t),
            height: lerp(a.size.height, b.size.height, t)
        )
    }

    private func resolvedMiniRect(in container: UIView) -> CGRect {
        if let mini = miniPlayerView, let sup = mini.superview, mini.bounds.height > 0 {
            // UIView.center and UIView.bounds are unaffected by CGAffineTransform,
            // so this stays 100% accurate even after iPad rotation while the player is open.
            let restingCenter = sup.convert(mini.center, to: container)
            return CGRect(
                x: restingCenter.x - mini.bounds.width * 0.5,
                y: restingCenter.y - mini.bounds.height * 0.5,
                width: mini.bounds.width,
                height: mini.bounds.height
            )
        }
        let fullBounds = container.bounds
        return miniPlayerFrame.height > 0
            ? miniPlayerFrame
            : CGRect(x: 0, y: fullBounds.height - 110, width: fullBounds.width, height: 60)
    }

    func beginInteractiveDismiss(from vc: UIViewController) {
        guard activeSession == nil, let container = vc.view.superview else { return }

        let fullBounds = container.bounds
        let targetMiniRect = resolvedMiniRect(in: container)

        let miniArtView = miniPlayerView?.miniArtworkImageView
        let miniArtRect: CGRect = {
            if let art = miniArtView {
                return CGRect(
                    x: targetMiniRect.origin.x + art.frame.origin.x,
                    y: targetMiniRect.origin.y + art.frame.origin.y,
                    width: art.frame.width > 0 ? art.frame.width : 42,
                    height: art.frame.height > 0 ? art.frame.height : 42
                )
            }
            return CGRect(x: 10, y: targetMiniRect.origin.y + 9, width: 42, height: 42)
        }()

        let morphTarget = vc as? NowPlayingArtworkMorphTarget
        let playerArtView = morphTarget?.morphArtworkView
        let playerShadowContainer = morphTarget?.morphArtworkShadowContainer
        let startArtRect = playerArtView?.convert(playerArtView?.bounds ?? .zero, to: container) ?? .zero
        let startShadow = playerShadowContainer?.layer.shadowOpacity ?? 0.55

        let placeholder = IconFactory.artworkPlaceholder
        let isRealImage: (UIImage?) -> Bool = { img in
            guard let img = img else { return false }
            if let ph = placeholder, img.isEqual(ph) { return false }
            return true
        }
        let chosenArt: UIImage? = isRealImage(playerArtView?.image)
            ? playerArtView?.image
            : (isRealImage(miniArtView?.image) ? miniArtView?.image : placeholder)

        var morphWrapper: UIView?
        var morphImage: UIImageView?
        if !LibraryStore.shared.reduceAnimations && startArtRect.width > 24 {
            let wrap = UIView(frame: startArtRect)
            wrap.isUserInteractionEnabled = false
            wrap.layer.shadowColor = UIColor.black.cgColor
            wrap.layer.shadowOpacity = startShadow
            wrap.layer.shadowRadius = 20
            wrap.layer.shadowOffset = CGSize(width: 0, height: 12)

            let img = UIImageView(frame: wrap.bounds)
            img.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            img.contentMode = .scaleAspectFill
            img.clipsToBounds = true
            img.layer.cornerRadius = startArtRect.width > 100 ? 12 : 8
            img.image = chosenArt
            wrap.addSubview(img)

            container.addSubview(wrap)
            morphWrapper = wrap
            morphImage = img

            playerArtView?.alpha = 0
            playerShadowContainer?.layer.shadowOpacity = 0
            miniArtView?.alpha = 0
        }

        vc.view.clipsToBounds = true

        activeSession = InteractiveSession(
            vc: vc,
            container: container,
            dimView: container.viewWithTag(9942),
            playerArtView: playerArtView,
            playerShadowContainer: playerShadowContainer,
            miniArtView: miniArtView,
            morphWrapper: morphWrapper,
            morphImage: morphImage,
            fullBounds: fullBounds,
            targetMiniRect: targetMiniRect,
            startArtRect: startArtRect,
            miniArtRect: miniArtRect,
            startShadowOpacity: startShadow,
            isFinishing: false
        )
    }

    func updateInteractiveDismiss(progress rawProgress: CGFloat) {
        guard let session = activeSession, !session.isFinishing, let vc = session.vc else { return }
        let p = min(max(rawProgress, 0.0), 1.0)

        let dy = lerp(0, session.targetMiniRect.origin.y, p)
        vc.view.transform = CGAffineTransform(translationX: 0, y: dy)
        vc.view.layer.cornerRadius = lerp(0, 18, p)
        vc.view.alpha = max(0.0, 1.0 - p * 1.15)

        session.dimView?.alpha = 1.0 - p

        let bgScale = lerp(0.95, 1.0, p)
        presentingRootView?.transform = CGAffineTransform(scaleX: bgScale, y: bgScale)

        let barShift = lerp(120, 0, p)
        tabBarView?.transform = CGAffineTransform(translationX: 0, y: barShift)
        miniPlayerView?.transform = CGAffineTransform(translationX: 0, y: barShift)
        miniPlayerView?.alpha = min(1.0, p * 1.2)

        if let wrap = session.morphWrapper, let img = session.morphImage {
            wrap.frame = lerpRect(session.startArtRect, session.miniArtRect, p)
            img.layer.cornerRadius = lerp(session.startArtRect.width > 100 ? 12 : 8, 7, p)
            wrap.layer.shadowOpacity = Float(lerp(CGFloat(session.startShadowOpacity), 0.0, min(1.0, p * 1.25)))
        }
    }

    func finishInteractiveDismiss(shouldDismiss: Bool, velocityY: CGFloat) {
        guard var session = activeSession, !session.isFinishing else { return }
        session.isFinishing = true
        activeSession = session

        guard let vc = session.vc else {
            session.morphWrapper?.removeFromSuperview()
            activeSession = nil
            return
        }

        let duration: TimeInterval = LibraryStore.shared.reduceAnimations ? 0.01 : 0.44
        let springVelocity = min(max(abs(velocityY) / 900.0, 0.25), 1.2)

        if let wrap = session.morphWrapper {
            let fromShadow = wrap.layer.shadowOpacity
            let toShadow: Float = shouldDismiss ? 0.0 : session.startShadowOpacity
            let anim = CABasicAnimation(keyPath: "shadowOpacity")
            anim.fromValue = fromShadow
            anim.toValue = toShadow
            anim.duration = duration * 0.8
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            wrap.layer.add(anim, forKey: "bclShadowFade")
            wrap.layer.shadowOpacity = toShadow
        }

        UIView.animate(
            withDuration: duration,
            delay: 0,
            usingSpringWithDamping: shouldDismiss ? 0.90 : 0.86,
            initialSpringVelocity: springVelocity,
            options: [.curveEaseOut, .allowUserInteraction],
            animations: {
                if shouldDismiss {
                    vc.view.transform = CGAffineTransform(translationX: 0, y: session.targetMiniRect.origin.y)
                    vc.view.layer.cornerRadius = 18
                    vc.view.alpha = 0
                    session.dimView?.alpha = 0
                    self.presentingRootView?.transform = .identity
                    self.tabBarView?.transform = .identity
                    self.miniPlayerView?.transform = .identity
                    self.miniPlayerView?.alpha = 1
                    if let wrap = session.morphWrapper, let img = session.morphImage {
                        wrap.frame = session.miniArtRect
                        img.layer.cornerRadius = 7
                    }
                } else {
                    vc.view.transform = .identity
                    vc.view.layer.cornerRadius = 0
                    vc.view.alpha = 1
                    session.dimView?.alpha = 1
                    self.presentingRootView?.transform = CGAffineTransform(scaleX: 0.95, y: 0.95)
                    self.tabBarView?.transform = CGAffineTransform(translationX: 0, y: 120)
                    self.miniPlayerView?.transform = CGAffineTransform(translationX: 0, y: 120)
                    self.miniPlayerView?.alpha = 0
                    if let wrap = session.morphWrapper, let img = session.morphImage {
                        wrap.frame = session.startArtRect
                        img.layer.cornerRadius = session.startArtRect.width > 100 ? 12 : 8
                    }
                }
            },
            completion: { _ in
                session.morphWrapper?.removeFromSuperview()
                session.playerArtView?.alpha = 1
                session.playerShadowContainer?.layer.shadowOpacity = session.startShadowOpacity
                session.miniArtView?.alpha = 1
                self.activeSession = nil

                if shouldDismiss {
                    vc.view.isHidden = true
                    vc.view.alpha = 0
                    session.dimView?.removeFromSuperview()
                    vc.dismiss(animated: false)
                }
            }
        )
    }

    // MARK: - UIViewControllerTransitioningDelegate (Tap-to-Open & Tap-to-Close)

    func animationController(
        forPresented presented: UIViewController,
        presenting: UIViewController,
        source: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        NowPlayingSpringAnimator(
            presenting: true,
            miniRect: miniPlayerFrame,
            tabBarView: tabBarView,
            miniPlayerView: miniPlayerView
        )
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        NowPlayingSpringAnimator(
            presenting: false,
            miniRect: miniPlayerFrame,
            tabBarView: tabBarView,
            miniPlayerView: miniPlayerView
        )
    }
}

private final class NowPlayingSpringAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    private let presenting: Bool
    private let miniRect: CGRect
    private weak var tabBarView: UIView?
    private weak var miniPlayerView: MiniPlayerBar?

    init(presenting: Bool, miniRect: CGRect, tabBarView: UIView?, miniPlayerView: MiniPlayerBar?) {
        self.presenting = presenting
        self.miniRect = miniRect
        self.tabBarView = tabBarView
        self.miniPlayerView = miniPlayerView
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        if LibraryStore.shared.reduceAnimations { return 0.01 }
        return presenting ? 0.58 : 0.52
    }

    private func animateShadowOpacity(_ layer: CALayer, from: Float, to: Float, duration: TimeInterval) {
        let anim = CABasicAnimation(keyPath: "shadowOpacity")
        anim.fromValue = from
        anim.toValue = to
        anim.duration = duration
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(anim, forKey: "bclShadowFade")
        layer.shadowOpacity = to
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        guard let fromVC = transitionContext.viewController(forKey: .from),
              let toVC = transitionContext.viewController(forKey: .to) else {
            transitionContext.completeTransition(false)
            return
        }

        let duration = transitionDuration(using: transitionContext)
        let fullBounds = container.bounds
        let targetMiniRect: CGRect = {
            if let mini = miniPlayerView, let sup = mini.superview, mini.bounds.height > 0 {
                let restingCenter = sup.convert(mini.center, to: container)
                return CGRect(
                    x: restingCenter.x - mini.bounds.width * 0.5,
                    y: restingCenter.y - mini.bounds.height * 0.5,
                    width: mini.bounds.width,
                    height: mini.bounds.height
                )
            }
            return miniRect.height > 0
                ? miniRect
                : CGRect(x: 0, y: fullBounds.height - 110, width: fullBounds.width, height: 60)
        }()

        let miniArtView = miniPlayerView?.miniArtworkImageView
        let miniArtRect: CGRect = {
            if let art = miniArtView {
                return CGRect(
                    x: targetMiniRect.origin.x + art.frame.origin.x,
                    y: targetMiniRect.origin.y + art.frame.origin.y,
                    width: art.frame.width > 0 ? art.frame.width : 42,
                    height: art.frame.height > 0 ? art.frame.height : 42
                )
            }
            return CGRect(x: 10, y: targetMiniRect.origin.y + 9, width: 42, height: 42)
        }()

        if presenting {
            let dim = UIView(frame: fullBounds)
            dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            dim.backgroundColor = UIColor(white: 0, alpha: 0.36)
            dim.alpha = 0
            dim.tag = 9942
            container.addSubview(dim)

            toVC.view.frame = fullBounds
            toVC.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            toVC.view.layoutIfNeeded()

            let morphTarget = toVC as? NowPlayingArtworkMorphTarget
            let playerArtView = morphTarget?.morphArtworkView
            let playerShadowContainer = morphTarget?.morphArtworkShadowContainer
            let playerArtTargetRect = playerArtView?.convert(playerArtView?.bounds ?? .zero, to: container) ?? .zero

            let placeholder = IconFactory.artworkPlaceholder
            let isRealImage: (UIImage?) -> Bool = { img in
                guard let img = img else { return false }
                if let ph = placeholder, img.isEqual(ph) { return false }
                return true
            }
            // When opening from MiniPlayer, MiniPlayer already holds the loaded album art while
            // NowPlayingViewController was just created and may still show the placeholder.
            let chosenOpenArt: UIImage? = isRealImage(miniArtView?.image)
                ? miniArtView?.image
                : (isRealImage(playerArtView?.image) ? playerArtView?.image : placeholder)
            if !isRealImage(playerArtView?.image), let chosen = chosenOpenArt {
                playerArtView?.image = chosen
            }

            var morphWrapper: UIView?
            var morphImage: UIImageView?
            if !LibraryStore.shared.reduceAnimations && playerArtTargetRect.width > 40 {
                let wrap = UIView(frame: miniArtRect)
                wrap.layer.shadowColor = UIColor.black.cgColor
                wrap.layer.shadowOpacity = 0
                wrap.layer.shadowRadius = 20
                wrap.layer.shadowOffset = CGSize(width: 0, height: 12)

                let img = UIImageView(frame: wrap.bounds)
                img.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                img.contentMode = .scaleAspectFill
                img.clipsToBounds = true
                img.layer.cornerRadius = 7
                img.image = chosenOpenArt
                wrap.addSubview(img)

                morphWrapper = wrap
                morphImage = img

                playerArtView?.alpha = 0
                playerShadowContainer?.layer.shadowOpacity = 0
                miniArtView?.alpha = 0
            }

            toVC.view.frame = fullBounds
            toVC.view.transform = CGAffineTransform(translationX: 0, y: targetMiniRect.origin.y)
            toVC.view.layer.cornerRadius = 18
            toVC.view.clipsToBounds = true
            toVC.view.alpha = 0.0
            container.addSubview(toVC.view)

            if let wrap = morphWrapper {
                container.addSubview(wrap)
                animateShadowOpacity(wrap.layer, from: 0, to: 0.55, duration: duration * 0.85)
            }

            UIView.animate(
                withDuration: duration,
                delay: 0,
                usingSpringWithDamping: 0.88,
                initialSpringVelocity: 0.45,
                options: [.curveEaseOut],
                animations: {
                    dim.alpha = 1
                    fromVC.view.transform = CGAffineTransform(scaleX: 0.95, y: 0.95)
                    self.tabBarView?.transform = CGAffineTransform(translationX: 0, y: 120)
                    self.miniPlayerView?.transform = CGAffineTransform(translationX: 0, y: 120)
                    self.miniPlayerView?.alpha = 0

                    toVC.view.transform = .identity
                    toVC.view.layer.cornerRadius = 0
                    toVC.view.alpha = 1

                    if let wrap = morphWrapper, let img = morphImage {
                        wrap.frame = playerArtTargetRect
                        img.layer.cornerRadius = 12
                    }
                },
                completion: { _ in
                    morphWrapper?.removeFromSuperview()
                    playerArtView?.alpha = 1
                    playerShadowContainer?.layer.shadowOpacity = 0.55
                    miniArtView?.alpha = 1
                    transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
                }
            )
        } else {
            let dim = container.viewWithTag(9942)
            let morphTarget = fromVC as? NowPlayingArtworkMorphTarget
            let playerArtView = morphTarget?.morphArtworkView
            let playerShadowContainer = morphTarget?.morphArtworkShadowContainer
            let liveArtRect = playerArtView?.convert(playerArtView?.bounds ?? .zero, to: container) ?? .zero

            var morphWrapper: UIView?
            var morphImage: UIImageView?
            if !LibraryStore.shared.reduceAnimations && liveArtRect.width > 24 {
                let wrap = UIView(frame: liveArtRect)
                wrap.layer.shadowColor = UIColor.black.cgColor
                wrap.layer.shadowOpacity = playerShadowContainer?.layer.shadowOpacity ?? 0.45
                wrap.layer.shadowRadius = 20
                wrap.layer.shadowOffset = CGSize(width: 0, height: 12)

                let img = UIImageView(frame: wrap.bounds)
                img.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                img.contentMode = .scaleAspectFill
                img.clipsToBounds = true
                img.layer.cornerRadius = liveArtRect.width > 100 ? 12 : 8
                img.image = playerArtView?.image ?? miniArtView?.image ?? IconFactory.artworkPlaceholder
                wrap.addSubview(img)

                morphWrapper = wrap
                morphImage = img

                playerArtView?.alpha = 0
                playerShadowContainer?.layer.shadowOpacity = 0
                miniArtView?.alpha = 0
                container.addSubview(wrap)
                animateShadowOpacity(wrap.layer, from: wrap.layer.shadowOpacity, to: 0, duration: duration * 0.75)
            }

            fromVC.view.clipsToBounds = true

            UIView.animate(
                withDuration: duration,
                delay: 0,
                usingSpringWithDamping: 0.90,
                initialSpringVelocity: 0.4,
                options: [.curveEaseInOut],
                animations: {
                    dim?.alpha = 0
                    toVC.view.transform = .identity
                    self.tabBarView?.transform = .identity
                    self.miniPlayerView?.transform = .identity
                    self.miniPlayerView?.alpha = 1

                    fromVC.view.transform = CGAffineTransform(translationX: 0, y: targetMiniRect.origin.y)
                    fromVC.view.layer.cornerRadius = 18
                    fromVC.view.alpha = 0.0

                    if let wrap = morphWrapper, let img = morphImage {
                        wrap.frame = miniArtRect
                        img.layer.cornerRadius = 7
                    }
                },
                completion: { _ in
                    morphWrapper?.removeFromSuperview()
                    playerArtView?.alpha = 1
                    playerShadowContainer?.layer.shadowOpacity = 0.55
                    miniArtView?.alpha = 1
                    dim?.removeFromSuperview()
                    fromVC.view.isHidden = true
                    fromVC.view.alpha = 0
                    transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
                }
            )
        }
    }
}
