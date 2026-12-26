import CoreGraphics
import SwiftUI

struct LevelResetMenuOverlay: View {
    private static let screenMargin: CGFloat = 16
    private static let verticalSafeMargin: CGFloat = 10
    private static let menuCardGap: CGFloat = 12
    private static let compactMinMenuWidth: CGFloat = 176
    private static let compactMaxMenuWidth: CGFloat = 224
    private static let expandedMinMenuWidth: CGFloat = 232
    private static let expandedMaxMenuWidth: CGFloat = 264
    private static let liftedCardScale: CGFloat = 1.04

    let target: LevelResetMenuTarget
    var appTheme: LevelTheme = LevelTheme.forEtap(0)
    let containerSize: CGSize
    let onSelectEtap: (Int) -> Void
    let onResetCurrentEtap: () -> Void
    let onReset: () -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var isPresented = false
    @State private var isDismissing = false
    @State private var measuredMenuHeight: CGFloat = 48

    private var hasExtendedMenu: Bool {
        target.showsEtapPicker || target.canResetCurrentEtapOnly
    }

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
        let minWidth = hasExtendedMenu ? Self.expandedMinMenuWidth : Self.compactMinMenuWidth
        let maxWidth = hasExtendedMenu ? Self.expandedMaxMenuWidth : Self.compactMaxMenuWidth
        let preferred = max(displayCardFrame.width + 20, minWidth)
        return min(available, min(preferred, maxWidth))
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

    private var fullResetTitle: String {
        if hasExtendedMenu {
            return target.level.isDaily ? "Günlüğü Resetle" : "Bölümü Resetle"
        }
        return "Resetle"
    }

    private var etapGridColumns: [GridItem] {
        let count = min(4, max(2, target.totalEtapCount))
        return Array(repeating: GridItem(.flexible(), spacing: 7), count: count)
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

            VStack(spacing: 0) {
                if target.showsEtapPicker {
                    etapPickerSection
                    menuDivider
                }

                if target.canResetCurrentEtapOnly, let etapNumber = target.currentEtapNumber {
                    Button(action: triggerResetCurrentEtap) {
                        HStack(spacing: 12) {
                            Text(Self.resetEtapTitle(for: etapNumber))
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                                .foregroundStyle(ForestColor.warning)
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(ForestColor.warning)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(ResetMenuRowButtonStyle())
                    .accessibilityLabel("\(target.level.title), \(Self.resetEtapTitle(for: etapNumber))")

                    menuDivider
                }

                Button(role: .destructive, action: triggerReset) {
                    HStack(spacing: 12) {
                        Text(fullResetTitle)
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
                .accessibilityLabel("\(target.level.title) ilerlemesini resetle")
            }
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityAction(.escape, dismissWithAnimation)
        .onAppear {
            withAnimation(presentAnimation) {
                isPresented = true
            }
        }
    }

    private var etapPickerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ETAP SEÇ")
                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(ForestColor.textMuted)

            LazyVGrid(columns: etapGridColumns, spacing: 7) {
                ForEach(0..<target.totalEtapCount, id: \.self) { index in
                    let isUnlocked = index <= target.highestUnlockedEtapIndex
                    let isCurrent = target.activeEtapIndex == index
                    etapButton(index: index, isUnlocked: isUnlocked, isCurrent: isCurrent)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 12)
    }

    private func etapButton(index: Int, isUnlocked: Bool, isCurrent: Bool) -> some View {
        let etapNumber = index + 1
        return Button {
            guard isUnlocked else { return }
            triggerSelectEtap(index)
        } label: {
            HStack(spacing: 3) {
                if !isUnlocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .bold))
                }
                Text("\(etapNumber)")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(
                isCurrent
                    ? .white
                    : (isUnlocked ? appTheme.primary : ForestColor.textMuted)
            )
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(appTheme.gradient)
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            isUnlocked
                                ? appTheme.primary.opacity(colorScheme == .dark ? 0.18 : 0.11)
                                : appTheme.surfaceMuted(for: colorScheme)
                        )
                }
            }
            .overlay {
                if !isCurrent {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(
                            isUnlocked
                                ? appTheme.primary.opacity(colorScheme == .dark ? 0.42 : 0.28)
                                : appTheme.border(for: colorScheme).opacity(0.6),
                            lineWidth: 1
                        )
                }
            }
            .opacity(isUnlocked ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .disabled(!isUnlocked)
        .accessibilityLabel(
            isUnlocked
                ? (isCurrent ? "Etap \(etapNumber), aktif etap, baştan aç" : "Etap \(etapNumber)’den başla")
                : "Etap \(etapNumber), kilitli"
        )
    }

    private var menuDivider: some View {
        Rectangle()
            .fill(appTheme.border(for: colorScheme).opacity(0.65))
            .frame(height: 0.6)
    }

    private func triggerSelectEtap(_ index: Int) {
        guard !isDismissing else { return }
        isDismissing = true
        withAnimation(dismissAnimation) {
            isPresented = false
        } completion: {
            onSelectEtap(index)
        }
    }

    private func triggerResetCurrentEtap() {
        guard !isDismissing else { return }
        isDismissing = true
        withAnimation(dismissAnimation) {
            isPresented = false
        } completion: {
            onResetCurrentEtap()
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

    private static func resetEtapTitle(for number: Int) -> String {
        let suffix: String
        switch number % 10 {
        case 1, 5, 8:
            suffix = "’i"
        case 2, 7:
            suffix = "’yi"
        case 3, 4:
            suffix = "’ü"
        case 6:
            suffix = "’yı"
        case 9:
            suffix = "’u"
        default:
            suffix = (number == 20 || number == 50) ? "’yi" : "’u"
        }
        return "Etap \(number)\(suffix) Sıfırla"
    }
}

#Preview("Gündüz — Etap 3’te") {
    let groups = (1...100).map { i in
        SynonymGroup(terms: [SynonymTerm(raw: "w\(i)a"), SynonymTerm(raw: "w\(i)b")])
    }
    let rounds = WordLibrary.partitionIntoEtaps(groups)
    let sampleLevel = GameLevel(number: 1, groups: groups, theme: LevelTheme.forLevel(1))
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
                    levelNumber: 1,
                    roundGroupIDs: rounds.map { $0.map(\.id) },
                    completedEtapCount: 2,
                    highestReachedEtapIndex: 2,
                    completedSteps: 40,
                    mistakes: 2,
                    maxStreak: 12,
                    streak: 4,
                    resumeStage: .quiz
                ),
                cardFrame: CGRect(x: 138, y: 150, width: 116, height: 118)
            ),
            containerSize: CGSize(width: 393, height: 760),
            onSelectEtap: { _ in },
            onResetCurrentEtap: {},
            onReset: {},
            onDismiss: {}
        )
    }
    .preferredColorScheme(.light)
}

#Preview("Gece — Tamamlanmış") {
    let groups = (1...100).map { i in
        SynonymGroup(terms: [SynonymTerm(raw: "w\(i)a"), SynonymTerm(raw: "w\(i)b")])
    }
    let sampleLevel = GameLevel(number: 1, groups: groups, theme: LevelTheme.forLevel(1))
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
                cardFrame: CGRect(x: 16, y: 150, width: 116, height: 118)
            ),
            containerSize: CGSize(width: 393, height: 760),
            onSelectEtap: { _ in },
            onResetCurrentEtap: {},
            onReset: {},
            onDismiss: {}
        )
    }
    .preferredColorScheme(.dark)
}
