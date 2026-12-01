import Domain
import SwiftUI

/// Status is a small dot or glyph, never a coloured chip.
@MainActor
public struct StatusGlyph: View {
    public enum Kind: Hashable, Sendable {
        case status(Status)
        case queued
        case paused
    }

    let kind: Kind
    let size: CGFloat

    public init(_ status: Status, size: CGFloat = 14) {
        self.init(.status(status), size: size)
    }

    public init(_ kind: Kind, size: CGFloat = 14) {
        self.kind = kind
        self.size = size
    }

    public var body: some View {
        let box = size * 16 / 14
        Group {
            switch kind {
            case .status(.working):
                GradientSpinner(size: size)
            case .status(.idle):
                Circle().strokeBorder(Palette.text3.color, lineWidth: 1.5).padding(size * 3 / 14)
            case .status(.failed):
                DotMatrix(DotMatrix.cross, color: Self.color(.failed), size: size)
            case .status(let status):
                DotMatrix(DotMatrix.full, color: Self.color(status), size: size)
            case .queued:
                Canvas { canvas, box in
                    let k = box.width / 24
                    canvas.scaleBy(x: k, y: k)
                    let style = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                    canvas.stroke(Path(ellipseIn: CGRect(x: 3.5, y: 3.5, width: 17, height: 17)), with: .color(Palette.text3.color),
                                  style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2.2, 3]))
                    var hands = Path()
                    hands.move(to: CGPoint(x: 12, y: 8))
                    hands.addLine(to: CGPoint(x: 12, y: 12))
                    hands.addLine(to: CGPoint(x: 15, y: 13.5))
                    canvas.stroke(hands, with: .color(Palette.text3.color), style: style)
                }
            case .paused:
                Image(systemName: "pause.circle").resizable().scaledToFit().fontWeight(.medium).foregroundStyle(Palette.text3.color)
            }
        }
        .frame(width: box, height: box)
        .accessibilityElement()
        .accessibilityLabel(Self.label(kind))
    }

    nonisolated static func label(_ kind: Kind) -> String {
        switch kind {
        case .status(let status): status.label ?? "Idle"
        case .queued: "Queued"
        case .paused: "Paused"
        }
    }

    public nonisolated static func color(_ status: Status) -> Token {
        switch status {
        case .needsYou: Palette.waiting
        case .failed: Palette.failed
        case .done: Palette.success
        case .working: Palette.accent
        case .idle: Palette.text3
        }
    }
}

@MainActor
public struct StatusTrailing: View {
    let status: Status

    public init(_ status: Status) {
        self.status = status
    }

    public var body: some View {
        if status == .needsYou {
            Text("Needs you").font(Typography.meta).foregroundStyle(Palette.amber.color)
        } else {
            StatusGlyph(status)
        }
    }
}

@MainActor
public struct Dot: View {
    let color: Token
    let size: CGFloat

    public init(_ color: Token, size: CGFloat = 8) {
        self.color = color
        self.size = size
    }

    public var body: some View {
        Circle().fill(color.color).frame(width: size, height: size).accessibilityHidden(true)
    }

    public static let online = Palette.greenBar
    public static let reconnecting = Palette.amberDot
    public static let offline = Palette.text3
    public static let unread = Palette.accent
}
