import Foundation

/// Snapshot-time equivalent of Flutter DayBar. Partial bells do not imply
/// a completed day or a made-up gap. No repeating timer or separate bar.
struct JournalDaySegment: Equatable {
    let start, end: Int64
    let number: Int?
    let label: String
    var recessStart, recessEnd: Int64?
    var minutes: Double { Double(end-start)/60000 }
    func covers(_ ms: Int64) -> Bool { start <= ms && ms < end }

    static func make(_ day: JournalBoardData.Day) -> [Self] {
        guard day.status == .scheduled, day.timingValid, !day.slots.isEmpty,
              day.slots.count <= 7, Set(day.slots.map(\.number)).count == day.slots.count else { return [] }
        let sorted = day.slots.sorted { ($0.startMs ?? .max)<($1.startMs ?? .max) }
        guard sorted.allSatisfy({ s in
            guard (1...7).contains(s.number), let a=s.startMs, let b=s.endMs else { return false }
            return a>=day.startMs && b<=day.endMs && a<b
        }) else { return [] }
        var result=[Self](), previous: JournalBoardData.Slot?
        for s in sorted {
            guard let a=s.startMs, let b=s.endMs else { return [] }
            if let p=previous, let e=p.endMs, e<a {
                // In incomplete schedules precise profile gaps take precedence;
                // pair numbers are used only when there is a known hole.
                let label = s.gapBefore == .window ? "Окно" : s.gapBefore == .lunch ? "Обед" : "Перерыв"
                result.append(Self(start:e,end:a,number:nil,label:label))
            }
            var part=Self(start:a,end:b,number:s.number,label:"Пара \(s.number)")
            if let x=s.breakStartMs, let y=s.breakEndMs, a<x, x<y, y<b,
               !sorted.contains(where: { $0.number != s.number && ($0.startMs ?? .max)<y && ($0.endMs ?? .min)>x }) {
                part.recessStart=x; part.recessEnd=y
            }
            result.append(part)
            if (previous?.endMs ?? .min)<b { previous=s }
        }
        return result
    }

    /// The arithmetic and minimum/donor weights mirror _bounds and
    /// _focusedWidths in lib/ui/home/day_bar.dart. No index is fabricated.
    static func geometry(_ p:[Self], width:Double, at:Int64) -> (gap:Double,widths:[Double],active:Int?) {
        guard width.isFinite, width>0, !p.isEmpty else { return (0,[],nil) }
        let lessons=p.filter{$0.number != nil}.count
        guard lessons>0 else { return (0,[],nil) }
        let n=p.count, gap=min(3,width/(Double(n)*9)), available=width-gap*Double(n-1)
        let pauses=p.map{ $0.number == nil ? min(25,max(9,7+0.48*$0.minutes)) : 0 }
        let wanted=pauses.reduce(0,+), budget=min(wanted,max(available*0.12,available-Double(lessons)*48))
        let usable=available-budget, minimum=min(48,usable/Double(lessons))
        let flex=max(0,usable-minimum*Double(lessons))
        let weights=p.map{$0.number == nil ? 0 : min(120,max(12,$0.minutes))}, sum=weights.reduce(0,+)
        var widths=p.indices.map { i in p[i].number == nil ? pauses[i]*budget/max(wanted,1) : minimum+flex*weights[i]/max(sum,1) }
        if n>0 { widths[n-1] += available-widths.reduce(0,+) }
        let active=p.firstIndex{$0.covers(at)}
        if let a=active, n>1 {
            let floors=p.indices.map { i -> Double in let w=widths[i]; return p[i].number==nil ? min(7,w*0.80) : w>=48 ? 48 : min(w,max(24,w*0.84)) }
            var need=p[a].number==nil ? min(12,widths[a]*0.58):min(30,widths[a]*0.24)
            for _ in 0..<n where need>0.001 {
                let w=p.indices.map { i in i == a || widths[i]-floors[i]<0.001 ? 0.0:1.0/pow(Double(abs(i-a)),1.45) }, total=w.reduce(0,+)
                if total==0 {break}
                var took=0.0
                for i in p.indices where w[i]>0 { let d=min(widths[i]-floors[i],need*w[i]/total);widths[i]-=d;took+=d }
                widths[a]+=took;need-=took
            }
        }
        return (gap,widths,active)
    }
}
