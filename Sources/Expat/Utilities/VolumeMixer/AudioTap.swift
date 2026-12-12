import CoreAudio
import Foundation

/// Takes an app's sound out of the system mix and plays it again on the same device at another level.
/// It exists only for apps whose volume was changed; letting go of it gives the app its own sound back.
@available(macOS 14.2, *)
final class AudioTap {
    let processes: [AudioObjectID]
    let outputUID: String
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var procedure: AudioDeviceIOProcID?
    private let level = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    /// The loudest sample heard from the app, for tests.
    private let heard = UnsafeMutablePointer<Float>.allocate(capacity: 1)

    var gain: Float {
        get { level.pointee }
        set { level.pointee = newValue }
    }
    var peakHeard: Float { heard.pointee }
    /// Rounds of audio handled so far, for tests.
    var rounds: Int { cycles.pointee }
    private let cycles = UnsafeMutablePointer<Int>.allocate(capacity: 1)

    init?(processes: [AudioObjectID], outputUID: String, gain: Float) {
        self.processes = processes
        self.outputUID = outputUID
        level.initialize(to: gain)
        heard.initialize(to: 0)
        cycles.initialize(to: 0)

        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.name = "Expat Mixer"
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return nil }

        // A private device of the output plus the tap, gone with Expat whatever happens.
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Expat Mixer",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true]],
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device) == noErr else {
            invalidate()
            return nil
        }
        let level = level, heard = heard, cycles = cycles
        var current = gain
        let created = AudioDeviceCreateIOProcIDWithBlock(&procedure, device, nil) { _, input, _, output, _ in
            // Real-time thread: no allocation, no locks.
            cycles.pointee &+= 1
            let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outputs = UnsafeMutableAudioBufferListPointer(output)
            for buffer in outputs { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
            // The tap's stereo stream comes after any inputs of the device itself.
            guard let source = inputs.last, let data = source.mData, source.mNumberChannels > 0 else { return }
            let samples = data.assumingMemoryBound(to: Float.self)
            let width = Int(source.mNumberChannels)
            let frames = Int(source.mDataByteSize) / (MemoryLayout<Float>.size * width)
            let target = level.pointee
            var channel = 0
            var reached = current
            for buffer in outputs {
                let channels = Int(buffer.mNumberChannels)
                guard let out = buffer.mData?.assumingMemoryBound(to: Float.self), channels > 0 else { continue }
                let count = min(frames, Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels))
                for c in 0..<channels where channel + c < 2 {
                    let from = min(channel + c, width - 1)
                    // Eased towards the new level, so moving the slider does not crackle.
                    var gain = current
                    for frame in 0..<count {
                        gain += (target - gain) * 0.002
                        let sample = samples[frame * width + from]
                        if abs(sample) > heard.pointee { heard.pointee = abs(sample) }
                        out[frame * channels + c] = MixerRules.limited(sample * gain)
                    }
                    reached = gain
                }
                channel += channels
            }
            current = reached
        }
        guard created == noErr, let procedure, AudioDeviceStart(device, procedure) == noErr else {
            invalidate()
            return nil
        }
    }

    func invalidate() {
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
        level.deallocate()
        heard.deallocate()
        cycles.deallocate()
    }
}
