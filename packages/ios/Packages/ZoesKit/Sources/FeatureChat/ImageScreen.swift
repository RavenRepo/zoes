import DesignSystem
import MarkdownView
import SwiftUI

extension View {
    /// Shows `image` full screen, zooming out of its thumbnail in `namespace` and back into it.
    func viewing(_ image: Binding<ViewedImage?>, in namespace: Namespace.ID) -> some View {
        #if os(iOS)
            fullScreenCover(item: image) { shown in
                ImageScreen(image: shown) { image.wrappedValue = nil }
                    .navigationTransition(.zoom(sourceID: shown.id, in: namespace))
            }
        #else
            sheet(item: image) { ImageScreen(image: $0) { image.wrappedValue = nil } }
        #endif
    }
}

/// One image on black, to pinch and pan; Done or a swipe down closes it.
@MainActor
private struct ImageScreen: View {
    let image: ViewedImage
    let close: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            ZoomableImage(image: image.image, name: image.name)
            Button("Done", action: close)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
                .padding(16)
        }
        .environment(\.colorScheme, .dark)
    }
}
