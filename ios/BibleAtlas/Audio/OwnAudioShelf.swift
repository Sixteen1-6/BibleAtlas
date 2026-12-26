// The reader's own recordings, kept as files in this app's own folder. Nothing
// here talks to the network. A small list (index.json) says which file is
// which chapter; it is written whole or not at all, and a file it does not
// name is swept away the next time the app opens.

import Foundation

@MainActor @Observable
final class OwnAudioShelf: AudioShelf {
    /// A chapter kept on this iPhone. Books go by their short code, so the
    /// list still reads right if the order of books ever changed.
    struct Kept: Codable, Sendable, Equatable {
        let book: String
        let chapter: Int
        var file: String
        var bytes: Int
        var seconds: Double
        var words: String?
    }

    private struct Index: Codable {
        var chapters: [Kept] = []
        var covers: [String: String] = [:]
    }

    let id = "own"
    let folder: URL
    private(set) var kept: [Place: Kept] = [:]
    private(set) var chapters: [Place] = []
    private(set) var covers: [Int: String] = [:]

    /// Whether the player still has this file open. Such a file is not deleted
    /// when it is replaced or removed until the player has moved on (tidy).
    @ObservationIgnored var inUse: (URL) -> Bool = { _ in false }
    /// Told after every change, so the player can follow.
    @ObservationIgnored var changed: () -> Void = {}
    @ObservationIgnored private var waiting: Set<String> = []
    /// The list is there but could not be read. Until it is, it must not be written over.
    @ObservationIgnored private var unread = false
    @ObservationIgnored private let books: [Book]
    private var indexURL: URL { folder.appendingPathComponent("index.json") }

    nonisolated static let home = URL.applicationSupportDirectory.appendingPathComponent("OwnAudio", isDirectory: true)

    init(books: [Book], folder: URL = OwnAudioShelf.home) {
        self.books = books
        self.folder = folder
        prepare()
        if load() { sweep() }
    }

    private func prepare() {
        // Open while the phone is locked, once it has been unlocked after starting.
        let open: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: open)
        try? FileManager.default.setAttributes(open, ofItemAtPath: folder.path)
        // Many GB the reader already has elsewhere should not fill their iCloud backup.
        var f = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? f.setResourceValues(values)
    }

    /// False if there is a list and it could not be read.
    @discardableResult private func load() -> Bool {
        var index = Index()
        if FileManager.default.fileExists(atPath: indexURL.path) {
            // Unreadable just now is not the same as empty: leave every file alone.
            let data = try? Data(contentsOf: indexURL)
            unread = data == nil
            guard let data, let got = try? JSONDecoder().decode(Index.self, from: data) else { return false }
            index = got
        }
        let number = Dictionary(uniqueKeysWithValues: books.enumerated().map { ($1.osis, $0) })
        for k in index.chapters {
            if let b = number[k.book], (1...books[b].chapters.count).contains(k.chapter) { kept[Place(book: b, chapter: k.chapter)] = k }
        }
        for (osis, file) in index.covers { if let b = number[osis] { covers[b] = file } }
        sort()
        return true
    }

    /// Delete what a stopped or replaced add left behind.
    private func sweep() {
        let named = Set(kept.values.flatMap { [$0.file, $0.words ?? ""] } + covers.values + ["index.json"])
        let folder = folder
        let left = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !named.contains($0) }
        if !left.isEmpty {
            Task.detached(priority: .utility) { for f in left { try? FileManager.default.removeItem(at: folder.appendingPathComponent(f)) } }
        }
    }

    private func sort() { chapters = kept.keys.sorted { ($0.book, $0.chapter) < ($1.book, $1.chapter) } }

    private func save() throws {
        let index = Index(chapters: chapters.compactMap { kept[$0] }, covers: Dictionary(uniqueKeysWithValues: covers.map { (books[$0].osis, $1) }))
        try JSONEncoder().encode(index).write(to: indexURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Reading

    func has(_ place: Place) -> Bool { kept[place] != nil }

    func url(_ file: String) -> URL { folder.appendingPathComponent(file) }

    func cover(of book: Int) -> URL? { covers[book].map(url) }

    func recording(of place: Place) async -> Recording? {
        guard let k = kept[place] else { return nil }
        let audio = url(k.file), words = k.words.map(url)
        let lines = await Task.detached(priority: .userInitiated) { () -> [CaptionLine]? in
            guard FileManager.default.isReadableFile(atPath: audio.path) else { return nil }
            return words.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([CaptionLine].self, from: $0) } ?? []
        }.value
        return lines.map { Recording(place: place, url: audio, lines: $0, cover: cover(of: place.book)) }
    }

    /// Books with something kept, in Bible order.
    var booksKept: [Int] { chapters.reduce(into: []) { if $0.last != $1.book { $0.append($1.book) } } }
    func chapters(in book: Int) -> [Place] { chapters.filter { $0.book == book } }
    func bytes(in book: Int? = nil) -> Int { kept.reduce(0) { book == nil || $1.key.book == book ? $0 + $1.value.bytes : $0 } }

    // MARK: Changing. Each names files already written in the folder.

    func keep(_ place: Place, file: String, bytes: Int, seconds: Double) throws {
        if unread { load() }
        guard !unread else { throw CocoaError(.fileReadNoPermission) }
        let old = kept[place]
        // The words stay with a better copy of the same recording, not with another one.
        let words = old.flatMap { abs($0.seconds - seconds) < 2 ? $0.words : nil }
        kept[place] = Kept(book: books[place.book].osis, chapter: place.chapter, file: file, bytes: bytes, seconds: seconds, words: words)
        if old == nil { sort() }
        do { try save() } catch {
            // Not kept after all: the list on the disk and this one must agree.
            kept[place] = old
            sort()
            throw error
        }
        drop([old?.file, words == nil ? old?.words : nil])
    }

    func keepWords(_ place: Place, file: String) throws {
        guard var k = kept[place] else { return drop([file]) }
        let old = k
        k.words = file
        kept[place] = k
        do { try save() } catch {
            kept[place] = old
            throw error
        }
        drop([old.words])
    }

    func keepCover(_ file: String, for which: Set<Int>) throws {
        let old = covers
        for b in which { covers[b] = file }
        do { try save() } catch {
            covers = old
            throw error
        }
        drop(old.values.filter { !covers.values.contains($0) })
    }

    /// Take one book off this iPhone, or everything.
    func remove(book: Int?) {
        let gone = kept.filter { book == nil || $0.key.book == book }
        let pictures = covers.filter { book == nil || $0.key == book }
        for p in gone.keys { kept[p] = nil }
        for b in pictures.keys { covers[b] = nil }
        sort()
        try? save()
        drop(gone.values.flatMap { [$0.file, $0.words] } + pictures.values.filter { !covers.values.contains($0) })
    }

    private func drop(_ files: some Sequence<String?>) {
        waiting.formUnion(files.compactMap { $0 })
        changed()
        tidy()
    }

    /// Delete what is no longer kept, except what is still being played.
    func tidy() {
        for f in waiting where !inUse(url(f)) {
            try? FileManager.default.removeItem(at: url(f))
            waiting.remove(f)
        }
    }
}
