// The reader says a verse, and each word lights up as the iPhone hears it. From memory, a
// pause brings the next word in a whisper. It helps and never grades: the phone mishears,
// and whether they had it is always for the reader to say.

import AVFoundation
import SwiftUI

@MainActor @Observable
final class SayIt: TakesTurns {
    enum Doing: Equatable { case nothing, opening, listening, whispering, done }

    private(set) var doing = Doing.nothing
    private(set) var heard: Set<Int> = []
    /// The words that were whispered.
    private(set) var helped: Set<Int> = []
    private(set) var trouble: EarTrouble?
    /// The microphone was taken away partway: by a call, or headphones that came or went.
    private(set) var wasCut = false

    /// Seconds, shorter in tests.
    struct Pace {
        /// After the last word, before it is done.
        var end = 1.3
        /// A pause this long brings the next word.
        var pause = 3.0
        /// Before the first word, there is more to think of.
        var first = 5.0
        /// Where the room is never quiet: this long without a new word.
        var noisy = 7.0
        /// With nothing to whisper, how long to wait for more.
        var wait = 10.0
        /// After it whispered, so that it does not hear itself.
        var echo = 0.25
        var look = 0.2
    }
    @ObservationIgnored var pace = Pace()

    @ObservationIgnored private var words = HeardWords([])
    @ObservationIgnored private var cut: ByHeart?
    @ObservationIgnored private var reached = -1
    @ObservationIgnored private var text = ""
    @ObservationIgnored private var changed = Date()
    @ObservationIgnored private var ear: (any Ear)?
    @ObservationIgnored private var mouth: (any Mouth)?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var watch: [any NSObjectProtocol] = []

    var isOn: Bool { doing != .nothing && doing != .done }
    /// What was neither heard nor whispered, once it is done.
    var missed: Set<Int> { doing == .done && !heard.isEmpty ? Set(0..<words.count).subtracting(heard).subtracting(helped) : [] }

    func start(_ cut: ByHeart, whispers: Bool) {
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
        work = Task { [weak self] in await self?.run(ear, whispers) }
    }

    /// The reader is done, or wants no more of it. What was heard stays lit.
    func finish() { if isOn { end(.done) } }

    /// As if nothing had been said.
    func clear() {
        end(.nothing)
        heard = []
        helped = []
        trouble = nil
        wasCut = false
        reached = -1
        text = ""
    }

    func pause() { finish() }
    func giveWay() { finish() }

    private func run(_ ear: any Ear, _ whispers: Bool) async {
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
        // Whispers since the reader last said a word.
        var alone = 0, before = ""
        while !Task.isCancelled, doing == .listening {
            try? await Task.sleep(for: .seconds(pace.look))
            guard !Task.isCancelled, doing == .listening else { return }
            if text != before { (before, alone) = (text, 0) }
            let still = Date().timeIntervalSince(changed)
            if reached >= words.count - 1 {
                if still >= pace.end { return end(.done) }
            } else if whispers {
                let pause = text.isEmpty && alone == 0 ? pace.first : pace.pause
                guard (still >= pause && ear.quiet >= pause) || still >= pace.noisy else { continue }
                // The next word, then the rest of its phrase; after that the reader has gone.
                guard alone < 2 else { return end(.done) }
                await whisper(ear, isLonger: alone > 0)
                alone += 1
            } else if still >= pace.wait {
                return end(.done)
            }
        }
    }

    private func whisper(_ ear: any Ear, isLonger: Bool) async {
        guard let cut else { return }
        let last = max(reached, isLonger ? -1 : helped.max() ?? -1)
        let from = min(last + 1, words.count - 1)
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
        changed = Date()
        let found = words.find(all)
        // A word once lit stays lit, though the phone may change its mind about it.
        heard.formUnion(found.words)
        reached = max(reached, found.reached)
    }

    private func lose() {
        guard isOn else { return }
        wasCut = true
        end(.done)
    }

    private func end(_ how: Doing) {
        work?.cancel()
        work = nil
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
        on(AVAudioSession.mediaServicesWereResetNotification) { s, _ in s.lose() }
        // It never listens while the app is away.
        on(UIApplication.didEnterBackgroundNotification) { s, _ in s.finish() }
    }
}
