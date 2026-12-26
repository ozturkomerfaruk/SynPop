import CoreGraphics
import SwiftUI

struct FlashcardStageView: View {
    let card: FlashcardCard
    let nextCard: FlashcardCard?
    let theme: LevelTheme
    let isFlipped: Bool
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
    @State private var isAnimatingExit = false
    @State private var exitTask: Task<Void, Never>?
    @State private var swipeHapticTrigger = 0
    @State private var undoHapticTrigger = 0

    private let swipeCommitDistance: CGFloat = 95
    private let swipePredictedCommitDistance: CGFloat = 190
    private let swipeScaleReference: CGFloat = 115

    private var swipeProgress: CGFloat {
        min(max(dragOffset.width / swipeScaleReference, -1), 1)
    }

    private var dragAbsProgress: CGFloat {
        abs(swipeProgress)
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                statPill(
                    title: "Sepet",
                    value: "\(unknownGroupCount)",
                    systemImage: "tray.full.fill",
                    accent: ForestColor.error,
                    surface: ForestColor.errorSurface
                )

                Spacer(minLength: 4)

                Text("Kalan \(remainingCardCount) kart")
                    .font(.system(.caption, design: .rounded, weight: .heavy))
                    .foregroundStyle(theme.primary)
                    .monospacedDigit()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        theme.primary.opacity(colorScheme == .dark ? 0.20 : 0.12),
                        in: .capsule
                    )
                    .overlay {
                        Capsule()
                            .strokeBorder(theme.border(for: colorScheme), lineWidth: 1)
                    }

                Spacer(minLength: 4)

                statPill(
                    title: "Biliyorum",
                    value: "\(knownGroupCount)",
                    systemImage: "checkmark.circle.fill",
                    accent: ForestColor.success,
                    surface: ForestColor.successSurface
                )
            }

            ZStack {
                if let nextCard {
                    peekCard(for: nextCard)
                        .scaleEffect(reduceMotion ? 0.96 : 0.94 + 0.05 * dragAbsProgress)
                        .offset(y: reduceMotion ? 10 : 12 * (1 - dragAbsProgress))
                        .opacity(0.62 + 0.34 * Double(dragAbsProgress))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                FlashcardDeckCardView(
                    card: card,
                    theme: theme,
                    isFlipped: isFlipped,
                    swipeProgress: swipeProgress,
                    onFlip: {
                        guard !isAnimatingExit && abs(dragOffset.width) < 6 else { return }
                        onFlip()
                    },
                    onSpeak: onSpeak
                )
                .id(card.id)
                .offset(
                    x: reduceMotion ? 0 : dragOffset.width,
                    y: reduceMotion ? 0 : dragOffset.height * 0.22
                )
                .rotationEffect(
                    .degrees(reduceMotion ? 0 : Double(dragOffset.width / 22))
                )
                .opacity(
                    reduceMotion && isAnimatingExit
                        ? 0
                        : 1 - Double(dragAbsProgress) * 0.12
                )
                .gesture(cardDragGesture)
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
            }
            .frame(maxWidth: 420)
            .frame(minHeight: 280, maxHeight: 390)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 14) {
                Button {
                    commitSwipe(.unknown)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .black))
                        Text("Bilmiyorum")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(ForestColor.error)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(ForestColor.errorSurface, in: .rect(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(ForestColor.error.opacity(0.42), lineWidth: 1.3)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isAnimatingExit)

                Button("Geri al", systemImage: "arrow.uturn.backward") {
                    guard canUndo, !isAnimatingExit else { return }
                    undoHapticTrigger += 1
                    onUndo()
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(canUndo ? ForestColor.textPrimary : ForestColor.textMuted)
                .frame(width: 48, height: 48)
                .background(theme.surfaceElevated(for: colorScheme), in: .circle)
                .overlay {
                    Circle()
                        .strokeBorder(theme.border(for: colorScheme), lineWidth: 1.2)
                }
                .opacity(canUndo ? 1 : 0.45)
                .buttonStyle(.plain)
                .disabled(!canUndo || isAnimatingExit)
                .accessibilityLabel("Son kartı geri al")

                Button {
                    commitSwipe(.known)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .black))
                        Text("Biliyorum")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(ForestColor.success)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(ForestColor.successSurface, in: .rect(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(ForestColor.success.opacity(0.42), lineWidth: 1.3)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isAnimatingExit)
            }
            .frame(maxWidth: 420)
            .padding(.bottom, 6)
        }
        .onChange(of: card.id) {
            exitTask?.cancel()
            exitTask = nil
            dragOffset = .zero
            isAnimatingExit = false
        }
        .onDisappear {
            exitTask?.cancel()
            exitTask = nil
        }
        .sensoryFeedback(.impact(weight: .light), trigger: swipeHapticTrigger)
        .sensoryFeedback(.selection, trigger: undoHapticTrigger)
    }

    private var cardDragGesture: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .local)
            .onChanged { value in
                guard !isAnimatingExit else { return }
                dragOffset = value.translation
            }
            .onEnded { value in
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
                            : .spring(response: 0.32, dampingFraction: 0.78)
                    ) {
                        dragOffset = .zero
                    }
                }
            }
    }

    private func commitSwipe(_ direction: FlashcardSwipeDirection) {
        guard !isAnimatingExit else { return }
        isAnimatingExit = true
        swipeHapticTrigger += 1

        let targetX: CGFloat = direction == .known ? 460 : -460
        let exitDurationMs = reduceMotion ? 115 : 175

        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.19)) {
            dragOffset = CGSize(width: targetX, height: reduceMotion ? 0 : 18)
        }

        let committedCardID = card.id
        exitTask?.cancel()
        exitTask = Task {
            try? await Task.sleep(for: .milliseconds(exitDurationMs))
            guard !Task.isCancelled, card.id == committedCardID else { return }
            exitTask = nil
            dragOffset = .zero
            isAnimatingExit = false
            onSwipe(direction)
        }
    }

    private func statPill(
        title: String,
        value: String,
        systemImage: String,
        accent: Color,
        surface: Color
    ) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(accent)
            Text("\(title): \(value)")
                .font(.system(.caption, design: .rounded, weight: .bold))
                .foregroundStyle(accent)
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(surface, in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(accent.opacity(0.28), lineWidth: 1)
        }
    }

    private func peekCard(for next: FlashcardCard) -> some View {
        VStack(spacing: 10) {
            TermLabelView(
                term: next.frontTerm,
                alignment: .center,
                font: .system(size: 28, weight: .bold, design: .rounded),
                accentColor: theme.hintAccent
            )
            .foregroundStyle(ForestColor.textMuted)
            .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(theme.surface(for: colorScheme))
                .overlay {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(theme.border(for: colorScheme), lineWidth: 1.2)
                }
        }
        .padding(.bottom, 5)
    }
}

#Preview("Gündüz") {
    let g1 = SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")])
    let g2 = SynonymGroup(terms: [SynonymTerm(raw: "cope with"), SynonymTerm(raw: "deal with"), SynonymTerm(raw: "handle (an issue)")])
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        FlashcardStageView(
            card: FlashcardCard(group: g2, frontTerm: g2.terms[0]),
            nextCard: FlashcardCard(group: g1, frontTerm: g1.terms[0]),
            theme: LevelTheme.forLevel(1),
            isFlipped: false,
            remainingCardCount: 41,
            unknownGroupCount: 4,
            knownGroupCount: 6,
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
    let g1 = SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")])
    let g2 = SynonymGroup(terms: [SynonymTerm(raw: "cope with"), SynonymTerm(raw: "deal with"), SynonymTerm(raw: "handle (an issue)")])
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        FlashcardStageView(
            card: FlashcardCard(group: g2, frontTerm: g2.terms[0]),
            nextCard: FlashcardCard(group: g1, frontTerm: g1.terms[0]),
            theme: LevelTheme.forLevel(1),
            isFlipped: true,
            remainingCardCount: 12,
            unknownGroupCount: 7,
            knownGroupCount: 14,
            canUndo: true,
            onFlip: {},
            onSwipe: { _ in },
            onUndo: {},
            onSpeak: { _ in }
        )
        .padding(.horizontal, 16)
    }
    .preferredColorScheme(.dark)
}
