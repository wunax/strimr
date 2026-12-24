import SwiftUI

/// Reports a finger held in place, then its release or cancellation.
struct PlayerHoldGesture: ViewModifier {
    let isEnabled: Bool
    let perform: (Bool) -> Void
    @GestureState private var isHolding = false

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                LongPressGesture()
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .updating($isHolding) { value, isHolding, _ in
                        if case .second = value {
                            isHolding = true
                        }
                    },
                isEnabled: isEnabled,
            )
            .onChange(of: isHolding) { _, isHolding in perform(isHolding) }
            .onDisappear { perform(false) }
    }
}
