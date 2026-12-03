import ArgumentParser

struct Status: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "샘플레이트, 클럭, 광 입력, 메인 믹스 상태를 표시합니다."
    )

    func run() throws {
        guard let control = ControlInterface(vendorID: ID14.vendorID, productID: ID14.productID) else {
            throw NotConnected()
        }
        let device = ID14(control: control)
        let audio = AudioDevice.find(named: "iD14")

        let sampleRate = audio?.sampleRateHz.map { "\(Int($0)) Hz" }
        print(row("Sample rate", sampleRate ?? "unavailable"))
        print(row("Clock", audio?.clockSourceName ?? "unavailable"))

        let mode = switch try device.opticalInputMode() {
        case .adat: "ADAT"
        case .spdif: "S/PDIF"
        case nil: "unknown mode"
        }
        let lock = try device.opticalClockIsValid() ? "locked" : "no signal"
        print(row("Optical input", "\(mode), \(lock)"))

        var sends: [String] = []
        for input in ID14.MixerInput.allCases {
            for (output, side) in [(ID14.MixerOutput.mainLeft, "L"), (.mainRight, "R")] {
                guard let gain = try device.mixerGain(from: input, to: output), gain.isFinite else { continue }
                sends.append("\(input.label) → \(side) \(gain.formatted(.number.precision(.fractionLength(1)))) dB")
            }
        }
        print(row("Main mix", sends.first ?? "silent"))
        for send in sends.dropFirst() { print(row("", send)) }
    }

    private func row(_ label: String, _ value: String) -> String {
        label.padding(toLength: 15, withPad: " ", startingAt: 0) + value
    }
}

private struct NotConnected: Error, CustomStringConvertible {
    let description = "Audient iD14 MkII가 연결되어 있지 않습니다"
}

private extension ID14.MixerInput {
    var label: String {
        switch self {
        case .mic1: "Mic 1"
        case .mic2: "Mic 2"
        case .daw1: "DAW 1"
        case .daw2: "DAW 2"
        case .daw3: "DAW 3"
        case .daw4: "DAW 4"
        case .daw5: "DAW 5"
        case .daw6: "DAW 6"
        default: "Digi \(rawValue - ID14.MixerInput.digi1.rawValue + 1)"
        }
    }
}
