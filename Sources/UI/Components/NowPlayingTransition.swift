import UIKit

protocol NowPlayingArtworkMorphTarget: AnyObject {
    var morphArtworkView: UIImageView { get }
    var morphArtworkShadowContainer: UIView? { get }
}

final class NowPlayingTransitionDelegate: NSObject, UIViewControllerTransitioningDelegate {
    weak var tabBarView: UIView?
    weak var miniPlayerView: MiniPlayerBar?
    var miniPlayerFrame: CGRect = .zero
    var interactionController: UIPercentDrivenInteractiveTransition?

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

    func interactionControllerForDismissal(
        using animator: UIViewControllerAnimatedTransitioning
    ) -> UIViewControllerInteractiveTransitioning? {
        return interactionController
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
        let targetMiniRect = miniRect.height > 0
            ? miniRect
            : CGRect(x: 0, y: fullBounds.height - 110, width: fullBounds.width, height: 60)

        let miniArtView = miniPlayerView?.miniArtworkImageView
        let miniArtRect: CGRect = {
            if let mini = miniPlayerView, let art = miniArtView {
                // Compute resting frame of the mini artwork inside targetMiniRect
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
            dim.backgroundColor = UIColor(white: 0, alpha: 0.36)
            dim.alpha = 0
            dim.tag = 9942
            container.addSubview(dim)

            // Layout destination full-screen once to read its exact target artwork frame
            toVC.view.frame = fullBounds
            toVC.view.layoutIfNeeded()

            let morphTarget = toVC as? NowPlayingArtworkMorphTarget
            let playerArtView = morphTarget?.morphArtworkView
            let playerShadowContainer = morphTarget?.morphArtworkShadowContainer
            let playerArtTargetRect = playerArtView?.convert(playerArtView?.bounds ?? .zero, to: container) ?? .zero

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
                img.image = playerArtView?.image ?? miniArtView?.image ?? IconFactory.artworkPlaceholder
                wrap.addSubview(img)

                morphWrapper = wrap
                morphImage = img

                playerArtView?.alpha = 0
                playerShadowContainer?.layer.shadowOpacity = 0
                miniArtView?.alpha = 0
            }

            // Start player transformed cleanly from the MiniPlayer bar
            toVC.view.frame = targetMiniRect
            toVC.view.layer.cornerRadius = 10
            toVC.view.clipsToBounds = true
            toVC.view.alpha = 0.2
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

                    toVC.view.frame = fullBounds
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

            // Normalize any swipe-down transform onto frame so the shrink-to-MiniPlayer animation is completely seamless
            let currentFrame = fromVC.view.frame
            fromVC.view.transform = .identity
            fromVC.view.frame = currentFrame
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

                    fromVC.view.frame = targetMiniRect
                    fromVC.view.layer.cornerRadius = 10
                    fromVC.view.alpha = 0.0

                    if let wrap = morphWrapper, let img = morphImage {
                        wrap.frame = miniArtRect
                        img.layer.cornerRadius = 7
                    }
                },
                completion: { _ in
                    let cancelled = transitionContext.transitionWasCancelled
                    morphWrapper?.removeFromSuperview()
                    playerArtView?.alpha = 1
                    playerShadowContainer?.layer.shadowOpacity = 0.55
                    miniArtView?.alpha = 1
                    if cancelled {
                        fromVC.view.frame = fullBounds
                        fromVC.view.layer.cornerRadius = 0
                        fromVC.view.alpha = 1
                        dim?.alpha = 1
                        toVC.view.transform = CGAffineTransform(scaleX: 0.95, y: 0.95)
                        self.tabBarView?.transform = CGAffineTransform(translationX: 0, y: 120)
                        self.miniPlayerView?.transform = CGAffineTransform(translationX: 0, y: 120)
                        self.miniPlayerView?.alpha = 0
                    } else {
                        dim?.removeFromSuperview()
                        fromVC.view.alpha = 1
                    }
                    transitionContext.completeTransition(!cancelled)
                }
            )
        }
    }
}
