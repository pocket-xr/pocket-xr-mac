import Foundation
import PocketXRCore

/// The menu's line about waking this Mac from the phone, localized without putting resources in PocketXRCore.
extension WakeInfo.NetworkWake {
    var localizedHint: String {
        switch self {
        case .on:
            return String(localized: "Your phone can wake this Mac from sleep (Wake for network access is on)", comment: "Menu: Wake-on-LAN is on.")
        case .onAdapter:
            return String(localized: "Your phone can wake this Mac from sleep while it is on its power adapter", comment: "Menu: Wake-on-LAN works only on the adapter.")
        case .off:
            return String(localized: "To let your phone wake this Mac: System Settings > Battery > Options > Wake for network access", comment: "Menu: Wake-on-LAN is off.")
        case .unknown:
            return String(localized: "To let your phone wake this Mac: turn on Wake for network access (System Settings, Battery or Energy)", comment: "Menu: Wake-on-LAN setting is unknown.")
        }
    }
}
