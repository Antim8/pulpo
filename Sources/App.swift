import AppKit
import ServiceManagement

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let sizes: [(String, Float)] = [("Small", 0.75), ("Medium", 1.1), ("Large", 1.7)]
    static let colors: [(String, V3)] = [
        ("Coral", V3(1, 0.45, 0.42)), ("Lagoon", V3(0.16, 0.72, 0.72)), ("Grape", V3(0.62, 0.45, 0.93)),
        ("Mango", V3(1, 0.65, 0.2)), ("Deep Sea", V3(0.27, 0.42, 0.82)),
    ]

    private let settings = UserDefaults.standard
    private let octopus = Octopus()
    private let sounds = Sounds()
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var window: NSWindow!
    private var view: MetalView!
    private var renderer: Renderer!
    private var volume: Volume!
    private var link: CADisplayLink!
    private var lastFrame = 0.0
    private var press: (point: NSPoint, pasteboard: Int, onText: Bool)?
    private var menuTimer: Timer?
    private var paused = false, isFullScreen = false, isLocked = false, isDisplayAsleep = false
    private var isHidden: Bool { paused || isFullScreen || isLocked || isDisplayAsleep }
    private var loginItem: NSMenuItem!
    private var display: NSRect?
    private lazy var shortcut = Shortcut { [weak self] in self?.togglePause() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings.register(defaults: ["size": 1, "color": 0, "sounds": false, "hideInFullScreen": true, "shortcut": 1])

        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        do { renderer = try Renderer() } catch {
            let alert = NSAlert()
            alert.messageText = "Pulpo can't draw on this Mac"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return NSApp.terminate(nil)
        }
        view = MetalView(device: renderer.device)
        window.contentView = view

        // Mouse monitors need no privacy permission. Keyboard ones would.
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown, .scrollWheel]) { [weak self] in
            self?.handle($0)
        }
        volume = Volume { [weak self] level, muted in
            guard let self, !isHidden else { return }
            octopus.volumeChanged(to: level, muted: muted)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(appWillLaunch), name: NSWorkspace.willLaunchApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(appDidLaunch), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(checkFullScreen), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(checkMotion), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displaySlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        // Not every game or slide show gets its own Space, and the pointer may change displays.
        Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(checkFullScreen), userInfo: nil, repeats: true).tolerance = 0.3
        let menus = DistributedNotificationCenter.default()
        menus.addObserver(self, selector: #selector(menuOpened), name: .init("com.apple.HIToolbox.beginMenuTrackingNotification"),
                          object: nil, suspensionBehavior: .deliverImmediately)
        menus.addObserver(self, selector: #selector(menuClosed), name: .init("com.apple.HIToolbox.endMenuTrackingNotification"),
                          object: nil, suspensionBehavior: .deliverImmediately)
        menus.addObserver(self, selector: #selector(screenLocked), name: .init("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
        menus.addObserver(self, selector: #selector(screenUnlocked), name: .init("com.apple.screenIsUnlocked"), object: nil, suspensionBehavior: .deliverImmediately)
        octopus.onClip = { [weak self] in self?.playSound(for: $0) }

        link = view.displayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        status.button?.title = "🐙"
        status.button?.setAccessibilityLabel("Pulpo")
        checkMotion()
        _ = shortcut.use(settings.integer(forKey: "shortcut"))
        apply()
        octopus.play(.wave)
    }

    @objc private func checkMotion() { octopus.isCalm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    @objc private func checkFullScreen() {
        guard !paused, !isLocked, !isDisplayAsleep else { return }
        var now = false
        if settings.bool(forKey: "hideInFullScreen"),
           let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })?.frame {
            now = ScreenWindow.isFullScreen(ScreenWindow.all(), on: screen, front: NSWorkspace.shared.frontmostApplication?.processIdentifier)
        }
        guard now != isFullScreen else { return }
        isFullScreen = now
        if !now { octopus.appear() }
        showOrHide()
    }

    // Nobody looks, so do not draw.
    @objc private func displaySlept() { isDisplayAsleep = true; showOrHide() }
    @objc private func displayWoke() { isDisplayAsleep = false; showOrHide() }
    @objc private func screenLocked() { isLocked = true; showOrHide() }
    @objc private func screenUnlocked() { isLocked = false; octopus.appear(); showOrHide() }

    private func showOrHide() {
        if isHidden { menuClosed() }
        link.isPaused = isHidden
        if isHidden { window.orderOut(nil) } else { window.orderFrontRegardless() }
    }

    private func handle(_ event: NSEvent) {
        guard !isHidden else { return }
        switch event.type {
        case .leftMouseDown:
            let onText = NSCursor.currentSystem?.image.tiffRepresentation == NSCursor.iBeam.image.tiffRepresentation
            press = (NSEvent.mouseLocation, NSPasteboard(name: .drag).changeCount, onText)
            octopus.click()
        case .leftMouseUp: press = nil
        case .rightMouseDown: octopus.squirtInk()
        case .otherMouseDown: octopus.twirl()
        case .scrollWheel where event.scrollingDeltaY != 0:
            octopus.scroll(Float(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 1 : 10))
        default: break
        }
    }

    private func playSound(for clip: Clip) {
        guard settings.bool(forKey: "sounds") else { return }
        switch clip {
        case .tap: Sounds.play(sounds.pop)
        case .ink: Sounds.play(sounds.ink)
        case .twirl, .cheer, .shimmer, .proud: Sounds.play(sounds.twirl)
        case .dizzy: Sounds.play(sounds.dizzy)
        default: break
        }
    }

    @objc private func appWillLaunch() {
        octopus.isBusy = true
        // Some apps never report that they finished starting.
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(appDidLaunch), object: nil)
        perform(#selector(appDidLaunch), with: nil, afterDelay: 12)
    }

    @objc private func menuOpened() {
        guard !isHidden else { return }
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

    @objc private func appDidLaunch() { octopus.isBusy = false }

    /// Dragging a file, picture or text fills the drag pasteboard. Moving a window or selecting text does not.
    /// A selection starts with the text pointer.
    private func currentDrag(_ mouse: NSPoint) -> Drag {
        if NSEvent.pressedMouseButtons & 1 == 0 { press = nil }
        guard let press, hypot(press.point.x - mouse.x, press.point.y - mouse.y) > 5 else { return .none }
        return NSPasteboard(name: .drag).changeCount != press.pasteboard ? .push : press.onText ? .select : .tow
    }

    @objc private func frame(_ link: CADisplayLink) {
        let mouse = NSEvent.mouseLocation
        if let display = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            if let old = self.display, old != display.frame {
                octopus.changeDisplay()
                checkFullScreen()
            }
            self.display = display.frame
            let screen = display.visibleFrame
            octopus.bounds = (V2(Float(screen.minX), Float(screen.minY)), V2(Float(screen.maxX), Float(screen.maxY)))
        }
        let elapsed = Float(link.timestamp - lastFrame)
        lastFrame = link.timestamp
        octopus.step(elapsed, pointer: V2(Float(mouse.x), Float(mouse.y)), drag: currentDrag(mouse))

        // Windows sit on whole points. The drawing makes up for the rest, so slow steps stay smooth.
        let half = window.frame.width / 2
        let corner = octopus.position * octopus.size - Float(half)
        let origin = NSPoint(x: CGFloat(corner.x.rounded()), y: CGFloat(corner.y.rounded()))
        if window.frame.origin != origin { window.setFrameOrigin(origin) }
        if window.alphaValue != CGFloat(octopus.opacity) { window.alphaValue = CGFloat(octopus.opacity) }
        var look = octopus.look
        look.view.x = (corner.x.rounded() - corner.x) / octopus.size
        look.view.y = (corner.y.rounded() - corner.y) / octopus.size
        view.fit(scale: window.backingScaleFactor)
        renderer.draw(octopus.solid, octopus.clear, look, to: view.metal)

        let rate = min(octopus.frameRate, ProcessInfo.processInfo.isLowPowerModeEnabled ? 60 : 120)
        if link.preferredFrameRateRange.preferred != rate {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: min(rate, 60), maximum: rate, preferred: rate)
        }
    }

    // MARK: Menu

    private func apply() {
        let size = Self.sizes[min(max(settings.integer(forKey: "size"), 0), Self.sizes.count - 1)].1
        let side = CGFloat(Octopus.reach * size * 2)
        octopus.fullSize = size
        octopus.tint = Self.colors[min(max(settings.integer(forKey: "color"), 0), Self.colors.count - 1)].1
        window.setContentSize(NSSize(width: side, height: side))
        showOrHide()
        status.button?.appearsDisabled = paused
        status.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        func item(_ title: String, _ action: Selector, tag: Int = 0, on: Bool = false) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.tag = tag
            item.state = on ? .on : .off
            return item
        }
        func submenu(_ title: String, _ names: [String], _ key: String, _ action: Selector) -> NSMenuItem {
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            parent.submenu = NSMenu()
            for (i, name) in names.enumerated() {
                parent.submenu!.addItem(item(name, action, tag: i, on: settings.integer(forKey: key) == i))
            }
            return parent
        }
        let menu = NSMenu()
        menu.addItem(item(paused ? "Resume" : "Pause", #selector(togglePause)))
        menu.addItem(.separator())
        menu.addItem(submenu("Pause Shortcut", Shortcut.choices.map(\.name), "shortcut", #selector(pickShortcut)))
        menu.addItem(submenu("Colour", Self.colors.map(\.0), "color", #selector(pickColor)))
        menu.addItem(submenu("Size", Self.sizes.map(\.0), "size", #selector(pickSize)))
        menu.addItem(item("Sounds", #selector(toggleSounds), on: settings.bool(forKey: "sounds")))
        menu.addItem(item("Hide in Full Screen", #selector(toggleFullScreen), on: settings.bool(forKey: "hideInFullScreen")))
        loginItem = item("Start at Login", #selector(toggleLogin))
        menu.addItem(loginItem)
        menu.delegate = self
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Pulpo", action: #selector(NSApplication.terminate), keyEquivalent: "q"))
        return menu
    }

    /// Login items can also be changed in System Settings, so look every time.
    func menuNeedsUpdate(_ menu: NSMenu) { loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off }

    @objc private func toggleLogin() {
        let login = SMAppService.mainApp
        do {
            if login.status == .enabled { try login.unregister() } else { try login.register() }
        } catch where login.status != .requiresApproval {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        } catch {}
        // Turned off in System Settings before, so only the user can allow it again.
        if login.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    @objc private func toggleFullScreen() {
        settings.set(!settings.bool(forKey: "hideInFullScreen"), forKey: "hideInFullScreen")
        checkFullScreen()
        apply()
    }

    @objc private func togglePause() { paused.toggle(); apply() }
    @objc private func pickShortcut(_ item: NSMenuItem) {
        if shortcut.use(item.tag) {
            settings.set(item.tag, forKey: "shortcut")
        } else {
            _ = shortcut.use(settings.integer(forKey: "shortcut"))
            let alert = NSAlert()
            alert.messageText = "\(item.title) is not available"
            alert.informativeText = "Another app may already use this shortcut."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        apply()
    }

    @objc private func pickColor(_ item: NSMenuItem) { settings.set(item.tag, forKey: "color"); apply() }
    @objc private func pickSize(_ item: NSMenuItem) { settings.set(item.tag, forKey: "size"); apply() }
    @objc private func toggleSounds() { settings.set(!settings.bool(forKey: "sounds"), forKey: "sounds"); apply() }
}
