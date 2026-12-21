import Observation
import UIKit
import ViewCompose

// MARK: - 1. 页面状态（纯 Swift Observation，零 UIKit 控件样板）

@MainActor
@Observable
private final class RichTextDemoState {
    var lastEvent = "按住下方任意链接体验跨行联动高亮与淡出动效，或点击卡片正文/空白对比外层命中"
    var eventCount = 0
    var isTermsExpanded = false
    var quoteAlignmentIndex = 0 // 0: leading, 1: center, 2: trailing
    var highlightPresetIndex = 0 // 0: 自动随字色, 1: 暖橙高亮, 2: 深色高对比, 3: 胶囊大圆角
    var likedPost = false
    var agreedTerms = true

    var quoteAlignment: TextAlignment {
        switch quoteAlignmentIndex {
        case 1: return .center
        case 2: return .trailing
        default: return .leading
        }
    }

    var quoteAlignmentName: String {
        switch quoteAlignmentIndex {
        case 1: return "居中"
        case 2: return "右对齐"
        default: return "左对齐"
        }
    }

    var highlightPresetName: String {
        switch highlightPresetIndex {
        case 1: return "暖橙统一高亮"
        case 2: return "深浅高对比高亮"
        case 3: return "胶囊大圆角(8pt)"
        default: return "自动按链接字色派生"
        }
    }

    var linkHighlightColor: ComposeColor? {
        switch highlightPresetIndex {
        case 1:
            return ComposeColor.hex(0xF59E0B, alpha: 0.28)
        case 2:
            return ComposeColor.dynamic(
                light: .hex(0x1E293B, alpha: 0.20),
                dark: .hex(0x93C5FD, alpha: 0.32)
            )
        case 3:
            return ComposeColor.hex(0x7C3AED, alpha: 0.22)
        default:
            return nil
        }
    }

    var linkHighlightCornerRadius: CGFloat {
        highlightPresetIndex == 3 ? 8 : 4
    }

    var linkHighlightOutsets: EdgeInsets {
        highlightPresetIndex == 3
            ? EdgeInsets(horizontal: 4, vertical: 2)
            : EdgeInsets(horizontal: 2, vertical: 1)
    }

    func record(_ message: String) {
        eventCount += 1
        lastEvent = "#\(eventCount) \(message)"
    }

    func reset() {
        eventCount = 0
        isTermsExpanded = false
        quoteAlignmentIndex = 0
        highlightPresetIndex = 0
        likedPost = false
        agreedTerms = true
        lastEvent = "已重置状态，按住链接体验跨行联动高亮与淡出"
    }
}

// MARK: - 2. 通用小组件

private struct DemoChipButton: View, Sendable {
    let title: String
    let isSelected: Bool
    let accent: ComposeColor
    let action: @MainActor @Sendable () -> Void

    var body: some View {
        Text(
            title,
            fontSize: 12,
            weight: isSelected ? .semibold : .medium,
            color: isSelected ? 0xFFFFFF : .label
        )
        .padding(EdgeInsets(horizontal: 10, vertical: 6))
        .background(
            isSelected ? accent : .secondarySystemBackground,
            cornerRadius: 14,
            border: isSelected ? nil : .separator
        )
        .onTap(accessibilityLabel: title, action)
    }
}

// MARK: - 3. 声明式富文本演示页面（纯 Sendable，后台 CoreText 排版 + 主线程零额外链接控件挂载）

private struct RichTextDemoPageView: View, Sendable {
    let lastEvent: String
    let isTermsExpanded: Bool
    let quoteAlignment: TextAlignment
    let quoteAlignmentIndex: Int
    let highlightPresetIndex: Int
    let linkHighlightColor: ComposeColor?
    let linkHighlightCornerRadius: CGFloat
    let linkHighlightOutsets: EdgeInsets
    let likedPost: Bool
    let agreedTerms: Bool

    let onLinkTap: @MainActor @Sendable (String) -> Void
    let onCardTap: @MainActor @Sendable (String) -> Void
    let onToggleTerms: @MainActor @Sendable () -> Void
    let onToggleLike: @MainActor @Sendable () -> Void
    let onToggleAgree: @MainActor @Sendable () -> Void
    let onSelectAlignment: @MainActor @Sendable (Int) -> Void
    let onSelectHighlightPreset: @MainActor @Sendable (Int) -> Void
    let onReset: @MainActor @Sendable () -> Void

    var body: some View {
        VStack(spacing: 14, alignment: .fill) {
            // 1. 顶部事件回显条 + 高亮样式切换
            VStack(spacing: 10, alignment: .fill) {
                HStack(spacing: 8, alignment: .center) {
                    Image(systemName: "hand.tap.fill", pointSize: 15, weight: .semibold, tint: 0x2563EB)
                        .size(width: 20, height: 20)
                    Text("命中 & 高亮反馈（零额外链接 UIButton）", fontSize: 14, weight: .semibold, color: .label)
                        .layoutPriority(1)
                    Spacer()
                    DemoChipButton(title: "重置", isSelected: false, accent: 0x2563EB, action: onReset)
                }
                Text(lastEvent, fontSize: 13, lineSpacing: 3, color: .secondaryLabel)

                HStack(spacing: 6, alignment: .center) {
                    Text("高亮样式", fontSize: 12, weight: .medium, color: .secondaryLabel)
                    Spacer()
                    DemoChipButton(title: "自动", isSelected: highlightPresetIndex == 0, accent: 0x2563EB) {
                        onSelectHighlightPreset(0)
                    }
                    DemoChipButton(title: "暖橙", isSelected: highlightPresetIndex == 1, accent: 0xD97706) {
                        onSelectHighlightPreset(1)
                    }
                    DemoChipButton(title: "高对比", isSelected: highlightPresetIndex == 2, accent: 0x334155) {
                        onSelectHighlightPreset(2)
                    }
                    DemoChipButton(title: "胶囊", isSelected: highlightPresetIndex == 3, accent: 0x7C3AED) {
                        onSelectHighlightPreset(3)
                    }
                }
            }
            .padding(14)
            .background(.systemBackground, cornerRadius: 14, border: .separator)

            // 2. 社交动态卡片：跨行链接联动高亮 + 多样式片段 + 与外层卡片 .onTap 共存
            VStack(spacing: 10, alignment: .fill) {
                HStack(spacing: 10, alignment: .center) {
                    ZStack(alignment: .center) {
                        ColorView(0x2563EB, cornerRadius: 18)
                            .size(width: 36, height: 36)
                        Text("VC", fontSize: 14, weight: .bold, color: 0xFFFFFF)
                    }
                    VStack(spacing: 2, alignment: .leading) {
                        Text("ViewCompose 工程周报", fontSize: 15, weight: .semibold, color: .label)
                        Text("按住跨行绿色话题看整段多行同步高亮，点空白触发外层卡片", fontSize: 12, color: .secondaryLabel)
                    }
                    .weight(1)
                    DemoChipButton(
                        title: likedPost ? "已赞 ♥" : "点赞",
                        isSelected: likedPost,
                        accent: 0xEF4444,
                        action: onToggleLike
                    )
                }

                RichText(
                    defaultFontSize: 15,
                    lineSpacing: 5,
                    linkHighlightColor: linkHighlightColor,
                    linkHighlightCornerRadius: linkHighlightCornerRadius,
                    linkHighlightOutsets: linkHighlightOutsets,
                    onLinkTap: onLinkTap
                ) {
                    TextSpan.badge("置顶", backgroundColor: 0xEF4444, link: "badge:pinned")
                    TextSpan.icon(systemName: "sparkles", pointSize: 13, tint: 0xF59E0B)
                    TextSpan(" 新版本已原生内置 ")
                    TextSpan("RichText", weight: .semibold, design: .monospaced, color: 0x7C3AED)
                    TextSpan(" 与 ")
                    TextSpan.link(
                        "@ViewCompose",
                        target: "user:@ViewCompose",
                        weight: .semibold,
                        color: 0x2563EB,
                        highlightColor: 0x2563EB,
                        highlightedTextColor: 0xFFFFFF
                    )
                    TextSpan("（按住体验蓝底白字反色）。支持跨行超长话题整段联动高亮，例如 ")
                    TextSpan.link(
                        "#Swift6严格并发与CoreText后台预排版跨行链接联动高亮演示#",
                        target: "topic:Swift6CoreText",
                        weight: .medium,
                        color: 0x059669,
                        highlightColor: ComposeColor.hex(0x059669, alpha: 0.24)
                    )
                    TextSpan("，以及带下划线的仓库地址 ")
                    TextSpan.link(
                        "https://github.com/FeelStart/ViewCompose",
                        target: "url:github",
                        color: 0x2563EB,
                        underline: true
                    )
                    TextSpan("。整段图文混排只挂载 1 个绘图视图。")
                }
            }
            .padding(14)
            .background(.systemBackground, cornerRadius: 14, border: .separator)
            .onTap(
                highlightColor: ComposeColor.dynamic(
                    light: .hex(0x2563EB, alpha: 0.08),
                    dark: .hex(0x60A5FA, alpha: 0.14)
                ),
                accessibilityLabel: "社交动态卡片"
            ) {
                onCardTap("外层社交动态卡片（非链接区域穿透）")
            }
            .onLongPress {
                onCardTap("长按社交动态卡片（可弹出操作菜单）")
            }

            // 3. 混排价格基线对齐（HStack .firstBaseline + 删除线 + 局部链接）
            VStack(spacing: 10, alignment: .fill) {
                Text("基线对齐 & 删除线（HStack .firstBaseline）", fontSize: 13, weight: .semibold, color: .secondaryLabel)
                HStack(spacing: 8, alignment: .firstBaseline) {
                    RichText(defaultFontSize: 16, onLinkTap: onLinkTap) {
                        TextSpan("¥", fontSize: 15, weight: .semibold, color: 0xEF4444)
                        TextSpan("99", fontSize: 30, weight: .bold, color: 0xEF4444)
                        TextSpan(".00 ", fontSize: 16, weight: .semibold, color: 0xEF4444)
                        TextSpan("¥299.00", fontSize: 14, color: .tertiaryLabel, strikethrough: true)
                    }
                    Text("专业版年付", fontSize: 13, color: .secondaryLabel)
                    Spacer()
                    RichText(
                        defaultFontSize: 13,
                        linkHighlightColor: linkHighlightColor,
                        linkHighlightCornerRadius: linkHighlightCornerRadius,
                        linkHighlightOutsets: linkHighlightOutsets,
                        onLinkTap: onLinkTap
                    ) {
                        TextSpan.link("权益说明 ›", target: "plan:details", weight: .medium, color: 0x2563EB)
                    }
                }
            }
            .padding(14)
            .background(.systemBackground, cornerRadius: 14, border: .separator)

            // 4. 协议条款：maxLines 省略号截断 + 动态展开/收起
            VStack(spacing: 10, alignment: .fill) {
                HStack(spacing: 8, alignment: .center) {
                    Image(
                        systemName: agreedTerms ? "checkmark.circle.fill" : "circle",
                        pointSize: 18,
                        weight: .semibold,
                        tint: agreedTerms ? 0x10B981 : .tertiaryLabel
                    )
                    .size(width: 22, height: 22)
                    .onTap(accessibilityLabel: "同意协议", onToggleAgree)
                    Text("服务协议与隐私提示（maxLines 动态截断）", fontSize: 14, weight: .semibold, color: .label)
                        .weight(1)
                    DemoChipButton(
                        title: isTermsExpanded ? "收起" : "展开全文",
                        isSelected: isTermsExpanded,
                        accent: 0x2563EB,
                        action: onToggleTerms
                    )
                }

                RichText(
                    defaultFontSize: 14,
                    defaultColor: .secondaryLabel,
                    lineSpacing: 4,
                    maxLines: isTermsExpanded ? 0 : 2,
                    linkHighlightColor: linkHighlightColor,
                    linkHighlightCornerRadius: linkHighlightCornerRadius,
                    linkHighlightOutsets: linkHighlightOutsets,
                    onLinkTap: { target in
                        if target == "terms:expand" {
                            onToggleTerms()
                        } else {
                            onLinkTap(target)
                        }
                    }
                ) {
                    TextSpan("继续使用即表示你已阅读并同意 ")
                    TextSpan.link("《ViewCompose 用户服务协议》", target: "legal:terms", weight: .medium, underline: true)
                    TextSpan(" 与 ")
                    TextSpan.link("《隐私保护政策》", target: "legal:privacy", weight: .medium, underline: true)
                    TextSpan("。富文本排版产物会在后台线程按 ")
                    TextSpan("RichTextSpec", design: .monospaced, color: .label)
                    TextSpan(" 缓存至 O(1) LRU，主线程切换深浅色或展开收起时无需创建额外链接控件。")
                }
                .expandToken("展开全文", target: "terms:expand")
                .onLinkLongPress { target in
                    onCardTap("长按富文本链接（可复制/弹出菜单）：\(target)")
                }
            }
            .padding(14)
            .background(.systemBackground, cornerRadius: 14, border: .separator)

            // 5. 对齐方式与字体族展示（leading / center / trailing）
            VStack(spacing: 10, alignment: .fill) {
                HStack(spacing: 6, alignment: .center) {
                    Text("对齐与字族", fontSize: 14, weight: .semibold, color: .label)
                    Spacer()
                    DemoChipButton(title: "左", isSelected: quoteAlignmentIndex == 0, accent: 0x7C3AED) { onSelectAlignment(0) }
                    DemoChipButton(title: "中", isSelected: quoteAlignmentIndex == 1, accent: 0x7C3AED) { onSelectAlignment(1) }
                    DemoChipButton(title: "右", isSelected: quoteAlignmentIndex == 2, accent: 0x7C3AED) { onSelectAlignment(2) }
                }

                RichText(
                    defaultFontSize: 15,
                    defaultDesign: .serif,
                    alignment: quoteAlignment,
                    lineSpacing: 5,
                    linkHighlightColor: linkHighlightColor,
                    linkHighlightCornerRadius: linkHighlightCornerRadius,
                    linkHighlightOutsets: linkHighlightOutsets,
                    onLinkTap: onLinkTap
                ) {
                    TextSpan("“简单不是删减功能，而是把 ", color: .secondaryLabel)
                    TextSpan("几何求解", weight: .bold, color: .label)
                    TextSpan("、", color: .secondaryLabel)
                    TextSpan("视图挂载", weight: .bold, color: .label)
                    TextSpan(" 与 ", color: .secondaryLabel)
                    TextSpan.link("交互命中", target: "quote:hittest", weight: .semibold, color: 0x7C3AED, underline: true)
                    TextSpan(" 正交解耦。”", color: .secondaryLabel)
                }
                .padding(12)
                .background(.secondarySystemBackground, cornerRadius: 10)
            }
            .padding(14)
            .background(.systemBackground, cornerRadius: 14, border: .separator)
        }
        .padding(16)
    }
}

// MARK: - 4. 纯声明式 ViewController（继承 ComposeHostingController，零 addSubview / 零 layoutSubviews）

final class RichTextDemoViewController: ComposeHostingController {
    private let state: RichTextDemoState
    private let metricsBadge = UILabel()

    init() {
        let state = RichTextDemoState()
        self.state = state

        weak var weakSelf: RichTextDemoViewController?
        super.init(
            scrollable: true,
            onCommit: { metrics in
                weakSelf?.updateMetricsBadge(metrics)
            }
        ) {
            RichTextDemoPageView(
                lastEvent: state.lastEvent,
                isTermsExpanded: state.isTermsExpanded,
                quoteAlignment: state.quoteAlignment,
                quoteAlignmentIndex: state.quoteAlignmentIndex,
                highlightPresetIndex: state.highlightPresetIndex,
                linkHighlightColor: state.linkHighlightColor,
                linkHighlightCornerRadius: state.linkHighlightCornerRadius,
                linkHighlightOutsets: state.linkHighlightOutsets,
                likedPost: state.likedPost,
                agreedTerms: state.agreedTerms,
                onLinkTap: { target in
                    state.record("命中富文本链接：\(target)")
                },
                onCardTap: { cardName in
                    state.record("命中 \(cardName)")
                },
                onToggleTerms: {
                    state.isTermsExpanded.toggle()
                    state.record(state.isTermsExpanded ? "展开协议全文（maxLines = 0）" : "折叠协议文本（maxLines = 2）")
                },
                onToggleLike: {
                    state.likedPost.toggle()
                    state.record(state.likedPost ? "已点赞动态" : "已取消点赞")
                },
                onToggleAgree: {
                    state.agreedTerms.toggle()
                    state.record(state.agreedTerms ? "已勾选同意协议" : "已取消勾选协议")
                },
                onSelectAlignment: { idx in
                    state.quoteAlignmentIndex = idx
                    state.record("切换引用对齐：\(state.quoteAlignmentName)")
                },
                onSelectHighlightPreset: { idx in
                    state.highlightPresetIndex = idx
                    state.record("切换链接高亮：\(state.highlightPresetName)")
                },
                onReset: {
                    state.reset()
                }
            )
        }
        weakSelf = self
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground

        metricsBadge.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        metricsBadge.textColor = .secondaryLabel
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: metricsBadge)
    }

    private func updateMetricsBadge(_ metrics: ComposeCommitMetrics) {
        metricsBadge.text = "Views:\(mountView.mountedViewCount) Taps:\(mountView.tapRegionCount)"
        metricsBadge.sizeToFit()
    }
}
