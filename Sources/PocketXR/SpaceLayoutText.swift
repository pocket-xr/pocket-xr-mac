import Foundation
import PocketXRCore

/// The layout names as the app shows them. The core keeps the English development names for its checks; the window
/// asks this type so that the names can be localized without putting resources in PocketXRCore.
enum SpaceLayoutText {
    static func title(_ layout: ArrangeLayout, count: Int) -> String {
        switch layout {
        case .row:
            switch count {
            case ...1: return String(localized: "Center", comment: "Layout name: one screen in front.")
            case 2: return String(localized: "Side by side", comment: "Layout name: two screens side by side.")
            case 3: return String(localized: "Three across", comment: "Layout name: three screens in a row.")
            case 4: return String(localized: "Four across", comment: "Layout name: four screens in a row.")
            case 5: return String(localized: "Five across", comment: "Layout name: five screens in a row.")
            case 6: return String(localized: "Six across", comment: "Layout name: six screens in a row.")
            default: return String(localized: "\(count) across", comment: "Layout name: more screens in a row than Pocket XR offers.")
            }
        case .mainSide:
            switch count {
            case ...1: return String(localized: "Center", comment: "Layout name: one screen in front.")
            case 2: return String(localized: "Main + side", comment: "Layout name: one main screen and one beside it.")
            case 3: return String(localized: "Main + two stacked", comment: "Layout name: one main screen and two stacked beside it.")
            case 4: return String(localized: "Main + three stacked", comment: "Layout name: one main screen and three stacked beside it.")
            case 5: return String(localized: "Main + four stacked", comment: "Layout name: one main screen and four stacked beside it.")
            case 6: return String(localized: "Main + five stacked", comment: "Layout name: one main screen and five stacked beside it.")
            default: return String(localized: "Main + \(count - 1) stacked", comment: "Layout name: more stacked screens than Pocket XR offers.")
            }
        case .stacked:
            return count > 3
                ? String(localized: "Two rows", comment: "Layout name: screens in two rows.")
                : String(localized: "Stacked", comment: "Layout name: screens stacked one above another.")
        case .theater:
            return String(localized: "Theater", comment: "Layout name: one large screen far away, like a cinema.")
        }
    }
}
