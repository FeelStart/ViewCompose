import Observation
import UIKit
import ViewCompose

// MARK: - 数据模型（Sendable，可在后台直接构造 View 并求解）

struct FeedItem: Sendable {
    let id: Int
    let author: String
    let isVIP: Bool
    let body: String
    let tag: String
    let accent: ComposeColor
}

// MARK: - 声明式 View（样式 + 内容 + 布局只写一次，支持后台无锁测量）

struct FeedCardView: View, Sendable {
    let item: FeedItem

    var body: some View {
        HStack(spacing: 12, alignment: .top) {
            PlatformView(
                reuseID: "Feed.Avatar",
                measure: FixedSize(width: 40, height: 40),
                make: { () -> UILabel in
                    let label = UILabel()
                    label.textAlignment = .center
                    label.font = .systemFont(ofSize: 13, weight: .bold)
                    label.textColor = .white
                    label.layer.cornerRadius = 20
                    label.clipsToBounds = true
                    return label
                },
                update: { label, _ in
                    label.text = "#\(item.id % 100)"
                    label.backgroundColor = item.accent.uiColor
                }
            )

            VStack(spacing: 6) {
                HStack(spacing: 6, alignment: .center) {
                    Text(item.author, fontSize: 15, weight: .semibold, maxLines: 1, color: 0x0F172A)
                    if item.isVIP {
                        Text("PRO", fontSize: 10, weight: .bold, maxLines: 1, color: 0xFFFFFF)
                            .padding(EdgeInsets(horizontal: 6, vertical: 2))
                            .background(0xF59E0B, cornerRadius: 4)
                    }
                }
                Text(item.body, fontSize: 14, maxLines: 0, color: 0x334155)
                Text(item.tag, fontSize: 11.5, maxLines: 1, color: 0x1D4ED8)
                    .padding(EdgeInsets(horizontal: 8, vertical: 4))
                    .background(0xEFF6FF, cornerRadius: 6)
            }
            .weight(1)
        }
        .padding(12)
        .background(0xFFFFFF, cornerRadius: 12, border: 0xE2E8F0)
        .padding(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
    }
}

// MARK: - 场景 2：ComposeTableView 开箱即用列表（零自定义 Cell、零 DataSource 样板、内置 LRU 预排与锚点防抖）

@MainActor
@Observable
private final class AsyncFeedHUDState {
    var statusText = "ComposeTableView 已就绪：1,000 条异构卡片"
}

final class AsyncFeedDemoViewController: ComposeHostingController, UIScrollViewDelegate {
    private let hudState: AsyncFeedHUDState
    private let tableView: ComposeTableView<FeedItem, Int, FeedCardView>
    private var nextID = 1_000

    init() {
        let hudState = AsyncFeedHUDState()
        let tableView = ComposeTableView<FeedItem, Int, FeedCardView>(
            cacheCapacity: 2048,
            reusePool: ViewReusePool(maxPerReuseID: 64),
            id: { $0.id }
        ) { item in
            FeedCardView(item: item)
        }
        self.hudState = hudState
        self.tableView = tableView

        super.init(
            scrollable: false,
            reusePool: ViewReusePool(maxPerReuseID: 32),
            synchronousContent: {
                VStack(spacing: 0) {
                    HStack(alignment: .center) {
                        Text(hudState.statusText, fontSize: 11.5, maxLines: 1, color: 0x334155)
                            .weight(1)
                    }
                    .padding(EdgeInsets(horizontal: 12, vertical: 7))
                    .background(0xE2E8F0)

                    HostedView(tableView)
                        .weight(1)
                }
            }
        )
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = uiColor(0xF1F5F9)

        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(title: "顶部插入", style: .plain, target: self, action: #selector(insertAtTop)),
            UIBarButtonItem(title: "#500", style: .plain, target: self, action: #selector(jumpToMiddle)),
        ]

        let palette: [ComposeColor] = [0x2563EB, 0x10B981, 0x8B5CF6, 0xF59E0B, 0xEC4899, 0x06B6D4]
        let samples = [
            "FeedCardView 声明一次样式与布局，后台无锁完成 CoreText 排版与高度求解，主线程零重复排版直接挂载。",
            "View 与 LayoutCore 正交分层：几何通道负责算高与相对坐标，MountEngine 负责 ViewID Diff 与跨 Cell 复用。",
            "当列表顶部插入新动态时，ComposeTableView 内置 ScrollAnchorResolver 捕获锚点并补偿 contentOffset.y，确保零跳动。",
            "非 VIP 行的 PRO 徽章会在 Diff 时自动回收到共享 ViewReusePool，供其他 Cell 零分配复用。",
        ]
        let initialItems = (0..<1_000).map { i in
            FeedItem(
                id: i,
                author: "Swift 开发者 #\(i)",
                isVIP: i % 3 == 0,
                body: samples[i % samples.count] + (i % 4 == 0 ? " 支持 Swift 6 严格并发检查与条件 Sendable。" : ""),
                tag: i % 2 == 0 ? "#Swift6" : "#ViewMountEngine",
                accent: palette[i % palette.count]
            )
        }
        tableView.scrollViewDelegate = self
        tableView.setItems(initialItems) { _ in 112 }
        refreshHUD()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        refreshHUD()
    }

    private func refreshHUD() {
        hudState.statusText = "条目: \(tableView.items.count) | LRU 缓存: \(tableView.cachedLayoutCount) | 复用池: \(tableView.reusePool.totalCount)"
    }

    @objc private func insertAtTop() {
        let newItem = FeedItem(
            id: nextID,
            author: "新动态 #\(nextID)",
            isVIP: true,
            body: "通过 ComposeTableView.insertAtTopKeepingAnchor 自动补偿锚点，当前阅读位置保持不动。",
            tag: "#New",
            accent: 0xEF4444
        )
        nextID += 1
        tableView.insertAtTopKeepingAnchor([newItem])
        hudState.statusText = "顶部插入 #\(newItem.id)（锚点补偿完成）| 缓存: \(tableView.cachedLayoutCount)"
    }

    @objc private func jumpToMiddle() {
        guard tableView.items.count > 500 else { return }
        tableView.scrollToRow(at: IndexPath(row: 500, section: 0), at: .top, animated: true)
    }
}
