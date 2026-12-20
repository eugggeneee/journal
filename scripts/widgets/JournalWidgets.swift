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
            "countdown": ["до обеда", "40", "Пара № 2 · 11:50"],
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
            "tasks": [title,"3","На завтра: 2"],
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
            let end = card.countdownUntil.flatMap { WidgetRefreshCore.absolute($0, scope: result.scope, calendar: calendar) }
            entry.end = key != "countdown" && (end ?? .distantPast) > date ? end : nil
            return entry
        }
        let frames = snapshot?.frames ?? []
        let ms = now.timeIntervalSince1970 * 1000
        var anchors = Set(frames.map(\.at).filter { $0 > ms })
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

private struct PaperArt: View {
    let key: String
    let color: (Int) -> Color
    let tinted: Bool
    private static let library: [String: [[CGFloat]]] = {
        guard let url = Bundle.main.url(forResource: "journal-art", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [[CGFloat]]].self, from: data)) ?? [:]
    }()

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 120, y: size.height / 120)
            // The system recolors alpha masks. Replace covered pixels so the
            // hands, cutouts and paper remain distinct even under Clear.
            if tinted { context.blendMode = .copy }
            let opacity: [Double] = [0.52, 0.13, 0.24, 1, 0.67, 0.11]
            for a in Self.library[key] ?? [] {
                let index = Int(a[0])
                let paint = GraphicsContext.Shading.color(tinted ? Color.white.opacity(opacity[index]) : color(index))
                if a[1] < 0 {
                    let box = CGRect(x: a[2]-a[4], y: a[3]-a[5], width: a[4]*2, height: a[5]*2)
                    context.fill(Path(ellipseIn: box), with: paint)
                } else {
                    var path = Path()
                    path.move(to: CGPoint(x: a[2], y: a[3]))
                    for i in stride(from: 4, to: a.count, by: 2) {
                        path.addLine(to: CGPoint(x: a[i], y: a[i+1]))
                    }
                    if a[1] == 0 {
                        path.closeSubpath()
                        context.fill(path, with: paint)
                    } else {
                        context.stroke(path, with: paint,
                            style: StrokeStyle(lineWidth: a[1], lineCap: .round, lineJoin: .round))
                    }
                }
            }
        }.accessibilityHidden(true)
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
    private var accent: Int { role == 2 ? 0 : 2 }
    private var full: Bool { rendering == .fullColor }
    private var illustrated: Bool { entry.snapshot?.art ?? true }
    private var numeric: Bool {
        let s = entry.lines[1]
        return !s.isEmpty && s.allSatisfy { "0123456789:".contains($0) }
    }
    private var countdown: Bool { entry.key == "countdown" && numeric }
    private var minutes: Bool { countdown && !entry.lines[1].contains(":") }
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
    private var symbol: String {
        switch entry.key {
        case "countdown": return "clock"
        case "now","bell","finish","first": return "alarm.fill"
        case "next": return "door.left.hand.open"
        case "tasks","deadline","add","overdue","dueTomorrow": return "checklist"
        case "limits","calendar","day","tomorrow": return "calendar"
        case "goal": return "target"
        case "note": return "pencil"
        default: return "star.fill"
        }
    }

    private func drawing(_ size: CGFloat) -> some View {
        PaperArt(key: entry.key, color: color, tinted: !full)
            .frame(width: size, height: size)
            .widgetAccentable()
            .accessibilityHidden(true)
    }

    private func digits(_ size: CGFloat) -> Text {
        Text(verbatim: entry.lines[1])
            .font(.custom("JournalTimerDigits-Regular", fixedSize: size))
            .tracking(-size * 2 / 134)
    }

    private func value(_ size: CGFloat) -> some View {
        Group {
            if let end = entry.end {
                Text(timerInterval: entry.date...end, countsDown: true)
                    .font(.custom("JournalTimerDigits-Regular", fixedSize: size))
                    .multilineTextAlignment(.center)
            } else if numeric {
                digits(size)
            } else {
                Text(entry.lines[1]).font(.system(size: size, weight: .black, design: .rounded))
            }
        }
        .lineLimit(numeric || entry.end != nil ? 1 : 2)
        .minimumScaleFactor(numeric || entry.end != nil ? 0.24 : 0.48)
        .monospacedDigit().widgetAccentable()
        .contentTransition(reduceMotion || !numeric ? .identity : .numericText(countsDown: countdown))
    }

    private func rows(_ labels: [String], height: CGFloat) -> some View {
        ForEach(labels.indices, id: \.self) { i in
            let current = labels[i].hasPrefix("▸ ")
            let fill = current ? 2 : (role == 0 ? 6 : 0)
            HStack(spacing: 9) {
                Circle().fill(color(current ? 4 : 2)).frame(width: 7,height: 7)
                Text(current ? String(labels[i].dropFirst(2)) : labels[i])
                    .font(.system(size: min(17,height*0.46), weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.72)
                Spacer(minLength: 0)
            }
            .foregroundStyle(color(fill+1)).padding(.horizontal,13)
            .frame(height: height)
            .background(color(fill), in: RoundedRectangle(cornerRadius: min(12,height/3),style:.continuous))
        }
    }

    private var timetable: [String] {
        switch entry.key {
        case "day", "tomorrow":
            return entry.lines.count > 3 || entry.lines[2].contains(" · ")
                ? Array(entry.lines.dropFirst(2)) : []
        case "remaining":
            return Array(entry.lines.dropFirst(3))
        default: return []
        }
    }

    private func agenda(_ items: [String]) -> some View {
        GeometryReader { geo in
            let h = geo.size.height
            let w = geo.size.width
            let pad = min(16, w * 0.075)
            let header = max(44, min(70, h * (illustrated ? 0.25 : 0.21)))
            let labels = WidgetRefreshCore.agendaRows(items, capacity: max(2, Int((h - header - pad * 0.7) / 24)))
            let step = min(58, (h - header - pad * 0.7) / CGFloat(max(labels.count, 1)))
            let gap = min(5, step * 0.12)
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    if illustrated && w >= 220 { drawing(min(header * 0.9, w * 0.19)) }
                    Text(w < 220 && entry.key == "remaining" ? "Ещё" : entry.lines[0]).font(.system(size: min(w < 220 ? 16 : 23,header * 0.58), weight: .bold, design: .rounded))
                    if illustrated { Spacer(minLength: 0) }
                    value(min(w < 220 ? 21 : 31,header * 0.72))
                        .foregroundStyle(full ? color(accent) : Color.primary).widgetAccentable()
                }
                .lineLimit(1).minimumScaleFactor(0.55)
                .padding(.trailing, refresh ? 44 : 0)
                .frame(maxWidth: .infinity, minHeight: header, maxHeight: header)
                ForEach(labels.indices, id: \.self) { i in
                    let current = labels[i].hasPrefix("▸ ")
                    let text = labels[i]
                    let parts = text.components(separatedBy: " · ")
                    let compact = (current ? "▸ " : "") + (parts.count > 1 ? parts[1] : text)
                    let fill = current ? accent : 0
                    Text(verbatim: w < 220 && parts.count > 1 ? compact : text)
                        .font(.system(size: min(w < 220 ? 15 : 20, step * 0.68), weight: current ? .black : .semibold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.76)
                        .padding(.horizontal, min(10, w * 0.03))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: max(1,step-gap))
                        .foregroundStyle(color(current || step >= 24 ? fill+1 : role+1))
                        .background(current || step >= 24 ? color(fill) : Color.clear,
                            in: UnevenRoundedRectangle(topLeadingRadius: i == 0 ? 16 : 4,
                                bottomLeadingRadius: i == labels.count-1 ? 16 : 4,
                                bottomTrailingRadius: i == labels.count-1 ? 16 : 4,
                                topTrailingRadius: i == 0 ? 16 : 4))
                        .accessibilityLabel(current ? "Сейчас. " + String(text.dropFirst(2)) : text)
                        .frame(height: step)
                }
            }
            .padding(.horizontal, pad)
            .frame(width: w, height: h)
            .foregroundStyle(color(role+1))
        }.privacySensitive()
    }

    private var details: [String] {
        guard entry.snapshot?.more == true else { return [] }
        return Array(entry.lines.dropFirst(3))
    }

    // Короткое число и подпись остаются вместе. В широком формате
    // подробности занимают место рисунка, в узком идут под показателем.
    private func expanded(_ labels: [String]) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let wide = w >= 245 && w > h * 1.24
            let inset = min(19, min(w,h) * 0.09)
            let summaryWidth = wide ? w * 0.44 : w - inset * 2
            let room = wide ? h - 2*inset : h * 0.42
            let count = min(labels.count, max(1, Int(room / (wide ? 32 : 24))))
            let step = min(45, room / CGFloat(count))
            let block = CGFloat(count) * step
            let top = wide ? h - 2*inset : h - 2*inset - block
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    Text(verbatim: entry.lines[0])
                        .font(.system(size: min(21,top*0.19),weight:.bold,design:.rounded))
                        .frame(height: top*0.23)
                    HStack(spacing: 3) {
                        value(min(110,top*0.55))
                        if minutes && summaryWidth > 114 {
                            Text("мин").font(.caption.bold()).fixedSize()
                        }
                    }.frame(height: top*0.54)
                    Text(verbatim: entry.lines[2])
                        .font(.system(size: min(16,top*0.17),weight:.bold,design:.rounded))
                        .frame(height: top*0.23)
                }
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(width: summaryWidth,height:top)
                .offset(x: inset,y: inset)
                VStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { i in
                        Text(verbatim: labels[i])
                            .font(.system(size: min(17,step*0.56),weight: i==0 ? .bold : .medium,design:.rounded))
                            .lineLimit(1).minimumScaleFactor(0.74)
                            .padding(.horizontal, min(10,w*0.04))
                            .frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
                            .frame(height: step*0.88)
                            .foregroundStyle(i==0 ? color(accent+1) : color(role+1))
                            .background(i==0 ? color(accent) : Color.clear, in: Capsule())
                            .frame(height:step)
                    }
                }
                .frame(width: wide ? w-summaryWidth-inset*2.5 : summaryWidth)
                .offset(x: wide ? summaryWidth+inset*1.5 : inset, y: wide ? (h-block)/2 : inset+top)
            }
            .foregroundStyle(color(role+1))
        }.privacySensitive()
    }

    private var needsData: Bool {
        entry.lines.prefix(2).contains { ["Нет данных","Нет сети","Не опубликовано","Не обновилось","Дата не подтверждена"].contains($0) }
    }

    private var prominentRefresh: Bool { refresh && needsData }
    private var quick: Bool { entry.key == "add" || entry.key == "addGrade" }

    private var regular: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let inset = min(18, min(width, height) * 0.10)
            let wide = width > height * 1.35
            let caption = height > 108 && entry.lines[2] != entry.lines[1] && !needsData
            let available = height - inset*2
            let limit = max(0, Int((available - 126) / 27))
            let labels = Array(entry.lines.dropFirst(3).prefix(min(7, limit)))
            let row = min(42, (available - 126) / CGFloat(max(1, labels.count)))
            let top = available - row * CGFloat(labels.count)
            VStack(spacing: 0) {
                if quick {
                    VStack(spacing: 6) {
                        if illustrated { drawing(min(width * 0.59, top * 0.59)) }
                        else { Image(systemName: "plus").font(.system(size: top * 0.36,weight:.semibold)) }
                        Text(entry.key == "add" ? "Добавить задание" : "Добавить отметку")
                            .font(.headline).multilineTextAlignment(.center)
                            .lineLimit(2).minimumScaleFactor(0.72)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: entry.lines[0])
                                .font(.system(size:min(20,top*0.17),weight:.bold,design:.rounded))
                                .lineLimit(1).minimumScaleFactor(0.72)
                            value(min(numeric || entry.end != nil ? 94 : 41,top*(caption ? 0.44 : 0.52)))
                                .frame(maxWidth:.infinity,alignment:.leading).layoutPriority(1)
                            if caption {
                                Text(verbatim: entry.lines[2])
                                    .font(.system(size:min(17,top*0.135),weight:.semibold,design:.rounded))
                                    .lineLimit(2).minimumScaleFactor(0.75)
                            }
                        }
                        if illustrated && wide && !needsData { drawing(min(width*0.28,top*0.68)) }
                    }
                    .frame(maxWidth:.infinity, minHeight:top,maxHeight:top,alignment:.leading)
                    if !labels.isEmpty { VStack(spacing:4) { rows(labels,height:row-4) } }
                }
            }
            .padding(inset)
        }
        .foregroundStyle(color(role+1))
        .privacySensitive(!quick)
    }

    // На экране блокировки не используем ни подложку, ни личные строки.
    private var inlineSummary: String {
        let main = entry.lines[1]
        guard entry.snapshot?.digitsOnly != true else { return main }
        if minutes { return main + " мин" }
        guard numeric else { return main == "+" ? entry.lines[0] : main }
        switch entry.key {
        case "day": return "Сегодня " + main
        case "tomorrow": return "Завтра " + main
        case "remaining": return "Ещё " + main
        case "first": return "Начало " + main
        case "finish": return "Конец " + main
        default: return main
        }
    }

    private var circle: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let suffix = showMinsk ? "Минск" : minutes && entry.snapshot?.digitsOnly != true ? "мин" : ""
            let width = side * 0.70
            let footer = suffix.isEmpty ? 0 : side * 0.19
            VStack(spacing: 0) {
                if numeric || entry.end != nil {
                    value((width-footer)*0.92)
                        .frame(width:width,height:width-footer)
                } else {
                    let compact = ["Дата не подтверждена":"Нет даты","Не опубликовано":"Ждём","Откройте Journal":"Открыть","Выберите группу":"Группа?","Не обновилось":"Сбой"]
                    Text(compact[entry.lines[1]] ?? entry.lines[1])
                        .font(.system(size:side*0.21,weight:.bold,design:.rounded))
                        .lineLimit(2).minimumScaleFactor(0.64)
                        .multilineTextAlignment(.center)
                        .frame(width:width,height:width-footer)
                }
                if !suffix.isEmpty {
                    Text(suffix).font(.system(size:side*0.15,weight:.bold))
                        .lineLimit(1).minimumScaleFactor(0.8).frame(width:width,height:footer)
                }
            }
            .frame(width:proxy.size.width,height:proxy.size.height)
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(Text(entry.lines[0]+". "+entry.lines[1]+(showMinsk ? ". Время пар — по Минску" : "")))
    }

    private var lockCard: some View {
        let bare = entry.snapshot?.digitsOnly ?? false
        return VStack(spacing: 0) {
            if !bare {
                HStack(spacing: 4) {
                    if illustrated { Image(systemName: symbol) }
                    Text(entry.lines[0])
                }.font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.68)
            }
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                value(numeric || entry.end != nil ? 58 : 18).multilineTextAlignment(.center)
                if minutes && !bare {
                    Text("мин").font(.caption.bold()).fixedSize()
                }
            }
            if showMinsk {
                Text("Минск").font(.caption2.bold()).accessibilityLabel("Время пар — по Минску")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                if showMinsk {
                    Text("\(inlineSummary) · Минск").bold().lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityLabel("\(entry.lines[0]). \(entry.lines[1]). Время пар — по Минску")
                } else if entry.snapshot?.digitsOnly == true {
                    Text(entry.lines[1]).bold()
                } else {
                    Text("\(entry.lines[1])\(minutes ? " мин" : "") · \(entry.lines[0])").bold()
                }
            case .accessoryCircular:
                circle
            case .accessoryRectangular:
                lockCard
            default:
                VStack(spacing: 0) {
                    if !timetable.isEmpty {
                        agenda(timetable)
                    } else if !details.isEmpty {
                        expanded(details).padding(.trailing, refresh ? 44 : 0)
                    } else {
                        regular.padding(.trailing, refresh && !prominentRefresh ? 44 : 0)
                    }
                    if prominentRefresh {
                        Button(intent: JournalWidgetRefreshIntent(key:entry.key,displayed:entry.refreshDate)) {
                            Label(entry.refreshStatus == nil ? "Обновить" : "Повторить", systemImage: refreshSymbol)
                                .font(.subheadline.bold()).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                                .lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal,12)
                                .frame(maxWidth:.infinity,minHeight:44)
                                .foregroundStyle(color(accent+1)).background(color(accent),in:Capsule())
                        }.buttonStyle(.plain).padding(.horizontal,8).padding(.bottom,4)
                        .accessibilityValue(Text(refreshValue))
                    }
                    if refresh && entry.refreshStatus != nil && !prominentRefresh {
                        Text(refreshMessage).font(.caption2.bold()).lineLimit(1)
                            .minimumScaleFactor(0.75).foregroundStyle(color(role+1)).padding(.horizontal,8)
                    }
                    if showMinsk {
                        Text("По Минску").font(.caption.bold()).lineLimit(1)
                            .foregroundStyle(color(role+1)).padding(.bottom, 4)
                            .accessibilityLabel("Время пар — по Минску")
                    }
                }
            }
        }
        .invalidatableContent(refresh)
        .containerBackground(for: .widget) {
            if full && !accessory { color(role) } else { Color.clear }
        }
        .overlay(alignment: .topTrailing) {
            if refresh && !prominentRefresh {
                Button(intent: JournalWidgetRefreshIntent(key: entry.key, displayed: entry.refreshDate)) {
                    Image(systemName: refreshSymbol)
                        .font(.system(size: 20, weight: .bold))
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .foregroundStyle(color(role+1))
                        .frame(width: 44, height: 44)
                        .background(color(role+1).opacity(0.14), in: Circle())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(entry.key == "tomorrow" ? "Проверить расписание на завтра" : "Проверить расписание на сегодня")
                .accessibilityValue(Text(refreshValue))
            }
        }
        .widgetURL(URL(string: "journal-study://open/\(entry.key)"))
    }
}

private struct CardWidget {
    let key: String
    let title: String
    @MainActor var configuration: some WidgetConfiguration {
        let lock = ["countdown","bell","finish","deadline","add","addGrade","day","tomorrow","remaining","first","dueTomorrow","overdue"].contains(key)
        let home: [WidgetFamily] = [.systemSmall,.systemMedium,.systemLarge,.systemExtraLarge]
        return StaticConfiguration(kind: "Journal." + key, provider: Schedule(key: key, title: title)) {
            StudyView(entry: $0)
        }
        .contentMarginsDisabled()
        .configurationDisplayName(Text(title))
        .description(Text(title))
        .supportedFamilies(lock ? home + [.accessoryInline,.accessoryCircular,.accessoryRectangular] : home)
    }
}
