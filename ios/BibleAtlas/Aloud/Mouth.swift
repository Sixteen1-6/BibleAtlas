// The iPhone's own voice. It is built in, needs no connection and costs nothing.

import AVFoundation

@MainActor
protocol Mouth: AnyObject {
    /// Take the phone's sound for reading. False when a call has it.
    func open() async -> Bool
    /// Read this out. Returns when it is said, or was stopped.
    func say(_ words: String, softly: Bool) async
    func stop()
    /// Say nothing until it is opened again, and let iOS see that nothing plays.
    func pause()
    /// Give the sound back.
    func close()
}

@MainActor
final class PhoneMouth: NSObject, Mouth {
    private let voice = AVSpeechSynthesizer()
    private var saying: (what: AVSpeechUtterance, done: CheckedContinuation<Void, Never>)?
    /// Heard by nobody. It keeps the app awake between two phrases when the phone is locked.
    private var silence: AVAudioPlayer?
    private var hold: SoundHold?
    /// Counts what was asked for, so that an opening that was stopped meanwhile stays stopped.
    private var turn = 0
    private static var best: AVSpeechSynthesisVoice?

    override init() {
        super.init()
        voice.delegate = self
    }

    func open() async -> Bool {
        turn += 1
        let mine = turn
        guard let hold = await SoundHold.take(microphone: false) else { return false }
        self.hold?.letGo()
        guard mine == turn else {
            hold.letGo()
            return false
        }
        self.hold = hold
        silence = try? AVAudioPlayer(data: Self.quiet)
        silence?.numberOfLoops = -1
        silence?.play()
        return true
    }

    func say(_ words: String, softly: Bool) async {
        stop()
        if Self.best == nil { Self.best = await Task.detached { Self.pick() }.value }
        guard !Task.isCancelled else { return }
        let u = AVSpeechUtterance(string: words)
        u.voice = Self.best
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
        u.volume = softly ? 0.5 : 1
        // iOS has been known never to say that it is done.
        let guardian = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6 + words.count / 5))
            if !Task.isCancelled { self?.finished(u) }
        }
        await withCheckedContinuation { c in
            saying = (u, c)
            voice.speak(u)
        }
        guardian.cancel()
    }

    func stop() {
        let was = saying
        saying = nil
        if voice.isSpeaking { voice.stopSpeaking(at: .immediate) }
        was?.done.resume()
    }

    func pause() {
        turn += 1
        stop()
        silence?.pause()
    }

    func close() {
        pause()
        silence = nil
        hold?.letGo()
        hold = nil
    }

    private func finished(_ u: AVSpeechUtterance) {
        guard let s = saying, s.what === u else { return }
        saying = nil
        s.done.resume()
    }

    /// The best English voice on this phone: one the reader has downloaded, or the one it came with.
    private nonisolated static func pick() -> AVSpeechSynthesisVoice? {
        let mine = AVSpeechSynthesisVoice.currentLanguageCode(), language = mine.hasPrefix("en") ? mine : "en-US"
        let fine = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") && $0.quality != .default && $0.voiceTraits.isEmpty }
        return fine.max { ($0.language == language ? 1 : 0, $0.quality.rawValue) < ($1.language == language ? 1 : 0, $1.quality.rawValue) } ?? AVSpeechSynthesisVoice(language: language)
    }

    /// A second of nothing, as a WAV file.
    private static let quiet: Data = {
        let rate = 8000, bytes = rate * 2
        var d = Data()
        func put(_ n: Int, _ size: Int) { for i in 0..<size { d.append(UInt8((n >> (8 * i)) & 255)) } }
        d.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes, 4)
        d.append(contentsOf: Array("WAVEfmt ".utf8)); put(16, 4); put(1, 2); put(1, 2); put(rate, 4); put(rate * 2, 4); put(2, 2); put(16, 2)
        d.append(contentsOf: Array("data".utf8)); put(bytes, 4)
        d.append(Data(count: bytes))
        return d
    }()
}

extension PhoneMouth: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { ended(u) }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { ended(u) }

    private nonisolated func ended(_ u: AVSpeechUtterance) {
        nonisolated(unsafe) let u = u
        DispatchQueue.main.async { MainActor.assumeIsolated { self.finished(u) } }
    }
}

/// Which voice and which ear a practice uses. Tests and the simulator use silent ones,
/// so that nothing is ever heard from, or by, the computer.
@MainActor
enum Aloud {
    #if targetEnvironment(simulator)
    static var mouth: () -> any Mouth = { SilentMouth() }
    static var ear: () -> (any Ear)? = { ScriptedEar() }
    #else
    static var mouth: () -> any Mouth = { PhoneMouth() }
    static var ear: () -> (any Ear)? = {
        if #available(iOS 26, *), PhoneEar.isPossible { return PhoneEar() }
        return nil
    }
    #endif
    /// Whether this iPhone can hear a verse said.
    nonisolated static let canHear: Bool = {
        #if targetEnvironment(simulator)
        return true
        #else
        if #available(iOS 26, *) { return PhoneEar.isPossible }
        return false
        #endif
    }()
}

#if targetEnvironment(simulator)
@MainActor
final class SilentMouth: Mouth {
    /// How long a word takes.
    var pace = 0.3
    var isBusy = false
    private(set) var said: [String] = []
    private(set) var isOpen = false
    private var saying: Task<Void, Never>?

    func open() async -> Bool {
        isOpen = !isBusy
        return isOpen
    }

    func say(_ words: String, softly: Bool) async {
        said.append(words)
        let t = Task { try? await Task.sleep(for: .seconds(pace * Double(words.split(separator: " ").count))); return }
        saying = t
        await t.value
    }

    func stop() { saying?.cancel() }
    func pause() {
        stop()
        isOpen = false
    }

    func close() {
        stop()
        isOpen = false
    }
}
#endif
