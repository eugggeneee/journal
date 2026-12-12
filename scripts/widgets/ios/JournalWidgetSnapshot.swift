import Foundation

struct JournalWidgetSnapshot: Codable {
    struct Lesson: Codable, Identifiable {
        let number: Int
        let start: Int64
        let end: Int64
        let subject: String
        let room: String
        let teacher: String
        let breakStart: Int64?
        let breakEnd: Int64?

        var id: Int64 { start }
    }

    struct Day: Codable, Identifiable {
        let date: String
        let status: String
        let lessons: [Lesson]
        let changes: Int
        var id: String { date }
    }

    struct Task: Codable {
        let title: String
        let due: Int64?
    }

    struct Counts: Codable {
        let tasks: Int
        let grades: Int
        let absencesHours: Double
    }

    struct Allowance: Codable {
        let remaining: Double
        let limit: Double
    }

    let v: Int
    let generatedAt: Int64
    let validUntil: Int64
    let configured: Bool
    let themeMode: String
    let colors: [String: [String: String]]
    let days: [Day]
    let tasks: [Task]
    let counts: Counts
    let average: Double?
    let allowance: Allowance

    var expiry: Date { Self.date(validUntil) }

    static func date(_ ms: Int64) -> Date {
        Date(timeIntervalSince1970: Double(ms) / 1000)
    }

    static func ms(_ date: Date) -> Int64 {
        Int64(date.timeIntervalSince1970 * 1000)
    }

    private static let maxBytes = 192_000
    private static let filename = "widget-snapshot-v1.json"

    static func decode(_ data: Data, now: Date = Date()) -> Self? {
        guard data.count <= maxBytes,
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.v == 1, value.generatedAt <= ms(now) + 60_000,
              value.validUntil >= value.generatedAt,
              value.validUntil <= value.generatedAt + 14 * 86_400_000,
              value.days.count <= 16, value.tasks.count <= 60,
              value.days.allSatisfy({ day in
                  ["scheduled", "empty", "unknown"].contains(day.status)
                  && day.lessons.count <= 16 && day.lessons.allSatisfy { $0.start < $0.end }
              }) else { return nil }
        return value
    }

    static func file(in bundle: Bundle = .main) -> URL? {
        guard let group = bundle.object(forInfoDictionaryKey: "JournalWidgetGroup") as? String,
              group.hasPrefix("group."), !group.contains("$(") else { return nil }
        // Classic rewrites the entitlement as <original group>.<team ID> for
        // both bundles and records that authorized value under ALTAppGroups.
        let alternate = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        let prefix = group + "."
        let remapped = Set(alternate.filter { candidate in
            guard candidate.hasPrefix(prefix) else { return false }
            let team = String(candidate.dropFirst(prefix.count))
            return team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil
        })
        let candidates = (remapped.count == 1 ? Array(remapped) : []) + [group]
        return candidates.lazy.compactMap {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }.first?.appendingPathComponent(filename, isDirectory: false)
    }

    static func read() -> Self? {
        guard let file = file(),
              let bytes = try? Data(contentsOf: file) else { return nil }
        return decode(bytes)
    }

    func sanitizedForLock() -> Self {
        let safeDays = days.map { day in
            Day(date: day.date, status: day.status, lessons: day.lessons.map {
                Lesson(number: $0.number, start: $0.start, end: $0.end,
                       subject: "", room: "", teacher: "",
                       breakStart: $0.breakStart, breakEnd: $0.breakEnd)
            }, changes: 0)
        }
        return Self(v: v, generatedAt: generatedAt, validUntil: validUntil,
                    configured: configured, themeMode: "system", colors: [:], days: safeDays, tasks: [],
                    counts: Counts(tasks: 0, grades: 0, absencesHours: 0), average: nil,
                    allowance: Allowance(remaining: 0, limit: 0))
    }

    func lessons(on now: Date) -> [Lesson] {
        let calendar = Calendar.autoupdatingCurrent
        let date = calendar.dateComponents([.year, .month, .day], from: now)
        let key = String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
        return days.first(where: { $0.date == key })?.lessons.sorted(by: { $0.start < $1.start }) ?? []
    }

    func day(on now: Date) -> Day? {
        let calendar = Calendar.autoupdatingCurrent
        let date = calendar.dateComponents([.year, .month, .day], from: now)
        let key = String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
        return days.first(where: { $0.date == key })
    }

    func active(at date: Date) -> Lesson? {
        let now = Self.ms(date)
        return lessons(on: date).first(where: { $0.start <= now && now < $0.end })
    }

    func next(at date: Date) -> Lesson? {
        let now = Self.ms(date)
        return days.flatMap(\.lessons).filter({ $0.start > now }).min(by: { $0.start < $1.start })
    }

    func boundaries(after now: Date) -> [Date] {
        let start = Self.ms(now)
        let horizon = min(validUntil, start + 24 * 3_600_000)
        let lessons = days.flatMap(\.lessons)
        let deadline = tasks.compactMap(\.due)
        let midnight = Calendar.autoupdatingCurrent.nextDate(
            after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime
        ).map(Self.ms)
        let candidates: [Int64] = lessons.flatMap { lesson in
            [lesson.start, lesson.end] + [lesson.breakStart, lesson.breakEnd].compactMap { $0 }
        } + deadline + [midnight].compactMap { $0 } + [validUntil]
        return Set(candidates).filter { $0 > start + 1_000 && $0 <= horizon }
            .sorted().prefix(40).map(Self.date)
    }

    static func sample(at now: Date) -> Self {
        let calendar = Calendar(identifier: .gregorian)
        let keys: (Date) -> String = { date in
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
        let stamp = ms(now)
        func lesson(_ index: Int, _ from: Int64, _ to: Int64, _ subject: String,
                    _ room: String, _ teacher: String, _ lunch: Bool = false) -> Lesson {
            Lesson(number: index, start: stamp + from * 60_000, end: stamp + to * 60_000,
                   subject: subject, room: room, teacher: teacher,
                   breakStart: lunch ? stamp + 7 * 60_000 : nil,
                   breakEnd: lunch ? stamp + 12 * 60_000 : nil)
        }
        let agenda = [
            lesson(1, -130, -40, "Математика", "209", "М. А. Белова"),
            lesson(2, -24, 21, "Товароведение", "214", "А. С. Миронова", true),
            lesson(3, 35, 110, "Экономика", "313", "Е. Н. Волкова"),
            lesson(4, 125, 210, "Иностранный язык", "102", "И. Д. Юдина")
        ]
        let week = (0..<7).compactMap { offset -> Day? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: now) else { return nil }
            let rows = agenda.prefix(offset == 0 ? 4 : (offset + 2) % 5).map { lesson in
                let shift = Int64(offset) * 86_400_000
                return Lesson(number: lesson.number, start: lesson.start + shift, end: lesson.end + shift,
                              subject: lesson.subject, room: lesson.room, teacher: lesson.teacher,
                              breakStart: nil, breakEnd: nil)
            }
            return Day(date: keys(date), status: rows.isEmpty ? "empty" : "scheduled",
                       lessons: offset == 0 ? agenda : rows, changes: offset == 0 ? 2 : 0)
        }
        return Self(v: 1, generatedAt: stamp, validUntil: stamp + 7 * 86_400_000, configured: true,
                    themeMode: "system", colors: [:], days: week, tasks: [
                        Task(title: "Экономика · конспект", due: stamp + 86_400_000),
                        Task(title: "Математика · задачи 12–16", due: stamp + 2 * 86_400_000)
                    ], counts: Counts(tasks: 3, grades: 25, absencesHours: 2), average: 8.56,
                    allowance: Allowance(remaining: 8, limit: 10))
    }
}
