// How deep the app goes, as web/src/depth.ts: everyone starts at Simple, and
// nothing deeper shows before it is asked for.

import SwiftUI

enum Depth: String, CaseIterable, Comparable {
    case simple, study, deep
    static let key = "depth"

    var name: String {
        switch self {
        case .simple: "Simple"
        case .study: "Study"
        case .deep: "Deep"
        }
    }

    /// What it adds, in one plain sentence: DEPTH_INFO in web/src/depth.ts, for what this app itself holds.
    var about: String {
        switch self {
        case .simple: "Simple shows the English, its strongest links and its places."
        case .study: "Study adds the Hebrew and Greek, more links and why they are linked, people, journeys, study notes and old dictionaries."
        case .deep: "Deep lights every link that readers voted for, and adds how a verse is written, the New Testament in Syriac, and the notes of Christian writers."
        }
    }

    static func < (a: Depth, b: Depth) -> Bool { allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)! }
}

/// What a tapped verse opens to, along the bottom of the page.
enum VerseTab: String, Hashable, Codable {
    case read, links, places, writers, words, more

    /// The level it shows at.
    var depth: Depth {
        switch self {
        case .read, .links, .places, .more: .simple
        case .words: .study
        case .writers: .deep
        }
    }

    var name: String { rawValue.capitalized }
}
