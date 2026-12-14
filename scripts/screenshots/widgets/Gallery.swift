@main
struct WidgetGallery: App {
    var body: some Scene {
        WindowGroup { Board() }
    }
}

private struct Board: View {
    private let keys = [["now","grades","next","tasks"],["day","recent","note","finish"],
                        ["tomorrow","deadline","limits","goal"],["bell","add","addGrade","calendar"],
                        Array(repeating:"countdown",count:4)]
    private let page = UserDefaults.standard.integer(forKey:"page")
    private let dark = UserDefaults.standard.string(forKey:"mode") == "dark"
    private let sample = try! JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: Bundle.main.url(forResource:"sample",withExtension:"json")!))

    func card(_ n: Int, _ small: Bool = false) -> some View {
        let key = keys[page][n]
        let lines = page == 4 && n == 2 ? ["до начала","1:05","Пара № 1 · 08:20"] : sample.frames[0].cards[key]!
        let entry = Entry(date:Date(),key:key,lines:lines,end:nil,snapshot:sample)
        return VStack(spacing: 5) {
            StudyView(family:small ? .systemSmall : .systemMedium, entry:entry)
                .frame(maxWidth:.infinity)
                .frame(height:169)
                .clipShape(RoundedRectangle(cornerRadius:27,style:.continuous))
            Text("Journal").font(.caption.bold()).foregroundStyle(.white).shadow(radius:2)
        }
    }

    private func lock(_ family: WidgetFamily) -> some View {
        let entry = Entry(date:Date(),key:"countdown",lines:sample.frames[0].cards["countdown"]!,end:nil,snapshot:sample)
        return StudyView(family:family,entry:entry)
            .foregroundStyle(.white).frame(height:70)
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: dark ? [Color(red:0.36,green:0.24,blue:0.34),.black,.indigo] :
                [Color(red:0.98,green:0.75,blue:0.89),.indigo,Color(red:0.21,green:0.26,blue:0.47)],
                startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()
            VStack(spacing:27) {
                card(0)
                HStack(spacing:20) { card(1,true);card(2,true) }
                if page == 4 {
                    VStack(spacing:12) {
                        Text("Экран блокировки").font(.headline)
                        HStack(spacing:20) {
                            lock(.accessoryCircular).frame(width:70).clipShape(Circle())
                            lock(.accessoryRectangular).frame(width:166)
                        }
                        lock(.accessoryInline).font(.caption.bold())
                    }.foregroundStyle(.white)
                } else { card(3) }
            }.padding(.horizontal,22)
        }.preferredColorScheme(dark ? .dark : .light)
    }
}
