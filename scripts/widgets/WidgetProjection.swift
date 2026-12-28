import Foundation
import CoreFoundation

/// Deliberately separate from the home projection. Encoding these allowlisted
/// types, rather than copying the input dictionary, keeps new personal fields
/// out of the file that must remain readable on the Lock Screen.
enum JournalWidgetBoundary {
    static let projectionLimit = 1024 * 1024
    static let lockLimit = 96 * 1024
    enum DayStatus: String, Codable {
        case scheduled, empty, possibleRest, notPublished, groupMissing, noGroup
        case unknown, offline, error, archiveUnavailable
    }
    enum Gap: String, Codable { case window, lunch, `break` }
    struct PublicSlot: Codable {
        let gapBefore: Gap?
        let number: Int
        let startMs, endMs, breakStartMs, breakEndMs: Int64?
        let lunchInside, lunchAfter: Bool?
    }
    enum PublicWarning: String, Codable { case offline, cached }
    struct PublicDay: Codable {
        let loading:Bool?
        let warning: PublicWarning?
        let startMs, endMs: Int64
        let status: DayStatus
        let verifiedAtMs: Int64?
        let timingValid: Bool
        let slots: [PublicSlot]
    }
    struct PublicProjection: Codable {
        let schema, epoch: Int
        let scope, studyDate, weekStart: String
        let validUntilMs: Int64
        let days: [String: PublicDay]
    }
    struct Header: Decodable {
        let schema, epoch: Int
        let scope, studyDate, weekStart: String
        let validUntilMs: Int64
    }

    // Flutter's shared_preferences_foundation stores these exact keys in
    // UserDefaults.standard. Use strict booleans; missing/corrupt settings
    // must not grant disclosure. Scope/epoch alone cannot fence a worker
    // that happens to read the new epoch between the separate gate writes.
    struct Disclosure: Decodable {
        let schema, epoch: Int
        let scope: String
        let personalAllowed, roomsAllowed: Bool
    }

    struct DeviceGate {
        let epoch: Int
        let personal, rooms: Bool

        static func current(_ defaults: UserDefaults = .standard) -> DeviceGate? {
            func epoch() -> Int? {
                guard let value = defaults.object(forKey:"flutter.widgetEpoch") as? NSNumber,
                      CFGetTypeID(value) != CFBooleanGetTypeID(),
                      value.intValue >= 0,
                      Double(value.intValue) == value.doubleValue else { return nil }
                return value.intValue
            }
            func flag(_ key: String) -> Bool {
                guard let value = defaults.object(forKey:key) as? NSNumber,
                      CFGetTypeID(value) == CFBooleanGetTypeID() else { return false }
                return value.boolValue
            }
            guard let before = epoch() else { return nil }
            let personal = flag("flutter.widgetV2Personal")
            let rooms = flag("flutter.widgetV2Rooms")
            guard epoch() == before else { return nil }
            return DeviceGate(epoch:before,personal:personal,rooms:rooms)
        }

        func permits(_ home: Disclosure, refreshSharesRooms: Bool) -> Bool {
            home.schema == 2 && home.scope == "home" && home.epoch == epoch &&
                (!home.personalAllowed || personal) &&
                (!home.roomsAllowed || rooms) &&
                (!refreshSharesRooms || (rooms && home.roomsAllowed))
        }
    }

    /// A typed non-optional boolean for ActivityKit start and reconcile.
    /// Missing, future, stale and overflowing timestamps fail closed.
    static func isFresh(_ stamp: Int64?, now: Int64) -> Bool {
        guard let stamp, stamp <= now else { return false }
        let (age, overflow) = now.subtractingReportingOverflow(stamp)
        return !overflow && age < 1_200_000
    }

    /// One verified live segment. The full slot end validates explicit opt-in;
    /// the next bell is the remaining internal break start or the pair end.
    /// Never silently track through an altered bell, break or another pair.
    struct TrackingWindow: Equatable {
        let epoch: Int
        let day: String
        let number: Int
        let startMs, slotEndMs, nextBellMs, validThroughMs: Int64

        func accepts(start: Int64, end: Int64, segmentEnd: Int64) -> Bool {
            startMs == start && slotEndMs == end && nextBellMs == segmentEnd
        }
    }

    static func trackingWindow(_ projection: PublicProjection?, epoch: Int,
                               dayID: String, now: Int64, number: Int) -> TrackingWindow? {
        guard let projection, epoch >= 0, projection.schema == 2,
              projection.scope == "lock", projection.epoch == epoch,
              projection.validUntilMs > now, dateID(dayID),
              let day = projection.days[dayID], day.status == .scheduled,
              day.startMs <= now, now < day.endMs,
              day.timingValid, day.warning == nil, day.loading != true,
              let verified = day.verifiedAtMs, isFresh(verified, now: now),
              (1...7).contains(number),
              (1...7).contains(day.slots.count),
              Set(day.slots.map(\.number)).count == day.slots.count else { return nil }

        // The entire day needs ordered, complete, nonoverlapping bells.
        // Defensive validation also rejects a damaged standalone projection.
        let (freshnessEnd, overflow) = verified.addingReportingOverflow(1_200_000)
        let validity = min(projection.validUntilMs,min(day.endMs,overflow ? Int64.max : freshnessEnd))
        var previousEnd = day.startMs
        var selected: TrackingWindow?
        for slot in day.slots.sorted(by: { $0.number < $1.number }) {
            guard (1...7).contains(slot.number),
                  let start = slot.startMs, let end = slot.endMs,
                  previousEnd <= start, start < end, end <= day.endMs else { return nil }
            previousEnd = end
            var boundary = end
            switch (slot.breakStartMs, slot.breakEndMs) {
            case (nil, nil): break
            case let (a?, b?):
                guard start < a, a < b, b < end else { return nil }
                if a <= now && now < b {
                    if slot.number == number { return nil }
                } else if now < a {
                    boundary = a
                }
            default: return nil
            }
            if slot.number == number && start <= now && now < boundary {
                selected = TrackingWindow(epoch:epoch,day:dayID,number:number,
                                          startMs:start,slotEndMs:end,nextBellMs:boundary,
                                          validThroughMs:min(validity,boundary))
            }
        }
        return selected
    }

    static func trackingInactiveTitle(nextBellMs: Int64, now: Int64) -> String {
        now >= nextBellMs ? "Отсчёт завершён" : "Проверьте расписание"
    }

    /// Reject rollover dates (e.g. 2027-02-29) rather than letting Calendar
    /// normalize them, and do not accept paths, alternate digits or URL escapes.
    static func dateID(_ value: String) -> Bool {
        let u = Array(value.utf8)
        guard u.count == 10, u[4] == 45, u[7] == 45,
              u.enumerated().allSatisfy({ (i,c) in i == 4 || i == 7 || (48...57).contains(c) }),
              let yr = Int(value.prefix(4)), (1...9999).contains(yr),
              let mo = Int(value.dropFirst(5).prefix(2)), (1...12).contains(mo),
              let dy = Int(value.suffix(2)), dy >= 1 else { return false }
        let leap = yr.isMultiple(of:4) && (!yr.isMultiple(of:100) || yr.isMultiple(of:400))
        return dy <= [31,leap ? 29:28,31,30,31,30,31,31,30,31,30,31][mo-1]
    }

    static func safeObject(home: Data, lock: Data, expectedEpoch: Int) throws -> [String: Any] {
        func invalid() -> CocoaError { CocoaError(.fileReadCorruptFile) }
        guard home.count <= projectionLimit, lock.count <= lockLimit else { throw invalid() }
        let decoder = JSONDecoder()
        let h = try decoder.decode(Header.self, from:home)
        let l = try decoder.decode(PublicProjection.self, from:lock)
        guard h.schema == 2, l.schema == 2, h.scope == "home", l.scope == "lock",
              h.epoch == expectedEpoch, l.epoch == h.epoch,
              dateID(l.studyDate), dateID(l.weekStart),
              h.studyDate == l.studyDate, h.weekStart == l.weekStart,
              h.validUntilMs == l.validUntilMs, l.days.count <= 31,
              l.days.allSatisfy({ id, day in
                  dateID(id) && day.endMs > day.startMs && day.slots.count <= 7 &&
                  Set(day.slots.map(\.number)).count == day.slots.count &&
                  day.slots.allSatisfy({ (1...7).contains($0.number) })
              }) else { throw invalid() }
        guard let safe = try JSONSerialization.jsonObject(with: JSONEncoder().encode(l)) as? [String:Any]
        else { throw invalid() }
        return safe
    }
}

enum JournalWidgetRoute {
    static let roots: Set<String> = ["now","schedule","tasks","grades","absences","week","actions",
                                    "addGrade","addAbsence","addMark"]
    // These are incoming navigation aliases, not visible old widgets.
    static let legacy: Set<String> = ["countdown","bell","next","day","finish","tomorrow","deadline",
        "note","recent","goal","limits","calendar","first","remaining","overdue","dueTomorrow",
        "add","checkToday","checkTomorrow"]
    static func token(_ url: URL) -> String? {
        guard let u = URLComponents(url:url,resolvingAgainstBaseURL:false),
              u.scheme == "journal-study", u.host == "open", u.port == nil,
              u.user == nil, u.password == nil, u.query == nil, u.fragment == nil else { return nil }
        let parts = u.percentEncodedPath.split(separator:"/",omittingEmptySubsequences:false)
        guard parts.first == "", parts.count == 2 || parts.count == 3 else { return nil }
        let name = String(parts[1])
        if parts.count == 2 { return roots.contains(name) || legacy.contains(name) ? name : nil }
        guard ["schedule","changes","week"].contains(name),
              ("2020-01-01"..."2100-01-01").contains(String(parts[2])),
              JournalWidgetBoundary.dateID(String(parts[2])) else { return nil }
        return name + "/" + String(parts[2])
    }
    static func url(_ token: String) -> URL? {
        guard let url = URL(string:"journal-study://open/" + token), self.token(url) == token else { return nil }
        return url
    }
}
