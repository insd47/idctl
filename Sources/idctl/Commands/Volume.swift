import ArgumentParser

struct Volume: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show or set the monitor volume that the front knob controls.",
        discussion: "Volume is in dB, from -128 to 0. Example: idctl volume -30"
    )

    // 음수 볼륨(-30)이 옵션으로 해석되지 않도록, 남은 인자를 그대로 받습니다.
    @Argument(parsing: .allUnrecognized, help: "Volume to set, in dB. Omit to show the current one.")
    var volume: [String] = []

    func run() throws {
        let device = try ID14.connect()
        guard let volume = volume.first else {
            print(try device.monitorVolume().map { "\($0.formatted()) dB" } ?? "unknown")
            return
        }

        // 장치가 범위를 보고하지 않으므로, monix가 이 제어에 쓰는 0x8000~0xFFFF(-128~0dB)만 받습니다.
        guard let decibels = Double(volume), (-128...0).contains(decibels) else {
            throw ValidationError("Volume must be a number from -128 to 0 dB")
        }
        try device.setMonitorVolume(decibels)
    }
}
