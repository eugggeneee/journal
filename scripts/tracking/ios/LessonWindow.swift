import Foundation
import CoreFoundation

/// The host keeps only the current lesson number and its verified clock boundaries.
/// ActivityKit transports the smaller ContentState; the extension reads no app files.
struct LessonWindow: Equatable {
    let epoch, number: Int
    let startMs, endMs, segmentStartMs, segmentEndMs, verifiedAtMs: Int64

    static func integer(_ value: Any?) -> Int64? {
        // Do not use `is Bool` or `as? Bool`: on Darwin Foundation an
        // NSNumber containing the legitimate integers 0/1 can bridge to Bool.
        // Check the original Swift type before boxing and the original
        // Objective-C object's CF type before accepting a numeric bridge.
        guard let value, type(of:value) != Bool.self, type(of:value) != Float.self,
              type(of:value) != Double.self, type(of:value) != CGFloat.self else { return nil }
        let original = value as AnyObject
        guard let n = original as? NSNumber,
              CFGetTypeID(original) == CFNumberGetTypeID(), CFGetTypeID(n) == CFNumberGetTypeID(),
              ["c","C","s","S","i","I","l","L","q","Q"].contains(String(cString: n.objCType)),
              n.compare(NSNumber(value: n.int64Value)) == .orderedSame else { return nil }
        return n.int64Value
    }

    init?(_ args: [String:Any]) {
        guard Set(args.keys) == ["epoch","number","startMs","endMs","segmentStartMs","segmentEndMs","verifiedAtMs"],
              let e = Self.integer(args["epoch"]), e >= 0, let epoch = Int(exactly: e),
              let n = Self.integer(args["number"]), (1...7).contains(n),
              let start = Self.integer(args["startMs"]), let end = Self.integer(args["endMs"]),
              let segmentStart = Self.integer(args["segmentStartMs"]),
              let segmentEnd = Self.integer(args["segmentEndMs"]), let stamp = Self.integer(args["verifiedAtMs"]),
              // Journal dates are contemporary. Bound before arithmetic/Date conversion.
              (0...4_200_000_000_000).contains(start), (0...4_200_000_000_000).contains(end),
              (0...4_200_000_000_000).contains(stamp), start <= segmentStart, segmentStart < segmentEnd, segmentEnd <= end,
              LessonClock.calendar.isDate(LessonClock.date(start),inSameDayAs:LessonClock.date(end - 1))
        else { return nil }
        self.epoch = epoch; number = Int(n)
        startMs = start; endMs = end; segmentStartMs = segmentStart; segmentEndMs = segmentEnd; verifiedAtMs = stamp
    }

    func sameSegment(as other: Self) -> Bool {
        epoch == other.epoch && number == other.number &&
        startMs == other.startMs && segmentStartMs == other.segmentStartMs &&
        segmentEndMs == other.segmentEndMs && endMs == other.endMs
    }

    var day: String { LessonClock.dayID(startMs) }
    var validThroughMs: Int64 { min(segmentEndMs, verifiedAtMs + 1_200_000) }
    func fresh(at now: Int64) -> Bool { verifiedAtMs <= now && segmentStartMs <= now && now < validThroughMs }
}

/// Runner-private, numeric-only. Neither an app group nor extension entitlements are needed.
enum LessonTrackingStore {
    private static let key = "journal.lessonTracking.window"
    static func deviceEpoch(_ defaults: UserDefaults) -> Int64? {
        guard let value = defaults.object(forKey: "flutter.watchGeneration") else { return 0 }
        guard let epoch = LessonWindow.integer(value), epoch >= 0 else { return nil }
        return epoch
    }

    static func sync(_ args: [String:Any], at now: Int64 = LessonClock.ms(Date()),
                     defaults: UserDefaults = .standard) -> Bool {
        guard let epoch = LessonWindow.integer(args["epoch"]), epoch >= 0,
              epoch == deviceEpoch(defaults) else { return false }
        if args.count == 1 {
            defaults.removeObject(forKey: key)
            return true
        }
        guard let w = LessonWindow(args) else {
            defaults.removeObject(forKey: key)
            return false
        }
        // A foreground cache read may race a successful headless renewal.
        // Reject an older receipt for the exact still-live segment, even if
        // that older receipt has since expired. Invalidation and changed
        // segments above/below remain authoritative, rather than sticky.
        if let latest = current(at:now,defaults:defaults), w.sameSegment(as:latest),
           w.verifiedAtMs < latest.verifiedAtMs { return false }
        guard w.fresh(at:now) else {
            defaults.removeObject(forKey: key)
            return false
        }
        defaults.set(args,forKey:key)
        return true
    }

    /// A background fetch may only extend proof for an existing, still-live segment.
    /// Caller supplies actual ActivityKit state, never a flag from Flutter.
    static func refreshActive(_ args: [String:Any], active: Bool,
                              at now: Int64 = LessonClock.ms(Date()), defaults: UserDefaults = .standard) -> Bool {
        guard active, let old = current(at:now,defaults:defaults), let next = LessonWindow(args),
              next.sameSegment(as:old), next.fresh(at:now), next.verifiedAtMs > old.verifiedAtMs else { return false }
        defaults.set(args,forKey:key)
        return true
    }

    static func current(at now: Int64 = LessonClock.ms(Date()), defaults: UserDefaults = .standard) -> LessonWindow? {
        guard let args = defaults.dictionary(forKey:key), let w = LessonWindow(args),
              Int64(w.epoch) == deviceEpoch(defaults), w.fresh(at:now) else { return nil }
        return w
    }
}
