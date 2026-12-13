import ArgumentParser
import Foundation

struct Watch: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Print one JSON line whenever the connection, optical signal, clock or monitor volume changes.",
        discussion: """
            The device sends no notifications for the optical signal, so it is polled. On connection, the current state is printed first.
            Example output: {"event":"attached"} {"event":"optical","locked":true} {"event":"clock","source":"internal"} {"event":"detached"}
            """
    )

    @Option(help: "Seconds between reads of the optical signal and clock")
    var interval: Double = 0.25

    func run() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let emit = { (event: Event) in print(String(decoding: try! encoder.encode(event), as: UTF8.self)) }

        var locked: Bool?
        var clock: ID14.ClockSource?
        var volume: Double?
        let monitor = MainActor.assumeIsolated {
            DeviceMonitor(interval: interval) { update in
                switch update {
                case .attached:
                    locked = nil
                    clock = nil
                    volume = nil
                    emit(Event(event: "attached"))
                case .detached:
                    emit(Event(event: "detached"))
                case let .polled(_, opticalLocked, source, db):
                    if let opticalLocked, opticalLocked != locked {
                        locked = opticalLocked
                        emit(Event(event: "optical", locked: opticalLocked))
                    }
                    if let source, source != clock {
                        clock = source
                        emit(Event(event: "clock", source: source.rawValue))
                    }
                    if let db, db != volume {
                        volume = db
                        emit(Event(event: "volume", db: db))
                    }
                }
            }
        }
        withExtendedLifetime(monitor) { CFRunLoopRun() }
    }
}

private struct Event: Encodable {
    let event: String
    var locked: Bool?
    var source: String?
    var db: Double?
}
