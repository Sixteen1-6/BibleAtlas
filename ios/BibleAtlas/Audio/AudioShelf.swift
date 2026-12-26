// Where recordings of chapters come from. The player asks a shelf and never
// knows which kind it is. Today there is one shelf, the reader's own files
// (OwnAudioShelf). A voice for everyone, if one is chosen later, is another
// type that conforms to this and is added to Player.shelves; nothing else in
// the player or on the page needs to change. None is included now.

import Foundation

/// One thing said: from, to (seconds), the words, and the verse they are in when the file says.
struct CaptionLine: Codable, Sendable, Equatable {
    let from: Double
    let to: Double
    let text: String
    let verse: Int?
}

/// A chapter's recording, ready to play.
struct Recording: Sendable {
    let place: Place
    /// A file on this device, or an address to stream from.
    let url: URL
    let lines: [CaptionLine]
    let cover: URL?
}

@MainActor
protocol AudioShelf: AnyObject {
    var id: String { get }
    /// The chapters it holds, in Bible order.
    var chapters: [Place] { get }
    func has(_ place: Place) -> Bool
    func recording(of place: Place) async -> Recording?
}
