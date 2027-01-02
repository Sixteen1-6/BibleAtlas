// Hear it, and say it back: the iPhone reads a phrase, waits while the reader says it, and
// goes on. The microphone is never used, so it works with the phone locked and away, and
// the headphones' button pauses it and goes on.

import AVFoundation
import MediaPlayer
import SwiftUI

@MainActor @Observable
final class ReadToMe: TakesTurns {
    /// A verse, or several learned as one.
    struct Verse: Equatable, Sendable {
        /// "John 3:16", and how that is read out.
        let name: String
        let spokenName: String
        let cut: ByHeart
    }

    enum Doing: Equatable {
        case nothing
        /// The iPhone is reading, or the reader's turn has come.
        case reading, yourTurn
        case paused
        /// All of it was read and said.
        case done
    }

    private(set) var doing = Doing.nothing
    /// The verse being read, by its place in the list.
    private(set) var at = 0
    /// The words being read, or to be said now. Nil while a verse's name is read.
    private(set) var words: Range<Int>?
    /// A call has the phone's sound.
    private(set) var isBusy = false

    private struct Step {
        let verse: Int
        let words: Range<Int>?
        let spoken: String
    }

    @ObservationIgnored private(set) var verses: [Verse] = []
    @ObservationIgnored private var steps: [Step] = []
    @ObservationIgnored private var step = 0
    /// When this phrase was begun, and whether it was read to its end.
    @ObservationIgnored private var began = Date()
    @ObservationIgnored private var isRead = false
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var mouth: (any Mouth)?
    @ObservationIgnored private var lock: LockScreen?
    @ObservationIgnored private var watch: [any NSObjectProtocol] = []
    @ObservationIgnored private var goOnAfter = false
    /// How long the reader has: a little longer than the phone took. Shorter in tests.
    @ObservationIgnored var patience = (times: 1.3, plus: 1.2)

    var isOn: Bool { doing != .nothing && doing != .done }
    var isHeard: Bool { doing == .reading || doing == .yourTurn }
    var verse: Verse? { verses.indices.contains(at) ? verses[at] : nil }

    /// `whole`: with each one's name before it and, after a verse's phrases, all of it once more.
    /// `from`: the verse to begin at, by its place in the list. `at`: the very step, where a start took the sound away.
    func start(_ verses: [Verse], whole: Bool, from: Int = 0, at old: Int? = nil) {
        stop()
        self.verses = verses
        steps = verses.enumerated().flatMap { i, v in
            let phrases = v.cut.phrases
            return (whole ? [Step(verse: i, words: nil, spoken: v.spokenName)] : []) + v.cut.parts.flatMap { part in
                let own = phrases.filter { part.words.contains($0.words.lowerBound) }
                return own.map { Step(verse: i, words: $0.words, spoken: $0.spoken) }
                    + (whole && own.count > 1 ? [Step(verse: i, words: part.words, spoken: v.cut.spoken(part.words))] : [])
            }
        }
        guard !steps.isEmpty else { return }
        step = old.flatMap { steps.indices.contains($0) ? $0 : nil } ?? steps.firstIndex { $0.verse >= from } ?? 0
        SoundTurn.borrow(self)
        let lock = LockScreen()
        lock.on(play: { [weak self] in self?.goOn() }, pause: { [weak self] in self?.pause() }, toggle: { [weak self] in self?.toggle() }, next: { [weak self] in self?.next() }, back: { [weak self] in self?.back() })
        self.lock = lock
        listenToPhone()
        go()
    }

    /// Once more, after something else had the sound: a verse from its name, a passage where it was.
    func startAgain() { start(verses, whole: true, from: at, at: verse.map { $0.cut.parts.count > 1 } == true ? step : nil) }

    func toggle() { if doing == .paused { goOn() } else { pause() } }

    func pause() {
        goOnAfter = false
        guard doing == .reading || doing == .yourTurn else { return }
        halt()
        mouth?.pause()
        doing = .paused
        tell()
    }

    func goOn() { if doing == .paused { go() } }

    /// On to the next phrase, without waiting.
    func next() { move(to: step + 1) }
    /// This phrase again, or the one before when it was only just begun.
    func back() { move(to: max(0, isRead || Date().timeIntervalSince(began) > 1.5 ? step : step - 1)) }
    func nextVerse() { move(to: steps[min(step, steps.count - 1)...].firstIndex { $0.verse > at } ?? steps.count) }

    /// Stop, and give the sound back to whoever had it.
    func stop() {
        guard mouth != nil || lock != nil else { return }
        end(.nothing)
    }

    func giveWay() { stop() }

    // MARK: Reading

    private func move(to s: Int) {
        guard isOn else { return }
        halt()
        step = s
        go()
    }

    private func halt() {
        work?.cancel()
        work = nil
        mouth?.stop()
    }

    private func go() {
        work?.cancel()
        doing = .reading
        work = Task { [weak self] in await self?.run() }
    }

    private func run() async {
        guard step < steps.count else { return end(.done) }
        show()
        isBusy = false
        let mouth = mouth ?? Aloud.mouth()
        self.mouth = mouth
        let ours = await mouth.open()
        guard !Task.isCancelled else { return }
        guard ours else {
            isBusy = true
            doing = .paused
            return tell()
        }
        while step < steps.count {
            show()
            let s = steps[step]
            began = Date()
            isRead = false
            await mouth.say(s.spoken, softly: false)
            guard !Task.isCancelled else { return }
            isRead = true
            if s.words != nil {
                doing = .yourTurn
                tell()
                try? await Task.sleep(for: .seconds(Date().timeIntervalSince(began) * patience.times + patience.plus))
            } else {
                try? await Task.sleep(for: .seconds(patience.plus / 2))
            }
            guard !Task.isCancelled else { return }
            step += 1
        }
        end(.done)
    }

    private func show() {
        at = steps[step].verse
        words = steps[step].words
        doing = .reading
        tell()
    }

    private func end(_ how: Doing) {
        halt()
        mouth?.close()
        mouth = nil
        lock?.giveBack()
        lock = nil
        for w in watch { NotificationCenter.default.removeObserver(w) }
        watch = []
        words = nil
        isBusy = false
        goOnAfter = false
        doing = how
        SoundTurn.giveBack(self)
    }

    private func tell() {
        guard let verse else { return }
        lock?.show(words.map { verse.cut.spoken($0) } ?? verse.name, by: doing == .yourTurn ? "\(verse.name). Now you say it" : verse.name, isPlaying: doing != .paused)
    }

    // MARK: The phone

    private func listenToPhone() {
        func on(_ name: Notification.Name, _ run: @escaping @MainActor (ReadToMe, Notification) -> Void) {
            watch.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                nonisolated(unsafe) let n = n
                MainActor.assumeIsolated { if let self { run(self, n) } }
            })
        }
        on(AVAudioSession.interruptionNotification) { r, n in
            guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                // Headphones put away: never go on aloud.
                let isUnplugged = n.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt == AVAudioSession.InterruptionReason.routeDisconnected.rawValue
                let was = r.doing == .reading || r.doing == .yourTurn || r.goOnAfter
                r.pause()
                r.goOnAfter = was && !isUnplugged
            } else {
                let options = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                let go = r.goOnAfter && options.contains(.shouldResume)
                r.goOnAfter = false
                if go { r.goOn() }
            }
        }
        on(AVAudioSession.routeChangeNotification) { r, n in
            // Headphones pulled out or put away: never go on aloud.
            if n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { r.pause() }
        }
        on(AVAudioSession.mediaServicesWereResetNotification) { r, _ in
            r.pause()
            r.mouth = nil
        }
    }
}

/// The lock screen and the headphones' buttons, borrowed for a practice and put back as they were.
@MainActor
final class LockScreen {
    private let before = MPNowPlayingInfoCenter.default().nowPlayingInfo
    private var enabled: [(MPRemoteCommand, Bool)] = []
    private var targets: [(MPRemoteCommand, Any)] = []

    func on(play: @escaping @MainActor () -> Void, pause: @escaping @MainActor () -> Void, toggle: @escaping @MainActor () -> Void, next: @escaping @MainActor () -> Void, back: @escaping @MainActor () -> Void) {
        let c = MPRemoteCommandCenter.shared()
        let unused: [MPRemoteCommand] = [c.skipBackwardCommand, c.skipForwardCommand, c.changePlaybackPositionCommand, c.changePlaybackRateCommand]
        let used: [(MPRemoteCommand, @MainActor () -> Void)] = [(c.playCommand, play), (c.pauseCommand, pause), (c.togglePlayPauseCommand, toggle), (c.nextTrackCommand, next), (c.previousTrackCommand, back)]
        enabled = (unused + used.map(\.0)).map { ($0, $0.isEnabled) }
        for u in unused { u.isEnabled = false }
        for (command, run) in used {
            command.isEnabled = true
            targets.append((command, Self.target(command, run)))
        }
    }

    /// iOS may press these on a thread of its own.
    private nonisolated static func target(_ command: MPRemoteCommand, _ run: @escaping @MainActor () -> Void) -> Any {
        command.addTarget { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated(run) }
            return .success
        }
    }

    func show(_ title: String, by: String, isPlaying: Bool) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: by,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
    }

    func giveBack() {
        for (command, target) in targets { command.removeTarget(target) }
        for (command, was) in enabled { command.isEnabled = was }
        targets = []
        enabled = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = before
    }
}

extension ReadToMe.Verse {
    @MainActor static func load(_ p: Passage, _ atlas: Atlas) async -> Self {
        let name = atlas.label(p), n = atlas.number(of: p.verse), cut = await ByHeart.load(p, atlas)
        // "John 3, verse 16": a colon is read as a time of day.
        let verses = p.span > 1 ? "verses \(n) to \(n + p.span - 1)" : "verse \(n)"
        return Self(name: name, spokenName: name.lastIndex(of: ":").map { "\(name[..<$0]), \(verses)" } ?? name, cut: cut)
    }
}
