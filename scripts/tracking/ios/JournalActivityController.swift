import ActivityKit
import UIKit
import CoreFoundation

@available(iOS 17.0, *)
@MainActor
enum JournalActivityController {
    private static let authorization = ActivityAuthorizationInfo()
    private typealias Window = LessonWindow
    // MainActor serializes synchronous work, not the intervals across an
    // awaited Activity.end. A later explicit stop/start cancels an older start.
    private static var command: UInt64 = 0
    private static func nextCommand() -> UInt64 { command &+= 1; return command }

    // Keep platform commands FIFO even when ActivityKit suspends an actor.
    // In particular a new start must not reuse an activity that a previous
    // Stop is still ending. The queue retains only the latest Task handle.
    private static var tail: Task<Void,Never>?
    private static func serialized<T: Sendable>(_ body: @escaping @MainActor () async -> T) async -> T {
        let predecessor = tail
        let operation = Task { @MainActor in
            if let predecessor { await predecessor.value }
            return await body()
        }
        tail = Task { @MainActor in _ = await operation.value }
        return await operation.value
    }

    private static func sourceWindow(number: Int) -> Window? {
        guard authorization.areActivitiesEnabled,
              let window = LessonTrackingStore.current(),
              window.number == number else { return nil }
        return window
    }

    private static func eligible(_ request: Window) -> Window? {
        guard UIApplication.shared.applicationState == .active,
              let window = sourceWindow(number:request.number),
              window == request else { return nil }
        return window
    }

    private static func matches(_ activity: Activity<JournalLessonActivity>, _ window: Window) -> Bool {
        let state = activity.content.state
        guard let stale = activity.content.staleDate, stale > Date() else { return false }
        return activity.activityState == .active && activity.attributes.epoch == window.epoch &&
            activity.attributes.day == window.day && state.matchesWindow(number:window.number,
                start:window.startMs,segmentStart:window.segmentStartMs,
                segmentEnd:window.segmentEndMs,lessonEnd:window.endMs)
    }

    // A verified timetable may extend the validity of the same active
    // segment, but never changes its displayed nearest bell or restarts an
    // expired activity. Always recheck after ActivityKit's asynchronous update.
    private static func refreshValidity(_ activity: Activity<JournalLessonActivity>, _ window: Window) async -> Bool {
        guard matches(activity,window) else { return false }
        let deadline = LessonClock.date(window.validThroughMs)
        if activity.content.staleDate != deadline {
            await activity.update(ActivityContent(state:activity.content.state,staleDate:deadline))
        }
        guard let current = sourceWindow(number:window.number), matches(activity,current),
              let applied = activity.content.staleDate,
              applied <= LessonClock.date(current.validThroughMs) else { return false }
        return true
    }

    static func status() async -> [String:Bool] {
        // Reopening the sheet or Settings after the bell must not offer Stop
        // merely because iOS has retained an expired/stale Live Activity.
        await serialized {
            await reconcileCurrent()
            let active = Activity<JournalLessonActivity>.activities.contains { activity in
                guard let window = sourceWindow(number:activity.content.state.lesson),
                      matches(activity,window), let deadline = activity.content.staleDate else { return false }
                return deadline <= LessonClock.date(window.validThroughMs)
            }
            return ["supported":authorization.areActivitiesEnabled,"active":active]
        }
    }

    /// Only the visible opt-in starts a timer. Opening a link or the app never does.
    static func start(_ args:[String:Any]) async -> Bool {
        guard let request = Window(args), eligible(request) != nil else {
            await reconcile()
            return false
        }
        let token = nextCommand()
        return await serialized { await startCurrent(request,token:token) }
    }

    private static func startCurrent(_ request: Window, token: UInt64) async -> Bool {
        guard command == token, let window = eligible(request) else { return false }
        var retained = false
        for activity in Activity<JournalLessonActivity>.activities {
            guard command == token else { return false }
            if !retained && matches(activity,window) { retained = true }
            else { await activity.end(nil,dismissalPolicy:.immediate) }
        }
        // Awaiting the old activity can cross the bell or a group/bells/
        // permission change. Re-read the latest timetable and current command.
        guard command == token, let latest = eligible(request) else { return false }
        if let activity = Activity<JournalLessonActivity>.activities.first(where:{ matches($0,latest) }) {
            let valid = await refreshValidity(activity,latest)
            if valid && command == token && eligible(request) != nil { return true }
            await activity.end(nil,dismissalPolicy:.immediate)
            return false
        }
        let state = JournalLessonActivity.ContentState(startMs:latest.startMs,
            endMs:latest.segmentEndMs,lesson:latest.number,segmentStartMs:latest.segmentStartMs,
            lessonEndMs:latest.endMs)
        let content = ActivityContent(state:state,staleDate:LessonClock.date(latest.validThroughMs))
        do {
            let activity = try Activity<JournalLessonActivity>.request(attributes:.init(epoch:latest.epoch,day:latest.day),content:content,pushType:nil)
            // A new timetable or stop may supersede this request during an await.
            guard command == token, let current = eligible(request),
                  await refreshValidity(activity,current),
                  command == token, eligible(request) != nil else {
                await activity.end(nil,dismissalPolicy:.immediate)
                return false
            }
            return true
        } catch { return false }
    }

    /// Confirm only a session already requested by the user. Do not recover a
    /// stale session from a schedule fetch or overwrite a foreground decision.
    static func refreshActive(_ args: [String:Any]) async -> Bool {
        let issued = command
        return await serialized {
            guard issued == command, UIApplication.shared.applicationState == .background,
                  let next = Window(args), let old = sourceWindow(number:next.number),
                  let active = Activity<JournalLessonActivity>.activities.first(where:{ matches($0,old) }),
                  LessonTrackingStore.refreshActive(args,active:true) else { return false }
            guard await refreshValidity(active,next), issued == command,
                  sourceWindow(number:next.number) == next else {
                await reconcileCurrent()
                return false
            }
            return true
        }
    }

    static func stop() async -> Bool {
        _ = nextCommand()
        return await serialized {
            for activity in Activity<JournalLessonActivity>.activities {
                await activity.end(nil,dismissalPolicy:.immediate)
            }
            return true
        }
    }

    static func reconcile() async {
        await serialized { await reconcileCurrent() }
    }

    private static func reconcileCurrent() async {
        // The schedule may have changed while an earlier operation was suspended.
        // Re-sample for each exact activity after every await.
        for activity in Activity<JournalLessonActivity>.activities {
            guard let window = sourceWindow(number:activity.content.state.lesson),
                  await refreshValidity(activity,window) else {
                await activity.end(nil,dismissalPolicy:.immediate)
                continue
            }
        }
    }
}
