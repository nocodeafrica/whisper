import AVFoundation
import CoreAudio

/// Resolve persistent UIDs at recording time. The audio unit changes only for this app.
struct Microphone: Identifiable, Equatable {
    let id: String
    let name: String
    let device: AudioDeviceID
    let isDefault: Bool

    static func inputs() -> [Microphone] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        func address(
            _ key: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
        ) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: key, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        }
        func string(_ device: AudioDeviceID, _ key: AudioObjectPropertySelector) -> String? {
            var property = address(key)
            var value: Unmanaged<CFString>?
            var size = UInt32(MemoryLayout.size(ofValue: value))
            guard AudioObjectGetPropertyData(device, &property, 0, nil, &size, &value) == noErr else { return nil }
            return value?.takeRetainedValue() as String?
        }
        var devices = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &devices, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard !ids.isEmpty, AudioObjectGetPropertyData(system, &devices, 0, nil, &size, &ids) == noErr else {
            return []
        }
        var standard = address(kAudioHardwarePropertyDefaultInputDevice)
        var current: AudioDeviceID = 0
        size = UInt32(MemoryLayout.size(ofValue: current))
        AudioObjectGetPropertyData(system, &standard, 0, nil, &size, &current)
        return ids.compactMap { id in
            var input = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeInput)
            guard AudioObjectGetPropertyDataSize(id, &input, 0, nil, &size) == noErr, size > 0,
                let uid = string(id, kAudioDevicePropertyDeviceUID),
                let name = string(id, kAudioObjectPropertyName)
            else { return nil }
            return Microphone(id: uid, name: name, device: id, isDefault: id == current)
        }
    }

    static func select(_ uid: String, on input: AVAudioInputNode) throws {
        guard !uid.isEmpty else { return }
        guard var device = inputs().first(where: { $0.id == uid })?.device, let unit = input.audioUnit,
            AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global,
                0, &device, UInt32(MemoryLayout.size(ofValue: device))) == noErr
        else {
            throw AudioEngineError.microphoneUnavailable
        }
    }
}
