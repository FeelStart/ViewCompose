#if canImport(AppKit)
import AppKit
import CoreGraphics
import Foundation
import LayoutComposer
import Observation

// MARK: - 公共页面基类（直接用 LayoutComposer 自身布局，零 AutoLayout 样板代码）

private final class FlippedRootView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
class DemoPageViewController: NSViewController {
    let statusLabel = NSTextField(labelWithString: "")
    let canvas = DemoCanvasView()
    private var toolbarViews: [NSView] = []
    private var contentView: NSView { bodyView ?? canvas }
    var bodyView: NSView?

    override func loadView() {
        let root = FlippedRootView()
        root.wantsLayer = true
        root.layer?.backgroundColor = nsColor(0xF8FAFC).cgColor
        self.view = root

        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        statusLabel.textColor = nsColor(0x475569)

        toolbarViews = makeToolbarControls()
        toolbarViews.forEach(root.addSubview)
        root.addSubview(statusLabel)
        root.addSubview(contentView)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        view.applyLayout {
            VStack(spacing: 12) {
                HStack(spacing: 12, alignment: .center) {
                    for control in toolbarViews {
                        if control is NSSlider {
                            control.size(width: 160)
                        } else {
                            control
                        }
                    }
                }
                HStack {
                    statusLabel.weight(1)
                }
                contentView.weight(1)
            }
            .padding(EdgeInsets(top: 16, leading: 20, bottom: 20, trailing: 20))
        }
    }

    func makeToolbarControls() -> [NSView] { [] }

    func makeSlider(value: Double, min: Double, max: Double, action: Selector) -> NSSlider {
        NSSlider(value: value, minValue: min, maxValue: max, target: self, action: action)
    }

    func makeCheckbox(_ title: String, on: Bool = false, action: Selector) -> NSButton {
        let btn = NSButton(checkboxWithTitle: title, target: self, action: action)
        btn.state = on ? .on : .off
        return btn
    }

    func makeButton(_ title: String, action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    func makeSegment(_ labels: [String], selected: Int = 0, action: Selector) -> NSSegmentedControl {
        let seg = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: self, action: action)
        seg.selectedSegment = selected
        return seg
    }
}

// MARK: - 场景 1：卡片组合（@LayoutBuilder + HStack/VStack/ZStack/Weight/Spacer/TextLayout）

@MainActor
final class CardPlaygroundViewController: DemoPageViewController {
    private lazy var widthLabel = NSTextField(labelWithString: "容器宽度: 420 pt")
    private lazy var widthSlider = makeSlider(value: 420, min: 220, max: 680, action: #selector(relayout))
    private lazy var vipToggle = makeCheckbox("显示 VIP 徽章", on: true, action: #selector(relayout))
    private lazy var longTextToggle = makeCheckbox("长文案换行", on: true, action: #selector(relayout))
    private lazy var wireframeToggle = makeCheckbox("线框调试", action: #selector(relayout))

    override func makeToolbarControls() -> [NSView] {
        [widthLabel, widthSlider, vipToggle, longTextToggle, wireframeToggle]
    }

    override func loadView() {
        super.loadView()
        relayout()
    }

    static func makeFeedCard(showVIP: Bool, longText: Bool) -> some Layout & Sendable {
        let body = longText
            ? "LayoutComposer 是一个基于 Swift 6 的极简布局引擎：Core 仅 3 个声明，支持单遍测量、CoreText 后台文本测量、万级 B-Tree 虚拟列表与 Observation 响应式重排。"
            : "极简 Swift 6 布局内核，支持同步 UIKit 与后台异步预排。"

        return DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 14) {
            VStack(spacing: 12) {
                HStack(spacing: 12, alignment: .center) {
                    ZStack(alignment: .bottomTrailing) {
                        DemoBox(width: 48, height: 48, title: "LC", fill: 0x2563EB, cornerRadius: 24)
                        DemoBox(width: 14, height: 14, fill: 0x22C55E, border: 0xFFFFFF, cornerRadius: 7)
                    }
                    VStack(spacing: 4) {
                        HStack(spacing: 6, alignment: .center) {
                            DemoText("LayoutComposer 架构师", fontSize: 15, maxLines: 1)
                            if showVIP {
                                DemoBox(width: 42, height: 18, title: "PRO", fill: 0xF59E0B, cornerRadius: 4)
                            }
                        }
                        DemoText("Swift 6 · Strict Concurrency", fontSize: 12, maxLines: 1, color: 0x64748B)
                    }
                    .weight(1)
                    DemoBox(width: 68, height: 30, title: "关注", fill: 0x0F172A, cornerRadius: 15)
                }
                DemoText(body, fontSize: 14, lineSpacing: 4)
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
        widthLabel.stringValue = "容器宽度: \(Int(width)) pt"
        canvas.showWireframe = wireframeToggle.state == .on

        let start = CFAbsoluteTimeGetCurrent()
        let result = Self.makeFeedCard(showVIP: vipToggle.state == .on, longText: longTextToggle.state == .on)
            .layout(in: .fixed(width: width))
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000

        canvas.layoutResult = result
        statusLabel.stringValue = String(
            format: "求解尺寸: %.1f × %.1f pt  |  耗时: %.3f ms  |  条件 Sendable: true",
            result.frame.width, result.frame.height, elapsedMs
        )
    }
}

// MARK: - 场景 2：FlowLayout 与 WaterfallLayout

@MainActor
final class AdvancedLayoutsViewController: DemoPageViewController {
    private lazy var modeControl = makeSegment(["FlowLayout 流式标签", "WaterfallLayout 瀑布流"], action: #selector(relayout))
    private lazy var colsControl = makeSegment(["2 列", "3 列", "4 列"], selected: 1, action: #selector(relayout))
    private lazy var widthLabel = NSTextField(labelWithString: "容器宽度: 560 pt")
    private lazy var widthSlider = makeSlider(value: 560, min: 240, max: 860, action: #selector(relayout))
    private lazy var wireframeToggle = makeCheckbox("线框", action: #selector(relayout))

    private static let sampleTags: [(String, CGFloat, UInt32)] = [
        ("Swift 6", 72, 0x3B82F6), ("Single-Pass O(N)", 126, 0x8B5CF6),
        ("CoreGraphics", 104, 0x10B981), ("Sendable", 82, 0xF59E0B),
        ("B-Tree Index", 102, 0xEF4444), ("ScrollAnchor", 102, 0x06B6D4),
        ("CoreText Async", 118, 0x6366F1), ("Zero UIView Coupling", 150, 0xEC4899),
        ("Observation", 96, 0x14B8A6), ("Pixel Snapping", 114, 0xF97316),
        ("LazyList", 78, 0x84CC16), ("@LayoutBuilder", 118, 0x0EA5E9),
    ]

    private static let sampleWaterfall: [(String, CGFloat, UInt32)] = [
        ("#1 极简内核", 110, 0x3B82F6), ("#2 异步文本", 72, 0x10B981),
        ("#3 B-Tree 索引", 145, 0x8B5CF6), ("#4 锚点防抖", 88, 0xF59E0B),
        ("#5 流式换行", 128, 0xEC4899), ("#6 瀑布流", 64, 0x06B6D4),
        ("#7 响应式驱动", 118, 0xEF4444), ("#8 像素对齐", 94, 0x14B8A6),
        ("#9 复用池", 136, 0x6366F1), ("#10 严格并发", 82, 0xF97316),
    ]

    override func makeToolbarControls() -> [NSView] {
        [modeControl, colsControl, widthLabel, widthSlider, wireframeToggle]
    }

    override func loadView() {
        super.loadView()
        relayout()
    }

    static func makeFlow(width: CGFloat) -> LayoutResult {
        DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 12) {
            FlowLayout(horizontalSpacing: 10, verticalSpacing: 10, rowAlignment: .center) {
                for (title, w, hex) in sampleTags {
                    DemoBox(width: w, height: 32, title: title, fill: hex, cornerRadius: 16)
                }
            }
            .padding(16)
        }
        .layout(in: .fixed(width: width))
    }

    static func makeWaterfall(width: CGFloat, columns: Int) -> LayoutResult {
        DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 12) {
            WaterfallLayout(columns: columns, columnSpacing: 12, rowSpacing: 12) {
                for (title, h, hex) in sampleWaterfall {
                    DemoBox(height: h, title: title, fill: hex, cornerRadius: 10)
                }
            }
            .padding(16)
        }
        .layout(in: .fixed(width: width))
    }

    @objc private func relayout() {
        let width = CGFloat(widthSlider.doubleValue.rounded())
        widthLabel.stringValue = "容器宽度: \(Int(width)) pt"
        let isWaterfall = modeControl.selectedSegment == 1
        colsControl.isEnabled = isWaterfall
        canvas.showWireframe = wireframeToggle.state == .on

        let columns = colsControl.selectedSegment + 2
        let start = CFAbsoluteTimeGetCurrent()
        let result = isWaterfall ? Self.makeWaterfall(width: width, columns: columns) : Self.makeFlow(width: width)
        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000

        canvas.layoutResult = result
        statusLabel.stringValue = String(
            format: "模式: %@  |  总尺寸: %.1f × %.1f pt  |  耗时: %.3f ms",
            isWaterfall ? "WaterfallLayout (\(columns) 列)" : "FlowLayout",
            result.frame.width, result.frame.height, ms
        )
    }
}

// MARK: - 场景 3：万级动态列表（HeightIndex B-Tree + ScrollAnchorResolver + LazyList）

struct DemoFeedRow: Sendable {
    let id: Int
    let title: String
    var height: CGFloat
    let accent: UInt32
}

@MainActor
final class LazyListDemoViewController: DemoPageViewController {
    private var rows: [DemoFeedRow] = []
    private var heightIndex = HeightIndex(spacing: 8)
    private var nextID = 10_000
    private let scrollView = NSScrollView()

    override func makeToolbarControls() -> [NSView] {
        [
            makeButton("顶部插入 (+90pt，锚点防抖)", action: #selector(insertAtTop)),
            makeButton("上方某行涨高 (+60pt)", action: #selector(expandItemAboveViewport)),
            makeButton("跳到第 5,000 条", action: #selector(jumpToMiddle)),
        ]
    }

    override func loadView() {
        let palette: [UInt32] = [0x3B82F6, 0x10B981, 0x8B5CF6, 0xF59E0B, 0xEC4899, 0x06B6D4]
        rows = (0..<10_000).map { i in
            let h = CGFloat(54 + (i % 5) * 16)
            return DemoFeedRow(id: i, title: "Feed #\(i) — 不等高动态卡片 (\(Int(h))pt)", height: h, accent: palette[i % palette.count])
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

        NotificationCenter.default.addObserver(
            self, selector: #selector(handleScroll), name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        refreshVisibleLayout()
    }

    @objc private func handleScroll() { refreshVisibleLayout() }

    @objc private func insertAtTop() {
        let currentY = scrollView.contentView.bounds.origin.y
        mutateKeepingAnchor(onlyWhenScrolled: currentY > 10) {
            let row = DemoFeedRow(id: nextID, title: "[新插入] 顶部动态 #\(nextID) (90pt)", height: 90, accent: 0xEF4444)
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
        mutateKeepingAnchor {
            let target = firstVisible - 1
            rows[target].height += 60
            heightIndex.update(at: target, height: rows[target].height)
        }
    }

    @objc private func jumpToMiddle() {
        let y = heightIndex.offset(at: min(5_000, max(0, rows.count - 1)))
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        refreshVisibleLayout()
    }

    private func mutateKeepingAnchor(onlyWhenScrolled shouldCompensate: Bool = true, _ mutate: () -> Void) {
        let currentY = scrollView.contentView.bounds.origin.y
        let anchor = ScrollAnchorResolver.captureAnchor(contentOffsetY: currentY, index: heightIndex) { rows[$0].id }
        mutate()
        refreshVisibleLayout()

        if shouldCompensate, let anchor,
           let newY = ScrollAnchorResolver.compensatedOffsetY(for: anchor, newIndex: heightIndex, indexForID: { id in rows.firstIndex { $0.id == id } })
        {
            scrollView.contentView.scroll(to: CGPoint(x: 0, y: newY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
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
            return DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 10) {
                HStack(spacing: 12, alignment: .center) {
                    DemoBox(width: 6, height: max(20, row.height - 20), fill: row.accent, cornerRadius: 3)
                    DemoText(row.title, fontSize: 13, maxLines: 1).weight(1)
                    DemoBox(width: 56, height: 22, title: "#\(idx)", fill: 0xF1F5F9, cornerRadius: 6, textColor: 0x475569)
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
            format: "总条目: %d  |  本次仅测量: %d 项  |  首条索引: #%d  |  offsetY: %.0f / %.0f  |  耗时: %.3f ms",
            rows.count, result.children.count, firstVisible, visibleRect.minY, heightIndex.totalHeight, ms
        )
    }
}

// MARK: - 场景 4：Observation 响应式 + AsyncLayoutScheduler 后台计算

@MainActor
@Observable
final class ReactiveDemoState {
    var containerWidth: CGFloat = 460
    var expanded: Bool = false
    var itemCount: Int = 3
    var mutationCounter: Int = 0
}

@MainActor
final class ReactiveAsyncViewController: DemoPageViewController {
    private let state = ReactiveDemoState()
    private var asyncDriver: AsyncReactiveLayoutDriver?
    private var commitCount = 0

    private lazy var widthSlider = makeSlider(value: 460, min: 260, max: 700, action: #selector(widthChanged))
    private lazy var expandToggle = makeCheckbox("展开详情文本", action: #selector(toggleExpand))
    private lazy var addTagButton = makeButton("+ 增加标签", action: #selector(addTag))
    private lazy var burstButton = makeButton("连发 20 次变更 (测合并与取消)", action: #selector(triggerBurst))

    override func makeToolbarControls() -> [NSView] {
        [widthSlider, expandToggle, addTagButton, burstButton]
    }

    override func loadView() {
        super.loadView()
        let state = self.state
        asyncDriver = AsyncReactiveLayoutDriver(constraints: .fixed(width: state.containerWidth)) {
            let expanded = state.expanded
            let count = state.itemCount
            let version = state.mutationCounter
            let palette: [UInt32] = [0x3B82F6, 0x8B5CF6, 0x10B981, 0xF59E0B, 0xEC4899]

            DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 14) {
                VStack(spacing: 12) {
                    HStack(spacing: 8, alignment: .center) {
                        DemoText("AsyncReactiveLayoutDriver · 状态变更 #\(version)", fontSize: 15, maxLines: 1)
                        Spacer()
                        DemoBox(width: 76, height: 24, title: "后台求解", fill: 0x0EA5E9, cornerRadius: 12)
                    }
                    if expanded {
                        DemoText(
                            "当前面板由 Swift Observation 自动追踪 @Observable 状态变化，主线程仅构造不可变 Sendable 快照，布局计算通过 AsyncLayoutScheduler 在后台无锁执行并自动取消过期任务。",
                            fontSize: 13, lineSpacing: 4, color: 0x475569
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
            self.statusLabel.stringValue = String(
                format: "状态变更次数: %d  |  后台实际提交次数: %d  |  输出尺寸: %.1f × %.1f pt",
                self.state.mutationCounter, self.commitCount, result.frame.width, result.frame.height
            )
        }
    }

    @objc private func widthChanged() {
        let w = CGFloat(widthSlider.doubleValue.rounded())
        state.containerWidth = w
        state.mutationCounter += 1
        asyncDriver?.update(constraints: .fixed(width: w))
    }

    @objc private func toggleExpand() {
        state.expanded = (expandToggle.state == .on)
        state.mutationCounter += 1
    }

    @objc private func addTag() {
        state.itemCount = (state.itemCount % 12) + 1
        state.mutationCounter += 1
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
#endif
