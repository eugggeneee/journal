import Foundation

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
struct JournalBoardOptions: Hashable {
    var color = JournalAppearance.dark
    var illustrations = true, rooms = true, times = true, statistics = true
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
        func text(rooms: Bool) -> String {
            let names = entries?.map(\.subject).filter { !$0.isEmpty }.joined(separator:" / ") ?? ""
            let locations = (entries ?? []).compactMap(\.room).filter { !$0.isEmpty }.reduce(into:[String]()) { a,r in if !a.contains(r) { a.append(r) } }
            return names.isEmpty ? "Пара № \(number)" : (rooms && !locations.isEmpty ? "\(names) · ауд. \(locations.joined(separator:" / "))" : names)
        }
    }
    struct Lesson: Decodable { let subject: String; let room: String? }
    struct Personal: Decodable { let tasks: Tasks?; let grades: Grades?; let absences: Absences? }
    struct Tasks: Decodable { let count, totalCount: Int; let items: [Task]; let dueDays: [String:Int]? }
    struct Task: Decodable { let text: String; let subject: String?; let due: String? }
    struct Grades: Decodable { let count: Int; let average: Double?; let latest: [Grade] }
    struct Grade: Decodable { let subject: String; let value: Double; let date: String }
    struct Absences: Decodable { let monthHours, monthLimit, semesterHours, semesterLimit: Int; let month, semesterStart, semesterEnd: String; let latest: [Absence]? }
    struct Absence: Decodable { let date:String;let hours:Int;let subject:String? }
}
struct JournalLine: Equatable {
    let label, detail: String
    var active = false
    var link: String?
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
    static func deviceMonth(_ ms:Int64) -> String {
        var c=Calendar(identifier:.gregorian);c.timeZone = .autoupdatingCurrent
        let comp=c.dateComponents([.year,.month],from:WidgetRefreshCore.date(ms))
        return String(format:"%04d-%02d",comp.year ?? 0,comp.month ?? 0)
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
    static func number(_ n: Double) -> String { n.rounded() == n ? String(Int(n)) : String(format:"%.2f",n).replacingOccurrences(of:".",with:",") }
    static func make(_ board: JournalBoard, _ data: JournalBoardData?, now: Int64, options o: JournalBoardOptions, safe: Bool) -> JournalCardModel {
        var card=project(board,data,now:now,options:o,safe:safe)
        if let date=card.refreshID, let day=data?.days[date] {
            let age=day.verifiedAtMs.map{now-$0}
            if day.warning != nil || day.status == .scheduled && (age.map{$0 < 0 || $0 >= 1_200_000} ?? false) {
                card.eyebrow += " · Из кэша"
            } else if day.loading == true && day.status == .scheduled {card.eyebrow += " · Обновляем"}
        }
        return card
    }
    private static func project(_ board: JournalBoard, _ data: JournalBoardData?, now: Int64, options o: JournalBoardOptions, safe: Bool) -> JournalCardModel {
        let today = dayID(now), tomorrow = dayID(now,offset:1)
        var m = JournalCardModel(eyebrow:board.title,title:"Откройте Journal",reading:"",unit:"",hint:"Нужна первая синхронизация",link:board.rawValue)
        m.nowMs = now; m.isPrivate = safe
        // Actions are always user-confirmed forms, and are useful even on a fresh install.
        if board == .actions {
            m.title = "Быстрая запись"; m.hint = "Выберите действие"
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
        if [.grades,.absences,.tasks].contains(board) && (safe || data.scope != "home" || data.personal == nil) {
            m.title = "Данные скрыты"; m.hint = "Посмотреть в Journal"; return m
        }
        if board == .grades, let g = data.personal?.grades {
            m.sensitive = true; m.title = "Средний балл"; m.hint = "Отметок: \(g.count)"
            if let a = g.average, a.isFinite, (1...10).contains(a) { m.reading = "≈" + String(format:"%.2f",a).replacingOccurrences(of:".",with:","); m.numeric = true }
            else { m.title = "Нет отметок"; m.hint = "Добавьте первую отметку" }
            m.rows = g.latest.map { .init(label:number($0.value),detail:$0.subject,link:"grades") }
            return m
        }
        if board == .tasks, let t = data.personal?.tasks {
            m.sensitive = true; m.title = t.totalCount == 0 ? "Нет заданий" : t.count == 0 ? "Всё сделано" : "Ближайшие сроки"
            m.reading = String(t.count); m.numeric = true; m.hint = t.totalCount == 0 ? "Добавьте первое задание" : t.count == 0 ? "Нет открытых заданий" : "К сдаче"
            m.rows = t.items.map { .init(label:$0.due.map(shortDate) ?? "Без срока",detail:$0.text,link:"tasks") }
            return m
        }
        if board == .absences, let a = data.personal?.absences {
            m.sensitive = true
            guard a.month == deviceMonth(now) else { m.title="Данные за прошлый месяц"; m.hint="Откройте Journal"; return m }
            m.title="Пропуски за месяц"; m.reading=String(a.monthHours); m.unit="ч"; m.numeric=true
            m.hint = a.monthLimit > 0 ? (a.monthHours > a.monthLimit ? "Сверх лимита: \(a.monthHours-a.monthLimit) ч" : "Осталось \(a.monthLimit-a.monthHours) ч") : "Лимит не задан"
            m.rows = (a.latest ?? []).map { .init(label:"\($0.hours) ч · "+shortDate($0.date),detail:$0.subject ?? "Пропуск",link:"absences") }; if m.rows.isEmpty { m.rows = [.init(label:"За семестр",detail:"\(a.semesterHours) ч",link:"absences")] }
            return m
        }
        if board == .week {
            let c=WidgetRefreshCore.localCalendar, date=WidgetRefreshCore.date(now)
            let monday = -((c.component(.weekday,from:date)+5)%7)
            let mondayID = dayID(now,offset:monday)
            m.title = "Неделя занятий"; m.link = "week/" + mondayID; var total = 0, known = 0
            let titles=["Пн","Вт","Ср","Чт","Пт","Сб","Вс"]
            for i in 0..<7 {
                let id = dayID(now,offset:monday+i), d = data.days[id]
                let isKnown = d?.status == .scheduled || d?.status == .empty
                if isKnown { total += d?.slots.count ?? 0; known += 1 }
                let description = d?.status == .scheduled ? "Пар: \(d?.slots.count ?? 0)" : state(d?.status).0
                m.rows.append(.init(label:titles[i]+" "+shortDate(id),detail:description,active:id==today,link:"schedule/"+id))
            }
            if known > 0 { m.reading=String(total); m.numeric=true; m.hint=known<7 ? "По опубликованным дням" : "Пар за неделю" }
            else { m.title="Неделя не опубликована"; m.hint="Проверьте расписание позже" }
            return m
        }
        var target = today
        if let d = data.days[today], o.showTomorrow, d.status == .scheduled, d.timingValid,
           !d.slots.isEmpty, d.slots.allSatisfy({ $0.endMs != nil }), let end = d.slots.compactMap(\.endMs).max(), now >= end { target=tomorrow }
        let d = data.days[target]
        m.link = board == .now && target == today ? "now" : "schedule/" + target
        m.refreshID=target; m.lastVerified=d?.verifiedAtMs
        if !safe,let changes=d?.changes, !changes.isEmpty {
            m.changesLink="changes/"+target; m.changeCount=changes.count
        }
        guard let d, d.status == .scheduled, !d.slots.isEmpty else {
            if d?.loading == true { m.title="Загрузка расписания"; m.hint="Получаем данные" }
            else { (m.title,m.hint)=state(d?.status) }
            return m
        }
        let slots = d.ordered
        let active = d.timingValid ? slots.first { ($0.startMs ?? .max) <= now && now < ($0.endMs ?? .min) } : nil
        m.segments = JournalDaySegment.make(d)
        let changed = Set((d.changes ?? []).map(\.number))
        m.rows = slots.map { s in
            let mark = s.changed == true || changed.contains(s.number)
            let label = o.times ? s.startMs.map(clock) ?? "Пара \(s.number)" : "Пара \(s.number)"
            return JournalLine(label:label,detail:s.text(rooms:o.rooms) + (mark ? " · Замена" : ""),active:s.number==active?.number,link:"schedule/"+target)
        }
        m.sensitive = data.scope == "home" && !safe
        if board == .schedule || target == tomorrow {
            m.eyebrow = target == tomorrow ? "Завтра" : board.title
            m.title = target == tomorrow ? "Расписание на завтра" : "Расписание на сегодня"
            m.reading = String(slots.count); m.numeric=true; m.unit = slots.count == 1 ? "пара" : (2...4).contains(slots.count) ? "пары" : "пар"; m.badge=String(Int(target.suffix(2)) ?? 0); m.hint = changed.isEmpty ? shortDate(target) : "Изменения: \(changed.count)"
            return m
        }
        func timer(_ end: Int64?, _ label: String) {
            m.title=label
            guard let end, end > now else { return }
            let n = Int(ceil(Double(end-now)/60_000))
            m.reading = n > 60 ? String(format:"%d:%02d",n/60,n%60) : String(n)
            m.unit = n > 60 ? "ч:мин" : "мин"; m.numeric=true
        }
        if let s = active, let end=s.endMs {
            m.title=s.text(rooms:false); m.hint=s.text(rooms:o.rooms); m.badge=String(s.number)
            if let a = s.breakStartMs, let b=s.breakEndMs, o.includePauses, now < b && a < b {
                if now >= a { timer(b,s.lunchInside == true ? "Обед" : "Перерыв") }
                else { timer(a,s.lunchInside == true ? "До обеда" : "До перерыва") }
            } else { timer(end,"До конца пары") }
            let qualifier=m.title, until: Int64? = o.includePauses && s.breakStartMs != nil && s.breakEndMs != nil && now<(s.breakEndMs ?? 0) ? (now<(s.breakStartMs ?? 0) ? s.breakStartMs:s.breakEndMs):end
            m.hintTitle=qualifier; m.hint = qualifier + (until.map { " · "+clock($0) } ?? "")
            let inBreak=(s.breakStartMs.map{$0<=now} ?? false) && (s.breakEndMs.map{now<$0} ?? false)
            m.title = s.text(rooms:false)
            m.eyebrow = inBreak ? (s.lunchInside==true ? "Обед":"Перерыв") : "Идёт сейчас"
        } else if d.timingValid, let next=slots.filter({ ($0.startMs ?? .min) > now }).min(by:{ ($0.startMs ?? .max)<($1.startMs ?? .max) }) {
            let seg = m.segments.first { $0.number == nil && $0.start <= now && now < $0.end }
            if let seg { timer(next.startMs,seg.label) } else { timer(next.startMs,"До первой пары") }
            m.hint=next.text(rooms:o.rooms)
        } else if d.timingValid, let end=slots.compactMap(\.endMs).max(), now >= end {
            m.title="Пары закончились"; m.hint="Последний звонок в "+clock(end)
        } else { m.title="Нет времени звонков"; m.hint="Расписание пар доступно" }
        return m
    }
}
