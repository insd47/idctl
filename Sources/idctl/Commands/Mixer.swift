import ArgumentParser

struct Mixer: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "믹서에서 소리가 나가는 send를 표시하거나, send 하나의 게인을 바꿉니다.",
        discussion: "게인은 dB 단위이며, off는 send를 끕니다. 예: idctl mixer digi1 main-left -6"
    )

    @Argument(help: "입력 채널")
    var input: ID14.MixerInput?

    @Argument(help: "출력 버스")
    var output: ID14.MixerOutput?

    // 음수 게인(-6)이 옵션으로 해석되지 않도록, 남은 인자를 그대로 받습니다.
    @Argument(parsing: .allUnrecognized, help: "게인(dB) 또는 off")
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
            let range = try device.mixerGainRange().map { "\(Int($0.lowerBound))~\(Int($0.upperBound))" } ?? "장치 범위"
            throw ValidationError("게인은 \(range) dB 사이의 숫자나 off여야 합니다")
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
