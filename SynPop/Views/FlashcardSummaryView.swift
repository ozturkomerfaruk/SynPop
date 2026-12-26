import SwiftUI

struct FlashcardSummaryView: View {
    private enum ListTab: Hashable {
        case unknown
        case known
    }

    let etapNumber: Int
    let unknownGroups: [SynonymGroup]
    let knownGroups: [SynonymGroup]
    let willSkipMatch: Bool
    let nextEtapNumber: Int?
    let theme: LevelTheme
    let onToggleGroup: (String) -> Void
    let onSpeak: (SynonymTerm) -> Void
    let onContinue: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedTab: ListTab
    @State private var toggleHapticTrigger = 0

    init(
        etapNumber: Int,
        unknownGroups: [SynonymGroup],
        knownGroups: [SynonymGroup],
        willSkipMatch: Bool,
        nextEtapNumber: Int?,
        theme: LevelTheme,
        onToggleGroup: @escaping (String) -> Void,
        onSpeak: @escaping (SynonymTerm) -> Void,
        onContinue: @escaping () -> Void
    ) {
        self.etapNumber = etapNumber
        self.unknownGroups = unknownGroups
        self.knownGroups = knownGroups
        self.willSkipMatch = willSkipMatch
        self.nextEtapNumber = nextEtapNumber
        self.theme = theme
        self.onToggleGroup = onToggleGroup
        self.onSpeak = onSpeak
        self.onContinue = onContinue
        _selectedTab = State(initialValue: unknownGroups.isEmpty ? .known : .unknown)
    }

    private var totalGroupCount: Int {
        unknownGroups.count + knownGroups.count
    }

    private var displayedGroups: [SynonymGroup] {
        selectedTab == .unknown ? unknownGroups : knownGroups
    }

    private var ctaTitle: String {
        if unknownGroups.isEmpty {
            if let nextEtapNumber {
                return "Etap \(nextEtapNumber)’e Geç"
            }
            return "Bölümü Tamamla"
        }
        return "Bilmediklerimle Çalış (\(unknownGroups.count) Kelime)"
    }

    private var ctaIcon: String {
        if unknownGroups.isEmpty {
            return nextEtapNumber != nil ? "arrow.right" : "checkmark.circle.fill"
        }
        return "play.fill"
    }

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(
                                unknownGroups.isEmpty
                                    ? LinearGradient(
                                        colors: [ForestColor.success, ForestColor.secondary],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                    : theme.gradient
                            )
                            .frame(width: 42, height: 42)

                        Image(systemName: unknownGroups.isEmpty ? "checkmark.seal.fill" : "tray.full.fill")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(unknownGroups.isEmpty ? "Hepsini Biliyorsun!" : "Bilmediklerim Sepeti")
                            .font(.system(.headline, design: .rounded, weight: .black))
                            .foregroundStyle(ForestColor.textPrimary)

                        Text(
                            unknownGroups.isEmpty
                                ? "Etap \(etapNumber) içindeki \(totalGroupCount) grubun tamamını bildin."
                                : "\(totalGroupCount) gruptan \(knownGroups.count)’ini biliyorsun • \(unknownGroups.count) grup çalışılacak"
                        )
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(ForestColor.textSecondary)
                        .monospacedDigit()
                    }

                    Spacer(minLength: 0)
                }

                if !unknownGroups.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(theme.primary)
                        Text(
                            willSkipMatch
                                ? "Oyun planı: Seç • Farklıyı At"
                                : "Oyun planı: Eşleştir • Seç • Farklıyı At"
                        )
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.primary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        theme.primary.opacity(colorScheme == .dark ? 0.18 : 0.10),
                        in: .capsule
                    )
                }
            }
            .padding(14)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(theme.surfaceElevated(for: colorScheme))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(theme.border(for: colorScheme), lineWidth: 1.2)
                    }
            }

            HStack(spacing: 6) {
                tabButton(
                    tab: .unknown,
                    title: "Bilmediklerim",
                    count: unknownGroups.count,
                    accent: ForestColor.error
                )
                tabButton(
                    tab: .known,
                    title: "Bildiklerim",
                    count: knownGroups.count,
                    accent: ForestColor.success
                )
            }
            .padding(4)
            .background(theme.surfaceMuted(for: colorScheme), in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
            }

            ScrollView {
                if displayedGroups.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: selectedTab == .unknown ? "checkmark.circle.fill" : "tray")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(selectedTab == .unknown ? ForestColor.success : ForestColor.textMuted)

                        Text(
                            selectedTab == .unknown
                                ? "Sepette kelime yok"
                                : "Henüz bildiğin olarak ayrılan grup yok"
                        )
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(ForestColor.textPrimary)

                        Text(
                            selectedTab == .unknown
                                ? "Dilersen Bildiklerim sekmesinden çalışmak istediğin kelimeleri sepete ekleyebilirsin."
                                : "Sepetteki herhangi bir grubun onay ikonuna dokunarak çıkarabilirsin."
                        )
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(ForestColor.textSecondary)
                        .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 32)
                    .frame(maxWidth: .infinity)
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(displayedGroups) { group in
                            FlashcardBasketGroupRow(
                                group: group,
                                isInBasket: selectedTab == .unknown,
                                theme: theme,
                                onToggle: {
                                    toggleHapticTrigger += 1
                                    withAnimation(reduceMotion ? .easeInOut(duration: 0.14) : .snappy(duration: 0.24)) {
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

    private func tabButton(
        tab: ListTab,
        title: String,
        count: Int,
        accent: Color
    ) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            withAnimation(reduceMotion ? .easeInOut(duration: 0.14) : .snappy(duration: 0.22)) {
                selectedTab = tab
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .lineLimit(1)
                Text("\(count)")
                    .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? accent : ForestColor.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        isSelected
                            ? accent.opacity(colorScheme == .dark ? 0.24 : 0.14)
                            : theme.surface(for: colorScheme).opacity(0.65),
                        in: .capsule
                    )
            }
            .foregroundStyle(isSelected ? ForestColor.textPrimary : ForestColor.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    Capsule()
                        .fill(theme.surfaceElevated(for: colorScheme))
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.06),
                            radius: 4,
                            y: 2
                        )
                }
            }
        }
        .buttonStyle(.plain)
    }
}

#Preview("Gündüz — Sepette Kelimeler Var") {
    let unknown = [
        SynonymGroup(terms: [SynonymTerm(raw: "cope with"), SynonymTerm(raw: "deal with"), SynonymTerm(raw: "handle (an issue)")]),
        SynonymGroup(terms: [SynonymTerm(raw: "engender"), SynonymTerm(raw: "induce"), SynonymTerm(raw: "bring about")]),
        SynonymGroup(terms: [SynonymTerm(raw: "elusive"), SynonymTerm(raw: "hard to find")]),
    ]
    let known = [
        SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")]),
        SynonymGroup(terms: [SynonymTerm(raw: "demanding (task)"), SynonymTerm(raw: "challenging")]),
    ]
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        FlashcardSummaryView(
            etapNumber: 1,
            unknownGroups: unknown,
            knownGroups: known,
            willSkipMatch: false,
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
            willSkipMatch: true,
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
