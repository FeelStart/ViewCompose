import CoreGraphics
import ViewCompose
import UIKit

// MARK: - Demo 可视化载荷（通过 LayoutResult.payload 跨线程传递）

enum DemoPayload: Sendable {
    case box(title: String?, fill: UInt32, border: UInt32?, cornerRadius: CGFloat, textColor: UInt32, shadow: Bool)
    case text(artifact: TextLayoutArtifact, color: UInt32)
}

struct DemoBox: Layout, Sendable {
    var width: CGFloat?
    var height: CGFloat?
    var title: String?
    var fill: UInt32
    var border: UInt32?
    var cornerRadius: CGFloat
    var textColor: UInt32

    init(
        width: CGFloat? = nil,
        height: CGFloat? = nil,
        title: String? = nil,
        fill: UInt32 = 0x3B82F6,
        border: UInt32? = nil,
        cornerRadius: CGFloat = 8,
        textColor: UInt32 = 0xFFFFFF
    ) {
        self.width = width
        self.height = height
        self.title = title
        self.fill = fill
        self.border = border
        self.cornerRadius = cornerRadius
        self.textColor = textColor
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
                shadow: false
            )
        )
    }
}

struct DemoCard<Child: Layout>: Layout {
    var fill: UInt32
    var border: UInt32?
    var cornerRadius: CGFloat
    var shadow: Bool
    var child: Child

    init(
        fill: UInt32 = 0xFFFFFF,
        border: UInt32? = 0xE2E8F0,
        cornerRadius: CGFloat = 12,
        shadow: Bool = true,
        @LayoutBuilder child: () -> Child
    ) {
        self.fill = fill
        self.border = border
        self.cornerRadius = cornerRadius
        self.shadow = shadow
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
                shadow: shadow
            )
        )
    }
}

extension DemoCard: Sendable where Child: Sendable {}

struct DemoText: Layout, Sendable {
    var textLayout: TextLayout
    var color: UInt32

    init(
        _ text: String,
        fontSize: CGFloat = 14,
        lineSpacing: CGFloat = 3,
        maxLines: Int = 0,
        color: UInt32 = 0x1E293B
    ) {
        self.textLayout = TextLayout(text, fontSize: fontSize, lineSpacing: lineSpacing, maxLines: maxLines)
        self.color = color
    }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = textLayout.layout(in: constraints)
        if let artifact = r.payload as? TextLayoutArtifact {
            r.payload = DemoPayload.text(artifact: artifact, color: color)
        }
        return r
    }
}

// MARK: - UIKit 渲染画布（基于 LayoutResult.visitFrames + TextLayoutArtifact.draw）

final class IOSCanvasView: UIView {
    var layoutResult: LayoutResult = LayoutResult() { didSet { setNeedsDisplay() } }
    var drawOrigin: CGPoint = .zero { didSet { setNeedsDisplay() } }
    var showWireframe: Bool = false { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let scale = max(1, traitCollection.displayScale)

        layoutResult.visitFrames(origin: drawOrigin, scale: scale) { frame, payload in
            guard frame.intersects(rect) || showWireframe else { return }

            if let demo = payload as? DemoPayload {
                switch demo {
                case .box(let title, let fill, let border, let radius, let textColor, let shadow):
                    drawBox(rect: frame, title: title, fill: fill, border: border, radius: radius, textColor: textColor, shadow: shadow, in: ctx)
                case .text(let artifact, let color):
                    artifact.draw(in: frame, context: ctx, flipped: true, color: uiColor(color).cgColor)
                }
            }

            if showWireframe, frame.width > 0, frame.height > 0 {
                ctx.saveGState()
                ctx.setStrokeColor(UIColor.systemRed.withAlphaComponent(0.45).cgColor)
                ctx.setLineWidth(1)
                ctx.setLineDash(phase: 0, lengths: [3, 2])
                ctx.stroke(frame.insetBy(dx: 0.5, dy: 0.5))
                ctx.restoreGState()
            }
        }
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
            ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 10, color: uiColor(0x0F172A, alpha: 0.08).cgColor)
        }
        ctx.addPath(path)
        ctx.setFillColor(uiColor(fill).cgColor)
        ctx.fillPath()
        if shadow {
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
        }
        if let border {
            ctx.addPath(path)
            ctx.setStrokeColor(uiColor(border).cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()
        }
        if let title, !title.isEmpty {
            let str = NSAttributedString(string: title, attributes: [
                .font: UIFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: uiColor(textColor),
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

func uiColor(_ hex: UInt32, alpha: CGFloat = 1) -> UIColor {
    UIColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}
