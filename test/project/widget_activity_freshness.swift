import Foundation

@main
struct WidgetActivityFreshnessTests {
    static func main() {
        let n:Int64 = 1_798_000_000_000
        precondition(!JournalWidgetBoundary.isFresh(nil, now:n))
        precondition(!JournalWidgetBoundary.isFresh(n+1, now:n))
        precondition(JournalWidgetBoundary.isFresh(n, now:n))
        precondition(JournalWidgetBoundary.isFresh(n-1_199_999, now:n))
        precondition(!JournalWidgetBoundary.isFresh(n-1_200_000, now:n))
        precondition(!JournalWidgetBoundary.isFresh(n-1_200_001, now:n))
        precondition(!JournalWidgetBoundary.isFresh(Int64.min, now:Int64.max))
        precondition(JournalWidgetBoundary.isFresh(Int64.min, now:Int64.min))
        precondition(JournalWidgetBoundary.isFresh(Int64.max, now:Int64.max))
        print("PASS ActivityKit typed freshness: nil, future, 20-minute boundary, overflow")
    }
}
