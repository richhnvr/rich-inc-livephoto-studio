import Foundation

public struct AppSemanticVersion: Comparable, Equatable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public init(major: Int, minor: Int = 0, patch: Int = 0, prerelease: String? = nil) {
        self.major = max(0, major)
        self.minor = max(0, minor)
        self.patch = max(0, patch)
        self.prerelease = prerelease?.isEmpty == true ? nil : prerelease
    }

    public init?(parsing raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let stripped: String
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            stripped = String(trimmed.dropFirst())
        } else {
            stripped = trimmed
        }

        // Drop optional build metadata (+...)
        let withoutBuild = stripped.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)[0]
        let parts = withoutBuild.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let coreParts = parts[0].split(separator: ".")
        guard !coreParts.isEmpty, coreParts.count <= 3 else { return nil }

        var nums: [Int] = []
        for component in coreParts {
            guard let val = Int(component), val >= 0 else { return nil }
            nums.append(val)
        }
        while nums.count < 3 {
            nums.append(0)
        }

        let pre = parts.count > 1 ? String(parts[1]) : nil
        self.init(major: nums[0], minor: nums[1], patch: nums[2], prerelease: pre)
    }

    public var description: String {
        let base = "\(major).\(minor).\(patch)"
        if let pre = prerelease {
            return "\(base)-\(pre)"
        }
        return base
    }

    public static func < (lhs: AppSemanticVersion, rhs: AppSemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (.some, nil):
            // Prerelease is older than final release (e.g. 2.4.0-beta.1 < 2.4.0)
            return true
        case (nil, .some):
            return false
        case (.some(let l), .some(let r)):
            return l.compare(r, options: .numeric) == .orderedAscending
        }
    }
}

public struct AppReleaseAsset: Equatable, Sendable {
    public let name: String
    public let downloadURL: URL
    public let size: Int64

    public init(name: String, downloadURL: URL, size: Int64) {
        self.name = name
        self.downloadURL = downloadURL
        self.size = size
    }
}

public struct AppReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: AppSemanticVersion
    public let title: String
    public let notes: String
    public let htmlURL: URL
    public let dmgAsset: AppReleaseAsset?
    public let sha256Asset: AppReleaseAsset?
    public let publishedAt: String?

    public init(
        tagName: String,
        version: AppSemanticVersion,
        title: String,
        notes: String,
        htmlURL: URL,
        dmgAsset: AppReleaseAsset?,
        sha256Asset: AppReleaseAsset?,
        publishedAt: String?
    ) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.notes = notes
        self.htmlURL = htmlURL
        self.dmgAsset = dmgAsset
        self.sha256Asset = sha256Asset
        self.publishedAt = publishedAt
    }
}

public enum AppUpdateParseError: Error, LocalizedError, Sendable {
    case invalidJSON
    case invalidVersion(String)
    case missingReleaseURL

    public var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "Release-Antwort konnte nicht gelesen werden."
        case .invalidVersion(let raw):
            return "Ungültige Versionsnummer im Release: \(raw)"
        case .missingReleaseURL:
            return "Release-URL fehlt in der GitHub-Antwort."
        }
    }
}

public enum AppUpdateParser {
    private struct RawGitHubAsset: Decodable {
        let name: String
        let browser_download_url: String
        let size: Int64?
    }

    private struct RawGitHubRelease: Decodable {
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: String
        let published_at: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [RawGitHubAsset]?
    }

    /// Validates that a URL uses HTTPS and points strictly to a trusted GitHub host.
    public static func isTrustedGitHubURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return false
        }
        return host == "github.com"
            || host == "api.github.com"
            || (host.hasSuffix(".githubusercontent.com") && host.count > ".githubusercontent.com".count)
    }

    /// Validates a `owner/repo` slug against path traversal or query injection.
    public static func isValidRepositorySlug(_ slug: String) -> Bool {
        let parts = slug.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        for part in parts {
            guard !part.isEmpty, part != ".", part != ".." else { return false }
            if part.unicodeScalars.contains(where: { !allowed.contains($0) }) {
                return false
            }
        }
        return true
    }

    public static func isUpdateAvailable(currentVersion: String, remoteVersion: String) -> Bool {
        guard let current = AppSemanticVersion(parsing: currentVersion),
              let remote = AppSemanticVersion(parsing: remoteVersion) else {
            return false
        }
        return remote > current
    }

    public static func parseGitHubRelease(data: Data) throws -> AppReleaseInfo {
        let raw: RawGitHubRelease
        do {
            raw = try JSONDecoder().decode(RawGitHubRelease.self, from: data)
        } catch {
            throw AppUpdateParseError.invalidJSON
        }

        guard let version = AppSemanticVersion(parsing: raw.tag_name) else {
            throw AppUpdateParseError.invalidVersion(raw.tag_name)
        }
        guard let htmlURL = URL(string: raw.html_url), isTrustedGitHubURL(htmlURL) else {
            throw AppUpdateParseError.missingReleaseURL
        }

        let assets: [AppReleaseAsset] = (raw.assets ?? []).compactMap { a in
            guard let u = URL(string: a.browser_download_url), isTrustedGitHubURL(u) else { return nil }
            return AppReleaseAsset(name: a.name, downloadURL: u, size: a.size ?? 0)
        }

        let dmgCandidates = assets.filter { $0.name.lowercased().hasSuffix(".dmg") }
        let preferredDMG = dmgCandidates.first(where: { $0.name.lowercased().contains("arm64") })
            ?? dmgCandidates.first(where: { $0.name.lowercased().contains("macos") })
            ?? dmgCandidates.first

        let shaAsset: AppReleaseAsset?
        if let dmg = preferredDMG {
            let exactName = "\(dmg.name).sha256".lowercased()
            shaAsset = assets.first(where: { $0.name.lowercased() == exactName })
                ?? assets.first(where: { $0.name.lowercased().hasSuffix(".sha256") || $0.name.lowercased().contains("sha256") })
        } else {
            shaAsset = assets.first(where: { $0.name.lowercased().hasSuffix(".sha256") })
        }

        let cleanTitle = (raw.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? raw.tag_name
        return AppReleaseInfo(
            tagName: raw.tag_name,
            version: version,
            title: cleanTitle,
            notes: raw.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            htmlURL: htmlURL,
            dmgAsset: preferredDMG,
            sha256Asset: shaAsset,
            publishedAt: raw.published_at
        )
    }

    /// Parses a SHA-256 checksum from a `.sha256` file or `SHA256SUMS` manifest.
    public static func parseSHA256Checksum(from text: String, expectedFileName: String? = nil) -> String? {
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        var bareHash: String? = nil
        var firstHash: String? = nil
        let targetBase = expectedFileName.map { URL(fileURLWithPath: $0).lastPathComponent.lowercased() }

        for line in lines {
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard let first = tokens.first else { continue }
            let hashCandidate = String(first).lowercased()
            guard isValidSHA256Hex(hashCandidate) else { continue }

            if firstHash == nil {
                firstHash = hashCandidate
            }
            if tokens.count == 1 && bareHash == nil {
                bareHash = hashCandidate
            }

            if let targetBase, tokens.count >= 2 {
                let fileToken = tokens.dropFirst().joined(separator: " ")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "* "))
                let tokenBase = URL(fileURLWithPath: fileToken).lastPathComponent.lowercased()
                if tokenBase == targetBase {
                    return hashCandidate
                }
            } else if targetBase == nil {
                return hashCandidate
            }
        }
        return targetBase == nil ? firstHash : bareHash
    }

    private static func isValidSHA256Hex(_ value: String) -> Bool {
        guard value.count == 64 else { return false }
        for scalar in value.unicodeScalars {
            let isDigit = scalar.value >= 48 && scalar.value <= 57
            let isLowerHex = scalar.value >= 97 && scalar.value <= 102
            if !isDigit && !isLowerHex { return false }
        }
        return true
    }
}
