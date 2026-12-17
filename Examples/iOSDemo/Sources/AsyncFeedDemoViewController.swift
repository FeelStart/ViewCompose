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
    let accent: UInt32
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
                    label.backgroundColor = uiColor(item.accent)
                }
            )

            VStack(spacing: 6) {
                HStack(spacing: 6, alignment: .center) {
                    Text(item.author, fontSize: 15, maxLines: 1, color: 0x0F172A)
                    if item.isVIP {
                        Text("PRO", fontSize: 10, maxLines: 1, color: 0xFFFFFF)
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

// MARK: - 极简托管 Cell（零子视图属性、零 AutoLayout，完全由 LayoutMountView + 共享 ViewReusePool 驱动）

final class AsyncFeedCell: UITableViewCell {
    static let reuseID = "AsyncFeedCell"

    private let mountView = LayoutMountView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        contentView.addSubview(mountView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        mountView.frame = contentView.bounds
    }

    func render(_ layoutResult: LayoutResult, reusePool: ViewReusePool) {
        mountView.frame = contentView.bounds
        mountView.render(layoutResult, reusePool: reusePool)
    }
}

// MARK: - 场景 2：整页声明式（HUD + HostedView(tableView)）+ 后台异步预排 + 跨 Cell 复用池

@MainActor
@Observable
private final class AsyncFeedHUDState {
    var statusText = "准备后台预排 1,000 条异构卡片..."
}

final class AsyncFeedDemoViewController: ComposeHostingController, UITableViewDataSource, UITableViewDelegate {
    private struct CacheKey: Hashable, Sendable {
        let id: Int
        let width: Int
    }

    private let hudState: AsyncFeedHUDState
    private let tableView: UITableView
    private let resultCache = LayoutResultCache<CacheKey>(capacity: 2048)
    private let cellReusePool = ViewReusePool(maxPerReuseID: 64)
    private var items: [FeedItem] = []
    private var heightIndex = HeightIndex(spacing: 0)
    private var nextID = 1_000
    private var lastWidth: CGFloat = 0
    private var preheatTask: Task<Void, Never>?

    init() {
        let hudState = AsyncFeedHUDState()
        let tableView = UITableView(frame: .zero, style: .plain)
        self.hudState = hudState
        self.tableView = tableView

        var onLayoutReady: (@MainActor () -> Void)?

        super.init(
            scrollable: false,
            reusePool: ViewReusePool(maxPerReuseID: 32),
            onCommit: { _ in
                onLayoutReady?()
            },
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

        onLayoutReady = { [weak self] in
            self?.handleTableWidthIfNeeded()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = uiColor(0xF1F5F9)

        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(title: "顶部插入", style: .plain, target: self, action: #selector(insertAtTop)),
            UIBarButtonItem(title: "#500", style: .plain, target: self, action: #selector(jumpToMiddle)),
        ]

        let palette: [UInt32] = [0x2563EB, 0x10B981, 0x8B5CF6, 0xF59E0B, 0xEC4899, 0x06B6D4]
        let samples = [
            "FeedCardView 声明一次样式与布局，后台无锁完成 CoreText 排版与高度求解，主线程零重复排版直接挂载。",
            "View 与 LayoutCore 正交分层：几何通道负责算高与相对坐标，MountEngine 负责 ViewID Diff 与跨 Cell 复用。",
            "当列表顶部插入新动态时，使用 ScrollAnchorResolver 捕获可视首项锚点并补偿 contentOffset.y，确保阅读位置零跳动。",
            "非 VIP 行的 PRO 徽章会在 Diff 时自动回收到共享 ViewReusePool，供其他 Cell 零分配复用。",
        ]
        items = (0..<1_000).map { i in
            FeedItem(
                id: i,
                author: "Swift 开发者 #\(i)",
                isVIP: i % 3 == 0,
                body: samples[i % samples.count] + (i % 4 == 0 ? " 支持 Swift 6 严格并发检查与条件 Sendable。" : ""),
                tag: i % 2 == 0 ? "#Swift6" : "#ViewMountEngine",
                accent: palette[i % palette.count]
            )
        }
        heightIndex = HeightIndex(heights: Array(repeating: 112, count: items.count), spacing: 0)

        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.register(AsyncFeedCell.self, forCellReuseIdentifier: AsyncFeedCell.reuseID)
        tableView.dataSource = self
        tableView.delegate = self
    }

    deinit {
        preheatTask?.cancel()
    }

    private func handleTableWidthIfNeeded() {
        let width = tableView.bounds.width
        guard width > 0, abs(width - lastWidth) > 0.5 else { return }
        lastWidth = width
        preheatLayouts(forWidth: width)
    }

    private func layoutResult(for index: Int) -> LayoutResult {
        let item = items[index]
        let width = max(240, tableView.bounds.width)
        let key = CacheKey(id: item.id, width: Int(width.rounded()))
        if let hit = resultCache.get(key) {
            return hit
        }
        // 缓存未命中时同步兜底（View.layout 线程无关，零白屏）
        let computed = FeedCardView(item: item).layout(in: .fixed(width: width))
        resultCache.set(computed, for: key)
        heightIndex.update(at: index, height: computed.frame.height)
        return computed
    }

    private func preheatLayouts(forWidth width: CGFloat) {
        preheatTask?.cancel()
        let snapshot = items
        let cache = resultCache
        let intWidth = Int(width.rounded())

        preheatTask = Task.detached(priority: .userInitiated) { [weak self] in
            let start = CFAbsoluteTimeGetCurrent()
            var computedHeights = Array<CGFloat>(repeating: 0, count: snapshot.count)
            for i in snapshot.indices {
                if Task.isCancelled { return }
                let item = snapshot[i]
                let key = CacheKey(id: item.id, width: intWidth)
                let res: LayoutResult
                if let hit = cache.get(key) {
                    res = hit
                } else {
                    res = FeedCardView(item: item).layout(in: .fixed(width: width))
                    cache.set(res, for: key)
                }
                computedHeights[i] = res.frame.height
            }
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.heightIndex = HeightIndex(heights: computedHeights, spacing: 0)
                self.hudState.statusText = String(
                    format: "View 预排 1,000 条: %.1f ms | 缓存: %d | 复用池: %d",
                    elapsedMs, self.resultCache.count, self.cellReusePool.totalCount
                )
                self.tableView.reloadData()
            }
        }
    }

    @objc private func insertAtTop() {
        let currentY = tableView.contentOffset.y
        let anchor = ScrollAnchorResolver.captureAnchor(contentOffsetY: currentY, index: heightIndex) { items[$0].id }

        let newItem = FeedItem(
            id: nextID,
            author: "新动态 #\(nextID)",
            isVIP: true,
            body: "通过顶部插入演示 ScrollAnchorResolver 锚点补偿，当前阅读位置保持不动。",
            tag: "#New",
            accent: 0xEF4444
        )
        nextID += 1
        let width = max(240, tableView.bounds.width)
        let res = FeedCardView(item: newItem).layout(in: .fixed(width: width))
        resultCache.set(res, for: CacheKey(id: newItem.id, width: Int(width.rounded())))
        items.insert(newItem, at: 0)
        heightIndex.insert(res.frame.height, at: 0)
        tableView.reloadData()

        if currentY > 10, let anchor,
           let newY = ScrollAnchorResolver.compensatedOffsetY(for: anchor, newIndex: heightIndex, indexForID: { id in items.firstIndex { $0.id == id } })
        {
            tableView.setContentOffset(CGPoint(x: 0, y: newY), animated: false)
            hudState.statusText = "顶部插入 #\(newItem.id) (+\(Int(res.frame.height))pt)，锚点补偿完成"
        } else {
            hudState.statusText = "顶部插入 #\(newItem.id) (+\(Int(res.frame.height))pt)"
        }
    }

    @objc private func jumpToMiddle() {
        guard items.count > 500 else { return }
        tableView.scrollToRow(at: IndexPath(row: 500, section: 0), at: .top, animated: true)
    }

    // MARK: - UITableViewDataSource / Delegate

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        heightIndex.height(at: indexPath.row)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: AsyncFeedCell.reuseID, for: indexPath) as! AsyncFeedCell
        let result = layoutResult(for: indexPath.row)
        cell.render(result, reusePool: cellReusePool)
        return cell
    }
}
