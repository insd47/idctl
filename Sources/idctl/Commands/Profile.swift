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
        abstract: "현재 광 입력 모드와 믹서 설정을 프로필 파일로 저장합니다."
    )

    @Argument(help: "저장할 JSON 파일 경로")
    var path: String

    func run() throws {
        let device = try ID14.connect()
        guard let mode = try device.opticalInputMode() else {
            throw ValidationError("광 입력 모드를 읽지 못했습니다")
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
        abstract: "프로필 파일의 광 입력 모드와 믹서 설정을 장치에 적용합니다."
    )

    @Argument(help: "적용할 JSON 파일 경로")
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
