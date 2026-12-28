import SwiftUI
import CoreText
import UIKit

// The custom face is the Journal home countdown asset, not a general-purpose
// numbers or body font. WidgetKit can render the extension in a process that
// hasn't registered UIAppFonts yet, so register once and retain native SF as
// the fallback if the resource cannot actually be loaded.
enum JournalTimerFont {
    static let postScriptName = "JournalTimerDigits-Regular"
    static let resourceURL = Bundle.main.url(forResource:postScriptName,withExtension:"ttf")
    static let available:Bool = {
        guard let url=resourceURL else { return false }
        if UIFont(name:postScriptName,size:32)?.fontName == postScriptName { return true }
        _ = CTFontManagerRegisterFontsForURL(url as CFURL,.process,nil)
        return UIFont(name:postScriptName,size:32)?.fontName == postScriptName
    }()

    static func isCountdown(_ card:JournalCardModel,_ kind:JournalBoard)->Bool {
        kind == .now && (card.unit == "мин" || card.unit == "ч:мин") &&
            !card.reading.isEmpty && card.reading.utf8.allSatisfy{ (48...57).contains($0) || $0 == 58 }
    }
}

// Keep SF's native weight and optical sizing, including Dynamic Type. A plain
// Font.system(size:) would ignore the environment overrides that measured
// ViewThatFits candidates use to keep complete copy inside finite widget bands.
private struct JournalSystemTypography:ViewModifier {
    @ScaledMetric private var points:CGFloat
    let weight:Font.Weight
    init(_ size:CGFloat,_ style:Font.TextStyle,_ weight:Font.Weight) {
        _points=ScaledMetric(wrappedValue:size,relativeTo:style)
        self.weight=weight
    }
    func body(content:Content)->some View {
        content.font(.system(size:points,weight:weight))
    }
}
extension View {
    func journalSystemFont(_ size:CGFloat,_ style:Font.TextStyle = .body,_ weight:Font.Weight = .regular)->some View {
        modifier(JournalSystemTypography(size,style,weight))
    }
}

struct JournalMetricText:View {
    let value:String,size:CGFloat,countdown:Bool
    var body:some View {
        if countdown && JournalTimerFont.available {
            Text(verbatim:value).font(.custom(JournalTimerFont.postScriptName,size:size,relativeTo:.largeTitle))
        } else {
            // SF numbers have more vertical body than the display face at
            // the same nominal point size. Keep one coherent SF word (also
            // for comma, approximate grades and other numeric punctuation).
            Text(verbatim:value).journalSystemFont(size*0.86,.largeTitle,.bold)
        }
    }
}
