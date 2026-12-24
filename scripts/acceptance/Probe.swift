import Foundation
import UIKit
import SwiftUI
import WidgetKit

// ImageRenderer renders the actual production WidgetFace in a simulator. It is
// NOT a SpringBoard widget gallery, Lock Screen, or live ActivityKit session.
@main
struct JournalProbeApp: App {
    var body: some Scene { WindowGroup { Text("Journal · тест виджетов").task { await render() } } }
    @MainActor private func render() async {
        let showcase=ProcessInfo.processInfo.arguments.contains("--journal-proof=showcase")
        let docs=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent(showcase ? "showcase":"full")
        do {
            try FileManager.default.createDirectory(at:docs,withIntermediateDirectories:true)
            try Data("decoding fixture".utf8).write(to:docs.appendingPathComponent("progress.txt"),options:.atomic)
            let input=try Data(contentsOf:Bundle.main.url(forResource:"journal-widget-probe",withExtension:"json")!)
            let data=try JSONDecoder().decode(Suite.self,from:input)
            let device=UIDevice.current.userInterfaceIdiom == .pad ? "iPad":"iPhone"
            let all=data.plans[device]!
            let plan=showcase ? all.filter{$0.id==$0.kind+"-medium-dark"}:all
            for test in data.railCases {
                guard let day=data.railDays[test.signature] else {throw Failure(why:"missing day "+test.id)}
                let parts=JournalDaySegment.make(day),time=day.startMs+Int64(test.minute)*60000
                let actual=JournalDaySegment.geometry(parts,width:test.width,at:time)
                guard parts.count==test.parts.count && actual.widths.count==parts.count else {throw Failure(why:"rail count "+test.id)}
                var x=0.0
                for i in parts.indices {
                    let p=parts[i], g=test.parts[i]
                    let id=p.number.map{"node-\($0)"} ?? "pause-\((p.start-day.startMs)/60000)-\((p.end-day.startMs)/60000)"
                    guard id==g.id,abs(x-g.x)<=0.6,abs(actual.widths[i]-g.w)<=0.6,
                          (actual.active == i)==g.selected else {throw Failure(why:"rail geometry "+test.id+" "+g.id)}
                    x+=actual.widths[i]+actual.gap
                }
            }
            try Data(String(data.railCases.count).utf8).write(to:docs.appendingPathComponent("daybar.txt"))

            var results=[ResultLine]()
            for (ix,c) in plan.enumerated() {
                try Data("\(ix+1)/\(plan.count) \(c.id)".utf8).write(to:docs.appendingPathComponent("progress.txt"),options:.atomic)
                try autoreleasepool {
                let set=data.sets[c.caseName]!
                guard let day=set.home.days[data.studyDate],let board=JournalBoard(rawValue:c.kind) else {throw Failure(why:"invalid fixture")}
                let date=Date(timeIntervalSince1970:Double(day.startMs+Int64(c.minute)*60000)/1000)
                guard let family=familyFor(c.family) else {throw Failure(why:"unsupported family on this required runner: "+c.family)}
                let opt=JournalBoardOptions(color:c.options.color=="native" ? .dark : JournalAppearance(rawValue:c.options.color)!,
                    illustrations:c.options.illustration,rooms:c.options.rooms,times:c.options.showTimes,
                    statistics:c.options.bottomStats,hidePersonal:c.options.hidePersonal,
                    includePauses:c.options.countBreaks,showTomorrow:c.options.tomorrowAfter)
                let safeOnly=(c.locked && c.family != "standby") || opt.hidePersonal
                let entry=JournalWidgetEntry.projected(date:date,kind:board,options:opt,home:safeOnly ? nil:set.home,lock:set.lock,canRefresh:!safeOnly)
                if let expected=c.expectedReading,entry.card.reading != expected {
                    throw Failure(why:"wrong production countdown "+c.id+": "+entry.card.reading+"; expected "+expected)
                }
                if let cached=c.expectedCache,entry.card.eyebrow.hasSuffix(" · Из кэша") != cached {
                    throw Failure(why:"wrong production cache state "+c.id+": "+entry.card.eyebrow)
                }
                let rendering:WidgetRenderingMode = c.mode=="vibrant" ? .vibrant : c.mode=="accented" ? .accented:.fullColor
                let scale:DynamicTypeSize=c.textScale=="maximum" ? .accessibility5:c.textScale=="large" ? .accessibility1:.large
                let picture=JournalWidgetProbeView(entry:entry,family:family,mode:rendering,showsBackground:!c.locked)
                    .frame(width:CGFloat(c.width),height:CGFloat(c.height))
                    .environment(\.colorScheme,c.theme=="dark" ? .dark:.light)
                    .environment(\.dynamicTypeSize,scale)
                let name=c.id+".png"
                let renderer=ImageRenderer(content:picture); renderer.scale=2
                guard let image=renderer.uiImage,let png=image.pngData(),
                      Int(image.size.width.rounded())==c.width,Int(image.size.height.rounded())==c.height else {throw Failure(why:"invalid render "+c.id)}
                try png.write(to:docs.appendingPathComponent(name),options:.atomic);results.append(ResultLine(id:c.id,kind:c.kind,png:name,
                    width:c.width,height:c.height,renderer:"SwiftUI-ImageRenderer",family:c.family,locked:c.locked,
                    actualReading:c.expectedReading == nil ? nil:entry.card.reading,
                    actualCache:c.expectedCache == nil ? nil:entry.card.eyebrow.hasSuffix(" · Из кэша")))
                }
                if showcase || ix%8==0 {
                    try JSONEncoder().encode(results).write(to:docs.appendingPathComponent("rows.json"),options:.atomic)
                    await Task.yield()
                }
            }
            try JSONEncoder().encode(results).write(to:docs.appendingPathComponent("rows.json"),options:.atomic)
            try Data("ok\n".utf8).write(to:docs.appendingPathComponent("done.txt"),options:.atomic)
        } catch {try? Data(String(describing:error).utf8).write(to:docs.appendingPathComponent("failed.txt"),options:.atomic)}
    }
}
private struct Failure:Error {let why:String}
private struct ResultLine:Codable {
    let id,kind,png:String;let width,height:Int;let renderer,family:String;let locked:Bool
    let actualReading:String?, actualCache:Bool?
}
private struct Suite:Decodable {
    let studyDate:String, sets:[String:Pair],plans:[String:[Case]]
    let railDays:[String:JournalBoardData.Day],railCases:[Rail]
    struct Rail:Decodable {
        let id,signature:String;let minute:Int,width:Double,parts:[Part]
        struct Part:Decodable {let id:String,x,w:Double,selected:Bool}
    }
    struct Pair:Decodable {let home,lock:JournalBoardData}
    struct Case:Decodable {
        let id,kind,family,caseName,theme,textScale,mode:String
        let minute,width,height:Int;let options:Options;let locked:Bool
        // Optional additions keep existing fixtures and the Android contract unchanged.
        let expectedReading:String?, expectedCache:Bool?
        enum CodingKeys:String,CodingKey {case id,kind,family,theme,textScale,mode,minute,width,height,options,locked,expectedReading,expectedCache;case caseName="case"}
    }
    struct Options:Decodable {let color:String;let illustration,rooms,showTimes,bottomStats,hidePersonal,countBreaks,tomorrowAfter:Bool}
}
private func familyFor(_ name:String)->WidgetFamily? {
    switch name {case "small","standby":return .systemSmall;case "medium":return .systemMedium;case "large":return .systemLarge
    case "xlPad":return .systemExtraLarge;case "circle":return .accessoryCircular;case "rect":return .accessoryRectangular;case "inline":return .accessoryInline
    case "xlPortrait":
        #if JOURNAL_IOS27_SDK || compiler(>=6.4)
        if #available(iOS 27,*) { return .systemExtraLargePortrait }
        #endif
        return nil
    default:return nil}
}
