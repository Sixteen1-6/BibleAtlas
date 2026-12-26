// The reader's folder: the way back to it, what is in it, and copying from it.
// It may be in iCloud Drive, so everything here waits, and none of it runs on
// the main thread. The folder is only ever read.

import AVFoundation

enum ListenFolder {
    enum Trouble: Error { case closed }

    /// Remember a folder that was just picked.
    static func bookmark(_ url: URL) throws -> Data {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        return try url.bookmarkData(options: .minimalBookmark)
    }

    /// Do something in the folder. A new bookmark comes back when the old one has gone stale.
    static func open<T: Sendable>(_ bookmark: Data, _ work: (URL) async throws -> T) async throws -> (T, Data?) {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) else { throw Trouble.closed }
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        let fresh = stale ? try? url.bookmarkData(options: .minimalBookmark) : nil
        return (try await work(url), fresh)
    }

    /// The recordings at the top of the folder, whether or not they are on this iPhone yet.
    static func look(_ folder: URL) async throws -> [ListenFound] {
        try await read(folder) { dir in
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { throw Trouble.closed }
            return names.compactMap { raw in
                // One still in iCloud may be listed as ".Name.mp3.icloud".
                let name = raw.hasPrefix(".") && raw.hasSuffix(".icloud") ? String(raw.dropFirst().dropLast(7)) : raw
                guard !name.hasPrefix("."), FileNames.audio.contains(FileNames.ending(name)) else { return nil }
                // What iCloud promises: the size of the recording itself, not of what stands in for it.
                let v = try? dir.appendingPathComponent(name).promisedItemResourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                return ListenFound(name: name, bytes: v?.fileSize, changed: v?.contentModificationDate ?? .distantPast)
            }
        }
    }

    /// Copy one, and read what it says about itself. Nil if this iPhone cannot play it.
    static func copy(_ f: ListenFound, from folder: URL, to home: URL) async throws -> ListenPiece? {
        let file = "\(UUID().uuidString).\(FileNames.ending(f.name))", url = home.appendingPathComponent(file)
        var good = false
        defer { if !good { try? FileManager.default.removeItem(at: url) } }
        try await read(folder.appendingPathComponent(f.name)) { try FileManager.default.copyItem(at: $0, to: url) }
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let (plays, length, tags) = try? await asset.load(.isPlayable, .duration, .commonMetadata), plays, length.seconds > 0, length.seconds.isFinite else {
            try Task.checkCancellation()
            return nil
        }
        func tag(_ id: AVMetadataIdentifier) async -> String? { try? await AVMetadataItem.metadataItems(from: tags, filteredByIdentifier: id).first?.load(.stringValue) }
        let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let piece = ListenPiece(name: f.name, file: file, bytes: bytes, title: title(await tag(.commonIdentifierTitle), f.name), by: said(await tag(.commonIdentifierArtist)), seconds: length.seconds)
        good = true
        return piece
    }

    /// The title in the file, unless it says nothing ("Track 3"), then the file's name.
    static func title(_ tag: String?, _ name: String) -> String {
        if let t = said(tag), t.contains(where: \.isLetter), t.range(of: #"^(track|audio|untitled|unknown)[\s\d]*$"#, options: [.regularExpression, .caseInsensitive]) == nil { return t }
        return FileNames.stem(name).replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func said(_ s: String?) -> String? { s.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }

    /// Read what Files hands over. This waits for iCloud to bring it, and stops waiting when the task is stopped.
    private static func read<T: Sendable>(_ url: URL, _ work: (URL) throws -> T) async throws -> T {
        nonisolated(unsafe) let c = NSFileCoordinator()
        var trouble: NSError?
        var result: Result<T, Error>?
        await withTaskCancellationHandler {
            c.coordinate(readingItemAt: url, options: .withoutChanges, error: &trouble) { u in result = Result { try work(u) } }
        } onCancel: {
            c.cancel()
        }
        try Task.checkCancellation()
        guard trouble == nil, let result else { throw Trouble.closed }
        return try result.get()
    }
}
