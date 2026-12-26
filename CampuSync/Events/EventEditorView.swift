import SwiftUI

struct EventEditorView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ClubEvent
    @State private var original: ClubEvent
    @State private var saving = false
    @State private var needs = AccountNeeds<Place>()
    @FocusState private var typing: Place?
    private let isNew: Bool
    let onSave: (String) -> Void

    init(event: ClubEvent?, onSave: @escaping (String) -> Void = { _ in }) {
        let start = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        let initial = event ?? ClubEvent(
            title: "", summary: "", location: "", startsAt: start,
            endsAt: start.addingTimeInterval(3_600), category: "General"
        )
        _draft = State(initialValue: initial)
        _original = State(initialValue: initial)
        isNew = event == nil
        self.onSave = onSave
    }

    private enum Place { case title, location, category, starts, ends, summary }

    private var missing: [AccountNeed<Place>] {
        var needs: [AccountNeed<Place>] = []
        func check(_ text: String, at place: Place, limit: Int, _ request: String) {
            if text.eventTextLength > limit { needs.append(.init(place, request, typing: place, isPressing: true)) }
        }
        if draft.title.communityTrimmed.isEmpty { needs.append(.init(.title, "Add a title first.", typing: .title)) }
        check(draft.title, at: .title, limit: 160, "Use 160 characters or fewer for the title.")
        if draft.location.communityTrimmed.isEmpty { needs.append(.init(.location, "Say where it is first.", typing: .location)) }
        check(draft.location, at: .location, limit: 300, "Use 300 characters or fewer for the location.")
        check(draft.category, at: .category, limit: 80, "Use 80 characters or fewer for the category.")
        if draft.endsAt <= draft.startsAt {
            needs.append(.init(.ends, "Choose an end time after the start.", typing: nil, isPressing: true))
        } else if isNew, draft.endsAt <= .now {
            needs.append(.init(.ends, "Choose an end time that hasn’t passed.", typing: nil, isPressing: true))
        }
        check(draft.summary, at: .summary, limit: 6_000, "Use 6,000 characters or fewer for the description.")
        return needs
    }

    var body: some View {
        let need = needs.shown(missing)
        NavigationStack {
            AccountPage(title: isNew ? "New event" : "Edit event",
                        detail: isNew ? "Everyone in \(store.club.name) sees it on Home and can RSVP." : "Members see your changes right away.",
                        reply: needs.failure.map { .problem($0) }, typing: typing, need: need,
                        attempt: needs.attempt, isBusy: saving) {
                VStack(alignment: .leading, spacing: 18) {
                    AccountTextField(label: "Event title", text: $draft.title, place: .title, focus: $typing, prompt: "Coffee hour", need: need)
                        .submitLabel(.next).onSubmit { typing = .location }
                    AccountTextField(label: "Location", text: $draft.location, place: .location, focus: $typing, prompt: "Building and room", need: need)
                        .submitLabel(.next).onSubmit { typing = .category }
                    AccountTextField(label: "Category", text: $draft.category, place: .category, focus: $typing, prompt: "General", need: need)
                        .submitLabel(.done)
                }
                .padding(.top, 24)
                AccountHeading("When")
                VStack(alignment: .leading, spacing: 10) {
                    AccountDateField(label: "Starts", selection: $draft.startsAt)
                        .onChange(of: draft.startsAt) { oldStart, newStart in
                            if newStart >= draft.endsAt {
                                draft.endsAt = newStart.addingTimeInterval(max(3_600, draft.endsAt.timeIntervalSince(oldStart)))
                            }
                        }
                    AccountLabeled(label: "", place: .ends, need: need) {
                        AccountDateField(label: "Ends", selection: $draft.endsAt, earliest: draft.startsAt)
                    }
                }
                AccountHeading("About this event")
                AccountTextField(label: "Event description", text: $draft.summary, place: .summary, focus: $typing,
                                 prompt: "What should members know?", need: need, lines: 3...9)
            } actions: {
                AccountAction(isNew ? "Publish" : "Save", busyTitle: saving ? (isNew ? "Publishing…" : "Saving…") : nil) { Task { await save() } }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DiscardingCancelButton(hasChanges: draft != original).disabled(saving)
                }
            }
            .keepsUnsavedChanges(draft != original, saving: saving)
            .onChange(of: draft) { needs.failure = nil }
        }
    }

    @MainActor private func save() async {
        guard !saving else { return }
        if let need = needs.ask(missing) { typing = need.typing; return }
        guard store.isAdmin else {
            needs.failure = "Only the owner and admins can \(isNew ? "publish" : "change") events."
            return
        }
        typing = nil
        saving = true
        defer { saving = false }
        var event = draft
        event.title = event.title.communityTrimmed
        event.summary = event.summary.communityTrimmed
        event.location = event.location.communityTrimmed
        let category = event.category.communityTrimmed
        event.category = category.isEmpty ? "General" : category
        do {
            try await store.saveEvent(event)
            dismiss()
            onSave(event.id)
        } catch {
            needs.failure = error.localizedDescription
        }
    }
}

private extension String {
    var eventTextLength: Int {
        communityTrimmed.unicodeScalars.count
    }
}
