import Carbon.HIToolbox

/// A keyboard shortcut that works in every app. Unlike watching the keyboard, this needs no privacy permission.
final class Shortcut {
    static let choices: [(name: String, key: Int, modifiers: Int)] = [
        ("Off", 0, 0), ("⌃⌥⌘P", kVK_ANSI_P, controlKey | optionKey | cmdKey), ("⌃⌥P", kVK_ANSI_P, controlKey | optionKey),
        ("⌃⌥⌘O", kVK_ANSI_O, controlKey | optionKey | cmdKey),
    ]

    private let action: () -> Void
    private var handler: EventHandlerRef?, key: EventHotKeyRef?

    init(_ action: @escaping () -> Void) {
        self.action = action
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
            Unmanaged<Shortcut>.fromOpaque(me!).takeUnretainedValue().action()
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }

    /// Returns false if macOS refuses the shortcut.
    func use(_ choice: Int) -> Bool {
        if let key { UnregisterEventHotKey(key) }
        key = nil
        guard Self.choices.indices.contains(choice), choice > 0 else { return true }
        let id = EventHotKeyID(signature: 0x50554C50, id: 1)   // "PULP"
        return RegisterEventHotKey(UInt32(Self.choices[choice].key), UInt32(Self.choices[choice].modifiers), id, GetApplicationEventTarget(), 0, &key) == noErr
    }
}
