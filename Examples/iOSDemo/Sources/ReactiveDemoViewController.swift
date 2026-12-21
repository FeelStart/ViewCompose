import Observation
import UIKit
import ViewCompose

// MARK: - 1. 响应式状态（纯 Swift Observation，零 UIKit 依赖）

@MainActor
@Observable
final class ReactiveShowcaseState {
    var expanded = true
    var tagCount = 5
    var themeIndex = 0
    var mutations = 0
    var showWireframe = false

    func toggleExpand() {
        expanded.toggle()
        mutations += 1
    }

    func addTag() {
        tagCount = min(14, tagCount + 1)
        mutations += 1
    }

    func removeTag() {
        tagCount = max(1, tagCount - 1)
        mutations += 1
    }

    func nextTheme() {
        themeIndex = (themeIndex + 1) % 3
        mutations += 1
    }

    func triggerBurst() {
        for i in 0..<20 {
            mutations += 1
            tagCount = ((tagCount + i) % 11) + 2
        }
        expanded.toggle()
    }

    func toggleWireframe() {
        showWireframe.toggle()
    }
}

// MARK: - 2. 纯声明式 View（样式 + 内容 + 交互只写一次，天然 Sendable 后台求解）

private struct ActionPill: View, Sendable {
    let title: String
    let fill: ComposeColor
    let textColor: ComposeColor
    let border: ComposeColor?
    let action: @MainActor @Sendable () -> Void

    init(
        _ title: String,
        fill: ComposeColor,
        textColor: ComposeColor = 0xFFFFFF,
        border: ComposeColor? = nil,
        action: @escaping @MainActor @Sendable () -> Void
    ) {
        self.title = title
        self.fill = fill
        self.textColor = textColor
        self.border = border
        self.action = action
    }

    var body: some View {
        Text(title, fontSize: 13, maxLines: 1, color: textColor)
            .padding(EdgeInsets(horizontal: 12, vertical: 8))
            .background(fill, cornerRadius: 8, border: border)
            .onTap(action)
    }
}

private struct ReactiveShowcasePageView: View, Sendable {
    let version: Int
    let expanded: Bool
    let tagCount: Int
    let themeIndex: Int
    let showWireframe: Bool
    let onToggleExpand: @MainActor @Sendable () -> Void
    let onAddTag: @MainActor @Sendable () -> Void
    let onRemoveTag: @MainActor @Sendable () -> Void
    let onNextTheme: @MainActor @Sendable () -> Void
    let onBurst: @MainActor @Sendable () -> Void
    let onToggleWireframe: @MainActor @Sendable () -> Void

    private var accentColor: ComposeColor {
        [0x0EA5E9, 0x8B5CF6, 0x10B981][themeIndex % 3]
    }

    private var themeName: String {
        ["晴空蓝", "星云紫", "翡翠绿"][themeIndex % 3]
    }

    var body: some View {
        let palette: [ComposeColor] = [0x3B82F6, 0x8B5CF6, 0x10B981, 0xF59E0B, 0xEC4899, 0x06B6D4]
        VStack(spacing: 14) {
            // 顶部说明卡：强调零 addSubview / 零 viewDidLayoutSubviews
            VStack(spacing: 6) {
                HStack(spacing: 8, alignment: .center) {
                    Text("ComposeHostingController", fontSize: 16, maxLines: 1, color: 0x0F172A)
                    Spacer()
                    Text(themeName, fontSize: 11.5, maxLines: 1, color: 0xFFFFFF)
                        .padding(EdgeInsets(horizontal: 10, vertical: 4))
                        .background(accentColor, cornerRadius: 10)
                }
                Text(
                    "整页零 addSubview、零 viewDidLayoutSubviews、零 applyLayout。按钮通过 .onTap 保持 Sendable，@Observable 状态变更合并后自动在后台 Single-Flight 求解并 Diff 挂载。",
                    fontSize: 13,
                    lineSpacing: 3.5,
                    color: 0x475569
                )
            }
            .padding(14)
            .background(0xFFFFFF, cornerRadius: 14, border: 0xE2E8F0)

            // 交互控制栏（全部由 FlowLayout + .onTap 声明式组合）
            FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                ActionPill(expanded ? "收起说明" : "展开说明", fill: 0xFFFFFF, textColor: 0x0F172A, border: 0xCBD5E1, action: onToggleExpand)
                ActionPill("+ 标签", fill: 0xFFFFFF, textColor: 0x0F172A, border: 0xCBD5E1, action: onAddTag)
                ActionPill("- 标签", fill: 0xFFFFFF, textColor: 0x0F172A, border: 0xCBD5E1, action: onRemoveTag)
                ActionPill("切换主题", fill: 0xFFFFFF, textColor: 0x0F172A, border: 0xCBD5E1, action: onNextTheme)
                ActionPill("连发 20 次变更", fill: accentColor, action: onBurst)
                ActionPill(showWireframe ? "关闭线框" : "线框调试", fill: showWireframe ? 0xEF4444 : 0x334155, action: onToggleWireframe)
            }

            // 动态内容卡片
            VStack(spacing: 12) {
                HStack(spacing: 8, alignment: .center) {
                    Text("状态版本 #\(version)", fontSize: 16, maxLines: 1, color: 0x0F172A)
                    Spacer()
                    Text("后台无锁求解", fontSize: 11.5, maxLines: 1, color: 0xFFFFFF)
                        .padding(EdgeInsets(horizontal: 10, vertical: 4))
                        .background(accentColor, cornerRadius: 12)
                }

                if expanded {
                    Text(
                        "点击「连发 20 次变更」观察右上角指标：20 次连续状态修改会被 Swift Observation + AsyncLayoutScheduler 合并为 1 次后台求解与主线程提交，且标签增删通过 .viewID 复用池精准回收。",
                        fontSize: 13.5,
                        lineSpacing: 4,
                        color: 0x334155
                    )
                }

                FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                    for i in 0..<tagCount {
                        Text("Tag \(i + 1)", fontSize: 12.5, maxLines: 1, color: 0xFFFFFF)
                            .padding(EdgeInsets(horizontal: 12, vertical: 6))
                            .background(palette[(i + themeIndex) % palette.count], cornerRadius: 8)
                            .viewID("tag-\(i)")
                    }
                }
            }
            .padding(16)
            .background(0xFFFFFF, cornerRadius: 14, border: 0xCBD5E1)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 24, trailing: 16))
    }
}

// MARK: - 3. 纯声明式 VC：直接继承 ComposeHostingController，全类不到 35 行

final class ReactiveDemoViewController: ComposeHostingController {
    private let state: ReactiveShowcaseState
    private let metricsBadge = UILabel()

    init() {
        let state = ReactiveShowcaseState()
        self.state = state

        weak var weakSelf: ReactiveDemoViewController?

        super.init(
            scrollable: true,
            reusePool: ViewReusePool(maxPerReuseID: 64),
            onCommit: { metrics in
                weakSelf?.updateCommitMetrics(metrics)
            },
            content: {
                ReactiveShowcasePageView(
                    version: state.mutations,
                    expanded: state.expanded,
                    tagCount: state.tagCount,
                    themeIndex: state.themeIndex,
                    showWireframe: state.showWireframe,
                    onToggleExpand: { state.toggleExpand() },
                    onAddTag: { state.addTag() },
                    onRemoveTag: { state.removeTag() },
                    onNextTheme: { state.nextTheme() },
                    onBurst: { state.triggerBurst() },
                    onToggleWireframe: { state.toggleWireframe() }
                )
            }
        )
        weakSelf = self

        metricsBadge.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        metricsBadge.textColor = uiColor(0x334155)
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: metricsBadge)
    }

    private func updateCommitMetrics(_ metrics: ComposeCommitMetrics) {
        metricsBadge.text = "变更 \(state.mutations) · 提交 \(metrics.commitCount) · 挂载 \(metrics.mountedCount) · 池 \(metrics.poolCount)"
        metricsBadge.sizeToFit()
        applyWireframeBorders(to: mountView, enabled: state.showWireframe)
    }
}
