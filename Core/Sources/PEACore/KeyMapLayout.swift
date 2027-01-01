import Foundation

/// Which key runs which action in the key map, and how the arrows move
/// through its grid. Not called `KeyMap`, because Carbon has a type by that name.
public enum KeyMapLayout {
    /// Matched against the start of a menu title, longest first, because some
    /// titles carry live text ("Paste Next: hello", "Turn Off · 42m").
    /// A letter may repeat here as long as the two never share a page.
    private static let preferred: [(title: String, key: Character)] = [
        ("Paste Next with Style", "s"),
        ("Paste Next", "v"),
        ("Clear Stack", "k"),
        ("Show History", "h"),
        ("Pause Recording", "r"),
        ("Clear History", "l"),
        ("Move Window", "m"),
        ("Text Actions", "t"),
        ("Dictation", "d"),
        ("Adrenaline", "a"),
        ("Mouse", "o"),
        ("No Backspace", "n"),
        ("Settings", ","),
        ("Check for Updates", "u"),
        ("Update to", "u"),

        // Where ⌃⌥ already has a letter for the layout, this is the same one.
        ("Left Half", "1"),
        ("Right Half", "2"),
        ("Top Half", "3"),
        ("Bottom Half", "4"),
        ("Top Left", "u"),
        ("Top Right", "i"),
        ("Bottom Left", "j"),
        ("Bottom Right", "k"),
        ("Left Third", "d"),
        ("Center Third", "f"),
        ("Right Third", "g"),
        ("Left Two Thirds", "e"),
        ("Right Two Thirds", "t"),
        ("Maximize", "m"),
        ("Center", "c"),
        ("Restore", "r"),
        ("Previous Display", "p"),
        ("Next Display", "n"),

        ("Show Actions for Selection", "a"),
        ("Search the Web", "s"),
        ("Open Link", "o"),
        ("Add to Paste Stack", "p"),
        ("Make UPPERCASE", "u"),
        ("Make lowercase", "l"),
        ("Make Title Case", "t"),

        // D again, so D D starts and stops dictation.
        ("Start Dictation", "d"),
        ("Stop Dictation", "d"),
        ("Paste Last Dictation", "v"),

        ("15 Minutes", "1"),
        ("30 Minutes", "2"),
        ("1 Hour", "3"),
        ("2 Hours", "4"),
        ("Custom Duration", "c"),
        ("Until I Turn It Off", "u"),
        ("Turn Off", "x"),
    ]

    /// One key per title, in order, never the same one twice. A title that
    /// isn't in the table gets a free letter from its own name, so a new menu
    /// item shows up here without any work. Nil once every key is taken.
    public static func keys(for titles: [String]) -> [Character?] {
        var taken: Set<Character> = []
        var keys = titles.map { title -> Character? in
            let match = preferred
                .filter { title.hasPrefix($0.title) }
                .max { $0.title.count < $1.title.count }
            guard let key = match?.key, taken.insert(key).inserted else { return nil }
            return key
        }
        let anyKey = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        for index in keys.indices where keys[index] == nil {
            let own = titles[index].lowercased().filter(anyKey.contains)
            guard let key = (Array(own) + anyKey).first(where: { !taken.contains($0) }) else { continue }
            taken.insert(key)
            keys[index] = key
        }
        return keys
    }

    public enum Direction: Sendable {
        case left, right, up, down
    }

    public static func columns(for count: Int) -> Int {
        count > 15 ? 6 : min(max(count, 3), 5)
    }

    public static func rows(for count: Int) -> Int {
        let columns = columns(for: count)
        return (count + columns - 1) / columns
    }

    public static func move(_ index: Int, _ direction: Direction, count: Int) -> Int {
        let columns = columns(for: count)
        switch direction {
        case .left:
            return max(0, index - 1)
        case .right:
            return min(count - 1, index + 1)
        case .up:
            return index >= columns ? index - columns : index
        case .down:
            guard index / columns < rows(for: count) - 1 else { return index }
            // The last row can be short.
            return min(count - 1, index + columns)
        }
    }
}
