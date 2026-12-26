import Foundation

/// What a key means to the typer. The controller maps NSEvents to these.
public enum TypingKey: Equatable, Sendable {
    case text(String)
    case enter      // fix the line and pass the Enter on; stops first when the fix is in doubt
    case tab        // fix the line without passing anything on; at a stop, swap to the other version
    case escape     // keep exactly what was typed
    case delete, deleteForward, deleteWord, deleteWordForward, deleteLine, deleteRest
    case left, right, wordLeft, wordRight, start, end
    case page       // Page Up and Down: nothing to do in one line
    case shortcut   // ⌘/⌃ combinations that belong to the app

    public var deletes: Bool {
        switch self {
        case .delete, .deleteForward, .deleteWord, .deleteWordForward, .deleteLine, .deleteRest: return true
        default: return false
        }
    }

    /// The ordinary editing keys, on a piece of text with a cursor. False when there is nothing to do.
    public func edit(_ text: inout [Character], _ cursor: inout Int) -> Bool {
        let was = cursor
        func inWord(_ i: Int) -> Bool { text[i].isLetter || text[i].isNumber }
        var back = cursor, ahead = cursor
        while back > 0, !inWord(back - 1) { back -= 1 }
        while back > 0, inWord(back - 1) { back -= 1 }
        while ahead < text.count, !inWord(ahead) { ahead += 1 }
        while ahead < text.count, inWord(ahead) { ahead += 1 }
        switch self {
        case .left: cursor = max(0, cursor - 1)
        case .right: cursor = min(text.count, cursor + 1)
        case .wordLeft: cursor = back
        case .wordRight: cursor = ahead
        case .start: cursor = 0
        case .end: cursor = text.count
        case .delete: cursor = max(0, cursor - 1)
        case .deleteWord: cursor = back
        case .deleteLine: cursor = 0
        case .deleteForward: ahead = min(text.count, cursor + 1)
        case .deleteRest: ahead = text.count
        case .deleteWordForward: break
        default: return false
        }
        guard deletes else { return cursor != was }
        let gone: Range<Int>
        switch self {
        case .delete, .deleteWord, .deleteLine: gone = cursor..<was
        default: gone = cursor..<ahead
        }
        text.removeSubrange(gone)
        return !gone.isEmpty
    }
}

/// Stopped at such a word, with the guess filled in and the cursor on the slip. Enter accepts what is
/// shown, Tab swaps in the other version. After Tab, an arrow or a delete key, typing edits the word.
public struct TypingRepair: Equatable, Sendable {
    public var before: String      // the line up to the word
    public var word: String        // as shown now
    public var cursor: Int         // characters into the word
    public var after: String
    public var typed: String
    public var guess: String
    public var touched = false     // someone is looking
    public var other: String { word == guess ? typed : guess }
}

/// Stopped at a whole line the fixer isn't sure of. Enter accepts what is shown, Tab swaps.
public struct TypingDoubt: Equatable, Sendable {
    public var typed: String
    public var fixed: String
    public var showsTyped = false
    public var line: String { showsTyped ? typed : fixed }
    public var other: String { showsTyped ? fixed : typed }
}

public enum TypingEffect: Equatable, Sendable {
    case show(String, cursor: Int? = nil)                       // underlined line; no cursor: at the end
    case commitRaw(String)
    case space                                                  // between a fixed line and the next one
    case askFix(id: Int, typed: String)
    case commitFix(typed: String, fixed: String, unsure: Bool)
    case check(TypingRepair)                                // the line, with the cursor on a word
    case doubt(TypingDoubt)                                 // the line, not sure about it
    case kept([TypingCheck])                                // left as typed without asking
}

/// The whole behaviour of the input method, with no AppKit in it so it can be tested.
public struct TypingComposer {
    public private(set) var buffer = ""
    private var cursor = 0                  // characters into the buffer
    /// Typed while a fix is in flight. Every entry but the last was finished with Enter.
    public private(set) var pending: [String] = []
    public private(set) var inFlight: Int?
    private var lastID = 0
    private var plainWord = false           // after "@", "/", "#", ":" ...: the app gets this word as is
    private var joinUntil = Date.distantPast // typing straight on after a fix: put a space in between
    public private(set) var repair: TypingRepair?
    public private(set) var doubt: TypingDoubt?
    private var checks: [TypingCheck] = []        // still to come on this line
    private var answers: [String: String] = [:]     // settled on this line: the same slip isn't asked about twice
    private var landing = Self.landing
    private var checkUnsure = false
    private var stoppedAt = Date.distantPast
    public private(set) var sending = false             // this line was finished with Enter, so the app gets that Enter
    private var trusted = false             // edited by hand after a stop: goes out as it stands
    /// Off: Enter only fixes the line, and a second Enter goes to the app.
    public var enterSends = true
    /// In a terminal agent: digits pick from menus, and "/" or "!" starts a command that runs to the end of the line.
    public var inAgent = false
    private var plainLine = false

    public init() {}

    static let joinWindow: TimeInterval = 10
    /// Keys this soon after a stop were typed without seeing it, so they start the next line.
    /// After the first stop on a line they are looking, and only a double tap is ignored.
    static let landing: TimeInterval = 0.6
    static let doubleTap: TimeInterval = 0.2
    static let sigils: Set<Character> = ["@", "/", "#", ":", "~", "\\", "$", "!"]

    public var isEmpty: Bool { buffer.isEmpty }

    /// Returns whether the key was used up, and what to do. `false` hands the key to the app.
    public mutating func key(_ key: TypingKey, now: Date = Date()) -> (handled: Bool, effects: [TypingEffect]) {
        if repair != nil { return checkKey(key, now) }
        if doubt != nil { return doubtKey(key, now) }
        let join = now < joinUntil
        defer { joinUntil = .distantPast }

        if buffer.isEmpty {
            switch key {
            case .text(let s):
                // Lines start with a letter or digit. A word that starts with "@", "/", "#" or ":" goes
                // straight to the app, so @mentions and slash commands still open their menus.
                guard let c = s.first else { return (false, []) }
                if inAgent {
                    if c == "/" || c == "!" { plainLine = true }
                    if plainLine || c.isNumber { return (false, []) }
                }
                if plainWord || Self.sigils.contains(c) {
                    plainWord = !c.isWhitespace
                    return (false, [])
                }
                guard c.isLetter || c.isNumber else { return (false, []) }
                buffer = s
                cursor = s.count
                return (true, (join ? [.space] : []) + [.show(buffer)])
            case _ where key.deletes:
                return (false, [])
            default:
                plainWord = false
                if [.enter, .escape, .shortcut].contains(key) { plainLine = false }
                return (false, [])
            }
        }

        switch key {
        case .text(let s):
            if inFlight != nil {
                pending.append((pending.popLast() ?? "") + s)
                return (true, [])
            }
            var line = Array(buffer)
            line.insert(contentsOf: Array(s), at: cursor)
            buffer = String(line)
            cursor = min(cursor + s.count, buffer.count)
            return (true, [showLine()])
        case .enter, .tab:
            if inFlight != nil {
                // Finishes the waiting line; it is fixed as soon as this one is done. An Enter with
                // nothing typed is dropped: the fix should be seen before it is sent.
                if let line = pending.last, !Self.isBlank(line) { pending.append("") }
                return (true, [])
            }
            sending = key == .enter && enterSends
            if trusted { return passOn(takeRaw(), key) }
            return passOn(finishLine(), key)
        case .escape:
            return (true, takeRaw())
        case .shortcut:
            return (false, abandon(now: now))
        case .page:
            return (true, [])
        default:
            if inFlight != nil {
                guard pending.isEmpty else {
                    if key.deletes { editPending(key) }
                    return (true, [])
                }
                inFlight = nil      // going back to a line that is being fixed: they aren't done with it
            }
            var line = Array(buffer)
            _ = key.edit(&line, &cursor)
            buffer = String(line)
            return (true, [showLine()])
        }
    }

    private func showLine() -> TypingEffect { .show(buffer, cursor: cursor == buffer.count ? nil : cursor) }

    /// Deleting in what was typed ahead, which isn't on screen yet: from its end only.
    private mutating func editPending(_ key: TypingKey) {
        if pending.count > 1, pending.last == "" { pending.removeLast() }   // reopens the line before it
        var line = Array(pending.removeLast()), end = line.count
        _ = key.edit(&line, &end)
        if !line.isEmpty || !pending.isEmpty { pending.append(String(line)) }
    }

    /// The fix came back (`nil`: no fixer, so keep what was typed). Stale answers are ignored.
    /// Not handled: the line is in and the Enter that finished it now goes to the app. That is only
    /// possible while the app is still waiting on that key, so not for a `late` answer.
    public mutating func fixed(id: Int, text: String?, unsure: Bool, checks: [TypingCheck] = [], late: Bool = false,
                        now: Date = Date()) -> (handled: Bool, effects: [TypingEffect]) {
        guard inFlight == id else { return (true, []) }
        if late { sending = false }
        guard let text, !text.isEmpty else { return (true, takeRaw()) }
        // Already typing the next line: don't pull the cursor away, the word stays as typed.
        guard pending.allSatisfy(Self.isBlank) else { return (true, commit(text, unsure: unsure, kept: checks, now)) }
        pending = []
        answers = [:]
        landing = Self.landing
        inFlight = nil
        checkUnsure = unsure
        self.checks = checks
        return passOn(nextCheck(text, from: 0, now), .enter)
    }

    /// The line is in: does the app get the Enter too?
    private mutating func passOn(_ effects: [TypingEffect], _ key: TypingKey) -> (handled: Bool, effects: [TypingEffect]) {
        guard key == .enter, sending, buffer.isEmpty else { return (true, effects) }
        sending = false
        joinUntil = .distantPast
        return (false, effects)
    }

    private mutating func commit(_ text: String, unsure: Bool, kept: [TypingCheck] = [], _ now: Date) -> [TypingEffect] {
        let typed = buffer
        reset()
        if pending.allSatisfy(Self.isBlank) { joinUntil = now.addingTimeInterval(Self.joinWindow) }
        return [.commitFix(typed: typed, fixed: text, unsure: unsure)] + (kept.isEmpty ? [] : [.kept(kept)]) + resumePending()
    }

    /// Focus moved or a shortcut was pressed: never lose text, never wait for the model.
    public mutating func abandon(now: Date = Date()) -> [TypingEffect] {
        joinUntil = .distantPast
        guard !buffer.isEmpty else { return [] }
        var all = buffer
        if let r = repair { all = r.before + (seen(now) ? r.word : r.typed) + r.after }
        if let d = doubt { all = d.line }
        for line in pending where !Self.isBlank(line) {
            all += (all.last?.isWhitespace == true ? "" : " ") + line.drop(while: \.isWhitespace)
        }
        reset()
        pending = []
        plainWord = false
        return [.commitRaw(all)]
    }

    // MARK: Stopping when in doubt

    /// Has the stop been on screen long enough to be noticed?
    private func seen(_ now: Date) -> Bool { repair?.touched == true || now.timeIntervalSince(stoppedAt) >= landing }

    /// Stop at the next word to check, or finish the line when there are none left.
    /// `from`: characters of `line` that are settled.
    private mutating func nextCheck(_ line: String, from: Int, _ now: Date) -> [TypingEffect] {
        var all = Array(line), from = from
        while let c = checks.first {
            checks.removeFirst()
            let end = c.start + c.typed.count
            guard c.start >= from, end <= all.count, String(all[c.start..<end]) == c.typed else { continue }
            if let answer = answers[c.typed] {
                all.replaceSubrange(c.start..<end, with: Array(answer))
                from = c.start + answer.count
                shiftChecks(answer.count - c.typed.count)
                continue
            }
            stoppedAt = now
            repair = TypingRepair(before: String(all[..<c.start]), word: c.guess, cursor: Self.slip(c.guess, c.typed),
                            after: String(all[end...]), typed: c.typed, guess: c.guess)
            return [.check(repair!)]
        }
        let line = String(all)
        guard checkUnsure, line != buffer else { return commit(line, unsure: false, now) }
        stoppedAt = now
        doubt = TypingDoubt(typed: buffer, fixed: line)
        return [.doubt(doubt!)]
    }

    private mutating func shiftChecks(_ by: Int) { for i in checks.indices { checks[i].start += by } }

    /// Where the cursor lands: right behind the first stretch that differs from the other version.
    private static func slip(_ shown: String, _ other: String) -> Int {
        let t = Array(shown), g = Array(other)
        let head = zip(t, g).prefix { $0 == $1 }.count
        let tail = zip(t.dropFirst(head).reversed(), g.dropFirst(head).reversed()).prefix { $0 == $1 }.count
        return t.count - tail
    }

    private mutating func checkKey(_ key: TypingKey, _ now: Date) -> (handled: Bool, effects: [TypingEffect]) {
        guard var r = repair else { return (false, []) }
        let seen = seen(now)
        var word = Array(r.word)
        switch key {
        case .enter:
            return seen ? passOn(settle(now), key) : (true, [])
        case .tab:
            guard seen else { return (true, []) }
            let other = r.other
            r.cursor = Self.slip(other, r.word)
            r.word = other
        case .escape:
            return (true, takeRaw())
        case .shortcut:
            return (false, abandon(now: now))
        case .text(let s):
            guard r.touched else {      // typing on: the next line
                pending = [s]
                guard !seen else { return (true, commit(r.before + r.word + r.after, unsure: checkUnsure, kept: checks, now)) }
                let kept = [TypingCheck(start: r.before.count, typed: r.typed, guess: r.guess)] + checks
                return (true, commit(r.before + r.typed + r.after, unsure: checkUnsure, kept: kept, now))
            }
            word.insert(contentsOf: Array(s), at: r.cursor)
            r.cursor += s.count
            r.word = String(word)
        case .page:
            return (true, [])
        default:
            _ = key.edit(&word, &r.cursor)
            r.word = String(word)
        }
        r.touched = true
        repair = r
        return (true, [.check(r)])
    }

    /// This word is done: on to the next one.
    private mutating func settle(_ now: Date) -> [TypingEffect] {
        guard let r = repair else { return [] }
        repair = nil
        shiftChecks(r.word.count - r.typed.count)
        answers[r.typed] = r.word
        landing = Self.doubleTap
        return nextCheck(r.before + r.word + r.after, from: r.before.count + r.word.count, now)
    }

    private mutating func doubtKey(_ key: TypingKey, _ now: Date) -> (handled: Bool, effects: [TypingEffect]) {
        guard var d = doubt else { return (false, []) }
        let seen = seen(now)
        switch key {
        case .enter:
            return seen ? passOn(commit(d.line, unsure: false, now), key) : (true, [])
        case .tab:
            guard seen else { return (true, []) }
            d.showsTyped.toggle()
            doubt = d
            return (true, [.doubt(d)])
        case .escape:
            return (true, takeRaw())
        case .shortcut:
            return (false, abandon(now: now))
        case .page:
            return (true, [])
        case .text(let s):
            pending = [s]
            return (true, commit(d.line, unsure: !seen, now))
        default:
            // Editing by hand: from here it is an ordinary line, but one nobody second-guesses.
            doubt = nil
            trusted = true
            var line = Array(d.line)
            cursor = line.count
            _ = key.edit(&line, &cursor)
            buffer = String(line)
            return (true, [showLine()])
        }
    }

    /// Enter: ask for a fix, or keep a line with no letters in it.
    private mutating func finishLine() -> [TypingEffect] {
        guard buffer.contains(where: \.isLetter) else { return takeRaw() }
        lastID += 1
        inFlight = lastID
        return [.askFix(id: lastID, typed: buffer)]
    }

    private mutating func takeRaw() -> [TypingEffect] {
        let typed = buffer
        reset()
        return [.commitRaw(typed)] + resumePending()
    }

    /// Start on what was typed while waiting: its own line, a space after the last one.
    private mutating func resumePending() -> [TypingEffect] {
        guard let line = pending.first, !Self.isBlank(line) else {
            pending = []
            return []
        }
        pending.removeFirst()
        let finished = !pending.isEmpty
        buffer = String(line.drop(while: \.isWhitespace))
        cursor = buffer.count
        return [.space, .show(buffer)] + (finished ? finishLine() : [])
    }

    private static func isBlank(_ s: String) -> Bool { s.allSatisfy(\.isWhitespace) }

    private mutating func reset() {
        buffer = ""
        inFlight = nil
        cursor = 0
        repair = nil
        doubt = nil
        trusted = false
        checks = []
    }
}
