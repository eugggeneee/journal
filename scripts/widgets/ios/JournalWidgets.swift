import Foundation
import SwiftUI
import WidgetKit

enum JournalWidgetKind: String {
    case timer, next, progress, agenda, week, summary, assignments, deadline, average, allowance, quickAdd, teacher, changes
    case lockTimer, lockNext, lockProgress, lockDay, lockOpen

    var locked: Bool { rawValue.hasPrefix("lock") }
    var id: String { "journal.widgets." + rawValue }

    var title: String {
        switch self {
        case .timer, .lockTimer: "До звонка"
        case .next, .lockNext: "Следующая пара"
        case .progress, .lockProgress: "Ход дня"
        case .agenda: "Расписание дня"
        case .week: "Учебная неделя"
        case .summary, .lockDay: "Учебный день"
        case .assignments: "Задания"
        case .deadline: "Ближайший срок"
        case .average: "Средний балл"
        case .allowance: "Запас часов"
        case .quickAdd: "Быстрая запись"
        case .teacher: "Преподаватель"
        case .changes: "Изменения"
        case .lockOpen: "Открыть Journal"
        }
    }

    var symbol: String {
        switch self {
        case .timer, .lockTimer: "bell"
        case .next, .lockNext: "arrow.turn.down.right"
        case .progress, .lockProgress: "waveform.path"
        case .agenda, .week, .lockDay: "calendar"
        case .summary: "square.grid.2x2"
        case .assignments: "checklist"
        case .deadline: "hourglass"
        case .average: "chart.bar.xaxis"
        case .allowance: "clock.arrow.circlepath"
        case .quickAdd: "plus"
        case .teacher: "person.crop.rectangle"
        case .changes: "arrow.left.arrow.right"
        case .lockOpen: "book.closed"
        }
    }

    var url: URL {
        let path: String
        switch self {
        case .timer, .summary, .lockTimer, .lockOpen: path = "home"
        case .assignments, .deadline: path = "tasks"
        case .average: path = "grades"
        case .allowance: path = "absences"
        case .quickAdd: path = "add-note"
        case .teacher: path = "teacher"
        case .changes: path = "changes"
        default: path = "schedule"
        }
        // Every input is a static local action, never copied from the snapshot.
        return URL(string: "journal-widget://open/" + path)!
    }

    var families: [WidgetFamily] {
        switch self {
        case .lockTimer, .lockProgress: [.accessoryCircular, .accessoryRectangular]
        case .lockNext: [.accessoryInline, .accessoryRectangular]
        case .lockDay: [.accessoryInline, .accessoryRectangular]
        case .lockOpen: [.accessoryInline, .accessoryCircular, .accessoryRectangular]
        case .timer, .next, .deadline, .average, .allowance, .quickAdd:
            [.systemSmall, .systemMedium]
        case .progress, .summary, .changes: [.systemSmall, .systemMedium, .systemLarge]
        case .agenda, .week: [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge]
        case .assignments, .teacher: [.systemSmall, .systemMedium, .systemLarge]
        }
    }
}

struct JournalWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: JournalWidgetSnapshot?

    var data: JournalWidgetSnapshot? {
        guard let snapshot, snapshot.configured, snapshot.expiry > date else { return nil }
        return snapshot
    }

    var homeEmptyTitle: String {
        if let snapshot, !snapshot.configured { return "Выберите группу" }
        if snapshot != nil { return "Обновите Journal" }
        return "Откройте Journal"
    }

    var active: JournalWidgetSnapshot.Lesson? { data?.active(at: date) }
    var next: JournalWidgetSnapshot.Lesson? { data?.next(at: date) }
    var rows: [JournalWidgetSnapshot.Lesson] { data?.lessons(on: date) ?? [] }

    var deadline: Date? {
        if let lesson = active {
            let time = JournalWidgetSnapshot.ms(date)
            if let from = lesson.breakStart, let to = lesson.breakEnd, from <= time, to > time {
                return JournalWidgetSnapshot.date(to)
            }
            return JournalWidgetSnapshot.date(lesson.end)
        }
        return next.map { JournalWidgetSnapshot.date($0.start) }
    }

    var status: String {
        if let lesson = active {
            let now = JournalWidgetSnapshot.ms(date)
            if let from = lesson.breakStart, let to = lesson.breakEnd, from <= now, now < to {
                return "До конца перерыва"
            }
            return "До конца пары"
        }
        return next == nil ? "День завершён" : "До начала пары"
    }
}

struct JournalWidgetProvider: TimelineProvider {
    let lockScreen: Bool

    private func isolated(_ snapshot: JournalWidgetSnapshot?) -> JournalWidgetSnapshot? {
        lockScreen ? snapshot?.sanitizedForLock() : snapshot
    }

    func placeholder(in context: Context) -> JournalWidgetEntry {
        let now = Date()
        return .init(date: now, snapshot: isolated(.sample(at: now)))
    }

    func getSnapshot(in context: Context, completion: @escaping (JournalWidgetEntry) -> Void) {
        let now = Date()
        completion(.init(date: now, snapshot: isolated(context.isPreview ? .sample(at: now) : .read())))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<JournalWidgetEntry>) -> Void) {
        let now = Date()
        let snapshot = isolated(JournalWidgetSnapshot.read())
        let dates = [now] + (snapshot?.boundaries(after: now) ?? [])
        let entries = dates.map { JournalWidgetEntry(date: $0, snapshot: snapshot) }
        let refreshAt = max(now.addingTimeInterval(30 * 60), dates.last ?? now)
        completion(Timeline(entries: entries, policy: .after(refreshAt)))
    }
}

private struct WidgetColors {
    let roles: [String: String]
    let dark: Bool

    subscript(_ key: String) -> Color {
        let fallback: [String: UInt32] = dark ? [
            "surface": 0x121318, "container": 0x23242e, "primary": 0xb8c3ff,
            "onPrimary": 0x232c61, "primaryContainer": 0x374379, "onPrimaryContainer": 0xe0e4ff,
            "secondaryContainer": 0x414458, "onSecondaryContainer": 0xdfe0f8,
            "tertiaryContainer": 0x5c3d56, "onTertiaryContainer": 0xffd7f3,
            "onSurface": 0xe3e1e9, "onSurfaceVariant": 0xc3c5dd, "outline": 0x8e90a4
        ] : [
            "surface": 0xfbf8ff, "container": 0xefedf4, "primary": 0x4f5b92,
            "onPrimary": 0xffffff, "primaryContainer": 0xccd4f6, "onPrimaryContainer": 0x182350,
            "secondaryContainer": 0xe0e0f6, "onSecondaryContainer": 0x222436,
            "tertiaryContainer": 0xffd7f3, "onTertiaryContainer": 0x2b1227,
            "onSurface": 0x1b1b21, "onSurfaceVariant": 0x454653, "outline": 0x767784
        ]
        let raw = roles[key].flatMap { hex -> UInt32? in
            guard hex.lenIsRGB else { return nil }
            return UInt32(hex.dropFirst(), radix: 16)
        } ?? fallback[key] ?? 0x767784
        return Color(red: Double(raw >> 16) / 255, green: Double((raw >> 8) & 255) / 255, blue: Double(raw & 255) / 255)
    }
}

private extension String {
    var lenIsRGB: Bool { count == 7 && first == "#" }
}

/// Expressive silhouettes, scaled to the native widget's real layout.
private struct JournalMotif: Shape {
    let petals: Int
    let depth: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let steps = 96
        return Path { path in
            for index in 0...steps {
                let angle = Double(index) * 2 * Double.pi / Double(steps) - Double.pi / 2
                let radius = 1 - depth * (1 - cos(angle * Double(petals))) / 2
                let point = CGPoint(x: center.x + CGFloat(cos(angle) * radius) * rect.width / 2,
                                    y: center.y + CGFloat(sin(angle) * radius) * rect.height / 2)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        }
    }
}

private struct JournalArch: Shape {
    func path(in rect: CGRect) -> Path {
        let arch = min(rect.width / 2, rect.height * 0.50)
        return Path(roundedRect: rect, cornerSize: CGSize(width: arch, height: arch))
    }
}

private struct JournalWave: Shape {
    let fraction: CGFloat

    func path(in rect: CGRect) -> Path {
        let cap = max(0, min(1, fraction)) * rect.width
        let steps = max(1, Int(ceil(cap / 2)))
        return Path { path in
            for index in 0...steps {
                let x = cap * CGFloat(index) / CGFloat(steps)
                let y = rect.midY + CGFloat(sin(Double(x) * 2 * .pi / 18)) * min(2.4, rect.height / 3)
                let point = CGPoint(x: x, y: y)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }
}

private struct JournalHomeWidget: View {
    @Environment(\.colorScheme) var scheme
    @Environment(\.widgetFamily) var family
    let kind: JournalWidgetKind
    let entry: JournalWidgetEntry

    var small: Bool { family == .systemSmall }
    var tall: Bool { family == .systemLarge || family == .systemExtraLarge }
    var colors: WidgetColors {
        let mode = entry.snapshot?.themeMode
        let isDark = mode == "dark" || (mode != "light" && scheme == .dark)
        return .init(roles: entry.snapshot?.colors[isDark ? "dark" : "light"] ?? [:], dark: isDark)
    }

    var field: String {
        switch kind {
        case .timer, .next, .progress: "primaryContainer"
        case .assignments, .deadline, .quickAdd: "tertiaryContainer"
        case .week, .teacher, .changes: "secondaryContainer"
        default: "container"
        }
    }

    var ink: Color {
        switch field {
        case "primaryContainer": colors["onPrimaryContainer"]
        case "tertiaryContainer": colors["onTertiaryContainer"]
        case "secondaryContainer": colors["onSecondaryContainer"]
        default: colors["onSurface"]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: tall ? 12 : 6) {
            HStack(spacing: 6) {
                Image(systemName: kind.symbol).font(.system(size: 12, weight: .semibold))
                Text(kind.title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if !small {
                    Text("JOURNAL").font(.system(size: 9, weight: .heavy, design: .rounded))
                        .tracking(1.3).foregroundStyle(ink.opacity(0.65))
                }
            }
            .widgetAccentable()
            content
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(ink)
        .containerBackground(for: .widget) {
            ZStack(alignment: .bottomTrailing) {
                colors[field]
                decoration
            }
        }
        .widgetURL(kind.url)
    }

    @ViewBuilder private var decoration: some View {
        switch kind {
        case .timer:
            JournalMotif(petals: 8, depth: 0.14)
                .fill(ink.opacity(0.11))
                .frame(width: small ? 136 : 198, height: small ? 100 : 132)
                .rotationEffect(.degrees(-11)).offset(x: 24, y: 33)
        case .next:
            JournalArch().fill(ink.opacity(0.12))
                .frame(width: small ? 110 : 212, height: small ? 73 : 83)
                .offset(x: 24, y: 30)
        case .agenda, .week:
            Capsule().fill(ink.opacity(0.06))
                .frame(width: small ? 40 : 55, height: tall ? 380 : 183)
                .offset(x: 13, y: 18)
        default:
            JournalMotif(petals: kind == .quickAdd ? 4 : 7, depth: kind == .quickAdd ? 0.25 : 0.11)
                .fill(ink.opacity(0.07))
                .frame(width: small ? 110 : 160, height: small ? 110 : 160)
                .rotationEffect(.degrees(11)).offset(x: 34, y: 33)
        }
    }

    @ViewBuilder private var content: some View {
        if kind == .quickAdd {
            quickAdd
        } else if let snapshot = entry.data {
            switch kind {
            case .timer: timer
            case .next: lessonFocus(entry.next, label: "Пар больше нет")
            case .progress: progress
            case .agenda: agenda
            case .week: week(snapshot)
            case .summary: summary(snapshot)
            case .assignments: assignments(snapshot, deadlineOnly: false).privacySensitive()
            case .deadline: assignments(snapshot, deadlineOnly: true).privacySensitive()
            case .average: metric(formatted(snapshot.average), hint: "\(snapshot.counts.grades) отметок").privacySensitive()
            case .allowance: metric(formatted(snapshot.allowance.remaining), hint: "из \(formatted(snapshot.allowance.limit)) ч").privacySensitive()
            case .teacher:
                if let lesson = entry.active ?? entry.next, !lesson.teacher.isEmpty {
                    metric(lesson.teacher, hint: lesson.subject, large: false)
                } else {
                    metric("Нет данных", hint: "Открыть расписание", large: false)
                }
            case .changes:
                let changed = snapshot.days.filter { $0.changes > 0 }
                metric("\(changed.reduce(0) { $0 + $1.changes })", hint: changed.isEmpty ? "Без изменений" : "Изменений в расписании")
                if tall && !changed.isEmpty {
                    ForEach(Array(changed.prefix(5))) { day in
                        HStack { Text(dayLabel(day)); Spacer(); Text("\(day.changes)") }
                            .font(.footnote.weight(.semibold))
                    }
                }
            default: EmptyView()
            }
        } else {
            Spacer(minLength: 2)
            metric(entry.homeEmptyTitle, hint: "Данные появятся здесь", large: false)
        }
    }

    private var timer: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let deadline = entry.deadline, deadline > entry.date {
                Text(timerInterval: entry.date...deadline, countsDown: true, showsHours: true)
                    .font(.system(size: small ? 39 : 50, weight: .black, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
                    .foregroundStyle(ink)
                    .widgetAccentable()
                Text(entry.status)
                    .font(.system(size: 12, weight: .semibold)).lineLimit(2)
                if !small, let lesson = entry.active ?? entry.next {
                    Text(lesson.subject).font(.system(size: 14, weight: .bold)).lineLimit(1)
                }
            } else {
                metric(dayHeadline, hint: "До следующего учебного дня", large: false)
            }
        }
        .padding(.top, 8)
    }

    private func lessonFocus(_ lesson: JournalWidgetSnapshot.Lesson?, label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let lesson {
                Text(time(lesson.start))
                    .font(.system(size: small ? 32 : 46, weight: .black, design: .rounded))
                    .monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                    .widgetAccentable()
                Text(lesson.subject).font(.system(size: 16, weight: .bold)).lineLimit(small ? 2 : 1)
                if !lesson.room.isEmpty {
                    Label("Ауд. \(lesson.room)", systemImage: "location")
                        .font(.system(size: 11, weight: .semibold)).lineLimit(1)
                }
            } else { metric(label, hint: "Открыть расписание", large: false) }
        }
        .padding(.top, 5)
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !entry.rows.isEmpty {
                metric("\(entry.rows.filter { JournalWidgetSnapshot.date($0.end) <= entry.date }.count) / \(entry.rows.count)", hint: "Пар завершено")
                progressTrack(height: 18)
                if tall { agenda }
            } else {
                metric(dayHeadline, hint: "Ход дня появится по расписанию", large: false)
            }
        }
    }

    private func progressTrack(height: CGFloat) -> some View {
        let rows = entry.rows
        let first = rows.first?.start ?? 0
        let last = rows.last?.end ?? 0
        let now = JournalWidgetSnapshot.ms(entry.date)
        let total = max(1, last - first)
        let position: (Int64) -> CGFloat = { moment in CGFloat(moment - first) / CGFloat(total) }
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                ForEach(rows) { row in
                    let segments: [(Int64, Int64)] = {
                        if let from = row.breakStart, let to = row.breakEnd,
                           row.start < from, from < to, to < row.end {
                            return [(row.start, from), (to, row.end)]
                        }
                        return [(row.start, row.end)]
                    }()
                    ForEach(segments.indices, id: \.self) { index in
                        let (start, end) = segments[index]
                        let width = max(1, (position(end) - position(start)) * geo.size.width - 3)
                        let completed = min(1, max(0, Double(now - start) / Double(max(1, end - start))))
                        ZStack(alignment: .leading) {
                            Capsule().fill(ink.opacity(0.16))
                            if completed > 0 {
                                JournalWave(fraction: CGFloat(completed))
                                    .stroke(ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                            }
                        }
                        .frame(width: width, height: 7)
                        .offset(x: position(start) * geo.size.width)
                    }
                }
                if now >= first, now <= last {
                    JournalMotif(petals: 8, depth: 0.12)
                        .fill(ink).frame(width: 11, height: 11)
                        .offset(x: min(max(0, position(now) * geo.size.width - 5.5), max(0, geo.size.width - 11)))
                }
            }
            .frame(height: geo.size.height)
        }
        .frame(height: height)
        .widgetAccentable()
        .accessibilityLabel("Пары и перерывы")
    }

    private var agenda: some View {
        VStack(alignment: .leading, spacing: 6) {
            if entry.rows.isEmpty { metric(dayHeadline, hint: "Открыть расписание", large: false) }
            ForEach(Array(entry.rows.prefix(small ? 2 : tall ? 6 : 3))) { lesson in
                HStack(spacing: 8) {
                    Text(time(lesson.start))
                        .font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 4)
                        .background(ink.opacity(0.10), in: Capsule())
                    Text(lesson.subject)
                        .font(.system(size: small ? 12 : 14, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if !small && !lesson.room.isEmpty {
                        Text(lesson.room).lineLimit(1).font(.caption.monospacedDigit())
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private func week(_ snapshot: JournalWidgetSnapshot) -> some View {
        let shown = Array(snapshot.days.filter { $0.date >= localDay(entry.date) }.prefix(7))
        return VStack(alignment: .leading, spacing: tall ? 12 : 6) {
            if small {
                metric("\(shown.filter { $0.status == "scheduled" }.count)", hint: "Учебных дней")
            }
            HStack(alignment: .bottom, spacing: small ? 4 : 8) {
                ForEach(shown) { day in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(day.date == localDay(entry.date) ? ink : ink.opacity(0.28))
                            .frame(height: CGFloat(6 + min(day.lessons.count, 6) * (tall ? 10 : 4)))
                        Text(day.date.suffix(2)).font(.system(size: small ? 9 : 11, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(dayLabel(day)), пар: \(day.lessons.count)")
                }
            }
            if tall { agenda }
        }
    }

    private func summary(_ snapshot: JournalWidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: tall ? 13 : 6) {
            if small {
                metric("\(entry.rows.count)", hint: "Пар сегодня")
            } else {
                HStack(alignment: .top, spacing: 12) {
                    metric("\(entry.rows.count)", hint: "Пар")
                    metric(formatted(snapshot.average), hint: "Ср. балл").privacySensitive()
                    metric("\(snapshot.counts.tasks)", hint: "Заданий").privacySensitive()
                }
            }
            if tall { agenda }
        }
    }

    @ViewBuilder private func assignments(_ snapshot: JournalWidgetSnapshot, deadlineOnly: Bool) -> some View {
        let dated = snapshot.tasks.filter { $0.due != nil }
            .sorted { ($0.due ?? Int64.max) < ($1.due ?? Int64.max) }
        if deadlineOnly {
            let upcoming = dated.first { ($0.due ?? 0) >= JournalWidgetSnapshot.ms(entry.date) } ?? dated.first
            if let upcoming, let due = upcoming.due {
                let date = JournalWidgetSnapshot.date(due)
                let label = date < entry.date ? "Просрочено" : date.formatted(Date.FormatStyle()
                    .day().month(.abbreviated).locale(Locale(identifier: "ru_RU")))
                metric(label, hint: upcoming.title, large: label != "Просрочено")
            } else { metric("Нет сроков", hint: "Открыть задания", large: false) }
        } else {
            metric("\(snapshot.counts.tasks)", hint: snapshot.counts.tasks > 0 ? "К сдаче" : "Нет заданий")
            if !small {
                ForEach(Array(dated.prefix(tall ? 5 : 2).enumerated()), id: \.offset) { _, task in
                    Label(task.title, systemImage: "circle")
                        .lineLimit(1).font(.system(size: 13, weight: .semibold))
                }
            }
        }
    }

    private var quickAdd: some View {
        Group {
            if small {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack {
                        JournalMotif(petals: 4, depth: 0.25).fill(ink).frame(width: 40, height: 40)
                        Image(systemName: "plus").font(.system(size: 16, weight: .bold))
                            .foregroundStyle(colors[field])
                    }
                    Text("Пометка").font(.system(size: 16, weight: .bold)).lineLimit(1)
                }.padding(.top, 8)
            } else {
                HStack(alignment: .top, spacing: 7) {
                    action("Отметка", "chart.bar.xaxis", "add-grade")
                    action("Пропуск", "calendar.badge.minus", "add-absence")
                    action("Пометка", "pencil", "add-note")
                }.padding(.top, 12)
            }
        }
    }

    private func action(_ title: String, _ symbol: String, _ target: String) -> some View {
        Link(destination: URL(string: "journal-widget://open/" + target)!) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 16, weight: .bold))
                Text(title).lineLimit(1).minimumScaleFactor(0.75).font(.system(size: 11, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 55)
            .background(ink.opacity(0.09), in: JournalArch())
        }.foregroundStyle(ink)
    }

    private func metric(_ value: String, hint: String, large: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).lineLimit(large ? 1 : 2).minimumScaleFactor(0.55)
                .font(.system(size: large ? (small ? 35 : 40) : 22, weight: .black, design: .rounded))
                .widgetAccentable()
            Text(hint).lineLimit(2)
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(ink.opacity(0.87))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dayHeadline: String {
        switch entry.data?.day(on: entry.date)?.status {
        case "empty": "Занятий нет"
        case "scheduled": "День завершён"
        default: "Нет расписания"
        }
    }

    private func formatted(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "ru_RU")))
    }

    private func time(_ milliseconds: Int64) -> String {
        JournalWidgetSnapshot.date(milliseconds).formatted(Date.FormatStyle()
            .hour().minute().locale(Locale(identifier: "ru_RU")))
    }

    private func localDay(_ date: Date) -> String {
        let date = Calendar.autoupdatingCurrent.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
    }

    private func dayLabel(_ day: JournalWidgetSnapshot.Day) -> String {
        let parts = day.date.split(separator: "-")
        return parts.count == 3 ? "\(parts[2]).\(parts[1])" : day.date
    }
}

/// Dedicated system accessories. Never include a subject, room, teacher, grade,
/// absence total or task text, including in accessibility labels and placeholders.
private struct JournalLockWidget: View {
    @Environment(\.widgetFamily) var family
    let kind: JournalWidgetKind
    let entry: JournalWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label(compactTitle, systemImage: kind.symbol).lineLimit(1)
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 2) {
                        Image(systemName: kind.symbol).font(.system(size: 12, weight: .semibold))
                        centeredValue
                            .font(.system(size: 12, weight: .black, design: .rounded))
                            .monospacedDigit().minimumScaleFactor(0.65).lineLimit(1)
                    }
                    .padding(3).widgetAccentable()
                }
            default:
                HStack(spacing: 5) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 15, weight: .semibold)).widgetAccentable()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                        if kind == .lockTimer {
                            centeredValue.font(.system(size: 17, weight: .heavy, design: .rounded))
                                .monospacedDigit().lineLimit(1)
                        } else {
                            Text(compactTitle).font(.system(size: 14, weight: .heavy, design: .rounded))
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(kind.url)
    }

    private var compactTitle: String {
        switch kind {
        case .lockNext:
            if let next = entry.next {
                let time = JournalWidgetSnapshot.date(next.start)
                return "Пара в " + time.formatted(Date.FormatStyle()
                    .hour().minute().locale(Locale(identifier: "ru_RU")))
            }
            return entry.data?.day(on: entry.date)?.status == "empty" ? "Занятий нет" : "Расписание"
        case .lockProgress:
            let done = entry.rows.filter { JournalWidgetSnapshot.date($0.end) <= entry.date }.count
            return entry.rows.isEmpty ? "—" : "\(done) / \(entry.rows.count)"
        case .lockDay:
            if entry.rows.isEmpty {
                return entry.data?.day(on: entry.date)?.status == "empty" ? "Занятий нет" : "Расписание"
            }
            return "Пар: \(entry.rows.count)"
        case .lockOpen: return "Journal"
        default: return "—"
        }
    }

    @ViewBuilder private var centeredValue: some View {
        if kind == .lockTimer, let next = entry.deadline, next > entry.date {
            Text(timerInterval: entry.date...next, countsDown: true)
        } else { Text(compactTitle) }
    }
}

private struct JournalNativeWidget: Widget {
    let kind: JournalWidgetKind

    init() { self.init(kind: .timer) }

    init(kind: JournalWidgetKind) { self.kind = kind }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind.id, provider: JournalWidgetProvider(lockScreen: kind.locked)) { entry in
            if kind.locked {
                JournalLockWidget(kind: kind, entry: entry)
            } else {
                JournalHomeWidget(kind: kind, entry: entry)
            }
        }
        .configurationDisplayName(kind.title)
        .description(kind.locked ? "Без личных деталей, прямо на экране блокировки."
                     : "Данные из вашего дневника Journal на экране «Домой».")
        .supportedFamilies(kind.families)
    }
}

private struct JournalScheduleWidgetBundle: WidgetBundle {
    var body: some Widget {
        JournalNativeWidget(kind: .timer)
        JournalNativeWidget(kind: .next)
        JournalNativeWidget(kind: .progress)
        JournalNativeWidget(kind: .agenda)
        JournalNativeWidget(kind: .week)
        JournalNativeWidget(kind: .summary)
    }
}

private struct JournalRecordWidgetBundle: WidgetBundle {
    var body: some Widget {
        JournalNativeWidget(kind: .assignments)
        JournalNativeWidget(kind: .deadline)
        JournalNativeWidget(kind: .average)
        JournalNativeWidget(kind: .allowance)
        JournalNativeWidget(kind: .quickAdd)
        JournalNativeWidget(kind: .teacher)
        JournalNativeWidget(kind: .changes)
    }
}

private struct JournalLockWidgetBundle: WidgetBundle {
    var body: some Widget {
        JournalNativeWidget(kind: .lockTimer)
        JournalNativeWidget(kind: .lockNext)
        JournalNativeWidget(kind: .lockProgress)
        JournalNativeWidget(kind: .lockDay)
        JournalNativeWidget(kind: .lockOpen)
    }
}

@main
struct JournalWidgetBundle: WidgetBundle {
    var body: some Widget {
        JournalScheduleWidgetBundle().body
        JournalRecordWidgetBundle().body
        JournalLockWidgetBundle().body
    }
}
