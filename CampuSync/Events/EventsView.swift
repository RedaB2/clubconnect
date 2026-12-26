import SwiftUI

struct EventsView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let showEvent: (String) -> Void
    @State private var showingPass = false
    @State private var filter: EventFilter = .upcoming
    @State private var creating = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            eventList(at: clock.date)
        }
        .sheet(isPresented: $showingPass) { MemberPassView() }
        .sheet(isPresented: $creating) {
            EventEditorView(event: nil) { id in
                filter = .upcoming
                showEvent(id)
            }
        }
    }

    private func eventList(at now: Date) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if typeSize.isAccessibilitySize {
                    filterPicker.pickerStyle(.menu).accessibilityIdentifier("event-filter-menu")
                } else {
                    filterPicker.pickerStyle(.segmented)
                }

                let events = filter == .upcoming ? store.upcomingEvents(at: now)
                    : store.events.filter { $0.endsAt <= now }.sorted { $0.startsAt > $1.startsAt }
                let registrations = Set(store.tickets.map(\.eventID))
                let mine = events.filter { registrations.contains($0.id) }
                let other = events.filter { !registrations.contains($0.id) }
                let canceled = filter == .upcoming
                    ? store.events.filter { $0.canceledAt != nil && $0.endsAt > now }.sorted { $0.startsAt < $1.startsAt }
                    : []
                let canceledRSVPs = canceled.filter { registrations.contains($0.id) }
                if events.isEmpty && canceled.isEmpty {
                    ContentUnavailableView(filter.emptyTitle, systemImage: "calendar", description: Text(filter.emptyDescription))
                        .padding(.vertical, 44)
                }
                if !canceledRSVPs.isEmpty { eventRows(canceledRSVPs, title: "Canceled events") }
                if !mine.isEmpty {
                    eventRows(mine, title: filter == .upcoming ? "You’re going" : "Your RSVPs")
                }
                if filter == .upcoming, mine.isEmpty, let next = other.first {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Up next").font(BrandTypography.title2).accessibilityAddTraits(.isHeader)
                        Button { showEvent(next.id) } label: { FeaturedEventCard(event: next) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("event-" + next.id)
                    }
                    if other.count > 1 { eventRows(Array(other.dropFirst()), title: "More events") }
                } else if !other.isEmpty {
                    eventRows(other, title: filter == .upcoming ? "More events" : "Past events")
                }
                let canceledOthers = canceled.filter { !registrations.contains($0.id) }
                if !canceledOthers.isEmpty { eventRows(canceledOthers, title: "Other cancellations") }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 740)
            .frame(maxWidth: .infinity)
        }
        .background(theme.canvas)
        .refreshable { await store.refresh() }
        .navigationTitle("My events")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Member pass", systemImage: "qrcode") { showingPass = true }
                    .accessibilityIdentifier("events-member-pass")
            }
        }
        .toolbar {
            if store.isAdmin {
                ToolbarItem(placement: createPlacement) {
                    Button { creating = true } label: {
                        Label("Create event", systemImage: "plus")
                    }
                }
            }
        }
    }

    private var createPlacement: ToolbarItemPlacement {
        if #available(iOS 27, *) { return .topBarPinnedTrailing }
        return .primaryAction
    }

    private var filterPicker: some View {
        Picker("Show events", selection: $filter) {
            ForEach(EventFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
    }

    private func eventRows(_ events: [ClubEvent], title: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(BrandTypography.title2).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(events) { event in
                    if event.id != events.first?.id { Divider().padding(.leading, 76) }
                    Button { showEvent(event.id) } label: {
                        EventListRow(event: event, ticket: store.tickets.first { $0.eventID == event.id }, attendance: store.attendance(of: event.id))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("event-\(event.id)")
                }
            }
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 20))
        }
    }

}

private enum EventFilter: String, CaseIterable {
    case upcoming = "Upcoming"
    case past = "Past"

    var emptyTitle: String { self == .upcoming ? "No upcoming events" : "No past events" }
    var emptyDescription: String {
        self == .upcoming ? "Check back for the next gathering." : "Gatherings appear here after they end."
    }
}

private struct FeaturedEventCard: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let event: ClubEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !typeSize.isAccessibilitySize {
                ZStack(alignment: .topLeading) {
                    if let artwork = event.bundledArtwork {
                        Rectangle().fill(theme.wash)
                            .overlay { Image(artwork).resizable().scaledToFill() }
                            .clipped()
                    } else {
                        LinearGradient(colors: [theme.wash, theme.surface],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay { ClubBadge(club: store.club, side: 76) }
                    }
                    EventDateTile(date: event.startsAt, onImage: true).padding(14)
                }
                .frame(height: 176)
            }

            VStack(alignment: .leading, spacing: 7) {
                if typeSize.isAccessibilitySize {
                    Text(event.startsAt.formatted(.dateTime.month(.abbreviated).day()))
                        .font(.subheadline.weight(.semibold))
                } else if !event.category.isEmpty {
                    Text(event.category.uppercased())
                        .font(.caption2.weight(.bold)).tracking(1.2)
                        .foregroundStyle(theme.accent)
                }
                Text(event.title)
                    .font(BrandTypography.title)
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Label(event.location, systemImage: "mappin")
                    .font(.subheadline).foregroundStyle(Color.primary.opacity(0.68))
                if let attendance = store.attendance(of: event.id) {
                    Label(attendance.summary, systemImage: "person.2")
                        .font(.subheadline).foregroundStyle(Color.primary.opacity(0.68))
                }
            }
            .padding(18)
        }
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .contentShape(RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }
}

private struct EventListRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let event: ClubEvent

    let ticket: EventTicket?
    /// Only for organizers.
    let attendance: EventAttendance?

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(event.title).font(.headline)
            if event.canceledAt != nil {
                Text("Canceled").font(.subheadline.weight(.semibold))
            } else if let ticket {
                Text(ticket.status(for: event))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
            }
            Text(event.location).font(.subheadline).foregroundStyle(Color.primary.opacity(0.68))
            Text(event.startsAt.formatted(date: .omitted, time: .shortened))
                .font(.caption).foregroundStyle(Color.primary.opacity(0.68))
            if let attendance {
                Text(attendance.summary).font(.caption.weight(.semibold)).foregroundStyle(Color.primary.opacity(0.68))
            }
        }
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    Text(event.startsAt.formatted(.dateTime.month(.wide).day())).font(.subheadline.bold())
                    summary
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 14) {
                    EventDateTile(date: event.startsAt)
                    summary
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct EventDateTile: View {
    @Environment(\.brandTheme) private var theme
    let date: Date
    var onImage = false
    @ScaledMetric(relativeTo: .body) private var minWidth: CGFloat = 48

    var body: some View {
        VStack(spacing: 1) {
            Text(date.formatted(.dateTime.month(.abbreviated)).uppercased())
                .font(.caption2.weight(.bold))
            Text(date.formatted(.dateTime.day()))
                .font(.system(.title3, design: .rounded, weight: .bold))
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 5)
        .frame(minWidth: minWidth)
        .foregroundStyle(onImage ? theme.ink : theme.secondaryAccent)
        .background(onImage ? theme.surface : theme.wash, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
    }
}
