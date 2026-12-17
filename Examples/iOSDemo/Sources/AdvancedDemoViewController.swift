import ViewCompose
import UIKit

/// 场景 3：FlowLayout 流式换行 & WaterfallLayout 多列瀑布流
final class AdvancedDemoViewController: UIViewController {
    private let modeControl = UISegmentedControl(items: ["FlowLayout", "Waterfall (2列)", "Waterfall (3列)"])
    private let wireframeLabel = UILabel()
    private let wireframeSwitch = UISwitch()
    private let addButton = UIButton(type: .system)
    private let statusLabel = UILabel()
    private let scrollView = UIScrollView()
    private let canvas = IOSCanvasView()

    private var tags: [(String, CGFloat, CGFloat, UInt32)] = [
        ("Swift 6", 76, 30, 0x3B82F6), ("Single-Pass", 104, 36, 0x8B5CF6),
        ("CoreGraphics", 106, 28, 0x10B981), ("Sendable", 84, 34, 0xF59E0B),
        ("B-Tree Index", 106, 30, 0xEF4444), ("ScrollAnchor", 106, 34, 0x06B6D4),
        ("CoreText", 86, 30, 0x6366F1), ("Observation", 100, 32, 0xEC4899),
        ("Pixel Snap", 94, 30, 0x14B8A6), ("LazyList", 82, 34, 0xF97316),
    ]

    private var waterfallItems: [(String, CGFloat, UInt32)] = [
        ("#1 极简内核", 110, 0x3B82F6), ("#2 异步文本", 72, 0x10B981),
        ("#3 B-Tree", 145, 0x8B5CF6), ("#4 锚点防抖", 88, 0xF59E0B),
        ("#5 流式换行", 128, 0xEC4899), ("#6 瀑布流", 64, 0x06B6D4),
        ("#7 响应式", 118, 0xEF4444), ("#8 像素对齐", 94, 0x14B8A6),
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = uiColor(0xF8FAFC)

        modeControl.selectedSegmentIndex = 0
        modeControl.addTarget(self, action: #selector(relayoutCanvas), for: .valueChanged)

        wireframeLabel.text = "线框"
        wireframeLabel.font = .systemFont(ofSize: 13.5, weight: .medium)
        wireframeSwitch.addTarget(self, action: #selector(relayoutCanvas), for: .valueChanged)

        var addConfig = UIButton.Configuration.tinted()
        addConfig.title = "+ 添加"
        addConfig.cornerStyle = .medium
        addButton.configuration = addConfig
        addButton.addTarget(self, action: #selector(addItem), for: .touchUpInside)

        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        statusLabel.textColor = uiColor(0x475569)

        scrollView.alwaysBounceVertical = true
        scrollView.addSubview(canvas)

        for v in [modeControl, wireframeLabel, wireframeSwitch, addButton, statusLabel, scrollView] {
            view.addSubview(v)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaInsets
        view.applyLayout {
            VStack(spacing: 12) {
                HStack {
                    modeControl.weight(1)
                }
                HStack(spacing: 10, alignment: .center) {
                    wireframeLabel
                    wireframeSwitch
                    Spacer()
                    addButton
                }
                HStack {
                    statusLabel.weight(1)
                }
                scrollView.weight(1)
            }
            .padding(EdgeInsets(top: safe.top + 12, leading: safe.left + 16, bottom: safe.bottom + 8, trailing: safe.right + 16))
        }
        relayoutCanvas()
    }

    @objc private func addItem() {
        let palette: [UInt32] = [0x3B82F6, 0x10B981, 0x8B5CF6, 0xF59E0B, 0xEC4899, 0x06B6D4, 0xEF4444]
        if modeControl.selectedSegmentIndex == 0 {
            let idx = tags.count + 1
            tags.append(("Tag #\(idx)", CGFloat(68 + (idx * 19) % 58), CGFloat(28 + (idx % 3) * 5), palette[idx % palette.count]))
        } else {
            let idx = waterfallItems.count + 1
            waterfallItems.append(("#\(idx) 卡片", CGFloat(68 + (idx * 27) % 86), palette[idx % palette.count]))
        }
        relayoutCanvas()
    }

    @objc private func relayoutCanvas() {
        let width = max(240, scrollView.bounds.width)
        canvas.showWireframe = wireframeSwitch.isOn
        let mode = modeControl.selectedSegmentIndex
        let start = CFAbsoluteTimeGetCurrent()

        let result: LayoutResult
        if mode == 0 {
            let layout = DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 14) {
                FlowLayout(horizontalSpacing: 10, verticalSpacing: 10, rowAlignment: .center) {
                    for (title, w, h, hex) in tags {
                        DemoBox(width: w, height: h, title: title, fill: hex, cornerRadius: h / 2)
                    }
                }
                .padding(16)
            }
            result = layout.layout(in: .fixed(width: width))
        } else {
            let cols = mode == 1 ? 2 : 3
            let layout = DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 14) {
                WaterfallLayout(columns: cols, columnSpacing: 10, rowSpacing: 10) {
                    for (title, h, hex) in waterfallItems {
                        DemoBox(height: h, title: title, fill: hex, cornerRadius: 10)
                    }
                }
                .padding(16)
            }
            result = layout.layout(in: .fixed(width: width))
        }

        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000
        let contentHeight = result.frame.height + 24
        canvas.frame = CGRect(x: 0, y: 0, width: width, height: contentHeight)
        canvas.drawOrigin = CGPoint(x: 0, y: 4)
        canvas.layoutResult = result
        scrollView.contentSize = CGSize(width: width, height: contentHeight)

        statusLabel.text = String(
            format: "尺寸: %.0f × %.0f pt  |  元素: %d  |  耗时: %.3f ms",
            result.frame.width, result.frame.height,
            mode == 0 ? tags.count : waterfallItems.count, ms
        )
    }
}
