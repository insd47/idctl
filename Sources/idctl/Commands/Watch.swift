import ArgumentParser
import Foundation

struct Watch: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "장치 연결, 광 신호, 클럭이 바뀔 때마다 JSON 한 줄을 출력합니다.",
        discussion: """
            광 신호 상태는 장치가 알림을 보내지 않아서 주기적으로 읽습니다. 장치를 연결하면 현재 상태를 먼저 출력합니다.
            출력 예: {"event":"attached"} {"event":"optical","locked":true} {"event":"clock","source":"internal"} {"event":"detached"}
            """
    )

    @Option(help: "광 신호와 클럭을 읽는 간격(초)")
    var interval: Double = 0.5

    func run() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        let watcher = MainActor.assumeIsolated {
            Watcher(interval: interval) { event in
                print(String(decoding: try! encoder.encode(event), as: UTF8.self))
            }
        }
        withExtendedLifetime(watcher) { CFRunLoopRun() }
    }
}

struct Event: Encodable {
    let event: String
    var locked: Bool?
    var source: String?
}

@MainActor
private final class Watcher {
    private let onEvent: (Event) -> Void
    private var notifications: DeviceNotifications?
    private var timer: Timer?
    private var device: ID14?
    private var locked: Bool?
    private var clock: ID14.ClockSource?

    init(interval: Double, onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
        notifications = DeviceNotifications(vendorID: ID14.vendorID, productID: ID14.productID, runLoop: CFRunLoopGetMain()) {
            [unowned self] isAttached in
            MainActor.assumeIsolated { isAttached ? self.attach() : self.detach() }
        }

        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [unowned self] _ in
            MainActor.assumeIsolated { self.poll() }
        }
    }

    private func attach() {
        device = try? ID14.connect()
        locked = nil
        clock = nil
        onEvent(Event(event: "attached"))
        poll()
    }

    private func detach() {
        device = nil
        onEvent(Event(event: "detached"))
    }

    // 장치가 막 연결되었거나 분리되는 중이면 읽기가 실패할 수 있습니다. 다음 주기에 다시 읽습니다.
    private func poll() {
        guard let device else { return }

        if let value = try? device.opticalClockIsValid(), value != locked {
            locked = value
            onEvent(Event(event: "optical", locked: value))
        }
        if let value = try? device.clockSource(), value != clock {
            clock = value
            onEvent(Event(event: "clock", source: value.rawValue))
        }
    }
}
