import CoreGraphics
import Foundation
import IOKit
import PocketXRCore

/// The displays wired to this Mac, from the IO registry, and the ones macOS lists, for DisplayPresence.
enum WiredDisplays {
    /// Each wired display's maker and product, from the "EDID UUID" in the "DisplayHints" of its link: on Apple silicon
    /// the DisplayPort port (AppleATCDPAltModePort for USB-C, the DPTX port for HDMI) and the DCP's port below it carry
    /// the same one, so each EDID UUID counts once. Two identical monitors with the same EDID UUID then count as one,
    /// which can only hide glasses off the desktop, never invent them. Empty where the registry has no such entries
    /// (Intel Macs): nothing is then taken for glasses off the desktop.
    static func connected() -> [DisplayPresence.Id] {
        var uuids = Set<String>()
        let matching = IOServiceMatching("IOService") as NSMutableDictionary
        matching["IOPropertyExistsMatch"] = "DisplayHints"
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iter) }
        while true {
            let entry = IOIteratorNext(iter)
            if entry == 0 { break }
            defer { IOObjectRelease(entry) }
            guard let hints = IORegistryEntryCreateCFProperty(entry, "DisplayHints" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
                let uuid = hints["EDID UUID"] as? String
            else { continue }
            uuids.insert(uuid)
        }
        return uuids.sorted().compactMap { DisplayPresence.id(edidUUID: $0) }
    }

    /// The maker and product of each display macOS lists as online (Pocket XR's own included, which are never wired).
    static func online() -> [DisplayPresence.Id] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var n: UInt32 = 0
        guard CGGetOnlineDisplayList(32, &ids, &n) == .success else { return [] }
        return ids.prefix(Int(n)).map { DisplayPresence.Id(vendor: CGDisplayVendorNumber($0), product: CGDisplayModelNumber($0)) }
    }
}
