import Foundation

/// Russian cardinal nouns: 11–14 override the final digit, including 111–114.
enum JournalRussian {
    static func plural(_ n:Int,_ one:String,_ few:String,_ many:String)->String {
        let v=n.magnitude, lastTwo=v%100
        if (11...14).contains(lastTwo) { return many }
        switch v%10 { case 1:return one;case 2...4:return few;default:return many }
    }
    static func count(_ n:Int,_ one:String,_ few:String,_ many:String)->String {
        "\(n) "+plural(n,one,few,many)
    }
    static func lessons(_ n:Int)->String { count(n,"пара","пары","пар") }
    static func hours(_ n:Int)->String { count(n,"час","часа","часов") }
    static func duration(_ minutes:Int)->String {
        let value=max(0,minutes),h=value/60,m=value%60
        return [h>0 ? hours(h):"",m>0 || h==0 ? count(m,"минута","минуты","минут"):""].filter{!$0.isEmpty}.joined(separator:" ")
    }
}
enum JournalBoard: String, CaseIterable {
    case now, schedule, tasks, grades, absences, week, actions
    var kind: String { "Journal.v2." + rawValue }
    var title: String {
        switch self { case .now:return "Сейчас"; case .schedule:return "Расписание"; case .tasks:return "Задания"
        case .grades:return "Отметки"; case .absences:return "Пропуски"; case .week:return "Неделя"; case .actions:return "Действия" }
    }
    var symbol: String {
        switch self { case .now:return "clock"; case .schedule:return "calendar"; case .tasks:return "checklist"
        case .grades:return "star"; case .absences:return "calendar.badge.minus"; case .week:return "calendar.day.timeline.left"; case .actions:return "square.and.pencil" }
    }
}
enum JournalAppearance: String, CaseIterable, Codable {
    case dark, light, amoled, graphite, teal, rose, purple, tinted, clear
    var rgb: (UInt32, UInt32) {
        switch self {
        case .dark:return (0x3A4279,0xDDE1FF); case .light:return (0xE4E6FF,0x2B3470)
        case .amoled:return (0x000000,0xDDE1FF); case .graphite:return (0x24252C,0xE3E1E9)
        case .teal:return (0x00504A,0x9EF2E6); case .rose:return (0x72374A,0xFFD9E0)
        case .purple:return (0x57366B,0xF6D9FF); case .tinted:return (0x17181D,0xFFFFFF)
        case .clear:return (0x3B3F52,0xFFFFFF)
        }
    }
}
/// Stable per-instance backgrounds. The optional selector distinguishes
/// already-installed configurations from an explicit new choice.
enum JournalMotif: String, CaseIterable, Codable {
    case original="01",orbit="02",petals="03",tide="04",fold="05",ribbons="06"
    case bloom="07",cloud="08",slice="09",echo="10",solid="solid"

    static func effective(_ choice:JournalMotif?,legacy:Bool=true)->Self {
        choice ?? (legacy ? .original:.solid)
    }
}
struct JournalBoardOptions: Hashable {
    var color = JournalAppearance.dark
    var motif = JournalMotif.original
    var rooms = true, times = true, statistics = true
    var hidePersonal = false, includePauses = true, showTomorrow = true
}
struct JournalBoardData: Decodable {
    let schema, epoch: Int
    let scope, studyDate, weekStart: String
    let validUntilMs: Int64
    let days: [String:Day]
    let personal: Personal?
    let personalAllowed, roomsAllowed: Bool?
    struct Day: Decodable {
        let startMs, endMs: Int64
        let status: JournalWidgetBoundary.DayStatus
        let verifiedAtMs: Int64?
        let timingValid: Bool
        let slots: [Slot]
        let changes: [Change]?
        var loading: Bool? = nil, warning: String? = nil
        var ordered: [Slot] { slots.sorted { ($0.number) < ($1.number) } }
    }
    struct Change: Decodable { let number: Int; let type: String }
    struct Slot: Decodable {
        let number: Int
        let startMs, endMs, breakStartMs, breakEndMs: Int64?
        let lunchInside, lunchAfter, changed: Bool?
        let gapBefore: JournalWidgetBoundary.Gap?
        let entries: [Lesson]?
        var roomLabel:String? {
            let places=(entries ?? []).compactMap(\.room).filter{!$0.isEmpty}.reduce(into:[String]()){if !$0.contains($1){$0.append($1)}}
            return places.isEmpty ? nil : places.joined(separator:" / ")
        }
        func text(rooms: Bool) -> String {
            let names = entries?.map(\.subject).filter { !$0.isEmpty }.joined(separator:" / ") ?? ""
            let locations = (entries ?? []).compactMap(\.room).filter { !$0.isEmpty }.reduce(into:[String]()) { a,r in if !a.contains(r) { a.append(r) } }
            return names.isEmpty ? "Пара № \(number)" : (rooms && !locations.isEmpty ? "\(names) · ауд. \(locations.joined(separator:" / "))" : names)
        }
    }
    struct Lesson: Decodable { let subject: String; let room: String? }
    struct Personal: Decodable { let asOfDate:String?; let tasks: Tasks?; let grades: Grades?; let absences: Absences? }
    struct Tasks: Decodable { let count, totalCount: Int; let items: [Task]; let dueDays: [String:Int]?; let overdue:Int? }
    struct Task: Decodable { let text: String; let subject: String?; let due: String? }
    struct Grades: Decodable { let count: Int; let average: Double?; let latest: [Grade]; let trend:Int?; let goals:[String:Goal]? }
    struct Goal:Decodable {let target:Double;let average:Double?}
    struct Grade: Decodable { let subject: String; let value: Double; let date: String; var kind: String? = nil }
    struct Absences: Decodable { let monthHours, monthLimit, semesterHours, semesterLimit: Int; let month, semesterStart, semesterEnd: String; let latest: [Absence]? }
    struct Absence: Decodable { let date:String;let hours:Int;let subject:String?;var excused:Bool? = nil }
}
struct JournalLine: Equatable {
    let label, detail: String
    var active = false
    var link: String?
    var auxiliary: String?
    var speech: String?
}
struct JournalCardModel {
    var eyebrow, title, reading, unit, hint, link: String
    var rows = [JournalLine]()
    var segments = [JournalDaySegment]()
    var nowMs: Int64 = 0
    var lastVerified: Int64?
    var refreshID: String?
    var isPrivate = false
    var numeric = false
    var sensitive = false
    var badge: String?
    var hintTitle: String?
    var activeRoom: String?
    var spokenReading:String?
    var gradeFraction:Double?
    var changesLink:String?
    var changeCount:Int = 0
}
enum JournalContent {
    static func clock(_ ms: Int64) -> String {
        let d = WidgetRefreshCore.localCalendar.dateComponents([.hour,.minute], from: WidgetRefreshCore.date(ms))
        return String(format:"%02d:%02d",d.hour ?? 0,d.minute ?? 0)
    }
    static func dayID(_ ms: Int64, offset: Int = 0) -> String {
        let c = WidgetRefreshCore.localCalendar
        let date = WidgetRefreshCore.date(ms)
        return WidgetRefreshCore.dayID(c.date(byAdding:.day,value:offset,to:date) ?? date)
    }
    static func deviceDate(_ ms:Int64) -> String {
        var c=Calendar(identifier:.gregorian);c.timeZone = .autoupdatingCurrent
        let comp=c.dateComponents([.year,.month,.day],from:WidgetRefreshCore.date(ms))
        return String(format:"%04d-%02d-%02d",comp.year ?? 0,comp.month ?? 0,comp.day ?? 0)
    }
    static func deviceMonth(_ ms:Int64)->String { String(deviceDate(ms).prefix(7)) }
    static func dateLabel(_ id:String,weekday:Bool=false)->String {
        guard JournalWidgetBoundary.dateID(id),let month=Int(id.dropFirst(5).prefix(2)),let day=Int(id.suffix(2)),(1...12).contains(month) else{return "Без даты"}
        let months=["января","февраля","марта","апреля","мая","июня","июля","августа","сентября","октября","ноября","декабря"]
        let value="\(day) "+months[month-1]
        if weekday,let date=WidgetRefreshCore.localCalendar.date(from:DateComponents(year:Int(id.prefix(4)),month:month,day:day)){
            return ["Вс","Пн","Вт","Ср","Чт","Пт","Сб"][WidgetRefreshCore.localCalendar.component(.weekday,from:date)-1]+", "+value
        }
        return value
    }
    static func shortDate(_ id: String) -> String {
        guard JournalWidgetBoundary.dateID(id) else { return "Без даты" }
        return String(id.suffix(2)) + "." + String(id.dropFirst(5).prefix(2))
    }
    static func state(_ s: JournalWidgetBoundary.DayStatus?) -> (String,String) {
        switch s {
        case .empty:return ("Выходной","Пар на этот день нет")
        case .possibleRest:return ("Возможно, выходной","Расписание пока не подтверждено")
        case .notPublished:return ("Не опубликовано","Проверьте расписание позже")
        case .groupMissing:return ("Группа не найдена","Проверьте выбранную группу")
        case .noGroup:return ("Выберите группу","Откройте настройки Journal")
        case .offline:return ("Нет сети","Нет сохранённого расписания")
        case .error:return ("Не удалось загрузить","Откройте Journal для проверки")
        case .archiveUnavailable:return ("Архив недоступен","Нет сохранённого расписания")
        default:return ("Расписания пока нет","Откройте Journal для проверки")
        }
    }
    static func number(_ n: Double) -> String { n.isFinite && n.rounded() == n && n>=Double(Int.min) && n<Double(Int.max) ? String(Int(n)) : String(format:"%.2f",n).replacingOccurrences(of:".",with:",") }
    static func make(_ board: JournalBoard, _ data: JournalBoardData?, now: Int64, options o: JournalBoardOptions, safe: Bool) -> JournalCardModel {
        var card=project(board,data,now:now,options:o,safe:safe)
        if let date=card.refreshID, let day=data?.days[date] {
            if cached(day,now:now) {card.eyebrow += " · Из кэша"}
            else if day.loading == true && day.status == .scheduled {card.eyebrow += " · Обновляем"}
        }
        return card
    }
    static func cached(_ day:JournalBoardData.Day,now:Int64)->Bool {
        if day.warning != nil {return true}
        guard day.status == .scheduled || day.status == .empty else{return false}
        guard let verified=day.verifiedAtMs else{return day.status == .scheduled}
        let (age,overflow)=now.subtractingReportingOverflow(verified)
        return overflow || age < 0 || age >= 1_200_000
    }
    private static func project(_ board: JournalBoard, _ data: JournalBoardData?, now: Int64, options o: JournalBoardOptions, safe: Bool) -> JournalCardModel {
        let today = dayID(now), tomorrow = dayID(now,offset:1)
        var m = JournalCardModel(eyebrow:board.title,title:"Откройте Journal",reading:"",unit:"",hint:"Нужна первая синхронизация",link:board.rawValue)
        m.nowMs = now; m.isPrivate = safe
        // Actions are always user-confirmed forms, and are useful even on a fresh install.
        if board == .actions {
            m.title = "Быстрая запись"; m.hint = "Выберите действие"
            if let data,data.schema==2,data.validUntilMs>now,let d=data.days[today] {
                if d.status == .scheduled && d.timingValid {
                    if let s=d.ordered.first(where:{ ($0.startMs ?? .max)<=now && now<($0.endMs ?? .min) &&
                        !($0.breakStartMs.map{$0<=now} == true && $0.breakEndMs.map{now<$0} == true) }) {
                        m.eyebrow=cached(d,now:now) ? "По расписанию · Из кэша":"Идёт сейчас";m.title=(safe || data.scope != "home") ? "Пара № \(s.number)" : s.text(rooms:false);m.badge=String(s.number)
                        m.reading=String(s.number);m.unit="номер пары";m.spokenReading="Пара номер \(s.number)"
                        m.hint="Быстрые действия";m.sensitive=data.scope=="home" && !safe
                    } else {m.title="Сейчас нет пары"}
                } else if d.status == .empty {m.title="Сейчас нет пары"}
                else if d.status == .noGroup {m.title="Выберите группу";m.hint="Записи доступны в Journal"}
                else {m.title=state(d.status).0}
                if cached(d,now:now),!m.eyebrow.hasSuffix(" · Из кэша") {m.eyebrow += " · Из кэша"}
            }
            m.rows = [.init(label:"Отметка",detail:"",link:"addGrade"), .init(label:"Пропуск",detail:"",link:"addAbsence"), .init(label:"Пометка",detail:"",link:"addMark")]
            return m
        }
        guard let data, data.schema == 2, data.validUntilMs > now else {
            if data != nil { m.title = "Обновите данные"; m.hint = "Откройте Journal для синхронизации" }
            return m
        }
        if data.days[today]?.status == .noGroup {
            (m.title,m.hint)=state(.noGroup);m.link=board.rawValue;return m
        }
        if [.grades,.absences,.tasks].contains(board) && (safe || data.scope != "home" || data.personalAllowed != true) {
            m.title = "Данные скрыты"; m.hint = "Посмотреть в Journal"; return m
        }
        if board == .grades, let g = data.personal?.grades {
            m.sensitive = true; m.title = "Средний балл"; m.hint = JournalRussian.count(g.count,"отметка","отметки","отметок")
            if let subject=g.latest.first?.subject,let goal=g.goals?[subject],let current=goal.average,current < goal.target {
                m.eyebrow="Ниже цели по предмету";m.hintTitle=subject+" · цель "+number(goal.target)
            } else if g.trend==1 { m.eyebrow="Средний балл растёт" }
            else if g.trend == -1 { m.eyebrow="Средний балл снизился" }
            else { m.eyebrow="Успеваемость" }
            if let a = g.average, a.isFinite, (1...10).contains(a) { m.gradeFraction=a/10; m.reading = "≈" + String(format:"%.2f",a).replacingOccurrences(of:".",with:","); m.numeric = true }
            else { m.title = "Нет отметок"; m.hint = "Добавьте первую отметку" }
            m.rows = g.latest.filter{$0.value.isFinite && (1...10).contains($0.value)}.map {
                .init(label:number($0.value)+($0.kind.map{!$0.isEmpty ? " · "+$0:""} ?? ""),detail:$0.subject,link:"grades")
            }
            return m
        }
        if board == .tasks, let t = data.personal?.tasks {
            m.sensitive = true; m.title = t.totalCount == 0 ? "Нет заданий" : t.count == 0 ? "Всё сделано" : "Ближайшие сроки"
            m.reading = String(t.count); m.numeric = true; m.hint = t.totalCount == 0 ? "Добавьте первое задание" : t.count == 0 ? "Нет открытых заданий" : "К сдаче"
            if t.count>0 {
                let local=deviceDate(now), due=t.dueDays ?? [:]
                var overdue=0
                if let baseline=data.personal?.asOfDate,baseline<=local {
                    overdue=(t.overdue ?? 0)+due.filter{$0.key>=baseline && $0.key<local}.values.reduce(0,+)
                }
                let dueToday=due[local] ?? 0
                if overdue>0 {m.title="Срок прошёл";m.hint="Просрочено: \(overdue)"}
                else if dueToday>0 {m.title="Срок сегодня";m.hint="На сегодня: \(dueToday)"}
                else if let date=due.keys.filter({$0>local && (due[$0] ?? 0)>0}).sorted().first { m.title="Ближайший срок";m.hint=dateLabel(date) }
                m.unit=JournalRussian.plural(t.count,"задание","задания","заданий")
            }
            m.rows = t.items.map { .init(label:$0.due.map(shortDate) ?? "Без срока",detail:$0.text,link:"tasks") }
            return m
        }
        if board == .absences, let a = data.personal?.absences {
            m.sensitive = true
            guard a.month == deviceMonth(now) else { m.title="Данные за прошлый месяц"; m.hint="Откройте Journal"; return m }
            m.eyebrow = "Неуважительные пропуски"
            m.title = a.monthHours==0 ? "Без неуважительных пропусков" : "Всё под контролем"
            if a.monthLimit>0,a.monthHours>a.monthLimit {m.title="Лимит превышен"}
            else if a.monthLimit>0,a.monthHours==a.monthLimit {m.title="Лимит достигнут"}
            else if a.monthLimit==10,a.monthHours>=7 {m.title="Близко к лимиту"}
            m.reading=String(a.monthHours); m.unit=JournalRussian.plural(a.monthHours,"час","часа","часов");m.spokenReading=JournalRussian.hours(a.monthHours);m.numeric=true
            m.hint = a.monthLimit > 0 ? (a.monthHours > a.monthLimit ? "Сверх лимита: \(a.monthHours-a.monthLimit) ч" : "До лимита: "+JournalRussian.hours(a.monthLimit-a.monthHours)) : "Лимит не задан"
            m.rows = (a.latest ?? []).map { row in
                let reason = row.excused.map{$0 ? "уваж.":"неуваж."} ?? "не указ."
                return .init(label:"\(row.hours) ч · "+shortDate(row.date)+"\n"+reason,detail:row.subject ?? "Пропуск",link:"absences",
                             speech:"\(JournalRussian.hours(row.hours)), "+dateLabel(row.date)+", "+(row.excused.map{$0 ? "уважительный пропуск":"неуважительный пропуск"} ?? "причина не указана"))
            }
            if m.rows.isEmpty { m.rows = [.init(label:"За семестр",detail:"\(a.semesterHours) ч",link:"absences")] }
            return m
        }
        // An incomplete private projection is not a schedule widget.
        if [.tasks,.grades,.absences].contains(board) {
            m.title="Нет данных";m.hint="Откройте Journal для обновления";return m
        }
        if board == .week {
            let c=WidgetRefreshCore.localCalendar, date=WidgetRefreshCore.date(now)
            let monday = -((c.component(.weekday,from:date)+5)%7)
            let mondayID = dayID(now,offset:monday)
            m.title = "Неделя занятий"; m.link = "week/" + mondayID; var total = 0, known = 0, studyDays=0
            var hasCache=false
            let titles=["Пн","Вт","Ср","Чт","Пт","Сб","Вс"]
            for i in 0..<7 {
                let id = dayID(now,offset:monday+i), d = data.days[id]
                if let d,cached(d,now:now) {hasCache=true}
                let isKnown = d?.status == .scheduled || d?.status == .empty
                if isKnown { total += d?.slots.count ?? 0; known += 1; if !(d?.slots.isEmpty ?? true){studyDays+=1} }
                let description = d?.status == .scheduled ? JournalRussian.lessons(d?.slots.count ?? 0) : state(d?.status).0
                m.rows.append(.init(label:titles[i]+" "+shortDate(id),detail:description,active:id==today,link:"schedule/"+id))
            }
            if known>0 {
                let until=dayID(now,offset:monday+6)
                m.title = mondayID.prefix(7)==until.prefix(7) ? String(Int(mondayID.suffix(2)) ?? 1)+"–"+dateLabel(until) : dateLabel(mondayID)+" – "+dateLabel(until)
                m.reading=String(total);m.unit=JournalRussian.plural(total,"пара","пары","пар");m.numeric=true
                m.hint = known<7 ? "По опубликованным дням" : studyDays==0 ? "Неделя без пар" : JournalRussian.count(studyDays,"учебный день","учебных дня","учебных дней")
            }
            else { m.title="Неделя не опубликована"; m.hint="Проверьте расписание позже" }
            if hasCache {m.eyebrow += " · Из кэша"}
            return m
        }
        var target = today
        if let d = data.days[today], o.showTomorrow, d.status == .scheduled, d.timingValid,
           !d.slots.isEmpty, d.slots.allSatisfy({ $0.endMs != nil }), let end = d.slots.compactMap(\.endMs).max(), now >= end { target=tomorrow }
        let d = data.days[target]
        m.link = board == .now && target == today ? "now" : "schedule/" + target
        m.refreshID=target; m.lastVerified=d?.verifiedAtMs
        // Even a confirmed day off / unpublished tomorrow must identify
        // the actual target instead of looking like today's rest card.
        if target == tomorrow {m.eyebrow="Завтра · "+shortDate(target)}
        if !safe,data.scope=="home",let changes=d?.changes, !changes.isEmpty {
            m.changesLink="changes/"+target; m.changeCount=changes.count
        }
        guard let d, d.status == .scheduled, !d.slots.isEmpty else {
            if d?.loading == true { m.title="Загрузка расписания"; m.hint="Получаем данные" }
            else { (m.title,m.hint)=state(d?.status) }
            return m
        }
        let slots = d.ordered
        let discloseSubjects = !safe && data.scope == "home"
        let showRooms = o.rooms && discloseSubjects && data.roomsAllowed == true
        func subject(_ slot:JournalBoardData.Slot,rooms:Bool=false)->String {
            discloseSubjects ? slot.text(rooms:rooms && showRooms) : "Пара № \(slot.number)"
        }
        let active = d.timingValid ? slots.first { ($0.startMs ?? .max) <= now && now < ($0.endMs ?? .min) } : nil
        // A scheduled slot is still the progress rail's active cell on its
        // internal break, but its class is not actually in session.
        let rowActive = active.flatMap { slot -> Int? in
            if let a=slot.breakStartMs,let b=slot.breakEndMs,a<=now,now<b {return nil}
            return slot.number
        }
        m.segments = JournalDaySegment.make(d)
        let changed = discloseSubjects ? Set((d.changes ?? []).map(\.number)) : Set<Int>()
        m.rows = slots.map { s in
            let mark = discloseSubjects && (s.changed == true || changed.contains(s.number))
            let label = o.times ? s.startMs.map(clock) ?? "Пара \(s.number)" : "Пара \(s.number)"
            return JournalLine(label:label,detail:subject(s) + (mark ? " · Замена" : ""),active:s.number==rowActive,link:"schedule/"+target,auxiliary:showRooms ? s.roomLabel:nil)
        }
        m.sensitive = data.scope == "home" && !safe
        if board == .schedule || target == tomorrow {
            if target != tomorrow {m.eyebrow = dateLabel(target,weekday:true)}
            m.title = target == tomorrow ? "Расписание на завтра" : "Расписание на сегодня"
            m.reading = String(slots.count); m.numeric=true; m.unit = JournalRussian.plural(slots.count,"пара","пары","пар"); m.badge=String(Int(target.suffix(2)) ?? 0); m.hint = changed.isEmpty ? (slots.first?.startMs.map{ "Начало в "+clock($0) } ?? "Без времени звонков") : JournalRussian.count(changed.count,"изменение","изменения","изменений")
            if d.timingValid,let finish=slots.compactMap(\.endMs).max(){ m.title=JournalRussian.lessons(slots.count)+" до "+clock(finish) }
            else if target==today {m.title="Расписание на сегодня"}
            return m
        }
        func timer(_ end: Int64?, _ label: String) {
            m.title=label
            guard let end, end > now else { return }
            let n = Int(ceil(Double(end-now)/60_000))
            m.reading = n > 60 ? String(format:"%d:%02d",n/60,n%60) : String(n)
            m.unit = n > 60 ? "ч:мин" : "мин"; m.spokenReading=JournalRussian.duration(n);m.numeric=true
        }
        if let s = active, let end=s.endMs {
            m.title=subject(s); m.badge=String(s.number);m.activeRoom=showRooms ? s.roomLabel:nil
            if let a = s.breakStartMs, let b=s.breakEndMs, o.includePauses, now < b && a < b {
                if now >= a { timer(b,s.lunchInside == true ? "Обед" : "Перерыв") }
                else { timer(a,s.lunchInside == true ? "До обеда" : "До перерыва") }
            } else { timer(end,"До конца пары") }
            let qualifier=m.title, until: Int64? = o.includePauses && s.breakStartMs != nil && s.breakEndMs != nil && now<(s.breakEndMs ?? 0) ? (now<(s.breakStartMs ?? 0) ? s.breakStartMs:s.breakEndMs):end
            m.hintTitle=qualifier; m.hint = qualifier + (until.map { " · "+clock($0) } ?? "")
            let inBreak=(s.breakStartMs.map{$0<=now} ?? false) && (s.breakEndMs.map{now<$0} ?? false)
            m.title = subject(s)
            m.eyebrow = inBreak ? (s.lunchInside==true ? "Обед":"Перерыв") : "Идёт сейчас"
        } else if d.timingValid, let next=slots.filter({ ($0.startMs ?? .min) > now }).min(by:{ ($0.startMs ?? .max)<($1.startMs ?? .max) }) {
            let seg = m.segments.first { $0.number == nil && $0.start <= now && now < $0.end }
            if let seg { timer(next.startMs,seg.label) } else { timer(next.startMs,"До первой пары") }
            m.hint=subject(next,rooms:showRooms)
        } else if d.timingValid, let end=slots.compactMap(\.endMs).max(), now >= end {
            m.title="Пары закончились"; m.hint="Последний звонок в "+clock(end)
        } else { m.title="Нет времени звонков"; m.hint="Расписание пар доступно" }
        return m
    }
}
