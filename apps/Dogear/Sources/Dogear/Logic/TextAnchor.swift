import Foundation

/// Finds highlighted text again in plain text, ignoring differences in spacing and line breaks (PDF pages break lines
/// in the middle of sentences). When the text occurs more than once, the context before and after decides.
enum TextAnchor {
    static let contextLength = 40

    static func find(text: String, prefix: String, suffix: String, in page: String) -> NSRange? {
        let hay = squash(page)
        let needle = squash(text).chars
        if needle.isEmpty || needle.count > hay.chars.count { return nil }
        let before = squash(prefix).chars
        let after = squash(suffix).chars
        var best: (start: Int, score: Int)?
        var i = 0
        let last = hay.chars.count - needle.count
        while i <= last {
            if hay.chars[i] == needle[0] && hay.chars[i..<(i + needle.count)].elementsEqual(needle) {
                var score = 0
                var a = i - 1
                var p = before.count - 1
                while a >= 0, p >= 0, hay.chars[a] == before[p] { score += 1; a -= 1; p -= 1 }
                var b = i + needle.count
                var s = 0
                while b < hay.chars.count, s < after.count, hay.chars[b] == after[s] { score += 1; b += 1; s += 1 }
                if best == nil || score > best!.score { best = (i, score) }
            }
            i += 1
        }
        guard let hit = best else { return nil }
        let start = hay.positions[hit.start]
        let endUnit = hit.start + needle.count - 1
        return NSRange(location: start, length: hay.positions[endUnit] + 1 - start)
    }

    /// The characters around `range`, stored with a highlight as its context.
    static func context(around range: NSRange, in page: String) -> (prefix: String, suffix: String) {
        let ns = page as NSString
        let from = max(0, range.location - contextLength)
        let end = min(ns.length, range.location + range.length)
        let to = min(ns.length, end + contextLength)
        // Don't cut a surrogate pair or combined character in half.
        let p = ns.substring(with: ns.rangeOfComposedCharacterSequences(for: NSRange(location: from, length: max(0, range.location - from))))
        let s = ns.substring(with: ns.rangeOfComposedCharacterSequences(for: NSRange(location: end, length: max(0, to - end))))
        return (p, s)
    }

    /// UTF-16 units without any white space, and where each one was.
    private static func squash(_ s: String) -> (chars: [UInt16], positions: [Int]) {
        var chars: [UInt16] = []
        var positions: [Int] = []
        chars.reserveCapacity(s.utf16.count)
        positions.reserveCapacity(s.utf16.count)
        for (i, u) in s.utf16.enumerated() {
            if u <= 0x20 || u == 0xA0 || u == 0xAD || (u >= 0x2000 && u <= 0x200D) || u == 0x2028 || u == 0x2029 || u == 0x3000 || u == 0xFEFF { continue }
            chars.append(u)
            positions.append(i)
        }
        return (chars, positions)
    }
}
