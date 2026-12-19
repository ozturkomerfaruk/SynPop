import SwiftUI

struct ShakeModifier: ViewModifier {
    let trigger: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content
                .keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, offset in
                    view.offset(x: offset)
                } keyframes: { _ in
                    CubicKeyframe(-10, duration: 0.055)
                    CubicKeyframe(10, duration: 0.065)
                    CubicKeyframe(-8, duration: 0.065)
                    CubicKeyframe(8, duration: 0.065)
                    CubicKeyframe(-4, duration: 0.055)
                    CubicKeyframe(0, duration: 0.055)
                }
        }
    }
}
