import SwiftUI
import WidgetKit

private struct Snapshot: Decodable {
    let light, dark: [UInt32]
    let mode: Int
    let art: Bool
    let frames: [Frame]

    struct Frame: Decodable {
        let at, until: Double
        let cards: [String: [String]]
    }
}

private struct Entry: TimelineEntry {
    let date: Date
    let key: String
    let lines: [String]
    let end: Date?
    let snapshot: Snapshot?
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
            "tasks": [title,"3","На завтра: 2"],
            "limits": [title,"4 ч","из 10 ч"],
            "goal": ["Физика","→ 9","Нужна одна десятка"],
            "add": [title,"+","Добавить"], "addGrade": [title,"+","Добавить"]
        ]
        return Entry(date: Date(), key: key, lines: examples[key] ?? [title,"2","Journal"], end: nil, snapshot: nil)
    }

    private func timeline() -> [Entry] {
        let now = Date()
        let url = WidgetStore.file
        let data = url.flatMap { try? Data(contentsOf: $0) }
        let snapshot = data.flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
        let style = snapshot.map { Snapshot(light: $0.light, dark: $0.dark, mode: $0.mode, art: $0.art, frames: []) }
        var entries: [Entry] = []
        func make(_ date: Date, _ frame: Snapshot.Frame?) -> Entry {
            let time = Date(timeIntervalSince1970: (frame?.until ?? 0) / 1000)
            let countdown = (key == "bell" || key == "now") && time > date
            let fallback = key.hasPrefix("add") ? [title,"+","Добавить"] : ["Journal","↗","Откройте приложение"]
            let card = frame?.cards[key]
            var lines = (card?.count ?? 0) >= 3 ? (card ?? fallback) : fallback
            if key == "countdown", time > date, (card?.count ?? 0) >= 3 {
                let left = Int(ceil(time.timeIntervalSince(date) / 60))
                lines[1] = left > 60 ? String(format: "%d:%02d", left / 60, left % 60) : String(left)
            }
            return Entry(date: date, key: key, lines: lines,
                         end: countdown ? time : nil, snapshot: style)
        }
        let frames = snapshot?.frames ?? []
        let ms = now.timeIntervalSince1970 * 1000
        let current = frames.last { $0.at <= ms }
        entries.append(make(now, current))
        if key == "countdown" {
            // Minute-aligned entries preserve the home card's 61 → 1:01, 60 → 60 rule.
            for frame in frames where frame.at > ms || frame.at == current?.at {
                let start = max(ms, frame.at)
                if start > ms { entries.append(make(Date(timeIntervalSince1970: start / 1000), frame)) }
                var tick = (floor(start / 60000) + 1) * 60000
                while tick < frame.until && entries.count < 150 {
                    entries.append(make(Date(timeIntervalSince1970: tick / 1000), frame))
                    tick += 60000
                }
                if entries.count >= 150 { break }
            }
            return entries
        }
        for frame in frames where frame.at > ms {
            let entry = make(Date(timeIntervalSince1970: frame.at / 1000), frame)
            if let last = entries.last, entry.lines == last.lines && entry.end == last.end { continue }
            entries.append(entry)
        }
        return entries
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : timeline()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entries = timeline()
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
        case "tasks","note","goal","deadline","add": return 4
        case "day","tomorrow","limits": return 6
        default: return 0
        }
    }
    private var accent: Int { role == 2 ? 0 : 2 }
    private var full: Bool { rendering == .fullColor }
    private var illustrated: Bool { entry.snapshot?.art ?? true }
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
    private var symbol: String {
        switch entry.key {
        case "countdown": return "clock"
        case "now","bell","finish": return "alarm.fill"
        case "next": return "door.left.hand.open"
        case "tasks","deadline","add": return "checklist"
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
            if countdown {
                digits(size)
            } else if let end = entry.end {
                Text(timerInterval: entry.date...end, countsDown: true).monospacedDigit()
                    .font(.system(size: size, weight: .black, design: .rounded))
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

    private var regular: some View {
        let small = family == .systemSmall
        let large = family == .systemLarge || family == .systemExtraLarge
        let list = ["tasks","day","tomorrow","calendar","note"].contains(entry.key)
            && entry.lines.count > 3 && !small
        let offset = list && !["tasks","calendar"].contains(entry.key) ? 2 : 3
        let labels = Array(entry.lines.dropFirst(offset).prefix(large ? 6 : (list ? 3 : 0)))
        return GeometryReader { geo in
            let h = geo.size.height
            let w = geo.size.width
            let step: CGFloat = min(large ? 44.0 : 33.0, (h - (list ? 68 : 154)) / CGFloat(max(1,labels.count)))
            let top = h - step * CGFloat(labels.count)
            let short = entry.lines[1].count <= 3 && entry.end == nil
            let corner = small && !short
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
                            Text(entry.lines[1]).font(.headline.bold())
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
                                   height:top*0.35,alignment:.leading).padding(.leading,pad)
                        HStack(spacing: 4) {
                            value(top*(countdown ? 0.46 : 0.43))
                            if minutes && span > 110 {
                                Text("мин").font(.subheadline.bold()).fixedSize()
                            }
                        }.frame(width:span,height:top,alignment:.leading).padding(.leading,pad).offset(y:countdown ? -top*0.025 : 0)
                        Text(entry.lines[2])
                            .font(.system(size:min(16,top*0.096),weight:.bold,design:.rounded))
                            .lineLimit(1).minimumScaleFactor(0.66)
                            .foregroundStyle(color(accent+1))
                            .padding(.horizontal,11).frame(height:min(36,top*0.20))
                            .background(color(accent),in:Capsule())
                            .frame(width:small ? space : span+side*0.22,height:top*0.34,alignment:.leading)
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
    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                if countdown {
                    Text("\(digits(16))\(minutes ? " мин" : "") · \(entry.lines[0])")
                } else {
                    Text("\(entry.lines[1]) · \(entry.lines[0])")
                }
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        if illustrated && !countdown { Image(systemName: symbol).font(.caption2) }
                        value(countdown ? 34 : 19).multilineTextAlignment(.center)
                        if minutes { Text("мин").font(.caption2.bold()) }
                    }.padding(5)
                }
            case .accessoryRectangular:
                VStack(alignment:.leading,spacing:0) {
                    HStack(spacing:4) {
                        if illustrated { Image(systemName:symbol).widgetAccentable() }
                        Text(entry.lines[0])
                    }.font(.caption.bold())
                    HStack(spacing:4) {
                        value(countdown ? 36 : 24)
                        if minutes { Text("мин").font(.caption.bold()) }
                    }
                    if !countdown { Text(entry.lines[2]).font(.caption2) }
                }.lineLimit(1).minimumScaleFactor(0.70).frame(maxWidth:.infinity,alignment:.leading)
            default: regular
            }
        }
        .containerBackground(for: .widget) {
            if full { color(role) } else { Color.clear }
        }
        .widgetURL(URL(string: "journal-study://open/\(entry.key)"))
    }
}

private struct CardWidget {
    let key: String
    let title: String
    @MainActor var configuration: some WidgetConfiguration {
        let lock = ["countdown","bell","finish","deadline","add","addGrade"].contains(key)
        let home: [WidgetFamily] = [.systemSmall,.systemMedium,.systemLarge,.systemExtraLarge]
        return StaticConfiguration(kind: "Journal." + key, provider: Schedule(key: key, title: title)) {
            StudyView(entry: $0)
        }
        .contentMarginsDisabled()
        .configurationDisplayName(Text(title))
        .description(Text("Journal · " + title))
        .supportedFamilies(lock ? home + [.accessoryInline,.accessoryCircular,.accessoryRectangular] : home)
    }
}
