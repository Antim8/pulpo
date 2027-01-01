import AppKit
import simd

/// Skin patterns, drawn by the shader. The raw values are the numbers it knows.
enum Pattern: Int, CaseIterable {
    case plain, stripes, bands, speckles, blueRings

    var title: String {
        switch self {
        case .plain: "Plain"
        case .stripes: "Stripes"
        case .bands: "Bands"
        case .speckles: "Speckles"
        case .blueRings: "Glowing Blue Rings"
        }
    }
}

enum Hat: String, CaseIterable {
    case none, holidays, party, santa, crown, witch, shell

    var title: String {
        switch self {
        case .none: "None"
        case .holidays: "On Holidays"
        case .party: "Party Hat"
        case .santa: "Santa Hat"
        case .crown: "Crown"
        case .witch: "Witch Hat"
        case .shell: "Shell"
        }
    }

    /// The hat to wear on a day. Only `holidays` depends on it.
    func on(_ date: Date, _ calendar: Calendar = .current) -> Hat {
        guard self == .holidays else { return self }
        switch (calendar.component(.month, from: date), calendar.component(.day, from: date)) {
        case (12, 31), (1, 1): return .party
        case (12, ...26): return .santa
        case (10, 24...): return .witch
        default: return .none
        }
    }

    /// Stands on the origin, about 14 wide.
    var mesh: Mesh? { Self.meshes[self] }

    private static let meshes: [Hat: Mesh] = {
        func cone(_ points: [V3], _ radii: [Float], _ color: V4, into mesh: inout Mesh) { mesh.addTube(points, radii, sides: 20, color: color, lit: true) }
        func hoop(_ radius: Float, _ thickness: Float, _ y: Float, _ color: V4, into mesh: inout Mesh) {
            let points = (0...24).map { k in let a = Float(k) / 24 * 2 * .pi; return V3(cos(a) * radius, y, sin(a) * radius) }
            mesh.addTube(points, points.map { _ in thickness }, sides: 8, color: color, lit: true)
        }
        let ball = Mesh.ball(sides: 12, lit: true)
        let white = V4(0.97, 0.96, 0.94, 1), red = V4(0.86, 0.14, 0.17, 1), gold = V4(1, 0.78, 0.2, 1), night = V4(0.27, 0.2, 0.38, 1)

        var party = Mesh()
        cone([V3(0, -1, 0), V3(0, 8, 0), V3(0, 17, 0)], [7.5, 3.9, 0.3], V4(0.25, 0.62, 0.95, 1), into: &party)
        for (x, y, z) in [(-2.5, 3, 5.2), (3, 6, 3.9), (-0.6, 9.5, 3.3), (4.6, 1.6, 4.4)] as [(Float, Float, Float)] {
            party.add(ball, at: V3(x, y, z), scale: V3(repeating: 1.3), tint: V4(1, 0.87, 0.35, 1))
        }
        party.add(ball, at: V3(0, 17.5, 0), scale: V3(repeating: 2.6), tint: V4(1, 0.45, 0.6, 1))

        var santa = Mesh()
        cone([V3(0, 0, 0), V3(0, 6, 0), V3(1.5, 11, 0), V3(5, 14, 0), V3(9.5, 13, 0)], [8, 6.6, 4.7, 2.9, 1], red, into: &santa)
        hoop(8, 2.3, 0.5, white, into: &santa)
        santa.add(ball, at: V3(11, 11.8, 0), scale: V3(repeating: 2.7), tint: white)

        var crown = Mesh()
        cone([V3(0, -1, 0), V3(0, 4, 0)], [7, 7.7], gold, into: &crown)
        hoop(7.1, 0.9, -0.6, gold, into: &crown)
        for k in 0..<7 {
            let a = Float(k) / 7 * 2 * .pi + .pi / 2, out = V3(cos(a), 0, sin(a))
            cone([out * 7.4 + V3(0, 2.5, 0), out * 8 + V3(0, 9, 0)], [2.3, 0.4], gold, into: &crown)
            crown.add(ball, at: out * 8 + V3(0, 9.3, 0), scale: V3(repeating: 1.1), tint: k % 2 == 0 ? red : V4(0.3, 0.6, 0.95, 1))
        }

        var witch = Mesh()
        cone([V3(0, -0.8, 0), V3(0, 0, 0), V3(0, 0.6, 0)], [14, 14.5, 7], night, into: &witch)
        cone([V3(0, 0, 0), V3(0, 8, 0), V3(-1, 14, 0), V3(-4.5, 19, 0)], [7.6, 4.6, 2.6, 0.4], night, into: &witch)
        hoop(6.9, 1.1, 1.8, V4(0.98, 0.55, 0.15, 1), into: &witch)

        var shell = Mesh()
        shell.add(Toy.shell, at: V3(0, 7, 0), scale: V3(repeating: 0.4))
        return [.party: party, .santa: santa, .crown: crown, .witch: witch, .shell: shell]
    }()
}

/// Things to play with.
enum Toy {
    /// A snail shell, a tube that winds up and gets thicker, about 50 wide.
    static let shell: Mesh = {
        var mesh = Mesh()
        let steps = 72, sides = 16
        func radius(_ u: Float) -> Float { 1.4 + 6.2 * pow(u, 1.1) }
        let points: [V3] = (0...steps).map { k in
            let u = Float(k) / Float(steps), a = -u * 2.4 * 2 * .pi + 2.2, r = 0.5 + 17.5 * pow(u, 1.2)
            return V3(cos(a) * r, sin(a) * r, 13 * (1 - u))
        }
        mesh.addTube(points, (0...steps).map { radius(Float($0) / Float(steps)) }, sides: sides, lit: true)
        // Soft bands of two colours along the winding.
        for i in mesh.vertices.indices {
            let band = ramp(-0.35, 0.35, sin(Float(i / (sides + 1)) * 0.75))
            mesh.vertices[i].color = simd_mix(V4(0.86, 0.55, 0.38, 1), V4(1, 0.9, 0.76, 1), V4(repeating: band))
        }
        mesh.add(.ball(lit: true), at: points[steps], scale: V3(repeating: radius(1)), tint: V4(0.55, 0.3, 0.27, 1))
        return mesh
    }()

    /// Half a clam like a bowl, 1 in every direction: ribs outside, mother-of-pearl inside.
    static let clam: Mesh = {
        var mesh = Mesh()
        let steps = 12, sides = 96, ribs: Float = 20
        let outside = (0...steps).map { (Float($0) / Float(steps) * .pi / 2, Float(1)) }
        for (a, size) in outside + outside.reversed().map({ ($0.0, Float(0.9)) }) {
            for j in 0...sides {
                let round = Float(j) / Float(sides) * 2 * .pi, rib = cos(round * ribs), height = 0.035 * sin(a)
                let way = V3(sin(round), 0, cos(round)), along = V3(cos(round), 0, -sin(round))
                let out = way * sin(a) + V3(0, -cos(a), 0), r = size + rib * height
                let band = ramp(-0.5, 0.6, sin(a * 11)) * 0.55 + (1 - rib) * 0.16
                let color = size == 1 ? simd_mix(V4(1, 0.91, 0.76, 1), V4(0.72, 0.42, 0.3, 1), V4(repeating: band)) : V4(1, 0.87, 0.85, 1)
                let normal = size == 1 ? simd_normalize(out + along * (ribs * height * sin(round * ribs) * 0.7)) : -out
                mesh.vertices.append(Vertex(position: V4(out * r, 3), normal: V4(normal, 0), color: color))
            }
        }
        let row = UInt32(sides + 1)
        for k in 0..<UInt32(2 * steps + 1) {
            for j in 0..<UInt32(sides) {
                let a = k * row + j
                mesh.indices += [a, a + row, a + 1, a + 1, a + row, a + row + 1]
            }
        }
        return mesh
    }()
    static let clamCenter = V3(0, -12, 2), clamSize = V3(27, 15, 23), lidSize = V3(27, 20, 23)
    static let clamTilt = simd_quatf(angle: 0.24, axis: V3(1, 0, 0))

    /// How far the upper half is open, in radians: pulled almost shut, closed, a careful look, open.
    static func clamGap(_ u: Float) -> Float {
        var gap = mix(1.75, 0.5, ramp(0.27, 0.4, u))
        gap = mix(gap, 0, ramp(0.55, 0.59, u))
        gap = mix(gap, 0.42, ramp(0.71, 0.76, u))
        return mix(gap, 1.75, ramp(0.86, 0.92, u))
    }

    /// Turns a point of the closed upper half around the hinge at the back.
    static func onLid(_ point: V3, _ gap: Float) -> V3 {
        let hinge = V3(0, 0, -clamSize.z)
        return clamCenter + clamTilt.act(hinge + simd_quatf(angle: -gap, axis: V3(1, 0, 0)).act(point - hinge))
    }

    /// Where the jar stands.
    static let jarSpot = V3(26, -28, 16)

    /// A shrimp lying on its side, head to the right, about 15 long.
    static let shrimp: Mesh = {
        var mesh = Mesh()
        let pink = V4(1, 0.62, 0.5, 1), ball = Mesh.ball(sides: 10, lit: true)
        let body: [V3] = (0...8).map { let a = Float($0) / 8 * 2.7 + 0.35; return V3(-cos(a + 0.5) * -6, sin(a) * 6 - 3, 0) }
        mesh.addTube(body, [0.9, 1.7, 2.3, 2.7, 2.9, 2.8, 2.5, 1.9, 0.6].reversed(), sides: 12, color: pink, lit: true)
        for k in 2...6 { mesh.addTube([body[k], body[k] * 0.45 + V3(0, -2.2, 1.5)], [0.5, 0.25], sides: 6, color: V4(1, 0.5, 0.42, 1), lit: true) }
        let head = body[0], tail = body[8]
        mesh.add(ball, at: head + V3(0.4, 0.8, 2), scale: V3(repeating: 0.8), tint: V4(0.12, 0.08, 0.14, 1))
        for way: Float in [-1, 1] {
            mesh.addTube([head, head + V3(4, 3 + way, 0), head + V3(6, 1 + way * 3, 0)], [0.25, 0.2, 0.1], sides: 5, color: pink, lit: true)
            mesh.add(ball, at: tail + V3(-1.6, way * 1.2 - 0.6, 0), turn: simd_quatf(angle: way * -0.6, axis: V3(0, 0, 1)), scale: V3(2.2, 0.9, 0.5), tint: V4(1, 0.45, 0.4, 1))
        }
        return mesh
    }()

    /// Fits over the head, its middle between the ears.
    static let headphones: Mesh = {
        var mesh = Mesh()
        let dark = V4(0.24, 0.25, 0.32, 1), ball = Mesh.ball(lit: true)
        let band = (0...16).map { let a = Float($0) / 16 * .pi; return V3(cos(a) * 21, sin(a) * 17.5, 0) }
        mesh.addTube(band, band.map { _ in 1.5 }, sides: 8, color: dark, lit: true)
        for way: Float in [-1, 1] {
            mesh.add(ball, at: V3(way * 20, -1, 0), scale: V3(3, 6.5, 6.5), tint: V4(0.93, 0.94, 0.97, 1))
            mesh.add(ball, at: V3(way * 22, -1, 0), scale: V3(2.6, 5, 5), tint: dark)
        }
        return mesh
    }()

    /// Stands on the origin, about 24 high.
    static let microphone: Mesh = {
        var mesh = Mesh()
        mesh.addTube([V3(0, -4, 0), V3(0, 6, 0), V3(0, 13, 0)], [1.7, 2.1, 2.8], sides: 12, color: V4(0.24, 0.25, 0.32, 1), lit: true)
        mesh.addTube([V3(0, 12, 0), V3(0, 13.5, 0)], [3.3, 3.3], sides: 12, color: V4(1, 0.78, 0.2, 1), lit: true)
        mesh.add(.ball(lit: true), at: V3(0, 17.5, 0), scale: V3(repeating: 5), tint: V4(0.72, 0.75, 0.82, 1))
        return mesh
    }()

    static let jarGlass: Mesh = {
        var mesh = Mesh()
        mesh.addTube([V3(0, 0, 0), V3(0, 1, 0), V3(0, 15, 0), V3(0, 17, 0), V3(0, 19, 0)], [7, 8, 8, 6.4, 6.4], sides: 20, color: V4(0.75, 0.93, 1, 0.38))
        mesh.addTube([V3(-5, 3, 7), V3(-5, 14, 7)], [0.7, 0.7], sides: 6, color: V4(1, 1, 1, 0.7))
        return mesh
    }()
    static let jarLid: Mesh = {
        var mesh = Mesh()
        mesh.addTube([V3(0, 0, 0), V3(0, 0.1, 0), V3(0, 3.4, 0), V3(0, 3.6, 0), V3(0, 3.7, 0)], [0.1, 7.2, 7.2, 6.4, 0.1], sides: 20, color: V4(0.95, 0.7, 0.3, 1), lit: true)
        return mesh
    }()
}

/// Puts on the colour, pattern and hat from the settings.
enum Look {
    private static let backdrop = Backdrop()

    static func dress(_ octopus: Octopus) {
        let settings = UserDefaults.standard
        octopus.pattern = Pattern(rawValue: settings.integer(forKey: Key.pattern)) ?? .plain
        octopus.hat = (Hat(rawValue: settings.string(forKey: Key.hat) ?? "") ?? .none).on(Date())
        let index = settings.integer(forKey: Key.color)
        switch index {
        case App.accentColor: octopus.tint = NSColor.controlAccentColor.rgb
        case App.camouflage:
            let here = octopus.position * octopus.size, point = NSPoint(x: CGFloat(here.x), y: CGFloat(here.y))
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main { octopus.tint = backdrop.color(at: point, on: screen) }
        case App.customColor: octopus.tint = NSColor(hex: settings.string(forKey: Key.customColor) ?? "").rgb
        default: octopus.tint = App.colors[App.colors.indices.contains(index) ? index : 0].1
        }
    }
}

/// The colours of the desktop picture, for camouflage. Reading the screen itself would need a permission.
final class Backdrop {
    private var url: URL?, checked = Date.distantPast
    private var colors: [V3] = []
    private static let columns = 24, rows = 15

    /// The desktop colour at a point of the screen, lightened enough to keep the octopus visible.
    func color(at point: NSPoint, on screen: NSScreen) -> V3 {
        if -checked.timeIntervalSinceNow > 0.9 {
            checked = Date()
            let wanted = NSWorkspace.shared.desktopImageURL(for: screen)
            if wanted != url { url = wanted; colors = wanted.flatMap(Self.read) ?? [] }
        }
        guard !colors.isEmpty else {
            let isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? V3(0.36, 0.4, 0.5) : V3(0.72, 0.76, 0.82)
        }
        func cell(_ part: CGFloat, _ count: Int) -> Int { min(max(Int(part * CGFloat(count)), 0), count - 1) }
        let column = cell((point.x - screen.frame.minX) / screen.frame.width, Self.columns)
        let row = cell((screen.frame.maxY - point.y) / screen.frame.height, Self.rows)
        let color = colors[row * Self.columns + column]
        return simd_mix(color, V3(repeating: 1), V3(repeating: max(0.42 - color.max(), 0)))
    }

    /// Only pictures that every app may read. Others, such as from Documents, would make macOS ask the user.
    static func isReadable(_ path: String) -> Bool { path.hasPrefix("/System/") || path.hasPrefix("/Library/") }

    private static func read(_ url: URL) -> [V3]? {
        guard isReadable(url.path), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 256] as CFDictionary) else { return nil }
        guard let context = CGContext(data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        return stride(from: 0, to: columns * rows * 4, by: 4).map { V3(Float(bytes[$0]), Float(bytes[$0 + 1]), Float(bytes[$0 + 2])) / 255 }
    }
}
