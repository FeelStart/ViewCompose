#if canImport(AppKit)
import AppKit
import CoreGraphics
import ViewCompose

// MARK: - Demo 可视化载荷（通过 LayoutResult.payload 跨线程传递）

enum DemoPayload: Sendable {
    case box(
        title: String?,
        fill: UInt32,
        border: UInt32?,
        cornerRadius: CGFloat,
        textColor: UInt32,
        shadow: Bool,
        tag: String?
    )
    case text(
        artifact: TextLayoutArtifact,
        color: UInt32,
        tag: String?
    )

    var debugTag: String? {
        switch self {
        case .box(let title, _, _, _, _, _, let tag):
            return tag ?? title
        case .text(let artifact, _, let tag):
            return tag ?? "Text(\(artifact.lineCount)行)"
        }
    }
}

struct DemoBox: Layout, Sendable {
    var width: CGFloat?
    var height: CGFloat?
    var title: String?
    var fill: UInt32
    var border: UInt32?
    var cornerRadius: CGFloat
    var textColor: UInt32
    var tag: String?

    init(
        width: CGFloat? = nil,
        height: CGFloat? = nil,
        title: String? = nil,
        fill: UInt32 = 0x3B82F6,
        border: UInt32? = nil,
        cornerRadius: CGFloat = 8,
        textColor: UInt32 = 0xFFFFFF,
        tag: String? = nil
    ) {
        self.width = width
        self.height = height
        self.title = title
        self.fill = fill
        self.border = border
        self.cornerRadius = cornerRadius
        self.textColor = textColor
        self.tag = tag
    }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        let desired = CGSize(
            width: width ?? (constraints.maxWidth.isFinite ? constraints.maxWidth : 80),
            height: height ?? (constraints.maxHeight.isFinite ? constraints.maxHeight : 32)
        )
        return LayoutResult(
            frame: CGRect(origin: .zero, size: constraints.constrain(desired)),
            payload: DemoPayload.box(
                title: title,
                fill: fill,
                border: border,
                cornerRadius: cornerRadius,
                textColor: textColor,
                shadow: false,
                tag: tag
            )
        )
    }
}

struct DemoCard<Child: Layout>: Layout {
    var fill: UInt32
    var border: UInt32?
    var cornerRadius: CGFloat
    var shadow: Bool
    var tag: String?
    var child: Child

    init(
        fill: UInt32 = 0xFFFFFF,
        border: UInt32? = 0xE2E8F0,
        cornerRadius: CGFloat = 12,
        shadow: Bool = true,
        tag: String? = nil,
        @LayoutBuilder child: () -> Child
    ) {
        self.fill = fill
        self.border = border
        self.cornerRadius = cornerRadius
        self.shadow = shadow
        self.tag = tag
        self.child = child()
    }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = child.layout(in: constraints)
        r.frame.origin = .zero
        return LayoutResult(
            frame: CGRect(origin: .zero, size: r.frame.size),
            children: [r],
            payload: DemoPayload.box(
                title: nil,
                fill: fill,
                border: border,
                cornerRadius: cornerRadius,
                textColor: 0x0F172A,
                shadow: shadow,
                tag: tag ?? "Card"
            )
        )
    }
}

extension DemoCard: Sendable where Child: Sendable {}

struct DemoText: Layout, Sendable {
    var textLayout: TextLayout
    var color: UInt32
    var tag: String?

    init(
        _ text: String,
        fontSize: CGFloat = 14,
        lineSpacing: CGFloat = 3,
        maxLines: Int = 0,
        color: UInt32 = 0x1E293B,
        tag: String? = nil
    ) {
        self.textLayout = TextLayout(text, fontSize: fontSize, lineSpacing: lineSpacing, maxLines: maxLines)
        self.color = color
        self.tag = tag
    }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = textLayout.layout(in: constraints)
        if let artifact = r.payload as? TextLayoutArtifact {
            r.payload = DemoPayload.text(artifact: artifact, color: color, tag: tag)
        }
        return r
    }
}

// MARK: - 悬停检视命中信息

struct InspectedNode {
    let rect: CGRect
    let label: String
    let tag: String?
}

// MARK: - AppKit 渲染画布（支持像素对齐绘制、约束参考线、线框调试、悬停检视与点击命中）

@MainActor
final class DemoCanvasView: NSView {
    var layoutResult: LayoutResult = LayoutResult() {
        didSet {
            hoveredNode = nil
            needsDisplay = true
        }
    }
    var drawOrigin: CGPoint = .zero { didSet { needsDisplay = true } }
    var showWireframe: Bool = false { didSet { needsDisplay = true } }
    /// 可选约束宽度参考线（> 0 时在画布上绘制虚线标尺）
    var guideWidth: CGFloat? = nil { didSet { needsDisplay = true } }
    /// 鼠标悬停节点变化回调
    var onHoverChange: ((InspectedNode?) -> Void)?
    /// 点击命中节点回调（返回最深层带 tag 的节点）
    var onNodeClick: ((InspectedNode) -> Void)?

    private var hoveredNode: InspectedNode?
    private var trackingAreaRef: NSTrackingArea?

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let hit = hitTestNode(at: point)
        if hit?.rect != hoveredNode?.rect || hit?.label != hoveredNode?.label {
            hoveredNode = hit
            onHoverChange?(hit)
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
        let point = convert(event.locationInWindow, from: nil)
        if let hit = hitTestNode(at: point, requireTag: true) ?? hitTestNode(at: point) {
            onNodeClick?(hit)
        }
    }

    private func hitTestNode(at point: CGPoint, requireTag: Bool = false) -> InspectedNode? {
        let scale = window?.backingScaleFactor ?? 2
        var best: InspectedNode?
        layoutResult.visitFrames(origin: drawOrigin, scale: scale) { rect, payload in
            guard rect.width > 0, rect.height > 0, rect.contains(point) else { return }
            let demo = payload as? DemoPayload
            let tag = demo?.debugTag
            if requireTag, tag == nil { return }
            let label = tag ?? "Container"
            // 前序遍历中，后命中的节点层级更深（叶子优先）
            best = InspectedNode(rect: rect, label: label, tag: tag)
        }
        return best
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let scale = window?.backingScaleFactor ?? 2

        if let guideWidth, guideWidth > 0 {
            drawWidthGuide(width: guideWidth, in: ctx)
        }

        layoutResult.visitFrames(origin: drawOrigin, scale: scale) { rect, payload in
            guard rect.intersects(dirtyRect) || showWireframe else { return }

            if let demo = payload as? DemoPayload {
                switch demo {
                case .box(let title, let fill, let border, let radius, let textColor, let shadow, _):
                    drawBox(
                        rect: rect,
                        title: title,
                        fill: fill,
                        border: border,
                        radius: radius,
                        textColor: textColor,
                        shadow: shadow,
                        in: ctx
                    )
                case .text(let artifact, let color, _):
                    artifact.draw(in: rect, context: ctx, color: nsColor(color).cgColor)
                }
            }

            if showWireframe, rect.width > 0, rect.height > 0 {
                ctx.saveGState()
                ctx.setStrokeColor(NSColor.systemRed.withAlphaComponent(0.42).cgColor)
                ctx.setLineWidth(1)
                ctx.setLineDash(phase: 0, lengths: [3, 2])
                ctx.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
                ctx.restoreGState()
            }
        }

        if let hovered = hoveredNode {
            drawHoverOverlay(hovered, in: ctx)
        }
    }

    private func drawWidthGuide(width: CGFloat, in ctx: CGContext) {
        let x = drawOrigin.x + width
        ctx.saveGState()
        ctx.setStrokeColor(nsColor(0x94A3B8, alpha: 0.55).cgColor)
        ctx.setLineWidth(1)
        ctx.setLineDash(phase: 0, lengths: [4, 4])
        ctx.move(to: CGPoint(x: x + 0.5, y: 0))
        ctx.addLine(to: CGPoint(x: x + 0.5, y: bounds.height))
        ctx.strokePath()

        let label = NSAttributedString(string: "maxW = \(Int(width))pt", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium),
            .foregroundColor: nsColor(0x64748B),
        ])
        label.draw(at: CGPoint(x: x + 6, y: 4))
        ctx.restoreGState()
    }

    private func drawHoverOverlay(_ node: InspectedNode, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setFillColor(nsColor(0x2563EB, alpha: 0.10).cgColor)
        ctx.fill(node.rect)
        ctx.setStrokeColor(nsColor(0x2563EB, alpha: 0.90).cgColor)
        ctx.setLineWidth(1.5)
        ctx.stroke(node.rect.insetBy(dx: 0.75, dy: 0.75))

        let tip = String(format: "%@  (%.0f, %.0f, %.0f×%.0f)", node.label, node.rect.minX, node.rect.minY, node.rect.width, node.rect.height)
        let str = NSAttributedString(string: tip, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: NSColor.white,
        ])
        let sz = str.size()
        let pillW = sz.width + 12
        let pillH = sz.height + 6
        let pillX = min(max(4, node.rect.minX), max(4, bounds.width - pillW - 4))
        let pillY = node.rect.minY >= pillH + 6 ? (node.rect.minY - pillH - 4) : (node.rect.maxY + 4)
        let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.addPath(pillPath)
        ctx.setFillColor(nsColor(0x0F172A, alpha: 0.90).cgColor)
        ctx.fillPath()
        str.draw(at: CGPoint(x: pillRect.minX + 6, y: pillRect.minY + 3))
        ctx.restoreGState()
    }

    private func drawBox(
        rect: CGRect,
        title: String?,
        fill: UInt32,
        border: UInt32?,
        radius: CGFloat,
        textColor: UInt32,
        shadow: Bool,
        in ctx: CGContext
    ) {
        let path = CGPath(
            roundedRect: rect,
            cornerWidth: min(radius, rect.width / 2),
            cornerHeight: min(radius, rect.height / 2),
            transform: nil
        )
        ctx.saveGState()
        if shadow {
            ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 10, color: nsColor(0x0F172A, alpha: 0.08).cgColor)
        }
        ctx.addPath(path)
        ctx.setFillColor(nsColor(fill).cgColor)
        ctx.fillPath()

        if shadow {
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
        }

        if let border {
            ctx.addPath(path)
            ctx.setStrokeColor(nsColor(border).cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()
        }

        if let title, !title.isEmpty {
            let str = NSAttributedString(string: title, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: nsColor(textColor),
            ])
            let sz = str.size()
            str.draw(at: CGPoint(
                x: rect.minX + max(4, (rect.width - sz.width) / 2),
                y: rect.minY + max(2, (rect.height - sz.height) / 2)
            ))
        }
        ctx.restoreGState()
    }
}

func nsColor(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}
#endif
