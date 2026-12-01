import DesignSystem
import Domain
import Stores
import SwiftUI

extension View {
    /// The Mac in the bar's leading corner, a menu of the paired Macs to switch between and pairing another.
    @ViewBuilder
    func macSwitcher(app: AppModel, navigator: Navigator, shown: Bool) -> some View {
        if shown {
            environment(\.macSwitch, MacMenu.macSwitch(app: app, navigator: navigator))
        } else {
            self
        }
    }
}

enum OtherMacs {
    /// `upNext` is each Mac's Up next count by device id.
    nonisolated static func waiting(_ upNext: [String: Int], selected: String?) -> Bool {
        upNext.contains { $0.key != selected && $0.value > 0 }
    }
}

enum MacMenu {
    @MainActor
    static func macSwitch(app: AppModel, navigator: Navigator) -> MacSwitch {
        let upNext = Dictionary(app.hosts.map { ($0.id, $0.sessions.upNext.count) }, uniquingKeysWith: { $1 })
        let macs: [MacSwitch.Mac] = app.hosts.map { host in
            let reachability = host.reachability(at: .now)
            return MacSwitch.Mac(
                id: host.id, name: host.name, detail: detail(upNext: host.sessions.upNext.count, reachability: reachability),
                tone: reachability.tone, current: host.id == navigator.macId)
        }
        var terminals: (@MainActor () -> Void)?
        if let mac = app.hosts.first(where: { $0.id == navigator.macId })?.mac {
            terminals = { navigator.push(.terminals(mac: mac)) }
        }
        return MacSwitch(
            othersWaiting: OtherMacs.waiting(upNext, selected: navigator.macId), macs: macs,
            select: { id in
                Haptics.tap()
                navigator.select(mac: id)
            },
            pair: { navigator.pairing = PairingRequest() }, terminals: terminals)
    }

    /// A Mac's line under its name: what waits on it and how its link reads.
    nonisolated static func detail(upNext: Int, reachability: Reachability) -> String {
        upNext > 0 ? "\(upNext) up next · \(reachability.label)" : reachability.label
    }
}
