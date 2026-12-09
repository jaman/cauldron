import SwiftUI

struct ScrollExtent: Equatable {
    var content: CGFloat
    var viewport: CGFloat
    var offset: CGFloat

    var distanceToEnd: CGFloat { content - viewport - offset }

    func resized(from previous: ScrollExtent) -> Bool {
        abs(content - previous.content) > 0.5 || abs(viewport - previous.viewport) > 0.5
    }

    func follows(_ following: Bool, after previous: ScrollExtent) -> Bool {
        let shrank = content < previous.content - 0.5 || viewport > previous.viewport + 0.5
        let movedUp = offset < previous.offset - 0.5 && !shrank
        if movedUp { return distanceToEnd <= 1 }
        let movedDown = offset > previous.offset + 0.5
        return following || distanceToEnd <= (movedDown ? 8 : 1)
    }
}

struct NodeFollowingScroll: View {
    let node: UINode
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var following = true

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack { Children(node: node) }
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: ScrollExtent.self) { geometry in
            ScrollExtent(
                content: geometry.contentSize.height + geometry.contentInsets.bottom,
                viewport: geometry.visibleRect.height,
                offset: geometry.visibleRect.minY
            )
        } action: { previous, extent in
            following = extent.follows(following, after: previous)
            if following && extent.resized(from: previous) { scrollToEnd() }
        }
        .onChange(of: node.props["end_key"] as? NSObject) {
            following = true
            scrollToEnd()
        }
    }

    private func scrollToEnd() {
        position.scrollTo(edge: .bottom)
    }
}
