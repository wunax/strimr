import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Follows a finger on the Siri Remote touch surface for the whole life of the player, whatever holds the focus.
/// Not observable: the finger moving must not run the player body.
@MainActor
final class PlayerTouchMonitor {
    private var contact = PlayerTouchContact()
    private var revealWorkItem: DispatchWorkItem?

    var onBegan: () -> Void = {}
    var onReveal: () -> Void = {}
    var onEnded: () -> Void = {}

    /// The controls came up for the touch still on the surface, so its click must not count as a second action.
    var hasRevealedControls = false

    var isTouching: Bool {
        contact.isTouching
    }

    /// Whether a move command comes from a swipe rather than from a press on the clickpad.
    var isSwipeMove: Bool {
        contact.isSwipe(at: Date())
    }

    func began() {
        contact.begin()
        hasRevealedControls = false
        onBegan()
        // A click starts with a touch too, and showing the controls under it would take the focus away mid-click.
        let workItem = DispatchWorkItem { [weak self] in
            self?.reveal()
        }
        revealWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + PlayerTouchContact.revealDelay, execute: workItem)
    }

    func moved(to translation: CGPoint) {
        contact.move(to: translation)
    }

    func pressed() {
        revealWorkItem?.cancel()
        revealWorkItem = nil
        contact.press()
    }

    func ended() {
        guard contact.isTouching else { return }
        // A quick tap is over before the delay.
        let isTap = revealWorkItem != nil
        contact.end(at: Date())
        if isTap {
            reveal()
        }
        onEnded()
    }

    func cancelled() {
        revealWorkItem?.cancel()
        revealWorkItem = nil
        ended()
    }

    private func reveal() {
        revealWorkItem?.cancel()
        revealWorkItem = nil
        onReveal()
    }
}

/// Touches and presses reach the focused view's window, not the SwiftUI view, so the recognizers sit on the window.
struct PlayerTouchSurface: UIViewRepresentable {
    var monitor: PlayerTouchMonitor
    var onBegan: () -> Void
    var onReveal: () -> Void
    var onEnded: () -> Void

    func makeUIView(context _: Context) -> PlayerTouchSurfaceView {
        PlayerTouchSurfaceView(monitor: monitor)
    }

    func updateUIView(_: PlayerTouchSurfaceView, context _: Context) {
        monitor.onBegan = onBegan
        monitor.onReveal = onReveal
        monitor.onEnded = onEnded
    }

    static func dismantleUIView(_ view: PlayerTouchSurfaceView, coordinator _: ()) {
        view.detach()
    }
}

final class PlayerTouchSurfaceView: UIView {
    private let monitor: PlayerTouchMonitor
    private let touches: PlayerTouchContactRecognizer
    private let presses: PlayerPressRecognizer

    init(monitor: PlayerTouchMonitor) {
        self.monitor = monitor
        touches = PlayerTouchContactRecognizer(monitor: monitor)
        presses = PlayerPressRecognizer(monitor: monitor)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        detach()
        window?.addGestureRecognizer(touches)
        window?.addGestureRecognizer(presses)
    }

    func detach() {
        touches.view?.removeGestureRecognizer(touches)
        presses.view?.removeGestureRecognizer(presses)
        monitor.cancelled()
    }
}

/// Never recognizes, so the touches still reach the focus engine.
private final class PlayerTouchContactRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let monitor: PlayerTouchMonitor
    private var start: CGPoint?

    init(monitor: PlayerTouchMonitor) {
        self.monitor = monitor
        super.init(target: nil, action: nil)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        allowedPressTypes = []
        cancelsTouchesInView = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with _: UIEvent) {
        guard start == nil, let touch = touches.first else { return }
        start = touch.location(in: view)
        monitor.began()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with _: UIEvent) {
        guard let start, let location = touches.first?.location(in: view) else { return }
        monitor.moved(to: CGPoint(x: location.x - start.x, y: location.y - start.y))
    }

    override func touchesEnded(_: Set<UITouch>, with _: UIEvent) {
        monitor.ended()
        state = .failed
    }

    override func touchesCancelled(_: Set<UITouch>, with _: UIEvent) {
        monitor.cancelled()
        state = .failed
    }

    /// Also runs when the system drops the touch without an end, which would hold the controls on screen.
    override func reset() {
        super.reset()
        start = nil
        monitor.cancelled()
    }

    func gestureRecognizer(
        _: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer,
    ) -> Bool {
        true
    }
}

/// Never recognizes, so the presses still reach the focused view. Apart from the touches: a press that ends fails its
/// recognizer, which would lose the finger still resting on the surface.
private final class PlayerPressRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let monitor: PlayerTouchMonitor

    init(monitor: PlayerTouchMonitor) {
        self.monitor = monitor
        super.init(target: nil, action: nil)
        allowedTouchTypes = []
        let types: [UIPress.PressType] = [
            .select, .playPause, .menu, .upArrow, .downArrow, .leftArrow, .rightArrow,
        ]
        allowedPressTypes = types.map { NSNumber(value: $0.rawValue) }
        cancelsTouchesInView = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func pressesBegan(_: Set<UIPress>, with _: UIPressesEvent) {
        monitor.pressed()
    }

    override func pressesEnded(_: Set<UIPress>, with _: UIPressesEvent) {
        state = .failed
    }

    override func pressesCancelled(_: Set<UIPress>, with _: UIPressesEvent) {
        state = .failed
    }

    func gestureRecognizer(
        _: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer,
    ) -> Bool {
        true
    }
}
