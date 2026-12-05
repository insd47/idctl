import ArgumentParser
import Foundation

struct Clock: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show or set the clock mode.",
        discussion: """
            internal and optical set the clock right away. auto lets `idctl daemon` switch to optical while the optical \
            input carries a signal and back to internal when it is lost. The mode is stored in the profile.
            """
    )

    @Argument(help: "Clock mode to set. Omit to show the mode and the current clock.")
    var mode: Profile.ClockMode?

    @Option(help: "Profile that stores the clock mode", transform: { URL(fileURLWithPath: $0) })
    var profile: URL = Profile.defaultURL

    func run() throws {
        let device = try ID14.connect()
        let stored = try? Profile.load(from: profile)

        guard let mode else {
            let current = try device.clockSource()?.rawValue ?? "unknown"
            print(stored?.clock.map { "\($0.rawValue) (\(current))" } ?? current)
            return
        }

        if let source = mode.fixedSource {
            try device.selectClock(source)
        }
        if var stored {
            stored.clock = mode
            try stored.write(to: profile)
        } else if mode == .auto {
            throw ValidationError("auto is stored in the profile, but \(profile.path) does not exist. Run `idctl save` first.")
        }
    }
}
