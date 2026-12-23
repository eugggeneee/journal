import Foundation
import ActivityKit

/// Activity attributes form a build-time contract between Runner and the
/// extension. The island and Lock Screen never carry the subject, room, group,
/// grades, notes or task titles, including in accessibility text.
@available(iOS 17.0, *)
struct JournalLessonActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let startMs, endMs: Int64
        let lesson: Int
    }
    let epoch: Int
    let day: String
}
