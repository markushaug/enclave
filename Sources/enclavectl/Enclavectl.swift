import ArgumentParser

@main
@available(macOS 10.15, macCatalyst 13, iOS 13, tvOS 13, watchOS 6, *)
struct Enclavectl: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "enclavectl",
        abstract: "Enclave command line interface.",
        discussion: """
            Communicate with the Enclave backend via its Unix socket.
            The Enclave menu-bar app must be running.
            """,
        subcommands: [
            StatusCommand.self,
            ProfilesCommand.self,
            RulesCommand.self,
            ActionsCommand.self,
            ConfigCommand.self,
            NotifyCommand.self,
            EvaluatorsCommand.self,
            PluginsCommand.self,
            SensorsCommand.self,
            ShortcutsCommand.self,
        ]
    )
}
