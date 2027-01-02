import Flutter
import UIKit

final class LessonTrackingBridge: NSObject, FlutterSceneLifeCycleDelegate {
    private static let instance = LessonTrackingBridge()
    private static var channel: FlutterMethodChannel?
    private static var pending = false

    private func receive(_ contexts: Set<UIOpenURLContext>?) -> Bool {
        guard let contexts, contexts.contains(where: { $0.url.absoluteString == LessonClock.route?.absoluteString })
        else { return false }
        Self.pending = true
        Self.channel?.invokeMethod("routeAvailable", arguments:nil)
        return true
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
        receive(connectionOptions?.urlContexts)
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) -> Bool { receive(contexts) }

    static func register(_ registry: FlutterPluginRegistry, foreground: Bool = false) {
        guard let registrar = registry.registrar(forPlugin:"JournalTracking") else { return }
        let messenger = FlutterMethodChannel(name:"eugggeneee.journal/tracking", binaryMessenger:registrar.messenger())
        if foreground {
            registrar.addSceneDelegate(instance)
            channel = messenger
        }
        messenger.setMethodCallHandler { call, result in
            switch call.method {
            case "deviceZone": result(TimeZone.autoupdatingCurrent.identifier)
            case "background": result(UIApplication.shared.backgroundRefreshStatus == .available)
            case "refreshActiveTracking":
                guard !foreground, #available(iOS 17.0, *), let args = call.arguments as? [String:Any]
                else { result(false); return }
                Task { @MainActor in result(await JournalActivityController.refreshActive(args)) }
            default:
                guard foreground else { result(FlutterMethodNotImplemented); return }
                switch call.method {
                case "open":
                    let route: String? = pending ? "now" : nil
                    pending = false
                    result(route)
                case "settings":
                    if let url = URL(string:UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    result(nil)
                case "syncTracking":
                    guard let args = call.arguments as? [String:Any] else { result(false); return }
                    let accepted = LessonTrackingStore.sync(args)
                    // Flutter's platform channel is FIFO on the main thread. The window
                    // is committed before the ACK; cleanup must not block a newer sync.
                    result(accepted)
                    if #available(iOS 17.0, *) { Task { @MainActor in await JournalActivityController.reconcile() } }
                case "trackingStatus":
                    if #available(iOS 17.0, *) { Task { @MainActor in result(await JournalActivityController.status()) } }
                    else { result(["supported":false,"active":false]) }
                case "trackNow":
                    guard #available(iOS 17.0, *), let args = call.arguments as? [String:Any] else { result(false); return }
                    Task { @MainActor in result(await JournalActivityController.start(args)) }
                case "stopTracking":
                    if #available(iOS 17.0, *) { Task { @MainActor in result(await JournalActivityController.stop()) } }
                    else { result(false) }
                default: result(FlutterMethodNotImplemented)
                }
            }
        }
    }
}
