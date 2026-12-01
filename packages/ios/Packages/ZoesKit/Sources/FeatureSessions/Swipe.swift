import DesignSystem
import SwiftUI

struct SwipeButton {
    let title: String
    let icon: Icon
    let tint: Color
    let width: CGFloat
    let action: @MainActor () -> Void

    static func pin(_ pinned: Bool, action: @escaping @MainActor () -> Void) -> SwipeButton {
        SwipeButton(title: pinned ? "Unpin" : "Pin", icon: .pin, tint: Color(red: 0x5E / 255, green: 0x5E / 255, blue: 0x59 / 255), width: 116, action: action)
    }

    static func close(action: @escaping @MainActor () -> Void) -> SwipeButton {
        SwipeButton(title: "Close", icon: .close, tint: Palette.redBar.color, width: 104, action: action)
    }
}

/// Drawn here because `swipeActions` needs a `List` and the cards aren't one.
@MainActor
struct Swipe: ViewModifier {
    let leading: SwipeButton?
    let trailing: SwipeButton?
    var open: HorizontalEdge?
    @State private var settled: CGFloat?
    @State private var drag: CGFloat = 0
    @State private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let rest = settled ?? open.map { $0 == .leading ? leading?.width ?? 0 : -(trailing?.width ?? 0) } ?? 0
        let shown = clamp(rest + drag)
        content
            // Opaque only while slid: at rest it would cover the card's hairline edge.
            .background(shown == 0 ? Color.clear : Palette.surface.color)
            .overlay {
                if shown != 0 { Color.clear.contentShape(Rectangle()).onTapGesture { settle(0) } }
            }
            // A simultaneous drag doesn't cancel the row's link, which then opens its chat when the finger lifts.
            .disabled(dragging)
            .offset(x: shown)
            .background { band(shown) }
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        dragging = true
                        drag = value.translation.width
                    }
                    .onEnded { value in
                        let horizontal = abs(value.translation.width) > abs(value.translation.height)
                        drag = 0
                        settle(Self.resting(rest: rest, translation: horizontal ? value.translation.width : 0, leading: leading?.width ?? 0, trailing: trailing?.width ?? 0))
                        Task { dragging = false }
                    }
            )
            .accessibilityActions {
                if let leading { Button(leading.title) { leading.action() } }
                if let trailing { Button(trailing.title) { trailing.action() } }
            }
    }

    @ViewBuilder
    private func band(_ shown: CGFloat) -> some View {
        if shown > 0, let leading {
            button(leading, alignment: .leading)
        } else if shown < 0, let trailing {
            button(trailing, alignment: .trailing)
        }
    }

    private func button(_ swipe: SwipeButton, alignment: Alignment) -> some View {
        Button {
            settle(0)
            swipe.action()
        } label: {
            HStack(spacing: 6) {
                if alignment == .leading { swipe.icon.image(size: 14).font(.system(size: 13, weight: .semibold)) }
                Text(swipe.title)
                if alignment == .trailing { swipe.icon.image(size: 14).font(.system(size: 13, weight: .semibold)) }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .background(swipe.tint)
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true)
    }

    private func clamp(_ x: CGFloat) -> CGFloat {
        Self.clamp(x, leading: leading?.width ?? 0, trailing: trailing?.width ?? 0)
    }

    nonisolated static func clamp(_ x: CGFloat, leading: CGFloat, trailing: CGFloat) -> CGFloat {
        min(max(x, -trailing), leading)
    }

    nonisolated static func resting(rest: CGFloat, translation: CGFloat, leading: CGFloat, trailing: CGFloat) -> CGFloat {
        let end = clamp(rest + translation, leading: leading, trailing: trailing)
        if end > leading / 2 { return leading }
        if -end > trailing / 2 { return -trailing }
        return 0
    }

    private func settle(_ x: CGFloat) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { settled = x }
    }
}

extension View {
    func swipe(leading: SwipeButton? = nil, trailing: SwipeButton? = nil, open: HorizontalEdge? = nil) -> some View {
        modifier(Swipe(leading: leading, trailing: trailing, open: open))
    }
}
