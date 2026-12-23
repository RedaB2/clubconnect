import SwiftUI

struct ConversationScrollTarget: Equatable {
    let id: String
    var anchor = UnitPoint.bottom
}

/// Follows whether the end of a conversation is on screen. This measures all of it, because a lazy stack
/// keeps rows that are off screen and drops others while it opens.
private struct ConversationEnd: ViewModifier {
    private struct Position: Equatable {
        let isVisible: Bool
        let height: CGFloat
    }

    @Binding var atBottom: Bool
    let stay: () -> Void
    let reached: () -> Void
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content.onGeometryChange(for: Position.self) { conversation in
            guard let visible = conversation.bounds(of: .scrollView) else { return Position(isVisible: true, height: 0) }
            // Scrolling to the last message can leave the space below it off screen.
            return Position(isVisible: conversation.size.height <= visible.maxY + 40, height: visible.height)
        } action: { position in
            let shrank = position.height < height
            height = position.height
            if !position.isVisible, atBottom, shrank {
                // The keyboard covered it. The reader didn't move.
                stay()
                return
            }
            atBottom = position.isVisible
            if position.isVisible { reached() }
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
