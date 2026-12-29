import SwiftUI

/// As high as its content. Content that is higher than `maxHeight` scrolls.
///
/// It always scrolls, also when all of it fits. Do not choose between a plain and
/// a scrolling version with `ViewThatFits`: after the keyboard's focus moves,
/// macOS looks up the views, which then depend on their own layout. With a
/// password field in there, that never ended, and the whole app stood still.
struct GrowingScroll<Content: View>: View {
    var maxHeight: CGFloat
    @ViewBuilder var content: Content
    @Environment(\.isStill) private var isStill

    var body: some View {
        // A picture leaves a scrolling part empty.
        if isStill {
            content
        } else {
            HighAsContent(maxHeight: maxHeight) {
                ScrollView(.vertical) { content }.scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

/// Asks a scrolling view once how high its content is. Nothing is stored, so the
/// answer cannot lead to another question.
private struct HighAsContent: Layout {
    var maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let scroll = subviews.first else { return .zero }
        let size = scroll.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: min(size.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
