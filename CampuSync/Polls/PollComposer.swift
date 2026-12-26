import SwiftUI

struct PollComposer: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    let club: Club
    let onPost: (CommunityPoll) -> Void

    private struct DraftChoice: Identifiable {
        let id = UUID()
        var text = ""
    }

    @State private var pollID = UUID()
    @State private var prompt = ""
    @State private var choices = [DraftChoice(), DraftChoice()]
    @State private var days: Int? = 3
    @State private var saving = false
    @State private var needs = AccountNeeds<Place>()
    @FocusState private var typing: Place?

    private enum Place: Hashable { case question, option(UUID), days }

    private var question: String { prompt.communityTrimmed }
    private var options: [String] { choices.map { $0.text.communityTrimmed } }

    private var edited: Bool { !question.isEmpty || options.contains { !$0.isEmpty } }

    private var missing: [AccountNeed<Place>] {
        var needs: [AccountNeed<Place>] = []
        if question.isEmpty { needs.append(.init(.question, "Ask a question first.", typing: .question)) }
        if question.unicodeScalars.count > 160 {
            needs.append(.init(.question, "Use a question of up to 160 characters.", typing: .question, isPressing: true))
        }
        var seen: Set<String> = []
        for (choice, text) in zip(choices, options) {
            let place = Place.option(choice.id)
            if text.isEmpty { needs.append(.init(place, "Fill in this option first.", typing: place)) }
            else if !seen.insert(text.lowercased()).inserted {
                needs.append(.init(place, "Give each option a different name.", typing: place, isPressing: true))
            } else if text.unicodeScalars.count > 60 {
                needs.append(.init(place, "Use up to 60 characters per option.", typing: place, isPressing: true))
            }
        }
        return needs
    }

    var body: some View {
        let need = needs.shown(missing)
        NavigationStack {
            AccountPage(title: "New poll", detail: "Ask \(club.name) a question. Members see totals, never who voted for what.",
                        reply: needs.failure.map { .problem($0) }, typing: typing, need: need,
                        attempt: needs.attempt, isBusy: saving) {
                AccountTextField(label: "Question", text: $prompt, place: .question, focus: $typing,
                                 prompt: "Ask a question", need: need, lines: 1...6, identifier: "poll-prompt")
                    .padding(.top, 24)
                AccountHeading("Options")
                optionList(need)
                AccountLabeled(label: "Voting ends in", place: Place.days,
                               detail: "Members can change their vote until the poll closes.") {
                    AccountMenuField(prompt: "Voting ends in", label: "Voting ends in", selection: $days,
                                     options: [1, 3, 7]) { $0 == 1 ? "1 day" : "\($0) days" }
                }
                .padding(.top, 18)
            } actions: {
                AccountAction("Post", busyTitle: saving ? "Posting…" : nil, action: publish)
                    .accessibilityIdentifier("post-poll")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { DiscardingCancelButton(hasChanges: edited).disabled(saving) }
            }
            .onChange(of: prompt + options.joined(separator: "\n")) { needs.failure = nil }
        }
        .keepsUnsavedChanges(edited, saving: saving)
    }

    private func optionList(_ need: AccountNeed<Place>?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(choices) { choice in
                AccountLabeled(label: "", place: Place.option(choice.id), need: need) { optionField(choice.id, need: need) }
            }
            if choices.count < 5 {
                AccountTextAction("Add option") {
                    let next = DraftChoice()
                    withAnimation(AccountLayout.change(reduceMotion: reduceMotion)) { choices.append(next) }
                    typing = .option(next.id)
                }
            }
        }
    }

    private func optionField(_ id: UUID, need: AccountNeed<Place>?) -> some View {
        let place = Place.option(id)
        let position = (choices.firstIndex { $0.id == id } ?? 0) + 1
        let hint = need.message(at: place)?.text
        // Looked up by ID, because a field can still write to its option while it is being removed.
        let text = Binding(get: { choices.first { $0.id == id }?.text ?? "" }, set: { new in
            if let index = choices.firstIndex(where: { $0.id == id }) { choices[index].text = new }
        })
        return AccountField(isFocused: typing == place, onTap: { typing = place }) {
            HStack(spacing: 12) {
                Text(position, format: .number).font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(theme.accent).accessibilityHidden(true)
                TextField("Option \(position)", text: text, prompt: Text("Option \(position)").foregroundStyle(theme.placeholderInk(contrast)))
                    .focused($typing, equals: place)
                    .accessibilityLabel("Option \(position)").accessibilityHint(hint ?? "")
                    .accessibilityIdentifier("poll-option-\(position)")
                if choices.count > 2 {
                    Button {
                        withAnimation(AccountLayout.change(reduceMotion: reduceMotion)) { choices.removeAll { $0.id == id } }
                    } label: {
                        Image(systemName: "minus.circle").foregroundStyle(theme.accent)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Remove option \(position)")
                    // The larger target stays inside a field of the usual height.
                    .padding(.vertical, -8).padding(.trailing, -12)
                }
            }
        }
    }

    private func publish() {
        guard !saving else { return }
        if let need = needs.ask(missing) { typing = need.typing; return }
        saving = true
        typing = nil
        Task {
            defer { saving = false }
            do {
                let poll = try await store.publishPoll(club.id, id: pollID, prompt: question, options: options, days: days ?? 3)
                onPost(poll)
                dismiss()
            } catch { needs.failure = error.localizedDescription }
        }
    }
}
