import SwiftUI
import simd

/// Shows one octopus in a window: playing a demo, or sitting there with the looks from the settings.
struct Stage: NSViewRepresentable {
    var demo: Dev.Demo?
    var speed: Float = 1
    var showsJoints = false

    func makeNSView(context: Context) -> StageView { StageView() }

    func updateNSView(_ view: StageView, context: Context) {
        view.speed = speed
        view.showsJoints = showsJoints
        if view.demo?.name != demo?.name || view.octopus == nil { view.start(demo) }
    }
}

final class StageView: NSView {
    var speed: Float = 1
    var showsJoints = false
    private(set) var demo: Dev.Demo?
    private(set) var octopus: Octopus?
    private let renderer = try? Renderer()
    private var metal: MetalView?
    private var link: CADisplayLink?
    private var last = 0.0, clock: Float = 0, frameNumber = 0
    private var pointer = V2.zero
    private static let fps: Float = 25   // demos count their frames at this rate

    init() {
        super.init(frame: .zero)
        guard let renderer else { return }
        let view = MetalView(device: renderer.device)
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        metal = view
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() {
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        link = displayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
    }

    func start(_ demo: Dev.Demo?) {
        self.demo = demo
        let octopus = Octopus()
        self.octopus = octopus
        (clock, frameNumber, pointer) = (0, 0, .zero)
        Look.dress(octopus)
        for _ in 0..<Int((demo?.warmUp ?? 1) * Double(Self.fps)) {
            octopus.step(1 / Self.fps, pointer: demo?.act(octopus, 0, 1) ?? .zero, drag: demo?.drag ?? .none)
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let octopus, let metal, let renderer, let window, window.occlusionState.contains(.visible) else { return }
        let elapsed = min(Float(link.timestamp - last), 0.05) * speed
        last = link.timestamp
        clock += elapsed
        if let demo {
            while clock * Self.fps >= Float(frameNumber) {
                let local = frameNumber % Int(demo.seconds * Double(Self.fps))
                pointer = demo.act(octopus, Double(local) / Double(Self.fps), local)
                frameNumber += 1
            }
        } else { Look.dress(octopus) }
        octopus.step(elapsed, pointer: pointer, drag: demo?.drag ?? .none)

        var look = octopus.look, solid = octopus.solid
        let half = demo?.half ?? 48, center = demo.map { $0.half == 80 ? V2(20, -4) : V2(0, 0) } ?? octopus.position + V2(0, 5)
        look.view = V4(center.x - octopus.position.x, center.y - octopus.position.y, 1 / half, look.view.w)
        if demo != nil {
            let at = pointer - octopus.position, size = half / 80
            if demo?.drag == .push { solid.add(.key, at: V3(at.x, at.y, -60), scale: V3(13, 17, 1), tint: V4(0.95, 0.96, 1, 1)) }
            solid.add(Self.arrow, at: V3(at.x, at.y, 100), scale: V3(repeating: 1.25 * size), tint: V4(1, 1, 1, 1))
            solid.add(Self.arrow, at: V3(at.x + 0.7 * size, at.y - 1.3 * size, 101), scale: V3(repeating: size), tint: V4(0, 0, 0, 1))
        }
        if showsJoints {
            for joint in octopus.arms.joined() { solid.add(.ball(sides: 8), at: joint + V3(0, 0, 60), scale: V3(repeating: 1.1), tint: V4(1, 0.85, 0.2, 1)) }
        }
        metal.fit(scale: window.backingScaleFactor)
        renderer.draw(solid, octopus.clear, look, to: metal.metal)
    }

    private static let arrow: Mesh = {
        var mesh = Mesh.plate([V2(-3, 8), V2(-3, -9), V2(1, -5), V2(9, -4)])
        for i in mesh.vertices.indices { mesh.vertices[i].position += V4(3, -8, 0, 0) }   // the tip is the origin
        return mesh
    }()
}

struct GalleryView: View {
    @State private var index: Int? = 0
    @State private var speed: Float = 1
    @State private var showsJoints = false

    var body: some View {
        NavigationSplitView {
            List(Dev.demos.indices, id: \.self, selection: $index) { Text(Dev.demos[$0].name) }
                .navigationSplitViewColumnWidth(230)
        } detail: {
            VStack {
                Stage(demo: Dev.demos[index ?? 0], speed: speed, showsJoints: showsJoints)
                    .aspectRatio(1, contentMode: .fit)
                    .accessibilityLabel(Dev.demos[index ?? 0].name)
                HStack {
                    Picker("Speed", selection: $speed) {
                        Text("Slow").tag(Float(0.2))
                        Text("Half").tag(Float(0.5))
                        Text("Normal").tag(Float(1))
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    Spacer()
                    Toggle("Show joints", isOn: $showsJoints)
                }
            }
            .padding()
        }
        .frame(width: 720, height: 540)
    }
}
