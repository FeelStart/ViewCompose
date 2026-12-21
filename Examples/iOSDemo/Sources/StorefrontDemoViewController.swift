import Observation
import UIKit
import ViewCompose

// MARK: - 1. 不可变商品模型与响应式状态（Sendable + Observation）

private struct StoreProduct: Sendable {
    let id: Int
    let symbol: String
    let name: String
    let subtitle: String
    let badge: String
    let priceInteger: Int
    let priceFraction: String
    let accent: ComposeColor
}

@MainActor
@Observable
private final class StorefrontState {
    var selectedCategory = 0 // 0: 全部, 1: 精选, 2: 已收藏
    var subscribedPro = false
    var selectedProductID: Int? = 0
    var favoriteIDs: Set<Int> = [0, 2, 5]
    var lastEvent = "点击卡片展开详情，点击内层按钮验证嵌套 .onTap 不串线"

    let products: [StoreProduct] = {
        let specs: [(String, String, String, String, Int, String, ComposeColor)] = [
            ("bolt.shield.fill", "核心布局引擎 Pro", "纯值单遍求解 + 后台无锁 CoreText 排版", "推荐", 199, ".00", 0x2563EB),
            ("square.stack.3d.up.fill", "CALayer 扁平挂载套件", "装饰背景直挂 CALayer，宿主统一 Hit-Test 零多余视图", "轻量", 129, ".90", 0x7C3AED),
            ("eye.fill", "Incremental Mount 视口裁剪", "长滚动页自动按可见区剪枝与复用回收", "省内存", 159, ".00", 0x059669),
            ("textformat.size", "基线与字重排版包", "支持 .firstBaseline 价格对齐与多字重/等宽字族", "排版", 89, ".50", 0xD97706),
            ("arrow.triangle.2.circlepath", "状态跳过与帧合批", "stateKey 跳过冗余重绘 + RunLoop 提交前合批", "120Hz", 249, ".00", 0xE11D48),
        ]
        return (0..<48).map { i in
            let s = specs[i % specs.count]
            return StoreProduct(
                id: i,
                symbol: s.0,
                name: "#\(i + 1) \(s.1)",
                subtitle: s.2,
                badge: s.3,
                priceInteger: s.4 + (i % 4) * 20,
                priceFraction: s.5,
                accent: s.6
            )
        }
    }()

    var visibleProducts: [StoreProduct] {
        switch selectedCategory {
        case 1: return products.filter { $0.id % 2 == 0 }
        case 2: return products.filter { favoriteIDs.contains($0.id) }
        default: return products
        }
    }

    func toggleFavorite(_ id: Int) {
        if favoriteIDs.contains(id) {
            favoriteIDs.remove(id)
            lastEvent = "内层按钮命中：取消收藏 #\(id + 1)"
        } else {
            favoriteIDs.insert(id)
            lastEvent = "内层按钮命中：已收藏 #\(id + 1)"
        }
    }

    func toggleSelect(_ id: Int) {
        selectedProductID = (selectedProductID == id) ? nil : id
        lastEvent = "外层卡片命中：\(selectedProductID == id ? "展开" : "收起") #\(id + 1)"
    }

    func toggleSubscribe() {
        subscribedPro.toggle()
        lastEvent = subscribedPro ? "已开通 ViewCompose Pro" : "已取消订阅"
    }
}

// MARK: - 2. 声明式商品卡片（展示 .firstBaseline / .layoutPriority / Image / Dark Mode / 嵌套 .onTap）

private struct StoreProductCard: View, Sendable {
    let product: StoreProduct
    let isSelected: Bool
    let isFavorite: Bool
    let onSelect: @MainActor @Sendable () -> Void
    let onToggleFavorite: @MainActor @Sendable () -> Void

    var body: some View {
        let cardBorder: ComposeColor = isSelected ? product.accent : .separator
        let iconBg = ComposeColor.dynamic(light: 0xEFF6FF, dark: 0x1E293B)
        let pillBg = isFavorite ? product.accent.opacity(0.14) : ComposeColor.secondarySystemBackground

        VStack(spacing: 10) {
            HStack(spacing: 12, alignment: .top) {
                // SF Symbols 图标 + 纯 CALayer 圆角底板
                ZStack(alignment: .center) {
                    ColorView(iconBg, cornerRadius: 12)
                    Image(
                        systemName: product.symbol,
                        pointSize: 20,
                        weight: .semibold,
                        tint: product.accent,
                        accessibilityLabel: product.name
                    )
                    .size(width: 26, height: 26)
                }
                .size(width: 44, height: 44)

                VStack(spacing: 4) {
                    // .layoutPriority(1) 保护徽章不被长标题挤扁
                    HStack(spacing: 6, alignment: .center) {
                        Text(product.name, fontSize: 15, weight: .semibold, maxLines: 1, color: .label)
                        Text(product.badge, fontSize: 10.5, weight: .bold, maxLines: 1, color: 0xFFFFFF)
                            .padding(EdgeInsets(horizontal: 6, vertical: 2))
                            .background(product.accent, cornerRadius: 5)
                            .layoutPriority(1)
                    }

                    Text(
                        product.subtitle,
                        fontSize: 13,
                        lineSpacing: 2,
                        maxLines: isSelected ? 0 : 1,
                        color: .secondaryLabel
                    )
                }
                .weight(1)
            }

            // 价格行：.firstBaseline 让不同字号文本沿首行基线精准对齐
            HStack(spacing: 2, alignment: .firstBaseline) {
                Text("¥", fontSize: 13, weight: .semibold, color: product.accent)
                Text("\(product.priceInteger)", fontSize: 24, weight: .bold, design: .rounded, color: product.accent)
                Text(product.priceFraction, fontSize: 12.5, weight: .medium, color: product.accent)
                Text(" / 年", fontSize: 11.5, color: .tertiaryLabel)
                Spacer()

                // 内层嵌套 .onTap：宿主逆序命中测试天然优先于外层卡片
                HStack(spacing: 4, alignment: .center) {
                    Image(
                        systemName: isFavorite ? "heart.fill" : "heart",
                        pointSize: 12,
                        weight: .semibold,
                        tint: isFavorite ? product.accent : .secondaryLabel
                    )
                    .size(width: 14, height: 14)
                    Text(
                        isFavorite ? "已收藏" : "收藏",
                        fontSize: 12,
                        weight: .semibold,
                        maxLines: 1,
                        color: isFavorite ? product.accent : .secondaryLabel
                    )
                }
                .padding(EdgeInsets(horizontal: 10, vertical: 6))
                .background(pillBg, cornerRadius: 14, border: isFavorite ? product.accent.opacity(0.4) : .separator)
                .onTap(accessibilityLabel: isFavorite ? "取消收藏" : "收藏", onToggleFavorite)
            }

            if isSelected {
                Text(
                    "本卡片背景走纯 CALayer、点击走宿主统一 Hit-Test，滚动时配合 Incremental Mount 自动裁剪并回收离屏节点。",
                    fontSize: 12.5,
                    lineSpacing: 2.5,
                    color: .secondaryLabel
                )
                .padding(10)
                .background(.secondarySystemBackground, cornerRadius: 8)
            }
        }
        .padding(14)
        .background(.systemBackground, cornerRadius: 14, border: cardBorder, borderWidth: isSelected ? 1.5 : 0.8)
        .onTap(accessibilityLabel: product.name, onSelect)
    }
}

// MARK: - 3. 整页声明式商店视图（暗黑模式自适应 + 48 张卡片长滚动）

private struct StorefrontPageView: View, Sendable {
    let selectedCategory: Int
    let subscribedPro: Bool
    let selectedProductID: Int?
    let favoriteIDs: Set<Int>
    let lastEvent: String
    let products: [StoreProduct]
    let onSelectCategory: @MainActor @Sendable (Int) -> Void
    let onToggleSubscribe: @MainActor @Sendable () -> Void
    let onSelectProduct: @MainActor @Sendable (Int) -> Void
    let onToggleFavorite: @MainActor @Sendable (Int) -> Void

    var body: some View {
        let heroFill = ComposeColor.dynamic(light: 0x0F172A, dark: 0x1E293B)
        let categories = ["全部 (48)", "精选", "已收藏 (\(favoriteIDs.count))"]

        VStack(spacing: 12) {
            // 顶部主推会员卡：展示 .firstBaseline 价格排布 + 语义色 + 纯 CALayer
            VStack(spacing: 10) {
                HStack(spacing: 8, alignment: .center) {
                    Image(systemName: "sparkles", pointSize: 16, weight: .bold, tint: 0xFBBF24)
                        .size(width: 20, height: 20)
                    Text("ViewCompose 架构全家桶", fontSize: 16, weight: .bold, maxLines: 1, color: 0xFFFFFF)
                    Spacer()
                    Text("Dark Mode", fontSize: 10.5, weight: .semibold, maxLines: 1, color: 0x93C5FD)
                        .padding(EdgeInsets(horizontal: 8, vertical: 3))
                        .background(ComposeColor.hex(0x2563EB, alpha: 0.35), cornerRadius: 8)
                        .layoutPriority(1)
                }

                HStack(spacing: 3, alignment: .firstBaseline) {
                    Text("¥", fontSize: 15, weight: .bold, color: 0xFBBF24)
                    Text("299", fontSize: 32, weight: .heavy, design: .rounded, color: 0xFFFFFF)
                    Text(".00", fontSize: 15, weight: .semibold, color: 0xCBD5E1)
                    Text(" / 全年 · 限时 7 折", fontSize: 12, color: 0x94A3B8)
                    Spacer()
                    Text(subscribedPro ? "已开通 ✓" : "立即订阅", fontSize: 12.5, weight: .bold, maxLines: 1, color: 0x0F172A)
                        .padding(EdgeInsets(horizontal: 12, vertical: 7))
                        .background(subscribedPro ? 0x34D399 : 0xFBBF24, cornerRadius: 16)
                        .onTap(accessibilityLabel: "订阅会员", onToggleSubscribe)
                }

                Text(lastEvent, fontSize: 11.5, maxLines: 1, color: 0x93C5FD)
            }
            .padding(16)
            .background(heroFill, cornerRadius: 16)

            // 分类切换分段条
            HStack(spacing: 4, alignment: .center) {
                for (idx, title) in categories.enumerated() {
                    let active = selectedCategory == idx
                    HStack(alignment: .center) {
                        Spacer()
                        Text(title, fontSize: 12.5, weight: active ? .semibold : .regular, maxLines: 1, color: active ? 0xFFFFFF : .secondaryLabel)
                        Spacer()
                    }
                    .padding(EdgeInsets(horizontal: 6, vertical: 7))
                    .background(active ? 0x2563EB : .systemBackground, cornerRadius: 8)
                    .onTap(accessibilityLabel: title) { onSelectCategory(idx) }
                    .weight(1)
                    .viewID("cat-\(idx)")
                }
            }
            .padding(3)
            .background(.secondarySystemBackground, cornerRadius: 10)

            // 48 张商品卡片：开启 incrementalMount 后仅挂载当前视口附近节点
            if products.isEmpty {
                VStack(spacing: 8, alignment: .center) {
                    Image(systemName: "heart.slash", pointSize: 28, weight: .regular, tint: .tertiaryLabel)
                        .size(width: 36, height: 36)
                    Text("暂无收藏商品，点任意卡片右下角收藏试试", fontSize: 13.5, alignment: .center, color: .secondaryLabel)
                }
                .padding(28)
                .background(.systemBackground, cornerRadius: 14, border: .separator)
            } else {
                for product in products {
                    StoreProductCard(
                        product: product,
                        isSelected: selectedProductID == product.id,
                        isFavorite: favoriteIDs.contains(product.id),
                        onSelect: { onSelectProduct(product.id) },
                        onToggleFavorite: { onToggleFavorite(product.id) }
                    )
                    .viewID("prod-\(product.id)")
                }
            }
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 28, trailing: 16))
    }
}

// MARK: - 4. 页面控制器（开启 incrementalMount + 实时展示 UIView vs CALayer 挂载指标）

final class StorefrontDemoViewController: ComposeHostingController {
    private let state: StorefrontState
    private let metricsBadge = UILabel()

    init() {
        let state = StorefrontState()
        self.state = state

        weak var weakSelf: StorefrontDemoViewController?

        super.init(
            scrollable: true,
            incrementalMount: true,
            reusePool: ViewReusePool(maxPerReuseID: 64),
            onCommit: { metrics in
                weakSelf?.updateCommitMetrics(metrics)
            },
            content: {
                StorefrontPageView(
                    selectedCategory: state.selectedCategory,
                    subscribedPro: state.subscribedPro,
                    selectedProductID: state.selectedProductID,
                    favoriteIDs: state.favoriteIDs,
                    lastEvent: state.lastEvent,
                    products: state.visibleProducts,
                    onSelectCategory: { state.selectedCategory = $0 },
                    onToggleSubscribe: { state.toggleSubscribe() },
                    onSelectProduct: { state.toggleSelect($0) },
                    onToggleFavorite: { state.toggleFavorite($0) }
                )
            }
        )
        weakSelf = self

        metricsBadge.font = .monospacedSystemFont(ofSize: 10.5, weight: .medium)
        metricsBadge.textColor = .secondaryLabel
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: metricsBadge)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
    }

    private func updateCommitMetrics(_ metrics: ComposeCommitMetrics) {
        let realViews = mountView.mountedViewCount
        let taps = mountView.tapRegionCount
        metricsBadge.text = "图元:\(metrics.mountedCount) UIView:\(realViews) 点击:\(taps)"
        metricsBadge.sizeToFit()
    }
}
