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
    /// Turn the microphone off, and wait a moment for what was said last.
    func finish() async
    func close()
}

@available(iOS 26, *)
@MainActor
final class PhoneEar: Ear {
    /// Older iPhones cannot do this on their own, and nothing is sent away to be heard.
    nonisolated static var isPossible: Bool { SpeechTranscriber.isAvailable }

    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var reading: Task<Void, Never>?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var changes: (any NSObjectProtocol)?
    private var hold: SoundHold?
    private let level = Level()
    private var turn = 0
    private var restarts = 0
    /// Counts the times the microphone was asked for, so that only the newest goes on.
    private var starts = 0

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
            if let fetch = try await AssetInventory.assetInstallationRequest(supporting: [words]) { try await Self.wait(for: fetch) }
        } catch {
            try stillWanted()
            throw EarTrouble.notReady
        }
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
        let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        restarts = 0
        self.input = input
        self.analyzer = analyzer
        level.reset()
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
            let isHearing = await begin(format, input, mine, lost)
            try stillWanted()
            guard isHearing != false else { throw EarTrouble.busy }
            try await analyzer.start(inputSequence: stream)
            try stillWanted()
        } catch {
            if mine == turn { close() }
            throw error
        }
    }

    func finish() async {
        guard let analyzer, let reading else { return }
        let mine = turn
        dropEngine()
        input?.finish()
        input = nil
        let ending = Waiting()
        Task {
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
            await reading.value
            ending.isOver = true
        }
        for _ in 0..<20 where !ending.isOver && mine == turn && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
    }

    func close() {
        turn += 1
        dropEngine()
        reading?.cancel()
        reading = nil
        input?.finish()
        input = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
        hold?.letGo()
        hold = nil
    }

    private final class Waiting {
        var isOver = false
        var trouble: (any Error)?
    }

    /// On a poor connection this may take very long. It then goes on by itself, for the next time.
    private static func wait(for fetch: AssetInstallationRequest) async throws {
        let waiting = Waiting(), until = Date().addingTimeInterval(90)
        Task {
            do { try await fetch.downloadAndInstall() } catch { waiting.trouble = error }
            waiting.isOver = true
        }
        while !waiting.isOver {
            try await Task.sleep(for: .milliseconds(200))
            if Date() > until { throw EarTrouble.notReady }
        }
        if let e = waiting.trouble { throw e }
    }

    /// The microphone off, and any start of it that is under way given up.
    private func dropEngine() {
        starts += 1
        if let changes { NotificationCenter.default.removeObserver(changes) }
        changes = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
    }

    /// Start the microphone, or start it again with whatever it is now. Always with a new
    /// engine: an old one keeps the sound's old format, and iOS ends the app over that.
    /// Nil when it was given up meanwhile: for the reader's own key, or for a newer start.
    private func begin(_ format: AVAudioFormat, _ input: AsyncStream<AnalyzerInput>.Continuation, _ mine: Int, _ lost: @escaping @MainActor () -> Void) async -> Bool? {
        dropEngine()
        let start = starts
        for i in 0..<5 {
            // Headphones that come or go take a moment to settle.
            if i > 0 { try? await Task.sleep(for: .milliseconds(200)) }
            guard start == starts, turn == mine, !Task.isCancelled else { return nil }
            let engine = AVAudioEngine()
            guard Self.listen(engine, level, to: format, input) else { continue }
            self.engine = engine
            // The engine stops by itself when headphones come or go, and often once more just after
            // the microphone is turned on. It must not be touched, or let go of, inside this call.
            changes = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self, weak engine] _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, let engine, self.turn == mine, self.engine === engine else { return }
                        if engine.isRunning, Self.isSettled(engine.inputNode) { return }
                        self.restarts += 1
                        guard self.restarts < 10 else { return lost() }
                        Task {
                            let isHearing = await self.begin(format, input, mine, lost)
                            if isHearing == false { lost() }
                        }
                    }
                }
            }
            engine.prepare()
            if (try? engine.start()) != nil { return true }
            if let changes { NotificationCenter.default.removeObserver(changes) }
            changes = nil
            engine.inputNode.removeTap(onBus: 0)
            self.engine = nil
        }
        return false
    }

    /// What the microphone gives is what the engine expects of it.
    private nonisolated static func isSettled(_ node: AVAudioInputNode) -> Bool {
        let real = node.inputFormat(forBus: 0), from = node.outputFormat(forBus: 0)
        return real.sampleRate > 0 && real.channelCount > 0 && real.sampleRate == from.sampleRate && real.channelCount == from.channelCount
    }

    /// Used only by the microphone's own thread.
    private final class Converter: @unchecked Sendable { var now: AVAudioConverter? }

    /// The microphone gives its sound on a thread of its own, so this is kept off the page's.
    private nonisolated static func listen(_ engine: AVAudioEngine, _ level: Level, to format: AVAudioFormat, _ input: AsyncStream<AnalyzerInput>.Continuation) -> Bool {
        let node = engine.inputNode, converter = Converter()
        guard isSettled(node) else { return false }
        let from = node.outputFormat(forBus: 0)
        let hear: AVAudioNodeTapBlock = { buffer, _ in
            guard level.take(buffer) else { return }
            if converter.now?.inputFormat != buffer.format {
                converter.now = AVAudioConverter(from: buffer.format, to: format)
                converter.now?.primeMethod = .none
            }
            let room = AVAudioFrameCount((Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate).rounded(.up)) + 16
            guard let convert = converter.now, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
            var given = false, trouble: NSError?
            convert.convert(to: out, error: &trouble) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : buffer
            }
            if trouble == nil, out.frameLength > 0 { input.yield(AnalyzerInput(buffer: out)) }
        }
        // From iOS 27 a microphone that changes at this very moment is an error and no longer ends the app.
        if #available(iOS 27, *) {
            return (try? node.__installTap(onBus: 0, bufferSize: 2048, format: from, error: (), block: hear)) != nil
        }
        node.installTap(onBus: 0, bufferSize: 2048, format: from, block: hear)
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
    /// How long it takes to be ready, and what is made out only after the reader is done.
    static var opening = 0.0
    static var late = ""
    private var tell: (@MainActor (String) -> Void)?
    private var all = ""
    private(set) var isOpen = false
    var isCovered = false
    private var spoke = Date()
    private var telling: Task<Void, Never>?
    var quiet: Double { Date().timeIntervalSince(spoke) }

    func open(_ heard: @escaping @MainActor (String) -> Void, lost: @escaping @MainActor () -> Void) async throws {
        if let t = Self.trouble { throw t }
        if Self.opening > 0 { try await Task.sleep(for: .seconds(Self.opening)) }
        isOpen = true
        tell = heard
        spoke = Date()
        telling = Task { [weak self] in
            for part in Self.script {
                try? await Task.sleep(for: .seconds(part.after))
                for w in part.words.split(separator: " ") {
                    try? await Task.sleep(for: .seconds(Self.pace))
                    guard let self, !Task.isCancelled else { return }
                    self.all += " " + w
                    self.spoke = Date()
                    heard(self.all)
                }
            }
        }
    }

    func finish() async {
        telling?.cancel()
        try? await Task.sleep(for: .milliseconds(50))
        if !Self.late.isEmpty { tell?(all + " " + Self.late) }
    }

    func close() {
        isOpen = false
        telling?.cancel()
    }
}
#endif
