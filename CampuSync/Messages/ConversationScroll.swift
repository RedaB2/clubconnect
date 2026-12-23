import SwiftUI

struct ConversationScrollTarget: Equatable {
    let id: String
    var anchor = UnitPoint.bottom
}

/// Follows whether the end of a conversation is on screen. This measures all of it, because a lazy stack
/// keeps rows that are off screen and drops others while it opens.
private struct ConversationEnd: ViewModifier {
    // The exact distance, not only whether it's short. SwiftUI drops changes within a frame,
    // and the next movement then corrects it.
    private struct Position: Equatable {
        let below: CGFloat
        let height: CGFloat
    }

    @Binding var atBottom: Bool
    let stay: () -> Void
    let reached: () -> Void
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content.onGeometryChange(for: Position.self) { conversation in
            guard let visible = conversation.bounds(of: .scrollView) else { return Position(below: 0, height: 0) }
            return Position(below: (conversation.size.height - visible.maxY).rounded(), height: visible.height)
        } action: { position in
            // Scrolling to the last message can leave the space below it off screen.
            let isVisible = position.below <= 40, shrank = position.height < height
            height = position.height
            guard isVisible != atBottom else { return }
            if !isVisible, shrank {
                // The keyboard covered it. The reader didn't move.
                stay()
                return
            }
            atBottom = isVisible
            if isVisible { reached() }
        }
    }
}

extension View {
    /// Opens a conversation at its newest message and keeps it there as rows load or the keyboard appears.
    @ViewBuilder func startsAtNewestMessage() -> some View {
        if #available(iOS 18, *) {
            defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(.bottom, for: .sizeChanges)
        } else {
            defaultScrollAnchor(.bottom)
        }
    }

    func tracksEnd(_ atBottom: Binding<Bool>, stay: @escaping () -> Void, reached: @escaping () -> Void) -> some View {
        modifier(ConversationEnd(atBottom: atBottom, stay: stay, reached: reached))
    }

    /// Offers the newest message to someone who is reading further up, instead of moving them.
    func offersNewMessages(_ shown: Binding<Bool>, show: @escaping () -> Void) -> some View {
        overlay(alignment: .bottom) {
            if shown.wrappedValue {
                Button("New messages", systemImage: "arrow.down") {
                    shown.wrappedValue = false
                    show()
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).padding(.bottom, 8)
            }
        }
    }

    func scrolls(_ reader: ScrollViewProxy, to target: Binding<ConversationScrollTarget?>) -> some View {
        onChange(of: target.wrappedValue) { _, next in
            guard let next else { return }
            target.wrappedValue = nil
            // The target can arrive in the same update as its row. Wait until that row has been laid out.
            Task { @MainActor in
                reader.scrollTo(next.id, anchor: next.anchor)
                // Sending a long message also shrinks the field below, which can move the row again.
                for delay in [100, 250] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    reader.scrollTo(next.id, anchor: next.anchor)
                }
            }
        }
    }
}
