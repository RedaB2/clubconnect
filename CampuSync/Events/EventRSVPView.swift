import SwiftUI

/// What someone holding an RSVP needs changes with time. Right after they reserve, it's the plan:
/// when, where, a calendar entry and a friend to bring. At the door, it's the code.
private enum RSVPMoment {
    case planning, door, checkedIn, attended, ended, canceled
    /// The RSVP went away, for example from another device, while the event is still open.
    case missing

    init(event: ClubEvent, ticket: EventTicket?, now: Date) {
        if event.canceledAt != nil { self = .canceled }
        else if event.endsAt <= now { self = ticket?.checkedIn == true ? .attended : .ended }
        else if ticket == nil { self = .missing }
        else if ticket?.checkedIn == true { self = .checkedIn }
        else { self = event.startsAt.addingTimeInterval(-2 * 3600) <= now ? .door : .planning }
    }

    /// The member still holds a place, so the pass, calendar and cancellation apply.
    var isOpen: Bool { self == .planning || self == .door }
    var isOver: Bool { self == .attended || self == .ended || self == .canceled }

    var symbol: String {
        switch self {
        case .planning, .door: "checkmark.circle.fill"
        case .checkedIn, .attended: "checkmark.seal.fill"
        case .ended: "clock"
        case .canceled: "calendar.badge.minus"
        case .missing: "calendar"
        }
    }

    var status: String {
        switch self {
        case .planning, .door: "You’re going"
        case .checkedIn: "Checked in"
        case .attended: "Attended"
        case .ended: "Ended"
        case .canceled: "Event canceled"
        case .missing: "No RSVP"
        }
    }
}

struct EventRSVPView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @ScaledMetric(relativeTo: .subheadline) private var statusHeight: CGFloat = 34
    @State private var cancelling = false
    @State private var saving = false
    @State private var addingToCalendar = false
    @State private var failure: String?
    @State private var arrived = false
    @State private var refreshing = false
    /// Keeps the page intact while a canceled RSVP's sheet slides away.
    @State private var released: EventTicket?
    let eventID: String

    private var event: ClubEvent? { store.events.first { $0.id == eventID } }
    private var ticket: EventTicket? { store.tickets.first { $0.eventID == eventID } ?? released }

    var body: some View {
        NavigationStack {
            GeometryReader { container in
                if let event {
                    TimelineView(.periodic(from: .now, by: 30)) { clock in
                        page(event, now: clock.date, in: container)
                    }
                } else {
                    ScrollView {
                        ContentUnavailableView("RSVP unavailable", systemImage: "calendar",
                            description: Text("This event may have been removed from the club calendar."))
                            .frame(maxWidth: .infinity, minHeight: container.size.height)
                    }
                    .refreshable { await store.refresh() }
                }
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle("Your RSVP").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $addingToCalendar) {
                if let event {
                    EventCalendarEditor(title: event.title, start: event.startsAt, end: event.endsAt,
                                        location: event.location, notes: event.summary,
                                        url: store.isPreview ? nil : store.eventURL(event.id)) { addingToCalendar = false }
                }
            }
            .confirmationDialog("Cancel your RSVP?", isPresented: $cancelling, titleVisibility: .visible) {
                Button("Cancel RSVP", role: .destructive) { Task { await release() } }
                Button("Keep RSVP", role: .cancel) {}
            } message: { Text("This releases your place at the event. You’ll keep your member pass.") }
            .alert("RSVP update failed", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(failure ?? "") }
        }
    }

    @MainActor private func release() async {
        guard !saving, let ticket else { return }
        saving = true
        released = ticket
        defer { saving = false }
        do { try await store.setRSVP(eventID: eventID, attending: false); dismiss() }
        catch {
            released = nil
            failure = error.localizedDescription
        }
    }

    @MainActor private func reserve() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do { try await store.setRSVP(eventID: eventID, attending: true) }
        catch { failure = error.localizedDescription }
    }

    // MARK: Layout

    @ViewBuilder
    private func page(_ event: ClubEvent, now: Date, in container: GeometryProxy) -> some View {
        let moment = RSVPMoment(event: event, ticket: ticket, now: now)
        if verticalSize == .compact {
            HStack(spacing: 0) {
                if !typeSize.isAccessibilitySize {
                    cover(event, moment).ignoresSafeArea()
                        .frame(width: container.size.width * 0.38)
                }
                ScrollView {
                    details(event, moment, now: now)
                        .padding(.vertical, 12)
                }
                .softTopEdge()
                .refreshable { await store.refresh() }
            }
        } else {
            let inset = container.safeAreaInsets.top
            let height = coverHeight(moment, available: container.size.height + inset)
            ScrollView {
                VStack(spacing: 0) {
                    cover(event, moment)
                        .frame(height: height)
                        .visualEffect { [reduceMotion, refreshing] art, proxy in
                            // A pull stretches the artwork, as it does on a profile. The reported position
                            // leaves out the room the scroll view holds open while it refreshes.
                            let held: CGFloat = refreshing ? 64 : 0
                            let pull = reduceMotion ? 0 : max(0, proxy.frame(in: .named("rsvp-scroll")).minY + inset) + held
                            return art.scaleEffect(1 + pull / height, anchor: .bottom)
                        }
                        .animation(nil, value: refreshing)
                        .padding(.top, -inset)
                    details(event, moment, now: now)
                        // The status sits on the artwork. The title starts where it has faded.
                        .padding(.top, -(height * 0.12 + statusHeight))
                        .padding(.bottom, 12)
                }
                .frame(minHeight: container.size.height, alignment: .top)
            }
            .coordinateSpace(name: "rsvp-scroll")
            .scrollClipDisabled()
            .softTopEdge()
            .refreshable {
                // Showing the indicator updates this page, which cancels the refresh action's own task.
                await Task {
                    refreshing = true
                    await store.refresh()
                    refreshing = false
                }.value
            }
            .overlay(alignment: .top) {
                // The artwork covers the scroll view's own spinner.
                if refreshing {
                    ProgressView().accessibilityLabel("Refreshing").accessibilityIdentifier("rsvp-refreshing").padding(10).background(theme.surface, in: Circle())
                        .padding(.top, 4)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: refreshing)
        }
    }

    private func coverHeight(_ moment: RSVPMoment, available: CGFloat) -> CGFloat {
        if typeSize.isAccessibilitySize { return min(220, available * 0.3) }
        // The pass takes this space when the doors are about to open.
        return moment == .door ? min(280, available * 0.29) : min(400, available * 0.4)
    }

    private func cover(_ event: ClubEvent, _ moment: RSVPMoment) -> some View {
        let sideways = verticalSize == .compact
        return Rectangle().fill(theme.wash)
            .overlay {
                if let artwork = event.bundledArtwork { Image(artwork).resizable().scaledToFill() }
                else { ClubCover(club: store.club) }
            }
            .saturation(moment == .canceled ? 0 : 1)
            .opacity(moment == .canceled ? 0.6 : 1)
            .dissolvingArtwork(sideways: sideways)
    }

    private func details(_ event: ClubEvent, _ moment: RSVPMoment, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            heading(event, moment)
            RSVPTicket(event: event, moment: moment, now: now, saving: saving) { Task { await reserve() } }
            if moment.isOpen { actions(event) }
            if !event.summary.isEmpty, moment != .canceled {
                VStack(alignment: .leading, spacing: 8) {
                    Text("About this event").font(BrandTypography.title3).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(event.summary).foregroundStyle(theme.ink.opacity(0.86))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if moment.isOver { UpcomingClubEvents(now: now, excluding: eventID) }
            if moment.isOpen {
                Button("Cancel RSVP", role: .destructive) { cancelling = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(saving)
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
    }

    // MARK: Sections

    private func heading(_ event: ClubEvent, _ moment: RSVPMoment) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(moment.status)
            } icon: {
                Image(systemName: moment.symbol).symbolEffect(.bounce, value: arrived)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(moment.isOver || moment == .missing ? theme.ink : theme.accent)
            .padding(.horizontal, 13).padding(.vertical, 6)
            .frame(minHeight: statusHeight)
            .background(theme.surface, in: .rect(cornerRadius: 22))
            .accessibilityIdentifier("rsvp-status")
            .onAppear { if !reduceMotion, moment.isOpen { arrived = true } }

            Text(event.title)
                .font(BrandTypography.largeTitle).foregroundStyle(theme.ink)
                // One step past this, a word like “conversation” no longer fits on a line and breaks.
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.club.name)
                        if !event.category.isEmpty { Text(event.category) }
                    }
                } else {
                    HStack(spacing: 8) {
                        ClubBadge(club: store.club, side: 24)
                        Text([store.club.name, event.category].filter { !$0.isEmpty }.joined(separator: " · "))
                    }
                }
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func actions(_ event: ClubEvent) -> some View {
        let calendar = Button { addingToCalendar = true } label: {
            RSVPAction(title: "Add to Calendar", symbol: "calendar.badge.plus")
        }
        let share = Group {
            if store.isPreview {
                ShareLink(item: event.shareText, subject: Text(event.title)) {
                    RSVPAction(title: "Share event", symbol: "square.and.arrow.up")
                }
            } else {
                ShareLink(item: store.eventURL(event.id), subject: Text(event.title), message: Text(event.shareText)) {
                    RSVPAction(title: "Share event", symbol: "square.and.arrow.up")
                }
            }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { calendar; share }.lineLimit(1).minimumScaleFactor(0.85)
            VStack(spacing: 12) { calendar; share }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Ticket

/// Date, time and place above the perforation. The stub below it is whatever comes next.
private struct RSVPTicket: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var daySize: CGFloat = 46
    @State private var pass: (code: String, image: CGImage)?
    let event: ClubEvent
    let moment: RSVPMoment
    let now: Date
    let saving: Bool
    let reserve: () -> Void

    private var stubFill: Color { moment.isOpen || moment == .missing ? theme.accent : theme.wash }

    var body: some View {
        VStack(spacing: 0) {
            if moment == .door {
                passStub
                perforation(over: theme.accent, theme.surface)
                plan
            } else {
                plan
                perforation(over: theme.surface, stubFill)
                if moment.isOpen { passStub } else if moment == .missing { reserveStub } else { note }
            }
        }
        .clipShape(.rect(cornerRadius: 24))
        .task(id: moment) {
            // The code is ready before anyone reaches the front of the line. The link to the
            // full pass stays, so a failure here costs nothing.
            guard moment == .door, pass == nil, let member = (try? await store.memberPass()) ?? store.loadedPass,
                  let image = MemberBarcode.image(payload: MemberBarcode.payload(code: member.code)) else { return }
            pass = (member.displayCode, image)
        }
    }

    private var plan: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        return layout {
            if stacked {
                Text(event.startsAt.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(BrandTypography.title3).strikethrough(moment == .canceled)
            } else { dateTile }
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    if let countdown {
                        Text(countdown).font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                    }
                    Text(event.timeRange).font(BrandTypography.title3)
                        .strikethrough(moment == .canceled)
                }
                if !event.location.isEmpty {
                    Label { Text(event.location) } icon: {
                        Image(systemName: "mappin.and.ellipse").foregroundStyle(theme.accent)
                    }
                    .font(.subheadline.weight(.medium))
                    .accessibilityElement(children: .combine)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(moment == .canceled ? theme.ink.opacity(0.72) : theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(theme.surface)
    }

    private var dateTile: some View {
        let thisYear = Calendar.current.isDate(event.startsAt, equalTo: now, toGranularity: .year)
        return VStack(spacing: 0) {
            Text(event.startsAt.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(.caption.weight(.bold)).tracking(1)
            Text(event.startsAt.formatted(.dateTime.day()))
                .font(BrandTypography.fixed(size: daySize)).padding(.vertical, -3)
            Text(event.startsAt.formatted(.dateTime.month(.abbreviated)).uppercased())
                .font(.caption.weight(.bold)).tracking(1)
            if !thisYear {
                Text(event.startsAt.formatted(.dateTime.year())).font(.caption2.weight(.semibold))
            }
        }
        .foregroundStyle(moment == .canceled ? theme.ink.opacity(0.72) : theme.secondaryAccent)
        .frame(minWidth: 62)
        .padding(.horizontal, 10).padding(.vertical, 12)
        .background(theme.wash, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(event.startsAt.formatted(date: .complete, time: .omitted))
    }

    private var countdown: String? {
        guard !moment.isOver else { return nil }
        if event.startsAt <= now { return "Happening now" }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: event.startsAt)).day ?? 0
        let minutes = Int((event.startsAt.timeIntervalSince(now) / 60).rounded(.up))
        if minutes < 60 { return "Starts in \(minutes) min" }
        return days == 0 ? "Today" : days == 1 ? "Tomorrow" : "In \(days) days"
    }

    private var passStub: some View {
        let label = BrandTheme.label(on: theme.accent)
        return VStack(spacing: 16) {
            if moment == .door, let pass {
                VStack(spacing: 10) {
                    Image(decorative: pass.image, scale: 1).interpolation(.none).resizable().scaledToFit()
                        .frame(maxWidth: 190).padding(14)
                        .background(.white, in: .rect(cornerRadius: 16))
                        .accessibilityHidden(true)
                    Text(pass.code).font(.system(.subheadline, design: .monospaced, weight: .semibold))
                        .textSelection(.enabled)
                        .accessibilityIdentifier("rsvp-pass-code")
                }
                .frame(maxWidth: .infinity)
            }
            NavigationLink { MemberPassContent().navigationTitle("Member pass") } label: {
                HStack(spacing: 14) {
                    if !typeSize.isAccessibilitySize {
                        Image(systemName: "qrcode").font(.system(size: 30, weight: .medium))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show member pass").font(.headline)
                        Text(moment == .door ? "Full pass and Apple Wallet" : "Have it ready at the door")
                            .font(.subheadline)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show member pass")
            .accessibilityHint("Opens the code organizers use to check you in")
        }
        .foregroundStyle(label)
        .padding(.horizontal, 20).padding(.vertical, 18)
        .background(theme.accent)
    }

    private var reserveStub: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("You don’t have a place").font(BrandTypography.title3)
                Text("Your RSVP is no longer on the list. You can reserve again while the event is open.")
                    .font(.subheadline)
            }
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(BrandTheme.label(on: theme.accent))
            Button(action: reserve) {
                Label("RSVP again", systemImage: "calendar.badge.plus").font(.headline)
                    .foregroundStyle(theme.ink)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(theme.surface, in: .rect(cornerRadius: 16))
            }
            .buttonStyle(.plain).disabled(saving)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.vertical, 18)
        .background(theme.accent)
    }

    private var note: some View {
        let (title, detail): (String, String) = switch moment {
        case .checkedIn: ("You’re in", "The organizers checked you in. Enjoy the event.")
        case .attended: ("You were there", "The organizers checked you in at this event.")
        case .canceled: ("This event isn’t happening", "You don’t need to cancel your RSVP. If you added the event to your calendar, remove it there.")
        default: ("No check-in recorded", event.acceptsCheckIn
            ? "Were you there? An organizer can still check you in for a day after the event."
            : "Check-in closed a day after the event ended.")
        }
        return HStack(alignment: .firstTextBaseline, spacing: 14) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: moment.symbol).font(.title2).foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(BrandTypography.title3)
                Text(detail).font(.subheadline).foregroundStyle(theme.ink.opacity(0.84))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.vertical, 18)
        .background(theme.wash)
        .accessibilityElement(children: .combine)
    }

    /// The tear line, with a half circle of canvas punched out of each side.
    private func perforation(over top: Color, _ bottom: Color) -> some View {
        VStack(spacing: 0) { top; bottom }
            .frame(height: 20)
            .overlay {
                Canvas { context, size in
                    var line = Path()
                    line.move(to: CGPoint(x: 18, y: size.height / 2))
                    line.addLine(to: CGPoint(x: size.width - 18, y: size.height / 2))
                    context.stroke(line, with: .color(theme.canvas),
                                   style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 7]))
                    for x in [0, size.width] {
                        context.fill(Path(ellipseIn: CGRect(x: x - 10, y: 0, width: 20, height: 20)), with: .color(theme.canvas))
                    }
                }
            }
            .accessibilityHidden(true)
    }
}

private struct RSVPAction: View {
    @Environment(\.brandTheme) private var theme
    let title: String
    let symbol: String

    var body: some View {
        Label { Text(title).foregroundStyle(theme.ink) } icon: {
            Image(systemName: symbol).foregroundStyle(theme.accent)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(theme.surface, in: .rect(cornerRadius: 18))
        .contentShape(.rect(cornerRadius: 18))
    }
}
