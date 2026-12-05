import CoreAudio
import Foundation

extension AudioHardwareDevice {
    // CoreAudio는 USB 장치의 modelUID를 "<이름>:<VID>:<PID>" 형식으로 보고합니다. 예: "Audient iD14:2708:0008"
    static func find(vendorID: Int, productID: Int) throws -> AudioHardwareDevice? {
        let suffix = String(format: ":%04x:%04x", vendorID, productID)
        // modelUID가 없는 가상 장치도 있으므로, 읽지 못한 장치는 건너뜁니다.
        return try AudioHardwareSystem.shared.devices.first { (try? $0.modelUID)?.hasSuffix(suffix) == true }
    }

    // 클럭 소스는 장치에 속한 선택형 컨트롤로 보고되지만, ownedObjects는 이를 AudioHardwareControl로 만들어 주지 않습니다.
    var clockSourceControl: AudioHardwareControl? {
        get throws {
            try ownedObjects.first { try $0.classID == kAudioClockSourceControlClassID }
                .map { AudioHardwareControl(id: $0.id) }
        }
    }
}

extension ID14 {
    // CoreAudio로 바꿔야 macOS가 표시하는 클럭과 장치의 값이 어긋나지 않습니다.
    func selectClock(_ source: ClockSource) throws {
        guard let control = try AudioHardwareDevice.find(vendorID: Self.vendorID, productID: Self.productID)?
            .clockSourceControl
        else { throw NotConnected() }

        let label = source == .internal ? "Internal" : "Optical"
        guard let item = try control.availableItems.first(where: { try control.selectorItemName(fromID: $0).contains(label) })
        else { throw Failure(description: "CoreAudio reports no \(label) clock source") }
        try control.setSelectedItems([item])
    }
}
