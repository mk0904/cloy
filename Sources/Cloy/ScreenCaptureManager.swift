import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

enum ScreenCaptureError: LocalizedError {
    case permissionDenied
    case noDisplay
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording denied. Re-toggle Cloy in System Settings → Privacy & Security → Screen Recording and relaunch Cloy."
        case .noDisplay:
            return "No active display found to capture."
        case .captureFailed(let detail):
            return "Screen capture failed: \(detail)"
        }
    }
}

/// Captures the main display via ScreenCaptureKit, excluding Cloy itself.
/// Calls ScreenCaptureKit directly instead of relying on CGPreflightScreenCaptureAccess(),
/// which can return stale cached values across relaunches/rebuilds.
@MainActor
final class ScreenCaptureManager {
    static func hasPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Only call from explicit user action in Settings.
    static func requestPermissionFromSettings() {
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    static func captureMainDisplayJPEG(excludingPID: pid_t = ProcessInfo.processInfo.processIdentifier) async throws -> Data {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch let error as NSError {
            SilentLogger.log("SCShareableContent failed: [\(error.domain):\(error.code)] \(error.localizedDescription)")
            if error.domain == SCStreamErrorDomain && error.code == SCStreamError.userDeclined.rawValue {
                throw ScreenCaptureError.permissionDenied
            }
            throw ScreenCaptureError.permissionDenied
        }

        guard let display = content.displays.first else {
            throw ScreenCaptureError.noDisplay
        }

        let excludedApps = content.applications.filter { $0.processID == excludingPID }
        let filter = SCContentFilter(display: display, excludingApplications: excludedApps, exceptingWindows: [])

        let config = SCStreamConfiguration()
        let maxDimension = 1600
        let scale = min(1.0, Double(maxDimension) / Double(max(display.width, display.height)))
        config.width = max(1, Int(Double(display.width) * scale))
        config.height = max(1, Int(Double(display.height) * scale))
        config.showsCursor = false

        let cgImage: CGImage
        do {
            cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch let error as NSError {
            SilentLogger.log("SCScreenshotManager failed: [\(error.domain):\(error.code)] \(error.localizedDescription)")
            if error.domain == SCStreamErrorDomain && error.code == SCStreamError.userDeclined.rawValue {
                throw ScreenCaptureError.permissionDenied
            }
            throw ScreenCaptureError.captureFailed(error.localizedDescription)
        }

        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard let jpegData = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.72]) else {
            throw ScreenCaptureError.captureFailed("JPEG encoding failed")
        }
        return jpegData
    }
}
