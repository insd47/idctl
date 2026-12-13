// 표준 UAC2 entity ID는 장치 descriptor에서 읽은 값입니다. 광 입력 모드 같은 Audient 전용 제어는
// monix가 리버스 엔지니어링한 프로토콜을 따릅니다: https://github.com/sKuhLight/monix/blob/main/docs/PROTOCOL.md
struct ID14 {
    static let vendorID = 0x2708
    static let productID = 0x0008

    enum ClockSource: String, CaseIterable {
        case `internal`
        case optical

        // 클럭 선택기(entity 40)의 입력 핀 번호
        fileprivate var pin: UInt8 {
            switch self {
            case .internal: 1
            case .optical: 2
            }
        }
    }

    enum OpticalMode: String, CaseIterable {
        case adat
        case spdif

        fileprivate var wireValue: Int32 {
            switch self {
            case .adat: 0
            case .spdif: 1
            }
        }
    }

    // 순서가 장치의 믹서 cell 번호를 결정합니다. Audient iD 앱의 state.xml에 저장된 채널 순서와 같습니다.
    enum MixerInput: String, CaseIterable {
        case mic1, mic2
        case digi1, digi2, digi3, digi4, digi5, digi6, digi7, digi8
        case daw1, daw2, daw3, daw4, daw5, daw6
    }

    enum MixerOutput: String, CaseIterable {
        case mainLeft = "main-left", mainRight = "main-right"
        case cueALeft = "cue-a-left", cueARight = "cue-a-right"
        case cueBLeft = "cue-b-left", cueBRight = "cue-b-right"
    }

    private enum Entity {
        static let opticalInput: UInt8 = 0x01
        static let clockSelector: UInt8 = 40
        static let opticalClock: UInt8 = 44
        static let mixer: UInt8 = 60
        static let monitor: UInt8 = 0x36
    }

    let control: ControlInterface

    static func connect() throws -> ID14 {
        guard let control = ControlInterface(vendorID: vendorID, productID: productID) else {
            throw NotConnected()
        }
        return ID14(control: control)
    }

    func clockSource() throws -> ClockSource? {
        let bytes = try control.get(entity: Entity.clockSelector, selector: 0x01, length: 1)
        return ClockSource.allCases.first { [$0.pin] == bytes }
    }

    // CoreAudio로 Optical을 고르면 macOS가 iD14의 오디오 스트림을 없애서 Mac 소리가 나지 않으므로, 클럭 선택기에 직접 씁니다.
    // 그 대가로 CoreAudio는 바뀐 클럭을 모르고 Internal로 표시합니다.
    func selectClock(_ source: ClockSource) throws {
        try control.set(entity: Entity.clockSelector, selector: 0x01, data: [source.pin])
    }

    func opticalClockIsValid() throws -> Bool {
        try control.get(entity: Entity.opticalClock, selector: 0x02, length: 1) == [1]
    }

    func opticalInputMode() throws -> OpticalMode? {
        let bytes = try control.get(entity: Entity.opticalInput, selector: 0x00, length: 4)
        guard bytes.count == 4 else { return nil }
        let value = Int32(littleEndian: bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        return OpticalMode.allCases.first { $0.wireValue == value }
    }

    func setOpticalInputMode(_ mode: OpticalMode) throws {
        try control.set(entity: Entity.opticalInput, selector: 0x00, data: withUnsafeBytes(of: mode.wireValue.littleEndian, Array.init))
    }

    func mixerGainRange() throws -> ClosedRange<Double>? {
        // RANGE 응답은 subrange 개수 뒤에 (최소, 최대, 간격) int16 묶음이 이어집니다. 첫 subrange만 씁니다.
        let bytes = try control.get(.range, entity: Entity.mixer, selector: 0x01, length: 8)
        guard bytes.count == 8 else { return nil }
        return decibels(bytes[2], bytes[3])...decibels(bytes[4], bytes[5])
    }

    func mixerGain(from input: MixerInput, to output: MixerOutput) throws -> Double? {
        let bytes = try control.get(entity: Entity.mixer, selector: 0x01, channel: cell(input, output), length: 2)
        guard bytes.count == 2 else { return nil }

        // 꺼진 send는 쓴 쪽에 따라 0x8000(UAC2의 -∞)이나 0x8001로 읽히므로, 둘 다 -∞로 다룹니다.
        let gain = decibels(bytes[0], bytes[1])
        return gain < -127.99 ? -.infinity : gain
    }

    func setMixerGain(_ gain: Double, from input: MixerInput, to output: MixerOutput) throws {
        let raw = gain == -.infinity ? Int16.min : Int16((gain * 256).rounded())
        try control.set(
            entity: Entity.mixer, selector: 0x01, channel: cell(input, output),
            data: withUnsafeBytes(of: raw.littleEndian, Array.init)
        )
    }

    // 본체 노브가 조절하는 모니터 볼륨입니다. Audient 전용 제어이며, 이 장치는 RANGE 요청에 범위를 보고하지 않습니다.
    func monitorVolume() throws -> Double? {
        let bytes = try control.get(entity: Entity.monitor, selector: 0x12, length: 2)
        guard bytes.count == 2 else { return nil }
        return decibels(bytes[0], bytes[1])
    }

    // 다시 연결된 뒤 USB 제어 요청에 응답하지 않는 일이 두 번 있었고, 두 번 모두 USB 리셋이나 재연결로 풀렸습니다.
    func reset() throws {
        try control.reset()
    }

    func setMonitorVolume(_ volume: Double) throws {
        let raw = Int16((volume * 256).rounded())
        try control.set(entity: Entity.monitor, selector: 0x12, data: withUnsafeBytes(of: raw.littleEndian, Array.init))
    }

    private func cell(_ input: MixerInput, _ output: MixerOutput) -> UInt8 {
        let inputIndex = MixerInput.allCases.firstIndex(of: input)!
        let outputIndex = MixerOutput.allCases.firstIndex(of: output)!
        return UInt8(inputIndex * MixerOutput.allCases.count + outputIndex)
    }

    private func decibels(_ low: UInt8, _ high: UInt8) -> Double {
        Double(Int16(bitPattern: UInt16(low) | UInt16(high) << 8)) / 256
    }
}

struct NotConnected: Error, CustomStringConvertible {
    let description = "No Audient iD14 MkII is connected"
}

struct Failure: Error, CustomStringConvertible {
    let description: String
}
