import Client
import DesignSystem
import Foundation
import PushSupport
import Stores
import SwiftUI

public enum NotificationsGallery {
    @MainActor public static var scenes: [GalleryScene] {
        phoneScenes + [("notifications", true), ("notifications-off", false)].flatMap { name, allowed in
            [false, true].map { dark in
                GalleryScene("settings-\(name)\(dark ? "-dark" : "")", dark: dark) {
                    AnyView(
                        ScrollView { NotificationsSection(center: center(allowed: allowed), rows: rows).padding(Space.l) }.screenBackground())
                }
            }
        }
    }

    private static let command = "pnpm add -D @wallet/mock-provider"

    private static func counts() -> Text {
        let mono = { (text: String, color: UInt32) in Text(text).font(.system(size: 13, weight: .medium, design: .monospaced)).foregroundStyle(Token.fixed(color).color) }
        return Text("3 files changed, \(mono("+45", 0x1D7F45FF)) \(mono("−2", 0xC33A32FF)). Ready to review.")
    }

    @MainActor static var phoneScenes: [GalleryScene] {
        let phone = CGSize(width: 393, height: 852)
        let mono = { (text: String) in Text(text).font(.system(size: 13, weight: .medium, design: .monospaced)) }
        return [
            GalleryScene("d16.4", size: phone, dark: true) {
                AnyView(NotificationBackdrop(blurred: false, top: 300) {
                    NotificationCard(title: "Claude needs you · Ferry", detail: nil, time: "now", expanded: false) {
                        Text("Allow \(mono(command))? Tap and hold to answer.")
                    }
                    NotificationCard(title: "Codex finished · Atlas", detail: nil, time: "4m", expanded: false) {
                        Text("Flight map arc rendering — \(counts())")
                    }
                })
            },
            GalleryScene("d16.5", size: phone, dark: true) {
                AnyView(NotificationBackdrop(blurred: true, top: 250) {
                    NotificationCard(title: "Claude needs you · Ferry", detail: "Wallet connect retry loop", time: "now", expanded: true) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Allow Bash?")
                            Text(command).font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Token.fixed(0x1A1A180F).color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    NotificationActions(category: NotificationCategory.permissionNote)
                })
            },
            GalleryScene("d16.6", size: phone, dark: true) {
                AnyView(NotificationBackdrop(blurred: true, top: 250) {
                    NotificationCard(title: "Codex finished · Atlas", detail: "Flight map arc rendering", time: "4m", expanded: true) { counts() }
                    NotificationActions(category: NotificationCategory.done)
                })
            },
        ]
    }

    @MainActor static func center(allowed: Bool) -> PushCenter {
        let defaults = UserDefaults(suiteName: "zoes-gallery-push")!
        defaults.removePersistentDomain(forName: "zoes-gallery-push")
        let center = PushCenter(defaults: defaults, keys: Keychain(service: "zoes-gallery-push"))
        center.granted(allowed)
        return center
    }

    @MainActor static var rows: [NotificationsSection.Row] {
        [
            .init(id: "m1", name: "Mingo's MacBook Pro", state: .registered, test: {}),
            .init(id: "m2", name: "Studio", state: .failed("The push relay couldn't be reached."), test: {}),
            .init(id: "m3", name: "Old iMac", state: .unsupported, test: {}),
        ]
    }
}
