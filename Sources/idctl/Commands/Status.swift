import ArgumentParser
import CoreAudio

struct Status: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show the sample rate, clock, optical input, monitor volume and main mix."
    )

    func run() throws {
        let device = try ID14.connect()
        let audio = try? AudioHardwareDevice.find(vendorID: ID14.vendorID, productID: ID14.productID)

        print(row("sample-rate", (try? audio?.actualSampleRate).map { "\(Int($0)) Hz" } ?? "unknown"))
        print(row("clock", try device.clockSource()?.rawValue ?? "unknown"))

        let mode = try device.opticalInputMode()?.rawValue ?? "unknown"
        let lock = try device.opticalClockIsValid() ? "locked" : "no signal"
        print(row("optical-mode", "\(mode), \(lock)"))
        print(row("volume", try device.monitorVolume().map { "\($0.formatted()) dB" } ?? "unknown"))

        let sends = try audibleSends(of: device, to: [.mainLeft, .mainRight])
        print(row("main mix", sends.first ?? "silent"))
        for send in sends.dropFirst() { print(row("", send)) }
    }

    private func row(_ label: String, _ value: String) -> String {
        label.padding(toLength: 14, withPad: " ", startingAt: 0) + value
    }
}
