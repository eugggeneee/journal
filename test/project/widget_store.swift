// Run on macOS, with the same resolver included in both iOS targets. Supplying
// the two already ad-hoc-signed executable paths also exercises LC_CODE_SIGNATURE
// discovery against the actual binaries that will be sent to AltStore.
let base = WidgetStore.base
let app = "eugggeneee.journal"
let team = "AB12CD34EF"
let assigned = base + "." + team
let alternate = base + ".ZX98YT76UV"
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

// Real re-signers may omit ALTAppGroups, preserve an old ID, or use the
// earlier AltStore com.<TEAM>.<bundle> format. Both targets must derive the
// exact same group and never guess a team from another app's identifier.
for bundle in [app + "." + team, app + "." + team + ".widgets", app + ".widgets." + team,
               "com." + team + "." + app, "com." + team + "." + app + ".widgets"] {
    let info = ["CFBundleIdentifier": bundle]
    precondition(WidgetStore.team(in: bundle) == team)
    precondition(WidgetStore.groups(info) == [assigned, base])
    precondition(WidgetStore.file(in: info) { $0 == assigned ? folder : nil } == writer)
}
for bundle in [app, app + ".widgets", "other." + team, app + ".ab12cd34ef", app + ".\u{0661}B12CD34EF",
               app + "." + team + ".other", app + "." + team + ".widgets.extra",
               "com." + team + ".other.journal", "com." + team + "." + app + ".other"] {
    precondition(WidgetStore.team(in: bundle) == nil)
    precondition(WidgetStore.groups(["CFBundleIdentifier": bundle]) == [base])
}
let mappedInfo: [String: Any] = ["CFBundleIdentifier": app + "." + team,
                                "ALTAppGroups": [alternate, "group.foreign", assigned, assigned]]
precondition(WidgetStore.groups(mappedInfo) == [assigned, base])
precondition(WidgetStore.groups(["ALTAppGroups": [assigned, alternate]]) == [])
precondition(WidgetStore.groups(mappedInfo, signed: [assigned, "group.other"]) == [assigned])
precondition(WidgetStore.groups(mappedInfo, signed: [base]) == [base])
precondition(WidgetStore.groups(mappedInfo, signed: []) == [])
precondition(WidgetStore.groups(mappedInfo, signed: ["group.other", base + ".AB12CD34EF/escape"]) == [])
precondition(WidgetStore.groups([:], signed: [assigned, alternate]) == [])
precondition(WidgetStore.groups([:], signed: [assigned + "." + team]) == [assigned + "." + team])
let legacyGroup = "group.com." + team + "." + app
precondition(WidgetStore.groups([:], signed: [legacyGroup]) == [legacyGroup])
precondition(WidgetStore.groups([:], signed: ["group.com." + team + "." + app + ".widgets"]) == [])
precondition(WidgetStore.groups([:], signed: [base + ".a" + team]) == [])

// Do not falsely announce successful sync for disjoint app/extension claims.
var paths = [String]()
let denied = WidgetStore.file(in: [assigned], peer: [alternate]) { paths.append($0); return folder }
precondition(denied == nil && paths.isEmpty)
let equal = WidgetStore.file(in: [assigned], peer: [assigned]) { $0 == assigned ? folder : nil }
precondition(equal == writer)
let sameFallback = WidgetStore.file(in: [assigned, base], peer: [assigned, base]) { $0 == base ? folder : nil }
precondition(sameFallback == writer)
let peerBase = WidgetStore.file(in: [assigned, base], peer: [base]) { $0 == base ? folder : nil }
precondition(peerBase == writer)
precondition(WidgetStore.file(in: [base], peer: []) { _ in folder } == nil)
precondition(WidgetStore.file(in: ["group.foreign"]) { _ in folder } == nil)
// OS access may be missing on the first attempt; resolving again must recover.
var present = false
func current(_ key: String) -> URL? { present && key == assigned ? folder : nil }
precondition(WidgetStore.file(in: mappedInfo, signed: [assigned], resolve: current) == nil)
present = true
precondition(WidgetStore.file(in: mappedInfo, signed: [assigned], resolve: current) == writer)

// Publication sequence uses one process's Dart microsecond tick; an epoch
// change or different shared container starts a new independent sequence.
for raw in ["0", "1", "123456", String(Int64.max)] {
    precondition(WidgetPublicationOrder.parse(raw) == Int64(raw))
}
for raw in [nil, "", " 1", "01", "-1", "+1", "1.1", "\u{0661}", "9223372036854775808"] as [String?] {
    precondition(WidgetPublicationOrder.parse(raw) == nil)
}
var ordering = WidgetPublicationOrder()
let orderFile = folder.appendingPathComponent("widgets.json")
precondition(ordering.decision(epoch: 1,file: orderFile,tick: 100) == .publish)
ordering.commit(epoch: 1,file: orderFile,tick: 100)
precondition(ordering.decision(epoch: 1,file: orderFile,tick: 99) == .superseded)
precondition(ordering.decision(epoch: 1,file: orderFile,tick: 100) == .replay)
// Probe a later publication that fails before commit. Its tick cannot advance.
precondition(ordering.decision(epoch: 1,file: orderFile,tick: 300) == .publish)
precondition(ordering.decision(epoch: 1,file: orderFile,tick: 200,backgroundWhileActive:true) == .publish)
ordering.commit(epoch: 1,file: orderFile,tick: 200,foreground:true)
precondition(ordering.decision(epoch: 1,file: orderFile,tick: 101) == .superseded)
precondition(ordering.decision(epoch: 1,file: orderFile,tick: 250,backgroundWhileActive:true) == .superseded)
precondition(ordering.decision(epoch: 1,file: orderFile,tick: 250,backgroundWhileActive:false) == .publish)
ordering.commit(epoch: 1,file: orderFile,tick: 250)
precondition(ordering.decision(epoch: 1,file: orderFile,tick: 251,backgroundWhileActive:true) == .superseded)
precondition(ordering.decision(epoch: 1,file: orderFile,tick: 251) == .publish) // foreground retry
precondition(ordering.decision(epoch: 2,file: orderFile,tick: 20,backgroundWhileActive:true) == .publish)
ordering.commit(epoch: 2,file: orderFile,tick: 20)
precondition(ordering.decision(epoch: 2,file: orderFile,tick: 19) == .superseded)
precondition(ordering.decision(epoch: 2,file: orderFile,tick: 21,backgroundWhileActive:true) == .publish)
precondition(ordering.decision(epoch: 2,file: folder.appendingPathComponent("other"),tick: 1) == .publish)

// Generated Mach-O slot fixture with realistic header and load command. Each
// corrupt branch is exercised using the same production file parser, not a
// second mirror implementation or simulated arbitrary plist.
func words(_ values: [UInt32], little: Bool = false) -> Data {
    var result = Data()
    for value in values {
        let shifts = little ? [0, 8, 16, 24] : [24, 16, 8, 0]
        for shift in shifts { result.append(UInt8(truncatingIfNeeded: value >> shift)) }
    }
    return result
}
func binary(groups: [String], slot: UInt32 = 5, duplicate: Bool = false, blobLength: UInt32? = nil,
            commandLength: UInt32 = 16, slotOffset: UInt32? = nil) throws -> Data {
    let xml = try PropertyListSerialization.data(fromPropertyList: ["com.apple.security.application-groups": groups],
                                                 format: .xml, options: 0)
    let blob = words([0xFADE7171, blobLength ?? UInt32(8 + xml.count)]) + xml
    let indexLength: UInt32 = duplicate ? 16 : 8
    let offset = 12 + indexLength
    let signed = words([0xFADE0CC0, offset + UInt32(blob.count), duplicate ? 2 : 1,
                        slot, slotOffset ?? offset]) + (duplicate ? words([5, offset]) : Data()) + blob
    return words([0xFEEDFACF, 0x0100000C, 0, 2, 1, 16, 0, 0, 0x1D, commandLength,
                  48, UInt32(signed.count)], little: true) + signed
}
let executable = folder.appendingPathComponent("Runner")
func read(_ data: Data) throws -> [String]? {
    try data.write(to: executable)
    return WidgetStore.signedGroups(executable)
}
func expect(_ data: Data, _ expected: [String]?) throws {
    let actual = try read(data)
    precondition(actual == expected)
}
let fixture = try binary(groups: [assigned, "group.foreign"])
try expect(fixture, [assigned, "group.foreign"])
try expect(binary(groups: []), [])
try expect(binary(groups: [assigned], slot: 7), nil) // DER-only/future format: fallback
try expect(binary(groups: [assigned], duplicate: true), nil)
try expect(binary(groups: [assigned], blobLength: UInt32.max), nil)
try expect(binary(groups: [assigned], blobLength: 262_153), nil)
try expect(binary(groups: [assigned], commandLength: 0), nil)
try expect(binary(groups: [assigned], commandLength: UInt32.max), nil)
try expect(binary(groups: [assigned], slotOffset: UInt32.max), nil)
try expect(binary(groups: [assigned], slotOffset: 12), nil)
try expect(Data(fixture.dropLast()), nil)
try expect(Data(fixture.prefix(31)), nil)
try expect(Data("<plist><dict></dict></plist>".utf8), nil)
for path in CommandLine.arguments.dropFirst() {
    precondition(WidgetStore.signedGroups(URL(fileURLWithPath: path)) == [base],
                 "Production Swift resolver must find the original App Group in the signed IPA executable")
}

let payload = Data(#"{"schema":2,"frames":[]}"#.utf8)
let changed = try WidgetStore.save(payload, to: writer!)
let repeated = try WidgetStore.save(payload, to: reader!)
let received = try Data(contentsOf: reader!)
precondition(changed && !repeated && received == payload)
print("Journal: signing resolution, shared group, fail-closed mismatch, and atomic read/write passed")
