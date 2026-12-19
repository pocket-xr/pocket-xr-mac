import Foundation

/// Glasses whose display is wired up but not on the desktop.
///
/// 19 Dec 2026, an XBX A01+ on an M4 Mac mini (macOS 27.2): Stop Extending in Screen Mirroring (menu bar or Control
/// Center) takes a wired display off the desktop, kept for mirroring windows to it ("independent output"). The display
/// stays plugged in, but macOS no longer lists it, not even in CGGetOnlineDisplayList, so nothing Pocket XR does with
/// mirror sets (DisplayMirror) can reach it, and macOS keeps that choice for the set of displays. Its DisplayPort link stays in the IO registry, with the
/// EDID's maker and product, and that is how it is told apart from glasses whose display is simply not there yet.
public enum DisplayPresence {
    /// A display's maker and product, as CGDisplayVendorNumber and CGDisplayModelNumber give them.
    public struct Id: Hashable, Sendable, CustomStringConvertible {
        public var vendor: UInt32
        public var product: UInt32

        public init(vendor: UInt32, product: UInt32) {
            self.vendor = vendor
            self.product = product
        }

        public var description: String { String(format: "%04x:%04x", vendor, product) }
    }

    /// Apple's maker number: built-in panels (a closed MacBook's is wired but off the desktop) and Apple's own displays
    /// are never taken for the glasses.
    public static let apple: UInt32 = 0x0610

    /// The maker and product in an "EDID UUID" from the IO registry, such as "36473831-0000-0000-0124-0104A5E28D78":
    /// the maker as the EDID has it (big-endian), then the product with its two bytes the other way round (0x3831 is
    /// product 0x3138). Nil when it is not one.
    public static func id(edidUUID: String) -> Id? {
        let hex = Array(edidUUID.prefix(8))
        guard hex.count == 8, edidUUID.count >= 9, Array(edidUUID)[8] == "-",
              let vendor = UInt32(String(hex[0..<4]), radix: 16), let swapped = UInt32(String(hex[4..<8]), radix: 16)
        else { return nil }
        let product = ((swapped & 0xff) << 8) | (swapped >> 8)
        return Id(vendor: vendor, product: product)
    }

    /// The displays wired up ([connected], from the IO registry) that macOS does not list ([online]): each one counted, so
    /// that two of the same monitor, one listed and one not, still leave one.
    public static func hidden(connected: [Id], online: [Id]) -> [Id] {
        var left = online
        var out = [Id]()
        for c in connected {
            if let i = left.firstIndex(of: c) { left.remove(at: i) } else { out.append(c) }
        }
        return out
    }

    /// The display taken for the glasses' when glasses are on USB but no screen of theirs is listed: the one wired-up
    /// display macOS does not list, Apple's left out. Nil when there is none, or more than one (which is which is then
    /// not known).
    public static func offDesktopGlasses(glassesOnUsb: Bool, glassesScreenListed: Bool, connected: [Id], online: [Id]) -> Id? {
        guard glassesOnUsb, !glassesScreenListed else { return nil }
        let candidates = hidden(connected: connected, online: online).filter { $0.vendor != apple }
        return candidates.count == 1 ? candidates[0] : nil
    }
}
