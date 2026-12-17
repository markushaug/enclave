import ArgumentParser
import Foundation
import EnclaveSDK

struct ConfigCommand: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "config",
        abstract: "Manage YAML Configuration-as-Code files (~/.config/enclave).",
        subcommands: [
            ConfigPath.self,
            ConfigReload.self,
            ConfigExport.self,
        ]
    )
}

struct ConfigPath: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "path",
        abstract: "Show the active YAML configuration directory and files."
    )

    mutating func run() async throws {
        let info = try await XPCClient().getConfigInfo()
        print("Config Directory: \(info["directory"] ?? "~/.config/enclave")")
        print("Profiles YAML:    \(info["profilesDirectory"] ?? "")/*.yaml")
        print("Places YAML:      \(info["placesFile"] ?? "")")
        print("Notifications:    \(info["notificationsFile"] ?? "")")
    }
}

struct ConfigReload: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "reload",
        abstract: "Hot-reload all profile, place, and notification YAML files from disk."
    )

    mutating func run() async throws {
        try await XPCClient().reloadConfig()
        print("Reloaded YAML configuration from disk.")
    }
}

struct ConfigExport: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "export",
        abstract: "Write current profiles, places, and notification rules to YAML files on disk."
    )

    mutating func run() async throws {
        try await XPCClient().exportConfig()
        let info = try await XPCClient().getConfigInfo()
        print("Exported YAML configuration to \(info["directory"] ?? "~/.config/enclave").")
    }
}

struct NotifyCommand: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "notify",
        abstract: "Send a notification through Enclave (supports {{ssid}}, {{place}}, {{trust}}, {{camera}})."
    )

    @Argument(help: "Notification title.")
    var title: String

    @Option(name: .shortAndLong, help: "Optional notification body.")
    var body: String?

    mutating func run() async throws {
        let res = try await XPCClient().sendNotification(title: title, body: body)
        print("Sent notification '\(title)' (HUD: \(res["floatingHUD"] ?? "shown"), macOS Notification Center: \(res["macOSPermission"] ?? "unknown"))")
    }
}
