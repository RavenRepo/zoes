import DesignSystem
import Stores
import Testing
@testable import FeatureSettings

@Suite("Notifications settings")
struct NotificationsSectionTests {
    @Test("each Mac row says where its registration stands")
    func status() {
        #expect(NotificationsSection.status(.registered, permission: .granted) == "Delivering")
        #expect(NotificationsSection.status(.waiting, permission: .denied) == "Notifications are off")
        #expect(NotificationsSection.status(.waiting, permission: .undetermined) == "Not registered yet")
        #expect(NotificationsSection.status(.failed("Nope."), permission: .granted) == "Nope.")
        #expect(NotificationsSection.failed(.failed("x")) && !NotificationsSection.failed(.registered))
    }

    @Test("a Mac row's dot is green once delivering, amber while pending, red on failure")
    func dot() {
        #expect(NotificationsSection.dot(.registered) == Palette.greenBar)
        #expect(NotificationsSection.dot(.registering) == NotificationsSection.dot(.waiting))
        #expect(NotificationsSection.dot(.failed("x")) == Palette.redBar)
    }

    @MainActor
    @Test("the gallery shows the notification screens, and the settings on and off, in light and dark")
    func gallery() {
        #expect(NotificationsGallery.scenes.map(\.name) == [
            "d16.4", "d16.5", "d16.6", "settings-notifications", "settings-notifications-dark", "settings-notifications-off", "settings-notifications-off-dark",
        ])
    }
}
