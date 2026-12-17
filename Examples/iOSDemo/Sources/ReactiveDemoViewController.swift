import ViewCompose
import Observation
import UIKit

@MainActor
@Observable
final class IOSReactiveState {
    var expanded: Bool = false
    var tagCount: Int = 4
    var mutations: Int = 0
}

/// 场景 4：Observation 响应式 + AsyncReactiveLayoutDriver 后台 Single-Flight 求解
final class ReactiveDemoViewController: UIViewController {
    private let state = IOSReactiveState()
    private var asyncDriver: AsyncReactiveLayoutDriver?
    private var commitCount = 0
    private var lastWidth: CGFloat = 0

    private let expandLabel = UILabel()
    private let expandSwitch = UISwitch()
    private let addButton = UIButton(type: .system)
    private let burstButton = UIButton(type: .system)
    private let statusLabel = UILabel()
    private let canvas = IOSCanvasView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = uiColor(0xF8FAFC)

        expandLabel.text = "展开详情"
        expandLabel.font = .systemFont(ofSize: 14, weight: .medium)
        expandSwitch.addTarget(self, action: #selector(toggleExpand), for: .valueChanged)

        var addConfig = UIButton.Configuration.tinted()
        addConfig.title = "+ 标签"
        addButton.configuration = addConfig
        addButton.addTarget(self, action: #selector(addTag), for: .touchUpInside)

        var burstConfig = UIButton.Configuration.filled()
        burstConfig.title = "连发 20 次变更"
        burstConfig.baseBackgroundColor = uiColor(0x0EA5E9)
        burstButton.configuration = burstConfig
        burstButton.addTarget(self, action: #selector(triggerBurst), for: .touchUpInside)

        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = uiColor(0x334155)
        statusLabel.numberOfLines = 0

        for v in [expandLabel, expandSwitch, addButton, burstButton, statusLabel, canvas] {
            view.addSubview(v)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaInsets
        view.applyLayout {
            VStack(spacing: 12) {
                HStack(spacing: 10, alignment: .center) {
                    expandLabel
                    expandSwitch
                    Spacer()
                    addButton
                    burstButton
                }
                HStack {
                    statusLabel.weight(1)
                }
                canvas.weight(1)
            }
            .padding(EdgeInsets(top: safe.top + 12, leading: safe.left + 16, bottom: safe.bottom + 12, trailing: safe.right + 16))
        }

        let width = max(240, canvas.bounds.width)
        if asyncDriver == nil {
            lastWidth = width
            setupDriver(width: width)
        } else if abs(width - lastWidth) > 0.5 {
            lastWidth = width
            asyncDriver?.update(constraints: .fixed(width: width))
        }
    }

    private func setupDriver(width: CGFloat) {
        let state = self.state
        asyncDriver = AsyncReactiveLayoutDriver(constraints: .fixed(width: width)) {
            let expanded = state.expanded
            let count = state.tagCount
            let version = state.mutations
            let palette: [UInt32] = [0x3B82F6, 0x8B5CF6, 0x10B981, 0xF59E0B, 0xEC4899]

            DemoCard(fill: 0xFFFFFF, border: 0xCBD5E1, cornerRadius: 14) {
                VStack(spacing: 12) {
                    HStack(spacing: 8, alignment: .center) {
                        DemoText("状态变更 #\(version)", fontSize: 16, maxLines: 1)
                        Spacer()
                        DemoBox(width: 74, height: 24, title: "后台求解", fill: 0x0EA5E9, cornerRadius: 12)
                    }
            if expanded {
                        DemoText(
                            "由 Swift Observation 自动追踪 @Observable 状态变化，主线程仅构造不可变 Sendable 快照，布局计算在后台无锁执行并自动取消过期任务。",
                            fontSize: 13.5, lineSpacing: 4, color: 0x475569
                        )
                    }
                    FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                        for i in 0..<count {
                            DemoBox(width: CGFloat(66 + (i % 3) * 18), height: 28, title: "Tag \(i + 1)", fill: palette[i % palette.count], cornerRadius: 8)
                        }
                    }
                }
                .padding(16)
            }
        } onUpdate: { [weak self] result in
            guard let self else { return }
            self.commitCount += 1
            self.canvas.drawOrigin = CGPoint(x: 0, y: 4)
            self.canvas.layoutResult = result
            self.statusLabel.text = String(
                format: "状态变更: %d 次  |  后台提交: %d 次  |  尺寸: %.0f × %.0f pt",
                self.state.mutations, self.commitCount, result.frame.width, result.frame.height
            )
        }
    }

    @objc private func toggleExpand() {
        state.expanded = expandSwitch.isOn
        state.mutations += 1
    }

    @objc private func addTag() {
        state.tagCount = (state.tagCount % 12) + 1
        state.mutations += 1
    }

    @objc private func triggerBurst() {
        for i in 0..<20 {
            state.mutations += 1
            state.tagCount = ((state.tagCount + i) % 10) + 2
        }
        state.expanded.toggle()
        expandSwitch.setOn(state.expanded, animated: true)
    }
}
