import SwiftUI
import WidgetKit

private func inkColor(_ v:UInt32) -> Color {
    Color(red:Double((v>>16)&255)/255,green:Double((v>>8)&255)/255,blue:Double(v&255)/255)
}
private func journalFont(_ size:CGFloat,_ style:Font.TextStyle = .body,_ weight:Font.Weight = .regular) -> Font {
    .custom("RobotoFlex-Regular",size:size,relativeTo:style).weight(weight)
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
    private var safe:Bool { accessory || !showsBackground || entry.options.hidePersonal }
    private var card:JournalCardModel { safe ? entry.safeCard:entry.card }
    private var mono:Bool { mode != .fullColor || entry.options.color == .clear || entry.options.color == .tinted }
    private var ink:Color { mono ? .primary : inkColor(entry.options.color.rgb.1) }
    private var paper:Color { mono ? (mode == .fullColor ? Color(uiColor:.systemBackground):.black) : inkColor(entry.options.color.rgb.0) }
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
    private func titleText(_ title:String,size:CGFloat,lines:Int=2) -> some View {
        ViewThatFits(in:.vertical) {
            Text(title).font(journalFont(size,.headline,.bold)).fixedSize(horizontal:false,vertical:true)
            Text(title).font(journalFont(max(10,size-2),.subheadline,.semibold)).fixedSize(horizontal:false,vertical:true)
            Text("Открыть в Journal").font(journalFont(max(10,size-2),.subheadline,.semibold)).fixedSize(horizontal:false,vertical:true)
        }.frame(maxHeight:CGFloat(lines)*(size+4)*(accessible ? 1.65:1),alignment:.topLeading)
         .accessibilityLabel(title)
    }
    // Keep an actual cached/refresh status visible beside the date. On a
    // medium widget a shorter *date* is enough; never abbreviate the status.
    private func mediumEyebrow() -> some View {
        let compactLabel: String = {
            guard let date=card.refreshID else {return card.eyebrow}
            let full=JournalContent.dateLabel(date,weekday:true)
            guard card.eyebrow.hasPrefix(full),let comma=full.firstIndex(of:",") else {return card.eyebrow}
            return String(full[...comma])+" "+JournalContent.shortDate(date)+String(card.eyebrow.dropFirst(full.count))
        }()
        return ViewThatFits(in:.horizontal) {
            Text(card.eyebrow).fixedSize(horizontal:true,vertical:false)
            if compactLabel != card.eyebrow {Text(compactLabel).fixedSize(horizontal:true,vertical:false)}
            Text(compactLabel.replacingOccurrences(of:" · ",with:"\n")).fixedSize(horizontal:false,vertical:true)
        }.font(journalFont(11,.caption2,.semibold)).multilineTextAlignment(.leading)
            .foregroundStyle(ink.opacity(0.82)).accessibilityLabel(card.eyebrow)
    }
    private func rowTitle(_ title:String,size:CGFloat) -> some View {
        ViewThatFits(in:.horizontal) {
            Text(title).font(journalFont(size,.headline,.bold)).fixedSize(horizontal:true,vertical:false)
            Text(title).font(journalFont(max(10,size-1),.subheadline,.semibold)).fixedSize(horizontal:true,vertical:false)
            titleText(title,size:size,lines:2)
        }.multilineTextAlignment(.leading).accessibilityLabel(title)
    }
    private func badge(_ size:CGFloat) -> some View {
        ZStack {
            JournalRosette().fill(ink).widgetAccentable()
            if let b=card.badge { Text(b).font(journalFont(size*0.49,.caption,.bold)).monospacedDigit() }
            else { Image(systemName:entry.kind.symbol).font(.system(size:size*0.44,weight:.bold)) }
        }.foregroundStyle(paper).frame(width:size,height:size).accessibilityHidden(true)
    }
    private func head(_ size:CGFloat) -> some View {
        HStack(alignment:.top,spacing:6) {
            if !accessible { badge(size) }
            VStack(alignment:.leading,spacing:1) {
                if family == .systemMedium && (entry.kind == .now || entry.kind == .schedule) {
                    mediumEyebrow()
                } else {
                    Text(card.eyebrow).font(journalFont(window ? 11:13,.caption2,.semibold)).foregroundStyle(ink.opacity(0.82))
                }
                titleText(card.title,size:window ? 15:18)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }
    @ViewBuilder private func reading(_ size:CGFloat) -> some View {
        if !card.reading.isEmpty {
            let t=card.reading.reduce(Text(verbatim:"")) { partial,c in
                let digit=("0123456789:").contains(c)
                return partial + Text(String(c)).font(digit ? .custom("JournalTimerDigits-Regular",size:size,relativeTo:.largeTitle) : journalFont(size*0.55,.title,.bold))
            }
            t.lineLimit(1).minimumScaleFactor(0.60).monospacedDigit().widgetAccentable()
                .contentTransition(reduceMotion ? .identity:.numericText(countsDown:entry.kind == .now))
                .accessibilityLabel(card.spokenReading ?? [card.reading,card.unit].filter{!$0.isEmpty}.joined(separator:" "))
        }
    }
    private func chip(_ value:String,_ strong:Bool) -> some View {
        Text(value).font(journalFont(window ? 11:12,.caption,.bold)).multilineTextAlignment(.leading)
            .foregroundStyle(strong && !mono ? paper:ink)
            .padding(.horizontal,8).padding(.vertical,4)
            .background((strong && !mono ? ink:ink.opacity(strong ? 0.23:0.13)),in:RoundedRectangle(cornerRadius:10,style:.continuous))
    }
    // The medium face has only ~157pt in its leading column. The timer's
    // intrinsic width must be reserved *before* suggesting a place for chips.
    // These are complete candidate layouts, not a cropped or shrinking digit.
    private func mediumScheduleLine(_ size:CGFloat) -> some View {
        HStack(alignment:.lastTextBaseline,spacing:5) {
            reading(size).fixedSize(horizontal:true,vertical:false).layoutPriority(2)
            if !card.unit.isEmpty {chip(card.unit,false).fixedSize(horizontal:true,vertical:false)}
        }.fixedSize(horizontal:true,vertical:false)
    }
    private func mediumScheduleHint() -> some View {
        ViewThatFits(in:.vertical) {
            Text(card.hint).font(journalFont(11,.caption,.bold)).fixedSize(horizontal:false,vertical:true)
            Text(card.hint).font(journalFont(10,.caption,.semibold)).fixedSize(horizontal:false,vertical:true)
            if entry.kind == .now,let qualifier=card.hintTitle,!qualifier.isEmpty {
                // In a narrow column the actual phase still explains the
                // countdown. Keep the true deadline on its own line if it fits;
                // VoiceOver below always retains the entire original hint.
                let prefix=qualifier+" · "
                if card.hint.hasPrefix(prefix) {
                    Text(qualifier+"\n"+String(card.hint.dropFirst(prefix.count)))
                        .font(journalFont(10,.caption,.semibold)).fixedSize(horizontal:false,vertical:true)
                }
                Text(qualifier).font(journalFont(10,.caption,.semibold)).fixedSize(horizontal:false,vertical:true)
            }
            Text("В Journal").font(journalFont(10,.caption,.semibold)).fixedSize(horizontal:false,vertical:true)
        }.frame(maxHeight:28,alignment:.topLeading)
            .multilineTextAlignment(.leading).foregroundStyle(mono ? ink:paper)
            .padding(.horizontal,8).padding(.vertical,4)
            .background((mono ? ink.opacity(0.23):ink),in:RoundedRectangle(cornerRadius:10,style:.continuous))
            .accessibilityLabel(card.hint)
    }
    private func mediumScheduleStack(_ size:CGFloat) -> some View {
        VStack(alignment:.leading,spacing:2) {
            if !card.reading.isEmpty {
                ViewThatFits(in:.horizontal) {
                    mediumScheduleLine(size)
                    mediumScheduleLine(max(32,size-5))
                    VStack(alignment:.leading,spacing:0) {
                        reading(max(32,size-5)).fixedSize(horizontal:true,vertical:false)
                        if !card.unit.isEmpty {chip(card.unit,false)}
                    }
                }
            }
            if !card.hint.isEmpty {mediumScheduleHint().frame(maxWidth:.infinity,alignment:.leading)}
        }.fixedSize(horizontal:false,vertical:true)
    }
    private func mediumScheduleReadout() -> some View {
        let size:CGFloat=card.reading.count>=4 ? 38:43
        return ViewThatFits(in:.vertical) {
            mediumScheduleStack(size)
            mediumScheduleStack(size-4)
            // A two-column arrangement remains useful in an especially short
            // vertical proposal. Its digits still have an intrinsic width.
            HStack(alignment:.bottom,spacing:4) {
                if !card.reading.isEmpty {reading(max(32,size-4)).fixedSize(horizontal:true,vertical:false).layoutPriority(2)}
                VStack(alignment:.leading,spacing:2) {
                    if !card.unit.isEmpty {chip(card.unit,false)}
                    if !card.hint.isEmpty {mediumScheduleHint()}
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }
    private func numberBlock(wide:Bool) -> some View {
        Group {
            if family == .systemMedium && !accessible && (entry.kind == .now || entry.kind == .schedule) {
                mediumScheduleReadout()
            } else if wide && !accessible {
                HStack(alignment:.bottom,spacing:6) {
                    reading(window ? (card.reading.count>=4 ? 42:54):65)
                    VStack(alignment:.leading,spacing:3) {
                        if !card.unit.isEmpty { chip(card.unit,false) }
                        if !card.hint.isEmpty {chip(card.hint,true)}
                    }.layoutPriority(1)
                }
            } else {
                VStack(alignment:.leading,spacing:3) {
                    HStack(alignment:.lastTextBaseline,spacing:5) { reading(compact ? 53:42); if !card.unit.isEmpty { Text(card.unit).font(journalFont(12,.caption,.bold)) } }
                    if !card.hint.isEmpty {
                        if compact && card.refreshID != nil && !safe {
                            HStack(spacing:4){ chip(card.hint,true);Spacer(minLength:0);refresh }
                        } else {chip(card.hint,true)}
                    }
                }
            }
        }
    }
    private func visible(_ capacity:Int) -> [Int] {
        let n=card.rows.count
        guard n>0,capacity>0 else{return []}
        let start = min(max(0,(activeRow ?? 0)-1), max(0,n-capacity))
        return Array(start..<min(start+capacity,n))
    }
    private func rows(_ capacity:Int) -> some View {
        VStack(spacing:4) {
            ForEach(visible(capacity),id:\.self) { i in
                let row=card.rows[i], on=(i==activeRow), fill=on ? (mono ? ink.opacity(0.23):ink) : ink.opacity(0.11)
                let fg = on && !mono ? paper:ink
                Group {
                    if let link=row.link,let url=JournalWidgetRoute.url(link), !compact {
                        Link(destination:url) { rowLabel(row,fg:fg) }
                    } else {rowLabel(row,fg:fg)}
                }.foregroundStyle(fg).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                 .background(fill,in:RoundedRectangle(cornerRadius:window ? 14:11,style:.continuous))
                 .accessibilityElement(children:.combine).accessibilityLabel([row.speech ?? row.label,row.detail,row.auxiliary.map{"аудитория "+$0} ?? "",row.active ? "Сейчас":""].filter{!$0.isEmpty}.joined(separator:", "))
            }
        }
    }
    private func rowLabel(_ row:JournalLine,fg:Color) -> some View {
        let parts = family == .systemMedium && entry.kind == .absences
            ? row.label.components(separatedBy:" · ") : [row.label]
        return HStack(spacing:5) {
            VStack(alignment:.leading,spacing:1) {
                Text(parts.first ?? row.label).font(journalFont(window ? 11:12,.caption,.semibold)).monospacedDigit()
                if parts.count==2 {Text(parts[1]).font(journalFont(10,.caption2,.regular)).foregroundStyle(fg.opacity(0.80)).monospacedDigit()}
                if let aux=row.auxiliary {Text(aux).font(journalFont(window ? 10:11,.caption2,.regular)).foregroundStyle(fg.opacity(0.80))}
            }.fixedSize(horizontal:false,vertical:true).frame(minWidth:26,alignment:.leading)
            if !row.detail.isEmpty {
                if family == .systemMedium {rowTitle(row.detail,size:11)}
                else {titleText(row.detail,size:window ? 11:13,lines:2)}
            }
        }.padding(.horizontal,7).padding(.vertical,3).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
    }
    @ViewBuilder private var rail:some View {
        if !card.segments.isEmpty && (entry.kind == .now || entry.kind == .schedule) {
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
    @ViewBuilder private var footer:some View {
        if !safe && entry.options.statistics && !entry.stats.isEmpty && !window && !accessible {
            HStack(spacing:4) {
                ForEach(Array(entry.stats.enumerated()),id:\.offset) { _,r in
                    VStack(alignment:.leading,spacing:2) {
                        Text(r.label).font(journalFont(9,.caption2,.medium));Text(r.detail).font(journalFont(14,.footnote,.bold)).monospacedDigit()
                    }.padding(7).frame(maxWidth:.infinity,alignment:.leading)
                     .background(ink.opacity(0.11),in:RoundedRectangle(cornerRadius:10))
                }
            }.privacySensitive()
        }
    }
    @ViewBuilder private var changes:some View {
        if let key=card.changesLink,let url=JournalWidgetRoute.url(key),!safe {
            Link(destination:url) {
                Label(family == .systemMedium ? String(card.changeCount) : JournalRussian.count(card.changeCount,"изменение","изменения","изменений"),systemImage:"arrow.triangle.2.circlepath")
                    .font(journalFont(11,.caption,.bold)).fixedSize(horizontal:family == .systemMedium,vertical:false).padding(.horizontal,7).padding(.vertical,4)
                    .background(ink.opacity(0.13),in:Capsule())
            }.accessibilityLabel("Изменения расписания: \(card.changeCount)")
        }
    }
    @ViewBuilder private var refresh:some View {
        if !safe,let id=card.refreshID {
            Button(intent:JournalWidgetRefreshIntent(key:id == JournalContent.dayID(card.nowMs,offset:1) ? "tomorrow":"day",displayed:id)) {
                Image(systemName:"arrow.clockwise").font(.system(size:15,weight:.semibold))
                    .frame(width:28,height:28).background(ink.opacity(0.13),in:Circle())
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Обновить расписание")
        }
    }
    @ViewBuilder private var accessoryFace:some View {
        switch family {
        case .accessoryInline:
            Text([card.title,card.reading,card.unit].filter{!$0.isEmpty}.joined(separator:" "))
        case .accessoryCircular:
            ZStack { AccessoryWidgetBackground()
                if !card.reading.isEmpty { Text(card.reading).font(.headline).monospacedDigit().minimumScaleFactor(0.76).lineLimit(1) }
                else {Image(systemName:entry.kind.symbol).widgetAccentable()}
            }
        default:
            VStack(alignment:.leading,spacing:1) {
                Text(card.eyebrow).font(.caption2.weight(.semibold))
                Text((card.reading.isEmpty ? card.title : card.reading+" "+card.unit)).font(.headline).monospacedDigit().widgetAccentable()
                if !card.hint.isEmpty {Text(card.hint).font(.caption2)}
            }
        }
    }
    var body: some View {
        Group {
            if accessory { accessoryFace.accessibilityElement(children:.ignore).accessibilityLabel([card.eyebrow,card.title,card.reading,card.unit,card.hint].filter{!$0.isEmpty}.joined(separator:", ")) }
            else {
                GeometryReader { g in
                    ZStack {
                        if entry.options.illustrations && !mono && showsBackground {
                            Canvas { ctx,size in
                                for (p,a) in JournalWidgetMotif.paths(in:CGRect(origin:.zero,size:size)) {ctx.fill(p,with:.color(ink.opacity(a)))}
                            }.accessibilityHidden(true).allowsHitTesting(false)
                        }
                        let pad=compact ? 12.0:15.0
                        if accessible && window {
                            // On small system canvases reserve the limited space for one
                            // useful state plus its primary value, not several shrunken rows.
                            VStack(alignment:.leading,spacing:3) {
                                titleText(card.title,size:14)
                                Spacer(minLength:0)
                                if !card.reading.isEmpty {
                                    HStack(alignment:.lastTextBaseline,spacing:4) {
                                        reading(compact ? 29:35)
                                        if !card.unit.isEmpty {Text(card.unit).font(.caption.bold())}
                                    }
                                } else {titleText(card.hint,size:12)}
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(pad)
                        } else if family == .systemMedium && !card.rows.isEmpty {
                            HStack(alignment:.top,spacing:10) {
                                VStack(alignment:.leading,spacing:3) {head(29);Spacer(minLength:1);numberBlock(wide:true);rail;gradeScale}
                                    .frame(width:max(90,(g.size.width-2*pad)*0.51),alignment:.leading)
                                if card.refreshID != nil && !safe {
                                    VStack(spacing:4) {
                                        HStack(spacing:4) {
                                            if card.changesLink != nil {changes}
                                            Spacer(minLength:0);refresh
                                        }
                                        rows(2)
                                    }
                                } else {rows(3)}
                            }.padding(pad)
                        } else if compact {
                            VStack(alignment:.leading,spacing:2) {
                                head(27);Spacer(minLength:1)
                                if card.changesLink != nil && card.reading.isEmpty {changes}
                                numberBlock(wide:false)
                                gradeScale
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(pad)
                        } else {
                            VStack(alignment:.leading,spacing:accessible ? 3:7) {
                                HStack(alignment:.top) { head(32);changes;refresh }
                                if !card.reading.isEmpty || !card.hint.isEmpty { numberBlock(wide:true) }
                                rail
                                gradeScale
                                if let target=card.hintTitle,entry.kind == .grades,!accessible {
                                    Text(target).font(journalFont(12,.caption,.semibold))
                                }
                                if !card.rows.isEmpty {
                                    rows(accessible ? min(2,card.rows.count) : min(7,max(2,Int((g.size.height-165)/38))))
                                } else { Spacer(minLength:0) }
                                footer
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(pad)
                        }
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
