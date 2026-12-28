import AppKit
import Carbon.HIToolbox

/// A keyboard shortcut that works in every app. Unlike watching the keyboard, this needs no privacy permission.
final class Shortcut {
    private let action: () -> Void
    private var handler: EventHandlerRef?, hotKey: EventHotKeyRef?

    init(_ action: @escaping () -> Void) {
        self.action = action
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
            Unmanaged<Shortcut>.fromOpaque(me!).takeUnretainedValue().action()
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }

    /// Replaces the shortcut. Returns false if macOS refuses it.
    @discardableResult func use(key: Int, modifiers: Int) -> Bool {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        guard modifiers != 0 else { return true }   // off
        let id = EventHotKeyID(signature: 0x50554C50, id: 1)   // "PULP"
        return RegisterEventHotKey(UInt32(key), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &hotKey) == noErr
    }

    /// What was pressed, if it can be a shortcut: at least one of Control, Option and Command, so typing stays possible.
    static func read(_ event: NSEvent) -> (key: Int, modifiers: Int, name: String)? {
        let flags = event.modifierFlags
        guard !flags.isDisjoint(with: [.control, .option, .command]),
              let character = event.charactersIgnoringModifiers?.uppercased(), let first = character.unicodeScalars.first,
              first.value > 32, first.value < 0xF700 else { return nil }
        let parts: [(NSEvent.ModifierFlags, Int, String)] = [(.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")]
        let used = parts.filter { flags.contains($0.0) }
        return (Int(event.keyCode), used.reduce(0) { $0 | $1.1 }, used.map(\.2).joined() + character)
    }
}
