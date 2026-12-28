import Foundation

@main
struct WidgetActivityFreshnessTests {
    typealias Boundary = JournalWidgetBoundary
    static let n:Int64 = 1_798_000_000_000
    static let id = "2026-12-23"
    static let epoch = 41
    static let start = n-600_000, end = n+3_600_000
    static func slot(_ number:Int=2,start:Int64?=WidgetActivityFreshnessTests.start,
                     end:Int64?=WidgetActivityFreshnessTests.end,
                     breakStart:Int64?=WidgetActivityFreshnessTests.n+600_000,
                     breakEnd:Int64?=WidgetActivityFreshnessTests.n+1_200_000) -> Boundary.PublicSlot {
        .init(gapBefore:nil,number:number,startMs:start,endMs:end,breakStartMs:breakStart,
              breakEndMs:breakEnd,lunchInside:nil,lunchAfter:nil)
    }
    static func snapshot(status:Boundary.DayStatus = .scheduled,loading:Bool?=nil,
                         warning:Boundary.PublicWarning?=nil,timing:Bool=true,
                         stamp:Int64?=WidgetActivityFreshnessTests.n,
                         slots:[Boundary.PublicSlot]=[WidgetActivityFreshnessTests.slot()],
                         schema:Int=2,scope:String="lock",epoch:Int=WidgetActivityFreshnessTests.epoch,
                         until:Int64=WidgetActivityFreshnessTests.n+7_200_000) -> Boundary.PublicProjection {
        .init(schema:schema,epoch:epoch,scope:scope,studyDate:id,weekStart:"2026-12-21",
              validUntilMs:until,days:[id:.init(loading:loading,warning:warning,startMs:n-36_000_000,
                  endMs:n+50_400_000,status:status,verifiedAtMs:stamp,timingValid:timing,slots:slots)])
    }
    static func window(_ p:Boundary.PublicProjection?,_ at:Int64=WidgetActivityFreshnessTests.n,
                       epoch:Int=WidgetActivityFreshnessTests.epoch,day:String=WidgetActivityFreshnessTests.id,
                       number:Int=2) -> Boundary.TrackingWindow? {
        Boundary.trackingWindow(p,epoch:epoch,dayID:day,now:at,number:number)
    }
    static func main() {
        precondition(!Boundary.isFresh(nil, now:n))
        precondition(!Boundary.isFresh(n+1, now:n))
        precondition(Boundary.isFresh(n, now:n))
        precondition(Boundary.isFresh(n-1_199_999, now:n))
        precondition(!Boundary.isFresh(n-1_200_000, now:n))
        precondition(!Boundary.isFresh(n-1_200_001, now:n))
        precondition(!Boundary.isFresh(Int64.min, now:Int64.max))
        precondition(Boundary.isFresh(Int64.min, now:Int64.min))
        precondition(Boundary.isFresh(Int64.max, now:Int64.max))
        print("PASS ActivityKit typed freshness: nil, future, 20-minute boundary, overflow")
        var checks=0
        func check(_ actual:Bool,_ what:String) { precondition(actual,what);checks+=1 }
        let first = window(snapshot())!
        check(first.epoch==epoch && first.day==id && first.number==2 && first.startMs==start &&
              first.slotEndMs==end && first.nextBellMs==n+600_000,"Initial nearest bell")
        check(first.accepts(start:start,end:end,segmentEnd:n+600_000),"Exact explicit segment accepted")
        check(!first.accepts(start:start,end:end,segmentEnd:end),"Full pair is not the first segment")
        check(!first.accepts(start:start,end:end+1,segmentEnd:n+600_000),"Wrong full end rejected")
        check(first.validThroughMs==first.nextBellMs,"Bell before validity expiry")
        check(window(snapshot(stamp:start),start-1)==nil,"Clock rollback before pair")
        check(window(snapshot(stamp:start),start)?.nextBellMs==n+600_000,"Exact first bell")
        check(window(snapshot(stamp:n+599_999),n+599_999)?.nextBellMs==n+600_000,"Just before break")
        check(window(snapshot(stamp:n+600_000),n+600_000)==nil,"Internal break begins")
        check(window(snapshot(stamp:n+1_199_999),n+1_199_999)==nil,"Internal break half open")
        check(window(snapshot(stamp:n+1_200_000),n+1_200_000)?.nextBellMs==end,"Next bell after return")
        check(window(snapshot(stamp:end-1),end-1)?.nextBellMs==end,"Before final bell")
        check(window(snapshot(stamp:end),end)==nil,"Exactly at final bell")
        let shiftedBreak = window(snapshot(slots:[slot(breakStart:n+900_000,breakEnd:n+1_500_000)]))!
        check(shiftedBreak.nextBellMs != first.nextBellMs,"Changed future internal bell must invalidate old content")
        check(!shiftedBreak.accepts(start:start,end:end,segmentEnd:first.nextBellMs),"Queued request may not rebind edited break")
        let resumed = window(snapshot(stamp:n+1_200_000),n+1_200_000)!
        check(!resumed.accepts(start:start,end:end,segmentEnd:first.nextBellMs),"Queued request may not cross internal break")
        check(resumed.accepts(start:start,end:end,segmentEnd:end),"Explicit second-segment request")
        let plain = window(snapshot(slots:[slot(breakStart:nil,breakEnd:nil)]))!
        check(plain.nextBellMs==end,"No internal break")
        check(plain.validThroughMs==n+1_200_000 && plain.nextBellMs==end,"Freshness stops stale data, not the displayed bell")
        let shortly = window(snapshot(stamp:n-1_199_999,slots:[slot(breakStart:nil,breakEnd:nil)]))!
        check(shortly.validThroughMs==n+1,"Exact freshness expiry")
        let lease = window(snapshot(slots:[slot(breakStart:nil,breakEnd:nil)],until:n+300_000))!
        check(lease.validThroughMs==n+300_000,"Earlier projection expiration")
        let refreshed = window(snapshot(stamp:n+500_000,slots:[slot(breakStart:nil,breakEnd:nil)]),n+500_000)!
        check(refreshed.nextBellMs==plain.nextBellMs && refreshed.validThroughMs==n+1_700_000 &&
              refreshed.accepts(start:start,end:end,segmentEnd:plain.nextBellMs),"Same exact bell, fresh verification extends only validity")
        check(Boundary.trackingInactiveTitle(nextBellMs:end,now:plain.validThroughMs)=="Проверьте расписание","Early stale is not a completed bell")
        check(Boundary.trackingInactiveTitle(nextBellMs:end,now:end)=="Отсчёт завершён","Actual bell keeps completion copy")
        let nearMax = Int64.max-10
        let extreme = Boundary.PublicProjection(schema:2,epoch:epoch,scope:"lock",studyDate:id,weekStart:"2026-12-21",
            validUntilMs:Int64.max,days:[id:.init(loading:nil,warning:nil,startMs:nearMax-100,endMs:Int64.max,
                status:.scheduled,verifiedAtMs:nearMax,timingValid:true,
                slots:[slot(start:nearMax-5,end:Int64.max,breakStart:nil,breakEnd:nil)])])
        check(window(extreme,nearMax)?.validThroughMs==Int64.max,"Freshness expiration overflow is bounded safely")
        check(window(snapshot(slots:[slot(end:end+1,breakStart:nil,breakEnd:nil)]))?.nextBellMs != plain.nextBellMs,
              "Reconcile may not accept a later end")
        check(window(snapshot(slots:[slot(end:end-1,breakStart:nil,breakEnd:nil)]))?.nextBellMs != plain.nextBellMs,
              "Reconcile may not accept an earlier end")
        check(window(nil)==nil,"No projection")
        check(window(snapshot(),epoch:epoch+1)==nil,"Revoked epoch")
        check(window(snapshot(),day:"2026-12-24")==nil,"Minsk rollover")
        check(window(snapshot(),number:3)==nil,"Different pair")
        let rejected:[Boundary.PublicProjection] = [
            snapshot(schema:3),snapshot(scope:"home"),snapshot(until:n),
            snapshot(status:.empty),snapshot(status:.offline),snapshot(status:.notPublished),
            snapshot(status:.groupMissing),snapshot(status:.unknown),snapshot(status:.error),
            snapshot(loading:true),snapshot(warning:.cached),snapshot(warning:.offline),snapshot(timing:false),
            snapshot(stamp:nil),snapshot(stamp:n+1),snapshot(stamp:n-1_200_000),
            snapshot(slots:[]),snapshot(slots:[slot(),slot()]),
            snapshot(slots:[slot(start:nil)]),snapshot(slots:[slot(end:nil)]),
            snapshot(slots:[slot(breakEnd:nil)]),snapshot(slots:[slot(breakStart:nil)]),
            snapshot(slots:[slot(breakStart:start)]),snapshot(slots:[slot(breakEnd:end)]),
            snapshot(slots:[slot(1,start:n-1_000_000,end:n-100_000,breakStart:nil,breakEnd:nil),slot()]),
            snapshot(slots:[slot(),slot(8,start:end,end:end+10,breakStart:nil,breakEnd:nil)])
        ]
        for (i,p) in rejected.enumerated() { check(window(p)==nil,"Invalid/obsolete source \(i)") }
        print("PASS ActivityKit exact boundary: \(checks) assertions including half-open segments, revision, rollback, stale and fail-closed data")
    }
}
