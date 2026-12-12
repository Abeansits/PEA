import AppKit
import Combine
import Foundation
import PEACore

/// Checks the public GitHub release and, when asked, replaces this copy of PEA.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        case available(AppRelease)
        case failed(String)
        case installing
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var statusText = ""

    private let releaseURL = URL(string: "https://api.github.com/repos/Abeansits/PEA/releases/latest")!

    var isBusy: Bool {
        switch phase {
        case .checking, .installing: true
        default: false
        }
    }

    var menuTitle: String {
        switch phase {
        case .available(let release): "Update to \(release.version.label)"
        case .checking: "Checking for Updates…"
        case .installing: "Updating…"
        default: "Check for Updates…"
        }
    }

    var buttonTitle: String {
        switch phase {
        case .available(let release): "Update to \(release.version.label)"
        case .checking: "Checking…"
        case .installing: "Updating…"
        default: "Check Now"
        }
    }

    func checkOnLaunch() {
        guard Preferences.shared.checkForUpdates else { return }
        check()
    }

    /// Check, or install when a newer release is already known.
    func perform() {
        if case .available = phase {
            install()
        } else {
            check()
        }
    }

    func check() {
        guard !isBusy else { return }
        phase = .checking
        statusText = "Checking…"
        Task { await fetch() }
    }

    private func fetch() async {
        do {
            let release = try await fetchLatest()
            guard let current = Self.currentVersion() else {
                fail("This copy of PEA has no version number.")
                return
            }
            if release.version > current {
                phase = .available(release)
                statusText = "PEA \(release.version.label) is available."
            } else {
                phase = .upToDate
                statusText = "PEA \(current.label) is up to date."
            }
        } catch let error as UpdateError {
            fail(error.message)
        } catch is URLError {
            fail(UpdateError.network.message)
        } catch is CancellationError {
            return
        } catch {
            fail("Couldn't check for updates.")
        }
    }

    private func install() {
        guard case .available(let release) = phase, !isBusy else { return }
        phase = .installing
        statusText = "Downloading \(release.version.label)…"
        Task { await runInstall(release) }
    }

    private func runInstall(_ release: AppRelease) async {
        let bundle = Bundle.main.bundleURL
        let parent = bundle.deletingLastPathComponent()
        guard BundleUpdatePath.canReplace(bundle.path),
              FileManager.default.isWritableFile(atPath: parent.path)
        else {
            NSWorkspace.shared.open(release.pageURL)
            phase = .available(release)
            statusText = "This copy can't be replaced. The release page is open."
            return
        }

        do {
            let zip = try await download(release.zipURL)
            defer { try? FileManager.default.removeItem(at: zip) }
            let app = try extractApp(from: zip)
            try CodeSignature.requireSameCertificate(downloaded: app, running: bundle)
            statusText = "Relaunching…"
            try UpdateSwap.spawn(
                pid: ProcessInfo.processInfo.processIdentifier,
                source: app,
                destination: bundle
            )
            NSApp.terminate(nil)
        } catch let error as UpdateError {
            phase = .available(release)
            statusText = error.message
            Log.app.error("Update failed: \(error.message, privacy: .public)")
        } catch is URLError {
            phase = .available(release)
            statusText = UpdateError.download.message
            Log.app.error("Update failed: \(UpdateError.download.message, privacy: .public)")
        } catch {
            phase = .available(release)
            statusText = "The update didn't install."
            Log.app.error("Update failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func fetchLatest() async throws -> AppRelease {
        var request = URLRequest(url: releaseURL)
        request.setValue("PEA", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw UpdateError.network }
        if http.statusCode == 404 { throw UpdateError.noRelease }
        guard (200..<300).contains(http.statusCode) else { throw UpdateError.network }
        do {
            return try AppReleaseJSON.decodeLatest(data)
        } catch let error as AppReleaseError {
            switch error {
            case .malformed: throw UpdateError.malformed
            case .missingZip(let version): throw UpdateError.missingZip(version)
            }
        }
    }

    private func download(_ url: URL) async throws -> URL {
        var request = URLRequest(url: url)
        request.setValue("PEA", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 120
        let (temp, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw UpdateError.download
        }
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("PEA-update-\(UUID().uuidString).zip")
        try FileManager.default.moveItem(at: temp, to: dest)
        return dest
    }

    private func extractApp(from zip: URL) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PEA-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard try runCommand("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path]) == 0 else {
            throw UpdateError.extract
        }
        let app = dir.appendingPathComponent("PEA.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: app.path) else { throw UpdateError.extract }
        return app
    }

    private func fail(_ message: String) {
        phase = .failed(message)
        statusText = message
        Log.app.error("Update check failed: \(message, privacy: .public)")
    }

    private static func currentVersion() -> AppVersion? {
        let text = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return text.flatMap(AppVersion.init(string:))
    }
}

/// Not on the main actor: `codesign` runs from the signature check, which is
/// a plain function. `Updater` is `@MainActor`, so this cannot live there.
@discardableResult
fileprivate func runCommand(_ launch: String, _ args: [String]) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: launch)
    process.arguments = args
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

private enum UpdateError: Error {
    case network
    case noRelease
    case malformed
    case missingZip(String)
    case download
    case extract
    case invalidSignature
    case noCertificate
    case updateUnsigned
    case differentCertificate
    case couldNotStart

    var message: String {
        switch self {
        case .network: "Couldn't reach GitHub."
        case .noRelease: "There is no release yet."
        case .malformed: "GitHub's release couldn't be read."
        case .missingZip(let version): "The \(version) release has no PEA-\(version).zip."
        case .download: "The update didn't download."
        case .extract: "The update zip couldn't be opened."
        case .invalidSignature: "The update's signature is invalid. It was not installed."
        case .noCertificate: "This copy of PEA isn't signed with a certificate, so it will not replace itself."
        case .updateUnsigned: "The update has no signing certificate. It was not installed."
        case .differentCertificate:
            "The update is signed with a different certificate. PEA was left in place so paste and Accessibility stay put."
        case .couldNotStart: "PEA couldn't start the update."
        }
    }
}

/// `codesign -v`, then the certificate chain. That chain is the signing cert,
/// the team, and the authority. Ad-hoc signatures have none, so they are refused.
private enum CodeSignature {
    static func requireSameCertificate(downloaded: URL, running: URL) throws {
        let oldCerts = try certificates(of: running, isUpdate: false)
        let newCerts = try certificates(of: downloaded, isUpdate: true)
        guard newCerts == oldCerts else { throw UpdateError.differentCertificate }
    }

    private static func certificates(of app: URL, isUpdate: Bool) throws -> [Data] {
        guard try runCommand("/usr/bin/codesign", ["-v", app.path]) == 0 else {
            throw isUpdate ? UpdateError.invalidSignature : UpdateError.noCertificate
        }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PEA-certs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let prefix = dir.appendingPathComponent("c").path
        guard try runCommand("/usr/bin/codesign", ["-d", "--extract-certificates=\(prefix)", app.path]) == 0 else {
            throw isUpdate ? UpdateError.invalidSignature : UpdateError.noCertificate
        }
        // codesign writes prefix0 or prefix.0 depending on the OS version.
        let plain = URL(fileURLWithPath: prefix + "0")
        let dotted = prefix + "."
        let base = FileManager.default.fileExists(atPath: plain.path) ? prefix : dotted
        var certs: [Data] = []
        for index in 0..<8 {
            let file = URL(fileURLWithPath: base + "\(index)")
            guard let data = try? Data(contentsOf: file), !data.isEmpty else { break }
            certs.append(data)
        }
        guard !certs.isEmpty else {
            throw isUpdate ? UpdateError.updateUnsigned : UpdateError.noCertificate
        }
        return certs
    }
}

/// Waits until this process has quit, then swaps the `.app` and opens it.
/// `nohup` and `&` keep the helper alive after `NSApp.terminate`.
private enum UpdateSwap {
    static func spawn(pid: Int32, source: URL, destination: URL) throws {
        let script = FileManager.default.temporaryDirectory
            .appendingPathComponent("pea-update-\(UUID().uuidString).sh")
        try scriptSource.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", """
        nohup /bin/sh \(quote(script.path)) \(pid) \(quote(source.path)) \(quote(destination.path)) >/dev/null 2>&1 &
        """]
        shell.standardInput = FileHandle.nullDevice
        shell.standardOutput = FileHandle.nullDevice
        shell.standardError = FileHandle.nullDevice
        try shell.run()
        shell.waitUntilExit()
        guard shell.terminationStatus == 0 else { throw UpdateError.couldNotStart }
    }

    private static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static let scriptSource = """
    #!/bin/sh
    pid=$1
    src=$2
    dest=$3
    i=0
    while /bin/kill -0 "$pid" 2>/dev/null; do
      i=$((i + 1))
      if [ "$i" -gt 600 ]; then
        /usr/bin/open "$dest"
        exit 1
      fi
      /bin/sleep 0.1
    done
    stage="${dest}.update"
    /bin/rm -rf "$stage"
    /usr/bin/ditto "$src" "$stage" || { /usr/bin/open "$dest"; exit 1; }
    /usr/bin/xattr -dr com.apple.quarantine "$stage" || true
    /bin/rm -rf "$dest"
    if /bin/mv "$stage" "$dest"; then
      /usr/bin/open "$dest"
    else
      /usr/bin/open "$stage"
    fi
    """
}
