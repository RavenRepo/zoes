import AppIntents
import AppShell
import LiveActivityUI
import SwiftUI

@main
@MainActor
struct ZoesApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            #if DEBUG || BENCH
                if let driver = BenchRun.driver {
                    BenchView(run: driver)
                } else if let scene = SceneRun.scene {
                    SceneView(scene: scene)
                } else if SceneRun.demo {
                    RootView(app: delegate.demo)
                } else {
                    RootView(app: delegate.app)
                }
            #else
                RootView(app: delegate.app)
            #endif
        }
    }
}

struct ZoesIntents: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [LiveActivityIntents.self] }
}
