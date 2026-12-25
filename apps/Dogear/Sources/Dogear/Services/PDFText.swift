import Foundation
import PDFKit

/// v1.2: reading PDFs with PDFKit.
enum PDFText {
    struct Extracted {
        var title: String
        var author: String
        var text: String
        var pages: Int
    }

    /// A guess from the address; the server's answer or the file itself decides.
    static func looksLikePDF(_ url: URL) -> Bool { url.pathExtension.lowercased() == "pdf" }

    static func extract(url: URL) -> Extracted? { PDFDocument(url: url).map(extract) }
    static func extract(data: Data) -> Extracted? { PDFDocument(data: data).map(extract) }

    /// Text is empty for scanned pages (pictures of text) and locked files.
    private static func extract(_ doc: PDFDocument) -> Extracted {
        var parts: [String] = []
        var total = 0
        for i in 0..<doc.pageCount where total < 400_000 {
            guard let s = doc.page(at: i)?.string else { continue }
            let t = reflow(s)
            if t.isEmpty { continue }
            parts.append(t)
            total += t.count
        }
        let attrs = doc.documentAttributes ?? [:]
        func value(_ k: PDFDocumentAttribute) -> String {
            ((attrs[k] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return Extracted(title: value(.titleAttribute), author: value(.authorAttribute),
                         text: parts.joined(separator: "\n\n"), pages: doc.pageCount)
    }

    /// PDF text breaks at the end of every printed line. Joins those lines into paragraphs again, so that phrases are
    /// found by search and read aloud without stops.
    static func reflow(_ page: String) -> String {
        var out: [String] = []
        var current = ""
        let lines = page.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let longest = lines.map { $0.count }.max() ?? 0
        for line in lines {
            if line.isEmpty {
                if !current.isEmpty { out.append(current); current = "" }
                continue
            }
            if current.isEmpty {
                current = line
            } else if current.hasSuffix("-"), current.dropLast().last?.isLetter == true, line.first?.isLowercase == true {
                current = String(current.dropLast()) + line
            } else {
                current += " " + line
            }
            // A short line that ends a sentence ends the paragraph.
            if line.count * 10 < longest * 7, let last = line.last, ".!?:".contains(last) {
                out.append(current)
                current = ""
            }
        }
        if !current.isEmpty { out.append(current) }
        return out.joined(separator: "\n")
    }
}
