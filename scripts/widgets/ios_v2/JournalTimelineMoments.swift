import Foundation

enum JournalTimelineMoments {
    /// The home projection and refresh config use complete file protection.
    /// A locked device or generation switch may temporarily yield only public
    /// data. Request a near retry, rather than keep that fallback for hours.
    /// WidgetKit still decides when a reload will actually occur.
    static func reloadAt(_ kind:JournalBoard,now:Int64,last:Int64,awaitingHome:Bool) -> Int64 {
        if awaitingHome { return now + 300_000 }
        let rolling = now + (kind == .now ? 5_400_000 : 28_800_000)
        return last > now + 300_000 ? min(rolling,last - 120_000) : now + 900_000
    }


    /// Keep a rollover / validity boundary even with an active minute countdown.
    /// No background timer and no assumption the scheduling system wakes on time.
    static func forWidget(_ kind:JournalBoard,data:JournalBoardData?,now:Int64,minuteTicks:Bool) -> [Int64] {
        guard let d=data, d.validUntilMs>now else{return [now]}
        let horizon = min(now+8*60*60*1000,d.validUntilMs)
        var anchors:Set<Int64>=[now,horizon]
        func add(_ n:Int64?) { if let n,n>now,n<=horizon {anchors.insert(n)} }
        let timetable = [.now,.schedule,.actions,.week].contains(kind)
        for day in d.days.values {
            add(day.startMs);add(day.endMs)
            if timetable && day.status == .scheduled {
                for s in day.slots {for n in [s.startMs,s.breakStartMs,s.breakEndMs,s.endMs]{add(n)}}
            }
            if timetable && (day.status == .scheduled || day.status == .empty),
               day.warning == nil, let verified = day.verifiedAtMs, verified > 0 {
                // Both the point at which a future stamp becomes current
                // (clock rewind) and the twenty-minute cache threshold
                // affect the displayed status even if there is no countdown.
                add(verified)
                let (expiry, overflow) = verified.addingReportingOverflow(1_200_000)
                if !overflow { add(expiry) }
            }
        }
        // Tasks/absence labels use the phone's calendar; its midnight may
        // differ from the college's Minsk timetable (including DST).
        var deviceCalendar = Calendar(identifier:.gregorian)
        deviceCalendar.timeZone = .autoupdatingCurrent
        let deviceToday = deviceCalendar.startOfDay(for:WidgetRefreshCore.date(now))
        add(deviceCalendar.date(byAdding:.day,value:1,to:deviceToday).map(WidgetRefreshCore.ms))
        if minuteTicks {
            let tick=((now/60_000)+1)*60_000
            // The first two hours are accurate minute-by-minute; preserve all
            // prepared state boundaries, and request a new rolling timeline.
            for i in 0..<120 { let t=tick+Int64(i)*60_000;if t>=horizon{break}; anchors.insert(t) }
        }
        return anchors.sorted()
    }
}
