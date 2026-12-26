import SwiftUI

struct CardFlipFaceModifier: ViewModifier, Animatable {
    var angle: Double
    let isBack: Bool

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        let normalized = ((angle.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        let showingBack = normalized >= 90 && normalized < 270
        let isVisible = isBack ? showingBack : !showingBack

        content
            .opacity(isVisible ? 1 : 0)
            .allowsHitTesting(isVisible)
            .accessibilityHidden(!isVisible)
            .rotation3DEffect(
                .degrees(isBack ? angle - 180 : angle),
                axis: (x: 0, y: 1, z: 0),
                perspective: 0.52
            )
    }
}
