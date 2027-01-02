// The photos the app and its widget share: copies, and one list of them, in a folder
// both may open (the App Group). The app writes there; the widget only reads.

import Foundation

struct PhotoKept: Codable, Sendable, Equatable {
    /// The way back to the reader's folder. Only the app can use it.
    var folder: Data?
    /// What the folder is called, to say which one it is.
    var title: String?
    var photos: [PhotoCopy] = []
    var plan = PhotoPlan()
    /// Files that are not pictures this iPhone can read: "name|bytes|when changed".
    var refused: Set<String> = []
    /// Since when the folder has looked empty.
    var emptySince: Date?
}

// A list from another version may lack something. It must still be read.
extension PhotoKept {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        folder = try c.decodeIfPresent(Data.self, forKey: .folder)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        photos = try c.decodeIfPresent([PhotoCopy].self, forKey: .photos) ?? []
        plan = try c.decodeIfPresent(PhotoPlan.self, forKey: .plan) ?? PhotoPlan()
        refused = try c.decodeIfPresent(Set<String>.self, forKey: .refused) ?? []
        emptySince = try c.decodeIfPresent(Date.self, forKey: .emptySince)
    }
}

/// Where the copies are.
struct PhotoShelf: Sendable {
    static let group = "group.com.everyversemap.app"
    /// Nil only if the app was signed without its App Group.
    static let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        .map { PhotoShelf(home: $0.appendingPathComponent("Photos", isDirectory: true)) }

    enum Found: Equatable { case nothing, locked, kept(PhotoKept) }

    let home: URL
    var list: URL { home.appendingPathComponent("photos.json") }
    func url(_ p: PhotoCopy) -> URL { home.appendingPathComponent(p.file) }

    /// `locked`: there is a list, and it cannot be read before the phone is first unlocked.
    func read() -> Found {
        guard FileManager.default.fileExists(atPath: list.path) else { return .nothing }
        guard let data = try? Data(contentsOf: list) else { return .locked }
        // One that is damaged is begun anew: the reader's folder still has everything.
        return (try? JSONDecoder().decode(PhotoKept.self, from: data)).map(Found.kept) ?? .nothing
    }
}

/// What the widget shows from a moment on.
struct PhotoTurn: Equatable, Sendable {
    enum Shows: Equatable, Sendable {
        case photo(URL)
        /// No folder was chosen.
        case choose
        /// A folder was chosen, and no photo has been copied yet.
        case coming
        /// The phone has just started and was not unlocked yet.
        case locked
    }
    let date: Date
    let shows: Shows

    /// Now and the next hours, and when to ask again.
    static func next(_ count: Int, from now: Date, on shelf: PhotoShelf?) -> (turns: [PhotoTurn], again: Date?) {
        let kept: PhotoKept
        switch shelf?.read() ?? .nothing {
        case .nothing: return ([PhotoTurn(date: now, shows: .choose)], nil)
        case .locked: return ([PhotoTurn(date: now, shows: .locked)], now + 15 * 60)
        case .kept(let k): kept = k
        }
        guard kept.folder != nil else { return ([PhotoTurn(date: now, shows: .choose)], nil) }
        let files = Dictionary(kept.photos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let hour = PhotoPlan.hour(now)
        let turns: [PhotoTurn] = (0..<count).compactMap { i in
            guard let shelf, let p = kept.plan.photo(at: hour + i).flatMap({ files[$0] }) else { return nil }
            return PhotoTurn(date: i == 0 ? now : PhotoPlan.start(of: hour + i), shows: .photo(shelf.url(p)))
        }
        // The app says so when there are some.
        guard !turns.isEmpty else { return ([PhotoTurn(date: now, shows: .coming)], nil) }
        return (turns, PhotoPlan.start(of: hour + count))
    }
}
