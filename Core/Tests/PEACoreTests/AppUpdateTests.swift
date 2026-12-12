import XCTest
@testable import PEACore

final class AppUpdateTests: XCTestCase {
    func testParsesAVersionWithOrWithoutAVPrefix() {
        let version = AppVersion(major: 1, minor: 4, patch: 0)
        XCTAssertEqual(AppVersion(string: "1.4.0"), version)
        XCTAssertEqual(AppVersion(string: "v1.4.0"), version)
        XCTAssertEqual(AppVersion(string: "  V1.4.0\n"), version)
        XCTAssertEqual(version.label, "1.4.0")
        XCTAssertEqual(version.zipName, "PEA-1.4.0.zip")
    }

    func testRejectsAPartialOrDecoratedVersion() {
        XCTAssertNil(AppVersion(string: ""))
        XCTAssertNil(AppVersion(string: "v"))
        XCTAssertNil(AppVersion(string: "1.4"))
        XCTAssertNil(AppVersion(string: "1.4.0.1"))
        XCTAssertNil(AppVersion(string: "1.4.0-beta"))
        XCTAssertNil(AppVersion(string: "1..0"))
        XCTAssertNil(AppVersion(string: "one.4.0"))
    }

    func testOrdersNumerically() {
        XCTAssertLessThan(AppVersion(string: "1.9.0")!, AppVersion(string: "1.10.0")!)
        XCTAssertLessThan(AppVersion(string: "1.4.9")!, AppVersion(string: "1.5.0")!)
        XCTAssertGreaterThan(AppVersion(string: "2.0.0")!, AppVersion(string: "1.9.9")!)
        XCTAssertEqual(AppVersion(string: "v1.4.0"), AppVersion(string: "1.4.0"))
        XCTAssertFalse(AppVersion(string: "1.4.0")! < AppVersion(string: "v1.4.0")!)
    }

    func testDecodesTheLatestReleaseAndPicksTheMatchingZip() throws {
        let release = try AppReleaseJSON.decodeLatest(Data(fixture.utf8))
        XCTAssertEqual(release.version, AppVersion(string: "1.5.0"))
        XCTAssertEqual(release.zipName, "PEA-1.5.0.zip")
        XCTAssertEqual(
            release.zipURL.absoluteString,
            "https://github.com/Abeansits/PEA/releases/download/v1.5.0/PEA-1.5.0.zip"
        )
        XCTAssertEqual(
            release.pageURL.absoluteString,
            "https://github.com/Abeansits/PEA/releases/tag/v1.5.0"
        )
    }

    func testAReleaseWithoutTheZipIsAnError() {
        let json = """
        {"tag_name":"v1.5.0","html_url":"https://github.com/Abeansits/PEA/releases/tag/v1.5.0","assets":[{"name":"PEA-1.4.0.zip","browser_download_url":"https://example.com/PEA-1.4.0.zip"}]}
        """
        XCTAssertThrowsError(try AppReleaseJSON.decodeLatest(Data(json.utf8))) { error in
            XCTAssertEqual(error as? AppReleaseError, .missingZip(version: "1.5.0"))
        }
    }

    func testABadTagOrPageIsMalformed() {
        let badTag = """
        {"tag_name":"latest","html_url":"https://github.com/Abeansits/PEA/releases/tag/latest","assets":[]}
        """
        XCTAssertThrowsError(try AppReleaseJSON.decodeLatest(Data(badTag.utf8))) { error in
            XCTAssertEqual(error as? AppReleaseError, .malformed)
        }
        XCTAssertThrowsError(try AppReleaseJSON.decodeLatest(Data("{}".utf8))) { error in
            XCTAssertEqual(error as? AppReleaseError, .malformed)
        }
    }

    func testAnInsecureZipURLIsMalformed() {
        let json = """
        {"tag_name":"v1.5.0","html_url":"https://github.com/Abeansits/PEA/releases/tag/v1.5.0","assets":[{"name":"PEA-1.5.0.zip","browser_download_url":"http://example.com/PEA-1.5.0.zip"}]}
        """
        XCTAssertThrowsError(try AppReleaseJSON.decodeLatest(Data(json.utf8))) { error in
            XCTAssertEqual(error as? AppReleaseError, .malformed)
        }
    }

    func testDerivedDataAndBuildCopiesAreNotReplaced() {
        XCTAssertTrue(BundleUpdatePath.canReplace("/Users/me/Applications/PEA.app"))
        XCTAssertTrue(BundleUpdatePath.canReplace("/Applications/PEA.app"))
        XCTAssertFalse(BundleUpdatePath.canReplace(
            "/Users/me/Library/Developer/Xcode/DerivedData/PEA-abc/Build/Products/Debug/PEA.app"
        ))
        XCTAssertFalse(BundleUpdatePath.canReplace(
            "/Users/me/src/PEA/build/Build/Products/Release/PEA.app"
        ))
        XCTAssertTrue(BundleUpdatePath.canReplace("/Users/me/src/PEA/build-output/PEA.app"))
        XCTAssertFalse(BundleUpdatePath.canReplace(""))
        XCTAssertFalse(BundleUpdatePath.canReplace("/"))
    }

    private let fixture = """
    {
      "tag_name": "v1.5.0",
      "html_url": "https://github.com/Abeansits/PEA/releases/tag/v1.5.0",
      "assets": [
        {"name": "notes.txt", "browser_download_url": "https://example.com/notes.txt"},
        {"name": "PEA-1.5.0.zip.txt", "browser_download_url": "https://example.com/nope.txt"},
        {"name": "PEA-1.5.0.zip", "browser_download_url": "https://github.com/Abeansits/PEA/releases/download/v1.5.0/PEA-1.5.0.zip"}
      ]
    }
    """
}
