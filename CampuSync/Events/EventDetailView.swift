import SwiftUI

struct EventDetailView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var height
    @State private var sheet: EventSheet?
    @State private var confirmingCancellation = false
    @State private var reserving = false
    @State private var errorText: String?
    let eventID: String

    var body: some View {
        Group {
            if let event = store.events.first(where: { $0.id == eventID }) {
                details(event)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            if store.isPreview {
                                ShareLink(item: event.shareText, subject: Text(event.title)) {
                                    Label("Share event", systemImage: "square.and.arrow.up")
                                }
                            } else {
                                ShareLink(item: store.eventURL(event.id), subject: Text(event.title), message: Text(event.shareText)) {
                                    Label("Share event", systemImage: "square.and.arrow.up")
                                }
                            }
                        }
                        if store.isAdmin && event.canceledAt == nil {
                            ToolbarItem(placement: .primaryAction) {
                                Menu {
                                    if event.acceptsCheckIn {
                                        Button { sheet = .checkIn } label: { Label("Check in members", systemImage: "qrcode.viewfinder") }
                                    }
                                    Button { sheet = .edit } label: { Label("Edit event", systemImage: "pencil") }
                                    if event.endsAt > .now {
                                        Button("Cancel event", systemImage: "calendar.badge.minus", role: .destructive) {
                                            confirmingCancellation = true
                                        }
                                    }
                                } label: {
                                    Label("Manage event", systemImage: "ellipsis.circle")
                                }
                            }
                        }
                    }
                    .confirmationDialog("Cancel this event?", isPresented: $confirmingCancellation, titleVisibility: .visible) {
                        Button("Cancel event", role: .destructive) {
                            Task {
                                do { try await store.cancelEvent(event.id) }
                                catch { errorText = error.localizedDescription }
                            }
                        }
                        Button("Keep event", role: .cancel) {}
                    } message: {
                        Text("Members will see the cancellation. Check-in will close for this event.")
                    }
                    .onChange(of: event.canceledAt) { _, canceled in
                        if canceled != nil, sheet != .ticket, sheet != .attendees { sheet = nil }
                    }
                    .sheet(item: $sheet) { route in
                        switch route {
                        case .edit:
                            if store.isAdmin { EventEditorView(event: event) }
                        case .calendar:
                            EventCalendarEditor(title: event.title, start: event.startsAt, end: event.endsAt,
                                                location: event.location, notes: event.summary, url: store.isPreview ? nil : store.eventURL(event.id)) { sheet = nil }
                        case .ticket:
                            EventRSVPView(eventID: event.id)
                        case .checkIn:
                            if store.isAdmin { EventCheckInView(event: event) }
                        case .attendees:
                            if store.isAdmin { EventAttendeesView(event: event) }
                        }
                    }
            } else {
                ContentUnavailableView("Event unavailable", systemImage: "calendar.badge.exclamationmark",
                                       description: Text("This event may have been removed from the club calendar."))
            }
        }
        .navigationTitle("Event")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Event update failed", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorText ?? "") }
    }

    private func details(_ event: ClubEvent) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !typeSize.isAccessibilitySize, height != .compact, let artwork = event.bundledArtwork {
                    Rectangle()
                        .fill(theme.wash)
                        .frame(height: 178)
                        .overlay { Image(artwork).resizable().scaledToFill() }
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text([store.club.name, event.category].filter { !$0.isEmpty }.joined(separator: "  ·  ").uppercased())
                        .font(.caption.weight(.bold)).tracking(1.1).foregroundStyle(theme.accent)
                    if event.canceledAt != nil {
                        Label("Event canceled", systemImage: "calendar.badge.minus")
                            .font(.headline).foregroundStyle(theme.ink)
                    }
                    Text(event.title)
                        .foregroundStyle(theme.ink)
                        .font(BrandTypography.largeTitle)
                        .accessibilityAddTraits(.isHeader)
                }

                if typeSize.isAccessibilitySize, hasTicket(for: event) || (event.canceledAt == nil && event.endsAt > .now) {
                    ticketAction(event)
                }

                VStack(alignment: .leading, spacing: 16) {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(event.startsAt.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
                                .font(.headline)
                            Text(event.timeRange).font(.subheadline).foregroundStyle(Color.primary.opacity(0.68))
                        }
                    } icon: { Image(systemName: "calendar").foregroundStyle(theme.accent) }
                    Divider()
                    Label {
                        Text(event.location).font(.headline)
                    } icon: { Image(systemName: "mappin.and.ellipse").foregroundStyle(theme.accent) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 17))
                if let attendance = store.attendance(of: event.id) {
                    EventAttendanceRow(attendance: attendance) { sheet = .attendees }
                }
                if event.canceledAt == nil, event.endsAt > .now {
                    Button { sheet = .calendar } label: {
                        Label("Add to Calendar", systemImage: "calendar.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    .tint(theme.ink)
                }
                if !event.summary.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("About this event").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        Text(event.summary).font(.body).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .background(theme.canvas)
        .refreshable { await store.refresh() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !typeSize.isAccessibilitySize, hasTicket(for: event) || (event.canceledAt == nil && event.endsAt > .now) {
                ticketAction(event)
                    .frame(maxWidth: 700)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(theme.canvas)
            }
        }
    }

    private func hasTicket(for event: ClubEvent) -> Bool {
        store.tickets.contains { $0.eventID == event.id }
    }

    private var ticketLabelColor: Color { BrandTheme.label(on: theme.accent) }

    private func ticketAction(_ event: ClubEvent) -> some View {
        Group {
            if hasTicket(for: event) {
                Button { sheet = .ticket } label: {
                    Label("View RSVP", systemImage: "calendar.badge.checkmark")
                        .foregroundStyle(ticketLabelColor).frame(maxWidth: .infinity)
                }
            } else {
                Button { Task { await rsvp(to: event) } } label: {
                    Group {
                        if reserving { ProgressView().tint(ticketLabelColor) }
                        else { Label("RSVP", systemImage: "calendar.badge.plus").foregroundStyle(ticketLabelColor) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(reserving)
            }
        }
        .font(.headline)
        .controlSize(.large)
        .buttonStyle(.borderedProminent)
    }

    @MainActor private func rsvp(to event: ClubEvent) async {
        guard !reserving else { return }
        reserving = true
        defer { reserving = false }
        do {
            try await store.setRSVP(eventID: event.id, attending: true)
            sheet = .ticket
        } catch {
            errorText = error.localizedDescription
        }
    }

    private enum EventSheet: String, Identifiable {
        case edit, calendar, ticket, checkIn, attendees
        var id: Self { self }
    }
}

extension ClubEvent {
    // The demonstration photo is associated with the seeded coffee gathering.
    var bundledArtwork: String? {
        id == "a1000000-0000-4000-8000-000000000001" ? "Gathering" : nil
    }

    var shareText: String {
        [canceledAt == nil ? title : "Canceled · " + title, startsAt.formatted(date: .complete, time: .omitted), timeRange, location, summary]
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    var timeRange: String {
        let sameDay = Calendar.current.isDate(startsAt, inSameDayAs: endsAt)
        let start = startsAt.formatted(date: .omitted, time: .shortened)
        let end = endsAt.formatted(date: sameDay ? .omitted : .abbreviated, time: .shortened)
        return "\(start) – \(end)"
    }
}
