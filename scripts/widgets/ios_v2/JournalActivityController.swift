import ActivityKit
import UIKit

@available(iOS 17.0, *)
@MainActor
enum JournalActivityController {
    private static let authorization = ActivityAuthorizationInfo()
    static func status() -> [String:Bool] {
        ["supported":authorization.areActivitiesEnabled,
         "active":Activity<JournalLessonActivity>.activities.contains(where:{$0.activityState == .active || $0.activityState == .stale})]
    }

    /// The app calls this method only after the learner explicitly chooses to
    /// start from the current lesson sheet. Protected source is revalidated:
    /// sending a URL, picking a widget or reloading a timeline never starts one.
    static func start(_ args:[String:Any]) async -> Bool {
        guard UIApplication.shared.applicationState == .active, authorization.areActivitiesEnabled,
              let epoch=(args["epoch"] as? NSNumber)?.intValue,
              let lesson=(args["number"] as? NSNumber)?.intValue, (1...7).contains(lesson),
              let start=(args["startMs"] as? NSNumber)?.int64Value, let end=(args["endMs"] as? NSNumber)?.int64Value,
              let file=WidgetStore.file, let raw=try? Data(contentsOf:file),
              let safe=try? JSONDecoder().decode(JournalWidgetBoundary.PublicProjection.self,from:raw),
              epoch==UserDefaults.standard.integer(forKey:"flutter.widgetEpoch"),
              safe.schema==2,safe.epoch==epoch,safe.scope=="lock" else{return false}
        let n=WidgetRefreshCore.ms(Date()), id=WidgetRefreshCore.dayID(Date())
        guard start<=n,n<end, safe.validUntilMs>n, let day=safe.days[id],day.status == .scheduled,day.timingValid,day.warning==nil,day.loading != true,
              let verified=day.verifiedAtMs,verified<=n,n-verified<1_200_000,
              let s=day.slots.first(where:{$0.number == lesson && $0.startMs==start && $0.endMs==end})
        else{return false}
        if let a=s.breakStartMs,let b=s.breakEndMs,a<=n,n<b{return false}
        let until=s.breakStartMs.map{$0>n ? min(end,$0):end} ?? end
        let state=JournalLessonActivity.ContentState(startMs:start,endMs:until,lesson:lesson)
        let content=ActivityContent(state:state,staleDate:WidgetRefreshCore.date(until))
        for a in Activity<JournalLessonActivity>.activities {
            if a.attributes.epoch == epoch && a.attributes.day == id && a.content.state == state && a.activityState == .active {return true}
            await a.end(nil,dismissalPolicy:.immediate)
        }
        do {
            _ = try Activity<JournalLessonActivity>.request(attributes:.init(epoch:epoch,day:id),content:content,pushType:nil)
            return true
        } catch { return false }
    }
    static func stop() async -> Bool {
        for a in Activity<JournalLessonActivity>.activities {await a.end(nil,dismissalPolicy:.immediate)}
        return true
    }
    static func reconcile(epoch:Int) async {
        let n=WidgetRefreshCore.ms(Date()), id=WidgetRefreshCore.dayID(Date())
        let raw=WidgetStore.file.flatMap{try? Data(contentsOf:$0)}
        let s=raw.flatMap{try? JSONDecoder().decode(JournalWidgetBoundary.PublicProjection.self,from:$0)}
        for a in Activity<JournalLessonActivity>.activities {
            let item=a.content.state
            let current=s?.days[id]?.slots.contains { slot in
                slot.number == item.lesson && slot.startMs==item.startMs &&
                slot.endMs.map{$0 >= item.endMs} == true &&
                !(slot.breakStartMs.map{$0 <= n} == true && slot.breakEndMs.map{n < $0} == true)
            } ?? false
            let day=s?.days[id]
            let fresh=day?.verifiedAtMs.map{$0 <= n && n-$0 < 1_200_000} ?? false
            if !fresh || day?.warning != nil || day?.timingValid != true || day?.loading == true ||
               (s?.validUntilMs ?? 0) <= n || UserDefaults.standard.integer(forKey:"flutter.widgetEpoch") != epoch ||
               !current || s?.epoch != epoch || a.attributes.epoch != epoch || a.attributes.day != id ||
               a.activityState == .stale || n >= item.endMs { await a.end(nil,dismissalPolicy:.immediate) }
        }
    }
}
