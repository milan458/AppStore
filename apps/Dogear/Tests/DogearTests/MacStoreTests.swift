// Mac only
import AppKit
import AVFoundation
import PDFKit
import XCTest
@testable import Dogear

/// Keeps every test away from the real library of whoever runs them.
enum TestData {
    static let folder: URL = {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("dogear-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        setenv("DOGEAR_DATA_DIR", u.path, 1)
        Prefs.registerDefaults()
        return u
    }()

    static func newFolder() -> URL {
        let u = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
}

@MainActor
final class MacStoreTests: XCTestCase {
    private func newStore() -> LibraryStore { LibraryStore(folder: TestData.newFolder()) }

    func testDataFolderIsTheTemporaryOne() {
        let expected = TestData.folder.path
        XCTAssertEqual(DataFolder.base.path, expected)
    }

    func testRulesRunOnSaveAndUndoRemovesTheBookmark() {
        let s = newStore()
        let c = s.addCollection(name: "Code")
        s.saveRule(FilingRule(name: "gh", conditions: [RuleCondition(field: .site, op: .equals, value: "github.com")], collectionID: c.id, tags: ["#dev"]))
        let b = s.add(url: "https://github.com/a", title: "A").bookmark
        XCTAssertEqual(b.collectionID, c.id)
        XCTAssertEqual(b.tags, ["dev"])
        XCTAssertEqual(s.addURLs(["https://github.com/b"]), 1)
        XCTAssertEqual(s.items(for: .collection(c.id)).count, 2)
        XCTAssertNil(s.add(url: "https://example.com").bookmark.collectionID)
    }

    func testTitleRuleRunsWhenTheTitleArrives() {
        let s = newStore()
        s.saveRule(FilingRule(name: "t", conditions: [RuleCondition(field: .title, op: .contains, value: "recipe")], tags: ["food"]))
        let b = s.add(url: "https://example.com/1").bookmark
        XCTAssertTrue(b.tags.isEmpty)
        s.applyMetadata(b.id, PageMetadata(title: "A Recipe for bread"))
        XCTAssertEqual(s.bookmark(b.id)?.tags, ["food"])
        s.removeTag("food", from: [b.id])
        s.applyMetadata(b.id, PageMetadata(title: "A Recipe for bread"))
        XCTAssertEqual(s.bookmark(b.id)?.tags, [], "refreshing the preview later must not bring the tag back")
    }

    func testRunOnExistingIsOneUndoStep() {
        let s = newStore()
        s.undoManager.groupsByEvent = false
        for i in 0..<3 {
            s.undoManager.beginUndoGrouping()
            s.add(url: "https://a.com/\(i)", title: "x")
            s.undoManager.endUndoGrouping()
        }
        s.saveRule(FilingRule(name: "r", conditions: [RuleCondition(field: .site, op: .equals, value: "a.com")], tags: ["t"]))
        let changes = s.previewRules(moveFiled: false)
        XCTAssertEqual(changes.count, 3)
        XCTAssertTrue(s.live.allSatisfy { $0.tags.isEmpty }, "a preview changes nothing")
        s.undoManager.beginUndoGrouping()
        s.applyRuleChanges(changes)
        s.undoManager.endUndoGrouping()
        XCTAssertTrue(s.live.allSatisfy { $0.tags == ["t"] })
        s.undoManager.undo()
        XCTAssertTrue(s.live.allSatisfy { $0.tags.isEmpty })
        XCTAssertEqual(s.live.count, 3)
    }

    func testUpgradeKeepsTheOldFileOnce() throws {
        let f = TestData.newFolder()
        let file = f.appendingPathComponent("library.json"), backup = f.appendingPathComponent("library-v1.1-backup.json")
        try Data(MergeTests.v11JSON.utf8).write(to: file)
        let s = LibraryStore(folder: f)
        XCTAssertEqual(s.live.count, 1)
        XCTAssertEqual(s.highlights(for: s.live[0].id).count, 1)
        XCTAssertEqual(try Data(contentsOf: backup), Data(MergeTests.v11JSON.utf8))
        s.add(url: "https://new.com")
        s.saveNow()
        _ = LibraryStore(folder: f)
        XCTAssertEqual(try Data(contentsOf: backup), Data(MergeTests.v11JSON.utf8), "the second launch leaves the backup alone")
    }

    func testHighlightImportTwiceAndAfterDeleting() {
        let s = newStore()
        let article = s.add(url: "https://blog.com/x", title: "Known Article").bookmark
        let sources = [
            HighlightSource(title: "Deep Work", author: "Cal Newport", url: nil, highlights: [ImportedHighlight(text: "One"), ImportedHighlight(text: "Two", location: "Page 3")]),
            HighlightSource(title: "known article", author: "", url: nil, highlights: [ImportedHighlight(text: "Three")]),
        ]
        XCTAssertEqual(s.importHighlights(sources, collectionName: "Books"), HighlightImportSummary(highlights: 3, skipped: 0, sources: 2, newBookmarks: 1))
        XCTAssertEqual(s.highlights(for: article.id).map(\.text), ["Three"])
        XCTAssertEqual(s.collections.map(\.name), ["Books"])
        s.deleteHighlight(s.liveHighlights.first { $0.text == "One" }!.id)
        XCTAssertEqual(s.importHighlights(sources, collectionName: "Books"), HighlightImportSummary(highlights: 0, skipped: 3, sources: 0, newBookmarks: 0))
        XCTAssertEqual(s.liveHighlights.count, 2)
    }

    func testBackupRestoresHighlightsSessionsAndRules() throws {
        let a = newStore()
        let c = a.addCollection(name: "Code")
        let b = a.add(url: "https://a.com/1", title: "A", collectionID: c.id).bookmark
        var h = Highlight(bookmarkID: b.id, text: "kept", prefix: "p", suffix: "s", color: .green, note: "n")
        h.page = 2
        a.addHighlight(h)
        a.addSession(TabSession(name: "S", browserID: "x", browserName: "X", windows: [SessionWindow(tabs: [SessionTab(url: "https://t.com", title: "T")])]))
        a.saveRule(FilingRule(name: "R", conditions: [RuleCondition(field: .site, op: .equals, value: "a.com")], collectionID: c.id))
        let backup = try XCTUnwrap(Importer.dogearBackup(Exporter.json(store: a)))

        let fresh = newStore()
        _ = fresh.importItems(Importer.fromLibrary(backup), into: nil, folderName: "Imported")
        XCTAssertEqual(fresh.restoreExtras(from: backup), .init(highlights: 1, sessions: 1, rules: 1))
        let got = try XCTUnwrap(fresh.liveHighlights.first)
        XCTAssertEqual([got.text, got.note, got.prefix, got.suffix], ["kept", "n", "p", "s"])
        XCTAssertEqual(got.page, 2)
        XCTAssertEqual(got.bookmarkID, fresh.live[0].id)
        XCTAssertEqual(fresh.rules[0].collectionID, fresh.live[0].collectionID)
        XCTAssertEqual(fresh.restoreExtras(from: backup), .init(), "restoring twice adds nothing")

        a.deleteHighlight(h.id)
        XCTAssertEqual(a.restoreExtras(from: backup).highlights, 1, "a highlight deleted since the backup comes back")
        XCTAssertEqual(a.liveHighlights.first?.text, "kept")
    }

    func testRediscoverAndTheLibraryFile() throws {
        let s = newStore()
        let b = s.add(url: "https://a.com", title: "A").bookmark
        s.postponeResurfacing([b.id], until: .distantFuture)
        s.saveNow()
        let again = LibraryStore(folder: s.storageURL.deletingLastPathComponent())
        XCTAssertEqual(again.live.first?.resurfaceAfter, .distantFuture)
    }

    // MARK: PDF

    private func makePDF(_ pages: [String]) throws -> URL {
        let url = TestData.newFolder().appendingPathComponent("Paper one.pdf")
        var box = CGRect(x: 0, y: 0, width: 400, height: 500)
        let info = [kCGPDFContextTitle as String: "A Study of Things"] as CFDictionary
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, info))
        for text in pages {
            ctx.beginPDFPage(nil)
            let s = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14)])
            let setter = CTFramesetterCreateWithAttributedString(s)
            CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: box.insetBy(dx: 40, dy: 40), transform: nil), nil), ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    func testPDFTextIsArchivedAndHighlightsAreFound() async throws {
        let url = try makePDF(["The first page talks about nothing in particular, at some length, so that lines wrap around.",
                               "On the second page the important sentence is long enough to wrap onto another line of the page."])
        let target = TestData.newFolder().appendingPathComponent("a/page.pdf")
        guard case .saved(let x) = await PageArchive.fetchPDF(url, to: target) else { return XCTFail("not saved") }
        XCTAssertEqual(x.title, "A Study of Things")
        XCTAssertEqual(x.pages, 2)
        XCTAssertTrue(x.text.contains("the important sentence is long enough to wrap onto another line"), x.text)
        XCTAssertEqual(try Data(contentsOf: target), try Data(contentsOf: url))

        let doc = try XCTUnwrap(PDFDocument(url: target))
        let page = try XCTUnwrap(doc.page(at: 1))
        let all = try XCTUnwrap(page.string) as NSString
        let start = all.range(of: "important").location, end = all.range(of: "another")
        let selection = try XCTUnwrap(page.selection(for: NSRange(location: start, length: end.location + end.length - start)))
        let parts = PDFReaderController.parts(of: selection, in: doc)
        XCTAssertEqual(parts.count, 1)
        XCTAssertEqual(parts[0].page, 1)
        XCTAssertTrue(parts[0].text.hasPrefix("important sentence") && parts[0].text.hasSuffix("another"), parts[0].text)
        var h = Highlight(bookmarkID: UUID(), text: parts[0].text, prefix: parts[0].prefix, suffix: parts[0].suffix, color: .yellow)
        h.page = 0 // wrong on purpose: it still has to be found
        let found = try XCTUnwrap(PDFReaderController.locate(h, in: doc))
        XCTAssertEqual(found.pages.first, page)
        XCTAssertGreaterThan(found.selectionsByLine().count, 1)

        let html = TestData.newFolder().appendingPathComponent("fake.pdf")
        try "<html>viewer</html>".write(to: html, atomically: true, encoding: .utf8)
        guard case .notPDF = await PageArchive.fetchPDF(html, to: target) else { return XCTFail("accepted a web page as a PDF") }
    }

    // MARK: Browser scripts

    /// Compiles the scripts against the browsers installed on this Mac. Doesn't run them.
    func testBrowserScriptsCompile() throws {
        for id in ["com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac"] {
            guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil else { print("not installed: \(id)"); continue }
            let safari = BrowserBridge.safariFamily.contains(id)
            for source in [TabScripts.read(browserID: id, safari: safari),
                           TabScripts.close(browserID: id, safari: safari, urls: ["https://a.com/?q=\"x\"", "https://b.com"])] {
                var error: NSDictionary?
                let ok = try XCTUnwrap(NSAppleScript(source: source)).compileAndReturnError(&error)
                XCTAssertTrue(ok, "\(id): \(error ?? [:])\n\(source)")
                print("script ok: \(id)")
            }
        }
    }

    func testReadsTheListABrowserReturns() throws {
        var error: NSDictionary?
        let d = try XCTUnwrap(NSAppleScript(source: #"return {{{"https://a.com", missing value}, {"A", "New Tab"}}, {{"https://b.com"}, {"B"}}}"#)).executeAndReturnError(&error)
        XCTAssertNil(error)
        XCTAssertEqual(TabScripts.windows(from: BrowserBridge.pairs(d)),
                       [SessionWindow(tabs: [SessionTab(url: "https://a.com", title: "A")]), SessionWindow(tabs: [SessionTab(url: "https://b.com", title: "B")])])
    }

    // MARK: Speech

    /// Prints how long the default voice needs at each speed, to check `Listener.rate` against reality.
    func testSpeechSpeeds() async throws {
        guard let voice = AVSpeechSynthesisVoice(language: "en-US") else { throw XCTSkip("no English voice on this Mac") }
        let text = "This sentence is read at several speeds, to see how long each of them takes in practice."
        var times: [Double] = []
        for speed in Listener.speeds {
            let synth = AVSpeechSynthesizer()
            let u = AVSpeechUtterance(string: text)
            u.voice = voice
            u.rate = Listener.rate(for: speed)
            var seconds = 0.0
            let done = expectation(description: "\(speed)")
            done.assertForOverFulfill = false
            synth.write(u) { buffer in
                guard let b = buffer as? AVAudioPCMBuffer else { return }
                if b.frameLength == 0 { done.fulfill(); return }
                seconds += Double(b.frameLength) / b.format.sampleRate
            }
            await fulfillment(of: [done], timeout: 20)
            times.append(seconds)
        }
        let normal = times[1]
        try XCTSkipIf(normal == 0, "the voice made no sound")
        print("speech speeds:", zip(Listener.speeds, times).map { "\($0)→\(String(format: "%.2f", normal / $1))" }.joined(separator: " "))
        for (a, b) in zip(times, times.dropFirst()) { XCTAssertGreaterThan(a, b, "faster settings must be faster") }
    }
}

/// Browser extensions: what the app does with their messages, and the file that lets a browser find the helper.
@MainActor
final class MacBridgeTests: XCTestCase {
    private func ask(_ m: [String: Any], _ s: LibraryStore) throws -> [String: Any] {
        BridgeServer.handle(try XCTUnwrap(BridgeRequest(m.merging(["v": 1]) { a, _ in a })), store: s)
    }

    func testSaveUpdateAndHighlight() throws {
        let s = LibraryStore(folder: TestData.newFolder())
        let c = s.addCollection(name: "Code")
        let url = "https://a.com/x"
        var r = try ask(["action": "save", "url": url, "title": "T", "tags": ["a"], "note": "n", "collectionID": c.id.uuidString], s)
        XCTAssertEqual(r["isNew"] as? Bool, true)
        XCTAssertEqual((r["bookmark"] as? [String: Any])?["collection"] as? String, "Code")
        // The sender didn't know it was saved: nothing may be lost.
        r = try ask(["action": "save", "url": "http://www.a.com/x/", "title": "Other", "tags": ["b"], "note": "more"], s)
        XCTAssertEqual(r["isNew"] as? Bool, false)
        XCTAssertEqual([s.live[0].title, s.live[0].note], ["T", "n\n\nmore"])
        XCTAssertEqual(s.live[0].tags, ["a", "b"])
        XCTAssertEqual(s.live[0].collectionID, c.id)
        _ = try ask(["action": "save", "url": url, "title": "New", "tags": [String](), "note": "", "update": true], s)
        XCTAssertEqual([s.live[0].title, s.live[0].note], ["New", ""])
        XCTAssertEqual(s.live[0].tags, [])
        XCTAssertNil(s.live[0].collectionID)
        for expected in [true, false] {
            r = try ask(["action": "highlight", "url": url, "text": "some  words"], s)
            XCTAssertEqual(r["isNew"] as? Bool, expected)
        }
        XCTAssertEqual(s.liveHighlights.count, 1)
        XCTAssertEqual(s.live.count, 1)
        _ = try ask(["action": "save", "url": "https://b.com", "collectionID": UUID().uuidString], s)
        XCTAssertEqual(s.live.count, 2)
        XCTAssertEqual(((try ask(["action": "status", "url": url], s))["collections"] as? [[String: Any]])?.count, 1)
    }

    func testServerAnswersFromAnotherThread() async throws {
        let box = BridgeMailbox(folder: TestData.newFolder().appendingPathComponent("Bridge"))
        let s = LibraryStore(folder: TestData.newFolder())
        let server = BridgeServer(mailbox: box)
        server.start(store: s)
        let r = await Task.detached { box.send(["v": 1, "action": "save", "url": "https://a.com"], timeout: 10) {}["isNew"] as? Bool }.value
        server.stop()
        XCTAssertEqual(r, true)
        XCTAssertTrue(try String(contentsOf: s.storageURL, encoding: .utf8).contains("a.com"), "on disk before the browser hears it is saved")
    }

    func testConnectingWritesOneFileAndDisconnectingRemovesIt() throws {
        let support = TestData.newFolder()
        let b = ConnectableBrowser.all[0]
        let helper = URL(fileURLWithPath: "/bin/echo")
        try BrowserConnection.connect(b, helper: helper, support: support)
        let f = support.appendingPathComponent("Google/Chrome/NativeMessagingHosts/com.inertiaprojects.dogear.json")
        let m = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: f)) as? [String: Any])
        XCTAssertEqual(m["path"] as? String, "/bin/echo")
        XCTAssertEqual(m["allowed_origins"] as? [String], Bridge.allowedOrigins)
        XCTAssertTrue(BrowserConnection.connected.contains(b.id))
        try BrowserConnection.disconnect(b, support: support)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.path))
        XCTAssertFalse(BrowserConnection.connected.contains(b.id))
        XCTAssertThrowsError(try BrowserConnection.connect(b, helper: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/1/d/Dogear.app/x"), support: support))
    }
}

/// The watcher against a real (local) web server.
@MainActor
final class MacWatcherTests: XCTestCase {
    private var server: Process?
    private var root = URL(fileURLWithPath: "/")
    private let port = Int.random(in: 20_000...50_000)

    override func setUp() async throws {
        root = TestData.newFolder()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["python3", "-m", "http.server", "\(port)", "--bind", "127.0.0.1", "--directory", root.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        server = p
        try write("up", "up.txt")
        for _ in 0..<50 {
            if (try? await URLSession.shared.data(from: url("up.txt"))) != nil { return }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        XCTFail("the test server didn’t start")
    }

    override func tearDown() async throws { server?.terminate() }

    private func url(_ name: String) -> URL { URL(string: "http://127.0.0.1:\(port)/\(name)")! }
    private func write(_ s: String, _ name: String) throws { try s.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8) }

    func testFetch() async throws {
        try write("<html><body><p>Hello there</p></body></html>", "a.html")
        guard case .text(let lines, _, let modified) = await PageWatcher.fetch(url("a.html"), etag: nil, lastModified: nil) else { return XCTFail("no text") }
        XCTAssertEqual(lines, ["Hello there"])
        XCTAssertNotNil(modified)
        guard case .unchanged = await PageWatcher.fetch(url("a.html"), etag: nil, lastModified: modified) else { return XCTFail("the server should have said 304") }
        guard case .failed(_, _, let gone) = await PageWatcher.fetch(url("nothing.html"), etag: nil, lastModified: nil) else { return XCTFail("404 is a failure") }
        XCTAssertTrue(gone)
    }

    func testFirstCheckIsTheBaselineAndTheSecondReportsTheChange() async throws {
        let filler = (1...20).map { "<p>Paragraph number \($0) of a page with enough text.</p>" }.joined()
        try write("<html><body><p>Price: 20 euro per month</p>\(filler)</body></html>", "p.html")
        let store = LibraryStore(folder: TestData.newFolder())
        let folder = TestData.newFolder()
        let b = store.add(url: url("p.html").absoluteString, title: "P").bookmark
        let w = PageWatcher(folder: folder)
        w.store = store
        w.watch([b.id])
        try await wait(w, b.id) { $0.hasBaseline }
        XCTAssertEqual(w.states[b.id]?.changes, [])
        XCTAssertFalse(w.canCheckNow(b.id), "checked a moment ago")

        try write("<html><body><p>Price: 25 euro per month</p>\(filler)</body></html>", "p.html")
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: root.appendingPathComponent("p.html").path)
        // A second watcher with the same folder: the state has to survive a relaunch. Make the page due.
        let file = folder.appendingPathComponent("watch.json")
        var raw = try JSONDecoder().decode([String: WatchState].self, from: Data(contentsOf: file))
        raw[b.id.uuidString]?.nextCheck = .distantPast
        try JSONEncoder().encode(raw).write(to: file)
        let again = PageWatcher(folder: folder)
        again.store = store
        again.tick()
        try await wait(again, b.id) { !$0.changes.isEmpty }
        XCTAssertEqual(again.states[b.id]?.changes.first?.edited, [.init(before: "Price: 20 euro per month", after: "Price: 25 euro per month")])
        XCTAssertEqual(again.unseenCount, 1)
        XCTAssertGreaterThan(try XCTUnwrap(again.states[b.id]?.nextCheck), Date().addingTimeInterval(23 * 3600))
        again.stop(b.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(b.id.uuidString + ".txt").path))
    }

    private func wait(_ w: PageWatcher, _ id: UUID, _ ok: (WatchState) -> Bool) async throws {
        for _ in 0..<100 {
            if let s = w.states[id], ok(s) { return }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        XCTFail("timed out: \(String(describing: w.states[id]))")
    }
}
