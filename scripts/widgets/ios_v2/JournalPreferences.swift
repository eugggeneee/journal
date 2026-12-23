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
struct JournalBoardConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Оформление виджета Journal"
    static let description = IntentDescription("Настройки только этого экземпляра на экране. На экране блокировки личные данные скрываются всегда.")
    @Parameter(title:"Цвет", default:.dark) var color: JournalAppearance
    @Parameter(title:"Иллюстрации", default:true) var illustrations: Bool
    @Parameter(title:"Кабинеты", default:true) var rooms: Bool
    @Parameter(title:"Время вместо номеров пар", default:true) var times: Bool
    @Parameter(title:"Нижняя статистика", default:true) var statistics: Bool
    @Parameter(title:"Скрывать личные данные", default:false) var hidePersonal: Bool
    @Parameter(title:"Отсчёт до обеда и перерывов", default:true) var includePauses: Bool
    @Parameter(title:"Показывать завтра после пар", default:true) var showTomorrow: Bool

    static var parameterSummary: some ParameterSummary {
        Summary {
            \.$color
            \.$illustrations
            \.$rooms
            \.$times
            \.$statistics
            \.$hidePersonal
            \.$includePauses
            \.$showTomorrow
        }
    }
    var options: JournalBoardOptions {
        JournalBoardOptions(color:color,illustrations:illustrations,rooms:rooms,times:times,statistics:statistics,
                            hidePersonal:hidePersonal,includePauses:includePauses,showTomorrow:showTomorrow)
    }
}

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
