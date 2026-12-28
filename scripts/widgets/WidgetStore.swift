import Foundation

// The app's foreground and Workmanager engines share the Dart VM monotonic
// timeline clock and this serial native process. Never persist or compare a
// publication tick with wall-clock time, another process or a new data epoch.
struct WidgetPublicationOrder {
    enum Decision: Equatable { case publish, superseded, replay }
    private var accepted: (epoch: Int, file: URL, tick: Int64, foregroundOwner: Bool)?

    static func parse(_ raw: String?) -> Int64? {
        guard let raw, !raw.isEmpty, raw.utf8.count <= 19,
              raw.utf8.allSatisfy({ (48...57).contains($0) }),
              let tick = Int64(raw), tick >= 0, String(tick) == raw else { return nil }
        return tick
    }

    func decision(epoch: Int, file: URL, tick: Int64, backgroundWhileActive: Bool = false) -> Decision {
        guard let accepted, accepted.epoch == epoch, accepted.file == file else { return .publish }
        // A foreground store may contain edits not yet persisted. The active
        // foreground owns the complete projection once it has published.
        if backgroundWhileActive && accepted.foregroundOwner { return .superseded }
        if tick < accepted.tick { return .superseded }
        return tick == accepted.tick ? .replay : .publish
    }

    // Call only after validation and a successful commit (including a
    // byte-identical no-op). A failed write must never suppress a later retry.
    mutating func commit(epoch: Int, file: URL, tick: Int64, foreground: Bool = false) {
        precondition(decision(epoch: epoch, file: file, tick: tick) == .publish)
        let owner = foreground || (accepted.map {
            $0.epoch == epoch && $0.file == file && $0.foregroundOwner
        } ?? false)
        accepted = (epoch, file, tick, owner)
    }
}

// Compiled into both targets. Some re-signers populate ALTAppGroups, others
// do not (or preserve an old value). Inspect the installed executable when
// possible, and let the OS, not the metadata, authorize access to a container.
enum WidgetStore {
    static let base = "group.eugggeneee.journal"
    private static let appID = "eugggeneee.journal"

    private static func isTeam(_ value: Substring) -> Bool {
        value.utf8.count == 10 && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0)
        }
    }

    // AltStore Classic uses <app>.<team> and <app>.<team>.widgets; older
    // installations keep com.<team>.<app>[.widgets]. Match only Journal's
    // own bundle identifiers, never an arbitrary bundle's final component.
    static func team(in bundleID: String?) -> String? {
        guard let id = bundleID else { return nil }
        let components = id.split(separator: ".", omittingEmptySubsequences: false)
        let own = appID.split(separator: ".")
        if components.starts(with: own), components.count == own.count + 1 || components.count == own.count + 2 {
            let suffix = components.dropFirst(own.count)
            if let first = suffix.first, isTeam(first), suffix.count == 1 || suffix.last == "widgets" {
                return String(first)
            }
            // Some re-signers append the team independently to the extension.
            if suffix.count == 2, suffix.first == "widgets", let last = suffix.last, isTeam(last) {
                return String(last)
            }
        }
        if components.count == 4 || components.count == 5,
           components[0] == "com", isTeam(components[1]),
           Array(components[2..<4]) == own, components.count == 4 || components[4] == "widgets" {
            return String(components[1])
        }
        return nil
    }

    private static func isJournalGroup(_ group: String) -> Bool {
        if group == base { return true }
        let prefix = base + "."
        if group.hasPrefix("group.com."), group.hasSuffix("." + appID) {
            // Some signing tools use group.<renamed bundle> instead. The
            // legacy form is valid only when explicitly declared or signed.
            return team(in: String(group.dropFirst("group.".count))) != nil
        }
        guard group.hasPrefix(prefix) else { return false }
        // A re-sign of an already re-signed app can add a second team suffix.
        // Such names are accepted only when present in signing metadata, not
        // generated speculatively; all other namespaces remain forbidden.
        let suffix = group.dropFirst(prefix.count).split(separator: ".", omittingEmptySubsequences: false)
        return (1...2).contains(suffix.count) && suffix.allSatisfy(isTeam)
    }

    static func groups(_ info: [String: Any], signed: [String]? = nil) -> [String] {
        let mapped = team(in: info["CFBundleIdentifier"] as? String).map { base + "." + $0 }
        let declared = Set((info["ALTAppGroups"] as? [String] ?? []).filter(isJournalGroup))
        if let signed {
            // A readable signature supersedes stale AltStore metadata. Both targets
            // normally claim exactly one Journal group. An ambiguous declaration
            // must not send a private home projection to several containers.
            let claims = Set(signed.filter(isJournalGroup))
            if claims.count == 1 { return Array(claims) }
            if let mapped, claims.contains(mapped) { return [mapped] }
            return []
        }
        // An unavailable or unrecognized signature (e.g. a simulator or a
        // DER-only re-signer) is handled using supported signing conventions.
        // Prefer an unambiguous declared remap, then the exact remapped bundle
        // ID and the original group. Each candidate still requires OS access.
        let remaps = declared.filter { $0 != base }
        var candidates = [String]()
        if let mapped, remaps.contains(mapped) { candidates.append(mapped) }
        else if remaps.count == 1, let group = remaps.first { candidates.append(group) }
        else if remaps.count > 1 { return [] }
        if let mapped, !candidates.contains(mapped) { candidates.append(mapped) }
        candidates.append(base)
        return candidates
    }

    // If Runner and its embedded extension have different signing claims,
    // do not silently write a snapshot to a group the extension won't read.
    // Select the extension's first candidate only when it also belongs to the
    // app, or try the shared order when both fallbacks are identical.
    static func file(in candidates: [String], peer: [String]? = nil, resolve: (String) -> URL?) -> URL? {
        let order: [String]
        if let peer, peer != candidates {
            let shared = peer.filter { candidates.contains($0) }
            guard let first = peer.first, shared.first == first else { return nil }
            order = [first]
        } else {
            order = candidates
        }
        for group in order where isJournalGroup(group) {
            if let folder = resolve(group) {
                return folder.appendingPathComponent("widgets.json")
            }
        }
        return nil
    }

    static func file(in info: [String: Any], signed: [String]? = nil, resolve: (String) -> URL?) -> URL? {
        file(in: groups(info, signed: signed), resolve: resolve)
    }

    private static func groups(for bundle: Bundle) -> [String] {
        // Code resources are immutable for this installed app version. This is
        // discovery only: a claim in a file is not proof of sandbox membership.
        #if targetEnvironment(simulator)
        // Simulator signing does not represent the installed iOS entitlements.
        return groups(bundle.infoDictionary ?? [:])
        #else
        return groups(bundle.infoDictionary ?? [:], signed: bundle.executableURL.flatMap(signedGroups))
        #endif
    }

    private static let ownGroups = groups(for: .main)
    private static let extensionGroups: [String]? = {
        #if os(iOS)
        // Bundle URLs, unlike private app data containers, are readable by the
        // containing application. WidgetKit runs the extension separately.
        if Bundle.main.bundleURL.pathExtension == "app", let plugins = Bundle.main.builtInPlugInsURL {
            let extensionURL = plugins.appendingPathComponent("JournalWidgets.appex", isDirectory: true)
            if FileManager.default.fileExists(atPath: extensionURL.path) {
                return Bundle(url: extensionURL).map(groups(for:)) ?? []
            }
        }
        #endif
        return nil
    }()

    static var file: URL? {
        // Never cache container resolution (including failure), so an explicit
        // retry uses the current OS state; cache only immutable signing hints.
        #if os(iOS) || os(macOS)
        return file(in: ownGroups, peer: extensionGroups) {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
        #else
        return nil
        #endif
    }

    // LC_CODE_SIGNATURE's XML entitlement slot is present in the IPA and in
    // conventional re-signatures. Read bounded records from *our own* bundle
    // executable; no private iOS Security API, profile parsing or network.
    // The parser is only a discovery aid: unknown formats return nil and
    // fall back to metadata / bundle-ID hints. The OS grants the actual access.
    static func signedGroups(_ executable: URL) -> [String]? {
        guard let handle = try? FileHandle(forReadingFrom: executable) else { return nil }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd() else { return nil }
        func read(_ offset: UInt64, _ count: Int) -> Data? {
            guard count > 0, offset <= end, UInt64(count) <= end - offset else { return nil }
            do {
                try handle.seek(toOffset: offset)
                guard let bytes = try handle.read(upToCount: count), bytes.count == count else { return nil }
                return bytes
            } catch { return nil }
        }
        func word(_ bytes: Data, _ index: Int, little: Bool = false) -> UInt32 {
            // Callers only use validated, complete 4-byte fields.
            if little {
                return (0..<4).reduce(UInt32(0)) { $0 | (UInt32(bytes[index + $1]) << ($1 * 8)) }
            }
            return (0..<4).reduce(UInt32(0)) { ($0 << 8) | UInt32(bytes[index + $1]) }
        }
        guard let header = read(0, 32), word(header, 0, little: true) == 0xFEEDFACF else { return nil }
        let commands = Int(word(header, 16, little: true)), commandBytes = Int(word(header, 20, little: true))
        guard (1...4096).contains(commands), (8...1_048_576).contains(commandBytes),
              let table = read(32, commandBytes) else { return nil }
        var cursor = 0
        for _ in 0..<commands {
            guard cursor <= commandBytes - 8 else { return nil }
            let command = word(table, cursor, little: true), size = Int(word(table, cursor + 4, little: true))
            guard size >= 8, size <= commandBytes - cursor else { return nil }
            if command == 0x1D {
                guard size >= 16 else { return nil }
                let offset = UInt64(word(table, cursor + 8, little: true)), size = UInt64(word(table, cursor + 12, little: true))
                guard size >= 12, offset >= UInt64(32 + commandBytes), offset <= end, size <= end - offset,
                      let signature = read(offset, 12), word(signature, 0) == 0xFADE0CC0 else { return nil }
                let length = UInt64(word(signature, 4)), count = Int(word(signature, 8))
                guard (1...128).contains(count), length <= size, length >= UInt64(12 + count * 8),
                      let slots = read(offset + 12, count * 8) else { return nil }
                var entitlement: UInt64?
                for index in 0..<count where word(slots, index * 8) == 5 {
                    guard entitlement == nil else { return nil }
                    entitlement = UInt64(word(slots, index * 8 + 4))
                }
                guard let entitlement, entitlement >= UInt64(12 + count * 8), entitlement <= length - 8,
                      let blob = read(offset + entitlement, 8), word(blob, 0) == 0xFADE7171 else { return nil }
                let blobSize = Int(word(blob, 4))
                guard (9...262_152).contains(blobSize), UInt64(blobSize) <= length - entitlement,
                      let xml = read(offset + entitlement + 8, blobSize - 8),
                      let plist = try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil),
                      let dictionary = plist as? [String: Any] else { return nil }
                return dictionary["com.apple.security.application-groups"] as? [String] ?? []
            }
            cursor += size
        }
        return nil
    }

    static func save(_ data: Data, to file: URL) throws -> Bool {
        if (try? Data(contentsOf: file)) == data { return false }
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
        return true
    }
}
