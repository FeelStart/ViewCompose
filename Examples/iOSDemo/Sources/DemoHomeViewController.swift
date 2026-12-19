import UIKit

/// iOS Demo 首页：列表入口，点击进入不同的演示页面
final class DemoHomeViewController: UITableViewController {
    private struct DemoEntry {
        let title: String
        let subtitle: String
        let systemImage: String
        let tintColor: UIColor
        let makeViewController: @MainActor () -> UIViewController
    }

    private static let cellReuseID = "DemoEntryCell"

    private let entries: [DemoEntry] = [
        DemoEntry(
            title: "综合优势展示（推荐）",
            subtitle: "万级 4 形态异构 Feed、后台预排、跨 Cell 共享复用池、ViewID 原地 Diff 与 B-Tree 锚点防抖",
            systemImage: "sparkles.rectangle.stack",
            tintColor: .systemPurple,
            makeViewController: { ShowcaseFeedViewController() }
        ),
        DemoEntry(
            title: "原生 UIView 融合",
            subtitle: "UIView.applyLayout 零 AutoLayout 编排与条件视图自动显隐",
            systemImage: "rectangle.3.group",
            tintColor: .systemBlue,
            makeViewController: { NativeUIViewDemoViewController() }
        ),
        DemoEntry(
            title: "异步 Feed 列表",
            subtitle: "声明式 View 后台预排、LayoutMountView 与跨 Cell 复用池",
            systemImage: "list.bullet.rectangle",
            tintColor: .systemIndigo,
            makeViewController: { AsyncFeedDemoViewController() }
        ),
        DemoEntry(
            title: "Flow & 瀑布流",
            subtitle: "FlowLayout 流式换行、多列 WaterfallLayout 与 ViewID Diff",
            systemImage: "square.grid.2x2",
            tintColor: .systemTeal,
            makeViewController: { AdvancedDemoViewController() }
        ),
        DemoEntry(
            title: "纯声明式 VC（ComposeHostingController）",
            subtitle: "零 addSubview / 零 viewDidLayoutSubviews，@Observable + .onTap 后台求解与 Diff 挂载",
            systemImage: "bolt.horizontal",
            tintColor: .systemOrange,
            makeViewController: { ReactiveDemoViewController() }
        ),
        DemoEntry(
            title: "关于页面（极简入门）",
            subtitle: "单文件声明式静态/轻交互页面示例：品牌卡片、分组信息行与点击反馈",
            systemImage: "info.circle",
            tintColor: .systemGray,
            makeViewController: { AboutViewController() }
        ),
        DemoEntry(
            title: "商品选购页（新特性综合）",
            subtitle: "CALayer 装饰 + 宿主统一嵌套 .onTap + Incremental Mount + .firstBaseline 价格对齐 + Dark Mode",
            systemImage: "bag.fill",
            tintColor: .systemPink,
            makeViewController: { StorefrontDemoViewController() }
        ),
        DemoEntry(
            title: "富文本与局部点击（RichText）",
            subtitle: "多样式 TextSpan、跨行链接点击、与卡片 .onTap 共存、删除线、maxLines 截断与基线对齐",
            systemImage: "text.badge.star",
            tintColor: .systemBlue,
            makeViewController: { RichTextDemoViewController() }
        ),
    ]

    init() {
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "ViewCompose"
        navigationItem.largeTitleDisplayMode = .automatic
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: Self.cellReuseID)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        entries.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "示例列表"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.cellReuseID, for: indexPath)
        let entry = entries[indexPath.row]

        var content = cell.defaultContentConfiguration()
        content.text = entry.title
        content.textProperties.font = .preferredFont(forTextStyle: .headline)
        content.secondaryText = entry.subtitle
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 2
        content.image = UIImage(systemName: entry.systemImage)
        content.imageProperties.tintColor = entry.tintColor
        content.textToSecondaryTextVerticalPadding = 4
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 12)

        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let entry = entries[indexPath.row]
        let vc = entry.makeViewController()
        vc.title = entry.title
        vc.navigationItem.largeTitleDisplayMode = .never
        navigationController?.pushViewController(vc, animated: true)
    }
}
