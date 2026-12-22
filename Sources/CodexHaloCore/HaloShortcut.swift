/// One system-wide key combination that dismisses the halo on screen.
///
/// The key code and the modifier mask use Carbon raw values, because
/// `RegisterEventHotKey` is the only public macOS API that takes the key press
/// away from the front application.
///
///     >>> HaloShortcut.preset(id: "command-escape")?.title
///     "⌘Escape"
///     >>> HaloShortcut.preset(id: "off")
///     nil
public struct HaloShortcut: Equatable, Sendable {
    public let id: String
    public let title: String
    public let keyCode: UInt32
    public let modifiers: UInt32

    /// Carbon modifier masks.
    private static let command: UInt32 = 0x0100
    private static let option: UInt32 = 0x0800
    /// Control, option, and command together. Three modifiers keep the
    /// combination clear of common application shortcuts.
    private static let controlOptionCommand: UInt32 = 0x1000 | option | command

    /// Identifier stored when the user turns the shortcut off.
    public static let offID = "off"

    public static let presets: [HaloShortcut] = [
        HaloShortcut(
            id: "command-escape",
            title: "⌘Escape",
            keyCode: 53,
            modifiers: command
        ),
        HaloShortcut(
            id: "control-option-command-h",
            title: "⌃⌥⌘H",
            keyCode: 4,
            modifiers: controlOptionCommand
        ),
        HaloShortcut(
            id: "control-option-command-d",
            title: "⌃⌥⌘D",
            keyCode: 2,
            modifiers: controlOptionCommand
        ),
        HaloShortcut(
            id: "control-option-command-space",
            title: "⌃⌥⌘Space",
            keyCode: 49,
            modifiers: controlOptionCommand
        ),
    ]

    /// Fixed combination that snoozes the halo on screen.
    public static let snooze = HaloShortcut(
        id: "option-escape",
        title: "⌥Escape",
        keyCode: 53,
        modifiers: option
    )

    public static func preset(id: String) -> HaloShortcut? {
        presets.first { $0.id == id }
    }
}
