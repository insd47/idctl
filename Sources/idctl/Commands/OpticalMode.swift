import ArgumentParser

struct OpticalMode: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "광 입력 모드(ADAT, S/PDIF)를 표시하거나 바꿉니다."
    )

    @Argument(help: "바꿀 광 입력 모드. 생략하면 현재 값을 표시합니다.")
    var mode: ID14.OpticalMode?

    func run() throws {
        let device = try ID14.connect()
        guard let mode else {
            print(try device.opticalInputMode()?.rawValue ?? "unknown")
            return
        }
        try device.setOpticalInputMode(mode)
    }
}
