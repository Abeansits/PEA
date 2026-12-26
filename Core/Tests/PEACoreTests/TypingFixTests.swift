import XCTest
@testable import PEACore

final class TypingFixTests: XCTestCase {
    /// typed, the model's answer, what stands in the line, what is asked
    private let asked: [(String, String, String, [(String, String)])] = [
        ("send it to sam@exmaple.com please", "Send it to sam@example.com please.",
         "Send it to sam@exmaple.com please.", [("sam@exmaple.com", "sam@example.com")]),
        ("mailsam@exmaple.comnow", "mail sam@example.com now",
         "mail sam@exmaple.com now", [("sam@exmaple.com", "sam@example.com")]),
        ("see https;//github.com/foo/bra ok", "see https://github.com/foo/bra ok",
         "see https;//github.com/foo/bra ok", [("https;//github.com/foo/bra", "https://github.com/foo/bra")]),
        ("go to gihtub.com and sing in", "Go to github.com and sign in",
         "Go to gihtub.com and sign in", [("gihtub.com", "github.com")]),
        ("rebase onto feat/teh-fix", "Rebase onto feat the fix",
         "Rebase onto feat/teh-fix", [("feat/teh-fix", "feat the fix")]),
        ("sam2example.com ok", "sam@example.com ok",
         "sam2example.com ok", [("sam2example.com", "sam@example.com")]),
        ("its on localhsot:8080 now", "It's on localhost:8080 now",
         "It's on localhsot:8080 now", [("localhsot:8080", "localhost:8080")]),
        ("fix teh read.me now", "Fix the readme now",
         "Fix the read.me now", [("read.me", "readme")]),
        ("split it 50%/50% ok", "Split it 50/50 ok",
         "Split it 50%/50% ok", [("50%/50%", "50/50")]),
        ("put it in .evn now", "Put it in .env now",
         "Put it in .evn now", [(".evn", ".env")]),
        ("the flie is foo.js on", "the file is foo.json",
         "the file is foo.js on", [("foo.js on", "foo.json")]),
        ("its at gthub.com/a and gihtub.com/b", "It's at github.com/a and github.com/b.",
         "It's at gthub.com/a and gihtub.com/b.", [("gthub.com/a", "github.com/a"), ("gihtub.com/b", "github.com/b")]),
    ]

    func testLinksStayAsTypedAndAreAskedAbout() {
        for (typed, answer, text, checks) in asked {
            let (got, found) = ExactWords.keep(typed: typed, fixed: answer)
            XCTAssertEqual(got, text)
            XCTAssertEqual(found.map(\.typed), checks.map(\.0), typed)
            XCTAssertEqual(found.map(\.guess), checks.map(\.1), typed)
            for c in found { XCTAssertEqual(String(Array(got)[c.start..<(c.start + c.typed.count)]), c.typed) }
        }
    }

    func testOrdinaryLinesAreNeverAskedAbout() {
        for (typed, answer) in [
            ("teh cat", "The cat"),
            ("go home.lock teh door", "Go home. Lock the door"),
            ("im back.co worker is here", "I'm back. coworker is here."),
            ("im back.co worker is here", "I'm back. Co-worker is here."),
            ("w/2 kids its hrad", "With 2 kids it's hard."),
            ("meet@7 or so", "Meet at 7 or so."),
            ("ok .thansk", "OK. Thanks"),
            ("im goign.to teh shop", "I'm going to the shop"),
            ("i saw it.me too", "I saw it. Me too"),
            ("its at9:30 ok", "It's at 9:30, ok"),
            ("im done.so lets go", "I'm done. So let's go."),
            ("we don/t have it", "We don't have it"),
            ("tehand/or bit", "the and/or bit"),
            ("see github.com/a/b now", "See github.com/a/b now."),
            ("meet at 5pm,ok?", "Meet at 5pm, ok?"),
        ] {
            let (text, checks) = ExactWords.keep(typed: typed, fixed: answer)
            XCTAssertEqual(text, answer)
            XCTAssertEqual(checks, [])
        }
    }

    func testChangedCapitalsArePutBackWithoutAsking() {
        let fix = TypingFix(typed: "github.com/Sam/x is up", answer: "GitHub.com/sam/x is up.")
        XCTAssertEqual(fix.text, "github.com/Sam/x is up.")
        XCTAssertEqual(fix.checks, [])
    }

    func testAnswersThatAreNotAFixAreDropped() {
        let typed = "can yuo help me wiht this"
        for answer in ["", "  \n", "Sure! I can help you with that. What do you need help with today, and by when?", "Help."] {
            XCTAssertEqual(TypingFix(typed: typed, answer: answer).text, typed)
        }
        XCTAssertEqual(TypingFix(typed: typed, answer: "\"Can you help me with this\"\nLet me know!").text, "Can you help me with this")
        XCTAssertEqual(TypingFix(typed: "\"teh end\"", answer: "\"the end\"").text, "\"the end\"")
    }

    func testDoubt() {
        func unsure(_ typed: String, _ answer: String) -> Bool { TypingFix(typed: typed, answer: answer).unsure }
        XCTAssertFalse(unsure("teh quikc borwn fox", "The quick brown fox."))
        XCTAssertFalse(unsure("yeahsoineedtotype", "Yeah, so I need to type"))
        XCTAssertFalse(unsure("tehthe meeting", "the meeting"))
        XCTAssertFalse(unsure("see you soon", "See you soon!"))
        XCTAssertTrue(unsure("teh quikc fox", "the lazy fox"), "a word the keys don't explain")
        XCTAssertTrue(unsure("it costs 1O00", "it costs 1000"), "a number changed")
        XCTAssertTrue(unsure("it costs 20", "it costs $20"), "a currency from nowhere")
        XCTAssertFalse(unsure("at 930 or 1000", "at 9:30 or 10:00"))
    }

    func testRealSlipsAreCheaperThanARewrite() {
        func cost(_ typed: String, _ meant: String) -> Double { SlipAlignment(typed: Array(typed), meant: Array(meant)).cost }
        XCTAssertEqual(cost("see you soon", "see you soon."), 0)
        XCTAssertLessThan(cost("im ion a okane", "i'm on a plane"), cost("im ion a okane", "i'm in a canoe") / 2)
        XCTAssertLessThanOrEqual(cost("tehthe quick", "the quick"), 5, "retyping a word is one event")
        XCTAssertEqual(cost("yeahsoineedtotype", "yeah so i need to type"), 5, "a missed space is cheap")
        XCTAssertEqual(cost("", ""), 0)
        XCTAssertGreaterThan(cost("abc", ""), 0)
        XCTAssertGreaterThan(cost("", "abc"), 0)
    }

    func testEmojiAndEmptyLines() {
        XCTAssertEqual(TypingFix(typed: "", answer: "").text, "")
        let fix = TypingFix(typed: "👋🏽 go to gihtub.com", answer: "👋🏽 Go to github.com")
        XCTAssertEqual(fix.text, "👋🏽 Go to gihtub.com")
        XCTAssertEqual(fix.checks, [TypingCheck(start: 8, typed: "gihtub.com", guess: "github.com")])
    }
}
