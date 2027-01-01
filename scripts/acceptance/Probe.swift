import Foundation
import UIKit
import SwiftUI
import WidgetKit
import CryptoKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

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
        #if targetEnvironment(simulator)
        // Only the disposable iPad worker requests a rendezvous. Refuse a
        // previous render before revealing this process's output location.
        let process=ProcessInfo.processInfo
        if let key=process.environment["JOURNAL_PROBE_SESSION"] {
            let fm=FileManager.default
            let docs=fm.urls(for:.documentDirectory,in:.userDomainMask)[0]
            guard UIDevice.current.userInterfaceIdiom == .pad, UUID(uuidString:key) != nil,
                  !fm.fileExists(atPath:docs.appendingPathComponent("showcase").path),
                  !fm.fileExists(atPath:docs.appendingPathComponent("full").path) else {return}
            do {
                try Data(String(process.processIdentifier).utf8)
                    .write(to:docs.appendingPathComponent("journal-"+key),options:.atomic)
            } catch {return}
        }
        #endif
        // The showcase is committed first. A failed/interrupted showcase may
        // never start a full render, and no new simulator launch is required.
        for phase in phases {
            guard !Task.isCancelled,await render(phase) else {return}
        }
    }
    @MainActor private func validateTypography() throws {
        guard let url=JournalTimerFont.resourceURL,JournalTimerFont.available else {
            throw Failure(why:"Home countdown font is not available in the native widget bundle")
        }
        let hash=SHA256.hash(data:try Data(contentsOf:url)).map{String(format:"%02x",$0)}.joined()
        guard hash=="66b32ae955f9b535a1ccf6239fa988e6fa195c7306bf26d753452a50ea1e34e6" else {
            throw Failure(why:"Native timer is not the exact Journal home font")
        }
        let font=CTFontCreateWithName(JournalTimerFont.postScriptName as CFString,32,nil)
        let chars=Array("0123456789:".utf16)
        var glyphs=[CGGlyph](repeating:0,count:chars.count)
        guard (CTFontCopyPostScriptName(font) as String)==JournalTimerFont.postScriptName,
              CTFontGetGlyphsForCharacters(font,chars,&glyphs,chars.count),
              glyphs.allSatisfy({$0 != 0}) else {
            throw Failure(why:"Native countdown font/glyph substitution")
        }

        for (kind,reading,unit,expected) in [
            (JournalBoard.now,"59","мин",true),(.now,"1:40","ч:мин",true),
            (.now,"10:00","ч:мин",true),(.now,"4","пары",false),
            (.now,"","мин",false),(.now,"≈7,50","мин",false),
            (.schedule,"3","пары",false),(.grades,"≈7,50","",false),
            (.tasks,"0","",false),(.absences,"2","часа",false),
            (.week,"4","пары",false),(.actions,"3","номер пары",false)
        ] {
            let model=JournalCardModel(eyebrow:"",title:"",reading:reading,unit:unit,hint:"",link:"")
            guard JournalTimerFont.isCountdown(model,kind)==expected else {
                throw Failure(why:"Incorrect font role for "+kind.rawValue+" "+reading+" "+unit)
            }
        }
    }
    @MainActor private func validateMotifConfiguration() throws {
        guard JournalMotif.allCases.map(\.rawValue)==["01","02","03","04","05","06","07","08","09","10","solid"],
              JournalMotif.effective(nil) == .original,
              JournalMotif.effective(nil,legacy:false) == .solid,
              JournalMotif.effective(.original,legacy:false) == .original,
              JournalMotif.effective(.solid,legacy:true) == .solid else {
            throw Failure(why:"Widget background migration or default changed")
        }
        // Verify the exact concrete generated WidgetConfigurationIntent,
        // not an unrelated settings mock. Unchanged instance identities
        // remain isolated, and a legacy off choice can explicitly select 01.
        var now=JournalNowConfiguration()
        let other=JournalNowConfiguration()
        now.illustrations=false
        now.motif=nil
        guard now.options.motif == .solid,other.options.motif == .original else {
            throw Failure(why:"Legacy widget background not preserved per instance")
        }
        for choice in JournalMotif.allCases {
            now.motif=choice
            guard now.options.motif==choice,other.options.motif == .original,
                  JournalWidgetMotif.layers(choice).isEmpty==(choice == .solid) else {
                throw Failure(why:"Native motif configuration not isolated: "+choice.rawValue)
            }
        }
        let defaults:[JournalBoardOptions] = [
            JournalScheduleConfiguration().options,JournalTasksConfiguration().options,
            JournalGradesConfiguration().options,JournalAbsencesConfiguration().options,
            JournalWeekConfiguration().options,JournalActionsConfiguration().options
        ]
        guard defaults.allSatisfy({$0.motif == .original}) else {
            throw Failure(why:"Unexpected default on a widget kind")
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
            try validateTypography()
            try validateMotifConfiguration()
            let input=try Data(contentsOf:Bundle.main.url(forResource:"journal-widget-probe",withExtension:"json")!)
            let data=try JSONDecoder().decode(Suite.self,from:input)
            let device=UIDevice.current.userInterfaceIdiom == .pad ? "iPad":"iPhone"
            guard let all=data.plans[device] else {throw Failure(why:"missing device plan: "+device)}
            let plan=showcase ? all.filter{$0.id==$0.kind+"-medium-dark"}:all
            guard !plan.isEmpty,Set(plan.map(\.id)).count==plan.count,
                  plan.allSatisfy({!$0.id.isEmpty && $0.id.range(of:"[^A-Za-z0-9_-]",options:.regularExpression)==nil}) else {throw Failure(why:"empty or duplicate native phase plan")}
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
            var rejectedIDs=[String]()
            for (ix,c) in plan.enumerated() {
                try Task.checkCancellation()
                try Data("\(ix+1)/\(plan.count) \(c.id) · rejected: \(rejectedIDs.count)".utf8).write(to:docs.appendingPathComponent("progress.txt"),options:.atomic)
                // Only rendering and proof validation failures are recoverable
                // per case. Cancellation, malformed plans and I/O must still
                // abort the phase, not silently lose evidence.
                var rejected:RejectedCase?=nil
                attempts: for attempt in 1...2 {
                try Task.checkCancellation()
                // Release the previous renderer and any lazy image resources
                // before waiting for a cold simulator's Metal pipeline.
                let outcome=try autoreleasepool { () -> NativeCaseOutcome in
                guard let set=data.sets[c.caseName],let day=set.home.days[data.studyDate],
                      let board=JournalBoard(rawValue:c.kind) else {throw Failure(why:"invalid fixture "+c.id)}
                let date=Date(timeIntervalSince1970:Double(day.startMs+Int64(c.minute)*60000)/1000)
                guard let family=familyFor(c.family) else {throw Failure(why:"unsupported family on this required runner: "+c.family)}
                guard let color=c.options.color=="native" ? JournalAppearance.dark : JournalAppearance(rawValue:c.options.color) else {
                    throw Failure(why:"invalid fixture color "+c.id)
                }
                let chosen=c.options.motif.flatMap(JournalMotif.init(rawValue:))
                let opt=JournalBoardOptions(color:color,
                    motif:JournalMotif.effective(chosen,legacy:c.options.illustration ?? true),
                    rooms:c.options.rooms,times:c.options.showTimes,
                    statistics:c.options.bottomStats,hidePersonal:c.options.hidePersonal,
                    includePauses:c.options.countBreaks,showTomorrow:c.options.tomorrowAfter)
                // The runtime provider may have a home projection for a
                // systemSmall widget in multiple contexts. Test the actual
                // display selection, not a harness that pre-redacts them all.
                let safeOnly=JournalFamilies.accessory.contains(family) || opt.hidePersonal
                let hasSnapshot=c.snapshotAvailable ?? true
                let entry=JournalWidgetEntry.projected(date:date,kind:board,options:opt,
                    home:(!safeOnly && hasSnapshot) ? set.home:nil,
                    lock:hasSnapshot ? set.lock:nil,canRefresh:!safeOnly && hasSnapshot)
                // Check *all* applicable proofs for this case; a copy mismatch
                // must not prevent obtaining the actual PNG/placement ledger.
                var errors=[String]()
                if let expected=c.expectedReading,entry.card.reading != expected {
                    errors.append("wrong production countdown "+c.id+": "+entry.card.reading+"; expected "+expected)
                }
                if let cached=c.expectedCache,entry.card.eyebrow.hasSuffix(" · Из кэша") != cached {
                    errors.append("wrong production cache state "+c.id+": "+entry.card.eyebrow)
                }
                let rendering:WidgetRenderingMode = c.mode=="vibrant" ? .vibrant : c.mode=="accented" ? .accented:.fullColor
                let showsBackground=c.showsBackground ?? !c.locked
                let face=JournalWidgetFace(entry:entry,family:family,mode:rendering,showsBackground:showsBackground)
                let shown=face.card
                if face.safe != (c.locked || opt.hidePersonal) {
                    errors.append("incorrect native display projection "+c.id)
                }
                if !hasSnapshot && board != .actions && (shown.title != "Откройте Journal" || shown.hint != "Нужна первая синхронизация") {
                    errors.append("first synchronization state did not render "+c.id)
                }
                var actualMeaning:[String:String]?=nil
                do {actualMeaning=try meaningProof(c.expectedMeaning,card:shown,stats:entry.stats,id:c.id)}
                catch {errors.append(String(describing:error))}
                let actualDeviceDate=c.expectedDeviceDate.map{_ in JournalContent.deviceDate(WidgetRefreshCore.ms(date))}
                if let expected=c.expectedDeviceDate,actualDeviceDate != expected {
                    errors.append("wrong simulator local date "+c.id+": "+(actualDeviceDate ?? "<absent>")+"; expected "+expected)
                }
                var inlineProof:NativeInlineProof?=nil
                do {inlineProof=try inlineCopyProof(shown,board:board,family:c.family,id:c.id)}
                catch {errors.append(String(describing:error))}
                let scale:DynamicTypeSize=c.textScale=="maximum" ? .accessibility5:c.textScale=="large" ? .accessibility1:.large
                let picture=JournalWidgetProbeView(entry:entry,family:family,mode:rendering,showsBackground:showsBackground)
                    .frame(width:CGFloat(c.width),height:CGFloat(c.height))
                    .environment(\.colorScheme,c.theme=="dark" ? .dark:.light)
                    .environment(\.dynamicTypeSize,scale)
                let name=c.id+".png"
                let renderer=ImageRenderer(content:picture); renderer.scale=2
                JournalRegionAudit.shared.reset()
                let image=renderer.uiImage
                var png=image?.pngData()
                var pngEncoding="UIKit"
                var pngDiagnostic:String?=nil
                let measured=JournalRegionAudit.shared.snapshot()
                let actualWidth=image.map{Int($0.size.width.rounded())}
                let actualHeight=image.map{Int($0.size.height.rounded())}
                if actualWidth != c.width || actualHeight != c.height {
                    errors.append("invalid native render "+c.id+": \(actualWidth ?? 0)×\(actualHeight ?? 0); expected \(c.width)×\(c.height)")
                }
                var layoutProof:NativeLayoutProof?=nil
                do {layoutProof=try validateLayout(c,card:shown,count:measured.count,roles:measured.roles,violations:measured.violations)}
                catch {errors.append(String(describing:error))}
                // The Canvas emits its own placement role only while it
                // really draws the selected paths. Model values alone are
                // not accepted as a rendered motif or lesson-row proof.
                let motifRoles=measured.roles.filter{$0.hasPrefix("motif-")}
                let actualMotif=motifRoles.count==1 ? String(motifRoles[0].dropFirst("motif-".count)):"solid"
                let expectedRole=face.renderedMotif == .solid ? []:["motif-"+face.renderedMotif.rawValue]
                if motifRoles != expectedRole || (c.expectedMotif.map{$0 != actualMotif} ?? false) {
                    errors.append("incorrect painted motif "+c.id+": "+motifRoles.joined(separator:","))
                }
                let actualLessonRows=([JournalBoard.now,.schedule].contains(board) ? measured.roles.filter{
                    $0.range(of:"^row-[0-9]+$",options:.regularExpression) != nil
                }.count:0)
                let actualRail=measured.roles.contains("rail")
                if actualLessonRows>4 || (c.expectedLessonRows.map{$0 != actualLessonRows} ?? false) ||
                    (c.expectedMinLessonRows.map{actualLessonRows < $0} ?? false) ||
                    (c.expectedMaxLessonRows.map{actualLessonRows > $0} ?? false) {
                    errors.append("incorrect native lesson rows "+c.id+": "+String(actualLessonRows))
                }
                if ((c.family=="small" || c.family=="standby") && actualRail) ||
                    (c.expectedRail.map{$0 != actualRail} ?? false) {
                    errors.append("incorrect native compact rail "+c.id)
                }
                // UIKit can decline a bitmap that is still available as a
                // real CGImage. Only encode that same capture: no new renderer,
                // alternate fixture, redraw, scaling or color conversion.
                if png == nil,actualWidth==c.width,actualHeight==c.height,
                   layoutProof != nil,errors.isEmpty {
                    let recovery=encodeCapturedPNG(image,pixelWidth:2*c.width,pixelHeight:2*c.height)
                    png=recovery.data
                    pngDiagnostic=recovery.diagnostic
                    if png != nil {pngEncoding="ImageIO"}
                }
                // Only an encoding failure with a valid measured UIImage and
                // ALL other native checks satisfied is retryable. Never retry
                // a rendered image with a real placement/meaning/size defect.
                // The exact cold iPad RenderBox pipeline completed ~14s after
                // ImageIO returned nil, so one bounded fresh attempt can wait.
                if png == nil, attempt==1, actualWidth==c.width, actualHeight==c.height,
                   layoutProof != nil, errors.isEmpty {
                    return .retryPNG
                }
                if png == nil {
                    errors.append("native PNG serialization failed "+c.id+" (attempt \(attempt)/2, \(actualWidth ?? 0)×\(actualHeight ?? 0)): "+(pngDiagnostic ?? "UIKit returned nil; other proofs did not permit recovery"))
                }
                if errors.isEmpty,let png,let layoutProof {
                    try png.write(to:docs.appendingPathComponent(name),options:.atomic)
                    results.append(ResultLine(id:c.id,kind:c.kind,png:name,
                        width:c.width,height:c.height,renderer:"SwiftUI-ImageRenderer",family:c.family,locked:c.locked,
                        actualReading:c.expectedReading == nil ? nil:entry.card.reading,
                        actualCache:c.expectedCache == nil ? nil:entry.card.eyebrow.hasSuffix(" · Из кэша"),
                        actualMeaning:actualMeaning,actualDeviceDate:actualDeviceDate,
                        actualMotif:actualMotif,actualLessonRows:actualLessonRows,actualRail:actualRail,
                        layoutProof:layoutProof,inlineProof:inlineProof,renderAttempts:attempt,pngEncoding:pngEncoding,pngDiagnostic:pngDiagnostic))
                    return .accepted
                }
                // Failed images never share the successful evidence namespace
                // or appear in rows.json. Save actual raster (if available) and
                // precise proof failures before publishing the diagnostic row.
                let failureDir=docs.appendingPathComponent("failed-cases",isDirectory:true)
                try fm.createDirectory(at:failureDir,withIntermediateDirectories:true)
                if let png {try png.write(to:failureDir.appendingPathComponent(name),options:.atomic)}
                let rejected=RejectedCase(id:c.id,kind:c.kind,family:c.family,fixture:c.caseName,
                    textScale:c.textScale,mode:c.mode,renderer:"SwiftUI-ImageRenderer",
                    errors:errors.isEmpty ? ["missing native case proof"]:errors,png:png == nil ? nil:name,
                    expectedWidth:c.width,expectedHeight:c.height,actualWidth:actualWidth,actualHeight:actualHeight,
                    placementCount:measured.count,roles:measured.roles,violations:measured.violations,renderAttempts:attempt)
                try JSONEncoder().encode(rejected).write(to:failureDir.appendingPathComponent(c.id+".json"),options:.atomic)
                return .rejected(rejected)
                }
                switch outcome {
                case .accepted:break attempts
                case .rejected(let failure):rejected=failure;break attempts
                case .retryPNG:
                    // Still no success row or PNG exists. The repeated render
                    // gets a fresh ImageRenderer and reset placement ledger.
                    // Update real progress so the host can report the retry.
                    try Data("\(ix+1)/\(plan.count) \(c.id) · native PNG encoding unavailable · fresh attempt 2/2 after 15s".utf8)
                        .write(to:docs.appendingPathComponent("progress.txt"),options:.atomic)
                    try await Task.sleep(nanoseconds:15_000_000_000)
                }
                }
                if let rejected {
                    rejectedIDs.append(rejected.id)
                    if showcase {
                        // Retain the immediate seven-board gate; never launch
                        // the full phase after a failed showcase.
                        try JSONEncoder().encode(results).write(to:docs.appendingPathComponent("rows.json"),options:.atomic)
                        throw Failure(why:"native showcase rejected "+rejected.id+": "+rejected.errors.joined(separator:" | "))
                    }
                }
                if ix%8==0 || showcase || rejected != nil {
                    try JSONEncoder().encode(results).write(to:docs.appendingPathComponent("rows.json"),options:.atomic)
                    await Task.yield()
                }
            }
            try Task.checkCancellation()
            try JSONEncoder().encode(results).write(to:docs.appendingPathComponent("rows.json"),options:.atomic)
            if !rejectedIDs.isEmpty {
                // All cases were attempted. The outer catch publishes the
                // terminal failed marker only now, after every diagnostic.
                throw Failure(why:"native matrix rejected \(rejectedIDs.count)/\(plan.count) cases; first: \(rejectedIDs.prefix(6).joined(separator:", ")); see failed-cases/*.json and actual PNGs")
            }
            guard results.count==plan.count,Set(results.map(\.id))==Set(plan.map(\.id)) else {
                throw Failure(why:"incomplete native phase results")
            }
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
    var mismatches=[String]()
    for (key,value) in expected.sorted(by:{$0.key<$1.key}) {
        if let found=model[key],found==value {actual[key]=found}
        else {mismatches.append("wrong production meaning "+id+" "+key+": "+(model[key] ?? "<absent>")+"; expected "+value)}
    }
    guard mismatches.isEmpty else {throw Failure(why:mismatches.joined(separator:" | "))}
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
    // Every concrete native layout keeps exactly the appropriate control
    // role. Safe/lock/StandBy and the accessibility-priority layout must
    // not acquire a fake refresh action from a visual polish. The change
    // list remains independent of refresh, including failed-load states.
    let controlsAllowed=required && !accessory && !c.locked && !c.options.hidePersonal && c.textScale=="normal"
    let needsRefresh=controlsAllowed && card.refreshID != nil
    let smallLayout=c.family=="small" || (c.family=="medium" && !hasRows)
    let needsChanges=controlsAllowed && card.changesLink != nil && (!smallLayout || !hasReading)
    guard names.contains("refresh")==needsRefresh,names.contains("changes")==needsChanges else {
        throw Failure(why:"incorrect native controls \(c.id): refresh=\(names.contains("refresh"))/\(needsRefresh), changes=\(names.contains("changes"))/\(needsChanges)")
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
// Preserve the actual SwiftUI capture. ImageIO can work with bitmap
// layouts UIKit does not accept for pngData(); it must return a real PNG with
// exactly the original raster dimensions. If the UIImage has no CGImage
// (or ImageIO cannot encode it), fail closed and retain the diagnostic.
@MainActor private func encodeCapturedPNG(_ image:UIImage?,pixelWidth:Int,pixelHeight:Int)
    -> (data:Data?,diagnostic:String) {
    guard let image else {return (nil,"ImageRenderer returned nil UIImage")}
    guard let bitmap=image.cgImage else {return (nil,"UIImage has no CGImage")}
    let detail="CGImage \(bitmap.width)×\(bitmap.height), bits/component=\(bitmap.bitsPerComponent), bits/pixel=\(bitmap.bitsPerPixel), bytes/row=\(bitmap.bytesPerRow), alpha=\(bitmap.alphaInfo.rawValue), bitmapInfo=\(bitmap.bitmapInfo.rawValue), colorSpaceModel=\(String(describing:bitmap.colorSpace?.model)), orientation=\(image.imageOrientation.rawValue)"
    guard image.imageOrientation == .up,bitmap.width==pixelWidth,bitmap.height==pixelHeight else {
        return (nil,detail+"; incompatible raster geometry or orientation")
    }
    guard let buffer=CFDataCreateMutable(nil,0),let destination=CGImageDestinationCreateWithData(
        buffer,UTType.png.identifier as CFString,1,nil) else {
        return (nil,detail+"; ImageIO destination unavailable")
    }
    CGImageDestinationAddImage(destination,bitmap,nil)
    guard CGImageDestinationFinalize(destination) else {
        return (nil,detail+"; ImageIO finalization failed")
    }
    guard let source=CGImageSourceCreateWithData(buffer,nil),CGImageSourceGetCount(source)==1,
          let format=CGImageSourceGetType(source),CFEqual(format,UTType.png.identifier as CFString),
          let decoded=CGImageSourceCreateImageAtIndex(source,0,nil),
          decoded.width==bitmap.width,decoded.height==bitmap.height else {
        return (nil,detail+"; ImageIO PNG readback failed")
    }
    return (buffer as Data,detail+"; ImageIO encoded original raster")
}

// Diagnostic-only records; the strict verifier never accepts them as ResultLine.
private enum NativeCaseOutcome {
    case accepted,retryPNG,rejected(RejectedCase)
}
private struct RejectedCase:Codable {
    let id,kind,family,fixture,textScale,mode,renderer:String
    let errors:[String],png:String?
    let expectedWidth,expectedHeight:Int
    let actualWidth,actualHeight:Int?
    let placementCount:Int,roles:[String],violations:[String]
    let renderAttempts:Int
}
private struct ResultLine:Codable {
    let id,kind,png:String;let width,height:Int;let renderer,family:String;let locked:Bool
    let actualReading:String?, actualCache:Bool?
    let actualMeaning:[String:String]?, actualDeviceDate:String?
    let actualMotif:String,actualLessonRows:Int,actualRail:Bool
    let layoutProof:NativeLayoutProof, inlineProof:NativeInlineProof?
    let renderAttempts:Int
    let pngEncoding:String,pngDiagnostic:String?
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
        let showsBackground:Bool?, snapshotAvailable:Bool?
        let expectedMotif:String?,expectedLessonRows:Int?,expectedMinLessonRows:Int?,expectedMaxLessonRows:Int?,expectedRail:Bool?
        enum CodingKeys:String,CodingKey {case id,kind,family,theme,textScale,mode,minute,width,height,options,locked,expectedReading,expectedCache,expectedMeaning,expectedDeviceDate,requiresLayoutAudit,showsBackground,snapshotAvailable,expectedMotif,expectedLessonRows,expectedMinLessonRows,expectedMaxLessonRows,expectedRail;case caseName="case"}
    }
    struct Options:Decodable {
        let color:String,motif:String?
        let illustration:Bool?
        let rooms,showTimes,bottomStats,hidePersonal,countBreaks,tomorrowAfter:Bool
    }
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
