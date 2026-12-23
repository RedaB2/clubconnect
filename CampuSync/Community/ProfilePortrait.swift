import SwiftUI

/// A single image moves between the round portrait and the profile's cover.
/// The scroll view owns the drag, including deceleration and rubber banding.
struct ProfilePortrait: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let image: UIImage
    let name: String
    let container: GeometryProxy
    @State private var expanded = false

    private let diameter: CGFloat = 100
    private var coverSide: CGFloat {
        // Keep a square crop even in a wide split view or a short landscape window.
        let available = container.size.height + container.safeAreaInsets.top
        return min(container.size.width, min(540, max(250, available * 0.65)))
    }

    var body: some View {
        let side = expanded ? coverSide : diameter
        let top = expanded ? -container.safeAreaInsets.top : 10
        let corner = expanded ? (coverSide < container.size.width ? 32.0 : 0.0) : diameter / 2
        let stretch = expanded && !reduceMotion ? 1 / (0.9 * side) : 0
        let outline = RoundedRectangle(cornerRadius: corner, style: .circular)
        Button { setExpanded(!expanded) } label: {
            Image(uiImage: image)
                .resizable().scaledToFill()
                .frame(width: side, height: side)
                .overlay {
                    LinearGradient(stops: [
                        .init(color: theme.canvas.opacity(0.72), location: 0),
                        .init(color: theme.canvas.opacity(0.38), location: 0.14),
                        .init(color: .clear, location: 0.28),
                        .init(color: .clear, location: 0.58),
                        .init(color: theme.canvas.opacity(0.94), location: 0.9),
                        .init(color: theme.canvas, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                    .opacity(expanded ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.16).delay(expanded ? 0 : 0.08), value: expanded)
                }
                .clipShape(outline)
                .contentShape(outline)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("profile-portrait")
        .accessibilityLabel("Profile photo of \(name)")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityHint(expanded ? "Collapses the photo" : "Expands the photo")
        .offset(y: top)
        // Let the name travel with the bottom edge and settle over the fade.
        .frame(height: side + top + (expanded ? -side * 0.1 : 14), alignment: .top)
        // While bouncing, keep the cover flush with the top without changing
        // the scroll view's content size. The name stays on the faded edge.
        .visualEffect { photo, proxy in
            let pull = max(0, proxy.frame(in: .named("profile-scroll")).minY)
            return photo.scaleEffect(1 + pull * stretch, anchor: .bottom)
        }
        .onGeometryChange(for: Bool?.self) { proxy in
            let y = proxy.frame(in: .named("profile-scroll")).minY
            if y > 46 { return true }
            if y < -18 { return false }
            return nil
        } action: { target in
            if let target { setExpanded(target) }
        }
        .toolbar {
            if expanded {
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
            }
        }
    }

    private func setExpanded(_ value: Bool) {
        guard value != expanded else { return }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.44, bounce: 0.08)) {
            expanded = value
        }
    }
}
