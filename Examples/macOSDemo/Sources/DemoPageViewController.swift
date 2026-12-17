#if canImport(AppKit)
import AppKit
import ViewCompose

// MARK: - 公共页面基类（完全由 ViewCompose 自身的 VStack + FlowLayout 驱动布局）

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
class DemoPageViewController: NSViewController {
    let statusLabel = NSTextField(labelWithString: "")
    let inspectorLabel = NSTextField(labelWithString: "提示: 移动鼠标到挂载节点上可实时检视 reuseID 与精确 frame")
    let canvas = DemoMountCanvasView()
    private var toolbarViews: [NSView] = []
    private var contentView: NSView { bodyView ?? canvas }
    var bodyView: NSView?
    var showInspectorBar: Bool { true }

    override func loadView() {
        let root = FlippedView()
        root.wantsLayer = true
        root.layer?.backgroundColor = nsColor(0xF8FAFC).cgColor
        self.view = root

        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = nsColor(0x1E293B)

        inspectorLabel.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        inspectorLabel.textColor = nsColor(0x64748B)

        canvas.onHoverChange = { [weak self] node in
            guard let self else { return }
            if let node {
                self.inspectorLabel.stringValue = String(
                    format: "检视: %@  |  origin: (%.1f, %.1f)  |  size: %.1f × %.1f pt",
                    node.label, node.rect.minX, node.rect.minY, node.rect.width, node.rect.height
                )
            } else {
                self.inspectorLabel.stringValue = "提示: 移动鼠标到挂载节点上可实时检视 reuseID 与精确 frame"
            }
        }

        toolbarViews = makeToolbarControls()
        toolbarViews.forEach(root.addSubview)
        root.addSubview(statusLabel)
        if showInspectorBar {
            root.addSubview(inspectorLabel)
        }
        root.addSubview(contentView)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        view.applyLayout {
            VStack(spacing: 10) {
                FlowLayout(horizontalSpacing: 12, verticalSpacing: 8, rowAlignment: .center) {
                    for control in toolbarViews {
                        if control is NSSlider {
                            control.size(width: 150)
                        } else {
                            control
                        }
                    }
                }
                HStack {
                    statusLabel.weight(1)
                }
                if showInspectorBar {
                    HStack {
                        inspectorLabel.weight(1)
                    }
                }
                contentView.weight(1)
            }
            .padding(EdgeInsets(top: 16, leading: 20, bottom: 20, trailing: 20))
        }
    }

    func makeToolbarControls() -> [NSView] { [] }

    func makeSlider(value: Double, min: Double, max: Double, action: Selector) -> NSSlider {
        NSSlider(value: value, minValue: min, maxValue: max, target: self, action: action)
    }

    func makeCheckbox(_ title: String, on: Bool = false, action: Selector) -> NSButton {
        let btn = NSButton(checkboxWithTitle: title, target: self, action: action)
        btn.state = on ? .on : .off
        return btn
    }

    func makeButton(_ title: String, action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    func makeSegment(_ labels: [String], selected: Int = 0, action: Selector) -> NSSegmentedControl {
        let seg = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: self, action: action)
        seg.selectedSegment = selected
        return seg
    }
}
#endif
