import DesignSystem
import SwiftUI

extension View {
    func prField() -> some View {
        padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).cardBackground()
    }
}
