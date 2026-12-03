import Foundation
import IOKit
import IOUSBHost

final class ControlInterface {
    private let service: io_service_t

    init?(vendorID: Int, productID: Int) {
        let matching = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
        matching["idVendor"] = vendorID
        matching["idProduct"] = productID

        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        self.service = service
    }

    deinit {
        IOObjectRelease(service)
    }

    func get(entity: UInt8, selector: UInt8, channel: UInt8 = 0, length: Int) throws -> [UInt8] {
        let data = NSMutableData(length: length)!
        let transferred = try send(
            requestType: 0xA1, entity: entity, selector: selector, channel: channel, data: data
        )
        return [UInt8](data as Data).prefix(transferred).map { $0 }
    }

    func set(entity: UInt8, selector: UInt8, channel: UInt8 = 0, data: [UInt8]) throws {
        try send(
            requestType: 0x21, entity: entity, selector: selector, channel: channel,
            data: NSMutableData(bytes: data, length: data.count)
        )
    }

    @discardableResult
    private func send(
        requestType: UInt8, entity: UInt8, selector: UInt8, channel: UInt8, data: NSMutableData
    ) throws -> Int {
        // macOS는 USB 장치를 한 프로세스만 열 수 있게 하므로, 다른 idctl 프로세스와 나눠 쓸 수 있도록 요청마다 열고 닫습니다.
        let device = try IOUSBHostDevice(__ioService: service, options: [], queue: nil, interestHandler: nil)
        defer { device.destroy() }

        let request = IOUSBDeviceRequest(
            bmRequestType: requestType,
            bRequest: 0x01,  // CUR
            wValue: UInt16(selector) << 8 | UInt16(channel),
            wIndex: UInt16(entity) << 8,  // 하위 바이트는 인터페이스 번호 0
            wLength: UInt16(data.length)
        )
        var transferred = 0
        try device.__send(request, data: data, bytesTransferred: &transferred, completionTimeout: 0.5)
        return transferred
    }
}
