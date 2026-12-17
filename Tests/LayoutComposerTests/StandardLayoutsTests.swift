import CoreGraphics
import Testing
import LayoutComposer

private struct TaggedBox: Layout, Sendable {
    let size: CGSize
    let id: String

    init(_ width: CGFloat, _ height: CGFloat, id: String) {
        self.size = CGSize(width: width, height: height)
        self.id = id
    }

    func layout(in constraints: SizeConstraints) -> LayoutResult {
        LayoutResult(frame: CGRect(origin: .zero, size: constraints.constrain(size)), payload: id)
    }
}

@Test func paddingInsetsAndConstrainsChild() {
    let node = TaggedBox(80, 30, id: "box").padding(EdgeInsets(top: 10, leading: 12, bottom: 14, trailing: 16))
    let result = node.layout(in: .atMost(width: 200))

    #expect(result.frame == CGRect(x: 0, y: 0, width: 108, height: 54))
    #expect(result.children.count == 1)
    #expect(result.children[0].frame == CGRect(x: 12, y: 10, width: 80, height: 30))
}

@Test func hStackAlignsAndDistributesWeightsInSinglePass() {
    let row = HStack(
        spacing: 10,
        alignment: .center,
        TaggedBox(40, 40, id: "avatar"),
        TaggedBox(20, 20, id: "title").weight(1),
        TaggedBox(20, 10, id: "badge").weight(2),
        TaggedBox(50, 30, id: "button")
    )

    // 总宽 300，固定 40 + 50 = 90，间距 30，剩余 180 按 1:2 分配 -> 60 和 120
    let result = row.layout(in: .exact(width: 300, height: 40))

    #expect(result.frame == CGRect(x: 0, y: 0, width: 300, height: 40))
    #expect(result.children.count == 4)
    #expect(result.children[0].frame == CGRect(x: 0, y: 0, width: 40, height: 40))
    #expect(result.children[1].frame == CGRect(x: 50, y: 10, width: 60, height: 20))
    #expect(result.children[2].frame == CGRect(x: 120, y: 15, width: 120, height: 10))
    #expect(result.children[3].frame == CGRect(x: 250, y: 5, width: 50, height: 30))
}

@Test func hStackUnboundedDegradesWeightedChildToWrapContent() {
    let row = HStack(
        spacing: 8,
        TaggedBox(30, 20, id: "a"),
        TaggedBox(50, 20, id: "b").weight(1)
    )
    let result = row.layout(in: SizeConstraints())

    #expect(result.frame == CGRect(x: 0, y: 0, width: 88, height: 20))
    #expect(result.children[1].frame == CGRect(x: 38, y: 0, width: 50, height: 20))
}

@Test func vStackAlignsAndDistributesWeights() {
    let col = VStack(
        spacing: 8,
        alignment: .trailing,
        TaggedBox(100, 20, id: "header"),
        TaggedBox(60, 10, id: "body").weight(1)
    )

    let result = col.layout(in: .exact(width: 120, height: 100))

    #expect(result.frame == CGRect(x: 0, y: 0, width: 120, height: 100))
    #expect(result.children[0].frame == CGRect(x: 20, y: 0, width: 100, height: 20))
    #expect(result.children[1].frame == CGRect(x: 60, y: 28, width: 60, height: 72))
}

@Test func zStackOverlaysWithAlignment() {
    let overlay = ZStack(
        alignment: .bottomTrailing,
        TaggedBox(100, 80, id: "bg"),
        TaggedBox(20, 16, id: "dot")
    )
    let result = overlay.layout(in: .atMost(width: 200, height: 200))

    #expect(result.frame == CGRect(x: 0, y: 0, width: 100, height: 80))
    #expect(result.children[0].frame == CGRect(x: 0, y: 0, width: 100, height: 80))
    #expect(result.children[1].frame == CGRect(x: 80, y: 64, width: 20, height: 16))
}

@Test func composedCardIsSendableAcrossTaskBoundary() async {
    let card = HStack(
        spacing: 12,
        FixedSize(width: 44, height: 44),
        VStack(
            spacing: 4,
            TaggedBox(120, 20, id: "name"),
            TaggedBox(180, 36, id: "bio")
        )
        .weight(1)
    )
    .padding(16)

    let result = await Task.detached {
        card.layout(in: .atMost(width: 300))
    }.value

    #expect(result.frame == CGRect(x: 0, y: 0, width: 300, height: 92))
    var frames: [String: CGRect] = [:]
    result.visitFrames(scale: 2) { rect, payload in
        if let id = payload as? String {
            frames[id] = rect
        }
    }
    #expect(frames["name"] == CGRect(x: 72, y: 16, width: 120, height: 20))
    #expect(frames["bio"] == CGRect(x: 72, y: 40, width: 180, height: 36))
}
