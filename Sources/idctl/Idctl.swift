import ArgumentParser

@main
struct Idctl: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Control an Audient iD14 MkII without the Audient iD app.",
        subcommands: [
            Status.self, SampleRate.self, Clock.self, OpticalMode.self, Volume.self, Mixer.self, Save.self, Apply.self, Watch.self, Daemon.self, Service.self,
        ]
    )
}
