import CoreAudio
import Foundation

struct AudioDevice {
    let id: AudioObjectID

    static func find(named name: String) -> AudioDevice? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = globalAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }

        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return nil }
        return ids.map(AudioDevice.init).first { $0.name?.contains(name) == true }
    }

    var name: String? {
        let name: Unmanaged<CFString>? = value(of: id, kAudioObjectPropertyName)
        return name?.takeRetainedValue() as String?
    }

    var sampleRateHz: Double? {
        value(of: id, kAudioDevicePropertyActualSampleRate)
    }

    var clockSourceName: String? {
        guard var source: UInt32 = value(of: id, kAudioDevicePropertyClockSource) else { return nil }

        var name: Unmanaged<CFString>?
        let status = withUnsafeMutablePointer(to: &source) { input in
            withUnsafeMutablePointer(to: &name) { output in
                var translation = AudioValueTranslation(
                    mInputData: input, mInputDataSize: UInt32(MemoryLayout<UInt32>.size),
                    mOutputData: output, mOutputDataSize: UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
                )
                var address = globalAddress(kAudioDevicePropertyClockSourceNameForIDCFString)
                var size = UInt32(MemoryLayout<AudioValueTranslation>.size)
                return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &translation)
            }
        }
        guard status == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }
}

private func globalAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
        mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
    )
}

private func value<T>(of object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> T? {
    var address = globalAddress(selector)
    var size = UInt32(MemoryLayout<T>.size)
    let storage = UnsafeMutablePointer<T>.allocate(capacity: 1)
    defer { storage.deallocate() }

    guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, storage) == noErr else { return nil }
    return storage.pointee
}
