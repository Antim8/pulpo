import AppKit

/// Everything that can be heard.
enum Sound: CaseIterable {
    case pop, ink, twirl, dizzy, cheer, shimmer, proud, sing, juggle, wake, yawn, purr, spark, munch, shell, jar
    case hop, jet, climb, push, snore, type
}

/// Small bubble sounds, computed when first needed. No audio files.
final class Sounds {
    var volume: Float = 0.6
    private var ready: [Sound: NSSound] = [:]

    func play(_ sound: Sound) {
        let player = ready[sound] ?? Self.make(sound)
        ready[sound] = player
        player.stop()
        player.volume = volume
        player.play()
    }

    /// The wave of a sound: its length in seconds and a function of time.
    static func wave(_ sound: Sound) -> (seconds: Double, at: (Double) -> Double) {
        func tone(_ pitch: Double, _ t: Double) -> Double { sin(2 * .pi * pitch * t) }
        /// Short plucked notes, one after the other.
        func notes(_ pitches: [Double], every gap: Double, fade: Double = 9) -> (Double, (Double) -> Double) {
            (gap * Double(pitches.count) + 0.35, { t in
                pitches.enumerated().reduce(0) { sum, note in
                    let s = t - Double(note.offset) * gap
                    return s < 0 ? sum : sum + (tone(note.element, s) + 0.3 * tone(note.element * 2, s)) * exp(-s * fade) * min(s * 200, 1) * 0.6
                }
            })
        }
        /// A tone that slides from one pitch to another and swells in the middle.
        func slide(_ from: Double, _ to: Double, _ seconds: Double, _ level: Double = 0.7) -> (Double, (Double) -> Double) {
            (seconds, { t in sin(2 * .pi * (from * t + (to - from) * t * t / (2 * seconds))) * sin(.pi * t / seconds) * level })
        }
        switch sound {
        case .pop: return (0.09, { t in sin(2 * .pi * (420 * t + 3200 * t * t)) * exp(-t * 32) })
        case .ink: return (0.32, { t in (sin(2 * .pi * (260 * t - 300 * t * t)) * 0.6 + .random(in: -0.35...0.35)) * exp(-t * 12) })
        case .twirl: return slide(300, 840, 0.3)
        case .dizzy: return (0.8, { t in sin(2 * .pi * 420 * t - 9 * cos(2 * .pi * 6 * t)) * (1 - t / 0.8) * 0.7 })
        case .cheer: return notes([523, 659, 784, 1047, 784, 1047], every: 0.11)
        case .shimmer: return notes([1047, 1319, 1568, 2093], every: 0.09, fade: 7)
        case .proud: return notes([523, 784], every: 0.13)
        case .sing: return (0.9, { t in tone(440 + 60 * sin(t * 7), t) * sin(.pi * t / 0.9) * 0.35 + tone(660, t) * sin(.pi * t / 0.9) * 0.15 })
        case .juggle: return notes([660, 740, 660, 740, 660, 740], every: 0.26, fade: 22)
        case .wake: return slide(350, 1250, 0.18)
        case .yawn: return (1.1, { t in sin(2 * .pi * (300 * t + 160 * sin(t * 2.6) / 2.6)) * sin(.pi * t / 1.1) * 0.4 })
        case .purr: return (1.3, { t in tone(95, t) * (0.6 + 0.4 * tone(24, t)) * sin(.pi * t / 1.3) * 0.9 })
        case .spark: return (0.5, { t in (tone(1700 + 500 * tone(33, t), t) * 0.4 + .random(in: -0.2...0.2)) * exp(-t * 7) })
        case .munch: return (1.5, { t in
            let bite = t.truncatingRemainder(dividingBy: 0.37)
            return .random(in: -0.6...0.6) * exp(-bite * 34) * (1 - t / 1.5)
        })
        case .shell: return slide(420, 190, 0.35)
        case .jar: return (2.7, { t in
            // Scrapes while it unscrews, then a plop.
            if t < 2.2 { return .random(in: -0.16...0.16) * max(sin(t * 18), 0) }
            let s = t - 2.2, turns = 380 * s + 3000 * s * s
            return sin(2 * .pi * turns) * exp(-s * 24)
        })
        case .hop: return (0.08, { t in tone(210 - 700 * t, t) * exp(-t * 40) * 0.6 })
        case .jet: return (0.22, { t in .random(in: -0.4...0.4) * exp(-t * 15) + tone(170, t) * exp(-t * 20) * 0.3 })
        case .climb: return (0.07, { t in tone(520 + 2400 * t, t) * exp(-t * 45) * 0.5 })
        case .push: return (0.16, { t in tone(130 + 50 * sin(t * 40), t) * sin(.pi * t / 0.16) * 0.5 })
        case .snore: return (1.5, { t in (tone(75, t) * 0.5 + .random(in: -0.12...0.12)) * (0.5 + 0.5 * tone(19, t)) * sin(.pi * t / 1.5) * 0.6 })
        case .type: return (0.03, { t in (.random(in: -0.5...0.5) + tone(1900, t) * 0.3) * exp(-t * 160) })
        }
    }

    private static func make(_ sound: Sound) -> NSSound {
        let rate = 44100, (seconds, wave) = wave(sound)
        let samples = (0..<Int(seconds * Double(rate))).map { i in
            Int16(max(-1, min(1, wave(Double(i) / Double(rate)))) * 12000).littleEndian
        }
        let pcm = samples.withUnsafeBytes { Data($0) }
        func int<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        var wav = Data("RIFF".utf8) + int(UInt32(36 + pcm.count)) + Data("WAVEfmt ".utf8) + int(UInt32(16))
        wav += int(UInt16(1)) + int(UInt16(1)) + int(UInt32(rate)) + int(UInt32(rate * 2)) + int(UInt16(2)) + int(UInt16(16))
        wav += Data("data".utf8) + int(UInt32(pcm.count)) + pcm
        return NSSound(data: wav)!
    }
}
