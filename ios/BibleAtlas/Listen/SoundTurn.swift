// Two players share one phone: the chapters (Player) and Listen. The lock
// screen, the headphones and the phone's sound belong to one of them at a
// time, the one that was last asked to play. The other is paused, keeps its
// place, and says nothing until it is asked to play again.
//
// Practicing a verse out loud only borrows the sound. The player that had it is
// paused, stays in its bar, and has it back when the practice stops.

@MainActor
protocol TakesTurns: AnyObject {
    /// The other one is about to be heard: pause, and leave the lock screen alone.
    func giveWay()
    func pause()
}

@MainActor
enum SoundTurn {
    private static weak var player: (any TakesTurns)?
    private static weak var borrower: (any TakesTurns)?

    static var holder: (any TakesTurns)? { borrower ?? player }
    static var isLent: Bool { borrower != nil }

    /// Nobody has it yet, or `p` does.
    static func isFree(for p: any TakesTurns) -> Bool { holder == nil || holder === p }

    static func take(_ p: any TakesTurns) {
        // The practice first gives back what it borrowed.
        borrower?.giveWay()
        borrower = nil
        guard player !== p else { return }
        let old = player
        player = p
        old?.giveWay()
    }

    static func leave(_ p: any TakesTurns) { if player === p { player = nil } }

    /// For a practice: whoever is playing is paused, and nothing else about it changes.
    static func borrow(_ p: any TakesTurns) {
        guard borrower !== p else { return }
        if let borrower { borrower.giveWay() } else { player?.pause() }
        borrower = p
    }

    static func giveBack(_ p: any TakesTurns) { if borrower === p { borrower = nil } }
}

extension TakesTurns { func pause() { giveWay() } }
