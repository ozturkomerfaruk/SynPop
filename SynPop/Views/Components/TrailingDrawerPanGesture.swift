import CoreGraphics
import SwiftUI
import UIKit

struct TrailingDrawerPanGesture: UIGestureRecognizerRepresentable {
    let isDrawerOpen: Bool
    var isEdgeOpenEnabled: Bool = true
    let containerWidth: CGFloat
    let edgeActivationWidth: CGFloat
    let onBegan: (_ startedOpen: Bool) -> Void
    let onChanged: (_ translationX: CGFloat) -> Void
    let onEnded: (_ translationX: CGFloat, _ velocityX: CGFloat, _ cancelled: Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(converter: converter)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = context.coordinator
        updateCoordinator(context.coordinator)
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        updateCoordinator(context.coordinator)
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let coordinator = context.coordinator
        let rawTranslationX = context.converter.localTranslation?.x ?? recognizer.translation(in: recognizer.view).x
        let velocityX = context.converter.localVelocity?.x ?? recognizer.velocity(in: recognizer.view).x

        switch recognizer.state {
        case .began:
            let startedOpen = isDrawerOpen
            coordinator.activeStartedOpen = startedOpen
            if !startedOpen, let touchDownX = coordinator.touchDownLocalX {
                let currentX = context.converter.localLocation.x
                coordinator.initialEdgeDeltaX = min(0, (currentX - touchDownX) - rawTranslationX)
            } else {
                coordinator.initialEdgeDeltaX = 0
            }
            let effectiveTranslationX = rawTranslationX + coordinator.initialEdgeDeltaX
            onBegan(startedOpen)
            onChanged(effectiveTranslationX)
        case .changed:
            let effectiveTranslationX = rawTranslationX + coordinator.initialEdgeDeltaX
            onChanged(effectiveTranslationX)
        case .ended:
            if coordinator.activeStartedOpen != nil {
                let effectiveTranslationX = rawTranslationX + coordinator.initialEdgeDeltaX
                onEnded(effectiveTranslationX, velocityX, false)
            }
        case .cancelled, .failed:
            if coordinator.activeStartedOpen != nil {
                let effectiveTranslationX = rawTranslationX + coordinator.initialEdgeDeltaX
                onEnded(effectiveTranslationX, velocityX, true)
            }
        default:
            break
        }

        if recognizer.state == .ended || recognizer.state == .cancelled || recognizer.state == .failed {
            coordinator.activeStartedOpen = nil
            coordinator.touchDownLocalX = nil
            coordinator.initialEdgeDeltaX = 0
        }
    }

    private func updateCoordinator(_ coordinator: Coordinator) {
        coordinator.isDrawerOpen = isDrawerOpen
        coordinator.isEdgeOpenEnabled = isEdgeOpenEnabled
        coordinator.containerWidth = containerWidth
        coordinator.edgeActivationWidth = edgeActivationWidth
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let converter: CoordinateSpaceConverter
        var isDrawerOpen = false
        var isEdgeOpenEnabled = true
        var containerWidth: CGFloat = 0
        var edgeActivationWidth: CGFloat = 32
        var touchDownLocalX: CGFloat?
        var initialEdgeDeltaX: CGFloat = 0
        var activeStartedOpen: Bool?

        init(converter: CoordinateSpaceConverter) {
            self.converter = converter
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard containerWidth > 0 else { return false }

            if isDrawerOpen {
                touchDownLocalX = nil
                return !Self.isInsideTextInput(touch.view)
            }

            guard isEdgeOpenEnabled else {
                touchDownLocalX = nil
                return false
            }

            let globalPoint = touch.location(in: nil)
            let localPoint = converter.convert(globalPoint: globalPoint, to: .local)
            let isNearRightEdge = localPoint.x >= containerWidth - edgeActivationWidth
            touchDownLocalX = isNearRightEdge ? localPoint.x : nil
            return isNearRightEdge
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }

            let translation = converter.localTranslation ?? pan.translation(in: pan.view)
            let velocity = converter.localVelocity ?? pan.velocity(in: pan.view)
            let hasVelocity = abs(velocity.x) > 1 || abs(velocity.y) > 1
            let dx = hasVelocity ? velocity.x : translation.x
            let dy = hasVelocity ? velocity.y : translation.y
            let absX = abs(dx)
            let absY = abs(dy)

            if isDrawerOpen {
                // Swipe rightward to dismiss while letting vertical drags scroll chat history.
                return dx > 0 && absX > absY * 1.25
            }

            guard containerWidth > 0 else { return false }
            let startX = touchDownLocalX ?? (converter.localLocation.x - translation.x)
            let startedNearRightEdge = startX >= containerWidth - edgeActivationWidth
            let isHorizontalLeftward = dx < 0 && absX > absY * 1.15
            return startedNearRightEdge && isHorizontalLeftward
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard isDrawerOpen else { return false }
            return otherGestureRecognizer is UIPanGestureRecognizer
                && otherGestureRecognizer !== gestureRecognizer
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        private static func isInsideTextInput(_ view: UIView?) -> Bool {
            var current = view
            while let candidate = current {
                if candidate is UITextField || candidate is UITextView {
                    return true
                }
                current = candidate.superview
            }
            return false
        }
    }
}
