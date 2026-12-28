import Foundation

/// Apply a checked, bounded native refresh only to the same protected scope and
/// only when it is at least as new as the app's fetch. No writes to the app
/// database, and no refresh can broaden the JSON disclosure policy.
enum JournalNativeRefresh {
    // The user may move the phone clock backwards. A future app baseline
    // is not a newer verification. Keep the floor explicitly nonoptional:
    // Swift 5/Xcode 16 must not infer the array/max expression as Int64?.
    static func verificationFloor(baseline:Int64, previous:Int64?, asOf:Int64) -> Int64 {
        let prior: Int64 = previous ?? Int64(0)
        let candidates: [Int64] = [baseline, prior]
        var floor: Int64 = 0
        for stamp in candidates where stamp >= 0 && stamp <= asOf {
            if stamp > floor { floor = stamp }
        }
        return floor
    }

    static func replacing(_ previous: JournalBoardData.Day, result:WidgetRefreshCore.Result,
                          baseline:Int64, asOf:Int64, allowRooms:Bool) -> JournalBoardData.Day {
        let verificationFloor: Int64 = Self.verificationFloor(baseline:baseline,previous:previous.verifiedAtMs,asOf:asOf)
        guard result.valid(at:asOf), result.hasSchedule,
              let verified=result.freshAtMs, verified>=verificationFloor,
              result.scope.dayStartMs==previous.startMs, result.scope.dayEndMs==previous.endMs,
              !result.slots.isEmpty,result.slots.count<=7,Set(result.slots.map(\.number)).count==result.slots.count else{return previous}
        let bells=Dictionary(uniqueKeysWithValues:result.scope.bells.map{($0.number,$0)})
        let base=Dictionary(uniqueKeysWithValues:previous.slots.map{($0.number,$0)})
        let fresh=result.slots.sorted{$0.number<$1.number}
        var timed=true,prior:(Int,WidgetRefreshCore.Bell)?
        let slots=fresh.map { row -> JournalBoardData.Slot in
            let b=bells[row.number], prev=base[row.number]
            let valid=b?.valid==true
            func stamp(_ minute:Int?) -> Int64? {
                guard valid, let m=minute, let t=WidgetRefreshCore.absolute(m,scope:result.scope) else{return nil}
                return WidgetRefreshCore.ms(t)
            }
            if !valid {timed=false}
            var gap:JournalWidgetBoundary.Gap?
            if let b,let p=prior {
                if p.1.end>b.start {timed=false}
                if p.1.end<b.start {
                    gap=bells.values.contains(where:{$0.start<b.start && $0.end>p.1.end}) ? .window :
                        result.scope.lunchAfter==p.0 ? .lunch:.break
                }
            }
            if let b,valid && (prior?.1.end ?? 0)<=b.end {prior=(row.number,b)}
            let old = prev?.entries ?? [], oldName = old.map(\.subject).joined(separator:" / ")
            let oldRooms=old.compactMap(\.room).filter{!$0.isEmpty}.joined(separator:" / ")
            let same=oldName==row.subject && (!allowRooms || oldRooms==row.room)
            let entries=same ? old.map{JournalBoardData.Lesson(subject:$0.subject,room:allowRooms ? $0.room:nil)}
                : [JournalBoardData.Lesson(subject:row.subject,room:allowRooms && !row.room.isEmpty ? row.room:nil)]
            let overlap = fresh.contains { other in
                guard other.number != row.number, let ob=bells[other.number],let x=b?.breakStart,let y=b?.breakEnd else {return false}
                return ob.start<y && ob.end>x
            }
            return .init(number:row.number,startMs:stamp(b?.start),endMs:stamp(b?.end),breakStartMs:overlap ? nil:stamp(b?.breakStart),
                         breakEndMs:overlap ? nil:stamp(b?.breakEnd),lunchInside:overlap ? nil:prev?.lunchInside,
                         lunchAfter:result.scope.lunchAfter==row.number,changed:previous.status == .scheduled ? !same || prev?.changed==true:nil,
                         gapBefore:gap,entries:entries)
        }
        let changed=slots.filter{$0.changed == true}.map{JournalBoardData.Change(number:$0.number,type:base[$0.number]==nil ? "added":"changed")}
        let numbers=Set(slots.map(\.number))
        let removed=previous.status == .scheduled ? previous.slots.filter{!numbers.contains($0.number)}.map{JournalBoardData.Change(number:$0.number,type:"removed")}:[]
        return .init(startMs:previous.startMs,endMs:previous.endMs,status:.scheduled,verifiedAtMs:verified,
                     timingValid:timed,slots:slots,changes:changed+removed, loading:false,
                     warning:result.successful ? nil:result.code.rawValue)
    }

    static func merge(_ data:JournalBoardData, config:WidgetRefreshCore.Config?, folder:URL?,at:Int64,
                      revision:UUID?=nil) -> JournalBoardData {
        guard data.scope=="home",let config,config.epoch==data.epoch,let folder else{return data}
        var days=data.days
        for item in config.days {
            guard let d=days[item.date],let scope=config.scope(item.date),
                  let result=WidgetRefreshStore.read(scope:scope,folder:folder,revision:revision,asOf:at) else {continue}
            days[item.date]=replacing(d,result:result,baseline:item.baseFetchMs ?? 0,asOf:at,allowRooms:scope.rooms && data.roomsAllowed == true)
        }
        return .init(schema:data.schema,epoch:data.epoch,scope:data.scope,studyDate:data.studyDate,weekStart:data.weekStart,
                     validUntilMs:data.validUntilMs,days:days,personal:data.personal,personalAllowed:data.personalAllowed,roomsAllowed:data.roomsAllowed)
    }
}
