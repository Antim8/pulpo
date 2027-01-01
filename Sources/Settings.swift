import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import simd

/// Names of the stored settings.
enum Key {
    static let scale = "scale", color = "color", speed = "speed", distance = "distance", nap = "nap", menuSize = "menuSize"
    static let sounds = "sounds", fullScreen = "hideInFullScreen", captures = "showInCaptures", hiddenApps = "hiddenApps"
    static let pattern = "pattern", hat = "hat", customColor = "customColor", soundVolume = "soundVolume", focus = "focusMinutes"
    static let friend = "friend", friendColor = "friendColor"
    static let fades = "fadesOverText", corner = "napsInCorner", rests = "napsWhenBusy"
    static let shortcutKey = "shortcutKey", shortcutModifiers = "shortcutModifiers", shortcutName = "shortcutName"

    static let defaults: [String: Any] = [
        scale: 1.1, color: 0, speed: 1.0, distance: 44.0, nap: 20.0, menuSize: 0.5, sounds: false, fullScreen: true, captures: true,
        pattern: 0, hat: Hat.none.rawValue, customColor: "#FF7369", soundVolume: 0.6, focus: 25,
        friend: false, friendColor: 3,
        hiddenApps: [String](), fades: true, corner: false, rests: true,
        shortcutKey: kVK_ANSI_P, shortcutModifiers: controlKey | optionKey | cmdKey, shortcutName: "⌃⌥⌘P",
    ]

    /// Early builds were called local.pulpo. Takes over their settings once.
    static func migrate(_ settings: UserDefaults) {
        guard let old = settings.persistentDomain(forName: "local.pulpo") else { return }
        for (key, value) in upgraded(old) { settings.set(value, forKey: key) }
        settings.removePersistentDomain(forName: "local.pulpo")
    }

    /// The first builds stored the size as a number in a list.
    static func upgraded(_ old: [String: Any]) -> [String: Any] {
        var new = old
        if let size = new.removeValue(forKey: "size") as? Int { new[scale] = [0.75, 1.1, 1.7][min(max(size, 0), 2)] }
        return new
    }
}

/// Things the octopus reacts to, each with its own switch.
enum Reaction: String, CaseIterable {
    case click, ink, twirl, push, dangle, climb, shake, volume, launch, listening, typing, battery, petting, gestures, strolls

    var key: String { "reaction." + rawValue }
    var title: String {
        switch self {
        case .click: "Slap where you click"
        case .ink: "Squirt ink when you right-click"
        case .twirl: "Twirl when you middle-click"
        case .push: "Push files you drag"
        case .dangle: "Hold on to windows you move"
        case .climb: "Climb kelp when you scroll"
        case .shake: "Show off or get dizzy when you shake"
        case .volume: "Sing when the volume changes"
        case .launch: "Juggle while an app starts"
        case .listening: "Listen while an app uses the microphone"
        case .typing: "Type along on a tiny keyboard"
        case .battery: "Get tired with a low battery"
        case .petting: "Purr when you pet it"
        case .gestures: "Small gestures now and then"
        case .strolls: "Stroll around the pointer"
        }
    }
}

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            BehaviourSettings().tabItem { Label("Behaviour", systemImage: "hare") }
            AppSettings().tabItem { Label("Apps", systemImage: "square.grid.2x2") }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 640)
    }
}

private struct GeneralSettings: View {
    @AppStorage(Key.scale) private var scale = 1.1
    @AppStorage(Key.color) private var color = 0
    @AppStorage(Key.customColor) private var customColor = ""
    @AppStorage(Key.pattern) private var pattern = 0
    @AppStorage(Key.friend) private var friend = false
    @AppStorage(Key.friendColor) private var friendColor = 3
    @AppStorage(Key.hat) private var hat = ""
    @AppStorage(Key.sounds) private var sounds = false
    @AppStorage(Key.soundVolume) private var soundVolume = 0.6
    @AppStorage(Key.captures) private var captures = true
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        Form {
            Stage().frame(width: 150, height: 150).frame(maxWidth: .infinity).accessibilityHidden(true)
            Section("Looks") {
                Slider(value: $scale, in: 0.5...2.5) { Text("Size") }
                Picker("Colour", selection: $color) {
                    ForEach(App.colorNames.indices, id: \.self) { Text(App.colorNames[$0]) }
                }
                if color == App.customColor {
                    ColorPicker("Your colour", selection: Binding { Color(nsColor: NSColor(hex: customColor)) } set: { customColor = NSColor($0).hex }, supportsOpacity: false)
                }
                Picker("Pattern", selection: $pattern) { ForEach(Pattern.allCases, id: \.rawValue) { Text($0.title) } }
                Picker("Hat", selection: $hat) { ForEach(Hat.allCases, id: \.rawValue) { Text($0.title) } }
            }
            Section {
                Toggle(isOn: $friend) {
                    Text("A second octopus")
                    Text("Uses a little more energy")
                }
                if friend { Picker("Its colour", selection: $friendColor) { ForEach(App.colors.indices, id: \.self) { Text(App.colors[$0].0) } } }
            }
            Section {
                Toggle(isOn: $sounds) {
                    Text("Sounds")
                    Text("Silent while an app uses the microphone, for example in calls")
                }
                if sounds { Slider(value: $soundVolume, in: 0.05...1) { Text("Volume") } }
                Toggle("Start at login", isOn: Binding { login } set: { setLogin($0) })
                Toggle("Show in screenshots, recordings and video calls", isOn: $captures)
                ShortcutRow()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login = SMAppService.mainApp.status == .enabled   // may have changed in System Settings
        }
        .alert("Could not change the login item", isPresented: Binding { problem != nil } set: { _ in problem = nil }) {} message: { Text(problem ?? "") }
    }

    private func setLogin(_ on: Bool) {
        let item = SMAppService.mainApp
        do {
            if on { try item.register() } else { try item.unregister() }
        } catch {
            if item.status != .requiresApproval { problem = error.localizedDescription }
        }
        // Turned off in System Settings before, so only the user can allow it again.
        if on && item.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        login = item.status == .enabled
    }
}

extension NSColor {
    /// From a string such as "#FF7369".
    convenience init(hex: String) {
        let value = Int(hex.dropFirst(), radix: 16) ?? 0xFF7369
        self.init(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }

    var rgb: V3 {
        guard let color = usingColorSpace(.sRGB) else { return V3(1, 0.45, 0.42) }
        return V3(Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent))
    }

    var hex: String {
        let c = simd_clamp(rgb, V3.zero, V3(repeating: 1)) * 255
        return String(format: "#%02X%02X%02X", Int(c.x.rounded()), Int(c.y.rounded()), Int(c.z.rounded()))
    }
}

private struct ShortcutRow: View {
    @AppStorage(Key.shortcutKey) private var key = 0
    @AppStorage(Key.shortcutModifiers) private var modifiers = 0
    @AppStorage(Key.shortcutName) private var name = ""
    @State private var monitor: Any?

    var body: some View {
        LabeledContent("Pause and resume") {
            Button(monitor != nil ? "Press the keys…" : name.isEmpty ? "Record Shortcut" : name) { monitor == nil ? record() : stop() }
            if !name.isEmpty { Button("Clear") { stop(); (modifiers, name) = (0, "") } }
        }
        .onDisappear(perform: stop)
    }

    private func record() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape { stop() }
            if let new = Shortcut.read(event) {
                (key, modifiers, name) = new
                stop()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private struct BehaviourSettings: View {
    @AppStorage(Key.speed) private var speed = 1.0
    @AppStorage(Key.distance) private var distance = 44.0
    @AppStorage(Key.nap) private var nap = 20.0
    @AppStorage(Key.menuSize) private var menuSize = 0.5
    @AppStorage(Key.fades) private var fades = true
    @AppStorage(Key.corner) private var corner = false
    @AppStorage(Key.rests) private var rests = true
    @AppStorage(Key.focus) private var focus = 25

    var body: some View {
        Form {
            Section("Following") {
                Slider(value: $speed, in: 0.4...2) { Text("Speed") }
                Slider(value: $distance, in: 44...130) { Text("Distance from the pointer") }
                Slider(value: $menuSize, in: 0.3...1) { Text("Size beside open menus") }
                Toggle("Turn see-through beside text you read", isOn: $fades)
            }
            Section("Napping") {
                Picker("Nap after", selection: $nap) {
                    Text("10 seconds").tag(10.0)
                    Text("20 seconds").tag(20.0)
                    Text("1 minute").tag(60.0)
                    Text("5 minutes").tag(300.0)
                    Text("Never").tag(Double.infinity)
                }
                Toggle("Nap in a corner of the screen", isOn: $corner)
                Toggle("Nap while your Mac is busy or hot", isOn: $rests)
            }
            Section { Stepper("Focus timer: \(focus) minutes", value: $focus, in: 5...120, step: 5) }
            Section("Reactions") {
                ForEach(Reaction.allCases, id: \.self) { ReactionToggle(reaction: $0) }
            }
        }
    }
}

private struct ReactionToggle: View {
    let reaction: Reaction
    @AppStorage private var isOn: Bool

    init(reaction: Reaction) {
        self.reaction = reaction
        _isOn = AppStorage(wrappedValue: true, reaction.key)
    }

    var body: some View { Toggle(reaction.title, isOn: $isOn) }
}

private struct AppSettings: View {
    @AppStorage(Key.fullScreen) private var fullScreen = true
    @State private var apps = UserDefaults.standard.stringArray(forKey: Key.hiddenApps) ?? []

    var body: some View {
        Form {
            Section { Toggle("Hide in full screen", isOn: $fullScreen) }
            Section {
                ForEach(apps, id: \.self) { id in
                    LabeledContent {
                        Button("Remove") { save(apps.filter { $0 != id }) }
                    } label: {
                        Label { Text(App.name(of: id)) } icon: { Image(nsImage: icon(id)).resizable().frame(width: 18, height: 18) }
                    }
                }
                Button("Add App…", action: add)
            } header: { Text("Hide in these apps") } footer: { Text("Or choose “Hide in …” in the menu while the app is in front.") }
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in
            apps = UserDefaults.standard.stringArray(forKey: Key.hiddenApps) ?? []
        }
    }

    private func icon(_ id: String) -> NSImage {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage()
    }

    private func save(_ list: [String]) { UserDefaults.standard.set(list, forKey: Key.hiddenApps) }

    private func add() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        guard panel.runModal() == .OK, let id = panel.url.flatMap({ Bundle(url: $0)?.bundleIdentifier }), !apps.contains(id) else { return }
        save(apps + [id])
    }
}
