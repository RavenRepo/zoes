import DesignSystem
import Stores

extension ConnectionBanner {
    public init(host: HostModel) {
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
