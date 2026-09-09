import AppKit
import Carbon.HIToolbox
import CodexHaloCore

/// Registers one system-wide key combination and reports each press.
///
/// Pros: Carbon `RegisterEventHotKey` consumes the press, so the front
/// application never sees the key, and it needs no Accessibility permission.
/// Cons: the Carbon callback is a C function, so the instance travels as a raw
/// pointer and the callback returns to the main actor by hand.
@MainActor
final class GlobalShortcutMonitor {
    var onTrigger: (() -> Void)?

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Registers `shortcut` and drops any earlier one. `nil` leaves no key
    /// registered. Returns `false` when the system holds the combination.
    ///
    ///     >>> monitor.update(shortcut: HaloShortcut.presets.first)
    ///     true
    ///     >>> monitor.update(shortcut: nil)
    ///     true
    @discardableResult
    func update(shortcut: HaloShortcut?) -> Bool {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
        guard let shortcut else { return true }
        installHandler()
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            EventHotKeyID(signature: hotKeySignature, id: 1),
            GetEventDispatcherTarget(),
            0,
            &hotKey
        )
        return status == noErr
    }

    func stop() {
        update(shortcut: nil)
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetEventDispatcherTarget(),
            hotKeyHandler,
            1,
            &pressed,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )
    }
}

/// Carbon sends the press to this C function. It runs on the main run loop.
private let hotKeyHandler: EventHandlerUPP = { _, _, userData in
    guard let userData else { return OSStatus(eventNotHandledErr) }
    let monitor = Unmanaged<GlobalShortcutMonitor>
        .fromOpaque(userData)
        .takeUnretainedValue()
    MainActor.assumeIsolated { monitor.onTrigger?() }
    return noErr
}

/// Four characters that mark this application's hot key: "HALO".
private let hotKeySignature = OSType(0x48414C4F)
