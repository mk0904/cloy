import Carbon
import Foundation

/// Global hotkey actions triggered anywhere on macOS without Accessibility prompts.
enum HotkeyAction: UInt32, CaseIterable, Sendable {
    case toggleOverlay = 1      // Cmd + \
    case captureScreen = 2      // Cmd + Shift + S
    case toggleAudio = 3        // Cmd + Shift + A
    case askClipboard = 4       // Cmd + Shift + C
    case clearOrPanicHide = 5   // Cmd + Shift + X
    case moveLeft = 6           // Cmd + Option + Left
    case moveRight = 7          // Cmd + Option + Right
    case moveUp = 8             // Cmd + Option + Up
    case moveDown = 9           // Cmd + Option + Down
    case quitApp = 10           // Cmd + Shift + Q
}

/// Registers system-wide Carbon hotkeys. Never shows popups if a key fails to register.
@MainActor
final class GlobalHotkeyManager {
    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    private let onAction: @MainActor (HotkeyAction) -> Void

    private static weak var activeInstance: GlobalHotkeyManager?

    init(onAction: @escaping @MainActor (HotkeyAction) -> Void) {
        self.onAction = onAction
        GlobalHotkeyManager.activeInstance = self
        installHandler()
        registerDefaults()
    }

    func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    private func installHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, _ -> OSStatus in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr,
                  let action = HotkeyAction(rawValue: hotKeyID.id) else {
                return OSStatus(eventNotHandledErr)
            }
            Task { @MainActor in
                GlobalHotkeyManager.activeInstance?.onAction(action)
            }
            return noErr
        }

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
        if status != noErr {
            SilentLogger.log("InstallEventHandler failed with status \(status)")
        }
    }

    private func registerDefaults() {
        register(keyCode: UInt32(kVK_ANSI_Backslash), modifiers: UInt32(cmdKey), action: .toggleOverlay)
        register(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(cmdKey | shiftKey), action: .captureScreen)
        register(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey | shiftKey), action: .toggleAudio)
        register(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(cmdKey | shiftKey), action: .askClipboard)
        register(keyCode: UInt32(kVK_ANSI_X), modifiers: UInt32(cmdKey | shiftKey), action: .clearOrPanicHide)
        register(keyCode: UInt32(kVK_LeftArrow), modifiers: UInt32(cmdKey | optionKey), action: .moveLeft)
        register(keyCode: UInt32(kVK_RightArrow), modifiers: UInt32(cmdKey | optionKey), action: .moveRight)
        register(keyCode: UInt32(kVK_UpArrow), modifiers: UInt32(cmdKey | optionKey), action: .moveUp)
        register(keyCode: UInt32(kVK_DownArrow), modifiers: UInt32(cmdKey | optionKey), action: .moveDown)
        register(keyCode: UInt32(kVK_ANSI_Q), modifiers: UInt32(cmdKey | shiftKey), action: .quitApp)
    }

    private func register(keyCode: UInt32, modifiers: UInt32, action: HotkeyAction) {
        let hotKeyID = EventHotKeyID(signature: OSType(0x434C4F59), id: action.rawValue) // 'CLOY'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs.append(ref)
        } else {
            SilentLogger.log("Failed to register hotkey \(action): status \(status)")
        }
    }
}
