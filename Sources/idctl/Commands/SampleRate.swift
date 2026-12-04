import ArgumentParser
import CoreAudio

struct SampleRate: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show or set the sample rate."
    )

    @Argument(help: "Sample rate to set, in Hz. Omit to show the current one.")
    var hz: Int?

    func run() throws {
        guard let audio = try AudioHardwareDevice.find(vendorID: ID14.vendorID, productID: ID14.productID) else {
            throw NotConnected()
        }
        guard let hz else {
            print(Int(try audio.actualSampleRate))
            return
        }

        let available = try audio.availableNominalSampleRates.map { Int($0.mMinimum) }
        guard available.contains(hz) else {
            throw ValidationError("Sample rate must be one of \(available.map(String.init).joined(separator: ", "))")
        }
        try audio.setNominalSampleRate(Double(hz))
    }
}
