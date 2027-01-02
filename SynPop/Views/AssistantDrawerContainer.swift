import CoreGraphics
import SwiftUI

struct AssistantDrawerContainer<Content: View>: View {
    private static var edgeActivationWidth: CGFloat { 32 }
    private static var maxDrawerWidth: CGFloat { 420 }
    private static var drawerWidthRatio: CGFloat { 0.88 }
    private static var velocityThreshold: CGFloat { 380 }
    private static var opposingVelocityCeiling: CGFloat { 250 }
    private static var openCommitThreshold: CGFloat { 0.30 }
    private static var closeCommitThreshold: CGFloat { 0.70 }

    @Binding var isOpen: Bool
    let assistant: WordAssistantModel
    let theme: LevelTheme
    var isEdgeOpenEnabled: Bool = true
    let onPrepareOpen: () -> AssistantContext
    var onSpeakTerm: (SynonymTerm) -> Void = { _ in }
    var onDidClose: () -> Void = {}
    @ViewBuilder let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var containerWidth: CGFloat = 0
    @State private var activeContext: AssistantContext?
    @State private var visualProgress: CGFloat = 0
    @State private var targetOpen = false
    @State private var isDragging = false
    @State private var dragStartedOpen = false
    @State private var dragStartProgress: CGFloat = 0
    @State private var dismissKeyboardTrigger = 0
    @State private var closeGeneration = 0

    private var drawerWidth: CGFloat {
        guard containerWidth > 0 else { return 340 }
        return min(containerWidth * Self.drawerWidthRatio, Self.maxDrawerWidth)
    }

    private var maxScrimOpacity: Double {
        colorScheme == .dark ? 0.54 : 0.32
    }

    private var isInteractiveOverlayActive: Bool {
        activeContext != nil && (visualProgress > 0.01 || isDragging)
    }

    private var drawerAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.2)
            : .spring(duration: 0.32, bounce: 0.0)
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            content
                .ignoresSafeArea(.keyboard)
                .accessibilityHidden(targetOpen)

            // Subtle trailing-edge indicator mirroring the system home bar
            if isEdgeOpenEnabled {
                Capsule()
                    .fill(theme.primary.opacity(colorScheme == .dark ? 0.34 : 0.26))
                    .frame(width: 4, height: 42)
                    .padding(.trailing, 3)
                    .opacity(Double(max(0, 1 - visualProgress * 3)))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            // Dimmed backdrop scrim
            Button(action: closeDrawer) {
                Color.black
                    .opacity(maxScrimOpacity * Double(visualProgress))
            }
            .buttonStyle(.plain)
            .ignoresSafeArea()
            .accessibilityLabel("Kelime Asistanını Kapat")
            .allowsHitTesting(isInteractiveOverlayActive)
            .accessibilityHidden(!targetOpen)

            // Right-side slide-over drawer
            ZStack(alignment: .leading) {
                if let context = activeContext {
                    WordAssistantView(
                        assistant: assistant,
                        context: context,
                        dismissKeyboardTrigger: dismissKeyboardTrigger,
                        onSpeakTerm: onSpeakTerm,
                        onClose: closeDrawer
                    )
                    .transition(.identity)

                    Capsule()
                        .fill(ForestColor.textMuted.opacity(colorScheme == .dark ? 0.42 : 0.34))
                        .frame(width: 4, height: 38)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: drawerWidth)
            .frame(maxHeight: .infinity)
            .background {
                if activeContext != nil {
                    Rectangle()
                        .fill(theme.backgroundBottom(for: colorScheme))
                        .ignoresSafeArea()
                        .shadow(
                            color: Color.black.opacity((colorScheme == .dark ? 0.48 : 0.18) * Double(visualProgress)),
                            radius: 22,
                            x: -6,
                            y: 0
                        )
                        .transition(.identity)
                }
            }
            .overlay(alignment: .leading) {
                if activeContext != nil {
                    Rectangle()
                        .fill(theme.border(for: colorScheme))
                        .frame(width: 1)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.identity)
                }
            }
            .offset(x: reduceMotion ? 0 : drawerWidth * (1 - visualProgress))
            .opacity(reduceMotion ? Double(visualProgress) : 1)
            .allowsHitTesting(isInteractiveOverlayActive)
            .accessibilityHidden(!targetOpen)
            .accessibilityAction(.escape, closeDrawer)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if abs(newWidth - containerWidth) > 0.5 {
                containerWidth = newWidth
            }
        }
        .gesture(
            TrailingDrawerPanGesture(
                isDrawerOpen: targetOpen,
                isEdgeOpenEnabled: isEdgeOpenEnabled,
                containerWidth: containerWidth,
                edgeActivationWidth: Self.edgeActivationWidth,
                onBegan: handlePanBegan,
                onChanged: handlePanChanged,
                onEnded: handlePanEnded
            )
        )
        .onChange(of: isOpen, initial: true) { _, newValue in
            guard newValue != targetOpen else { return }
            if newValue {
                openDrawer()
            } else {
                closeDrawer()
            }
        }
    }

    private func openDrawer(refreshContext: Bool = true) {
        closeGeneration += 1
        targetOpen = true
        if !isOpen {
            isOpen = true
        }
        if refreshContext || activeContext == nil {
            activeContext = onPrepareOpen()
        }
        withAnimation(drawerAnimation) {
            visualProgress = 1
        }
    }

    private func closeDrawer() {
        closeGeneration += 1
        let expectedGeneration = closeGeneration
        dismissKeyboardTrigger += 1
        targetOpen = false
        if isOpen {
            isOpen = false
        }
        withAnimation(drawerAnimation) {
            visualProgress = 0
        } completion: {
            finalizeCloseIfNeeded(expectedGeneration: expectedGeneration)
        }
    }

    private func handlePanBegan(startedOpen: Bool) {
        closeGeneration += 1
        isDragging = true
        dragStartedOpen = startedOpen
        dragStartProgress = visualProgress

        if startedOpen {
            dismissKeyboardTrigger += 1
        } else {
            activeContext = onPrepareOpen()
        }
    }

    private func handlePanChanged(translationX: CGFloat) {
        let width = max(drawerWidth, 1)
        let nextProgress = dragStartProgress - (translationX / width)
        visualProgress = min(max(nextProgress, 0), 1)
    }

    private func handlePanEnded(translationX: CGFloat, velocityX: CGFloat, cancelled: Bool) {
        let width = max(drawerWidth, 1)
        let currentProgress = min(max(dragStartProgress - (translationX / width), 0), 1)
        visualProgress = currentProgress
        isDragging = false

        let shouldOpen: Bool
        if cancelled {
            shouldOpen = dragStartedOpen
        } else if dragStartedOpen {
            let shouldClose = velocityX > Self.velocityThreshold
                || (velocityX >= -Self.opposingVelocityCeiling && currentProgress <= Self.closeCommitThreshold)
            shouldOpen = !shouldClose
        } else {
            shouldOpen = velocityX < -Self.velocityThreshold
                || (velocityX <= Self.opposingVelocityCeiling && currentProgress >= Self.openCommitThreshold)
        }

        if shouldOpen {
            openDrawer(refreshContext: false)
        } else {
            closeDrawer()
        }
    }

    private func finalizeCloseIfNeeded(expectedGeneration: Int) {
        guard closeGeneration == expectedGeneration, !targetOpen, !isDragging, visualProgress == 0 else {
            return
        }
        activeContext = nil
        onDidClose()
    }
}

#Preview("Gündüz") {
    @Previewable @State var isOpen = true
    AssistantDrawerContainer(
        isOpen: $isOpen,
        assistant: WordAssistantModel(previewMessages: []),
        theme: LevelTheme.forLevel(1),
        onPrepareOpen: {
            AssistantContext(
                theme: LevelTheme.forLevel(1),
                levelTitle: "Bölüm 1",
                visibleTerms: [
                    SynonymTerm(raw: "indispensable"),
                    SynonymTerm(raw: "employ (a method)"),
                    SynonymTerm(raw: "engender"),
                ]
            )
        }
    ) {
        ZStack {
            SynPopBackground(theme: LevelTheme.forLevel(1))
            Button("Asistanı Aç") {
                isOpen = true
            }
            .buttonStyle(ArcadeButtonStyle(theme: LevelTheme.forLevel(1)))
            .frame(maxWidth: 220)
        }
    }
    .preferredColorScheme(.light)
}

#Preview("Gece") {
    @Previewable @State var isOpen = true
    AssistantDrawerContainer(
        isOpen: $isOpen,
        assistant: WordAssistantModel(
            previewMessages: [
                AssistantMessage(
                    role: .user,
                    text: "\"indispensable\" ne demek?",
                    lookupRawTerm: "indispensable"
                ),
                AssistantMessage(
                    role: .assistant,
                    text: "Good sleep is indispensable for long-term memory.\n*(İyi uyku uzun süreli hafıza için vazgeçilmezdir.)*\n\nClean drinking water remains indispensable for public health.\n*(Temiz içme suyu halk sağlığı için vazgeçilmez olmaya devam ediyor.)*"
                ),
            ]
        ),
        theme: LevelTheme.forLevel(1),
        onPrepareOpen: {
            AssistantContext(
                theme: LevelTheme.forLevel(1),
                levelTitle: "Bölüm 1",
                visibleTerms: [
                    SynonymTerm(raw: "indispensable"),
                    SynonymTerm(raw: "employ (a method)"),
                    SynonymTerm(raw: "engender"),
                ]
            )
        }
    ) {
        ZStack {
            SynPopBackground(theme: LevelTheme.forLevel(1))
            Button("Asistanı Aç") {
                isOpen = true
            }
            .buttonStyle(ArcadeButtonStyle(theme: LevelTheme.forLevel(1)))
            .frame(maxWidth: 220)
        }
    }
    .preferredColorScheme(.dark)
}
