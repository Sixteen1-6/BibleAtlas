// Plays chapters from the shelves, one after another, with the phone locked
// too. The next chapter waits in the queue before this one ends, so iOS goes
// on to it by itself and nothing has to be read or started at that moment.

import AVFoundation
import Combine
import MediaPlayer
import OSLog
import SwiftUI

/// The place in the recording, several times a second. Kept apart from Player
/// so that only what shows the time is drawn again.
@MainActor @Observable
final class PlayTime {
    var at = 0.0
    /// 0 until it is known.
    var length = 0.0
}

@MainActor @Observable
final class Player: TakesTurns {
    static let shared = Player()
    static let speeds = [0.8, 1, 1.25, 1.5, 1.75, 2]
    /// Seconds the back button moves.
    static let skip = 15.0

    enum Sleep: Equatable {
        case off, endOfChapter, at(Date)
    }

    /// The chapter in the player, playing or paused.
    private(set) var now: Place?
    private(set) var playing = false
    /// The verse being read, by its number in `now`, when the words say.
    private(set) var verse: Int?
    /// Where chapters come from, first match wins.
    private(set) var shelves: [any AudioShelf] = []

    /// The words of the chapter, and which line is being said (-1 before the first).
    private(set) var lines: [CaptionLine] = []
    private(set) var line = -1
    private(set) var cover: URL?
    /// Why nothing is heard, in words for the reader.
    private(set) var trouble: String?
    private(set) var speed = 1.0
    private(set) var sleep = Sleep.off
    let time = PlayTime()

    /// The reader's own files, and what adds to them.
    private(set) var own: OwnAudioShelf?
    private(set) var adder: AudioAdder?

    private struct Loaded {
        let recording: Recording
        let item: AVPlayerItem
        var place: Place { recording.place }
    }

    @ObservationIgnored private var atlas: Atlas?
    @ObservationIgnored private var saved = UserDefaults.standard
    @ObservationIgnored private var queue = AVQueuePlayer()
    @ObservationIgnored private var current: Loaded?
    @ObservationIgnored private var following: Loaded?
    /// Whether the reader wants sound, whatever the phone allows just now.
    @ObservationIgnored private var wanted = false
    /// Stopped by a call or Siri, to go on if iOS says so.
    @ObservationIgnored private var goOnAfter = false
    /// Counts what was asked for, so a slow answer to an old request is dropped.
    @ObservationIgnored private var turn = 0
    /// From asking for a chapter until it is in the queue.
    @ObservationIgnored private var opening = false
    /// Whether the phone's sound was taken, to be given back.
    @ObservationIgnored private var heard = false
    /// While the phone is asked for its sound.
    @ObservationIgnored private var waking = false
    /// Where to start once the file is open.
    @ObservationIgnored private var startAt: Double?
    @ObservationIgnored private var seeks = 0
    @ObservationIgnored private var keptAt = 0.0
    @ObservationIgnored private var watch: Set<AnyCancellable> = []
    @ObservationIgnored private var itemWatch: Set<AnyCancellable> = []
    @ObservationIgnored private var ticks: Any?
    @ObservationIgnored private var artwork: (book: Int, cover: URL?, image: MPMediaItemArtwork)?

    init() {}

    // MARK: Starting

    /// Look at what is kept, and put back the last chapter, paused where it was left.
    func begin(atlas: Atlas) { begin(atlas: atlas, own: OwnAudioShelf(books: atlas.books), saved: .standard) }

    func begin(atlas: Atlas, own: OwnAudioShelf, saved: UserDefaults) {
        guard self.atlas == nil else { return }
        self.atlas = atlas
        self.saved = saved
        self.own = own
        adder = AudioAdder(shelf: own, books: atlas.books)
        shelves = [own]
        own.inUse = { [weak self] url in self?.current?.recording.url == url || self?.following?.recording.url == url }
        own.changed = { [weak self] in self?.shelfChanged() }
        let s = saved.double(forKey: Keys.speed)
        if Self.speeds.contains(s) { speed = s }
        listenToPhone()
        listenToButtons()
        makeQueue()
        if let data = saved.data(forKey: Keys.last), let last = try? JSONDecoder().decode(Place.self, from: data), has(last) {
            open(last, from: left(in: last), still: true)
        }
    }

    func has(_ place: Place) -> Bool { shelves.contains { $0.has(place) } }

    // MARK: What the reader does

    /// The Listen button: play this chapter from where it was left, or pause it.
    func listen(_ place: Place) {
        if now == place { return toggle() }
        keepPlace()
        open(place, from: left(in: place))
    }

    func toggle() { if playing { pause() } else { play() } }

    func play() {
        guard let now else { return }
        goOnAfter = false
        if case .at(let d) = sleep, d <= Date() { sleep = .off }
        // Replaced while it was paused, or it failed before: open it anew.
        guard let current, trouble == nil, !isStale(current) else { return open(now, from: time.at) }
        wanted = true
        sound()
    }

    func pause() {
        wanted = false
        goOnAfter = false
        queue.pause()
        updatePlaying()
    }

    /// Asked to play, while its file is still being opened.
    var isOpening: Bool { wanted && opening }

    /// Put a chapter in the player and start it, unless `still`.
    func open(_ place: Place, from: Double = 0, still: Bool = false) {
        guard let shelf = shelves.first(where: { $0.has(place) }) else { return }
        turn += 1
        let mine = turn
        opening = true
        wanted = !still
        // At once, so that Listen is quiet and this one's bar can say it if the chapter cannot be played.
        if !still { SoundTurn.take(self) }
        goOnAfter = false
        queue.pause()
        // The page must not look for the old chapter's verse in the new one.
        if now != place { verse = nil }
        now = place
        trouble = nil
        time.at = from
        time.length = 0
        saveLast(place)
        Task {
            let r = await shelf.recording(of: place)
            guard mine == turn else { return }
            opening = false
            guard let r else {
                emptyQueue()
                return fail("This chapter could not be read. Add it again to hear it.")
            }
            let fresh = make(r)
            emptyQueue()
            startAt = from
            queue.insert(fresh.item, after: nil)
            arrive(fresh)
        }
    }

    func seek(to seconds: Double) {
        guard !opening, let current else { return }
        let t = max(0, time.length > 0 ? min(seconds, time.length - 0.1) : seconds)
        time.at = t
        follow(t)
        guard current.item.status == .readyToPlay else {
            startAt = t
            return
        }
        // Until it lands, the clock still tells the old place: do not show it.
        seeks += 1
        let mine = seeks
        queue.seek(to: CMTime(seconds: t, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Self.onMain {
                guard let self, self.seeks == mine else { return }
                self.seeks = 0
                self.tell()
                self.keepPlace()
            }
        }
    }

    func back() { seek(to: time.at - Self.skip) }
    func next() {
        guard let p = beside(1) else { return }
        // It may have been pressed by mistake.
        keepPlace()
        open(p)
    }
    /// As a music player does: back to the start first, then to the chapter before,
    /// where it was left if that was partway.
    func previous() {
        if time.at <= 5, let p = beside(-1) { open(p, from: left(in: p)) } else { seek(to: 0) }
    }

    /// The chapter of a book to go on with: the one in the player, or the last one left.
    func lastPlace(in book: Int) -> Place? {
        if let now, now.book == book { return now }
        return lefts.first { $0.place.book == book && has($0.place) }?.place
    }

    func setSpeed(_ s: Double) {
        speed = s
        saved.set(s, forKey: Keys.speed)
        queue.defaultRate = Float(s)
        if queue.timeControlStatus != .paused { queue.rate = Float(s) }
        tell()
    }

    func setSleep(_ s: Sleep) {
        sleep = s
        chooseEnding()
    }

    /// Stop and put the player away.
    func close() {
        keepPlace()
        turn += 1
        opening = false
        wanted = false
        goOnAfter = false
        queue.pause()
        emptyQueue()
        now = nil
        lines = []
        line = -1
        verse = nil
        cover = nil
        trouble = nil
        sleep = .off
        time.at = 0
        time.length = 0
        updatePlaying()
        saveLast(nil)
        own?.tidy()
        // Listen may be playing: its sound and the lock screen are not ours to put away.
        if SoundTurn.isFree(for: self) {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            if heard { Self.letGo() }
        }
        heard = false
        SoundTurn.leave(self)
    }

    /// The nearest chapter there is before or after this one, across books.
    func beside(_ step: Int) -> Place? {
        guard let now else { return nil }
        let all = shelves.flatMap(\.chapters), here = (now.book, now.chapter)
        return step > 0
            ? all.filter { ($0.book, $0.chapter) > here }.min { ($0.book, $0.chapter) < ($1.book, $1.chapter) }
            : all.filter { ($0.book, $0.chapter) < here }.max { ($0.book, $0.chapter) < ($1.book, $1.chapter) }
    }

    // MARK: The queue

    private func makeQueue() {
        if let ticks { queue.removeTimeObserver(ticks) }
        watch = []
        queue = AVQueuePlayer()
        queue.defaultRate = Float(speed)
        queue.publisher(for: \.currentItem).receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.wentOn() }
        }.store(in: &watch)
        queue.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePlaying() }
        }.store(in: &watch)
        ticks = queue.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 5), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(t.seconds) }
        }
    }

    private func make(_ r: Recording) -> Loaded {
        // Some MP3s only guess at their length and places. The words must stay in step, so count exactly.
        let item = AVPlayerItem(asset: AVURLAsset(url: r.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]))
        // Keep the reader's voice at its own pitch at any speed.
        item.audioTimePitchAlgorithm = .timeDomain
        return Loaded(recording: r, item: item)
    }

    private func emptyQueue() {
        itemWatch = []
        current = nil
        following = nil
        startAt = nil
        seeks = 0
        queue.removeAllItems()
    }

    /// The queue moved to the chapter that was waiting in it.
    private func wentOn() {
        guard !opening, let following, queue.currentItem === following.item else { return }
        self.following = nil
        // Heard to its end. Its place may have been kept again in the last moment.
        if let current { forgetPlace(current.place) }
        turn += 1
        saveLast(following.place)
        arrive(following)
    }

    /// `l` is now the chapter in the player.
    private func arrive(_ l: Loaded) {
        current = l
        if now != l.place { now = l.place }
        lines = l.recording.lines
        cover = l.recording.cover
        time.at = startAt ?? 0
        time.length = 0
        keptAt = time.at
        seeks = 0
        line = -2
        follow(time.at)
        itemWatch = []
        l.item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self] s in
            MainActor.assumeIsolated { self?.opened(l, s) }
        }.store(in: &itemWatch)
        let center = NotificationCenter.default
        center.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: l.item).receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.ended(l) }
        }.store(in: &itemWatch)
        center.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: l.item).receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.fail("This iPhone cannot play this recording. An MP3 or M4A file plays everywhere.") }
        }.store(in: &itemWatch)
        tell()
        queueNext()
        own?.tidy()
    }

    private func opened(_ l: Loaded, _ status: AVPlayerItem.Status) {
        guard l.item === current?.item else { return }
        if status == .failed { return fail("This iPhone cannot play this recording. An MP3 or M4A file plays everywhere.") }
        guard status == .readyToPlay else { return }
        let length = l.item.duration.seconds
        time.length = length.isFinite ? length : 0
        let from = startAt ?? 0
        startAt = nil
        if from > 0, from < time.length - 3 { seek(to: from) } else if from > 0 { time.at = 0 }
        if wanted { sound() } else { updatePlaying() }
        tell()
    }

    private func fail(_ why: String) {
        trouble = why
        wanted = false
        queue.pause()
        updatePlaying()
    }

    /// Have the next chapter waiting, or take away one that should not be.
    private func queueNext() {
        guard let current else { return }
        let next = beside(1)
        if let following, following.place == next, !isStale(following) { return chooseEnding() }
        if let following {
            queue.remove(following.item)
            self.following = nil
        }
        chooseEnding()
        guard let next, let shelf = shelves.first(where: { $0.has(next) }) else { return }
        let mine = turn
        Task {
            guard let r = await shelf.recording(of: next), mine == turn, self.current?.item === current.item, following == nil, beside(1) == next else { return }
            let l = make(r)
            guard queue.canInsert(l.item, after: current.item) else { return }
            queue.insert(l.item, after: current.item)
            following = l
            chooseEnding()
        }
    }

    /// Go on at the end only when there is something to go on to, and the reader is not going to sleep.
    private func chooseEnding() { queue.actionAtItemEnd = following != nil && sleep != .endOfChapter ? .advance : .pause }

    private func ended(_ l: Loaded) {
        guard !opening, l.item === current?.item else { return }
        forgetPlace(l.place)
        if sleep == .endOfChapter {
            sleep = .off
            // Tomorrow it starts at the next chapter.
            if let next = beside(1) { open(next, still: true) } else { rest() }
        } else if queue.actionAtItemEnd == .advance {
            // wentOn() follows. If the next one joined the queue in the very moment
            // this one ended, the queue may have stopped here, and one it cannot
            // read it drops without a word: go on by hand.
            Task {
                try? await Task.sleep(for: .seconds(0.5))
                if wanted, !opening, current?.item === l.item, queue.currentItem == nil || queue.currentItem === l.item, let p = beside(1) { open(p) }
            }
        } else if let next = beside(1) {
            open(next)
        } else {
            rest()
        }
    }

    /// The last chapter is done: stay on it, at its start.
    private func rest() {
        wanted = false
        queue.pause()
        seek(to: 0)
        updatePlaying()
    }

    private func isStale(_ l: Loaded) -> Bool {
        guard let own, own.has(l.place) else { return !has(l.place) }
        return own.kept[l.place].map { own.url($0.file) } != l.recording.url
    }

    /// Recordings were added, replaced or removed.
    private func shelfChanged() {
        guard let now else { return }
        guard has(now) else { return close() }
        queueNext()
        // One that is playing goes on to its end; a new copy is used the next time.
        guard let current, !isStale(current), let shelf = shelves.first(where: { $0.has(now) }) else { return }
        let mine = turn
        Task {
            guard let r = await shelf.recording(of: now), mine == turn, self.current?.item === current.item, r.url == current.recording.url else { return }
            if cover != r.cover {
                cover = r.cover
                tell()
            }
            if lines != r.lines {
                lines = r.lines
                line = -2
                follow(time.at)
            }
        }
    }

    // MARK: Time

    private func tick(_ t: Double) {
        guard seeks == 0, startAt == nil, !opening, let current, queue.currentItem === current.item, t.isFinite else { return }
        if time.at != t { time.at = t }
        follow(t)
        if abs(t - keptAt) > 5 { keepPlace() }
        if case .at(let d) = sleep, d <= Date(), playing {
            pause()
            sleep = .off
        }
    }

    /// Say which line and verse are being read, only when they change.
    private func follow(_ t: Double) {
        let l = Captions.line(in: lines, at: t)
        guard l != line else { return }
        line = l
        var v = Captions.verse(in: lines, line: l)
        if let atlas, let now, let n = v, n > atlas.verses(in: now).count { v = nil }
        if v != verse { verse = v }
    }

    private func updatePlaying() {
        // While a chapter is being opened it counts as playing, so the button does not flicker.
        let p = wanted && (opening || waking || queue.timeControlStatus != .paused || startAt != nil || current?.item.status != .readyToPlay)
        guard p != playing else { return }
        playing = p
        if !p { keepPlace() }
        tell()
    }

    // MARK: Where the reader left off

    private enum Keys {
        static let left = "ownAudio.left"
        static let last = "ownAudio.last"
        static let speed = "ownAudio.speed"
    }

    private struct Left: Codable {
        let place: Place
        let at: Double
    }

    private var lefts: [Left] {
        get { saved.data(forKey: Keys.left).flatMap { try? JSONDecoder().decode([Left].self, from: $0) } ?? [] }
        set { saved.set(try? JSONEncoder().encode(newValue), forKey: Keys.left) }
    }

    /// Where a chapter was left, if partway. The last few are remembered.
    private func left(in place: Place) -> Double { lefts.first { $0.place == place }.map { $0.at > 5 ? $0.at : 0 } ?? 0 }

    private func keepPlace() {
        guard let now, startAt == nil, current?.place == now, trouble == nil else { return }
        keptAt = time.at
        lefts = [Left(place: now, at: time.at.rounded(.down))] + lefts.filter { $0.place != now }.prefix(29)
    }

    private func forgetPlace(_ place: Place) { lefts = lefts.filter { $0.place != place } }

    private func saveLast(_ place: Place?) { saved.set(place.flatMap { try? JSONEncoder().encode($0) }, forKey: Keys.last) }

    // MARK: The phone: calls, headphones, the lock screen

    /// Asking for the sound, or giving it back, can take a moment, so it is
    /// done away from the page, one after another.
    nonisolated static let session = DispatchQueue(label: "sound")
    /// How often the sound was taken, by anyone. Only used on `session`.
    nonisolated(unsafe) static var takes = 0

    /// Take the phone's sound, only now that something is about to be heard, and play.
    private func sound() {
        SoundTurn.take(self)
        guard queue.timeControlStatus == .paused else { return updatePlaying() }
        waking = true
        updatePlaying()
        Task {
            let ours = await Self.takeSound()
            waking = false
            // A call has it: show Play again.
            if !ours { wanted = false }
            heard = heard || ours
            if wanted, !opening, startAt == nil, current?.item.status == .readyToPlay { queue.play() }
            updatePlaying()
        }
    }

    /// Listen is about to be heard.
    func giveWay() { pause() }

    nonisolated static func takeSound() async -> Bool {
        await withCheckedContinuation { done in
            session.async {
                let s = AVAudioSession.sharedInstance()
                do {
                    try s.setCategory(.playback, mode: .spokenAudio)
                    try s.setActive(true)
                    takes += 1
                    done.resume(returning: true)
                } catch {
                    // The number only: it tells a call from a refusal by iOS.
                    Logger(subsystem: "com.everyversemap.app", category: "sound").error("The sound was refused: \((error as NSError).code, privacy: .public)")
                    done.resume(returning: false)
                }
            }
        }
    }

    /// Let music that was playing before go on.
    nonisolated static func letGo() {
        session.async { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    private func listenToPhone() {
        func on(_ name: Notification.Name, _ object: Any? = nil, _ run: @escaping @MainActor (Player, Notification) -> Void) {
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] n in
                MainActor.assumeIsolated { if let self { run(self, n) } }
            }
        }
        on(AVAudioSession.interruptionNotification) { p, n in
            guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                let was = p.wanted || p.goOnAfter
                p.pause()
                p.goOnAfter = was
            } else {
                let options = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                let go = p.goOnAfter && options.contains(.shouldResume)
                p.goOnAfter = false
                if go { p.play() }
            }
        }
        on(AVAudioSession.routeChangeNotification) { p, n in
            // Headphones pulled out or put away: never go on aloud.
            if n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { p.pause() }
        }
        on(AVAudioSession.mediaServicesWereResetNotification) { p, _ in
            // Everything made before this is dead: make it again at the same place.
            let go = p.wanted, at = p.time.at
            p.emptyQueue()
            p.makeQueue()
            if let now = p.now { p.open(now, from: at, still: !go) }
        }
        on(UIApplication.didEnterBackgroundNotification) { p, _ in p.keepPlace() }
    }

    private func listenToButtons() {
        let c = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ run: @escaping @MainActor (Player, MPRemoteCommandEvent) -> Void) {
            command.addTarget { [weak self] e in
                nonisolated(unsafe) let e = e
                Self.onMain { if let self, self.now != nil, SoundTurn.isFree(for: self) { run(self, e) } }
                return .success
            }
        }
        on(c.playCommand) { p, _ in p.play() }
        on(c.pauseCommand) { p, _ in p.pause() }
        on(c.togglePlayPauseCommand) { p, _ in p.toggle() }
        on(c.nextTrackCommand) { p, _ in p.next() }
        on(c.previousTrackCommand) { p, _ in p.previous() }
        on(c.changePlaybackPositionCommand) { p, e in if let e = e as? MPChangePlaybackPositionCommandEvent { p.seek(to: e.positionTime) } }
        c.changePlaybackRateCommand.supportedPlaybackRates = Self.speeds.map { NSNumber(value: $0) }
        on(c.changePlaybackRateCommand) { p, e in
            if let e = e as? MPChangePlaybackRateCommandEvent, let s = Self.speeds.min(by: { abs($0 - Double(e.playbackRate)) < abs($1 - Double(e.playbackRate)) }) { p.setSpeed(s) }
        }
        // The 15 second button stays off: the lock screen would show it in place of the chapter before.
        // Listen shows it, and may have begun first.
        if SoundTurn.isFree(for: self) {
            c.skipBackwardCommand.isEnabled = false
            c.skipForwardCommand.isEnabled = false
        }
    }

    private nonisolated static func onMain(_ work: @escaping @MainActor () -> Void) {
        if Thread.isMainThread { MainActor.assumeIsolated(work) } else { DispatchQueue.main.async { MainActor.assumeIsolated(work) } }
    }

    /// Tell the lock screen, Control Center, headphones and the car.
    private func tell() {
        guard let now, let atlas, current != nil, SoundTurn.isFree(for: self) else { return }
        let b = atlas.books[now.book]
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: atlas.title(now),
            MPMediaItemPropertyAlbumTitle: b.name,
            MPMediaItemPropertyArtist: b.name,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time.at,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? speed : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: speed,
        ]
        if time.length > 0 { info[MPMediaItemPropertyPlaybackDuration] = time.length }
        if artwork?.book != now.book || artwork?.cover != cover {
            artwork = (now.book, cover, Self.artwork(cover.flatMap { UIImage(contentsOfFile: $0.path) } ?? DrawnCover.image(b.name)))
        }
        info[MPMediaItemPropertyArtwork] = artwork?.image
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = beside(1) != nil
    }

    /// iOS asks for the picture on a thread of its own.
    private nonisolated static func artwork(_ image: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: image.size) { _ in image } }
}
