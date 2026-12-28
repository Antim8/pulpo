import AppKit

final class App: NSObject, NSApplicationDelegate {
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
    private var paused = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings.register(defaults: ["size": 1, "color": 0, "sounds": false])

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
            guard let self, !paused else { return }
            octopus.volumeChanged(to: level, muted: muted)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(appWillLaunch), name: NSWorkspace.willLaunchApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(appDidLaunch), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        let menus = DistributedNotificationCenter.default()
        menus.addObserver(self, selector: #selector(menuOpened), name: .init("com.apple.HIToolbox.beginMenuTrackingNotification"),
                          object: nil, suspensionBehavior: .deliverImmediately)
        menus.addObserver(self, selector: #selector(menuClosed), name: .init("com.apple.HIToolbox.endMenuTrackingNotification"),
                          object: nil, suspensionBehavior: .deliverImmediately)
        octopus.onClip = { [weak self] in self?.playSound(for: $0) }

        link = view.displayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        status.button?.title = "🐙"
        status.button?.setAccessibilityLabel("Pulpo")
        apply()
        octopus.play(.wave)
    }

    private func handle(_ event: NSEvent) {
        guard !paused else { return }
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
        guard !paused else { return }
        octopus.menuOpened()
        // The menu appears a moment after this, and submenus come and go.
        menuTimer?.invalidate()
        menuTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.octopus.menus = App.menuFrames() }
        RunLoop.main.add(menuTimer!, forMode: .common)
        // An app that quits with an open menu never reports that it closed.
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(menuClosed), object: nil)
        perform(#selector(menuClosed), with: nil, afterDelay: 60)
    }

    @objc private func menuClosed() {
        menuTimer?.invalidate()
        octopus.menuClosed()
    }

    /// Window frames need no privacy permission. They count from the top of the first screen.
    private static func menuFrames() -> [(low: V2, high: V2)] {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let top = Float(NSScreen.screens.first?.frame.maxY ?? 0)
        return windows.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow)),
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return (V2(Float(frame.minX), top - Float(frame.maxY)), V2(Float(frame.maxX), top - Float(frame.minY)))
        }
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
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })?.visibleFrame {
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
        var look = octopus.look
        look.view.x = (corner.x.rounded() - corner.x) / octopus.size
        look.view.y = (corner.y.rounded() - corner.y) / octopus.size
        view.fit(scale: window.backingScaleFactor)
        renderer.draw(octopus.solid, octopus.clear, look, to: view.metal)

        let rate = octopus.frameRate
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
        link.isPaused = paused
        if paused { window.orderOut(nil) } else { window.orderFrontRegardless() }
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
        menu.addItem(submenu("Colour", Self.colors.map(\.0), "color", #selector(pickColor)))
        menu.addItem(submenu("Size", Self.sizes.map(\.0), "size", #selector(pickSize)))
        menu.addItem(item("Sounds", #selector(toggleSounds), on: settings.bool(forKey: "sounds")))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Pulpo", action: #selector(NSApplication.terminate), keyEquivalent: "q"))
        return menu
    }

    @objc private func togglePause() { paused.toggle(); apply() }
    @objc private func pickColor(_ item: NSMenuItem) { settings.set(item.tag, forKey: "color"); apply() }
    @objc private func pickSize(_ item: NSMenuItem) { settings.set(item.tag, forKey: "size"); apply() }
    @objc private func toggleSounds() { settings.set(!settings.bool(forKey: "sounds"), forKey: "sounds"); apply() }
}
