import CoreGraphics
import SwiftUI

struct FlashcardWordButtonStyle: ButtonStyle {
    let isDragging: Bool
    var pressedScale: CGFloat = 0.96
    var pressedOpacity: Double = 0.72

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed && !isDragging

        configuration.label
            .scaleEffect(isPressed && !reduceMotion ? pressedScale : 1)
            .opacity(isPressed ? pressedOpacity : 1)
            .animation(
                reduceMotion ? .easeOut(duration: 0.10) : .snappy(duration: 0.16),
                value: isPressed
            )
    }
}
