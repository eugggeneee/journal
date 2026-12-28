import Foundation

// Foundation-only oracle using the production immutable shared store and
// actual V2 home/lock fixture shape. No OS AppGroup or WidgetKit is simulated.
@main
struct NativeWidgetSyncV2Truth {
    typealias Core = WidgetRefreshCore

    static func main() throws {
        var passed = 0
        func check(_ actual: Bool, _ why: @autoclosure () -> String) {
            precondition(actual, why()); passed += 1
        }
        let fixture = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first
                          ?? "test/fixtures/widgets/v2")
        let home = try Data(contentsOf: fixture.appendingPathComponent("home.json"))
        let lock = try Data(contentsOf: fixture.appendingPathComponent("lock.json"))
        let header = try JSONDecoder().decode(JournalWidgetBoundary.Header.self, from: home)
        let publicData = try JSONDecoder().decode(JournalWidgetBoundary.PublicProjection.self, from: lock)
        let date = header.studyDate
        let actualDay = publicData.days[date]!
        let now = Core.ms(Date())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("widgets.json")
        let unrelated = folder.appendingPathComponent("unrelated.json")
        try Data("unchanged".utf8).write(to: unrelated)

        func configuration(_ group: String, epoch: Int, rooms: Bool = true, baseline: Int64? = nil) -> Core.Config {
            var value = Core.Config(schema: 1, group: group, rooms: rooms, times: true, more: true, highlight: true,
                days: [.init(date: date, dayStartMs: actualDay.startMs, dayEndMs: actualDay.endMs,
                             label: "Сегодня", lunchAfter: 0,
                             bells: [.init(number: 1,start: 500,end: 580,breakStart:nil,breakEnd:nil)],
                             baseFetchMs: baseline)])
            value.epoch = epoch
            return value
        }
        func rebased(_ data: Data, epoch: Int) throws -> Data {
            var value = try JSONSerialization.jsonObject(with: data) as! [String:Any]
            value["epoch"] = epoch
            return try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        }
        @discardableResult
        func publish(_ cfg: Core.Config, fail: Bool = false) throws -> Bool {
            let epoch = cfg.epoch!
            return try WidgetRefreshStore.publishV2(home:rebased(home,epoch:epoch),lock:rebased(lock,epoch:epoch),
                config:JSONEncoder().encode(cfg),expectedEpoch:epoch,file:file) { bytes in
                    if fail { throw CocoaError(.fileWriteOutOfSpace) }
                    return try WidgetStore.save(bytes,to:file)
                }
        }
        func context() -> WidgetRefreshStore.RefreshContext {
            WidgetRefreshStore.refreshContext(file:file)!
        }
        func read(_ scope:Core.Scope,_ revision:UUID,_ stamp:Int64=Core.ms(Date())) -> Core.Result? {
            WidgetRefreshStore.read(scope:scope,folder:folder,revision:revision,asOf:stamp)
        }
        func result(_ scope:Core.Scope,_ stamp:Int64,code:Core.ResultCode = .updated,
                    retry:Int64?=nil,room:String?=nil) -> Core.Result {
            .init(scope:scope,checkedAtMs:stamp,freshAtMs:stamp,code:code,
                  slots:[.init(number:1,subject:"Проверочная пара",room:room ?? (scope.rooms ? "101" : ""))],
                  etag:"fixture",modified:nil,retryAtMs:retry)
        }

        let oldConfig = configuration("6312",epoch:header.epoch)
        try publish(oldConfig)
        let old = context(), oldScope = old.config.scope(date)!
        let initialGeneration = WidgetRefreshStore.generation(file:file,includeHome:true,includeConfig:true)!
        check(initialGeneration.refreshID==old.id && initialGeneration.config?.epoch==oldConfig.epoch,"Exact generation")
        check(initialGeneration.home != nil,"Home bytes")
        let redacted = WidgetRefreshStore.generation(file:file,includeHome:false,includeConfig:true)!
        check(redacted.home==nil && redacted.config==nil && redacted.refreshID==nil,"Lock-only caller cannot resolve a protected generation")
        check(!String(decoding:redacted.lock,as:UTF8.self).contains("\"subject\""),"Public data remains redacted")
        // A pre-upgrade date-only result is readable only for the same scope.
        let oldResult = result(oldScope,now-90_000)
        try WidgetRefreshStore.write(oldResult,folder:folder,asOf:now)
        check(read(oldScope,old.id,now)?.checkedAtMs==oldResult.checkedAtMs,"Legacy reader upgrade")
        try WidgetRefreshStore.write(oldResult,folder:folder,revision:old.id,asOf:now)
        check(read(oldScope,old.id,now)?.checkedAtMs==oldResult.checkedAtMs,"Revision result")

        let newConfig = configuration("6311",epoch:header.epoch+1)
        try publish(newConfig)
        let next = context(), nextScope = next.config.scope(date)!
        check(next.id != old.id && read(nextScope,next.id,now)==nil,"New group starts independent result")
        let current = result(nextScope,now-40_000)
        try WidgetRefreshStore.write(current,folder:folder,revision:next.id,asOf:now)
        // Simulates the old network task writing after the new publication and
        // new group's result. The request's generation-specific path is its
        // final storage boundary even if a check before write becomes obsolete.
        try WidgetRefreshStore.write(result(oldScope,now-10_000),folder:folder,revision:old.id,asOf:now)
        check(read(nextScope,next.id,now)?.checkedAtMs==current.checkedAtMs,"Late old scope cannot clobber new result")
        check(read(oldScope,next.id,now)==nil,"New config refuses old scope")

        // Device clock is set backwards. The persisted future result must not
        // throttle or win an ordering comparison against the new timestamp.
        let future = result(nextScope,now+600_000,code:.throttled,retry:now+1_500_000)
        check(future.shouldWait(at:now+600_001),"Normal throttle retained")
        check(!future.valid(at:now) && !future.shouldWait(at:now),"Future timestamp cannot throttle")
        try WidgetRefreshStore.write(future,folder:folder,revision:next.id,asOf:now+600_000)
        check(read(nextScope,next.id,now)==nil,"Future disk result rejected")
        let corrected = result(nextScope,now-5_000)
        try WidgetRefreshStore.write(corrected,folder:folder,revision:next.id,asOf:now)
        check(read(nextScope,next.id,now)?.checkedAtMs==corrected.checkedAtMs,"Corrected clock can recover")
        try WidgetRefreshStore.write(current,folder:folder,revision:next.id,asOf:now)
        check(read(nextScope,next.id,now)?.checkedAtMs==corrected.checkedAtMs,"A real older result still loses")
        check(corrected.shouldWait(at:now) && !corrected.shouldWait(at:now+30_000),"Normal cooldown")

        // App publication changes only the fetch baseline. The identical
        // protected scope retains its valid result; rollback leaves no extra
        // generation on disk and does not lose the old pointer.
        let baseline = configuration("6311",epoch:header.epoch+1,baseline:now-120_000)
        check(baseline.scope(date)==nextScope,"Same daily scope")
        let pathsBeforeFailure = Set(try FileManager.default.contentsOfDirectory(atPath:folder.path))
        do {
            try publish(baseline,fail:true)
            preconditionFailure("Failed migration must throw")
        } catch { }
        let pathsAfterFailure = Set(try FileManager.default.contentsOfDirectory(atPath:folder.path))
        check(pathsBeforeFailure==pathsAfterFailure && context().id==next.id,"Failed transfer retains original generation")
        try publish(baseline)
        let migrated = context()
        check(migrated.id != next.id && read(nextScope,migrated.id,now)?.checkedAtMs==corrected.checkedAtMs,"Identical-scope transfer")
        try WidgetRefreshStore.write(result(nextScope,now),folder:folder,revision:next.id,asOf:now)
        check(read(nextScope,migrated.id,now)?.checkedAtMs==corrected.checkedAtMs,"Old revision cannot clobber transfer")

        let hidden = configuration("6311",epoch:header.epoch+2,rooms:false)
        try publish(hidden)
        // Actual Flutter Foundation preferences and strict live gate:
        // same epoch alone never authorizes already revoked personal/room
        // projections, including a retained native refresh configuration.
        let suite = "journal.sync.probe."+UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let visible = try JSONDecoder().decode(JournalWidgetBoundary.Disclosure.self,from:home)
        check(JournalWidgetBoundary.DeviceGate.current(defaults)==nil,"Missing epoch fails closed")
        defaults.set(header.epoch,forKey:"flutter.widgetEpoch")
        defaults.set(true,forKey:"flutter.widgetV2Personal")
        defaults.set(true,forKey:"flutter.widgetV2Rooms")
        check(JournalWidgetBoundary.DeviceGate.current(defaults)?.permits(visible,refreshSharesRooms:true)==true,"Authorized live preferences")
        defaults.set(false,forKey:"flutter.widgetV2Personal")
        check(JournalWidgetBoundary.DeviceGate.current(defaults)?.permits(visible,refreshSharesRooms:true)==false,"Current privacy cap overrides same epoch")
        let minimal = JournalWidgetBoundary.Disclosure(schema:2,epoch:header.epoch,scope:"home",personalAllowed:false,roomsAllowed:true)
        check(JournalWidgetBoundary.DeviceGate.current(defaults)?.permits(minimal,refreshSharesRooms:true)==true,"Narrower input still allowed")
        defaults.set(false,forKey:"flutter.widgetV2Rooms")
        check(JournalWidgetBoundary.DeviceGate.current(defaults)?.permits(minimal,refreshSharesRooms:false)==false,"Current room cap overrides same epoch")
        let closed = JournalWidgetBoundary.Disclosure(schema:2,epoch:header.epoch,scope:"home",personalAllowed:false,roomsAllowed:false)
        check(JournalWidgetBoundary.DeviceGate.current(defaults)?.permits(closed,refreshSharesRooms:false)==true,"Redacted input allowed")
        check(JournalWidgetBoundary.DeviceGate.current(defaults)?.permits(closed,refreshSharesRooms:true)==false,"Native config cannot broaden redacted home")
        defaults.set(1,forKey:"flutter.widgetV2Personal")
        check(JournalWidgetBoundary.DeviceGate.current(defaults)?.personal==false,"Integer is not an allowed boolean")
        defaults.set(header.epoch+1,forKey:"flutter.widgetEpoch")
        check(JournalWidgetBoundary.DeviceGate.current(defaults)?.permits(closed,refreshSharesRooms:false)==false,"Old epoch rejected")
        defaults.set(true,forKey:"flutter.widgetEpoch")
        check(JournalWidgetBoundary.DeviceGate.current(defaults)==nil,"Malformed boolean epoch rejected")

        // The extension must compile on Swift 5/Xcode 16 as well as current
        // Swift. Prove the explicitly nonoptional floor keeps real ordering
        // under clock rollback, absent/negative stamps and boundary values.
        check(JournalNativeRefresh.verificationFloor(baseline:-1,previous:nil,asOf:now)==0,"Absent and negative verification")
        check(JournalNativeRefresh.verificationFloor(baseline:now+1,previous:now-5_000,asOf:now)==now-5_000,"Ignore future app baseline only")
        check(JournalNativeRefresh.verificationFloor(baseline:now-5_000,previous:now+1,asOf:now)==now-5_000,"Ignore future previous verification only")
        check(JournalNativeRefresh.verificationFloor(baseline:now+1,previous:now+2,asOf:now)==0,"Both future stamps ignored")
        check(JournalNativeRefresh.verificationFloor(baseline:now-1,previous:now-2,asOf:now)==now-1,"Valid app baseline wins")
        check(JournalNativeRefresh.verificationFloor(baseline:now-2,previous:now-1,asOf:now)==now-1,"Valid previous verification wins")
        check(JournalNativeRefresh.verificationFloor(baseline:now,previous:Int64.max,asOf:now)==now,"Current boundary inclusive")
        check(JournalNativeRefresh.verificationFloor(baseline:Int64.min,previous:Int64.max,asOf:now)==0,"Extreme stamps fail closed without overflow")
        let oldData = try JSONDecoder().decode(JournalBoardData.self,from:home).days[date]!
        let futureDay = JournalBoardData.Day(startMs:oldData.startMs,endMs:oldData.endMs,status:oldData.status,
            verifiedAtMs:now+600_000,timingValid:oldData.timingValid,slots:oldData.slots,changes:oldData.changes)
        let correctedDay = JournalNativeRefresh.replacing(futureDay,result:corrected,baseline:now+900_000,asOf:now,allowRooms:true)
        check(correctedDay.verifiedAtMs==corrected.freshAtMs && correctedDay.slots.first?.entries?.first?.subject=="Проверочная пара",
              "A freshly verified corrected result replaces future app baseline")
        let actuallyNewer = JournalBoardData.Day(startMs:oldData.startMs,endMs:oldData.endMs,status:oldData.status,
            verifiedAtMs:now-1_000,timingValid:oldData.timingValid,slots:oldData.slots,changes:oldData.changes)
        let retained = JournalNativeRefresh.replacing(actuallyNewer,result:corrected,baseline:now+900_000,asOf:now,allowRooms:true)
        check(retained.verifiedAtMs==actuallyNewer.verifiedAtMs,"A genuinely newer current baseline cannot be overwritten")

        let privateContext = context(), privateScope = privateContext.config.scope(date)!
        check(read(privateScope,privateContext.id,now)==nil,"Privacy epoch has no stale room result")
        try WidgetRefreshStore.write(result(privateScope,now,room:"PRIVATE"),folder:folder,revision:privateContext.id,asOf:now)
        check(read(privateScope,privateContext.id,now)==nil,"Hidden room cannot be persisted")
        try WidgetRefreshStore.write(result(privateScope,now),folder:folder,revision:privateContext.id,asOf:now)
        check(read(privateScope,privateContext.id,now)?.slots.first?.room=="","Authorized projection written")

        // Reader retries a pointer that changes between the read and protected
        // generation access. The revision/config/home are all from one commit.
        try publish(oldConfig)
        var reads = 0
        let coherent = WidgetRefreshStore.generation(file:file,includeHome:true,includeConfig:true) { url in
            reads += 1
            let observed = try? Data(contentsOf:url)
            if reads==1 { try! publish(newConfig) }
            return observed
        }
        let latest = context()
        check(reads==3 && coherent?.refreshID==latest.id && coherent?.config?.epoch==newConfig.epoch,"Coherent retry")
        check(coherent?.home == (try? rebased(home,epoch:newConfig.epoch!)),"Current home only")
        var changes=0
        let unstable=WidgetRefreshStore.generation(file:file,includeHome:true,includeConfig:true) { url in
            changes += 1
            let observed=try? Data(contentsOf:url)
            if changes<=2 { try! publish(changes==1 ? oldConfig:newConfig) }
            return observed
        }
        check(changes==3 && unstable?.home==nil && unstable?.config==nil && unstable?.refreshID==nil,"Continuous churn redacts")

        // A stale publication is rejected after its epoch changed; an unrelated
        // or already newer generation is never removed by the obsolete writer.
        let live=context(), v2=WidgetRefreshStore.generation(file:file,includeHome:true,includeConfig:true)!
        let wrong=try WidgetRefreshStore.discardV2(expectedEpoch:oldConfig.epoch!,file:file)
        check(!wrong && context().id==live.id,"Obsolete epoch cannot delete current")
        let pointer=try JSONSerialization.jsonObject(with:v2.lock) as! [String:Any]
        let homePath=folder.appendingPathComponent("home-"+(pointer["homeID"] as! String)+".json")
        let configPath=folder.appendingPathComponent("refresh-config-"+live.id.uuidString+".json")
        check(FileManager.default.fileExists(atPath:homePath.path) && FileManager.default.fileExists(atPath:configPath.path),"Protected generation exists")
        let wrongPointer = try WidgetRefreshStore.discardV2(expectedEpoch:newConfig.epoch!,file:file,exactPointer:Data("other".utf8))
        check(!wrongPointer && context().id==live.id,"Rejected unauthorized input cannot delete different same-epoch pointer")
        let discarded=try WidgetRefreshStore.discardV2(expectedEpoch:newConfig.epoch!,file:file,exactPointer:v2.lock)
        check(discarded && WidgetRefreshStore.generation(file:file,includeHome:true,includeConfig:true)==nil,"Obsolete current pointer revoked")
        check(!FileManager.default.fileExists(atPath:homePath.path) && !FileManager.default.fileExists(atPath:configPath.path),"Revoked private files removed")
        let unrelatedBytes=try Data(contentsOf:unrelated)
        check(unrelatedBytes==Data("unchanged".utf8),"Unrelated content preserved")
        print("PASS \(passed) independent real V2 native store assertions: revision isolation, legacy upgrade, clock rollback, cache migration, privacy, coherent read, epoch revocation.")
    }
}
