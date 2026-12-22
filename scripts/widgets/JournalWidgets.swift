import SwiftUI
import WidgetKit

private struct Snapshot: Decodable {
    let light, dark: [UInt32]
    let mode: Int
    let art: Bool
    let digitsOnly: Bool?
    let more: Bool?
    let frames: [Frame]

    struct Frame: Decodable {
        let at, until: Double
        let verified: [String: Double]?
        let cards: [String: [String]]
    }
}

private struct Entry: TimelineEntry {
    let date: Date
    let key: String
    var lines: [String]
    var end: Date?
    let snapshot: Snapshot?
    var refreshDate = ""
    var refreshEnabled = false
    var refreshStatus: WidgetRefreshCore.ResultCode?
    var refreshChecked: Date?
}

private struct Schedule: TimelineProvider {
    let key: String
    let title: String

    func placeholder(in context: Context) -> Entry {
        let examples = [
            "countdown": ["До обеда", "40", "Пара № 2 · 11:50", "Математика", "12:20 · Экономика"],
            "now": ["Математика", "11:50", "каб. 214 · до 11:50", "12:20 · Экономика · 305"],
            "bell": ["До звонка", "11:50", "Пара № 2"],
            "day": ["Сегодня","4","08:20 · Английский","10:10 · Математика","12:20 · Экономика","14:10 · Информатика"],
            "grades": [title,"8,56","Отметок: 25"],
            "next": ["Дальше · 12:20","305","Экономика"],
            "tomorrow": [title,"08:20","Физика · 312"],
            "finish": [title,"15:45","Осталось пар: 2"],
            "first": [title,"08:20","Физика · 312"],
            "remaining": [title,"2","Всего: 4","12:20 · Экономика","14:10 · Информатика"],
            "dueTomorrow": [title,"3","17 декабря"],
            "overdue": [title,"1","Проверьте задания"],
            "tasks": [title,"3","На завтра: 2","Схема","Эссе","Практикум"],
            "limits": [title,"4 ч","из 10 ч"],
            "goal": ["Физика","→ 9","Нужна одна десятка"],
            "add": [title,"+","Добавить"], "addGrade": [title,"+","Добавить"]
        ]
        return Entry(date: Date(), key: key, lines: examples[key] ?? [title,"2","Сегодня"], end: nil, snapshot: nil)
    }

    private func timeline(in family: WidgetFamily) -> [Entry] {
        let now = Date()
        let url = WidgetStore.file
        let data = url.flatMap { try? Data(contentsOf: $0) }
        let lockSurface = [WidgetFamily.accessoryInline, .accessoryCircular, .accessoryRectangular].contains(family)
        let projection = data.flatMap { bytes -> Data? in
            guard !lockSurface, let folder = url?.deletingLastPathComponent() else { return bytes }
            return WidgetRefreshStore.home(bytes, folder:folder)
        }
        let snapshot = projection.flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
        let style = snapshot.map { Snapshot(light: $0.light, dark: $0.dark, mode: $0.mode, art: $0.art, digitsOnly: $0.digitsOnly, more: $0.more, frames: []) }
        let calendar = WidgetRefreshCore.localCalendar
        let accessoryFamilies: [WidgetFamily] = [.accessoryInline, .accessoryCircular, .accessoryRectangular]
        let accessory = accessoryFamilies.contains(family)
        let refreshConfig = !accessory && WidgetRefreshCore.keys.contains(key)
            ? data.flatMap { WidgetRefreshStore.config(snapshot: $0) } : nil
        var results: [String: WidgetRefreshCore.Result] = [:]
        if let cfg = refreshConfig, let folder = url?.deletingLastPathComponent() {
            for day in cfg.days {
                if let scope = cfg.scope(day.date), let result = WidgetRefreshStore.read(scope: scope, folder: folder) {
                    results[day.date] = result
                }
            }
        }
        let cachedResults = results
        var entries: [Entry] = []
        func make(_ date: Date, _ frame: Snapshot.Frame?) -> Entry {
            let time = Date(timeIntervalSince1970: (frame?.until ?? 0) / 1000)
            let countdown = (key == "bell" || key == "now") && time > date
            let fallback = key.hasPrefix("add") ? [title,"+","Добавить"] : [title,"Откройте Journal","Первая загрузка"]
            if snapshot?.frames.isEmpty == true && !key.hasPrefix("add") {
                return Entry(date:date,key:key,lines:[title,"Выберите группу","Настройки"],end:nil,snapshot:style)
            }
            let card = frame?.cards[key]
            var lines = (card?.count ?? 0) >= 3 ? (card ?? fallback) : fallback
            if key == "countdown", time > date, (card?.count ?? 0) >= 3 {
                let left = Int(ceil(time.timeIntervalSince(date) / 60))
                lines[1] = left > 60 ? String(format: "%d:%02d", left / 60, left % 60) : String(left)
            }
            var entry = Entry(date: date, key: key, lines: lines,
                              end: countdown ? time : nil, snapshot: style)
            if key != "tasks", let stamp = frame?.verified?[key == "tomorrow" ? "tomorrow" : "day"] {
                let age = date.timeIntervalSince1970 * 1000 - stamp
                if age < 0 || age >= 1200000 { entry.lines[0] += " · Из кэша" }
            }
            let target = WidgetRefreshCore.target(date, key: key, calendar: calendar)
            let targetID = WidgetRefreshCore.dayID(target, calendar: calendar)
            entry.refreshDate = targetID
            let scope = refreshConfig?.scope(targetID)
            entry.refreshEnabled = scope?.dayStartMs == WidgetRefreshCore.ms(target)
            guard entry.refreshEnabled, let result = cachedResults[targetID],
                  result.checkedAtMs <= WidgetRefreshCore.ms(date) else { return entry }
            let baseline = refreshConfig?.days.first { $0.date == targetID }?.baseFetchMs ?? 0
            if result.checkedAtMs >= baseline {
                entry.refreshStatus = result.code
                entry.refreshChecked = WidgetRefreshCore.date(result.checkedAtMs)
            }
            guard (result.freshAtMs ?? 0) >= baseline, result.hasSchedule else { return entry }
            let clock = calendar.dateComponents([.hour, .minute], from: date)
            let minute = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
            let nextID = WidgetRefreshCore.dayID(WidgetRefreshCore.target(date, key: "tomorrow", calendar: calendar), calendar: calendar)
            let next = cachedResults[nextID].flatMap { item in
                let base = refreshConfig?.days.first { $0.date == nextID }?.baseFetchMs ?? 0
                return item.hasSchedule && (item.freshAtMs ?? 0) >= base ? item : nil
            }
            guard let card = WidgetRefreshCore.card(key, result: result, minute: minute, tomorrow: next,
                                                    baseTomorrow: frame?.cards["tomorrow"]) else { return entry }
            entry.lines = card.lines
            if !result.successful || WidgetRefreshCore.ms(date) - (result.freshAtMs ?? 0) >= 1200000 { entry.lines[0] += " · Из кэша" }
            if lines[0].hasSuffix(" · Изменения") { entry.lines[0] += " · Изменения" }
            let end = card.countdownUntil.flatMap { WidgetRefreshCore.absolute($0, scope: result.scope, calendar: calendar) }
            entry.end = key != "countdown" && (end ?? .distantPast) > date ? end : nil
            return entry
        }
        let frames = snapshot?.frames ?? []
        let ms = now.timeIntervalSince1970 * 1000
        var anchors = Set(frames.map(\.at).filter { $0 > ms })
        if key != "tasks" {
            for frame in frames {
                if let stamp = frame.verified?[key == "tomorrow" ? "tomorrow" : "day"], stamp+1200000 > ms {
                    anchors.insert(stamp+1200000)
                }
            }
        }
        if let cfg = refreshConfig {
            for day in cfg.days where Double(day.dayEndMs) > ms {
                anchors.insert(Double(day.dayStartMs))
                anchors.insert(Double(day.dayEndMs))
                if let record = cachedResults[day.date], record.hasSchedule {
                    let numbers = Set(record.slots.map(\.number))
                    for bell in day.bells where numbers.contains(bell.number) {
                        for minute in [bell.start, bell.breakStart, bell.breakEnd, bell.end].compactMap({ $0 }) {
                            if let instant = WidgetRefreshCore.absolute(minute, scope: record.scope, calendar: calendar) {
                                anchors.insert(Double(WidgetRefreshCore.ms(instant)))
                            }
                        }
                    }
                }
            }
        }
        let ticks = [ms] + anchors.filter { $0 > ms }.sorted()
        func append(_ stamp: Double) {
            let date = Date(timeIntervalSince1970: stamp / 1000)
            var entry = make(date, frames.last { $0.at <= stamp })
            // Keep subjects, rooms and notes out of accessory timeline entries.
            if accessory { entry.lines = Array(entry.lines.prefix(2)) }
            if key != "countdown", let last = entries.last, entry.lines == last.lines && entry.end == last.end &&
                entry.refreshDate == last.refreshDate && entry.refreshStatus == last.refreshStatus { return }
            entries.append(entry)
        }
        for (index, stamp) in ticks.enumerated() {
            append(stamp)
            guard key == "countdown" else { continue }
            if entries.count >= 150 { break }
            let date = Date(timeIntervalSince1970: stamp / 1000)
            let dateID = WidgetRefreshCore.dayID(date, calendar: calendar)
            let baseline = refreshConfig?.days.first { $0.date == dateID }?.baseFetchMs ?? 0
            var end = frames.last { $0.at <= stamp }?.until ?? 0
            if let result = cachedResults[dateID], result.hasSchedule,
               (result.freshAtMs ?? 0) >= baseline {
                let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
                let targetMinute = WidgetRefreshCore.card(key, result: result, minute: minute)?.countdownUntil
                end = targetMinute.flatMap { WidgetRefreshCore.absolute($0, scope: result.scope, calendar: calendar) }
                    .map { Double(WidgetRefreshCore.ms($0)) } ?? 0
            }
            var tick = (floor(stamp / 60000) + 1) * 60000
            let limit = min(ticks.indices.contains(index + 1) ? ticks[index + 1] : end, end)
            while tick < limit && entries.count < 150 {
                append(tick)
                tick += 60000
            }
            if entries.count >= 150 { break }
        }
        return entries
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : timeline(in: context.family)[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entries = timeline(in: context.family)
        let policy: TimelineReloadPolicy
        if entries.first?.snapshot == nil {
            policy = .after(Date().addingTimeInterval(300))
        } else if key == "countdown" && entries.count >= 150 {
            policy = .after(entries[entries.count - 20].date)
        } else {
            policy = .atEnd
        }
        completion(Timeline(entries: entries, policy: policy))
    }
}

private struct StudyView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var rendering
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: Entry

    private var role: Int {
        switch entry.key {
        case "grades","recent","calendar","addGrade","bell": return 2
        case "tasks","note","goal","deadline","add","dueTomorrow","overdue": return 4
        case "day","tomorrow","limits","remaining": return 6
        default: return 0
        }
    }
    private var full: Bool { rendering == .fullColor }
    private var illustrated: Bool { entry.snapshot?.art ?? true }
    private var numeric: Bool {
        let s = entry.lines[1]
        return !s.isEmpty && s.allSatisfy { "0123456789:".contains($0) }
    }
    private var countdown: Bool { entry.key == "countdown" && numeric }
    private var minutes: Bool { countdown && !entry.lines[1].contains(":") }
    @ScaledMetric(relativeTo: .caption) private var scheduleTimeWidth: CGFloat = 44

    private func ui(_ size: CGFloat, relativeTo style: Font.TextStyle,
                    weight: Font.Weight = .regular) -> Font {
        .custom("RobotoFlex-Regular", size: size, relativeTo: style).weight(weight)
    }

    private func digits(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        .custom("JournalTimerDigits-Regular", size: size, relativeTo: style)
    }

    private func timerLabel(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Text {
        let numeral = Text(value).font(digits(size, relativeTo: style))
        guard minutes else { return numeral }
        let unit = Text(" мин").font(ui(size * 0.39, relativeTo: style, weight: .semibold))
        return Text("\(numeral)\(unit)")
    }

    private func color(_ index: Int) -> Color {
        guard full else {
            return index % 2 == 0 ? .primary.opacity(0.16) : .primary
        }
        let palette: [UInt32]
        if let s = entry.snapshot {
            palette = s.mode == 2 || (s.mode == 0 && scheme == .dark) ? s.dark : s.light
        } else {
            palette = [4291613942,4281811833,4283390866,4294967295,4294957043,4284235094,4294703359,4279966497]
        }
        guard palette.indices.contains(index) else { return .primary }
        let rgb = palette[index]
        return Color(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }
    private var showMinsk: Bool {
        (WidgetRefreshCore.keys.contains(entry.key) || entry.key == "note") && TimeZone.autoupdatingCurrent.identifier != "Europe/Minsk"
    }

    private var accessory: Bool {
        family == .accessoryInline || family == .accessoryCircular || family == .accessoryRectangular
    }

    private var refresh: Bool {
        !accessory && entry.refreshEnabled && WidgetRefreshCore.keys.contains(entry.key)
    }

    private var refreshSymbol: String {
        guard entry.refreshEnabled else { return "arrow.clockwise.circle" }
        switch entry.refreshStatus {
        case .updated, .unchanged: return "checkmark.circle"
        case .offline, .timeout, .invalid, .unpublished, .throttled: return "exclamationmark.circle"
        case nil: return "arrow.clockwise"
        }
    }

    private var refreshMessage: String {
        guard entry.refreshEnabled else { return "Проверка недоступна. Настройте Journal." }
        switch entry.refreshStatus {
        case .updated: return "Обновлено"
        case .unchanged: return "Без изменений"
        case .unpublished: return "Расписание ещё не опубликовано"
        case .throttled: return "Сайт временно ограничил запросы"
        case .offline, .timeout, .invalid: return "Не удалось обновить"
        case nil: return "Готово к проверке расписания"
        }
    }
    private var refreshValue: String {
        guard let checked = entry.refreshChecked else { return refreshMessage }
        let time = checked.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        return "\(refreshMessage). Проверено в \(time) по времени устройства."
    }
    private var timer: Bool { entry.key == "countdown" }
    private var tasks: Bool { entry.key == "tasks" }
    private var agenda: Bool { !timer && !tasks }
    private var value: String { entry.lines[1] }
    private var title: String { entry.lines[0] }
    private var shortTitle: String {
        if title.contains("Изменения") { return "Изменения" }
        if title.contains("Из кэша") { return "Из кэша" }
        return title
    }
    private var measure: String {
        if minutes { return value + " мин" }
        if entry.key == "day", let n = Int(value) {
            return n == 0 ? "Пар нет" : "\(n) " + (n == 1 ? "пара" : n < 5 ? "пары" : "пар")
        }
        return value
    }
    private var zone: some View {
        Text("По Минску").font(ui(11, relativeTo: .caption2, weight: .semibold))
            .accessibilityLabel("Время пар — по Минску")
    }
    private var summary: String {
        [title, measure, showMinsk ? "Время пар — по Минску" : ""].filter { !$0.isEmpty }.joined(separator: ". ")
    }

    @ViewBuilder private var lock: some View {
        switch family {
        case .accessoryInline:
            Text((showMinsk ? "Минск · " : "") + measure + " · " + shortTitle).lineLimit(1)
        case .accessoryCircular:
            VStack(spacing: 0) {
                if entry.snapshot?.digitsOnly != true && numeric && value != "0" {
                    Text(timer ? (minutes ? "мин" : "ч:мин") : entry.key == "day" ? "Сегодня" : "Завтра").font(.system(size:10))
                }
                Text(numeric && value != "0" ? value : measure)
                    .font(countdown && value != "0" ? digits(25, relativeTo: .title2)
                          : ui(numeric && value != "0" ? 26 : 12, relativeTo: .caption, weight: .bold))
                    .monospacedDigit().lineLimit(numeric ? 1 : 2)
                if showMinsk { Text("Минск").font(.system(size:10)) }
            }.padding(.horizontal,8).multilineTextAlignment(.center)
                .frame(maxWidth:.infinity,maxHeight:.infinity).clipShape(Circle())
        default:
            VStack(alignment:.leading,spacing:0) {
                Text(title).font(ui(12, relativeTo: .caption, weight: .bold))
                (countdown && value != "0" ? timerLabel(20, relativeTo: .title3)
                    : Text(measure).font(ui(20, relativeTo: .title3, weight: .bold)))
                    .monospacedDigit()
                if showMinsk { zone }
            }.lineLimit(1)
        }
    }

    private func action(_ retry: Bool) -> some View {
        Button(intent: JournalWidgetRefreshIntent(key: entry.key, displayed: entry.refreshDate)) {
            HStack(spacing:5) {
                Image(systemName:refreshSymbol).font(.system(size:19,weight:.semibold))
                if retry { Text("Обновить").font(ui(15, relativeTo: .subheadline, weight: .bold)) }
            }
            .frame(minWidth:44,minHeight:44).padding(.horizontal,retry ? 10 : 0)
            .foregroundStyle(color(3)).background(color(2),in:Capsule()).widgetAccentable()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.key == "tomorrow" ? "Обновить расписание на завтра" : "Обновить расписание на сегодня")
        .accessibilityValue(Text(refreshValue))
    }

    private func list(_ rows: [String], capacity: Int) -> some View {
        let count = min(rows.count,capacity)
        let active = rows.firstIndex { $0.hasPrefix("▸ ") } ?? 0
        let start = min(active,rows.count-count)
        return VStack(alignment:.leading,spacing:3) {
            ForEach(start..<(start+count), id:\.self) { i in
                let selected = rows[i].hasPrefix("▸ ")
                let parts = String(rows[i].dropFirst(selected ? 2 : 0)).components(separatedBy:" · ")
                HStack(spacing:6) {
                    if tasks {
                        Image(systemName:"circle").font(.caption).frame(width: 11).widgetAccentable()
                    } else if agenda {
                        Image(systemName:"play.fill").font(.caption2).frame(width: 11)
                            .widgetAccentable().opacity(selected ? 1 : 0)
                    }
                    if parts.count > 1 && !tasks && !(timer && i == 0) {
                        Text(parts[0]).font(ui(12, relativeTo: .caption, weight: .semibold))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(1)
                            .frame(width: scheduleTimeWidth, alignment: .leading).layoutPriority(1)
                    }
                    Text(tasks || parts.count == 1 || (timer && i == 0)
                         ? String(rows[i].dropFirst(selected ? 2 : 0)) : parts.dropFirst().joined(separator:" · "))
                        .font(ui(15, relativeTo: .subheadline, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(1)
                    Spacer(minLength:0)
                }
                .padding(.horizontal,6).frame(maxHeight:.infinity)
                .background(selected ? Color.primary.opacity(0.15) : .clear,
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityElement(children:.ignore)
                .accessibilityLabel((selected ? "Сейчас. " : "") + parts.joined(separator:", "))
            }
        }
    }

    private func home(_ size: CGSize) -> some View {
        let small = size.width < 230
        let tall = size.height > 240
        let empty = !numeric || value == "0"
        let rows = empty ? [] : Array(entry.lines.dropFirst(agenda ? 2 : 3))
        let limit = tall ? max(1,Int((size.height-98)/31)) : small ? 1 : 3
        let extra = rows.count - limit
        let standalone = refresh && (!small || empty)
        return VStack(alignment:.leading,spacing:tall ? 8 : 3) {
            HStack(spacing:5) {
                VStack(alignment:.leading,spacing:1) {
                    HStack(spacing:4) {
                        if illustrated && !small {
                            Image(systemName:tasks ? "checklist" : timer ? "clock.fill" : "calendar")
                                .widgetAccentable()
                        }
                        Text(small ? shortTitle : title).font(ui(15, relativeTo: .subheadline, weight: .bold))
                    }
                    HStack(spacing:5) {
                        if showMinsk { zone }
                        if let _ = entry.refreshStatus, !small { Text(refreshMessage).font(ui(11, relativeTo: .caption2)) }
                    }
                }
                Spacer(minLength:0)
                if !empty && (agenda || tasks) {
                    Text(measure).font(ui(small ? 17 : 25, relativeTo: .title2, weight: .bold))
                        .monospacedDigit().widgetAccentable()
                }
                if standalone && !empty { action(false) }
            }.frame(minHeight:small ? 28 : 40)
            if empty {
                Spacer(minLength:0)
                Text(value == "0" && tasks ? entry.lines[2] : measure)
                    .font(ui(17, relativeTo: .headline, weight: .bold)).lineLimit(2)
                if standalone { action(true) }
                else if entry.lines.count>2 && value != "0" { Text(entry.lines[2]).font(ui(12, relativeTo: .caption)) }
                Spacer(minLength:0)
            } else if timer {
                HStack(spacing:8) {
                    VStack(alignment:.leading,spacing:1) {
                        timerLabel(tall ? 54 : 36, relativeTo: .largeTitle)
                            .monospacedDigit().lineLimit(1).widgetAccentable()
                            .contentTransition(reduceMotion ? .identity : .numericText(countsDown:true))
                        Text(entry.lines[2]).font(ui(12, relativeTo: .caption, weight: .medium))
                    }
                    .frame(width: !tall && !small ? floor(size.width * 0.41) : nil, alignment: .leading)
                    if !tall && !small { list(rows,capacity:2) }
                }
                if tall || small { list(rows,capacity:tall ? 6 : 1) }
            } else {
                if tasks { Text(entry.lines[2]).font(ui(12, relativeTo: .caption, weight: .bold)) }
                if small && agenda, let item = rows.first(where: { $0.hasPrefix("▸ ") }) ?? rows.first {
                    let parts = item.replacingOccurrences(of:"▸ ",with:"").components(separatedBy:" · ")
                    VStack(alignment:.leading,spacing:1) {
                        HStack(spacing:4) {
                            Image(systemName:"play.fill").font(.caption2).frame(width: 11)
                                .opacity(item.hasPrefix("▸ ") ? 1 : 0)
                            Text(parts[0]).monospacedDigit().minimumScaleFactor(1)
                        }.font(ui(12, relativeTo: .caption, weight: .semibold))
                        Text(parts.dropFirst().joined(separator:" · "))
                            .font(ui(15, relativeTo: .subheadline, weight: .semibold)).lineLimit(2)
                    }.accessibilityElement(children:.combine)
                } else { list(rows,capacity:limit) }
                if extra>0 { Text("Ещё \(extra)").font(ui(11, relativeTo: .caption2, weight: .bold)) }
            }
            Spacer(minLength:0)
        }
        .lineLimit(1).minimumScaleFactor(0.74)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(color(role+1))
        .padding(small ? 13 : 16)
    }

    var body: some View {
        Group {
            if accessory {
                lock.minimumScaleFactor(0.55).accessibilityElement(children:.ignore).accessibilityLabel(summary)
            } else {
                GeometryReader { geo in home(geo.size) }
            }
        }
        .invalidatableContent(refresh)
        .containerBackground(for: .widget) {
            if full && !accessory { color(role) } else { Color.clear }
        }
        .widgetURL(URL(string:"journal-study://open/\(entry.key)"))
    }
}

private struct CardWidget {
    let key: String
    let title: String
    let galleryDescription: String
    @MainActor var configuration: some WidgetConfiguration {
        let lock = key != "tasks"
        let home: [WidgetFamily] = [.systemSmall,.systemMedium,.systemLarge,.systemExtraLarge]
        return StaticConfiguration(kind: "Journal." + key, provider: Schedule(key: key, title: title)) {
            StudyView(entry: $0)
        }
        .contentMarginsDisabled()
        .configurationDisplayName(Text(title))
        .description(Text(galleryDescription))
        .supportedFamilies(lock ? home + [.accessoryInline,.accessoryCircular,.accessoryRectangular] : home)
    }
}
