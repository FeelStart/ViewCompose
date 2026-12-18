import Observation
import UIKit
import ViewCompose

// MARK: - 1. 页面状态（仅两个轻量交互状态，零 UIKit 依赖）

@MainActor
@Observable
private final class AboutState {
    var copiedRepo = false
    var checkedUpdate = false

    func copyRepoURL() {
        UIPasteboard.general.string = "https://github.com/FeelStart/ViewCompose"
        copiedRepo = true
    }

    func checkUpdate() {
        checkedUpdate = true
    }
}

// MARK: - 2. 可复用信息行与分割线

private struct AboutInfoRow: View, Sendable {
    let title: String
    let value: String
    let valueColor: ComposeColor

    init(_ title: String, value: String, valueColor: ComposeColor = 0x64748B) {
        self.title = title
        self.value = value
        self.valueColor = valueColor
    }

    var body: some View {
        HStack(spacing: 12, alignment: .center) {
            Text(title, fontSize: 14.5, maxLines: 1, color: 0x0F172A)
            Spacer()
            Text(value, fontSize: 14, maxLines: 1, color: valueColor)
        }
        .padding(EdgeInsets(horizontal: 16, vertical: 13))
    }
}

private struct AboutDivider: View, Sendable {
    var body: some View {
        ColorView(0xE2E8F0)
            .size(height: 1)
            .padding(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 0))
    }
}

// MARK: - 3. 关于页面声明式 View（样式 + 内容 + 布局 + 交互写在一起）

private struct AboutPageView: View, Sendable {
    let copiedRepo: Bool
    let checkedUpdate: Bool
    let onCopyRepo: @MainActor @Sendable () -> Void
    let onCheckUpdate: @MainActor @Sendable () -> Void

    var body: some View {
        VStack(spacing: 18) {
            // 顶部品牌区：图标 + 名称 + 版本 + 简介
            HStack {
                Spacer()
                VStack(spacing: 10, alignment: .center) {
                    ZStack(alignment: .center) {
                        ColorView(0x2563EB, cornerRadius: 18)
                        Text("VC", fontSize: 28, maxLines: 1, color: 0xFFFFFF)
                    }
                    .size(width: 72, height: 72)

                    Text("ViewCompose", fontSize: 22, maxLines: 1, color: 0x0F172A)

                    Text("Version 1.0.0 · Swift 6", fontSize: 12, maxLines: 1, color: 0x2563EB)
                        .padding(EdgeInsets(horizontal: 10, vertical: 4))
                        .background(0xDBEAFE, cornerRadius: 10)

                    Text(
                        "极简声明式布局与视图组合引擎，正交分层、后台无锁求解、零 AutoLayout。",
                        fontSize: 13.5,
                        lineSpacing: 3.5,
                        color: 0x64748B
                    )
                }
                Spacer()
            }
            .padding(EdgeInsets(top: 22, leading: 20, bottom: 20, trailing: 20))
            .background(0xFFFFFF, cornerRadius: 16, border: 0xE2E8F0)

            // 项目信息分组卡片
            VStack(spacing: 0) {
                AboutInfoRow("核心模块", value: "LayoutCore + ViewCompose")
                AboutDivider()
                AboutInfoRow("并发模型", value: "Swift 6 Strict Concurrency")
                AboutDivider()
                AboutInfoRow("平台支持", value: "iOS 17+ / macOS 14+")
                AboutDivider()
                AboutInfoRow("开源协议", value: "MIT License")
            }
            .background(0xFFFFFF, cornerRadius: 14, border: 0xE2E8F0)

            // 交互操作分组卡片
            VStack(spacing: 0) {
                AboutInfoRow(
                    "GitHub 仓库",
                    value: copiedRepo ? "已复制链接 ✓" : "点击复制 ›",
                    valueColor: copiedRepo ? 0x059669 : 0x2563EB
                )
                .onTap(onCopyRepo)

                AboutDivider()

                AboutInfoRow(
                    "检查更新",
                    value: checkedUpdate ? "已是最新版本 ✓" : "立即检查 ›",
                    valueColor: checkedUpdate ? 0x059669 : 0x2563EB
                )
                .onTap(onCheckUpdate)
            }
            .background(0xFFFFFF, cornerRadius: 14, border: 0xE2E8F0)

            // 底部版权说明
            HStack {
                Spacer()
                Text(
                    "Built with ViewCompose · 零 addSubview / 零 viewDidLayoutSubviews",
                    fontSize: 11.5,
                    maxLines: 1,
                    color: 0x94A3B8
                )
                Spacer()
            }
            .padding(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
        }
        .padding(EdgeInsets(top: 16, leading: 16, bottom: 28, trailing: 16))
    }
}

// MARK: - 4. 页面控制器：直接继承 ComposeHostingController

final class AboutViewController: ComposeHostingController {
    private let state: AboutState

    init() {
        let state = AboutState()
        self.state = state

        super.init(scrollable: true) {
            AboutPageView(
                copiedRepo: state.copiedRepo,
                checkedUpdate: state.checkedUpdate,
                onCopyRepo: { state.copyRepoURL() },
                onCheckUpdate: { state.checkUpdate() }
            )
        }
    }
}
