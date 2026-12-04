import ArgumentParser

struct Mixer: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show the mixer sends that are on, or set the gain of one send.",
        discussion: "Gain is in dB, and off turns the send off. Example: idctl mixer digi1 main-left -6"
    )

    @Argument(help: "Input channel")
    var input: ID14.MixerInput?

    @Argument(help: "Output bus")
    var output: ID14.MixerOutput?

    // 음수 게인(-6)이 옵션으로 해석되지 않도록, 남은 인자를 그대로 받습니다.
    @Argument(parsing: .allUnrecognized, help: "Gain in dB, or off")
    var gain: [String] = []

    func run() throws {
        let device = try ID14.connect()
        guard let input, let output, let gain = gain.first else {
            for send in try audibleSends(of: device) { print(send) }
            return
        }

        let decibels: Double
        if gain == "off" {
            decibels = -.infinity
        } else if let value = Double(gain), let range = try device.mixerGainRange(), range.contains(value) {
            decibels = value
        } else {
            let range = try device.mixerGainRange().map { "\(Int($0.lowerBound)) to \(Int($0.upperBound))" } ?? "the device range"
            throw ValidationError("Gain must be a number within \(range) dB, or off")
        }
        try device.setMixerGain(decibels, from: input, to: output)
    }
}

func audibleSends(of device: ID14, to outputs: [ID14.MixerOutput] = ID14.MixerOutput.allCases) throws -> [String] {
    var sends: [String] = []
    for input in ID14.MixerInput.allCases {
        for output in outputs {
            guard let gain = try device.mixerGain(from: input, to: output), gain.isFinite else { continue }
            sends.append("\(input.rawValue) → \(output.rawValue) \(gain.formatted()) dB")
        }
    }
    return sends
}
