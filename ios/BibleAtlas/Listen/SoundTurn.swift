// Two players share one phone: the chapters (Player) and Listen. The lock
// screen, the headphones and the phone's sound belong to one of them at a
// time, the one that was last asked to play. The other is paused, keeps its
// place, and says nothing until it is asked to play again.

@MainActor
protocol TakesTurns: AnyObject {
    /// The other one is about to be heard: pause, and leave the lock screen alone.
    func giveWay()
}

@MainActor
enum SoundTurn {
    private(set) static weak var holder: (any TakesTurns)?

    /// Nobody has it yet, or `p` does.
    static func isFree(for p: any TakesTurns) -> Bool { holder == nil || holder === p }

    static func take(_ p: any TakesTurns) {
        guard holder !== p else { return }
        let old = holder
        holder = p
        old?.giveWay()
    }

    static func leave(_ p: any TakesTurns) { if holder === p { holder = nil } }
}
