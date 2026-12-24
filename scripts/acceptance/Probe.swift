import Foundation
import UIKit
import SwiftUI
import WidgetKit

// ImageRenderer renders the actual production WidgetFace in a simulator. It is
// NOT a SpringBoard widget gallery, Lock Screen, or live ActivityKit session.
@main
struct JournalProbeApp: App {
    @State private var started=false
    var body: some Scene {
        WindowGroup { Text("Journal · тест виджетов").task { await runSession() } }
    }
    @MainActor private func runSession() async {
        guard !started else { return }
        started=true
        let phases=ProbePhase.sequence(ProcessInfo.processInfo.arguments)
        // The showcase is committed first. A failed/interrupted showcase may
        // never start a full render, and no new simulator launch is required.
        for phase in phases {
            guard !Task.isCancelled,await render(phase) else {return}
        }
    }
    @MainActor private func render(_ phase:ProbePhase) async -> Bool {
        let showcase=phase == .showcase
        let fm=FileManager.default
        let docs=fm.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent(phase.rawValue)
        do {
            if fm.fileExists(atPath:docs.path), !(try fm.contentsOfDirectory(atPath:docs.path)).isEmpty {
                throw Failure(why:"stale native probe phase: "+phase.rawValue)
            }
            try fm.createDirectory(at:docs,withIntermediateDirectories:true)
            try Data("decoding fixture".utf8).write(to:docs.appendingPathComponent("progress.txt"),options:.atomic)
            let input=try Data(contentsOf:Bundle.main.url(forResource:"journal-widget-probe",withExtension:"json")!)
            let data=try JSONDecoder().decode(Suite.self,from:input)
            let device=UIDevice.current.userInterfaceIdiom == .pad ? "iPad":"iPhone"
            guard let all=data.plans[device] else {throw Failure(why:"missing device plan: "+device)}
            let plan=showcase ? all.filter{$0.id==$0.kind+"-medium-dark"}:all
            guard !plan.isEmpty,Set(plan.map(\.id)).count==plan.count else {throw Failure(why:"empty or duplicate native phase plan")}
            if showcase {
                guard plan.count==JournalBoard.allCases.count,
                      Set(plan.map(\.kind))==Set(JournalBoard.allCases.map(\.rawValue)) else {
                    throw Failure(why:"showcase must contain all seven genuine boards")
                }
            }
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
                try Task.checkCancellation()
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
                // Match the exact card projection used by the face, including
                // StandBy and concealed surfaces (never inspect private home
                // content to decide what an accessory ought to display).
                let shown=(c.locked || opt.hidePersonal) ? entry.safeCard:entry.card
                let actualMeaning=try meaningProof(c.expectedMeaning,card:shown,stats:entry.stats,id:c.id)
                let actualDeviceDate=c.expectedDeviceDate.map{_ in JournalContent.deviceDate(WidgetRefreshCore.ms(date))}
                if let expected=c.expectedDeviceDate,actualDeviceDate != expected {
                    throw Failure(why:"wrong simulator local date "+c.id+": "+(actualDeviceDate ?? "<absent>")+"; expected "+expected)
                }
                let inlineProof=try inlineCopyProof(shown,board:board,family:c.family,id:c.id)
                let rendering:WidgetRenderingMode = c.mode=="vibrant" ? .vibrant : c.mode=="accented" ? .accented:.fullColor
                let scale:DynamicTypeSize=c.textScale=="maximum" ? .accessibility5:c.textScale=="large" ? .accessibility1:.large
                let picture=JournalWidgetProbeView(entry:entry,family:family,mode:rendering,showsBackground:!c.locked)
                    .frame(width:CGFloat(c.width),height:CGFloat(c.height))
                    .environment(\.colorScheme,c.theme=="dark" ? .dark:.light)
                    .environment(\.dynamicTypeSize,scale)
                let name=c.id+".png"
                let renderer=ImageRenderer(content:picture); renderer.scale=2
                // Read the production Layout's actual placement ledger for
                // precisely this render, not proposed sizes or guessed OCR.
                JournalRegionAudit.shared.reset()
                guard let image=renderer.uiImage,let png=image.pngData(),
                      Int(image.size.width.rounded())==c.width,Int(image.size.height.rounded())==c.height else {throw Failure(why:"invalid render "+c.id)}
                let measured=JournalRegionAudit.shared.snapshot()
                // Preserve the actual failing PNG for diagnostics, while
                // deliberately refusing a successful row/done receipt.
                try png.write(to:docs.appendingPathComponent(name),options:.atomic)
                let layoutProof=try validateLayout(c,card:shown,count:measured.count,roles:measured.roles,violations:measured.violations)
                results.append(ResultLine(id:c.id,kind:c.kind,png:name,
                    width:c.width,height:c.height,renderer:"SwiftUI-ImageRenderer",family:c.family,locked:c.locked,
                    actualReading:c.expectedReading == nil ? nil:entry.card.reading,
                    actualCache:c.expectedCache == nil ? nil:entry.card.eyebrow.hasSuffix(" · Из кэша"),
                    actualMeaning:actualMeaning,actualDeviceDate:actualDeviceDate,
                    layoutProof:layoutProof,inlineProof:inlineProof))
                }
                if showcase || ix%8==0 {
                    try JSONEncoder().encode(results).write(to:docs.appendingPathComponent("rows.json"),options:.atomic)
                    await Task.yield()
                }
            }
            try Task.checkCancellation()
            guard results.count==plan.count,Set(results.map(\.id))==Set(plan.map(\.id)) else {
                throw Failure(why:"incomplete native phase results")
            }
            try JSONEncoder().encode(results).write(to:docs.appendingPathComponent("rows.json"),options:.atomic)
            try Data("ok\n".utf8).write(to:docs.appendingPathComponent("done.txt"),options:.atomic)
            return true
        } catch {
            try? Data(String(describing:error).utf8).write(to:docs.appendingPathComponent("failed.txt"),options:.atomic)
            return false
        }
    }
}
private enum ProbePhase:String {
    case showcase,full
    static func sequence(_ arguments:[String])->[Self] {
        let requests=arguments.filter{$0.hasPrefix("--journal-proof=")}
        guard requests.count==1 else {return []}
        switch requests[0] {
        case "--journal-proof=combined":return [.showcase,.full]
        case "--journal-proof=showcase":return [.showcase]
        case "--journal-proof=full":return [.full]
        default:return []
        }
    }
}
private struct Failure:Error {let why:String}
private struct NativeLayoutProof:Codable {
    let count:Int, roles:[String], violations:[String]
    let required:Bool, modelHasReading:Bool, modelHasHint:Bool, modelHasRail:Bool, modelHasRows:Bool
}
private struct NativeInlineProof:Codable {
    let actual:String, reading:String, unit:String, title:String
}
private func meaningProof(_ expected:[String:String]?,card:JournalCardModel,stats:[JournalLine],id:String)throws->[String:String]? {
    guard let expected else {return nil}
    var model=["title":card.title,"reading":card.reading,"unit":card.unit,"hint":card.hint,"eyebrow":card.eyebrow,
               "rowCount":String(card.rows.count),"statsCount":String(stats.count)]
    for (i,row) in card.rows.enumerated() {
        model["row"+String(i)]=[row.label,row.detail,row.auxiliary ?? ""].filter{!$0.isEmpty}.joined(separator:" | ")
    }
    var actual=[String:String]()
    for (key,value) in expected {
        guard let found=model[key],found==value else {
            throw Failure(why:"wrong production meaning "+id+" "+key+": "+(model[key] ?? "<absent>")+"; expected "+value)
        }
        actual[key]=found
    }
    return actual
}
private func inlineCopyProof(_ card:JournalCardModel,board:JournalBoard,family:String,id:String)throws->NativeInlineProof? {
    guard family=="inline" else {return nil}
    // An independent expected expression catches accidental duplicate reading
    // suffixes in schedule/actions, and never reconstructs a hidden subject.
    let expected:String
    if !card.reading.isEmpty {
        expected=board == .actions ? "Пара № "+card.reading:
            [card.reading,card.unit].filter{!$0.isEmpty}.joined(separator:" ")
    } else {expected=card.title}
    let actual=JournalInlineCopy.make(card,board)
    guard !expected.isEmpty,actual==expected else {throw Failure(why:"incorrect native inline copy "+id+": "+actual+"; expected "+expected)}
    return NativeInlineProof(actual:actual,reading:card.reading,unit:card.unit,title:card.title)
}
private func validateLayout(_ c:Suite.Case,card:JournalCardModel,count:Int,roles:[String],violations:[String])throws->NativeLayoutProof {
    guard let required=c.requiresLayoutAudit,required == (c.family != "inline") else {
        throw Failure(why:"missing or incomplete native layout coverage contract "+c.id)
    }
    let names=Set(roles), accessory=c.family=="circle" || c.family=="rect"
    let hasReading = !card.reading.isEmpty, hasHint = !card.hint.isEmpty
    let hasRail = (c.kind=="now" || c.kind=="schedule") && !card.segments.isEmpty
    let hasRows = !card.rows.isEmpty
    var requiredRoles=Set<String>()
    if required {
        requiredRoles.insert(accessory ? "accessoryPrimary":"head")
        if !accessory {requiredRoles.insert("viewport")}
        if c.family=="rect" {requiredRoles.insert("accessoryContext")}
        if !accessory && hasReading && c.kind != "actions" {requiredRoles.insert("reading")}
        if c.textScale=="normal" && ["medium","large","xlPortrait","xlPad"].contains(c.family) && hasRail {
            requiredRoles.insert("rail")
        }
        if c.textScale=="normal" && !accessory {
            if hasReading && ["medium","large","xlPortrait","xlPad"].contains(c.family) {
                requiredRoles.insert("metricValue")
            }
            if hasHint {requiredRoles.insert("hint")}
        }
    }
    let missing=requiredRoles.subtracting(names).sorted()
    let needsActions=required && !accessory && c.kind=="actions" && ["medium","large","xlPortrait","xlPad"].contains(c.family) && hasRows
    let actualActions=names.contains("actions") || names.contains { $0.hasPrefix("row-") }
    guard count>=names.count,(count==0)==names.isEmpty,(!required || count>0),
          missing.isEmpty,violations.isEmpty,(!needsActions || actualActions) else {
        throw Failure(why:"invalid native region layout \(c.id): placements=\(count); roles=\(names.sorted().joined(separator:",")); missing=\(missing.joined(separator:",")); violations=\(violations.joined(separator:" | ")); actions=\(actualActions)")
    }
    return NativeLayoutProof(count:count,roles:names.sorted(),violations:violations,required:required,
                             modelHasReading:hasReading,modelHasHint:hasHint,modelHasRail:hasRail,modelHasRows:hasRows)
}
private struct ResultLine:Codable {
    let id,kind,png:String;let width,height:Int;let renderer,family:String;let locked:Bool
    let actualReading:String?, actualCache:Bool?
    let actualMeaning:[String:String]?, actualDeviceDate:String?
    let layoutProof:NativeLayoutProof, inlineProof:NativeInlineProof?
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
        let expectedMeaning:[String:String]?, expectedDeviceDate:String?, requiresLayoutAudit:Bool?
        enum CodingKeys:String,CodingKey {case id,kind,family,theme,textScale,mode,minute,width,height,options,locked,expectedReading,expectedCache,expectedMeaning,expectedDeviceDate,requiresLayoutAudit;case caseName="case"}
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
