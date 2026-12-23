import Foundation

@main
struct WidgetV2Tests {
    static func main() throws {
        let args=Array(CommandLine.arguments.dropFirst())
        let homeURL=URL(fileURLWithPath:args[0]),lockURL=URL(fileURLWithPath:args[1])
        let home=try Data(contentsOf:homeURL), lock=try Data(contentsOf:lockURL)
        let h=try JSONDecoder().decode(JournalBoardData.self,from:home),l=try JSONDecoder().decode(JournalBoardData.self,from:lock)
        let day=h.days[h.studyDate]!, n=day.slots[0].startMs!+5*60_000
        precondition(Set(JournalBoard.allCases.map(\.kind)).count==7 && JournalBoard.allCases.allSatisfy{$0.kind.hasPrefix("Journal.v2.")})
        for kind in JournalBoard.allCases {
            let normal=JournalContent.make(kind,h,now:n,options:.init(),safe:false)
            let privateCard=JournalContent.make(kind,l,now:n,options:.init(),safe:true)
            precondition(!normal.title.isEmpty && !privateCard.title.isEmpty && normal.link != "" && JournalWidgetRoute.url(normal.link) != nil)
            if [.grades,.absences,.tasks].contains(kind) {precondition(privateCard.title=="Данные скрыты" && privateCard.rows.isEmpty)}
            precondition(!privateCard.sensitive && !privateCard.rows.contains{$0.detail.contains("Б-215")})
        }
        // Independent expected endings repeated across complete hundreds.
        let table=["пар","пара","пары","пары","пары","пар","пар","пар","пар","пар"]
        for n in 0...212 {
            let ideal=(11...14).contains(n%100) ? "пар":table[n%10]
            precondition(JournalRussian.plural(n,"пара","пары","пар")==ideal &&
                         JournalRussian.plural(-n,"пара","пары","пар")==ideal)
            for forms in [("день","дня","дней"),("отметка","отметки","отметок"),
                ("час","часа","часов"),("минута","минуты","минут"),("пропуск","пропуска","пропусков"),
                ("задание","задания","заданий"),("изменение","изменения","изменений")] {
                let noun=ideal=="пар" ? forms.2:ideal=="пара" ? forms.0:forms.1
                precondition(JournalRussian.count(n,forms.0,forms.1,forms.2)=="\(n) "+noun)
            }
        }
        precondition(JournalRussian.duration(121)=="2 часа 1 минута" &&
                     JournalRussian.duration(112)=="1 час 52 минуты" && JournalRussian.duration(0)=="0 минут")
        let currentAction=JournalContent.make(.actions,h,now:n,options:.init(),safe:false)
        precondition(currentAction.badge=="1" && currentAction.unit=="номер пары" && currentAction.rows.map(\.link)==["addGrade","addAbsence","addMark"])
        let privateAction=JournalContent.make(.actions,l,now:n,options:.init(),safe:true)
        precondition(privateAction.title=="Пара № 1" && !privateAction.sensitive)
        let grades=JournalContent.make(.grades,h,now:n,options:.init(),safe:false)
        precondition(grades.gradeFraction==0.75 && grades.hint=="3 отметки")
        let week=JournalContent.make(.week,h,now:n,options:.init(),safe:false)
        precondition(week.rows.contains{$0.detail=="3 пары"} || week.rows.contains{$0.detail=="4 пары"} ||
                     week.rows.contains{$0.detail=="2 пары"} || week.rows.contains{$0.detail=="1 пара"})
        let expired=JournalContent.make(.now,h,now:h.validUntilMs,options:.init(),safe:false)
        precondition(expired.reading.isEmpty && expired.segments.isEmpty && expired.title=="Обновите данные")
        func variant(_ mutate:(inout [String:Any])->Void) throws -> JournalBoardData {
            var object=try JSONSerialization.jsonObject(with:home) as! [String:Any];mutate(&object)
            return try JSONDecoder().decode(JournalBoardData.self,from:JSONSerialization.data(withJSONObject:object))
        }
        let uncertain=try variant {object in
            var days=object["days"] as! [String:Any];var day=days[h.studyDate] as! [String:Any]
            day["timingValid"]=false;days[h.studyDate]=day;object["days"]=days
        }
        let unsure=JournalContent.make(.now,uncertain,now:n,options:.init(),safe:false)
        precondition(unsure.reading.isEmpty && unsure.title=="Нет времени звонков" && !unsure.rows.contains(where:\.active))
        let recess=JournalContent.make(.now,h,now:day.slots[0].breakStartMs!+1_000,options:.init(),safe:false)
        precondition(recess.eyebrow.hasPrefix("Перерыв") && !recess.eyebrow.contains("Идёт"))
        let breaking=JournalContent.make(.schedule,h,now:day.slots[0].breakStartMs!+1_000,options:.init(),safe:false)
        precondition(!breaking.rows.contains(where:\.active))
        let teaching=JournalContent.make(.schedule,h,now:day.slots[0].breakEndMs!,options:.init(),safe:false)
        precondition(teaching.rows.first?.active==true)
        let removed=try variant { object in
            var days=object["days"] as! [String:Any];var day=days[h.studyDate] as! [String:Any]
            day["status"]="empty";day["slots"]=[];day["changes"]=[["number":1,"type":"removed"]]
            days[h.studyDate]=day;object["days"]=days
        }
        let empty=JournalContent.make(.schedule,removed,now:n,options:.init(),safe:false)
        precondition(empty.title=="Выходной" && empty.changesLink=="changes/"+h.studyDate && empty.changeCount==1)
        let noTasks=try variant { object in
            var p=object["personal"] as! [String:Any];p["tasks"]=["count":0,"totalCount":0,"items":[]];object["personal"]=p
        }
        precondition(JournalContent.make(.tasks,noTasks,now:n,options:.init(),safe:false).title=="Нет заданий")
        let high=JournalContent.make(.now,h,now:n,options:.init(includePauses:false),safe:false)
        precondition(high.unit=="ч:мин" && high.reading=="1:35")
        let beforePause=JournalContent.make(.now,h,now:n,options:.init(),safe:false)
        precondition(beforePause.unit=="мин" && beforePause.reading=="40")
        var dirty=try JSONSerialization.jsonObject(with:lock) as! [String:Any]
        var days=dirty["days"] as! [String:Any], polluted=days[h.studyDate] as! [String:Any]
        var slots=polluted["slots"] as! [[String:Any]]
        slots[0]["room"]="SECRET-ROOM";slots[0]["entries"]=[["subject":"SECRET-SUBJECT"]]
        polluted["slots"]=slots;polluted["reason"]="SECRET-FREE-TEXT";days[h.studyDate]=polluted;dirty["days"]=days
        dirty["personal"]=["tasks":["SECRET-TASK"]]
        let bytes=try JSONSerialization.data(withJSONObject:dirty)
        let safe=try JournalWidgetBoundary.safeObject(home:home,lock:bytes,expectedEpoch:h.epoch)
        let encoded=String(decoding:try JSONSerialization.data(withJSONObject:safe),as:UTF8.self)
        precondition(!encoded.contains("SECRET-") && !encoded.contains("personal") && !encoded.contains("entries"))
        precondition((try? JournalWidgetBoundary.safeObject(home:home,lock:home,expectedEpoch:h.epoch)) == nil)
        precondition((try? JournalWidgetBoundary.safeObject(home:home,lock:lock,expectedEpoch:h.epoch+1)) == nil)
        for token in ["now","addGrade","addAbsence","addMark","week/2028-02-29","schedule/2026-12-24","changes/2027-01-03"] {
            precondition(JournalWidgetRoute.url(token).flatMap(JournalWidgetRoute.token)==token)
        }
        for u in ["journal-study://open/schedule%2F2026-12-23","journal-study://open/schedule/2027-02-29",
                  "journal-study://open/now?room=secret","journal-study://open/schedule//2026-12-23","http://open/now","journal-study://open/trackNow","journal-study://open/addTask","journal-study://open/schedule/1900-06-07"] {
            precondition(JournalWidgetRoute.token(URL(string:u)!)==nil)
        }
        let base=day.startMs,b=day.endMs
        func slot(_ i:Int)->JournalBoardData.Slot { .init(number:i+1,startMs:base+Int64(i*100)*60_000,endMs:base+Int64(i*100+80)*60_000,
            breakStartMs:nil,breakEndMs:nil,lunchInside:nil,lunchAfter:nil,changed:nil,gapBefore:i==0 ? nil:.break,entries:nil) }
        var permutations=0
        for count in 0...7 {
            let d=JournalBoardData.Day(startMs:base,endMs:b,status:.scheduled,verifiedAtMs:nil,timingValid:true,slots:(0..<count).map(slot),changes:nil)
            let segments=JournalDaySegment.make(d)
            for width in [120.0,160,304,344] {
                for step in 0..<(count*100+2) {
                    let stamp=base+Int64(step)*60_000
                    let g=JournalDaySegment.geometry(segments,width:width,at:stamp)
                    precondition(g.widths.count==segments.count && g.widths.allSatisfy{$0>0})
                    if !segments.isEmpty {precondition(abs(g.widths.reduce(0,+)+g.gap*Double(g.widths.count-1)-width)<0.00001)}
                    precondition(g.active==segments.firstIndex{$0.covers(stamp)})
                    permutations+=1
                }
            }
        }
        let timeline=JournalTimelineMoments.forWidget(.now,data:h,now:n,minuteTicks:true)
        precondition(timeline.first==n && timeline == Array(Set(timeline)).sorted())
        precondition(timeline.contains(day.slots[0].breakStartMs!) && timeline.contains(day.slots[0].breakEndMs!))
        print("PASS 7 models, 7 distinct registrations, redaction allowlist, strict route/date, 60+ unit and 0–7 lessons: \(permutations) geometries")
    }
}
