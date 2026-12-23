import Foundation

enum JournalTimelineMoments {
    /// Keep a rollover / validity boundary even with an active minute countdown.
    /// No background timer and no assumption the scheduling system wakes on time.
    static func forWidget(_ kind:JournalBoard,data:JournalBoardData?,now:Int64,minuteTicks:Bool) -> [Int64] {
        guard let d=data, d.validUntilMs>now else{return [now]}
        let horizon = min(now+8*60*60*1000,d.validUntilMs)
        var anchors:Set<Int64>=[now,horizon]
        func add(_ n:Int64?) { if let n,n>now,n<=horizon {anchors.insert(n)} }
        for day in d.days.values {
            add(day.startMs);add(day.endMs)
            if [.now,.schedule,.actions,.week].contains(kind) && day.status == .scheduled {
                for s in day.slots {for n in [s.startMs,s.breakStartMs,s.breakEndMs,s.endMs]{add(n)}}
            }
        }
        if minuteTicks {
            let tick=((now/60_000)+1)*60_000
            // The first two hours are accurate minute-by-minute; preserve all
            // prepared state boundaries, and request a new rolling timeline.
            for i in 0..<120 { let t=tick+Int64(i)*60_000;if t>=horizon{break}; anchors.insert(t) }
        }
        return anchors.sorted()
    }
}
