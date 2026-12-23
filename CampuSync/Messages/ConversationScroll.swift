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

    func scrolls(_ reader: ScrollViewProxy, to target: Binding<ConversationScrollTarget?>) -> some View {
        onChange(of: target.wrappedValue) { _, next in
            guard let next else { return }
            target.wrappedValue = nil
            // The target can arrive in the same update as its row. Wait until that row has been laid out.
            Task { @MainActor in reader.scrollTo(next.id, anchor: next.anchor) }
        }
    }
}
