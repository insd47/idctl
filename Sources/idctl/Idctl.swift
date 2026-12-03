import ArgumentParser

@main
struct Idctl: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Audient iD 앱 없이 Audient iD14 MkII를 제어합니다.",
        subcommands: [
            Status.self, SampleRate.self, Clock.self, OpticalMode.self, Mixer.self, Save.self, Apply.self, Watch.self,
        ]
    )
}
