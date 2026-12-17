import Foundation

enum WidgetRefreshStore {
    private static let configName = "refresh-config-v1.json"
    private static let resultPrefix = "refresh-result-v1-"

    static func config() -> WidgetRefreshCore.Config? {
        guard let url = WidgetStore.file?.deletingLastPathComponent().appendingPathComponent(configName),
              let data = bounded(url, limit: WidgetRefreshCore.configurationLimit) else { return nil }
        return WidgetRefreshCore.decodeConfig(data)
    }

    private static func bounded(_ file: URL, limit: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let read = try? handle.read(upToCount: limit + 1), read.count <= limit else { return nil }
        return read
    }

    static func writeConfig(_ data: Data, folder: URL) throws -> Bool {
        guard let config = WidgetRefreshCore.decodeConfig(data) else { return false }
        let url = folder.appendingPathComponent(configName)
        let oldData = bounded(url, limit: WidgetRefreshCore.configurationLimit)
        if oldData == data { return true }
        try save(data, to: url)
        // Keep only projections relevant to a configured group and date. No
        // directory supplied by a caller and no removal outside our namespace.
        let previousGroup = oldData.flatMap(WidgetRefreshCore.decodeConfig)?.group
        let dates = Set(previousGroup == config.group ? config.days.map { resultPrefix + $0.date + ".json" } : [])
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where file.lastPathComponent.hasPrefix(resultPrefix) && file.pathExtension == "json" {
            if !dates.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
        }
        return true
    }

    private static func destination(_ scope: WidgetRefreshCore.Scope, folder: URL) -> URL? {
        guard WidgetRefreshCore.url(scope.date) != nil else { return nil }
        return folder.appendingPathComponent(resultPrefix + scope.date + ".json")
    }

    static func read(scope: WidgetRefreshCore.Scope, folder: URL) -> WidgetRefreshCore.Result? {
        guard let file = destination(scope, folder: folder), let data = bounded(file, limit: 32 * 1024),
              let value = try? JSONDecoder().decode(WidgetRefreshCore.Result.self, from: data),
              value.scope == scope, value.slots.count <= 16,
              value.slots.allSatisfy({ (1...16).contains($0.number) }) else { return nil }
        return value
    }

    static func write(_ value: WidgetRefreshCore.Result, folder: URL) throws {
        guard let file = destination(value.scope, folder: folder) else { return }
        if let latest = read(scope: value.scope, folder: folder), latest.checkedAtMs > value.checkedAtMs {
            return
        }
        try save(JSONEncoder().encode(value), to: file)
    }

    private static func save(_ data: Data, to file: URL) throws {
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }
}
