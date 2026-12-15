import CoreGraphics
import LayoutCore
import XCTest

final class LayoutCoreTests: XCTestCase {
  func testNestedLayoutCanBePlacedAtDifferentOrigins() {
    let environment = LayoutEnvironment(displayScale: 2)
    let inner = InsetLayout<Content>()(Content())
    let outer = InsetLayout<LayoutGroup<InsetLayout<Content>>>()(inner)
    let measured = outer.measure(.init(width: 100), environment: environment)

    XCTAssertEqual(measured.size, CGSize(width: 100, height: 36))
    XCTAssertEqual(measured.place(at: .zero).frames, CGRect(x: 8, y: 4, width: 84, height: 28))
    XCTAssertEqual(measured.place(at: CGPoint(x: 20, y: 10)).frames,
                   CGRect(x: 28, y: 14, width: 84, height: 28))
  }

  func testLogicalLeadingEdgeUsesStoredWritingDirection() {
    let element = InsetLayout<Content>()(Content())
    let measured = element.measure(.init(width: 100), environment: .init(displayScale: 3, direction: .rightToLeft))

    XCTAssertEqual(measured.place(at: CGPoint(x: 20, y: 10)).frames,
                   CGRect(x: 62, y: 14, width: 50, height: 20))
  }

  func testStackDistributesExtraSpaceAndKeepsSlotOrder() {
    let tree = LayoutSpec<String>.stack(.horizontal, [
      .leaf("leading", size: CGSize(width: 10, height: 10)),
      .spacer(minimum: 5),
      .leaf("trailing", size: CGSize(width: 20, height: 14)),
    ], spacing: 2, fixed: CGSize(width: 60, height: 20), insets: .init(top: 4, left: 3), alignment: .center)
    let plan = tree.plan()

    XCTAssertEqual(plan.size, CGSize(width: 63, height: 24))
    XCTAssertEqual(plan.frames.map(\.slot), ["leading", "trailing"])
    XCTAssertEqual(plan.frames.map(\.frame), [
      CGRect(x: 3, y: 9, width: 10, height: 10),
      CGRect(x: 43, y: 7, width: 20, height: 14),
    ])
  }

  func testOverlayKeepsDrawingOrder() {
    let tree = LayoutSpec<Int>.stack(.overlay, [
      .leaf(0, size: CGSize(width: 50, height: 30)),
      .leaf(1, size: CGSize(width: 10, height: 20)),
    ], alignment: .end)
    let plan = tree.plan()

    XCTAssertEqual(plan.size, CGSize(width: 50, height: 30))
    XCTAssertEqual(plan.frames.map(\.slot), [0, 1])
    XCTAssertEqual(plan.frames[1].frame, CGRect(x: 40, y: 10, width: 10, height: 20))
  }
}

private struct Content: Measurable {
  func sizeThatFits(_ proposal: ProposedSize, environment: LayoutEnvironment) -> CGSize {
    CGSize(width: min(proposal.width ?? 50, 50), height: 20)
  }
}

private struct InsetLayout<Child: Measurable>: Layout {
  func measure(
    _ proposal: ProposedSize, subviews: Child, environment: LayoutEnvironment
  ) -> LayoutMeasurement<CGSize> {
    let availableWidth = proposal.width.map { max(0, $0 - 16) }
    let child = subviews.sizeThatFits(.init(width: availableWidth), environment: environment)
    let width = proposal.width ?? (child.width + 16)
    return .init(size: CGSize(width: width, height: child.height + 8), cache: child)
  }

  func placeSubviews(in bounds: CGRect, cache: CGSize, environment: LayoutEnvironment) -> CGRect {
    environment.frame(in: bounds, leading: 8, top: 4, size: cache)
  }
}
