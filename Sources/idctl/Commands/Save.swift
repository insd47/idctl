import ArgumentParser
import Foundation

struct Save: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Save the current optical input mode and mixer to a profile file."
    )

    @Argument(help: "Path of the JSON file to write", transform: { URL(fileURLWithPath: $0) })
    var path: URL = Profile.defaultURL

    func run() throws {
        var profile = try Profile.read(from: ID14.connect())

        // 장치는 클럭 모드를 모르므로, 기존 프로필에 있던 클럭 모드를 이어서 저장합니다.
        profile.clock = (try? Profile.load(from: path))?.clock
        try profile.write(to: path)
    }
}
