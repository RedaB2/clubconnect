import SwiftUI

struct FirstRunIntroduction: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 41
    @AccessibilityFocusState private var focusedHeading: Int?
    @State private var page = 0

    let onFinish: () -> Void

    // These examples are available offline and are independent of the signed-in club.
    private static let sample = CommunityState.sample()

    var body: some View {
        GeometryReader { screen in page(in: screen.size) }
            .background(theme.canvas.ignoresSafeArea())
            .tint(theme.accent)
            .onChange(of: page) { _, newPage in focusedHeading = newPage }
    }

    private func page(in screen: CGSize) -> some View {
        let columns = AccountLayout.usesColumns(in: screen, typeSize: typeSize)
        // The wordmark, the text and the button share one leading edge.
        let column: CGFloat = columns ? 844 : 440
        return VStack(spacing: 0) {
            AccountWordmark()
                .frame(maxWidth: column, minHeight: 44, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, AccountLayout.margin)

            GeometryReader { geometry in
                TabView(selection: $page) {
                    introduction(0, title: "Stay in the loop.",
                        detail: "Catch board updates, vote in polls and RSVP to events from your community feed.",
                        size: geometry.size, columns: columns) {
                        if let event = Self.sample.events.first {
                            IntroductionEvent(club: Self.sample.club, event: event)
                        }
                    }
                    .tag(0)
                    introduction(1, title: "One pass for every club.",
                        detail: "RSVP to an event and show your member pass at the door. On iPhone, you can keep it in Apple Wallet.",
                        size: geometry.size, columns: columns) {
                        if let attendee = Self.sample.members.first(where: { $0.id == Self.sample.myID }) {
                            IntroductionPass(attendee: attendee.name)
                        }
                    }
                    .tag(1)
                    introduction(2, title: "Meet your club’s alumni.",
                        detail: "Find people who share your interests. Say hello in the community chat or send a private message.",
                        size: geometry.size, columns: columns) {
                        if let member = Self.sample.members.first(where: { $0.id == "demo-yasmin" }) {
                            IntroductionConversation(member: member)
                        }
                    }
                    .tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }

            VStack(spacing: 4) {
                IntroductionPageIndicator(page: page, select: move)
                    .frame(width: 100, height: 44)
                HStack(spacing: 12) {
                    if page > 0 {
                        Button { move(to: page - 1) } label: {
                            Image(systemName: "chevron.backward").font(.headline)
                                // The bordered style adds 14, which makes it as tall as the main button.
                                .frame(minWidth: 42, minHeight: 42)
                        }
                        .buttonStyle(.bordered).buttonBorderShape(.circle)
                        .accessibilityLabel("Back")
                        .accessibilityIdentifier("intro-back")
                    }
                    if page < 2 {
                        AccountAction("Next") { move(to: page + 1) }
                            .accessibilityIdentifier("intro-next")
                    } else {
                        AccountAction("Get started", action: onFinish)
                            .accessibilityIdentifier("intro-finish")
                    }
                }
                .frame(maxWidth: columns ? 360 : .infinity)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: column)
            .padding(.horizontal, AccountLayout.margin)
            .padding(.bottom, 10)
        }
    }

    private func move(to value: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) { page = value }
    }

    private func introduction<Preview: View>(_ index: Int, title: LocalizedStringKey, detail: LocalizedStringKey,
                                              size: CGSize, columns: Bool, @ViewBuilder preview: () -> Preview) -> some View {
        let heading = VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(BrandTypography.fixed(size: titleSize))
                .tracking(-0.8).displayLineHeight()
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("intro-page-" + String(index))
                .accessibilityFocused($focusedHeading, equals: index)
            Text(detail).font(.body).foregroundStyle(theme.ink.opacity(0.8))
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)

        return ScrollView {
            Group {
                if columns {
                    HStack(spacing: 44) {
                        heading.frame(maxWidth: 360)
                        // Takes what the heading leaves, so the pair spans the column exactly.
                        preview().frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: 844)
                } else {
                    VStack(spacing: 26) {
                        if typeSize.isAccessibilitySize { heading }
                        preview()
                        if !typeSize.isAccessibilitySize { heading }
                    }
                    .frame(maxWidth: 440)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, AccountLayout.margin)
            .padding(.vertical, 16)
            .frame(minHeight: size.height, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityHidden(page != index)
    }
}

/// UIPageControl provides the native adjustable VoiceOver action as well as direct dot navigation.
private struct IntroductionPageIndicator: UIViewRepresentable {
    @Environment(\.brandTheme) private var theme
    let page: Int
    let select: (Int) -> Void

    final class Coordinator: NSObject {
        var select: (Int) -> Void

        init(select: @escaping (Int) -> Void) { self.select = select }

        @objc func changed(_ control: UIPageControl) { select(control.currentPage) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(select: select) }

    func makeUIView(context: Context) -> UIPageControl {
        let control = UIPageControl()
        control.numberOfPages = 3
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return control
    }

    func updateUIView(_ control: UIPageControl, context: Context) {
        context.coordinator.select = select
        control.currentPage = page
        control.currentPageIndicatorTintColor = UIColor(theme.accent)
        control.pageIndicatorTintColor = UIColor(theme.ink.opacity(0.32))
    }
}

private struct IntroductionEvent: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let club: Club
    let event: ClubEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.aspectRatio(1.85, contentMode: .fit)
                .overlay { Image("Gathering").resizable().scaledToFill() }
                .clipped().accessibilityHidden(true)
            HStack(alignment: .center, spacing: 13) {
                if !typeSize.isAccessibilitySize { EventDateTile(date: event.startsAt) }
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(club.name) · Sample event")
                        .font(.caption.weight(.semibold)).foregroundStyle(theme.accent)
                    Text(event.title)
                        .font(BrandTypography.title2).foregroundStyle(theme.ink)
                    Text(event.location)
                        .font(.subheadline).foregroundStyle(theme.ink.opacity(0.78))
                    Text(event.startsAt.formatted(date: typeSize.isAccessibilitySize ? .abbreviated : .omitted, time: .shortened))
                        .font(.footnote.weight(.medium)).foregroundStyle(theme.ink.opacity(0.78))
                }
            }
            .padding(16)
        }
        .background(theme.surface)
        .clipShape(.rect(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(theme.ink.opacity(0.12), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}

private struct IntroductionPass: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let attendee: String

    // This encodes a plain sample description and cannot be used for admission.
    private static let code = MemberBarcode.image(payload: "CampuSync illustrated pass")

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("CampuSync").font(.headline)
                    Spacer()
                    Label("Sample pass", systemImage: "person.crop.rectangle").font(.subheadline)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("CampuSync").font(.headline)
                    Label("Sample pass", systemImage: "person.crop.rectangle").font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.vertical, 14)
            .foregroundStyle(BrandTheme.label(on: theme.accent))
            .background(theme.accent)

            VStack(alignment: .leading, spacing: 6) {
                Text(attendee).font(BrandTypography.title).foregroundStyle(theme.ink)
                Text("Member pass").font(.subheadline.weight(.medium)).foregroundStyle(theme.ink)
            }
            .padding(20)

            Canvas { context, size in
                var line = Path()
                line.move(to: CGPoint(x: 0, y: 0.5))
                line.addLine(to: CGPoint(x: size.width, y: 0.5))
                context.stroke(line, with: .color(theme.ink.opacity(0.36)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .frame(height: 1)
            .overlay(alignment: .leading) { notch.offset(x: -8) }
            .overlay(alignment: .trailing) { notch.offset(x: 8) }
            .accessibilityHidden(true)

            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 18))
            layout {
                if let code = Self.code {
                    Image(decorative: code, scale: 1)
                        .interpolation(.none).resizable().scaledToFit().padding(5)
                        .frame(width: 74, height: 74)
                        .background(.white, in: .rect(cornerRadius: 6))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label("Event check-in", systemImage: "qrcode.viewfinder")
                        .font(.caption.weight(.semibold)).foregroundStyle(theme.accent)
                    Text("Show your code at the door").font(.headline).foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 13)
        }
        .background(theme.surface)
        .clipShape(.rect(cornerRadius: 19))
        .overlay {
            RoundedRectangle(cornerRadius: 19).strokeBorder(theme.ink.opacity(0.14), lineWidth: 1)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var notch: some View {
        Circle().fill(theme.canvas).frame(width: 16, height: 16)
    }
}

private struct IntroductionConversation: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let member: Member

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 14))
            layout {
                MemberPortrait(name: member.name, imageData: member.photoData, diameter: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sample conversation").font(.caption.weight(.semibold)).foregroundStyle(theme.accent)
                    Text(member.name)
                        .font(BrandTypography.title3)
                    Text("\(member.major) · Alumni")
                        .font(.subheadline.weight(.medium)).foregroundStyle(theme.ink.opacity(0.82))
                }
            }
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(theme.wash)

            VStack(spacing: 11) {
                message("How did you find your first engineering role?", fromStudent: true)
                message("I met a mentor at a club event. Happy to share what helped!", fromStudent: false)
            }
            .padding(17)
        }
        .background(theme.surface)
        .clipShape(.rect(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(theme.ink.opacity(0.12), lineWidth: 1) }
        .accessibilityElement(children: .contain)
    }

    private func message(_ text: LocalizedStringKey, fromStudent: Bool) -> some View {
        let margin: CGFloat = typeSize.isAccessibilitySize ? 8 : 32
        let shape = UnevenRoundedRectangle(topLeadingRadius: 17, bottomLeadingRadius: fromStudent ? 17 : 4,
            bottomTrailingRadius: fromStudent ? 4 : 17, topTrailingRadius: 17)
        return HStack(spacing: 0) {
            if fromStudent { Spacer(minLength: margin) }
            Text(text)
                .font(.subheadline)
                .foregroundStyle(fromStudent ? BrandTheme.label(on: theme.accent) : theme.ink)
                .padding(.horizontal, 13).padding(.vertical, 9)
                .background(fromStudent ? theme.accent : theme.canvas, in: shape)
                .accessibilityLabel(fromStudent ? Text("Student") : Text(member.name))
                .accessibilityValue(Text(text))
            if !fromStudent { Spacer(minLength: margin) }
        }
    }
}
