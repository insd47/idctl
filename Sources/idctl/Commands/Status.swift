import ArgumentParser
import CoreAudio

struct Status: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "샘플레이트, 클럭, 광 입력, 메인 믹스 상태를 표시합니다."
    )

    func run() throws {
        let device = try ID14.connect()
        let audio = try? AudioHardwareDevice.find(vendorID: ID14.vendorID, productID: ID14.productID)

        print(row("sample-rate", (try? audio?.actualSampleRate).map { "\(Int($0)) Hz" } ?? "unknown"))
        print(row("clock", try device.clockSource()?.rawValue ?? "unknown"))

        let mode = try device.opticalInputMode()?.rawValue ?? "unknown"
        let lock = try device.opticalClockIsValid() ? "locked" : "no signal"
        print(row("optical-mode", "\(mode), \(lock)"))

        let sends = try audibleSends(of: device, to: [.mainLeft, .mainRight])
        print(row("main mix", sends.first ?? "silent"))
        for send in sends.dropFirst() { print(row("", send)) }
    }

    private func row(_ label: String, _ value: String) -> String {
        label.padding(toLength: 14, withPad: " ", startingAt: 0) + value
    }
}
