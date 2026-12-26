// Turns what the reader says into words, on the iPhone itself. Nothing that is said
// leaves the phone, and nothing of it is kept.

import AVFoundation
import Speech

enum EarTrouble: Error {
    /// The reader has not let the app use the microphone.
    case notAllowed
    /// A call has the microphone, or there is none.
    case busy
    /// iOS has yet to fetch what it needs to hear English, and could not.
    case notReady
}

@MainActor
protocol Ear: AnyObject {
    /// Listen. `heard` is given all that was said since, again each time there is more of it.
    /// `lost` is called when iOS takes the microphone away.
    func open(_ heard: @escaping @MainActor (String) -> Void, lost: @escaping @MainActor () -> Void) async throws
    /// Seconds since a voice was last heard.
    var quiet: Double { get }
    /// While the phone itself speaks, it must not hear itself.
    var isCovered: Bool { get set }
    func close()
}

@available(iOS 26, *)
@MainActor
final class PhoneEar: Ear {
    /// Older iPhones cannot do this on their own, and nothing is sent away to be heard.
    static var isPossible: Bool { SpeechTranscriber.isAvailable }

    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var reading: Task<Void, Never>?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var changes: (any NSObjectProtocol)?
    private var hold: SoundHold?
    private let level = Level()
    private var turn = 0

    var quiet: Double { level.quiet }
    var isCovered: Bool {
        get { level.isCovered }
        set { level.isCovered = newValue }
    }

    func open(_ heard: @escaping @MainActor (String) -> Void, lost: @escaping @MainActor () -> Void) async throws {
        close()
        turn += 1
        let mine = turn
        func stillWanted() throws { if mine != turn || Task.isCancelled { throw CancellationError() } }
        guard await AVAudioApplication.requestRecordPermission() else { throw EarTrouble.notAllowed }
        try stillWanted()

        let here = Locale.current, english = Locale(identifier: "en_US")
        let locale = here.language.languageCode == .english ? await SpeechTranscriber.supportedLocale(equivalentTo: here) ?? english : english
        let words = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        do {
            // Once, and iOS keeps it for every app.
            if let fetch = try await AssetInventory.assetInstallationRequest(supporting: [words]) { try await fetch.downloadAndInstall() }
        } catch { throw EarTrouble.notReady }
        try stillWanted()
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [words]) else { throw EarTrouble.notReady }
        let analyzer = SpeechAnalyzer(modules: [words])
        try await analyzer.prepareToAnalyze(in: format)
        try stillWanted()

        guard let hold = await SoundHold.take(microphone: true) else { throw EarTrouble.busy }
        guard mine == turn, !Task.isCancelled else {
            hold.letGo()
            throw CancellationError()
        }
        self.hold = hold
        let engine = AVAudioEngine(), (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.engine = engine
        self.input = input
        self.analyzer = analyzer
        level.reset()
        // The engine stops by itself when headphones come or go, and often once more just after
        // the microphone is turned on. It must not be touched, or let go of, inside this call.
        changes = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.turn == mine, let engine = self.engine else { return }
                    if !Self.begin(engine, self.level, to: format, input) { lost() }
                }
            }
        }
        reading = Task { [weak self] in
            var sure = ""
            do {
                for try await r in words.results {
                    guard let self, self.turn == mine else { return }
                    let text = String(r.text.characters)
                    heard(sure + " " + text)
                    if r.isFinal { sure += " " + text }
                }
            } catch { if let self, self.turn == mine { lost() } }
        }
        do {
            guard Self.begin(engine, level, to: format, input) else { throw EarTrouble.busy }
            try await analyzer.start(inputSequence: stream)
            try stillWanted()
        } catch {
            if mine == turn { close() }
            throw error
        }
    }

    func close() {
        turn += 1
        if let changes { NotificationCenter.default.removeObserver(changes) }
        changes = nil
        reading?.cancel()
        reading = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        input?.finish()
        input = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
        hold?.letGo()
        hold = nil
    }

    /// Start the microphone, or start it again with whatever it is now.
    private static func begin(_ engine: AVAudioEngine, _ level: Level, to format: AVAudioFormat, _ input: AsyncStream<AnalyzerInput>.Continuation) -> Bool {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        guard listen(engine, level, to: format, input) else { return false }
        engine.prepare()
        return (try? engine.start()) != nil
    }

    /// The microphone gives its sound on a thread of its own, so this is kept off the page's.
    private nonisolated static func listen(_ engine: AVAudioEngine, _ level: Level, to format: AVAudioFormat, _ input: AsyncStream<AnalyzerInput>.Continuation) -> Bool {
        let from = engine.inputNode.outputFormat(forBus: 0)
        guard from.sampleRate > 0, from.channelCount > 0, let convert = AVAudioConverter(from: from, to: format) else { return false }
        convert.primeMethod = .none
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: from) { buffer, _ in
            guard level.take(buffer) else { return }
            let room = AVAudioFrameCount((Double(buffer.frameLength) * format.sampleRate / from.sampleRate).rounded(.up)) + 16
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
            var given = false, trouble: NSError?
            convert.convert(to: out, error: &trouble) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : buffer
            }
            if trouble == nil, out.frameLength > 0 { input.yield(AnalyzerInput(buffer: out)) }
        }
        return true
    }

    /// How loud it is, told by the microphone's thread and asked by the page's.
    private final class Level: @unchecked Sendable {
        private let lock = NSLock()
        private var covered = false
        private var floor: Float = 0.01
        private var spoke = Date()

        var isCovered: Bool {
            get { lock.withLock { covered } }
            set { lock.withLock { covered = newValue; if !newValue { spoke = Date() } } }
        }
        var quiet: Double { lock.withLock { Date().timeIntervalSince(spoke) } }

        func reset() {
            lock.withLock {
                covered = false
                floor = 0.01
                spoke = Date()
            }
        }

        /// False when this is not to be heard.
        func take(_ b: AVAudioPCMBuffer) -> Bool {
            var sum: Float = 0
            if let x = b.floatChannelData?[0] { for i in 0..<Int(b.frameLength) { sum += x[i] * x[i] } }
            let loud = (sum / Float(max(1, b.frameLength))).squareRoot()
            return lock.withLock {
                guard !covered else { return false }
                // The room's own noise: found at once when it falls, slowly when it rises.
                floor = loud < floor ? loud : floor + (loud - floor) * 0.01
                if loud > max(floor * 3, 0.003) { spoke = Date() }
                return true
            }
        }
    }
}

/// The phone's sound, taken for a practice. Giving it back is only for whoever took it last:
/// a practice that was stopped while it began must not silence what came after it.
struct SoundHold: Sendable {
    private let take: Int

    /// Nil when a call has it. Whatever was playing pauses.
    static func take(microphone: Bool) async -> SoundHold? {
        await withCheckedContinuation { done in
            Player.session.async {
                let s = AVAudioSession.sharedInstance()
                do {
                    if microphone {
                        var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothHFP]
                        if #available(iOS 26, *) { options.insert(.bluetoothHighQualityRecording) }
                        try s.setCategory(.playAndRecord, mode: .default, options: options)
                    } else {
                        try s.setCategory(.playback, mode: .spokenAudio)
                    }
                    try s.setActive(true)
                    if microphone { try? s.setAllowHapticsAndSystemSoundsDuringRecording(true) }
                    Player.takes += 1
                    done.resume(returning: SoundHold(take: Player.takes))
                } catch { done.resume(returning: nil) }
            }
        }
    }

    /// Let music that was playing before go on.
    func letGo() {
        Player.session.async {
            if Player.takes == take { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        }
    }
}

#if targetEnvironment(simulator)
/// Hears what it is told to, a word at a time.
@MainActor
final class ScriptedEar: Ear {
    /// What is "said", with seconds of silence between: ["For God so loved", "the world"].
    static var script: [(after: Double, words: String)] = UserDefaults.standard.string(forKey: "debugSaid").map { $0.split(separator: "|").map { (2, String($0)) } } ?? []
    static var pace = 0.25
    static var trouble: EarTrouble?
    private(set) var isOpen = false
    var isCovered = false
    private var spoke = Date()
    private var telling: Task<Void, Never>?
    var quiet: Double { Date().timeIntervalSince(spoke) }

    func open(_ heard: @escaping @MainActor (String) -> Void, lost: @escaping @MainActor () -> Void) async throws {
        if let t = Self.trouble { throw t }
        isOpen = true
        spoke = Date()
        telling = Task { [weak self] in
            var all = ""
            for part in Self.script {
                try? await Task.sleep(for: .seconds(part.after))
                for w in part.words.split(separator: " ") {
                    try? await Task.sleep(for: .seconds(Self.pace))
                    guard let self, !Task.isCancelled else { return }
                    all += " " + w
                    self.spoke = Date()
                    heard(all)
                }
            }
        }
    }

    func close() {
        isOpen = false
        telling?.cancel()
    }
}
#endif
