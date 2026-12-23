import Foundation

@main
struct WidgetRussianCopyProbe {
    typealias Object=[String:Any]
    static let nouns=[["пара","пары","пар"],["задание","задания","заданий"],["отметка","отметки","отметок"],
                      ["час","часа","часов"],["минута","минуты","минут"],["день","дня","дней"]]
    // Tables deliberately independent from the production modulo/teen-override implementation.
    static let one:Set<Int>=[1,21,31,41,51,61,71,81,91]
    static let few:Set<Int>=[2,3,4,22,23,24,32,33,34,42,43,44,52,53,54,62,63,64,72,73,74,82,83,84,92,93,94]
    static func word(_ n:Int,_ forms:[String])->String {
        let v=abs(n%100);return forms[one.contains(v) ? 0:few.contains(v) ? 1:2]
    }
    static func main() throws {
        var checked=0
        func check(_ good:Bool,_ what:@autoclosure ()->String){precondition(good,what());checked+=1}
        for n in 0...120 {for f in nouns {
            check(JournalRussian.plural(n,f[0],f[1],f[2])==word(n,f),"unit \(n) \(f)")
            check(JournalRussian.count(n,f[0],f[1],f[2])=="\(n) "+word(n,f),"count \(n) \(f)")
        }}
        for n in [0,1,2,3,4,5,11,12,14,21,51,60,61,62,64,65,71,111,120,121] {
            let h=n/60,m=n%60
            let expected=[h>0 ? "\(h) "+word(h,nouns[3]):"",m>0 || h==0 ? "\(m) "+word(m,nouns[4]):""].filter{!$0.isEmpty}.joined(separator:" ")
            check(JournalRussian.duration(n)==expected,"spoken duration \(n): "+JournalRussian.duration(n))
        }
        let bytes=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
        var root=try JSONSerialization.jsonObject(with:bytes) as! Object
        func load() throws -> JournalBoardData {
            try JSONDecoder().decode(JournalBoardData.self,from:JSONSerialization.data(withJSONObject:root))
        }
        var days=root["days"] as! [String:Object], personal=root["personal"] as! Object
        let date=root["studyDate"] as! String,start=(days[date]!["startMs"] as! NSNumber).int64Value,at=start+510*60000
        var tasks=personal["tasks"] as! Object, grades=personal["grades"] as! Object,absences=personal["absences"] as! Object
        for n in 0...120 {
            tasks["count"]=n;tasks["totalCount"]=n;grades["count"]=n;grades["average"]=n>0 ? 7.5:nil
            absences["monthHours"]=n;personal["tasks"]=tasks;personal["grades"]=grades;personal["absences"]=absences;root["personal"]=personal
            let input=try load(), o=JournalBoardOptions()
            let t=JournalContent.make(.tasks,input,now:at,options:o,safe:false)
            if n>0 {check(t.reading=="\(n)" && t.unit==word(n,nouns[1]),"tasks \(n) "+t.unit)}
            let g=JournalContent.make(.grades,input,now:at,options:o,safe:false)
            if n>0 {check(g.hint=="\(n) "+word(n,nouns[2]),"grades \(n) "+g.hint)}
            let a=JournalContent.make(.absences,input,now:at,options:o,safe:false)
            check(a.reading=="\(n)" && a.unit==word(n,nouns[3]),"hours \(n) "+a.unit)
        }
        for k in Array(days.keys){days[k]!["slots"]=[];days[k]!["status"]="empty"}
        for n in 1...7 {
            var slots=[Object]()
            for j in 1...n {
                let delta=Int64(j)*3_600_000, from=start+30_600_000+delta
                let entry:Object=["subject":"Предмет \(j)"]
                let item:Object=["number":j,"startMs":from,"endMs":from+3_000_000,"entries":[entry]]
                slots.append(item)
            }
            days[date]!["slots"]=slots;days[date]!["status"]="scheduled";days[date]!["timingValid"]=true;root["days"]=days
            let input=try load(),form=word(n,nouns[0]), o=JournalBoardOptions()
            let s=JournalContent.make(.schedule,input,now:at,options:o,safe:false)
            check(s.reading=="\(n)" && s.unit==form,"schedule \(n) "+s.unit)
            let w=JournalContent.make(.week,input,now:at,options:o,safe:false)
            check(w.reading=="\(n)" && w.unit==form,"week \(n) "+w.unit)
            check(w.rows.contains{ $0.link=="schedule/"+date && $0.detail.contains("\(n) "+form) },"week day \(n) \(w.rows)")
        }
        print("PASS \(checked) independent Russian unit, spoken duration and actual SwiftUI content checks.")
    }
}
