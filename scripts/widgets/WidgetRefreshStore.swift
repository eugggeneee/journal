import Foundation

enum WidgetRefreshStore {
    private static let configName = "refresh-config-v1.json"
    private static let resultPrefix = "refresh-result-v1-"

    private struct Reference: Decodable { let refreshID: UUID }

    private static func configFile(_ snapshot: Data, folder: URL) -> URL? {
        guard let id = try? JSONDecoder().decode(Reference.self, from: snapshot).refreshID else { return nil }
        return folder.appendingPathComponent("refresh-config-\(id.uuidString).json")
    }

    static func config(snapshot: Data? = nil, file: URL? = WidgetStore.file) -> WidgetRefreshCore.Config? {
        guard let file, let bytes = snapshot ?? bounded(file, limit: JournalWidgetBoundary.projectionLimit),
              let url = configFile(bytes, folder: file.deletingLastPathComponent()),
              let data = bounded(url, limit: WidgetRefreshCore.configurationLimit) else { return nil }
        return WidgetRefreshCore.decodeConfig(data)
    }

    private static func homeFile(_ bytes: Data, folder: URL) -> URL? {
        struct Home: Decodable { let homeID: UUID }
        guard let id = try? JSONDecoder().decode(Home.self, from: bytes).homeID else { return nil }
        return folder.appendingPathComponent("home-\(id.uuidString).json")
    }

    // The home file and the protected refresh configuration are immutable.
    // One atomic pointer switch exposes both together. Old snapshots are
    // understood during upgrade. Never recover an unrelated generation.
    static func home(_ bytes: Data, folder: URL) -> Data? {
        guard let url = homeFile(bytes, folder:folder) else { return bytes }
        return bounded(url, limit: JournalWidgetBoundary.projectionLimit)
    }

    struct Generation {
        let lock: Data
        let home: Data?
        let config: WidgetRefreshCore.Config?
    }

    // A timeline can start just before a foreground publish replaces the
    // pointer and removes its immutable files. Never show a private snapshot
    // or refresh scope from an obsolete pointer in that race. Retry against
    // the latest committed generation, or use only its redacted lock data if
    // updates are still arriving. The test hook simulates an interleaved commit.
    static func generation(file: URL?, includeHome: Bool, includeConfig: Bool,
                           readPointer: ((URL) -> Data?)? = nil) -> Generation? {
        guard let file else { return nil }
        let read = readPointer ?? { bounded($0, limit: JournalWidgetBoundary.projectionLimit) }
        let folder = file.deletingLastPathComponent()
        var latest = read(file)
        // Lock-only callers must never open the private files, even if they
        // mistakenly request an interactive refresh configuration.
        if !includeHome {
            return latest.map { Generation(lock: $0, home: nil, config: nil) }
        }
        for _ in 0..<2 {
            guard let pointer = latest else { return nil }
            let home = self.home(pointer, folder: folder)
            let config = includeConfig && home != nil ? self.config(snapshot: pointer, file: file) : nil
            latest = read(file)
            if latest == pointer {
                return Generation(lock: pointer, home: home, config: config)
            }
        }
        return latest.map { Generation(lock: $0, home: nil, config: nil) }
    }

    private static func redacted(_ frames: [[String:Any]]) -> [[String:Any]] {
        let allowed = Set(["countdown","bell","finish","deadline","add","addGrade","day",
                           "tomorrow","remaining","first","dueTomorrow","overdue"])
        return frames.map { frame in
            var safe: [String:[String]] = [:]
            for (key,lines) in (frame["cards"] as? [String:[String]] ?? [:])
                where allowed.contains(key) && lines.count >= 2 {
                safe[key] = Array(lines.prefix(2)) + [""]
            }
            return ["at":frame["at"] ?? 0,"until":frame["until"] ?? 0,"cards":safe,
                    "verified":frame["verified"] as? [String:Int64] ?? [:]]
        }
    }

    // The serial bridge queue owns publication. Configuration remains fully
    // protected. Only its opaque identifier goes in the lock-readable file.
    static func publish(snapshot: Data, config: Data, file: URL,
                        commit: (Data) throws -> Bool) throws -> Bool {
        guard let valid = WidgetRefreshCore.decodeConfig(config),
              var object = try JSONSerialization.jsonObject(with: snapshot) as? [String: Any],
              let frames = object["frames"] as? [[String:Any]] else { throw CocoaError(.fileReadCorruptFile) }
        object["frames"] = redacted(frames)
        return try publishGeneration(home: snapshot, safe: object, config: config, valid: valid, file: file, commit: commit)
    }

    static func publishV2(home: Data, lock: Data, config: Data, expectedEpoch: Int, file: URL,
                          permit: (([String: Any]) -> Bool)? = nil,
                          commit: (Data) throws -> Bool) throws -> Bool {
        guard let valid = WidgetRefreshCore.decodeConfig(config), valid.epoch == expectedEpoch else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let safe = try JournalWidgetBoundary.safeObject(home: home, lock: lock, expectedEpoch: expectedEpoch)
        // Even a superseded request must pass the same schema/privacy gate.
        guard permit?(safe) ?? true else { return false }
        return try publishGeneration(home: home, safe: safe, config: config, valid: valid, file: file, commit: commit)
    }

    // Equal ticks are replayable only for the already committed effective
    // payload. Compare protected bytes on disk rather than retaining a second
    // private copy in the ordering gate or persisting timing metadata.
    static func matchesV2(home snapshot: Data, safe: [String: Any], config: Data, file: URL) -> Bool {
        guard let pointer = bounded(file, limit: JournalWidgetBoundary.projectionLimit),
              let priorHome = home(pointer, folder: file.deletingLastPathComponent()), priorHome == snapshot,
              let priorConfig = configFile(pointer, folder: file.deletingLastPathComponent()),
              bounded(priorConfig, limit: WidgetRefreshCore.configurationLimit) == config,
              var prior = (try? JSONSerialization.jsonObject(with: pointer)) as? [String: Any] else { return false }
        prior.removeValue(forKey: "homeID")
        prior.removeValue(forKey: "refreshID")
        guard let old = try? JSONSerialization.data(withJSONObject: prior, options: [.sortedKeys]),
              let new = try? JSONSerialization.data(withJSONObject: safe, options: [.sortedKeys]) else { return false }
        return old == new
    }

    private static func publishGeneration(home snapshot: Data, safe: [String:Any], config: Data,
                                           valid: WidgetRefreshCore.Config, file: URL,
                                           commit: (Data) throws -> Bool) throws -> Bool {
        var object = safe
        let folder = file.deletingLastPathComponent()
        let old = try? Data(contentsOf: file)
        let previous = old.flatMap { configFile($0, folder: folder) }
        let prior = previous.flatMap { bounded($0, limit: WidgetRefreshCore.configurationLimit) }
        let reuse = prior == config ? old.flatMap { try? JSONDecoder().decode(Reference.self, from: $0) } : nil
        let oldHome = old.flatMap { homeFile($0,folder:folder) }
        let same = oldHome.flatMap { try? Data(contentsOf:$0) } == snapshot
        let homeID = same ? oldHome!.deletingPathExtension().lastPathComponent.dropFirst(5).description : UUID().uuidString
        let targetHome = folder.appendingPathComponent("home-\(homeID).json")
        object["homeID"] = homeID
        object["refreshID"] = (reuse?.refreshID ?? UUID()).uuidString
        let encoded = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        guard let target = configFile(encoded, folder: folder) else { throw CocoaError(.fileReadCorruptFile) }
        if reuse == nil { try save(config, to: target) }
        do {
            if !same { try save(snapshot, to:targetHome) }
            let changed = try commit(encoded)
            if let oldHome, oldHome != targetHome { try? FileManager.default.removeItem(at:oldHome) }
            if let previous, previous != target { try? FileManager.default.removeItem(at: previous) }
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(configName))
            // A process death between writing the protected files and switching
            // the pointer can leave unreferenced generations on disk.
            for item in (try? FileManager.default.contentsOfDirectory(at:folder, includingPropertiesForKeys:nil)) ?? []
                where item.pathExtension == "json" && item.lastPathComponent != target.lastPathComponent &&
                      item.lastPathComponent != targetHome.lastPathComponent {
                let stem = item.deletingPathExtension().lastPathComponent
                for prefix in ["home-", "refresh-config-"] where stem.hasPrefix(prefix) {
                    if UUID(uuidString:String(stem.dropFirst(prefix.count))) != nil {
                        try? FileManager.default.removeItem(at:item)
                    }
                }
            }
            prune(valid, prior: prior, folder: folder)
            return changed
        } catch {
            if !same { try? FileManager.default.removeItem(at:targetHome) }
            if reuse == nil { try? FileManager.default.removeItem(at: target) }
            throw error
        }
    }

    private static func bounded(_ file: URL, limit: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let read = try? handle.read(upToCount: limit + 1), read.count <= limit else { return nil }
        return read
    }

    private static func prune(_ config: WidgetRefreshCore.Config, prior: Data?, folder: URL) {
        // Keep only projections relevant to a configured group and date. No
        // directory supplied by a caller and no removal outside our namespace.
        let previous = prior.flatMap(WidgetRefreshCore.decodeConfig)
        let dates = Set(previous?.group == config.group && previous?.epoch == config.epoch && previous?.rooms == config.rooms ? config.days.map { resultPrefix + $0.date + ".json" } : [])
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where file.lastPathComponent.hasPrefix(resultPrefix) && file.pathExtension == "json" {
            if !dates.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
        }
    }

    private static func destination(_ scope: WidgetRefreshCore.Scope, folder: URL) -> URL? {
        guard WidgetRefreshCore.url(scope.date) != nil else { return nil }
        return folder.appendingPathComponent(resultPrefix + scope.date + ".json")
    }

    static func read(scope: WidgetRefreshCore.Scope, folder: URL) -> WidgetRefreshCore.Result? {
        guard let file = destination(scope, folder: folder), let data = bounded(file, limit: 32 * 1024),
              let value = try? JSONDecoder().decode(WidgetRefreshCore.Result.self, from: data),
              value.scope == scope, value.slots.count <= 7,
              value.slots.allSatisfy({ (1...7).contains($0.number) }) else { return nil }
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
