#if canImport(CoreText)
import CoreGraphics
import CoreText
import Foundation
import LayoutCore
import os

// MARK: - 纯值文本规格（Sendable / Hashable，可跨线程与缓存）

public struct TextSpec: Hashable, Sendable {
    public var text: String
    public var fontName: String?
    public var fontSize: CGFloat
    public var lineSpacing: CGFloat
    public var maxLines: Int

    public init(
        _ text: String,
        fontName: String? = nil,
        fontSize: CGFloat = 15,
        lineSpacing: CGFloat = 0,
        maxLines: Int = 0
    ) {
        self.text = text
        self.fontName = fontName
        self.fontSize = fontSize
        self.lineSpacing = lineSpacing
        self.maxLines = max(0, maxLines)
    }
}

// MARK: - CoreText 不可变排版产物（后台生成，主线程直接绘制）

public final class TextLayoutArtifact: @unchecked Sendable {
    public let size: CGSize
    public let lineCount: Int
    public let firstBaseline: CGFloat?
    public let lines: [CTLine]
    public let lineOrigins: [CGPoint]

    init(
        size: CGSize,
        firstBaseline: CGFloat?,
        lines: [CTLine],
        lineOrigins: [CGPoint]
    ) {
        self.size = size
        self.lineCount = lines.count
        self.firstBaseline = firstBaseline
        self.lines = lines
        self.lineOrigins = lineOrigins
    }

    /// 将预排版产物直接绘制到 CGContext（默认适配 flipped 坐标系，如 UIKit / isFlipped AppKit 视图）
    public func draw(
        in rect: CGRect,
        context ctx: CGContext,
        flipped: Bool = true,
        color: CGColor? = nil
    ) {
        guard !lines.isEmpty else { return }
        ctx.saveGState()
        if flipped {
            ctx.translateBy(x: rect.minX, y: rect.minY)
            ctx.scaleBy(x: 1, y: -1)
        } else {
            ctx.translateBy(x: rect.minX, y: rect.maxY)
        }
        if let color {
            ctx.setFillColor(color)
        }

        var firstAscent: CGFloat = 0
        CTLineGetTypographicBounds(lines[0], &firstAscent, nil, nil)
        let origin0Y = lineOrigins[0].y

        for (i, line) in lines.enumerated() {
            let dy = origin0Y - lineOrigins[i].y
            ctx.textPosition = CGPoint(x: lineOrigins[i].x, y: -(firstAscent + dy))
            CTLineDraw(line, ctx)
        }
        ctx.restoreGState()
    }
}

// MARK: - 线程安全文本测量缓存

public final class TextLayoutCache: Sendable {
    private struct CacheKey: Hashable, Sendable {
        let spec: TextSpec
        let maxWidth: CGFloat
        let maxHeight: CGFloat
    }

    private struct Storage {
        var entries: [CacheKey: TextLayoutArtifact] = [:]
        var order: [CacheKey] = []
    }

    public static let shared = TextLayoutCache(capacity: 512)

    private let capacity: Int
    private let lock: OSAllocatedUnfairLock<Storage>

    public init(capacity: Int = 256) {
        self.capacity = max(1, capacity)
        self.lock = OSAllocatedUnfairLock(initialState: Storage())
    }

    func lookup(spec: TextSpec, maxWidth: CGFloat, maxHeight: CGFloat) -> TextLayoutArtifact? {
        let key = CacheKey(spec: spec, maxWidth: maxWidth, maxHeight: maxHeight)
        return lock.withLock { $0.entries[key] }
    }

    func store(_ artifact: TextLayoutArtifact, spec: TextSpec, maxWidth: CGFloat, maxHeight: CGFloat) {
        let key = CacheKey(spec: spec, maxWidth: maxWidth, maxHeight: maxHeight)
        lock.withLock { storage in
            if storage.entries[key] == nil {
                storage.order.append(key)
                if storage.order.count > capacity {
                    let overflow = storage.order.count - capacity
                    for stale in storage.order.prefix(overflow) {
                        storage.entries.removeValue(forKey: stale)
                    }
                    storage.order.removeFirst(overflow)
                }
            }
            storage.entries[key] = artifact
        }
    }

    public func removeAll() {
        lock.withLock { storage in
            storage.entries.removeAll()
            storage.order.removeAll()
        }
    }

    public var count: Int {
        lock.withLock { $0.entries.count }
    }
}

// MARK: - CoreText 线程安全文本叶子节点

public struct TextLayout: Layout, Sendable {
    public var spec: TextSpec
    public var cache: TextLayoutCache?

    public init(_ spec: TextSpec, cache: TextLayoutCache? = .shared) {
        self.spec = spec
        self.cache = cache
    }

    public init(
        _ text: String,
        fontName: String? = nil,
        fontSize: CGFloat = 15,
        lineSpacing: CGFloat = 0,
        maxLines: Int = 0,
        cache: TextLayoutCache? = .shared
    ) {
        self.spec = TextSpec(text, fontName: fontName, fontSize: fontSize, lineSpacing: lineSpacing, maxLines: maxLines)
        self.cache = cache
    }

    public func layout(in constraints: SizeConstraints) -> LayoutResult {
        if Task.isCancelled { return LayoutResult() }
        guard !spec.text.isEmpty else {
            let size = constraints.constrain(.zero)
            let artifact = TextLayoutArtifact(size: size, firstBaseline: nil, lines: [], lineOrigins: [])
            return LayoutResult(frame: CGRect(origin: .zero, size: size), payload: artifact)
        }

        let boundW = constraints.maxWidth.isFinite ? max(0, constraints.maxWidth) : 100_000
        let boundH = constraints.maxHeight.isFinite ? max(0, constraints.maxHeight) : 100_000

        if let cached = cache?.lookup(spec: spec, maxWidth: boundW, maxHeight: boundH) {
            return LayoutResult(
                frame: CGRect(origin: .zero, size: constraints.constrain(cached.size)),
                payload: cached
            )
        }

        let artifact = Self.measureCoreText(spec: spec, maxWidth: boundW, maxHeight: boundH)
        cache?.store(artifact, spec: spec, maxWidth: boundW, maxHeight: boundH)
        return LayoutResult(
            frame: CGRect(origin: .zero, size: constraints.constrain(artifact.size)),
            payload: artifact
        )
    }

    private static func measureCoreText(spec: TextSpec, maxWidth: CGFloat, maxHeight: CGFloat) -> TextLayoutArtifact {
        let font: CTFont
        if let name = spec.fontName {
            font = CTFontCreateWithName(name as CFString, spec.fontSize, nil)
        } else {
            font = CTFontCreateUIFontForLanguage(.system, spec.fontSize, nil)
                ?? CTFontCreateWithName("HelveticaNeue" as CFString, spec.fontSize, nil)
        }

        var lineSpacing = spec.lineSpacing
        let paragraphStyle = withUnsafePointer(to: &lineSpacing) { ptr -> CTParagraphStyle in
            var setting = CTParagraphStyleSetting(
                spec: .lineSpacingAdjustment,
                valueSize: MemoryLayout<CGFloat>.size,
                value: ptr
            )
            return CTParagraphStyleCreate(&setting, 1)
        }

        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTParagraphStyleAttributeName: paragraphStyle,
            kCTForegroundColorFromContextAttributeName: kCFBooleanTrue as Any,
        ]
        let attributed = CFAttributedStringCreate(kCFAllocatorDefault, spec.text as CFString, attributes as CFDictionary)!
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)

        let pathRect = CGRect(x: 0, y: 0, width: maxWidth, height: maxHeight)
        let path = CGPath(rect: pathRect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)

        let rawLines = (CTFrameGetLines(frame) as? [CTLine]) ?? []
        let lineCount = spec.maxLines > 0 ? min(rawLines.count, spec.maxLines) : rawLines.count
        guard lineCount > 0 else {
            return TextLayoutArtifact(size: .zero, firstBaseline: nil, lines: [], lineOrigins: [])
        }

        let lines = Array(rawLines.prefix(lineCount))
        var origins = Array<CGPoint>(repeating: .zero, count: lineCount)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: lineCount), &origins)

        var maxLineWidth: CGFloat = 0
        var lastDescent: CGFloat = 0
        var lastLeading: CGFloat = 0
        var firstAscent: CGFloat = 0

        for (i, line) in lines.enumerated() {
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
            maxLineWidth = max(maxLineWidth, width)
            if i == 0 {
                firstAscent = ascent
            }
            if i == lineCount - 1 {
                lastDescent = descent
                lastLeading = leading
            }
        }

        // CoreText 原点在左下角：总高度 = (pathHeight - 最后一行基线 y) + lastDescent + lastLeading
        let bottomY = origins[lineCount - 1].y
        let measuredHeight = max(0, (maxHeight - bottomY) + lastDescent + max(0, lastLeading))
        let measuredWidth = min(maxWidth, ceil(maxLineWidth))
        let firstBaseline = max(0, maxHeight - origins[0].y)
        _ = firstAscent

        return TextLayoutArtifact(
            size: CGSize(width: measuredWidth, height: ceil(measuredHeight)),
            firstBaseline: firstBaseline,
            lines: lines,
            lineOrigins: origins
        )
    }
}
#endif
