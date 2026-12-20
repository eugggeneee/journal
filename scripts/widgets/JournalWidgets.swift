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
        let snapshot = data.flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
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
            let fallback = key.hasPrefix("add") ? [title,"+","Добавить"] : [title,"↗","Открыть приложение"]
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
            let entry = make(date, frames.last { $0.at <= stamp })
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
    private var countdown: Bool { entry.key == "countdown" && entry.lines[1].first?.isNumber == true }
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
        WidgetRefreshCore.keys.contains(entry.key) && TimeZone.autoupdatingCurrent.identifier != "Europe/Minsk"
    }

    private var accessory: Bool {
        family == .accessoryInline || family == .accessoryCircular || family == .accessoryRectangular
    }

    private var refresh: Bool {
        !accessory && WidgetRefreshCore.keys.contains(entry.key)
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
        case .updated: return "Расписание обновлено"
        case .unchanged: return "Свежее расписание: изменений нет"
        case .unpublished: return "Расписание ещё не опубликовано"
        case .throttled: return "Сайт временно ограничил запросы"
        case .offline, .timeout, .invalid: return "Не удалось проверить расписание"
        case nil: return "Готово к проверке расписания"
        }
    }
    private var refreshValue: String {
        guard let checked = entry.refreshChecked else { return refreshMessage }
        let time = checked.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        return "\(refreshMessage). Проверено в \(time)."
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
        .lineLimit(1).minimumScaleFactor(0.24).widgetAccentable()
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
            .frame(height: height).background(color(fill), in: Capsule())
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

    // Сохраняем текущую пару и следующую при дефиците места.
    private func rows(_ labels: [String], capacity: Int) -> [String] {
        guard labels.count > capacity else { return labels }
        let visible = max(1, capacity - 1)
        let active = labels.firstIndex { $0.hasPrefix("▸ ") } ?? 0
        let first = min(active, labels.count - visible)
        return Array(labels.dropFirst(first).prefix(visible)) + ["Ещё \(labels.count - visible)"]
    }

    private func agenda(_ items: [String]) -> some View {
        GeometryReader { geo in
            let h = geo.size.height
            let w = geo.size.width
            let pad = min(16, w * 0.075)
            let header = max(44, min(70, h * (illustrated ? 0.25 : 0.21)))
            let labels = rows(items, capacity: max(2, Int((h - header - pad * 0.7) / 24)))
            let step = min(58, (h - header - pad * 0.7) / CGFloat(max(labels.count, 1)))
            let gap = min(5, step * 0.12)
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    if illustrated { drawing(min(header * 0.9, w * 0.19)) }
                    Text(entry.lines[0]).font(.system(size: min(23,header * 0.58), weight: .bold, design: .rounded))
                    if illustrated { Spacer(minLength: 0) }
                    value(min(31,header * 0.72))
                        .foregroundStyle(full ? color(accent) : Color.primary).widgetAccentable()
                }
                .lineLimit(1).minimumScaleFactor(0.55)
                .padding(.trailing, 44)
                .frame(maxWidth: .infinity, minHeight: header, maxHeight: header)
                ForEach(labels.indices, id: \.self) { i in
                    let current = labels[i].hasPrefix("▸ ")
                    let text = current ? String(labels[i].dropFirst(2)) : labels[i]
                    let fill = current ? accent : 0
                    Text(verbatim: text)
                        .font(.system(size: min(20, step * 0.68), weight: current ? .black : .semibold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.76)
                        .padding(.horizontal, min(10, w * 0.03))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: max(1,step-gap))
                        .foregroundStyle(color(current || step >= 24 ? fill+1 : role+1))
                        .background(current || step >= 24 ? color(fill) : Color.clear, in: Capsule())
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
            let reserve: CGFloat = wide && refresh ? 26 : 0
            let room = wide ? h - 2*inset - reserve : h * 0.42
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
                .offset(x: wide ? summaryWidth+inset*1.5 : inset, y: wide ? (h-block+reserve)/2 : inset+top)
            }
            .foregroundStyle(color(role+1))
        }.privacySensitive()
    }

    private var regular: some View {
        let small = family == .systemSmall
        let large = family == .systemLarge || family == .systemExtraLarge
        let list = ["tasks","deadline","dueTomorrow","overdue","calendar","note"].contains(entry.key)
            && entry.lines.count > 3 && !small
        let offset = list && entry.key == "note" ? 2 : 3
        let labels = Array(entry.lines.dropFirst(offset).prefix(large ? 7 : (list ? 4 : 0)))
        return GeometryReader { geo in
            let h = geo.size.height
            let w = geo.size.width
            let step: CGFloat = min(large ? 44.0 : 33.0, (h - (list ? 68 : 154)) / CGFloat(max(1,labels.count)))
            let top = h - step * CGFloat(labels.count)
            let short = entry.lines[1].count <= 3 && entry.end == nil
            let corner = small && !short && illustrated
            let side: CGFloat = !illustrated ? 0 : list ? min(top*0.82, 72) :
                small ? (corner ? w*0.26 : w*0.43) : min(top*0.90,w*0.43)
            let pad = min(w*0.105, 21)
            let space = w - pad*2
            let span = space - (corner ? 0 : max(0,side-pad*0.48))
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    if illustrated {
                        drawing(side)
                            .position(x: list ? pad*0.64+side/2 : w-pad*0.35-side/2,
                                      y: corner ? side/2+6 : top*0.49)
                    }
                    if list {
                        HStack {
                            Text(entry.lines[0]).font(.system(size: 20,weight: .bold,design:.rounded))
                            Spacer(minLength: 3)
                            value(min(28,top*0.52))
                                .foregroundStyle(color(accent+1))
                                .padding(.horizontal,14).padding(.vertical,5)
                                .background(color(accent),in:Capsule()).widgetAccentable()
                        }.lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.leading,pad+side).padding(.trailing,pad).frame(height:top)
                    } else {
                        Text(entry.lines[0])
                            .font(.system(size: min(top*0.125,small ? 16 : 21), weight: .bold, design:.rounded))
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .frame(width:small && short ? space : space-max(0,side-pad*0.48),
                                   height:top*0.35,alignment:illustrated ? .leading : .center).padding(.leading,pad)
                        HStack(spacing: 4) {
                            value(top*(illustrated ? 0.51 : 0.55))
                            if minutes && span > 110 {
                                Text("мин").font(.subheadline.bold()).fixedSize()
                            }
                        }.frame(width:span,height:top,alignment:illustrated ? .leading : .center).padding(.leading,pad).offset(y:countdown ? -top*0.025 : 0)
                        Text(entry.lines[2])
                            .font(.system(size:min(16,top*0.096),weight:.bold,design:.rounded))
                            .lineLimit(1).minimumScaleFactor(0.66)
                            .foregroundStyle(color(accent+1))
                            .padding(.horizontal,11).frame(height:min(36,top*0.20))
                            .background(color(accent),in:Capsule())
                            .frame(width:small ? space : span+side*0.22,height:top*0.34,alignment:illustrated ? .leading : .center)
                            .offset(x:pad,y:top*0.66)
                    }
                }.frame(width:w,height:top,alignment:.topLeading)
                if !labels.isEmpty {
                    VStack(spacing:4) { rows(labels,height:step-4) }
                        .padding(.horizontal,13).offset(y:-6)
                }
            }
        }
        .foregroundStyle(color(role+1))
        .privacySensitive(!["countdown","bell","finish","add","addGrade"].contains(entry.key))
    }
    // На экране блокировки не используем ни подложку, ни личные строки.
    private var lockValue: some View {
        value(family == .accessoryCircular ? 62 : 58)
            .multilineTextAlignment(.center)
    }

    private var lockCard: some View {
        let circular = family == .accessoryCircular
        let bare = entry.snapshot?.digitsOnly ?? false
        return VStack(spacing: 0) {
            if !bare && !circular {
                HStack(spacing: 4) {
                    if illustrated { Image(systemName: symbol) }
                    Text(entry.lines[0])
                }.font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.68)
            }
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                lockValue
                if minutes && !bare && !circular {
                    Text("мин").font(.caption.bold()).fixedSize()
                }
            }
            if showMinsk {
                Text("Минск").font(.caption2.bold()).accessibilityLabel("Время пар — по Минску")
            } else if minutes && !bare && circular { Text("мин").font(.caption2.bold()) }
        }
        .padding(.horizontal, circular ? 3 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                if showMinsk {
                    Text("\(entry.lines[1]) · Минск").bold()
                        .accessibilityLabel("\(entry.lines[1]). Время пар — по Минску")
                } else if entry.snapshot?.digitsOnly == true {
                    Text(entry.lines[1]).bold()
                } else {
                    Text("\(entry.lines[1])\(minutes ? " мин" : "") · \(entry.lines[0])").bold()
                }
            case .accessoryCircular, .accessoryRectangular:
                lockCard
            default:
                VStack(spacing: 0) {
                    if !timetable.isEmpty {
                        agenda(timetable)
                    } else if !details.isEmpty {
                        expanded(details)
                    } else {
                        regular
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
            if refresh {
                Button(intent: JournalWidgetRefreshIntent(key: entry.key, displayed: entry.refreshDate)) {
                    Image(systemName: refreshSymbol)
                        .font(.system(size: 20, weight: .bold))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(color(role+1))
                        .frame(width: 44, height: 44)
                        .background(color(role+1).opacity(0.14), in: Circle())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!entry.refreshEnabled)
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
