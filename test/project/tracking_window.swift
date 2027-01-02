import Foundation
import CoreFoundation

/// Run with: swiftc LessonClock.swift LessonWindow.swift JournalActivityModel.swift tracking_window.swift -o <temporary binary>.
@main
enum TrackingWindowTests {
    static func main() throws {
        let suite = "journal.tracking.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let start: Int64 = 1_798_790_400_000
        let t = start + 35 * 60_000
        let fetch = t - 10 * 60_000
        let second = t - 60_000
        let end = t + 45 * 60_000
        let publicKeys = ["epoch","number","startMs","segmentStartMs","segmentEndMs","endMs","verifiedAtMs"]
        let args: [String:Any] = ["epoch":0,"number":2,"startMs":start,"segmentStartMs":second,
                                 "segmentEndMs":end,"endMs":end,"verifiedAtMs":fetch]
        var checks = 0
        func check(_ actual: @autoclosure () -> Bool, _ why: String) {
            checks += 1
            if !actual() { fatalError(why) }
        }
        func with(_ key: String, _ value: Any) -> [String:Any] {
            var a = args; a[key] = value; return a
        }
        let expected = LessonWindow(args)!
        let activity = JournalLessonActivity.ContentState(startMs:start,endMs:end,lesson:2,
            segmentStartMs:second,lessonEndMs:end)
        func matches(_ state: JournalLessonActivity.ContentState, _ w: LessonWindow) -> Bool {
            state.matchesWindow(number:w.number,start:w.startMs,segmentStart:w.segmentStartMs,
                                segmentEnd:w.segmentEndMs,lessonEnd:w.endMs)
        }
        check(matches(activity,expected), "Complete activity identity")
        check(!matches(activity,LessonWindow(with("segmentStartMs",second - 30_000))!),
              "Changing the segment start ends tracking even when the displayed bell is unchanged")
        check(!matches(activity,LessonWindow(with("endMs",end + 60_000))!),
              "Changing the lesson end ends tracking even when the displayed bell is unchanged")
        check(!matches(activity,LessonWindow(with("number",3))!), "Other lesson cannot retain activity")
        let encoded = try JSONEncoder().encode(activity)
        let decoded = try JSONDecoder().decode(JournalLessonActivity.ContentState.self,from:encoded)
        check(decoded == activity && matches(decoded,expected), "Exact activity identity survives Codable")
        var legacy = try JSONSerialization.jsonObject(with:encoded) as! [String:Any]
        legacy.removeValue(forKey:"segmentStartMs")
        let partial = try JSONDecoder().decode(JournalLessonActivity.ContentState.self,
            from:JSONSerialization.data(withJSONObject:legacy))
        check(partial.lessonEndMs == end && partial.segmentStartMs == nil && !matches(partial,expected),
              "Partial older identity decodes but fails closed")
        legacy.removeValue(forKey:"lessonEndMs")
        let old = try JSONDecoder().decode(JournalLessonActivity.ContentState.self,
            from:JSONSerialization.data(withJSONObject:legacy))
        check(old.startMs == start && old.endMs == end && old.lesson == 2 &&
              old.segmentStartMs == nil && old.lessonEndMs == nil && !matches(old,expected),
              "Legacy ActivityKit content remains readable but never resumes tracking")
        check(LessonClock.route?.absoluteString == "journal-study://open/now", "Only the lesson-details route")
        check(LessonWindow.integer(true) == nil, "No Bool as integer")
        check(LessonWindow.integer(false) == nil, "No false as integer")
        check(LessonWindow.integer(NSNumber(value:true)) == nil, "No CFBoolean NSNumber as integer")
        check(LessonWindow.integer(NSNumber(value:false)) == nil, "No false CFBoolean NSNumber as integer")
        let integers: [(Any,Int64)] = [(0,0),(1,1),(Int8(1),1),(UInt8(0),0),
              (NSNumber(value:0),0),(NSNumber(value:1),1),(NSNumber(value:Int64.max),Int64.max),
              (NSNumber(value:UInt64(Int64.max)),Int64.max),(Int64.min,Int64.min)]
        for (numeric, exact) in integers {
            check(LessonWindow.integer(numeric) == exact, "Exact integer including legitimate 0/1")
        }
        check(LessonWindow.integer("12") == nil, "No string coercion")
        check(LessonWindow.integer(3.0) == nil, "No float coercion")
        check(LessonWindow.integer(Float(1)) == nil && LessonWindow.integer(CGFloat(1)) == nil,
              "No integral floating point coercion")
        check(LessonWindow.integer(NSNumber(value:1.25)) == nil, "No fractional NSNumber coercion")
        check(LessonWindow.integer(NSNumber(value:UInt64.max)) == nil, "Overflow")
        check(LessonWindow.integer(NSNumber(value:UInt64(Int64.max) + 1)) == nil, "First unsigned overflow")
        let jsonTypes = try JSONSerialization.jsonObject(with:Data("{\"f\":false,\"t\":true,\"zero\":0,\"one\":1}".utf8)) as! [String:Any]
        check(LessonWindow.integer(jsonTypes["f"]) == nil && LessonWindow.integer(jsonTypes["t"]) == nil &&
              LessonWindow.integer(jsonTypes["zero"]) == 0 && LessonWindow.integer(jsonTypes["one"]) == 1,
              "Actual JSON Foundation Boolean and integer bridges stay distinct")
        for key in publicKeys {
            var fewer = args; fewer.removeValue(forKey:key)
            check(LessonWindow(fewer) == nil, "Missing " + key)
            check(LessonWindow(with(key,NSNumber(value:true))) == nil, "CFBoolean cannot replace " + key)
            check(LessonWindow(with(key,false)) == nil, "Bool cannot replace " + key)
        }
        check(LessonWindow(with("room","101")) == nil, "No personal or surplus fields")
        for bad in [0,8,-1] { check(LessonWindow(with("number",bad)) == nil, "Lesson out of range") }
        check(LessonWindow(with("epoch",-1)) == nil, "Epoch out of range")
        check(LessonWindow(with("segmentStartMs",start - 1)) == nil, "Segment before lesson")
        check(LessonWindow(with("segmentStartMs",end)) == nil, "Empty segment")
        check(LessonWindow(with("segmentEndMs",end + 1)) == nil, "Segment outside lesson")
        check(LessonWindow(with("endMs",end + 86_400_000)) == nil, "Crosses study day")
        check(LessonWindow(with("startMs",Int64.min)) == nil, "Extreme start")
        check(LessonWindow(with("verifiedAtMs",Int64.max)) == nil, "Extreme freshness")
        check(expected.fresh(at:second), "Second half start inclusive")
        check(!expected.fresh(at:second - 1), "Clock rolled back into internal break")
        check(!expected.fresh(at:fetch - 1), "Future fetch")
        check(expected.fresh(at:fetch + 1_199_999), "Last fresh millisecond")
        check(!expected.fresh(at:fetch + 1_200_000), "20 minutes exactly is stale")
        let soon = t + 30_000
        let first = LessonWindow(with("segmentEndMs",soon))!
        check(first.validThroughMs == soon && first.fresh(at:soon - 1) && !first.fresh(at:soon), "Bell boundary")
        check(expected.validThroughMs == fetch + 1_200_000, "Freshness deadline")
        check(LessonTrackingStore.current(at:t,defaults:defaults) == nil, "No implicit start")
        check(LessonTrackingStore.sync(args,at:t,defaults:defaults), "First foreground sync")
        check(LessonTrackingStore.current(at:t,defaults:defaults) == expected, "Numeric handoff")
        let persisted = defaults.dictionary(forKey:"journal.lessonTracking.window")!
        check(Set(persisted.keys) == Set(publicKeys), "No personally identifying data in private store")
        check(LessonTrackingStore.current(at:fetch + 1_200_000,defaults:defaults) == nil, "Expired store")
        check(!LessonTrackingStore.sync(with("epoch",1),at:t,defaults:defaults), "Other generation rejected")
        check(LessonTrackingStore.current(at:t,defaults:defaults) == expected, "Other generation cannot clear newer data")
        check(LessonTrackingStore.sync(["epoch":0],at:t,defaults:defaults), "Explicit invalidation")
        check(LessonTrackingStore.current(at:t,defaults:defaults) == nil, "No stale window")
        check(LessonTrackingStore.sync(args,at:t,defaults:defaults), "Restore current")
        let next = with("verifiedAtMs",t)
        check(!LessonTrackingStore.refreshActive(next,active:false,at:t,defaults:defaults), "No worker start")
        check(!LessonTrackingStore.refreshActive(args,active:true,at:t,defaults:defaults), "No replay")
        let shifts: [(String,Int64)] = [("epoch",1),("number",3),("startMs",start - 1),
                                       ("segmentStartMs",second - 1),("segmentEndMs",end - 1),("endMs",end + 1)]
        for (k,v) in shifts {
            var shifted = next; shifted[k] = v
            check(!LessonTrackingStore.refreshActive(shifted,active:true,at:t,defaults:defaults), "Worker changed " + k)
        }
        check(!LessonTrackingStore.refreshActive(with("verifiedAtMs",t + 1),active:true,at:t,defaults:defaults), "Future refresh")
        let staleAt = fetch + 1_200_000
        check(!LessonTrackingStore.refreshActive(with("verifiedAtMs",staleAt),active:true,at:staleAt,defaults:defaults),
              "Stale activity cannot be revived")
        check(LessonTrackingStore.current(at:t,defaults:defaults) == expected, "Failed refresh has no side effects")
        check(LessonTrackingStore.refreshActive(next,active:true,at:t,defaults:defaults), "Active verified refresh")
        check(LessonTrackingStore.current(at:staleAt,defaults:defaults) == LessonWindow(next), "Only freshness extended")
        // A foreground read may have captured the previous timetable just before
        // the worker's newer confirmed fetch. Do not lose that newer proof.
        check(!LessonTrackingStore.sync(args,at:t,defaults:defaults), "Older foreground after worker rejected")
        check(LessonTrackingStore.current(at:t,defaults:defaults) == LessonWindow(next), "Newer deadline retained")
        check(LessonTrackingStore.sync(next,at:t,defaults:defaults), "Exact replay ACK is harmless")
        // No process-local state is required to reject the downgrade. A separate
        // preferences reader sees the stored window even after the host reloads.
        let reopened = UserDefaults(suiteName:suite)!
        check(LessonTrackingStore.current(at:t,defaults:reopened) == LessonWindow(next), "Restored latest proof")
        check(!LessonTrackingStore.sync(args,at:staleAt,defaults:reopened), "Expired older foreground after reload rejected")
        check(LessonTrackingStore.current(at:staleAt,defaults:reopened) == LessonWindow(next), "Stale read cannot delete newer proof")
        let changed = with("segmentStartMs",second - 1)
        check(LessonTrackingStore.sync(changed,at:t,defaults:reopened), "Different exact window remains authoritative")
        check(LessonTrackingStore.current(at:t,defaults:reopened) == LessonWindow(changed), "Changed boundaries replace old proof")
        check(LessonTrackingStore.sync(next,at:t,defaults:reopened), "Latest precise segment restored")
        check(LessonTrackingStore.sync(["epoch":0],at:t,defaults:defaults), "Cleared before worker")
        check(!LessonTrackingStore.refreshActive(next,active:true,at:t,defaults:defaults), "Cannot recreate cleared session")
        check(LessonTrackingStore.sync(args,at:t,defaults:defaults), "Restore current")
        defaults.set(1,forKey:"flutter.watchGeneration")
        check(LessonTrackingStore.current(at:t,defaults:defaults) == nil, "Changed group/import/restore fences old session")
        check(LessonTrackingStore.sync(with("epoch",1),at:t,defaults:defaults), "New generation accepted")
        check(!LessonTrackingStore.sync(["epoch":0],at:t,defaults:defaults), "Obsolete clear ignored")
        check(LessonTrackingStore.current(at:t,defaults:defaults)?.epoch == 1, "New session still present")
        check(!LessonTrackingStore.sync(with("epoch",1),at:end,defaults:defaults), "Stale sync cannot extend")
        check(defaults.object(forKey:"journal.lessonTracking.window") == nil, "Stale data removed")
        let epochKey = "flutter.watchGeneration"
        // Inspect the persisted property-list representation independently of
        // the production decoder. NSNumber true and integer 1 compare equal
        // by numeric value; the defaults implementation may retain the prior
        // representation on an equal-value write. Record exactly what the
        // native host reads instead of pretending the write changed its type.
        func epochXML(_ store: UserDefaults, _ name: String) throws -> String {
            guard let raw = store.persistentDomain(forName:name)?[epochKey] else { return "missing" }
            let data = try PropertyListSerialization.data(fromPropertyList:[epochKey:raw],format:.xml,options:0)
            return String(decoding:data,as:UTF8.self)
        }
        func observed(_ store: UserDefaults) -> String {
            guard let raw = store.object(forKey:epochKey) else { return "missing" }
            let object = raw as AnyObject
            guard let number = object as? NSNumber else { return String(reflecting:type(of:raw)) }
            return "swift=\(String(reflecting:type(of:raw))) objc=\(String(cString:number.objCType)) CFBoolean=\(CFGetTypeID(object) == CFBooleanGetTypeID())"
        }
        let oldEpochXML = try epochXML(defaults,suite)
        check(oldEpochXML.contains("<integer>1</integer>"), "Known numeric epoch before equal-value overwrite")
        defaults.set(true,forKey:epochKey)
        let overwrittenXML = try epochXML(defaults,suite)
        let booleanOverwrite = overwrittenXML.contains("<true/>")
        let retainedInteger = overwrittenXML.contains("<integer>1</integer>")
        print("Epoch equal-value overwrite: plist=\(booleanOverwrite ? "boolean" : retainedInteger ? "integer" : "unexpected") \(observed(defaults))")
        check(booleanOverwrite != retainedInteger, "Overwrite persistence must be exactly Boolean true or retained integer 1")
        if booleanOverwrite {
            check(LessonTrackingStore.deviceEpoch(defaults) == nil, "Actual Boolean overwrite fails closed")
        } else {
            check(LessonTrackingStore.deviceEpoch(defaults) == 1, "Retained actual integer epoch stays valid")
        }
        // Always exercise an actual malformed stored Boolean independently of
        // equal-value overwrite behavior; no skip or conditional rejection.
        let malformedSuite = "journal.tracking.malformed." + UUID().uuidString
        let malformed = UserDefaults(suiteName:malformedSuite)!
        defer { malformed.removePersistentDomain(forName:malformedSuite) }
        check(LessonTrackingStore.deviceEpoch(malformed) == 0, "Absent epoch remains initial zero")
        malformed.set(1,forKey:epochKey)
        check(LessonTrackingStore.deviceEpoch(malformed) == 1, "Stored integer 1 remains legitimate")
        let epochOne = with("epoch",1)
        check(LessonTrackingStore.sync(epochOne,at:t,defaults:malformed), "Seed valid epoch-one segment")
        let priorWindow = LessonWindow(malformed.dictionary(forKey:"journal.lessonTracking.window")!)!
        let malformedCases: [(String,(UserDefaults) -> Void)] = [
            ("<true/>",{ $0.set(true,forKey:epochKey) }),
            ("<false/>",{ $0.set(false,forKey:epochKey) }),
            ("<true/>",{ $0.set(NSNumber(value:true),forKey:epochKey) }),
            ("<false/>",{ $0.set(NSNumber(value:false),forKey:epochKey) }),
            ("<string>1</string>",{ $0.set("1",forKey:epochKey) }),
            ("<real>1.25</real>",{ $0.set(1.25,forKey:epochKey) }),
            ("<integer>-1</integer>",{ $0.set(-1,forKey:epochKey) })]
        for (expectedXML, seed) in malformedCases {
            malformed.removeObject(forKey:epochKey)
            let missingXML = try epochXML(malformed,malformedSuite)
            check(missingXML == "missing", "Malformed fixture does not retain previous equal value")
            seed(malformed)
            let storedXML = try epochXML(malformed,malformedSuite)
            print("Epoch malformed fixture: expected=\(expectedXML) \(observed(malformed))")
            check(storedXML.contains(expectedXML), "Malformed fixture stored exact typed property list")
            check(LessonTrackingStore.deviceEpoch(malformed) == nil, "Malformed epoch fails closed")
            let freshReader = UserDefaults(suiteName:malformedSuite)!
            check(LessonTrackingStore.deviceEpoch(freshReader) == nil, "Malformed epoch fails closed after reopen")
            check(LessonTrackingStore.current(at:t,defaults:freshReader) == nil, "Malformed generation cannot retain active window")
            check(!LessonTrackingStore.sync(epochOne,at:t,defaults:freshReader), "Malformed generation cannot authorize sync")
            var renewed = epochOne; renewed["verifiedAtMs"] = t
            check(!LessonTrackingStore.refreshActive(renewed,active:true,at:t,defaults:freshReader),
                  "Malformed generation cannot authorize worker extension")
            check(!LessonTrackingStore.sync(["epoch":1],at:t,defaults:freshReader), "Malformed generation cannot authorize arbitrary clear")
            check(LessonWindow(freshReader.dictionary(forKey:"journal.lessonTracking.window") ?? [:]) == priorWindow,
                  "Rejected malformed generation has no store side effects")
        }
        malformed.removeObject(forKey:epochKey)
        malformed.set(0,forKey:epochKey)
        check(LessonTrackingStore.deviceEpoch(malformed) == 0, "Actual stored integer zero is not false")
        malformed.set(1,forKey:epochKey)
        check(LessonTrackingStore.deviceEpoch(malformed) == 1, "Actual stored integer one is not true")
        print("PASS: \(checks) tracking-window checks")
    }
}
