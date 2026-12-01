import DesignSystem
import Stores
import SwiftUI

enum Scope: Hashable {
    case all
    case threads
    case project(String)
}

@MainActor
struct ScopeStrip<ProjectMenu: View>: View {
    let projects: [HomeList.Section]
    @Binding var scope: Scope
    @Environment(\.projectFace) private var face
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder let menu: (HomeList.Section) -> ProjectMenu

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 10) {
                tile(.icon(.layers), "All", .all)
                tile(.icon(.sessions), "Threads", .threads)
                if !projects.isEmpty {
                    RoundedRectangle(cornerRadius: 1).fill(Palette.text.color.opacity(0.2)).frame(width: 1, height: 32).padding(.top, 12)
                }
                ForEach(projects) { section in
                    tile(face(section.name), section.name, .project(section.id))
                        .contextMenu { menu(section) }
                }
            }
            .padding(.horizontal, Space.l)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.never)
        .scrollClipDisabled()
    }

    private func tile(_ face: ProjectFace, _ name: String, _ target: Scope) -> some View {
        Button {
            Haptics.tap()
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { scope = target }
        } label: {
            ProjectTile(face, name: name, selected: scope == target)
        }
        .buttonStyle(.plain)
    }
}
