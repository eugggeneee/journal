
import WidgetKit

final class WidgetBridge: NSObject, FlutterSceneLifeCycleDelegate {
    private static let instance = WidgetBridge()
    private static var foregroundChannel: FlutterMethodChannel?
    private static let routes: Set<String> = [
        "countdown", "now", "bell", "next", "day", "finish", "tomorrow",
        "tasks", "deadline", "note", "grades", "recent", "goal", "limits",
        "calendar", "first", "remaining", "overdue", "dueTomorrow", "add",
        "addGrade", "checkToday", "checkTomorrow",
    ]

    private func record(_ urls: Set<UIOpenURLContext>?) -> Bool {
        guard let url = urls?.first(where: {
            let url = $0.url
            return url.scheme == "journal-study" && url.host == "open" &&
                url.pathComponents.count == 2 &&
                Self.routes.contains(url.lastPathComponent)
        })?.url else { return false }
        Self.route = url.lastPathComponent
        Self.foregroundChannel?.invokeMethod("routeAvailable", arguments: nil)
        return true
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
        return record(connectionOptions?.urlContexts)
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) -> Bool {
        return record(contexts)
    }

    static var route: String?
    private static let writes = DispatchQueue(label: "journal.widgets.write", qos: .userInitiated)
    private static var firstSync = true

    static func register(_ registry: FlutterPluginRegistry, foreground: Bool = false) {
        guard let registrar = registry.registrar(forPlugin: "JournalWidgets") else { return }
        let channel = FlutterMethodChannel(name: "eugggeneee.journal/widgets", binaryMessenger: registrar.messenger())
        if foreground {
            registrar.addSceneDelegate(instance)
            foregroundChannel = channel
        }
        channel.setMethodCallHandler { call, result in
            if call.method == "deviceZone" {
                result(TimeZone.autoupdatingCurrent.identifier)
                return
            }
            if call.method == "background" {
                result(UIApplication.shared.backgroundRefreshStatus == .available)
                return
            }
            if call.method == "settings" {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
                result(nil)
                return
            }
            if call.method == "open" {
                let key = route
                route = nil
                result(key)
                return
            }
            if call.method == "refreshConfig", let text = call.arguments as? String {
                guard let folder = WidgetStore.file?.deletingLastPathComponent() else {
                    result(FlutterError(code: "group", message: nil, details: nil))
                    return
                }
                writes.async {
                    do {
                        let saved = try WidgetRefreshStore.writeConfig(Data(text.utf8), folder: folder)
                        DispatchQueue.main.async { result(saved) }
                    } catch {
                        DispatchQueue.main.async { result(FlutterError(code: "write", message: nil, details: nil)) }
                    }
                }
                return
            }
            guard call.method == "sync", let text = call.arguments as? String else {
                result(FlutterMethodNotImplemented)
                return
            }
            guard let plugins = Bundle.main.builtInPlugInsURL,
                  FileManager.default.fileExists(atPath: plugins.appendingPathComponent("JournalWidgets.appex").path)
            else {
                result(FlutterError(code: "extension", message: nil, details: nil))
                return
            }
            guard let file = WidgetStore.file else {
                result(FlutterError(code: "group", message: nil, details: nil))
                return
            }
            writes.async {
                do {
                    let changed = try WidgetStore.save(Data(text.utf8), to: file)
                    if changed || firstSync {
                        firstSync = false
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                    DispatchQueue.main.async { result(true) }
                } catch {
                    DispatchQueue.main.async { result(FlutterError(code: "write", message: nil, details: nil)) }
                }
            }
        }
    }
}
