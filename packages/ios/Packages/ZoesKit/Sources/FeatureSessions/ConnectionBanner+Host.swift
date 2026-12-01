import DesignSystem
import Stores

extension ConnectionBanner {
    /// Same as FeaturePairing's `init(host:)`: features don't import each other.
    init(host: HostModel) {
        self.init(name: host.name, marks: host.reachabilityMarks) {
            switch host.reachability(at: $0) {
            case .reconnecting: .reconnecting
            case .unreachable: .unreachable
            default: nil
            }
        } retry: {
            host.scene(active: true)
        }
    }
}
