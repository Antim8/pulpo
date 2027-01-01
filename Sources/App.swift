import AppKit
import SwiftUI

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private static let sizes: [(String, Double)] = [("Small", 0.75), ("Medium", 1.1), ("Large", 1.7)]
    static let colors: [(String, V3)] = [
        ("Coral", V3(1, 0.45, 0.42)), ("Lagoon", V3(0.16, 0.72, 0.72)), ("Grape", V3(0.62, 0.45, 0.93)),
        ("Mango", V3(1, 0.65, 0.2)), ("Deep Sea", V3(0.27, 0.42, 0.82)),
    ]
    /// The presets, then three that depend on the Mac or the user.
    static let colorNames = colors.map(\.0) + ["Accent Colour", "Camouflage", "Your Colour"]
    static let accentColor = colors.count, camouflage = colors.count + 1, customColor = colors.count + 2

    private let settings = UserDefaults.standard
    private let sounds = Sounds()
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var pet: Pet!
    private var octopus: Octopus { pet.octopus }
    private var friend: Pet?
    private var volume: Volume!
    private var power: Power!
    private var microphone: Microphone!
    private var charger: Bool?
    private var focusEnd: Date?, breakEnd: Date?
    private var keys: UInt32 = 0
    private var link: CADisplayLink!
    private var lastFrame = 0.0
    private var press: (point: NSPoint, pasteboard: Int, onText: Bool)?
    private var menuTimer: Timer?
    private var paused = false, isDisturbing = false, isLocked = false, isDisplayAsleep = false
    private var isHidden: Bool { paused || isDisturbing || isLocked || isDisplayAsleep }
    private var load = Load()
    private var isResting = false, keepsAwake = false, restMouse = NSPoint.zero   // naps because the Mac is busy
    private var display: NSRect?
    private var textCheck: (time: Double, mouse: NSPoint) = (0, .zero)
    private lazy var shortcut = Shortcut { [weak self] in self?.togglePause() }
    private var windows: [String: NSWindow] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        Key.migrate(settings)
        settings.register(defaults: Key.defaults)
        do { pet = try Pet() } catch {
            let alert = NSAlert()
            alert.messageText = "Pulpo can't draw on this Mac"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return NSApp.terminate(nil)
        }

        // Mouse monitors need no privacy permission. Keyboard ones would.
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown, .scrollWheel]) { [weak self] in
            self?.handle($0)
        }
        volume = Volume { [weak self] level, muted in
            guard let self, !isHidden, !isResting else { return }
            octopus.volumeChanged(to: level, muted: muted)
        }
        microphone = Microphone { [weak self] in self?.octopus.listen($0) }
        power = Power { [weak self] level, isOnPower in
            guard let self else { return }
            octopus.isTired = !isOnPower && level <= 20 && !octopus.ignored.contains(.battery)
            if charger == false && isOnPower && !isHidden && !isResting { octopus.charged() }
            charger = isOnPower
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(appWillLaunch), name: NSWorkspace.willLaunchApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(appDidLaunch), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(checkSurroundings), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(checkSurroundings), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(checkMotion), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displaySlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        // Not every game or slide show gets its own Space, and the pointer may change displays.
        Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true).tolerance = 0.3
        let others = DistributedNotificationCenter.default()
        for (name, action) in [("com.apple.HIToolbox.beginMenuTrackingNotification", #selector(menuOpened)),
                               ("com.apple.HIToolbox.endMenuTrackingNotification", #selector(menuClosed)),
                               ("com.apple.screenIsLocked", #selector(screenLocked)), ("com.apple.screenIsUnlocked", #selector(screenUnlocked))] {
            others.addObserver(self, selector: action, name: .init(name), object: nil, suspensionBehavior: .deliverImmediately)
        }
        octopus.onSound = { [weak self] sound in
            guard let self, settings.bool(forKey: Key.sounds), !microphone.isInUse else { return }
            sounds.play(sound)
        }

        link = pet.view.displayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        checkMotion()
        apply()
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: UserDefaults.didChangeNotification, object: nil)
        octopus.play(.wave)
    }

    // MARK: What happens around it

    @objc private func checkMotion() { octopus.isCalm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    @objc private func tick() {
        if let end = focusEnd, end <= Date() {
            (focusEnd, breakEnd) = (nil, Date() + 60)
            octopus.isFocused = false
            octopus.play(.cheer)
        }
        if let end = breakEnd, end <= Date() { breakEnd = nil }
        load.measure()
        checkLoad()
        showStatus()
        Look.dress(octopus)   // the day or what is under it may have changed
        checkSurroundings()
    }

    /// Naps while the Mac is busy, and stops drawing once asleep.
    private func checkLoad() {
        if !load.isHigh { keepsAwake = false }
        let now = load.isHigh && !keepsAwake && settings.bool(forKey: Key.rests)
        guard now != isResting else { return }
        isResting = now
        if now {
            menuClosed()
            (press, restMouse) = (nil, NSEvent.mouseLocation)
            (octopus.isBusy, octopus.isOnText) = (false, false)
        }
        octopus.isExhausted = now
        showOrHide()
    }

    /// For when the user wants it anyway. Lasts until the Mac is calm again.
    private func wakeAnyway() {
        keepsAwake = true
        checkLoad()
        showStatus()
    }

    private func showStatus() {
        let minutes = focusEnd.map { Int(($0.timeIntervalSinceNow / 60).rounded(.up)) }
        let title = minutes.map { "🐙 \($0) min" } ?? (breakEnd != nil ? "🐙 Time for a break!" : isResting ? "🐙 💤" : "🐙")
        guard status.button?.title != title else { return }
        status.button?.title = title
        status.button?.setAccessibilityLabel(title.replacingOccurrences(of: "🐙", with: "Pulpo"))
    }

    private func toggleFocus() {
        focusEnd = focusEnd == nil ? Date() + Double(settings.integer(forKey: Key.focus)) * 60 : nil
        breakEnd = nil
        octopus.isFocused = focusEnd != nil
        showStatus()
    }

    /// Hides in full screen and in apps the user chose.
    @objc private func checkSurroundings() {
        guard !paused, !isLocked, !isDisplayAsleep else { return }
        let front = NSWorkspace.shared.frontmostApplication
        var now = front?.bundleIdentifier.map((settings.stringArray(forKey: Key.hiddenApps) ?? []).contains) ?? false
        if !now, settings.bool(forKey: Key.fullScreen),
           let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })?.frame {
            now = ScreenWindow.isFullScreen(ScreenWindow.all(), on: screen, front: front?.processIdentifier)
        }
        guard now != isDisturbing else { return }
        isDisturbing = now
        if !now { appear() }
        showOrHide()
    }

    // Nobody looks, so do not draw.
    @objc private func displaySlept() { isDisplayAsleep = true; showOrHide() }
    @objc private func displayWoke() { isDisplayAsleep = false; showOrHide() }
    @objc private func screenLocked() { isLocked = true; showOrHide() }
    @objc private func screenUnlocked() { isLocked = false; appear(); showOrHide() }

    private func appear() {
        octopus.appear()
        friend?.octopus.appear()
    }

    private var isStill: Bool { isResting && octopus.isStill && friend?.octopus.isStill ?? true }

    private func showOrHide() {
        if isHidden { menuClosed() }
        link.isPaused = isHidden || isStill
        for pet in [pet, friend] { pet?.show(!isHidden, inCaptures: settings.bool(forKey: Key.captures)) }
    }

    private func handle(_ event: NSEvent) {
        guard !isHidden, !isResting else { return }
        switch event.type {
        case .leftMouseDown:
            press = (NSEvent.mouseLocation, NSPasteboard(name: .drag).changeCount, isPointerOnText())
            octopus.click()
        case .leftMouseUp: press = nil
        case .rightMouseDown: octopus.squirtInk()
        case .otherMouseDown: octopus.twirl()
        case .scrollWheel where event.scrollingDeltaY != 0:
            octopus.scroll(Float(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 1 : 10))
        default: break
        }
    }

    private let textCursor = NSCursor.iBeam.image.tiffRepresentation
    private func isPointerOnText() -> Bool {
        NSCursor.currentSystem?.image.tiffRepresentation == textCursor
    }

    @objc private func appWillLaunch() {
        guard !isResting else { return }
        octopus.isBusy = true
        // Some apps never report that they finished starting.
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(appDidLaunch), object: nil)
        perform(#selector(appDidLaunch), with: nil, afterDelay: 12)
    }

    @objc private func appDidLaunch() { octopus.isBusy = false }

    @objc private func menuOpened() {
        guard !isHidden, !isResting else { return }
        octopus.menuOpened()
        // The menu appears a moment after this, and submenus come and go.
        menuTimer?.invalidate()
        menuTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.octopus.menus = ScreenWindow.all().filter(\.isMenu).map {
                (V2(Float($0.frame.minX), Float($0.frame.minY)), V2(Float($0.frame.maxX), Float($0.frame.maxY)))
            }
        }
        RunLoop.main.add(menuTimer!, forMode: .common)
        // An app that quits with an open menu never reports that it closed.
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(menuClosed), object: nil)
        perform(#selector(menuClosed), with: nil, afterDelay: 60)
    }

    @objc private func menuClosed() {
        menuTimer?.invalidate()
        octopus.menuClosed()
    }

    /// Dragging a file, picture or text fills the drag pasteboard. Moving a window or selecting text does not.
    /// A selection starts with the text pointer.
    private func currentDrag(_ mouse: NSPoint) -> Drag {
        if NSEvent.pressedMouseButtons & 1 == 0 { press = nil }
        guard let press, hypot(press.point.x - mouse.x, press.point.y - mouse.y) > 5 else { return .none }
        return NSPasteboard(name: .drag).changeCount != press.pasteboard ? .push : press.onText ? .select : .tow
    }

    @objc private func frame(_ link: CADisplayLink) {
        let mouse = isResting ? restMouse : NSEvent.mouseLocation
        if let display = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            if let old = self.display, old != display.frame {
                octopus.changeDisplay()
                friend?.octopus.changeDisplay()
                checkSurroundings()
            }
            self.display = display.frame
            let screen = display.visibleFrame
            octopus.bounds = (V2(Float(screen.minX), Float(screen.minY)), V2(Float(screen.maxX), Float(screen.maxY)))
        }
        if !isResting && link.timestamp - textCheck.time > 0.12 && mouse != textCheck.mouse {
            textCheck = (link.timestamp, mouse)
            octopus.isOnText = settings.bool(forKey: Key.fades) && isPointerOnText()
        }
        // Only how many keys were pressed, never which. That needs no permission.
        let pressed = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
        if pressed != keys && keys != 0 && !isResting { octopus.type(Int(pressed &- keys)) }
        keys = pressed
        // The time at which this frame will be seen, so steps stay even when the frame rate changes.
        let elapsed = Float(link.targetTimestamp - lastFrame), pointer = V2(Float(mouse.x), Float(mouse.y))
        lastFrame = link.targetTimestamp
        octopus.step(elapsed, pointer: pointer, drag: currentDrag(mouse))
        pet.draw()
        if let friend {
            friend.octopus.keepCompany(with: octopus, pointer: pointer, elapsed)
            friend.draw()
        }
        if isStill { link.isPaused = true }

        let rate = max(octopus.frameRate, friend?.octopus.frameRate ?? 0)
        if link.preferredFrameRateRange.preferred != rate {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        }
    }

    // MARK: Settings and menu

    @objc private func settingsChanged() {
        // Settings can change several times in a row and on any thread.
        DispatchQueue.main.async { [self] in
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(apply), object: nil)
            perform(#selector(apply), with: nil, afterDelay: 0, inModes: [.common])
        }
    }

    @objc private func apply() {
        pet.resize(Float(min(max(settings.double(forKey: Key.scale), 0.5), 2.5)))
        Look.dress(octopus)
        sounds.volume = settings.float(forKey: Key.soundVolume)
        octopus.pace = Float(settings.double(forKey: Key.speed))
        octopus.seat = Float(settings.double(forKey: Key.distance))
        octopus.sleepDelay = settings.double(forKey: Key.nap)
        octopus.menuSize = Float(settings.double(forKey: Key.menuSize))
        octopus.napsInCorner = settings.bool(forKey: Key.corner)
        octopus.ignored = Set(Reaction.allCases.filter { settings.object(forKey: $0.key) as? Bool == false })
        if settings.bool(forKey: Key.friend) {
            if friend == nil { friend = try? Pet() }
            let choice = settings.integer(forKey: Key.friendColor)
            friend?.resize(octopus.fullSize)
            friend?.octopus.tint = Self.colors[Self.colors.indices.contains(choice) ? choice : 0].1
            friend?.octopus.seat = Octopus.friendSeat
            friend?.octopus.sleepDelay = octopus.sleepDelay
            friend?.octopus.menuSize = octopus.menuSize
            friend?.octopus.pace = octopus.pace
            // It only does what it sees the other one do, and small gestures.
            friend?.octopus.ignored = Set(Reaction.allCases).subtracting(octopus.ignored.contains(.gestures) ? [] : [.gestures])
        } else {
            friend?.show(false, inCaptures: true)
            friend = nil
        }
        shortcut.use(key: settings.integer(forKey: Key.shortcutKey), modifiers: settings.integer(forKey: Key.shortcutModifiers))
        showStatus()
        showOrHide()
        checkSurroundings()
        status.button?.appearsDisabled = paused
        if status.menu == nil {
            status.menu = NSMenu()
            status.menu!.delegate = self
        }
    }

    static func name(of bundle: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
            .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundle
    }

    /// Built each time it opens, so it always shows the current state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, to target: NSMenu, on: Bool = false, _ action: @escaping () -> Void) {
            let item = ActionItem(title: title, action: action)
            item.state = on ? .on : .off
            target.addItem(item)
        }
        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: ""), sub = NSMenu()
            item.submenu = sub
            menu.addItem(item)
            return sub
        }
        if isResting { add("Wake Pulpo (Your Mac Is Busy)", to: menu) { [self] in wakeAnyway() } }
        let shortcutName = settings.string(forKey: Key.shortcutName) ?? ""
        add((paused ? "Resume" : "Pause") + (shortcutName.isEmpty ? "" : "   " + shortcutName), to: menu) { [self] in togglePause() }
        if let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier, id != Bundle.main.bundleIdentifier {
            let apps = settings.stringArray(forKey: Key.hiddenApps) ?? [], isOn = apps.contains(id)
            add("Hide in \(front.localizedName ?? id)", to: menu, on: isOn) { [self] in
                settings.set(isOn ? apps.filter { $0 != id } : apps + [id], forKey: Key.hiddenApps)
            }
        }
        add(focusEnd == nil ? "Focus for \(settings.integer(forKey: Key.focus)) Minutes" : "Stop Focusing", to: menu) { [self] in toggleFocus() }
        menu.addItem(.separator())
        let toys = submenu("Play")
        for (title, play) in [("Drop a Shrimp", { $0.feed() }), ("Hide in a Clam", { $0.toy(.hide) }), ("Open a Jar", { $0.toy(.jar) })] as [(String, (Octopus) -> Void)] {
            add(title, to: toys) { [self] in wakeAnyway(); play(octopus) }
        }
        let hasFriend = settings.bool(forKey: Key.friend)
        add("Second Octopus", to: menu, on: hasFriend) { [self] in settings.set(!hasFriend, forKey: Key.friend) }
        let colors = submenu("Colour"), color = settings.integer(forKey: Key.color)
        for (i, name) in Self.colorNames.enumerated() { add(name, to: colors, on: i == color) { [self] in settings.set(i, forKey: Key.color) } }
        let patterns = submenu("Pattern"), pattern = settings.integer(forKey: Key.pattern)
        for choice in Pattern.allCases { add(choice.title, to: patterns, on: choice.rawValue == pattern) { [self] in settings.set(choice.rawValue, forKey: Key.pattern) } }
        let hats = submenu("Hat"), hat = settings.string(forKey: Key.hat)
        for choice in Hat.allCases { add(choice.title, to: hats, on: choice.rawValue == hat) { [self] in settings.set(choice.rawValue, forKey: Key.hat) } }
        let sizes = submenu("Size"), scale = settings.double(forKey: Key.scale)
        for (name, value) in Self.sizes { add(name, to: sizes, on: abs(value - scale) < 0.01) { [self] in settings.set(value, forKey: Key.scale) } }
        let hasSounds = settings.bool(forKey: Key.sounds)
        add("Sounds", to: menu, on: hasSounds) { [self] in settings.set(!hasSounds, forKey: Key.sounds) }
        menu.addItem(.separator())
        add("All Animations…", to: menu) { [self] in open("Pulpo Animations", GalleryView()) }
        add("Settings…", to: menu) { [self] in open("Pulpo Settings", SettingsView()) }
        add("Check for Updates…", to: menu) { Task { await Updates.check() } }
        add("Quit Pulpo", to: menu) { NSApp.terminate(nil) }
    }

    private func togglePause() { paused.toggle(); apply() }

    private func open(_ title: String, _ view: some View) {
        let window = windows[title] ?? NSWindow(contentViewController: NSHostingController(rootView: view))
        if windows[title] == nil {
            window.title = title
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            windows[title] = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Closed windows go away completely, so nothing in them keeps drawing.
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        windows[window.title] = nil
    }
}

/// A menu item that runs a closure.
private final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(title: String, action: @escaping () -> Void) {
        run = action
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { run() }
}
