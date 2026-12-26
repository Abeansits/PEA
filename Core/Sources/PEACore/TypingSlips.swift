import Foundation

/// How likely it is that you meant one key and hit another, on a QWERTY
/// keyboard. Costs are negative log probabilities: they add up along a line,
/// and lower means "more likely a slip". Hand-tuned.
enum KeySlip {
    private static let rows: [(keys: String, offset: Double)] = [
        ("1234567890-=", 0), ("qwertyuiop[]", 0.5), ("asdfghjkl;'", 0.75), ("zxcvbnm,./", 1.25),
    ]
    /// Shifted characters live on the same physical key.
    private static let unshifted = Dictionary(uniqueKeysWithValues: zip("!@#$%^&*()_+{}:\"<>?", "1234567890-=[];',./"))
    private static let positions: [Character: (x: Double, y: Double)] = {
        var map: [Character: (x: Double, y: Double)] = [:]
        for (row, line) in rows.enumerated() {
            for (column, key) in line.keys.enumerated() { map[key] = (line.offset + Double(column), Double(row)) }
        }
        return map
    }()
    private static let spaceRow = 4.0
    private static let spaceBar = 3.0...8.5

    private static func lower(_ c: Character) -> Character { c.lowercased().first ?? c }

    private static func base(_ c: Character) -> Character {
        let low = lower(c)
        return unshifted[low] ?? low
    }

    /// In key widths; infinite for a character that isn't on the keyboard.
    static func distance(_ a: Character, _ b: Character) -> Double {
        if a == " " || b == " " {
            if a == b { return 0 }
            guard let p = positions[base(a == " " ? b : a)] else { return .infinity }
            let dx = spaceBar.contains(p.x) ? 0 : min(abs(p.x - spaceBar.lowerBound), abs(p.x - spaceBar.upperBound))
            return hypot(dx, spaceRow - p.y)
        }
        guard let p = positions[base(a)], let q = positions[base(b)] else { return .infinity }
        return hypot(p.x - q.x, p.y - q.y)
    }

    static func substitute(meant: Character, typed: Character) -> Double {
        if meant == typed { return 0 }
        if base(meant) == base(typed), lower(meant) == lower(typed) { return 0.7 }
        let d = distance(meant, typed)
        let wrongCase = meant.isUppercase != typed.isUppercase ? 0.3 : 0
        if d <= 1.2 { return 2 + wrongCase }
        if d <= 2.3 { return 4.5 + wrongCase }
        return 7
    }

    /// An extra key. Cheap when it doubles or brushes a neighbour.
    static func insert(_ typed: Character, before: Character?, after: Character?) -> Double {
        for n in [before, after].compactMap({ $0 }) where n == typed || distance(n, typed) <= 1.2 { return 1.8 }
        return 3
    }

    /// A key that was skipped.
    static func skip(_ meant: Character, before: Character?) -> Double {
        if meant == " " { return 2.5 }
        if let before, lower(before) == lower(meant) { return 1.8 }
        return 3
    }

    static let swap = 2.0
}

/// The cheapest story of slips that turns what was meant into what was typed.
struct SlipAlignment {
    struct Step {
        /// Characters of the typed line and of the meant line this step covers.
        let typed: Range<Int>
        /// `meantFrom > meantTo` when the typist jumped back to retype a word.
        let meantFrom: Int, meantTo: Int
        let cost: Double
    }

    let cost: Double
    let steps: [Step]

    /// Noticing a slip and typing the word again ("tehthe") is one event, not
    /// a run of extra keys: the typist jumps back this far and carries on.
    private static let retypeCost = 3.0
    private static let retypeSpan = 14
    /// Running words together is a habit, not a run of mistakes.
    private static let missedSpace = 1.0
    /// Only stories where the lines stay roughly in step are considered, so
    /// long lines stay fast.
    private static let band = 30

    /// Punctuation the fixer added is formatting, not a claim about the keys.
    static func isFree(_ c: Character) -> Bool { !(c.isLetter || c.isNumber) && c != " " }

    init(typed b: [Character], meant a: [Character]) {
        let n = b.count, m = a.count, width = m + 1
        var d = [Double](repeating: .infinity, count: (n + 1) * width)
        var back = [(i: Int32, j: Int32, cost: Double)](repeating: (-1, -1, 0), count: (n + 1) * width)
        d[0] = 0
        let slope = Double(m) / Double(max(1, n)), half = Self.band + abs(n - m)
        let skips = a.indices.map { j -> Double in
            if a[j] == " " { return Self.missedSpace }
            return Self.isFree(a[j]) ? 0 : KeySlip.skip(a[j], before: j > 0 ? a[j - 1] : nil)
        }
        for i in 0...n {
            let middle = Int(Double(i) * slope)
            let lo = max(0, middle - half), hi = min(m, middle + half), row = i * width
            let extra = i > 0 ? KeySlip.insert(b[i - 1], before: i > 1 ? b[i - 2] : nil, after: i < n ? b[i] : nil) : 0
            for j in lo...hi {
                var best = d[row + j], from = back[row + j]
                func consider(_ pi: Int, _ pj: Int, _ cost: Double) {
                    let total = d[pi * width + pj] + cost
                    if total < best { best = total; from = (Int32(pi), Int32(pj), cost) }
                }
                if i > 0, j > 0 { consider(i - 1, j - 1, KeySlip.substitute(meant: a[j - 1], typed: b[i - 1])) }
                if j > 0 { consider(i, j - 1, skips[j - 1]) }
                if i > 0 { consider(i - 1, j, extra) }
                if i > 1, j > 1, a[j - 1] == b[i - 2], a[j - 2] == b[i - 1], a[j - 1] != a[j - 2] {
                    consider(i - 2, j - 2, KeySlip.swap)
                }
                d[row + j] = best
                back[row + j] = from
            }
            // Retype: from any later point in the line, jump back and type it again.
            let before = Array(d[row..<(row + width)])
            let floor = (before[lo...hi].min() ?? .infinity) + Self.retypeCost
            for j in lo..<max(lo, hi) where d[row + j] > floor {
                var k = j + 1
                for x in (j + 1)...min(m, j + Self.retypeSpan) where before[x] < before[k] { k = x }
                if before[k] + Self.retypeCost < d[row + j] {
                    d[row + j] = before[k] + Self.retypeCost
                    back[row + j] = (Int32(i), Int32(k), Self.retypeCost)
                }
            }
        }
        var steps: [Step] = [], i = n, j = m
        while i != 0 || j != 0 {
            let from = back[i * width + j]
            guard from.i >= 0 else { break }
            steps.append(Step(typed: Int(from.i)..<i, meantFrom: Int(from.j), meantTo: j, cost: from.cost))
            (i, j) = (Int(from.i), Int(from.j))
        }
        cost = d[n * width + m]
        self.steps = steps
    }

    /// The word of `fixed` that is hardest to explain from the typed keys, as
    /// cost per letter. High means the fix says something the keys don't.
    static func worstWord(typed: String, fixed: String) -> Double {
        func plain(_ s: String) -> [Character] { Array(s.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")) }
        let meant = plain(fixed)
        guard !meant.isEmpty else { return 0 }
        var wordAt: [Int] = [], word = 0
        for c in meant { wordAt.append(word); if c == " " { word += 1 } }
        var costs = [Double](repeating: 0, count: word + 1)
        for step in SlipAlignment(typed: plain(typed), meant: meant).steps { costs[wordAt[max(step.meantTo, 1) - 1]] += step.cost }
        let lengths = meant.split(separator: " ", omittingEmptySubsequences: false).map(\.count)
        return zip(costs, lengths).map { $0 / Double(max(2, $1)) }.max() ?? 0
    }
}
