import SwiftUI

/// `marks` are the times `reading` can change, empty while the Mac is there; the banner redraws only then and reads the clock fresh, as a mark may be an older one.
@MainActor
public struct ConnectionBanner: View {
    public enum Reading: Sendable {
        case reconnecting, unreachable
    }

    let name: String
    let marks: [Date]
    let reading: (Date) -> Reading?
    let retry: () -> Void

    public init(name: String, marks: [Date], reading: @escaping (Date) -> Reading?, retry: @escaping () -> Void) {
        self.name = name
        self.marks = marks
        self.reading = reading
        self.retry = retry
    }

    public var body: some View {
        if !marks.isEmpty {
            TimelineView(.explicit(marks)) { _ in
                switch reading(.now) {
                case .reconnecting?: Banner.reconnecting(name)
                case .unreachable?:
                    Banner.unreachable(name) {
                        Haptics.tap()
                        retry()
                    }
                case nil: EmptyView()
                }
            }
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
