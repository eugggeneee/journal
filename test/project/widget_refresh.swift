// Compile with the two WidgetRefresh Swift sources, without an Apple SDK:
// swiftc scripts/widgets/WidgetRefresh{Core,Store}.swift test/project/widget_refresh.swift -o /tmp/widget-refresh
// /tmp/widget-refresh test/fixtures/PODNAM_30_10.htm
import Foundation

// The fixture supplies its own isolated folder. No app-group or device access.
enum WidgetStore { static let file: URL? = nil }

@main
struct WidgetRefreshTest {
    typealias Core = WidgetRefreshCore

    static func main() throws {
        for count in 0...7 {
            for current in 0...count {
                let input = (0..<count).map { $0 + 1 == current ? "▸ \(current)" : String($0 + 1) }
                for capacity in 2...8 {
                    let rows = Core.agendaRows(input, capacity: capacity)
                    assert(rows.count == min(count, capacity))
                    if count <= capacity {
                        assert(rows == input)
                    } else {
                        assert(rows.last == "Ещё \(count - capacity + 1)")
                        let start = input.firstIndex(of: rows[0])!
                        assert(Array(rows.dropLast()) == Array(input.dropFirst(start).prefix(capacity - 1)))
                    }
                    if current > 0 { assert(rows.contains("▸ \(current)")) }
                    if current < count && capacity >= 3 { assert(rows.contains(String(current + 1))) }
                }
            }
        }
        print("Agenda: 252 cases passed")
        let path = CommandLine.arguments.dropFirst().first ?? "test/fixtures/PODNAM_30_10.htm"
        let fixture = try Data(contentsOf: URL(fileURLWithPath: path))
        let cases = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("study_clock.csv")
        for line in try String(contentsOf: cases, encoding: .utf8).split(separator: "\n") {
            let item = line.split(separator: ",").map(String.init)
            let instant = Core.date(Int64(item[0])!)
            assert(Core.dayID(instant) == item[1])
            assert(Core.dayID(Core.target(instant, key: "tomorrow")) == item[2])
            let clock = Core.localCalendar.dateComponents([.hour, .minute], from: instant)
            assert(clock.hour! * 60 + clock.minute! == Int(item[3])!)
        }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = TimeZone(identifier: "Europe/Minsk")!
        let start = local.date(from: DateComponents(year: 2026, month: 10, day: 30))!
        let end = local.date(byAdding: .day, value: 1, to: start)!
        let days = ["2026-10-30", "2026-10-31"].enumerated().map { index, date in
            Core.Day(date: date, dayStartMs: Core.ms(local.date(byAdding: .day, value: index, to: start)!),
                     dayEndMs: Core.ms(local.date(byAdding: .day, value: index, to: end)!),
                     label: index == 0 ? "30 октября" : "31 октября", lunchAfter: 2,
                     bells: [
                        Core.Bell(number: 1, start: 500, end: 580, breakStart: nil, breakEnd: nil),
                        Core.Bell(number: 2, start: 595, end: 685, breakStart: 630, breakEnd: 655),
                        Core.Bell(number: 3, start: 705, end: 785, breakStart: nil, breakEnd: nil),
                        Core.Bell(number: 4, start: 800, end: 880, breakStart: nil, breakEnd: nil)
                     ], baseFetchMs: nil)
        }
        func config(_ group: String?, rooms: Bool = true, bells: Bool = true) -> Core.Config {
            .init(schema: 1, group: group, rooms: rooms, times: true, more: true, highlight: true,
                  days: group == nil ? [] : bells ? days : days.map {
                      .init(date: $0.date, dayStartMs: $0.dayStartMs, dayEndMs: $0.dayEndMs,
                            label: $0.label, lunchAfter: $0.lunchAfter, bells: [], baseFetchMs: nil)
                  })
        }
        let cfg = config("6312")
        let scope = cfg.scope(days[0].date)!
        var restored = cfg
        restored.epoch = 2
        assert(restored.scope(days[0].date) != scope)
        let slots = Core.parse(fixture, scope: scope)!
        assert(slots.map(\.number) == [1,2,3,4])
        assert(slots.first?.subject == "ТоварПродТов")
        assert(slots.first?.room == "304")
        assert(slots.last?.subject == "ЭкономикаОрган")
        assert(!slots.contains { $0.subject.contains("Кузнецова") })
        assert(Core.parse(fixture, scope: cfg.scope(days[1].date)!) == nil)
        let hidden = Core.parse(fixture, scope: config("6312", rooms: false).scope(days[0].date)!)!
        assert(hidden.allSatisfy(\.room.isEmpty))
        let subgroup = Core.parse(fixture, scope: config("6492").scope(days[0].date)!)!
        assert(subgroup.map(\.number) == [1,2,3])
        assert(subgroup[0].subject == "АнглЯз" && subgroup[0].room == "110 / 310")
        let mixed = Data("<p>30.10.26<p>│6312│1│Математика│301│А│<p>│││Физика│303│Б│".utf8)
        for bad in [0,8,16] {
            let invalid = mixed + Data("<p>│6312│\(bad)│Ошибка│305│Б│".utf8)
            assert(Core.parse(invalid,scope:scope) == nil)
        }
        let mixedSlots = Core.parse(mixed, scope: scope)
        assert(mixedSlots?.first?.subject == "Математика / Физика" && mixedSlots?.first?.room == "301 / 303")
        assert(Core.parse(fixture, scope: config("99999").scope(days[0].date)!) == nil)
        assert(Core.parse(Data(repeating: 65, count: Core.maxBytes + 1), scope: scope) == nil)
        assert(Core.parse(Data("<p>30.10.26<p>01.11.26<p>│6312│1│Математика│301│Преподаватель│".utf8), scope: scope) == nil)
        assert(Core.parse(Data("<p>На пятницу<p>│6312│1│Математика│301│Преподаватель│".utf8), scope: scope) == nil)
        assert(Core.parse(Data("<p>30.10.2026<p>│6312│1│Математика│301│Преподаватель│".utf8), scope: scope)?.first?.subject == "Математика")
        assert(Core.url(days[0].date)?.absoluteString == "https://bseumtc.by/schedule/public/rasp/PODNAM%2030_10.htm")
        assert(Core.url("2026-10-30&x=3") == nil)
        assert(Core.dayID(Core.target(start, key: "tomorrow", calendar: local), calendar: local) == days[1].date)
        assert(Core.dayID(Core.target(end, key: "day", calendar: local), calendar: local) == days[1].date)
        assert(Core.absolute(1440, scope: scope, calendar: local) == end)

        func result(_ scope: Core.Scope, _ code: Core.ResultCode = .updated, seconds: Int64 = 10) -> Core.Result {
            .init(scope: scope, checkedAtMs: scope.dayStartMs + seconds * 1000,
                  freshAtMs: scope.dayStartMs + 10_000, code: code, slots: slots,
                  etag: "fixture", modified: nil, retryAtMs: nil)
        }
        let record = result(scope)
        assert(Core.keys.count == 9)
        for key in Core.keys { assert((Core.card(key, result: record, minute: 540)?.lines.count ?? 0) >= 3) }
        assert(Core.card("day", result: record, minute: 540)?.lines[2].hasPrefix("▸ ") == true)
        assert(Core.card("tomorrow", result: record, minute: 540)?.lines[2].hasPrefix("▸ ") == false)
        assert(Core.card("now", result: record, minute: 540)?.lines[0] == slots[0].subject)
        assert(Core.card("next", result: record, minute: 540)?.lines[2] == slots[1].subject)
        assert(Core.card("remaining", result: record, minute: 600)?.lines[1] == "3")
        assert(Core.card("finish", result: record, minute: 540)?.lines[1] == "14:40")
        assert(Core.card("countdown", result: record, minute: 519)?.lines[1] == "1:01")
        assert(Core.card("countdown", result: record, minute: 520)?.lines[1] == "60")
        assert(Core.card("countdown", result: record, minute: 521)?.lines[1] == "59")
        assert(Core.card("countdown", result: record, minute: 620)?.countdownUntil == 630)
        assert(Core.card("countdown", result: record, minute: 630)?.countdownUntil == 655)
        assert(Core.card("countdown", result: record, minute: 655)?.countdownUntil == 685)
        assert(Core.card("bell", result: record, minute: 880)?.lines[0] == "Пары окончены")
        let baseTomorrow = ["Завтра", "08:40", "08:40 · Литература"]
        assert(Core.card("now", result: record, minute: 880, baseTomorrow: baseTomorrow)?.lines
               == ["Пары окончены", "30 октября", "Завтра в 08:40"])
        assert(Core.card("bell", result: record, minute: 880, baseTomorrow: baseTomorrow)?.lines
               == ["Пары окончены", "08:40", "Завтра · первая пара", "08:40 · Литература"])
        assert(Core.card("countdown", result: record, minute: 880,
                         tomorrow: result(cfg.scope(days[1].date)!), baseTomorrow: baseTomorrow)?.lines[1] == "08:20")
        let noBells = result(config("6312", bells: false).scope(days[0].date)!)
        for key in Core.keys.subtracting(["day","tomorrow","first"]) {
            assert(Core.card(key, result: noBells, minute: 540)?.lines[2] == "Проверьте звонки")
        }

        for key in Core.keys {
            for minute in [0, 500, 580, 630, 655, 880, 1439] {
                for sample in [record, noBells] {
                    let card = Core.card(key, result: sample, minute: minute,
                                         baseTomorrow: ["Завтра", "Нет данных", "31 октября"])!
                    assert(card.lines[1] != "—")
                    assert(!card.lines.contains("Завтра в Нет данных"))
                }
            }
        }
        assert(Core.dayID(start.addingTimeInterval(-1)) == "2026-10-29")
        assert(Core.dayID(start) == "2026-10-30")
        assert(Core.absolute(500, scope: scope) == start.addingTimeInterval(500 * 60))

        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temp) }
        let unrelated = temp.appendingPathComponent("other.json")
        try Data("private".utf8).write(to: unrelated)
        let data = try JSONEncoder().encode(cfg)
        let file = temp.appendingPathComponent("widgets.json")
        let snapshot = Data(#"{"frames":[{"at":1,"until":0,"verified":{"day":123},"cards":{"countdown":["До пары","5","Предмет 450"],"day":["Сегодня","1","Предмет 312"],"tasks":["Задания","1","Секрет"]}}]}"#.utf8)
        func publish(_ data: Data) throws -> Bool {
            try WidgetRefreshStore.publish(snapshot: snapshot, config: data, file: file) { value in
                if (try? Data(contentsOf: file)) == value { return false }
                try value.write(to: file, options: .atomic)
                return true
            }
        }
        let saved = try publish(data)
        let unchanged = try publish(data)
        assert(saved && !unchanged)
        let before = try Data(contentsOf: file)
        let exposed = String(decoding: before,as:UTF8.self)
        assert(!exposed.contains("Предмет") && !exposed.contains("Секрет") && exposed.contains("Сегодня"))
        assert(exposed.contains("До пары") && exposed.contains("123"))
        assert(WidgetRefreshStore.home(before,folder:temp) == snapshot)
        do {
            _ = try WidgetRefreshStore.publish(snapshot: snapshot,
                config: JSONEncoder().encode(config("6311")), file: file) { _ in
                    throw CocoaError(.fileWriteOutOfSpace)
                }
            assertionFailure("failed snapshot write must throw")
        } catch { }
        assert(WidgetRefreshStore.config(file: file)?.group == "6312")
        let after = try Data(contentsOf: file)
        assert(before == after)
        try WidgetRefreshStore.write(record, folder: temp)
        try WidgetRefreshStore.write(result(scope, .offline, seconds: 30), folder: temp)
        try WidgetRefreshStore.write(result(scope, .updated, seconds: 20), folder: temp)
        let last = WidgetRefreshStore.read(scope: scope, folder: temp)
        assert(last?.code == .offline && last?.slots == slots && last?.freshAtMs == record.freshAtMs)
        assert(WidgetRefreshStore.read(scope: config("6311").scope(days[0].date)!, folder: temp) == nil)
        let orphan = temp.appendingPathComponent("home-\(UUID().uuidString).json")
        try snapshot.write(to:orphan)
        let reset = try publish(JSONEncoder().encode(restored))
        assert(reset && WidgetRefreshStore.read(scope:scope,folder:temp) == nil)
        assert(!FileManager.default.fileExists(atPath:orphan.path))
        let cleared = try publish(JSONEncoder().encode(config(nil)))
        assert(WidgetRefreshStore.config(snapshot: before, file: file) == nil)
        assert(cleared && WidgetRefreshStore.read(scope: scope, folder: temp) == nil)
        // A foreground write invalidates the previously fetched pointer while
        // WidgetKit is reading its files. The retry must read one new coherent
        // generation, never combine old personal data and a new refresh scope.
        let newest = Data(#"{"frames":[{"at":2,"cards":{"countdown":["До пары","7","Новый предмет"]}}]}"#.utf8)
        func saveNewest(_ content: Data, _ cfg: Core.Config) throws {
            let _ = try WidgetRefreshStore.publish(snapshot:content,config:JSONEncoder().encode(cfg),file:file) {
                try $0.write(to:file,options:.atomic); return true
            }
        }
        try saveNewest(snapshot,cfg)
        var pointerReads=0
        let raced=WidgetRefreshStore.generation(file:file,includeHome:true,includeConfig:true) { url in
            pointerReads += 1
            let observed=try? Data(contentsOf:url)
            if pointerReads == 1 { try! saveNewest(newest,restored) }
            return observed
        }
        assert(pointerReads==3 && raced?.home==newest && raced?.config?.epoch==restored.epoch)
        let current=try Data(contentsOf:file)
        assert(raced?.lock==current)
        var lockReads=0
        let locked=WidgetRefreshStore.generation(file:file,includeHome:false,includeConfig:false) { url in
            lockReads += 1
            return try? Data(contentsOf:url)
        }
        assert(lockReads==1 && locked?.lock==current && locked?.home==nil && locked?.config==nil)
        let accidentallyRequested=WidgetRefreshStore.generation(file:file,includeHome:false,includeConfig:true)
        assert(accidentallyRequested?.lock==current && accidentallyRequested?.home==nil && accidentallyRequested?.config==nil)
        var rapid=0
        let unstable=WidgetRefreshStore.generation(file:file,includeHome:true,includeConfig:true) { url in
            rapid += 1
            let observed=try? Data(contentsOf:url)
            if rapid<=2 { try! saveNewest(rapid==1 ? snapshot:newest,rapid==1 ? cfg:restored) }
            return observed
        }
        assert(rapid==3 && unstable?.home==nil && unstable?.config==nil)
        assert(unstable?.lock == (try? Data(contentsOf:file)))
        try Data(repeating:1,count:JournalWidgetBoundary.projectionLimit+1).write(to:file)
        assert(WidgetRefreshStore.generation(file:file,includeHome:true,includeConfig:true)==nil)
        // V2 admission never bypasses validation. Equal ticks can be acknowledged
        // only if all effective data still matches the committed generation.
        let fixtureRoot = URL(fileURLWithPath:path).deletingLastPathComponent().appendingPathComponent("widgets/v2")
        let v2home = try Data(contentsOf:fixtureRoot.appendingPathComponent("home.json"))
        let v2lock = try Data(contentsOf:fixtureRoot.appendingPathComponent("lock.json"))
        let header = try JSONDecoder().decode(JournalWidgetBoundary.Header.self,from:v2home)
        var v2cfg = cfg; v2cfg.epoch = header.epoch
        let v2config = try JSONEncoder().encode(v2cfg)
        let v2file = temp.appendingPathComponent("v2/widgets.json")
        try FileManager.default.createDirectory(at:v2file.deletingLastPathComponent(),withIntermediateDirectories:false)
        var admissions=0, commits=0
        func publishV2(_ home:Data,_ lock:Data,_ config:Data,permit:(([String:Any])->Bool)?) throws -> Bool {
            try WidgetRefreshStore.publishV2(home:home,lock:lock,config:config,expectedEpoch:header.epoch,file:v2file,
                permit:permit) { bytes in commits += 1; try bytes.write(to:v2file,options:.atomic); return true }
        }
        let initial=try publishV2(v2home,v2lock,v2config,permit:nil)
        assert(initial && commits==1)
        let exact=try publishV2(v2home,v2lock,v2config,permit:{ safe in
            admissions += 1
            assert(WidgetRefreshStore.matchesV2(home:v2home,safe:safe,config:v2config,file:v2file))
            return false
        })
        assert(!exact && admissions==1 && commits==1)
        var modified=try JSONSerialization.jsonObject(with:v2home) as! [String:Any]
        modified["extra"]="different snapshot"
        let alternate=try JSONSerialization.data(withJSONObject:modified)
        let collision=try publishV2(alternate,v2lock,v2config,permit:{ safe in
            admissions += 1
            assert(!WidgetRefreshStore.matchesV2(home:alternate,safe:safe,config:v2config,file:v2file))
            return false
        })
        assert(!collision && admissions==2 && commits==1)
        do {
            _ = try publishV2(v2home,v2home,v2config,permit:{ _ in admissions += 1; return false })
            assertionFailure("Malformed lock must fail before the superseding decision")
        } catch { }
        assert(admissions==2 && commits==1)
        let unrelatedData = try Data(contentsOf: unrelated)
        assert(unrelatedData == Data("private".utf8))
        print("PASS: CP1251/UTF-8, strict date/group, all 9 cards, times, status, scope and atomic reset")
    }
}
