
import WidgetKit

final class WidgetBridge: NSObject, FlutterSceneLifeCycleDelegate {
    private static let instance = WidgetBridge()
    private static var foregroundChannel: FlutterMethodChannel?
    private func record(_ urls: Set<UIOpenURLContext>?) -> Bool {
        guard let token = urls?.compactMap({ JournalWidgetRoute.token($0.url) }).first else { return false }
        Self.route = token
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
            if call.method == "trackingStatus" {
                if #available(iOS 17.0, *) { Task { @MainActor in result(JournalActivityController.status()) } }
                else { result(["supported":false,"active":false]) }
                return
            }
            if call.method == "trackNow" {
                guard #available(iOS 17.0, *), let args = call.arguments as? [String:Any] else { result(false);return }
                Task { @MainActor in result(await JournalActivityController.start(args)) }
                return
            }
            if call.method == "stopTracking" {
                if #available(iOS 17.0, *) { Task { @MainActor in result(await JournalActivityController.stop()) } } else {result(false)};return
            }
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
            guard call.method == "sync", let pair = call.arguments as? [String: String],
                  let home = pair["home"], let lock = pair["lock"], let config = pair["config"] else {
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
                    let homeBytes = Data(home.utf8)
                    let header = try JSONDecoder().decode(JournalWidgetBoundary.Header.self, from:homeBytes)
                    let epoch = header.epoch
                    guard epoch == UserDefaults.standard.integer(forKey:"flutter.widgetEpoch") else {
                        DispatchQueue.main.async { result(false) }
                        return
                    }
                    let changed = try WidgetRefreshStore.publishV2(home: homeBytes, lock: Data(lock.utf8),
                        config: Data(config.utf8), expectedEpoch: epoch, file: file) { data in
                        try WidgetStore.save(data, to: file)
                    }
                    if changed || firstSync {
                        firstSync = false
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                    Task { @MainActor in if #available(iOS 17.0, *) { await JournalActivityController.reconcile(epoch:epoch) };result(true) }
                } catch {
                    DispatchQueue.main.async { result(FlutterError(code: "write", message: nil, details: nil)) }
                }
            }
        }
    }
}
