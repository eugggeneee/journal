import AppIntents
import WidgetKit
import SwiftUI

extension JournalAppearance: AppEnum {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name:"Цвет")
    static let caseDisplayRepresentations: [Self:DisplayRepresentation] = [
        .dark:"Тёмная",.light:"Светлая",.amoled:"AMOLED",.graphite:"Графит",
        .teal:"Бирюза",.rose:"Роза",.purple:"Фиолет",
        .tinted:"Тонированная iOS",.clear:"Прозрачная iOS"
    ]
}
extension JournalMotif: AppEnum {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name:"Фон")
    static let caseDisplayRepresentations: [Self:DisplayRepresentation] = [
        .original:"Классический",.orbit:"Орбита",.petals:"Лепестки",.tide:"Прилив",
        .fold:"Складка",.ribbons:"Ленты",.bloom:"Расцвет",.cloud:"Облако",
        .slice:"Срез",.echo:"Эхо",.solid:"Сплошной фон"
    ]
}
/// Independent declarations, including their concrete @Parameter metadata, are
/// generated per kind by ios_intents.py. The app never simulates WidgetKit's
/// per-instance configuration window or overwrites the user's choices.
protocol JournalInstanceOptions { var options: JournalBoardOptions {get} }

enum JournalFamilies {
    static let accessory: [WidgetFamily] = [.accessoryInline,.accessoryCircular,.accessoryRectangular]
    static var supported: [WidgetFamily] {
        var list: [WidgetFamily] = [.systemSmall,.systemMedium,.systemLarge,.systemExtraLarge]
        // The build script sets this only if xcrun reports an iOS SDK >= 27.
        // A runtime availability check alone does not compile against older SDKs.
        #if JOURNAL_IOS27_SDK || compiler(>=6.4)
        if #available(iOS 27, *) { list.append(.systemExtraLargePortrait) }
        #endif
        return list + accessory
    }
}
