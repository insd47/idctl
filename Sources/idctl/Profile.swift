import CoreAudio
import Foundation

// 장치를 다시 연결하면 공장 초기값으로 돌아가는 설정과, 클럭을 고르는 방식입니다.
struct Profile: Codable {
    enum ClockMode: String, Codable, CaseIterable {
        case auto
        case `internal`
        case optical

        var fixedSource: ID14.ClockSource? {
            switch self {
            case .auto: nil
            case .internal: .internal
            case .optical: .optical
            }
        }
    }

    struct Send: Codable {
        let input: ID14.MixerInput
        let output: ID14.MixerOutput
        let gainDB: Double
    }

    // 없으면 클럭을 건드리지 않습니다.
    var clock: ClockMode?
    // 없으면 샘플레이트를 건드리지 않습니다. 다시 연결한 장치는 44100Hz로 시작합니다.
    var sampleRateHz: Int?
    var opticalMode: ID14.OpticalMode
    // 목록에 없는 send는 꺼집니다.
    var sends: [Send]

    static let defaultURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/idctl/default.json")

    static func load(from url: URL) throws -> Profile {
        try JSONDecoder().decode(Profile.self, from: Data(contentsOf: url))
    }

    // 장치는 클럭 모드를 모르므로, 읽은 프로필에는 클럭이 없습니다.
    static func read(from device: ID14) throws -> Profile {
        guard let mode = try device.opticalInputMode() else {
            throw Failure(description: "Could not read the optical input mode")
        }

        var sends: [Send] = []
        for input in ID14.MixerInput.allCases {
            for output in ID14.MixerOutput.allCases {
                guard let gain = try device.mixerGain(from: input, to: output), gain.isFinite else { continue }
                sends.append(Send(input: input, output: output, gainDB: gain))
            }
        }
        let sampleRate = try AudioHardwareDevice.find(vendorID: ID14.vendorID, productID: ID14.productID)?.nominalSampleRate
        return Profile(clock: nil, sampleRateHz: sampleRate.map { Int($0) }, opticalMode: mode, sends: sends)
    }

    func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    // auto 클럭은 idctl daemon이 광 신호를 보며 고르므로 여기서는 고정된 클럭만 적용합니다.
    func apply(to device: ID14) throws {
        if let sampleRateHz {
            // 장치가 막 연결되었으면 CoreAudio가 아직 장치를 모를 수 있습니다. 호출하는 쪽이 다시 시도합니다.
            guard let audio = try AudioHardwareDevice.find(vendorID: ID14.vendorID, productID: ID14.productID) else {
                throw Failure(description: "CoreAudio does not list the iD14 yet")
            }
            if try audio.nominalSampleRate != Double(sampleRateHz) {
                try audio.setNominalSampleRate(Double(sampleRateHz))
            }
        }
        try device.setOpticalInputMode(opticalMode)
        for input in ID14.MixerInput.allCases {
            for output in ID14.MixerOutput.allCases {
                let send = sends.first { $0.input == input && $0.output == output }
                try device.setMixerGain(send?.gainDB ?? -.infinity, from: input, to: output)
            }
        }
        if let source = clock?.fixedSource {
            try device.selectClock(source)
        }
    }
}

extension ID14.OpticalMode: Codable {}
extension ID14.MixerInput: Codable {}
extension ID14.MixerOutput: Codable {}
