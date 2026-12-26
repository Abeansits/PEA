import Foundation
import XCTest
@testable import PEACore

final class AdrenalineTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testPresets() {
        XCTAssertEqual(WakePreset.all.map(\.minutes), [15, 30, 60, 120])
        for preset in WakePreset.all {
            XCTAssertEqual(WakeLength.from(minutes: preset.minutes), preset.length)
        }
    }

    func testDefaultLength() {
        XCTAssertEqual(WakeLength.standard, .minutes(120))
        XCTAssertEqual(WakeLength.savedDefault(token: nil), .minutes(120))
        for choice in WakeLength.defaultChoices {
            XCTAssertEqual(WakeLength.savedDefault(token: choice.token), choice)
        }
        XCTAssertEqual(WakeLength.savedDefault(token: "indefinite"), .indefinite)
        XCTAssertEqual(WakeLength.savedDefault(token: "45"), .minutes(120))
        XCTAssertEqual(WakeLength.savedDefault(token: "junk"), .minutes(120))
    }

    func testTokensRoundTrip() {
        for length in [WakeLength.minutes(1), .minutes(45), .minutes(1440), .indefinite] {
            XCTAssertEqual(WakeLength.from(token: length.token), length)
        }
        XCTAssertNil(WakeLength.from(token: "0"))
        XCTAssertNil(WakeLength.from(token: ""))
    }

    func testMinutesBoundsAndParsing() {
        XCTAssertEqual(WakeLength.from(minutes: 1), .minutes(1))
        XCTAssertEqual(WakeLength.from(minutes: 1440), .minutes(1440))
        XCTAssertNil(WakeLength.from(minutes: 0))
        XCTAssertNil(WakeLength.from(minutes: -5))
        XCTAssertNil(WakeLength.from(minutes: 1441))
        XCTAssertEqual(WakeLength.parse("  30 "), .minutes(30))
        XCTAssertEqual(WakeLength.parse("1440"), .minutes(1440))
        XCTAssertNil(WakeLength.parse(""))
        XCTAssertNil(WakeLength.parse("abc"))
        XCTAssertNil(WakeLength.parse("1.5"))
        XCTAssertNil(WakeLength.parse("0"))
    }

    func testTimedSessionRemainingAndExpiry() {
        let session = WakeSession(startedAt: start, length: .minutes(30), keepsScreenOn: true)
        XCTAssertEqual(session.endsAt(), start.addingTimeInterval(1800))
        XCTAssertEqual(session.remaining(at: start.addingTimeInterval(600)), 1200)
        XCTAssertTrue(session.isActive(at: start.addingTimeInterval(1799)))
        XCTAssertEqual(session.remaining(at: start.addingTimeInterval(1800)), 0)
        XCTAssertFalse(session.isActive(at: start.addingTimeInterval(1800)))
        XCTAssertFalse(session.isActive(at: start.addingTimeInterval(1801)))
        XCTAssertEqual(session.assertionTimeout(at: start), 1800)
        XCTAssertEqual(session.assertionTimeout(at: start.addingTimeInterval(1800)), 0)
    }

    func testIndefiniteSessionDoesNotEnd() {
        let session = WakeSession(startedAt: start, length: .indefinite, keepsScreenOn: false)
        XCTAssertNil(session.endsAt())
        XCTAssertNil(session.remaining(at: start.addingTimeInterval(86_400)))
        XCTAssertTrue(session.isActive(at: start.addingTimeInterval(86_400)))
        XCTAssertNil(session.assertionTimeout(at: start))
    }

    func testReplacingASessionStartsTheClockOver() {
        let first = WakeSession(startedAt: start, length: .minutes(15), keepsScreenOn: true)
        let second = WakeSession(startedAt: start.addingTimeInterval(600), length: .minutes(15), keepsScreenOn: true)
        XCTAssertEqual(first.remaining(at: start.addingTimeInterval(600)), 300)
        XCTAssertEqual(second.remaining(at: start.addingTimeInterval(600)), 900)
    }

    func testLabels() {
        XCTAssertEqual(WakeLabel.short(remaining: nil), "On")
        XCTAssertEqual(WakeLabel.short(remaining: 0), "< 1m")
        XCTAssertEqual(WakeLabel.short(remaining: 59), "< 1m")
        XCTAssertEqual(WakeLabel.short(remaining: 60), "1m")
        XCTAssertEqual(WakeLabel.short(remaining: 90), "1m")
        XCTAssertEqual(WakeLabel.short(remaining: 45 * 60), "45m")
        XCTAssertEqual(WakeLabel.short(remaining: 3600), "1h")
        XCTAssertEqual(WakeLabel.short(remaining: 3600 + 5 * 60), "1h 5m")
        XCTAssertEqual(WakeLabel.short(remaining: 7200), "2h")
        XCTAssertEqual(WakeLabel.short(remaining: 3540), "59m")
    }

    func testStatusItemTitleKeepsTheStackCount() {
        XCTAssertEqual(WakeLabel.statusItemTitle(clipboardTitle: "", suffix: ""), "")
        XCTAssertEqual(WakeLabel.statusItemTitle(clipboardTitle: " 3", suffix: ""), " 3")
        XCTAssertEqual(WakeLabel.statusItemTitle(clipboardTitle: "", suffix: "42m"), " 42m")
        XCTAssertEqual(WakeLabel.statusItemTitle(clipboardTitle: " 3", suffix: "42m"), " 3 · 42m")
        XCTAssertEqual(WakeLabel.statusItemTitle(clipboardTitle: "", suffix: "On"), " On")
    }

    func testPowerPercent() {
        XCTAssertEqual(PowerPercent.percent(current: 50, max: 100), 50)
        XCTAssertEqual(PowerPercent.percent(current: 1, max: 3), 33)
        XCTAssertEqual(PowerPercent.percent(current: 2, max: 3), 67)
        XCTAssertEqual(PowerPercent.percent(current: 0, max: 100), 0)
        XCTAssertEqual(PowerPercent.percent(current: 150, max: 100), 100)
        XCTAssertNil(PowerPercent.percent(current: 10, max: 0))
        XCTAssertNil(PowerPercent.percent(current: -1, max: 100))
    }

    func testLowBatteryStop() {
        XCTAssertEqual(reason(current: .battery(percent: 20), lowBattery: true), .lowBattery)
        XCTAssertEqual(reason(current: .battery(percent: 19), lowBattery: true), .lowBattery)
        XCTAssertNil(reason(current: .battery(percent: 21), lowBattery: true))
        XCTAssertNil(reason(current: .battery(percent: 5), lowBattery: false))
        XCTAssertNil(reason(current: .ac, lowBattery: true))
        XCTAssertNil(reason(current: .battery(percent: nil), lowBattery: true))
        XCTAssertNil(reason(current: .unknown, lowBattery: true))
    }

    func testUnplugOnlyOnAdapterToBattery() {
        XCTAssertEqual(
            reason(previous: .ac, current: .battery(percent: 80), unplug: true),
            .unplugged
        )
        XCTAssertEqual(
            reason(previous: .ac, current: .battery(percent: nil), unplug: true),
            .unplugged
        )
        XCTAssertNil(reason(previous: .ac, current: .battery(percent: 80), unplug: false))
        XCTAssertNil(reason(previous: nil, current: .battery(percent: 40), unplug: true))
        XCTAssertEqual(
            reason(previous: nil, current: .battery(percent: 10), lowBattery: true, unplug: true),
            .lowBattery
        )
        XCTAssertNil(reason(previous: .battery(percent: 90), current: .battery(percent: 80), unplug: true))
        XCTAssertNil(reason(previous: .unknown, current: .battery(percent: 40), unplug: true))
        XCTAssertNil(reason(previous: .ac, current: .ac, unplug: true))
        XCTAssertNil(reason(previous: .ac, current: .unknown, unplug: true))
        XCTAssertNil(reason(previous: .battery(percent: 40), current: .ac, unplug: true))
    }

    func testUnplugWinsWhenTheBatteryIsAlsoLow() {
        XCTAssertEqual(
            reason(previous: .ac, current: .battery(percent: 10), lowBattery: true, unplug: true),
            .unplugged
        )
        XCTAssertEqual(
            reason(previous: .ac, current: .battery(percent: 10), lowBattery: true, unplug: false),
            .lowBattery
        )
        XCTAssertNil(reason(previous: .ac, current: .battery(percent: 50), lowBattery: true, unplug: false))
    }

    private func reason(
        previous: PowerSource? = nil,
        current: PowerSource,
        lowBattery: Bool = false,
        unplug: Bool = false
    ) -> SessionEndReason? {
        PowerGuard.endReason(
            previous: previous,
            current: current,
            stopOnLowBattery: lowBattery,
            stopOnUnplug: unplug
        )
    }
}
