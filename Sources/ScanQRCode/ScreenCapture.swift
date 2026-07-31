import AppKit
import CoreGraphics
import ScreenCaptureKit

/// In-process screen capture via ScreenCaptureKit.
///
/// No shelling out and no temp files, so the app runs in the App Sandbox
/// required by the Mac App Store. Screen Recording is TCC-gated (the system
/// prompts on first use); ScreenCaptureKit needs no extra entitlement.
final class ScreenCapture: ScreenCapturing {
    func captureFullScreen() async throws -> CGImage {
        let content = try await shareableContent()
        let scales = await displayScales()
        guard !content.displays.isEmpty else { throw ScanError.captureFailed }

        var images: [CGImage] = []
        for display in content.displays {
            let scale = scales[display.displayID] ?? 1
            images.append(try await capture(
                display: display,
                content: content,
                sourceRect: nil,
                pixelSize: CGSize(
                    width: CGFloat(display.width) * scale,
                    height: CGFloat(display.height) * scale
                )
            ))
        }
        return try Self.stitchVertically(images)
    }

    func captureSelection() async throws -> CGImage {
        // Select the region first; ScreenCaptureKit raises its permission
        // prompt during the capture below, so a drag is never interrupted.
        let regionGlobal = try await selectRegion()
        guard let screen = await screen(containing: regionGlobal) else {
            throw ScanError.captureFailed
        }

        let local = Self.displayLocalRect(
            for: regionGlobal,
            in: screen.frame
        )

        // Give the overlay windows a moment to leave the screen so they aren't
        // captured.
        try await Task.sleep(for: .milliseconds(80))

        let content = try await shareableContent()
        guard let display = content.displays.first(where: {
            $0.displayID == screen.displayID
        }) else {
            throw ScanError.captureFailed
        }
        return try await capture(
            display: display,
            content: content,
            sourceRect: local,
            pixelSize: CGSize(
                width: local.width * screen.scale,
                height: local.height * screen.scale
            )
        )
    }

    /// Global AppKit coordinates (bottom-left origin) → display-local
    /// ScreenCaptureKit coordinates (top-left origin), in points.
    static func displayLocalRect(
        for regionGlobal: CGRect,
        in displayFrame: CGRect
    ) -> CGRect {
        CGRect(
            x: regionGlobal.minX - displayFrame.minX,
            y: displayFrame.maxY - regionGlobal.maxY,
            width: regionGlobal.width,
            height: regionGlobal.height
        )
    }

    /// Combines captures without resampling so Vision sees every display at
    /// native resolution while the frozen capture contract still returns one
    /// image.
    static func stitchVertically(_ images: [CGImage]) throws -> CGImage {
        guard !images.isEmpty,
              let width = images.map(\.width).max(),
              width > 0
        else {
            throw ScanError.captureFailed
        }

        let height = images.reduce(0) { $0 + $1.height }
        guard height > 0,
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
            throw ScanError.captureFailed
        }

        var y = 0
        for image in images {
            context.draw(
                image,
                in: CGRect(x: 0, y: y, width: image.width, height: image.height)
            )
            y += image.height
        }
        guard let image = context.makeImage() else {
            throw ScanError.captureFailed
        }
        return image
    }

    // MARK: - Helpers

    private struct ScreenInfo {
        let displayID: CGDirectDisplayID
        let frame: CGRect
        let scale: CGFloat
    }

    /// The overlay is `@MainActor`; build and drive it there.
    @MainActor
    private func selectRegion() async throws -> CGRect {
        try await SelectionOverlay().selectRegion()
    }

    @MainActor
    private func displayScales() -> [CGDirectDisplayID: CGFloat] {
        Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
            guard let displayID = screen.displayID else { return nil }
            return (displayID, screen.backingScaleFactor)
        })
    }

    @MainActor
    private func screen(containing region: CGRect) -> ScreenInfo? {
        let screen = NSScreen.screens.max {
            $0.frame.intersection(region).area < $1.frame.intersection(region).area
        }
        guard let screen, let displayID = screen.displayID,
              screen.frame.intersects(region)
        else {
            return nil
        }
        return ScreenInfo(
            displayID: displayID,
            frame: screen.frame,
            scale: screen.backingScaleFactor
        )
    }

    private func shareableContent() async throws -> SCShareableContent {
        do {
            return try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
        } catch {
            // ScreenCaptureKit raises the system Screen Recording prompt on
            // first use and surfaces a denial as an error here. This is the
            // app's sole permission gate — issuing a separate CoreGraphics
            // request would show a second, redundant prompt.
            throw ScanError.screenRecordingPermissionDenied
        }
    }

    private func capture(
        display: SCDisplay,
        content: SCShareableContent,
        sourceRect: CGRect?,
        pixelSize: CGSize
    ) async throws -> CGImage {
        // Exclude our own windows (overlay / HUD / menu) from the capture.
        let ownApp = content.applications.first {
            $0.bundleIdentifier == Bundle.main.bundleIdentifier
        }
        let filter: SCContentFilter = ownApp.map {
            SCContentFilter(display: display, excludingApplications: [$0], exceptingWindows: [])
        } ?? SCContentFilter(display: display, excludingWindows: [])

        let config = SCStreamConfiguration()
        config.width = max(1, Int(pixelSize.width.rounded()))
        config.height = max(1, Int(pixelSize.height.rounded()))
        config.showsCursor = false
        config.scalesToFit = false
        if let sourceRect {
            config.sourceRect = sourceRect
        }

        do {
            return try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
        } catch {
            throw ScanError.captureFailed
        }
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) }
    }
}

private extension CGRect {
    var area: CGFloat {
        isNull ? 0 : width * height
    }
}
