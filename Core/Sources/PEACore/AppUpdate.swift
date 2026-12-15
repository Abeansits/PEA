import Foundation

/// `MARKETING_VERSION` / a GitHub tag: `1.4.0` or `v1.4.0`. Three numbers only.
public struct AppVersion: Equatable, Sendable, Comparable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// `nil` when the string is not exactly three dot-separated numbers,
    /// with an optional leading `v`.
    public init?(string: String) {
        var text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = text.first, first == "v" || first == "V" {
            text.removeFirst()
        }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let major = Self.number(parts[0]),
              let minor = Self.number(parts[1]),
              let patch = Self.number(parts[2])
        else { return nil }
        self.init(major: major, minor: minor, patch: patch)
    }

    public var label: String { "\(major).\(minor).\(patch)" }

    /// The zip `make release` uploads: `PEA-1.4.0.zip`.
    public var zipName: String { "PEA-\(label).zip" }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }

    private static func number(_ part: Substring) -> Int? {
        guard !part.isEmpty, part.allSatisfy(\.isNumber) else { return nil }
        return Int(part)
    }
}

public struct AppRelease: Equatable, Sendable {
    public let version: AppVersion
    public let pageURL: URL
    public let zipURL: URL
    public let zipName: String

    public init(version: AppVersion, pageURL: URL, zipURL: URL, zipName: String) {
        self.version = version
        self.pageURL = pageURL
        self.zipURL = zipURL
        self.zipName = zipName
    }
}

public enum AppReleaseError: Error, Equatable {
    case malformed
    /// The release parsed, but it has no `PEA-<version>.zip`.
    case missingZip(version: String)
}

/// The parts of a GitHub `releases/latest` body this app needs.
public enum AppReleaseJSON {
    public static func decodeLatest(_ data: Data) throws -> AppRelease {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let payload: Payload
        do {
            payload = try decoder.decode(Payload.self, from: data)
        } catch {
            throw AppReleaseError.malformed
        }
        guard let version = AppVersion(string: payload.tagName),
              let page = URL(string: payload.htmlUrl), page.scheme == "https"
        else { throw AppReleaseError.malformed }

        guard let asset = payload.assets.first(where: { $0.name == version.zipName }) else {
            throw AppReleaseError.missingZip(version: version.label)
        }
        guard let zip = URL(string: asset.browserDownloadUrl), zip.scheme == "https" else {
            throw AppReleaseError.malformed
        }
        return AppRelease(version: version, pageURL: page, zipURL: zip, zipName: asset.name)
    }

    private struct Payload: Decodable {
        let tagName: String
        let htmlUrl: String
        let assets: [Asset]
    }

    private struct Asset: Decodable {
        let name: String
        let browserDownloadUrl: String
    }
}

/// Whether PEA may replace the running `.app` in place.
public enum BundleUpdatePath {
    /// Xcode's build folder, and the `build/` directory `make` uses.
    public static let skippedComponents: Set<String> = ["DerivedData", "build"]

    public static func canReplace(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        guard !parts.isEmpty else { return false }
        return parts.allSatisfy { !skippedComponents.contains($0) }
    }
}
