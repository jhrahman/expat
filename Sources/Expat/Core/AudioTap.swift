import CoreAudio
import Foundation

/// Takes sound out of the system mix and plays it again on a device at another level: one app's, or
/// everything but some. Letting go of it gives the sound back as it was.
@available(macOS 14.2, *)
final class AudioTap {
    /// Processes taken by name, so a tap of everything can leave them to their own.
    private(set) static var taken: [ObjectIdentifier: [AudioObjectID]] = [:] {
        didSet { NotificationCenter.default.post(name: takenChanged, object: nil) }
    }
    static let takenChanged = Notification.Name("expat.audio.taken")
    static var takenProcesses: [AudioObjectID] { Array(taken.values.joined()).sorted() }

    /// The app's processes, or with `everythingBut` the ones left out.
    let processes: [AudioObjectID]
    let outputUID: String
    /// The device's rate when built; a change means building again.
    private(set) var sampleRate = 48_000.0
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var procedure: AudioDeviceIOProcID?
    private var dsp: AudioDSP?
    /// The loudest sample heard from the app, and rounds handled, for tests.
    private let heard = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let cycles = UnsafeMutablePointer<Int>.allocate(capacity: 1)

    var gain: Float {
        get { dsp?.target ?? 1 }
        set { dsp?.target = newValue }
    }
    var loudness: Bool {
        get { dsp?.loudness ?? false }
        set { dsp?.loudness = newValue }
    }
    var peakHeard: Float { heard.pointee }
    var rounds: Int { cycles.pointee }

    /// - muted: false only in tests, where the original sound must carry on.
    init?(processes: [AudioObjectID], outputUID: String, gain: Float, loudness: Bool = false, everythingBut: Bool = false,
          muted: Bool = true) {
        self.processes = processes
        self.outputUID = outputUID
        heard.initialize(to: 0)
        cycles.initialize(to: 0)

        let description = everythingBut ? CATapDescription(stereoGlobalTapButExcludeProcesses: processes)
                                        : CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.name = "Expat Mixer"
        description.muteBehavior = muted ? .mutedWhenTapped : .unmuted
        description.isPrivate = true
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return nil }
        // Only the format this code handles: 32-bit floating point.
        var address = AudioSystem.address(kAudioTapPropertyFormat)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format) == noErr,
              format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32 else {
            invalidate()
            return nil
        }

        // A private device of the output plus the tap, gone with Expat whatever happens.
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Expat Mixer",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapAutoStartKey: true,
            // The best resampling there is, between the app's clock and the device's.
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapDriftCompensationQualityKey: kAudioAggregateDriftCompensationMaxQuality]],
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device) == noErr else {
            invalidate()
            return nil
        }
        address = AudioSystem.address(kAudioDevicePropertyNominalSampleRate)
        var rate = Float64(0)
        size = UInt32(MemoryLayout<Float64>.size)
        if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr, rate > 0 { sampleRate = rate }

        // Starts at the app's own level and slides to the one asked for, so taking over makes no click.
        let dsp = AudioDSP(sampleRate: sampleRate, gain: 1)
        dsp.target = gain
        dsp.loudness = loudness
        self.dsp = dsp
        let heard = heard, cycles = cycles
        let planar = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        let channels = Int(format.mChannelsPerFrame)
        let created = AudioDeviceCreateIOProcIDWithBlock(&procedure, device, nil) { _, input, _, output, _ in
            // Real-time thread: no allocation, no locks.
            cycles.pointee &+= 1
            let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outputs = UnsafeMutableAudioBufferListPointer(output)
            for buffer in outputs { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
            // The tap's stream comes after any inputs of the device itself: one buffer, or one per channel.
            let tapBuffers = planar ? max(channels, 1) : 1
            guard inputs.count >= tapBuffers else { return }
            let first = inputs.count - tapBuffers
            guard let leftData = inputs[first].mData?.assumingMemoryBound(to: Float.self), inputs[first].mNumberChannels > 0
            else { return }
            let width = Int(inputs[first].mNumberChannels)
            let frames = Int(inputs[first].mDataByteSize) / (MemoryLayout<Float>.size * width)
            var rightData = leftData
            var offset = width > 1 ? 1 : 0
            if planar && tapBuffers > 1, let data = inputs[first + 1].mData?.assumingMemoryBound(to: Float.self) {
                rightData = data
                offset = 0
            }
            // The first two channels of the output, wherever its buffers put them.
            var outLeft: UnsafeMutablePointer<Float>?, outRight: UnsafeMutablePointer<Float>?
            var leftStride = 1, rightStride = 1, room = frames
            for buffer in outputs {
                let count = Int(buffer.mNumberChannels)
                guard count > 0, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let here = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * count)
                if outLeft == nil {
                    outLeft = data
                    leftStride = count
                    room = min(room, here)
                    if count > 1 {
                        outRight = data + 1
                        rightStride = count
                        break
                    }
                } else if outRight == nil {
                    outRight = data
                    rightStride = count
                    room = min(room, here)
                    break
                }
            }
            guard let outLeft else { return }
            for frame in 0..<room {
                var l = leftData[frame * width]
                var r = rightData[frame * (planar ? 1 : width) + offset]
                let size = max(abs(l), abs(r))
                if size > heard.pointee { heard.pointee = size }
                dsp.process(&l, &r)
                if let outRight {
                    outLeft[frame * leftStride] = l
                    outRight[frame * rightStride] = r
                } else {
                    // A mono device gets both.
                    outLeft[frame * leftStride] = (l + r) / 2
                }
            }
        }
        guard created == noErr, let procedure, AudioDeviceStart(device, procedure) == noErr else {
            invalidate()
            return nil
        }
        if !everythingBut {
            let key = ObjectIdentifier(self)
            DispatchQueue.main.async { Self.taken[key] = processes }
        }
    }

    /// Slides back to the app's own level before letting go, so the hand-over makes no click.
    func fadeOut(on queue: DispatchQueue) {
        dsp?.loudness = false
        dsp?.target = 1
        queue.asyncAfter(deadline: .now() + 0.05) { self.invalidate() }
    }

    func invalidate() {
        let key = ObjectIdentifier(self)
        DispatchQueue.main.async { Self.taken[key] = nil }
        if let procedure {
            AudioDeviceStop(device, procedure)
            AudioDeviceDestroyIOProcID(device, procedure)
        }
        procedure = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    deinit {
        invalidate()
        heard.deallocate()
        cycles.deallocate()
    }
}
