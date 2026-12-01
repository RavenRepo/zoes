import DesignSystem
import Fixtures
import Foundation
import Stores
import SwiftUI
import Wire

public enum AutomationsGallery {
    @MainActor public static var scenes: [GalleryScene] {
        [
            GalleryScene("d14.1", size: CGSize(width: 393, height: 924)) { screen(Self.sample, revealing: "au-triage") },
            GalleryScene("d14.2", size: CGSize(width: 393, height: 890)) { screen(Automations(automations: [], runs: [])) },
        ]
    }

    @MainActor
    static func screen(_ automations: Automations, revealing: String? = nil) -> AnyView {
        let host = HostModel.offline(hello: Sample.hello, messages: [.automations(automations)])
        return AnyView(NavigationStack { AutomationsView(host: host, mac: Sample.mac, revealing: revealing) }.screenBackground())
    }

    /// Today's runs are hours ago, so the rows read the same whenever it renders.
    static var sample: Automations {
        let now = Int(Date().timeIntervalSince1970 * 1000)
        let midnight = Int(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 * 1000)
        let hour = 3_600_000
        func automation(_ id: String, _ name: String, _ schedule: Schedule, enabled: Bool = true, next: Int? = nil) -> Automation {
            Automation(id: id, name: name, prompt: name, provider: .claude, folder: "/Users/mingo/dev/zoes", schedule: schedule, enabled: enabled, nextRunAt: next)
        }
        func run(_ id: String, _ status: RunStatus, hoursAgo: Int) -> Run {
            Run(id: "run-\(id)", automationId: id, status: status, trigger: "schedule", startedAt: now - hoursAgo * hour - 60_000)
        }
        return Automations(
            automations: [
                automation("au-deps", "Nightly dependency bump", .days([1, 2, 3, 4, 5], time: "02:00"), next: midnight + 2 * hour),
                automation("au-triage", "Triage new GitHub issues", .interval(everyMin: 120)),
                automation("au-flaky", "Fix flaky tests from CI", .days([1, 2, 3, 4, 5], time: "09:00"), next: midnight + 9 * hour),
                automation("au-deploy", "Deploy preview", .webhook),
                automation("au-strings", "Translate new strings", .interval(everyMin: 120), enabled: false),
            ],
            runs: [
                run("au-deps", .succeeded, hoursAgo: 6), run("au-triage", .running, hoursAgo: 0), run("au-flaky", .failed, hoursAgo: 3),
                run("au-deploy", .succeeded, hoursAgo: 30), run("au-strings", .succeeded, hoursAgo: 72),
            ])
    }
}
