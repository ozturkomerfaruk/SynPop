import SwiftUI

struct FlashcardSummaryView: View {
    private enum ListTab: Hashable {
        case unknown
        case known
    }

    let etapNumber: Int
    let unknownGroups: [SynonymGroup]
    let knownGroups: [SynonymGroup]
    let nextEtapNumber: Int?
    let theme: LevelTheme
    let onToggleGroup: (String) -> Void
    let onSpeak: (SynonymTerm) -> Void
    let onContinue: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabIndicatorNamespace
    @State private var selectedTab: ListTab = .unknown
    @State private var toggleHapticTrigger = 0

    private var ctaTitle: String {
        if unknownGroups.isEmpty {
            if let nextEtapNumber {
                return "Etap \(nextEtapNumber)’e Geç"
            }
            return "Bölümü Tamamla"
        }
        return "Çalışmaya Başla (\(unknownGroups.count))"
    }

    private var ctaIcon: String {
        if unknownGroups.isEmpty {
            return nextEtapNumber != nil ? "arrow.right" : "checkmark.circle.fill"
        }
        return "play.fill"
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 4) {
                tabButton(
                    tab: .unknown,
                    title: "Çalışılacak",
                    count: unknownGroups.count
                )
                tabButton(
                    tab: .known,
                    title: "Bildiğim",
                    count: knownGroups.count
                )
            }
            .padding(4)
            .background(theme.surfaceMuted(for: colorScheme), in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
            }
            .padding(.top, 6)

            // Both tabs stay mounted in a ZStack (at most 25 groups combined) so switching tabs
            // is a pure GPU opacity crossfade with zero ForEach diffing or ScrollView height churn.
            ZStack {
                tabScrollContent(groups: unknownGroups, isBasketTab: true)
                    .opacity(selectedTab == .unknown ? 1 : 0)
                    .allowsHitTesting(selectedTab == .unknown)
                    .accessibilityHidden(selectedTab != .unknown)

                tabScrollContent(groups: knownGroups, isBasketTab: false)
                    .opacity(selectedTab == .known ? 1 : 0)
                    .allowsHitTesting(selectedTab == .known)
                    .accessibilityHidden(selectedTab != .known)
            }
            .animation(.easeOut(duration: reduceMotion ? 0.12 : 0.16), value: selectedTab)
            .frame(maxHeight: .infinity)

            Button(action: onContinue) {
                HStack(spacing: 8) {
                    Text(ctaTitle)
                        .monospacedDigit()
                    Image(systemName: ctaIcon)
                        .font(.system(size: 14, weight: .bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
            }
            .buttonStyle(ArcadeButtonStyle(theme: theme, cornerRadius: 16))
            .padding(.bottom, 4)
        }
        .sensoryFeedback(.selection, trigger: toggleHapticTrigger)
    }

    @ViewBuilder
    private func tabScrollContent(groups: [SynonymGroup], isBasketTab: Bool) -> some View {
        ScrollView {
            if groups.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: isBasketTab ? "checkmark.seal.fill" : "checklist")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(isBasketTab ? ForestColor.success : ForestColor.textMuted)

                    Text(isBasketTab ? "Hepsini Biliyorsun!" : "Bildiğin kelime yok")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(ForestColor.textPrimary)

                    if isBasketTab {
                        Text("Etap \(etapNumber) için çalışılacak kelime kalmadı.")
                            .font(.system(.subheadline, design: .rounded, weight: .medium))
                            .foregroundStyle(ForestColor.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 52)
                .frame(maxWidth: .infinity)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(groups) { group in
                        FlashcardBasketGroupRow(
                            group: group,
                            isInBasket: isBasketTab,
                            theme: theme,
                            onToggle: {
                                toggleHapticTrigger += 1
                                withAnimation(reduceMotion ? .easeInOut(duration: 0.14) : .snappy(duration: 0.22)) {
                                    onToggleGroup(group.id)
                                }
                            },
                            onSpeak: onSpeak
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .scrollIndicators(.hidden)
    }

    private func tabButton(
        tab: ListTab,
        title: String,
        count: Int
    ) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            guard selectedTab != tab else { return }
            withAnimation(reduceMotion ? .easeInOut(duration: 0.14) : .spring(duration: 0.24, bounce: 0)) {
                selectedTab = tab
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .lineLimit(1)
                Text("\(count)")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? theme.primary : ForestColor.textMuted)
            }
            .foregroundStyle(isSelected ? ForestColor.textPrimary : ForestColor.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background {
                if isSelected {
                    Capsule()
                        .fill(theme.surfaceElevated(for: colorScheme))
                        .matchedGeometryEffect(id: "summaryTabPill", in: tabIndicatorNamespace)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

#Preview("Gündüz — Çalışılacaklar Var") {
    let unknown = [
        SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")]),
        SynonymGroup(terms: [SynonymTerm(raw: "cope with"), SynonymTerm(raw: "deal with"), SynonymTerm(raw: "handle (an issue)"), SynonymTerm(raw: "manage (a difficulty)")]),
        SynonymGroup(terms: [SynonymTerm(raw: "employ (a method)"), SynonymTerm(raw: "use")]),
        SynonymGroup(terms: [SynonymTerm(raw: "elusive"), SynonymTerm(raw: "hard to find")]),
    ]
    let known = [
        SynonymGroup(terms: [SynonymTerm(raw: "demanding (task)"), SynonymTerm(raw: "challenging")]),
    ]
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        FlashcardSummaryView(
            etapNumber: 1,
            unknownGroups: unknown,
            knownGroups: known,
            nextEtapNumber: 2,
            theme: LevelTheme.forLevel(1),
            onToggleGroup: { _ in },
            onSpeak: { _ in },
            onContinue: {}
        )
        .padding(.horizontal, 14)
    }
    .preferredColorScheme(.light)
}

#Preview("Gece — Hepsini Biliyorsun") {
    let known = [
        SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")]),
        SynonymGroup(terms: [SynonymTerm(raw: "demanding (task)"), SynonymTerm(raw: "challenging")]),
    ]
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        FlashcardSummaryView(
            etapNumber: 2,
            unknownGroups: [],
            knownGroups: known,
            nextEtapNumber: 3,
            theme: LevelTheme.forLevel(1),
            onToggleGroup: { _ in },
            onSpeak: { _ in },
            onContinue: {}
        )
        .padding(.horizontal, 14)
    }
    .preferredColorScheme(.dark)
}
