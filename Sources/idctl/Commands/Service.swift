import ArgumentParser
import Foundation

struct Service: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Run `idctl daemon` at login as a LaunchAgent.",
        subcommands: [Install.self, Uninstall.self]
    )

    static let label = "dev.insd.idctl"
    static let plistURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    static let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/idctl.log")

    struct Install: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Register this idctl binary's daemon as a LaunchAgent and start it."
        )

        func run() throws {
            // LaunchAgent는 이 실행 파일을 직접 가리키므로, 설치된 위치에서 실행해야 합니다.
            let executable = Bundle.main.executableURL!.resolvingSymlinksInPath()
            let plist: [String: Any] = [
                "Label": Service.label,
                "ProgramArguments": [executable.path, "daemon"],
                "RunAtLoad": true,
                "KeepAlive": true,
                "StandardOutPath": Service.logURL.path,
                "StandardErrorPath": Service.logURL.path,
            ]

            launchctl("bootout", "gui/\(getuid())/\(Service.label)")
            try FileManager.default.createDirectory(
                at: Service.plistURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: Service.plistURL, options: .atomic)
            guard launchctl("bootstrap", "gui/\(getuid())", Service.plistURL.path) else {
                throw Failure(description: "launchctl could not load \(Service.plistURL.path)")
            }
            print("Running \(executable.path) daemon at login. Logs: \(Service.logURL.path)")
        }
    }

    struct Uninstall: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Stop the daemon and remove its LaunchAgent."
        )

        func run() throws {
            launchctl("bootout", "gui/\(getuid())/\(Service.label)")
            if FileManager.default.fileExists(atPath: Service.plistURL.path) {
                try FileManager.default.removeItem(at: Service.plistURL)
            }
        }
    }
}

// 등록되지 않은 서비스를 내리면 launchctl이 실패를 보고하므로, 결과는 호출하는 쪽이 판단합니다.
@discardableResult
private func launchctl(_ arguments: String...) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    process.arguments = arguments
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return false }
    process.waitUntilExit()
    return process.terminationStatus == 0
}
