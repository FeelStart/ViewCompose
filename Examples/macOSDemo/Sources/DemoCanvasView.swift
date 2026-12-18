#if canImport(AppKit)
import AppKit
import CoreGraphics
import ViewCompose

// MARK: - 颜色与线框调试辅助

func nsColor(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

/// 调试线框开关：直接给 LayoutMountView 已挂载的真实 NSView 子视图描边。
@MainActor
func applyWireframeBorders(to container: NSView, enabled: Bool) {
    let debugColor = NSColor.systemRed.withAlphaComponent(0.65).cgColor
    for subview in container.subviews {
        subview.wantsLayer = true
        if enabled {
            subview.layer?.borderColor = debugColor
            subview.layer?.borderWidth = 0.75
        } else if subview.layer?.borderColor == debugColor {
            subview.layer?.borderWidth = 0
            subview.layer?.borderColor = nil
        }
    }
}

// MARK: - 检视信息

struct InspectedNode {
    let label: String
    let rect: CGRect
}

// MARK: - 基于 LayoutMountView 的可视化承载画布

@MainActor
final class DemoMountCanvasView: NSView {
    let mountView = LayoutMountView()
    let reusePool = ViewReusePool(maxPerReuseID: 128)

    var contentInset: CGPoint = CGPoint(x: 20, y: 20) {
        didSet { layoutMountView() }
    }
    var showWireframe: Bool = false {
        didSet {
            applyWireframeBorders(to: mountView, enabled: showWireframe)
            needsDisplay = true
        }
    }
    var guideWidth: CGFloat? = nil {
        didSet { needsDisplay = true }
    }
    var onHoverChange: ((InspectedNode?) -> Void)?
    var onNodeClick: ((CGRect, Int) -> Void)?

    private var latestResult: LayoutResult?
    private var hitNodes: [(label: String, rect: CGRect, index: Int)] = []
    private var hoveredNode: InspectedNode?
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = nsColor(0xF8FAFC).cgColor
        addSubview(mountView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 直接挂载预计算好的 LayoutResult（支持后台线程求解后主线程提交）。
    func render(_ result: LayoutResult, reusePool customPool: ViewReusePool? = nil) {
        latestResult = result
        layoutMountView()
        mountView.render(result, reusePool: customPool ?? reusePool)
        applyWireframeBorders(to: mountView, enabled: showWireframe)
        rebuildHitNodes(from: result)
        needsDisplay = true
    }

    /// 同步计算并挂载声明式 View。
    @discardableResult
    func render<V: View>(_ view: V, in constraints: SizeConstraints, rootID: ViewID = .root) -> LayoutResult {
        let result = view.layout(in: constraints, rootID: rootID)
        render(result)
        return result
    }

    var mountedSubviewCount: Int {
        mountView.subviews.count
    }

    private func layoutMountView() {
        let size = latestResult?.frame.size ?? .zero
        mountView.frame = CGRect(origin: contentInset, size: size)
    }

    private func rebuildHitNodes(from result: LayoutResult) {
        var collected: [(String, CGRect, Int)] = []
        let scale = max(1, window?.backingScaleFactor ?? 2)
        var idx = 0
        result.visitFrames(origin: contentInset, scale: scale) { rect, payload in
            if let spec = payload as? MountSpec {
                collected.append((spec.reuseID ?? "Hosted", rect, idx))
                idx += 1
            }
        }
        hitNodes = collected
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let hit = hitNodes.last { $0.rect.contains(pt) }
        let next = hit.map { InspectedNode(label: $0.label, rect: $0.rect) }
        if next?.rect != hoveredNode?.rect || next?.label != hoveredNode?.label {
            hoveredNode = next
            onHoverChange?(next)
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredNode != nil {
            hoveredNode = nil
            onHoverChange?(nil)
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if let hit = hitNodes.last(where: { $0.rect.contains(pt) }) {
            onNodeClick?(hit.rect, hit.index)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // 绘制轻量约束宽度参考线
        if let guideWidth, guideWidth.isFinite {
            let x = contentInset.x + guideWidth
            ctx.saveGState()
            ctx.setStrokeColor(nsColor(0x94A3B8, alpha: 0.7).cgColor)
            ctx.setLineWidth(1)
            ctx.setLineDash(phase: 0, lengths: [4, 4])
            ctx.move(to: CGPoint(x: x, y: 8))
            ctx.addLine(to: CGPoint(x: x, y: bounds.height - 8))
            ctx.strokePath()
            ctx.restoreGState()
        }
    }
}
#endif
