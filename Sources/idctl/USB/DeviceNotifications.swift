import Foundation
import IOKit

// 장치가 연결되거나 분리될 때 `onChange(true/false)`를 부릅니다. 이미 연결된 장치도 시작할 때 한 번 알립니다.
final class DeviceNotifications {
    private let port: IONotificationPortRef
    private var iterators: [io_iterator_t] = []
    fileprivate let onChange: (Bool) -> Void

    init(vendorID: Int, productID: Int, runLoop: CFRunLoop, onChange: @escaping (Bool) -> Void) {
        port = IONotificationPortCreate(kIOMainPortDefault)
        self.onChange = onChange
        CFRunLoopAddSource(runLoop, IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .defaultMode)

        let context = Unmanaged.passUnretained(self).toOpaque()
        for (type, callback) in [(kIOFirstMatchNotification, attached), (kIOTerminatedNotification, detached)] {
            let matching = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
            matching["idVendor"] = vendorID
            matching["idProduct"] = productID

            var iterator: io_iterator_t = 0
            IOServiceAddMatchingNotification(port, type, matching, callback, context, &iterator)
            iterators.append(iterator)
            callback(context, iterator)  // 알림을 받으려면 처음 돌려받은 목록을 비워야 합니다.
        }
    }

    deinit {
        iterators.forEach { IOObjectRelease($0) }
        IONotificationPortDestroy(port)
    }
}

private let attached: IOServiceMatchingCallback = { context, iterator in
    guard drain(iterator) else { return }
    Unmanaged<DeviceNotifications>.fromOpaque(context!).takeUnretainedValue().onChange(true)
}

private let detached: IOServiceMatchingCallback = { context, iterator in
    guard drain(iterator) else { return }
    Unmanaged<DeviceNotifications>.fromOpaque(context!).takeUnretainedValue().onChange(false)
}

private func drain(_ iterator: io_iterator_t) -> Bool {
    var found = false
    while case let service = IOIteratorNext(iterator), service != 0 {
        IOObjectRelease(service)
        found = true
    }
    return found
}
