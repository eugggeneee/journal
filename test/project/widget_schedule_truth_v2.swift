import Foundation

@main
struct IndependentWidgetTruth {
    // All five project app/native implementation entry points are called directly.
    // The oracle uses only civil timetable data and half-open interval arithmetic.
    static let base:Int64 = 1_798_664_400_000 // 2026-12-31 00:00 Minsk
    static let today = "2026-12-31", tomorrow = "2027-01-01"
    static func at(_ minute:Int) -> Int64 { base + Int64(minute)*60_000 }
    static func slot(_ n:Int) -> JournalBoardData.Slot {
        let start=350+100*n
        return .init(number:n, startMs:at(start), endMs:at(start+80),
             breakStartMs:at(start+35),breakEndMs:at(start+45),
             lunchInside:n%2==0,lunchAfter:nil,changed:nil,gapBefore:nil,
             entries:[.init(subject:"Предмет \(n)",room:"Каб. \(n)")])
    }
    static func day(_ mask:Int,_ now:Int64, timed:Bool=true,
                    changes:[JournalBoardData.Change]?=nil) -> JournalBoardData.Day {
        .init(startMs:base,endMs:at(1440),status:mask==0 ? .empty:.scheduled,
              verifiedAtMs:now,timingValid:mask != 0 && timed,
              slots:(1...7).filter { (mask & (1<<($0-1))) != 0 }.map(slot),
              changes:changes)
    }
    static func data(_ day:JournalBoardData.Day, personal:JournalBoardData.Personal?=nil) -> JournalBoardData {
        .init(schema:2,epoch:1,scope:"home",studyDate:today,weekStart:"2026-12-28",
              validUntilMs:at(2880),days:[today:day],personal:personal,personalAllowed:true,roomsAllowed:true)
    }
    static func main() {
        var count=0
        func check(_ actual:Bool,_ what:@autoclosure ()->String) {
            precondition(actual,what());count+=1
        }
        let stay=JournalBoardOptions(showTomorrow:false)
        check(JournalContent.dayID(at(0)) == today && JournalContent.dayID(at(1440))==tomorrow,"Minsk midnight / year")
        for mask in 0..<128 {
            for n in 1...7 {
                let s=350+100*n, br=s+35, back=s+45, e=s+80
                let present=(mask & (1<<(n-1))) != 0
                for m in [s-1,s,br-1,br,back-1,back,e-1,e] {
                    let t=at(m), d=day(mask,t)
                    let card=JournalContent.make(.now,data(d),now:t,options:stay,safe:false)
                    let lesson=present && s <= m && m < e && (m<br || m>=back)
                    let recess=present && br <= m && m<back
                    let matches=card.badge=="\(n)"
                    check((card.eyebrow=="Идёт сейчас" && matches) == lesson,"Live mask=\(mask) n=\(n) minute=\(m)")
                    check((["Обед","Перерыв"].contains(card.eyebrow) && matches) == recess,"Inner pause mask=\(mask) n=\(n) minute=\(m)")
                }
            }
        }
        let now=at(460)
        // A temporary redacted fallback after lock / generation contention
        // requests recovery within five minutes; normal/private-disabled
        // timelines keep their established rolling policy and boundary.
        for k in JournalBoard.allCases {
            check(JournalTimelineMoments.reloadAt(k,now:now,last:now+28_800_000,awaitingHome:true)==now+300_000,
                  "Protected home unavailable: bounded recovery")
            let ordinary=JournalTimelineMoments.reloadAt(k,now:now,last:now+28_800_000,awaitingHome:false)
            check(ordinary==now+(k == .now ? 5_400_000 : 28_680_000),"Normal rolling policy retained")
            check(JournalTimelineMoments.reloadAt(k,now:now,last:now,awaitingHome:false)==now+900_000,
                  "Empty timeline requests existing retry")
        }
        // Non-countdown timetable widgets must also change freshness at
        // twenty minutes, and future stamps cannot stay stale indefinitely.
        for k in [JournalBoard.now,.schedule,.actions,.week] {
            let recent = data(day(1,now-300_000))
            let marks = JournalTimelineMoments.forWidget(k,data:recent,now:now,minuteTicks:false)
            check(marks.contains(now+900_000),"Real cache threshold anchor")
            let future = data(day(0,now+180_000))
            let recovered = JournalTimelineMoments.forWidget(k,data:future,now:now,minuteTicks:false)
            check(recovered.contains(now+180_000) && recovered.contains(now+1_380_000),"Future and cache threshold for empty day")
        }
        // At Minsk 10:30 it is 23:30 on the preceding LA day. The
        // thirty-minute local rollover is independent of Minsk midnight.
        let localEdge = at(630)
        for k in [JournalBoard.tasks,.absences,.now] {
            check(JournalContent.deviceDate(localEdge) == "2026-12-30","LA pre-midnight")
            let moments = JournalTimelineMoments.forWidget(k,data:data(day(0,localEdge)),now:localEdge,minuteTicks:false)
            check(moments.contains(localEdge+1_800_000),"Independent phone midnight")
            check(JournalContent.deviceDate(localEdge+1_800_000) == "2026-12-31","LA rollover")
        }
        let inner=at(485), resumed=at(495)
        let inside=JournalContent.make(.schedule,data(day(1,inner)),now:inner,options:stay,safe:false)
        let outside=JournalContent.make(.schedule,data(day(1,resumed)),now:resumed,options:stay,safe:false)
        check(!inside.rows.contains(where:{$0.active}),"At break start the schedule row has no active arrow")
        check(outside.rows.contains(where:{$0.active}),"At break end the ongoing pair arrow returns")
        let missing=JournalContent.make(.schedule,data(day(3,now,timed:false)),now:now,options:stay,safe:false)
        check(missing.rows.count==2 && !missing.rows.contains(where:{$0.active}),"Unknown bells leave real rows, no active")
        let diff=data(day(0,now,changes:[.init(number:1,type:"removed")]))
        let normal=JournalContent.make(.schedule,diff,now:now,options:stay,safe:false)
        let locked=JournalContent.make(.schedule,diff,now:now,options:stay,safe:true)
        check(normal.changesLink=="changes/"+today && normal.changeCount==1 && locked.changesLink==nil,"Removal / lock-safe")
        for count in [0,2] {
            let p=JournalBoardData.Personal(asOfDate:nil,tasks:.init(count:0,totalCount:count,items:[],dueDays:nil,overdue:nil),grades:nil,absences:nil)
            check(JournalContent.make(.tasks,data(day(0,now),personal:p),now:now,options:stay,safe:false).title==(count==0 ? "Нет заданий":"Всё сделано"),"None vs completed")
        }
        let personal=JournalBoardData.Personal(asOfDate:nil,tasks:nil,grades:nil,absences:.init(monthHours:1,monthLimit:2,semesterHours:1,semesterLimit:2,month:"2026-12",semesterStart:"2026-09-01",semesterEnd:"2027-01-31",latest:[]))
        let edge=at(1470) // Minsk 2027-01-01 00:30, Los Angeles 2026-12-31 13:30.
        check(JournalContent.deviceMonth(edge) == "2026-12" && JournalContent.dayID(edge)==tomorrow,"Personal vs college timezone")
        let absences=JournalContent.make(.absences,data(day(0,now),personal:personal),now:edge,options:stay,safe:false)
        check(absences.reading=="1" && absences.unit=="час" && absences.link=="absences","Los Angeles personal month retained with its exact visible count and destination")
        let post=JournalContent.make(.schedule,data(day(1,at(530))),now:at(530),options:.init(),safe:false)
        check(post.link=="schedule/"+tomorrow && post.title != "Выходной","Unknown tomorrow / new year")
        // A 2h justified row and a 2h unexcused row must not both look
        // like they consume the 2h monthly limit. Unknown reason is explicit.
        let mixed=JournalBoardData.Personal(asOfDate:nil,tasks:nil,grades:nil,
            absences:.init(monthHours:2,monthLimit:10,semesterHours:2,semesterLimit:72,month:"2026-12",
                semesterStart:"2026-09-01",semesterEnd:"2027-01-31",latest:[
                    .init(date:today,hours:2,subject:"Уважительная",excused:true),
                    .init(date:today,hours:2,subject:"Неуважительная",excused:false),
                    .init(date:today,hours:1,subject:"Без причины")]))
        let limits=JournalContent.make(.absences,data(day(1,now),personal:mixed),now:edge,options:stay,safe:false)
        check(limits.reading=="2" && limits.eyebrow=="Неуважительные пропуски","Only unexcused total")
        check(limits.rows.map{$0.label.components(separatedBy:"\n").last ?? ""}==["уваж.","неуваж.","не указ."],"Each row reason")
        let emptyData=data(day(1,now),personal:mixed)
        for k in [JournalBoard.tasks,.grades] {
            let item=JournalContent.make(k,emptyData,now:now,options:stay,safe:false)
            check(item.title=="Нет данных" && item.rows.isEmpty && item.reading.isEmpty,"No fallback to schedule about a different widget")
        }
        let denied=JournalBoardData(schema:2,epoch:1,scope:"home",studyDate:today,weekStart:"2026-12-28",
            validUntilMs:at(2880),days:[today:day(1,now)],personal:mixed,personalAllowed:false,roomsAllowed:false)
        let hidden=JournalContent.make(.absences,denied,now:now,options:stay,safe:false)
        check(hidden.title=="Данные скрыты" && hidden.rows.isEmpty,"Explicit false cap wins over supplied private records")
        let roomDenied=JournalContent.make(.now,denied,now:now,options:stay,safe:false)
        check(roomDenied.activeRoom==nil && roomDenied.rows.allSatisfy{$0.auxiliary==nil},"Device room cap wins over malformed stored rooms")
        let roomAllowed=JournalContent.make(.now,data(day(1,now)),now:now,options:stay,safe:false)
        check(roomAllowed.activeRoom=="Каб. 1","Active compact room when authorized")
        let hideRoom=JournalContent.make(.now,data(day(1,now)),now:now,options:.init(rooms:false),safe:false)
        check(hideRoom.activeRoom==nil && hideRoom.rows.allSatisfy{$0.auxiliary==nil},"Instance rooms toggle wins")
        let malformedLock=JournalBoardData(schema:2,epoch:1,scope:"lock",studyDate:today,weekStart:"2026-12-28",
            validUntilMs:at(2880),days:[today:day(1,now)],personal:mixed,personalAllowed:true,roomsAllowed:true)
        for k in [JournalBoard.tasks,.grades,.absences] {
            let item=JournalContent.make(k,malformedLock,now:now,options:stay,safe:true)
            check(item.title=="Данные скрыты" && item.reading.isEmpty && item.rows.isEmpty,"Lock hides malformed private content")
        }
        for k in [JournalBoard.now,.schedule,.actions] {
            let item=JournalContent.make(k,malformedLock,now:now,options:stay,safe:true)
            check(!item.title.contains("Предмет") && !item.hint.contains("Предмет") && item.activeRoom==nil &&
                  item.rows.allSatisfy{!$0.detail.contains("Предмет") && $0.auxiliary==nil},"Lock hides malformed subject / room")
        }
        for k in [JournalBoard.actions,.week] {
            let fresh=JournalContent.make(k,data(day(1,now-19*60_000)),now:now,options:stay,safe:false)
            let stale=JournalContent.make(k,data(day(1,now-20*60_000)),now:now,options:stay,safe:false)
            check(!fresh.eyebrow.hasSuffix(" · Из кэша") && stale.eyebrow.hasSuffix(" · Из кэша"),"Per-kind cache threshold")
            if k == .actions {check(stale.eyebrow=="По расписанию · Из кэша","No false live action on stale timetable")}
        }
        let after=at(540), scheduled=day(1,now)
        let dayOff=JournalBoardData.Day(startMs:at(1440),endMs:at(2880),status:.empty,verifiedAtMs:now,timingValid:false,slots:[],changes:nil)
        let twoDays=JournalBoardData(schema:2,epoch:1,scope:"home",studyDate:today,weekStart:"2026-12-28",
            validUntilMs:at(2880),days:[today:scheduled,tomorrow:dayOff],personal:nil,personalAllowed:true,roomsAllowed:true)
        for k in [JournalBoard.now,.schedule] {
            let yes=JournalContent.make(k,twoDays,now:after,options:.init(showTomorrow:true),safe:false)
            let no=JournalContent.make(k,twoDays,now:after,options:.init(showTomorrow:false),safe:false)
            check(yes.link=="schedule/"+tomorrow && yes.title=="Выходной" && yes.reading.isEmpty,"After class targets actual tomorrow")
            check(no.title != "Выходной" && no.link != yes.link,"Opt out of tomorrow keeps today")
        }
        let withOkr=JournalBoardData.Personal(asOfDate:nil,tasks:nil,grades:.init(count:1,average:6,latest:[.init(subject:"Предмет",value:6,date:today,kind:"ОКР")],trend:nil,goals:nil),absences:nil)
        let okr=JournalContent.make(.grades,data(day(1,now),personal:withOkr),now:now,options:stay,safe:false)
        check(okr.rows.first?.label=="6 · ОКР","OKR remains recognizable in recent marks")
        let malformed=["schedule/2019-12-31","schedule/2100-01-02","schedule/2027-02-29","trackNow","addTask","changes/2026-12-31?x=y"]
        for route in malformed {check(URL(string:"journal-study://open/"+route).flatMap(JournalWidgetRoute.token)==nil,route)}
        print("PASS \(count) independent real Swift content assertions across all 128 attendance masks, inner break/lunch, midnight, partial bells, disappeared final pair, no tasks vs done, privacy, personal timezone and exact date URLs.")
    }
}
