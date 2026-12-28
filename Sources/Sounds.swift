import AppKit

/// Small bubble sounds, computed at launch. No audio files.
final class Sounds {
    let pop = Sounds.make(0.09) { t in sin(2 * .pi * (420 * t + 3200 * t * t)) * exp(-t * 32) }
    let ink = Sounds.make(0.32) { t in
        (sin(2 * .pi * (260 * t - 300 * t * t)) * 0.6 + .random(in: -0.35...0.35)) * exp(-t * 12)
    }
    let twirl = Sounds.make(0.3) { t in sin(2 * .pi * (300 * t + 900 * t * t)) * sin(.pi * t / 0.3) * 0.7 }
    let dizzy = Sounds.make(0.8) { t in sin(2 * .pi * 420 * t - 9 * cos(2 * .pi * 6 * t)) * (1 - t / 0.8) * 0.7 }

    static func play(_ sound: NSSound) { sound.stop(); sound.play() }

    private static func make(_ seconds: Double, _ wave: (Double) -> Double) -> NSSound {
        let rate = 44100
        let samples = (0..<Int(seconds * Double(rate))).map { i in
            Int16(max(-1, min(1, wave(Double(i) / Double(rate)))) * 9000).littleEndian
        }
        let pcm = samples.withUnsafeBytes { Data($0) }
        func int<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        var wav = Data("RIFF".utf8) + int(UInt32(36 + pcm.count)) + Data("WAVEfmt ".utf8) + int(UInt32(16))
        wav += int(UInt16(1)) + int(UInt16(1)) + int(UInt32(rate)) + int(UInt32(rate * 2)) + int(UInt16(2)) + int(UInt16(16))
        wav += Data("data".utf8) + int(UInt32(pcm.count)) + pcm
        return NSSound(data: wav)!
    }
}
