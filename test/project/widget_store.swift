// Run on the macOS release runner, with the same resolver as both iOS targets.
let base = WidgetStore.base
let assigned = base + ".AB12CD34EF"
let profile = ["ALTAppGroups": ["group.other.AB12CD34EF", assigned]]
let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: folder) }
let writer = WidgetStore.file(in: profile) { $0 == assigned ? folder : nil }
let reader = WidgetStore.file(in: ["ALTAppGroups": [assigned]]) { $0 == assigned ? folder : nil }
precondition(writer != nil && writer == reader)
precondition(WidgetStore.file(in: [:]) { $0 == base ? folder : nil } == writer)
precondition(WidgetStore.file(in: profile) { _ in nil } == nil)
precondition(WidgetStore.groups(["ALTAppGroups": [base + ".other", "group.other"]]) == [base])
let payload = Data(#"{"frames":[]}"#.utf8)
let changed = try WidgetStore.save(payload, to: writer!)
let repeated = try WidgetStore.save(payload, to: writer!)
let received = try Data(contentsOf: reader!)
precondition(changed && !repeated && received == payload)
print("Journal: shared group, AltStore remapping and atomic read/write passed")
