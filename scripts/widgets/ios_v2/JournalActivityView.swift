import SwiftUI
import WidgetKit
import ActivityKit

struct JournalLessonLiveWidget: Widget {
    private func timer(_ state:JournalLessonActivity.ContentState) -> some View {
        let a=WidgetRefreshCore.date(state.startMs),b=WidgetRefreshCore.date(state.endMs)
        return Text(timerInterval:a...max(a,b),countsDown:true,showsHours:false).monospacedDigit()
    }
    var body: some WidgetConfiguration {
        ActivityConfiguration(for:JournalLessonActivity.self) { c in
            HStack(spacing:12) {
                Image(systemName:c.isStale ? "checkmark.circle":"clock").font(.title2)
                VStack(alignment:.leading,spacing:4) {
                    Text(c.isStale ? "Отсчёт завершён":"Идёт пара № \(c.state.lesson)").font(.headline)
                    Text(c.isStale ? "Открыть расписание":"До ближайшего звонка").font(.caption)
                }; Spacer(); if !c.isStale {timer(c.state).font(.title2.bold())}
            }.padding(16).widgetURL(JournalWidgetRoute.url("now"))
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName:"clock") }
                DynamicIslandExpandedRegion(.trailing) { if !c.isStale {timer(c.state)} }
                DynamicIslandExpandedRegion(.center) {Text(c.isStale ? "Отсчёт завершён":"Пара № \(c.state.lesson)").font(.headline)}
                DynamicIslandExpandedRegion(.bottom) {Text(c.isStale ? "Открыть расписание":"До ближайшего звонка").font(.caption)}
            } compactLeading: { Image(systemName:"clock") }
              compactTrailing: { if c.isStale {Image(systemName:"checkmark")} else {timer(c.state).frame(maxWidth:58)} }
              minimal: {Image(systemName:c.isStale ? "checkmark":"clock")}
              .widgetURL(JournalWidgetRoute.url("now"))
        }
    }
}
