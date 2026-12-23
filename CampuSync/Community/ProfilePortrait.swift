import SwiftUI

/// A single image moves between the round portrait and the profile's cover.
/// The scroll view owns the drag, including deceleration and rubber banding.
struct ProfilePortrait: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let image: UIImage
    let name: String
    let container: GeometryProxy
    @State private var expanded = false

    private var coverSide: CGFloat {
        // Keep a square crop even in a wide split view or a short landscape window.
        let available = container.size.height + container.safeAreaInsets.top
        return min(container.size.width, min(540, max(250, available * 0.65)))
    }

    var body: some View {
        PortraitMorph(progress: expanded ? 1 : 0, image: image, coverSide: coverSide,
                      coverCorner: coverSide < container.size.width ? 32 : 0,
                      topInset: container.safeAreaInsets.top, stretches: !reduceMotion) { setExpanded(!expanded) }
        .accessibilityIdentifier("profile-portrait")
        .accessibilityLabel("Profile photo of \(name)")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityHint(expanded ? "Collapses the photo" : "Expands the photo")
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

/// Every part of the morph follows one interpolated value. The name slides over the photo's
/// lower edge partway through, so that edge has to be gone by then in every frame. A fade with
/// its own duration can't promise that, least of all when a drag reverses the spring.
private struct PortraitMorph: View, Animatable {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    /// 0 is the round portrait and 1 is the cover. The spring may pass either end.
    var progress: CGFloat
    let image: UIImage
    let coverSide: CGFloat
    let coverCorner: CGFloat
    let topInset: CGFloat
    let stretches: Bool
    let toggle: () -> Void

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private let diameter: CGFloat = 100
    private let restingGap: CGFloat = 14

    private func mix(_ start: CGFloat, _ end: CGFloat) -> CGFloat { start + (end - start) * progress }

    var body: some View {
        let side = mix(diameter, coverSide)
        let top = mix(10, -topInset)
        // Let the name travel with the bottom edge and settle over the fade.
        let gap = mix(restingGap, -coverSide * 0.1)
        let outline = RoundedRectangle(cornerRadius: max(0, mix(diameter / 2, coverCorner)), style: .circular)
        let stretch = stretches ? min(1, max(0, progress)) / (side + gap) : 0
        Button(action: toggle) {
            Image(uiImage: image)
                .resizable().scaledToFill()
                .frame(width: side, height: side)
                .overlay {
                    // Keeps the status bar and toolbar legible over the cover.
                    LinearGradient(stops: [
                        .init(color: theme.canvas.opacity(0.72), location: 0),
                        // Light labels over a bright photo need more shade than dark ones do.
                        .init(color: theme.canvas.opacity(scheme == .dark ? 0.55 : 0.38), location: scheme == .dark ? 0.2 : 0.14),
                        .init(color: .clear, location: scheme == .dark ? 0.36 : 0.28)
                    ], startPoint: .top, endPoint: .bottom)
                    .opacity(min(1, max(0, progress)))
                }
                .clipShape(outline)
                .mask { dissolve(overlap: max(0, -gap) / side) }
                .contentShape(outline)
        }
        .buttonStyle(.plain)
        .offset(y: top)
        .frame(height: side + top + gap, alignment: .top)
        // While bouncing, keep the cover flush with the top without changing
        // the scroll view's content size. The name stays on the faded edge.
        .visualEffect { photo, proxy in
            let pull = max(0, proxy.frame(in: .named("profile-scroll")).minY)
            return photo.scaleEffect(1 + pull * stretch, anchor: .bottom)
        }
    }

    /// The photo itself becomes transparent toward its lower edge. Painting the canvas color over
    /// an opaque photo leaves a hairline where the clipped edge is antialiased.
    /// - Parameter overlap: the share of the photo's height that the name covers.
    private func dissolve(overlap: CGFloat) -> LinearGradient {
        // Finish before the name reaches the photo.
        let contact = restingGap / (restingGap + coverSide * 0.1)
        let ramp = min(1, max(0, progress / (contact * 0.85)))
        let amount = ramp * ramp * (3 - 2 * ramp)
        // Under the top of the name, leave only a trace of the photo.
        let trace = 0.06 * min(1, overlap / 0.1)
        return LinearGradient(stops: [
            .init(color: .black, location: max(0, 1 - overlap - 0.32 * amount)),
            .init(color: .black.opacity(1 - amount * (1 - trace)), location: 1 - overlap),
            .init(color: .black.opacity(1 - amount), location: 1)
        ], startPoint: .top, endPoint: .bottom)
    }
}
