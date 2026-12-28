import SwiftUI
import WidgetKit

private func inkColor(_ v:UInt32) -> Color {
    Color(red:Double((v>>16)&255)/255,green:Double((v>>8)&255)/255,blue:Double(v&255)/255)
}
struct JournalRosette: Shape {
    func path(in r:CGRect) -> Path {
        var p=Path()
        for i in 0..<90 {
            let a=Double(i)*2*Double.pi/90-Double.pi/2
            let radius=min(r.width,r.height)*0.475*(1+0.052*cos(10*a))
            let point=CGPoint(x:r.midX+cos(a)*radius,y:r.midY+sin(a)*radius)
            if i==0 { p.move(to:point) } else { p.addLine(to:point) }
        }
        p.closeSubpath();return p
    }
}
// Inline is a system text surface: state/value once, never duplicate a
// numeric title or a lesson ordinal already supplied by the value.
enum JournalInlineCopy {
    static func make(_ card:JournalCardModel,_ kind:JournalBoard)->String {
        guard !card.reading.isEmpty else {return card.title}
        if kind == .actions {return "Пара № "+card.reading}
        return [card.reading,card.unit].filter{!$0.isEmpty}.joined(separator:" ")
    }
}
#if JOURNAL_WIDGET_PROBE
final class JournalRegionAudit: @unchecked Sendable {
    static let shared=JournalRegionAudit()
    private let lock=NSLock()
    private var count=0,problems=[String](),names=Set<String>()
    func reset(){lock.lock();defer{lock.unlock()};count=0;problems=[];names=[]}
    func inspect(_ role:String,bounds:CGSize,measured:CGSize){
        guard bounds.width>0 && bounds.height>0 else{return}
        lock.lock();defer{lock.unlock()};count+=1;names.insert(role)
        if !measured.width.isFinite || !measured.height.isFinite ||
            measured.width>bounds.width+0.5 || measured.height>bounds.height+0.5 {
            problems.append("\(role): content \(measured.width)×\(measured.height) exceeds \(bounds.width)×\(bounds.height)")
        }
    }
    func snapshot()->(count:Int,violations:[String],roles:[String]){
        lock.lock();defer{lock.unlock()};return(count,problems,names.sorted())
    }
}
#endif
// All region proposals are explicit finite bands. SwiftUI measures the chosen
// ViewThatFits candidate in the actual final proposal, not a guessed text box.
private struct JournalBoundedRegion:Layout {
    let role:String
    var bottom=false,center=false
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ())->CGSize {
        let ideal=subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width:proposal.width ?? ideal.width,height:proposal.height ?? ideal.height)
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()){
        guard let child=subviews.first else{return}
        let p=ProposedViewSize(width:bounds.width,height:bounds.height)
        let measured=child.sizeThatFits(p)
        #if JOURNAL_WIDGET_PROBE
        JournalRegionAudit.shared.inspect(role,bounds:bounds.size,measured:measured)
        #endif
        let y=center ? bounds.midY-measured.height/2:(bottom ? bounds.maxY-measured.height:bounds.minY)
        child.place(at:CGPoint(x:bounds.minX,y:max(bounds.minY,y)),anchor:.topLeading,proposal:p)
    }
}
struct JournalWidgetView: View {
    let entry:JournalWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    var body: some View {
        let face=JournalWidgetFace(entry:entry,family:family,mode:mode,showsBackground:showsBackground)
        face.containerBackground(for:.widget) { face.background }
    }
}
struct JournalWidgetFace: View {
    let entry:JournalWidgetEntry, family:WidgetFamily, mode:WidgetRenderingMode, showsBackground:Bool
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var accessible:Bool { type.isAccessibilitySize }
    private var accessory:Bool { JournalFamilies.accessory.contains(family) }
    // WidgetKit removes the app background for the tinted/clear Home Screen
    // as well as for StandBy and CarPlay. Background visibility alone is not
    // an authorization signal. Apple's rendering contexts are accented Home,
    // vibrant Lock/StandBy and fullColor without a background for CarPlay.
    // Unknown modes and ambiguous full-color backgroundless contexts fail closed.
    // The projected home card itself was already limited by device permissions.
    var safe:Bool {
        if accessory || entry.options.hidePersonal { return true }
        if mode == .accented { return false }
        return mode != .fullColor || !showsBackground
    }
    var card:JournalCardModel { safe ? entry.safeCard:entry.card }
    private var mono:Bool {
        accessory || !showsBackground || mode != .fullColor || entry.options.color == .clear || entry.options.color == .tinted
    }
    private var ink:Color { mono ? .primary : inkColor(entry.options.color.rgb.1) }
    // Inverse paper is ONLY valid in actual full-color content. WidgetKit can
    // map both opaque foreground groups to the same white in iOS clear/tinted.
    private var paper:Color { inkColor(entry.options.color.rgb.0) }
    // A selected design never leaks into protected, tinted or clear modes.
    // The configuration remains unchanged and is restored in eligible Home.
    var renderedMotif:JournalMotif {
        !safe && !mono && showsBackground ? entry.options.motif:.solid
    }
    private var window:Bool { family == .systemSmall || family == .systemMedium }
    private var compact:Bool { family == .systemSmall }
    private var activeRow:Int? {
        card.rows.firstIndex(where:\.active) ?? ((entry.kind == .tasks || entry.kind == .grades) && !card.rows.isEmpty ? 0:nil)
    }
    private var tap:URL? { JournalWidgetRoute.url(card.link) }
    @ViewBuilder var background: some View {
        if showsBackground && !accessory {
            if mono { if mode == .fullColor { Color(uiColor:.secondarySystemBackground) } else { Color.clear } } else { paper }
        } else { Color.clear }
    }
    // Never use accidental ellipses for course titles. When even the smaller
    // two-line layout cannot fit, use an honest action; VoiceOver retains the
    // original label unmodified. Responsive line count scales with family.
    private func badge(_ size:CGFloat) -> some View {
        ZStack {
            if mono {
                // The system recolors opaque accent AND default pixels. A
                // filled rosette with inverse glyph becomes one solid blob.
                // Keep the printable symbol/number on transparent space with
                // a separated, softly outlined badge; no inverse ink needed.
                JournalRosette().stroke(ink.opacity(0.58),style:StrokeStyle(lineWidth:1.15,lineJoin:.round)).padding(1)
            } else {
                JournalRosette().fill(ink)
            }
            Group {
                if let b=card.badge { Text(b).journalSystemFont(size*0.49,.caption,.bold).monospacedDigit() }
                else { Image(systemName:entry.kind.symbol).font(.system(size:size*0.44,weight:.bold)) }
            }.foregroundStyle(mono ? ink:paper).widgetAccentable(mono)
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
    @ViewBuilder private func reading(_ size:CGFloat) -> some View {
        if !card.reading.isEmpty {
            JournalMetricText(value:card.reading,size:size,countdown:JournalTimerFont.isCountdown(card,entry.kind))
                .lineLimit(1).minimumScaleFactor(0.60).monospacedDigit().widgetAccentable()
                .contentTransition(reduceMotion ? .identity:.numericText(countsDown:JournalTimerFont.isCountdown(card,entry.kind)))
                .accessibilityLabel(card.spokenReading ?? [card.reading,card.unit].filter{!$0.isEmpty}.joined(separator:" "))
        }
    }
    private func visible(_ capacity:Int) -> [Int] {
        let n=card.rows.count
        guard n>0,capacity>0 else{return []}
        let start = min(max(0,(activeRow ?? 0)-1), max(0,n-capacity))
        return Array(start..<min(start+capacity,n))
    }
    @ViewBuilder private var rail:some View {
        if showsRail {
            JournalDayRail(parts:card.segments,date:card.nowMs,ink:ink,paper:paper,compact:window,monochrome:mono,appearance:entry.options.color)
        }
    }
    @ViewBuilder private var gradeScale:some View {
        if entry.kind == .grades,let fraction=card.gradeFraction,!safe {
            GeometryReader { g in
                ZStack(alignment:.leading) {
                    Capsule().fill(ink.opacity(0.19))
                    Capsule().fill(ink).frame(width:max(2,g.size.width*min(1,max(0,fraction))))
                }
            }.frame(height:4).accessibilityLabel("Средний балл по десятибалльной шкале").accessibilityValue(card.reading)
        }
    }
    private func statisticCopy(_ row:JournalLine)->some View {
        VStack(alignment:.leading,spacing:2) {
            Text(row.label).journalSystemFont(10,.caption2,.medium)
            Text(row.detail).journalSystemFont(14,.footnote,.bold).monospacedDigit()
        }.fixedSize()
    }
    @ViewBuilder private var footer:some View {
        if !safe && entry.options.statistics && !entry.stats.isEmpty && !window && !accessible {
            HStack(spacing:4) {
                ForEach(Array(entry.stats.enumerated()),id:\.offset) { _,r in
                    ViewThatFits(in:[.horizontal,.vertical]) {
                        statisticCopy(r)
                        statisticCopy(r).dynamicTypeSize(.large)
                    }.padding(.horizontal,7).padding(.vertical,5).frame(maxWidth:.infinity,alignment:.leading)
                     .background(ink.opacity(mono ? 0.07:0.11),in:RoundedRectangle(cornerRadius:10))
                }
            }.privacySensitive()
        }
    }
    @ViewBuilder private var changes:some View {
        if let key=card.changesLink,let url=JournalWidgetRoute.url(key),!safe {
            Link(destination:url) {
                // This opens the change list, not a second refresh. Keep
                // its real route/count, with a non-cyclic, quieter glyph.
                Label(String(card.changeCount),systemImage:"list.bullet")
                    .journalSystemFont(11,.caption,.bold).monospacedDigit()
                    .fixedSize(horizontal:true,vertical:false).padding(.horizontal,7).padding(.vertical,4)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                    .contentShape(Rectangle())
            }.accessibilityLabel("Изменения расписания: \(card.changeCount)")
        }
    }
    @ViewBuilder private var refresh:some View {
        if !safe,let id=card.refreshID {
            Button(intent:JournalWidgetRefreshIntent(key:id == JournalContent.dayID(card.nowMs,offset:1) ? "tomorrow":"day",displayed:id)) {
                // A single native icon button: a soft tonal container inside
                // the unchanged 44pt interaction region. In tinted/clear
                // contexts use system-derived primary ink, never fixed RGB.
                Image(systemName:"arrow.clockwise")
                    .font(.system(size:16,weight:.semibold))
                    .foregroundStyle(ink)
                    .frame(width:32,height:32)
                    .background(ink.opacity(mono ? 0.08:0.11),in:RoundedRectangle(cornerRadius:11,style:.continuous))
                    .overlay {
                        if mono { RoundedRectangle(cornerRadius:11,style:.continuous).strokeBorder(ink.opacity(0.36),lineWidth:1)
                            .allowsHitTesting(false).accessibilityHidden(true) }
                    }
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Обновить расписание")
        }
    }
    private func region<Content:View>(_ role:String,_ w:CGFloat,_ h:CGFloat,bottom:Bool=false,center:Bool=false,@ViewBuilder content:()->Content)->some View {
        JournalBoundedRegion(role:role,bottom:bottom,center:center){content()}
            .frame(width:max(0,w),height:max(0,h),alignment:.topLeading).clipped()
    }
    // A real word boundary rather than a mid-word wrap; exact underlying
    // text stays in accessibility even if a concise alternative is selected.
    private func balanced(_ value:String)->String {
        let words=value.split(separator:" ").map(String.init)
        guard words.count>1 else{return value}
        let splits=(1..<words.count)
        guard let i=splits.min(by:{a,b in
            abs(words.prefix(a).joined(separator:" ").count-words.dropFirst(a).joined(separator:" ").count) <
                abs(words.prefix(b).joined(separator:" ").count-words.dropFirst(b).joined(separator:" ").count)
        }) else{return value}
        return words.prefix(i).joined(separator:" ")+"\n"+words.dropFirst(i).joined(separator:" ")
    }
    private func fittedText(_ value:String,alternative:String,size:CGFloat,style:Font.TextStyle = .body,weight:Font.Weight = .semibold,wrap:Bool=true,lastAlternative:String?=nil)->some View {
        let two=balanced(value),shortTwo=balanced(alternative),small=max(10,size-2)
        return ViewThatFits(in:[.horizontal,.vertical]) {
            Text(value).journalSystemFont(size,style,weight).fixedSize()
            if wrap && two != value {Text(two).journalSystemFont(size,style,weight).fixedSize()}
            Text(value).journalSystemFont(size,style,weight).dynamicTypeSize(.xSmall ... .accessibility1).fixedSize()
            if wrap && two != value {Text(two).journalSystemFont(size,style,weight).dynamicTypeSize(.xSmall ... .accessibility1).fixedSize()}
            Text(value).journalSystemFont(small,style,weight).dynamicTypeSize(.xSmall ... .xxxLarge).fixedSize()
            if wrap && two != value {Text(two).journalSystemFont(small,style,weight).dynamicTypeSize(.xSmall ... .xxxLarge).fixedSize()}
            // Try the real full label at an ordinary readable size before
            // reducing its meaning. AX layouts have less room, not less data.
            Text(value).journalSystemFont(small,style,weight).dynamicTypeSize(.large).fixedSize()
            if wrap && two != value {Text(two).journalSystemFont(small,style,weight).dynamicTypeSize(.large).fixedSize()}
            // Square widgets have the tightest text width; one more honest
            // full-copy step is preferable to a generic subject/status.
            if compact && small>10 {
                Text(value).journalSystemFont(small-1,style,weight).dynamicTypeSize(.large).fixedSize()
                if wrap && two != value {Text(two).journalSystemFont(small-1,style,weight).dynamicTypeSize(.large).fixedSize()}
            }
            ViewThatFits(in:[.horizontal,.vertical]) {
                Text(alternative).journalSystemFont(size,style,weight).dynamicTypeSize(.xSmall ... .xxxLarge).fixedSize()
                if wrap && shortTwo != alternative {Text(shortTwo).journalSystemFont(small,style,weight).dynamicTypeSize(.large).fixedSize()}
                Text(alternative).journalSystemFont(small,style,weight).dynamicTypeSize(.large).fixedSize()
                // If even the final truthful label cannot fit, report it.
                Text(alternative).journalSystemFont(10,style,.semibold).dynamicTypeSize(.large).fixedSize()
                if let lastAlternative {
                    Text(lastAlternative).journalSystemFont(10,style,.semibold).dynamicTypeSize(.large).fixedSize()
                }
            }
        }.multilineTextAlignment(.leading).accessibilityLabel(value)
    }
    private var phaseTitle:String {
        if entry.kind == .now,!card.reading.isEmpty,let q=card.hintTitle,!q.isEmpty{return q}
        return card.title
    }
    private var contextualHint:String {
        if entry.kind == .now,phaseTitle != card.title {return [card.title,card.activeRoom.map{"ауд. "+$0} ?? ""].filter{!$0.isEmpty}.joined(separator:" · ")}
        return card.hint
    }
    private var compactEyebrowLabel:String {
        guard let date=card.refreshID else{return card.eyebrow}
        let full=JournalContent.dateLabel(date,weekday:true)
        guard card.eyebrow.hasPrefix(full),let comma=full.firstIndex(of:",") else{return card.eyebrow}
        return String(full[...comma])+" "+JournalContent.shortDate(date)+String(card.eyebrow.dropFirst(full.count))
    }
    private var isTomorrow:Bool {
        card.refreshID == JournalContent.dayID(card.nowMs,offset:1)
    }
    private var isCached:Bool {card.eyebrow.hasSuffix(" · Из кэша")}
    private var shortEyebrow:String {
        if isTomorrow {
            if isCached{return "Завтра · кэш"}
            if card.eyebrow.hasSuffix(" · Обновляем"){return "Завтра · загрузка"}
            return "Завтра"
        }
        if isCached{return "Из кэша"}
        if card.eyebrow.hasSuffix(" · Обновляем"){return "Обновляем"}
        if entry.kind == .absences,card.eyebrow=="Неуважительные пропуски"{return "Неуваж. пропуски"}
        return entry.kind.title
    }
    private func shortState(_ title:String)->String {
        switch title {
        case "До первой пары":return "До пары"
        case "До конца пары":return "До конца"
        case "Пары закончились":return "День завершён"
        case "Возможно, выходной":return "Возможно, выходной"
        case "Расписания пока нет":return "Нет расписания"
        case "Не удалось загрузить":return "Ошибка загрузки"
        case "Не опубликовано":return "Не опубликовано"
        case "Архив недоступен":return "Нет архива"
        case "Нет времени звонков":return "Без звонков"
        case "Загрузка расписания":return "Загружаем"
        default:return title
        }
    }
    private var shortTitle:String {
        if entry.kind == .absences {
            if card.hint=="Лимит не задан"{return "Лимит не задан"}
            switch card.title {
            case "Всё под контролем":return "В норме"
            case "Без неуважительных пропусков":return "0 неуваж."
            default:break
            }
        }
        if entry.kind == .now || entry.kind == .schedule || isTomorrow {
            return shortState(phaseTitle)
        }
        return phaseTitle==card.title ? entry.kind.title:phaseTitle
    }
    private var accessibleTitle:String {
        [isTomorrow ? "Завтра": "",phaseTitle,isCached ? "Из кэша":""].filter{!$0.isEmpty}.joined(separator:" · ")
    }
    private var accessibleShortTitle:String {
        [isTomorrow ? "Завтра":"",shortTitle,isCached ? "Кэш":""].filter{!$0.isEmpty}.joined(separator:" · ")
    }
    private func boundedHead(width:CGFloat,height:CGFloat,showBadge:Bool)->some View {
        let b:CGFloat=showBadge ? (compact ? 27:32):0
        let textW=max(0,width-b-(showBadge ? 6:0))
        let eyeH=min(18,max(14,height*(compact ? 0.30:0.36))),titleH=max(0,height-eyeH-1)
        return HStack(alignment:.top,spacing:showBadge ? 6:0) {
            if showBadge {badge(b)}
            VStack(alignment:.leading,spacing:1) {
                region("eyebrow",textW,eyeH) {
                    fittedText((family == .systemMedium || compact) ? compactEyebrowLabel:card.eyebrow,
                        alternative:shortEyebrow,size:window ? 11:13,style:.caption2,weight:.semibold,wrap:false)
                        .foregroundStyle(ink.opacity(0.82)).accessibilityLabel(card.eyebrow)
                }
                region("title",textW,titleH) {
                    fittedText(card.title,alternative:shortTitle,
                        size:window ? 15:18,style:.headline,weight:.bold)
                }
            }
        }
    }
    private func intrinsicReadout(_ size:CGFloat,unitSize:CGFloat,stacked:Bool,centered:Bool=false)->some View {
        Group {
            if stacked {
                VStack(alignment:.leading,spacing:0) {
                    reading(size).fixedSize()
                    if !card.unit.isEmpty {Text(card.unit).journalSystemFont(unitSize,.caption,.bold).fixedSize()}
                }
            } else {
                HStack(alignment:centered ? .center:.lastTextBaseline,spacing:5) {
                    reading(size).fixedSize()
                    if !card.unit.isEmpty {Text(card.unit).journalSystemFont(unitSize,.caption,.bold).fixedSize()}
                }
            }
        }.fixedSize()
    }
    private func fittedReadout(_ size:CGFloat,height:CGFloat)->some View {
        let small=max(22,size-7)
        // JournalTimerDigits has 1160 ascender + 288 descender per 1000
        // units (1.448 em). Reserve two points for raster rounding. A
        // final stacked unit exceeded both 52pt Small and 32.48pt AX
        // Medium bands on the real iOS 27 simulator. A centered horizontal
        // fallback preserves the complete grammatical unit without adding
        // a second line or aligning incompatible font baselines.
        let bounded=max(18,min(max(22,small-4),floor((height-2)/1.448)))
        return ViewThatFits(in:[.horizontal,.vertical]) {
            intrinsicReadout(size,unitSize:12,stacked:false)
            intrinsicReadout(size,unitSize:12,stacked:false).dynamicTypeSize(.xSmall ... .accessibility1)
            intrinsicReadout(small,unitSize:12,stacked:false).dynamicTypeSize(.xSmall ... .xxxLarge)
            intrinsicReadout(small,unitSize:12,stacked:true).dynamicTypeSize(.xSmall ... .xxxLarge)
            intrinsicReadout(small,unitSize:11,stacked:false).dynamicTypeSize(.large)
            intrinsicReadout(max(22,small-4),unitSize:11,stacked:false).dynamicTypeSize(.large)
            intrinsicReadout(bounded,unitSize:11,stacked:false,centered:true).dynamicTypeSize(.large)
            intrinsicReadout(max(18,bounded-4),unitSize:11,stacked:false,centered:true).dynamicTypeSize(.large)
        }
    }
    // Measure the entire pill (including both insets), not just an inner
    // ViewThatFits whose last fixed-size label may overhang its region.
    private func hintCandidate(_ text:String,size:CGFloat,weight:Font.Weight = .bold,h:CGFloat,v:CGFloat)->some View {
        Text(text).journalSystemFont(size,.caption,weight).fixedSize()
            .padding(.horizontal,h).padding(.vertical,v)
    }
    private func compactGradeHint(_ value:String)->String? {
        guard entry.kind == .grades else{return nil}
        let parts=value.split(separator:" ")
        guard parts.count==2,let count=Int(parts[0]),count>=0,
              ["отметка","отметки","отметок"].contains(String(parts[1])) else{return nil}
        // This is a last-resort visual shorthand only. The actual count and
        // complete Russian grammatical label stay in the accessibility value.
        return String(parts[0])+" отм."
    }
    private func fittedHint(_ value:String,alternative:String)->some View {
        let size:CGFloat=window ? 11:12,small=max(10,size-2)
        let h:CGFloat=compact ? 6:8,v:CGFloat=compact ? 3:4
        let two=balanced(value),shortTwo=balanced(alternative)
        return ViewThatFits(in:[.horizontal,.vertical]) {
            hintCandidate(value,size:size,h:h,v:v)
            if two != value {hintCandidate(two,size:size,h:h,v:v)}
            hintCandidate(value,size:size,h:h,v:v).dynamicTypeSize(.xSmall ... .accessibility1)
            if two != value {hintCandidate(two,size:size,h:h,v:v).dynamicTypeSize(.xSmall ... .accessibility1)}
            hintCandidate(value,size:small,h:h,v:v).dynamicTypeSize(.xSmall ... .xxxLarge)
            if two != value {hintCandidate(two,size:small,h:h,v:v).dynamicTypeSize(.xSmall ... .xxxLarge)}
            hintCandidate(value,size:small,h:h,v:v).dynamicTypeSize(.large)
            if two != value {hintCandidate(two,size:small,h:h,v:v).dynamicTypeSize(.large)}
            ViewThatFits(in:[.horizontal,.vertical]) {
                // The real Medium grade pill has 59.9736pt beside its value;
                // its 52.5pt full label only needs 3pt per side, not 8pt.
                // Try preserving the full wording in a narrower pill before
                // considering any compact copy. No invisible clipping fallback.
                hintCandidate(value,size:size,h:3,v:2).dynamicTypeSize(.xSmall ... .xxxLarge)
                if two != value {hintCandidate(two,size:size,h:3,v:2).dynamicTypeSize(.xSmall ... .xxxLarge)}
                hintCandidate(value,size:small,h:3,v:2).dynamicTypeSize(.large)
                if two != value {hintCandidate(two,size:small,h:3,v:2).dynamicTypeSize(.large)}
                hintCandidate(value,size:10,weight:.semibold,h:3,v:2).dynamicTypeSize(.large)
                if two != value {hintCandidate(two,size:10,weight:.semibold,h:3,v:2).dynamicTypeSize(.large)}
                ViewThatFits(in:[.horizontal,.vertical]) {
                    hintCandidate(alternative,size:size,h:h,v:v).dynamicTypeSize(.xSmall ... .xxxLarge)
                    if shortTwo != alternative {hintCandidate(shortTwo,size:small,h:h,v:v).dynamicTypeSize(.large)}
                    hintCandidate(alternative,size:small,h:h,v:v).dynamicTypeSize(.large)
                    hintCandidate(alternative,size:10,weight:.semibold,h:h,v:v).dynamicTypeSize(.large)
                    hintCandidate(alternative,size:size,h:3,v:2).dynamicTypeSize(.xSmall ... .xxxLarge)
                    if shortTwo != alternative {hintCandidate(shortTwo,size:10,weight:.semibold,h:3,v:2).dynamicTypeSize(.large)}
                    hintCandidate(alternative,size:10,weight:.semibold,h:3,v:2).dynamicTypeSize(.large)
                    if let shortened=compactGradeHint(value) {
                        hintCandidate(shortened,size:10,weight:.semibold,h:3,v:2).dynamicTypeSize(.large)
                        let split=balanced(shortened)
                        if split != shortened {hintCandidate(split,size:10,weight:.semibold,h:3,v:2).dynamicTypeSize(.large)}
                    }
                }
            }
        }.multilineTextAlignment(.leading).accessibilityLabel(value)
            .foregroundStyle(mono ? ink:paper)
            .background((mono ? ink.opacity(0.08):ink),in:RoundedRectangle(cornerRadius:10,style:.continuous))
            // A quiet contour survives tinting without a competing bright slab.
            .overlay {
                if mono { RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(ink.opacity(0.32),lineWidth:1)
                    .allowsHitTesting(false).accessibilityHidden(true) }
            }
    }
    private var shortHint:String {
        if entry.kind == .now,!card.reading.isEmpty,!isTomorrow {
            return shortState(card.hintTitle ?? card.title)
        }
        if entry.kind == .week,card.hint=="По опубликованным дням"{return "Не все дни"}
        if entry.kind == .absences {
            for suffix in [" часов"," часа"," час"] where card.hint.hasSuffix(suffix) {
                return String(card.hint.dropLast(suffix.count))+" ч"
            }
            return card.hint
        }
        if card.hint.hasPrefix("Последний звонок в ") {
            return "Звонок "+String(card.hint.dropFirst("Последний звонок в ".count))
        }
        if card.hint.hasPrefix("Начало в ") {return "В "+String(card.hint.dropFirst("Начало в ".count))}
        switch card.hint {
        case "Пар на этот день нет":return "Без пар"
        case "Расписание пока не подтверждено":return "Не подтверждено"
        case "Проверьте расписание позже":return "Проверить позже"
        case "Проверьте выбранную группу":return "Проверить группу"
        case "Нет сохранённого расписания":return "Нет кэша"
        case "Расписание пар доступно":return "Пары доступны"
        case "Откройте настройки Journal":return "Выбрать группу"
        case "Откройте Journal для проверки":return "Проверить"
        case "Откройте Journal для синхронизации":return "Синхронизация"
        case "Записи доступны в Journal":return "Открыть записи"
        default:return card.hint
        }
    }
    private var showsRail:Bool {!compact && !card.segments.isEmpty && (entry.kind == .now || entry.kind == .schedule)}
    private var scheduleRows:Bool {entry.kind == .now || entry.kind == .schedule}
    private var showsGradeScale:Bool {entry.kind == .grades && card.gradeFraction != nil && !safe}
    private var showsFooter:Bool {!safe && entry.options.statistics && !entry.stats.isEmpty && !window}
    private var showsRefresh:Bool {!safe && card.refreshID != nil}
    private var showsChanges:Bool {!safe && card.changesLink != nil}
    private func boundedHintLine(width:CGFloat,height:CGFloat,refreshAllowed:Bool)->some View {
        let hasRefresh=refreshAllowed && showsRefresh && height>=44
        let actualHint:String = {
            if compact,entry.kind == .now,let room=card.activeRoom,!room.isEmpty {
                return (card.hintTitle ?? card.hint)+"\nауд. "+room
            }
            return card.hint
        }()
        let reserve:CGFloat=hasRefresh ? 48:0
        return HStack(alignment:.center,spacing:hasRefresh ? 4:0) {
            if !card.hint.isEmpty {
                region("hint",max(0,width-reserve),height,bottom:true) {
                    fittedHint(actualHint,alternative:shortHint)
                        .accessibilityLabel([card.hint,card.activeRoom.map{"аудитория "+$0} ?? ""].filter{!$0.isEmpty}.joined(separator:", "))
                }
            } else if hasRefresh {Spacer(minLength:0)}
            if hasRefresh {region("refresh",44,44){refresh}}
        }
    }
    private func smallFace(width:CGFloat,height:CGFloat)->some View {
        let hasReading = !card.reading.isEmpty
        let hintNeeded = !card.hint.isEmpty || showsRefresh
        let gradeH:CGFloat=showsGradeScale ? 4:0
        let changeH:CGFloat=(!hasReading && showsChanges) ? 24:0
        let tailH:CGFloat=hintNeeded ? (showsRefresh ? 44:min(32,height*0.24)):0
        let gap:CGFloat=3
        let usedGaps=gap*CGFloat((hasReading ? 1:0)+(hintNeeded ? 1:0)+(showsGradeScale ? 1:0)+(changeH>0 ? 1:0))
        let headH:CGFloat=hasReading ? min(44,height*0.34):min(changeH>0 ? 56:70,height*0.56,max(0,height-tailH-gradeH-changeH-usedGaps))
        let valueH=max(0,height-headH-tailH-gradeH-changeH-usedGaps)
        return VStack(alignment:.leading,spacing:gap) {
            region("head",width,headH){boundedHead(width:width,height:headH,showBadge:true)}
            if hasReading {
                region("reading",width,valueH,bottom:true){region("metricValue",width,valueH,bottom:true){fittedReadout(min(53,max(31,valueH*0.93)),height:valueH)}}
            }
            if changeH>0 {region("changes",width,changeH){changes}}
            if hintNeeded {boundedHintLine(width:width,height:tailH,refreshAllowed:true)}
            if showsGradeScale {region("gradeScale",width,gradeH){gradeScale}}
        }.frame(width:width,alignment:.topLeading)
    }
    private func actionTiles(width:CGFloat,height:CGFloat)->some View {
        let actionRows=card.rows.filter{$0.link != nil}
        let gap:CGFloat=4
        let cellW=max(0,(width-gap*CGFloat(max(0,actionRows.count-1)))/CGFloat(max(1,actionRows.count)))
        return HStack(spacing:gap) {
            ForEach(Array(actionRows.enumerated()),id:\.offset) { i,r in
                if let key=r.link,let url=JournalWidgetRoute.url(key) {
                    Link(destination:url) {
                        region("action-\(i)",cellW,height){
                            fittedText(r.label,alternative:r.label,size:14,style:.headline,weight:.semibold,wrap:false)
                                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.center)
                        }.background(ink.opacity(mono ? 0.08:0.13),in:RoundedRectangle(cornerRadius:12,style:.continuous))
                         .overlay {
                             if mono { RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(ink.opacity(0.32),lineWidth:1)
                                 .allowsHitTesting(false).accessibilityHidden(true) }
                         }
                    }.accessibilityLabel(r.label)
                }
            }
        }
    }
    private func accessibleHome(width:CGFloat,height:CGFloat)->some View {
        let hasReading = !card.reading.isEmpty
        let hasActions = entry.kind == .actions && !compact && !card.rows.isEmpty
        let hasContext = !contextualHint.isEmpty && !hasActions
        let gap:CGFloat=4
        let headH=min(window ? 45:64,height*(hasReading ? 0.34:0.54))
        let actionH:CGFloat=hasActions ? 44:0
        let contextH:CGFloat=hasContext ? min(window ? 28:42,height*0.23):0
        let valueH:CGFloat=hasReading ? min(window ? 59:90,max(24,height-headH-actionH-contextH-gap*CGFloat(1+(hasActions || hasContext ? 1:0)))):0
        let uses=[true,hasReading,hasContext,hasActions].filter{$0}.count
        let rowH=max(0,height-headH-valueH-contextH-actionH-gap*CGFloat(max(0,uses-1))-gap)
        let additional = !window && !hasActions && rowH>=54 && !card.rows.isEmpty
        return VStack(alignment:.leading,spacing:gap) {
            region("head",width,headH){
                fittedText(accessibleTitle,alternative:accessibleShortTitle,
                    size:18,style:.headline,weight:.bold)
            }
            if hasReading {region("reading",width,valueH){fittedReadout(window ? 37:55,height:valueH)}}
            if hasContext {
                region("hint",width,contextH){fittedText(contextualHint,alternative:shortHint,size:14,style:.caption,weight:.semibold)}
            }
            if hasActions {region("actions",width,actionH){actionTiles(width:width,height:actionH)}}
            if additional {measuredRows(width:width,height:rowH,minRow:54,limit:scheduleRows ? 4:2)}
        }.frame(width:width,alignment:.topLeading)
    }
    private func wideHeader(width:CGFloat,height:CGFloat)->some View {
        let controlGap:CGFloat=4
        let changesW:CGFloat=showsChanges ? 52:0,refreshW:CGFloat=showsRefresh ? 44:0
        let controls=(showsChanges ? 1:0)+(showsRefresh ? 1:0)
        let headW=max(0,width-changesW-refreshW-controlGap*CGFloat(controls))
        return HStack(alignment:.top,spacing:controlGap) {
            region("head",headW,height){boundedHead(width:headW,height:height,showBadge:true)}
            if showsChanges {region("changes",changesW,height){changes}}
            if showsRefresh {region("refresh",refreshW,height,center:true){refresh}}
        }
    }
    private func measuredRows(width:CGFloat,height:CGFloat,minRow:CGFloat,limit:Int)->some View {
        let capacity=min(limit,max(0,Int((height+4)/(minRow+4))))
        let indices=visible(capacity)
        let tileH=max(0,(height-4*CGFloat(max(0,indices.count-1)))/CGFloat(max(1,indices.count)))
        return VStack(spacing:4) {
            ForEach(indices,id:\.self) { i in
                let row=card.rows[i],on=(i==activeRow),fill=on ? (mono ? ink.opacity(0.09):ink):ink.opacity(mono ? 0.06:0.11)
                let fg=on && !mono ? paper:ink
                region("row-\(i)",width,tileH) {
                    Group {
                        if let key=row.link,let url=JournalWidgetRoute.url(key),!compact {
                            Link(destination:url){finiteRow(row,fg:fg,width:width,height:tileH)}
                        } else {finiteRow(row,fg:fg,width:width,height:tileH)}
                    }.foregroundStyle(fg).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                        .background(fill,in:RoundedRectangle(cornerRadius:window ? 14:11,style:.continuous))
                        .overlay {
                            // Current/primary rows are recognizable by shape,
                            // not a pair of white-tinted opaque colors.
                            if mono && on { RoundedRectangle(cornerRadius:window ? 14:11,style:.continuous)
                                .strokeBorder(ink.opacity(0.58),lineWidth:1.25).allowsHitTesting(false).accessibilityHidden(true) }
                        }
                        .accessibilityElement(children:.combine).accessibilityLabel([row.speech ?? row.label,row.detail,row.auxiliary.map{"аудитория "+$0} ?? "",row.active ? "Сейчас":""].filter{!$0.isEmpty}.joined(separator:", "))
                }
            }
        }.frame(width:width,alignment:.top)
    }
    private func shortRoom(_ value:String)->String {
        let rooms=value.components(separatedBy:" / ").filter{!$0.isEmpty}
        guard rooms.count>1 else{return value}
        // Retain a concrete room plus the number of other actual rooms.
        return rooms[0]+" +\(rooms.count-1)"
    }
    private func shortDetail(_ value:String)->String {
        let changed=value.hasSuffix(" · Замена")
        let name=changed ? String(value.dropLast(" · Замена".count)):value
        let distinct=Set(name.components(separatedBy:" / ").map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty})
        if distinct.count>1 {
            let subjects=JournalRussian.count(distinct.count,"предмет","предмета","предметов")
            return changed ? subjects+"\nЗамена":subjects
        }
        if entry.kind == .week {return weekRowCopy(value)}
        let words=name.split(separator:" ")
        if let first=words.first,first.count<=12 {
            let prefix=String(first)+(words.count>1 ? "…":"")
            return changed ? prefix+"\nЗамена":prefix
        }
        return safeRowFallback(value)
    }
    private func weekRowCopy(_ value:String)->String {
        // The 67.92pt Medium detail band cannot fit "Не опубликовано"
        // or its single unbroken second word. Preserve the same state
        // in two complete, shorter words; accessibility keeps the original.
        value == "Не опубликовано" ? "Нет\nпубликации":shortState(value)
    }
    private func safeRowFallback(_ value:String)->String {
        if entry.kind == .week {return weekRowCopy(value)}
        if value.hasSuffix(" · Замена"){return "Замена"}
        if entry.kind == .tasks{return "Задание"}
        if entry.kind == .absences{return "Пропуск"}
        return "Предмет"
    }
    private func rowLabelAlternative(_ value:String)->String {
        // Zero monthly/semester absences has the real compact label;
        // the wider label remains the VoiceOver value.
        entry.kind == .absences && value == "За семестр" ? "Семестр":value
    }
    private func finiteRow(_ r:JournalLine,fg:Color,width:CGFloat,height:CGFloat)->some View {
        let w=max(0,width-14),h=max(0,height-6),parts=(entry.kind == .absences ? r.label.components(separatedBy:" · "):[r.label])
        let secondary=parts.count==2 ? parts[1]:r.auxiliary
        let hasDetail = !r.detail.isEmpty
        // A single zero-absence summary has ample room for the original
        // semester label (56.5pt intrinsic), rather than squeezing it
        // into the 42pt compact column meant for ordinary absence rows.
        let minimum:CGFloat=entry.kind == .absences && r.label == "За семестр" ? 62:
            (entry.kind == .week ? 54:(entry.kind == .now || entry.kind == .schedule ? 44:42))
        let fraction:CGFloat=entry.kind == .week ? 0.42:(entry.kind == .now || entry.kind == .schedule ? 0.35:0.32)
        let leftW=hasDetail ? min(max(minimum,w*fraction),min(88,w-5)):w
        let rightW=max(0,w-leftW-5)
        let titleH=secondary == nil ? h : max(12,h*0.52)
        return HStack(alignment:.center,spacing:hasDetail ? 5:0) {
            VStack(alignment:.leading,spacing:0) {
                region("row-label",leftW,titleH,bottom:secondary != nil,center:secondary == nil) {
                    fittedText(parts.first ?? r.label,alternative:rowLabelAlternative(parts.first ?? r.label),size:window ? 11:12,style:.caption,weight:.semibold,wrap:false).monospacedDigit()
                }
                if let sub=secondary {
                    region("row-secondary",leftW,max(0,h-titleH)) {
                        fittedText(sub,alternative:sub.contains("\n") ? String(sub.split(separator:"\n").last ?? Substring(sub)):shortRoom(sub),size:window ? 10:11,style:.caption2,weight:.regular).foregroundStyle(fg.opacity(0.80))
                    }
                }
            }
            if hasDetail {
                region("row-detail",rightW,h,center:true) {
                    fittedText(r.detail,alternative:shortDetail(r.detail),size:window ? 11:13,style:.headline,weight:.semibold,lastAlternative:safeRowFallback(r.detail))
                }
            }
        }.padding(.horizontal,7).padding(.vertical,3).frame(width:width,alignment:.center).contentShape(Rectangle())
    }
    private func fittedDigits(_ size:CGFloat)->some View {
        ViewThatFits(in:[.horizontal,.vertical]) {
            reading(size).fixedSize()
            reading(max(22,size-5)).dynamicTypeSize(.xSmall ... .xxxLarge).fixedSize()
            reading(max(22,size*0.72)).dynamicTypeSize(.large).fixedSize()
            reading(max(18,size*0.55)).dynamicTypeSize(.large).fixedSize()
        }
    }
    private func measuredMetric(width:CGFloat,height:CGFloat)->some View {
        Group {
            if card.reading.isEmpty {
                region("hint",width,height){fittedHint(card.hint,alternative:shortHint)}
            } else if card.hint.isEmpty && card.unit.isEmpty {
                region("metricValue",width,height,bottom:true){fittedDigits(window ? 54:65)}
            } else {
                // All readings, including H:MM, reserve the entire metric
                // height. The old stacked 46.5pt value hit a 32pt band on
                // both real simulators.
                let nominal:CGFloat=window ? (card.reading.count>=4 ? 42:54):65
                let fraction=min(0.58,max(0.31,0.22+CGFloat(card.reading.count)*0.075))
                let valueW=min(width*fraction,max(36,CGFloat(card.reading.count)*nominal*0.55+8))
                let sideW=max(0,width-valueW-6)
                let unitH:CGFloat=card.unit.isEmpty ? 0:22
                let between:CGFloat=unitH>0 && !card.hint.isEmpty ? 3:0
                let hintH:CGFloat=card.hint.isEmpty ? 0:min(36,max(0,height-unitH-between))
                HStack(alignment:.bottom,spacing:6) {
                    region("metricValue",valueW,height,bottom:true){fittedDigits(nominal)}
                    VStack(alignment:.leading,spacing:between) {
                        if unitH>0 {region("unit",sideW,unitH){fittedText(card.unit,alternative:card.unit,size:11,style:.caption,weight:.bold,wrap:false)
                            .padding(.horizontal,8).padding(.vertical,4).background(ink.opacity(mono ? 0.07:0.13),in:RoundedRectangle(cornerRadius:10))}}
                        if hintH>0 {region("hint",sideW,hintH,bottom:true){fittedHint(card.hint,alternative:shortHint)}}
                    }
                }
            }
        }
    }
    private func mediumFace(width:CGFloat,height:CGFloat)->some View {
        let leftW=max(0,width*0.51),rightW=max(0,width-10-leftW)
        let railH:CGFloat=showsRail ? 28:0,gradeH:CGFloat=showsGradeScale ? 4:0
        let headH:CGFloat=min(36,height*0.32)
        let metricH=max(0,height-headH-railH-gradeH-3*CGFloat(1+(showsRail ? 1:0)+(showsGradeScale ? 1:0)))
        return HStack(alignment:.top,spacing:10) {
            VStack(alignment:.leading,spacing:3) {
                region("head",leftW,headH){boundedHead(width:leftW,height:headH,showBadge:true)}
                region("reading",leftW,metricH,bottom:true){measuredMetric(width:leftW,height:metricH)}
                if showsRail {region("rail",leftW,railH){rail}}
                if showsGradeScale {region("gradeScale",leftW,gradeH){gradeScale}}
            }
            VStack(alignment:.leading,spacing:4) {
                if showsRefresh || showsChanges {
                    HStack(spacing:4) {
                        if showsChanges {region("changes",52,44){changes}}
                        Spacer(minLength:0)
                        if showsRefresh {region("refresh",44,44){refresh}}
                    }.frame(height:44)
                }
                let rowsH=max(0,height-((showsRefresh || showsChanges) ? 48:0))
                if entry.kind == .actions && !safe {
                    region("actions",rightW,rowsH){measuredRows(width:rightW,height:rowsH,minRow:32,limit:3)}
                } else {
                    measuredRows(width:rightW,height:rowsH,minRow:32,limit:scheduleRows ? 4:(showsRefresh ? 2:3))
                }
            }
        }.frame(width:width,alignment:.topLeading)
    }
    private func expandedHome(width:CGFloat,height:CGFloat)->some View {
        let gap:CGFloat=5,headH:CGFloat=min(52,height*0.17)
        let hasMetric = !card.reading.isEmpty || !card.hint.isEmpty
        // The wide iPad family has less vertical space than Large. Its
        // short non-timer schedule count does not need the full 70pt band:
        // give four real lesson rows their normal readable height instead.
        let metricCap:CGFloat=entry.kind == .schedule && width>=400 && card.rows.count>=4 ? 60:70
        let metricH:CGFloat=hasMetric ? min(metricCap,height*0.23):0
        let railH:CGFloat=showsRail ? 33:0,gradeH:CGFloat=showsGradeScale ? 4:0
        let target=entry.kind == .grades ? card.hintTitle:nil
        let targetH:CGFloat=target == nil ? 0:20
        let footerH:CGFloat=showsFooter ? 43:0
        let fixed=[headH,metricH,railH,gradeH,targetH,footerH].filter{$0>0}
        let rowsH=max(0,height-fixed.reduce(0,+)-gap*CGFloat(fixed.count))
        return VStack(alignment:.leading,spacing:gap) {
            wideHeader(width:width,height:headH)
            if hasMetric {region("reading",width,metricH){measuredMetric(width:width,height:metricH)}}
            if showsRail {region("rail",width,railH){rail}}
            if showsGradeScale {region("gradeScale",width,gradeH){gradeScale}}
            if let target {region("goal",width,targetH){fittedText(target,alternative:"Цель",size:12,style:.caption)}}
            if !card.rows.isEmpty && rowsH>=33 {
                if entry.kind == .actions && !safe {
                    region("actions",width,rowsH){measuredRows(width:width,height:rowsH,minRow:33,limit:3)}
                } else {measuredRows(width:width,height:rowsH,minRow:33,limit:scheduleRows ? 4:7)}
            } else if rowsH>0 && showsFooter {Color.clear.frame(height:rowsH)}
            if showsFooter {region("footer",width,footerH){footer}}
        }.frame(width:width,alignment:.topLeading)
    }
    private func accessoryDigits(_ size:CGFloat)->some View {
        ViewThatFits(in:[.horizontal,.vertical]) {
            reading(size).fixedSize()
            reading(size-4).dynamicTypeSize(.xSmall ... .xxxLarge).fixedSize()
            reading(size-8).dynamicTypeSize(.large).fixedSize()
            reading(14).dynamicTypeSize(.large).fixedSize()
        }
    }
    private func accessoryReadout(_ height:CGFloat)->some View {
        let bounded=max(14,min(22,floor((height-2)/1.448)))
        return ViewThatFits(in:[.horizontal,.vertical]) {
            intrinsicReadout(25,unitSize:11,stacked:false,centered:true)
            intrinsicReadout(22,unitSize:11,stacked:false,centered:true).dynamicTypeSize(.xSmall ... .xxxLarge)
            intrinsicReadout(bounded,unitSize:11,stacked:false,centered:true).dynamicTypeSize(.large)
            intrinsicReadout(max(14,bounded-3),unitSize:10,stacked:false,centered:true).dynamicTypeSize(.large)
        }
    }
    @ViewBuilder private var accessoryFace:some View {
        switch family {
        case .accessoryInline:
            // The system owns the inline accessory's typography and color.
            Text(JournalInlineCopy.make(card,entry.kind)).font(.caption.weight(.semibold))
                .dynamicTypeSize(.xSmall ... .xxxLarge).lineLimit(1).minimumScaleFactor(0.8)
        case .accessoryCircular:
            GeometryReader { g in
                ZStack {
                    AccessoryWidgetBackground()
                    let w=max(0,g.size.width-6),h=max(0,g.size.height-6)
                    region("accessoryPrimary",w,h) {
                        if JournalTimerFont.isCountdown(card,entry.kind) {
                            accessoryDigits(25).frame(maxWidth:.infinity,maxHeight:.infinity)
                        } else if !card.reading.isEmpty {
                            fittedText(card.reading,alternative:card.reading,size:25,style:.headline,weight:.bold,wrap:false)
                                .monospacedDigit().widgetAccentable().frame(maxWidth:.infinity,maxHeight:.infinity)
                        } else {Image(systemName:entry.kind.symbol).font(.system(size:20,weight:.semibold))
                            .widgetAccentable().frame(maxWidth:.infinity,maxHeight:.infinity)}
                    }
                }.frame(width:g.size.width,height:g.size.height)
            }
        default:
            GeometryReader { g in
                let w=max(0,g.size.width-4),h=max(0,g.size.height-4)
                let hasReading = !card.reading.isEmpty
                let topH=min(26,h*0.37),bottomH=max(0,h-topH-2)
                VStack(alignment:.leading,spacing:2) {
                    region("accessoryContext",w,topH) {
                        fittedText(hasReading ? phaseTitle:card.eyebrow,alternative:entry.kind.title,size:12,style:.caption2,weight:.semibold,wrap:false)
                    }
                    region("accessoryPrimary",w,bottomH) {
                        if JournalTimerFont.isCountdown(card,entry.kind) {
                            accessoryReadout(bottomH)
                        } else {
                            fittedText(hasReading ? JournalInlineCopy.make(card,entry.kind):card.title,
                                alternative:hasReading ? card.reading:(card.isPrivate ? "Данные скрыты":entry.kind.title),
                                size:19,style:.headline,weight:.bold).monospacedDigit().widgetAccentable()
                        }
                    }
                }.frame(width:w,height:h,alignment:.topLeading).padding(2)
            }
        }
    }
    var body: some View {
        Group {
            if accessory { accessoryFace.accessibilityElement(children:.ignore).accessibilityLabel([card.eyebrow,card.title,card.reading,card.unit,card.hint].filter{!$0.isEmpty}.joined(separator:", ")) }
            else {
                GeometryReader { g in
                    ZStack {
                        if renderedMotif != .solid {
                            Canvas { ctx,size in
                                JournalWidgetMotif.draw(renderedMotif,in:ctx,size:size,ink:ink)
                            }.accessibilityHidden(true).allowsHitTesting(false)
                        }
                        let pad:CGFloat=compact ? 12:15
                        let w=max(0,g.size.width-2*pad),h=max(0,g.size.height-2*pad)
                        region("viewport",w,h) {
                            Group {
                            if accessible {accessibleHome(width:w,height:h)}
                            else if compact {smallFace(width:w,height:h)}
                            else if family == .systemMedium {if card.rows.isEmpty {smallFace(width:w,height:h)} else {mediumFace(width:w,height:h)}}
                            else {expandedHome(width:w,height:h)}
                            }.fixedSize(horizontal:false,vertical:true)
                        }.padding(pad)
                    }.frame(width:g.size.width,height:g.size.height,alignment:.topLeading)
                }.foregroundStyle(ink).privacySensitive(card.sensitive)
            }
        }.widgetURL(tap)
    }
}
#if JOURNAL_WIDGET_PROBE
struct JournalWidgetProbeView: View {
    let entry:JournalWidgetEntry,family:WidgetFamily,mode:WidgetRenderingMode,showsBackground:Bool
    var body: some View {
        let face=JournalWidgetFace(entry:entry,family:family,mode:mode,showsBackground:showsBackground)
        ZStack{face.background;face}
    }
}
#endif
