import simd

/// Counts quick left-right reversals of the pointer. Wide ones are a hard shake.
struct ShakeDetector {
    enum Strength { case gentle, hard }
    private var turns: [(time: Double, travel: Float)] = []
    private var direction: Float = 0
    private var travel: Float = 0

    mutating func add(dx: Float, at time: Double) -> Strength? {
        guard dx != 0 else { return nil }
        if dx.sign == direction.sign {
            travel += abs(dx)
        } else {
            if travel > 25 { turns.append((time, travel)) }
            direction = dx
            travel = abs(dx)
        }
        turns.removeAll { time - $0.time > 1 }
        guard turns.count >= 5 else { return nil }
        let average = turns.reduce(0) { $0 + $1.travel } / Float(turns.count)
        turns = []
        return average > 170 ? .hard : .gentle
    }
}

/// What you are dragging: a file or other item it can push, or something it can only hold on to.
enum Drag { case none, push, tow, select }

/// An octopus that lives on the desktop next to the pointer. It decides itself when to follow,
/// how fast, and where to sit. Lengths are model units; `size` converts them to screen points.
/// Meshes are built around its own position, so its window moves with it, not with the pointer.
final class Octopus {
    static let reach: Float = 145          // half the window side
    static let friendSeat: Float = 80      // room for two
    static let slapReach: Float = 78       // how far away it can hit the click point
    private static let joints = 12

    // Chosen in the settings
    var fullSize: Float = 1
    var menuSize: Float = 0.5              // share of the full size while a menu is open
    var pace: Float = 1                    // how fast it follows
    var seat: Float = 44                   // how far from the pointer it sits
    var sleepDelay = 20.0
    var napsInCorner = false
    /// The Mac is busy: yawns, goes to a corner and naps until this ends.
    var isExhausted = false {
        didSet {
            guard isExhausted != oldValue else { return }
            snack = nil
            if isExhausted { play(.yawn) } else { if isAsleep { play(.wake) }; wake() }
        }
    }
    /// Fast asleep, so there is nothing new to draw.
    var isStill: Bool { isAsleep && !isMoving && clip == nil && sleepiness > 0.95 }
    var ignored: Set<Reaction> = []
    var pattern = Pattern.plain, hat = Hat.none
    var isFocused = false                  // no gestures or strolls while you concentrate
    var isTired = false                    // the battery is low

    private(set) var size: Float = 1 {     // smaller while a menu is open
        didSet {
            let change = oldValue / size
            position *= change
            clickPoint *= change
            velocity *= change
            lastPointer? *= change
        }
    }
    var tint = V3(1, 0.45, 0.42)
    var bounds: (low: V2, high: V2)?       // the screen it should stay on, in points
    var menus: [(low: V2, high: V2)] = []  // open menus and submenus, in points
    var isCalm = false                     // Reduce Motion: fades from place to place, no wild moves
    var isOnText = false                   // the pointer is over text, so do not hide what you read
    var opacity: Float { presence * fade }
    private var presence: Float = 1, fade: Float = 1
    var isBusy = false                     // keeps juggling while an app starts
    var onSound: ((Sound) -> Void)?
    private(set) var solid = Mesh(), clear = Mesh()
    private(set) var look = Renderer.Look()
    private(set) var position = V2.zero    // on the desktop
    private(set) var isMoving = false, isAsleep = false
    private(set) var clip: Clip?

    // Where it is and where it wants to go
    private var time = 0.0
    private var lastPointer: V2?, isPlaced = false
    private var pointer = V2.zero, pointerSpeed = V2.zero
    private var velocity = V2.zero
    private var side: Float = 1            // which side of the pointer it sits on
    private var noticing: Float = 0        // short pause before it follows
    private var isStrolling = false
    private var avoid: V2?                 // a friend stays off the real pointer
    private var heardClip: Double?, answerAt = Double.infinity, answer = Clip.wave
    private var home: V2?, napPointer = V2.zero   // the corner it naps in and where the pointer was then, in points
    private var pounceUntil = -1.0
    private var pushDirection = V2(1, 0)
    private var menuSpot: V2?              // where a menu opened, in points
    private var isDiving = false, pop: Float = 1   // changes displays: shrinks to nothing, pops up on the other one
    private var inkWaits = false           // until it has moved off the menu
    private var selectedFrom: V2?          // where a text selection began
    private var lastDrag = Drag.none

    // What it is doing
    private var clipStart = 0.0, lastActive = 0.0, arrived = 0.0, nextFidget = 4.0, nextEmit = 0.0, nextBubble = 0.0
    private var clickPoint = V2.zero, slapArm = Pose.left
    private var shake = ShakeDetector()
    private var clicks: [Double] = []
    private var strokes: [Double] = [], stroke = V2.zero   // petting: turns of a slow pointer on its head
    private var snack: V2?, snackAge: Float = 0            // a shrimp on the desktop, in points
    private var listensSince: Double?, headset: Float = 0, holding: Float = 0   // headphones on, microphone in hand
    private var lastKey = -10.0, typing: Float = 0, strikes = [Float](repeating: 0, count: 4), keyArm = 0
    private var loudness: Float = 0.5

    // Animation state
    private var squash: Float = 0, squashSpeed: Float = 0
    private var towing: Float = 0, pushing: Float = 0, sleepiness: Float = 0, settled: Float = 0
    private var climb: Float = 0, climbPhase: Float = 0, kelpTravel: Float = 0, heardClimb: Float = 0
    private var gait: Float = 0
    private var shown = Pose(), shownTint: V3?
    private var shownSpeed = Pose()        // how fast each part of `shown` changes
    private var armSpeeds = [[V3]](repeating: [], count: Pose.armCount)
    private(set) var sway = V2.zero        // the soft head swings behind
    private var swaySpeed = V2.zero, lastBody = V2.zero, bodySpeed = V2.zero
    private var crouch: Float = 0          // gathers itself before it runs off
    private(set) var face = Eyes.open
    private var faceOpen: Float = 1, eyeSize = V2(1, 1), mouthSize = V2.zero
    private(set) var arms = [[V3]](repeating: [], count: Pose.armCount)
    private var feet = [Foot](repeating: Foot(), count: Pose.armCount)
    private var particles: [Particle] = []

    /// An arm tip that stays planted on the desktop until the body has moved on.
    private struct Foot { var at = V2.zero, from = V2.zero; var step: Float = 1 }

    private struct Particle {
        enum Shape { case ring, ball, star, note, heart, bolt }
        var shape: Shape, color: V4, position: V3, velocity: V2
        var life: Float, from: Float, to: Float
        var age: Float = 0
    }

    /// 60 looks as smooth as 120 and costs less. At rest it moves less than a pixel per frame anyway.
    var frameRate: Float {
        if isMoving || pop < 1 || lastDrag != .none || size != wantedSize || climb > 0.1 || clip != nil || snack != nil { return 60 }
        if isAsleep { return sleepiness > 0.95 ? 15 : 60 }
        return time - max(lastActive, arrived) < 1.5 || holding > 0.02 ? 60 : 30
    }

    private var wantedSize: Float { menuSpot == nil ? fullSize : fullSize * menuSize }
    private var speed: Float { simd_length(velocity) }
    private var jet: Float { lastDrag == .none ? ramp(750, 1150, speed) : 0 }
    private var bound: Float { lastDrag == .none ? ramp(150, 260, speed) * (1 - jet) : 0 }
    private var crawl: Float { lastDrag == .tow ? 0 : ramp(8, 50, speed) * (1 - bound) * (1 - jet) }

    // MARK: Reactions

    /// Shrinks and sits on the free side of the menu until it closes.
    func menuOpened() {
        guard isPlaced else { return }
        wake()
        menuSpot = pointer * size
        pounceUntil = -1
        // A right-click squirts ink right where its menu appears.
        if clip == .ink { clip = nil; inkWaits = true }
        for i in particles.indices { particles[i].life = min(particles[i].life, particles[i].age + 0.12) }
    }

    /// The free spot closest to where the menu opened, in points.
    private func menuSeat(_ spot: V2) -> V2 {
        let room = 42 * wantedSize, edge = 34 * wantedSize
        // Menus usually open to the right, so the left comes first until their frames are known.
        var seats = [spot + V2(-44, -12) * wantedSize, spot + V2(45, -12) * wantedSize]
        for menu in menus {
            let near = simd_clamp(spot, menu.low, menu.high)
            seats += [V2(menu.low.x - room, near.y), V2(menu.high.x + room, near.y), V2(near.x, menu.low.y - room), V2(near.x, menu.high.y + room)]
        }
        if let bounds { seats = seats.map { simd_clamp($0, bounds.low + edge, bounds.high - edge) } }
        let free = seats.filter { seat in
            menus.allSatisfy { simd_reduce_max(simd_max($0.low - seat, seat - $0.high)) > room - 1 }
        }
        return free.min { simd_distance($0, spot) < simd_distance($1, spot) } ?? seats[0]
    }

    func menuClosed() { menuSpot = nil; menus = []; inkWaits = false; wake() }

    /// The pointer went to another display. A window only shows on one, so it must not walk across.
    func changeDisplay() {
        guard isPlaced else { return }
        wake()
        isMoving = true
        isStrolling = false
        pounceUntil = -1
        clip = nil
        isDiving = !isCalm   // fades anyway
    }

    /// Comes back beside the pointer and waves.
    func appear() {
        isPlaced = false
        isDiving = false
        pop = 0
        lastPointer = nil
        velocity = .zero
        isMoving = false
        wake()
        play(.wave)
    }

    func click() {
        wake()
        guard menuSpot == nil, !ignored.contains(.click) else { return }   // choosing a menu item
        clickPoint = pointer
        clicks = clicks.filter { time - $0 < 1.3 } + [time]
        if clicks.count >= 5 { clicks = []; play(.cheer); return }
        guard clip != .cheer else { return }
        // Too far away: leap over first, slap on arrival.
        if simd_distance(position, pointer) < Self.slapReach { slap() } else if !isCalm { pounceUntil = time + 1.2 }
    }

    private func slap() {
        pounceUntil = -1
        // Fast clicks alternate between two arms, like drumming.
        slapArm = clickPoint.x < position.x ? (slapArm == Pose.left ? Pose.frontLeft : Pose.left)
                                            : (slapArm == Pose.right ? Pose.frontRight : Pose.right)
        play(.tap)
    }

    func squirtInk() {
        wake()
        guard !ignored.contains(.ink) else { return }
        clickPoint = pointer
        if menuSpot == nil { play(.ink) } else if !isCalm { inkWaits = true; onSound?(.ink) }
    }
    func twirl() { wake(); if !ignored.contains(.twirl) { play(.twirl) } }

    /// `points` is how far the page moved on screen.
    func scroll(_ points: Float) {
        wake()
        guard menuSpot == nil, !isCalm, !ignored.contains(.climb) else { return }
        climb = 1
        climbPhase -= simd_clamp(points * 0.035, -0.9, 0.9)
        kelpTravel -= points / size
    }

    func volumeChanged(to volume: Float, muted: Bool) {
        guard !ignored.contains(.volume) else { return }
        wake()
        loudness = volume
        let next: Clip = muted || volume == 0 ? .hush : .sing
        // Keep singing while the volume is still moving, instead of starting over.
        if clip == .sing && next == .sing { clipStart = max(clipStart, time - 0.3) } else { play(next) }
    }

    /// `keys` were pressed since the last call. It never learns which ones.
    func type(_ keys: Int) {
        guard keys > 0, !isCalm, !isMoving, menuSpot == nil, home == nil, !ignored.contains(.typing) else { return }
        lastActive = time
        nextFidget = time + 3.5
        isAsleep = false
        lastKey = time
        for _ in 0..<min(keys, 3) {
            keyArm = (keyArm + [1, 2, 3].randomElement()!) % 4
            strikes[keyArm] = 1
        }
        onSound?(.type)
    }

    /// An app started or stopped using the microphone.
    func listen(_ isOn: Bool) {
        listensSince = isOn ? time : nil
        if isOn && !ignored.contains(.listening) { wake() }
    }
    private var isListening: Bool { listensSince != nil && !ignored.contains(.listening) }

    func charged() { guard !ignored.contains(.battery) else { return }; wake(); play(.spark) }

    /// Drops a shrimp nearby, which it hunts.
    func feed() {
        guard isPlaced else { return }
        wake()
        let room = bounds ?? (V2(repeating: -.infinity), V2(repeating: .infinity)), here = position * size
        let away: Float = here.x + 100 * size > room.high.x - 20 || side > 0 && here.x - 100 * size > room.low.x + 20 ? -1 : 1
        snack = V2(here.x + away * 96 * size, max(here.y - 14 * size, room.low.y + 20))
        snackAge = 0
        isStrolling = false
    }

    /// Stops to play with something.
    func toy(_ clip: Clip) {
        wake()
        isMoving = false
        velocity = .zero
        play(clip)
    }

    /// One step in the life of a friend, which follows `other` instead of the pointer.
    func keepCompany(with other: Octopus, pointer screenPointer: V2, _ dt: Float) {
        let spot = other.position * other.size, room = V2(repeating: 34 * other.size)
        bounds = other.bounds
        isCalm = other.isCalm
        isOnText = other.isOnText
        isFocused = other.isFocused
        avoid = screenPointer
        // Answers gestures a moment later.
        if other.clip != nil && other.clipStart != heardClip {
            heardClip = other.clipStart
            switch other.clip! {
            case .wave, .sing, .hush, .yawn: (answer, answerAt) = (other.clip!, time + 0.45)
            case .cheer, .proud, .spark: (answer, answerAt) = (.proud, time + 0.3)
            default: break
            }
        }
        if time > answerAt {
            answerAt = .infinity
            if !isMoving && !isAsleep { play(answer) }
        }
        if (other.menuSpot != nil) != (menuSpot != nil) { if menuSpot == nil { menuOpened() } else { menuClosed() } }
        if menuSpot != nil { menus = other.menus + [(spot - room, spot + room)] }
        if other.isExhausted && other.isAsleep && !isMoving { isAsleep = true }
        step(dt, pointer: spot, drag: .none)
    }

    /// Walks around the pointer and sits down on the other side.
    func stroll() { guard !isCalm else { return }; side = -side; isStrolling = true; isMoving = true }

    func play(_ next: Clip) {
        guard !isCalm || Clip.calm.contains(next) else { return }
        clip = next
        clipStart = time
        nextEmit = time + (next == .tap ? 0.13 : 0.15)
        if let sound = next.sound { onSound?(sound) }
    }

    private func wake() { home = nil; lastActive = time; nextFidget = time + 3.5; isAsleep = false }

    // MARK: Simulation

    /// Advances one frame and rebuilds the meshes. `pointer` is in screen points.
    func step(_ frameTime: Float, pointer screenPointer: V2, drag wantedDrag: Drag) {
        let dt = simd_clamp(frameTime, 0.001, 0.07)
        time += Double(dt)
        var drag = menuSpot == nil ? wantedDrag : .none   // press, slide and release also picks menu items
        if isCalm && drag != .select || drag == .push && ignored.contains(.push) || drag == .tow && ignored.contains(.dangle) { drag = .none }
        if !isCalm { presence = 1 }
        if size != wantedSize && !isCalm {
            let next = mix(size, wantedSize, 1 - exp(-dt * 12))
            size = abs(next - wantedSize) < 0.004 ? wantedSize : next
        }
        pointer = screenPointer / size
        let pointerMoved = pointer - (lastPointer ?? pointer)
        lastPointer = pointer
        if !isPlaced { isPlaced = true; position = pointer + V2(seat, -12) }
        pointerSpeed = simd_mix(pointerSpeed, pointerMoved / dt, V2(repeating: 1 - exp(-dt * 12)))
        // Small moves do not wake it. It wakes when you leave, click or scroll.
        if pointerMoved != .zero && !isAsleep { wake() }
        if drag != .none { wake() }
        if drag == .select {
            if selectedFrom == nil { selectedFrom = pointer }
            pounceUntil = -1
            isStrolling = false
            drag = .none
        } else { selectedFrom = nil }

        feelStrokes(pointerMoved)
        if clip != .dizzy, clip != .purr, strokes.count < 2, !ignored.contains(.shake), let strength = shake.add(dx: pointerMoved.x * size, at: time) {
            wake()
            play(strength == .hard ? .dizzy : .shimmer)
        }
        if let running = clip, time - clipStart >= Double(running.seconds) { clip = nil }
        if clip == nil && isBusy && !isMoving && !isCalm && !ignored.contains(.launch) { play(.juggle); wake() }

        if inkWaits && !menus.isEmpty && !isMoving {
            inkWaits = false
            clip = .ink   // not through play(), its sound came with the click
            clipStart = time
            nextEmit = time + 0.15
        }

        let before = position, isPopping = isDiving
        travel(drag, dt)
        rest()
        if lastDrag == .push && drag == .none { play(.proud) }
        lastDrag = drag

        func ease(_ rate: Float) -> Float { 1 - exp(-dt * rate) }
        towing = mix(towing, drag == .tow ? 1 : 0, ease(10))
        pushing = mix(pushing, drag == .push ? 1 : 0, ease(10))
        sleepiness = mix(sleepiness, isAsleep ? 1 : 0, ease(3))
        settled = mix(settled, !isMoving && time - arrived > 1.2 ? 1 : 0, ease(isMoving ? 12 : 2.5))
        climb *= exp(-dt * 2.2)
        fade = mix(fade, isOnText && !isMoving ? 0.22 : 1, ease(isOnText && !isMoving ? 12 : 6))
        typing = mix(typing, time - lastKey < 1.3 && !isMoving && clip == nil && menuSpot == nil ? 1 : 0, ease(9))
        crouch = mix(crouch, noticing > 0 ? 1 : 0, ease(noticing > 0 ? 24 : 12))
        headset = mix(headset, isListening ? 1 : 0, ease(9))
        holding = mix(holding, isListening && !isMoving && !isAsleep && clip == nil && menuSpot == nil && typing < 0.1 ? 1 : 0, ease(9))
        for i in strikes.indices { strikes[i] *= exp(-dt * 13) }
        if snack != nil { snackAge += dt }
        shownTint = simd_mix(shownTint ?? tint, tint, V3(repeating: ease(4)))
        makeNoise(dt)
        for _ in 0..<4 {
            squashSpeed += (-squash * 260 - squashSpeed * 13) * dt / 4
            squash = simd_clamp(squash + squashSpeed * dt / 4, -0.3, 0.3)
        }
        build(settle(into: currentPose(dt), dt), moved: isCalm || isPopping ? .zero : position - before, dt)
    }

    /// Counts how often a slow pointer turns round on its head.
    private func feelStrokes(_ moved: V2) {
        strokes.removeAll { time - $0 > 1.8 }
        guard simd_length(pointer - position) < 32, !isMoving, menuSpot == nil, simd_length(pointerSpeed) < 900, !ignored.contains(.petting) else {
            stroke = .zero
            return
        }
        if simd_dot(moved, stroke) < 0 {
            if simd_length(stroke) > 8 { strokes.append(time) }
            stroke = moved
        } else { stroke += moved }
        if strokes.count >= 3 && clip != .purr { strokes = []; play(.purr) }
    }

    /// Sounds of movements that go on, once per step, breath or pull.
    private func makeNoise(_ dt: Float) {
        func passed(_ now: Float, _ before: Float, _ period: Float) -> Bool { (now / period).rounded(.down) != (before / period).rounded(.down) }
        let step = dt * mix(mix(7, 14, ramp(0, 150, speed)), 17, bound), isStep = passed(gait, gait - step, 2 * .pi)
        if isStep && pushing > 0.5 && speed > 40 { onSound?(.push) }
        else if isStep && jet > 0.6 { onSound?(.jet) }
        else if isStep && bound > 0.5 { onSound?(.hop) }
        if climb > 0.3 && passed(climbPhase, heardClimb, .pi) { onSound?(.climb) }
        heardClimb = climbPhase
        if sleepiness > 0.9 && passed(Float(time), Float(time) - dt, 2 * .pi / 1.4) { onSound?(.snore) }
    }

    /// Decides where to go and moves there at its own pace.
    private func travel(_ drag: Drag, _ dt: Float) {
        let aim = pointer - position, distance = simd_length(aim)
        var goal: V2, eagerness: Float = 5.5
        switch drag {
        case .push:
            // Get behind the thing, seen from where it is going, and push.
            if lastDrag != .push { pushDirection = V2(aim.x < 0 ? -1 : 1, 0) }
            let hand = simd_length(pointerSpeed)
            if hand > 40 {
                // Turn step by step, so it runs around the thing instead of through it.
                let way = pointerSpeed / hand, d = pushDirection
                let angle = atan2(d.x * way.y - d.y * way.x, simd_dot(d, way)) * (1 - exp(-dt * 7))
                pushDirection = simd_normalize(V2(d.x * cos(angle) - d.y * sin(angle), d.x * sin(angle) + d.y * cos(angle)))
            }
            goal = pointer - pushDirection * 50 + V2(0, -3)
            eagerness = 11
            isMoving = true
        case .tow:
            goal = pointer + V2(side * 12, -42)
            eagerness = 13
            isMoving = true
        case .none, .select:
            if menuSpot == nil && abs(aim.x) > seat + 6 && !isStrolling { side = aim.x > 0 ? -1 : 1 }
            if let avoid { side = avoid.x / size < pointer.x ? 1 : -1 }
            if let bounds {
                if pointer.x - seat < bounds.low.x / size + 34 { side = 1 }
                if pointer.x + seat > bounds.high.x / size - 34 { side = -1 }
            }
            goal = menuSpot.map { menuSeat($0) / size } ?? home.map { $0 / size } ?? pointer + V2(side * seat, -12)
            eagerness *= pace * (isTired ? 0.7 : 1)
            if let start = selectedFrom {
                // Behind the selection, away from the lines that come next.
                goal = pointer + V2(pointer.x < start.x ? 44 : -44, pointer.y > start.y + 10 ? -50 : 46)
            }
            if time < pounceUntil {
                eagerness = 13
                isMoving = true
                if distance < 60 { slap() }
            } else if isStrolling {
                eagerness = 2.4
                goal.y -= min(abs(goal.x - position.x), 60) * 0.7   // walk around the pointer, not over it
            }
            if let snack, menuSpot == nil, clip != .munch {
                // Stalk the shrimp, then pounce.
                let at = snack / size
                goal = at + V2(at.x < position.x ? 24 : -24, 8)
                eagerness = simd_distance(goal, position) > 34 ? 1.2 : 9
                isMoving = true
            }
            if !isMoving && menuSpot == nil && !(clip.map(Clip.still.contains) ?? false) {
                // Follow when you leave, and step aside when you point at something underneath it.
                let isWrong = home != nil ? simd_distance(pointer * size, napPointer) > 60 : selectedFrom == nil ? distance > seat + 48 || distance < 26 && simd_length(pointerSpeed) < 25 || avoid.map { simd_distance($0 / size, position) < 42 } ?? false || avoid != nil && distance < 60 : distance < 60
                noticing = isWrong ? noticing + dt : 0
                if noticing > 0.12 {
                    noticing = 0
                    isMoving = true
                    squashSpeed = 3.5   // and off it goes
                    if isAsleep { play(.wake) }
                    wake()
                }
            }
        }
        if let bounds { goal = simd_clamp(goal, bounds.low / size + 34, bounds.high / size - 34) }
        if menuSpot != nil && simd_distance(goal, position) > 3 { isMoving = true }

        if isCalm {
            // Fade out, wait until the pointer rests, fade in beside it.
            velocity = .zero
            if size != wantedSize { isMoving = true }
            presence = simd_clamp(presence + (isMoving ? -dt : dt) / 0.2, 0, 1)
            if isMoving && presence == 0 {
                if size != wantedSize { size = wantedSize }
                else if simd_length(pointerSpeed) < 60 {
                    position = goal
                    isMoving = false
                    arrived = time
                    eat()
                }
            }
            return
        }

        pop = simd_clamp(pop + (isDiving ? -dt : dt) / 0.16, 0, 1)
        if isDiving {
            velocity = .zero
            guard pop == 0 else { return }
            position = goal
            particles = []
            isDiving = false
            isMoving = false
            arrived = time
            squashSpeed = 5
        }

        if isMoving && clip != .dizzy {
            let gap = goal - position, left = simd_length(gap)
            if drag == .none && left < 3 {
                isMoving = false
                isStrolling = false
                arrived = time
                velocity = .zero
                squashSpeed = -4
                eat()
            } else if left > 0.01 {
                let pace = min(max(left * eagerness, 45), 3000, left / dt)
                velocity = simd_mix(velocity, gap / left * pace, V2(repeating: 1 - exp(-dt * (drag == .none ? 9 : 18))))
            }
        }
        if !isMoving || clip == .dizzy { velocity *= exp(-dt * 14) }
        // Steps and hops come in surges, not at one even speed.
        gait += dt * mix(mix(7, 14, ramp(0, 150, speed)), 17, bound)
        position += velocity * dt * (1 + 0.5 * sin(gait) * bound)
    }

    private func eat() {
        guard let snack else { return }
        clickPoint = snack / size
        self.snack = nil
        play(.munch)
    }

    /// What it does when nothing happens.
    private func rest() {
        guard !isMoving, !isAsleep, lastDrag == .none, menuSpot == nil else { return }
        let quiet = time - lastActive
        if isListening && !isExhausted && time - listensSince! < 120 { return }   // all ears; in long meetings it may nap
        if isExhausted ? clip == nil : quiet > sleepDelay {
            if napsInCorner || isExhausted, home == nil, let bounds {
                let center = (bounds.low + bounds.high) / 2, here = position * size
                home = V2(here.x < center.x ? bounds.low.x : bounds.high.x, bounds.low.y)
                napPointer = pointer * size
                isMoving = true
                return
            }
            isAsleep = true
            clip = nil
        } else if !isExhausted && clip == nil && time > nextFidget && quiet > 2.5 {
            nextFidget = time + .random(in: 4...7)
            // The last thing before a nap is always a yawn.
            if quiet > sleepDelay - 5 || isTired && Bool.random() { play(.yawn) }
            else if isFocused || isListening { return }
            else if Int.random(in: 0..<4) == 0 { if !ignored.contains(.strolls) { stroll() } }
            else if !ignored.contains(.gestures) { play(Clip.idle.randomElement()!) }
        }
    }

    /// Blends the continuous states, then puts the running clip on top.
    private func currentPose(_ dt: Float) -> Pose {
        var p = Pose()
        let t = Float(time)
        let aim = pointer - position
        let heading = speed > 1 ? velocity / speed : V2.zero
        let lean = simd_quatf(angle: -shown.roll, axis: V3(0, 0, 1))
        /// A spot on the desktop, seen from the body as it currently leans.
        func local(_ spot: V2, _ z: Float) -> V3 {
            var offset = lean.act(V3(spot.x - shown.shift.x, spot.y - shown.shift.y - shown.hop, 0))
            let length = simd_length(offset)
            if length > Self.slapReach { offset *= Self.slapReach / length }   // arms only stretch so far
            return V3(offset.x, offset.y, z)
        }

        // Sit: breathe and watch the pointer.
        let calm = 1 - max(jet, bound, crawl)
        p.squash = sin(t * mix(2.4, 1.4, sleepiness)) * mix(0.02, 0.045, sleepiness)
        p.roll = sin(t * 1.2) * 0.03
        if simd_length(aim) > 1 { p.gaze = simd_normalize(aim) * 1.4 }
        p.yaw = simd_clamp(aim.x / 90, -0.6, 0.6) * calm
        p.pitch -= simd_clamp(aim.y / 200, -0.15, 0.25) * calm

        // Crouch and lean back before running off.
        p.squash -= 0.13 * crouch
        p.roll += simd_clamp(aim.x / 100, -1, 1) * 0.16 * crouch

        // Crawl: face the way it goes. The feet do the rest.
        p.yaw += simd_clamp(heading.x * 0.85, -0.85, 0.85) * (1 - calm) * (1 - jet)
        p.hop += abs(sin(gait * 0.5)) * 2 * crawl
        p.squash += sin(gait) * 0.03 * crawl

        // Hop: arms push off together, trail in the air, spread for the landing.
        let air = max(sin(gait), 0)
        p.hop += air * 15 * bound
        p.squash += (air * 0.2 - 0.09) * bound
        p.arms(mix(35, 17, air), mix(9, 25, air), mix(8, 3, air), bound)
        p.roll -= heading.x * mix(0.08, 0.24, cos(gait) * 0.5 + 0.5) * bound

        // Jet: the mantle leads, the arms pump and stream behind.
        if jet > 0.01 {
            let pump = sin(gait)
            var angle = atan2(-heading.x, heading.y)
            // Going down can tip over either side; stay on the current one.
            if abs(angle) > 2.5 && angle.sign != shown.roll.sign { angle = -angle }
            p.roll += simd_clamp(angle, -2.1, 2.1) * jet
            p.arms(mix(9, 20, pump * 0.5 + 0.5), 26, 3, jet)
            p.squash += (0.12 - pump * 0.07) * jet
            if time > nextBubble && jet > 0.6 {
                nextBubble = time + 0.05
                emit(.ring, V4(0.6, 0.86, 1, 0.8), at: V3(-heading.x * 26, -heading.y * 26, -20),
                     velocity: V2(.random(in: -18...18), .random(in: -18...18)), life: 0.6, from: 1, to: .random(in: 2...4))
            }
        }

        // Push: lean in with stretched arms, eyes squeezed shut while it is hard work.
        if pushing > 0.02 {
            let d = pushDirection, across = V2(-d.y, d.x)
            let pair = abs(d.x) < 0.3 ? (Pose.frontLeft, Pose.frontRight) : d.x > 0 ? (Pose.right, Pose.frontRight) : (Pose.left, Pose.frontLeft)
            let upper: Float = d.x < 0 ? -1 : 1
            for (arm, offset) in [(pair.0, 9 * upper), (pair.1, -8 * upper)] {
                p.reach[arm] = Pose.Reach(point: local(aim - d * 20 + across * offset, 15), weight: pushing, bulge: V3(0, -5, 8))
            }
            let effort = ramp(20, 160, speed) * pushing
            p.shift += d * sin(gait) * 2.5 * effort
            p.roll -= d.x * mix(0.12, 0.38, effort) * pushing
            p.yaw += d.x * 0.35 * pushing
            p.squash += sin(gait) * 0.06 * effort - 0.05 * pushing
            if effort > 0.4 { p.eyes = .strain }
        }

        // Tow: hold on to the pointer and dangle.
        if towing > 0.02 {
            for (arm, x, y) in [(Pose.left, Float(-4), Float(-5)), (Pose.frontLeft, -5, -11), (Pose.right, 5, -8)] {
                p.reach[arm] = Pose.Reach(point: local(aim + V2(x, y), 15), weight: towing, bulge: V3(x < 0 ? -13 : 13, 8, 6))
            }
            p.arms(17, 24, 8, towing)
            p.roll += simd_clamp(-velocity.x / 900, -0.6, 0.6) * towing
            if towing > 0.5 { p.eyes = .wide }
        }

        // Climb: hand over hand on a strand of kelp that scrolls with the page.
        let grab = climbing
        if grab > 0.02 {
            let x = kelpX
            for (arm, phase) in [(x < 0 ? Pose.left : Pose.right, Float(0)), (x < 0 ? Pose.frontLeft : Pose.frontRight, .pi)] {
                p.reach(arm, x, 4 + 20 * sin(climbPhase + phase), 14 + 5 * cos(climbPhase + phase), grab)
            }
            p.shift += V2(x * 0.22, 8 + sin(climbPhase * 2) * 3) * grab
            p.roll += (-x / 27 * 0.16 + sin(climbPhase) * 0.09) * grab
            p.yaw += x / 27 * 0.5 * grab
            p.arms(16, 24, 9, grab)
        }

        // Type along on a tiny keyboard.
        if typing > 0.02 {
            for (i, (arm, x)) in [(Pose.left, Float(-14)), (Pose.frontLeft, -5), (Pose.frontRight, 5), (Pose.right, 14)].enumerated() {
                p.reach(arm, x, -17 - 5 * strikes[i], 31, typing)
            }
            p.gaze = simd_mix(p.gaze, V2(0, -1.3), V2(repeating: typing))
            p.pitch += 0.1 * typing
        }
        // Listen: hold out a microphone, look at you and nod.
        if holding > 0.02 {
            p.reach(micSide > 0 ? Pose.right : Pose.left, micSide * 23, -11, 27, holding)
            p.gaze *= 1 - holding * 0.8
            p.roll += micSide * 0.1 * holding
            if !isCalm { p.pitch += max(sin(t * 2.6), 0) * 0.13 * holding }
            if holding > 0.8 && !isCalm && time > nextBubble {
                nextBubble = time + 0.7
                emit(.ring, V4(0.45, 0.75, 1, 0.7), at: V3(micSide * 26, 7, 34), velocity: .zero, life: 0.8, from: 4, to: 11)
            }
        }
        if isTired {
            p.pale = 0.45
            p.squash -= 0.05
            if p.eyes == .open { p.eyes = .sleepy }
        }

        // Settle and nap: sink down and tuck the arms in.
        p.arms(mix(24, 15, sleepiness), mix(12, 8, sleepiness), mix(9, 4, sleepiness), settled)
        p.shift.y -= settled * 3 + sleepiness * 3
        p.squash -= settled * 0.05 + sleepiness * 0.08
        p.pitch += sleepiness * 0.14
        p.wave = mix(1, 0.3, max(settled * 0.7, sleepiness))
        if isAsleep { p.eyes = .closed }

        if let clip {
            let seconds = Float(time - clipStart)
            p.apply(clip, min(seconds / clip.seconds, 1), seconds, loudness: loudness, aim: local(clickPoint - position, 14), arm: slapArm)
            emitDuring(clip)
        }
        return p
    }

    /// The microphone is on the side away from the pointer.
    private var micSide: Float { pointer.x > position.x ? -1 : 1 }
    private var climbing: Float { min(climb * 1.6, 1) * (1 - max(jet, bound)) * (1 - max(pushing, towing)) }
    /// The kelp hangs on the side away from the pointer, so it does not cover what you read.
    private var kelpX: Float { pointer.x > position.x ? -27 : 27 }

    /// Moves the visible pose towards the wanted one, so clips never snap.
    private func settle(into p: Pose, _ dt: Float) -> Pose {
        let old = shown
        shown = p
        func follow(_ x: V4, _ speed: V4, _ target: V4, _ stiffness: Float, _ damping: Float) -> (V4, V4) {
            var x = x, speed = speed
            spring(&x, &speed, to: target, stiffness, isCalm ? 1 : damping, dt)
            return (x, speed)
        }
        func fade(_ path: WritableKeyPath<Pose, Float>) { shown[keyPath: path] = mix(old[keyPath: path], p[keyPath: path], 1 - exp(-dt * 10)) }
        let v = shownSpeed
        let turn = follow(V4(old.yaw, old.pitch, old.roll, 0), V4(v.yaw, v.pitch, v.roll, 0), V4(p.yaw, p.pitch, p.roll, 0), 20, 0.6)
        (shown.yaw, shown.pitch, shown.roll) = (turn.0.x, turn.0.y, turn.0.z)
        (shownSpeed.yaw, shownSpeed.pitch, shownSpeed.roll) = (turn.1.x, turn.1.y, turn.1.z)
        let place = follow(V4(old.shift.x, old.shift.y, old.hop, old.squash), V4(v.shift.x, v.shift.y, v.hop, v.squash), V4(p.shift.x, p.shift.y, p.hop, p.squash), 46, 0.7)
        (shown.shift, shown.hop, shown.squash) = (V2(place.0.x, place.0.y), place.0.z, place.0.w)
        (shownSpeed.shift, shownSpeed.hop, shownSpeed.squash) = (V2(place.1.x, place.1.y), place.1.z, place.1.w)
        let shape = follow(V4(old.puff, old.spread, old.sag, old.curl), V4(v.puff, v.spread, v.sag, v.curl), V4(p.puff, p.spread, p.sag, p.curl), 46, 0.7)
        (shown.puff, shown.spread, shown.sag, shown.curl) = (shape.0.x, shape.0.y, shape.0.z, shape.0.w)
        (shownSpeed.puff, shownSpeed.spread, shownSpeed.sag, shownSpeed.curl) = (shape.1.x, shape.1.y, shape.1.z, shape.1.w)
        for path in [\Pose.shimmer, \.pale, \.stone, \.gaze.x, \.gaze.y] { fade(path) }
        return shown
    }

    // MARK: Building the meshes

    private func build(_ p: Pose, moved: V2, _ dt: Float) {
        solid.clear()
        clear.clear()
        let t = Float(time)
        let body = V3(p.shift.x, p.shift.y + p.hop, 0)
        let lean = simd_quatf(angle: p.roll, axis: V3(0, 0, 1))
        let facing = lean * simd_quatf(angle: p.yaw + p.turn, axis: V3(0, 1, 0)) * simd_quatf(angle: p.pitch, axis: V3(1, 0, 0))
        let tall = 1 + p.squash + squash, wide = 1 - (p.squash + squash) * 0.5
        let scale = V3(wide, tall, wide) * (1 + p.puff)

        // The shadow stays on the ground and gets smaller and fainter the higher it hops.
        let height = simd_clamp(p.hop / 26, 0, 0.7)
        clear.add(Self.shadow, at: V3(p.shift.x, -27, -110), scale: V3((p.spread + 7) * (1 - height * 0.5), 9 * (1 - height * 0.5), 1),
                  tint: V4(1, 1, 1, (1 - height) * (1 - max(jet, towing, climbing))))

        let solidHead = solid.vertices.count, clearHead = clear.vertices.count
        solid.add(Self.bulb, at: body, turn: facing, scale: scale)
        addFace(p, body, facing, scale, dt)
        if let mesh = hat.mesh {
            // Folds under the closed clam.
            let fold = clip == .hide ? max(1 - Toy.clamGap(Float(time - clipStart) / Clip.hide.seconds) / 0.4, 0) * 0.65 : 0
            solid.add(mesh, at: body + facing.act(V3(-4, 17.5, 1) * scale), turn: facing * simd_quatf(angle: 0.2, axis: V3(0, 0, 1)), scale: V3(1, 1 - fold, 1) * (1 + p.puff))
        }
        if headset > 0.02 { solid.add(Toy.headphones, at: body + facing.act(V3(0, 4, -1) * scale), turn: facing, scale: scale * mix(1.5, 1, headset) * min(headset * 3, 1)) }
        swing(V2(body.x, body.y), moved, dt)
        // Bends the head and all it wears, more towards the top.
        let up = facing.act(V3(0, 1, 0)), bend = sway * (1 - p.stone)
        func swingAlong(_ v: inout Vertex) {
            let height = max(simd_dot(V3(v.position.x, v.position.y, v.position.z) - body, up) + 12, 0) / 32
            v.position.x += bend.x * height * height
            v.position.y += bend.y * height * height
        }
        for i in solidHead..<solid.vertices.count { swingAlong(&solid.vertices[i]) }
        for i in clearHead..<clear.vertices.count { swingAlong(&clear.vertices[i]) }

        let count = Float(Pose.armCount), walking = max(crawl, 0)
        for i in 0..<Pose.armCount {
            let angle = (Float(i) + 0.5) / count * 2 * .pi + .pi / 2 - p.yaw * 0.6 - p.turn
            let out = V3(cos(angle), 0, sin(angle)), across = V3(-sin(angle), 0, cos(angle))
            let phase = Float(i) * 1.7
            let home = V2(out.x * p.spread, -9 - p.sag + p.curl - out.z * p.spread * 0.3)
            let foot = walk(i, home, moved, walking, dt)
            var goals: [V3] = []
            for k in 0..<Self.joints {
                let s = Float(k) / Float(Self.joints - 1)
                var q = out * mix(8, p.spread, s) * wide
                q += across * sin(t * 2.3 + phase - s * 4) * 4 * s * p.wave * (1 - walking)
                q.y = -9 * tall - p.sag * s + p.curl * s * s * s + cos(t * 1.9 + phase - s * 3) * 2 * s * p.wave * (1 - walking)
                q.y -= q.z * 0.3   // look slightly down on the ring of arms
                q += V3(foot.x, foot.y, 0) * s * s
                if let reach = p.reach[i] {
                    let base = out * 8 + V3(0, -9 - out.z * 2.4, 0)
                    let middle = (base + reach.point) / 2 + reach.bulge
                    let path = base * ((1 - s) * (1 - s)) + middle * (2 * s * (1 - s)) + reach.point * (s * s)
                    q = simd_mix(q, path, V3(repeating: reach.weight))
                }
                goals.append(body + lean.act(q))
            }
            // Each joint swings to its goal, the tip slowest and loosest. That gives follow-through for free.
            if arms[i].isEmpty { arms[i] = goals; armSpeeds[i] = goals.map { _ in .zero } }
            let grip = p.reach[i]?.weight ?? 0
            for k in 0..<Self.joints {
                let s = Float(k) / Float(Self.joints - 1)
                let firm = max(grip, walking), damping = isCalm ? 1 : mix(1, 0.55, s * (1 - firm))
                var joint = arms[i][k] - V3(moved.x, moved.y, 0)
                spring(&joint, &armSpeeds[i][k], to: goals[k], mix(48, 15 + 40 * firm, s) * 2 * damping, damping, dt)
                let gap = joint - goals[k], limit = 28 * s, length = simd_length(gap)
                if length > limit { joint = goals[k] + gap * (limit / max(length, 1e-4)); armSpeeds[i][k] *= 0.8 }
                arms[i][k] = joint
            }
            solid.addArm(arms[i], from: 6, to: 1.7, under: lean.act(V3(-out.x * 0.5, -1, -out.z * 0.5)))
        }
        addProps(body, t)
        addToys(body, t)
        updateParticles(moved, dt)

        var color = simd_mix(shownTint ?? tint, V3(0.92, 0.95, 0.86), V3(repeating: p.pale * 0.65))
        color = simd_mix(color, V3(0.56, 0.54, 0.5), V3(repeating: p.stone * 0.9))
        color *= simd_mix(V3(repeating: 1), V3(0.78, 0.78, 0.92), V3(repeating: sleepiness))
        look.tint = V4(color, 1)
        look.view = V4(0, 0, size / fullSize * pop / Self.reach, t.truncatingRemainder(dividingBy: 1000))
        look.effect = V4(p.shimmer, Float(pattern.rawValue), 0, 0)
        look.body = V4(body, 0)
        look.bodyTurn = facing.vector
        look.bodySize = V4(17.5 * scale.x, Self.headHeight * scale.y, 17.5 * scale.z, 0)
    }

    /// The top of the head is a weight on a spring: it stays behind when the body starts and swings on when it stops.
    private func swing(_ body: V2, _ moved: V2, _ dt: Float) {
        let now = (moved + body - lastBody) / dt
        lastBody = body
        guard !isCalm else { sway = .zero; swaySpeed = .zero; bodySpeed = now; return }
        swaySpeed -= (now - bodySpeed) * 0.42
        bodySpeed = now
        spring(&sway, &swaySpeed, to: .zero, 21, 0.3, dt)
        let length = simd_length(sway)
        if length > 6.5 { sway *= 6.5 / length; swaySpeed *= 0.8 }
    }

    /// Plants one arm tip on the desktop, and steps ahead once the body has moved past it.
    /// Returns how far the tip is from its normal place.
    private func walk(_ i: Int, _ home: V2, _ moved: V2, _ weight: Float, _ dt: Float) -> V2 {
        guard weight > 0.02 else { feet[i] = Foot(at: home, from: home); return .zero }
        feet[i].at -= moved
        feet[i].from -= moved
        let count = Pose.armCount
        if feet[i].step >= 1 {
            // Neighbours never lift at the same time.
            let neighboursDown = feet[(i + 1) % count].step >= 1 && feet[(i + count - 1) % count].step >= 1
            if simd_distance(feet[i].at, home) > 10 && neighboursDown { feet[i].from = feet[i].at; feet[i].step = 0 }
        }
        var lift: Float = 0
        if feet[i].step < 1 {
            feet[i].step = min(feet[i].step + dt / mix(0.17, 0.09, ramp(40, 200, speed)), 1)
            let ahead = velocity * 0.07, length = simd_length(ahead)
            let target = home + (length > 12 ? ahead * (12 / length) : ahead)
            feet[i].at = simd_mix(feet[i].from, target, V2(repeating: ramp(0, 1, feet[i].step)))
            lift = sin(.pi * feet[i].step) * 7
        }
        var off = feet[i].at - home
        let length = simd_length(off)
        if length > 20 { off *= 20 / length; feet[i].at = home + off }
        return (off + V2(0, lift)) * weight
    }

    private func addProps(_ body: V3, _ t: Float) {
        let seconds = Float(time - clipStart)
        if clip == .juggle {
            let grow = ramp(0, 0.3, seconds) * (1 - ramp(Clip.juggle.seconds - 0.3, Clip.juggle.seconds, seconds))
            for k in 0..<3 {
                let a = seconds * 4 + Float(k) * 2 * .pi / 3
                let spot = body + V3(cos(a) * 17, 28 + sin(a) * 9, 14)
                solid.add(Self.ball, at: spot, scale: V3(repeating: 3.6 * grow + 0.01), tint: V4(0.98, 0.95, 0.9, 1))
                solid.add(Self.ball, at: spot + V3(-1, 1.2, 3), scale: V3(repeating: 1.1 * grow + 0.01))
            }
        }
        if clip == .dizzy {
            for k in 0..<3 {
                let a = seconds * 6 + Float(k) * 2 * .pi / 3
                solid.add(.star, at: body + V3(cos(a) * 18, 23 + sin(a) * 4, sin(a) * -18), scale: V3(repeating: 3), tint: Self.gold)
            }
        }
        if climbing > 0.05 {
            let grow = climbing
            func strand(_ y: Float) -> V3 { V3(kelpX + sin((y - kelpTravel) * 0.06) * 3, y, -6) }
            solid.add(.tube((0...16).map { strand((Float($0) / 8 - 1) * 62 * grow) }, 1.7 * grow, V4(0.2, 0.52, 0.34, 1)), at: .zero)
            let slide = kelpTravel - (kelpTravel / 28).rounded(.down) * 28
            for k in -5...5 {
                let y = Float(k) * 14 + slide, room = 1 - abs(y) / (64 * grow)
                guard room > 0 else { continue }
                let way: Float = k % 2 == 0 ? 1 : -1
                solid.add(Self.ball, at: strand(y) + V3(way * 5.5, 2, 0), turn: simd_quatf(angle: way * 0.45, axis: V3(0, 0, 1)),
                          scale: V3(5.6, 2.4, 1.4) * min(room * 4, 1), tint: V4(0.3, 0.68, 0.4, 1))
            }
        }
        if sleepiness > 0.6 {
            // A bubble at the mouth grows and shrinks with each breath.
            let radius = 2.4 + 2.2 * (sin(t * 1.4) * 0.5 + 0.5)
            let spot = body + V3(5 + radius * 0.7, -7, 26)
            clear.add(Self.ball, at: spot, scale: V3(repeating: radius), tint: V4(0.7, 0.9, 1, 0.45))
            clear.add(Self.ball, at: spot + V3(-radius * 0.35, radius * 0.4, 6), scale: V3(repeating: radius * 0.2), tint: V4(1, 1, 1, 0.9))
        }
    }

    private func addToys(_ body: V3, _ t: Float) {
        if typing > 0.02 {
            let spot = V3(0, -25.5, 24)
            func key(_ x: Float, _ y: Float, _ wide: Float, _ high: Float, _ z: Float, _ color: V4) {
                solid.add(.key, at: spot + V3(x, y, z) * typing, scale: V3(wide, high, 1) * typing, tint: color)
            }
            key(0, -1.6, 22, 7.5, -1, V4(0.45, 0.47, 0.55, 1))
            key(0, 0, 22, 7.5, 0, V4(0.86, 0.88, 0.92, 1))
            for row in 0..<3 {
                for column in 0..<8 {
                    let x = Float(column) * 5 - 17.5, arm = column / 2
                    let isDown = strikes[arm] > 0.35 && (column + row + Int(lastKey * 20)) % 3 == 0
                    key(x, 4 - Float(row) * 4, 2, 1.5, 1, isDown ? V4(shownTint ?? tint, 1) : V4(1, 1, 1, 1))
                }
            }
        }
        if holding > 0.02 {
            solid.add(Toy.microphone, at: body + V3(micSide * 23, -12, 32), turn: simd_quatf(angle: -micSide * 0.2, axis: V3(0, 0, 1)), scale: V3(repeating: holding))
        }
        if let snack {
            // Falls down, then wriggles.
            let spot = snack / size - position, fall = 1 - ramp(0, 0.45, snackAge)
            if simd_length(spot) < 118 {
                solid.add(Toy.shrimp, at: V3(spot.x, spot.y + fall * 34, 20), turn: simd_quatf(angle: sin(t * 13) * 0.16 + fall * 2, axis: V3(0, 0, 1)), scale: V3(repeating: 1.05))
            }
        }
        guard let clip else { return }
        let u = min(Float(time - clipStart) / clip.seconds, 1)
        switch clip {
        case .munch where u < 0.72:
            // Three bites.
            let way = ramp(0, 0.2, u), from = clickPoint - position
            let left = u < 0.3 ? 1 : u < 0.44 ? 0.72 : u < 0.58 ? 0.48 : 0.26 as Float
            solid.add(Toy.shrimp, at: simd_mix(V3(from.x, from.y, 28), body + V3(5, -11, 34), V3(repeating: way)), scale: V3(repeating: left))
        case .hide:
            let grow = ramp(0.04, 0.09, u) * (1 - ramp(0.95, 1, u)) + 0.001, gap = Toy.clamGap(u)
            let knock = simd_quatf(angle: sin(t * 22) * 0.05 * ramp(0.6, 0.62, u) * (1 - ramp(0.67, 0.7, u)), axis: V3(0, 0, 1))
            func half(_ center: V3, _ turn: simd_quatf, _ size: V3) {
                let ground = V3(0, -27, 0)
                solid.add(Toy.clam, at: ground + knock.act(center - ground) * grow, turn: knock * turn, scale: size * grow)
            }
            half(Toy.clamCenter, Toy.clamTilt, Toy.clamSize)
            half(Toy.onLid(.zero, gap), Toy.clamTilt * simd_quatf(angle: .pi - gap, axis: V3(1, 0, 0)), Toy.lidSize)
        case .jar:
            let grow = ramp(0, 0.06, u) * (1 - ramp(0.93, 1, u)) + 0.001, base = Toy.jarSpot
            clear.add(Toy.jarGlass, at: base, scale: V3(repeating: grow))
            let off = ramp(0.41, 0.51, u)
            if off < 1 {
                solid.add(Toy.jarLid, at: base + V3(10 * off, 18.5 * grow + 34 * off, 0), turn: simd_quatf(angle: -off * 3, axis: V3(0, 0, 1)) * simd_quatf(angle: t * 9, axis: V3(0, 1, 0)),
                          scale: V3(repeating: grow * (1 - off * off)))
            }
            // Hangs on the arm tip once it is grabbed.
            let out = ramp(0.72, 0.8, u), tip = arms[Pose.right][Self.joints - 1] + simd_mix(V3(0, -2, 0), V3(0, 3, 4), V3(repeating: out))
            let spot = simd_mix(base + V3(0, 6 * grow, 0), tip, V3(repeating: ramp(0.59, 0.63, u)))
            solid.add(Toy.shrimp, at: spot, turn: simd_quatf(angle: sin(t * 3) * 0.3, axis: V3(0, 0, 1)), scale: V3(repeating: (0.65 + 0.4 * out) * grow))
        default: break
        }
    }

    // MARK: Particles

    private func emitDuring(_ clip: Clip) {
        guard time >= nextEmit else { return }
        let aim = clickPoint - position
        switch clip {
        case .tap:
            // The slap lands now.
            nextEmit = .infinity
            emit(.ring, V4(tint, 0.95), at: V3(aim.x, aim.y, 30), life: 0.35, from: 2, to: 13)
            for i in 0..<5 {
                let a = Float(i) / 5 * 2 * .pi + 0.3
                emit(.star, Self.gold, at: V3(aim.x, aim.y, 32), velocity: V2(cos(a), sin(a)) * 60, life: 0.35, from: 1.8, to: 0.6)
            }
        case .ink:
            // Squirts towards the click, or away from an open menu.
            nextEmit = .infinity
            let away = menus.first.map { position - simd_clamp(position, $0.low / size, $0.high / size) } ?? aim
            let way = simd_length(away) > 1 ? simd_normalize(away) : V2(0, -1)
            for i in 0..<14 {
                let spray = V2(.random(in: -24...24), .random(in: -24...24))
                emit(.ball, V4(0.3, 0.22, 0.5, 0.8), at: V3(way.x * 12, way.y * 12 - 8, -40), velocity: way * Float(30 + i * 9) + spray,
                     life: .random(in: 0.6...1), from: 2.5, to: .random(in: 6...11))
            }
        case .cheer, .proud:
            nextEmit = time + 0.07
            let colors = [Self.gold, V4(0.5, 0.85, 1, 1), V4(1, 0.55, 0.75, 1)]
            emit(.star, colors.randomElement()!, at: V3(.random(in: -24...24), 18, 30),
                 velocity: V2(.random(in: -30...30), .random(in: 25...60)), life: 0.8, from: 1.5, to: 3.4)
        case .purr:
            nextEmit = time + 0.28
            emit(.heart, V4(1, 0.4, 0.55, 0.95), at: V3(.random(in: -18...18), 20, 30), velocity: V2(.random(in: -10...10), 34), life: 1, from: 1.6, to: 4)
        case .spark:
            nextEmit = time + 0.12
            let a = Float.random(in: 0...2 * .pi)
            emit(.bolt, Self.gold, at: V3(cos(a) * 26, sin(a) * 22, 30), velocity: V2(cos(a), sin(a)) * 34, life: 0.5, from: 2.5, to: 5)
        case .shimmer:
            nextEmit = time + 0.25
            emit(.star, V4(1, 1, 1, 0.95), at: V3(.random(in: -22...22), .random(in: -8...20), 30), life: 0.6, from: 0.5, to: 2.8)
        case .sing:
            nextEmit = time + 0.28
            emit(.note, Self.gold, at: V3(17, 4, 30), velocity: V2(.random(in: 8...26), 34), life: 1, from: 1.6, to: 2.4)
        default: break
        }
    }

    private func emit(_ shape: Particle.Shape, _ color: V4, at position: V3, velocity: V2 = .zero, life: Float, from: Float, to: Float) {
        particles.append(Particle(shape: shape, color: color, position: position, velocity: velocity, life: life, from: from, to: to))
    }

    /// Particles stay where they are on the desktop while the octopus moves on.
    private func updateParticles(_ moved: V2, _ dt: Float) {
        particles.removeAll { $0.age + dt >= $0.life }
        for i in particles.indices {
            particles[i].age += dt
            particles[i].velocity *= exp(-dt * 2)
            let drift = particles[i].velocity * dt - moved
            particles[i].position += V3(drift.x, drift.y, 0)
            let p = particles[i], u = p.age / p.life
            let mesh = switch p.shape { case .ring: Mesh.ring; case .ball: Self.ball; case .star: Mesh.star; case .note: Mesh.note; case .heart: Mesh.heart; case .bolt: Mesh.bolt }
            clear.add(mesh, at: p.position, scale: V3(repeating: mix(p.from, p.to, 1 - (1 - u) * (1 - u))),
                      tint: p.color * V4(1, 1, 1, 1 - u * u))
        }
    }

    // MARK: Head and face

    private static let headHeight: Float = 20.5
    private static let ink = V4(0.13, 0.08, 0.17, 1), gold = V4(1, 0.8, 0.25, 1)
    private static let ball = Mesh.ball()

    /// Head radius at a height: a bulb, wider at the top.
    private static func headRadius(_ y: Float) -> Float {
        17.5 * max(1 - (y / headHeight) * (y / headHeight), 0).squareRoot() * (1 + 0.12 * y / headHeight)
    }

    private static func onHead(_ x: Float, _ y: Float) -> (point: V3, turn: simd_quatf) {
        func surface(_ x: Float, _ y: Float) -> V3 {
            let r = headRadius(y)
            return V3(x, y, max(r * r - x * x, 0).squareRoot())
        }
        let p = surface(x, y)
        let normal = simd_normalize(simd_cross(surface(x + 0.1, y) - p, surface(x, y + 0.1) - p))
        return (p, simd_quatf(from: V3(0, 0, 1), to: normal))
    }

    private static let bulb: Mesh = {
        var mesh = Mesh()
        let heights = (0...28).map { -cos(Float($0) / 28 * .pi) * headHeight }
        mesh.addTube(heights.map { V3(0, $0, 0) }, heights.map(headRadius), sides: 36, skin: true)
        let spot = Mesh.ball(sides: 12, skin: true)
        for (x, y, r) in [(5, 13, 2.6), (9.5, 9, 1.7), (0.5, 16, 1.5), (-8, 11.5, 1.8)] as [(Float, Float, Float)] {
            let place = onHead(x, y)
            mesh.add(spot, at: place.point, turn: place.turn, scale: V3(1.1 * r, r, 0.22 * r), tint: V4(0.84, 0.72, 0.8, 1))
        }
        return mesh
    }()

    private static let openEye: Mesh = {
        var mesh = Mesh()
        mesh.add(ball, at: .zero, scale: V3(4.2, 5.1, 1.6), tint: ink)
        mesh.add(ball, at: V3(-1.3, 1.9, 1.5), scale: V3(1.6, 1.6, 0.6))
        mesh.add(ball, at: V3(1.5, -1.8, 1.5), scale: V3(0.8, 0.8, 0.3))
        return mesh
    }()
    private static func arc(_ width: Float, _ depth: Float, _ radius: Float) -> Mesh {
        .tube((0...10).map { let u = Float($0) / 5 - 1; return V3(u * width, (u * u - 0.5) * depth, 0) }, radius, ink)
    }
    private static let lid = arc(3.6, 2.6, 0.75), smile = arc(2.4, 2, 0.6)
    private static let spiral = Mesh.tube((0...36).map { k in
        let a = Float(k) / 36 * 4.5 * .pi
        return V3(cos(a), sin(a), 0) * (0.4 + a * 0.3)
    }, 0.6, ink)
    private static let squeezed = Mesh.tube([V3(-3, 2.5, 0), V3(-0.4, 1.2, 0), V3(2.2, 0, 0), V3(-0.4, -1.2, 0), V3(-3, -2.5, 0)], 0.75, ink)
    /// Soft shadow: dark in the middle, nothing at the edge.
    private static let shadow: Mesh = {
        var mesh = Mesh()
        func corner(_ x: Float, _ y: Float, _ alpha: Float) -> Vertex {
            Vertex(position: V4(x, y, 0, 0), normal: V4(0, 0, 1, 0), color: V4(0, 0, 0, alpha))
        }
        // Dark in the middle, fading out softly.
        let rings = 6, sides = 24
        for ring in 0...rings {
            let r = Float(ring) / Float(rings), fade = (1 - r * r) * (1 - r * r)
            for j in 0..<sides { let a = Float(j) / Float(sides) * 2 * .pi; mesh.vertices.append(corner(cos(a) * r, sin(a) * r, 0.42 * fade)) }
        }
        for ring in 0..<rings {
            for j in 0..<sides {
                let a = UInt32(ring * sides + j), b = UInt32(ring * sides + (j + 1) % sides), row = UInt32(sides)
                mesh.indices += [a, a + row, b, b, a + row, b + row]
            }
        }
        return mesh
    }()

    private func addFace(_ p: Pose, _ body: V3, _ facing: simd_quatf, _ scale: V3, _ dt: Float) {
        func put(_ mesh: Mesh, _ x: Float, _ y: Float, lift: Float = 0, size: V3 = V3(repeating: 1), spin: Float = 0, tint: V4 = V4(repeating: 1), seeThrough: Bool = false) {
            let place = Self.onHead(x, y)
            let point = place.point + place.turn.act(V3(0, 0, lift))
            let turn = facing * place.turn * simd_quatf(angle: spin, axis: V3(0, 0, 1))
            if seeThrough { clear.add(mesh, at: body + facing.act(point * scale), turn: turn, scale: size, tint: tint) }
            else { solid.add(mesh, at: body + facing.act(point * scale), turn: turn, scale: size, tint: tint) }
        }
        // Round eyes change their size. Between other shapes they close to a line and open as the new one, just like a blink.
        func isRound(_ eyes: Eyes) -> Bool { eyes == .open || eyes == .wide || eyes == .sleepy }
        if isRound(face) && isRound(p.eyes) { face = p.eyes }
        let blink = isRound(face) && time.truncatingRemainder(dividingBy: 4.3) < 0.09
        faceOpen = simd_clamp(faceOpen + (face != p.eyes || blink ? -dt : dt) / 0.055, 0, 1)
        if faceOpen == 0 { face = p.eyes }
        let ease = 1 - exp(-dt * 22), open = mix(0.12, 1, faceOpen)
        eyeSize = simd_mix(eyeSize, face == .wide ? V2(1.14, 1.16) : face == .sleepy ? V2(1, 0.5) : V2(1, 1), V2(repeating: ease))
        for side: Float in [-1, 1] {
            let x = side * 7.2 + p.gaze.x, y = -2.5 + p.gaze.y
            switch face {
            case .open, .wide, .sleepy: put(Self.openEye, x, y - (1 - min(eyeSize.y, 1)) * 2, size: V3(eyeSize.x, eyeSize.y * open, 1))
            case .closed: put(Self.lid, x, y, lift: 0.7, size: V3(1, open, 1))
            case .happy: put(Self.lid, x, y, lift: 0.7, size: V3(1, -open, 1))
            case .wink where side > 0: put(Self.lid, x, y, lift: 0.7, size: V3(1, -open, 1))
            case .wink: put(Self.openEye, x, y, size: V3(1, open, 1))
            case .strain: put(Self.squeezed, x, y, lift: 0.7, size: V3(-side, open, 1))
            case .dizzy: put(Self.spiral, x, y, lift: 1.3, size: V3(open, open, 1), spin: -Float(time) * 7)
            }
            put(Self.ball, side * 11.5, -8, size: V3(3.1, 1.95, 0.55), tint: V4(1, 0.4, 0.55, 0.5), seeThrough: true)
        }
        // The mouth opens out of the smile.
        mouthSize = simd_mix(mouthSize, p.mouth == .wide ? V2(3.2, 3.8) : p.mouth == .gasp ? V2(1.7, 2.2) : .zero, V2(repeating: ease))
        let tall = mouthSize.y
        if tall < 0.7 { put(Self.smile, 0, -7.6, lift: 0.4) }
        else {
            put(Self.ball, 0, -7.6 - tall * 0.23, size: V3(mix(2.4, mouthSize.x, ramp(0.6, 1.8, tall)), tall, 0.7), tint: Self.ink)
            let tongue = ramp(2.3, 3.6, tall)
            if tongue > 0.02 { put(Self.ball, 0, -7.6 - tall * 0.7, lift: 0.5, size: V3(2, 1.5, 0.5) * tongue, tint: V4(1, 0.5, 0.55, 1)) }
        }
    }
}
