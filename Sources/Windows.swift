import AppKit

/// A window of any app. Frames and layers need no privacy permission, titles and contents would.
struct ScreenWindow {
    var layer: Int, owner: pid_t, frame: CGRect   // in AppKit coordinates

    static func all() -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let top = NSScreen.screens.first?.frame.maxY ?? 0   // the list counts from the top of the first screen
        return list.compactMap { window in
            guard let layer = window[kCGWindowLayer as String] as? Int, let owner = window[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return ScreenWindow(layer: layer, owner: owner, frame: CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height))
        }
    }

    var isMenu: Bool { layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) }

    /// Whether one window has `screen` to itself. `front` is the active app.
    static func isFullScreen(_ windows: [ScreenWindow], on screen: CGRect, front: pid_t?) -> Bool {
        // Games and slide shows may simply cover everything, menu bar included.
        if windows.contains(where: { ($0.layer == 0 || $0.layer > 0 && $0.owner == front) && $0.frame.contains(screen) }) { return true }
        // Below a notch, full-screen windows are as large as zoomed ones. But their Space has no Finder desktop.
        // shortcut: with the Finder desktop turned off, zoomed windows count as full screen, find another sign if someone does that
        let desktop = Int(CGWindowLevelForKey(.desktopIconWindow))
        if windows.contains(where: { $0.layer == desktop && $0.frame.intersects(screen) }) { return false }
        return windows.contains {
            $0.layer == 0 && $0.frame.minX <= screen.minX && $0.frame.maxX >= screen.maxX && $0.frame.minY <= screen.minY && $0.frame.maxY > screen.maxY - 45
        }
    }
}
