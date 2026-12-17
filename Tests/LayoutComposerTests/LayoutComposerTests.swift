import CoreGraphics
import Testing
import LayoutComposer

@Test func visitFramesResolvesAbsoluteCoordinatesAndPayload() {
    let leafA = LayoutResult(frame: CGRect(x: 10, y: 20, width: 30, height: 40), payload: "A")
    let leafB = LayoutResult(frame: CGRect(x: 40, y: 20, width: 50, height: 40), payload: "B")
    let container = LayoutResult(
        frame: CGRect(x: 5, y: 8, width: 90, height: 60),
        children: [leafA, leafB],
        payload: "root"
    )

    var visited: [(CGRect, String?)] = []
    container.visitFrames(origin: CGPoint(x: 100, y: 200), scale: 1) { rect, payload in
        visited.append((rect, payload as? String))
    }

    #expect(visited.count == 3)
    #expect(visited[0].0 == CGRect(x: 105, y: 208, width: 90, height: 60))
    #expect(visited[0].1 == "root")
    #expect(visited[1].0 == CGRect(x: 115, y: 228, width: 30, height: 40))
    #expect(visited[1].1 == "A")
    #expect(visited[2].0 == CGRect(x: 145, y: 228, width: 50, height: 40))
    #expect(visited[2].1 == "B")
}

@Test func visitFramesSnapsEdgesWithoutGapsBetweenAdjacentSiblings() {
    let third: CGFloat = 100.0 / 3.0
    let c1 = LayoutResult(frame: CGRect(x: 0, y: 0, width: third, height: 20), payload: 1)
    let c2 = LayoutResult(frame: CGRect(x: third, y: 0, width: third, height: 20), payload: 2)
    let c3 = LayoutResult(frame: CGRect(x: third * 2, y: 0, width: third, height: 20), payload: 3)
    let row = LayoutResult(frame: CGRect(x: 0, y: 0, width: 100, height: 20), children: [c1, c2, c3])

    var childRects: [CGRect] = []
    row.visitFrames(scale: 3) { rect, payload in
        if payload != nil {
            childRects.append(rect)
        }
    }

    #expect(childRects.count == 3)
    #expect(childRects[0].minX == 0)
    #expect(childRects[0].maxX == childRects[1].minX)
    #expect(childRects[1].maxX == childRects[2].minX)
    #expect(childRects[2].maxX == 100)
}
