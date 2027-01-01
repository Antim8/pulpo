import AppKit
import CryptoKit
import Carbon.HIToolbox
import simd

/// Command-line helpers used by build.sh: a self-test, the app icon and pictures of every clip.
enum Dev {
    /// One animation for the overview: what you do (`act` returns the pointer) and how much desktop to show.
    struct Demo {
        var name: String, seconds: Double
        var half: Float = 80
        var drag = Drag.none
        var warmUp = 1.0
        var act: (Octopus, Double, Int) -> V2 = { _, _, _ in .zero }
    }

    static let demos: [Demo] = {
        func clip(_ name: String, _ clip: Clip) -> Demo {
            Demo(name: name, seconds: Double(clip.seconds) + 0.3) { o, _, frame in if frame == 0 { o.play(clip) }; return .zero }
        }
        /// The pointer rests at one end, moves over, and rests at the other.
        func trip(_ width: Float) -> (Octopus, Double, Int) -> V2 {
            { _, t, _ in V2(mix(-width, width, ramp(0.1, 0.4, Float(t)) - ramp(2.1, 2.4, Float(t))), 0) }
        }
        return [
            Demo(name: "Crawls after you", seconds: 4, half: 130, act: trip(75)),
            Demo(name: "Hops after you", seconds: 4, half: 170, act: trip(125)),
            Demo(name: "Jets after you", seconds: 4, half: 420, act: trip(330)),
            Demo(name: "Slap (click)", seconds: 1) { o, _, frame in if frame == 5 || frame == 14 { o.click() }; return .zero },
            Demo(name: "Pounce (click far away)", seconds: 4, half: 170) { o, t, frame in
                if frame == 12 || frame == 62 { o.click() }
                return V2(t < 0.4 || t > 2.4 ? -120 : 120, 0)
            },
            Demo(name: "Pushes your file (drag)", seconds: 4, half: 130, drag: .push) { _, t, _ in V2(Float(sin(t * .pi / 2)) * 80, 0) },
            Demo(name: "Dangles (other drags)", seconds: 4, half: 130, drag: .tow) { _, t, _ in V2(Float(sin(t * .pi / 2)) * 80, 40) },
            Demo(name: "Climbs kelp (scroll)", seconds: 2) { o, t, _ in if t < 1.4 { o.scroll(-7) }; return .zero },
            clip("Ink (right click)", .ink), clip("Twirl (middle click)", .twirl), clip("Cheer (5 fast clicks)", .cheer),
            clip("Colour waves (gentle shake)", .shimmer), clip("Dizzy (hard shake)", .dizzy), clip("Sing (volume)", .sing),
            clip("Hush (mute)", .hush), clip("Juggle (app starting)", .juggle), clip("Proud (file dropped)", .proud),
            Demo(name: "Strolls around", seconds: 4) { o, _, frame in if frame == 5 || frame == 55 { o.stroll() }; return .zero },
            clip("Wave", .wave), clip("Look around", .look), clip("Scratch", .scratch), clip("Play rock", .rock),
            Demo(name: "Nap", seconds: 4, half: 100, warmUp: 28), clip("Wake up", .wake),
            Demo(name: "Types along", seconds: 4) { o, t, frame in if t < 2.8 && frame % 3 == 0 { o.type(1) }; return .zero },
            Demo(name: "Listens (microphone in use)", seconds: 4) { o, t, frame in if frame == 8 { o.listen(true) }; if frame == 80 { o.listen(false) }; return .zero },
            clip("Purr (petting)", .purr), clip("Charged (power cable)", .spark),
            Demo(name: "Hunts a shrimp", seconds: 4, half: 130) { o, _, frame in if frame == 5 { o.feed() }; return .zero },
            Demo(name: "Hides in a clam", seconds: 7) { o, _, frame in if frame == 5 { o.toy(.hide) }; return .zero },
            Demo(name: "Opens a jar", seconds: 6) { o, _, frame in if frame == 5 { o.toy(.jar) }; return .zero },
        ]
    }()

    /// Runs one demo and hands every frame and the pointer to `each`.
    private static func run(_ index: Int, frames: Int, fps: Int = 25, _ each: (Octopus, V2) -> Void) {
        let demo = demos[index], octopus = Octopus()
        octopus.tint = App.colors[index % App.colors.count].1
        for _ in 0..<Int(demo.warmUp * 25) { octopus.step(1 / 25, pointer: demo.act(octopus, 0, 1), drag: demo.drag) }
        for frame in 0..<frames {
            let local = frame % Int(demo.seconds * Double(fps))
            let pointer = demo.act(octopus, Double(local) / Double(fps), local)
            octopus.step(1 / Float(fps), pointer: pointer, drag: demo.drag)
            each(octopus, pointer)
        }
    }

    /// Like `precondition`, but it also says what failed in an optimised build.
    private static func check(_ ok: Bool, _ message: @autoclosure () -> String) {
        if !ok { fatalError(message()) }
    }

    static func selfTest() {
        func shakes(width: Float, framesPerTurn: Int) -> ShakeDetector.Strength? {
            var detector = ShakeDetector()
            for i in 0..<90 {
                if let found = detector.add(dx: (i / framesPerTurn) % 2 == 0 ? width : -width, at: Double(i) / 60) { return found }
            }
            return nil
        }
        check(shakes(width: 60, framesPerTurn: 6) == .hard, "wide and fast is a hard shake")
        check(shakes(width: 10, framesPerTurn: 6) == .gentle, "narrow and fast is a gentle shake")
        check(shakes(width: 10, framesPerTurn: 100) == nil, "a straight move is not a shake")

        func checkInside(_ octopus: Octopus, _ name: String) {
            for vertex in octopus.solid.vertices {
                check(max(abs(vertex.position.x), abs(vertex.position.y)) < Octopus.reach, "\(name) leaves the window at \(vertex.position)")
            }
        }
        for index in demos.indices { run(index, frames: 200) { octopus, _ in checkInside(octopus, demos[index].name) } }

        let octopus = Octopus()
        var pointer = V2.zero
        func wait(_ seconds: Double, _ drag: Drag = .none) {
            for _ in 0..<Int(seconds * 60) { octopus.step(1 / 60, pointer: pointer, drag: drag) }
        }
        /// Shortest distance between any part of the octopus and the pointer.
        func touch() -> Float {
            octopus.solid.vertices.map { simd_distance(V2($0.position.x, $0.position.y) + octopus.position, pointer) }.min()!
        }
        wait(1)
        let seat = octopus.position
        pointer = V2(12, 8)
        wait(1)
        check(octopus.position == seat, "small moves do not make it get up")
        pointer = V2(1500, 300)
        wait(0.05)
        check(simd_distance(octopus.position, seat) < 5, "it needs a moment to notice")
        wait(3)
        check(!octopus.isMoving && (30...70).contains(simd_distance(octopus.position, pointer)), "it catches up and sits down next to the pointer")
        check(touch() > 4, "sitting, it does not cover the pointer")

        octopus.click()
        var closest = Float.infinity
        for _ in 0..<27 { wait(1 / 60.0); closest = min(closest, touch()) }
        check(closest < 2, "the slap hits the click point, missed by \(closest)")
        pointer += V2(400, 0)
        wait(0.1)
        octopus.click()
        var slapped = false
        for _ in 0..<72 { wait(1 / 60.0); slapped = slapped || octopus.clip == .tap }
        check(slapped, "a click far away makes it leap over and slap")

        wait(2)
        for _ in 0..<60 { pointer.x -= 4; wait(1 / 60.0, .push) }
        check(octopus.position.x > pointer.x + 30, "it pushes a file from behind")
        for _ in 0..<90 { pointer.x += 4; wait(1 / 60.0, .push) }
        check(octopus.position.x < pointer.x - 30, "it changes sides when you turn round")
        wait(0.1)
        check(octopus.clip == .proud, "it is proud when the file is dropped")

        wait(3)
        octopus.menuOpened()
        let opened = pointer
        for _ in 0..<30 { pointer += V2(4, -5); wait(1 / 60.0) }
        octopus.click()
        wait(1, .tow)
        check(octopus.size == 0.5, "it is half as big while a menu is open")
        check(octopus.position.x * octopus.size < opened.x - 15, "it sits beside the menu, not on it")
        check(!octopus.isMoving && octopus.clip != .tap, "it leaves you alone in the menu")
        octopus.menuClosed()
        wait(3)
        check(octopus.size == 1 && simd_distance(octopus.position, pointer) < 95, "it grows back and follows again")

        octopus.click()
        wait(1)
        pointer.x += 2500
        var trail = 0
        for _ in 0..<60 { wait(1 / 60.0); trail = max(trail, octopus.clear.vertices.count) }
        check(trail > 1500, "it leaves bubbles while jetting, also after a click")

        octopus.bounds = (V2(0, 0), V2(1400, 900))
        // Menus as macOS places them: at the edges, too wide for the right side, with a submenu, from the menu bar.
        let openMenus: [(spot: V2, frames: [(low: V2, high: V2)])] = [
            (V2(60, 400), [(V2(60, 100), V2(310, 400))]),
            (V2(5, 400), [(V2(5, 100), V2(255, 400))]),
            (V2(1390, 400), [(V2(990, 100), V2(1390, 400))]),
            (V2(700, 60), [(V2(700, 60), V2(950, 460))]),
            (V2(500, 500), [(V2(500, 200), V2(750, 500)), (V2(250, 150), V2(500, 450))]),
            (V2(300, 910), [(V2(280, 500), V2(530, 900))]),
        ]
        for menu in openMenus {
            pointer = menu.spot
            wait(3)
            octopus.menuOpened()
            wait(0.3)
            octopus.menus = menu.frames
            wait(2)
            for vertex in octopus.solid.vertices {
                let point = (V2(vertex.position.x, vertex.position.y) + octopus.position) * octopus.size
                for frame in menu.frames {
                    check(point.x < frame.low.x || point.x > frame.high.x || point.y < frame.low.y || point.y > frame.high.y,
                          "it covers the menu opened at \(menu.spot), sitting at \(octopus.position * octopus.size)")
                }
            }
            check(!octopus.isMoving, "it sits still beside the menu opened at \(menu.spot)")
            check(simd_distance(octopus.position * octopus.size, menu.spot) < 330, "it stays near the menu opened at \(menu.spot)")
            octopus.menuClosed()
        }

        // Ink from the right-click that opened the menu, with the menu seen a moment later, as on a real Mac.
        for (seat, isInkFirst) in [(V2(-300, 0), true), (V2(300, 0), true), (V2(300, 0), false)] {
            let menu = (low: V2(700, 200), high: V2(950, 500))
            pointer = V2(700, 500) + seat
            wait(3)
            pointer = V2(700, 500)
            wait(3)
            if isInkFirst { octopus.squirtInk(); wait(0.2); octopus.menuOpened() } else { octopus.menuOpened(); octopus.squirtInk() }
            wait(0.3)
            octopus.menus = [menu]
            var most = 0
            for _ in 0..<150 {
                wait(1 / 60.0)
                guard !octopus.isMoving else { continue }
                most = max(most, octopus.clear.vertices.count)
                for vertex in octopus.clear.vertices {
                    let point = (V2(vertex.position.x, vertex.position.y) + octopus.position) * octopus.size
                    check(point.x < menu.low.x || point.x > menu.high.x || point.y < menu.low.y || point.y > menu.high.y, "ink covers the menu")
                }
            }
            check(most > 1000, "it still squirts ink beside the menu")
            octopus.menuClosed()
        }

        // Selecting text to the right, then down over the next lines, with it seated on either side.
        for from in [V2(400, 0), V2(-400, 0)] {
            pointer = V2(700, 600) + from
            wait(3)
            pointer = V2(700, 600)
            wait(3)
            for i in 0..<150 {
                pointer += i < 60 ? V2(3, 0) : V2(0, -2)
                wait(1 / 60.0, .select)
                guard i > 45 else { continue }   // time to step aside
                let lowest = octopus.solid.vertices.map { $0.position.y }.min()! + octopus.position.y
                check(lowest > pointer.y - 8 || touch() > 100, "it covers the lines you select next, \(pointer.y - lowest) below the pointer")
            }
            check(touch() > 4, "it does not cover the end of the selection")
        }

        for corner in [V2(0, 0), V2(1400, 0), V2(0, 900), V2(1400, 900)] {
            pointer = corner
            wait(4)
            check(octopus.position.x >= 30 && octopus.position.x <= 1370 && octopus.position.y >= 30 && octopus.position.y <= 870, "it stays on the screen, but is at \(octopus.position)")
            check(!octopus.isMoving, "it comes to rest in a corner")
        }
        for i in 0..<240 {   // wild jumps, as when changing screens
            pointer = V2(Float(i % 5) * 900, Float(i % 7) * 700)
            wait(1 / 60.0, i % 50 > 25 ? .push : i % 50 > 15 ? .tow : .none)
            checkInside(octopus, "Wild jumps")
        }
        octopus.bounds = nil
        pointer = .zero
        wait(20 + 12)
        check(octopus.isAsleep, "it naps when nothing happens")
        pointer = V2(5, 0)
        wait(0.5)
        check(octopus.isAsleep, "a nudge does not wake it")
        pointer = V2(400, 0)
        wait(0.2)
        check(!octopus.isAsleep, "it wakes when you leave")
        for _ in 0..<5 { octopus.click(); wait(0.1) }
        check(octopus.clip == .cheer, "five fast clicks make it cheer")
        octopus.volumeChanged(to: 0.5, muted: true)
        check(octopus.clip == .hush, "muting makes it hush")

        // From one display to another and back again quickly: never seen anywhere between them, never cut off at the border.
        octopus.bounds = (V2(0, 0), V2(1400, 900))
        pointer = V2(1300, 400)
        wait(4)
        for (x, seconds) in [(Float(1500), 1.5), (1380, 0.1), (1500, 0.05), (1380, 1.5)] {
            let isRight = x > 1400
            pointer = V2(x, 450)
            octopus.bounds = isRight ? (V2(1400, 0), V2(3000, 900)) : (V2(0, 0), V2(1400, 900))
            octopus.play(.rock)
            octopus.changeDisplay()
            check(octopus.clip == nil, "it does not arrive as a rock")
            for _ in 0..<Int(seconds * 60) {
                wait(1 / 60.0)
                check(octopus.look.view.z == 0 || abs(octopus.position.x - 1400) >= 30, "it shows between two displays at \(octopus.position.x)")
                checkInside(octopus, "Changing displays")
            }
            guard seconds > 1 else { continue }
            check((octopus.position.x > 1400) == isRight && simd_distance(octopus.position, pointer) < 95, "it comes up beside the pointer on the other display")
            check(octopus.look.view.z == 1 / Octopus.reach, "it is back to its full size after changing displays")
        }
        octopus.bounds = nil

        // A shortcut can be recorded, and a press reaches its action.
        var presses = 0
        let shortcut = Shortcut { presses += 1 }
        check(shortcut.use(key: kVK_ANSI_P, modifiers: controlKey | optionKey | cmdKey), "macOS refuses the shortcut")
        func press(_ text: String, _ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                             characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: 35)!
        }
        check(Shortcut.read(press("p", [])) == nil && Shortcut.read(press("P", .shift)) == nil, "plain typing is not a shortcut")
        let read = Shortcut.read(press("p", [.command, .control]))
        check(read?.name == "⌃⌘P" && read?.modifiers == controlKey | cmdKey, "it reads the pressed shortcut")
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
        SendEventToEventTarget(event, GetApplicationEventTarget())
        check(presses == 1, "the shortcut does nothing")

        // Settings: distance, reactions, reading, napping in a corner.
        let tuned = Octopus()
        tuned.seat = 120
        tuned.ignored = Set(Reaction.allCases)
        tuned.bounds = (V2(0, 0), V2(1400, 900))
        pointer = V2(700, 500)
        func waitTuned(_ seconds: Double, _ drag: Drag = .none) {
            for _ in 0..<Int(seconds * 60) { tuned.step(1 / 60, pointer: pointer, drag: drag) }
        }
        waitTuned(1)
        pointer = V2(400, 500)
        waitTuned(3)
        check(abs(simd_distance(tuned.position, pointer) - 120) < 10 && !tuned.isMoving, "it sits as far away as you like")
        tuned.click(); tuned.squirtInk(); tuned.twirl(); tuned.volumeChanged(to: 0.5, muted: true)
        tuned.isBusy = true
        waitTuned(0.5, .tow); waitTuned(0.5, .push)
        check(tuned.clip == nil && tuned.isMoving == false, "it ignores what you turned off, but plays \(String(describing: tuned.clip))")
        tuned.isBusy = false
        tuned.isOnText = true
        waitTuned(0.3)
        check(tuned.opacity < 0.3, "it quickly turns see-through over text")
        pointer.x += 10
        waitTuned(0.3)
        check(tuned.opacity < 0.3, "it stays see-through while you read on")
        tuned.isOnText = false
        waitTuned(1)
        check(tuned.opacity > 0.9, "it is solid again away from text")
        tuned.napsInCorner = true
        waitTuned(30)
        check(tuned.isAsleep && tuned.position.x < 60 && tuned.position.y < 60, "it naps in the corner, but is at \(tuned.position)")
        pointer.x += 20
        waitTuned(1)
        check(tuned.isAsleep, "a nudge does not wake it in the corner")
        pointer.x += 200
        waitTuned(3)
        check(!tuned.isAsleep && simd_distance(tuned.position, pointer) < 130, "it comes back from the corner")

        // Springs calm down at every frame rate, and the soft head swings behind without ever staying bent.
        for rate: Float in [14, 30, 120] {
            var x = V2(100, 0), speed = V2.zero, most: Float = 0
            for _ in 0..<Int(rate * 3) { spring(&x, &speed, to: .zero, 96, 0.3, 1 / rate); most = max(most, simd_length(x)) }
            check(most <= 100 && simd_length(x) < 0.1, "a spring gets out of hand at \(rate) frames per second")
        }
        for isCalm in [false, true] {
            let soft = Octopus()
            soft.isCalm = isCalm
            soft.ignored = [.gestures, .strolls]
            func waitSoft(_ seconds: Double, _ at: V2, _ each: () -> Void = {}) { for _ in 0..<Int(seconds * 120) { soft.step(1 / 120, pointer: at, drag: .none); each() } }
            waitSoft(3, .zero)
            check(simd_length(soft.sway) < 0.2, "the head is upright at rest, not \(soft.sway)")
            var behind: Float = 0, after: Float = 0, most: Float = 0
            waitSoft(3, V2(500, 0)) { behind = min(behind, soft.sway.x); after = max(after, soft.sway.x); most = max(most, simd_length(soft.sway)) }
            check(isCalm ? most == 0 : behind < -3 && after > 1, "the head swings behind, then on: \(behind) \(after), Reduce Motion \(isCalm)")
            soft.play(.yawn)
            waitSoft(1, V2(500, 0))
            check(soft.face == .closed, "it closes its eyes to yawn")
            waitSoft(4, V2(500, 0))
            check(soft.face == .open && simd_length(soft.sway) < 0.2, "then it opens them and sits still")
        }

        // Typing, petting, snacks, a tired day.
        let fed = Octopus()
        fed.ignored = [.gestures, .strolls]
        fed.bounds = (V2(0, 0), V2(1400, 900))
        pointer = V2(700, 500)
        var heard: [Sound] = []
        fed.onSound = { heard.append($0) }
        func waitFed(_ seconds: Double, _ each: (Int) -> Void = { _ in }) {
            for i in 0..<Int(seconds * 60) { each(i); fed.step(1 / 60, pointer: pointer, drag: .none); checkInside(fed, "Playing") }
        }
        waitFed(2)
        let quiet = fed.solid.vertices.count
        waitFed(25) { if $0 % 10 == 0 { fed.type(1) } }
        check(fed.solid.vertices.count > quiet && !fed.isAsleep && heard.contains(.type), "it types along and does not nap meanwhile")
        waitFed(3)
        check(fed.solid.vertices.count == quiet, "it puts the keyboard away")

        let head = fed.position
        waitFed(1.6) { pointer = head + V2(sin(Float($0) * 0.13) * 18, 6) }
        check(heard.contains(.purr) && simd_distance(fed.position, head) < 1, "it purrs and stays when you pet it")
        waitFed(3)
        check(simd_distance(fed.position, pointer) > 30, "it steps aside when the pointer stops on it")

        for corner in [V2(700, 500), V2(20, 20), V2(1380, 20)] {
            pointer = corner
            waitFed(4)
            heard = []
            fed.feed()
            waitFed(6)
            check(heard.contains(.munch) && !fed.isMoving, "it catches the shrimp near \(corner)")
        }
        pointer = V2(700, 500)
        waitFed(4)
        // Every arm stays in the closed clam, and the arm enters the jar through its neck.
        fed.toy(.hide)
        waitFed(Double(Clip.hide.seconds) * 0.65)
        check(fed.arms.joined().allSatisfy { simd_length(Toy.clamTilt.inverse.act($0 - Toy.clamCenter) / Toy.lidSize) < 1 }, "it fits into the closed clam")
        waitFed(5)
        fed.toy(.jar)
        waitFed(Double(Clip.jar.seconds) * 0.61)
        let dipped = fed.arms[Pose.right], neck = Toy.jarSpot + V3(0, 19, 0)
        check(dipped[dipped.count - 1].y < neck.y - 5, "the arm reaches into the jar")
        check(dipped.indices.dropFirst().allSatisfy { k in
            let a = dipped[k - 1], b = dipped[k]
            guard (a.y - neck.y) * (b.y - neck.y) < 0, a.y > b.y else { return true }
            let cut = simd_mix(a, b, V3(repeating: (a.y - neck.y) / (a.y - b.y)))
            return simd_length(V2(cut.x - neck.x, cut.z - neck.z)) < 6.4
        }, "the arm enters the jar from above")
        waitFed(5)
        fed.toy(.jar)
        pointer = V2(1100, 500)
        waitFed(3)
        check(fed.clip == .jar && !fed.isMoving, "it finishes with the jar before it follows")
        waitFed(5)
        check(simd_distance(fed.position, pointer) < 95, "then it follows")
        // A busy Mac sends it to sleep in a corner, and the friend where it is.
        var load = Load()
        for _ in 0..<5 { load.add(1, isHot: false) }
        check(!load.isHigh, "a short peak is no load")
        for _ in 0..<15 { load.add(1, isHot: false) }
        check(load.isHigh, "it notices a busy Mac")
        for _ in 0..<5 { load.add(0.2, isHot: false) }
        check(load.isHigh, "a short pause is no calm")
        for _ in 0..<15 { load.add(0.2, isHot: false) }
        check(!load.isHigh, "it notices when the Mac is calm again")
        load.add(0.2, isHot: true)
        check(load.isHigh, "it notices a hot Mac")
        let pal = Octopus()
        pal.seat = Octopus.friendSeat
        fed.isExhausted = true
        for _ in 0..<600 { fed.step(1 / 60, pointer: pointer, drag: .none); pal.keepCompany(with: fed, pointer: pointer, 1 / 60) }
        check(fed.isStill && fed.position.y < 60 && pal.isStill, "both sleep while the Mac is busy")
        fed.isExhausted = false
        waitFed(5)
        check(!fed.isAsleep && simd_distance(fed.position, pointer) < 95, "it comes back when the Mac is calm")
        fed.ignored = Set(Reaction.allCases)
        heard = []
        fed.charged(); fed.type(3); waitFed(1)
        check(heard.isEmpty, "it ignores the charger and typing when you turn that off")
        fed.ignored = []
        fed.isFocused = true
        fed.sleepDelay = .infinity
        waitFed(1)
        heard = []
        waitFed(40) { _ in check(fed.clip == nil && !fed.isMoving, "it keeps still while you focus") }

        for sound in Sound.allCases {
            let (seconds, wave) = Sounds.wave(sound), loudest = (0..<Int(seconds * 8000)).map { abs(wave(Double($0) / 8000)) }.max()!
            check((0.1...1.6).contains(loudest), "\(sound) is \(loudest) loud")
        }
        func day(_ month: Int, _ day: Int) -> Hat { Hat.holidays.on(DateComponents(calendar: .current, year: 2026, month: month, day: day, hour: 12).date!) }
        check([day(12, 24), day(12, 28), day(12, 31), day(1, 1), day(10, 31), day(7, 1)] == [.santa, .none, .party, .party, .witch, .none], "it wears the right hat on holidays")
        check(Hat.allCases.allSatisfy { $0.mesh != nil || $0 == .none || $0 == .holidays }, "every hat can be drawn")
        let kept = Key.upgraded(["size": 2, "color": 3])
        check(kept[Key.scale] as? Double == 1.7 && kept[Key.color] as? Int == 3 && kept["size"] == nil, "it keeps the settings of early builds")
        check(NSColor(hex: "#12AB9F").hex == "#12AB9F" && NSColor(hex: "nonsense").hex == "#FF7369", "colours survive being stored")
        check(!Backdrop.isReadable("/Users/me/Documents/a.png") && Backdrop.isReadable("/System/Library/Desktop Pictures/a.heic"), "it never reads private pictures")

        // Listening while an app uses the microphone.
        let ear = Octopus()
        ear.bounds = (V2(0, 0), V2(1400, 900))
        pointer = V2(700, 500)
        func waitEar(_ seconds: Double, _ each: () -> Void = {}) {
            for _ in 0..<Int(seconds * 60) { ear.step(1 / 60, pointer: pointer, drag: .none); checkInside(ear, "Listening"); each() }
        }
        waitEar(2)
        let bare = ear.solid.vertices.count
        ear.listen(true)
        waitEar(1)
        check(ear.solid.vertices.count > bare, "it puts on headphones when an app listens")
        waitEar(100) { check(!ear.isAsleep && ear.clip == nil && !ear.isMoving, "it listens quietly") }
        waitEar(60)
        check(ear.isAsleep, "it may nap in long meetings")
        ear.listen(false)
        ear.ignored = [.gestures, .strolls]
        pointer = V2(1000, 300)
        waitEar(6)
        check(ear.solid.vertices.count == bare, "it takes the headphones off again")
        ear.ignored = Set(Reaction.allCases)
        waitEar(4)
        ear.listen(true)
        waitEar(1)
        check(ear.solid.vertices.count == bare, "it does not listen when you turn that off")

        // A friend keeps off the pointer and the first octopus, follows it, and answers.
        let first = Octopus(), friend = Octopus()
        first.ignored = [.gestures, .strolls]
        friend.seat = Octopus.friendSeat
        first.bounds = (V2(0, 0), V2(1400, 900))
        func waitBoth(_ seconds: Double) {
            for _ in 0..<Int(seconds * 60) {
                first.step(1 / 60, pointer: pointer, drag: .none)
                friend.keepCompany(with: first, pointer: pointer, 1 / 60)
                checkInside(friend, "The friend")
            }
        }
        for spot in [V2(700, 500), V2(200, 300), V2(1390, 450), V2(10, 10), V2(1390, 890), V2(700, 500)] {
            pointer = spot
            waitBoth(5)
            check(!friend.isMoving && simd_distance(friend.position, first.position) > 55, "the friend sits beside the octopus at \(spot), but is at \(friend.position), next to \(first.position)")
            check(simd_distance(friend.position, pointer) > 38 && simd_distance(friend.position, first.position) < 140, "the friend is not on the pointer at \(spot), and near")
        }
        let before = first.position.x
        first.stroll()
        waitBoth(6)
        check((first.position.x < pointer.x) != (before < pointer.x), "the octopus walked to the other side")
        check(simd_distance(friend.position, pointer) > 60, "the friend changes sides too, but is at \(friend.position)")
        first.play(.wave)
        waitBoth(0.8)
        check(friend.clip == .wave, "the friend waves back")
        first.menuOpened()
        first.menus = [(V2(700, 200), V2(950, 500))]
        waitBoth(3)
        check(friend.size == 0.5 && simd_distance(friend.position, first.position) * 0.5 > 34, "the friend makes room for menus too")
        for vertex in friend.solid.vertices {
            let point = (V2(vertex.position.x, vertex.position.y) + friend.position) * friend.size
            check(point.x < 700 || point.x > 950 || point.y < 200 || point.y > 500, "the friend covers the menu")
        }
        first.menuClosed()
        waitBoth(3)
        check(friend.size == 1, "the friend grows back")

        // Window lists as measured on a MacBook with a notch, in AppKit coordinates.
        let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117), zoomed = CGRect(x: 0, y: 0, width: 1728, height: 1084)
        let bar = ScreenWindow(layer: 24, owner: 1, frame: CGRect(x: 0, y: 1084, width: 1728, height: 33))
        let desktop = ScreenWindow(layer: Int(CGWindowLevelForKey(.desktopIconWindow)), owner: 2, frame: screen)
        func full(_ windows: [ScreenWindow]) -> Bool { ScreenWindow.isFullScreen(windows, on: screen, front: 7) }
        check(!full([bar, desktop]), "an empty desktop is not full screen")
        check(!full([bar, ScreenWindow(layer: 0, owner: 7, frame: zoomed), desktop]), "a zoomed window is not full screen")
        check(full([bar, ScreenWindow(layer: 0, owner: 7, frame: zoomed)]), "a window in its own Space is full screen")
        check(full([ScreenWindow(layer: 1000, owner: 7, frame: screen), bar, desktop]), "a slide show above everything is full screen")
        check(!full([ScreenWindow(layer: 1000, owner: 8, frame: screen), bar, desktop]), "a see-through overlay of another app is not")
        let half = CGRect(x: 0, y: 0, width: 860, height: 1084)
        check(!full([bar, ScreenWindow(layer: 0, owner: 7, frame: half), ScreenWindow(layer: 0, owner: 8, frame: half.offsetBy(dx: 868, dy: 0))]), "Split View is not")
        let otherScreen = CGRect(x: 1728, y: 0, width: 1920, height: 1080)
        check(!ScreenWindow.isFullScreen([ScreenWindow(layer: 0, owner: 7, frame: zoomed)], on: otherScreen, front: 7), "the other display is not")

        // Reduce Motion: it never glides, it only changes place while invisible, and only small gestures play.
        let calm = Octopus()
        calm.isCalm = true
        pointer = .zero
        calm.step(1 / 60, pointer: pointer, drag: .none)
        func waitCalm(_ seconds: Double, _ drag: Drag = .none, move: V2 = .zero) {
            for _ in 0..<Int(seconds * 60) {
                pointer += move
                let place = calm.position * calm.size, size = calm.size
                calm.step(1 / 60, pointer: pointer, drag: drag)
                check(simd_distance(place, calm.position * calm.size) < 0.01 && size == calm.size || calm.opacity == 0, "with Reduce Motion it only moves while invisible")
                check(calm.clip.map(Clip.calm.contains) ?? true, "with Reduce Motion \(calm.clip!) must not play")
                checkInside(calm, "Reduce Motion")
            }
        }
        func checkSeat(_ name: String) {
            let distance = simd_distance(calm.position, pointer)
            check(calm.opacity == 1 && !calm.isMoving && (26...92).contains(distance), "with Reduce Motion it sits beside the pointer after \(name), but is \(distance) away")
        }
        waitCalm(1)
        waitCalm(1, move: V2(20, 0))
        check(calm.opacity == 0, "with Reduce Motion it stays away while the pointer moves")
        waitCalm(1)
        checkSeat("moving")
        waitCalm(0.5, .push, move: V2(9, 0)); waitCalm(0.5, .tow, move: V2(9, 0)); waitCalm(1)
        checkSeat("dragging")
        calm.squirtInk(); calm.twirl(); calm.scroll(40); calm.volumeChanged(to: 0.5, muted: false); waitCalm(0.5)
        for i in 0..<60 { waitCalm(1 / 60.0, move: V2((i / 6) % 2 == 0 ? 60 : -60, 0)) }
        waitCalm(1)
        checkSeat("shaking")
        calm.isBusy = true; waitCalm(1); calm.isBusy = false
        calm.menuOpened(); waitCalm(1)
        check(calm.size == 0.5 && calm.opacity == 1, "with Reduce Motion it still shrinks for menus")
        calm.menuClosed(); waitCalm(1.5)
        check(calm.size == 1, "with Reduce Motion it grows back")
        checkSeat("a menu")
        waitCalm(20 + 12)
        check(calm.isAsleep, "with Reduce Motion it still naps")
        waitCalm(0.1, move: V2(100, 0)); waitCalm(1)
        checkSeat("a nap")

        octopus.appear()
        pointer = V2(-3000, 50)
        wait(0.1)
        check(simd_distance(octopus.position, pointer) < 60 && octopus.clip == .wave, "it comes back beside the pointer and waves")
        pointer += V2(120, 0)
        wait(0.4)
        wait(3)
        pointer += V2(70, 0)
        var rates: Set<Float> = []
        for _ in 0..<90 { wait(1 / 60.0); rates.insert(octopus.frameRate) }
        check(rates == [60], "everything that moves gets 60 frames per second, not \(rates)")
        octopus.ignored = [.gestures, .strolls]
        wait(6)
        check(octopus.frameRate == 30, "it saves battery at rest, but gets \(octopus.frameRate)")
        octopus.ignored = []
        pointer += V2(1500, 0)
        wait(0.4)
        wait(30)
        check(octopus.isAsleep && octopus.frameRate == 15, "it saves the most asleep")
        // The shader has to know where the head is, or the arms would not blend into it.
        let placed = Octopus()
        for _ in 0..<60 { placed.step(1 / 60, pointer: .zero, drag: .none) }
        if let renderer = try? Renderer() {
            var lost = placed.look
            lost.body.y += 500
            func pixels(_ look: Renderer.Look) -> Data? { renderer.image(placed.solid, placed.clear, look, pixels: 120)?.dataProvider?.data as Data? }
            check(pixels(placed.look) != nil && pixels(placed.look) != pixels(lost), "arms blend into the head")
        }
        check(simd_length(placed.look.body) < 12 && abs(simd_length(placed.look.bodyTurn) - 1) < 0.01, "the shader knows where the head is")
        check(Updates.isNewer("0.10", than: "0.9") && Updates.isNewer("1.0", than: "0.9.1"), "it notices a newer version")
        check(!Updates.isNewer("0.1", than: "0.1") && !Updates.isNewer("0.9", than: "0.10"), "it never goes back to an older version")
        let signer = Curve25519.Signing.PrivateKey(), update = Data("update".utf8), key = signer.publicKey.rawRepresentation.base64EncodedString()
        let signature = (try? signer.signature(for: update)) ?? Data()
        check(Updates.isGenuine(update, signature, key), "it accepts a genuine update")
        check(!Updates.isGenuine(Data("updatE".utf8), signature, key) && !Updates.isGenuine(update, Data(), key), "it refuses a changed update")
        check(!Updates.isGenuine(update, signature, Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()), "it refuses a foreign update")
        print("self-test passed (\(demos.count) animations)")
    }

    static func icon(to path: String) throws {
        let renderer = try Renderer(), octopus = Octopus()
        octopus.play(.wave)
        for _ in 0..<50 { octopus.step(1 / 60, pointer: .zero, drag: .none) }
        let art = picture(renderer, octopus, pixels: 1024, center: octopus.position + V2(2, -1), half: 40)
        try write(canvas(1024, 1024) {
            let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
            NSGradient(starting: NSColor(srgbRed: 0.1, green: 0.42, blue: 0.62, alpha: 1),
                       ending: NSColor(srgbRed: 0.5, green: 0.88, blue: 0.88, alpha: 1))!.draw(in: tile, angle: 90)
            art.draw(in: NSRect(x: 130, y: 130, width: 764, height: 764))
        }, to: path)
    }

    /// Writes seven seconds of all animations side by side, as numbered pictures.
    static func frames(to folder: String) throws {
        let columns = 6, rows = (demos.count + 5) / 6, cell = 210, fps = 25, count = fps * 7
        let renderer = try Renderer()
        var pictures = [[(NSImage, V2)]](repeating: [], count: demos.count)
        for index in demos.indices {
            let demo = demos[index], center = demo.half == 80 ? V2(20, -4) : V2(0, 0)
            run(index, frames: count, fps: fps) { octopus, pointer in
                let onCell = ((pointer - center) / demo.half + 1) * Float(cell) / 2
                pictures[index].append((picture(renderer, octopus, pixels: cell, center: center, half: demo.half), onCell))
            }
        }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for frame in 0..<count {
            try autoreleasepool {
                try write(canvas(columns * cell, rows * cell) {
                    for index in demos.indices {
                        let column = index % columns, row = index / columns
                        let box = NSRect(x: column * cell, y: (rows - 1 - row) * cell, width: cell, height: cell)
                        NSColor(white: (column + row) % 2 == 0 ? 0.96 : 0.17, alpha: 1).setFill()
                        box.fill()
                        let (image, pointer) = pictures[index][frame], points = CGFloat(cell) / CGFloat(demos[index].half * 2)
                        let spot = NSPoint(x: box.minX + CGFloat(pointer.x), y: box.minY + CGFloat(pointer.y))
                        if demos[index].drag == .push {
                            let file = NSWorkspace.shared.icon(for: .plainText)
                            file.draw(in: NSRect(x: spot.x - 24 * points, y: spot.y - 24 * points, width: 48 * points, height: 48 * points))
                        }
                        image.draw(in: box)
                        let arrow = NSBezierPath(), scale = max(points, 0.6)
                        for (i, (x, y)) in [(0, 0), (0, -17), (4, -13), (7, -20), (10, -19), (7, -12), (12, -12)].enumerated() {
                            let corner = NSPoint(x: spot.x + CGFloat(x) * scale, y: spot.y + CGFloat(y) * scale)
                            if i == 0 { arrow.move(to: corner) } else { arrow.line(to: corner) }
                        }
                        arrow.close()
                        NSColor.white.setStroke()
                        NSColor.black.setFill()
                        arrow.lineWidth = 2
                        arrow.stroke()
                        arrow.fill()
                        demos[index].name.draw(at: NSPoint(x: box.minX + 8, y: box.minY + 6), withAttributes: [
                            .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.gray])
                    }
                }, to: folder + String(format: "/%03d.png", frame))
            }
        }
    }

    private static func picture(_ renderer: Renderer, _ octopus: Octopus, pixels: Int, center: V2, half: Float) -> NSImage {
        var look = octopus.look
        look.view = V4(center.x - octopus.position.x, center.y - octopus.position.y, 1 / half, look.view.w)
        guard let image = renderer.image(octopus.solid, octopus.clear, look, pixels: pixels) else { fatalError("Could not render") }
        return NSImage(cgImage: image, size: NSSize(width: pixels, height: pixels))
    }

    private static func canvas(_ width: Int, _ height: Int, _ draw: () -> Void) -> NSBitmapImageRep {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        draw()
        NSGraphicsContext.current = nil
        return bitmap
    }

    private static func write(_ bitmap: NSBitmapImageRep, to path: String) throws {
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}
