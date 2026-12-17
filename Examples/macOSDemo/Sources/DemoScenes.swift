#if canImport(AppKit)
import AppKit
import CoreGraphics
import Foundation
import ViewCompose
import Observation

// MARK: - 场景 1：卡片组合（@LayoutBuilder + HStack/VStack/ZStack/Weight/Spacer/TextLayout）

@MainActor
final class CardPlaygroundViewController: DemoPageViewController {
    private lazy var widthLabel = NSTextField(labelWithString: "容器宽度: 420 pt")
    private lazy var widthSlider = makeSlider(value: 420, min: 240, max: 720, action: #selector(relayout))
    private lazy var maxLinesSegment = makeSegment(["不限行", "最多 2 行", "单行"], action: #selector(relayout))
    private lazy var vipToggle = makeCheckbox("VIP 徽章", on: true, action: #selector(relayout))
    private lazy var longTextToggle = makeCheckbox("长文案", on: true, action: #selector(relayout))
    private lazy var wireframeToggle = makeCheckbox("线框调试", action: #selector(relayout))

    override func makeToolbarControls() -> [NSView] {
        [widthLabel, widthSlider, maxLinesSegment, vipToggle, longTextToggle, wireframeToggle]
    }

    override func loadView() {
        super.loadView()
        relayout()
    }

    static func makeFeedCard(showVIP: Bool, longText: Bool, maxLines: Int) -> some Layout & Sendable {
        let body = longText
            ? "ViewCompose 是一个基于 Swift 6 的极简布局引擎：Core 仅 3 个声明，支持单遍测量、CoreText 后台文本测量、万级 B-Tree 虚拟列表与 Observation 响应式重排。"
            : "极简 Swift 6 布局内核，支持同步 UIKit/AppKit 与后台异步预排。"

        return DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 14, tag: "FeedCard") {
            VStack(spacing: 12) {
                HStack(spacing: 12, alignment: .center) {
                    ZStack(alignment: .bottomTrailing) {
                        DemoBox(width: 48, height: 48, title: "LC", fill: 0x2563EB, cornerRadius: 24, tag: "Avatar")
                        DemoBox(width: 14, height: 14, fill: 0x22C55E, border: 0xFFFFFF, cornerRadius: 7, tag: "OnlineDot")
                    }
                    VStack(spacing: 4) {
                        HStack(spacing: 6, alignment: .center) {
                            DemoText("ViewCompose 架构师", fontSize: 15, maxLines: 1, tag: "Title")
                            if showVIP {
                                DemoBox(width: 42, height: 18, title: "PRO", fill: 0xF59E0B, cornerRadius: 4, tag: "VIPBadge")
                            }
                        }
                        DemoText("Swift 6 · Strict Concurrency", fontSize: 12, maxLines: 1, color: 0x64748B, tag: "Subtitle")
                    }
                    .weight(1)
                    DemoBox(width: 68, height: 30, title: "关注", fill: 0x0F172A, cornerRadius: 15, tag: "FollowBtn")
                }
                DemoText(body, fontSize: 14, lineSpacing: 4, maxLines: maxLines, tag: "BodyText")
                HStack(spacing: 8) {
                    DemoBox(width: 72, height: 24, title: "#Swift6", fill: 0xEFF6FF, border: 0xBFDBFE, cornerRadius: 6, textColor: 0x1D4ED8)
                    DemoBox(width: 82, height: 24, title: "#CoreText", fill: 0xF0FDF4, border: 0xBBF7D0, cornerRadius: 6, textColor: 0x15803D)
                    Spacer()
                    DemoBox(width: 64, height: 24, title: "赞 128", fill: 0xFEF2F2, border: 0xFECACA, cornerRadius: 6, textColor: 0xB91C1C)
                }
            }
            .padding(16)
        }
    }

    @objc private func relayout() {
        let width = CGFloat(widthSlider.doubleValue.rounded())
        let maxLines = [0, 2, 1][maxLinesSegment.selectedSegment]
        widthLabel.stringValue = "容器宽度: \(Int(width)) pt"
        canvas.showWireframe = wireframeToggle.state == .on
        canvas.guideWidth = width
        canvas.drawOrigin = CGPoint(x: 4, y: 18)

        let start = CFAbsoluteTimeGetCurrent()
        let result = Self.makeFeedCard(
            showVIP: vipToggle.state == .on,
            longText: longTextToggle.state == .on,
            maxLines: maxLines
        ).layout(in: .fixed(width: width))
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000

        canvas.layoutResult = result
        statusLabel.stringValue = String(
            format: "求解尺寸: %.1f × %.1f pt  |  耗时: %.3f ms  |  文本缓存: %d 条  |  Sendable: true",
            result.frame.width, result.frame.height, elapsedMs, TextLayoutCache.shared.count
        )
        view.needsLayout = true
    }
}

// MARK: - 场景 2：FlowLayout 与 WaterfallLayout

@MainActor
final class AdvancedLayoutsViewController: DemoPageViewController {
    private lazy var modeControl = makeSegment(["FlowLayout 流式", "WaterfallLayout 瀑布流"], action: #selector(relayout))
    private lazy var colsControl = makeSegment(["2 列", "3 列", "4 列"], selected: 1, action: #selector(relayout))
    private lazy var alignControl = makeSegment(["顶对齐", "居中", "底对齐"], selected: 1, action: #selector(relayout))
    private lazy var widthLabel = NSTextField(labelWithString: "宽: 560pt")
    private lazy var widthSlider = makeSlider(value: 560, min: 240, max: 880, action: #selector(relayout))
    private lazy var spacingLabel = NSTextField(labelWithString: "间距: 10pt")
    private lazy var spacingSlider = makeSlider(value: 10, min: 4, max: 24, action: #selector(relayout))
    private lazy var addBtn = makeButton("+ 添加项", action: #selector(addItem))
    private lazy var resetBtn = makeButton("重置", action: #selector(resetItems))
    private lazy var wireframeToggle = makeCheckbox("线框", action: #selector(relayout))

    private static let defaultTags: [(String, CGFloat, CGFloat, UInt32)] = [
        ("Swift 6", 74, 30, 0x3B82F6), ("Single-Pass O(N)", 128, 38, 0x8B5CF6),
        ("CoreGraphics", 104, 28, 0x10B981), ("Sendable", 82, 34, 0xF59E0B),
        ("B-Tree Index", 104, 30, 0xEF4444), ("ScrollAnchor", 104, 36, 0x06B6D4),
        ("CoreText Async", 120, 30, 0x6366F1), ("Zero UIView Coupling", 154, 34, 0xEC4899),
        ("Observation", 96, 28, 0x14B8A6), ("Pixel Snapping", 116, 36, 0xF97316),
        ("LazyList", 80, 30, 0x84CC16), ("@LayoutBuilder", 120, 32, 0x0EA5E9),
    ]

    private static let defaultWaterfall: [(String, CGFloat, UInt32)] = [
        ("#1 极简内核", 110, 0x3B82F6), ("#2 异步文本", 72, 0x10B981),
        ("#3 B-Tree 索引", 145, 0x8B5CF6), ("#4 锚点防抖", 88, 0xF59E0B),
        ("#5 流式换行", 128, 0xEC4899), ("#6 瀑布流", 64, 0x06B6D4),
        ("#7 响应式驱动", 118, 0xEF4444), ("#8 像素对齐", 94, 0x14B8A6),
        ("#9 复用池", 136, 0x6366F1), ("#10 严格并发", 82, 0xF97316),
    ]

    private var tags = defaultTags
    private var waterfallItems = defaultWaterfall

    override func makeToolbarControls() -> [NSView] {
        [modeControl, colsControl, alignControl, widthLabel, widthSlider, spacingLabel, spacingSlider, addBtn, resetBtn, wireframeToggle]
    }

    override func loadView() {
        super.loadView()
        relayout()
    }

    static func makeFlow(
        width: CGFloat,
        spacing: CGFloat,
        alignment: VerticalAlignment,
        items: [(String, CGFloat, CGFloat, UInt32)] = defaultTags
    ) -> LayoutResult {
        DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 12, tag: "FlowCard") {
            FlowLayout(horizontalSpacing: spacing, verticalSpacing: spacing, rowAlignment: alignment) {
                for (title, w, h, hex) in items {
                    DemoBox(width: w, height: h, title: title, fill: hex, cornerRadius: h / 2)
                }
            }
            .padding(16)
        }
        .layout(in: .fixed(width: width))
    }

    static func makeWaterfall(
        width: CGFloat,
        columns: Int,
        spacing: CGFloat,
        items: [(String, CGFloat, UInt32)] = defaultWaterfall
    ) -> LayoutResult {
        DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 12, tag: "WaterfallCard") {
            WaterfallLayout(columns: columns, columnSpacing: spacing, rowSpacing: spacing) {
                for (title, h, hex) in items {
                    DemoBox(height: h, title: title, fill: hex, cornerRadius: 10)
                }
            }
            .padding(16)
        }
        .layout(in: .fixed(width: width))
    }

    @objc private func addItem() {
        let palette: [UInt32] = [0x3B82F6, 0x10B981, 0x8B5CF6, 0xF59E0B, 0xEC4899, 0x06B6D4, 0xEF4444]
        if modeControl.selectedSegment == 0 {
            let idx = tags.count + 1
            tags.append(("Tag #\(idx)", CGFloat(70 + (idx * 23) % 70), CGFloat(26 + (idx % 3) * 6), palette[idx % palette.count]))
        } else {
            let idx = waterfallItems.count + 1
            waterfallItems.append(("#\(idx) 动态卡片", CGFloat(64 + (idx * 29) % 90), palette[idx % palette.count]))
        }
        relayout()
    }

    @objc private func resetItems() {
        tags = Self.defaultTags
        waterfallItems = Self.defaultWaterfall
        relayout()
    }

    @objc private func relayout() {
        let width = CGFloat(widthSlider.doubleValue.rounded())
        let spacing = CGFloat(spacingSlider.doubleValue.rounded())
        widthLabel.stringValue = "宽: \(Int(width))pt"
        spacingLabel.stringValue = "间距: \(Int(spacing))pt"
        let isWaterfall = modeControl.selectedSegment == 1
        colsControl.isEnabled = isWaterfall
        alignControl.isEnabled = !isWaterfall
        canvas.showWireframe = wireframeToggle.state == .on
        canvas.guideWidth = width
        canvas.drawOrigin = CGPoint(x: 4, y: 18)

        let columns = colsControl.selectedSegment + 2
        let align: VerticalAlignment = [.top, .center, .bottom][alignControl.selectedSegment]
        let start = CFAbsoluteTimeGetCurrent()
        let result = isWaterfall
            ? Self.makeWaterfall(width: width, columns: columns, spacing: spacing, items: waterfallItems)
            : Self.makeFlow(width: width, spacing: spacing, alignment: align, items: tags)
        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000

        canvas.layoutResult = result
        let count = isWaterfall ? waterfallItems.count : tags.count
        statusLabel.stringValue = String(
            format: "模式: %@  |  元素: %d 个  |  总尺寸: %.1f × %.1f pt  |  耗时: %.3f ms",
            isWaterfall ? "WaterfallLayout (\(columns) 列)" : "FlowLayout",
            count, result.frame.width, result.frame.height, ms
        )
        view.needsLayout = true
    }
}

// MARK: - 场景 3：万级动态列表（HeightIndex B-Tree + ScrollAnchorResolver + LazyList）

struct DemoFeedRow: Sendable {
    let id: Int
    let title: String
    var baseHeight: CGFloat
    var expanded: Bool = false
    let accent: UInt32

    var height: CGFloat { expanded ? baseHeight + 56 : baseHeight }
}

@MainActor
final class LazyListDemoViewController: DemoPageViewController {
    private var rows: [DemoFeedRow] = []
    private var heightIndex = HeightIndex(spacing: 8)
    private var nextID = 10_000
    private var lastAnchorNote: String = "点击任意行可原地展开/收起高度"
    private let scrollView = NSScrollView()
    private lazy var wireframeToggle = makeCheckbox("线框", action: #selector(toggleWireframe))

    override func makeToolbarControls() -> [NSView] {
        [
            makeButton("顶部插入 (+90pt)", action: #selector(insertAtTop)),
            makeButton("上方涨高 (+60pt)", action: #selector(expandItemAboveViewport)),
            makeButton("跳到第 5,000 条", action: #selector(jumpToMiddle)),
            makeButton("回到顶部", action: #selector(jumpToTop)),
            wireframeToggle,
        ]
    }

    override func loadView() {
        let palette: [UInt32] = [0x3B82F6, 0x10B981, 0x8B5CF6, 0xF59E0B, 0xEC4899, 0x06B6D4]
        rows = (0..<10_000).map { i in
            let h = CGFloat(54 + (i % 5) * 16)
            return DemoFeedRow(id: i, title: "Feed #\(i) — 不等高动态卡片 (点击展开)", baseHeight: h, accent: palette[i % palette.count])
        }
        heightIndex = HeightIndex(heights: rows.map(\.height), spacing: 8)

        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = nsColor(0xF1F5F9)
        scrollView.borderType = .bezelBorder
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.documentView = canvas
        bodyView = scrollView

        super.loadView()

        canvas.onNodeClick = { [weak self] node in
            guard let self, let tag = node.tag, tag.hasPrefix("row:"), let idx = Int(tag.dropFirst(4)) else { return }
            guard idx >= 0, idx < self.rows.count else { return }
            self.rows[idx].expanded.toggle()
            let newH = self.rows[idx].height
            self.heightIndex.update(at: idx, height: newH)
            self.lastAnchorNote = "已更新 #\(idx) 高度 -> \(Int(newH))pt (B-Tree O(log N))"
            self.refreshVisibleLayout()
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(handleScroll), name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        refreshVisibleLayout()
    }

    @objc private func handleScroll() { refreshVisibleLayout() }

    @objc private func toggleWireframe() {
        canvas.showWireframe = wireframeToggle.state == .on
    }

    @objc private func insertAtTop() {
        let currentY = scrollView.contentView.bounds.origin.y
        mutateKeepingAnchor(onlyWhenScrolled: currentY > 10, label: "顶部插入") {
            let row = DemoFeedRow(id: nextID, title: "[新插入] 顶部动态 #\(nextID) (点击展开)", baseHeight: 90, accent: 0xEF4444)
            nextID += 1
            rows.insert(row, at: 0)
            heightIndex.insert(row.height, at: 0)
        }
    }

    @objc private func expandItemAboveViewport() {
        let currentY = scrollView.contentView.bounds.origin.y
        guard let firstVisible = heightIndex.index(atOffset: max(0, currentY)), firstVisible > 0 else {
            jumpToMiddle()
            return
        }
        mutateKeepingAnchor(label: "上方 #\(firstVisible - 1) 涨高") {
            let target = firstVisible - 1
            rows[target].baseHeight += 60
            heightIndex.update(at: target, height: rows[target].height)
        }
    }

    @objc private func jumpToMiddle() {
        let y = heightIndex.offset(at: min(5_000, max(0, rows.count - 1)))
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        lastAnchorNote = "已定位至 #5000 (offsetY = \(Int(y))pt)"
        refreshVisibleLayout()
    }

    @objc private func jumpToTop() {
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        lastAnchorNote = "已回到顶部"
        refreshVisibleLayout()
    }

    private func mutateKeepingAnchor(onlyWhenScrolled shouldCompensate: Bool = true, label: String, _ mutate: () -> Void) {
        let currentY = scrollView.contentView.bounds.origin.y
        let anchor = ScrollAnchorResolver.captureAnchor(contentOffsetY: currentY, index: heightIndex) { rows[$0].id }
        mutate()
        refreshVisibleLayout()

        if shouldCompensate, let anchor,
           let newY = ScrollAnchorResolver.compensatedOffsetY(for: anchor, newIndex: heightIndex, indexForID: { id in rows.firstIndex { $0.id == id } })
        {
            let delta = newY - currentY
            scrollView.contentView.scroll(to: CGPoint(x: 0, y: newY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            lastAnchorNote = "\(label): 锚点补偿 +\(Int(delta))pt，视口零跳动"
            refreshVisibleLayout()
        } else {
            lastAnchorNote = "\(label): 已完成"
            refreshVisibleLayout()
        }
    }

    private func refreshVisibleLayout() {
        let visibleRect = scrollView.contentView.bounds
        let width = max(240, scrollView.contentSize.width)
        let totalH = heightIndex.totalHeight + 24
        if abs(canvas.frame.width - width) > 0.5 || abs(canvas.frame.height - totalH) > 0.5 {
            canvas.frame = CGRect(x: 0, y: 0, width: width, height: totalH)
        }

        let viewportLower = max(0, visibleRect.minY - 12)
        let viewportUpper = max(viewportLower, visibleRect.maxY - 12)
        let snapshotRows = rows

        let start = CFAbsoluteTimeGetCurrent()
        let list = LazyList(heightIndex: heightIndex, viewport: viewportLower...viewportUpper, overscan: 120) { idx in
            let row = snapshotRows[idx]
            return DemoCard(
                fill: row.expanded ? 0xEFF6FF : 0xFFFFFF,
                border: row.expanded ? 0x93C5FD : 0xCBD5E1,
                cornerRadius: 10,
                shadow: false,
                tag: "row:\(idx)"
            ) {
                HStack(spacing: 12, alignment: .center) {
                    DemoBox(width: 6, height: max(20, row.height - 20), fill: row.accent, cornerRadius: 3, tag: "row:\(idx)")
                    VStack(spacing: 4) {
                        DemoText(row.title, fontSize: 13, maxLines: 1, tag: "row:\(idx)")
                        if row.expanded {
                            DemoText("已展开详情 · 当前高度 \(Int(row.height))pt，再次点击可收起并即时回填 B-Tree 索引", fontSize: 11.5, maxLines: 2, color: 0x1D4ED8, tag: "row:\(idx)")
                        }
                    }
                    .weight(1)
                    DemoBox(width: 62, height: 22, title: "#\(idx) · \(Int(row.height))", fill: 0xF1F5F9, cornerRadius: 6, textColor: 0x475569, tag: "row:\(idx)")
                }
                .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            }
            .size(height: row.height)
        }

        let result = list.layout(in: .fixed(width: width - 24))
        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000

        canvas.drawOrigin = CGPoint(x: 12, y: 12)
        canvas.layoutResult = result
        let firstVisible = heightIndex.index(atOffset: viewportLower) ?? 0
        statusLabel.stringValue = String(
            format: "总条目: %d  |  仅测量: %d 项  |  首条: #%d  |  耗时: %.3f ms  |  %@",
            rows.count, result.children.count, firstVisible, ms, lastAnchorNote
        )
    }
}

// MARK: - 场景 4：Observation 响应式 + AsyncLayoutScheduler 后台计算

@MainActor
@Observable
final class ReactiveDemoState {
    var containerWidth: CGFloat = 460
    var expanded: Bool = false
    var itemCount: Int = 4
    var mutationCounter: Int = 0
}

@MainActor
final class ReactiveAsyncViewController: DemoPageViewController {
    private let state = ReactiveDemoState()
    private var asyncDriver: AsyncReactiveLayoutDriver?
    private var commitCount = 0

    private lazy var widthLabel = NSTextField(labelWithString: "宽: 460pt")
    private lazy var widthSlider = makeSlider(value: 460, min: 260, max: 720, action: #selector(widthChanged))
    private lazy var expandToggle = makeCheckbox("展开详情", action: #selector(toggleExpand))
    private lazy var addTagButton = makeButton("+ 标签", action: #selector(addTag))
    private lazy var removeTagButton = makeButton("- 标签", action: #selector(removeTag))
    private lazy var burstButton = makeButton("连发 20 次变更 (测合并取消)", action: #selector(triggerBurst))
    private lazy var wireframeToggle = makeCheckbox("线框", action: #selector(toggleWireframe))

    override func makeToolbarControls() -> [NSView] {
        [widthLabel, widthSlider, expandToggle, addTagButton, removeTagButton, burstButton, wireframeToggle]
    }

    override func loadView() {
        super.loadView()
        canvas.drawOrigin = CGPoint(x: 4, y: 18)
        canvas.guideWidth = state.containerWidth
        let state = self.state
        asyncDriver = AsyncReactiveLayoutDriver(constraints: .fixed(width: state.containerWidth)) {
            let expanded = state.expanded
            let count = state.itemCount
            let version = state.mutationCounter
            let palette: [UInt32] = [0x3B82F6, 0x8B5CF6, 0x10B981, 0xF59E0B, 0xEC4899]

            DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 14, tag: "AsyncCard") {
                VStack(spacing: 12) {
                    HStack(spacing: 8, alignment: .center) {
                        DemoText("AsyncReactiveLayoutDriver · 状态变更 #\(version)", fontSize: 15, maxLines: 1, tag: "Header")
                        Spacer()
                        DemoBox(width: 76, height: 24, title: "后台求解", fill: 0x0EA5E9, cornerRadius: 12, tag: "AsyncBadge")
                    }
                    if expanded {
                        DemoText(
                            "当前面板由 Swift Observation 自动追踪 @Observable 状态变化，主线程仅构造不可变 Sendable 快照，布局计算通过 AsyncLayoutScheduler 在后台无锁执行并自动取消过期任务。",
                            fontSize: 13, lineSpacing: 4, color: 0x475569, tag: "DetailText"
                        )
                    }
                    FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                        for i in 0..<count {
                            DemoBox(width: CGFloat(66 + (i % 3) * 18), height: 28, title: "Tag \(i + 1)", fill: palette[i % palette.count], cornerRadius: 8)
                        }
                    }
                }
                .padding(16)
            }
        } onUpdate: { [weak self] result in
            guard let self else { return }
            self.commitCount += 1
            self.canvas.layoutResult = result
            let saved = self.state.mutationCounter > 0
                ? max(0, Int((1.0 - Double(self.commitCount) / Double(self.state.mutationCounter + 1)) * 100))
                : 0
            self.statusLabel.stringValue = String(
                format: "状态变更: %d 次  |  后台实际提交: %d 次  |  合并省去: %d%%  |  尺寸: %.1f × %.1f pt",
                self.state.mutationCounter, self.commitCount, saved, result.frame.width, result.frame.height
            )
        }
    }

    @objc private func widthChanged() {
        let w = CGFloat(widthSlider.doubleValue.rounded())
        widthLabel.stringValue = "宽: \(Int(w))pt"
        canvas.guideWidth = w
        state.containerWidth = w
        state.mutationCounter += 1
        asyncDriver?.update(constraints: .fixed(width: w))
        view.needsLayout = true
    }

    @objc private func toggleExpand() {
        state.expanded = (expandToggle.state == .on)
        state.mutationCounter += 1
    }

    @objc private func addTag() {
        state.itemCount = min(16, state.itemCount + 1)
        state.mutationCounter += 1
    }

    @objc private func removeTag() {
        state.itemCount = max(1, state.itemCount - 1)
        state.mutationCounter += 1
    }

    @objc private func toggleWireframe() {
        canvas.showWireframe = wireframeToggle.state == .on
    }

    @objc private func triggerBurst() {
        for i in 0..<20 {
            state.mutationCounter += 1
            state.itemCount = ((state.itemCount + i) % 10) + 2
        }
        state.expanded.toggle()
        expandToggle.state = state.expanded ? .on : .off
    }
}

// MARK: - 场景 5：原生 NSView 融合（零 AutoLayout + 条件显隐自动隐藏）

@MainActor
final class NativeViewsDemoViewController: DemoPageViewController {
    private let stageView = FlippedView()
    private let cardBox = FlippedView()

    private let badgeView = NSTextField(labelWithString: "LIVE")
    private let titleField = NSTextField(labelWithString: "原生 AppKit 控件零 AutoLayout 混合编排")
    private let subtitleField = NSTextField(labelWithString: "以下均为真实可交互的 NSView（输入框 / 开关 / 按钮），直接由 view.applyLayout { ... } 驱动")
    private let inputField = NSTextField(string: "在这里输入任意文字，试试调整右侧宽度或切换高级选项...")
    private let featureSwitch = NSSwitch()
    private let switchLabel = NSTextField(labelWithString: "开启自动隐藏演示")
    private let advancedNotice = NSTextField(labelWithString: "✓ 高级选项已显示：取消勾选上方「显示高级区」时，applyLayout 会自动将本视图 isHidden = true")
    private let primaryBtn = NSButton(title: "提交", target: nil, action: nil)
    private let secondaryBtn = NSButton(title: "重置文本", target: nil, action: nil)

    private lazy var widthLabel = NSTextField(labelWithString: "卡片宽: 560pt")
    private lazy var widthSlider = makeSlider(value: 560, min: 340, max: 820, action: #selector(relayoutNative))
    private lazy var showAdvancedToggle = makeCheckbox("显示高级区 (自动显隐)", on: true, action: #selector(relayoutNative))
    private lazy var compactToggle = makeCheckbox("紧凑内边距", action: #selector(relayoutNative))

    override var showInspectorBar: Bool { false }
    var cardContainerFrame: CGRect { cardBox.frame }

    override func makeToolbarControls() -> [NSView] {
        [widthLabel, widthSlider, showAdvancedToggle, compactToggle]
    }

    override func loadView() {
        cardBox.wantsLayer = true
        cardBox.layer?.backgroundColor = NSColor.white.cgColor
        cardBox.layer?.cornerRadius = 14
        cardBox.layer?.borderWidth = 1
        cardBox.layer?.borderColor = nsColor(0xCBD5E1).cgColor

        badgeView.font = .systemFont(ofSize: 11, weight: .bold)
        badgeView.textColor = .white
        badgeView.alignment = .center
        badgeView.wantsLayer = true
        badgeView.layer?.backgroundColor = nsColor(0x10B981).cgColor
        badgeView.layer?.cornerRadius = 6

        titleField.font = .systemFont(ofSize: 16, weight: .semibold)
        titleField.textColor = nsColor(0x0F172A)

        subtitleField.font = .systemFont(ofSize: 12.5, weight: .regular)
        subtitleField.textColor = nsColor(0x64748B)

        advancedNotice.font = .systemFont(ofSize: 12, weight: .medium)
        advancedNotice.textColor = nsColor(0x1D4ED8)

        featureSwitch.state = .on
        featureSwitch.target = self
        featureSwitch.action = #selector(switchChanged)

        primaryBtn.bezelStyle = .rounded
        primaryBtn.keyEquivalent = "\r"
        primaryBtn.target = self
        primaryBtn.action = #selector(submitTapped)

        secondaryBtn.bezelStyle = .rounded
        secondaryBtn.target = self
        secondaryBtn.action = #selector(resetTapped)

        for v in [badgeView, titleField, subtitleField, inputField, switchLabel, featureSwitch, advancedNotice, secondaryBtn, primaryBtn] {
            cardBox.addSubview(v)
        }
        stageView.addSubview(cardBox)
        bodyView = stageView

        super.loadView()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        layoutNativeCard()
    }

    @objc private func relayoutNative() {
        layoutNativeCard()
    }

    @objc private func switchChanged() {
        showAdvancedToggle.state = featureSwitch.state
        layoutNativeCard()
    }

    @objc private func submitTapped() {
        statusLabel.stringValue = "已提交输入内容：\"\(inputField.stringValue)\""
    }

    @objc private func resetTapped() {
        inputField.stringValue = "在这里输入任意文字，试试调整右侧宽度或切换高级选项..."
        statusLabel.stringValue = "已重置输入框内容"
    }

    private func layoutNativeCard() {
        let width = CGFloat(widthSlider.doubleValue.rounded())
        let showAdvanced = showAdvancedToggle.state == .on
        let pad: CGFloat = compactToggle.state == .on ? 12 : 20
        featureSwitch.state = showAdvanced ? .on : .off
        widthLabel.stringValue = "卡片宽: \(Int(width))pt"

        let cardHeight: CGFloat = (showAdvanced ? 206 : 174) + (pad - 12) * 2
        cardBox.frame = CGRect(x: 0, y: 8, width: min(width, max(320, stageView.bounds.width)), height: cardHeight)

        let start = CFAbsoluteTimeGetCurrent()
        cardBox.applyLayout {
            VStack(spacing: 12) {
                HStack(spacing: 10, alignment: .center) {
                    badgeView.size(width: 44, height: 20)
                    titleField.weight(1)
                }
                HStack {
                    subtitleField.weight(1)
                }
                HStack {
                    inputField.weight(1).size(height: 26)
                }
                HStack(spacing: 10, alignment: .center) {
                    switchLabel
                    featureSwitch
                    Spacer()
                    secondaryBtn
                    primaryBtn
                }
                if showAdvanced {
                    HStack {
                        advancedNotice.weight(1)
                    }
                }
            }
            .padding(pad)
        }
        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000
        statusLabel.stringValue = String(
            format: "原生 NSView 混合布局 | 卡片: %.0f × %.0f pt | 高级区: %@ | 耗时: %.3f ms",
            cardBox.frame.width, cardBox.frame.height, showAdvanced ? "显示" : "自动隐藏", ms
        )
        view.needsLayout = true
    }
}
#endif
