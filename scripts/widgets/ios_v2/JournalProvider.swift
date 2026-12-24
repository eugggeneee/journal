import WidgetKit
import SwiftUI
import AppIntents

struct JournalWidgetEntry: TimelineEntry {
    let date: Date, kind: JournalBoard, options: JournalBoardOptions
    // A separate sanitized fallback is used by contexts with a removed
    // widget container (e.g. StandBy), not simply a differently tinted home UI.
    let card: JournalCardModel, safeCard: JournalCardModel
    let stats: [JournalLine]
    var snapshot: Bool = false
    static func projected(date:Date,kind:JournalBoard,options:JournalBoardOptions,
                          home:JournalBoardData?,lock:JournalBoardData?,canRefresh:Bool) -> Self {
        let stamp=WidgetRefreshCore.ms(date)
        let h=(!options.hidePersonal && home?.scope == "home") ? home:nil
        let l=lock?.scope=="lock" ? lock:nil
        var c=JournalContent.make(kind,h ?? l,now:stamp,options:options,safe:h==nil)
        if !canRefresh { c.refreshID=nil }
        let safe=JournalContent.make(kind,l,now:stamp,options:options,safe:true)
        let personal=h?.personalAllowed == true && stamp < (h?.validUntilMs ?? 0) ? h?.personal:nil
        var stats=[JournalLine]()
        if kind == .now,options.statistics,let p=personal {
            if let g=p.grades,let avg=g.average,avg.isFinite,(1...10).contains(avg) {
                stats.append(.init(label:"Средний балл",detail:"≈"+String(format:"%.2f",avg).replacingOccurrences(of:".",with:","),link:"grades"))
            }
            if let a=p.absences,a.month==JournalContent.deviceMonth(stamp) {stats.append(.init(label:"Пропуски",detail:"\(a.monthHours) ч",link:"absences"))}
            if let t=p.tasks {stats.append(.init(label:"Задания",detail:"\(t.count)",link:"tasks"))}
        }
        return Self(date:date,kind:kind,options:options,card:c,safeCard:safe,stats:stats)
    }

}
struct JournalBoardProvider<Configuration: WidgetConfigurationIntent & JournalInstanceOptions>: AppIntentTimelineProvider {
    typealias Intent = Configuration
    typealias Entry = JournalWidgetEntry
    let kind: JournalBoard

    func placeholder(in context: Context) -> Entry { sample(date:Date(),options:.init()) }
    func snapshot(for configuration: Intent, in context: Context) async -> Entry {
        let o=configuration.options
        if context.isPreview { return sample(date:Date(),options:o) }
        return timelineValues(options:o,family:context.family,now:Date()).entries[0]
    }
    func timeline(for configuration: Intent,in context: Context) async -> Timeline<Entry> {
        timelineValues(options:configuration.options,family:context.family,now:Date())
    }
    private func sample(date: Date, options: JournalBoardOptions) -> Entry {
        // Gallery placeholder is deterministic example data, never a real person's records.
        var m=JournalCardModel(eyebrow:kind.title,title:"Добавьте виджет",reading:"",unit:"",hint:"Для просмотра откройте Journal",link:kind.rawValue)
        switch kind {
        case .now: m.eyebrow="Пара № 2"; m.title="Математика";m.reading="40";m.unit="мин";m.hint="До конца пары"
        case .schedule:m.title="Расписание на день";m.reading="4";m.unit="пары";m.hint="Первая в 08:20"
        case .tasks:m.title="Ближайшие сроки";m.reading="3";m.hint="К сдаче"
        case .grades:m.title="Средний балл";m.reading="≈8,50";m.hint="По 4 отметкам"
        case .absences:m.title="Пропуски за месяц";m.reading="2";m.unit="ч";m.hint="До лимита: "+JournalRussian.hours(8)
        case .week:m.title="Неделя занятий";m.reading="12";m.unit="пар";m.hint="По расписанию"
        case .actions: m=JournalContent.make(.actions,nil,now:WidgetRefreshCore.ms(date),options:options,safe:true)
        }
        m.numeric = !m.reading.isEmpty
        m.eyebrow = "Пример · " + m.eyebrow
        var safe=m
        if kind == .now {safe.title="Пара № 2"}
        else if [.tasks,.grades,.absences].contains(kind) {
            safe.title="Данные скрыты";safe.reading="";safe.unit="";safe.hint="Посмотреть в Journal";safe.numeric=false;safe.rows=[]
        }
        let card=options.hidePersonal ? safe:m
        return Entry(date:date,kind:kind,options:options,card:card,safeCard:safe,stats:[],snapshot:true)
    }
    private func timelineValues(options:JournalBoardOptions,family:WidgetFamily,now:Date) -> Timeline<Entry> {
        let limit=JournalWidgetBoundary.projectionLimit, safeOnly=options.hidePersonal || JournalFamilies.accessory.contains(family)
        func decode(_ bytes:Data?,scope:String)->JournalBoardData? {
            guard let bytes,bytes.count<=limit,let d=try? JSONDecoder().decode(JournalBoardData.self,from:bytes),
                  d.schema==2,d.scope==scope else {return nil};return d
        }
        let base=WidgetStore.file, raw=base.flatMap{try? Data(contentsOf:$0,options:.mappedIfSafe)}
        let safe=decode(raw,scope:"lock")
        var home:JournalBoardData?
        if !safeOnly, let raw, let folder=base?.deletingLastPathComponent(), safe != nil {
            home=decode(WidgetRefreshStore.home(raw,folder:folder),scope:"home")
            if home?.epoch != safe?.epoch { home=nil }
        }
        let ms=WidgetRefreshCore.ms(now)
        let safeData=safe
        let config = (!safeOnly && (kind == .now || kind == .schedule || kind == .week)) ? raw.flatMap{ WidgetRefreshStore.config(snapshot:$0) }:nil
        if let h=home { home=JournalNativeRefresh.merge(h,config:config,folder:base?.deletingLastPathComponent(),at:ms) }
        let dates = JournalTimelineMoments.forWidget(kind,data:home ?? safe,now:ms,minuteTicks:kind == .now)
        var entries=[Entry]()
        for stamp in dates {
            var e=Entry.projected(date:WidgetRefreshCore.date(stamp),kind:kind,options:options,home:home,lock:safeData,canRefresh:config != nil)
            if let id=e.card.refreshID,config?.scope(id)==nil {
                var c=e.card;c.refreshID=nil
                e=Entry(date:e.date,kind:kind,options:options,card:c,safeCard:e.safeCard,stats:e.stats)
            }
            entries.append(e)
        }
        let last=entries.last?.date ?? now
        let rolling = kind == .now ? now.addingTimeInterval(90*60) : now.addingTimeInterval(8*60*60)
        let refreshAt = last > now.addingTimeInterval(300) ? min(rolling,last.addingTimeInterval(-120)) : now.addingTimeInterval(900)
        return Timeline(entries:entries,policy:.after(refreshAt))
    }
}
