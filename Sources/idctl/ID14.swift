// 표준 UAC2 entity ID는 장치 descriptor에서 읽은 값입니다. 광 입력 모드 같은 Audient 전용 제어는
// monix가 리버스 엔지니어링한 프로토콜을 따릅니다: https://github.com/sKuhLight/monix/blob/main/docs/PROTOCOL.md
struct ID14 {
    static let vendorID = 0x2708
    static let productID = 0x0008

    enum OpticalMode: Int32 {
        case adat = 0
        case spdif = 1
    }

    // 순서가 장치의 믹서 cell 번호를 결정합니다. Audient iD 앱의 state.xml에 저장된 채널 순서와 같습니다.
    enum MixerInput: Int, CaseIterable {
        case mic1, mic2
        case digi1, digi2, digi3, digi4, digi5, digi6, digi7, digi8
        case daw1, daw2, daw3, daw4, daw5, daw6
    }

    enum MixerOutput: Int, CaseIterable {
        case mainLeft, mainRight, cueALeft, cueARight, cueBLeft, cueBRight
    }

    private enum Entity {
        static let opticalInput: UInt8 = 0x01
        static let opticalClock: UInt8 = 44
        static let mixer: UInt8 = 60
    }

    let control: ControlInterface

    func opticalClockIsValid() throws -> Bool {
        try control.get(entity: Entity.opticalClock, selector: 0x02, length: 1) == [1]
    }

    func opticalInputMode() throws -> OpticalMode? {
        let bytes = try control.get(entity: Entity.opticalInput, selector: 0x00, length: 4)
        guard bytes.count == 4 else { return nil }
        let raw = bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        return OpticalMode(rawValue: Int32(littleEndian: raw))
    }

    func mixerGain(from input: MixerInput, to output: MixerOutput) throws -> Double? {
        let cell = UInt8(input.rawValue * MixerOutput.allCases.count + output.rawValue)
        let bytes = try control.get(entity: Entity.mixer, selector: 0x01, channel: cell, length: 2)
        guard bytes.count == 2 else { return nil }

        // 꺼진 send는 쓴 쪽에 따라 0x8000(UAC2의 -∞)이나 0x8001로 읽히므로, 둘 다 -∞로 다룹니다.
        let raw = Int16(bitPattern: UInt16(bytes[0]) | UInt16(bytes[1]) << 8)
        return raw <= Int16.min + 1 ? -.infinity : Double(raw) / 256
    }
}
