import DesignSystem
import Fixtures
import Foundation
import Testing

@Suite("Image preview")
struct ZoomableImageTests {
    @Test("an image decodes off the main actor, downsampled to the longest side asked")
    func decodes() throws {
        let full = try #require(ZoomableImage.decode(Sample.png, maxPixels: 4096))
        #expect((full.width, full.height) == (160, 100))
        let small = try #require(ZoomableImage.decode(Sample.png, maxPixels: 80))
        #expect((small.width, small.height) == (80, 50))
        #expect(ZoomableImage.decode(Data("not an image".utf8), maxPixels: 80) == nil)
    }

    @Test("zoom stays between a little under fit and six times")
    func clamps() {
        #expect(ZoomableImage.clamp(0.1) == 0.8)
        #expect(ZoomableImage.clamp(3) == 3)
        #expect(ZoomableImage.clamp(40) == 6)
    }
}
