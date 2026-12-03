import AppKit
import SwiftUI

/// Non-activating, screen-share-invisible floating NSPanel.
/// - `sharingType = .none` hides it from Zoom/Meet/Teams/OBS/ScreenCaptureKit.
/// - `.nonactivatingPanel` prevents stealing focus from the active app on show.
/// - No Dock icon, no Menu Bar icon, no Cmd+Tab entry.
final class StealthPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Pressing Esc silently yields key focus back to the active app with no system beep.
    override func cancelOperation(_ sender: Any?) {
        resignKey()
    }

    init<Content: View>(contentRect: NSRect, rootView: Content) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless, .resizable],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .screenSaver
        sharingType = .none
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        animationBehavior = .none
        minSize = NSSize(width: 380, height: 220)
        maxSize = NSSize(width: 960, height: 900)

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = hostingView
    }
}

/// Native AppKit drag surface so dragging the header bar always moves the StealthPanel smoothly.
final class DraggableHeaderView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

extension StealthPanel {

    func showStealth(focusInput: Bool = false) {
        // Re-assert stealth properties in case macOS window server resets anything
        sharingType = .none
        level = .screenSaver
        orderFrontRegardless()
        if focusInput {
            makeKey()
        }
    }

    func hideStealth() {
        orderOut(nil)
    }

    func toggleStealth() {
        if isVisible {
            hideStealth()
        } else {
            showStealth(focusInput: false)
        }
    }

    func nudge(dx: CGFloat, dy: CGFloat) {
        var newOrigin = frame.origin
        newOrigin.x += dx
        newOrigin.y += dy
        setFrameOrigin(newOrigin)
    }
}
