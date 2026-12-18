#if canImport(UIKit)
import CoreGraphics
import LayoutCore
import UIKit

// MARK: - 声明式列表通用 Cell（零业务子视图属性、零 AutoLayout）

@MainActor
private final class _ComposeTableCell: UITableViewCell {
    static let reuseID = "ViewCompose.ComposeTableCell"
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

    func render(_ result: LayoutResult, reusePool: ViewReusePool) {
        mountView.frame = CGRect(origin: .zero, size: result.frame.size)
        mountView.render(result, reusePool: reusePool)
    }
}

/// 开箱即用的声明式高性能列表桥接层：
/// 内置通用 `LayoutMountView` Cell、跨 Cell `ViewReusePool`、后台无锁预排 `LayoutResultCache`（LRU）、
/// `HeightIndex` B-Tree 高度索引与 `ScrollAnchorResolver` 锚点防抖。
@MainActor
public final class ComposeTableView<Item: Sendable, ID: Hashable & Sendable, RowView: View & Sendable>: UITableView,
    UITableViewDataSource,
    UITableViewDelegate,
    UITableViewDataSourcePrefetching
{
    private struct CacheKey: Hashable, Sendable {
        let id: ID
        let revision: Int
        let widthBucket: Int
    }

    public let reusePool: ViewReusePool
    private let resultCache: LayoutResultCache<CacheKey>
    public var cachedLayoutCount: Int { resultCache.count }
    public private(set) var items: [Item] = []
    public private(set) var heightIndex = HeightIndex(spacing: 0)
    public var defaultEstimatedHeight: CGFloat = 120
    public var onSelectItem: (@MainActor (Int, Item) -> Void)?

    private let idProvider: @Sendable (Item) -> ID
    private let revisionProvider: @Sendable (Item) -> Int
    private let rowBuilder: @Sendable (Item) -> RowView
    private var lastKnownWidth: CGFloat = 0
    private var preheatTask: Task<Void, Never>?

    public init(
        style: UITableView.Style = .plain,
        cacheCapacity: Int = 512,
        reusePool: ViewReusePool = ViewReusePool(maxPerReuseID: 96),
        id: @escaping @Sendable (Item) -> ID,
        revision: @escaping @Sendable (Item) -> Int = { _ in 0 },
        @ViewBuilder row: @escaping @Sendable (Item) -> RowView
    ) {
        self.reusePool = reusePool
        self.resultCache = LayoutResultCache(capacity: cacheCapacity)
        self.idProvider = id
        self.revisionProvider = revision
        self.rowBuilder = row
        super.init(frame: .zero, style: style)
        backgroundColor = .clear
        separatorStyle = .none
        register(_ComposeTableCell.self, forCellReuseIdentifier: _ComposeTableCell.reuseID)
        dataSource = self
        delegate = self
        prefetchDataSource = self
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        preheatTask?.cancel()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        if width > 0, abs(width - lastKnownWidth) > 0.5 {
            lastKnownWidth = width
            preheatTask?.cancel()
            preheatTask = nil
            resultCache.removeAll()
            reloadData()
            preheat(around: 0, count: 16)
        }
    }

    public func clearLayoutCache() {
        preheatTask?.cancel()
        preheatTask = nil
        resultCache.removeAll()
    }

    /// 全量设置列表数据并重置 B-Tree 高度索引，同时后台预排首屏附近条目。
    public func setItems(_ newItems: [Item], estimatedHeight: ((Item) -> CGFloat)? = nil) {
        preheatTask?.cancel()
        preheatTask = nil
        items = newItems
        let heights = newItems.map { estimatedHeight?($0) ?? defaultEstimatedHeight }
        heightIndex = HeightIndex(heights: heights, spacing: 0)
        reloadData()
        preheat(around: 0, count: 16)
    }

    /// 在顶部插入新条目，并自动通过 `ScrollAnchorResolver` 补偿 `contentOffset.y` 消除视觉跳动。
    public func insertAtTopKeepingAnchor(_ newItems: [Item]) {
        guard !newItems.isEmpty else { return }
        let oldOffsetY = contentOffset.y
        let idProvider = self.idProvider
        let anchor = ScrollAnchorResolver.captureAnchor(
            contentOffsetY: oldOffsetY,
            index: heightIndex
        ) { row in
            idProvider(self.items[row])
        }

        let width = max(240, bounds.width)
        let bucket = widthBucket(for: width)
        for item in newItems.reversed() {
            let result = rowBuilder(item).layout(in: .fixed(width: width))
            let key = CacheKey(id: idProvider(item), revision: revisionProvider(item), widthBucket: bucket)
            resultCache.set(result, for: key)
            items.insert(item, at: 0)
            heightIndex.insert(result.frame.height, at: 0)
        }

        reloadData()
        if oldOffsetY > 10, let anchor,
           let compensated = ScrollAnchorResolver.compensatedOffsetY(
               for: anchor,
               newIndex: heightIndex,
               indexForID: { targetID in self.items.firstIndex { idProvider($0) == targetID } }
           )
        {
            setContentOffset(CGPoint(x: 0, y: compensated), animated: false)
        }
    }

    /// 原地更新指定行数据并通过 `ViewID` Diff 刷新可见 Cell；高度变化时无闪烁同步行高。
    public func updateItem(at index: Int, _ mutate: (inout Item) -> Void) {
        guard items.indices.contains(index) else { return }
        let oldHeight = heightIndex.height(at: index)
        let width = max(240, bounds.width)
        let bucket = widthBucket(for: width)
        let oldKey = CacheKey(id: idProvider(items[index]), revision: revisionProvider(items[index]), widthBucket: bucket)
        mutate(&items[index])
        let newKey = CacheKey(id: idProvider(items[index]), revision: revisionProvider(items[index]), widthBucket: bucket)
        resultCache.remove(oldKey)
        if newKey != oldKey {
            resultCache.remove(newKey)
        }
        let result = resolvedLayout(forRow: index)
        if let cell = cellForRow(at: IndexPath(row: index, section: 0)) as? _ComposeTableCell {
            cell.render(result, reusePool: reusePool)
        }
        if abs(result.frame.height - oldHeight) > 0.5 {
            UIView.performWithoutAnimation {
                beginUpdates()
                endUpdates()
            }
        }
    }

    /// 后台预排指定行附近的 `Sendable` 声明式视图并写入 LRU 缓存。
    public func preheat(around row: Int, count: Int) {
        let width = bounds.width
        guard width > 0, !items.isEmpty else { return }
        let upper = min(items.count, row + count)
        guard row >= 0, row < upper else { return }
        let bucket = widthBucket(for: width)

        var batch: [(CacheKey, RowView)] = []
        for r in row..<upper {
            let item = items[r]
            let key = CacheKey(id: idProvider(item), revision: revisionProvider(item), widthBucket: bucket)
            if resultCache.get(key) == nil {
                batch.append((key, rowBuilder(item)))
            }
        }
        guard !batch.isEmpty else { return }

        preheatTask?.cancel()
        let cache = resultCache
        preheatTask = Task.detached(priority: .userInitiated) { [batch] in
            for (key, rowView) in batch {
                if Task.isCancelled { return }
                let result = rowView.layout(in: .fixed(width: width))
                cache.set(result, for: key)
            }
        }
    }

    private func widthBucket(for width: CGFloat) -> Int {
        Int((width * 2).rounded())
    }

    private func resolvedLayout(forRow row: Int) -> LayoutResult {
        let item = items[row]
        let width = max(240, bounds.width)
        let key = CacheKey(id: idProvider(item), revision: revisionProvider(item), widthBucket: widthBucket(for: width))
        if let cached = resultCache.get(key) {
            if abs(heightIndex.height(at: row) - cached.frame.height) > 0.5 {
                heightIndex.update(at: row, height: cached.frame.height)
            }
            return cached
        }
        let result = rowBuilder(item).layout(in: .fixed(width: width))
        resultCache.set(result, for: key)
        if abs(heightIndex.height(at: row) - result.frame.height) > 0.5 {
            heightIndex.update(at: row, height: result.frame.height)
        }
        return result
    }

    // MARK: - UITableViewDataSource / Delegate / Prefetching

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    public func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        heightIndex.height(at: indexPath.row)
    }

    public func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        resolvedLayout(forRow: indexPath.row).frame.height
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = dequeueReusableCell(
            withIdentifier: _ComposeTableCell.reuseID,
            for: indexPath
        ) as? _ComposeTableCell else {
            return UITableViewCell()
        }
        let result = resolvedLayout(forRow: indexPath.row)
        cell.render(result, reusePool: reusePool)
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard items.indices.contains(indexPath.row) else { return }
        onSelectItem?(indexPath.row, items[indexPath.row])
    }

    public func tableView(_ tableView: UITableView, prefetchRowsAt indexPaths: [IndexPath]) {
        guard let first = indexPaths.map(\.row).min(),
              let last = indexPaths.map(\.row).max() else { return }
        preheat(around: first, count: min(24, last - first + 1))
    }
}
#endif
