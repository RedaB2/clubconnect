import SwiftUI

/// Cancels a composer or editor, asking first when it holds something the member typed.
/// Pair it with `keepsUnsavedChanges` so a downward swipe can't discard the same work.
struct DiscardingCancelButton: View {
    @Environment(\.dismiss) private var dismiss
    let hasChanges: Bool
    @State private var confirming = false

    var body: some View {
        Button("Cancel") { if hasChanges { confirming = true } else { dismiss() } }
            .confirmationDialog("Discard your changes?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
    }
}

extension View {
    func keepsUnsavedChanges(_ hasChanges: Bool, saving: Bool) -> some View {
        interactiveDismissDisabled(saving || hasChanges)
    }
}
