import Foundation

// Compiled into both targets. AltStore records the provisioned group names
// in each bundle's Info.plist, including the signing team's suffix.
enum WidgetStore {
    static let base = "group.eugggeneee.journal"

    static func groups(_ info: [String: Any]) -> [String] {
        let provisioned = info["ALTAppGroups"] as? [String] ?? []
        let prefix = base + "."
        let matches = provisioned.filter { group in
            guard group.hasPrefix(prefix) else { return false }
            let team = group.dropFirst(prefix.count)
            return team.count == 10 && team.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) }
        }
        return Array(Set(matches)).sorted() + [base]
    }

    static func file(in info: [String: Any], resolve: (String) -> URL?) -> URL? {
        for group in groups(info) {
            if let folder = resolve(group) {
                return folder.appendingPathComponent("widgets.json")
            }
        }
        return nil
    }

    static var file: URL? {
        file(in: Bundle.main.infoDictionary ?? [:]) {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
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
