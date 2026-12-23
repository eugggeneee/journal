import AppIntents
import Foundation

private final class NoWidgetRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private actor WidgetRefreshWorker {
    static let shared = WidgetRefreshWorker()
    private var running: [String: Task<Void, Never>] = [:]

    func run(date: Date, displayed: String, key: String) async {
        guard WidgetRefreshCore.keys.contains(key),
              let folder = WidgetStore.file?.deletingLastPathComponent(),
              let config = WidgetRefreshStore.config() else { return }
        let calendar = WidgetRefreshCore.localCalendar
        let dateKey = WidgetRefreshCore.dayID(date, calendar: calendar)
        guard displayed == dateKey, let scope = config.scope(dateKey),
              scope.dayStartMs == WidgetRefreshCore.ms(date) else { return }
        if let task = running[dateKey] { await task.value; return }
        let task = Task { await self.refresh(scope: scope, folder: folder) }
        running[dateKey] = task
        await task.value
        running[dateKey] = nil
    }

    private func refresh(scope: WidgetRefreshCore.Scope, folder: URL) async {
        typealias Core = WidgetRefreshCore
        let now = Core.ms(Date())
        let old = WidgetRefreshStore.read(scope: scope, folder: folder)
        if let old, (now - old.checkedAtMs < 20_000 ||
                     now < (old.retryAtMs ?? 0)) { return }
        guard let url = Core.url(scope.date) else { return }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if old?.hasSchedule == true {
            request.setValue(old?.etag, forHTTPHeaderField: "If-None-Match")
            request.setValue(old?.modified, forHTTPHeaderField: "If-Modified-Since")
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 8
        config.httpShouldSetCookies = false
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: NoWidgetRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var code = Core.ResultCode.offline
        var rows = old?.slots ?? []
        var freshAt = old?.freshAtMs
        var etag = old?.etag, modified = old?.modified, retryAt: Int64?
        do {
            let (bytes, raw) = try await session.bytes(for: request)
            guard let http = raw as? HTTPURLResponse, http.url == url else {
                return save(.invalid, scope: scope, folder: folder, old: old)
            }
            switch http.statusCode {
            case 200 where http.mimeType == "text/html" || http.mimeType == "application/xhtml+xml":
                if http.expectedContentLength > Int64(Core.maxBytes) {
                    return save(.invalid, scope: scope, folder: folder, old: old)
                }
                var data = Data()
                for try await byte in bytes {
                    if data.count >= Core.maxBytes { return save(.invalid, scope: scope, folder: folder, old: old) }
                    data.append(byte)
                }
                if let parsed = Core.parse(data, scope: scope) {
                    code = parsed == rows ? .unchanged : .updated
                    rows = parsed
                    freshAt = Core.ms(Date())
                    etag = header(http, name: "ETag")
                    modified = header(http, name: "Last-Modified")
                } else { code = .invalid }
            case 304 where old?.hasSchedule == true && (old?.etag != nil || old?.modified != nil):
                code = .unchanged
                freshAt = Core.ms(Date())
            case 404:
                code = .unpublished
            case 403, 429, 503:
                code = .throttled
                retryAt = retryAfter(http, from: now)
            default:
                code = .invalid
            }
        } catch let error as URLError where error.code == .timedOut {
            code = .timeout
        } catch {
            if Task.isCancelled { return }
            code = .offline
        }
        guard !Task.isCancelled, WidgetRefreshStore.config()?.scope(scope.date) == scope else { return }
        let result = Core.Result(scope: scope, checkedAtMs: Core.ms(Date()), freshAtMs: freshAt, code: code,
                                 slots: rows, etag: etag, modified: modified, retryAtMs: retryAt)
        try? WidgetRefreshStore.write(result, folder: folder)
    }

    private func retryAfter(_ response: HTTPURLResponse, from now: Int64) -> Int64 {
        let header = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces)
        var seconds = header.flatMap(Int64.init) ?? 900
        if let header, Int64(header) == nil {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            if let date = formatter.date(from: header) {
                seconds = (WidgetRefreshCore.ms(date) - now) / 1000
            }
        }
        return now + min(86_400, max(900, seconds)) * 1000
    }

    private func header(_ response: HTTPURLResponse, name: String) -> String? {
        guard let value = response.value(forHTTPHeaderField: name), value.count <= 256,
              !value.contains("\r"), !value.contains("\n") else { return nil }
        return value
    }

    private func save(_ code: WidgetRefreshCore.ResultCode, scope: WidgetRefreshCore.Scope,
                      folder: URL, old: WidgetRefreshCore.Result?) {
        guard !Task.isCancelled, WidgetRefreshStore.config()?.scope(scope.date) == scope else { return }
        let result = WidgetRefreshCore.Result(scope: scope, checkedAtMs: WidgetRefreshCore.ms(Date()),
              freshAtMs: old?.freshAtMs, code: code, slots: old?.slots ?? [],
              etag: old?.etag, modified: old?.modified, retryAtMs: nil)
        try? WidgetRefreshStore.write(result, folder: folder)
    }
}

@available(iOS 17.0, *)
struct JournalWidgetRefreshIntent: AppIntent {
    static let title: LocalizedStringResource = "Проверить расписание"
    static let openAppWhenRun = false
    static let isDiscoverable = false

    @Parameter(title: "Виджет")
    var key: String

    @Parameter(title: "Дата расписания")
    var displayed: String

    init() {}
    init(key: String, displayed: String) {
        self.key = key
        self.displayed = displayed
    }

    func perform() async throws -> some IntentResult {
        guard JournalWidgetBoundary.dateID(displayed), let scope=WidgetRefreshStore.config()?.scope(displayed) else {return .result()}
        let date=WidgetRefreshCore.date(scope.dayStartMs)
        await WidgetRefreshWorker.shared.run(date: date, displayed: displayed, key: key)
        // The interaction's timeline reload is system-owned; don't open the app.
        return .result()
    }
}
