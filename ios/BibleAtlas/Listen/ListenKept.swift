// What Listen remembers, and what it decides: which recordings to copy, which
// to let go, and what to play next. No files and no sound here.

import Foundation

/// A recording as the folder has it. The size is nil while iCloud does not say.
struct ListenFound: Sendable, Equatable {
    let name: String
    let bytes: Int?
    var changed = Date.distantPast
}

struct ListenPiece: Codable, Sendable, Equatable, Identifiable {
    enum Turn: String, Codable, Sendable { case waiting, passed, heard }

    var id = UUID()
    /// Its name in the reader's folder.
    let name: String
    /// Our copy, in our folder.
    let file: String
    let bytes: Int
    var title: String
    var by: String?
    var seconds: Double
    var at = 0.0
    /// Where it stands in this round. Everything is heard once before anything comes again.
    var turn = Turn.waiting
    /// When the reader's file was last changed, if that is known.
    var changed: Date?
    /// Since when the folder no longer has it.
    var gone: Date?

    /// Far enough in that it is kept until it is finished, whatever the folder does.
    var isHalfHeard: Bool { turn != .heard && at >= 60 }

    /// Only the last words are left: when it is picked up again, it is done.
    static func isDone(at: Double, of length: Double) -> Bool { length > 0 && length - at < min(60, max(5, length * 0.02)) }
}

struct ListenKept: Codable, Sendable, Equatable {
    /// The way back to the reader's folder.
    var folder: Data?
    var pieces: [ListenPiece] = []
    /// The one in the player.
    var now: UUID?
    /// The one before it, to go back to.
    var before: UUID?
    /// Whether Listen was the last thing heard and was not put away.
    var isOpen = false
    var speed = 1.0
    /// Files this iPhone cannot play, so that they are not fetched again: "name|bytes".
    var refused: Set<String> = []

    /// A copy is kept this long after its file left the folder: iCloud's list is not always whole at first.
    static let grace = 6.0 * 3600

    subscript(id: UUID?) -> ListenPiece? {
        get { id.flatMap { i in pieces.first { $0.id == i } } }
        set {
            guard let i = pieces.firstIndex(where: { $0.id == id }) else { return }
            if let newValue { pieces[i] = newValue } else { pieces.remove(at: i) }
        }
    }

    // MARK: The folder

    private static func same(_ p: ListenPiece, _ f: ListenFound) -> Bool {
        guard p.name == f.name, f.bytes == nil || f.bytes == p.bytes else { return false }
        // As long as before, and yet another recording.
        guard let was = p.changed, f.changed != .distantPast else { return true }
        return f.changed.timeIntervalSince(was) < 5
    }

    /// What to copy, newest first.
    func wanted(_ there: [ListenFound]) -> [ListenFound] {
        there.filter { f in !pieces.contains { Self.same($0, f) } && !refused.contains("\(f.name)|\(f.bytes ?? -1)") }
            .sorted { ($1.changed, $0.name) < ($0.changed, $1.name) }
    }

    /// Follow the folder. Gives the copies that can be deleted. A list with nothing in it is not believed.
    mutating func follow(_ there: [ListenFound], at t: Date = .now) -> [String] {
        guard !there.isEmpty else { return [] }
        for i in pieces.indices {
            pieces[i].gone = there.contains { Self.same(pieces[i], $0) } ? nil : pieces[i].gone ?? t
        }
        return drop { p in p.gone.map { t.timeIntervalSince($0) >= Self.grace } == true && !p.isHalfHeard }
    }

    /// Another folder was chosen, or the same one again: what it holds too stays. Of the rest only
    /// the one in the player does, until it is finished, and not even that if it was hardly begun.
    mutating func move(to there: [ListenFound], playing: Bool, at t: Date = .now) -> [String] {
        refused = []
        for i in pieces.indices {
            pieces[i].gone = there.contains { Self.same(pieces[i], $0) } ? nil : t.addingTimeInterval(-Self.grace)
        }
        if let p = self[now], p.gone != nil, !playing, !p.isHalfHeard { now = nil }
        return drop { $0.gone != nil }
    }

    private mutating func drop(_ which: (ListenPiece) -> Bool) -> [String] {
        let out = pieces.filter { $0.id != now && which($0) }
        pieces.removeAll { p in out.contains { $0.id == p.id } }
        if self[before] == nil { before = nil }
        return out.map(\.file)
    }

    // MARK: What to play

    private func isFree(_ p: ListenPiece) -> Bool { p.id != now && (p.gone == nil || p.isHalfHeard) }
    /// Whether there is any but the one in the player.
    var hasAnother: Bool { pieces.contains(where: isFree) }

    /// Put a piece picked by chance in the player: one not offered in this round, then one
    /// that was passed over, then a new round.
    @discardableResult
    mutating func pick(using g: inout some RandomNumberGenerator) -> ListenPiece? {
        let free = pieces.indices.filter { isFree(pieces[$0]) }
        var pool = free.filter { pieces[$0].turn == .waiting }
        if pool.isEmpty { pool = free.filter { pieces[$0].turn == .passed } }
        if pool.isEmpty {
            for i in pieces.indices { (pieces[i].turn, pieces[i].at) = (.waiting, pieces[i].id == now ? pieces[i].at : 0) }
            pool = free
        }
        // The only one there is comes again.
        guard let i = pool.randomElement(using: &g) ?? pieces.firstIndex(where: { $0.id == now }) else { return nil }
        if pieces[i].id == now { pieces[i].at = 0 } else { before = now }
        now = pieces[i].id
        return pieces[i]
    }

    /// The one in the player was heard to its end.
    mutating func finish() {
        self[now]?.turn = .heard
        self[now]?.at = 0
    }

    /// The reader went on before the end.
    mutating func pass() {
        guard let p = self[now], p.turn != .heard else { return }
        if ListenPiece.isDone(at: p.at, of: p.seconds) { return finish() }
        self[now]?.turn = .passed
        // Hardly begun: pressed past, not left.
        if p.at < 60 { self[now]?.at = 0 }
    }

    /// Back to the one before, where it was left. A second press comes forward again.
    mutating func goBack() -> ListenPiece? {
        guard let p = self[before] else { return nil }
        (now, before) = (p.id, now)
        if p.turn == .heard { self[now]?.turn = .waiting }
        return self[now]
    }
}

// A list from an older version may lack what a newer one added. It must still be read:
// a list that cannot be read is begun anew, and with it every copy.
extension ListenPiece {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name), file: try c.decode(String.self, forKey: .file),
                  bytes: try c.decode(Int.self, forKey: .bytes), title: try c.decode(String.self, forKey: .title), seconds: try c.decode(Double.self, forKey: .seconds))
        by = try c.decodeIfPresent(String.self, forKey: .by)
        at = try c.decodeIfPresent(Double.self, forKey: .at) ?? 0
        turn = try c.decodeIfPresent(Turn.self, forKey: .turn) ?? .waiting
        changed = try c.decodeIfPresent(Date.self, forKey: .changed)
        gone = try c.decodeIfPresent(Date.self, forKey: .gone)
    }
}

extension ListenKept {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        folder = try c.decodeIfPresent(Data.self, forKey: .folder)
        pieces = try c.decodeIfPresent([ListenPiece].self, forKey: .pieces) ?? []
        now = try c.decodeIfPresent(UUID.self, forKey: .now)
        before = try c.decodeIfPresent(UUID.self, forKey: .before)
        isOpen = try c.decodeIfPresent(Bool.self, forKey: .isOpen) ?? false
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? 1
        refused = try c.decodeIfPresent(Set<String>.self, forKey: .refused) ?? []
    }
}
