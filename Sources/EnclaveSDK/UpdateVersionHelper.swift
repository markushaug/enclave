import Foundation

/// Parsed metadata for an available GitHub Release.
public struct AppUpdateInfo: Equatable, Sendable {
    public let version: String
    public let tagName: String
    public let title: String
    public let releaseNotes: String
    public let releaseURL: URL
    public let dmgDownloadURL: URL?
    public let dmgFileName: String?
    public let checksumsURL: URL?

    public init(
        version: String,
        tagName: String,
        title: String,
        releaseNotes: String,
        releaseURL: URL,
        dmgDownloadURL: URL?,
        dmgFileName: String?,
        checksumsURL: URL?
    ) {
        self.version        = version
        self.tagName        = tagName
        self.title          = title
        self.releaseNotes   = releaseNotes
        self.releaseURL     = releaseURL
        self.dmgDownloadURL = dmgDownloadURL
        self.dmgFileName    = dmgFileName
        self.checksumsURL   = checksumsURL
    }
}

/// Pure semver, GitHub Release JSON, SHA-256 checksum, and code-signing team helpers.
/// Kept in `EnclaveSDK` so it is directly unit-tested by `EnclaveTests`.
public enum UpdateVersionHelper {

    /// Returns `true` strictly when `candidate` is newer than `current` (ignores leading `v` and `-prerelease`).
    public static func isNewer(candidate: String, than current: String) -> Bool {
        let a = parseComponents(candidate)
        let b = parseComponents(current)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }

    public static func normalizedVersion(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        if let dash = s.firstIndex(of: "-") {
            s = String(s[..<dash])
        }
        return s
    }

    private static func parseComponents(_ raw: String) -> [Int] {
        normalizedVersion(raw)
            .split(separator: ".")
            .map { Int($0.filter(\.isNumber)) ?? 0 }
    }

    /// Parses a GitHub Releases `/releases/latest` JSON payload into `AppUpdateInfo`.
    public static func parseGitHubReleaseJSON(_ data: Data) -> AppUpdateInfo? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = obj["tag_name"] as? String,
              let htmlURLStr = obj["html_url"] as? String,
              let releaseURL = URL(string: htmlURLStr) else {
            return nil
        }

        if (obj["draft"] as? Bool) == true || (obj["prerelease"] as? Bool) == true {
            return nil
        }

        let version = normalizedVersion(tagName)
        guard !version.isEmpty else { return nil }

        let title = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let body  = (obj["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var dmgURL: URL?
        var dmgName: String?
        var checksumsURL: URL?

        if let assets = obj["assets"] as? [[String: Any]] {
            for asset in assets {
                guard let name = asset["name"] as? String,
                      let dlStr = asset["browser_download_url"] as? String,
                      let url = URL(string: dlStr),
                      isAllowedGitHubDownloadURL(url) else {
                    continue
                }
                let lower = name.lowercased()
                if lower.hasSuffix(".dmg") && dmgURL == nil {
                    dmgURL = url
                    dmgName = name
                } else if lower.contains("checksum") && lower.hasSuffix(".txt") && checksumsURL == nil {
                    checksumsURL = url
                }
            }
        }

        return AppUpdateInfo(
            version: version,
            tagName: tagName,
            title: (title?.isEmpty == false) ? title! : "Enclave v\(version)",
            releaseNotes: body,
            releaseURL: releaseURL,
            dmgDownloadURL: dmgURL,
            dmgFileName: dmgName,
            checksumsURL: checksumsURL
        )
    }

    /// Parses `shasum -a 256` output (`<64-hex>  <filename>`) to find the expected hash for `fileName`.
    public static func expectedSHA256(forFileName fileName: String, in checksumsText: String) -> String? {
        let targetLower = fileName.lowercased()
        for rawLine in checksumsText.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2 else { continue }
            let hash = String(parts[0]).lowercased()
            let name = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if hash.count == 64 && hash.allSatisfy(\.isHexDigit) && name == targetLower {
                return hash
            }
        }
        return nil
    }

    public static func isAllowedGitHubDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com"
            || host == "api.github.com"
            || host == "objects.githubusercontent.com"
            || host == "release-assets.githubusercontent.com"
            || host == "codeload.github.com"
    }

    /// Parses `TeamIdentifier=XXXXXXXXXX` from `codesign -dv` stderr output.
    public static func extractTeamIdentifier(fromCodesignOutput output: String) -> String? {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("TeamIdentifier=") {
                let value = String(line.dropFirst("TeamIdentifier=".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if value.count == 10 && value != "not set" && value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                    return value
                }
            }
        }
        return nil
    }
}
