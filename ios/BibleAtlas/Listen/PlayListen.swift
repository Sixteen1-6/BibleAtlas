// "Play Listen" for Shortcuts and Siri. It runs in the app itself, started in
// the background if need be, with the phone locked and no window open. So it
// asks nothing of the screens or the Bible's text: only of Listen.

import AppIntents

struct PlayListen: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Listen"
    static let description = IntentDescription("Goes on where you stopped, or plays another of your recordings. If something else is playing, it leaves that alone.")
    static let authenticationPolicy = IntentAuthenticationPolicy.alwaysAllowed

    @MainActor
    func perform() async throws -> some IntentResult {
        try await Listen.shared.goOn()
        return .result()
    }
}

struct AppActions: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayListen(),
            phrases: ["Play Listen in \(.applicationName)", "Go on listening in \(.applicationName)"],
            shortTitle: "Play Listen",
            systemImageName: "play.circle"
        )
    }
}

enum ListenTrouble: Error, CustomLocalizedStringResourceConvertible {
    case nothing, notYet, locked, busy, unreadable

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .nothing: "There is nothing to play yet. Open Bible Atlas and choose a folder under Listen."
        case .notYet: "Your recordings are not ready yet. Open Bible Atlas for a moment, then try again."
        case .locked: "Unlock this iPhone once, then try again."
        case .busy: "The sound is in use. Try again in a moment."
        case .unreadable: "That recording could not be played."
        }
    }
}
