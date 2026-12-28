import AppKit

/// One octopus in its own see-through window, which moves with it and ignores the mouse.
final class Pet {
    let octopus = Octopus()
    let view: MetalView
    private let window: NSWindow
    private let renderer: Renderer

    init() throws {
        renderer = try Renderer()
        view = MetalView(device: renderer.device)
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.contentView = view
    }

    func resize(_ size: Float) {
        octopus.fullSize = size
        let side = CGFloat(Octopus.reach * size * 2)
        window.setContentSize(NSSize(width: side, height: side))
    }

    func show(_ isVisible: Bool, inCaptures: Bool) {
        window.sharingType = inCaptures ? .readOnly : .none
        if isVisible { window.orderFrontRegardless() } else { window.orderOut(nil) }
    }

    func draw() {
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
    }
}
