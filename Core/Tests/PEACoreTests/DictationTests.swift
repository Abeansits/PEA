import Foundation
import XCTest
@testable import PEACore

final class DictationTests: XCTestCase {
    // MARK: Hold key

    private let rightOption: UInt = 0x8_0000 | 0x40
    private let leftShift: UInt = 0x2_0000 | 0x2

    func testAHoldKeyPressedAloneIsPressedAndReleased() {
        var tracker = HoldKeyTracker(key: .rightOption)
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 61, flags: rightOption), .pressed)
        XCTAssertTrue(tracker.isHeld)
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 61, flags: 0), .released)
        XCTAssertFalse(tracker.isHeld)
    }

    func testTheLeftKeyOfThePairIsNotTheHoldKey() {
        var tracker = HoldKeyTracker(key: .rightOption)
        XCTAssertNil(tracker.modifiersChanged(keyCode: 58, flags: 0x8_0000 | 0x20))
        XCTAssertNil(tracker.modifiersChanged(keyCode: 58, flags: 0))
        // Generic Option and no key code: could be either side.
        XCTAssertNil(tracker.modifiersChanged(keyCode: 0, flags: 0x8_0000))
    }

    func testAMissingKeyCodeStillSeesTheSideBit() {
        var tracker = HoldKeyTracker(key: .rightOption)
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 0, flags: rightOption), .pressed)
        XCTAssertTrue(tracker.isHeld)
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 0, flags: 0), .released)
        XCTAssertFalse(tracker.isHeld)
    }

    func testAMissingSideBitStillSeesTheKeyCode() {
        var tracker = HoldKeyTracker(key: .rightOption)
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 61, flags: 0x8_0000), .pressed)
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 61, flags: 0), .released)
        // The other side's bit is set, and the key code is ours: not alone.
        var both = HoldKeyTracker(key: .rightOption)
        XCTAssertNil(both.modifiersChanged(keyCode: 61, flags: 0x8_0000 | 0x20))
    }

    func testAPollWithAnotherModifierInterrupts() {
        var tracker = HoldKeyTracker(key: .rightOption)
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 0, flags: rightOption), .pressed)
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 0, flags: rightOption | leftShift), .interrupted)
        XCTAssertFalse(tracker.isHeld)
    }

    func testPollPrefersSideBitsOverKeyState() {
        let right = HoldKey.rightOption.pollSample(raw: rightOption, keyDown: false)
        XCTAssertEqual(right.keyCode, 0)
        XCTAssertTrue(right.isDown)

        // Left Option is down. Key state claiming Right Option must not win.
        let left = HoldKey.rightOption.pollSample(raw: 0x8_0000 | 0x20, keyDown: true)
        XCTAssertFalse(left.isDown)

        let fallback = HoldKey.rightOption.pollSample(raw: 0x8_0000, keyDown: true)
        XCTAssertEqual(fallback.keyCode, 61)
        XCTAssertTrue(fallback.isDown)
        XCTAssertFalse(HoldKey.rightOption.pollSample(raw: 0x8_0000, keyDown: false).isDown)
        XCTAssertFalse(HoldKey.needsKeyState(rightOption))
        XCTAssertTrue(HoldKey.needsKeyState(0x8_0000))
    }

    func testAHoldKeyPressedAfterAnotherModifierIsAShortcut() {
        var tracker = HoldKeyTracker(key: .rightOption)
        XCTAssertNil(tracker.modifiersChanged(keyCode: 56, flags: leftShift))
        XCTAssertNil(tracker.modifiersChanged(keyCode: 61, flags: leftShift | rightOption))
        XCTAssertNil(tracker.modifiersChanged(keyCode: 61, flags: leftShift))
        // Both keys of the pair.
        XCTAssertNil(tracker.modifiersChanged(keyCode: 61, flags: rightOption | 0x20))
    }

    func testAnotherModifierJoiningInterrupts() {
        var tracker = HoldKeyTracker(key: .rightOption)
        _ = tracker.modifiersChanged(keyCode: 61, flags: rightOption)
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 56, flags: rightOption | leftShift), .interrupted)
        // Letting go afterwards says nothing more.
        XCTAssertNil(tracker.modifiersChanged(keyCode: 56, flags: rightOption))
        XCTAssertNil(tracker.modifiersChanged(keyCode: 61, flags: 0))
    }

    func testALetterWhileHeldInterrupts() {
        var tracker = HoldKeyTracker(key: .rightCommand)
        XCTAssertNil(tracker.otherKeyPressed())
        _ = tracker.modifiersChanged(keyCode: 54, flags: 0x10_0000 | 0x10)
        XCTAssertEqual(tracker.otherKeyPressed(), .interrupted)
        XCTAssertNil(tracker.otherKeyPressed())
        XCTAssertNil(tracker.modifiersChanged(keyCode: 54, flags: 0))
    }

    func testCapsLockDoesNotCount() {
        var tracker = HoldKeyTracker(key: .function)
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 63, flags: 0x80_0000 | 0x1_0000), .pressed)
        XCTAssertNil(tracker.modifiersChanged(keyCode: 57, flags: 0x80_0000))
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 63, flags: 0), .released)
    }

    func testAMissedReleaseDoesNotBlockTheNextPress() {
        var tracker = HoldKeyTracker(key: .rightOption)
        _ = tracker.modifiersChanged(keyCode: 61, flags: rightOption)
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 61, flags: rightOption), .pressed)
        // The release shows up in a later change of another key.
        XCTAssertEqual(tracker.modifiersChanged(keyCode: 57, flags: 0), .released)
    }

    // MARK: Hold key poll

    func testAPollThatNeverSeesTheKeyDoesNotEndTheHold() {
        var poll = HoldKeyPoll()
        poll.pressed()
        for _ in 0..<20 { XCTAssertNil(poll.read(isDown: false)) }
    }

    func testAPollThatSawTheKeyReportsItComingUp() {
        var poll = HoldKeyPoll()
        poll.pressed()
        XCTAssertNil(poll.read(isDown: true))
        XCTAssertNil(poll.read(isDown: false))
        XCTAssertNil(poll.read(isDown: false))
        XCTAssertEqual(poll.read(isDown: false), .up)
        XCTAssertNil(poll.read(isDown: false))
    }

    func testAPollNoticesAPressTheEventsMissed() {
        var poll = HoldKeyPoll()
        XCTAssertEqual(poll.read(isDown: true), .down)
        // The tool passes the press back in.
        poll.pressed()
        XCTAssertNil(poll.read(isDown: true))
        XCTAssertNil(poll.read(isDown: false))
        XCTAssertNil(poll.read(isDown: true))
        XCTAssertNil(poll.read(isDown: false))
        XCTAssertNil(poll.read(isDown: false))
        XCTAssertEqual(poll.read(isDown: false), .up)
    }

    func testAnEarlierPressDoesNotVouchForTheNext() {
        var poll = HoldKeyPoll()
        poll.pressed()
        _ = poll.read(isDown: true)
        poll.released()
        poll.pressed()
        for _ in 0..<20 { XCTAssertNil(poll.read(isDown: false)) }
    }

    // MARK: Flow

    func testHoldingRecordsAndReleasingInserts() {
        var flow = DictationFlow()
        XCTAssertEqual(flow.handle(.shortcutPressed(at: 10)), .startRecording)
        XCTAssertEqual(flow.state, .recording(.hold, since: 10))
        XCTAssertEqual(flow.handle(.shortcutReleased(at: 12)), .finishAndInsert)
        XCTAssertEqual(flow.state, .finishing)
        XCTAssertNil(flow.handle(.finished))
        XCTAssertEqual(flow.state, .idle)
    }

    func testAQuickTapInsertsNothing() {
        var flow = DictationFlow()
        _ = flow.handle(.shortcutPressed(at: 10))
        XCTAssertEqual(flow.handle(.shortcutReleased(at: 10.1)), .discard)
        XCTAssertEqual(flow.state, .idle)
    }

    func testRepeatedPressesAndStrayReleasesAreIgnored() {
        var flow = DictationFlow()
        XCTAssertNil(flow.handle(.shortcutReleased(at: 1)))
        _ = flow.handle(.shortcutPressed(at: 10))
        XCTAssertNil(flow.handle(.shortcutPressed(at: 10.5)))
        XCTAssertEqual(flow.state, .recording(.hold, since: 10))
        _ = flow.handle(.shortcutReleased(at: 12))
        // Still finishing the last one: a new press waits its turn.
        XCTAssertNil(flow.handle(.shortcutPressed(at: 12.1)))
        XCTAssertNil(flow.handle(.shortcutReleased(at: 12.2)))
        XCTAssertEqual(flow.state, .finishing)
    }

    func testTheMenuStartsARecordingThatStaysOn() {
        var flow = DictationFlow()
        XCTAssertEqual(flow.handle(.menuToggled(at: 5)), .startRecording)
        XCTAssertNil(flow.handle(.shortcutReleased(at: 6)))
        XCTAssertEqual(flow.state, .recording(.latched, since: 5))
        XCTAssertEqual(flow.handle(.menuToggled(at: 9)), .finishAndInsert)
    }

    func testTheShortcutEndsARecordingTheMenuStarted() {
        var flow = DictationFlow()
        _ = flow.handle(.menuToggled(at: 5))
        XCTAssertEqual(flow.handle(.shortcutPressed(at: 8)), .finishAndInsert)
        XCTAssertNil(flow.handle(.shortcutReleased(at: 8.3)))
        XCTAssertEqual(flow.state, .finishing)
    }

    func testCancelDiscardsWhileRecordingAndWhileFinishing() {
        var flow = DictationFlow()
        XCTAssertNil(flow.handle(.cancelled))
        _ = flow.handle(.shortcutPressed(at: 1))
        XCTAssertEqual(flow.handle(.cancelled), .discard)
        XCTAssertEqual(flow.state, .idle)
        _ = flow.handle(.shortcutPressed(at: 2))
        _ = flow.handle(.shortcutReleased(at: 4))
        XCTAssertEqual(flow.handle(.cancelled), .discard)
        XCTAssertEqual(flow.state, .idle)
    }

    func testTimingOutInsertsWhatWasSaid() {
        var flow = DictationFlow()
        _ = flow.handle(.shortcutPressed(at: 1))
        XCTAssertEqual(flow.handle(.timedOut), .finishAndInsert)
        XCTAssertNil(flow.handle(.timedOut))
    }

    // MARK: Transcript

    func testAssemblerKeepsFinishedPiecesAndReplacesTheGuess() {
        var transcript = TranscriptAssembler()
        transcript.add("Hello wor", isFinal: false)
        XCTAssertEqual(transcript.text, "Hello wor")
        transcript.add("Hello world.", isFinal: true)
        transcript.add(" How are", isFinal: false)
        XCTAssertEqual(transcript.text, "Hello world. How are")
        transcript.add(" How are you?", isFinal: true)
        XCTAssertEqual(transcript.text, "Hello world. How are you?")
    }

    // MARK: Cleaner

    func testFillersGoAndTheSentenceStillStartsWithACapital() {
        let cleaner = TranscriptCleaner()
        XCTAssertEqual(cleaner.clean("Um, so I think we should, uh, ship it."), "So I think we should ship it.")
        XCTAssertEqual(cleaner.clean("That works. Uh, maybe later."), "That works. Maybe later.")
        XCTAssertEqual(cleaner.clean("We could ship it, um."), "We could ship it.")
        XCTAssertEqual(cleaner.clean("it was um fine"), "it was fine")
        XCTAssertEqual(cleaner.clean("Um."), "")
    }

    func testWordsThatOnlyLookLikeFillersStay() {
        let cleaner = TranscriptCleaner()
        XCTAssertEqual(cleaner.clean("You know the umbrella had had enough."), "You know the umbrella had had enough.")
        XCTAssertEqual(cleaner.clean("Ah, I see. Like that, very very good."), "Ah, I see. Like that, very very good.")
    }

    func testFillersStayWhenSwitchedOff() {
        XCTAssertEqual(TranscriptCleaner(removesFillers: false).clean("Um,  yes"), "Um, yes")
    }

    func testVocabularyReplacesWholeWordsInAnyCase() {
        let cleaner = TranscriptCleaner(vocabulary: [
            VocabularyEntry(heard: "pool request", written: "pull request"),
            VocabularyEntry(heard: "kubernates", written: "Kubernetes"),
            VocabularyEntry(heard: "P core", written: "PEACore"),
            VocabularyEntry(heard: "  ", written: "nothing"),
        ])
        XCTAssertEqual(
            cleaner.clean("Add a Pool request for the P core package and the Kubernates migration."),
            "Add a pull request for the PEACore package and the Kubernetes migration."
        )
        XCTAssertEqual(cleaner.clean("carpool requests and deep cores"), "carpool requests and deep cores")
    }

    func testSpacingIsTidied() {
        XCTAssertEqual(TranscriptCleaner().clean("  hello   world , again .\n"), "hello world, again.")
        XCTAssertEqual(TranscriptCleaner().clean(" \n "), "")
    }

    // MARK: Guard

    func testGuardAcceptsPunctuationAndSpellingFixes() {
        XCTAssertTrue(CleanupGuard.accepts(
            original: "remind me to email priya about the kubernates migration and add a pool request",
            cleaned: "Remind me to email Priya about the Kubernetes migration, and add a pull request."
        ))
        XCTAssertTrue(CleanupGuard.accepts(original: "yes", cleaned: "Yes."))
        XCTAssertTrue(CleanupGuard.accepts(
            original: "so I think we should you know ship it on friday",
            cleaned: "So I think we should ship it on Friday."
        ))
    }

    func testGuardRejectsAnAnswerToADictatedQuestion() {
        XCTAssertFalse(CleanupGuard.accepts(original: "what is the capital of france", cleaned: "Paris"))
        XCTAssertFalse(CleanupGuard.accepts(
            original: "what is the capital of france",
            cleaned: "The capital of France is the city Paris."
        ))
        XCTAssertFalse(CleanupGuard.accepts(original: "hello there", cleaned: ""))
    }

    func testGuardRejectsAChangedNumberOrALostNegation() {
        XCTAssertFalse(CleanupGuard.accepts(
            original: "it's not ready for 15 users yet",
            cleaned: "It's not ready for 50 users yet."
        ))
        XCTAssertFalse(CleanupGuard.accepts(
            original: "it is not ready for the users yet",
            cleaned: "It is ready for the users yet."
        ))
        XCTAssertFalse(CleanupGuard.accepts(
            original: "we don't ship on fridays",
            cleaned: "We do ship on Fridays."
        ))
    }

    func testGuardRejectsASwappedWord() {
        XCTAssertFalse(CleanupGuard.accepts(
            original: "it's not ready yet but Sebastian can test it in Xcode",
            cleaned: "It's not ready yet, but Sebastian can test it in Kubernetes."
        ))
    }

    func testGuardRejectsARewrite() {
        XCTAssertFalse(CleanupGuard.accepts(
            original: "tell the team the build is broken again",
            cleaned: "Inform colleagues that compilation has failed once more."
        ))
        XCTAssertFalse(CleanupGuard.accepts(
            original: "ship it",
            cleaned: "Ship it. Let me know if you need anything else from me."
        ))
    }

    func testEditDistance() {
        XCTAssertEqual(CleanupGuard.editDistance("pool", "pull"), 2)
        XCTAssertEqual(CleanupGuard.editDistance("kubernates", "kubernetes"), 1)
        XCTAssertEqual(CleanupGuard.editDistance("", "abc"), 3)
    }
}
