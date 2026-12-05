import Foundation
import PocketXRCore

/// The display names of the colour and edge-fade enums. The core keeps raw values and English development names; the
/// settings window asks these properties so the names can be localized without resources in PocketXRCore.
extension GlowColor {
    var localizedTitle: String {
        switch self {
        case .blue: return String(localized: "Blue", comment: "Settings > Picture: glow colour.")
        case .white: return String(localized: "White", comment: "Settings > Picture: glow colour.")
        case .purple: return String(localized: "Purple", comment: "Settings > Picture: glow colour.")
        case .pink: return String(localized: "Pink", comment: "Settings > Picture: glow colour.")
        case .green: return String(localized: "Green", comment: "Settings > Picture: glow colour.")
        case .amber: return String(localized: "Amber", comment: "Settings > Picture: glow colour.")
        case .red: return String(localized: "Red", comment: "Settings > Picture: glow colour.")
        }
    }
}

extension TrackingMode {
    var localizedTitle: String {
        switch self {
        case .bodyAnchor: return String(localized: "Body Anchor", comment: "Settings > Head tracking: the screens stay in the room.")
        case .smoothFollow: return String(localized: "Smooth Follow", comment: "Settings > Head tracking: the screens follow the head gently.")
        }
    }

    var localizedDetail: String {
        switch self {
        case .bodyAnchor: return String(localized: "Screens stay where they are in the room as you turn your head.", comment: "Settings > Head tracking: Body Anchor explanation.")
        case .smoothFollow: return String(localized: "Screens drift after your head, so they are always nearly in front of you.", comment: "Settings > Head tracking: Smooth Follow explanation.")
        }
    }
}

extension EdgeFade {
    var localizedTitle: String {
        switch self {
        case .off: return String(localized: "Off", comment: "Settings > Picture: edge fade is off.")
        case .soft: return String(localized: "Soft", comment: "Settings > Picture: a soft edge fade.")
        case .wide: return String(localized: "Wide", comment: "Settings > Picture: a wide edge fade.")
        }
    }
}
