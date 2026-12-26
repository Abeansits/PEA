import Foundation

/// A link, email, path or name the fixer wanted to change. No model can know
/// which was meant, so it stands in the line as typed and the typist is asked.
public struct TypingCheck: Equatable, Sendable {
    /// Characters into the fixed line.
    public var start: Int
    public var typed: String
    public var guess: String

    public init(start: Int, typed: String, guess: String) {
        self.start = start
        self.typed = typed
        self.guess = guess
    }
}

/// What to do with a language model's version of a typed line. The model only
/// suggests; these rules decide what may go in and what needs a look first.
public struct TypingFix: Equatable, Sendable {
    public let text: String
    /// Show it and wait, instead of sending it.
    public let unsure: Bool
    public let checks: [TypingCheck]

    /// Doubt a fix with a word that costs more than this per letter to
    /// explain from the typed keys. On typing the cut-off wasn't picked on it
    /// stopped at 30% of the wrong fixes and 1.4% of the good ones.
    static let doubtAbove = 2.0

    public init(typed: String, answer: String) {
        let fixed = Self.line(from: answer, typed: typed)
        (text, checks) = ExactWords.keep(typed: typed, fixed: fixed)
        guard text != typed else { unsure = false; return }
        // The typist settles the checks, so judge the line as if those were typed right.
        var meant = typed
        for c in checks { if let r = meant.range(of: c.typed) { meant.replaceSubrange(r, with: c.guess) } }
        unsure = Self.rule(typed: meant, fixed: fixed)
            ?? (SlipAlignment.worstWord(typed: meant, fixed: fixed) > Self.doubtAbove)
    }

    /// The model's answer as one line, or the typed line when the answer looks
    /// like a reply or lost part of the message.
    static func line(from answer: String, typed: String) -> String {
        var out = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        out = (out.split(whereSeparator: \.isNewline).first.map(String.init) ?? "").trimmingCharacters(in: .whitespaces)
        if let quote = out.first, out.count >= 2, out.last == quote, "\"'`".contains(quote),
           typed.first.map({ !"\"'`".contains($0) }) ?? true {
            out = out.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
        }
        func letters(_ s: String) -> Double { Double(s.filter { $0.isLetter || $0.isNumber }.count) }
        let tooLong = Double(out.count) > 1.6 * Double(typed.count) + 12
        return out.isEmpty || tooLong || letters(out) < 0.7 * letters(typed) ? typed : out
    }

    /// Cases that need no judgement: true to stop, false to pass, nil to weigh the slips.
    static func rule(typed: String, fixed: String) -> Bool? {
        let squeezed = fixed.replacingOccurrences(of: " ", with: "")
        for token in typed.split(whereSeparator: \.isWhitespace) {
            let token = token.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:()\"'"))
            if codeLike.found(in: token), !fixed.contains(token), !squeezed.contains(token) { return true }
        }
        if numberChanged(typed: typed, fixed: fixed) { return true }
        return words(typed) == words(fixed) ? false : nil   // only capitals or punctuation changed
    }

    private static let codeLike = Pattern(#"\w[/_@]\w|://"#)
    /// "1O00", "12.5O": a number with a letter O or l in it is still a number.
    private static let number = Pattern(#"[$€£]?\d[\dOoIl.,:-]+"#)

    private static func words(_ s: String) -> [String] {
        String(s.lowercased().map { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "'" ? $0 : " " }).split(separator: " ").map(String.init)
    }

    /// A number came out different, or out of nowhere. Lone digits inside words are ordinary slips.
    private static func numberChanged(typed: String, fixed: String) -> Bool {
        func digits(_ s: String) -> String { s.filter { $0.isASCII && $0.isNumber } }
        func money(_ s: String) -> Set<Character> { Set(s.filter { "$€£".contains($0) }) }
        if !money(fixed).isSubset(of: money(typed)) { return true }
        let was = digits(typed), now = digits(fixed)
        if was == now { return false }      // lists and times get spaces and colons
        if now.count >= was.count { return true }
        let kept = Set(fixed.split(whereSeparator: \.isWhitespace).map { digits(String($0)) })
        return typed.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:()\"'")) }
            .contains { number.matches($0) && !kept.contains(digits($0)) }
    }
}

/// Things only the typist can check: links, emails, paths, file names, @names.
enum ExactWords {
    private static let sites = "com|org|net|io|dev|ai|app|edu|gov|co|uk|se|tv|xyz|fm|gg|ly|sh|gl|cc|info|cloud"
    private static let words = "me|to|so|it|is|in|us|be|am|at|page|site|shop|store|blog"     // endings that are also words
    private static let files = "js|jsx|ts|tsx|mjs|py|rb|rs|swift|sh|sql|md|txt|json|ya?ml|toml|html|css|csv|xml|env|lock|"
        + "pdf|png|jpe?g|gif|svg|mp3|mp4|wav|zip|docx?|xlsx?|pptx?"
    private static let exact = Pattern(
        #"://|^www\.|\w[/_@]\w|^[~.]*/\w|^[@#]\w"#              // feat/fix, MAX_RETRIES, me@x, ~/notes, /api, @name
            + #"|\w\.(?:\#(sites)|\#(words)|\#(files))(?=$|[/?:#])"#
            + #"|\d\.\d+\.\d|^\.[a-z]|^[a-z][\w.-]*:\d{2,5}(?=$|/)"#)     // 1.2.3, .env, localhost:8080
    /// "don/t", "w/2", "meet@7", ".thanks": exact only if the fixer writes something exact there too.
    private static let maybe = Pattern(#"[\w']+[/@][\w']+|\.\w+"#)
    /// "going.to": two words if the fixer writes two.
    private static let wordy = Pattern(#"[\w'-]+\.(?:\#(words))"#)
    private static let trim = Set("\"'“”‘’()[]<>,!?;:.")

    /// Where the exact things are, without the punctuation around them.
    private static func find(_ line: [Character]) -> [Range<Int>] {
        var out: [Range<Int>] = [], i = 0
        while i < line.count {
            guard !line[i].isWhitespace else { i += 1; continue }
            var start = i
            while i < line.count, !line[i].isWhitespace { i += 1 }
            var end = i
            while start < end, line[start] != ".", trim.contains(line[start]) { start += 1 }
            while end > start, trim.contains(line[end - 1]) { end -= 1 }
            if start < end, exact.found(in: String(line[start..<end])) { out.append(start..<end) }
        }
        return out
    }

    /// The part of `line` lined up with `span` on the other side.
    private static func partner(_ span: Range<Int>, _ pairs: [(Int, Int)], _ line: [Character]) -> Range<Int>? {
        let hits = pairs.filter { span.contains($0.0) }.map(\.1)
        guard var start = hits.min(), var end = hits.max().map({ $0 + 1 }) else { return nil }
        let taken = Set(pairs.map(\.1))
        func stray(_ i: Int) -> Bool { !taken.contains(i) && !line[i].isWhitespace && !trim.contains(line[i]) && line[i] != "-" }
        while end < line.count, stray(end) { end += 1 }
        while start > 0, stray(start - 1) { start -= 1 }
        return start..<end
    }

    /// The fix with every exact thing put back as typed, and the ones worth asking about.
    static func keep(typed typedLine: String, fixed fixedLine: String) -> (String, [TypingCheck]) {
        let typed = Array(typedLine), fixed = Array(fixedLine)
        let mine = find(typed), theirs = find(fixed)
        if mine.map({ String(typed[$0]) }) == theirs.map({ String(fixed[$0]) }) { return (fixedLine, []) }
        func low(_ s: [Character]) -> [Character] { let l = Array(String(s).lowercased()); return l.count == s.count ? l : s }
        var pairs: [(Int, Int)] = []    // letters that belong together
        for step in SlipAlignment(typed: low(typed), meant: low(fixed)).steps where step.typed.count == step.meantTo - step.meantFrom {
            pairs += zip(step.typed, step.meantFrom..<step.meantTo)
        }
        var swaps: [(typed: Range<Int>, fixed: Range<Int>)] = []
        func add(_ t: Range<Int>?, _ f: Range<Int>?) {
            guard let t, let f, !swaps.contains(where: { $0.typed.overlaps(t) || $0.fixed.overlaps(f) }) else { return }
            swaps.append((t, f))
        }
        // First: the fixer's idea of where it starts and ends copes with run-together words.
        for span in theirs { add(partner(span, pairs.map { ($0.1, $0.0) }, typed), span) }
        for span in mine {
            let word = String(typed[span]), there = partner(span, pairs, fixed)
            if maybe.matches(word) || (wordy.matches(word) && there.map { fixed[$0].contains(" ") } == true) { continue }
            add(span, there)
        }
        var text: [Character] = [], checks: [TypingCheck] = [], end = 0
        func isWord(_ c: Character?) -> Bool { c.map { $0.isLetter || $0.isNumber } ?? false }
        for (t, f) in swaps.sorted(by: { $0.fixed.lowerBound < $1.fixed.lowerBound }) {
            let was = String(typed[t]), guess = String(fixed[f])
            let joined = guess.filter { !$0.isWhitespace }.lowercased()
            if was.lowercased() == joined, joined != guess.lowercased() { continue }    // "home.lock the door": only a missing space
            text += fixed[end..<f.lowerBound]
            if isWord(text.last), t.lowerBound > 0, typed[t.lowerBound - 1].isWhitespace { text.append(" ") }
            if was.lowercased() != guess.lowercased() {     // only capitals changed: put them back, nothing to ask
                checks.append(TypingCheck(start: text.count, typed: was, guess: guess))
            }
            text += Array(was)
            end = f.upperBound
            if end < fixed.count, isWord(fixed[end]), t.upperBound < typed.count, typed[t.upperBound].isWhitespace { text.append(" ") }
        }
        return (String(text + fixed[end...]), checks)
    }
}

/// A case-insensitive regular expression that is known to compile.
private struct Pattern: @unchecked Sendable {
    private let regex: NSRegularExpression
    init(_ pattern: String) { regex = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive) }
    func found(in s: String) -> Bool { regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    func matches(_ s: String) -> Bool {
        let all = NSRange(s.startIndex..., in: s)
        return regex.matches(in: s, range: all).contains { $0.range == all }
    }
}
