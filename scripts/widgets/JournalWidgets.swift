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
        let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.eugggeneee.journal")?
            .appendingPathComponent("widgets.json")
        let data = url.flatMap { try? Data(contentsOf: $0) }
        let snapshot = data.flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
        var entries: [Entry] = []
        func make(_ date: Date, _ frame: Snapshot.Frame?) -> Entry {
            let time = Date(timeIntervalSince1970: (frame?.until ?? 0) / 1000)
            let countdown = (key == "bell" || key == "now") && time > date
            let fallback = key.hasPrefix("add") ? [title,"+","Добавить"] : ["Journal","↗","Откройте приложение"]
            return Entry(date: date, key: key, lines: frame?.cards[key] ?? fallback,
                         end: countdown ? time : nil, snapshot: snapshot)
        }
        let frames = snapshot?.frames ?? []
        let ms = now.timeIntervalSince1970 * 1000
        entries.append(make(now, frames.last { $0.at <= ms }))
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
        completion(Timeline(entries: timeline(), policy: .atEnd))
    }
}

private struct Rosette: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for i in 0...200 {
            let angle = Double(i) * .pi / 100
            let radius = min(rect.width, rect.height) * (0.46 + 0.04 * cos(angle * 10))
            let point = CGPoint(x: rect.midX + cos(angle) * radius, y: rect.midY + sin(angle) * radius)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

private struct StudyView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var rendering
    @Environment(\.colorScheme) private var scheme
    let entry: Entry

    private var role: Int {
        switch entry.key {
        case "grades","recent","calendar","addGrade": return 2
        case "tasks","note","goal","deadline","add": return 4
        case "day","tomorrow","limits": return 6
        default: return 0
        }
    }
    private var full: Bool { rendering == .fullColor }
    private func color(_ index: Int) -> Color {
        guard full, let s = entry.snapshot else {
            return index % 2 == 0 ? .indigo.opacity(0.19) : .primary
        }
        let palette = s.mode == 2 || (s.mode == 0 && scheme == .dark) ? s.dark : s.light
        guard palette.indices.contains(index) else { return .primary }
        let rgb = palette[index]
        return Color(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }
    private var symbol: String {
        switch entry.key {
        case "now","bell","finish": return "alarm.fill"
        case "next": return "door.left.hand.open"
        case "tasks","deadline","add": return "checklist"
        case "limits","calendar","day","tomorrow": return "calendar"
        case "goal": return "target"
        case "note": return "pencil"
        default: return "star.fill"
        }
    }
    private var timer: some View {
        Group {
            if let end = entry.end {
                Text(timerInterval: entry.date...end, countsDown: true).monospacedDigit()
            } else {
                Text(entry.lines[1])
            }
        }
        .lineLimit(1).minimumScaleFactor(0.36)
    }
    private var emblem: some View {
        ZStack {
            if full { Rosette().fill(color(role == 2 ? 0 : 2)) }
            else { Rosette().stroke(Color.primary.opacity(0.65), lineWidth: 2) }
            Image(systemName: symbol).resizable().scaledToFit()
                .foregroundStyle(color(role == 2 ? 1 : 3))
                .padding(15).rotationEffect(.degrees(12))
        }
        .frame(width: 66, height: 66)
        .widgetAccentable()
    }
    private var regular: some View {
        let small = family == .systemSmall
        let large = family == .systemLarge
        let list = ["tasks","day","tomorrow","recent","calendar","note"].contains(entry.key)
            && entry.lines.count > 3 && !small
        let offset = list && entry.key != "tasks" ? 2 : 3
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(entry.lines[0]).font(.headline).lineLimit(1).minimumScaleFactor(0.65)
                Spacer(minLength: 2)
                if (entry.snapshot?.art ?? true) && (small || list) {
                    Image(systemName: symbol).widgetAccentable()
                }
                if list { Text(entry.lines[1]).font(.headline.bold()).widgetAccentable() }
            }
            if !list {
                HStack(spacing: 5) {
                    timer.font(.system(size: small ? 48 : 58, weight: .black, design: .rounded))
                        .widgetAccentable()
                    Spacer(minLength: 0)
                    if !small && (entry.snapshot?.art ?? true) { emblem }
                }
                Text(entry.lines[2]).font(.subheadline.bold()).lineLimit(2).minimumScaleFactor(0.73)
            }
            if large || list {
                let rows = Array(entry.lines.dropFirst(offset).prefix(large ? 6 : 2))
                ForEach(rows.indices, id: \.self) { i in
                    Text(rows[i]).font(.subheadline.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                        .background(color(role + 1).opacity(0.09), in: Capsule())
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(color(role + 1))
        .privacySensitive(!["bell","finish","add","addGrade"].contains(entry.key))
    }
    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label("\(entry.lines[0]) · \(entry.lines[1])", systemImage: symbol)
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Image(systemName: symbol).font(.caption2)
                        timer.font(.headline.bold()).multilineTextAlignment(.center)
                    }.padding(4)
                }
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Label(entry.lines[0], systemImage: symbol).font(.headline)
                    timer.font(.headline.bold())
                    Text(entry.lines[2]).font(.caption)
                }.lineLimit(1).minimumScaleFactor(0.75)
            default: regular
            }
        }
        .containerBackground(for: .widget) { color(role) }
        .widgetURL(URL(string: "journal-study://open/\(entry.key)"))
    }
}

private struct CardWidget {
    let key: String
    let title: String
    @MainActor var configuration: some WidgetConfiguration {
        let lock = ["bell","finish","deadline","add","addGrade"].contains(key)
        let home: [WidgetFamily] = [.systemSmall,.systemMedium,.systemLarge]
        return StaticConfiguration(kind: "Journal." + key, provider: Schedule(key: key, title: title)) {
            StudyView(entry: $0)
        }
        .configurationDisplayName(Text(title))
        .description(Text("Journal · " + title))
        .supportedFamilies(lock ? home + [.accessoryInline,.accessoryCircular,.accessoryRectangular] : home)
    }
}
