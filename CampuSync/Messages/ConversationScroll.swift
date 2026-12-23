import SwiftUI

struct ConversationScrollTarget: Equatable {
    let id: String
    var anchor = UnitPoint.bottom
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
                try? await Task.sleep(for: .milliseconds(100))
                reader.scrollTo(next.id, anchor: next.anchor)
            }
        }
    }
}
