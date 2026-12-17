import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let tabBar = UITabBarController()
        tabBar.viewControllers = [
            wrapInNav(NativeUIViewDemoViewController(), title: "原生 UIView", systemImage: "rectangle.3.group"),
            wrapInNav(AsyncFeedDemoViewController(), title: "异步 Feed", systemImage: "list.bullet.rectangle"),
            wrapInNav(AdvancedDemoViewController(), title: "Flow/瀑布流", systemImage: "square.grid.2x2"),
            wrapInNav(ReactiveDemoViewController(), title: "响应式", systemImage: "bolt.horizontal"),
        ]

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = tabBar
        window.makeKeyAndVisible()
        self.window = window
    }

    private func wrapInNav(_ vc: UIViewController, title: String, systemImage: String) -> UINavigationController {
        vc.title = title
        let nav = UINavigationController(rootViewController: vc)
        nav.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: systemImage), tag: 0)
        return nav
    }
}
