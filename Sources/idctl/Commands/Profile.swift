import ArgumentParser
import Foundation

// 장치를 다시 연결하면 공장 초기값으로 돌아가는 설정입니다. 클럭은 광 신호에 따라 바뀌므로 담지 않습니다.
struct Profile: Codable {
    struct Send: Codable {
        let input: ID14.MixerInput
        let output: ID14.MixerOutput
        let gainDB: Double
    }

    let opticalMode: ID14.OpticalMode
    // 목록에 없는 send는 꺼집니다.
    let sends: [Send]
}

struct Save: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Save the current optical input mode and mixer to a profile file."
    )

    @Argument(help: "Path of the JSON file to write")
    var path: String

    func run() throws {
        let device = try ID14.connect()
        guard let mode = try device.opticalInputMode() else {
            throw ValidationError("Could not read the optical input mode")
        }

        var sends: [Profile.Send] = []
        for input in ID14.MixerInput.allCases {
            for output in ID14.MixerOutput.allCases {
                guard let gain = try device.mixerGain(from: input, to: output), gain.isFinite else { continue }
                sends.append(.init(input: input, output: output, gainDB: gain))
            }
        }

        let url = URL(fileURLWithPath: path)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(Profile(opticalMode: mode, sends: sends)).write(to: url)
    }
}

struct Apply: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Apply the optical input mode and mixer from a profile file to the device."
    )

    @Argument(help: "Path of the JSON file to apply")
    var path: String

    func run() throws {
        let profile = try JSONDecoder().decode(Profile.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        let device = try ID14.connect()

        try device.setOpticalInputMode(profile.opticalMode)
        for input in ID14.MixerInput.allCases {
            for output in ID14.MixerOutput.allCases {
                let send = profile.sends.first { $0.input == input && $0.output == output }
                try device.setMixerGain(send?.gainDB ?? -.infinity, from: input, to: output)
            }
        }
    }
}

extension ID14.OpticalMode: Codable {}
extension ID14.MixerInput: Codable {}
extension ID14.MixerOutput: Codable {}
