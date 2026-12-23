import SwiftUI

extension View {
    /// Artwork behind the title bar that fades into the page, instead of ending at a hard line.
    func dissolvingArtwork(sideways: Bool = false) -> some View { modifier(DissolvingArtwork(sideways: sideways)) }

    /// Lets the artwork dissolve under the title bar as the page scrolls.
    @ViewBuilder func softTopEdge() -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectStyle(.soft, for: .top) } else { self }
    }
}

private struct DissolvingArtwork: ViewModifier {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let sideways: Bool

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                // Keeps the title bar legible over any artwork.
                LinearGradient(stops: [
                    .init(color: theme.canvas.opacity(typeSize.isAccessibilitySize ? 0.96 : 0.88), location: 0),
                    .init(color: theme.canvas.opacity(typeSize.isAccessibilitySize ? 0.92 : 0.72), location: typeSize.isAccessibilitySize ? 0.6 : 0.45),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
                .frame(height: 124)
            }
            .clipped()
            .mask {
                LinearGradient(stops: [
                    .init(color: .black, location: 0.54),
                    .init(color: .black.opacity(0.08), location: 0.88),
                    .init(color: .clear, location: 1)
                ], startPoint: sideways ? .leading : .top, endPoint: sideways ? .trailing : .bottom)
            }
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The club's next few events, for pages whose own subject is finished or short.
struct UpcomingClubEvents: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let now: Date
    var excluding: String? = nil

    var body: some View {
        let next = store.upcomingEvents(at: now).filter { $0.id != excluding }.prefix(3)
        if !next.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Next at " + store.club.name).font(BrandTypography.title3).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(next) { item in
                        if item.id != next.first?.id { Divider().padding(.leading, typeSize.isAccessibilitySize ? 14 : 76) }
                        NavigationLink { EventDetailView(eventID: item.id) } label: { UpcomingRow(event: item) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("next-event-" + item.id)
                    }
                }
                .background(theme.surface, in: .rect(cornerRadius: 20))
            }
        }
    }
}

private struct UpcomingRow: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let event: ClubEvent

    var body: some View {
        HStack(spacing: 14) {
            if !typeSize.isAccessibilitySize { EventDateTile(date: event.startsAt) }
            VStack(alignment: .leading, spacing: 4) {
                Text(event.title).font(.headline).foregroundStyle(theme.ink)
                Text(event.location).font(.subheadline)
                Text(event.startsAt.formatted(date: typeSize.isAccessibilitySize ? .abbreviated : .omitted, time: .shortened))
                    .font(.caption)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).accessibilityHidden(true)
        }
        .foregroundStyle(theme.ink.opacity(0.76))
        .padding(.horizontal, 14).padding(.vertical, 13)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
