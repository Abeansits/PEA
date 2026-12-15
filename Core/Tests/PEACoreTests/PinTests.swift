import Foundation
import XCTest
@testable import PEACore

final class PinTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private func t(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    private func id(_ h: ClipHistory, _ text: String) -> UUID {
        h.items.first { $0.text == text }!.id
    }

    func testPinnedItemsComeFirstInPinOrder() {
        var h = ClipHistory()
        h.record("A", now: t(1))
        h.record("B", now: t(2))
        h.record("C", now: t(3))
        h.setPinned(id(h, "A"), true, now: t(4))
        h.setPinned(id(h, "B"), true, now: t(5))
        XCTAssertEqual(h.search("").map(\.text), ["A", "B", "C"])
        // Using a pinned clip doesn't reorder the pins.
        h.use(id(h, "A"), now: t(6))
        XCTAssertEqual(h.search("").map(\.text), ["A", "B", "C"])
        XCTAssertEqual(h.pinned.map(\.text), ["A", "B"])
    }

    func testSearchKeepsPinsFirst() {
        var h = ClipHistory()
        h.record("apple pie", now: t(1))
        h.record("apple tart", now: t(2))
        h.record("banana", now: t(3))
        h.setPinned(id(h, "apple pie"), true, now: t(4))
        XCTAssertEqual(h.search("apple").map(\.text), ["apple pie", "apple tart"])
        XCTAssertEqual(h.search("banana").map(\.text), ["banana"])
    }

    func testPinsDontCountTowardTheLimit() {
        var h = ClipHistory(capacity: 2)
        h.record("keep", now: t(1))
        h.setPinned(id(h, "keep"), true, now: t(2))
        h.record("B", now: t(3))
        h.record("C", now: t(4))
        h.record("D", now: t(5))
        XCTAssertEqual(Set(h.items.map(\.text)), ["keep", "C", "D"])
    }

    func testUnpinningEnforcesTheLimitAgain() {
        var h = ClipHistory(capacity: 1)
        h.record("old", now: t(1))
        let old = id(h, "old")
        h.setPinned(old, true, now: t(2))
        h.record("new", now: t(3))
        let delta = h.setPinned(old, false, now: t(4))
        XCTAssertEqual(h.items.map(\.text), ["new"])
        XCTAssertEqual(delta.deleted, [old])
    }

    func testForgetAfterSkipsPins() {
        var h = ClipHistory()
        h.record("pinned", now: t(1))
        h.record("loose", now: t(2))
        h.setPinned(id(h, "pinned"), true, now: t(3))
        h.purgeExpired(now: t(100), olderThan: t(50))
        XCTAssertEqual(h.items.map(\.text), ["pinned"])
    }

    func testClearHistoryKeepsPins() {
        var h = ClipHistory()
        h.record("pinned", now: t(1))
        h.record("loose", now: t(2))
        let pinned = id(h, "pinned")
        h.setPinned(pinned, true, now: t(3))
        let delta = h.removeAll()
        XCTAssertEqual(h.items.map(\.text), ["pinned"])
        XCTAssertFalse(delta.deleted.contains(pinned))
        h.removeAll(keepingPinned: false)
        XCTAssertTrue(h.items.isEmpty)
    }

    func testSecretsCantBePinned() {
        var h = ClipHistory()
        h.record("hunter2!X", sensitive: true, expiresAt: t(60), now: t(1))
        let delta = h.setPinned(id(h, "hunter2!X"), true, now: t(2))
        XCTAssertTrue(delta.isEmpty)
        XCTAssertFalse(h.items[0].isPinned)
    }

    func testRecopyingAsSecretUnpins() {
        var h = ClipHistory()
        h.record("hunter2!X", now: t(1))
        h.setPinned(id(h, "hunter2!X"), true, now: t(2))
        h.record("hunter2!X", sensitive: true, expiresAt: t(60), now: t(3))
        XCTAssertFalse(h.items[0].isPinned)
        XCTAssertTrue(h.items[0].isSensitive)
    }

    func testPinningSyncsAndRecopyKeepsThePin() {
        var h = ClipHistory()
        h.record("A", now: t(1))
        let a = id(h, "A")
        XCTAssertEqual(h.setPinned(a, true, now: t(2)).saved, [a])
        XCTAssertTrue(h.setPinned(a, true, now: t(3)).isEmpty, "already pinned")
        h.record("A", now: t(4))
        XCTAssertTrue(h.items[0].isPinned)
        XCTAssertEqual(h.items[0].pinnedAt, t(2))
    }

    // MARK: Sync

    func testRemotePinArrives() {
        var h = ClipHistory()
        let remote = UUID()
        h.applyRemote(id: remote, text: "R", createdAt: t(1), lastUsedAt: t(1), pinnedAt: t(2), pinChangedAt: t(2))
        XCTAssertTrue(h.items[0].isPinned)
    }

    func testLaterPinChangeWins() {
        var h = ClipHistory()
        h.record("A", now: t(1))
        let a = id(h, "A")
        h.setPinned(a, true, now: t(2))

        // An older record from the cloud that predates the pin: the local pin wins and is pushed.
        let stale = h.applyRemote(id: a, text: "A", createdAt: t(1), lastUsedAt: t(1))
        XCTAssertTrue(h.items[0].isPinned)
        XCTAssertEqual(stale.saved, [a])

        // Another Mac unpinned it later: that wins and nothing is pushed back.
        let newer = h.applyRemote(id: a, text: "A", createdAt: t(1), lastUsedAt: t(1), pinnedAt: nil, pinChangedAt: t(5))
        XCTAssertFalse(h.items[0].isPinned)
        XCTAssertTrue(newer.isEmpty)
    }

    func testDuplicateTextMergeKeepsTheLaterPinState() {
        var h = ClipHistory()
        h.record("same", now: t(1))
        h.setPinned(id(h, "same"), true, now: t(10))
        let remote = UUID()
        h.applyRemote(id: remote, text: "same", createdAt: t(2), lastUsedAt: t(2), pinnedAt: nil, pinChangedAt: t(3))
        XCTAssertEqual(h.items.count, 1)
        XCTAssertTrue(h.items[0].isPinned)
    }

    func testPinSurvivesSaveAndLoad() throws {
        var h = ClipHistory()
        h.record("A", now: t(1))
        h.setPinned(id(h, "A"), true, now: t(2))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = HistoryFile(url: dir.appendingPathComponent("history.json"))
        try file.save(h)
        XCTAssertEqual(file.load()?.items.first?.pinnedAt, t(2))
    }

    func testHistoryFromBeforePinsLoads() throws {
        let json = #"{"items":[{"id":"\#(UUID().uuidString)","text":"old","createdAt":1000,"lastUsedAt":1000,"isSensitive":false}],"stack":[],"capacity":1000}"#
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("history.json")
        try Data(json.utf8).write(to: url)
        let loaded = try XCTUnwrap(HistoryFile(url: url).load())
        XCTAssertEqual(loaded.items.map(\.text), ["old"])
        XCTAssertFalse(loaded.items[0].isPinned)
    }
}
