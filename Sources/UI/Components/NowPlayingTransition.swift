import UIKit

final class NowPlayingTransitionDelegate: NSObject, UIViewControllerTransitioningDelegate {
    weak var tabBarView: UIView?
    weak var miniPlayerView: UIView?
    var miniPlayerFrame: CGRect = .zero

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
    private weak var miniPlayerView: UIView?

    init(presenting: Bool, miniRect: CGRect, tabBarView: UIView?, miniPlayerView: UIView?) {
        self.presenting = presenting
        self.miniRect = miniRect
        self.tabBarView = tabBarView
        self.miniPlayerView = miniPlayerView
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        if LibraryStore.shared.reduceAnimations { return 0.01 }
        return presenting ? 0.48 : 0.40
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        guard let fromVC = transitionContext.viewController(forKey: .from),
              let toVC = transitionContext.viewController(forKey: .to) else {
            transitionContext.completeTransition(false)
            return
        }

        let fullBounds = container.bounds
        let miniY = miniRect.height > 0 ? miniRect.origin.y : (fullBounds.height - 110)

        if presenting {
            let dim = UIView(frame: fullBounds)
            dim.backgroundColor = UIColor(white: 0, alpha: 0.35)
            dim.alpha = 0
            dim.tag = 9942
            container.addSubview(dim)

            toVC.view.frame = CGRect(x: 0, y: miniY, width: fullBounds.width, height: fullBounds.height)
            toVC.view.layer.cornerRadius = 14
            toVC.view.clipsToBounds = true
            container.addSubview(toVC.view)

            UIView.animate(
                withDuration: transitionDuration(using: transitionContext),
                delay: 0,
                usingSpringWithDamping: 0.86,
                initialSpringVelocity: 0.6,
                options: [.curveEaseOut],
                animations: {
                    dim.alpha = 1
                    fromVC.view.transform = CGAffineTransform(scaleX: 0.95, y: 0.95)
                    self.tabBarView?.transform = CGAffineTransform(translationX: 0, y: 120)
                    self.miniPlayerView?.transform = CGAffineTransform(translationX: 0, y: 120)
                    self.miniPlayerView?.alpha = 0
                    toVC.view.frame = fullBounds
                    toVC.view.layer.cornerRadius = 0
                },
                completion: { _ in
                    transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
                }
            )
        } else {
            let dim = container.viewWithTag(9942)
            UIView.animate(
                withDuration: transitionDuration(using: transitionContext),
                delay: 0,
                usingSpringWithDamping: 0.88,
                initialSpringVelocity: 0.5,
                options: [.curveEaseInOut],
                animations: {
                    dim?.alpha = 0
                    toVC.view.transform = .identity
                    self.tabBarView?.transform = .identity
                    self.miniPlayerView?.transform = .identity
                    self.miniPlayerView?.alpha = 1
                    fromVC.view.frame = CGRect(x: 0, y: miniY, width: fullBounds.width, height: fullBounds.height)
                    fromVC.view.alpha = 0
                },
                completion: { _ in
                    dim?.removeFromSuperview()
                    fromVC.view.alpha = 1
                    transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
                }
            )
        }
    }
}
