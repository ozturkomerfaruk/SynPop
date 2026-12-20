import CoreGraphics
import SwiftUI
import UIKit

struct CardLongPressGesture: UIGestureRecognizerRepresentable {
    static let minimumPressDuration: TimeInterval = 0.38
    static let allowableMovement: CGFloat = 10

    let isEnabled: Bool
    let isMenuOpen: Bool
    let cardSize: CGSize
    let onLongPressBegan: (CGRect) -> Void
    let onLongPressEnded: () -> Void

    static func warmUpHaptics() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(converter: converter)
    }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = Self.minimumPressDuration
        recognizer.allowableMovement = Self.allowableMovement
        recognizer.cancelsTouchesInView = true
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        updateCoordinator(context.coordinator)
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
        updateCoordinator(context.coordinator)
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let coordinator = context.coordinator

        switch recognizer.state {
        case .began:
            guard isEnabled, !isMenuOpen, cardSize.width > 0, cardSize.height > 0 else { return }
            coordinator.didBegin = true
            let localLocation = context.converter.location(in: .local)
            let globalLocation = context.converter.location(in: .global)
            let cardGlobalOrigin = CGPoint(
                x: globalLocation.x - localLocation.x,
                y: globalLocation.y - localLocation.y
            )
            onLongPressBegan(CGRect(origin: cardGlobalOrigin, size: cardSize))
        case .ended, .cancelled, .failed:
            guard coordinator.didBegin else { return }
            coordinator.didBegin = false
            onLongPressEnded()
        default:
            break
        }
    }

    private func updateCoordinator(_ coordinator: Coordinator) {
        coordinator.isEnabled = isEnabled
        coordinator.isMenuOpen = isMenuOpen
        coordinator.cardSize = cardSize
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let converter: CoordinateSpaceConverter
        var isEnabled = false
        var isMenuOpen = false
        var cardSize: CGSize = .zero
        var didBegin = false
        private weak var trackedScrollView: UIScrollView?
        private let feedbackPreparer = UIImpactFeedbackGenerator(style: .medium)

        init(converter: CoordinateSpaceConverter) {
            self.converter = converter
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard isEnabled, !isMenuOpen, cardSize.width > 0, cardSize.height > 0 else { return false }

            let globalPoint = touch.location(in: nil)
            let localPoint = converter.convert(globalPoint: globalPoint, to: .local)
            let isInsideCard = CGRect(origin: .zero, size: cardSize).contains(localPoint)
            if isInsideCard {
                feedbackPreparer.prepare()
            }
            return isInsideCard
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled, !isMenuOpen, cardSize.width > 0, cardSize.height > 0 else { return false }

            if let scrollView = trackedScrollView ?? Self.enclosingScrollView(for: gestureRecognizer.view),
               scrollView.isDragging || scrollView.isDecelerating {
                return false
            }

            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if let scrollView = otherGestureRecognizer.view as? UIScrollView {
                trackedScrollView = scrollView
            }
            return true
        }

        private static func enclosingScrollView(for view: UIView?) -> UIScrollView? {
            var current = view
            while let candidate = current {
                if let scrollView = candidate as? UIScrollView {
                    return scrollView
                }
                current = candidate.superview
            }
            return nil
        }
    }
}
