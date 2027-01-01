import Foundation
#if os(iOS)
import ActivityKit
#endif

/// Activity attributes form a build-time contract between Runner and the
/// extension. The island and Lock Screen never carry the subject, room, group,
/// grades, notes or task titles, including in accessibility text.
@available(iOS 17.0, *)
struct JournalLessonActivity {
    struct ContentState: Codable, Hashable {
        let startMs, endMs: Int64
        let lesson: Int
        // endMs remains the displayed next bell. The complete segment identity
        // is separate from the countdown and changes invalidate the session.
        // Missing fields in older activities decode as nil and cannot match.
        let segmentStartMs, lessonEndMs: Int64?

        func matchesWindow(number: Int, start: Int64, segmentStart: Int64,
                           segmentEnd: Int64, lessonEnd: Int64) -> Bool {
            lesson == number && startMs == start && segmentStartMs == segmentStart &&
                endMs == segmentEnd && lessonEndMs == lessonEnd
        }
    }
    let epoch: Int
    let day: String
}

#if os(iOS)
@available(iOS 17.0, *)
extension JournalLessonActivity: ActivityAttributes {}
#endif
