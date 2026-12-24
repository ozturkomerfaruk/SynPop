import CoreGraphics
import SwiftUI

struct LevelResetMenuOverlay: View {
    private static let screenMargin: CGFloat = 16
    private static let verticalSafeMargin: CGFloat = 10
    private static let menuCardGap: CGFloat = 12
    private static let minMenuWidth: CGFloat = 176
    private static let maxMenuWidth: CGFloat = 224
    private static let liftedCardScale: CGFloat = 1.04

    let target: LevelResetMenuTarget
    var appTheme: LevelTheme = LevelTheme.forEtap(0)
    let containerSize: CGSize
    let onReset: () -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var isPresented = false
    @State private var isDismissing = false
    @State private var measuredMenuHeight: CGFloat = 48

    private var clampedCardOrigin: CGPoint {
        let maxX = max(Self.screenMargin, containerSize.width - target.cardFrame.width - Self.screenMargin)
        let maxY = max(Self.verticalSafeMargin, containerSize.height - target.cardFrame.height - Self.verticalSafeMargin)
        return CGPoint(
            x: min(max(target.cardFrame.minX, Self.screenMargin), maxX),
            y: min(max(target.cardFrame.minY, Self.verticalSafeMargin), maxY)
        )
    }

    private var displayCardFrame: CGRect {
        CGRect(origin: clampedCardOrigin, size: target.cardFrame.size)
    }

    private var menuWidth: CGFloat {
        let available = max(140, containerSize.width - Self.screenMargin * 2)
        let preferred = max(displayCardFrame.width + 20, Self.minMenuWidth)
        return min(available, min(preferred, Self.maxMenuWidth))
    }

    private var placesMenuAbove: Bool {
        let neededBelow = displayCardFrame.maxY + Self.menuCardGap + measuredMenuHeight + Self.verticalSafeMargin
        let canPlaceAbove = displayCardFrame.minY - Self.menuCardGap - measuredMenuHeight >= Self.verticalSafeMargin
        return neededBelow > containerSize.height && canPlaceAbove
    }

    private var menuOrigin: CGPoint {
        let idealX = displayCardFrame.midX - (menuWidth / 2)
        let maxX = max(Self.screenMargin, containerSize.width - menuWidth - Self.screenMargin)
        let clampedX = min(max(idealX, Self.screenMargin), maxX)

        let rawY: CGFloat
        if placesMenuAbove {
            rawY = displayCardFrame.minY - Self.menuCardGap - measuredMenuHeight
        } else {
            rawY = displayCardFrame.maxY + Self.menuCardGap
        }
        let maxY = max(Self.verticalSafeMargin, containerSize.height - measuredMenuHeight - Self.verticalSafeMargin)
        let clampedY = min(max(rawY, Self.verticalSafeMargin), maxY)

        return CGPoint(x: clampedX, y: clampedY)
    }

    private var scrimOpacity: Double {
        let maxOpacity = colorScheme == .dark ? 0.52 : 0.24
        return isPresented ? maxOpacity : 0
    }

    private var presentAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.16)
            : .spring(duration: 0.26, bounce: 0.18)
    }

    private var dismissAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.12)
            : .easeOut(duration: 0.15)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: dismissWithAnimation) {
                Color.black
                    .opacity(scrimOpacity)
            }
            .buttonStyle(.plain)
            .ignoresSafeArea()
            .accessibilityLabel("Menüyü kapat")

            LevelCardContentView(
                level: target.level,
                appTheme: appTheme,
                isUnlocked: true,
                isCompleted: target.isCompleted,
                isCurrentFrontier: target.isCurrentFrontier,
                stars: target.stars,
                accuracy: target.accuracy,
                checkpoint: target.checkpoint,
                isElevatedPreview: true
            )
            .frame(width: displayCardFrame.width, height: displayCardFrame.height)
            .scaleEffect(isPresented && !reduceMotion ? Self.liftedCardScale : 1.0)
            .offset(x: displayCardFrame.minX, y: displayCardFrame.minY)
            .onTapGesture(perform: dismissWithAnimation)
            .accessibilityHidden(true)

            Button(role: .destructive, action: triggerReset) {
                HStack(spacing: 12) {
                    Text("Resetle")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .foregroundStyle(ForestColor.error)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ForestColor.error)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 46)
            }
            .buttonStyle(ResetMenuRowButtonStyle())
            .frame(width: menuWidth)
            .background(appTheme.surfaceElevated(for: colorScheme), in: .rect(cornerRadius: 16, style: .continuous))
            .clipShape(.rect(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        appTheme.border(for: colorScheme),
                        lineWidth: 1
                    )
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.44 : 0.15),
                radius: 18,
                y: 8
            )
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                if newHeight > 0 && abs(newHeight - measuredMenuHeight) > 0.5 {
                    measuredMenuHeight = newHeight
                }
            }
            .scaleEffect(
                isPresented || reduceMotion ? 1.0 : 0.88,
                anchor: placesMenuAbove ? .bottom : .top
            )
            .opacity(isPresented ? 1 : 0)
            .offset(x: menuOrigin.x, y: menuOrigin.y)
            .accessibilityLabel("\(target.level.title) ilerlemesini resetle")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityAction(.escape, dismissWithAnimation)
        .onAppear {
            withAnimation(presentAnimation) {
                isPresented = true
            }
        }
    }

    private func triggerReset() {
        guard !isDismissing else { return }
        isDismissing = true
        withAnimation(dismissAnimation) {
            isPresented = false
        } completion: {
            onReset()
        }
    }

    private func dismissWithAnimation() {
        guard !isDismissing else { return }
        isDismissing = true
        withAnimation(dismissAnimation) {
            isPresented = false
        } completion: {
            onDismiss()
        }
    }
}

#Preview("Gündüz") {
    let sampleLevel = GameLevel(
        number: 1,
        groups: [SynonymGroup(terms: [SynonymTerm(raw: "indispensable"), SynonymTerm(raw: "essential")])],
        theme: LevelTheme.forLevel(1)
    )
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        LevelResetMenuOverlay(
            target: LevelResetMenuTarget(
                level: sampleLevel,
                isCompleted: true,
                isCurrentFrontier: false,
                stars: 3,
                accuracy: 96,
                checkpoint: nil,
                cardFrame: CGRect(x: 138, y: 150, width: 116, height: 118)
            ),
            containerSize: CGSize(width: 393, height: 760),
            onReset: {},
            onDismiss: {}
        )
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    let sampleLevel = GameLevel(
        number: GameLevel.dailyNumber,
        groups: [SynonymGroup(terms: [SynonymTerm(raw: "debunk"), SynonymTerm(raw: "refute")])],
        theme: .daily
    )
    ZStack {
        SynPopBackground(theme: LevelTheme.forLevel(1))
        LevelResetMenuOverlay(
            target: LevelResetMenuTarget(
                level: sampleLevel,
                isCompleted: false,
                isCurrentFrontier: true,
                stars: 0,
                accuracy: nil,
                checkpoint: LevelCheckpoint(
                    levelNumber: 0,
                    roundGroupIDs: [["a"], ["b"]],
                    completedEtapCount: 1,
                    completedSteps: 25,
                    mistakes: 1,
                    maxStreak: 12,
                    streak: 5
                ),
                cardFrame: CGRect(x: 16, y: 150, width: 116, height: 118)
            ),
            containerSize: CGSize(width: 393, height: 760),
            onReset: {},
            onDismiss: {}
        )
    }
    .preferredColorScheme(.dark)
}
