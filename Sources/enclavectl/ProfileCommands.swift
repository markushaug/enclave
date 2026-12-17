import ArgumentParser
import Foundation
import EnclaveSDK

// MARK: - profiles group

struct ProfilesCommand: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "profiles",
        abstract: "Create, read, update, and delete profiles.",
        subcommands: [
            ProfilesList.self,
            ProfilesGet.self,
            ProfilesAdd.self,
            ProfilesUpdate.self,
            ProfilesDelete.self,
            ProfilesActive.self,
            ProfilesPin.self,
            ProfilesUnpin.self,
        ]
    )
}

// MARK: - profiles list

struct ProfilesList: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List all profiles."
    )

    @Flag(name: .long, help: "Display as a hierarchy tree.")
    var tree: Bool = false

    @Flag(name: .long, help: "Output raw JSON.")
    var json: Bool = false

    mutating func run() async throws {
        let client = XPCClient()

        // Fetch profiles and active state concurrently.
        async let profilesTask = client.listProfiles()
        async let activeTask   = client.listActiveProfiles()

        let (profiles, activeProfiles) = try await (profilesTask, activeTask)
        let activeByID = Dictionary(uniqueKeysWithValues: activeProfiles.map { ($0.profile.id, $0) })

        if json {
            print(try prettyJSON(profiles))
            return
        }

        if profiles.isEmpty {
            print("No profiles.")
            return
        }

        if tree {
            printAsTree(profiles)
            return
        }

        print("\(col("NAME", 20))  \(col("ACTIVE", 8))  \(col("TRUST", 10))  \(col("LAST ACTIVATED", 20))  ID")
        print(String(repeating: "-", count: 102))
        for p in profiles {
            let active: String
            if let ap = activeByID[p.id] {
                active = ap.isPinned ? "✓ (pin)" : "✓"
            } else {
                active = "-"
            }
            let activated = p.lastActivatedAt.map { relativeTime($0) } ?? "-"
            print("\(col(p.name, 20))  \(col(active, 8))  \(col(p.trustLevel.displayName, 10))  \(col(activated, 20))  \(p.id.uuidString)")
        }
    }
}

// MARK: - profiles get

struct ProfilesGet: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "get",
        abstract: "Show a single profile."
    )

    @Argument(help: "Profile UUID.")
    var id: String

    @Flag(name: .long, help: "Output raw JSON.")
    var json: Bool = false

    mutating func run() async throws {
        let p = try await XPCClient().resolveProfile(id)
        if json { print(try prettyJSON(p)) } else { print(p.formatted()) }
    }
}

// MARK: - profiles add

struct ProfilesAdd: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "add",
        abstract: "Create a new profile."
    )

    @Argument(help: "Display name for the profile.")
    var name: String

    @Option(name: .long, help: "UUID of the parent profile.")
    var parent: String?

    @Flag(name: .long, help: "Activating this profile deactivates sibling profiles.")
    var exclusive: Bool = false

    @Option(name: .long, help: "Trust level: trusted or untrusted (default untrusted).")
    var trust: String = "untrusted"

    @Flag(name: .long, help: "Output raw JSON.")
    var json: Bool = false

    mutating func run() async throws {
        let parentID = try parent.map { try requireUUID($0) }
        guard let trustLevel = TrustLevel(rawValue: trust.lowercased()) else {
            throw ValidationError("--trust must be one of: trusted, untrusted")
        }
        let p = try await XPCClient().createProfile(
            name: name, parentID: parentID, exclusive: exclusive, trustLevel: trustLevel
        )
        if json { print(try prettyJSON(p)) } else { print("Created:"); print(p.formatted()) }
    }
}

// MARK: - profiles update

struct ProfilesUpdate: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "update",
        abstract: "Update an existing profile. Only provided flags are changed."
    )

    @Argument(help: "Profile UUID to update.")
    var id: String

    @Option(name: .long, help: "New display name.")
    var name: String?

    @Option(name: .long, help: "UUID of the new parent profile.")
    var parent: String?

    @Flag(name: .long, help: "Remove the parent association.")
    var clearParent: Bool = false

    @Flag(name: .long, help: "Set exclusive to true.")
    var exclusive: Bool = false

    @Flag(name: .long, help: "Set exclusive to false.")
    var notExclusive: Bool = false

    @Option(name: .long, help: "New trust level: trusted or untrusted.")
    var trust: String?

    @Flag(name: .long, help: "Output raw JSON.")
    var json: Bool = false

    mutating func run() async throws {
        guard !(exclusive && notExclusive) else {
            throw ValidationError("--exclusive and --not-exclusive cannot both be set.")
        }
        guard !(parent != nil && clearParent) else {
            throw ValidationError("--parent and --clear-parent cannot both be set.")
        }

        let client = XPCClient()
        let current = try await client.resolveProfile(id)
        let uuid = current.id

        let newName      = name ?? current.name
        let newExclusive = exclusive ? true : notExclusive ? false : current.exclusive
        let newParent: UUID?
        if clearParent     { newParent = nil }
        else if let parent { newParent = try requireUUID(parent) }
        else               { newParent = current.parentID }

        let newTrust: TrustLevel
        if let trust {
            guard let parsed = TrustLevel(rawValue: trust.lowercased()) else {
                throw ValidationError("--trust must be one of: trusted, untrusted")
            }
            newTrust = parsed
        } else {
            newTrust = current.trustLevel
        }

        let updated = try await client.updateProfile(
            id: uuid, name: newName, parentID: newParent, exclusive: newExclusive, trustLevel: newTrust
        )
        if json { print(try prettyJSON(updated)) } else { print("Updated:"); print(updated.formatted()) }
    }
}

// MARK: - profiles delete

struct ProfilesDelete: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "delete",
        abstract: "Delete a profile."
    )

    @Argument(help: "Profile UUID to delete.")
    var id: String

    @Flag(name: .shortAndLong, help: "Skip confirmation prompt.")
    var force: Bool = false

    mutating func run() async throws {
        let client = XPCClient()
        let profile = try await client.resolveProfile(id)

        if !force {
            print("Delete profile '\(profile.name)'? [y/N] ", terminator: "")
            let answer = readLine()?.lowercased() ?? ""
            guard answer == "y" || answer == "yes" else {
                print("Aborted.")
                return
            }
        }

        try await client.deleteProfile(id: profile.id)
        print("Deleted '\(profile.name)'")
    }
}

// MARK: - profiles active

struct ProfilesActive: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "active",
        abstract: "Show currently active profiles and their confidence scores."
    )

    @Flag(name: .long, help: "Output raw JSON.")
    var json: Bool = false

    mutating func run() async throws {
        let active = try await XPCClient().listActiveProfiles()

        if json {
            print(try prettyJSON(active))
            return
        }

        if active.isEmpty {
            print("No profiles are currently active.")
            return
        }

        print("\(col("CONFIDENCE", 12))  \(col("SOURCE", 10))  \(col("TRUST", 10))  \(col("NAME", 24))  ID")
        print(String(repeating: "-", count: 100))
        for a in active {
            let score  = String(format: "%.0f%%", a.confidence * 100)
            let source = a.isPinned ? "pinned" : "rules"
            print("\(col(score, 12))  \(col(source, 10))  \(col(a.profile.trustLevel.displayName, 10))  \(col(a.profile.name, 24))  \(a.profile.id.uuidString)")
        }
    }
}

// MARK: - profiles pin / unpin

struct ProfilesPin: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "pin",
        abstract: "Manually pin a profile active regardless of sensor readings."
    )

    @Argument(help: "Profile name or UUID.")
    var profile: String

    mutating func run() async throws {
        let client = XPCClient()
        let p = try await client.resolveProfile(profile)
        try await client.pinProfile(id: p.id)
        print("Pinned '\(p.name)' active.")
    }
}

struct ProfilesUnpin: AsyncParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "unpin",
        abstract: "Remove manual pin and return profile activation to rule evaluation."
    )

    @Argument(help: "Profile name or UUID.")
    var profile: String

    mutating func run() async throws {
        let client = XPCClient()
        let p = try await client.resolveProfile(profile)
        try await client.unpinProfile(id: p.id)
        print("Unpinned '\(p.name)'.")
    }
}

// MARK: - Tree rendering

private func printAsTree(_ profiles: [Profile]) {
    // Group by parentID. UUID? isn't Hashable directly, so we box nil as a sentinel.
    var byParent: [UUID?: [Profile]] = [:]
    for p in profiles {
        byParent[p.parentID, default: []].append(p)
    }

    func renderBranch(parentID: UUID?, prefix: String) {
        guard let children = byParent[parentID] else { return }
        let sorted = children.sorted { $0.createdAt < $1.createdAt }
        for (i, p) in sorted.enumerated() {
            let isLast = i == sorted.count - 1
            let exclusive = p.exclusive ? "  (exclusive)" : ""
            let id8 = String(p.id.uuidString.prefix(8))
            if parentID == nil {
                // Root: no connector, just the name
                print("\(p.name)  \(id8)\(exclusive)")
                renderBranch(parentID: p.id, prefix: "")
            } else {
                let connector  = isLast ? "└── " : "├── "
                let childPfx   = isLast ? "    " : "│   "
                print("\(prefix)\(connector)\(p.name)  \(id8)\(exclusive)")
                renderBranch(parentID: p.id, prefix: prefix + childPfx)
            }
        }
    }

    renderBranch(parentID: nil, prefix: "")
}

// MARK: - Shared helpers

private func requireUUID(_ string: String) throws -> UUID {
    guard let uuid = UUID(uuidString: string) else {
        throw ValidationError("'\(string)' is not a valid UUID.")
    }
    return uuid
}

private func prettyJSON<T: Encodable>(_ value: T) throws -> String {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return String(data: try encoder.encode(value), encoding: .utf8)!
}

private extension Profile {
    func formatted() -> String {
        let df = ISO8601DateFormatter()
        return """
        ID:        \(id.uuidString)
        Name:      \(name)
        Parent:    \(parentID?.uuidString ?? "-")
        Trust:     \(trustLevel.displayName)
        Exclusive: \(exclusive ? "yes" : "no")
        Threshold: \(String(format: "%.2f", confidenceThreshold))
        Created:   \(df.string(from: createdAt))
        Updated:   \(df.string(from: updatedAt))
        """
    }
}
