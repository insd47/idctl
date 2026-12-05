import ArgumentParser
import Foundation

struct Apply: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Apply the optical input mode, mixer and fixed clock from a profile file to the device."
    )

    @Argument(help: "Path of the JSON file to apply", transform: { URL(fileURLWithPath: $0) })
    var path: URL = Profile.defaultURL

    func run() throws {
        let profile = try Profile.load(from: path)
        try profile.apply(to: ID14.connect())
    }
}
