import ArgumentParser
import CoreAudio

struct SampleRate: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "샘플레이트를 표시하거나 바꿉니다."
    )

    @Argument(help: "바꿀 샘플레이트(Hz). 생략하면 현재 값을 표시합니다.")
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
            throw ValidationError("샘플레이트는 \(available.map(String.init).joined(separator: ", ")) 중 하나여야 합니다")
        }
        try audio.setNominalSampleRate(Double(hz))
    }
}
