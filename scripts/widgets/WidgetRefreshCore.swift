import Foundation

// Shared source: Runner writes only the narrow configuration; the extension
// independently writes public, date-scoped projections, never widgets.json.
enum WidgetRefreshCore {
    // Сохраняем текущую пару и следующую при дефиците места.
    static func agendaRows(_ labels: [String], capacity: Int) -> [String] {
        guard labels.count > capacity else { return labels }
        let visible = max(1, capacity - 1)
        let active = labels.firstIndex { $0.hasPrefix("▸ ") } ?? 0
        let first = min(active, labels.count - visible)
        return Array(labels.dropFirst(first).prefix(visible)) + ["Ещё \(labels.count - visible)"]
    }

    static let keys: Set<String> = ["day", "tomorrow", "now", "next", "first",
                                    "remaining", "bell", "finish", "countdown"]
    static let maxBytes = 512 * 1024
    static let configurationLimit = 32 * 1024

    struct Config: Codable {
        let schema: Int
        let group: String?
        let rooms, times, more, highlight: Bool
        let days: [Day]
        var epoch: Int? = nil

        var valid: Bool {
            schema == 1 && days.count <= 14 && Set(days.map(\.date)).count == days.count &&
                (group.map { $0.range(of: #"^[0-9]{3,5}$"#, options: .regularExpression) != nil } ?? days.isEmpty) &&
                days.allSatisfy(\.valid)
        }
        func scope(_ date: String) -> Scope? {
            guard valid, let group, let day = days.first(where: { $0.date == date }) else { return nil }
            return Scope(group: group, rooms: rooms, times: times, more: more, highlight: highlight,
                         date: day.date, dayStartMs: day.dayStartMs, dayEndMs: day.dayEndMs,
                         label: day.label, lunchAfter: day.lunchAfter, bells: day.bells.sorted { $0.number < $1.number }, epoch: epoch)
        }
    }

    struct Day: Codable {
        let date: String
        let dayStartMs, dayEndMs: Int64
        let label: String
        let lunchAfter: Int
        let bells: [Bell]
        let baseFetchMs: Int64?

        var valid: Bool {
            date.range(of: #"^20[0-9]{2}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil &&
                dayStartMs >= 946_684_800_000 && dayEndMs > dayStartMs && dayEndMs <= 4_102_444_800_000 &&
                (79_200_000...97_200_000).contains(dayEndMs - dayStartMs) &&
                label.count <= 48 && bells.count <= 16 && Set(bells.map(\.number)).count == bells.count &&
                (0...16).contains(lunchAfter) && bells.allSatisfy(\.valid)
        }
    }

    struct Bell: Codable, Equatable {
        let number, start, end: Int
        let breakStart, breakEnd: Int?

        var valid: Bool {
            (1...16).contains(number) && (0..<1440).contains(start) &&
                (start + 1...1440).contains(end) &&
                ((breakStart == nil && breakEnd == nil) ||
                    (breakStart.map { start < $0 } == true && breakEnd.map { $0 < end } == true &&
                        (breakStart ?? 0) < (breakEnd ?? 0)))
        }
    }

    struct Scope: Codable, Equatable {
        let group: String
        let rooms, times, more, highlight: Bool
        let date: String
        let dayStartMs, dayEndMs: Int64
        let label: String
        let lunchAfter: Int
        let bells: [Bell]
        var epoch: Int? = nil
    }

    struct Slot: Codable, Equatable {
        let number: Int
        let subject, room: String
    }

    enum ResultCode: String, Codable {
        case updated, unchanged, offline, timeout, invalid, unpublished, throttled
    }

    struct Result: Codable {
        let scope: Scope
        let checkedAtMs: Int64
        let freshAtMs: Int64?
        let code: ResultCode
        let slots: [Slot]
        let etag, modified: String?
        let retryAtMs: Int64?

        var hasSchedule: Bool { freshAtMs != nil && !slots.isEmpty }
        var successful: Bool { code == .updated || code == .unchanged }

        // Device wall time can move backwards. A future result is neither a
        // usable schedule nor a reason to suppress a new manual refresh.
        func valid(at now: Int64) -> Bool {
            checkedAtMs >= 0 && checkedAtMs <= now &&
                (freshAtMs.map { $0 >= 0 && $0 <= checkedAtMs } ?? true)
        }

        func shouldWait(at now: Int64) -> Bool {
            guard valid(at: now) else { return false }
            let retry = retryAtMs.map {
                $0 >= checkedAtMs && $0 - checkedAtMs <= 86_400_000 && now < $0
            } ?? false
            return now - checkedAtMs < 20_000 || retry
        }
    }

    struct Card: Equatable {
        let lines: [String]
        let countdownUntil: Int?
    }

    static var localCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Minsk") ?? TimeZone(secondsFromGMT: 10800)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    static func ms(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }
    static func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }
    static func dayID(_ date: Date, calendar: Calendar = localCalendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    static func target(_ date: Date, key: String, calendar: Calendar = localCalendar) -> Date {
        let today = calendar.startOfDay(for: date)
        return key == "tomorrow" ? (calendar.date(byAdding: .day, value: 1, to: today) ?? today) : today
    }
    static func absolute(_ minute: Int, scope: Scope, calendar: Calendar = localCalendar) -> Date? {
        if minute == 1440 { return date(scope.dayEndMs) }
        guard (0..<1440).contains(minute) else { return nil }
        return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0,
                             of: date(scope.dayStartMs), matchingPolicy: .nextTime)
    }
    static func time(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }

    static func url(_ date: String) -> URL? {
        guard date.range(of: #"^20[0-9]{2}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else { return nil }
        let p = date.split(separator: "-")
        return URL(string: "https://bseumtc.by/schedule/public/rasp/PODNAM%20\(p[2])_\(p[1]).htm")
    }

    static func decodeConfig(_ data: Data) -> Config? {
        guard data.count <= configurationLimit, let config = try? JSONDecoder().decode(Config.self, from: data),
              config.valid else { return nil }
        return config
    }

    private static let cp1251: [UInt32] = [
        0x0402,0x0403,0x201A,0x0453,0x201E,0x2026,0x2020,0x2021,
        0x20AC,0x2030,0x0409,0x2039,0x040A,0x040C,0x040B,0x040F,
        0x0452,0x2018,0x2019,0x201C,0x201D,0x2022,0x2013,0x2014,
        0x0098,0x2122,0x0459,0x203A,0x045A,0x045C,0x045B,0x045F,
        0x00A0,0x040E,0x045E,0x0408,0x00A4,0x0490,0x00A6,0x00A7,
        0x0401,0x00A9,0x0404,0x00AB,0x00AC,0x00AD,0x00AE,0x0407,
        0x00B0,0x00B1,0x0406,0x0456,0x0491,0x00B5,0x00B6,0x00B7,
        0x0451,0x2116,0x0454,0x00BB,0x0458,0x0405,0x0455,0x0457,
    ]

    private static func decoded(_ data: Data) -> String? {
        let head = String(decoding: data.prefix(4096), as: UTF8.self)
        let explicit = matches(#"(?i)charset\s*=\s*["']?\s*([\w-]+)"#, in: head).first?[1].lowercased()
        if explicit == "utf-8" || explicit == "utf8" { return String(data: data, encoding: .utf8) }
        if explicit == nil, let utf = String(data: data, encoding: .utf8) { return utf }
        if let explicit, !["windows-1251", "cp1251", "windows1251"].contains(explicit) { return nil }
        var result = String.UnicodeScalarView()
        result.reserveCapacity(data.count)
        for b in data {
            let code: UInt32 = b < 0x80 ? UInt32(b) : b < 0xC0 ? cp1251[Int(b) - 0x80] : (0x0410 + UInt32(b) - 0xC0)
            if let scalar = UnicodeScalar(code) { result.append(scalar) }
        }
        return String(result)
    }

    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let s = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: s.length)).map { match in
            (0..<match.numberOfRanges).map { match.range(at: $0).location == NSNotFound ? "" : s.substring(with: match.range(at: $0)) }
        }
    }

    private static func replace(_ pattern: String, in text: String, with replacement: String = "") -> String {
        text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }

    private static func entities(_ text: String) -> String {
        guard let expression = try? NSRegularExpression(pattern: #"&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);"#) else { return text }
        let s = text as NSString
        let out = NSMutableString(string: text)
        let known = ["nbsp":" ","amp":"&","lt":"<","gt":">","quot":"\"","apos":"'"]
        for m in expression.matches(in: text, range: NSRange(location: 0, length: s.length)).reversed() {
            let e = s.substring(with: m.range(at: 1))
            var value = known[e]
            if e.hasPrefix("#x"), let n = UInt32(e.dropFirst(2), radix: 16), let u = UnicodeScalar(n) {
                value = String(u)
            } else if e.hasPrefix("#"), let n = UInt32(e.dropFirst()), let u = UnicodeScalar(n) {
                value = String(u)
            }
            if let value { out.replaceCharacters(in: m.range, with: value) }
        }
        return out as String
    }

    private static func short(_ s: String) -> String {
        let normalized = replace(#"\s+"#, in: s, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return String(String.UnicodeScalarView(normalized.unicodeScalars.prefix(64)))
    }

    // Same public table columns and subgroup joining as the Dart parser.
    // A verified, nonempty matching date is required before replacing a good widget.
    static func parse(_ data: Data, scope: Scope) -> [Slot]? {
        guard !data.isEmpty, data.count <= maxBytes, let html = decoded(data),
              url(scope.date) != nil else { return nil }
        var text = replace(#"(?is)<!--.*?-->|<(style|script)\b.*?</\1>"#, in: html)
        if let body = text.range(of: "<body", options: .caseInsensitive) { text = String(text[body.lowerBound...]) }
        text = replace(#"(?i)<p\b[^>]*>"#, in: text, with: "\u{001E}")
        let trim = CharacterSet.whitespacesAndNewlines
        var headers = "", group = ""
        var lesson: Int?
        var subjects: [Int: [String]] = [:], rooms: [Int: [String]] = [:]
        for chunk in text.components(separatedBy: "\u{001E}") {
            let p = entities(replace(#"\s+"#, in: replace(#"<[^>]*>"#, in: chunk), with: " "))
                .replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: trim)
            if p.isEmpty { continue }
            if !p.contains("│") { headers += p + " "; continue }
            var cells = p.components(separatedBy: "│").map { $0.trimmingCharacters(in: trim) }
            if cells.first == "" { cells.removeFirst() }
            if cells.last == "" { cells.removeLast() }
            guard cells.count == 5,
                  cells[0].isEmpty || cells[0].range(of: #"^[0-9]{3,5}$"#, options: .regularExpression) != nil,
                  cells[1].isEmpty || cells[1].range(of: #"^[0-9]{1,2}$"#, options: .regularExpression) != nil else { continue }
            if !cells[0].isEmpty { group = cells[0]; lesson = nil }
            if !cells[1].isEmpty { lesson = Int(cells[1]) }
            if group == scope.group, let n = lesson, !(1...7).contains(n) { return nil }
            guard group == scope.group, let n = lesson, !cells[2].isEmpty, cells[2] != "√" else { continue }
            // Do not retain the teacher column, unique subgroup grouping uses only subject and room.
            if !(subjects[n] ?? []).contains(cells[2]) { subjects[n, default: []].append(cells[2]) }
            let room = short(cells[3])
            if scope.rooms, !room.isEmpty, !(rooms[n] ?? []).contains(room) { rooms[n, default: []].append(room) }
        }
        let d = scope.date.split(separator: "-")
        let found = Set(matches(#"(?<!\d)(\d{2})\.(\d{2})\.(?:20)?(\d{2})(?!\d)"#, in: headers)
            .map { "\($0[1]).\($0[2]).\($0[3])" })
        let expected = "\(d[2]).\(d[1]).\(d[0].suffix(2))"
        // Reject accidental mixes of dates and never invent a free day on 200+empty.
        guard found == [expected], !subjects.isEmpty else { return nil }
        return subjects.keys.sorted().map {
            Slot(number: $0, subject: subjects[$0, default: []].joined(separator: " / "),
                 room: short(rooms[$0, default: []].joined(separator: " / ")))
        }
    }

    static func card(_ key: String, result: Result, minute: Int,
                     tomorrow: Result? = nil, baseTomorrow: [String]? = nil) -> Card? {
        guard keys.contains(key), result.hasSchedule else { return nil }
        let s = result.scope
        let slots = result.slots
        let bells = Dictionary(uniqueKeysWithValues: s.bells.map { ($0.number, $0) })
        func start(_ slot: Slot) -> String { bells[slot.number].map { time($0.start) } ?? "№ \(slot.number)" }
        func row(_ slot: Slot) -> String {
            let label = (s.times ? bells[slot.number].map { s.more ? "\(time($0.start))–\(time($0.end))" : time($0.start) } : nil)
                ?? "№ \(slot.number)"
            return [label, slot.subject, slot.room].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        func output(_ lines: [String], until: Int? = nil) -> Card { Card(lines: lines, countdownUntil: until) }
        let remaining = slots.filter { (bells[$0.number]?.end ?? -1) > minute }
        let first = remaining.first
        let firstBell = first.flatMap { bells[$0.number] }
        let isSplit = firstBell.map { b in b.breakStart.map { minute >= $0 && minute < (b.breakEnd ?? 0) } ?? false } ?? false
        let live = firstBell.map { minute >= $0.start && !isSplit } ?? false
        if key == "day" || key == "tomorrow" {
            let lines = slots.map { slot in
                (key == "day" && s.highlight && live && slot == first ? "▸ " : "") + row(slot)
            }
            return output([key == "day" ? "Сегодня" : "Завтра", key == "day" ? "\(slots.count)" : start(slots[0])] + lines)
        }
        if key == "first" {
            let first = slots[0]
            return output(["Первая пара", start(first), [first.subject, first.room].filter { !$0.isEmpty }.joined(separator: " · ")]
                          + (s.more ? slots.dropFirst().map(row) : []))
        }
        // Never show a clock derived from an incomplete or overlapping bell plan.
        let ordered = slots.compactMap { bells[$0.number] }
        let noBells = ordered.count != slots.count || zip(ordered, ordered.dropFirst()).contains { $0.0.end > $0.1.start }
        if noBells {
            let labels = ["bell":"До звонка","now":"Текущая пара","next":"Следующий кабинет",
                          "remaining":"Осталось пар","finish":"Конец занятий","countdown":"Отсчёт дня"]
            return output([labels[key] ?? "Расписание", "Нет звонков", "Проверьте звонки"])
        }
        let rest = "Пары окончены"
        if key == "remaining" {
            let rows = remaining.map { (s.highlight && live && $0 == first ? "▸ " : "") + row($0) }
            return output(["Осталось пар", "\(remaining.count)", first == nil ? rest : "Всего: \(slots.count)"] + rows)
        }
        if key == "finish" {
            return output(["Конец занятий", time(ordered.last!.end), first == nil ? rest : "Осталось пар: \(remaining.count)"] + remaining.map(row))
        }
        if key == "next" {
            if let next = remaining.dropFirst(live ? 1 : 0).first {
                return output(["Дальше · \(start(next))", next.room.isEmpty ? start(next) : next.room, next.subject]
                              + (s.more ? remaining.dropFirst(live ? 2 : 1).map(row) : []))
            }
            return output(["Дальше", first == nil ? rest : "Последняя пара", s.label])
        }
        guard let first, let bell = firstBell else {
            let baseline = baseTomorrow.flatMap { card -> [String]? in
                card.count >= 3 && card[0] == "Завтра" && card[1].range(of: #"^(?:[0-2][0-9]:[0-5][0-9]|№ [0-9]+)$"#, options: .regularExpression) != nil ? card : nil
            }
            let validTomorrow = tomorrow.flatMap { $0.hasSchedule ? $0 : nil }
            let nextStart = validTomorrow.flatMap { next -> String? in
                guard let first = next.slots.first else { return nil }
                return next.scope.bells.first(where: { $0.number == first.number }).map { time($0.start) } ?? "№ \(first.number)"
            } ?? baseline?[1]
            if key == "now" { return output([rest, s.label, nextStart.map { "Завтра в \($0)" } ?? "Расписание"]) }
            let tail: [String]
            if s.more, let next = validTomorrow {
                let profile = Dictionary(uniqueKeysWithValues: next.scope.bells.map { ($0.number, $0) })
                tail = next.slots.map { slot in
                    let times = s.times ? profile[slot.number].map { "\(time($0.start))–\(time($0.end))" } : nil
                    return [times ?? "№ \(slot.number)", slot.subject, slot.room].filter { !$0.isEmpty }.joined(separator: " · ")
                }
            } else if s.more, let baseline {
                tail = Array(baseline.dropFirst(2))
            } else { tail = [] }
            let pairs: String
            switch slots.count % 10 {
            case 1 where slots.count != 11: pairs = "пара"
            case 2...4 where !(12...14).contains(slots.count): pairs = "пары"
            default: pairs = "пар"
            }
            return output([rest, nextStart ?? s.label, nextStart == nil ? "\(slots.count) \(pairs)" : "Завтра · первая пара"] + tail)
        }
        let end: Int, reason: String
        if isSplit {
            end = bell.breakEnd!; reason = "до продолжения"
        } else if !live {
            end = bell.start; reason = first == slots.first ? "до начала" : "до пары"
        } else if let a = bell.breakStart, let b = bell.breakEnd, minute < a {
            end = a; reason = b - a >= 20 ? "до обеда" : "до перерыва"
        } else {
            end = bell.end
            reason = remaining.count == 1 ? "до конца занятий" :
                s.lunchAfter == first.number ? "до обеда" : "до конца пары"
        }
        let tail = [[first.subject, first.room].filter { !$0.isEmpty }.joined(separator: " · ")]
            + remaining.dropFirst().prefix(s.more ? 6 : 1).map(row)
        if key == "countdown" {
            let left = max(0, end - minute)
            let digits = left > 60 ? String(format: "%d:%02d", left / 60, left % 60) : String(left)
            return output([reason, digits, "Пара № \(first.number) · \(time(end))"] + tail,
                          until: end)
        }
        if key == "bell" { return output([live ? "До звонка" : "До начала", time(end), "Пара № \(first.number)"] + tail, until: end) }
        let name = live ? first.subject : (isSplit || first != slots.first ? "Перемена" : "До первой пары")
        let hint = [live ? "" : first.subject, first.room.isEmpty ? "" : "каб. \(first.room)",
                    live ? "до \(time(end))" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
        return output([name, time(end), hint] + remaining.dropFirst().map(row), until: end)
    }
}
