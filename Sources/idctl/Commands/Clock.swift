import ArgumentParser
import CoreAudio

struct Clock: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "클럭 소스를 표시하거나 바꿉니다."
    )

    @Argument(help: "바꿀 클럭 소스. 생략하면 현재 값을 표시합니다.")
    var source: ID14.ClockSource?

    func run() throws {
        let device = try ID14.connect()
        guard let source else {
            print(try device.clockSource()?.rawValue ?? "unknown")
            return
        }

        // CoreAudio로 바꿔야 macOS가 표시하는 클럭과 장치의 값이 어긋나지 않습니다.
        guard let control = try AudioHardwareDevice.find(vendorID: ID14.vendorID, productID: ID14.productID)?
            .clockSourceControl
        else { throw NotConnected() }

        let label = source == .internal ? "Internal" : "Optical"
        guard let item = try control.availableItems.first(where: { try control.selectorItemName(fromID: $0).contains(label) })
        else { throw ValidationError("CoreAudio에서 \(label) 클럭 소스를 찾지 못했습니다") }
        try control.setSelectedItems([item])
    }
}
