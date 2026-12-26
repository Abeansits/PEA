import Cocoa
import InputMethodKit
import PEACore
import XCTest
@testable import NoBackspaceInputMethod

/// Stands in for the app being typed into, backed by an ordinary Mac text view.
private final class TextViewClient: NSObject, IMKTextInput {
    let view: NSTextView
    var app = "com.example.pea.typing-test"
    init(_ view: NSTextView) { self.view = view }

    private func plain(_ r: NSRange) -> NSRange { r.location == NSNotFound ? NSRange(location: NSNotFound, length: 0) : r }
    func insertText(_ s: Any!, replacementRange r: NSRange) { view.insertText(s!, replacementRange: plain(r)) }
    func setMarkedText(_ s: Any!, selectionRange: NSRange, replacementRange r: NSRange) {
        view.setMarkedText(s!, selectedRange: selectionRange, replacementRange: plain(r))
    }
    func selectedRange() -> NSRange { view.selectedRange() }
    func markedRange() -> NSRange { view.markedRange() }
    func attributedSubstring(from r: NSRange) -> NSAttributedString! { view.attributedSubstring(forProposedRange: r, actualRange: nil) }
    func length() -> Int { view.string.utf16.count }
    func characterIndex(for p: NSPoint, tracking m: IMKLocationToOffsetMappingMode, inMarkedRange i: UnsafeMutablePointer<ObjCBool>!) -> Int { NSNotFound }
    func attributes(forCharacterIndex i: Int, lineHeightRectangle r: UnsafeMutablePointer<NSRect>!) -> [AnyHashable: Any]! {
        r.pointee = view.firstRect(forCharacterRange: NSRange(location: view.selectedRange().location, length: 0), actualRange: nil)
        return [:]
    }
    func validAttributesForMarkedText() -> [Any]! { [] }
    func overrideKeyboard(withKeyboardNamed n: String!) {}
    func selectMode(_ m: String!) {}
    func supportsUnicode() -> Bool { true }
    func bundleIdentifier() -> String! { app }
    func windowLevel() -> CGWindowLevel { 0 }
    func supportsProperty(_ p: TSMDocumentPropertyTag) -> Bool { false }
    func uniqueClientIdentifierString() -> String! { "typing-test" }
    func string(from r: NSRange, actualRange a: NSRangePointer!) -> String! { attributedSubstring(from: r)?.string }
    func firstRect(forCharacterRange r: NSRange, actualRange a: NSRangePointer!) -> NSRect { .zero }
}

/// IMK only accepts its own client proxies, so the tests hand over the text view here instead.
private final class TestController: PEATypingController {
    var fake: TextViewClient!
    override func client() -> (any IMKTextInput & NSObjectProtocol)! { fake }
}

/// Real key events through the real controller into a real text view. No input source is switched on, no
/// keys are sent to other apps, and the windows are transparent and click-through.
final class TypingSessionTests: XCTestCase {
    private static let answers = [
        "teh cat": "The cat",
        "sat onthe mat": "sat on the mat",
        "sned it to sam@exmaple.com please": "Send it to sam@example.com please",
        "rebase onto feat/teh-fix tonite": "Rebase onto feat/the-fix tonight",
        "teh quikc fox": "the lazy fox",
    ]
    private static let window: NSWindow = {
        let window = NSWindow(contentRect: NSRect(x: 300, y: 500, width: 500, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        _ = TypingPanel.shared
        for w in NSApp.windows { w.alphaValue = 0 }
        window.orderFrontRegardless()
        return window
    }()

    private var view: NSTextView!
    private var client: TextViewClient!
    private var controller: TestController!
    private let store = "com.example.pea.typing-test"

    override func setUp() {
        view = NSTextView(frame: Self.window.contentView!.bounds)
        Self.window.contentView!.addSubview(view)
        client = TextViewClient(view)
        controller = TestController()
        controller.fake = client
        TypingPrefs.store = UserDefaults(suiteName: store)!
        TypingPrefs.store.removePersistentDomain(forName: store)
        PEATypingController.secureInput = { false }     // a locked screen counts as typing a password
        PEATypingController.hasModel = { true }
        PEATypingController.patience = 1.5
        LineFixer.shared.answer = { Self.answers[$0] ?? $0 }
    }

    override func tearDown() {
        XCTAssertTrue(NSApp.windows.filter(\.isVisible).allSatisfy { $0.alphaValue == 0 }, "nothing is ever visible")
        XCTAssertFalse(Self.window.isKeyWindow || TypingPanel.shared.isKey, "and it never takes the keyboard")
        TypingPanel.shared.hide(evenIfUnread: true)
        TypingPrefs.store.removePersistentDomain(forName: store)
        view.removeFromSuperview()
    }

    // MARK: Typing

    @discardableResult
    private func press(_ chars: String, _ code: UInt16 = 0, _ mods: NSEvent.ModifierFlags = []) -> Bool {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: 0, context: nil,
                                     characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        return controller.handle(event, client: client)
    }
    /// Keys the input method doesn't use go to the text view, as macOS would do.
    private func type(_ s: String) {
        for c in s where !press(String(c)) { view.insertText(String(c), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }
    private func enter(_ mods: NSEvent.ModifierFlags = []) -> Bool { press("\r", 36, mods) }
    private func tab() -> Bool { press("\t", 48) }
    private func backspace() -> Bool { press("\u{7F}", 51) }
    private func wait(_ seconds: Double, until done: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !done() { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    func testOneEnterFixesAndSends() {
        type("teh cat")
        XCTAssertTrue(view.hasMarkedText())
        XCTAssertEqual(view.string, "teh cat")
        XCTAssertFalse(enter(), "the app gets the Enter")
        XCTAssertEqual(view.string, "The cat")
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertFalse(TypingPanel.shared.isShown)
    }

    func testSettings() {
        TypingPrefs.showsEveryFix = true
        type("teh cat")
        _ = enter()
        XCTAssertTrue(TypingPanel.shared.isShown && TypingPanel.shared.text.contains("teh cat"))
        TypingPrefs.enterSends = false
        view.string = ""
        type("teh cat")
        XCTAssertTrue(enter())
        XCTAssertEqual(view.string, "The cat")
        XCTAssertFalse(enter(), "the second Enter sends")
    }

    func testEditingTheLine() {
        type("thdsi is mey firt")
        XCTAssertTrue(backspace())
        XCTAssertEqual(view.string, "thdsi is mey fir")
        for _ in 0..<3 { press("\u{F702}", 123, .option) }
        XCTAssertEqual(view.selectedRange().location, 6)
        type("X")
        XCTAssertEqual(view.string, "thdsi Xis mey fir")
        press("\u{F701}", 125)
        XCTAssertEqual(view.selectedRange().location, 17)
        XCTAssertTrue(press("\u{1B}", 53), "Esc")
        XCTAssertEqual(view.string, "thdsi Xis mey fir")
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertFalse(backspace(), "outside a line Backspace is the app's")
    }

    func testTabFixesWithoutSending() {
        type("teh cat")
        XCTAssertTrue(tab())
        XCTAssertEqual(view.string, "The cat")
    }

    func testStandsAside() {
        PEATypingController.secureInput = { true }
        type("hunter2 teh")
        XCTAssertFalse(view.hasMarkedText() || enter(), "while a password is typed")
        XCTAssertEqual(view.string, "hunter2 teh")
        PEATypingController.secureInput = { false }

        PEATypingController.hasModel = { false }
        type("teh cat")
        XCTAssertFalse(view.hasMarkedText() || enter(), "without a model")
        PEATypingController.hasModel = { true }

        TypingPrefs.toggle(client.app)
        type("teh cat")
        XCTAssertFalse(view.hasMarkedText() || backspace(), "switched off for the app")
    }

    func testStartsOffInTerminalsAndEditors() {
        for app in ["com.mitchellh.ghostty", "com.apple.Terminal"] { XCTAssertTrue(TypingPrefs.isOff(in: app), app) }
        for app in ["com.apple.MobileSMS", "com.apple.Notes", "com.apple.Safari"] { XCTAssertFalse(TypingPrefs.isOff(in: app), app) }
        TypingPrefs.toggle("com.mitchellh.ghostty")
        XCTAssertFalse(TypingPrefs.isOff(in: "com.mitchellh.ghostty"))
    }

    func testShortcutsAndMentionsReachTheApp() {
        type("teh cat")
        XCTAssertFalse(press("a", 0, .command))
        XCTAssertEqual(view.string, "teh cat")
        XCTAssertFalse(view.hasMarkedText())
        view.string = ""
        type("@sam teh cat")
        XCTAssertEqual(view.markedRange().location, 5, "the mention is the app's, the rest is a line")
    }

    // MARK: A slow or failing model

    func testASlowFixIsNotSent() {
        PEATypingController.patience = 0.05
        LineFixer.shared.answer = { try await Task.sleep(for: .milliseconds(300)); return Self.answers[$0] ?? $0 }
        type("teh cat")
        XCTAssertTrue(enter())
        XCTAssertTrue(view.hasMarkedText())
        wait(3) { !view.hasMarkedText() }
        XCTAssertEqual(view.string, "The cat")
        XCTAssertTrue(TypingPanel.shared.text.contains("isn't sent"), TypingPanel.shared.text)
    }

    func testTypingOnDuringASlowFix() {
        PEATypingController.patience = 0.05
        LineFixer.shared.answer = { try await Task.sleep(for: .milliseconds(200)); return Self.answers[$0] ?? $0 }
        type("teh cat"); _ = enter()
        type("sat onthe mat"); _ = enter()
        wait(3) { view.string.hasSuffix("on the mat") }
        XCTAssertEqual(view.string, "The cat sat on the mat")
        XCTAssertFalse(view.hasMarkedText())
    }

    func testLosingFocusKeepsTheText() {
        type("teh cat")
        controller.commitComposition(client)
        XCTAssertEqual(view.string, "teh cat")
        XCTAssertFalse(view.hasMarkedText())
    }

    func testAFailingModelKeepsWhatWasTyped() {
        struct Failure: Error {}
        LineFixer.shared.answer = { _ in throw Failure() }
        type("teh cat")
        XCTAssertTrue(enter(), "not sent")
        XCTAssertEqual(view.string, "teh cat")
        XCTAssertTrue(TypingPanel.shared.text.contains("what you typed"), TypingPanel.shared.text)
    }

    func testVeryLongTextIsLeftAlone() {
        let long = String(repeating: "teh cat ", count: LineFixer.maximumCharacters / 8 + 1)
        LineFixer.shared.answer = { _ in XCTFail("not asked"); return "" }
        type(long)
        _ = enter()
        XCTAssertEqual(view.string, long)
    }

    // MARK: Stops

    func testAWrongLinkStops() {
        type("sned it to sam@exmaple.com please")
        XCTAssertTrue(enter())
        XCTAssertEqual(view.string, "Send it to sam@example.com please")
        XCTAssertTrue(view.hasMarkedText())
        XCTAssertTrue(NSLocationInRange(view.selectedRange().location, (view.string as NSString).range(of: "sam@example.com")))
        XCTAssertTrue(TypingPanel.shared.text.contains("tab  sam@exmaple.com"), TypingPanel.shared.text)
        wait(0.7)
        XCTAssertFalse(enter(), "Enter takes the guess and sends")
        XCTAssertEqual(view.string, "Send it to sam@example.com please")
        XCTAssertFalse(TypingPanel.shared.isShown)
    }

    func testTabKeepsANameYouMeant() {
        type("rebase onto feat/teh-fix tonite"); _ = enter()
        wait(0.7)
        XCTAssertTrue(tab())
        XCTAssertEqual(view.string, "Rebase onto feat/teh-fix tonight")
        XCTAssertFalse(enter())
        XCTAssertEqual(view.string, "Rebase onto feat/teh-fix tonight")
    }

    func testTypingOnWithoutLookingKeepsTheLink() {
        type("sned it to sam@exmaple.com please"); _ = enter()
        type("ok")
        XCTAssertEqual(view.string, "Send it to sam@exmaple.com please ok")
        XCTAssertTrue(TypingPanel.shared.text.contains("kept  sam@exmaple.com"), TypingPanel.shared.text)
    }

    func testADoubtfulFixWaits() {
        type("teh quikc fox")
        XCTAssertTrue(enter())
        XCTAssertEqual(view.string, "the lazy fox")
        XCTAssertTrue(TypingPanel.shared.text.contains("not sure"), TypingPanel.shared.text)
        wait(0.7)
        XCTAssertTrue(tab())
        XCTAssertEqual(view.string, "teh quikc fox")
        XCTAssertFalse(enter())
        XCTAssertEqual(view.string, "teh quikc fox")
    }

    // MARK: Rex, played by a stand-in: a pane whose screen is the text view

    func testRex() {
        var program = "zsh", front = "s1", keys: [String] = [], blind = false
        let command = Rex.command, session = Rex.frontSession
        defer { Rex.command = command; Rex.frontSession = session }
        Rex.frontSession = { front }
        Rex.command = { [view] args in
            func json(_ o: Any) -> Data { try! JSONSerialization.data(withJSONObject: o) }
            switch args[0] {
            case "session": return front == "elsewhere" ? nil : json(["active_window_id": "w", "windows": [["window_id": "w", "focused_block_id": "p"]]])
            case "block": return json(["foreground": ["name": program]])
            case "capture":
                if blind { return Data() }
                return Data((Thread.isMainThread ? view!.string : DispatchQueue.main.sync { view!.string }).utf8)
            default: keys.append(args.last!); return Data()
            }
        }
        client.app = Rex.app
        for (name, session) in [("zsh", "s1"), ("sudo", "s2"), ("ssh", "s3"), ("claude", "elsewhere")] {
            view.string = ""; program = name; front = session
            type("git stauts")
            XCTAssertFalse(view.hasMarkedText() || enter(), "stays out of \(name) in \(session)")
        }
        program = "claude"; front = "s4"; view.string = ""
        type("teh cat")
        XCTAssertTrue(enter())
        XCTAssertEqual(view.string, "The cat")
        wait(3) { !keys.isEmpty }
        XCTAssertEqual(keys, ["enter"], "pressed in the pane once the line is there")
        keys = []; view.string = ""
        type("teh cat"); _ = enter(.shift)
        wait(3) { !keys.isEmpty }
        XCTAssertEqual(keys, ["shift+enter"])
        keys = []; view.string = ""; blind = true
        type("teh cat"); _ = enter()
        wait(3) { TypingPanel.shared.isShown }
        XCTAssertEqual(keys, [], "the line never showed up, so nothing is sent")
        XCTAssertTrue(TypingPanel.shared.text.contains("not sent"), TypingPanel.shared.text)
    }

    // MARK: The real model, where there is one

    func testTheRealModel() throws {
        try XCTSkipIf(TypingModel.missing != nil, TypingModel.missing ?? "")
        LineFixer.shared.answer = LineFixer.model
        PEATypingController.patience = 10
        for (typed, wanted) in [("teh meeting is at noon tomorow", "meeting is at noon tomorrow"), ("canyou sned me the adress", "send me the address")] {
            view.string = ""
            LineFixer.shared.wake()
            type(typed)
            wait(0.5)       // typing takes a while; the model gets ready meanwhile
            let start = Date()
            _ = enter()
            print("\(Int(Date().timeIntervalSince(start) * 1000)) ms: \(view.string)")
            XCTAssertTrue(view.string.lowercased().contains(wanted), view.string)
        }
    }
}
