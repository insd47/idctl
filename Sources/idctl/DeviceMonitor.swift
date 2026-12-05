import Foundation

// 장치 연결과 분리는 IOKit 알림으로 받고, 광 신호와 클럭은 장치가 알려주지 않으므로 주기적으로 읽습니다.
@MainActor
final class DeviceMonitor {
    enum Update {
        case attached(ID14)
        case detached
        // 장치가 막 연결되었거나 분리되는 중이면 읽기가 실패할 수 있어서, 읽지 못한 값은 nil입니다.
        case polled(ID14, opticalLocked: Bool?, clock: ID14.ClockSource?)
    }

    private let onUpdate: (Update) -> Void
    private var notifications: DeviceNotifications?
    private var timer: Timer?
    private var device: ID14?

    init(interval: Double, onUpdate: @escaping (Update) -> Void) {
        self.onUpdate = onUpdate
        notifications = DeviceNotifications(vendorID: ID14.vendorID, productID: ID14.productID, runLoop: CFRunLoopGetMain()) {
            [unowned self] isAttached in
            MainActor.assumeIsolated { isAttached ? self.attach() : self.detach() }
        }

        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [unowned self] _ in
            MainActor.assumeIsolated { self.poll() }
        }
    }

    private func attach() {
        guard let device = try? ID14.connect() else { return }
        self.device = device
        onUpdate(.attached(device))
        poll()
    }

    private func detach() {
        device = nil
        onUpdate(.detached)
    }

    private func poll() {
        guard let device else { return }
        onUpdate(.polled(device, opticalLocked: try? device.opticalClockIsValid(), clock: try? device.clockSource()))
    }
}
