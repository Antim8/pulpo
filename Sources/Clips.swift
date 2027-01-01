import simd

enum Eyes { case open, wide, closed, happy, wink, strain, dizzy, sleepy }
enum Mouth { case smile, gasp, wide }

/// One-shot clips. Sitting, crawling, hopping, jetting, climbing, pushing, dangling and napping are
/// continuous states that Octopus blends by what it is doing and how fast.
enum Clip: CaseIterable {
    case tap, ink, twirl, cheer, shimmer, dizzy, sing, hush, juggle, proud, wake
    case wave, look, scratch, yawn, rock
    case purr, spark, munch, hide, jar

    var seconds: Float {
        switch self {
        case .tap: 0.46
        case .ink: 0.8
        case .twirl: 0.95
        case .cheer: 1.7
        case .shimmer: 2.2
        case .dizzy: 2.8
        case .sing: 1.1
        case .hush: 1.2
        case .juggle: 3.4
        case .proud: 1
        case .wake: 1.1
        case .wave: 1.8
        case .look: 2.4
        case .scratch: 1.9
        case .yawn: 2
        case .rock: 3
        case .purr: 1.6
        case .spark: 1.5
        case .munch: 2.6
        case .hide: 6.4
        case .jar: 5.6
        }
    }

    /// Small things it does by itself while you read.
    static let idle: [Clip] = [.wave, .look, .scratch, .yawn, .juggle, .rock, .look]

    /// What is left with Reduce Motion: small gestures in place.
    static let calm: Set<Clip> = [.tap, .hush, .wave, .look, .scratch, .yawn, .purr, .munch, .hide, .jar]

    /// It stays where it is until these are over.
    static let still: Set<Clip> = [.purr, .munch, .hide, .jar]

    var sound: Sound? {
        switch self {
        case .tap: .pop
        case .ink: .ink
        case .twirl: .twirl
        case .cheer: .cheer
        case .shimmer: .shimmer
        case .dizzy: .dizzy
        case .sing: .sing
        case .juggle: .juggle
        case .proud: .proud
        case .wake: .wake
        case .yawn: .yawn
        case .purr: .purr
        case .spark: .spark
        case .munch: .munch
        case .hide: .shell
        case .jar: .jar
        case .hush, .wave, .look, .scratch, .rock: nil
        }
    }
}

/// What the rig should look like right now. Clips add to it; the rig then moves there smoothly.
struct Pose {
    struct Reach { var point: V3; var weight: Float; var bulge: V3 }

    static let armCount = 8

    var shift = V2.zero                            // moves the body
    var hop: Float = 0                             // height above the ground
    var yaw: Float = 0, pitch: Float = 0.1, roll: Float = 0
    var turn: Float = 0                            // full spins, never smoothed
    var squash: Float = 0, puff: Float = 0         // taller or flatter; bigger or smaller
    var spread: Float = 29, sag: Float = 17, curl: Float = 15   // shape shared by the free arms
    var wave: Float = 1
    var reach = [Reach?](repeating: nil, count: armCount) // arms that grab for a point, in body space
    var gaze = V2.zero
    var eyes = Eyes.open, mouth = Mouth.smile
    var shimmer: Float = 0, pale: Float = 0, stone: Float = 0

    // Arms by position, seen from the front.
    static let frontLeft = 0, left = 1, right = 6, frontRight = 7

    mutating func reach(_ arm: Int, _ x: Float, _ y: Float, _ z: Float, _ weight: Float) {
        reach[arm] = Reach(point: V3(x, y, z), weight: weight, bulge: V3(x < 0 ? -10 : 10, -4, 6))
    }

    /// Reaches for a point on the ground of the scene instead of one on the body, curving past `via`.
    mutating func grab(_ arm: Int, _ point: V3, via: V3, _ weight: Float) {
        let body = V3(shift.x, shift.y + hop, 0), middle = (point - body) / 2 + V3(0, -4.5, 0)
        reach[arm] = Reach(point: point - body, weight: weight, bulge: via - body - middle)
    }

    mutating func arms(_ spread: Float, _ sag: Float, _ curl: Float, _ weight: Float) {
        self.spread = mix(self.spread, spread, weight)
        self.sag = mix(self.sag, sag, weight)
        self.curl = mix(self.curl, curl, weight)
    }

    /// `u` runs from 0 to 1 over the clip, `t` is the clip time in seconds.
    /// `aim` is the click point in body space and `arm` the one that slaps it.
    mutating func apply(_ clip: Clip, _ u: Float, _ t: Float, loudness: Float, aim: V3, arm: Int) {
        let on = ramp(0, 0.14, u) * (1 - ramp(0.84, 1, u))
        let hump = sin(.pi * u)
        // A short crouch before big movements.
        let wind = ramp(0, 0.07, u) * (1 - ramp(0.07, 0.2, u))
        switch clip {
        case .tap:
            // Wind up high, slap down on the click point, pull back.
            let strike = ramp(0.1, 0.28, u)
            let raised = V3(aim.x * 0.45, max(aim.y, 0) + 26, 16)
            reach[arm] = Reach(point: simd_mix(raised, aim, V3(repeating: strike)), weight: ramp(0, 0.08, u) * (1 - ramp(0.62, 1, u)),
                               bulge: V3(aim.x < 0 ? -4 : 4, 12 * (1 - strike) + 4, 6))
            let lunge = strike * (1 - ramp(0.5, 0.95, u))
            shift += V2(aim.x, aim.y) * 0.16 * lunge
            squash = 0.1 * (ramp(0, 0.1, u) - strike) - 0.1 * lunge
            roll -= simd_clamp(aim.x / 60, -1, 1) * 0.2 * lunge
            eyes = u > 0.2 ? .happy : .wide
        case .ink:
            let blast = ramp(0.12, 0.24, u) * (1 - ramp(0.5, 1, u))
            puff = 0.16 * ramp(0, 0.1, u) * (1 - ramp(0.12, 0.22, u))
            arms(8, 27, 0, blast)
            squash = 0.16 * blast
            let away = simd_length(aim) > 1 ? -simd_normalize(aim) : V3(0, 1, 0)
            shift += V2(away.x, away.y) * 9 * blast
            eyes = .wide
            mouth = .gasp
        case .twirl:
            turn = ramp(0.08, 0.95, u) * 4 * .pi - 0.55 * wind
            squash = -0.16 * wind
            arms(37, 5, 4, on)
            hop += hump * 11
            eyes = .happy
        case .cheer:
            let bounce = abs(sin(t * 7.5)) * on
            hop += bounce * 10
            squash = (bounce - 0.5) * 0.14 * on - 0.12 * wind
            for (arm, x) in [(Self.left, Float(-27)), (Self.right, 27)] { reach(arm, x + sin(t * 15) * 4, 23, 8, on) }
            shimmer = on
            eyes = .happy
            mouth = .wide
        case .shimmer:
            shimmer = on
            roll += sin(t * 5.5) * 0.16 * on
            arms(33, 10, 10, on)
            wave = 1 + on
            eyes = .happy
        case .dizzy:
            turn = ramp(0, 0.3, u) * 4 * .pi
            let woozy = 1 - ramp(0.8, 1, u)
            roll += sin(t * 5) * 0.28 * woozy
            shift += V2(cos(t * 5) * 3, sin(t * 10) * 1.5 - 4) * woozy
            arms(33, 15, 5, woozy)
            wave = 1 + 1.4 * woozy
            pale = woozy
            eyes = .dizzy
            mouth = .gasp
        case .sing:
            pitch -= 0.32 * on
            squash = 0.07 * on + sin(t * 18) * 0.02
            puff = 0.12 * loudness * on
            reach(Self.left, -29, 3 + sin(t * 9) * 3, 8, on)
            reach(Self.right, 29, 3 - sin(t * 9) * 3, 8, on)
            eyes = .closed
            mouth = .wide
        case .hush:
            reach(Self.right, 0, -8, 22, on)
            reach[Self.right]!.bulge = V3(24, -5, 8)
            squash = -0.08 * on
            eyes = .wide
        case .juggle:
            reach(Self.left, -19, 10 + sin(t * 8) * 4, 12, on)
            reach(Self.right, 19, 10 - sin(t * 8) * 4, 12, on)
            gaze = V2(cos(t * 4) * 1.2, 1.4) * on
            pitch -= 0.14 * on
            roll += sin(t * 4) * 0.05 * on
        case .proud:
            let bounce = abs(sin(u * 2 * .pi)) * on
            hop += bounce * 12
            squash = (bounce - 0.4) * 0.16 * on - 0.12 * wind
            arms(35, 6, 9, on)
            eyes = .happy
        case .wake:
            let jump = ramp(0, 0.12, u) * (1 - ramp(0.2, 0.45, u))
            hop += jump * 11
            squash = jump * 0.14
            arms(35, 3, 6, jump)
            roll += sin(t * 34) * 0.16 * ramp(0.4, 0.5, u) * (1 - ramp(0.7, 0.95, u))
            eyes = u < 0.45 ? .wide : .closed
            mouth = u < 0.45 ? .gasp : .smile
        case .wave:
            reach(Self.right, 27 + sin(t * 11) * 6, 21, 10, on)
            roll += 0.1 * on
            eyes = u > 0.25 && u < 0.8 ? .happy : .open
        case .look:
            yaw += sin(u * 2 * .pi) * 0.75
            gaze.x += sin(u * 2 * .pi) * 1.6
            shift.y += 1.5 * on
        case .scratch:
            reach(Self.right, 12 + sin(t * 20) * 2.5, 18, 11, on)
            roll += 0.14 * on
            eyes = .wink
        case .yawn:
            squash = 0.13 * hump
            pitch -= 0.2 * hump
            reach(Self.left, -31, 2 + 12 * hump, 6, on)
            reach(Self.right, 31, 2 + 12 * hump, 6, on)
            if u > 0.15 && u < 0.8 { eyes = .closed; mouth = .wide }
        case .rock:
            stone = on
            squash = -0.2 * on
            arms(13, 6, 2, on)
            wave = 1 - on
            gaze = V2(sin(t * 3.2) > 0 ? 1.8 : -1.8, 0) * on
        case .purr:
            roll += sin(t * 5) * 0.09 * on
            squash = -0.07 * on + sin(t * 26) * 0.008 * on
            shimmer = 0.45 * on
            arms(33, 16, 8, on)
            eyes = .happy
        case .spark:
            let jolt = 1 - ramp(0.1, 0.4, u)
            shift.x += sin(t * 70) * 1.3 * jolt
            squash = 0.12 * on
            for (arm, x) in [(Self.left, Float(-26)), (Self.right, 26)] { reach(arm, x, 20 + sin(t * 9) * 3, 8, on) }
            hop += abs(sin(t * 8)) * 6 * ramp(0.35, 0.5, u) * on
            shimmer = 0.3 * on
            eyes = u < 0.35 ? .wide : .happy
            mouth = u < 0.35 ? .gasp : .wide
        case .munch:
            // The food goes to the mouth with one arm, then it chews.
            reach(Self.frontRight, mix(aim.x, 4, ramp(0, 0.2, u)), mix(aim.y, -9, ramp(0, 0.2, u)), 25, ramp(0, 0.06, u) * (1 - ramp(0.75, 0.9, u)))
            let chew = ramp(0.2, 0.26, u) * (1 - ramp(0.82, 0.92, u))
            squash = sin(t * 17) * 0.05 * chew
            eyes = u < 0.2 ? .wide : .happy
            mouth = u < 0.26 || (sin(t * 17) > 0 && chew > 0.5) ? .wide : .smile
        case .hide:
            // Like a real coconut octopus: hops into half a clam, pulls the other half over itself and peeks out.
            let inside = ramp(0.08, 0.16, u) * (1 - ramp(0.9, 0.97, u)), gap = Toy.clamGap(u)
            let peek = ramp(0.38, 0.42, u) * (1 - ramp(0.53, 0.56, u)) + ramp(0.73, 0.77, u) * (1 - ramp(0.84, 0.88, u))
            hop += 17 * sin(.pi * ramp(0.01, 0.17, u)) + 15 * sin(.pi * ramp(0.88, 1, u))
            puff = -0.36 * inside
            shift.y += (3.5 * peek - 6) * inside
            arms(9, 5, 2, inside)
            wave *= 1 - inside
            let hold = ramp(0.16, 0.24, u) * (1 - ramp(0.53, 0.56, u)) + ramp(0.73, 0.76, u) * (1 - ramp(0.9, 0.95, u))
            for (upper, lower, way) in [(Self.left, Self.frontLeft, Float(-1)), (Self.right, Self.frontRight, 1)] {
                grab(upper, Toy.onLid(V3(way * 24, 1, 10), gap), via: V3(way * 20, 6, 12), hold)
                grab(lower, Toy.clamCenter + Toy.clamTilt.act(V3(way * 17, 0, 18)), via: V3(way * 15, -1, 15), hold)
            }
            roll += sin(t * 22) * 0.05 * ramp(0.6, 0.62, u) * (1 - ramp(0.67, 0.7, u))
            gaze.x = sin(t * 3.4) * 2 * peek
            eyes = u > 0.55 && u < 0.72 ? .closed : peek > 0.5 ? .wide : .happy
        case .jar:
            // Holds the jar with one arm and unscrews the lid with the other, then reaches in from above and takes out the shrimp.
            let twist = ramp(0.07, 0.12, u) * (1 - ramp(0.39, 0.43, u)), take = ramp(0.4, 0.47, u) * (1 - ramp(0.91, 0.98, u))
            reach(Self.frontRight, 17, -20, 27, on)
            let dip = ramp(0.49, 0.58, u) * (1 - ramp(0.64, 0.73, u)), lift = ramp(0.7, 0.8, u)
            if u < 0.41 { reach(Self.right, 27 + cos(t * 9) * 4, 0, 24 + sin(t * 9) * 4, twist) }
            else {
                let above = Toy.jarSpot + V3(0, mix(25, 8, dip), 0)
                grab(Self.right, simd_mix(above, V3(21, 24, 22), V3(repeating: lift)), via: simd_mix(above + V3(0, mix(12, 34, dip), 0), V3(30, 4, 20), V3(repeating: lift)), take)
            }
            roll -= 0.1 * twist + sin(t * 9) * 0.03 * twist
            yaw += 0.35 * on * (1 - lift)
            gaze = V2(1.6, -1.2) * dip
            eyes = u < 0.4 ? (sin(t * 4.5) > 0.3 ? .strain : .open) : u < 0.7 ? .wide : .happy
            mouth = u > 0.7 ? .wide : u > 0.4 && u < 0.48 ? .gasp : .smile
        }
    }
}
