import AppIntents
import LiveActivityUI
import SwiftUI
import WidgetKit

@main
struct ZoesWidgets: WidgetBundle {
    var body: some Widget {
        MacActivityWidget()
    }
}

struct ZoesWidgetIntents: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [LiveActivityIntents.self] }
}
