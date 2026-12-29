import SwiftUI

/// El dedo que recorre los lomos. Los que tiene cerca salen del estante, más cuanto más cerca.
@MainActor
@Observable
final class SpineSwipe {
    /// Posición del dedo en el espacio de la librería, o `nil` si no está pasando por los lomos.
    private(set) var finger: CGPoint?
    /// Libro que tiene justo debajo.
    private(set) var bookID: UUID?
    /// Fuerza del toque al pasar por él, de 0 a 1.
    @ObservationIgnored private(set) var tapIntensity = 0.0

    func move(to point: CGPoint, frames: [UUID: CGRect]) {
        finger = point
        let book = frames.first { Self.lift(frame: $0.value, finger: point) == Self.maxLift }
        if let book { tapIntensity = Self.tapIntensity(thickness: book.value.width) }
        if book?.key != bookID { bookID = book?.key }
    }

    func end() {
        finger = nil
        bookID = nil
    }

    /// Los tomos gordos se notan más que los finos.
    nonisolated static func tapIntensity(thickness: CGFloat) -> Double {
        0.55 + 0.45 * min(max((thickness - 28) / 36, 0), 1)
    }

    nonisolated static let maxLift: CGFloat = 30
    /// Hasta dónde se nota el dedo a cada lado.
    nonisolated private static let reach: CGFloat = 60

    /// Cuánto sobresale un lomo: todo bajo el dedo y cada vez menos hacia los lados. Los de otros estantes no se mueven.
    nonisolated static func lift(frame: CGRect, finger: CGPoint) -> CGFloat {
        guard finger.y >= frame.minY - maxLift, finger.y <= frame.maxY else { return 0 }
        let distance = max(frame.minX - finger.x, finger.x - frame.maxX, 0)
        let closeness = max(1 - distance / reach, 0)
        return maxLift * closeness * closeness
    }
}

/// Sube el lomo según el dedo. Es un modificador aparte para que al moverlo no se redibuje el lomo entero.
struct SpineLift: ViewModifier {
    let swipe: SpineSwipe
    let frame: () -> CGRect?

    func body(content: Content) -> some View {
        let lift = swipe.finger.flatMap { finger in frame().map { SpineSwipe.lift(frame: $0, finger: finger) } } ?? 0
        content
            .scaleEffect(1 + lift / SpineSwipe.maxLift * 0.05, anchor: .bottom)
            .shadow(color: .black.opacity(lift / SpineSwipe.maxLift * 0.4), radius: 6, y: 4)
            .offset(y: -lift)
            .animation(.spring(duration: 0.28, bounce: 0.25), value: lift)
    }
}

/// Un toque háptico al pasar de un libro a otro.
struct SpineSwipeFeedback: ViewModifier {
    let swipe: SpineSwipe

    func body(content: Content) -> some View {
        content.sensoryFeedback(trigger: swipe.bookID) { _, new in
            new == nil ? nil : .impact(flexibility: .rigid, intensity: swipe.tapIntensity)
        }
    }
}

/// Arrastre solo horizontal: en vertical no empieza, así que el scroll de la librería sigue igual.
struct SpineSwipeGesture: UIGestureRecognizerRepresentable {
    let space: String
    let onMove: (CGPoint) -> Void
    let onEnd: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onMove(context.converter.location(in: .named(space)))
        case .ended, .cancelled, .failed: onEnd()
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}
