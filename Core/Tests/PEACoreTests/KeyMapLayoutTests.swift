import XCTest
@testable import PEACore

final class KeyMapLayoutTests: XCTestCase {
    private func keys(_ titles: [String]) -> String {
        String(KeyMapLayout.keys(for: titles).map { $0 ?? "?" })
    }

    func testRootPage() {
        XCTAssertEqual(
            keys([
                "Paste Next: hello", "Paste Next with Style", "Clear Stack",
                "Show History", "Pause Recording", "Clear History…",
                "Move Window", "Text Actions", "Dictation", "Adrenaline · 42m", "Mouse", "No Backspace",
                "Settings…", "Check for Updates…",
            ]),
            "vskhrlmtdaon,u"
        )
    }

    func testEveryWindowActionHasItsOwnPreferredKey() {
        let titles = WindowAction.allCases.map(\.title)
        let together = KeyMapLayout.keys(for: titles)
        XCTAssertEqual(Set(together.compactMap { $0 }).count, titles.count)
        // Alone, nothing competes for the key. The same answer on the full
        // page means no two layouts want the same one.
        XCTAssertEqual(together, titles.map { KeyMapLayout.keys(for: [$0])[0] })
    }

    func testLongerTitleWins() {
        XCTAssertEqual(keys(["Center", "Center Third"]), "cf")
    }

    func testAdrenalinePage() {
        XCTAssertEqual(
            keys(["15 Minutes", "30 Minutes", "1 Hour", "2 Hours", "Custom Duration…", "Until I Turn It Off", "Turn Off · 42m"]),
            "1234cux"
        )
    }

    func testUnknownTitleTakesAFreeLetterOfItsOwn() {
        XCTAssertEqual(keys(["Move Window", "Mosaic"]), "mo")
        XCTAssertEqual(keys(["Mosaic", "Move Window"]), "om", "a known title keeps its key wherever it sits")
        XCTAssertEqual(keys(["Move Window", "…"]), "ma")
    }

    func testRunsOutOfKeysWithoutRepeating() {
        let result = KeyMapLayout.keys(for: (0..<40).map { _ in "Same" })
        XCTAssertEqual(Set(result.compactMap { $0 }).count, 36)
        XCTAssertEqual(result.filter { $0 == nil }.count, 4)
    }

    func testColumnsAndRows() {
        XCTAssertEqual(KeyMapLayout.columns(for: 2), 3)
        XCTAssertEqual(KeyMapLayout.columns(for: 14), 5)
        XCTAssertEqual(KeyMapLayout.columns(for: 18), 6)
        XCTAssertEqual(KeyMapLayout.rows(for: 14), 3)
        XCTAssertEqual(KeyMapLayout.rows(for: 18), 3)
        XCTAssertEqual(KeyMapLayout.rows(for: 2), 1)
    }

    func testMovingStaysOnTheGrid() {
        // 14 tiles: two rows of five, then four.
        XCTAssertEqual(KeyMapLayout.move(0, .left, count: 14), 0)
        XCTAssertEqual(KeyMapLayout.move(4, .right, count: 14), 5)
        XCTAssertEqual(KeyMapLayout.move(13, .right, count: 14), 13)
        XCTAssertEqual(KeyMapLayout.move(2, .up, count: 14), 2)
        XCTAssertEqual(KeyMapLayout.move(7, .up, count: 14), 2)
        XCTAssertEqual(KeyMapLayout.move(3, .down, count: 14), 8)
        XCTAssertEqual(KeyMapLayout.move(9, .down, count: 14), 13, "nothing below it, so the last tile")
        XCTAssertEqual(KeyMapLayout.move(11, .down, count: 14), 11)
    }
}
