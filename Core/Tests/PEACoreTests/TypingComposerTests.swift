import XCTest
@testable import PEACore

private func check<T: Equatable>(_ got: T, _ want: T, _ what: String, line: UInt = #line) {
    XCTAssertEqual(got, want, what, line: line)
}
private func type(_ c: inout TypingComposer, _ s: String) { for ch in s { _ = c.key(.text(String(ch))) } }

private let t0 = Date(timeIntervalSinceNow: 100), soon = t0.addingTimeInterval(0.2), later = t0.addingTimeInterval(1)
private let mail = TypingCheck(start: 8, typed: "sam@exmaple.com", guess: "sam@example.com")
private let line = "sned to sam@exmaple.com pls"
private func stop(_ key: TypingKey = .enter, unsure: Bool = false) -> TypingComposer {
    var c = TypingComposer()
    type(&c, line); _ = c.key(key)
    _ = c.fixed(id: 1, text: "Send to sam@exmaple.com pls.", unsure: unsure, checks: [mail], now: t0)
    return c
}
private func press(_ c: inout TypingComposer, _ keys: [TypingKey], at: Date = later) -> [TypingEffect] {
    var last: [TypingEffect] = []
    for k in keys { last = c.key(k, now: at).effects }
    return last
}
private func done(_ word: String, unsure: Bool = false) -> [TypingEffect] { [.commitFix(typed: line, fixed: "Send to \(word) pls.", unsure: unsure)] }

/// Key by key, with the fixer's answers made up.
final class TypingComposerTests: XCTestCase {
    func testLineAndFix() {
        var c = TypingComposer()
        for k: TypingKey in [.enter, .delete, .left, .page, .escape, .shortcut, .text(" "), .text("/"), .text("@")] {
            check(c.key(k).handled, false, "idle passes \(k)")
        }

        type(&c, "sam")
        check(c.isEmpty, true, "@sam goes to the app whole")
        _ = c.key(.text(" "))

        // A line, Enter, the fix.
        type(&c, "helo thre")
        check(c.buffer, "helo thre", "letters build the line")
        check(c.key(.page).effects, [], "Page Up does nothing")
        check(c.key(.enter).effects, [.askFix(id: 1, typed: "helo thre")], "Enter asks for a fix")
        check(c.key(.enter).effects, [], "second Enter while waiting is swallowed")
        check(c.fixed(id: 9, text: "x", unsure: false).effects, [], "a stale answer is ignored")
        check(c.fixed(id: 1, text: "hello there", unsure: false).effects,
               [.commitFix(typed: "helo thre", fixed: "hello there", unsure: false)], "the fix is committed")
        check(c.key(.escape).handled, false, "Esc after that is the app's")
    }

    func testOneEnterFixesAndSends() {
        var c = TypingComposer()
        func finish(_ line: String, _ key: TypingKey, _ text: String?, unsure: Bool = false, late: Bool = false, sends: Bool = true) -> (c: TypingComposer, handled: Bool) {
            var c = TypingComposer(); c.enterSends = sends
            type(&c, line); _ = c.key(key)
            let handled = c.fixed(id: 1, text: text, unsure: unsure, late: late).handled
            return (c, handled)
        }
        check(finish("helo", .enter, "hello").handled, false, "a good fix: the app gets the Enter")
        check(finish("helo", .tab, "hello").handled, true, "Tab fixes without sending")
        check(finish("helo", .enter, "hello", late: true).handled, true, "too late to pass the Enter on")
        check(finish("helo", .enter, nil).handled, true, "no fixer: not sent")
        check(finish("helo", .enter, "hello", sends: false).handled, true, "with the setting off, Enter only fixes")
        check(finish("helo", .enter, "yellow", unsure: true).handled, true, "not sure: not sent")
        check(finish("helo", .enter, "helo", unsure: true).handled, false, "not sure but nothing changed: nothing to ask")
        c = finish("helo", .enter, "hello").c
        check(c.key(.text("n")).effects, [.show("n")], "after a sent line, no space before the next")
    }

    func testTypingOnWhileFixing() {
        var c = TypingComposer()
        type(&c, "one"); _ = c.key(.enter); type(&c, "two")
        check(c.fixed(id: 1, text: "One", unsure: true).effects,
               [.commitFix(typed: "one", fixed: "One", unsure: true), .space, .show("two")], "keys typed while waiting start the next line")
        check(c.key(.escape).effects, [.commitRaw("two")], "Esc keeps what was typed")

        // No fixer, focus change, shortcut: the typed text always survives.
        type(&c, "raw"); _ = c.key(.enter)
        check(c.fixed(id: 2, text: nil, unsure: false).effects, [.commitRaw("raw")], "no fixer keeps the typed line")
        type(&c, "raw"); _ = c.key(.enter); type(&c, " more")
        check(c.abandon(), [.commitRaw("raw more")], "focus change while waiting keeps everything")
        check(c.fixed(id: 3, text: "late", unsure: false).effects, [], "the late fix is dropped")
        type(&c, "raw")
        let r = c.key(.shortcut)
        check(r.effects, [.commitRaw("raw")], "a shortcut commits the typed line")
        check(r.handled, false, "and still reaches the app")
        type(&c, "12:30")
        let nums = c.key(.enter)
        check(nums.effects, [.commitRaw("12:30")], "numbers skip the model")
        check(nums.handled, false, "and are sent")
        check(c.isEmpty, true, "ends idle")
        type(&c, "ab"); _ = c.key(.tab); _ = c.fixed(id: 4, text: "abc.", unsure: false)
        check(c.key(.text("n")).effects, [.space, .show("n")], "typing straight on after a fix adds the space")
        _ = c.abandon()
        type(&c, "ab"); _ = c.key(.tab); _ = c.fixed(id: 5, text: "abc.", unsure: false); _ = c.key(.enter)
        check(c.key(.text("n")).effects, [.show("n")], "no extra space after a newline")
        _ = c.abandon()
        // Typing on during a fix must not glue lines or lose an Enter.
        type(&c, "one"); _ = c.key(.enter); type(&c, "two")
        check(c.fixed(id: 6, text: nil, unsure: false).effects, [.commitRaw("one"), .space, .show("two")], "no fixer: the next line isn't glued on")
        _ = c.abandon()
        type(&c, "one"); _ = c.key(.enter); type(&c, "two")
        check(c.key(.escape).effects, [.commitRaw("one"), .space, .show("two")], "Esc while waiting: not glued on")
        _ = c.abandon()
        type(&c, "one"); _ = c.key(.enter); type(&c, "two"); _ = c.key(.enter); type(&c, " three ")
        check(c.abandon(), [.commitRaw("one two three ")], "focus change with lines waiting keeps the gaps")
        check(c.pending, [], "nothing is left waiting")
        type(&c, "one"); _ = c.key(.enter); type(&c, "two"); _ = c.key(.enter); type(&c, "three")
        check(c.fixed(id: 9, text: "One.", unsure: false).effects,
               [.commitFix(typed: "one", fixed: "One.", unsure: false), .space, .show("two"), .askFix(id: 10, typed: "two")],
               "an Enter pressed while waiting is kept")
        check(c.fixed(id: 10, text: "Two.", unsure: false).effects,
               [.commitFix(typed: "two", fixed: "Two.", unsure: false), .space, .show("three")], "and the line after it too")
        _ = c.abandon()
        type(&c, "one"); _ = c.key(.enter); type(&c, "12"); _ = c.key(.enter); type(&c, "x")
        check(c.fixed(id: 11, text: "One", unsure: false).effects,
               [.commitFix(typed: "one", fixed: "One", unsure: false), .space, .show("12"), .commitRaw("12"), .space, .show("x")],
               "a waiting line with no letters skips the model")
        _ = c.abandon()
        type(&c, "one"); _ = c.key(.enter); _ = c.key(.enter); type(&c, " "); _ = c.key(.enter)
        check(c.fixed(id: 12, text: "One", unsure: false).effects, [.commitFix(typed: "one", fixed: "One", unsure: false)],
               "Enter with nothing typed is dropped")
        check(c.isEmpty, true, "and nothing is left over")

        type(&c, "/deploy now")
        check(c.buffer, "now", "after /deploy and a space, the line starts")
        _ = c.abandon()
        type(&c, "hey @sam ok")
        check(c.buffer, "hey @sam ok", "@ inside a line stays in the line")

        _ = c.abandon()

        type(&c, "one"); _ = c.key(.enter); type(&c, " ")
        _ = c.fixed(id: 13, text: "One.", unsure: false, late: true)
        check(c.key(.text("n")).effects, [.space, .show("n")], "a space typed while waiting doesn't glue the next line on")
    }

    func testStopsAtALink() {
        var c = TypingComposer()
        var k: (handled: Bool, effects: [TypingEffect])
        c = stop()
        check(c.repair, TypingRepair(before: "Send to ", word: "sam@example.com", cursor: 8, after: " pls.", typed: "sam@exmaple.com", guess: "sam@example.com"),
               "the guess is filled in, with the cursor behind the slip")
        k = c.key(.enter, now: later)
        check(k.effects, done("sam@example.com"), "Enter takes the guess")
        check(k.handled, false, "and sends")
        c = stop(.tab); k = c.key(.enter, now: later)
        check(k.handled, true, "but not when the line was finished with Tab")
        c = stop(); k = c.key(.tab, now: later)
        check(c.repair?.word, "sam@exmaple.com", "Tab puts back what was typed")
        check(c.repair?.cursor, 8, "with the cursor on the slip")
        k = c.key(.enter, now: later)
        check(k.effects, done("sam@exmaple.com"), "Enter then sends that")
        check(k.handled, false, "in one go")
        c = stop(); _ = press(&c, [.tab, .tab])
        check(c.repair?.word, "sam@example.com", "a second Tab brings the guess back")
        c = stop()
        check(press(&c, [.tab, .delete, .delete, .text("a"), .text("m"), .enter]), done("sam@example.com"), "editing works in the word")
        c = stop()
        _ = press(&c, Array(repeating: .delete, count: 40))
        check(c.repair?.word, "ple.com", "but never eats past the start of the word")
        check(press(&c, [.deleteRest, .text("x"), .text(" "), .text("y"), .enter]), done("x y"), "nor past its end, and a space is a space")
        c = stop()
        check(press(&c, [.escape]), [.commitRaw(line)], "Esc gives the whole line as typed")
        c = stop(); _ = press(&c, [.delete])
        check(c.abandon(now: later), [.commitRaw("Send to sam@exaple.com pls.")], "clicking away keeps what is on screen")
        check(c.repair, nil, "and the stop is over")
        c = stop(); k = c.key(.shortcut, now: later)
        check(k.effects, [.commitRaw("Send to sam@example.com pls.")], "so does a shortcut")
        check(k.handled, false, "which reaches the app")
        c = stop()
        check(c.abandon(now: soon), [.commitRaw("Send to sam@exmaple.com pls.")], "but a link nobody saw changed goes in as typed")
    }

    func testTypingOnPastAStop() {
        var c = TypingComposer()
        c = stop()
        check(press(&c, [.enter, .tab], at: soon), [], "a double Enter or Tab right after the stop does nothing")
        check(c.repair?.word, "sam@example.com", "it is still waiting")
        c = stop()
        check(press(&c, [.text("y")], at: soon), done("sam@exmaple.com") + [.kept([mail]), .space, .show("y")], "a letter right after the stop: the link as typed, and the next line")
        for next in ["ok", "ithub", ":)"] {
            c = stop(); _ = press(&c, next.map { .text(String($0)) })
            check(c.buffer, next, "typing on later never lands in the link: \(next)")
        }
        c = stop()
        check(press(&c, [.text("o")]), done("sam@example.com") + [.space, .show("o")], "typing on after seeing it accepts it")
        c = stop()
        check(press(&c, [.text(" ")], at: soon), done("sam@exmaple.com") + [.kept([mail])], "a space alone starts nothing")
        check(c.key(.text("n"), now: later).effects, [.space, .show("n")], "and the next line isn't glued on")
        c = TypingComposer(); type(&c, line); _ = c.key(.enter); type(&c, "ok")
        check(c.fixed(id: 1, text: "Send to sam@exmaple.com pls.", unsure: false, checks: [mail], late: true, now: t0).effects,
               done("sam@exmaple.com") + [.kept([mail]), .space, .show("ok")], "already on the next line: no stop")
    }

    func testSeveralLinks() {
        var c = TypingComposer()
        var k: (handled: Bool, effects: [TypingEffect])
        let two = [TypingCheck(start: 0, typed: "gthub.com", guess: "github.com"), TypingCheck(start: 3, typed: "nope", guess: "x"),
                   TypingCheck(start: 14, typed: "yaho.com", guess: "yahoo.com")]
        c = TypingComposer(); type(&c, "gthub.com and yaho.com ok"); _ = c.key(.enter)
        _ = c.fixed(id: 1, text: "gthub.com and yaho.com ok", unsure: false, checks: two, now: t0)
        k = c.key(.enter, now: later)
        check(k.effects, [.check(TypingRepair(before: "github.com and ", word: "yahoo.com", cursor: 5, after: " ok", typed: "yaho.com", guess: "yahoo.com"))],
               "then the next one, in the right place")
        check(k.handled, true, "nothing is sent yet")
        check(c.key(.enter, now: later.addingTimeInterval(0.1)).effects, [], "a double Enter doesn't wave the second one through")
        k = c.key(.enter, now: later.addingTimeInterval(0.3))
        check(k.effects, [.commitFix(typed: "gthub.com and yaho.com ok", fixed: "github.com and yahoo.com ok", unsure: false)], "then the line goes in")
        check(k.handled, false, "and is sent")
        c = TypingComposer(); type(&c, "gthub.com or gthub.com"); _ = c.key(.enter)
        _ = c.fixed(id: 1, text: "gthub.com or gthub.com", unsure: false, checks: [
            TypingCheck(start: 0, typed: "gthub.com", guess: "github.com"), TypingCheck(start: 13, typed: "gthub.com", guess: "github.com")], now: t0)
        check(press(&c, [.enter]), [.commitFix(typed: "gthub.com or gthub.com", fixed: "github.com or github.com", unsure: false)], "the same slip twice is asked once")
    }

    func testStopsWhenInDoubt() {
        var c = TypingComposer()
        var k: (handled: Bool, effects: [TypingEffect])
        func doubted() -> TypingComposer {
            var c = TypingComposer(); type(&c, "weak friday"); _ = c.key(.enter)
            _ = c.fixed(id: 1, text: "Week Friday", unsure: true, now: t0)
            return c
        }
        func week(_ unsure: Bool = false) -> [TypingEffect] { [.commitFix(typed: "weak friday", fixed: "Week Friday", unsure: unsure)] }
        c = doubted()
        check(c.doubt, TypingDoubt(typed: "weak friday", fixed: "Week Friday"), "the fix is shown, not sent")
        check(press(&c, [.enter], at: soon), [], "a double Enter doesn't wave it through")
        k = c.key(.enter, now: later)
        check(k.effects, week(), "Enter accepts"); check(k.handled, false, "and sends")
        c = doubted(); _ = press(&c, [.tab])
        check(c.doubt?.line, "weak friday", "Tab puts back what was typed")
        k = c.key(.enter, now: later)
        check(k.effects, [.commitFix(typed: "weak friday", fixed: "weak friday", unsure: false)], "Enter then sends that"); check(k.handled, false, "in one go")
        c = doubted()
        check(press(&c, [.escape]), [.commitRaw("weak friday")], "Esc: as typed, not sent")
        c = doubted()
        check(press(&c, [.text("o")], at: soon), week(true) + [.space, .show("o")], "typing on: the fix goes in, with a warning")
        c = doubted()
        check(c.abandon(now: later), [.commitRaw("Week Friday")], "clicking away keeps what is on screen")
        c = doubted()
        check(press(&c, [.deleteWord]), [.show("Week ")], "Backspace edits the line")
        k = c.key(.enter, now: later)
        check(k.effects, [.commitRaw("Week ")], "and then it goes out as edited, with no second opinion"); check(k.handled, false, "in one go")
        type(&c, "x")
        check(c.key(.enter).effects, [.askFix(id: 2, typed: "x")], "the next line is fixed again")
        c = stop(unsure: true)
        check(press(&c, [.enter]), [.doubt(TypingDoubt(typed: line, fixed: "Send to sam@example.com pls."))], "a link, and then doubt about the rest")
        check(c.isEmpty, false, "nothing is sent before that is settled")
    }

    func testEditingKeys() {
        var c = TypingComposer()
        func edited(_ start: String, _ keys: [TypingKey]) -> [TypingEffect] {
            var c = TypingComposer(); type(&c, start)
            return press(&c, keys)
        }
        check(edited("helo", [.delete]), [.show("hel")], "Backspace")
        check(edited("helo", [.left, .text("l")]), [.show("hello", cursor: 4)], "left, then a letter goes in at the cursor")
        check(edited("helo", [.left, .text("l"), .end, .text("!")]), [.show("hello!")], "end")
        check(edited("one two three", [.deleteWord]), [.show("one two ")], "delete a word")
        check(edited("one two. ", [.deleteWord]), [.show("one ")], "and the punctuation after it")
        check(edited("one two three", [.wordLeft, .wordLeft, .deleteWord]), [.show("two three", cursor: 0)], "word by word")
        check(edited("one two three", [.wordLeft, .wordLeft, .deleteWordForward]), [.show("one  three", cursor: 4)], "delete the word ahead")
        check(edited("one two", [.wordLeft, .deleteRest]), [.show("one ")], "delete to the end")
        check(edited("one two", [.wordLeft, .deleteLine]), [.show("two", cursor: 0)], "delete to the start")
        check(edited("one", [.start, .deleteForward]), [.show("ne", cursor: 0)], "delete ahead")
        check(edited("one", [.start, .left]), [.show("one", cursor: 0)], "the start is the start")
        check(edited("hi 👋🏽", [.delete]), [.show("hi ")], "an emoji is one character")
        c = TypingComposer(); type(&c, "ab"); _ = press(&c, [.delete])
        check(press(&c, [.delete]), [.show("")], "deleting everything empties the line")
        check(c.key(.delete).handled, false, "and the next Backspace belongs to the app")
        c = TypingComposer(); type(&c, "helo thre"); _ = press(&c, [.enter])
        check(press(&c, [.delete]), [.show("helo thr")], "Backspace right after Enter goes back to the line")
        check(c.fixed(id: 1, text: "hello there", unsure: false).effects, [], "and the fix is dropped")
        check(press(&c, [.enter]), [.askFix(id: 2, typed: "helo thr")], "Enter asks again")
        c = TypingComposer(); type(&c, "one"); _ = press(&c, [.enter]); type(&c, "twoo"); _ = press(&c, [.delete])
        check(c.fixed(id: 1, text: "One", unsure: false).effects, [.commitFix(typed: "one", fixed: "One", unsure: false), .space, .show("two")],
               "Backspace works in what was typed ahead")
        c = TypingComposer(); type(&c, "one"); _ = press(&c, [.enter]); type(&c, "two"); _ = press(&c, [.enter, .delete, .text("p")])
        check(c.fixed(id: 1, text: "One", unsure: false).effects, [.commitFix(typed: "one", fixed: "One", unsure: false), .space, .show("twp")],
               "and reopens a line that was waiting")
        c = TypingComposer(); type(&c, "one"); _ = press(&c, [.enter]); type(&c, "x"); _ = press(&c, [.delete])
        check(c.pending, [], "nothing typed ahead is left")
        check(press(&c, [.delete]), [.show("on")], "and one more goes back to the line")
        c = TypingComposer(); type(&c, "one"); _ = press(&c, [.start]); type(&c, "a ")
        check(press(&c, [.enter]), [.askFix(id: 1, typed: "a one")], "the whole line is fixed, wherever the cursor is")
    }

    func testInATerminalAgent() {
        var c = TypingComposer()
        c = TypingComposer(); c.inAgent = true
        check(c.key(.text("2")).handled, false, "a digit picks from the agent's menu")
        type(&c, "/model opus"); check(c.isEmpty, true, "a slash command stays as typed to its end")
        _ = c.key(.enter); type(&c, "!git stauts"); check(c.isEmpty, true, "so does a ! command")
        _ = c.key(.enter); type(&c, "helo"); check(c.buffer, "helo", "the next line is fixed again")
    }
}
