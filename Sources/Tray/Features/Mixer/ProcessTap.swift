import AppKit
import CoreAudio
import AudioToolbox

// MARK: - CoreAudio property helpers

enum CoreAudioProps {
    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, default fallback: T) -> T {
        var addr = address(selector)
        var result = fallback
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &result) {
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, $0)
        }
        return status == noErr ? result : fallback
    }

    static func objectIDs(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var addr = address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var ref: Unmanaged<CFString>?
        let status = withUnsafeMutablePointer(to: &ref) {
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, $0)
        }
        guard status == noErr, let ref else { return nil }
        return ref.takeRetainedValue() as String
    }

    static func defaultOutputDeviceUID() -> String? {
        let device: AudioObjectID = value(AudioObjectID(kAudioObjectSystemObject),
                                          kAudioHardwarePropertyDefaultOutputDevice,
                                          default: AudioObjectID(kAudioObjectUnknown))
        guard device != AudioObjectID(kAudioObjectUnknown) else { return nil }
        return string(device, kAudioDevicePropertyDeviceUID)
    }
}

// MARK: - Process tap

enum ProcessTapError: LocalizedError {
    case noOutputDevice
    case status(String, OSStatus)

    var errorDescription: String? {
        switch self {
        case .noOutputDevice:
            return "No audio output device found."
        case .status(let what, let code):
            return "\(what) failed (OSStatus \(code)). Allow Tray under System Settings → Privacy & Security → Screen & System Audio Recording."
        }
    }
}

/// Intercepts one app's audio with a CoreAudio process tap (macOS 14.4+), mutes the original
/// stream, and plays it back to the default output scaled by a gain factor.
final class ProcessTap {
    let processObjects: Set<AudioObjectID>

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let gain = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private var stopped = false

    init(processObjects: [AudioObjectID], outputUID: String, gain initialGain: Float) throws {
        self.processObjects = Set(processObjects)
        gain.initialize(to: initialGain)

        do {
            try build(outputUID: outputUID)
        } catch {
            stop()
            throw error
        }
    }

    deinit { stop() }

    func setGain(_ value: Float) {
        gain.pointee = max(0, min(value, 1.5))
    }

    private func build(outputUID: String) throws {
        let description = CATapDescription(stereoMixdownOfProcesses: Array(processObjects))
        description.uuid = UUID()
        description.name = "Tray per-app volume"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped

        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw ProcessTapError.status("Creating the audio tap", status) }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Tray Tap \(description.uuid.uuidString.prefix(6))",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: outputUID]
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: description.uuid.uuidString
                ]
            ]
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID)
        guard status == noErr else { throw ProcessTapError.status("Creating the aggregate device", status) }

        let gainPointer = gain
        let queue = DispatchQueue(label: "tray.mixer.io", qos: .userInteractive)
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { _, inData, _, outData, _ in
            ProcessTap.render(input: inData, output: outData, gain: gainPointer.pointee)
        }
        guard status == noErr else { throw ProcessTapError.status("Creating the IO proc", status) }

        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else { throw ProcessTapError.status("Starting the tap", status) }
    }

    /// Copies tapped audio to the output buffers, scaled by `gain`. Runs on the audio thread.
    private static func render(input: UnsafePointer<AudioBufferList>,
                               output: UnsafeMutablePointer<AudioBufferList>,
                               gain: Float) {
        let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outList = UnsafeMutableAudioBufferListPointer(output)

        for index in 0..<outList.count {
            let outBuffer = outList[index]
            guard let outData = outBuffer.mData else { continue }
            let dst = outData.assumingMemoryBound(to: Float.self)
            let dstChannels = max(1, Int(outBuffer.mNumberChannels))
            let dstFrames = Int(outBuffer.mDataByteSize) / (MemoryLayout<Float>.size * dstChannels)

            guard index < inList.count,
                  let inData = inList[index].mData else {
                memset(outData, 0, Int(outBuffer.mDataByteSize))
                continue
            }
            let src = inData.assumingMemoryBound(to: Float.self)
            let srcChannels = max(1, Int(inList[index].mNumberChannels))
            let srcFrames = Int(inList[index].mDataByteSize) / (MemoryLayout<Float>.size * srcChannels)
            let frames = min(dstFrames, srcFrames)

            for frame in 0..<frames {
                for channel in 0..<dstChannels {
                    dst[frame * dstChannels + channel] = src[frame * srcChannels + min(channel, srcChannels - 1)] * gain
                }
            }
            if frames < dstFrames {
                memset(dst + frames * dstChannels, 0, (dstFrames - frames) * dstChannels * MemoryLayout<Float>.size)
            }
        }
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        if let procID, aggregateID != AudioObjectID(kAudioObjectUnknown) {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        if aggregateID != AudioObjectID(kAudioObjectUnknown) {
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != AudioObjectID(kAudioObjectUnknown) {
            AudioHardwareDestroyProcessTap(tapID)
        }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
        gain.deallocate()
    }
}
