import SwiftUI

@MainActor
public struct LockBackdrop: View {
    let blurred: Bool

    public init(blurred: Bool = false) {
        self.blurred = blurred
    }

    public var body: some View {
        ZStack(alignment: .top) {
            Color(red: 0.07, green: 0.06, blue: 0.12)
            DitherBackground(.lockScreen).blur(radius: blurred ? 14 : 0)
            if blurred {
                Color(red: 0.04, green: 0.03, blue: 0.08).opacity(0.5)
            } else {
                VStack(spacing: 2) {
                    Text("Monday 30 November").font(.system(size: 15, weight: .semibold)).opacity(0.85)
                    Text("9:41").font(.system(size: 92, weight: .bold)).tracking(-1.8)
                }
                .foregroundStyle(Token.fixed(0xF4F2FFFF).color)
                .padding(.top, 70)
            }
        }
        .environment(\.colorScheme, .dark)
    }
}
