import CoreGraphics
import Foundation
import ViewCompose

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - 轻量计时工具

@inline(__always)
private func measureMilliseconds(iterations: Int, _ body: () -> Void) -> (totalMs: Double, perIterUs: Double) {
    let clock = ContinuousClock()
    let duration = clock.measure {
        for _ in 0..<iterations {
            body()
        }
    }
    let totalMs = Double(duration.components.seconds) * 1_000.0
        + Double(duration.components.attoseconds) / 1e15
    let perIterUs = (totalMs * 1_000.0) / Double(max(1, iterations))
    return (totalMs, perIterUs)
}

private func formatRow(_ name: String, _ metric: String, _ detail: String) {
    let padName = name.padding(toLength: 38, withPad: " ", startingAt: 0)
    let padMetric = metric.padding(toLength: 20, withPad: " ", startingAt: 0)
    print("\(padName) | \(padMetric) | \(detail)")
}

// MARK: - 典型 Feed 卡片组件（与真实业务复杂度一致）

private struct BenchFeedItem: Hashable, Sendable {
    let id: Int
    let author: String
    let badge: String
    let body: String
    let tag1: String
    let tag2: String
    let likes: Int
}

private struct BenchFeedCardView: View, Hashable, Sendable {
    let item: BenchFeedItem

    var body: some View {
        VStack(spacing: 8, alignment: .fill) {
            HStack(spacing: 10, alignment: .center) {
                ColorView(0x2563EB, cornerRadius: 18)
                    .size(width: 36, height: 36)
                VStack(spacing: 2, alignment: .leading) {
                    HStack(spacing: 6, alignment: .center) {
                        Text(item.author, fontSize: 15, weight: .semibold, maxLines: 1)
                        Text(item.badge, fontSize: 10.5, weight: .bold, maxLines: 1, color: 0xFFFFFF)
                            .padding(horizontal: 6, vertical: 2)
                            .background(0x7C3AED, cornerRadius: 4)
                            .layoutPriority(1)
                    }
                    Text("刚刚 · Swift 6 并发安全布局", fontSize: 12, color: .secondaryLabel)
                }
                .weight(1)
                Text("♥ \(item.likes)", fontSize: 12, weight: .medium, color: 0xEF4444)
                    .padding(horizontal: 8, vertical: 4)
                    .background(ComposeColor.hex(0xEF4444, alpha: 0.12), cornerRadius: 12)
            }

            RichText(defaultFontSize: 14, lineSpacing: 4, maxLines: 3, onLinkTap: { _ in }) {
                TextSpan.badge("精选", backgroundColor: 0x2563EB)
                TextSpan(" \(item.body) ")
                TextSpan.link(item.tag1, target: item.tag1, weight: .medium, color: 0x2563EB)
                TextSpan(" ")
                TextSpan.link(item.tag2, target: item.tag2, weight: .medium, color: 0x059669)
            }

            Divider()

            HStack(spacing: 12, alignment: .firstBaseline) {
                Text("¥99", fontSize: 20, weight: .bold, design: .rounded, color: 0xEF4444)
                Text("¥299", fontSize: 12, strikethrough: true, color: .tertiaryLabel)
                Spacer()
                Text("查看详情 ›", fontSize: 12.5, weight: .semibold, color: 0x2563EB)
            }
        }
        .padding(14)
        .background(.systemBackground, cornerRadius: 14, border: .separator)
    }
}

private func makeSampleItems(count: Int) -> [BenchFeedItem] {
    (0..<count).map { i in
        BenchFeedItem(
            id: i,
            author: "ViewCompose 开发者 #\(i)",
            badge: i % 3 == 0 ? "Pro" : "精选",
            body: "卡片 #\(i)：单遍值类型布局求解 + 后台无锁 CoreText 富文本排版 + 纯 CALayer 扁平挂载，适合高刷 Feed 与复杂详情页。",
            tag1: "#Swift6#",
            tag2: "#CoreText#",
            likes: 120 + (i % 80)
        )
    }
}

// MARK: - 对比基线：AppKit NSStackView + Auto Layout（仅 macOS 命令行基准可用）

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
@MainActor
private func buildAutoLayoutCard(for item: BenchFeedItem, width: CGFloat) -> NSView {
    let container = NSView(frame: CGRect(x: 0, y: 0, width: width, height: 180))
    container.translatesAutoresizingMaskIntoConstraints = false

    let avatar = NSView()
    avatar.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
        avatar.widthAnchor.constraint(equalToConstant: 36),
        avatar.heightAnchor.constraint(equalToConstant: 36),
    ])

    let authorLabel = NSTextField(labelWithString: item.author)
    authorLabel.font = .systemFont(ofSize: 15, weight: .semibold)
    let badgeLabel = NSTextField(labelWithString: item.badge)
    badgeLabel.font = .systemFont(ofSize: 10.5, weight: .bold)

    let titleRow = NSStackView(views: [authorLabel, badgeLabel])
    titleRow.orientation = .horizontal
    titleRow.spacing = 6

    let subLabel = NSTextField(labelWithString: "刚刚 · Swift 6 并发安全布局")
    subLabel.font = .systemFont(ofSize: 12)
    let titleCol = NSStackView(views: [titleRow, subLabel])
    titleCol.orientation = .vertical
    titleCol.alignment = .leading
    titleCol.spacing = 2

    let likeLabel = NSTextField(labelWithString: "♥ \(item.likes)")
    likeLabel.font = .systemFont(ofSize: 12, weight: .medium)

    let headerRow = NSStackView(views: [avatar, titleCol, likeLabel])
    headerRow.orientation = .horizontal
    headerRow.spacing = 10

    let bodyLabel = NSTextField(wrappingLabelWithString: "精选 \(item.body) \(item.tag1) \(item.tag2)")
    bodyLabel.font = .systemFont(ofSize: 14)
    bodyLabel.maximumNumberOfLines = 3
    bodyLabel.preferredMaxLayoutWidth = width - 28

    let divider = NSBox()
    divider.boxType = .separator

    let price = NSTextField(labelWithString: "¥99")
    price.font = .systemFont(ofSize: 20, weight: .bold)
    let orig = NSTextField(labelWithString: "¥299")
    orig.font = .systemFont(ofSize: 12)
    let action = NSTextField(labelWithString: "查看详情 ›")
    action.font = .systemFont(ofSize: 12.5, weight: .semibold)
    let footerRow = NSStackView(views: [price, orig, action])
    footerRow.orientation = .horizontal
    footerRow.spacing = 12

    let rootStack = NSStackView(views: [headerRow, bodyLabel, divider, footerRow])
    rootStack.orientation = .vertical
    rootStack.alignment = .width
    rootStack.spacing = 8
    rootStack.translatesAutoresizingMaskIntoConstraints = false

    container.addSubview(rootStack)
    NSLayoutConstraint.activate([
        container.widthAnchor.constraint(equalToConstant: width),
        rootStack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
        rootStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
        rootStack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
        rootStack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14),
    ])
    container.layoutSubtreeIfNeeded()
    return container
}

@MainActor
private func countNSViews(_ root: NSView) -> Int {
    1 + root.subviews.reduce(0) { $0 + countNSViews($1) }
}
#endif

// MARK: - 主入口

@main
struct ViewComposeBenchmarkRunner {
    @MainActor
    static func main() {
        let items = makeSampleItems(count: 200)
        let cardWidth: CGFloat = 375
        let constraints = SizeConstraints.fixed(width: cardWidth)

        print("========================================================================================")
        print("ViewCompose Benchmark Suite (Release mode recommended: swift run -c release ...)")
        print("========================================================================================")
        formatRow("Scenario", "Avg / Total", "Notes")
        print(String(repeating: "-", count: 88))

        // 1. 纯几何容器单遍求解（20 层混合 HStack/VStack/Weight/Padding）
        let deepTree = VStack(spacing: 6, alignment: .fill) {
            for i in 0..<20 {
                HStack(spacing: 8, alignment: .center) {
                    FixedSize(width: 32, height: 32)
                    VStack(spacing: 4, alignment: .leading) {
                        FixedSize(width: 120, height: 14)
                        FixedSize(width: 180, height: 12)
                    }
                    .weight(1)
                    FixedSize(width: 48, height: 22).layoutPriority(1)
                }
                .padding(horizontal: 12, vertical: 6)
                .frame(minHeight: CGFloat(40 + (i % 3) * 4))
            }
        }
        let geom = measureMilliseconds(iterations: 2_000) {
            _ = deepTree.layout(in: constraints)
        }
        formatRow(
            "1. Pure Geometry (20-row card tree)",
            String(format: "%.1f µs (%.1f ms)", geom.perIterUs, geom.totalMs),
            "2,000 iters, 100+ nodes/iter"
        )

        // 2. 复杂富文本卡片冷排 vs 缓存命中（Text + RichText + Badge + Links）
        TextLayoutCache.shared.removeAll()
        RichTextLayoutCache.shared.removeAll()
        let coldCard = measureMilliseconds(iterations: items.count) {
            // 每轮清缓存测纯冷排
        }
        _ = coldCard
        var coldIdx = 0
        let vcCold = measureMilliseconds(iterations: items.count) {
            let card = BenchFeedCardView(item: items[coldIdx])
            coldIdx += 1
            _ = card.layout(in: constraints)
        }
        formatRow(
            "2a. ViewCompose Card (Cold CoreText)",
            String(format: "%.1f µs (%.1f ms)", vcCold.perIterUs, vcCold.totalMs),
            "\(items.count) unique cards, RichText+Badge"
        )

        var warmIdx = 0
        let vcWarm = measureMilliseconds(iterations: items.count) {
            let card = BenchFeedCardView(item: items[warmIdx])
            warmIdx += 1
            _ = card.layout(in: constraints)
        }
        formatRow(
            "2b. ViewCompose Card (Warm TextCache)",
            String(format: "%.1f µs (%.1f ms)", vcWarm.perIterUs, vcWarm.totalMs),
            "CoreText LRU hit"
        )

        // 3. 子树记忆化（.memoized()）局部状态变更页：20 张卡片仅 1 张变化
        let pageItems = Array(items.prefix(20))
        let memoCache = SubtreeMemoCache(capacity: 256)

        func renderPage(activeID: Int, memoized: Bool) -> LayoutResult {
            let page = VStack(spacing: 12, alignment: .fill) {
                for item in pageItems {
                    let effective = item.id == activeID
                        ? BenchFeedItem(
                            id: item.id,
                            author: item.author,
                            badge: item.badge,
                            body: item.body,
                            tag1: item.tag1,
                            tag2: item.tag2,
                            likes: item.likes + 1
                        )
                        : item
                    if memoized {
                        BenchFeedCardView(item: effective)
                            .viewID(item.id)
                            .memoized(by: effective, cache: memoCache)
                    } else {
                        BenchFeedCardView(item: effective)
                            .viewID(item.id)
                    }
                }
            }
            return page.layout(in: constraints)
        }

        // 先预热一帧
        _ = renderPage(activeID: -1, memoized: false)
        _ = renderPage(activeID: -1, memoized: true)

        var tickA = 0
        let unmemoizedPage = measureMilliseconds(iterations: 200) {
            _ = renderPage(activeID: tickA % 20, memoized: false)
            tickA += 1
        }
        formatRow(
            "3a. 20-Card Page (1 changed, Plain)",
            String(format: "%.1f µs (%.1f ms)", unmemoizedPage.perIterUs, unmemoizedPage.totalMs),
            "200 frames, full subtree layout"
        )

        memoCache.removeAll()
        _ = renderPage(activeID: -1, memoized: true)
        var tickB = 0
        let memoizedPage = measureMilliseconds(iterations: 200) {
            _ = renderPage(activeID: tickB % 20, memoized: true)
            tickB += 1
        }
        let speedup = unmemoizedPage.perIterUs / max(0.001, memoizedPage.perIterUs)
        formatRow(
            "3b. 20-Card Page (1 changed, Memoized)",
            String(format: "%.1f µs (%.1f ms)", memoizedPage.perIterUs, memoizedPage.totalMs),
            String(format: "%.1fx faster, hits=%d misses=%d", speedup, memoCache.hitCount, memoCache.missCount)
        )

        // 4. 挂载原生视图数量对比：ViewCompose（CALayer 扁平化）vs Auto Layout (NSStackView)
        let sampleResult = BenchFeedCardView(item: items[0]).layout(in: constraints)
        let mountView = LayoutMountView(frame: CGRect(origin: .zero, size: sampleResult.frame.size))
        mountView.render(sampleResult)
        formatRow(
            "4a. ViewCompose Mounted Card",
            "\(mountView.mountedViewCount) native views",
            "total mounted=\(mountView.mountedCount) (incl. pure CALayer), taps=\(mountView.tapRegionCount)"
        )

        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        var alIdx = 0
        var alViewCount = 0
        let alBench = measureMilliseconds(iterations: items.count) {
            let v = buildAutoLayoutCard(for: items[alIdx], width: cardWidth)
            if alIdx == 0 { alViewCount = countNSViews(v) }
            alIdx += 1
        }
        let alVsCold = alBench.perIterUs / max(0.001, vcCold.perIterUs)
        let alVsWarm = alBench.perIterUs / max(0.001, vcWarm.perIterUs)
        formatRow(
            "4b. Auto Layout NSStackView Card",
            String(format: "%.1f µs (%.1f ms)", alBench.perIterUs, alBench.totalMs),
            String(format: "%d native views | VC is %.1fx(cold) / %.1fx(warm) faster", alViewCount, alVsCold, alVsWarm)
        )
        #endif

        // 5. 万级列表 B-Tree HeightIndex + LazyList 视口裁剪
        let tenThousandHeights = (0..<10_000).map { CGFloat(92 + ($0 % 5) * 18) }
        let heightIndex = HeightIndex(heights: tenThousandHeights, spacing: 8)
        let listViewport = measureMilliseconds(iterations: 5_000) {
            let list = LazyList(heightIndex: heightIndex, viewport: 240_000...240_844) { idx in
                FixedSize(width: cardWidth, height: tenThousandHeights[idx])
            }
            _ = list.layout(in: constraints)
        }
        formatRow(
            "5. LazyList 10,000 items viewport",
            String(format: "%.2f µs (%.1f ms)", listViewport.perIterUs, listViewport.totalMs),
            "5,000 scroll ticks, O(log N) B-Tree"
        )

        // 6. Incremental Mount 滚动裁剪（100 张卡片长页）
        let longPageItems = Array(items.prefix(100))
        let longPage = VStack(spacing: 12, alignment: .fill) {
            for item in longPageItems {
                BenchFeedCardView(item: item).viewID(item.id)
            }
        }
        let longResult = longPage.layout(in: constraints)
        let scrollHost = LayoutMountView(frame: CGRect(origin: .zero, size: longResult.frame.size))
        let pool = ViewReusePool(maxPerReuseID: 64)
        scrollHost.render(longResult, visibleRect: CGRect(x: 0, y: 0, width: cardWidth, height: 844), reusePool: pool)
        let visibleMountedViews = scrollHost.mountedViewCount
        var scrollY: CGFloat = 0
        let incMount = measureMilliseconds(iterations: 120) {
            scrollY = (scrollY + 120).truncatingRemainder(dividingBy: max(1, longResult.frame.height - 844))
            scrollHost.render(
                longResult,
                visibleRect: CGRect(x: 0, y: scrollY, width: cardWidth, height: 844),
                reusePool: pool
            )
        }
        formatRow(
            "6. Incremental Mount (100 cards)",
            String(format: "%.1f µs (%.1f ms)", incMount.perIterUs, incMount.totalMs),
            "mounted views in viewport=\(visibleMountedViews), pool=\(pool.totalCount)"
        )

        print("========================================================================================")
    }
}
