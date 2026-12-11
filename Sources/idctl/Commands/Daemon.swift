import ArgumentParser
import Foundation

struct Daemon: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Keep the device in line with the profile while running.",
        discussion: """
            Applies the profile whenever the device connects. When the clock mode is auto, switches the clock to optical \
            once the optical signal has been locked for 2 s, and back to internal once it has been lost for 1 s. \
            Runs in the foreground; `idctl service install` runs it at login.
            """
    )

    @Option(help: "Seconds between reads of the optical signal and clock")
    var interval: Double = 0.25

    @Option(help: "Profile to apply and follow", transform: { URL(fileURLWithPath: $0) })
    var profile: URL = Profile.defaultURL

    func run() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let keeper = MainActor.assumeIsolated { Keeper(profileURL: profile, interval: interval) }

        // 클럭이 Optical로 남으면 광 신호가 없을 때 Mac 소리가 나지 않으므로, 종료할 때 Internal로 되돌립니다.
        var stops: [DispatchSourceSignal] = []
        for signalNumber in [SIGTERM, SIGINT] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated { keeper.stop() }
                Foundation.exit(0)
            }
            source.resume()
            stops.append(source)
        }
        withExtendedLifetime((keeper, stops)) { CFRunLoopRun() }
    }
}

@MainActor
private final class Keeper {
    // 신호가 잠깐 들어왔다 끊기는 경우(HDMI 분배기 입력 전환 등)에는 반응하지 않도록, 신호가 유지된 시간을 봅니다.
    private let lockDelay: TimeInterval = 2
    private let lossDelay: TimeInterval = 1
    // Optical로 바꾼 직후 신호가 약 3초 동안 끊겼던 측정이 있어서, 그동안의 끊김은 무시합니다.
    private let holdAfterSwitch: TimeInterval = 5

    private let profileURL: URL
    private var profile: Profile?
    private var profileWatch: DispatchSourceFileSystemObject?
    private var monitor: DeviceMonitor?
    private var device: ID14?
    private var clock: ID14.ClockSource?
    private var locked: Bool?
    private var lockedSince = Date.distantPast
    private var holdUntil = Date.distantPast
    // 연결 직후에는 장치나 CoreAudio가 아직 준비되지 않아 적용이 실패할 수 있어서, 성공할 때까지 다시 시도합니다.
    private let restoreRetryDelay: TimeInterval = 2
    private var restoreRetryAt: Date?

    init(profileURL: URL, interval: Double) {
        self.profileURL = profileURL
        loadProfile()
        watchProfile()
        monitor = DeviceMonitor(interval: interval) { [unowned self] update in self.handle(update) }
    }

    func stop() {
        guard profile?.clock == .auto, clock == .optical, let device else { return }
        try? device.selectClock(.internal)
        log("stopped; clock set to internal")
    }

    private func handle(_ update: DeviceMonitor.Update) {
        switch update {
        case let .attached(device):
            self.device = device
            clock = nil
            locked = nil
            log("attached")
            restore(device)
        case .detached:
            device = nil
            restoreRetryAt = nil
            log("detached")
        case let .polled(device, opticalLocked, source):
            if let restoreRetryAt, Date() >= restoreRetryAt {
                restore(device)
            }
            if let source { clock = source }
            if let opticalLocked, opticalLocked != locked {
                locked = opticalLocked
                lockedSince = Date()
            }
            followSignal(device)
        }
    }

    private func restore(_ device: ID14) {
        guard let profile else {
            log("no profile at \(profileURL.path); nothing to restore")
            return
        }
        do {
            try profile.apply(to: device)
            log(restoreRetryAt == nil ? "applied \(profileURL.path)" : "applied \(profileURL.path) after retrying")
            restoreRetryAt = nil
        } catch {
            // 장치가 계속 응답하지 않으면 2초마다 실패하므로, 처음 실패만 기록합니다.
            if restoreRetryAt == nil {
                log("could not apply the profile, retrying every \(Int(restoreRetryDelay)) s: \(error)")
            }
            restoreRetryAt = Date().addingTimeInterval(restoreRetryDelay)
        }
    }

    private func followSignal(_ device: ID14) {
        guard profile?.clock == .auto, let locked, let clock else { return }

        let now = Date()
        let held = now.timeIntervalSince(lockedSince)
        if clock == .internal, locked, held >= lockDelay {
            select(.optical, on: device)
            holdUntil = now.addingTimeInterval(holdAfterSwitch)
        } else if clock == .optical, !locked, held >= lossDelay, now >= holdUntil {
            select(.internal, on: device)
        }
    }

    private func select(_ source: ID14.ClockSource, on device: ID14) {
        do {
            try device.selectClock(source)
            clock = source
            log("clock: \(source.rawValue)")
        } catch {
            log("could not switch the clock to \(source.rawValue): \(error)")
        }
    }

    // `idctl clock`과 `idctl save`가 프로필을 바꾸면 바로 반영합니다. 원자적 쓰기는 파일을 교체하므로 폴더를 지켜봅니다.
    private func watchProfile() {
        let folder = profileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else {
            log("could not watch \(folder.path); profile changes need a restart")
            return
        }

        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [unowned self] in MainActor.assumeIsolated { self.loadProfile() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        profileWatch = source
    }

    private func loadProfile() {
        let loaded = try? Profile.load(from: profileURL)
        if loaded?.clock != profile?.clock {
            log("clock mode: \(loaded?.clock?.rawValue ?? "unset")")
        }
        profile = loaded
    }

    private func log(_ message: String) {
        print("[\(Date().formatted(.iso8601))] \(message)")
    }
}
