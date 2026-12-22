import SwiftUI

@MainActor @Observable
final class Player {
    static let shared = Player()
    /// The chapter in the player, playing or paused.
    private(set) var now: Place?
    private(set) var playing = false
    /// The verse being read, by its number in `now`, when the words say.
    private(set) var verse: Int?
    /// Where chapters come from, first match wins.
    private(set) var shelves: [any AudioShelf] = []

    func begin(atlas: Atlas) {}
    func has(_ place: Place) -> Bool { shelves.contains { $0.has(place) } }
}
