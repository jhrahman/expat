import Foundation

/// The sound processing of one tapped stream: gain, optional loudness, and a look-ahead limiter. Stereo, one frame
/// at a time, on the real-time audio thread: everything is set aside in advance, nothing allocates.
///
/// Nothing is wave-shaped. The limiter looks a few milliseconds ahead and turns the whole signal down
/// smoothly before a peak arrives, so boosted sound stays clean where simple clipping would crackle.
final class AudioDSP {
    /// -0.3 dBFS: just under full scale, leaving room for the converter.
    static let ceiling: Float = 0.966
    static let lookAhead = 0.005
    private static let rampTime = 0.02
    private static let release = 0.12

    // Written by the main thread, read by the audio thread.
    private let wanted = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let loud = UnsafeMutablePointer<Bool>.allocate(capacity: 1)

    /// The level asked for, 1 being untouched.
    var target: Float {
        get { wanted.pointee }
        set { wanted.pointee = newValue }
    }
    var loudness: Bool {
        get { loud.pointee }
        set { loud.pointee = newValue }
    }

    // Audio thread only.
    private let length: Int
    private let left: UnsafeMutablePointer<Float>
    private let right: UnsafeMutablePointer<Float>
    /// The gain each recent frame needs, and the positions of those that may yet be the lowest.
    private let needed: UnsafeMutablePointer<Float>
    private let lowest: UnsafeMutablePointer<Int>
    private var head = 0
    private var tail = 0
    /// Recent values of the envelope, averaged so the gain never steps.
    private let smoothing: UnsafeMutablePointer<Float>
    private var sum = 0.0
    private var frame = 0
    private var envelope: Float = 1
    private var gain: Float
    private var level: Float = 0
    private let step: Float
    private let releasing: Float
    private let attacking: Float
    private let settling: Float

    /// How many frames late the sound comes out.
    var delay: Int { length - 1 }

    init(sampleRate: Double, gain start: Float) {
        length = max(2, Int(sampleRate * Self.lookAhead))
        left = .allocate(capacity: length)
        right = .allocate(capacity: length)
        needed = .allocate(capacity: length)
        lowest = .allocate(capacity: length)
        smoothing = .allocate(capacity: length)
        left.initialize(repeating: 0, count: length)
        right.initialize(repeating: 0, count: length)
        needed.initialize(repeating: 1, count: length)
        lowest.initialize(repeating: 0, count: length)
        smoothing.initialize(repeating: 1, count: length)
        sum = Double(length)
        gain = start
        // A full swing of the slider takes the ramp time.
        step = Float(4 / (sampleRate * Self.rampTime))
        releasing = Float(1 - exp(-1 / (sampleRate * Self.release)))
        attacking = Float(1 - exp(-1 / (sampleRate * 0.01)))
        settling = Float(1 - exp(-1 / (sampleRate * 0.15)))
        wanted.initialize(to: start)
        loud.initialize(to: false)
    }

    deinit {
        for buffer in [left, right, needed, smoothing] { buffer.deallocate() }
        lowest.deallocate()
        wanted.deallocate()
        loud.deallocate()
    }

    func process(_ l: inout Float, _ r: inout Float) {
        let target = wanted.pointee
        if gain < target { gain = min(target, gain + step) } else if gain > target { gain = max(target, gain - step) }
        var a = l * gain, b = r * gain

        if loud.pointee {
            // Two to one above -24 dB, then raised by 10 dB: quiet sound comes up, loud sound stays put.
            let peak = max(abs(a), abs(b))
            level += (peak - level) * (peak > level ? attacking : settling)
            let threshold: Float = 0.063
            let makeUp: Float = 3.162
            let by = level > threshold ? (threshold / level).squareRoot() * makeUp : makeUp
            a *= by
            b *= by
        }

        // What this frame needs to stay under the ceiling.
        let peak = max(abs(a), abs(b))
        let need: Float = peak > Self.ceiling ? Self.ceiling / peak : 1
        let slot = frame % length
        left[slot] = a
        right[slot] = b
        needed[slot] = need
        // The lowest need among the last `length` frames.
        while tail > head && needed[lowest[(tail - 1) % length] % length] >= need { tail -= 1 }
        if tail > head && lowest[head % length] <= frame - length { head += 1 }
        lowest[tail % length] = frame
        tail += 1
        let floor = needed[lowest[head % length] % length]
        // Down at once, back up gently; the average below turns "at once" into a slope as long as the
        // look-ahead, finished just as the peak comes out.
        envelope = min(floor, envelope + (1 - envelope) * releasing)
        sum += Double(envelope) - Double(smoothing[slot])
        smoothing[slot] = envelope
        let down = Float(sum / Double(length))

        let out = (frame + 1) % length
        l = max(-Self.ceiling, min(Self.ceiling, left[out] * down))
        r = max(-Self.ceiling, min(Self.ceiling, right[out] * down))
        frame += 1
    }
}
