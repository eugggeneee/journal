import ActivityKit
import UIKit
import CoreFoundation

@available(iOS 17.0, *)
@MainActor
enum JournalActivityController {
    private static let authorization = ActivityAuthorizationInfo()
    private typealias Window = JournalWidgetBoundary.TrackingWindow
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

    private struct Request {
        let epoch, number: Int
        let startMs, endMs, segmentEndMs: Int64
        init?(_ args: [String:Any]) {
            func integer(_ key: String) -> Int64? {
                guard let value = args[key] as? NSNumber,
                      CFGetTypeID(value) != CFBooleanGetTypeID(),
                      NSNumber(value:value.int64Value) == value else { return nil }
                return value.int64Value
            }
            guard let epoch = integer("epoch"), epoch >= 0,
                  let lesson = integer("number"), (1...7).contains(lesson),
                  let start = integer("startMs"), let end = integer("endMs"),
                  let segment = integer("segmentEndMs"), start < segment, segment <= end,
                  let converted = Int(exactly:epoch) else { return nil }
            self.epoch = converted; number = Int(lesson); startMs = start; endMs = end; segmentEndMs = segment
        }
    }

    private static func sourceWindow(number: Int) -> Window? {
        guard authorization.areActivitiesEnabled,
              let epoch = JournalWidgetBoundary.DeviceGate.current()?.epoch,
              let bytes = WidgetRefreshStore.generation(file:WidgetStore.file,
                  includeHome:false,includeConfig:false)?.lock,
              let projection = try? JSONDecoder().decode(JournalWidgetBoundary.PublicProjection.self,from:bytes)
        else { return nil }
        // One wall-clock sample for the timestamp and Minsk date. Read the
        // currently committed lock projection, never the private home data.
        let instant = Date()
        guard JournalWidgetBoundary.DeviceGate.current()?.epoch == epoch else { return nil }
        return JournalWidgetBoundary.trackingWindow(projection,epoch:epoch,
            dayID:WidgetRefreshCore.dayID(instant),now:WidgetRefreshCore.ms(instant),number:number)
    }

    private static func eligible(_ request: Request) -> Window? {
        guard UIApplication.shared.applicationState == .active,
              let window = sourceWindow(number:request.number),
              window.epoch == request.epoch,
              window.accepts(start:request.startMs,end:request.endMs,segmentEnd:request.segmentEndMs)
        else { return nil }
        return window
    }

    private static func matches(_ activity: Activity<JournalLessonActivity>, _ window: Window) -> Bool {
        let state = activity.content.state
        guard let stale = activity.content.staleDate, stale > Date() else { return false }
        return activity.activityState == .active && activity.attributes.epoch == window.epoch &&
            activity.attributes.day == window.day && state.lesson == window.number &&
            state.startMs == window.startMs && state.endMs == window.nextBellMs
    }

    // A verified publication may extend the validity of the same active
    // segment, but never changes its displayed nearest bell or restarts an
    // expired activity. Always recheck after ActivityKit's asynchronous update.
    private static func refreshValidity(_ activity: Activity<JournalLessonActivity>, _ window: Window) async -> Bool {
        guard matches(activity,window) else { return false }
        let deadline = WidgetRefreshCore.date(window.validThroughMs)
        if activity.content.staleDate != deadline {
            await activity.update(ActivityContent(state:activity.content.state,staleDate:deadline))
        }
        guard let current = sourceWindow(number:window.number), matches(activity,current),
              let applied = activity.content.staleDate,
              applied <= WidgetRefreshCore.date(current.validThroughMs) else { return false }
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
                return deadline <= WidgetRefreshCore.date(window.validThroughMs)
            }
            return ["supported":authorization.areActivitiesEnabled,"active":active]
        }
    }

    /// Only the visible opt-in control calls this method. A widget link,
    /// publication, status query or app resume never starts tracking.
    static func start(_ args:[String:Any]) async -> Bool {
        guard let request = Request(args), eligible(request) != nil else {
            await reconcile()
            return false
        }
        let token = nextCommand()
        return await serialized { await startCurrent(request,token:token) }
    }

    private static func startCurrent(_ request: Request, token: UInt64) async -> Bool {
        guard command == token, let window = eligible(request) else { return false }
        var retained = false
        for activity in Activity<JournalLessonActivity>.activities {
            guard command == token else { return false }
            if !retained && matches(activity,window) { retained = true }
            else { await activity.end(nil,dismissalPolicy:.immediate) }
        }
        // Awaiting the old activity can cross the bell or a group/bells/
        // permission change. Re-read the live pointer and current command.
        guard command == token, let latest = eligible(request) else { return false }
        if let activity = Activity<JournalLessonActivity>.activities.first(where:{ matches($0,latest) }) {
            let valid = await refreshValidity(activity,latest)
            if valid && command == token && eligible(request) != nil { return true }
            await activity.end(nil,dismissalPolicy:.immediate)
            return false
        }
        let state = JournalLessonActivity.ContentState(startMs:latest.startMs,
            endMs:latest.nextBellMs,lesson:latest.number)
        let content = ActivityContent(state:state,staleDate:WidgetRefreshCore.date(latest.validThroughMs))
        do {
            let activity = try Activity<JournalLessonActivity>.request(attributes:.init(epoch:latest.epoch,day:latest.day),content:content,pushType:nil)
            // The serial widget writer is a separate queue. If it changed the
            // projection during the system request, remove only our activity.
            guard command == token, let current = eligible(request),
                  await refreshValidity(activity,current),
                  command == token, eligible(request) != nil else {
                await activity.end(nil,dismissalPolicy:.immediate)
                return false
            }
            return true
        } catch { return false }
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
        // A queued publication callback can run after a newer epoch has won.
        // Inspect the current pointer and epoch, not the old caller's epoch.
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
