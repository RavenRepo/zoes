import SwiftUI

@MainActor
public struct BackButton: View {
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        CircleButton(.chevronLeft, label: "Back") { dismiss() }
    }
}
