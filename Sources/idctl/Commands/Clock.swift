import ArgumentParser
import CoreAudio

struct Clock: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show or set the clock source."
    )

    @Argument(help: "Clock source to set. Omit to show the current one.")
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
        else { throw ValidationError("CoreAudio reports no \(label) clock source") }
        try control.setSelectedItems([item])
    }
}
