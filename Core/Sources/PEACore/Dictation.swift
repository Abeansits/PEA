import Foundation

// MARK: Flow

/// When dictation records and when it stops. The app feeds it key and menu
/// events and does what it says; the timing rules live here so they can be
/// tested without a microphone.
public struct DictationFlow: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        /// Records while the shortcut is held.
        case hold
        /// Started from the menu: records until told to stop.
        case latched
    }

    public enum State: Equatable, Sendable {
        case idle
        case recording(Mode, since: TimeInterval)
        /// Recording has stopped; the text is being finished and inserted.
        case finishing
    }

    public enum Event: Equatable, Sendable {
        case shortcutPressed(at: TimeInterval)
        case shortcutReleased(at: TimeInterval)
        /// Start Dictation / Stop Dictation in the menu.
        case menuToggled(at: TimeInterval)
        /// Escape, sleep, a lost microphone.
        case cancelled
        /// The recording hit `maximumDuration`.
        case timedOut
        /// The text was inserted, or there was none.
        case finished
    }

    public enum Effect: Equatable, Sendable {
        case startRecording
        /// Stop recording, finish the text and insert it.
        case finishAndInsert
        /// Stop recording and throw the audio away.
        case discard
    }

    /// A shorter press is a slip of the finger, not dictation.
    public static let minimumHold: TimeInterval = 0.25
    /// Nobody holds a key this long on purpose.
    public static let maximumDuration: TimeInterval = 300

    public private(set) var state: State = .idle

    public init() {}

    public var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }

    public mutating func handle(_ event: Event) -> Effect? {
        switch (state, event) {
        case (.idle, .shortcutPressed(let time)):
            state = .recording(.hold, since: time)
            return .startRecording
        case (.idle, .menuToggled(let time)):
            state = .recording(.latched, since: time)
            return .startRecording

        // The shortcut ends a recording the menu started.
        case (.recording(.latched, _), .shortcutPressed):
            state = .finishing
            return .finishAndInsert
        // A repeat of the press that started it.
        case (.recording(.hold, _), .shortcutPressed):
            return nil
        case (.recording(.hold, let since), .shortcutReleased(let time)):
            if time - since < Self.minimumHold {
                state = .idle
                return .discard
            }
            state = .finishing
            return .finishAndInsert
        // The release of the press that ended a latched recording.
        case (.recording(.latched, _), .shortcutReleased):
            return nil
        case (.recording, .menuToggled), (.recording, .timedOut):
            state = .finishing
            return .finishAndInsert

        case (.recording, .cancelled), (.finishing, .cancelled):
            state = .idle
            return .discard
        case (.finishing, .finished):
            state = .idle
            return nil

        default:
            return nil
        }
    }
}

// MARK: Transcript

/// Builds the text from a recognizer's results: finished pieces are kept,
/// and the piece still being heard is replaced by each new guess.
public struct TranscriptAssembler: Equatable, Sendable {
    private var finalized = ""
    private var volatile = ""

    public init() {}

    public mutating func add(_ text: String, isFinal: Bool) {
        if isFinal {
            finalized += text
            volatile = ""
        } else {
            volatile = text
        }
    }

    /// Everything heard so far, guesses included.
    public var text: String {
        (finalized + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isEmpty: Bool { text.isEmpty }
}

// MARK: Cleanup

/// A word the recognizer gets wrong, and how to write it.
public struct VocabularyEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    /// What the recognizer writes, e.g. "pool request".
    public var heard: String
    /// What it should be, e.g. "pull request".
    public var written: String

    public init(id: UUID = UUID(), heard: String, written: String) {
        self.id = id
        self.heard = heard
        self.written = written
    }
}

/// The cleanup that always runs. It only does what can't change the
/// meaning: hesitation sounds, your own replacements, and spacing.
/// "You know", "like" and repeated words are left alone, because people
/// say those on purpose too.
public struct TranscriptCleaner: Sendable {
    public var removesFillers: Bool
    public var vocabulary: [VocabularyEntry]

    /// Sounds, not words. Nothing here means anything when it's left out.
    public static let fillers: Set<String> = ["um", "umm", "uh", "uhh", "uhm", "er", "erm"]

    public init(removesFillers: Bool = true, vocabulary: [VocabularyEntry] = []) {
        self.removesFillers = removesFillers
        self.vocabulary = vocabulary
    }

    public func clean(_ text: String) -> String {
        var tokens = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if removesFillers {
            tokens = Self.droppingFillers(tokens)
        }
        var result = tokens.joined(separator: " ")
        for entry in vocabulary.sorted(by: { $0.heard.count > $1.heard.count }) {
            result = Self.replacing(entry.heard, with: entry.written, in: result)
        }
        return Self.tidied(result)
    }

    private static let sentenceEnds: Set<Character> = [".", "!", "?"]

    private static func droppingFillers(_ tokens: [String]) -> [String] {
        var kept: [String] = []
        var capitalizeNext = false
        for token in tokens {
            let core = token.trimmingCharacters(in: .punctuationCharacters).lowercased()
            guard fillers.contains(core) else {
                kept.append(capitalizeNext ? capitalizingFirst(token) : token)
                capitalizeNext = false
                continue
            }
            let startsSentence = kept.last.map { last in last.last.map(sentenceEnds.contains) ?? false } ?? true
            if startsSentence {
                capitalizeNext = true
            }
            guard let trailing = token.last, let last = kept.last else { continue }
            if sentenceEnds.contains(trailing), !startsSentence {
                // "ship it, um." keeps the full stop: "ship it."
                kept[kept.count - 1] = (last.hasSuffix(",") ? String(last.dropLast()) : last) + String(trailing)
            } else if trailing == ",", last.hasSuffix(",") {
                // "we should, uh, ship": the commas were the pause around it.
                kept[kept.count - 1] = String(last.dropLast())
            }
        }
        return kept
    }

    private static func capitalizingFirst(_ token: String) -> String {
        guard let index = token.firstIndex(where: \.isLetter) else { return token }
        var copy = token
        copy.replaceSubrange(index...index, with: token[index].uppercased())
        return copy
    }

    /// Whole words only, any capitalization: "pool request" doesn't match
    /// inside "carpool requests".
    static func replacing(_ heard: String, with written: String, in text: String) -> String {
        let needle = heard.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return text }
        var result = ""
        var rest = text[...]
        while let range = rest.range(of: needle, options: .caseInsensitive) {
            let before = range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : nil
            let after = range.upperBound < text.endIndex ? text[range.upperBound] : nil
            let isWhole = !(before.map(isWordCharacter) ?? false) && !(after.map(isWordCharacter) ?? false)
            result += rest[rest.startIndex..<range.lowerBound]
            result += isWhole ? written : String(rest[range])
            rest = rest[range.upperBound...]
        }
        return result + rest
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    private static let closingPunctuation: Set<Character> = [",", ".", "!", "?", ";", ":"]

    /// One space between words, none before punctuation or at the ends.
    private static func tidied(_ text: String) -> String {
        var result = ""
        for character in text {
            if character.isWhitespace {
                if result.last != " " { result.append(" ") }
            } else {
                if closingPunctuation.contains(character), result.last == " " { result.removeLast() }
                result.append(character)
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
}

/// Decides whether a language model's cleanup may replace the text. A
/// small model sometimes answers a dictated question, drops a "not", or
/// rewrites a number; any of those and the text goes in as it was.
public enum CleanupGuard {
    private static let negations: Set<String> = ["not", "no", "never", "none", "nothing", "nobody", "without", "cannot"]

    public static func accepts(original: String, cleaned: String) -> Bool {
        let before = words(original)
        let after = words(cleaned)
        guard !before.isEmpty, !after.isEmpty else { return false }

        // Cleanup removes a little and adds next to nothing.
        let allowance = max(1, before.count / 10)
        guard after.count * 10 >= before.count * 6, after.count <= before.count + allowance else { return false }

        guard before.filter(hasDigit).sorted() == after.filter(hasDigit).sorted() else { return false }
        guard before.filter(isNegation).count == after.filter(isNegation).count else { return false }

        // A fixed spelling is close to a word that was there. A word from
        // nowhere means it wrote something of its own, and nobody reads
        // the text before it's pasted.
        let known = Set(before)
        return after.allSatisfy { word in
            known.contains(word) || known.contains { isMisspelling($0, of: word) }
        }
    }

    static func words(_ text: String) -> [String] {
        text.lowercased()
            .split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "’") }
            .map { $0.replacingOccurrences(of: "’", with: "'") }
    }

    private static func hasDigit(_ word: String) -> Bool {
        word.contains(where: \.isNumber)
    }

    private static func isNegation(_ word: String) -> Bool {
        negations.contains(word) || word.hasSuffix("n't")
    }

    private static func isMisspelling(_ candidate: String, of word: String) -> Bool {
        guard word.count >= 4, candidate.count >= 4, abs(candidate.count - word.count) <= 2 else { return false }
        return editDistance(candidate, word) <= 2
    }

    static func editDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs), b = Array(rhs)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                let substitution = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)
                current[j] = min(previous[j] + 1, current[j - 1] + 1, substitution)
            }
            previous = current
        }
        return previous[b.count]
    }
}
