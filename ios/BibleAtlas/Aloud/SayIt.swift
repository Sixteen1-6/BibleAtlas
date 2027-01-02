// The reader says a verse, and each word lights up as the iPhone hears it. From memory, a
// pause brings the next word in a whisper. It helps and never grades: the phone mishears,
// and whether they had it is always for the reader to say.

import AVFoundation
import SwiftUI

@MainActor @Observable
final class SayIt: TakesTurns {
    enum Doing: Equatable {
        case nothing, opening, listening, whispering
        /// The reader is done, and the last words are still being made out.
        case finishing
        case done
    }

    private(set) var doing = Doing.nothing
    private(set) var heard: Set<Int> = []
    /// The words that were whispered.
    private(set) var helped: Set<Int> = []
    private(set) var trouble: EarTrouble?
    /// It was cut off, by a call, headphones put away or another app, and it is as if nothing was said.
    private(set) var wasCut = false

    /// Seconds, shorter in tests.
    struct Pace {
        /// After the last word, before it is done.
        var end = 1.3
        /// A pause this long brings the next word.
        var pause = 3.0
        /// Before the first word, there is more to think of.
        var first = 5.0
        /// Where the room is never quiet: this long without a word of the verse.
        var noisy = 7.0
        /// With nothing to whisper, how long to wait for more.
        var wait = 10.0
        /// After it whispered, so that it does not hear itself.
        var echo = 0.25
        var look = 0.2
        /// It never listens longer than this, and so much more for each word.
        var most = 60.0, each = 3.0
    }
    @ObservationIgnored var pace = Pace()

    @ObservationIgnored private var words = HeardWords([])
    @ObservationIgnored private var cut: ByHeart?
    /// The word they last came to. It goes back when the phone changes its mind.
    private(set) var reached = -1
    @ObservationIgnored private var text = ""
    /// All that was ever lit, and the farthest they came.
    @ObservationIgnored private var best = HeardWords.Found()
    /// When they last said something of the verse.
    @ObservationIgnored private var changed = Date()
    @ObservationIgnored private var ended: Date?
    /// Whispers since then.
    @ObservationIgnored private var alone = 0
    @ObservationIgnored private var ear: (any Ear)?
    @ObservationIgnored private var mouth: (any Mouth)?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// Of a long passage: what was heard is laid along it away from the page, the newest only.
    @ObservationIgnored private var finding: Task<Void, Never>?
    @ObservationIgnored private var newest: String?
    @ObservationIgnored private var watch: [any NSObjectProtocol] = []

    var isOn: Bool { doing != .nothing && doing != .done }
    var isHeard: Bool { isOn }
    /// What was neither heard nor whispered, once it is done.
    var missed: Set<Int> { doing == .done && !heard.isEmpty ? Set(0..<words.count).subtracting(heard).subtracting(helped) : [] }

    /// `first`: what must be over before the microphone is on, such as VoiceOver speaking.
    func start(_ cut: ByHeart, whispers: Bool, first: (@MainActor () async -> Void)? = nil) {
        clear()
        guard let ear = Aloud.ear() else { return }
        self.cut = cut
        self.ear = ear
        words = HeardWords(cut.said)
        doing = .opening
        // The phone must not lock itself between two words.
        UIApplication.shared.isIdleTimerDisabled = true
        SoundTurn.borrow(self)
        listenToPhone()
        work = Task { [weak self] in
            await first?()
            await self?.run(ear, whispers)
        }
    }

    /// The reader has said it. The words they said last may not have been made out yet.
    func finish() {
        switch doing {
        case .nothing, .finishing, .done: return
        case .opening: return clear()
        case .listening, .whispering: break
        }
        doing = .finishing
        work?.cancel()
        mouth?.stop()
        work = Task { [weak self, ear] in
            await ear?.finish()
            await self?.finding?.value
            if !Task.isCancelled { self?.end(.done) }
        }
    }

    /// As if nothing had been said.
    func clear() {
        end(.nothing)
        heard = []
        helped = []
        trouble = nil
        wasCut = false
        reached = -1
        text = ""
        best = .init()
        ended = nil
        alone = 0
    }

    func pause() { lose() }
    func giveWay() { lose() }

    private func run(_ ear: any Ear, _ whispers: Bool) async {
        guard !Task.isCancelled else { return }
        do {
            try await ear.open { [weak self] in self?.hear($0) } lost: { [weak self] in self?.lose() }
        } catch {
            guard !Task.isCancelled else { return }
            trouble = error as? EarTrouble ?? .notReady
            return end(.nothing)
        }
        guard !Task.isCancelled else { return ear.close() }
        doing = .listening
        changed = Date()
        let most = changed.addingTimeInterval(pace.most + pace.each * Double(words.count))
        while !Task.isCancelled, doing == .listening {
            try? await Task.sleep(for: .seconds(pace.look))
            guard !Task.isCancelled, doing == .listening else { return }
            if Date() > most { return end(.done) }
            let still = Date().timeIntervalSince(changed)
            if let ended {
                // Not while they still speak. In a room that is never quiet, a little later.
                let over = Date().timeIntervalSince(ended)
                if over >= pace.end && ear.quiet >= pace.end || over >= pace.noisy { return end(.done) }
            } else if whispers {
                let pause = best.words.isEmpty && alone == 0 ? pace.first : pace.pause
                guard (still >= pause && ear.quiet >= pause) || still >= pace.noisy else { continue }
                // The next word, then the rest of its phrase; after that the reader has gone.
                guard alone < 2 else { return end(.done) }
                alone += 1
                await whisper(ear, isLonger: alone > 1)
            } else if still >= pace.wait, ear.quiet >= pace.pause || still >= pace.wait * 2 {
                return end(.done)
            }
        }
    }

    private func whisper(_ ear: any Ear, isLonger: Bool) async {
        guard let cut else { return }
        let from = min(reached + 1, words.count - 1)
        // More than the one word that did not help.
        let end = isLonger ? cut.phrases.first { $0.words.upperBound > from + 1 }?.words.upperBound : nil
        let next = from..<(end ?? from + 1)
        let mouth = mouth ?? Aloud.mouth()
        self.mouth = mouth
        doing = .whispering
        ear.isCovered = true
        await mouth.say(cut.spoken(next), softly: true)
        try? await Task.sleep(for: .seconds(pace.echo))
        guard !Task.isCancelled else { return }
        helped.formUnion(next)
        ear.isCovered = false
        changed = Date()
        doing = .listening
    }

    private func hear(_ all: String) {
        guard isOn, all != text else { return }
        text = all
        guard all.utf8.count * words.count > Self.long else { return take(words.find(all)) }
        newest = all
        guard finding == nil else { return }
        finding = Task { [weak self, words] in
            while let all = self?.newest {
                self?.newest = nil
                let found = await Task.detached(priority: .userInitiated) { words.find(all) }.value
                guard !Task.isCancelled else { return }
                self?.take(found)
            }
            self?.finding = nil
        }
    }

    /// Letters heard times words of the passage, from which on finding takes more than a moment.
    private static let long = 150_000

    private func take(_ found: HeardWords.Found) {
        // The newest is the truest: the phone corrects itself as it hears more.
        // Other voices in the room do not count as the reader going on.
        if found.isOnIt || found.reached > best.reached || !found.words.isSubset(of: best.words) {
            changed = Date()
            alone = 0
        }
        best.words.formUnion(found.words)
        best.reached = max(best.reached, found.reached)
        heard = found.words
        reached = found.reached
        ended = found.isOver ? ended ?? Date() : nil
    }

    /// Cut off. Nothing is asked of the reader, who had not finished.
    private func lose() {
        guard isOn else { return }
        if doing == .finishing { return end(.done) }
        clear()
        wasCut = true
    }

    private func end(_ how: Doing) {
        work?.cancel()
        work = nil
        finding?.cancel()
        finding = nil
        newest = nil
        mouth?.stop()
        mouth = nil
        ear?.close()
        ear = nil
        if isOn { UIApplication.shared.isIdleTimerDisabled = false }
        for w in watch { NotificationCenter.default.removeObserver(w) }
        watch = []
        doing = how
        SoundTurn.giveBack(self)
    }

    private func listenToPhone() {
        func on(_ name: Notification.Name, _ run: @escaping @MainActor (SayIt, Notification) -> Void) {
            watch.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                nonisolated(unsafe) let n = n
                MainActor.assumeIsolated { if let self { run(self, n) } }
            })
        }
        on(AVAudioSession.interruptionNotification) { s, n in
            if n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue { s.lose() }
        }
        on(AVAudioSession.routeChangeNotification) { s, n in
            // Headphones put away: never whisper aloud. A change of their microphone is not that.
            guard n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            if AVAudioSession.sharedInstance().currentRoute.outputs.allSatisfy({ [.builtInSpeaker, .builtInReceiver].contains($0.portType) }) { s.lose() }
        }
        on(AVAudioSession.mediaServicesWereResetNotification) { s, _ in s.lose() }
        // It never listens while the app is away.
        on(UIApplication.didEnterBackgroundNotification) { s, _ in s.lose() }
    }
}
