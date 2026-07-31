import CoreImage
import XCTest
@testable import ScanQRCode

final class ScreenCaptureTests: XCTestCase {
    func testDisplayLocalRectForSecondaryDisplay() {
        let displayFrame = CGRect(x: -1920, y: 180, width: 1920, height: 1080)
        let selection = CGRect(x: -1720, y: 380, width: 320, height: 240)

        XCTAssertEqual(
            ScreenCapture.displayLocalRect(for: selection, in: displayFrame),
            CGRect(x: 200, y: 640, width: 320, height: 240)
        )
    }

    func testStitchedDisplayCapturesRemainDetectable() throws {
        let payloads = ["first-display", "second-display"]
        let captures = try payloads.map(makeQRImage)

        let combined = try ScreenCapture.stitchVertically(captures)
        let detected = try QRDetector().detect(in: combined)

        XCTAssertEqual(Set(detected), Set(payloads))
        XCTAssertEqual(combined.width, captures.map(\.width).max())
        XCTAssertEqual(combined.height, captures.reduce(0) { $0 + $1.height })
    }

    // MARK: - Helpers

    private func makeQRImage(encoding payload: String) throws -> CGImage {
        let filter = CIFilter(name: "CIQRCodeGenerator")!
        filter.setValue(Data(payload.utf8), forKey: "inputMessage")
        filter.setValue("H", forKey: "inputCorrectionLevel")
        let scaled = filter.outputImage!.transformed(
            by: CGAffineTransform(scaleX: 10, y: 10)
        )
        return CIContext().createCGImage(scaled, from: scaled.extent)!
    }
}
