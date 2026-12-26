// Listen: the reader's own talks and other recordings, one at a time, from a
// folder they chose. It keeps copies of its own, since a folder in iCloud may
// not open while the phone is locked. Separate from Player, which plays the
// chapters: SoundTurn says which of the two is heard.

import AVFoundation
import Combine
import MediaPlayer
import SwiftUI

@MainActor @Observable
final class Listen: TakesTurns {
    static let shared = Listen()
    nonisolated static let home = URL.applicationSupportDirectory.appendingPathComponent("Listen", isDirectory: true)
    /// Always left for the phone itself.
    nonisolated static let reserve = 1_000_000_000

    enum Folder: Equatable { case fine, closed, noRecordings, noRoom }
    /// What became of asking to play. Overtaken: the reader, or a chapter, wanted something else meanwhile.
    private enum Start { case heard, overtaken, refused, unreadable }

    private(set) var kept = ListenKept()
    private(set) var playing = false
    private(set) var trouble: String?
    private(set) var folder = Folder.fine
    /// Recordings brought so far, and how many there are to bring. Nil when it rests.
    private(set) var copying: (done: Int, total: Int)?
    /// While a folder that was just chosen is looked into.
    private(set) var isLooking = false
    let time = PlayTime()

    var now: ListenPiece? { kept[kept.now] }
    /// Whether the bar is this one's.
    var isShown: Bool { kept.isOpen && now != nil }

    @ObservationIgnored let home: URL
    /// Off in tests: everything but the sound itself.
    @ObservationIgnored private let isSilent: Bool
    /// Whether another app, the chapters or a practice out loud are playing.
    @ObservationIgnored var othersPlay: @MainActor () -> Bool = { AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint || Player.shared.playing || Player.shared.isOpening || SoundTurn.isPracticing }
    @ObservationIgnored private var player = AVPlayer()
    @ObservationIgnored private var begun = false
    /// Until the list was read, it must not be written over.
    @ObservationIgnored private var unread = true
    @ObservationIgnored private var wanted = false
    /// From asking to play until it is heard.
    @ObservationIgnored private var starting = false
    @ObservationIgnored private var goOnAfter = false
    @ObservationIgnored private var turn = 0
    /// The piece whose file is open and at its place.
    @ObservationIgnored private var ready: UUID?
    /// The piece whose copy is missing, does not open, or breaks off. It makes room for another.
    @ObservationIgnored private var broken: UUID?
    /// The reader chose a place before the file was open: go exactly there.
    @ObservationIgnored private var jumped = false
    @ObservationIgnored private var seeks = 0
    @ObservationIgnored private var savedAt = 0.0
    @ObservationIgnored private var ticks: Any?
    @ObservationIgnored private var watch: Set<AnyCancellable> = []
    /// What looks into the folder and copies. One at a time.
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var works = 0
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var artwork: MPMediaItemArtwork?

    init(home: URL = Listen.home, isSilent: Bool = false) {
        self.home = home
        self.isSilent = isSilent
    }

    // MARK: Starting

    /// Read what is kept. Asked by the app when it opens, and by the action, whichever is first.
    func begin() {
        if !begun {
            begun = true
            makePlayer()
            listenToPhone()
            listenToButtons()
        }
        guard unread else { return }
        load()
        guard !unread, let now else { return }
        player.defaultRate = Float(kept.speed)
        time.at = now.at
        time.length = now.seconds
        // It was the last thing heard, so the headphones' button is for it again.
        if isShown, SoundTurn.holder == nil { SoundTurn.take(self) }
        tell()
    }

    /// The Shortcuts action.
    func goOn() async throws {
        begin()
        if unread { throw ListenTrouble.locked }
        // A call, music, or a chapter: whatever it is, it was there first. Siri, asked for this, may still be speaking.
        for _ in 0..<4 where !playing && othersPlay() { try? await Task.sleep(for: .milliseconds(500)) }
        if playing || othersPlay() { return }
        // Open it anew, a few words back.
        keepPlace()
        if broken != nil, broken == kept.now { lose() }
        ready = nil
        if let p = now, ListenPiece.isDone(at: p.at, of: p.seconds) { kept.finish() }
        if now == nil || now?.turn == .heard { pickNext() }
        guard now != nil else {
            guard kept.folder != nil else { throw ListenTrouble.nothing }
            refresh()
            throw ListenTrouble.notYet
        }
        // A copy that cannot be opened must not stand in the way of the others.
        for _ in 0..<5 {
            guard now != nil else { break }
            switch await start(aloud: false) {
            case .heard:
                // Playing keeps the app awake, so this is a good time to look for new ones.
                return refresh()
            case .overtaken: return
            case .refused: throw ListenTrouble.busy
            case .unreadable:
                guard broken != nil, broken == kept.now, lose() else { throw ListenTrouble.unreadable }
            }
        }
        throw ListenTrouble.unreadable
    }

    /// The piece in the player cannot be heard: pick another. False if there is none.
    @discardableResult private func lose() -> Bool {
        guard let p = now else { return false }
        if !FileManager.default.fileExists(atPath: home.appendingPathComponent(p.file).path) {
            // Its copy is gone. Off the list, the folder can bring it again.
            kept[p.id] = nil
            kept.now = nil
        } else {
            // The copy may be good, and the phone's sound at fault. One that breaks off was heard as far as it goes.
            guard kept.hasAnother else { return false }
            if ready == p.id { kept.finish() } else { kept.pass() }
        }
        pickNext()
        save()
        tell()
        refresh()
        return true
    }

    // MARK: What the reader does

    func toggle() { if playing { pause() } else { play() } }

    func play() {
        guard now != nil else { return }
        Task { await start(aloud: true) }
    }

    func pause() {
        wanted = false
        goOnAfter = false
        player.pause()
        update()
        keepPlace()
    }

    func giveWay() {
        pause()
        kept.isOpen = false
        save()
        let c = MPRemoteCommandCenter.shared()
        c.skipBackwardCommand.isEnabled = false
        c.skipForwardCommand.isEnabled = false
    }

    /// Another one. With only one there is nowhere to go.
    func next() {
        let isBroken = broken != nil && broken == kept.now
        guard isBroken || kept.hasAnother else { return }
        keepPlace()
        change {
            if isBroken, lose() { return }
            kept.pass()
            pickNext()
        }
    }

    func goBack() {
        keepPlace()
        change { _ = kept.goBack() }
    }

    func startOver() { seek(to: 0) }
    func skip(_ seconds: Double) { seek(to: time.at + seconds) }

    func seek(to t: Double) {
        let to = max(0, min(t, max(0, time.length - 1)))
        time.at = to
        kept[kept.now]?.at = to
        guard ready == kept.now else {
            jumped = true
            return save()
        }
        seeks += 1
        let mine = seeks
        player.seek(to: CMTime(seconds: to, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Self.onMain {
                guard let self, self.seeks == mine else { return }
                self.seeks = 0
                self.tell()
                self.save()
            }
        }
    }

    func setSpeed(_ s: Double) {
        kept.speed = s
        player.defaultRate = Float(s)
        if player.timeControlStatus != .paused { player.rate = Float(s) }
        tell()
        save()
    }

    /// Put the bar away. The place is kept.
    func close() {
        pause()
        let mine = SoundTurn.holder === self
        giveWay()
        SoundTurn.leave(self)
        guard mine else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        if !isSilent { Player.letGo() }
    }

    // MARK: Playing

    private func pickNext() {
        var g = SystemRandomNumberGenerator()
        kept.pick(using: &g)
        unload()
    }

    /// Another piece in the player, playing if this one was.
    private func change(_ to: () -> Void) {
        let go = wanted
        to()
        unload()
        save()
        tell()
        if go { play() }
    }

    private func unload() {
        turn += 1
        starting = false
        ready = nil
        broken = nil
        jumped = false
        seeks = 0
        player.replaceCurrentItem(with: nil)
        trouble = nil
        time.at = now?.at ?? 0
        time.length = now?.seconds ?? 0
    }

    /// Take the sound, open the file at its place, and play.
    /// Not `aloud`: it gives headphones a moment to connect, and with the phone locked it never uses the phone's own speaker.
    @discardableResult private func start(aloud: Bool) async -> Start {
        guard let piece = now else { return .overtaken }
        SoundTurn.take(self)
        kept.isOpen = true
        turn += 1
        let mine = turn
        wanted = true
        starting = true
        goOnAfter = false
        trouble = nil
        update()
        defer {
            if mine == turn {
                starting = false
                update()
            }
        }
        var ours = isSilent
        // Headphones that connect just now may need a moment.
        for i in 0..<10 where !ours && wanted && mine == turn {
            if i > 0 { try? await Task.sleep(for: .milliseconds(500)) }
            // A practice may have begun meanwhile.
            guard wanted, mine == turn else { break }
            ours = await Player.takeSound()
            if ours, !aloud, Self.onlySpeaker, i < 3 || !UIApplication.shared.isProtectedDataAvailable { ours = false }
        }
        guard mine == turn else { return .overtaken }
        guard ours, wanted else {
            // Nothing will be heard, so whatever was quiet for it may go on. Not if a chapter took over meanwhile.
            if !isSilent, SoundTurn.holder === self { Player.letGo() }
            let was = wanted
            wanted = false
            return was ? .refused : .overtaken
        }
        if ready != piece.id, await !open(piece, mine) {
            guard mine == turn else { return .overtaken }
            trouble = "This recording could not be played."
            wanted = false
            return .unreadable
        }
        guard mine == turn, wanted else { return .overtaken }
        if !isSilent { player.play() }
        save()
        // Only now is the place the true one.
        tell()
        return .heard
    }

    /// The phone's sound service stopping is not the recording's fault.
    private func isDamage(_ e: Error?) -> Bool { (e as? AVError)?.code != .mediaServicesWereReset }

    private static var onlySpeaker: Bool { AVAudioSession.sharedInstance().currentRoute.outputs.allSatisfy { $0.portType == .builtInSpeaker } }

    private func open(_ piece: ListenPiece, _ mine: Int) async -> Bool {
        let item = AVPlayerItem(asset: AVURLAsset(url: home.appendingPathComponent(piece.file), options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]))
        item.audioTimePitchAlgorithm = .timeDomain
        player.replaceCurrentItem(with: item)
        for _ in 0..<500 where item.status == .unknown && mine == turn { try? await Task.sleep(for: .milliseconds(20)) }
        guard mine == turn else { return false }
        guard item.status == .readyToPlay else {
            if item.status == .failed, isDamage(item.error) { broken = piece.id }
            return false
        }
        if item.duration.seconds.isFinite { time.length = item.duration.seconds }
        // A few words back, to find the thread again.
        var at = 0.0
        repeat {
            let left = kept[piece.id]?.at ?? piece.at
            at = jumped ? left : max(0, left - 5)
            jumped = false
            await player.seek(to: CMTime(seconds: at, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
        } while jumped && mine == turn
        guard mine == turn else { return false }
        time.at = at
        ready = piece.id
        return true
    }

    /// Heard to its end: the next one waits in the player, for the next time play is pressed.
    func ended() {
        wanted = false
        kept.finish()
        pickNext()
        update()
        tell()
        save()
    }

    /// It stopped in the middle, and not because anyone asked.
    func brokeOff(_ error: Error?) {
        guard isDamage(error) else { return }
        pause()
        broken = kept.now
        trouble = "This recording breaks off here."
    }

    private func makePlayer() {
        if let ticks { player.removeTimeObserver(ticks) }
        watch = []
        ready = nil
        player = AVPlayer()
        player.defaultRate = Float(kept.speed)
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }.store(in: &watch)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification).receive(on: DispatchQueue.main).sink { [weak self] n in
            let item = n.object as? AVPlayerItem
            MainActor.assumeIsolated { if let self, let item, item === self.player.currentItem { self.ended() } }
        }.store(in: &watch)
        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification).receive(on: DispatchQueue.main).sink { [weak self] n in
            let item = n.object as? AVPlayerItem, error = n.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            MainActor.assumeIsolated { if let self, let item, item === self.player.currentItem { self.brokeOff(error) } }
        }.store(in: &watch)
        ticks = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 5), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(t.seconds) }
        }
    }

    private func tick(_ t: Double) {
        guard ready != nil, ready == kept.now, seeks == 0, t.isFinite else { return }
        if time.at != t { time.at = t }
        if abs(t - savedAt) > 10 { keepPlace() }
    }

    private func update() {
        let p = wanted && (isSilent || starting || ready != kept.now || player.timeControlStatus != .paused)
        guard p != playing else { return }
        playing = p
        if !p { keepPlace() }
        tell()
    }

    private func keepPlace() {
        guard ready != nil, ready == kept.now else { return }
        savedAt = time.at
        kept[kept.now]?.at = time.at.rounded(.down)
        save()
    }

    // MARK: The folder

    func choose(_ url: URL) {
        begin()
        work?.cancel()
        folder = .fine
        isLooking = true
        run { [self] in
            do {
                let mark = try ListenFolder.bookmark(url)
                let (there, _) = try await ListenFolder.open(mark) { try await ListenFolder.look($0) }
                try Task.checkCancellation()
                isLooking = false
                guard !there.isEmpty else { return folder = .noRecordings }
                let had = kept.now
                remove(kept.move(to: there, playing: playing))
                kept.folder = mark
                if had != nil, kept.now == nil {
                    close()
                    unload()
                }
                save()
                await copy()
            } catch {
                guard !Task.isCancelled else { return }
                isLooking = false
                folder = .closed
            }
        }
    }

    /// Bring what is new and let go of what left. Asked whenever there may be something, so it says nothing.
    func refresh() {
        guard begun else { return }
        begin()
        guard !unread, kept.folder != nil, work == nil else { return }
        run { [self] in await copy() }
    }

    /// After what was asked before, and with the usual extra time when the app is left.
    private func run(_ job: @escaping @MainActor () async -> Void) {
        let was = work
        works += 1
        let mine = works
        if background == .invalid {
            background = UIApplication.shared.beginBackgroundTask(withName: "Listen") { [weak self] in
                MainActor.assumeIsolated {
                    // Time is up. What is missing comes the next time.
                    self?.work?.cancel()
                    self?.endBackground()
                }
            }
        }
        work = Task {
            await was?.value
            if !Task.isCancelled { await job() }
            guard works == mine else { return }
            work = nil
            isLooking = false
            endBackground()
        }
    }

    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    func finished() async { await work?.value }

    private func copy() async {
        guard let mark = kept.folder else { return }
        defer { copying = nil }
        let home = home
        do {
            let (_, fresh) = try await ListenFolder.open(mark) { dir in
                let there = try await ListenFolder.look(dir)
                self.follow(there)
                let wanted = self.kept.wanted(there)
                await ListenFolder.ask(for: wanted, in: dir)
                var full = false, missed = false
                for (i, f) in wanted.enumerated() {
                    try Task.checkCancellation()
                    guard Self.room(home) - (f.bytes ?? 0) > Self.reserve else {
                        // A smaller one may still fit.
                        full = true
                        continue
                    }
                    self.show(i, wanted.count)
                    // One that cannot be read now is tried again the next time. The others still come.
                    do {
                        let got = try await ListenFolder.copy(f, from: dir, to: home)
                        if Task.isCancelled, let got { self.remove([got.file]) }
                        try Task.checkCancellation()
                        if let got { self.add(got) } else { self.refuse(f) }
                    } catch {
                        try Task.checkCancellation()
                        missed = true
                    }
                }
                self.say(full ? .noRoom : self.kept.pieces.isEmpty && !missed ? .noRecordings : .fine)
                // There may be another to go on to now.
                self.tell()
            }
            if let fresh { kept.folder = fresh; save() }
        } catch ListenFolder.Trouble.closed {
            // With the phone locked that is no wonder.
            if UIApplication.shared.isProtectedDataAvailable { folder = .closed }
        } catch {}
    }

    private func say(_ f: Folder) { folder = f }
    private func show(_ done: Int, _ total: Int) { copying = (done, total) }
    private func follow(_ there: [ListenFound]) {
        remove(kept.follow(there))
        save()
    }
    private func refuse(_ f: ListenFound) {
        kept.refused.insert("\(f.name)|\(f.bytes ?? -1)")
        save()
    }
    private func add(_ p: ListenPiece) {
        kept.pieces.append(p)
        // So that something is always ready to play.
        if kept.now == nil { pickNext() }
        save()
    }

    private func remove(_ files: [String]) { for f in files { try? FileManager.default.removeItem(at: home.appendingPathComponent(f)) } }

    nonisolated private static func room(_ home: URL) -> Int {
        // An address made anew: the old one remembers its first answer.
        Int((try? URL(fileURLWithPath: home.path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0)
    }

    /// Take every copy off this iPhone. The reader's folder is not touched.
    func removeAll() {
        work?.cancel()
        close()
        folder = .fine
        kept = ListenKept(speed: kept.speed)
        unload()
        save()
        sweep()
    }

    // MARK: Keeping

    private var list: URL { home.appendingPathComponent("listen.json") }

    private func load() {
        let open: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true, attributes: open)
        var f = home, v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? f.setResourceValues(v)
        guard FileManager.default.fileExists(atPath: list.path) else { return unread = false }
        // Closed until the phone is unlocked for the first time after it starts.
        guard let data = try? Data(contentsOf: list) else { return unread = true }
        unread = false
        // One that is damaged is begun anew: the reader's folder still has everything.
        kept = (try? JSONDecoder().decode(ListenKept.self, from: data)) ?? ListenKept()
        sweep()
    }

    /// Delete what a stopped copy left behind.
    private func sweep() {
        let named = Set(kept.pieces.map(\.file) + ["listen.json"])
        remove(((try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []).filter { !named.contains($0) })
    }

    private func save() {
        guard begun, !unread else { return }
        try? JSONEncoder().encode(kept).write(to: list, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: The phone

    private func listenToPhone() {
        func on(_ name: Notification.Name, _ run: @escaping @MainActor (Listen, Notification) -> Void) {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                nonisolated(unsafe) let n = n
                MainActor.assumeIsolated { if let self { run(self, n) } }
            }
        }
        on(AVAudioSession.interruptionNotification) { l, n in
            guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                let unplugged = n.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt == AVAudioSession.InterruptionReason.routeDisconnected.rawValue
                let was = l.wanted || l.goOnAfter
                l.pause()
                l.goOnAfter = was && !unplugged
            } else {
                let options = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                let go = l.goOnAfter && options.contains(.shouldResume)
                l.goOnAfter = false
                if go { l.play() }
            }
        }
        on(AVAudioSession.routeChangeNotification) { l, n in
            if n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { l.pause() }
        }
        on(AVAudioSession.mediaServicesWereResetNotification) { l, _ in
            let go = l.wanted
            l.keepPlace()
            l.makePlayer()
            if go { l.play() }
        }
        on(UIApplication.didEnterBackgroundNotification) { l, _ in l.keepPlace() }
        // Unlocked while it plays: iCloud opens again.
        on(UIApplication.protectedDataDidBecomeAvailableNotification) { l, _ in l.refresh() }
    }

    private func listenToButtons() {
        let c = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ run: @escaping @MainActor (Listen, MPRemoteCommandEvent) -> Void) {
            command.addTarget { [weak self] e in
                nonisolated(unsafe) let e = e
                Self.onMain { if let self, SoundTurn.holder === self, self.now != nil { run(self, e) } }
                return .success
            }
        }
        on(c.playCommand) { l, _ in l.play() }
        on(c.pauseCommand) { l, _ in l.pause() }
        on(c.togglePlayPauseCommand) { l, _ in l.toggle() }
        on(c.nextTrackCommand) { l, _ in l.next() }
        on(c.previousTrackCommand) { l, _ in if l.kept.before != nil { l.goBack() } else { l.skip(-Player.skip) } }
        on(c.skipBackwardCommand) { l, _ in l.skip(-Player.skip) }
        on(c.skipForwardCommand) { l, _ in l.skip(Player.skip) }
        on(c.changePlaybackPositionCommand) { l, e in if let e = e as? MPChangePlaybackPositionCommandEvent { l.seek(to: e.positionTime) } }
        c.changePlaybackRateCommand.supportedPlaybackRates = Player.speeds.map { NSNumber(value: $0) }
        on(c.changePlaybackRateCommand) { l, e in
            if let e = e as? MPChangePlaybackRateCommandEvent, let s = Player.speeds.min(by: { abs($0 - Double(e.playbackRate)) < abs($1 - Double(e.playbackRate)) }) { l.setSpeed(s) }
        }
    }

    private nonisolated static func onMain(_ work: @escaping @MainActor () -> Void) {
        if Thread.isMainThread { MainActor.assumeIsolated(work) } else { DispatchQueue.main.async { MainActor.assumeIsolated(work) } }
    }

    private func tell() {
        guard SoundTurn.holder === self, let now else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: now.title,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time.at,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? kept.speed : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: kept.speed,
            MPMediaItemPropertyPlaybackDuration: time.length,
        ]
        if let by = now.by { info[MPMediaItemPropertyArtist] = by }
        artwork = artwork ?? Self.picture(DrawnCover.image("Listen"))
        info[MPMediaItemPropertyArtwork] = artwork
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        let c = MPRemoteCommandCenter.shared()
        c.skipBackwardCommand.preferredIntervals = [NSNumber(value: Player.skip)]
        c.skipForwardCommand.preferredIntervals = [NSNumber(value: Player.skip)]
        c.skipBackwardCommand.isEnabled = true
        c.skipForwardCommand.isEnabled = true
        c.nextTrackCommand.isEnabled = kept.hasAnother
    }

    private nonisolated static func picture(_ image: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: image.size) { _ in image } }
}
