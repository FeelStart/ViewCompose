#if canImport(AppKit)
import AppKit
import CoreGraphics
import Foundation
import Observation
import ViewCompose

// MARK: - 通用声明式小组件（复用于各场景）

/// 基于 PlatformView 的圆角徽章/头像（享受 ViewReusePool 复用）
struct DemoAvatarView: View, Sendable {
    let text: String
    let fill: ComposeColor
    let size: CGFloat

    var body: some View {
        PlatformView(
            reuseID: "Demo.Avatar",
            measure: FixedSize(width: size, height: size),
            make: { () -> NSTextField in
                let label = NSTextField(labelWithString: "")
                label.alignment = .center
                label.font = .systemFont(ofSize: 13, weight: .bold)
                label.textColor = .white
                label.wantsLayer = true
                return label
            },
            update: { label, _ in
                label.stringValue = text
                label.layer?.backgroundColor = fill.nsColor.cgColor
                label.layer?.cornerRadius = size / 2
                label.layer?.masksToBounds = true
            }
        )
    }
}

// MARK: - 场景 1：声明式 View 卡片（View + LayoutMountView + ViewReusePool）

struct FeedCardView: View, Sendable {
    let showVIP: Bool
    let longText: Bool
    let maxLines: Int

    var body: some View {
        let text = longText
            ? "ViewCompose 将 Layout 几何求解与 View 渲染挂载正交分层：纯值声明式树在后台无锁完成 CoreText 排版与单遍测量，主线程由 MountEngine 按 ViewID 增量 Diff 并复用视图。"
            : "极简 LayoutCore + 正交 View + MountEngine。"

        VStack(spacing: 12) {
            HStack(spacing: 12, alignment: .center) {
                ZStack(alignment: .bottomTrailing) {
                    DemoAvatarView(text: "VC", fill: 0x3B82F6, size: 44)
                    ColorView(0x22C55E, cornerRadius: 6, border: 0xFFFFFF, borderWidth: 2)
                        .size(width: 12, height: 12)
                }
                VStack(spacing: 4) {
                    HStack(spacing: 6, alignment: .center) {
                        Text("ViewCompose 架构师", fontSize: 15, maxLines: 1, color: 0x0F172A)
                        if showVIP {
                            Text("PRO", fontSize: 11, maxLines: 1, color: 0xFFFFFF)
                                .padding(EdgeInsets(top: 2, leading: 6, bottom: 2, trailing: 6))
                                .background(0xF59E0B, cornerRadius: 4)
                        }
                    }
                    Text("Swift 6 Strict Concurrency · LayoutMountView", fontSize: 12, maxLines: 1, color: 0x64748B)
                }
                .weight(1)
                Text("关注", fontSize: 12, maxLines: 1, color: 0x1D4ED8)
                    .padding(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                    .background(0xDBEAFE, cornerRadius: 12)
            }
            Text(text, fontSize: 14, lineSpacing: 4, maxLines: maxLines, color: 0x334155)
            HStack(spacing: 8, alignment: .center) {
                Text("点赞 128", fontSize: 12, maxLines: 1, color: 0x334155)
                    .padding(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                    .background(0xF1F5F9, cornerRadius: 8)
                Text("评论 32", fontSize: 12, maxLines: 1, color: 0x334155)
                    .padding(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                    .background(0xF1F5F9, cornerRadius: 8)
                Spacer()
                Text("刚刚", fontSize: 11, maxLines: 1, color: 0x64748B)
                    .padding(EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8))
                    .background(0xF8FAFC, cornerRadius: 6, border: 0xE2E8F0)
            }
        }
        .padding(16)
        .background(0xFFFFFF, cornerRadius: 14, border: 0xCBD5E1)
    }
}

@MainActor
final class CardPlaygroundViewController: DemoPageViewController {
    private lazy var widthLabel = NSTextField(labelWithString: "容器宽度: 420 pt")
    private lazy var widthSlider = makeSlider(value: 420, min: 240, max: 720, action: #selector(relayout))
    private lazy var vipToggle = makeCheckbox("VIP 徽章", on: true, action: #selector(relayout))
    private lazy var longTextToggle = makeCheckbox("长文案", on: true, action: #selector(relayout))
    private lazy var maxLinesSegment = makeSegment(["不限行", "最多 2 行", "单行"], selected: 0, action: #selector(relayout))
    private lazy var wireframeToggle = makeCheckbox("线框调试", action: #selector(relayout))

    override func makeToolbarControls() -> [NSView] {
        [widthLabel, widthSlider, vipToggle, longTextToggle, maxLinesSegment, wireframeToggle]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        relayout()
    }

    @objc private func relayout() {
        let width = CGFloat(Int(widthSlider.doubleValue))
        widthLabel.stringValue = "容器宽度: \(Int(width)) pt"
        let maxLines = [0, 2, 1][maxLinesSegment.selectedSegment]

        let card = Self.makeFeedCard(
            showVIP: vipToggle.state == .on,
            longText: longTextToggle.state == .on,
            maxLines: maxLines
        )
        let t0 = CFAbsoluteTimeGetCurrent()
        let result = canvas.render(card, in: .fixed(width: width))
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000

        canvas.guideWidth = width
        canvas.showWireframe = wireframeToggle.state == .on
        statusLabel.stringValue = String(
            format: "卡片: %.1f × %.1f pt  |  挂载 NSView: %d  |  文本缓存: %d  |  耗时: %.3f ms",
            result.frame.width, result.frame.height, canvas.mountedSubviewCount, TextLayoutCache.shared.count, ms
        )
    }

    nonisolated static func makeFeedCard(showVIP: Bool, longText: Bool, maxLines: Int = 0) -> FeedCardView {
        FeedCardView(showVIP: showVIP, longText: longText, maxLines: maxLines)
    }
}

// MARK: - 场景 2：FlowLayout 与 WaterfallLayout（声明式 View + ViewID 复用）

@MainActor
final class AdvancedLayoutsViewController: DemoPageViewController {
    private struct FlowItem: Sendable {
        let id: String
        let title: String
        let height: CGFloat
        let hex: ComposeColor
    }

    private struct WaterfallItem: Sendable {
        let id: String
        let title: String
        let height: CGFloat
        let hex: ComposeColor
    }

    private nonisolated static let defaultFlowItems: [FlowItem] = [
        .init(id: "swift6", title: "Swift 6", height: 28, hex: 0x3B82F6),
        .init(id: "core", title: "LayoutCore 25行", height: 34, hex: 0x8B5CF6),
        .init(id: "view", title: "正交 View", height: 26, hex: 0x06B6D4),
        .init(id: "mount", title: "MountEngine", height: 36, hex: 0x10B981),
        .init(id: "pool", title: "ViewReusePool", height: 30, hex: 0xF59E0B),
        .init(id: "btree", title: "B-Tree 索引", height: 28, hex: 0xEC4899),
        .init(id: "ct", title: "CoreText 异步", height: 32, hex: 0x6366F1),
        .init(id: "obs", title: "Observation", height: 28, hex: 0x14B8A6),
        .init(id: "pixel", title: "边缘像素对齐", height: 30, hex: 0xF97316),
    ]

    private nonisolated static let defaultWaterfallItems: [WaterfallItem] = [
        .init(id: "wf-0", title: "#1 卡片 (110pt)", height: 110, hex: 0x3B82F6),
        .init(id: "wf-1", title: "#2 卡片 (76pt)", height: 76, hex: 0x8B5CF6),
        .init(id: "wf-2", title: "#3 卡片 (138pt)", height: 138, hex: 0x10B981),
        .init(id: "wf-3", title: "#4 卡片 (92pt)", height: 92, hex: 0xF59E0B),
        .init(id: "wf-4", title: "#5 卡片 (124pt)", height: 124, hex: 0xEC4899),
        .init(id: "wf-5", title: "#6 卡片 (84pt)", height: 84, hex: 0x06B6D4),
        .init(id: "wf-6", title: "#7 卡片 (104pt)", height: 104, hex: 0x6366F1),
        .init(id: "wf-7", title: "#8 卡片 (146pt)", height: 146, hex: 0x14B8A6),
    ]

    private var flowItems = defaultFlowItems
    private var waterfallItems = defaultWaterfallItems
    private var addedCounter = 0

    private lazy var modeSegment = makeSegment(["FlowLayout", "Waterfall (2列)", "Waterfall (3列)", "Waterfall (4列)"], action: #selector(relayout))
    private lazy var alignSegment = makeSegment(["顶对齐", "居中", "底对齐"], selected: 1, action: #selector(relayout))
    private lazy var widthLabel = NSTextField(labelWithString: "宽度: 560 pt")
    private lazy var widthSlider = makeSlider(value: 560, min: 260, max: 820, action: #selector(relayout))
    private lazy var spacingLabel = NSTextField(labelWithString: "间距: 10 pt")
    private lazy var spacingSlider = makeSlider(value: 10, min: 4, max: 24, action: #selector(relayout))
    private lazy var addItemButton = makeButton("+ 添加项", action: #selector(addItem))
    private lazy var resetButton = makeButton("重置", action: #selector(resetItems))
    private lazy var wireframeToggle = makeCheckbox("线框", action: #selector(relayout))

    override func makeToolbarControls() -> [NSView] {
        [modeSegment, alignSegment, widthLabel, widthSlider, spacingLabel, spacingSlider, addItemButton, resetButton, wireframeToggle]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        relayout()
    }

    @objc private func addItem() {
        addedCounter += 1
        let palette: [ComposeColor] = [0x3B82F6, 0x8B5CF6, 0x10B981, 0xF59E0B, 0xEC4899, 0x06B6D4]
        let color = palette[addedCounter % palette.count]
        if modeSegment.selectedSegment == 0 {
            let h = CGFloat(26 + (addedCounter % 3) * 5)
            flowItems.append(.init(id: "dyn-\(addedCounter)", title: "动态标签 #\(addedCounter)", height: h, hex: color))
        } else {
            let h = CGFloat(78 + (addedCounter * 23) % 76)
            let num = waterfallItems.count + 1
            waterfallItems.append(.init(id: "wf-dyn-\(addedCounter)", title: "#\(num) 新增 (\(Int(h))pt)", height: h, hex: color))
        }
        relayout()
    }

    @objc private func resetItems() {
        flowItems = Self.defaultFlowItems
        waterfallItems = Self.defaultWaterfallItems
        addedCounter = 0
        relayout()
    }

    @objc private func relayout() {
        let width = CGFloat(Int(widthSlider.doubleValue))
        let spacing = CGFloat(Int(spacingSlider.doubleValue))
        let alignment: VerticalAlignment = [.top, .center, .bottom][alignSegment.selectedSegment]
        widthLabel.stringValue = "宽度: \(Int(width)) pt"
        spacingLabel.stringValue = "间距: \(Int(spacing)) pt"
        alignSegment.isEnabled = modeSegment.selectedSegment == 0

        let mode = modeSegment.selectedSegment
        let t0 = CFAbsoluteTimeGetCurrent()
        let result: LayoutResult
        if mode == 0 {
            let view = Self.makeFlowView(items: flowItems, spacing: spacing, alignment: alignment)
            result = canvas.render(view, in: .fixed(width: width))
        } else {
            let columns = mode + 1
            let view = Self.makeWaterfallView(items: waterfallItems, columns: columns, spacing: spacing)
            result = canvas.render(view, in: .fixed(width: width))
        }
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000

        canvas.guideWidth = width
        canvas.showWireframe = wireframeToggle.state == .on
        statusLabel.stringValue = String(
            format: "%@  |  尺寸: %.1f × %.1f pt  |  挂载视图: %d  |  耗时: %.3f ms",
            mode == 0 ? "FlowLayout (\(flowItems.count) 项)" : "WaterfallLayout (\(mode + 1)列, \(waterfallItems.count) 项)",
            result.frame.width, result.frame.height, canvas.mountedSubviewCount, ms
        )
    }

    private nonisolated static func makeFlowView(
        items: [FlowItem],
        spacing: CGFloat,
        alignment: VerticalAlignment
    ) -> some View & Sendable {
        FlowLayout(horizontalSpacing: spacing, verticalSpacing: spacing, rowAlignment: alignment) {
            for item in items {
                Text(item.title, fontSize: 12, maxLines: 1, color: 0xFFFFFF)
                    .padding(EdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10))
                    .size(height: item.height)
                    .background(item.hex, cornerRadius: item.height / 2)
                    .viewID(item.id)
            }
        }
        .padding(14)
        .background(0xFFFFFF, cornerRadius: 12, border: 0xCBD5E1)
    }

    private nonisolated static func makeWaterfallView(
        items: [WaterfallItem],
        columns: Int,
        spacing: CGFloat
    ) -> some View & Sendable {
        WaterfallLayout(columns: columns, columnSpacing: spacing, rowSpacing: spacing) {
            for item in items {
                VStack(spacing: 4) {
                    Text(item.title, fontSize: 12, maxLines: 1, color: 0xFFFFFF)
                    Spacer()
                }
                .padding(10)
                .size(height: item.height)
                .background(item.hex, cornerRadius: 10)
                .viewID(item.id)
            }
        }
        .padding(14)
        .background(0xFFFFFF, cornerRadius: 12, border: 0xCBD5E1)
    }

    nonisolated static func makeFlow(width: CGFloat, spacing: CGFloat = 10, alignment: VerticalAlignment = .center) -> LayoutResult {
        makeFlowView(items: defaultFlowItems, spacing: spacing, alignment: alignment).layout(in: .fixed(width: width))
    }

    nonisolated static func makeWaterfall(width: CGFloat, columns: Int, spacing: CGFloat = 12) -> LayoutResult {
        makeWaterfallView(items: defaultWaterfallItems, columns: columns, spacing: spacing).layout(in: .fixed(width: width))
    }
}

// MARK: - 场景 3：万级 LazyList（HeightIndex + ScrollAnchor + ViewReusePool 虚拟化挂载）

private struct DemoFeedRow: Sendable {
    let id: Int
    let title: String
    let baseHeight: CGFloat
    var expanded: Bool = false
    let accent: ComposeColor

    var height: CGFloat { expanded ? baseHeight + 56 : baseHeight }
}

private struct LazyFeedRowView: View, Sendable {
    let row: DemoFeedRow

    var body: some View {
        HStack(spacing: 12, alignment: .center) {
            DemoAvatarView(text: "#\(row.id % 100)", fill: row.accent, size: 32)
            VStack(spacing: 4) {
                Text(row.title, fontSize: 13, maxLines: 1, color: 0x0F172A)
                if row.expanded {
                    Text("已原地展开 (+56pt) — HeightIndex B-Tree O(log N) 回填，ViewReusePool 零新建复用。", fontSize: 11.5, maxLines: 2, color: 0x475569)
                }
            }
            .weight(1)
            Text(row.expanded ? "收起" : "\(Int(row.height))pt", fontSize: 11, maxLines: 1, color: row.accent)
                .padding(EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8))
                .background(0xF8FAFC, cornerRadius: 6, border: 0xE2E8F0)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .size(height: row.height)
        .background(row.expanded ? 0xEFF6FF : 0xFFFFFF, cornerRadius: 10, border: row.expanded ? row.accent : 0xE2E8F0)
    }
}

/// 轻量桥接：把带稳定 ViewID 的声明式 View 嵌入 LazyList 虚拟化容器。
private struct ViewRowLayout<V: View & Sendable>: Layout, Sendable {
    let view: V
    let id: ViewID

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        view.layout(in: constraints, rootID: id)
    }
}

@MainActor
final class LazyListDemoViewController: DemoPageViewController {
    private var rows: [DemoFeedRow] = []
    private var heightIndex = HeightIndex(spacing: 8)
    private var nextID = 10_000
    private var lastCompensationNote = "点击任意行可原地展开/收起高度"
    private var visibleRowIndices: [Int] = []
    private let listReusePool = ViewReusePool(maxPerReuseID: 128)

    private let scrollView = NSScrollView()
    private let listMountView = LayoutMountView()
    private lazy var insertTopButton = makeButton("顶部插入 (锚点防抖)", action: #selector(insertAtTop))
    private lazy var growAboveButton = makeButton("上方某行 +80pt", action: #selector(growItemAbove))
    private lazy var jumpMidButton = makeButton("跳到第 5,000 条", action: #selector(jumpToMiddle))
    private lazy var jumpTopButton = makeButton("回到顶部", action: #selector(jumpToTop))
    private lazy var wireframeToggle = makeCheckbox("线框", action: #selector(toggleWireframe))

    override var showInspectorBar: Bool { false }

    override func makeToolbarControls() -> [NSView] {
        [insertTopButton, growAboveButton, jumpMidButton, jumpTopButton, wireframeToggle]
    }

    override func loadView() {
        let palette: [ComposeColor] = [0x3B82F6, 0x8B5CF6, 0x10B981, 0xF59E0B, 0xEC4899]
        rows = (0..<10_000).map { i in
            let h = CGFloat(54 + (i % 5) * 16)
            return DemoFeedRow(id: i, title: "Feed #\(i) — 万级虚拟化 View 卡片", baseHeight: h, accent: palette[i % palette.count])
        }
        heightIndex = HeightIndex(heights: rows.map(\.height), spacing: 8)

        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = nsColor(0xF8FAFC)
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.documentView = listMountView

        let click = NSClickGestureRecognizer(target: self, action: #selector(handleListClick(_:)))
        listMountView.addGestureRecognizer(click)
        bodyView = scrollView

        super.loadView()

        NotificationCenter.default.addObserver(
            self, selector: #selector(viewportDidChange),
            name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        renderVisibleViewport()
    }

    @objc private func viewportDidChange() { renderVisibleViewport() }

    @objc private func toggleWireframe() {
        applyWireframeBorders(to: listMountView, enabled: wireframeToggle.state == .on)
    }

    @objc private func handleListClick(_ recognizer: NSClickGestureRecognizer) {
        let pt = recognizer.location(in: listMountView)
        guard let idx = heightIndex.index(atOffset: pt.y), rows.indices.contains(idx) else { return }
        rows[idx].expanded.toggle()
        heightIndex.update(at: idx, height: rows[idx].height)
        lastCompensationNote = "已\(rows[idx].expanded ? "展开" : "收起")行 #\(rows[idx].id) (高 \(Int(rows[idx].height))pt)"
        renderVisibleViewport()
    }

    private func mutateKeepingAnchor(note: String, _ mutation: (Int) -> Void) {
        let currentY = scrollView.contentView.bounds.minY
        let anchor = ScrollAnchorResolver.captureAnchor(contentOffsetY: currentY, index: heightIndex) { rows[$0].id }
        let firstVisible = heightIndex.index(atOffset: currentY) ?? 0

        mutation(firstVisible)

        if let anchor, let newY = ScrollAnchorResolver.compensatedOffsetY(
            for: anchor, newIndex: heightIndex, indexForID: { id in rows.firstIndex { $0.id == id } }
        ) {
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: newY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            lastCompensationNote = "\(note)（锚点补偿 +\(Int(newY - currentY)) pt）"
        } else {
            lastCompensationNote = note
        }
        renderVisibleViewport()
    }

    @objc private func insertAtTop() {
        mutateKeepingAnchor(note: "顶部已插入") { _ in
            let newRow = DemoFeedRow(id: nextID, title: "新插入 #\(nextID) — 锚点零跳动", baseHeight: 72, accent: 0xEF4444)
            nextID += 1
            rows.insert(newRow, at: 0)
            heightIndex.insert(newRow.height, at: 0)
        }
    }

    @objc private func growItemAbove() {
        mutateKeepingAnchor(note: "上方行已涨高") { firstVisible in
            let target = max(0, firstVisible - 2)
            let newH = heightIndex.height(at: target) + 80
            heightIndex.update(at: target, height: newH)
            let old = rows[target]
            rows[target] = DemoFeedRow(id: old.id, title: "Feed #\(old.id) [已涨高至 \(Int(newH))pt]", baseHeight: newH, accent: 0x0EA5E9)
        }
    }

    @objc private func jumpToMiddle() {
        let targetY = heightIndex.offset(at: min(5_000, max(0, rows.count - 1)))
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        lastCompensationNote = "已通过 B-Tree O(log N) 定位至第 5,000 条"
        renderVisibleViewport()
    }

    @objc private func jumpToTop() {
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        lastCompensationNote = "已回到顶部"
        renderVisibleViewport()
    }

    private func renderVisibleViewport() {
        let clipRect = scrollView.contentView.bounds
        let width = max(240, scrollView.contentSize.width)
        let totalH = heightIndex.totalHeight + 24
        if abs(listMountView.frame.width - width) > 0.5 || abs(listMountView.frame.height - totalH) > 0.5 {
            listMountView.frame = CGRect(x: 0, y: 0, width: width, height: totalH)
        }

        let viewport = clipRect.minY...(clipRect.minY + max(200, clipRect.height))
        let currentRows = rows
        let lazyList = LazyList(heightIndex: heightIndex, viewport: viewport, overscan: 120) { idx in
            let row = currentRows[idx]
            return ViewRowLayout(view: LazyFeedRowView(row: row), id: ViewID.root.child(row.id))
        }

        let t0 = CFAbsoluteTimeGetCurrent()
        let result = lazyList.layout(in: .fixed(width: max(200, width - 24)))
        listMountView.render(result, reusePool: listReusePool)
        applyWireframeBorders(to: listMountView, enabled: wireframeToggle.state == .on)
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000

        let visible = heightIndex.visibleRange(in: viewport)
        visibleRowIndices = Array(visible)
        statusLabel.stringValue = String(
            format: "总数: %d  |  可见: %d..<%d  |  本次仅测: %d 项  |  挂载 NSView: %d  |  耗时: %.3f ms  |  %@",
            rows.count, visible.lowerBound, visible.upperBound, result.children.count, listMountView.subviews.count, ms, lastCompensationNote
        )
    }
}

// MARK: - 场景 4：Observation 响应式 + AsyncReactiveLayoutDriver（声明式 View）

@MainActor
@Observable
final class ReactiveCardState {
    var expanded: Bool = false
    var tagCount: Int = 4
    var version: Int = 1
    var mutations: Int = 0
}

private struct ReactiveCardView: View, Sendable {
    let version: Int
    let expanded: Bool
    let tagCount: Int

    var body: some View {
        let palette: [ComposeColor] = [0x3B82F6, 0x8B5CF6, 0x10B981, 0xF59E0B, 0xEC4899]
        VStack(spacing: 12) {
            HStack(spacing: 8, alignment: .center) {
                Text("响应式声明式 View · v\(version)", fontSize: 15, maxLines: 1, color: 0x0F172A)
                Spacer()
                Text(expanded ? "已展开" : "折叠态", fontSize: 11, maxLines: 1, color: 0xFFFFFF)
                    .padding(EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8))
                    .background(expanded ? 0x10B981 : 0x64748B, cornerRadius: 8)
            }
            Text(
                expanded
                    ? "状态变更由 Swift Observation 自动追踪，生成不可变 Sendable View 快照交由 AsyncLayoutScheduler 后台求解，主线程由 LayoutMountView 按 ViewID 增量 Diff 挂载。"
                    : "点击“展开文案”或“连发 20 次变更”体验 Single-Flight 合并取消。",
                fontSize: 13.5, lineSpacing: 4, color: 0x334155
            )
            FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                for i in 0..<tagCount {
                    Text("Tag #\(i + 1)", fontSize: 11.5, maxLines: 1, color: 0xFFFFFF)
                        .padding(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                        .background(palette[i % palette.count], cornerRadius: 12)
                        .viewID("tag-\(i)")
                }
            }
        }
        .padding(16)
        .background(0xFFFFFF, cornerRadius: 14, border: 0xCBD5E1)
    }
}

@MainActor
final class ReactiveAsyncViewController: DemoPageViewController {
    private let state = ReactiveCardState()
    private var asyncDriver: AsyncReactiveLayoutDriver?
    private var commitCount = 0

    private lazy var expandToggle = makeCheckbox("展开文案", action: #selector(toggleExpand))
    private lazy var addTagButton = makeButton("+ 标签", action: #selector(addTag))
    private lazy var removeTagButton = makeButton("- 标签", action: #selector(removeTag))
    private lazy var burstButton = makeButton("连发 20 次变更 (Single-Flight)", action: #selector(burstMutations))
    private lazy var wireframeToggle = makeCheckbox("线框", action: #selector(toggleWireframe))

    override func makeToolbarControls() -> [NSView] {
        [expandToggle, addTagButton, removeTagButton, burstButton, wireframeToggle]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        canvas.guideWidth = 460
        asyncDriver = AsyncReactiveLayoutDriver(constraints: .fixed(width: 460)) { [state] in
            ReactiveCardView(version: state.version, expanded: state.expanded, tagCount: state.tagCount)
        } onUpdate: { [weak self] result in
            guard let self else { return }
            self.commitCount += 1
            self.canvas.render(result)
            let saved = max(0, self.state.mutations - self.commitCount)
            self.statusLabel.stringValue = String(
                format: "状态变更: %d 次  |  后台提交: %d 次 (省去 %d 次)  |  挂载视图: %d  |  尺寸: %.1f × %.1f pt",
                self.state.mutations, self.commitCount, saved, self.canvas.mountedSubviewCount, result.frame.width, result.frame.height
            )
        }
    }

    @objc private func toggleExpand() { state.mutations += 1; state.expanded = expandToggle.state == .on }
    @objc private func addTag() { state.mutations += 1; state.tagCount = min(14, state.tagCount + 1) }
    @objc private func removeTag() { state.mutations += 1; state.tagCount = max(1, state.tagCount - 1) }
    @objc private func toggleWireframe() { canvas.showWireframe = wireframeToggle.state == .on }

    @objc private func burstMutations() {
        for i in 1...20 {
            state.mutations += 1
            state.version += 1
            state.tagCount = 3 + (i % 7)
        }
        state.expanded.toggle()
        expandToggle.state = state.expanded ? .on : .off
    }
}

// MARK: - 场景 5：原生 NSView 零 AutoLayout 融合（Platform/AppKitAdapter 逃生舱）

@MainActor
final class NativeViewsDemoViewController: DemoPageViewController {
    private let stageView = FlippedView()
    private let cardBox = FlippedView()
    private let avatarBadge = NSTextField(labelWithString: "NS")
    private let titleField = NSTextField(labelWithString: "原生 AppKit 视图直连 ViewCompose")
    private let subtitleField = NSTextField(labelWithString: "零 AutoLayout 约束，适合存量 NSView 渐进迁入")
    private let vipPill = NSTextField(labelWithString: " PRO ")
    private let inputField = NSTextField(string: "可直接输入文本，实时触发重新布局")
    private let notifyLabel = NSTextField(labelWithString: "开启推送提醒")
    private let notifySwitch = NSSwitch()
    private let confirmButton = NSButton(title: "提交", target: nil, action: nil)
    private let resetButton = NSButton(title: "重置", target: nil, action: nil)

    private lazy var widthLabel = NSTextField(labelWithString: "卡片宽度: 560 pt")
    private lazy var widthSlider = makeSlider(value: 560, min: 320, max: 760, action: #selector(relayoutCard))
    private lazy var showAdvancedToggle = makeCheckbox("显示 PRO 徽章与备注框", on: true, action: #selector(relayoutCard))
    private lazy var compactToggle = makeCheckbox("紧凑间距", action: #selector(relayoutCard))

    private(set) var cardContainerFrame: CGRect = .zero
    override var showInspectorBar: Bool { false }

    override func makeToolbarControls() -> [NSView] {
        [widthLabel, widthSlider, showAdvancedToggle, compactToggle]
    }

    override func loadView() {
        cardBox.wantsLayer = true
        cardBox.layer?.backgroundColor = NSColor.white.cgColor
        cardBox.layer?.cornerRadius = 14
        cardBox.layer?.borderColor = nsColor(0xCBD5E1).cgColor
        cardBox.layer?.borderWidth = 1

        avatarBadge.alignment = .center
        avatarBadge.font = .systemFont(ofSize: 15, weight: .bold)
        avatarBadge.textColor = .white
        avatarBadge.wantsLayer = true
        avatarBadge.layer?.backgroundColor = nsColor(0x3B82F6).cgColor
        avatarBadge.layer?.cornerRadius = 22

        titleField.font = .systemFont(ofSize: 15, weight: .semibold)
        titleField.textColor = nsColor(0x0F172A)
        subtitleField.font = .systemFont(ofSize: 12)
        subtitleField.textColor = nsColor(0x64748B)

        vipPill.font = .systemFont(ofSize: 11, weight: .bold)
        vipPill.textColor = .white
        vipPill.wantsLayer = true
        vipPill.layer?.backgroundColor = nsColor(0xF59E0B).cgColor
        vipPill.layer?.cornerRadius = 4

        notifySwitch.state = .on
        notifySwitch.target = self
        notifySwitch.action = #selector(relayoutCard)
        confirmButton.bezelStyle = .rounded
        confirmButton.target = self
        confirmButton.action = #selector(onSubmit)
        resetButton.bezelStyle = .rounded
        resetButton.target = self
        resetButton.action = #selector(onReset)

        [avatarBadge, titleField, subtitleField, vipPill, inputField, notifyLabel, notifySwitch, confirmButton, resetButton]
            .forEach(cardBox.addSubview)
        stageView.addSubview(cardBox)
        bodyView = stageView
        super.loadView()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        relayoutCard()
    }

    @objc private func onSubmit() {
        statusLabel.stringValue = "已提交原生表单: “\(inputField.stringValue)” | 推送提醒: \(notifySwitch.state == .on ? "开" : "关")"
    }

    @objc private func onReset() {
        inputField.stringValue = "可直接输入文本，实时触发重新布局"
        notifySwitch.state = .on
        showAdvancedToggle.state = .on
        compactToggle.state = .off
        relayoutCard()
    }

    @objc private func relayoutCard() {
        let width = min(CGFloat(Int(widthSlider.doubleValue)), max(320, stageView.bounds.width - 24))
        widthLabel.stringValue = "卡片宽度: \(Int(width)) pt"
        let showAdvanced = showAdvancedToggle.state == .on
        let compact = compactToggle.state == .on
        let spacing: CGFloat = compact ? 8 : 14
        let pad: CGFloat = compact ? 14 : 20

        let t0 = CFAbsoluteTimeGetCurrent()
        let layout = VStack(spacing: spacing) {
            HStack(spacing: 12, alignment: .center) {
                avatarBadge.size(width: 44, height: 44)
                VStack(spacing: 4) {
                    HStack(spacing: 6, alignment: .center) {
                        titleField
                        if showAdvanced {
                            vipPill
                        }
                    }
                    subtitleField
                }
                .weight(1)
            }
            if showAdvanced {
                HStack {
                    inputField.size(height: 28).weight(1)
                }
            }
            HStack(spacing: 10, alignment: .center) {
                notifyLabel
                notifySwitch
                Spacer()
                resetButton
                confirmButton
            }
        }
        .padding(pad)

        let measured = layout.layout(in: .fixed(width: width))
        cardContainerFrame = CGRect(x: 12, y: 12, width: measured.frame.width, height: measured.frame.height)
        cardBox.frame = cardContainerFrame
        cardBox.applyLayout { layout }
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000

        statusLabel.stringValue = String(
            format: "原生 NSView 卡片: %.0f × %.0f pt  |  缺席视图自动隐藏: %@  |  耗时: %.3f ms",
            cardContainerFrame.width, cardContainerFrame.height, showAdvanced ? "显示" : "已自动隐藏", ms
        )
    }
}
#endif
