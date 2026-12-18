import Observation
import UIKit
import ViewCompose

// MARK: - 1. 不可变业务模型（Sendable，可在后台线程直接构造声明式 View 并求解）

private enum ShowcaseCategory: Int, CaseIterable, Sendable {
    case all = 0
    case article = 1
    case quote = 2
    case metrics = 3
    case gallery = 4

    var title: String {
        switch self {
        case .all: return "全部"
        case .article: return "长文"
        case .quote: return "引用"
        case .metrics: return "指标"
        case .gallery: return "图集"
        }
    }
}

private enum CardArchetype: Int, CaseIterable, Sendable {
    case article = 0
    case quote = 1
    case metrics = 2
    case gallery = 3
}

private struct ShowcaseItem: Sendable {
    let id: Int
    let archetype: CardArchetype
    let author: String
    let handle: String
    let isVIP: Bool
    let badge: String
    let title: String
    let body: String
    let extraDetail: String
    let quoteAuthor: String
    let quoteText: String
    let tags: [String]
    let metrics: [(String, String, ComposeColor)]
    let galleryColors: [(String, CGFloat, ComposeColor)]
    let accent: ComposeColor
    var isExpanded: Bool
    var isLiked: Bool
    var likeCount: Int
    var isBookmarked: Bool
    var revision: Int
}

private enum ShowcaseCardAction: Sendable {
    case toggleExpand(Int)
    case toggleLike(Int)
    case toggleBookmark(Int)
}

private struct CacheKey: Hashable, Sendable {
    let id: Int
    let revision: Int
    let widthBucket: Int
}

// MARK: - 2. 可复用交互按钮（幂等覆盖 onTap，防止跨 Cell 复用串线）

@MainActor
private final class ClosureButton: UIButton {
    var onTap: (@MainActor () -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap() {
        onTap?()
    }
}

// MARK: - 3. 声明式多形态异构卡片（样式 + 内容 + 布局 + 交互只写一次，零 AutoLayout / 零子视图样板）

private struct ActionPillButton: View, Sendable {
    let title: String
    let active: Bool
    let activeColor: UInt32
    let onCreated: @MainActor @Sendable () -> Void
    let onTap: @MainActor @Sendable () -> Void

    var body: some View {
        let displayWidth = max(62, CGFloat(title.count) * 11 + 22)
        PlatformView(
            reuseID: "Showcase.ActionPill",
            measure: FixedSize(width: displayWidth, height: 28),
            make: { () -> ClosureButton in
                onCreated()
                let btn = ClosureButton(type: .system)
                btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
                btn.layer.cornerRadius = 14
                btn.clipsToBounds = true
                return btn
            },
            update: { btn, _ in
                UIView.performWithoutAnimation {
                    btn.setTitle(title, for: .normal)
                    btn.layoutIfNeeded()
                }
                btn.backgroundColor = active ? uiColor(activeColor, alpha: 0.14) : uiColor(0xF1F5F9)
                btn.setTitleColor(active ? uiColor(activeColor) : uiColor(0x475569), for: .normal)
                btn.layer.borderWidth = active ? 1 : 0
                btn.layer.borderColor = active ? uiColor(activeColor, alpha: 0.45).cgColor : nil
                btn.onTap = onTap
            }
        )
    }
}

private struct ShowcaseCardView: View, Sendable {
    let item: ShowcaseItem
    let onViewCreated: @MainActor @Sendable () -> Void
    let onAction: @MainActor @Sendable (ShowcaseCardAction) -> Void

    var body: some View {
        VStack(spacing: 10) {
            // 顶部作者栏：PlatformView 头像 + Text + 条件徽章
            HStack(spacing: 10, alignment: .center) {
                PlatformView(
                    reuseID: "Showcase.Avatar",
                    measure: FixedSize(width: 40, height: 40),
                    make: { () -> UILabel in
                        onViewCreated()
                        let label = UILabel()
                        label.textAlignment = .center
                        label.font = .systemFont(ofSize: 13, weight: .bold)
                        label.textColor = .white
                        label.clipsToBounds = true
                        return label
                    },
                    update: { label, _ in
                        label.text = "#\(item.id % 100)"
                        label.layer.cornerRadius = 20
                        label.backgroundColor = item.accent.uiColor
                    }
                )

                VStack(spacing: 2) {
                    HStack(spacing: 6, alignment: .center) {
                        Text(item.author, fontSize: 15, maxLines: 1, color: 0x0F172A)
                        if item.isVIP {
                            Text("PRO", fontSize: 10, maxLines: 1, color: 0xFFFFFF)
                                .padding(EdgeInsets(top: 2, leading: 5, bottom: 2, trailing: 5))
                                .background(0xF59E0B, cornerRadius: 4)
                        }
                    }
                    Text(item.handle, fontSize: 12, maxLines: 1, color: 0x64748B)
                }
                .weight(1)

                Text(item.badge, fontSize: 11, maxLines: 1, color: item.accent)
                    .padding(EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8))
                    .background(0xF8FAFC, cornerRadius: 10, border: item.accent, borderWidth: 1)
            }

            // 标题（CoreText 后台无锁排版）
            Text(item.title, fontSize: 16, lineSpacing: 2, maxLines: 2, color: 0x0F172A)

            // 异构主体：同一个通用 Cell 承载 4 种完全不同的卡片形态
            switch item.archetype {
            case .article:
                Text(
                    item.isExpanded ? item.body + "\n\n" + item.extraDetail : item.body,
                    fontSize: 14,
                    lineSpacing: 3,
                    maxLines: item.isExpanded ? 0 : 3,
                    color: 0x334155
                )

            case .quote:
                Text(item.body, fontSize: 14, lineSpacing: 3, maxLines: item.isExpanded ? 0 : 2, color: 0x334155)
                HStack(spacing: 10, alignment: .top) {
                    ColorView(item.accent, cornerRadius: 2)
                        .size(width: 4, height: item.isExpanded ? 74 : 48)
                    VStack(spacing: 4) {
                        Text("引用 · \(item.quoteAuthor)", fontSize: 12, maxLines: 1, color: 0x475569)
                        Text(
                            item.isExpanded ? item.quoteText + " " + item.extraDetail : item.quoteText,
                            fontSize: 13,
                            lineSpacing: 2,
                            maxLines: item.isExpanded ? 0 : 2,
                            color: 0x334155
                        )
                    }
                    .weight(1)
                }
                .padding(10)
                .background(0xF1F5F9, cornerRadius: 10, border: 0xE2E8F0, borderWidth: 1)

            case .metrics:
                Text(item.body, fontSize: 13.5, lineSpacing: 2, maxLines: 2, color: 0x334155)
                HStack(spacing: 8, alignment: .top) {
                    for (idx, metric) in item.metrics.enumerated() {
                        VStack(spacing: 4, alignment: .center) {
                            Text(metric.1, fontSize: 15, maxLines: 1, color: metric.2)
                            Text(metric.0, fontSize: 11, maxLines: 1, color: 0x64748B)
                        }
                        .padding(EdgeInsets(top: 10, leading: 6, bottom: 10, trailing: 6))
                        .background(0xF8FAFC, cornerRadius: 10, border: 0xE2E8F0, borderWidth: 1)
                        .weight(1)
                        .viewID("metric-\(idx)")
                    }
                }
                if item.isExpanded {
                    Text(item.extraDetail, fontSize: 13, lineSpacing: 2, color: 0x475569)
                        .padding(10)
                        .background(0xEFF6FF, cornerRadius: 8)
                }

            case .gallery:
                Text(item.body, fontSize: 13.5, lineSpacing: 2, maxLines: 2, color: 0x334155)
                WaterfallLayout(columns: 2, columnSpacing: 8, rowSpacing: 8) {
                    let visibleBlocks = item.isExpanded ? item.galleryColors : Array(item.galleryColors.prefix(2))
                    for (idx, block) in visibleBlocks.enumerated() {
                        ZStack(alignment: .bottomLeading) {
                            ColorView(block.2, cornerRadius: 10, alpha: 0.9)
                                .size(height: block.1)
                            Text(block.0, fontSize: 12, maxLines: 1, color: 0xFFFFFF)
                                .padding(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                                .background(0x0F172A, cornerRadius: 6, alpha: 0.45)
                                .padding(8)
                        }
                        .viewID("gal-\(idx)")
                    }
                }
            }

            // 动态流式标签（FlowLayout + 显式 ViewID 稳定复用）
            FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                for tag in item.tags {
                    Text("#\(tag)", fontSize: 11.5, maxLines: 1, color: 0x475569)
                        .padding(EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8))
                        .background(0xF1F5F9, cornerRadius: 9)
                        .viewID(tag)
                }
            }

            // 细分割线（ColorView）
            ColorView(0xE2E8F0).size(height: 1)

            // 底部交互操作栏（原地 Diff 更新，按钮来自跨 Cell 共享复用池）
            HStack(spacing: 8, alignment: .center) {
                ActionPillButton(
                    title: item.isLiked ? "♥ \(item.likeCount)" : "♡ \(item.likeCount)",
                    active: item.isLiked,
                    activeColor: 0xEF4444,
                    onCreated: onViewCreated,
                    onTap: { onAction(.toggleLike(item.id)) }
                )
                ActionPillButton(
                    title: item.isBookmarked ? "★ 已藏" : "☆ 收藏",
                    active: item.isBookmarked,
                    activeColor: 0xF59E0B,
                    onCreated: onViewCreated,
                    onTap: { onAction(.toggleBookmark(item.id)) }
                )
                Spacer()
                ActionPillButton(
                    title: item.isExpanded ? "收起 ▲" : "展开 ▼",
                    active: item.isExpanded,
                    activeColor: 0x2563EB,
                    onCreated: onViewCreated,
                    onTap: { onAction(.toggleExpand(item.id)) }
                )
            }
        }
        .padding(14)
        .background(0xFFFFFF, cornerRadius: 14, border: 0xE2E8F0, borderWidth: 1)
        .padding(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
    }
}

// MARK: - 4. 页面顶部工具按钮（纯声明式 View + .onTap）

private struct ChromeToolButton: View, Sendable {
    let title: String
    let fill: ComposeColor
    let textColor: ComposeColor
    let action: @MainActor @Sendable () -> Void

    var body: some View {
        Text(title, fontSize: 12, maxLines: 1, color: textColor)
            .padding(EdgeInsets(horizontal: 10, vertical: 6))
            .background(fill, cornerRadius: 8)
            .onTap(action)
    }
}

// MARK: - 5. 唯一通用 Cell（不关心卡片形态，零子视图属性、零 AutoLayout）

private final class ShowcaseMountCell: UITableViewCell {
    static let reuseID = "ShowcaseMountCell"
    let mountView = LayoutMountView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        contentView.addSubview(mountView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        mountView.frame = contentView.bounds
    }

    func render(_ result: LayoutResult, reusePool: ViewReusePool, wireframe: Bool) {
        mountView.frame = CGRect(origin: .zero, size: result.frame.size)
        mountView.render(result, reusePool: reusePool)
        applyWireframeBorders(to: mountView, enabled: wireframe)
    }
}

// MARK: - 6. 旗舰优势综合展示页（整页声明式 HUD/工具栏/列表 + 后台预排 + 跨 Cell 复用池 + B-Tree 锚点防抖）

@MainActor
@Observable
private final class ShowcaseChromeState {
    var selectedCategory: ShowcaseCategory = .all
    var showWireframe = false
    var statsText = "条目:10000 | 缓存命中:100% (0) | 挂载:0.00ms | 复用池:0 | 新建控件:0"
    var eventNote = "点击任意卡片的 点赞/收藏/展开 体验原地 ViewID Diff"
}

final class ShowcaseFeedViewController: ComposeHostingController {
    private let chrome: ShowcaseChromeState
    private let tableView: UITableView

    // 核心引擎组件
    private var allItems: [ShowcaseItem] = []
    private var visibleIndices: [Int] = []
    private var heightIndex = HeightIndex(spacing: 0)
    private let resultCache = LayoutResultCache<CacheKey>(capacity: 600)
    private let cellReusePool = ViewReusePool(maxPerReuseID: 120)

    // 实时遥测状态
    private var nextID = 10_000
    private var createdPlatformViews = 0
    private var cacheHits = 0
    private var cacheMisses = 0
    private var lastMountMs: Double = 0
    private var lastKnownWidth: CGFloat = 0

    init() {
        let chrome = ShowcaseChromeState()
        let tableView = UITableView(frame: .zero, style: .plain)
        self.chrome = chrome
        self.tableView = tableView

        var actions: (
            selectCategory: (@MainActor (ShowcaseCategory) -> Void)?,
            insertTop: (@MainActor () -> Void)?,
            mutateAbove: (@MainActor () -> Void)?,
            jumpMiddle: (@MainActor () -> Void)?,
            toggleWireframe: (@MainActor () -> Void)?,
            onLayoutReady: (@MainActor () -> Void)?
        ) = (nil, nil, nil, nil, nil, nil)

        super.init(
            scrollable: false,
            reusePool: ViewReusePool(maxPerReuseID: 64),
            onCommit: { _ in
                actions.onLayoutReady?()
            },
            synchronousContent: {
                VStack(spacing: 8) {
                    // 顶部实时性能遥测 HUD（View 与 Layout 写在一起）
                    VStack(spacing: 4) {
                        HStack {
                            Text("⚡ ViewCompose 实时性能遥测（10,000 条异构流）", fontSize: 13, maxLines: 1, color: 0xFFFFFF)
                                .weight(1)
                        }
                        HStack {
                            Text(chrome.statsText, fontSize: 11, maxLines: 1, color: 0x93C5FD)
                                .weight(1)
                        }
                        HStack {
                            Text(chrome.eventNote, fontSize: 11, maxLines: 1, color: 0xCBD5E1)
                                .weight(1)
                        }
                    }
                    .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                    .background(0x0F172A, cornerRadius: 12)

                    // 分类筛选栏（声明式分段控件）
                    HStack(spacing: 4, alignment: .center) {
                        for cat in ShowcaseCategory.allCases {
                            let active = chrome.selectedCategory == cat
                            HStack(alignment: .center) {
                                Spacer()
                                Text(cat.title, fontSize: 12, maxLines: 1, color: active ? 0xFFFFFF : 0x475569)
                                Spacer()
                            }
                            .padding(EdgeInsets(horizontal: 6, vertical: 6))
                            .background(active ? 0x2563EB : 0xFFFFFF, cornerRadius: 8)
                            .onTap { actions.selectCategory?(cat) }
                            .weight(1)
                            .viewID("cat-\(cat.rawValue)")
                        }
                    }
                    .padding(3)
                    .background(0xE2E8F0, cornerRadius: 10)

                    // 锚点防抖与线框调试工具栏
                    HStack(spacing: 6, alignment: .center) {
                        ChromeToolButton(title: "+ 顶部插入", fill: 0xDBEAFE, textColor: 0x1D4ED8) {
                            actions.insertTop?()
                        }
                        ChromeToolButton(title: "上方涨高", fill: 0xDBEAFE, textColor: 0x1D4ED8) {
                            actions.mutateAbove?()
                        }
                        ChromeToolButton(title: "跳 #5000", fill: 0xDBEAFE, textColor: 0x1D4ED8) {
                            actions.jumpMiddle?()
                        }
                        Spacer()
                        ChromeToolButton(
                            title: chrome.showWireframe ? "线框: 开" : "线框: 关",
                            fill: chrome.showWireframe ? 0xEF4444 : 0xE2E8F0,
                            textColor: chrome.showWireframe ? 0xFFFFFF : 0x334155
                        ) {
                            actions.toggleWireframe?()
                        }
                    }

                    // 10,000 条异构列表（HostedView 嵌入持久 UITableView）
                    HostedView(tableView)
                        .weight(1)
                }
                .padding(EdgeInsets(top: 8, leading: 12, bottom: 0, trailing: 12))
            }
        )

        actions = (
            selectCategory: { [weak self] cat in self?.selectCategory(cat) },
            insertTop: { [weak self] in self?.insertAtTopKeepingAnchor() },
            mutateAbove: { [weak self] in self?.mutateAboveKeepingAnchor() },
            jumpMiddle: { [weak self] in self?.jumpToMiddle() },
            toggleWireframe: { [weak self] in self?.toggleWireframe() },
            onLayoutReady: { [weak self] in self?.handleTableWidthIfNeeded() }
        )
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = uiColor(0xF1F5F9)
        setupData()
        configureTableView()
        rebuildVisibleProjection()
    }

    private func configureTableView() {
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.register(ShowcaseMountCell.self, forCellReuseIdentifier: ShowcaseMountCell.reuseID)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.prefetchDataSource = self
    }

    private func handleTableWidthIfNeeded() {
        let width = tableView.bounds.width
        guard width > 0, abs(width - lastKnownWidth) > 0.5 else { return }
        lastKnownWidth = width
        resultCache.removeAll()
        tableView.reloadData()
        preheatAround(row: 0, count: 16)
        updateHUD()
    }

    private func setupData() {
        let authors = [
            ("林知行", "@zhixing · iOS 架构师"),
            ("苏晚晴", "@wanqing · 渲染引擎"),
            ("陈思远", "@siyuan · Swift 并发"),
            ("周明轩", "@mingxuan · 移动端性能"),
            ("顾星辰", "@xingchen · 跨平台 UI"),
        ]
        let accents: [ComposeColor] = [0x2563EB, 0x7C3AED, 0x059669, 0xD97706, 0xE11D48]
        let tagPool = ["Swift6", "CoreText", "B-Tree", "ZeroAutoLayout", "ReusePool", "ViewID", "SinglePass", "AsyncLayout"]

        allItems = (0..<10_000).map { i in
            let archetype = CardArchetype(rawValue: i % 4) ?? .article
            let author = authors[i % authors.count]
            let accent = accents[i % accents.count]
            let badge: String = switch archetype {
            case .article: "长文"
            case .quote: "引用"
            case .metrics: "指标"
            case .gallery: "瀑布流"
            }
            let tags = (0..<(2 + i % 3)).map { tagPool[(i + $0 * 2) % tagPool.count] }
            return ShowcaseItem(
                id: i,
                archetype: archetype,
                author: author.0,
                handle: author.1,
                isVIP: i % 3 == 0,
                badge: badge,
                title: makeTitle(for: archetype, index: i),
                body: makeBody(for: archetype, index: i),
                extraDetail: "展开详情 #\(i)：本卡片通过不可变 Sendable View 在后台线程完成 CoreText 排版与单遍约束求解，主线程只执行 O(M) ViewID Diff 与像素对齐回写，容器 HStack / VStack / FlowLayout / WaterfallLayout 均不产生任何多余 UIView。",
                quoteAuthor: authors[(i + 2) % authors.count].0,
                quoteText: "“布局的本质只是 SizeConstraints -> LayoutResult 的纯函数；把 View 与 Layout 正交分层后，后台预排和跨 Cell 复用自然水到渠成。”",
                tags: tags,
                metrics: [
                    ("单遍求解", String(format: "%.2fms", 0.14 + Double(i % 7) * 0.03), 0x2563EB),
                    ("复用命中", "\(92 + i % 8)%", 0x059669),
                    ("B-Tree", "O(log N)", 0x7C3AED),
                ],
                galleryColors: [
                    ("布局树", 76, accent),
                    ("CoreText", 104, accents[(i + 1) % accents.count]),
                    ("Diff 挂载", 88, accents[(i + 2) % accents.count]),
                    ("复用池", 68, accents[(i + 3) % accents.count]),
                ],
                accent: accent,
                isExpanded: false,
                isLiked: i % 5 == 0,
                likeCount: 12 + (i * 7) % 180,
                isBookmarked: i % 7 == 0,
                revision: 0
            )
        }
    }

    private func makeTitle(for archetype: CardArchetype, index: Int) -> String {
        switch archetype {
        case .article:
            return "#\(index) 单一声明式 View 驱动万级异构 Feed 实战"
        case .quote:
            return "#\(index) 为什么 View 与 Layout 应该正交分层？"
        case .metrics:
            return "#\(index) 实测：后台 CoreText 预排与跨 Cell 复用池性能"
        case .gallery:
            return "#\(index) 卡片内嵌 WaterfallLayout + ZStack 视觉混排"
        }
    }

    private func makeBody(for archetype: CardArchetype, index: Int) -> String {
        switch archetype {
        case .article:
            return "整条 Feed 共 10,000 条异构数据，只用 1 个通用 LayoutMountView Cell 承载 4 种截然不同的卡片形态。后台无锁算完尺寸与 CTLine 后，主线程直接挂载并共享同一个 ViewReusePool。"
        case .quote:
            return "传统 UIKit 列表每多一种卡片样式就要多写一个 Cell 子类与一堆约束；而在 ViewCompose 里，只需组合纯值 View。"
        case .metrics:
            return "下方三列等宽 KPI 卡片由 HStack + .weight(1) 单遍算完，零 AutoLayout 约束求解开销。"
        case .gallery:
            return "下方内嵌两列 WaterfallLayout 瀑布流，点击「展开」可动态增减块数并验证 ViewID 精准 Diff。"
        }
    }

    // MARK: - 数据筛选与 HeightIndex 构建

    private func rebuildVisibleProjection() {
        if chrome.selectedCategory == .all {
            visibleIndices = Array(allItems.indices)
        } else {
            let target = CardArchetype(rawValue: chrome.selectedCategory.rawValue - 1) ?? .article
            visibleIndices = allItems.indices.filter { allItems[$0].archetype == target }
        }

        let estimatedHeights = visibleIndices.map { idx -> CGFloat in
            switch allItems[idx].archetype {
            case .article: return 220
            case .quote: return 250
            case .metrics: return 235
            case .gallery: return 295
            }
        }
        heightIndex = HeightIndex(heights: estimatedHeights, spacing: 0)
        tableView.reloadData()
        preheatAround(row: 0, count: 16)
        updateHUD()
    }

    // MARK: - 后台无锁预排（Sendable View -> LayoutResultCache）

    private func makeCardView(for item: ShowcaseItem) -> ShowcaseCardView {
        ShowcaseCardView(
            item: item,
            onViewCreated: { [weak self] in
                self?.createdPlatformViews += 1
            },
            onAction: { [weak self] action in
                self?.handleCardAction(action)
            }
        )
    }

    private func widthBucket(for width: CGFloat) -> Int {
        Int((width * 2).rounded())
    }

    private func preheatAround(row: Int, count: Int) {
        let width = tableView.bounds.width > 0 ? tableView.bounds.width : view.bounds.width
        guard width > 0, !visibleIndices.isEmpty else { return }
        let bucket = widthBucket(for: width)
        let upper = min(visibleIndices.count, row + count)
        guard row < upper else { return }

        var tasks: [(CacheKey, ShowcaseCardView)] = []
        for r in row..<upper {
            let item = allItems[visibleIndices[r]]
            let key = CacheKey(id: item.id, revision: item.revision, widthBucket: bucket)
            if resultCache.get(key) == nil {
                tasks.append((key, makeCardView(for: item)))
            }
        }
        guard !tasks.isEmpty else { return }

        let cache = resultCache
        Task.detached(priority: .userInitiated) { [tasks] in
            for (key, cardView) in tasks {
                let result = cardView.layout(in: .fixed(width: width))
                cache.set(result, for: key)
            }
        }
    }

    private func resolvedLayout(forRow row: Int) -> LayoutResult {
        let item = allItems[visibleIndices[row]]
        let width = max(240, tableView.bounds.width > 0 ? tableView.bounds.width : view.bounds.width)
        let key = CacheKey(id: item.id, revision: item.revision, widthBucket: widthBucket(for: width))

        if let cached = resultCache.get(key) {
            cacheHits += 1
            if abs(heightIndex.height(at: row) - cached.frame.height) > 0.5 {
                heightIndex.update(at: row, height: cached.frame.height)
            }
            return cached
        }

        cacheMisses += 1
        let result = makeCardView(for: item).layout(in: .fixed(width: width))
        resultCache.set(result, for: key)
        if abs(heightIndex.height(at: row) - result.frame.height) > 0.5 {
            heightIndex.update(at: row, height: result.frame.height)
        }
        return result
    }

    // MARK: - 卡片原地交互（ViewID Diff + 局部无闪烁更新）

    private func handleCardAction(_ action: ShowcaseCardAction) {
        let targetID: Int
        let label: String
        switch action {
        case .toggleExpand(let id):
            targetID = id
            label = "展开/收起"
        case .toggleLike(let id):
            targetID = id
            label = "点赞"
        case .toggleBookmark(let id):
            targetID = id
            label = "收藏"
        }

        guard let modelIndex = allItems.firstIndex(where: { $0.id == targetID }) else { return }
        let visibleRow = visibleIndices.firstIndex(of: modelIndex)
        let oldHeight = visibleRow.map { heightIndex.height(at: $0) } ?? 0

        switch action {
        case .toggleExpand:
            allItems[modelIndex].isExpanded.toggle()
        case .toggleLike:
            allItems[modelIndex].isLiked.toggle()
            allItems[modelIndex].likeCount += allItems[modelIndex].isLiked ? 1 : -1
        case .toggleBookmark:
            allItems[modelIndex].isBookmarked.toggle()
        }
        allItems[modelIndex].revision += 1

        guard let row = visibleRow else { return }
        let start = CFAbsoluteTimeGetCurrent()
        let newResult = resolvedLayout(forRow: row)
        let mountStart = CFAbsoluteTimeGetCurrent()
        if let cell = tableView.cellForRow(at: IndexPath(row: row, section: 0)) as? ShowcaseMountCell {
            cell.render(newResult, reusePool: cellReusePool, wireframe: chrome.showWireframe)
        }
        lastMountMs = (CFAbsoluteTimeGetCurrent() - mountStart) * 1000
        let totalMs = (CFAbsoluteTimeGetCurrent() - start) * 1000

        if abs(newResult.frame.height - oldHeight) > 0.5 {
            UIView.performWithoutAnimation {
                tableView.beginUpdates()
                tableView.endUpdates()
            }
        }

        chrome.eventNote = String(
            format: "卡片 #%d %@：ViewID Diff %.2fms（高度 %.0f→%.0fpt）",
            targetID, label, totalMs, oldHeight, newResult.frame.height
        )
        updateHUD()
    }

    // MARK: - 顶部工具栏交互（验证 B-Tree + ScrollAnchorResolver 防跳动）

    private func selectCategory(_ category: ShowcaseCategory) {
        guard chrome.selectedCategory != category else { return }
        chrome.selectedCategory = category
        chrome.eventNote = "筛选「\(category.title)」：共用同一套 ViewReusePool 零重建切换"
        rebuildVisibleProjection()
    }

    private func insertAtTopKeepingAnchor() {
        let oldOffsetY = tableView.contentOffset.y
        let anchor = ScrollAnchorResolver.captureAnchor(
            contentOffsetY: oldOffsetY,
            index: heightIndex
        ) { row in
            allItems[visibleIndices[row]].id
        }

        let insertCount = 3
        let width = max(240, tableView.bounds.width)
        var insertedHeight: CGFloat = 0

        for step in 0..<insertCount {
            let newID = nextID
            nextID += 1
            let archetype: CardArchetype = chrome.selectedCategory == .all
                ? (CardArchetype(rawValue: step % 4) ?? .article)
                : (CardArchetype(rawValue: chrome.selectedCategory.rawValue - 1) ?? .article)

            let item = ShowcaseItem(
                id: newID,
                archetype: archetype,
                author: "实时推送 #\(newID)",
                handle: "@live · 顶部插入验证",
                isVIP: true,
                badge: "新动态",
                title: "顶部插入验证 #\(newID)：视口下方内容纹丝不动",
                body: "在视口上方插入异构卡片后，通过 HeightIndex O(log N) 更新与 ScrollAnchorResolver 计算精确偏移补偿。",
                extraDetail: "展开后的补充说明：所有子视图均直接从跨 Cell 共享的 ViewReusePool 中复用。",
                quoteAuthor: "ViewCompose Engine",
                quoteText: "“顶部刷新不再引起阅读位置跳动，这是长列表体验的核心细节。”",
                tags: ["锚点防抖", "B-Tree", "新插入"],
                metrics: [("插入耗时", "O(log N)", 0x059669), ("补偿精度", "0.0pt", 0x2563EB), ("复用率", "100%", 0x7C3AED)],
                galleryColors: [("实时图1", 72, 0x2563EB), ("实时图2", 90, 0x7C3AED)],
                accent: 0x059669,
                isExpanded: false,
                isLiked: false,
                likeCount: 1,
                isBookmarked: false,
                revision: 0
            )
            allItems.insert(item, at: 0)
            visibleIndices = visibleIndices.map { $0 + 1 }
            visibleIndices.insert(0, at: 0)

            let result = makeCardView(for: item).layout(in: .fixed(width: width))
            let key = CacheKey(id: item.id, revision: item.revision, widthBucket: widthBucket(for: width))
            resultCache.set(result, for: key)
            heightIndex.insert(result.frame.height, at: 0)
            insertedHeight += result.frame.height
        }

        tableView.reloadData()
        if let anchor, oldOffsetY > 10,
           let compensated = ScrollAnchorResolver.compensatedOffsetY(
               for: anchor,
               newIndex: heightIndex,
               indexForID: { targetID in visibleIndices.firstIndex { allItems[$0].id == targetID } }
           )
        {
            tableView.setContentOffset(CGPoint(x: 0, y: compensated), animated: false)
            chrome.eventNote = String(
                format: "顶部插入 3 条（+%.0fpt）：锚点补偿 %.0f → %.0fpt，零跳动",
                insertedHeight, oldOffsetY, compensated
            )
        } else {
            chrome.eventNote = String(format: "顶部插入 3 条（+%.0fpt），向下滚一点再点可体验锚点补偿", insertedHeight)
        }
        updateHUD()
    }

    private func mutateAboveKeepingAnchor() {
        let oldOffsetY = tableView.contentOffset.y
        guard oldOffsetY > 40,
              let anchor = ScrollAnchorResolver.captureAnchor(
                  contentOffsetY: oldOffsetY,
                  index: heightIndex,
                  idForIndex: { allItems[visibleIndices[$0]].id }
              ),
              let anchorRow = visibleIndices.firstIndex(where: { allItems[$0].id == anchor.itemID }),
              anchorRow > 0
        else {
            chrome.eventNote = "请先向下滚动几条，再点「上方涨高」观察锚点防抖补偿"
            updateHUD()
            return
        }

        let targetRow = max(0, anchorRow - 1)
        let modelIndex = visibleIndices[targetRow]
        allItems[modelIndex].isExpanded.toggle()
        allItems[modelIndex].revision += 1

        let oldH = heightIndex.height(at: targetRow)
        let newResult = resolvedLayout(forRow: targetRow)
        let delta = newResult.frame.height - oldH

        tableView.reloadData()
        if let compensated = ScrollAnchorResolver.compensatedOffsetY(
            for: anchor,
            newIndex: heightIndex,
            indexForID: { targetID in visibleIndices.firstIndex { allItems[$0].id == targetID } }
        ) {
            tableView.setContentOffset(CGPoint(x: 0, y: compensated), animated: false)
            chrome.eventNote = String(
                format: "上方 #%d 高度 %+.0fpt：锚点补偿 %.0f → %.0fpt，零跳动",
                allItems[modelIndex].id, delta, oldOffsetY, compensated
            )
        }
        updateHUD()
    }

    private func jumpToMiddle() {
        guard !visibleIndices.isEmpty else { return }
        let targetRow = min(5_000, visibleIndices.count - 1)
        preheatAround(row: targetRow, count: 14)
        tableView.scrollToRow(at: IndexPath(row: targetRow, section: 0), at: .top, animated: true)
        chrome.eventNote = "O(log N) 跳转至 #\(targetRow)（总高 \(Int(heightIndex.totalHeight)) pt）并预排附近 14 条"
        updateHUD()
    }

    private func toggleWireframe() {
        chrome.showWireframe.toggle()
        for case let cell as ShowcaseMountCell in tableView.visibleCells {
            applyWireframeBorders(to: cell.mountView, enabled: chrome.showWireframe)
        }
        chrome.eventNote = chrome.showWireframe
            ? "线框已开：仅叶子与背景有真实 UIView，布局容器零视图开销"
            : "线框已关"
        updateHUD()
    }

    private func updateHUD() {
        let total = cacheHits + cacheMisses
        let hitRate = total > 0 ? Int((Double(cacheHits) / Double(total)) * 100) : 100
        chrome.statsText = String(
            format: "条目:%d | 命中:%d%% (%d) | 挂载:%.2fms | 池:%d | 新建:%d",
            visibleIndices.count, hitRate, resultCache.count, lastMountMs, cellReusePool.totalCount, createdPlatformViews
        )
    }
}

// MARK: - 7. UITableViewDataSource / Delegate / Prefetching

extension ShowcaseFeedViewController: UITableViewDataSource, UITableViewDelegate, UITableViewDataSourcePrefetching {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        visibleIndices.count
    }

    func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        heightIndex.height(at: indexPath.row)
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        resolvedLayout(forRow: indexPath.row).frame.height
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(
            withIdentifier: ShowcaseMountCell.reuseID,
            for: indexPath
        ) as? ShowcaseMountCell else {
            return UITableViewCell()
        }

        let result = resolvedLayout(forRow: indexPath.row)
        let t0 = CFAbsoluteTimeGetCurrent()
        cell.render(result, reusePool: cellReusePool, wireframe: chrome.showWireframe)
        lastMountMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000
        updateHUD()
        return cell
    }

    func tableView(_ tableView: UITableView, prefetchRowsAt indexPaths: [IndexPath]) {
        guard let first = indexPaths.map(\.row).min(),
              let last = indexPaths.map(\.row).max() else { return }
        preheatAround(row: first, count: min(24, last - first + 1))
    }
}
