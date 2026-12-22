// Adds the files a reader picked: recordings, their words, pictures, folders
// and zips of these. Each chapter is kept as soon as it is read, so stopping
// halfway keeps what was done. Follows add() in web/src/data/own-audio.ts.

import AVFoundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// What came of adding some files.
struct Added: Sendable, Equatable {
    enum Why: Int, CaseIterable, Sendable {
        case unnamed, unnamedPicture, otherKind, noRecording, cannotPlay, damaged, locked, zipInZip
    }
    struct LeftOut: Sendable, Equatable {
        let name: String
        let why: Why
    }
    var chapters: Set<Place> = []
    var words: Set<Place> = []
    var covers: Set<Int> = []
    var leftOut: [LeftOut] = []
    var stopped = false
}

/// A failure with words for the reader.
struct AddTrouble: Error, Equatable { let text: String }

@MainActor @Observable
final class AudioAdder {
    struct Progress: Equatable, Sendable {
        var done = 0
        /// 0 while the files are still being looked through.
        var total = 0
        var place: Place?
    }

    private(set) var progress: Progress?
    private(set) var added: Added?
    private(set) var trouble: String?
    var busy: Bool { progress != nil }

    @ObservationIgnored private let shelf: OwnAudioShelf
    @ObservationIgnored private let names: FileNames
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid

    init(shelf: OwnAudioShelf, books: [Book]) {
        self.shelf = shelf
        names = FileNames(books: books)
    }

    /// Add these. They may be anywhere the Files app can reach.
    func add(_ urls: [URL]) {
        guard !busy, !urls.isEmpty else { return }
        forgetResult()
        progress = Progress()
        // The phone may be locked meanwhile: ask for time to go on, and do not lock by itself.
        UIApplication.shared.isIdleTimerDisabled = true
        background = UIApplication.shared.beginBackgroundTask(withName: "Adding recordings") { [weak self] in self?.endBackground() }
        let shelf = shelf, names = names
        work = Task {
            do {
                let got = try await Task.detachedKeepingCancellation { try await Adding(shelf: shelf, names: names) { p in await self.show(p) }.run(urls) }
                added = got
            } catch let e as AddTrouble {
                trouble = e.text
            } catch {
                trouble = "Those files could not be read just now. Try again."
            }
            progress = nil
            work = nil
            UIApplication.shared.isIdleTimerDisabled = false
            endBackground()
        }
    }

    func stop() { work?.cancel() }
    func finished() async { await work?.value }
    func forgetResult() {
        added = nil
        trouble = nil
    }

    private func show(_ p: Progress) { if progress != nil { progress = p } }

    /// A little is always left for the phone itself.
    nonisolated static func noRoom(need: UInt64, free: UInt64) -> String? {
        guard need + 200_000_000 > free, need > 0 else { return nil }
        return "These recordings need \(AudioText.size(Int(need))) and this iPhone has \(AudioText.size(Int(free))) free. Make some room, or add fewer books at a time."
    }

    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }
}

private extension Task where Success == Never, Failure == Never {
    /// Run away from the main thread, and stop when the task that asked is stopped.
    static func detachedKeepingCancellation<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let t = Task<T, Error>.detached(priority: .userInitiated) { try await work() }
        return try await withTaskCancellationHandler { try await t.value } onCancel: { t.cancel() }
    }
}

/// One go at adding files. Runs off the main thread.
private struct Adding: Sendable {
    let shelf: OwnAudioShelf
    let names: FileNames
    let show: @Sendable (AudioAdder.Progress) async -> Void

    /// A file that could be added: by itself, or inside a zip.
    struct Item: Sendable {
        enum Source: Sendable { case file(URL), zip(ZipReader, ZipReader.Entry) }
        let path: String
        let zip: String
        /// 0 for loose files, then one number for each zip.
        let group: Int
        let size: UInt64
        let source: Source
        /// Picked by itself, not found in a folder or zip.
        let chosen: Bool
    }

    func run(_ urls: [URL]) async throws -> Added {
        let open = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { open.forEach { $0.stopAccessingSecurityScopedResource() } }
        var out = Added()
        do { try await add(urls, &out) } catch is CancellationError { out.stopped = true }
        return out
    }

    private func add(_ urls: [URL], _ out: inout Added) async throws {
        await show(.init())
        var items: [Item] = [], zips = 0

        func look(_ url: URL, path: String, chosen: Bool) async throws {
            try Task.checkCancellation()
            guard FileNames.ending(path) == "zip" else {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                items.append(Item(path: path, zip: "", group: 0, size: UInt64(size), source: .file(url), chosen: chosen))
                return
            }
            // One bad zip never stops the good ones beside it.
            do {
                let zip = try await read(url) { try ZipReader($0) }
                zips += 1
                for e in zip.entries where !e.path.hasSuffix("/") {
                    items.append(Item(path: e.path, zip: FileNames.base(path), group: zips, size: e.size, source: .zip(zip, e), chosen: false))
                }
            } catch let e as CancellationError { throw e } catch {
                out.leftOut.append(.init(name: FileNames.base(path), why: .damaged))
            }
        }

        for url in urls {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                let inside = (try? await read(url) { files(in: $0) }) ?? []
                for path in inside { try await look(url.appendingPathComponent(path), path: "\(url.lastPathComponent)/\(path)", chosen: false) }
            } else {
                // The folder it was picked from may name the book, as in "John/03.mp3".
                try await look(url, path: "\(url.deletingLastPathComponent().lastPathComponent)/\(url.lastPathComponent)", chosen: true)
            }
        }

        // Sort them into recordings, words and pictures.
        var sounds: [(item: Item, place: Place)] = [], texts = sounds, pictures: [Item] = []
        for it in items {
            let name = FileNames.base(it.path), ending = FileNames.ending(it.path)
            if it.path.hasPrefix("__MACOSX/") || name.hasPrefix(".") { continue }
            let sound = FileNames.audio.contains(ending), words = FileNames.words.contains(ending), picture = FileNames.pictures.contains(ending)
            if ending == "zip" { out.leftOut.append(.init(name: name, why: .zipInZip)) }
            guard sound || words || picture else {
                // Say so for a file they chose themselves. A zip or folder may hold anything.
                if it.chosen, ending != "zip" { out.leftOut.append(.init(name: name, why: .otherKind)) }
                continue
            }
            if case .zip(_, let e) = it.source, e.locked {
                out.leftOut.append(.init(name: name, why: .locked))
            } else if picture {
                pictures.append(it)
            } else if let place = names.place(of: it.path, zip: it.zip) {
                if sound { sounds.append((it, place)) } else { texts.append((it, place)) }
            } else {
                out.leftOut.append(.init(name: name, why: .unnamed))
            }
        }
        // In Bible order, so stopping halfway keeps the first books whole. Of two
        // files for one chapter the later still comes last, and stays.
        sounds = sounds.enumerated().sorted { ($0.element.place.book, $0.element.place.chapter, $0.offset) < ($1.element.place.book, $1.element.place.chapter, $1.offset) }.map(\.element)

        // A false zip can claim any size: never add up past what a number holds.
        try checkRoom(for: sounds.reduce(0) { min($0 + min($1.item.size, 1 << 50), 1 << 50) })

        var p = AudioAdder.Progress(done: 0, total: sounds.count + texts.count, place: nil)
        for (it, place) in sounds {
            p.place = place
            await show(p)
            let good = try await each {
                let file = "\(UUID().uuidString).\(FileNames.ending(it.path))"
                try await making(file) { url in
                    try await fetch(it, to: url)
                    let asset = AVURLAsset(url: url)
                    // An iPhone plays most kinds of sound but not all: find out now, not when Play is pressed.
                    guard let (plays, length) = try? await asset.load(.isPlayable, .duration), plays, length.seconds > 0,
                          let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty
                    else {
                        try Task.checkCancellation()
                        out.leftOut.append(.init(name: FileNames.base(it.path), why: .cannotPlay))
                        return false
                    }
                    let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    try await shelf.keep(place, file: file, bytes: bytes, seconds: length.seconds)
                    out.chapters.insert(place)
                    return true
                }
            }
            if !good { out.leftOut.append(.init(name: FileNames.base(it.path), why: .damaged)) }
            p.done += 1
        }
        for (it, place) in texts {
            p.place = place
            await show(p)
            let good = try await each {
                guard await shelf.has(place) else {
                    out.leftOut.append(.init(name: FileNames.base(it.path), why: .noRecording))
                    return
                }
                let lines = it.size < 10 << 20 ? Captions.read(try await contents(it)) : []
                guard !lines.isEmpty else { throw ZipTrouble.damaged }
                let file = "\(UUID().uuidString).json"
                try await making(file) { url in
                    try JSONEncoder().encode(lines).write(to: url)
                    try await shelf.keepWords(place, file: file)
                    out.words.insert(place)
                    return true
                }
            }
            if !good { out.leftOut.append(.init(name: FileNames.base(it.path), why: .damaged)) }
            p.done += 1
        }
        for it in pictures {
            // "cover.jpg" is for the books it came with: those in its zip, or in its folder.
            let folder = it.path.lastIndex(of: "/").map { String(it.path[...$0]) } ?? ""
            let picked = sounds.filter { $0.item.group == it.group }
            let near = picked.filter { $0.item.path.hasPrefix(folder) }
            var which: Set<Int>
            switch names.picture(it.path) {
            case .book(let b): which = [b]
            case .all: which = Set((near.isEmpty && it.chosen ? picked : near).map(\.place.book))
            case nil: which = []
            }
            which.formIntersection(await shelf.booksKept)
            if which.isEmpty {
                if it.chosen { out.leftOut.append(.init(name: FileNames.base(it.path), why: names.picture(it.path) == nil ? .unnamedPicture : .noRecording)) }
                continue
            }
            let good = try await each {
                let picture = try await smaller(it)
                let file = "\(UUID().uuidString).jpg"
                try await making(file) { url in
                    try picture.write(to: url)
                    try await shelf.keepCover(file, for: which)
                    out.covers.formUnion(which)
                    return true
                }
            }
            if !good { out.leftOut.append(.init(name: FileNames.base(it.path), why: .damaged)) }
        }
    }

    /// Do one file. False if that file is at fault, and the next can go on.
    private func each(_ work: () async throws -> Void) async throws -> Bool {
        try Task.checkCancellation()
        do {
            try await work()
            return true
        } catch {
            try Task.checkCancellation()
            if (error as? CocoaError)?.code == .fileWriteOutOfSpace || (error as? POSIXError)?.code == .ENOSPC {
                throw AddTrouble(text: "This iPhone has no more room. What was added before that is kept.")
            }
            return false
        }
    }

    /// Make a file in the shelf's folder, and leave nothing behind if it is not kept.
    private func making(_ file: String, _ work: (URL) async throws -> Bool) async throws {
        let url = await shelf.url(file)
        var good = false
        defer { if !good { try? FileManager.default.removeItem(at: url) } }
        good = try await work(url)
    }

    // MARK: Reading

    /// Read what Files hands over. This waits for iCloud Drive and others to
    /// bring the file here first, and stops waiting when the task is stopped.
    private func read<T: Sendable>(_ url: URL, _ work: (URL) throws -> T) async throws -> T {
        nonisolated(unsafe) let c = NSFileCoordinator()
        var trouble: NSError?
        var result: Result<T, Error>?
        await withTaskCancellationHandler {
            c.coordinate(readingItemAt: url, options: .withoutChanges, error: &trouble) { u in result = Result { try work(u) } }
        } onCancel: {
            c.cancel()
        }
        try Task.checkCancellation()
        if let trouble { throw trouble }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    private func files(in folder: URL) -> [String] {
        guard let e = FileManager.default.enumerator(atPath: folder.path) else { return [] }
        var out: [String] = []
        while let path = e.nextObject() as? String {
            guard e.fileAttributes?[.type] as? FileAttributeType == .typeRegular else { continue }
            // A file still in iCloud may be listed as ".John 3.mp3.icloud".
            let name = FileNames.base(path)
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                out.append(String(path.dropLast(name.count)) + name.dropFirst().dropLast(7))
            } else {
                out.append(path)
            }
        }
        return out.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func fetch(_ it: Item, to url: URL) async throws {
        switch it.source {
        case .file(let from): try await read(from) { try FileManager.default.copyItem(at: $0, to: url) }
        case .zip(let zip, let entry): try zip.copy(entry, to: url)
        }
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
    }

    /// A small file's bytes, by way of a file of our own.
    private func contents(_ it: Item) async throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try await fetch(it, to: url)
        return try Data(contentsOf: url)
    }

    /// A picture no larger than a phone shows, so a cover never costs megabytes.
    private func smaller(_ it: Item) async throws -> Data {
        guard it.size < 100 << 20 else { throw ZipTrouble.unsupported }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 900,
        ]
        let out = NSMutableData()
        guard let source = CGImageSourceCreateWithData(try await contents(it) as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let to = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw ZipTrouble.damaged }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
        guard CGImageDestinationFinalize(to) else { throw ZipTrouble.damaged }
        return out as Data
    }

    /// Say so before starting when it plainly will not fit.
    private func checkRoom(for need: UInt64) throws {
        let folder = shelf.folder
        let v = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        // The first counts what iOS would clear away for this. It can be 0 when it is not known.
        let free = max(v?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(v?.volumeAvailableCapacity ?? 0))
        guard free > 0 else { return }
        if let text = AudioAdder.noRoom(need: need, free: UInt64(free)) { throw AddTrouble(text: text) }
    }
}

/// Words shared by the screens.
enum AudioText {
    static func size(_ bytes: Int) -> String { bytes >= 1_000_000_000 ? String(format: "%.1f GB", Double(bytes) / 1e9) : "\(max(1, Int((Double(bytes) / 1e6).rounded()))) MB" }
    static func count(_ n: Int, _ one: String) -> String { "\(n.formatted()) \(one)\(n == 1 ? "" : "s")" }
    static func clock(_ seconds: Double) -> String {
        let t = Int(max(0, seconds.isFinite ? seconds : 0).rounded())
        let end = String(format: "%02d", t % 60)
        return t >= 3600 ? "\(t / 3600):\(String(format: "%02d", t / 60 % 60)):\(end)" : "\(t / 60):\(end)"
    }
    /// "3 minutes 5 seconds", for VoiceOver.
    static func spoken(_ seconds: Double) -> String {
        Duration.seconds(max(0, seconds.isFinite ? seconds : 0).rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}
