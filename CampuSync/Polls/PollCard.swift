import SwiftUI

struct PollCard: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let poll: CommunityPoll
    let onUpdate: (CommunityPoll) -> Void
    @State private var sending: Int?
    @State private var problem: String?

    var body: some View {
        TimelineView(.explicit([Date.distantPast, poll.closeDate])) { context in
            let closed = context.date >= poll.closeDate || Date.now >= poll.closeDate
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 10) {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 4) { heading(closed) }
                        Spacer(minLength: 0)
                    } else {
                        HStack { heading(closed) }
                    }
                    more
                }
                Text(poll.question)
                    .font(BrandTypography.title3)
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 7) {
                    ForEach(poll.choices.indices, id: \.self) { index in
                        option(index, closed: closed)
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(footer(closed)).font(.footnote).foregroundStyle(theme.ink.opacity(0.74))
                    AccountReply(message: problem.map { .problem($0) }).padding(.top, problem == nil ? 0 : 10)
                        .animation(AccountReply.animation(reduceMotion: reduceMotion), value: problem)
                }
            }
            .padding(18)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private var more: some View {
        PostActions(post: ClubPost(poll)) { actions in
            if !actions.isEmpty {
                Menu { actions } label: {
                    Image(systemName: "ellipsis").font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.ink.opacity(0.62))
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                // A full-size touch target without making the heading any taller.
                .padding(.vertical, typeSize.isAccessibilitySize ? 0 : -14).padding(.horizontal, -12)
                .accessibilityLabel("More")
                .accessibilityIdentifier("poll-\(poll.id.uuidString.lowercased())-more")
            }
        }
    }

    @ViewBuilder private func heading(_ closed: Bool) -> some View {
        Label("Poll", systemImage: "chart.bar.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(theme.accent)
        if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
        Group {
            if closed { Text("Closed") }
            else { Text("Ends \(poll.closeDate, format: .dateTime.month(.abbreviated).day().hour().minute())") }
        }
        .font(.caption).foregroundStyle(theme.ink.opacity(0.74))
    }

    private func footer(_ closed: Bool) -> String {
        let total = poll.totalVotes
        let count = total == 1 ? "1 vote" : "\(total.formatted()) votes"
        if closed { return count + " · Voting closed" }
        return count + (poll.selection == nil ? " · Choose one" : " · Tap another option to change")
    }

    private func option(_ index: Int, closed: Bool) -> some View {
        let choice = poll.choices[index]
        let selected = poll.selection == index
        let reveal = closed || poll.selection != nil
        let fraction = Double(choice.votes) / Double(max(1, poll.totalVotes))
        let percent = fraction.formatted(.percent.precision(.fractionLength(0)))

        return Button {
            guard sending == nil, !selected, !closed else { return }
            sending = index
            problem = nil
            Task {
                defer { sending = nil }
                do {
                    let updated = try await store.vote(in: poll, selection: index)
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) { onUpdate(updated) }
                } catch is CancellationError {
                    return
                } catch { problem = error.localizedDescription }
            }
        } label: {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 9))
            layout {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    if sending == index {
                        ProgressView().controlSize(.small)
                    } else if !closed || selected {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? theme.accent : theme.ink.opacity(0.5))
                    }
                    Text(choice.title)
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if reveal {
                    Text(percent).font(.subheadline.weight(.semibold)).monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText())
                }
            }
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 7).frame(minHeight: 44)
            .background {
                GeometryReader { proxy in
                    theme.accent.opacity(selected ? 0.18 : 0.09)
                        .frame(width: reveal ? proxy.size.width * fraction : 0)
                }
            }
            .background(theme.ink.opacity(0.045))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 12).strokeBorder(theme.accent, lineWidth: 1.5) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(closed || sending != nil)
        .accessibilityIdentifier("poll-\(poll.id.uuidString.lowercased())-option-\(index)")
        .accessibilityLabel(choice.title)
        .accessibilityValue(reveal ? "\(percent), \(choice.votes == 1 ? "1 vote" : "\(choice.votes) votes")" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
