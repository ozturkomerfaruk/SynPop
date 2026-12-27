import CoreGraphics
import SwiftUI

struct FlashcardStageView: View {
    let visibleCards: [FlashcardCard]
    let theme: LevelTheme
    let isFlipped: Bool
    let isSpeaking: Bool
    let remainingCardCount: Int
    let unknownGroupCount: Int
    let knownGroupCount: Int
    let canUndo: Bool
    let onFlip: () -> Void
    let onSwipe: (FlashcardSwipeDirection) -> Void
    let onUndo: () -> Void
    let onSpeak: (SynonymTerm) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGSize = .zero
    @GestureState private var isDraggingCard = false
    @State private var suppressCardTapUntil: ContinuousClock.Instant?
    @State private var isAnimatingExit = false
    @State private var exitTask: Task<Void, Never>?
    @State private var swipeHapticTrigger = 0
    @State private var undoHapticTrigger = 0

    private let swipeCommitDistance: CGFloat = 90
    private let swipePredictedCommitDistance: CGFloat = 180
    private let swipeScaleReference: CGFloat = 110

    private var topCardID: UUID? {
        visibleCards.first?.id
    }

    private var swipeProgress: CGFloat {
        min(max(dragOffset.width / swipeScaleReference, -1), 1)
    }

    private var dragAbsProgress: CGFloat {
        abs(swipeProgress)
    }

    private var leftPull: CGFloat {
        max(0, -swipeProgress)
    }

    private var rightPull: CGFloat {
        max(0, swipeProgress)
    }

    private var isCardDragging: Bool {
        isDraggingCard || abs(dragOffset.width) >= 6 || abs(dragOffset.height) >= 6
    }

    private var canHandleCardTap: Bool {
        guard !isAnimatingExit, !isCardDragging else {
            return false
        }
        if let suppressCardTapUntil, ContinuousClock.now < suppressCardTapUntil {
            return false
        }
        return true
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)

            HStack(spacing: 7) {
                Image(systemName: "rectangle.stack.fill")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(theme.primary)
                Text("\(remainingCardCount)")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(ForestColor.textPrimary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 7)
            .background(theme.surfaceElevated(for: colorScheme), in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(theme.border(for: colorScheme), lineWidth: 1.1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Kalan \(remainingCardCount) kart")
            .padding(.bottom, 14)

            ZStack {
                ForEach(Array(visibleCards.enumerated().reversed()), id: \.element.id) { depth, card in
                    deckLayer(for: card, at: depth)
                }
            }
            .frame(maxWidth: 356, minHeight: 330, idealHeight: 456, maxHeight: 468)
            .layoutPriority(1)
            .padding(.bottom, 58)

            HStack(spacing: 16) {
                compactActionPill(
                    systemImage: "xmark",
                    count: unknownGroupCount,
                    accent: ForestColor.error,
                    surface: ForestColor.errorSurface,
                    pull: leftPull,
                    accessibilityLabel: "Bilmiyorum, \(unknownGroupCount) grup"
                ) {
                    commitSwipe(.unknown)
                }

                Button("Son kartı geri al", systemImage: "arrow.uturn.backward") {
                    guard canUndo, !isAnimatingExit else { return }
                    undoHapticTrigger += 1
                    onUndo()
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(canUndo ? ForestColor.textPrimary : ForestColor.textMuted)
                .frame(width: 44, height: 44)
                .background(theme.surfaceElevated(for: colorScheme), in: .circle)
                .overlay {
                    Circle()
                        .strokeBorder(theme.border(for: colorScheme), lineWidth: 1.1)
                }
                .opacity(canUndo ? 1 : 0.34)
                .buttonStyle(.plain)
                .disabled(!canUndo || isAnimatingExit)

                compactActionPill(
                    systemImage: "checkmark",
                    count: knownGroupCount,
                    accent: ForestColor.success,
                    surface: ForestColor.successSurface,
                    pull: rightPull,
                    accessibilityLabel: "Biliyorum, \(knownGroupCount) grup"
                ) {
                    commitSwipe(.known)
                }
            }

            Spacer(minLength: 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: topCardID) {
            exitTask?.cancel()
            exitTask = nil
            dragOffset = .zero
            isAnimatingExit = false
            suppressCardTapUntil = nil
        }
        .onDisappear {
            exitTask?.cancel()
            exitTask = nil
            suppressCardTapUntil = nil
        }
        .sensoryFeedback(.impact(weight: .light), trigger: swipeHapticTrigger)
        .sensoryFeedback(.selection, trigger: undoHapticTrigger)
    }

    @ViewBuilder
    private func deckLayer(for card: FlashcardCard, at depth: Int) -> some View {
        let progress = reduceMotion ? 0 : dragAbsProgress

        if depth == 0 {
            let usesScrollableBack = isFlipped && card.backSynonyms.count > 3

            FlashcardDeckCardView(
                card: card,
                theme: theme,
                isTopCard: true,
                isFlipped: isFlipped,
                isSpeaking: isSpeaking,
                isDragging: isCardDragging,
                swipeProgress: swipeProgress,
                onFlip: {
                    guard canHandleCardTap else { return }
                    onFlip()
                },
                onSpeak: { term in
                    guard canHandleCardTap else { return }
                    onSpeak(term)
                }
            )
            .offset(
                x: reduceMotion ? 0 : dragOffset.width,
                y: reduceMotion ? 0 : dragOffset.height * 0.18
            )
            .rotationEffect(
                .degrees(reduceMotion ? 0 : Double(dragOffset.width / 20))
            )
            .opacity(
                reduceMotion && isAnimatingExit
                    ? 0
                    : 1 - Double(dragAbsProgress) * 0.08
            )
            .zIndex(10)
            .simultaneousGesture(cardDragGesture, isEnabled: !usesScrollableBack)
            .gesture(cardDragGesture, isEnabled: usesScrollableBack)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Kartı Çevir") {
                guard !isAnimatingExit else { return }
                onFlip()
            }
            .accessibilityAction(named: "Biliyorum") {
                commitSwipe(.known)
            }
            .accessibilityAction(named: "Bilmiyorum") {
                commitSwipe(.unknown)
            }
        } else if depth == 1 {
            FlashcardDeckCardView(
                card: card,
                theme: theme,
                isTopCard: false,
                isFlipped: false,
                isSpeaking: false,
                isDragging: false,
                swipeProgress: 0,
                onFlip: {},
                onSpeak: { _ in }
            )
            .scaleEffect(x: 0.94 + 0.06 * progress, y: 1)
            .offset(y: 13 * (1 - progress))
            .opacity(0.94 + 0.06 * Double(progress))
            .zIndex(Double(10 - depth))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            let effectiveDepth = CGFloat(depth) - progress
            let scaleX = max(0.76, 1.0 - 0.06 * effectiveDepth)
            let offsetY = 13 * effectiveDepth
            let opacity = depth == 2
                ? 0.84 + 0.10 * Double(progress)
                : 0.68 + 0.16 * Double(progress)

            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(depth == 2 ? theme.surface(for: colorScheme) : theme.surfaceMuted(for: colorScheme))
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(
                            theme.primary.opacity(
                                colorScheme == .dark
                                    ? (depth == 2 ? 0.36 : 0.30)
                                    : (depth == 2 ? 0.25 : 0.20)
                            ),
                            lineWidth: 1.2
                        )
                }
                .scaleEffect(x: scaleX, y: 1)
                .offset(y: offsetY)
                .opacity(opacity)
                .zIndex(Double(10 - depth))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var cardDragGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .updating($isDraggingCard) { _, state, _ in
                state = true
            }
            .onChanged { value in
                guard !isAnimatingExit else { return }
                dragOffset = value.translation
            }
            .onEnded { value in
                suppressCardTapUntil = ContinuousClock.now + .milliseconds(160)
                guard !isAnimatingExit else { return }
                let dx = value.translation.width
                let predictedDX = value.predictedEndTranslation.width

                if dx > swipeCommitDistance || predictedDX > swipePredictedCommitDistance {
                    commitSwipe(.known)
                } else if dx < -swipeCommitDistance || predictedDX < -swipePredictedCommitDistance {
                    commitSwipe(.unknown)
                } else {
                    withAnimation(
                        reduceMotion
                            ? .easeOut(duration: 0.14)
                            : .spring(response: 0.30, dampingFraction: 0.78)
                    ) {
                        dragOffset = .zero
                    }
                }
            }
    }

    private func commitSwipe(_ direction: FlashcardSwipeDirection) {
        guard !isAnimatingExit, let committedCardID = topCardID else { return }
        isAnimatingExit = true
        swipeHapticTrigger += 1

        let targetX: CGFloat = direction == .known ? 460 : -460
        let exitDuration: Double = reduceMotion ? 0.11 : 0.16

        withAnimation(.easeOut(duration: exitDuration)) {
            dragOffset = CGSize(width: targetX, height: reduceMotion ? 0 : 14)
        }

        let isFinalCard = remainingCardCount <= 1
        exitTask?.cancel()
        exitTask = Task {
            try? await Task.sleep(for: .milliseconds(Int(exitDuration * 1000) + 8))
            guard !Task.isCancelled, topCardID == committedCardID else { return }
            exitTask = nil

            var transaction = Transaction()
            transaction.disablesAnimations = true
            if isFinalCard {
                withTransaction(transaction) {
                    dragOffset = .zero
                    isAnimatingExit = false
                }
                onSwipe(direction)
            } else {
                withTransaction(transaction) {
                    dragOffset = .zero
                    isAnimatingExit = false
                    onSwipe(direction)
                }
            }
        }
    }

    private func compactActionPill(
        systemImage: String,
        count: Int,
        accent: Color,
        surface: Color,
        pull: CGFloat,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .black))
                Text("\(count)")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(accent)
            .frame(minWidth: 88, minHeight: 48)
            .padding(.horizontal, 14)
            .background(surface, in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(
                        accent.opacity(0.36 + 0.56 * Double(pull)),
                        lineWidth: 1.4 + 0.7 * pull
                    )
            }
            .scaleEffect(reduceMotion ? 1 : 1 + 0.10 * pull)
        }
        .buttonStyle(.plain)
        .disabled(isAnimatingExit)
        .accessibilityLabel(accessibilityLabel)
    }
}

#Preview("Gündüz") {
    let g1 = SynonymGroup(terms: [SynonymTerm(raw: "use"), SynonymTerm(raw: "employ (a method)")])
    let g2 = SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")])
    let g3 = SynonymGroup(terms: [SynonymTerm(raw: "cope with"), SynonymTerm(raw: "deal with")])
    let g4 = SynonymGroup(terms: [SynonymTerm(raw: "elusive"), SynonymTerm(raw: "hard to find")])
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        FlashcardStageView(
            visibleCards: [
                FlashcardCard(group: g1, frontTerm: g1.terms[0]),
                FlashcardCard(group: g2, frontTerm: g2.terms[0]),
                FlashcardCard(group: g3, frontTerm: g3.terms[0]),
                FlashcardCard(group: g4, frontTerm: g4.terms[0]),
            ],
            theme: LevelTheme.forLevel(1),
            isFlipped: false,
            isSpeaking: false,
            remainingCardCount: 52,
            unknownGroupCount: 3,
            knownGroupCount: 9,
            canUndo: true,
            onFlip: {},
            onSwipe: { _ in },
            onUndo: {},
            onSpeak: { _ in }
        )
        .padding(.horizontal, 16)
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    let g1 = SynonymGroup(terms: [SynonymTerm(raw: "use"), SynonymTerm(raw: "employ (a method)")])
    let g2 = SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")])
    let g3 = SynonymGroup(terms: [SynonymTerm(raw: "cope with"), SynonymTerm(raw: "deal with")])
    let g4 = SynonymGroup(terms: [SynonymTerm(raw: "elusive"), SynonymTerm(raw: "hard to find")])
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        FlashcardStageView(
            visibleCards: [
                FlashcardCard(group: g1, frontTerm: g1.terms[0]),
                FlashcardCard(group: g2, frontTerm: g2.terms[0]),
                FlashcardCard(group: g3, frontTerm: g3.terms[0]),
                FlashcardCard(group: g4, frontTerm: g4.terms[0]),
            ],
            theme: LevelTheme.forLevel(1),
            isFlipped: false,
            isSpeaking: true,
            remainingCardCount: 52,
            unknownGroupCount: 0,
            knownGroupCount: 0,
            canUndo: false,
            onFlip: {},
            onSwipe: { _ in },
            onUndo: {},
            onSpeak: { _ in }
        )
        .padding(.horizontal, 16)
    }
    .preferredColorScheme(.dark)
}
