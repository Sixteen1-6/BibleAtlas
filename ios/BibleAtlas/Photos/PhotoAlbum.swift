// The photo widget's photos: copies of what is in a folder the reader chose. They are
// kept where the widget can open them, with the phone locked too, and nowhere else:
// not in Apple Photos, and nothing is sent. The folder is followed as Listen follows
// its own, and only ever read.

import SwiftUI
import WidgetKit

@MainActor @Observable
final class PhotoAlbum {
    static let shared = PhotoAlbum(shelf: PhotoShelf.shared)
    nonisolated static let endings: Set<String> = ["jpg", "jpeg", "heic", "heif", "png", "webp", "tif", "tiff"]
    /// An empty folder is believed after this long: iCloud's list is not always whole at first.
    nonisolated static let patience = 3600.0

    /// `missed`: some could not be fetched yet. The last two are about a folder that was just chosen, and not taken.
    enum Folder: Equatable { case fine, closed, noPhotos, noRoom, missed, otherClosed, otherEmpty }

    private(set) var kept = PhotoKept()
    private(set) var folder = Folder.fine
    /// Photos brought so far, and how many there are to bring. Nil when it rests.
    private(set) var copying: (done: Int, total: Int)?
    /// While a folder that was just chosen is looked into.
    private(set) var isLooking = false

    @ObservationIgnored private let shelf: PhotoShelf?
    /// Asks iOS to draw the widget again. Tests count it.
    @ObservationIgnored private let redraw: () -> Void
    @ObservationIgnored private var clock: () -> Date
    /// Until the list was read, it must not be written over.
    @ObservationIgnored private var unread = true
    /// What looks into the folder and copies. One at a time.
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var works = 0
    /// The app came to the front while it worked: look once more after.
    @ObservationIgnored private var again = false
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid

    init(shelf: PhotoShelf?, clock: @escaping () -> Date = { .now }, redraw: @escaping () -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: PhotoCard.kind) }) {
        (self.shelf, self.clock, self.redraw) = (shelf, clock, redraw)
    }

    // MARK: Keeping

    /// Read what is kept. Nothing is made on the phone before a folder is chosen.
    func begin() {
        guard unread, let shelf else { return }
        switch shelf.read() {
        case .locked: return
        case .nothing: break
        case .kept(let k): kept = k
        }
        unread = false
        sweep()
    }

    /// False if it could not be written: the widget then still goes by the list before.
    @discardableResult private func save() -> Bool {
        guard !unread, let shelf else { return false }
        do {
            try JSONEncoder().encode(kept).write(to: shelf.list, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch { return false }
    }

    private func makeHome(_ shelf: PhotoShelf) throws {
        try FileManager.default.createDirectory(at: shelf.home, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var f = shelf.home, v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? f.setResourceValues(v)
    }

    /// Delete whatever the list does not name: what a stopped copy left behind.
    private func sweep() {
        guard let shelf else { return }
        let named = Set(kept.photos.map(\.file) + [shelf.list.lastPathComponent])
        remove(((try? FileManager.default.contentsOfDirectory(atPath: shelf.home.path)) ?? []).filter { !named.contains($0) })
    }

    private func remove(_ files: [String]) {
        guard let shelf else { return }
        for f in files { try? FileManager.default.removeItem(at: shelf.home.appendingPathComponent(f)) }
    }

    /// Another list of photos. The list is written before a copy it no longer names is deleted.
    private func put(_ photos: [PhotoCopy]) {
        let gone = Set(kept.photos.map(\.file)).subtracting(photos.map(\.file))
        kept.photos = photos
        var g = SystemRandomNumberGenerator()
        kept.plan.change(to: photos.map(\.id), at: PhotoPlan.hour(clock()), using: &g)
        if save() { remove(Array(gone)) }
    }

    // MARK: What the reader does

    func choose(_ url: URL) {
        begin()
        guard !unread, let shelf else { return folder = .closed }
        work?.cancel()
        folder = .fine
        isLooking = true
        run { [self] in
            do {
                let mark = try ListenFolder.bookmark(url)
                let (there, _) = try await ListenFolder.open(mark) { try await ListenFolder.look($0, for: Self.endings) }
                try Task.checkCancellation()
                isLooking = false
                // The folder there was, if any, is still the one that is followed.
                guard !there.isEmpty else { return folder = kept.folder == nil ? .noPhotos : .otherEmpty }
                try makeHome(shelf)
                (kept.folder, kept.title, kept.refused, kept.emptySince) = (mark, url.lastPathComponent, [], nil)
                follow(there)
                save()
                redraw()
                await copy()
            } catch {
                guard !Task.isCancelled else { return }
                isLooking = false
                folder = kept.folder == nil ? .closed : .otherClosed
            }
        }
    }

    /// Delete every copy and forget the folder. The folder itself is not touched.
    func stop() {
        begin()
        // Not before the list was read: it would stay, and its photos with it.
        guard !unread else { return }
        work?.cancel()
        folder = .fine
        isLooking = false
        copying = nil
        again = false
        kept = PhotoKept()
        // No list is as good as an empty one.
        if !save(), let shelf { try? FileManager.default.removeItem(at: shelf.list) }
        sweep()
        redraw()
    }

    /// Bring what is new and let go of what left. Asked each time the app comes to the front.
    func refresh() {
        begin()
        guard !unread, kept.folder != nil else { return }
        guard work == nil else { return again = true }
        run { [self] in await copy() }
    }

    func finished() async { await work?.value }

    // MARK: The folder

    /// After what was asked before, and with the usual extra time when the app is left.
    private func run(_ job: @escaping @MainActor () async -> Void) {
        let was = work
        works += 1
        let mine = works
        if background == .invalid {
            background = UIApplication.shared.beginBackgroundTask(withName: "Photos") { [weak self] in
                MainActor.assumeIsolated {
                    // Time is up. What is missing comes the next time.
                    if self?.copying != nil { self?.redraw() }
                    self?.work?.cancel()
                    self?.endBackground()
                }
            }
        }
        work = Task {
            await was?.value
            if !Task.isCancelled { await job() }
            guard works == mine else { return }
            work = nil
            isLooking = false
            endBackground()
            if again {
                again = false
                refresh()
            }
        }
    }

    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    private static func same(_ p: PhotoCopy, _ f: ListenFound) -> Bool {
        guard p.name == f.name, p.bytes == nil || f.bytes == nil || p.bytes == f.bytes else { return false }
        guard let was = p.changed, f.changed != .distantPast else { return true }
        return abs(f.changed.timeIntervalSince(was)) < 1
    }
    private static func mark(_ f: ListenFound) -> String { "\(f.name)|\(f.bytes ?? -1)|\(Int(f.changed.timeIntervalSince1970))" }

    /// Let go of the photos the folder no longer has. One that only changed stays until its new copy is here.
    private func follow(_ there: [ListenFound]) {
        if there.isEmpty {
            let since = kept.emptySince ?? clock()
            if kept.emptySince == nil { kept.emptySince = since; save() }
            guard clock().timeIntervalSince(since) >= Self.patience else { return }
        } else if kept.emptySince != nil {
            kept.emptySince = nil
            save()
        }
        if !there.isEmpty {
            let still = kept.refused.intersection(there.map(Self.mark))
            if still != kept.refused { kept.refused = still; save() }
        }
        let names = Set(there.map(\.name)), left = kept.photos.filter { names.contains($0.name) }
        if left.count != kept.photos.count { put(left) }
    }

    private func copy() async {
        guard let mark = kept.folder, let shelf else { return }
        let was = kept.photos
        var drawn = !kept.photos.isEmpty
        defer {
            copying = nil
            // What was copied before it was stopped counts too. After "stop" it was asked already.
            if kept.photos != was, kept.folder != nil { redraw() }
        }
        do {
            let (_, fresh) = try await ListenFolder.open(mark) { dir in
                let there = try await ListenFolder.look(dir, for: Self.endings)
                try Task.checkCancellation()
                self.follow(there)
                let wanted = self.wanted(there)
                await ListenFolder.ask(for: wanted, in: dir)
                var full = false, missed = false
                for (i, f) in wanted.enumerated() {
                    try Task.checkCancellation()
                    guard Listen.room(shelf.home) - (f.bytes ?? 0) > Listen.reserve else {
                        full = true
                        break
                    }
                    self.show(i, wanted.count)
                    let file = "\(UUID().uuidString).jpg", to = shelf.home.appendingPathComponent(file)
                    do {
                        let isPicture = try await Self.bring(dir.appendingPathComponent(f.name), to)
                        try Task.checkCancellation()
                        if isPicture { self.add(f, file) } else { self.refuse(f) }
                    } catch {
                        // One that cannot be read now is tried again the next time. The others still come.
                        try? FileManager.default.removeItem(at: to)
                        try Task.checkCancellation()
                        missed = true
                    }
                    if !drawn, !self.kept.photos.isEmpty {
                        drawn = true
                        self.redraw()
                    }
                }
                self.say(full ? .noRoom : missed ? .missed : there.isEmpty || wanted.isEmpty && self.kept.photos.isEmpty ? .noPhotos : .fine)
            }
            if let fresh, !Task.isCancelled, kept.folder == mark { kept.folder = fresh; save() }
        } catch ListenFolder.Trouble.closed {
            // With the phone locked that is no wonder.
            if UIApplication.shared.isProtectedDataAvailable { folder = .closed }
        } catch {}
    }

    /// Copy one. Nothing is left behind if it is no picture.
    nonisolated private static func bring(_ from: URL, _ to: URL) async throws -> Bool {
        let good = try await ListenFolder.read(from) { url in try autoreleasepool { try PhotoPicture.copy(url, to: to) } }
        if good { try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: to.path) }
        return good
    }

    private func wanted(_ there: [ListenFound]) -> [ListenFound] {
        let had = Dictionary(kept.photos.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        return there.filter { f in had[f.name].map { !Self.same($0, f) } ?? true && !kept.refused.contains(Self.mark(f)) }.sorted { $0.name < $1.name }
    }

    private func say(_ f: Folder) { folder = f }
    private func show(_ done: Int, _ total: Int) { copying = (done, total) }

    private func add(_ f: ListenFound, _ file: String) {
        let changed = f.changed == .distantPast ? nil : f.changed
        var all = kept.photos
        if let i = all.firstIndex(where: { $0.name == f.name }) {
            // Another picture under the same name takes its place, and its turn.
            (all[i].file, all[i].bytes, all[i].changed) = (file, f.bytes, changed)
        } else {
            all.append(PhotoCopy(name: f.name, file: file, bytes: f.bytes, changed: changed))
        }
        put(all)
    }

    private func refuse(_ f: ListenFound) {
        kept.refused.insert(Self.mark(f))
        put(kept.photos.filter { $0.name != f.name })
    }
}
