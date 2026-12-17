#if canImport(AppKit)
import AppKit
import Foundation
import ViewCompose

@MainActor
private final class DemoAppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private let tabView = NSTabView()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1020, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 760, height: 520)
        window.title = "ViewCompose Demo — Swift 6 声明式布局与视图组合引擎"
        window.center()

        let tabs: [(String, NSViewController)] = [
            ("1. View 与 Mount", CardPlaygroundViewController()),
            ("2. Flow & Waterfall", AdvancedLayoutsViewController()),
            ("3. 万级 LazyList", LazyListDemoViewController()),
            ("4. 响应式 + 异步", ReactiveAsyncViewController()),
            ("5. 原生 NSView 融合", NativeViewsDemoViewController()),
        ]
        for (label, vc) in tabs {
            let item = NSTabViewItem(viewController: vc)
            item.label = label
            tabView.addTabViewItem(item)
        }

        window.contentView = tabView
        window.makeKeyAndOrderFront(nil)
        self.window = window
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    @objc private func selectTabFromMenu(_ sender: NSMenuItem) {
        let idx = sender.tag
        if idx >= 0, idx < tabView.numberOfTabViewItems {
            tabView.selectTabViewItem(at: idx)
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 ViewCompose Demo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口与场景")
        let titles = [
            "1. View 与 Mount",
            "2. Flow & Waterfall",
            "3. 万级 LazyList",
            "4. 响应式 + 异步",
            "5. 原生 NSView 融合",
        ]
        for (i, title) in titles.enumerated() {
            let item = NSMenuItem(title: title, action: #selector(selectTabFromMenu(_:)), keyEquivalent: "\(i + 1)")
            item.target = self
            item.tag = i
            windowMenu.addItem(item)
        }
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApplication.shared.mainMenu = mainMenu
    }
}

@main
@MainActor
enum ViewComposeDemoMacOSApp {
    private static var delegate: DemoAppDelegate?

    static func main() async {
        if CommandLine.arguments.contains("--smoke") {
            await runSmokeCheck()
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let appDelegate = DemoAppDelegate()
        delegate = appDelegate
        app.delegate = appDelegate
        app.run()
    }

    private static func runSmokeCheck() async {
        let card = CardPlaygroundViewController.makeFeedCard(showVIP: true, longText: true, maxLines: 0)
        let cardResult = card.layout(in: .fixed(width: 420))
        let mountView = LayoutMountView(frame: CGRect(origin: .zero, size: cardResult.frame.size))
        mountView.render(cardResult)
        print("[1] FeedCardView: \(cardResult.frame.width)x\(cardResult.frame.height), mounted=\(mountView.subviews.count)")

        let flowResult = AdvancedLayoutsViewController.makeFlow(width: 560, spacing: 10, alignment: .center)
        let waterfallResult = AdvancedLayoutsViewController.makeWaterfall(width: 560, columns: 3, spacing: 12)
        print("[2] FlowLayout: \(flowResult.frame.width)x\(flowResult.frame.height), WaterfallLayout(3): \(waterfallResult.frame.width)x\(waterfallResult.frame.height)")

        let heights = (0..<10_000).map { CGFloat(54 + ($0 % 5) * 16) }
        let index = HeightIndex(heights: heights, spacing: 8)
        let list = LazyList(heightIndex: index, viewport: 20_000...20_600, overscan: 100) { idx in
            FixedSize(width: 400, height: heights[idx])
        }
        let listResult = await Task.detached { list.layout(in: .atMost(width: 400)) }.value
        print("[3] LazyList(10,000 items): measured=\(listResult.children.count), totalHeight=\(listResult.frame.height)")

        let scheduler = AsyncLayoutScheduler()
        let asyncResult = await scheduler.layout(card, in: .fixed(width: 360))
        print("[4] AsyncLayoutScheduler: \(asyncResult?.frame.width ?? 0)x\(asyncResult?.frame.height ?? 0)")

        let nativeVC = NativeViewsDemoViewController()
        nativeVC.loadView()
        nativeVC.view.frame = NSRect(x: 0, y: 0, width: 800, height: 500)
        nativeVC.viewDidLayout()
        print("[5] NativeViewsDemo: cardFrame=\(Int(nativeVC.cardContainerFrame.width))x\(Int(nativeVC.cardContainerFrame.height))")
    }
}
#else
@main
enum ViewComposeDemoMacOSApp {
    static func main() {
        print("ViewComposeDemoMacOS requires AppKit (macOS).")
    }
}
#endif
