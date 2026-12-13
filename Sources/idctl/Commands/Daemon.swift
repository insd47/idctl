import ArgumentParser
import CoreAudio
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
    private var restoredSinceAttach = false

    // 적용이 성공해도 CoreAudio가 장치를 다시 만들면서 샘플레이트가 44.1kHz로 돌아간 적이 있어서, 잠시 뒤 다시 확인합니다.
    private let sampleRateCheckDelay: TimeInterval = 5
    private var sampleRateCheckAt: Date?
    private var sampleRateChecks = 0

    // 다시 연결된 장치가 USB 제어 요청에 응답하지 않으면 USB 리셋으로 다시 연결시킵니다. 리셋이 반복되지 않도록 간격을 둡니다.
    private let unresponsiveLimit: TimeInterval = 4
    private let resetInterval: TimeInterval = 60
    private var unresponsiveSince: Date?
    private var lastReset = Date.distantPast
    // Audient iD 앱처럼 다른 프로그램이 장치를 붙잡고 있으면 리셋도 실패하므로, 연결마다 한 번만 기록합니다.
    private var resetFailureLogged = false

    // 장치는 다시 연결되면 볼륨을 끈 상태로 시작하므로, 마지막 볼륨을 기억했다가 되돌립니다.
    private let volumeKey = "lastMonitorVolumeDB"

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
            restoredSinceAttach = false
            unresponsiveSince = nil
            resetFailureLogged = false
            log("attached")
            restore(device)
        case .detached:
            device = nil
            restoreRetryAt = nil
            restoredSinceAttach = false
            sampleRateCheckAt = nil
            log("detached")
        case let .polled(device, opticalLocked, source, volume):
            checkResponse(device, answered: opticalLocked != nil || source != nil || volume != nil)
            if let restoreRetryAt, Date() >= restoreRetryAt {
                restore(device)
            }
            if let sampleRateCheckAt, Date() >= sampleRateCheckAt {
                checkSampleRate()
            }
            // 복원하기 전에는 장치가 공장 초기값(볼륨 꺼짐)이므로 기억하지 않습니다.
            if restoredSinceAttach, let volume, volume != UserDefaults.standard.object(forKey: volumeKey) as? Double {
                UserDefaults.standard.set(volume, forKey: volumeKey)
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
            restoredSinceAttach = true
            sampleRateChecks = 0
            sampleRateCheckAt = Date().addingTimeInterval(sampleRateCheckDelay)
            restoreVolume(device)
        } catch {
            // 장치가 계속 응답하지 않으면 2초마다 실패하므로, 처음 실패만 기록합니다.
            if restoreRetryAt == nil {
                log("could not apply the profile, retrying every \(Int(restoreRetryDelay)) s: \(error)")
            }
            restoreRetryAt = Date().addingTimeInterval(restoreRetryDelay)
        }
    }

    private func restoreVolume(_ device: ID14) {
        guard let remembered = UserDefaults.standard.object(forKey: volumeKey) as? Double, remembered > -128,
              let current = try? device.monitorVolume(), current <= -128
        else { return }
        do {
            try device.setMonitorVolume(remembered)
            log("volume restored to \(remembered.formatted()) dB")
        } catch {
            log("could not restore the volume: \(error)")
        }
    }

    private func checkSampleRate() {
        sampleRateCheckAt = nil
        guard let wanted = profile?.sampleRateHz,
              let audio = try? AudioHardwareDevice.find(vendorID: ID14.vendorID, productID: ID14.productID),
              let rate = try? audio.nominalSampleRate, Int(rate) != wanted
        else { return }

        do {
            try audio.setNominalSampleRate(Double(wanted))
            log("sample rate was \(Int(rate)) Hz after restoring; set to \(wanted) Hz")
        } catch {
            log("could not set the sample rate to \(wanted) Hz: \(error)")
        }
        sampleRateChecks += 1
        if sampleRateChecks < 3 {
            sampleRateCheckAt = Date().addingTimeInterval(sampleRateCheckDelay)
        }
    }

    private func checkResponse(_ device: ID14, answered: Bool) {
        guard !answered else {
            unresponsiveSince = nil
            return
        }

        let now = Date()
        guard let since = unresponsiveSince else {
            unresponsiveSince = now
            return
        }
        guard now.timeIntervalSince(since) >= unresponsiveLimit, now.timeIntervalSince(lastReset) >= resetInterval else { return }

        unresponsiveSince = nil
        lastReset = now
        do {
            try device.reset()
            log("device had not answered for \(Int(unresponsiveLimit)) s; reset it")
        } catch where !resetFailureLogged {
            resetFailureLogged = true
            log("device has not answered for \(Int(unresponsiveLimit)) s and could not be reset: \(error)")
        } catch {}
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
