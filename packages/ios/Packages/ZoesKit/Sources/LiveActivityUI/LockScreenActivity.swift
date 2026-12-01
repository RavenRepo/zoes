import ActivityModel
import DesignSystem
import SwiftUI

/// The widget gives the card its background.
@MainActor
public struct LockScreenActivity: View {
    let s: ActivitySnapshot

    public init(_ snapshot: ActivitySnapshot) {
        s = snapshot
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ActivityTile(snapshot: s, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(s.subtitle()).font(.system(size: 13)).foregroundStyle(ActivityInk.lockSubtitle).lineLimit(1)
                }
                Spacer(minLength: Space.s)
                StatusGlyph(s.status)
            }
            if let answer = s.answer {
                AnswerButtons(mac: answer.mac, request: answer.request).padding(.top, Space.m)
            }
            Text(s.footer)
                .font(.system(size: 12))
                .foregroundStyle(ActivityInk.lockFooter)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 11)
                .overlay(alignment: .top) { Color.white.opacity(0.1).frame(height: Border.width) }
                .padding(.top, 10)
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, 16)
        .environment(\.colorScheme, .dark)
    }

    public static let background = Token.fixed(0x1C1C1AB8).color
}
