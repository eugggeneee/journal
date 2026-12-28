import Foundation

enum WidgetRefreshStore {
    private static let configName = "refresh-config-v1.json"
    private static let resultPrefix = "refresh-result-v1-"

    private struct Reference: Decodable { let refreshID: UUID }

    private static func configFile(_ snapshot: Data, folder: URL) -> URL? {
        guard let id = try? JSONDecoder().decode(Reference.self, from: snapshot).refreshID else { return nil }
        return folder.appendingPathComponent("refresh-config-\(id.uuidString).json")
    }

    struct RefreshContext {
        let id: UUID
        let config: WidgetRefreshCore.Config
    }

    // The existing UUID in the atomic pointer identifies this immutable
    // configuration, including group, privacy and bells. Never derive paths
    // from private group names or match only the calendar date.
    static func refreshContext(snapshot: Data? = nil, file: URL? = WidgetStore.file) -> RefreshContext? {
        guard let file, let bytes = snapshot ?? bounded(file, limit: JournalWidgetBoundary.projectionLimit),
              let ref = try? JSONDecoder().decode(Reference.self, from: bytes),
              let url = configFile(bytes, folder: file.deletingLastPathComponent()),
              let data = bounded(url, limit: WidgetRefreshCore.configurationLimit),
              let config = WidgetRefreshCore.decodeConfig(data) else { return nil }
        return RefreshContext(id: ref.refreshID, config: config)
    }

    static func config(snapshot: Data? = nil, file: URL? = WidgetStore.file) -> WidgetRefreshCore.Config? {
        refreshContext(snapshot: snapshot, file: file)?.config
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
        let refreshID: UUID?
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
            return latest.map { Generation(lock: $0, home: nil, config: nil, refreshID: nil) }
        }
        for _ in 0..<2 {
            guard let pointer = latest else { return nil }
            let home = self.home(pointer, folder: folder)
            let refresh = includeConfig && home != nil ? refreshContext(snapshot: pointer, file: file) : nil
            latest = read(file)
            if latest == pointer {
                return Generation(lock: pointer, home: home, config: refresh?.config, refreshID: refresh?.id)
            }
        }
        return latest.map { Generation(lock: $0, home: nil, config: nil, refreshID: nil) }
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
        let old = bounded(file, limit: JournalWidgetBoundary.projectionLimit)
        let previous = old.flatMap { configFile($0, folder: folder) }
        let prior = previous.flatMap { bounded($0, limit: WidgetRefreshCore.configurationLimit) }
        let reuse = prior == config ? old.flatMap { try? JSONDecoder().decode(Reference.self, from: $0) } : nil
        let oldHome = old.flatMap { homeFile($0,folder:folder) }
        let same = oldHome.flatMap { bounded($0, limit: JournalWidgetBoundary.projectionLimit) } == snapshot
        let homeID = same ? oldHome!.deletingPathExtension().lastPathComponent.dropFirst(5).description : UUID().uuidString
        let targetHome = folder.appendingPathComponent("home-\(homeID).json")
        object["homeID"] = homeID
        let refreshID = reuse?.refreshID ?? UUID()
        object["refreshID"] = refreshID.uuidString
        let encoded = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        guard let target = configFile(encoded, folder: folder) else { throw CocoaError(.fileReadCorruptFile) }
        if reuse == nil { try save(config, to: target) }
        var migrated = [URL]()
        do {
            if !same { try save(snapshot, to:targetHome) }
            if reuse == nil, let old, let prior,
               let previousID = (try? JSONDecoder().decode(Reference.self, from: old))?.refreshID,
               let previousConfig = WidgetRefreshCore.decodeConfig(prior) {
                // A new config may only change the app fetch baseline or add
                // a date. Preserve useful public results for *identical* scopes
                // before exposing the new pointer; a late old request can
                // still write its old UUID, but cannot overwrite this copy.
                let now = WidgetRefreshCore.ms(Date())
                for day in valid.days {
                    guard let scope = valid.scope(day.date), previousConfig.scope(day.date) == scope,
                          let result = read(scope: scope, folder: folder, revision: previousID, asOf: now),
                          let destination = destination(scope, folder: folder, revision: refreshID),
                          let bytes = try? JSONEncoder().encode(result) else { continue }
                    do {
                        try save(bytes, to: destination)
                        migrated.append(destination)
                    } catch { /* Optional refresh cache must not block publication. */ }
                }
            }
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
            prune(valid, prior: prior, folder: folder, revision: refreshID)
            return changed
        } catch {
            for file in migrated { try? FileManager.default.removeItem(at: file) }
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

    // Called only by the serial app publication queue if its epoch changed
    // during the commit. Remove only a stale, recognized V2 pointer and its
    // own protected immutable files. A newer committed generation wins.
    static func discardV2(expectedEpoch: Int, file: URL, exactPointer: Data? = nil) throws -> Bool {
        guard let pointer = bounded(file, limit: JournalWidgetBoundary.projectionLimit),
              exactPointer.map({ $0 == pointer }) ?? true,
              let header = try? JSONDecoder().decode(JournalWidgetBoundary.Header.self, from: pointer),
              header.schema == 2, header.scope == "lock", header.epoch == expectedEpoch else { return false }
        let folder = file.deletingLastPathComponent()
        try FileManager.default.removeItem(at: file)
        if let home = homeFile(pointer, folder: folder) { try? FileManager.default.removeItem(at: home) }
        if let config = configFile(pointer, folder: folder) { try? FileManager.default.removeItem(at: config) }
        if let ref = try? JSONDecoder().decode(Reference.self, from: pointer) {
            let suffix = "-" + ref.refreshID.uuidString + ".json"
            for item in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
                where item.lastPathComponent.hasPrefix(resultPrefix) && item.lastPathComponent.hasSuffix(suffix) {
                try? FileManager.default.removeItem(at: item)
            }
        }
        return true
    }

    private static func prune(_ config: WidgetRefreshCore.Config, prior: Data?, folder: URL, revision: UUID) {
        // Keep only current-generation results. Retain the old date-only
        // cache on an in-place upgrade when group/epoch/privacy are unchanged;
        // it must still pass the full Scope check before use. Native workers
        // in this version never write a date-only filename.
        let previous = prior.flatMap(WidgetRefreshCore.decodeConfig)
        var dates = Set(config.days.map { resultPrefix + $0.date + "-" + revision.uuidString + ".json" })
        if previous?.group == config.group && previous?.epoch == config.epoch && previous?.rooms == config.rooms {
            dates.formUnion(config.days.map { resultPrefix + $0.date + ".json" })
        }
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where file.lastPathComponent.hasPrefix(resultPrefix) && file.pathExtension == "json" {
            if !dates.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
        }
    }

    private static func destination(_ scope: WidgetRefreshCore.Scope, folder: URL, revision: UUID?) -> URL? {
        guard WidgetRefreshCore.url(scope.date) != nil else { return nil }
        let suffix = revision.map { "-" + $0.uuidString } ?? ""
        return folder.appendingPathComponent(resultPrefix + scope.date + suffix + ".json")
    }

    private static func admitted(_ value: WidgetRefreshCore.Result, scope: WidgetRefreshCore.Scope,
                                 asOf: Int64?) -> Bool {
        value.scope == scope && value.slots.count <= 7 &&
            Set(value.slots.map(\.number)).count == value.slots.count &&
            value.slots.allSatisfy { (1...7).contains($0.number) && (scope.rooms || $0.room.isEmpty) } &&
            (asOf.map { value.valid(at: $0) } ?? true)
    }

    static func read(scope: WidgetRefreshCore.Scope, folder: URL, revision: UUID? = nil,
                     asOf: Int64? = nil) -> WidgetRefreshCore.Result? {
        guard let exact = destination(scope, folder: folder, revision: revision) else { return nil }
        // An invalid or future exact result must not silently recover older
        // data; the next manual refresh can replace it.
        let file: URL
        if revision != nil && !FileManager.default.fileExists(atPath: exact.path) {
            guard let legacy = destination(scope, folder: folder, revision: nil) else { return nil }
            file = legacy
        } else {
            file = exact
        }
        guard let data = bounded(file, limit: 32 * 1024),
              let value = try? JSONDecoder().decode(WidgetRefreshCore.Result.self, from: data),
              admitted(value, scope: scope, asOf: asOf) else { return nil }
        return value
    }

    static func write(_ value: WidgetRefreshCore.Result, folder: URL, revision: UUID? = nil,
                      asOf: Int64? = nil) throws {
        guard let file = destination(value.scope, folder: folder, revision: revision),
              admitted(value, scope: value.scope, asOf: asOf) else { return }
        // A rejected future result (clock rollback) is not a newer result.
        if let latest = read(scope: value.scope, folder: folder, revision: revision, asOf: asOf),
           latest.checkedAtMs > value.checkedAtMs { return }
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
