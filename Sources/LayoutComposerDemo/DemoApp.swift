#if canImport(AppKit)
import AppKit
import Foundation
import LayoutComposer

@main
@MainActor
enum LayoutComposerDemoApp {
    static func main() async {
        if CommandLine.arguments.contains("--smoke") {
            await runSmokeCheck()
            return
        }
        runGUI()
    }

    private static func runGUI() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "LayoutComposer Demo — Swift 6 极简布局引擎"
        window.center()

        let tabView = NSTabView()
        let tabs: [(String, NSViewController)] = [
            ("1. 卡片与 Builder", CardPlaygroundViewController()),
            ("2. Flow & Waterfall", AdvancedLayoutsViewController()),
            ("3. 万级 LazyList", LazyListDemoViewController()),
            ("4. 响应式 + 异步", ReactiveAsyncViewController()),
        ]
        for (label, vc) in tabs {
            let item = NSTabViewItem(viewController: vc)
            item.label = label
            tabView.addTabViewItem(item)
        }

        window.contentView = tabView
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        app.run()
    }

    private static func runSmokeCheck() async {
        let card = CardPlaygroundViewController.makeFeedCard(showVIP: true, longText: true)
        let cardResult = card.layout(in: .fixed(width: 420))
        print("[1] FeedCard: \(cardResult.frame.width)x\(cardResult.frame.height)")

        let flowResult = AdvancedLayoutsViewController.makeFlow(width: 560)
        let waterfallResult = AdvancedLayoutsViewController.makeWaterfall(width: 560, columns: 3)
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
    }
}
#else
@main
enum LayoutComposerDemoApp {
    static func main() {
        print("LayoutComposerDemo requires AppKit (macOS).")
    }
}
#endif
