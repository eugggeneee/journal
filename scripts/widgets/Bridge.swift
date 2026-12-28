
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
    private static var publicationOrder = WidgetPublicationOrder()

    private enum PublicationAbort: Error { case obsoleteEpoch, obsoletePolicy }

    private static func reconcileTracking() {
        if #available(iOS 17.0, *) {
            Task { @MainActor in await JournalActivityController.reconcile() }
        }
    }

    // Only the serial app writer calls this. The immutable generation may
    // have been prepared while Flutter committed a new privacy/data epoch.
    // Invalidate only the old epoch (never a newer pointer), then ask WidgetKit
    // to replace its timeline. The OS owns actual view refresh timing.
    private static func rejectObsolete(epoch: Int, file: URL, result: @escaping FlutterResult) {
        if (try? WidgetRefreshStore.discardV2(expectedEpoch: epoch, file: file)) == true {
            firstSync = true
        }
        WidgetCenter.shared.reloadAllTimelines()
        DispatchQueue.main.async { result(false) }
        reconcileTracking()
    }

    // Policy changes use the same epoch for the subsequent gate writes.
    // If this invocation committed a now-forbidden pointer, remove only
    // those exact bytes. An unauthorized input must not delete an earlier,
    // already safe generation merely because their epoch is equal.
    private static func rejectPolicy(epoch: Int, file: URL, exactPointer: Data?, result: @escaping FlutterResult) {
        if let exactPointer,
           (try? WidgetRefreshStore.discardV2(expectedEpoch: epoch, file: file, exactPointer: exactPointer)) == true {
            firstSync = true
            publicationOrder = WidgetPublicationOrder()
            WidgetCenter.shared.reloadAllTimelines()
        }
        DispatchQueue.main.async { result(false) }
        reconcileTracking()
    }

    static func register(_ registry: FlutterPluginRegistry, foreground: Bool = false) {
        guard let registrar = registry.registrar(forPlugin: "JournalWidgets") else { return }
        let channel = FlutterMethodChannel(name: "eugggeneee.journal/widgets", binaryMessenger: registrar.messenger())
        if foreground {
            registrar.addSceneDelegate(instance)
            foregroundChannel = channel
        }
        channel.setMethodCallHandler { call, result in
            if call.method == "trackingStatus" {
                if #available(iOS 17.0, *) { Task { @MainActor in result(await JournalActivityController.status()) } }
                else { result(["supported":false,"active":false]) }
                return
            }
            if call.method == "trackNow" {
                guard foreground, #available(iOS 17.0, *), let args = call.arguments as? [String:Any] else { result(false);return }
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
            guard let tick = WidgetPublicationOrder.parse(pair["publicationTickUs"]) else {
                result(FlutterError(code: "sync", message: nil, details: nil))
                return
            }
            guard let plugins = Bundle.main.builtInPlugInsURL,
                  FileManager.default.fileExists(atPath: plugins.appendingPathComponent("JournalWidgets.appex").path)
            else {
                result(FlutterError(code: "extension", message: nil, details: nil))
                reconcileTracking()
                return
            }
            guard let file = WidgetStore.file else {
                result(FlutterError(code: "group", message: nil, details: nil))
                reconcileTracking()
                return
            }
            // The Flutter method channel uses the main platform thread. Sample
            // UIApplication here, never from the serial filesystem queue.
            let backgroundWhileActive = !foreground && UIApplication.shared.applicationState == .active
            writes.async {
                var publishingEpoch: Int? = nil
                var committedPointer: Data? = nil
                do {
                    let homeBytes = Data(home.utf8)
                    let header = try JSONDecoder().decode(JournalWidgetBoundary.Header.self, from:homeBytes)
                    guard header.schema == 2, header.scope == "home" else { throw CocoaError(.fileReadCorruptFile) }
                    let epoch = header.epoch
                    publishingEpoch = epoch
                    guard epoch == UserDefaults.standard.integer(forKey:"flutter.widgetEpoch") else {
                        rejectObsolete(epoch: epoch, file: file, result: result)
                        return
                    }
                    let configBytes = Data(config.utf8)
                    let disclosure = try JSONDecoder().decode(JournalWidgetBoundary.Disclosure.self, from:homeBytes)
                    guard let checkedConfig = WidgetRefreshCore.decodeConfig(configBytes), checkedConfig.epoch == epoch else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let refreshSharesRooms = checkedConfig.group != nil && checkedConfig.rooms
                    func checkPolicy() throws {
                        guard epoch == UserDefaults.standard.integer(forKey:"flutter.widgetEpoch") else {
                            throw PublicationAbort.obsoleteEpoch
                        }
                        guard let live = JournalWidgetBoundary.DeviceGate.current(),
                              live.permits(disclosure,refreshSharesRooms:refreshSharesRooms) else {
                            throw PublicationAbort.obsoletePolicy
                        }
                    }
                    try checkPolicy()
                    var decision = WidgetPublicationOrder.Decision.publish
                    var exactReplay = false
                    let changed = try WidgetRefreshStore.publishV2(home: homeBytes, lock: Data(lock.utf8),
                        config: configBytes, expectedEpoch: epoch, file: file, permit: { safe in
                            decision = publicationOrder.decision(epoch: epoch, file: file, tick: tick,
                                backgroundWhileActive: backgroundWhileActive)
                            if decision == .replay {
                                exactReplay = WidgetRefreshStore.matchesV2(home: homeBytes, safe: safe,
                                    config: configBytes, file: file)
                            }
                            return decision == .publish
                        }) { data in
                        try checkPolicy()
                        let changed = try WidgetStore.save(data, to: file)
                        committedPointer = data
                        return changed
                    }
                    try checkPolicy()
                    if decision != .publish {
                        let accepted = decision == .superseded || exactReplay
                        // A replay of the exact committed data may still be an
                        // explicit user refresh, unlike a superseded request.
                        if exactReplay && pair["forceReload"] == "true" {
                            WidgetCenter.shared.reloadAllTimelines()
                        }
                        DispatchQueue.main.async { result(accepted) }
                        return
                    }
                    publicationOrder.commit(epoch: epoch, file: file, tick: tick, foreground: foreground)
                    if changed || firstSync || pair["forceReload"] == "true" {
                        firstSync = false
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                    // The lock/home generation is committed now. ActivityKit
                    // cleanup is a separate OS operation and must not hold the
                    // widget publication ACK past Flutter's channel deadline.
                    DispatchQueue.main.async { result(true) }
                    reconcileTracking()
                } catch PublicationAbort.obsoleteEpoch {
                    if let epoch = publishingEpoch {
                        rejectObsolete(epoch: epoch, file: file, result: result)
                    } else {
                        DispatchQueue.main.async { result(false) }
                    }
                } catch PublicationAbort.obsoletePolicy {
                    if let epoch = publishingEpoch {
                        rejectPolicy(epoch:epoch,file:file,exactPointer:committedPointer,result:result)
                    } else {
                        DispatchQueue.main.async { result(false) }
                    }
                } catch {
                    DispatchQueue.main.async { result(FlutterError(code: "write", message: nil, details: nil)) }
                    reconcileTracking()
                }
            }
        }
    }
}
