import UIKit

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        Theme.applyGlobalAppearance()

        let win = UIWindow(frame: UIScreen.main.bounds)
        win.backgroundColor = Theme.background
        if UIDevice.current.userInterfaceIdiom == .pad {
            win.rootViewController = IPadRootViewController()
        } else {
            win.rootViewController = MainTabBarController()
        }
        win.makeKeyAndVisible()
        self.window = win
        return true
    }
}
