import Flutter
import Foundation
import WidgetKit

/// Runner-side bridge. The extension cannot read the app's original preferences.
@MainActor
enum JournalWidgetBridge {
    private static let actions: Set<String> = [
        "home", "schedule", "grades", "absences", "tasks", "teacher", "changes",
        "add-grade", "add-absence", "add-note"
    ]

    private static var channel: FlutterMethodChannel?
    private static var pendingAction: String?
    private static var dartReady = false
    private static var lastPayload: Data?

    private static var fixtureEnabled: Bool {
#if targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--journal-widget-fixture")
#else
        false
#endif
    }

    static func register(with registry: FlutterPluginRegistry) {
        guard let registrar = registry.registrar(forPlugin: "JournalWidgetBridge") else { return }
        let messenger = FlutterMethodChannel(name: "journal/widgets", binaryMessenger: registrar.messenger())
        channel = messenger
        dartReady = false
        if fixtureEnabled, let bytes = try? JSONEncoder().encode(JournalWidgetSnapshot.sample(at: Date())) {
            _ = write(bytes)
        }
        messenger.setMethodCallHandler { call, result in
            switch call.method {
            case "initialAction":
                let initial = pendingAction
                pendingAction = nil
                dartReady = true
                result(initial)
            case "sync":
                if fixtureEnabled {
                    result(JournalWidgetSnapshot.file() != nil)
                    return
                }
                guard let payload = call.arguments as? String,
                      let bytes = payload.data(using: .utf8),
                      JournalWidgetSnapshot.decode(bytes) != nil
                else { result(false); return }
                result(write(bytes))
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    private static func write(_ data: Data) -> Bool {
        guard let destination = JournalWidgetSnapshot.file() else { return false }
        do {
            // Do not reload if only the timestamps changed since the latest equivalent payload.
            let previous = lastPayload ?? (try? Data(contentsOf: destination))
            if previous == data { return true }
            func visualContent(_ bytes: Data) -> [String: Any]? {
                guard var content = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any]
                else { return nil }
                content.removeValue(forKey: "generatedAt")
                content.removeValue(forKey: "validUntil")
                return content
            }
            let now = Date()
            let old = previous.flatMap { JournalWidgetSnapshot.decode($0, now: now) }
            let stillFresh = old.map { $0.expiry > now.addingTimeInterval(3600) } ?? false
            let unchanged = previous.flatMap(visualContent).flatMap { before in
                visualContent(data).map { NSDictionary(dictionary: before).isEqual(to: $0) }
            } ?? false
            try data.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            lastPayload = data
            if !unchanged || !stillFresh { WidgetCenter.shared.reloadAllTimelines() }
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    static func open(_ url: URL) -> Bool {
        guard url.scheme == "journal-widget", url.host == "open",
              url.query == nil, url.fragment == nil, url.user == nil, url.port == nil,
              url.pathComponents.count == 2, let action = url.pathComponents.last,
              actions.contains(action) else { return false }
        if dartReady, let channel {
            channel.invokeMethod("open", arguments: action)
        } else {
            pendingAction = action
        }
        return true
    }
}
