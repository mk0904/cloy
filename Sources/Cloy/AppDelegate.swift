import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: StealthPanel?
    private var hotkeyManager: GlobalHotkeyManager?
    private let viewModel = CloyViewModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Enforce zero Dock icon and zero Menu Bar presence
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = nil

        // Suppress state restoration / "reopen windows" / termination prompts
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        ProcessInfo.processInfo.disableAutomaticTermination("CloyStealth")
        ProcessInfo.processInfo.disableSuddenTermination()
        NSSetUncaughtExceptionHandler { exception in
            SilentLogger.log("Uncaught exception: \(exception.name.rawValue) - \(exception.reason ?? "")")
        }

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width: CGFloat = 460
        let height: CGFloat = 420
        let originX = screenFrame.maxX - width - 24
        let originY = screenFrame.maxY - height - 24
        let contentRect = NSRect(x: originX, y: originY, width: width, height: height)

        let rootView = OverlayView(
            vm: viewModel,
            onHide: { [weak self] in self?.panel?.hideStealth() },
            onQuit: { NSApp.terminate(nil) },
            onFocusInput: { [weak self] in self?.panel?.showStealth(focusInput: true) }
        )

        let stealthPanel = StealthPanel(contentRect: contentRect, rootView: rootView)
        stealthPanel.showStealth(focusInput: false)
        self.panel = stealthPanel

        self.hotkeyManager = GlobalHotkeyManager { [weak self] action in
            self?.handleHotkey(action)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func handleHotkey(_ action: HotkeyAction) {
        switch action {
        case .toggleOverlay:
            panel?.toggleStealth()
        case .captureScreen:
            panel?.showStealth(focusInput: false)
            viewModel.captureScreenAndAsk()
        case .toggleAudio:
            panel?.showStealth(focusInput: false)
            viewModel.toggleAudioRecording()
        case .askClipboard:
            panel?.showStealth(focusInput: false)
            viewModel.askClipboard()
        case .clearOrPanicHide:
            viewModel.clearConversation()
            panel?.hideStealth()
        case .moveLeft:
            panel?.nudge(dx: -40, dy: 0)
        case .moveRight:
            panel?.nudge(dx: 40, dy: 0)
        case .moveUp:
            panel?.nudge(dx: 0, dy: 40)
        case .moveDown:
            panel?.nudge(dx: 0, dy: -40)
        case .quitApp:
            hotkeyManager?.unregisterAll()
            NSApp.terminate(nil)
        }
    }
}
