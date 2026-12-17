import CoreGraphics
import Testing
@testable import LayoutCore

private struct FixedLeaf: Layout, Sendable {
    let size: CGSize
    let tag: String

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        LayoutResult(
            frame: CGRect(origin: .zero, size: constraints.constrain(size)),
            payload: tag
        )
    }
}

private struct Padding<Child: Layout>: Layout {
    let inset: CGFloat
    let child: Child

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        let h = inset * 2
        let inner = SizeConstraints(
            minWidth: max(0, constraints.minWidth - h),
            maxWidth: constraints.maxWidth.isFinite ? max(0, constraints.maxWidth - h) : .infinity,
            minHeight: max(0, constraints.minHeight - h),
            maxHeight: constraints.maxHeight.isFinite ? max(0, constraints.maxHeight - h) : .infinity
        )
        var childResult = child.layout(in: inner)
        childResult.frame.origin = CGPoint(x: inset, y: inset)
        let size = constraints.constrain(
            CGSize(width: childResult.frame.width + h, height: childResult.frame.height + h)
        )
        return LayoutResult(frame: CGRect(origin: .zero, size: size), children: [childResult])
    }
}

extension Padding: Sendable where Child: Sendable {}

@Test func sizeConstraintsConstrainClampsWithinBounds() {
    let constraints = SizeConstraints(minWidth: 40, maxWidth: 100, minHeight: 20, maxHeight: 80)

    #expect(constraints.constrain(CGSize(width: 10, height: 10)) == CGSize(width: 40, height: 20))
    #expect(constraints.constrain(CGSize(width: 60, height: 50)) == CGSize(width: 60, height: 50))
    #expect(constraints.constrain(CGSize(width: 200, height: 120)) == CGSize(width: 100, height: 80))
}

@Test func sizeConstraintsIsHashableForCacheKey() {
    let a = SizeConstraints(minWidth: 0, maxWidth: 375)
    let b = SizeConstraints(minWidth: 0, maxWidth: 375)
    let c = SizeConstraints(minWidth: 0, maxWidth: 390)

    #expect(a == b)
    #expect(a.hashValue == b.hashValue)
    #expect(a != c)
}

@Test func layoutResultPreservesRelativeHierarchyAndAsyncSendable() async {
    let node = Padding(inset: 16, child: FixedLeaf(size: CGSize(width: 100, height: 40), tag: "title"))

    let result = await Task.detached {
        node.layout(in: SizeConstraints(maxWidth: 300))
    }.value

    #expect(result.frame == CGRect(x: 0, y: 0, width: 132, height: 72))
    #expect(result.children.count == 1)
    #expect(result.children[0].frame == CGRect(x: 16, y: 16, width: 100, height: 40))
    #expect(result.children[0].payload as? String == "title")
}
