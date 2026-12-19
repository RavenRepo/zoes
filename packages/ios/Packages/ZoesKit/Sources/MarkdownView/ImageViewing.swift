import CoreGraphics
import SwiftUI

/// An image a tap opens full screen; `id` names the thumbnail it zooms out of and back into.
public struct ViewedImage: Identifiable, @unchecked Sendable {
    public let id: String
    public let image: CGImage
    public let name: String

    public init(id: String, image: CGImage, name: String) {
        self.id = id
        self.image = image
        self.name = name
    }
}

/// Where a tapped image opens: the chat sets it, so a reply's images open full screen, zooming out of `namespace`'s
/// thumbnail; markdown elsewhere has none, and its images only follow their links.
public struct ImageViewing: Sendable {
    public let namespace: Namespace.ID
    let show: @MainActor @Sendable (ViewedImage) -> Void

    public init(namespace: Namespace.ID, show: @escaping @MainActor @Sendable (ViewedImage) -> Void) {
        self.namespace = namespace
        self.show = show
    }
}

private struct ImageViewingKey: EnvironmentKey {
    static let defaultValue: ImageViewing? = nil
}

extension EnvironmentValues {
    public var imageViewing: ImageViewing? {
        get { self[ImageViewingKey.self] }
        set { self[ImageViewingKey.self] = newValue }
    }
}

extension View {
    /// The thumbnail `id` that a full-screen image zooms out of, where the platform has the transition.
    @ViewBuilder
    func viewedFrom(_ id: String, _ viewing: ImageViewing?) -> some View {
        #if os(iOS)
            if let viewing { matchedTransitionSource(id: id, in: viewing.namespace) } else { self }
        #else
            self
        #endif
    }
}
