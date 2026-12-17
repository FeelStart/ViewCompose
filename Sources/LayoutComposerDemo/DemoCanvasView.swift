#if canImport(AppKit)
import AppKit
import CoreGraphics
import LayoutComposer

// MARK: - Demo 可视化载荷（通过 LayoutResult.payload 跨线程传递）

enum DemoPayload: Sendable {
    case box(title: String?, fill: UInt32, border: UInt32?, cornerRadius: CGFloat, textColor: UInt32)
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
            payload: DemoPayload.box(title: title, fill: fill, border: border, cornerRadius: cornerRadius, textColor: textColor)
        )
    }
}

struct DemoCard<Child: Layout>: Layout {
    var fill: UInt32
    var border: UInt32?
    var cornerRadius: CGFloat
    var child: Child

    init(
        fill: UInt32 = 0xFFFFFF,
        border: UInt32? = 0xE2E8F0,
        cornerRadius: CGFloat = 12,
        @LayoutBuilder child: () -> Child
    ) {
        self.fill = fill
        self.border = border
        self.cornerRadius = cornerRadius
        self.child = child()
    }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        var r = child.layout(in: constraints)
        r.frame.origin = .zero
        return LayoutResult(
            frame: CGRect(origin: .zero, size: r.frame.size),
            children: [r],
            payload: DemoPayload.box(title: nil, fill: fill, border: border, cornerRadius: cornerRadius, textColor: 0x0F172A)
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

// MARK: - AppKit 渲染画布（基于 LayoutResult.visitFrames + TextLayoutArtifact.draw）

@MainActor
final class DemoCanvasView: NSView {
    var layoutResult: LayoutResult = LayoutResult() { didSet { needsDisplay = true } }
    var drawOrigin: CGPoint = .zero { didSet { needsDisplay = true } }
    var showWireframe: Bool = false { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let scale = window?.backingScaleFactor ?? 2

        layoutResult.visitFrames(origin: drawOrigin, scale: scale) { rect, payload in
            guard rect.intersects(dirtyRect) || showWireframe else { return }

            if let demo = payload as? DemoPayload {
                switch demo {
                case .box(let title, let fill, let border, let radius, let textColor):
                    drawBox(rect: rect, title: title, fill: fill, border: border, radius: radius, textColor: textColor, in: ctx)
                case .text(let artifact, let color):
                    artifact.draw(in: rect, context: ctx, color: nsColor(color).cgColor)
                }
            }

            if showWireframe, rect.width > 0, rect.height > 0 {
                ctx.saveGState()
                ctx.setStrokeColor(NSColor.systemRed.withAlphaComponent(0.45).cgColor)
                ctx.setLineWidth(1)
                ctx.setLineDash(phase: 0, lengths: [3, 2])
                ctx.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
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
        in ctx: CGContext
    ) {
        let path = CGPath(
            roundedRect: rect,
            cornerWidth: min(radius, rect.width / 2),
            cornerHeight: min(radius, rect.height / 2),
            transform: nil
        )
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(nsColor(fill).cgColor)
        ctx.fillPath()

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
