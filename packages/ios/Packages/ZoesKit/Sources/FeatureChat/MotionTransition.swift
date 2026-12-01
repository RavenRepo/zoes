import SwiftUI

struct MotionTransition: ViewModifier {
    let moving: AnyTransition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion ? .opacity : moving)
    }
}

extension View {
    func motionTransition(_ moving: AnyTransition) -> some View { modifier(MotionTransition(moving: moving)) }
}
