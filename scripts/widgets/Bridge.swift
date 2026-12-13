
import WidgetKit

final class WidgetBridge: NSObject, FlutterSceneLifeCycleDelegate {
    private static let instance = WidgetBridge()
    private func record(_ urls: Set<UIOpenURLContext>?) -> Bool {
        guard let url = urls?.first?.url, url.scheme == "journal-study", url.host == "open" else { return false }
        WidgetBridge.route = url.lastPathComponent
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

    static func register(_ registry: FlutterPluginRegistry) {
        guard let registrar = registry.registrar(forPlugin: "JournalWidgets") else { return }
        registrar.addSceneDelegate(instance)
        let channel = FlutterMethodChannel(name: "eugggeneee.journal/widgets", binaryMessenger: registrar.messenger())
        channel.setMethodCallHandler { call, result in
            if call.method == "open" {
                let key = route
                route = nil
                result(key)
                return
            }
            guard call.method == "sync", let text = call.arguments as? String,
                  let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.eugggeneee.journal")
            else { result(false); return }
            do {
                let file = folder.appendingPathComponent("widgets.json")
                let data = Data(text.utf8)
                if (try? Data(contentsOf: file)) != data {
                    try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                    WidgetCenter.shared.reloadAllTimelines()
                }
                result(true)
            } catch { result(false) }
        }
    }
}
