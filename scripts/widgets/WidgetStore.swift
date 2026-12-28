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

    // The verified Xcode codesign DER plist format uses APPLICATION 16,
    // INTEGER version 1 and a context-specific constructed dictionary. Some
    // valid re-signers omit the XML entitlement slot altogether. This bounded
    // parser reads only recognized group claims from our installed executable;
    // unrecognized formats still require the OS-authorized hint fallback.
    private static func derGroups(_ payload: Data) -> [String]? {
        typealias Record = (tag: UInt8, body: Range<Int>)
        let bytes = [UInt8](payload)
        var parsed = 0

        func record(_ cursor: inout Int, end: Int) -> Record? {
            parsed += 1
            guard parsed <= 4096, cursor >= 0, end <= bytes.count,
                  cursor <= end - 2 else { return nil }
            let tag = bytes[cursor], first = bytes[cursor + 1]
            cursor += 2
            guard tag & 0x1f != 0x1f else { return nil }
            var length = Int(first)
            if first >= 128 {
                let width = Int(first & 127)
                guard (1...4).contains(width), width <= end - cursor,
                      bytes[cursor] != 0 else { return nil }
                length = 0
                for _ in 0..<width {
                    length = (length << 8) | Int(bytes[cursor])
                    cursor += 1
                }
                guard length >= 128 else { return nil }
            }
            guard length <= end - cursor else { return nil }
            let body = cursor..<(cursor + length)
            cursor += length
            return (tag, body)
        }

        func string(_ r: Record) -> String? {
            guard r.tag == 0x0c else { return nil }
            return String(bytes: bytes[r.body], encoding: .utf8)
        }

        var groups = [String]()
        func value(_ r: Record, depth: Int, top: Bool = false) -> Bool {
            guard depth <= 16 else { return false }
            switch r.tag {
            case 0x0c: return string(r) != nil
            case 0x01: return r.body.count == 1 && (bytes[r.body.lowerBound] == 0 || bytes[r.body.lowerBound] == 255)
            case 0x02:
                guard (1...8).contains(r.body.count) else { return false }
                let i = r.body.lowerBound
                return r.body.count == 1 || !((bytes[i] == 0 && bytes[i+1] < 128) || (bytes[i] == 255 && bytes[i+1] >= 128))
            case 0x04: return true
            case 0x30:
                var cursor = r.body.lowerBound
                while cursor < r.body.upperBound {
                    guard let entry = record(&cursor, end: r.body.upperBound),
                          value(entry, depth: depth+1) else { return false }
                }
                return true
            case 0xb0:
                var cursor = r.body.lowerBound, seen = Set<String>()
                while cursor < r.body.upperBound {
                    guard let entry = record(&cursor, end: r.body.upperBound), entry.tag == 0x30 else { return false }
                    var field = entry.body.lowerBound
                    guard let keyRecord = record(&field, end: entry.body.upperBound),
                          let key = string(keyRecord), !key.isEmpty, seen.insert(key).inserted,
                          let item = record(&field, end: entry.body.upperBound),
                          field == entry.body.upperBound else { return false }
                    if top && key == "com.apple.security.application-groups" {
                        guard item.tag == 0x30 else { return false }
                        var member = item.body.lowerBound
                        while member < item.body.upperBound {
                            guard let group = record(&member, end: item.body.upperBound),
                                  let name = string(group), !name.isEmpty else { return false }
                            groups.append(name)
                        }
                    } else if !value(item, depth: depth+1) {
                        return false
                    }
                }
                return true
            default: return false
            }
        }

        var cursor = 0
        guard let root = record(&cursor, end: bytes.count), root.tag == 0x70,
              cursor == bytes.count else { return nil }
        var body = root.body.lowerBound
        guard let version = record(&body, end: root.body.upperBound), version.tag == 0x02,
              version.body.count == 1, bytes[version.body.lowerBound] == 1,
              let dictionary = record(&body, end: root.body.upperBound), dictionary.tag == 0xb0,
              body == root.body.upperBound, value(dictionary, depth: 0, top: true) else { return nil }
        return groups
    }

    // LC_CODE_SIGNATURE contains XML and/or DER entitlement slots. These are
    // immutable discovery hints, not proof of sandbox membership. An actual
    // containerURL must still be granted by iOS for the selected group.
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
                var entitlements = [UInt32: UInt64]()
                for index in 0..<count {
                    let slot = word(slots, index * 8)
                    guard slot == 5 || slot == 7 else { continue }
                    guard entitlements[slot] == nil else { return nil }
                    entitlements[slot] = UInt64(word(slots, index * 8 + 4))
                }
                func blob(_ slot: UInt32, magic: UInt32) -> Data? {
                    guard let entitlement = entitlements[slot],
                          entitlement >= UInt64(12 + count * 8), entitlement <= length - 8,
                          let header = read(offset + entitlement, 8), word(header, 0) == magic else { return nil }
                    let blobSize = Int(word(header, 4))
                    guard (9...262_152).contains(blobSize), UInt64(blobSize) <= length - entitlement else { return nil }
                    return read(offset + entitlement + 8, blobSize - 8)
                }
                let xml: [String]? = blob(5, magic: 0xFADE7171).flatMap { bytes in
                    guard let plist = try? PropertyListSerialization.propertyList(from: bytes, options: [], format: nil),
                          let dictionary = plist as? [String: Any] else { return nil }
                    return dictionary["com.apple.security.application-groups"] as? [String] ?? []
                }
                let der = blob(7, magic: 0xFADE7172).flatMap(derGroups)
                // Never use stale metadata to pick a different group when both
                // readable signed representations explicitly disagree.
                if let xml, let der, Set(xml) != Set(der) { return [] }
                return der ?? xml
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
