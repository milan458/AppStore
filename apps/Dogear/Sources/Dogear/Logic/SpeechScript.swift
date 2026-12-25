import Foundation

/// v1.2: article text cut into pieces for the speech synthesizer. Short pieces make pausing, skipping and changing the
/// speed precise, and give the progress bar something to count.
struct SpeechScript: Equatable {
    private(set) var pieces: [String]
    /// Characters before each piece.
    private(set) var offsets: [Int]
    private(set) var length: Int

    static let maxPiece = 500

    init(title: String, text: String) {
        var out: [String] = []
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { out.append(t) }
        for raw in text.components(separatedBy: .newlines) {
            let p = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !p.contains(where: { $0.isLetter || $0.isNumber }) { continue } // "* * *" would be read out as "asterisk"
            if out.count == 1, p == t { continue } // the article repeats its title
            out.append(contentsOf: SpeechScript.split(p))
        }
        pieces = out
        var offs: [Int] = []
        var n = 0
        for p in out { offs.append(n); n += p.count }
        offsets = offs
        length = n
    }

    /// Splits a long paragraph after sentences, or after words when one sentence is too long.
    static func split(_ p: String) -> [String] {
        if p.count <= maxPiece { return [p] }
        var out: [String] = []
        var current = ""
        func add(_ s: String) {
            if current.count + s.count > maxPiece, !current.isEmpty {
                out.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            }
            current += s
        }
        var sentence = ""
        let chars = Array(p)
        for (i, ch) in chars.enumerated() {
            sentence.append(ch)
            let ends = "。！？".contains(ch) || (".!?…".contains(ch) && i + 1 < chars.count && chars[i + 1].isWhitespace)
            if ends || (sentence.count >= maxPiece && ch.isWhitespace) || sentence.count >= maxPiece * 2 {
                add(sentence)
                sentence = ""
            }
        }
        add(sentence)
        let last = current.trimmingCharacters(in: .whitespaces)
        if !last.isEmpty { out.append(last) }
        return out
    }

    func progress(piece: Int, character: Int = 0) -> Double {
        guard length > 0, piece < pieces.count else { return pieces.isEmpty ? 0 : 1 }
        return min(1, Double(offsets[piece] + character) / Double(length))
    }

    /// The piece that contains a position between 0 and 1.
    func piece(at progress: Double) -> Int {
        let target = Int(Double(length) * min(max(progress, 0), 1))
        return max(0, (offsets.lastIndex { $0 <= target } ?? 0))
    }
}
