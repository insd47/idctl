import ArgumentParser

struct OpticalMode: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show or set the optical input mode (ADAT or S/PDIF)."
    )

    @Argument(help: "Optical input mode to set. Omit to show the current one.")
    var mode: ID14.OpticalMode?

    func run() throws {
        let device = try ID14.connect()
        guard let mode else {
            print(try device.opticalInputMode()?.rawValue ?? "unknown")
            return
        }
        try device.setOpticalInputMode(mode)
    }
}
