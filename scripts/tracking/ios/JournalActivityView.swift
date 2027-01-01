import SwiftUI
import WidgetKit
import ActivityKit

struct JournalLessonPresentation: Widget {
    private func timer(_ state:JournalLessonActivity.ContentState) -> some View {
        let a=LessonClock.date(state.startMs),b=LessonClock.date(state.endMs)
        return Text(timerInterval:a...max(a,b),countsDown:true,showsHours:false).monospacedDigit()
    }
    private func finished(_ context:ActivityViewContext<JournalLessonActivity>) -> Bool {
        LessonClock.ms(Date()) >= context.state.endMs
    }
    private func inactive(_ context:ActivityViewContext<JournalLessonActivity>) -> Bool {
        context.isStale || finished(context)
    }
    private func inactiveTitle(_ context:ActivityViewContext<JournalLessonActivity>) -> String {
        finished(context) ? "Отсчёт завершён" : "Проверьте расписание"
    }
    private func glyph(_ context:ActivityViewContext<JournalLessonActivity>,compact:Bool=false) -> String {
        if finished(context) { return compact ? "checkmark" : "checkmark.circle" }
        if context.isStale { return compact ? "exclamationmark" : "exclamationmark.circle" }
        return "clock"
    }
    var body: some WidgetConfiguration {
        ActivityConfiguration(for:JournalLessonActivity.self) { c in
            HStack(spacing:12) {
                Image(systemName:glyph(c)).font(.title2)
                VStack(alignment:.leading,spacing:4) {
                    Text(inactive(c) ? inactiveTitle(c):"Идёт пара № \(c.state.lesson)").font(.headline)
                    Text(inactive(c) ? "Открыть расписание":"До ближайшего звонка").font(.caption)
                }; Spacer(); if !inactive(c) {timer(c.state).font(.title2.bold())}
            }.padding(16).widgetURL(LessonClock.route)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName:glyph(c)) }
                DynamicIslandExpandedRegion(.trailing) { if !inactive(c) {timer(c.state)} }
                DynamicIslandExpandedRegion(.center) {Text(inactive(c) ? inactiveTitle(c):"Пара № \(c.state.lesson)").font(.headline)}
                DynamicIslandExpandedRegion(.bottom) {Text(inactive(c) ? "Открыть расписание":"До ближайшего звонка").font(.caption)}
            } compactLeading: { Image(systemName:glyph(c)) }
              compactTrailing: { if inactive(c) {Image(systemName:glyph(c,compact:true))} else {timer(c.state).frame(maxWidth:58)} }
              minimal: {Image(systemName:glyph(c,compact:true))}
              .widgetURL(LessonClock.route)
        }
    }
}

@main
struct JournalTrackingBundle: WidgetBundle {
    var body: some Widget { JournalLessonPresentation() }
}
