import SwiftUI
import UIKit

extension View {
    /// Hold, then slide: reports where the finger is, and nil when it lifts. A plain swipe still scrolls.
    @ViewBuilder
    func scrub(_ position: @escaping (CGFloat?) -> Void) -> some View {
        if #available(iOS 18, *) {
            gesture(HoldAndSlide(position: position))
        } else {
            gesture(LongPressGesture(minimumDuration: 0.2)
                .sequenced(before: DragGesture(minimumDistance: 0))
                .onChanged { if case .second(true, let drag?) = $0 { position(drag.location.x) } }
                .onEnded { _ in position(nil) })
        }
    }
}

/// UIKit's long press gets along with the scroll views around it.
@available(iOS 18, *)
private struct HoldAndSlide: UIGestureRecognizerRepresentable {
    var position: (CGFloat?) -> Void

    /// Holding a chart reads it, even inside a card that can be held and dragged.
    final class Priority: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ press: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            !(other is UIPanGestureRecognizer)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Priority { Priority() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.15
        press.delegate = context.coordinator
        return press
    }

    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
        switch press.state {
        case .began, .changed: position(context.converter.localLocation.x)
        default: position(nil)
        }
    }
}
