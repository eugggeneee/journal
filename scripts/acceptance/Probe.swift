import UIKit

// Native SwiftUI render, not a SpringBoard capture.
@main
struct Probe: App {
    var body: some Scene {
        WindowGroup { Text("Journal").task { await run() } }
    }

    @MainActor
    private func run() async {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let raw = try! Data(contentsOf: Bundle.main.url(forResource:"cases",withExtension:"json")!)
        let cases = try! JSONDecoder().decode([String:[String:[String]]].self,from:raw)
        let locks = ["countdown","bell","finish","deadline","add","addGrade","day","tomorrow","remaining","first","dueTomorrow","overdue"]
        var families: [(WidgetFamily,CGFloat,CGFloat,String)] = [
            (.systemSmall,158,158,"small"),(.systemMedium,338,158,"medium"),
            (.systemLarge,338,354,"large"),(.accessoryInline,210,26,"inline"),
            (.accessoryCircular,72,72,"circle"),(.accessoryRectangular,166,76,"rect")]
        if UIDevice.current.userInterfaceIdiom == .pad { families.append((.systemExtraLarge,720,338,"xl")) }
        var count = 0
        for (family,w,h,name) in families {
            for (state,cards) in cases {
                for (key,lines) in cards {
                    if h<100 && !locks.contains(key) { continue }
                    if state != "7" && state != "0" && !WidgetRefreshCore.keys.contains(key) { continue }
                    for dark in [false,true] {
                        autoreleasepool {
                            let palette = Snapshot(light:[0xfff6efff,0xff24202c,0xff53348c,0xffffffff,0xffc3ece2,0xff082821,0xffe5e0fc,0xff261844],
                                dark:[0xff211b2b,0xffffffff,0xffd1bcff,0xff311060,0xff205048,0xffffffff,0xff302547,0xffffffff],
                                mode:0,art:true,digitsOnly:dark,more:dark,frames:[])
                            var entry = Entry(date:Date(),key:key,lines:h<100 ? Array(lines.prefix(2)) : lines,end:nil,snapshot:palette)
                            entry.refreshEnabled = h>=100 && WidgetRefreshCore.keys.contains(key) && state != "Выберите группу"
                            switch state {
                            case "updated": entry.refreshStatus = .updated
                            case "offline": entry.refreshStatus = .offline
                            case "unchanged": entry.refreshStatus = .unchanged
                            default: break
                            }
                            let renderMode: WidgetRenderingMode = state == "tinted" ? .accented : .fullColor
                            let view = StudyView(family:family,rendering:renderMode,entry:entry)
                                .frame(width:w,height:h)
                                .background(dark ? Color.black : Color.white)
                                .environment(\.colorScheme,dark ? .dark : .light)
                                .environment(\.layoutDirection,dark ? .rightToLeft : .leftToRight)
                                .environment(\.dynamicTypeSize,dark ? .accessibility1 : .large)
                            let renderer = ImageRenderer(content:view)
                            renderer.scale = 2
                            let image = renderer.uiImage!
                            precondition(image.size.width >= w && image.size.height >= h)
                            let path = "\(name)-\(key)-\(state)-\(dark).png"
                            try! image.pngData()!.write(to:folder.appendingPathComponent(path))
                        }
                        count += 1
                        if count % 8 == 0 { await Task.yield() }
                    }
                }
            }
        }
        try! String(count).write(to:folder.appendingPathComponent("done.txt"),atomically:true,encoding:.utf8)
    }
}
