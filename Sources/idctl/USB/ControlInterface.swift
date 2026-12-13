import Foundation
import IOKit
import IOUSBHost

final class ControlInterface {
    enum Request: UInt8 {
        case current = 0x01
        case range = 0x02
    }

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

    func get(
        _ request: Request = .current, entity: UInt8, selector: UInt8, channel: UInt8 = 0, length: Int
    ) throws -> [UInt8] {
        let data = NSMutableData(length: length)!
        let transferred = try send(
            requestType: 0xA1, request: request, entity: entity, selector: selector, channel: channel, data: data
        )
        return [UInt8](data as Data).prefix(transferred).map { $0 }
    }

    func set(entity: UInt8, selector: UInt8, channel: UInt8 = 0, data: [UInt8]) throws {
        try send(
            requestType: 0x21, request: .current, entity: entity, selector: selector, channel: channel,
            data: NSMutableData(bytes: data, length: data.count)
        )
    }

    // 케이블을 뽑았다 꽂은 것처럼 장치를 다시 연결시킵니다. 장치는 분리됐다가 다시 나타납니다.
    func reset() throws {
        let device = try open()
        defer { device.destroy() }
        try device.reset()
    }

    @discardableResult
    private func send(
        requestType: UInt8, request: Request, entity: UInt8, selector: UInt8, channel: UInt8, data: NSMutableData
    ) throws -> Int {
        let device = try open()
        defer { device.destroy() }

        let request = IOUSBDeviceRequest(
            bmRequestType: requestType,
            bRequest: request.rawValue,
            wValue: UInt16(selector) << 8 | UInt16(channel),
            wIndex: UInt16(entity) << 8,  // 하위 바이트는 인터페이스 번호 0
            wLength: UInt16(data.length)
        )
        var transferred = 0
        try device.__send(request, data: data, bytesTransferred: &transferred, completionTimeout: 0.5)
        return transferred
    }

    // macOS는 USB 장치를 한 프로세스만 열 수 있게 하므로, 요청마다 열고 닫아서 다른 idctl 프로세스와 나눠 씁니다.
    // 다른 프로세스가 요청하는 순간과 겹치면 열기가 실패하므로 잠시 뒤 다시 시도합니다.
    private func open() throws -> IOUSBHostDevice {
        let exclusiveAccess = Int(Int32(bitPattern: 0xE000_02C5))  // kIOReturnExclusiveAccess
        var attempt = 1
        while true {
            do {
                return try IOUSBHostDevice(__ioService: service, options: [], queue: nil, interestHandler: nil)
            } catch let error as NSError where error.code == exclusiveAccess && attempt < 20 {
                attempt += 1
                Thread.sleep(forTimeInterval: 0.01)
            }
        }
    }
}
