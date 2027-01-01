import Foundation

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
        check(LessonWindow.integer("12") == nil, "No string coercion")
        check(LessonWindow.integer(3.0) == nil, "No float coercion")
        check(LessonWindow.integer(NSNumber(value:UInt64.max)) == nil, "Overflow")
        for key in publicKeys {
            var fewer = args; fewer.removeValue(forKey:key)
            check(LessonWindow(fewer) == nil, "Missing " + key)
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
        defaults.set(true,forKey:"flutter.watchGeneration")
        check(LessonTrackingStore.deviceEpoch(defaults) == nil, "Malformed epoch fails closed")
        print("PASS: \(checks) tracking-window checks")
    }
}
