import Observation
import UIKit
import ViewCompose

// MARK: - 1. 响应式状态（纯 Swift Observation，零 UIKit 控件样板）

private enum AdvancedLayoutMode: Int, CaseIterable, Sendable {
    case flow = 0
    case waterfall2 = 1
    case waterfall3 = 2

    var title: String {
        switch self {
        case .flow: return "FlowLayout"
        case .waterfall2: return "Waterfall (2列)"
        case .waterfall3: return "Waterfall (3列)"
        }
    }
}

private struct AdvancedTagItem: Sendable {
    let id: String
    let title: String
    let hex: ComposeColor
}

private struct AdvancedCardItem: Sendable {
    let id: String
    let title: String
    let height: CGFloat
    let hex: ComposeColor
}

@MainActor
@Observable
private final class AdvancedDemoState {
    var mode: AdvancedLayoutMode = .flow
    var showWireframe = false

    var tags: [AdvancedTagItem] = [
        .init(id: "t1", title: "Swift 6", hex: 0x3B82F6),
        .init(id: "t2", title: "Single-Pass", hex: 0x8B5CF6),
        .init(id: "t3", title: "CoreGraphics", hex: 0x10B981),
        .init(id: "t4", title: "Sendable", hex: 0xF59E0B),
        .init(id: "t5", title: "B-Tree Index", hex: 0xEF4444),
        .init(id: "t6", title: "ScrollAnchor", hex: 0x06B6D4),
        .init(id: "t7", title: "CoreText", hex: 0x6366F1),
        .init(id: "t8", title: "Observation", hex: 0xEC4899),
        .init(id: "t9", title: "MountEngine", hex: 0x14B8A6),
        .init(id: "t10", title: "ViewReusePool", hex: 0xF97316),
    ]

    var waterfallItems: [AdvancedCardItem] = [
        .init(id: "w1", title: "#1 极简内核", height: 110, hex: 0x3B82F6),
        .init(id: "w2", title: "#2 异步文本", height: 72, hex: 0x10B981),
        .init(id: "w3", title: "#3 B-Tree", height: 145, hex: 0x8B5CF6),
        .init(id: "w4", title: "#4 锚点防抖", height: 88, hex: 0xF59E0B),
        .init(id: "w5", title: "#5 流式换行", height: 128, hex: 0xEC4899),
        .init(id: "w6", title: "#6 瀑布流", height: 64, hex: 0x06B6D4),
        .init(id: "w7", title: "#7 响应式", height: 118, hex: 0xEF4444),
        .init(id: "w8", title: "#8 像素对齐", height: 94, hex: 0x14B8A6),
    ]

    func addItem() {
        let palette: [ComposeColor] = [0x3B82F6, 0x10B981, 0x8B5CF6, 0xF59E0B, 0xEC4899, 0x06B6D4, 0xEF4444]
        if mode == .flow {
            let idx = tags.count + 1
            tags.append(.init(id: "t\(idx)", title: "Tag #\(idx)", hex: palette[idx % palette.count]))
        } else {
            let idx = waterfallItems.count + 1
            waterfallItems.append(.init(
                id: "w\(idx)",
                title: "#\(idx) 卡片",
                height: CGFloat(68 + (idx * 27) % 86),
                hex: palette[idx % palette.count]
            ))
        }
    }
}

// MARK: - 2. 整页声明式 View（模式切换 + 工具栏 + FlowLayout / WaterfallLayout 写在一起）

private struct AdvancedDemoPageView: View, Sendable {
    let mode: AdvancedLayoutMode
    let showWireframe: Bool
    let tags: [AdvancedTagItem]
    let waterfallItems: [AdvancedCardItem]
    let onSelectMode: @MainActor @Sendable (AdvancedLayoutMode) -> Void
    let onToggleWireframe: @MainActor @Sendable () -> Void
    let onAddItem: @MainActor @Sendable () -> Void

    var body: some View {
        VStack(spacing: 12) {
            // 模式切换分段栏
            HStack(spacing: 4, alignment: .center) {
                for item in AdvancedLayoutMode.allCases {
                    let active = mode == item
                    HStack(alignment: .center) {
                        Spacer()
                        Text(item.title, fontSize: 12.5, maxLines: 1, color: active ? 0xFFFFFF : 0x475569)
                        Spacer()
                    }
                    .padding(EdgeInsets(horizontal: 6, vertical: 7))
                    .background(active ? 0x2563EB : 0xFFFFFF, cornerRadius: 8)
                    .onTap { onSelectMode(item) }
                    .weight(1)
                    .viewID("mode-\(item.rawValue)")
                }
            }
            .padding(3)
            .background(0xE2E8F0, cornerRadius: 10)

            // 工具栏：线框开关 + 添加元素
            HStack(spacing: 10, alignment: .center) {
                Text(showWireframe ? "线框调试: 开" : "线框调试: 关", fontSize: 12.5, maxLines: 1, color: showWireframe ? 0xFFFFFF : 0x334155)
                    .padding(EdgeInsets(horizontal: 12, vertical: 7))
                    .background(showWireframe ? 0xEF4444 : 0xFFFFFF, cornerRadius: 8, border: showWireframe ? nil : 0xCBD5E1)
                    .onTap(onToggleWireframe)

                Spacer()

                Text(mode == .flow ? "+ 添加标签" : "+ 添加卡片", fontSize: 12.5, maxLines: 1, color: 0xFFFFFF)
                    .padding(EdgeInsets(horizontal: 12, vertical: 7))
                    .background(0x2563EB, cornerRadius: 8)
                    .onTap(onAddItem)
            }

            // 布局画布：FlowLayout 或多列 WaterfallLayout
            switch mode {
            case .flow:
                FlowLayout(horizontalSpacing: 10, verticalSpacing: 10, rowAlignment: .center) {
                    for item in tags {
                        Text(item.title, fontSize: 13, maxLines: 1, color: 0xFFFFFF)
                            .padding(EdgeInsets(horizontal: 12, vertical: 7))
                            .background(item.hex, cornerRadius: 15)
                            .viewID(item.id)
                    }
                }
                .padding(16)
                .background(0xFFFFFF, cornerRadius: 14, border: 0xCBD5E1)

            case .waterfall2, .waterfall3:
                WaterfallLayout(columns: mode == .waterfall2 ? 2 : 3, columnSpacing: 10, rowSpacing: 10) {
                    for item in waterfallItems {
                        ZStack(alignment: .center) {
                            ColorView(item.hex, cornerRadius: 10)
                            Text(item.title, fontSize: 13, maxLines: 2, color: 0xFFFFFF)
                                .padding(8)
                        }
                        .size(height: item.height)
                        .viewID(item.id)
                    }
                }
                .padding(16)
                .background(0xFFFFFF, cornerRadius: 14, border: 0xCBD5E1)
            }
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 24, trailing: 16))
    }
}

// MARK: - 3. 场景 3：纯声明式 VC（零 addSubview / 零 viewDidLayoutSubviews / 零 applyLayout）

final class AdvancedDemoViewController: ComposeHostingController {
    private let state: AdvancedDemoState
    private let metricsBadge = UILabel()

    init() {
        let state = AdvancedDemoState()
        self.state = state

        var badgeRef: UILabel?
        var mountRef: LayoutMountView?

        super.init(
            scrollable: true,
            reusePool: ViewReusePool(maxPerReuseID: 64),
            onCommit: { metrics in
                badgeRef?.text = String(
                    format: "%.0f×%.0f · 挂载 %d · 池 %d",
                    metrics.size.width, metrics.size.height, metrics.mountedCount, metrics.poolCount
                )
                badgeRef?.sizeToFit()
                if let mountRef {
                    applyWireframeBorders(to: mountRef, enabled: state.showWireframe)
                }
            },
            content: {
                AdvancedDemoPageView(
                    mode: state.mode,
                    showWireframe: state.showWireframe,
                    tags: state.tags,
                    waterfallItems: state.waterfallItems,
                    onSelectMode: { state.mode = $0 },
                    onToggleWireframe: { state.showWireframe.toggle() },
                    onAddItem: { state.addItem() }
                )
            }
        )

        metricsBadge.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        metricsBadge.textColor = uiColor(0x475569)
        badgeRef = metricsBadge
        mountRef = mountView
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: metricsBadge)
    }
}
