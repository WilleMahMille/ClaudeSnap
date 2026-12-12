import CoreGraphics
import Testing
@testable import ClaudeSnapCore

@Suite("Selection geometry")
struct SelectionGeometryTests {
    @Test("Drag in any direction yields the same normalized rect")
    func normalizes() {
        let a = SelectionGeometry.rect(from: CGPoint(x: 10, y: 20), to: CGPoint(x: 110, y: 70))
        let b = SelectionGeometry.rect(from: CGPoint(x: 110, y: 70), to: CGPoint(x: 10, y: 20))
        #expect(a == CGRect(x: 10, y: 20, width: 100, height: 50))
        #expect(a == b)
    }

    @Test("Tiny drags are treated as clicks")
    func minimumSize() {
        #expect(SelectionGeometry.isUsable(CGRect(x: 0, y: 0, width: 3, height: 50)) == false)
        #expect(SelectionGeometry.isUsable(CGRect(x: 0, y: 0, width: 8, height: 8)))
    }

    @Test("Converts bottom-left view points to top-left image pixels at 2x")
    func pixelCropRetina() {
        // View is 1000x500 points, image is 2000x1000 pixels.
        let selection = CGRect(x: 100, y: 50, width: 200, height: 100)
        let crop = SelectionGeometry.pixelCrop(
            for: selection,
            viewSize: CGSize(width: 1000, height: 500),
            imagePixelSize: CGSize(width: 2000, height: 1000)
        )
        // y flips: top of selection is at 150pt from bottom -> 350pt from top -> 700px.
        #expect(crop == CGRect(x: 200, y: 700, width: 400, height: 200))
    }

    @Test("Crop is clamped to the image bounds")
    func clampsToImage() {
        let crop = SelectionGeometry.pixelCrop(
            for: CGRect(x: -50, y: -50, width: 200, height: 200),
            viewSize: CGSize(width: 100, height: 100),
            imagePixelSize: CGSize(width: 100, height: 100)
        )
        #expect(crop == CGRect(x: 0, y: 0, width: 100, height: 100))
    }

    @Test("Crop outside the image is empty")
    func outside() {
        let crop = SelectionGeometry.pixelCrop(
            for: CGRect(x: 500, y: 500, width: 10, height: 10),
            viewSize: CGSize(width: 100, height: 100),
            imagePixelSize: CGSize(width: 100, height: 100)
        )
        #expect(crop.isEmpty)
    }

    @Test("Crops a global selection out of a whole-display capture")
    func displayCrop() {
        // Display at x 1000 (second screen), 1000x800 points, captured at 2x.
        let display = CGRect(x: 1000, y: 0, width: 1000, height: 800)
        let crop = SelectionGeometry.pixelCrop(
            ofGlobal: CGRect(x: 1100, y: 50, width: 200, height: 100),
            inDisplay: display,
            imagePixelSize: CGSize(width: 2000, height: 1600)
        )
        #expect(crop == CGRect(x: 200, y: 100, width: 400, height: 200))
    }

    @Test("A selection reaching past the display is clipped to it")
    func displayCropClipped() {
        let crop = SelectionGeometry.pixelCrop(
            ofGlobal: CGRect(x: -50, y: 700, width: 100, height: 200),
            inDisplay: CGRect(x: 0, y: 0, width: 1000, height: 800),
            imagePixelSize: CGSize(width: 1000, height: 800)
        )
        #expect(crop == CGRect(x: 0, y: 700, width: 50, height: 100))
    }
}
