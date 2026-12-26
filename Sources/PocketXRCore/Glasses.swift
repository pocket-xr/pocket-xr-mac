import Foundation

/// A USB device as the Mac lists it.
public struct UsbDeviceInfo: Equatable, Sendable {
    public var vendor: Int
    public var product: Int
    public var interfaceClasses: [Int]
    public var name: String

    public init(vendor: Int, product: Int, interfaceClasses: [Int] = [], name: String = "") {
        self.vendor = vendor
        self.product = product
        self.interfaceClasses = interfaceClasses
        self.name = name
    }
}

/// Which glasses are plugged in, and what Pocket XR can do with them. The model rules are the Steam Deck's
/// glasses.py, which follows Pocket XR's GlassesProfile, HeadImuTransport and SteadyMode.
public struct Glasses: Equatable, Sendable {
    public enum Family: String, Sendable { case aura, one, air, viture, other }

    public static let xreal = 0x3318
    public static let viture = 0x35CA
    public static let aura: Set<Int> = [0x0439, 0x043A]
    public static let oneFamily: [Int: String] = [
        0x0435: "XREAL One Pro", 0x0436: "XREAL One Pro", 0x0437: "XREAL One", 0x0438: "XREAL One",
        0x043D: "XREAL 1S", 0x043E: "XREAL 1S", 0x0443: "XREAL One Pro+", 0x0444: "XREAL One Pro+",
    ]
    public static let vitureBeast = 0x1211
    /// A second Beast USB id, reported by a tester (November 2026) with the same layout: HID on interface 5.
    public static let vitureBeast1201 = 0x1201
    /// The VITURE Beast's USB product ids.
    public static let beastProducts: Set<Int> = [vitureBeast, vitureBeast1201]
    /// The VITURE Pro 2 XR Glasses, VITURE's second generation beside the Beast. Its raw IMU stream was the one a
    /// public protocol write-up was measured on (35CA:1301), and it has one HID interface, 0.
    public static let viturePro2 = 0x1301
    /// The VITURE models Pocket XR names itself. Other models keep the USB name macOS gives: it can be more accurate
    /// than a product id (0x1131 is a Luma or a Luma XR).
    public static let vitureNames: [Int: String] = [viturePro2: "VITURE Pro 2"]

    public static func isBeastProduct(_ product: Int) -> Bool { beastProducts.contains(product) }
    public static let vitureMicrophone = 0x1102
    /// The VITURE Luma Ultra's USB product ids (0x1104 from testers on Android, Windows and a Mac; 0x1101 as Pocket XR
    /// on Android lists it).
    public static let lumaUltra: Set<Int> = [0x1101, 0x1104]
    /// The Air family models whose HID motion stream Pocket XR reads. The XBX A01 and A01+ (XREAL's USB id, the Air's
    /// protocol on HID interface 1, as wheaney's nrealAirLinuxDriver hid_ids.c lists them) were added from a tester's
    /// report (November 2026); untested by the project.
    public static let airImu: [Int: String] = [
        0x0424: "XREAL Air", 0x0428: "XREAL Air 2", 0x0432: "XREAL Air 2 Pro", 0x0426: "XREAL Air 2 Ultra",
        0x0440: "XBX A01", 0x0442: "XBX A01+",
    ]
    public static let airFamily: Set<Int> = [
        0x0423, 0x0424, 0x0425, 0x0426, 0x0427, 0x0428, 0x0431, 0x0432, 0x043F, 0x0440, 0x0441, 0x0442,
    ]

    public var name: String
    public var family: Family
    public var vendor: Int
    public var product: Int
    /// An XREAL Eye (or any XREAL camera) seen beside One-family glasses.
    public var eye = false

    public init(name: String, family: Family, vendor: Int, product: Int, eye: Bool = false) {
        self.name = name
        self.family = family
        self.vendor = vendor
        self.product = product
        self.eye = eye
    }

    /// Head tracking over the glasses' USB network (169.254.2.1:52998): the Aura and the One family.
    public var networkImu: Bool { family == .aura || family == .one }

    /// XREAL's control link on 52999: settings Pocket XR can read and set.
    public var controlLink: Bool { family == .aura || family == .one }

    /// Glasses whose menu settings Pocket XR reads and puts right on every link: the Aura only.
    public var managed: Bool { family == .aura }

    public var isBeast: Bool { family == .viture && Self.isBeastProduct(product) }

    /// VITURE's second generation seen by Pocket XR: the Beast on either USB product, and the Pro 2.
    public var isVitureGen2: Bool { family == .viture && (Self.isBeastProduct(product) || product == Self.viturePro2) }

    /// First generation VITURE glasses (the Pro XR, Pro, Luma, Luma Pro, Luma XR), which speak VitureGen1Protocol, not
    /// the Beast's VitureImuProtocol. Their samples come out in head axes, so `.aura` below is right for them too.
    public var isVitureGen1: Bool { family == .viture && VitureGen1Protocol.isGen1(product) }

    /// The One family and the VITURE Beast send x right, y down, z front; the Aura x right, y up, z back; the Pro 2
    /// x left, y back, z up (measured on the Pro 2).
    public var axes: HeadFusion.Axes {
        if family == .one || isBeast { return .one }
        if product == Self.viturePro2 { return .viturePro2 }
        return .aura
    }

    /// Head tracking the Mac app reads without asking: the network stream. The Air family and VITURE (USB HID, [hidImu])
    /// are read only when the app's own setting says so, as they are untested on a Mac.
    public var trackingOnMac: Bool { networkImu }

    /// The settings key for this model: vendor and product as four hex digits, such as "3318:0439".
    public var key: String { String(format: "%04X:%04X", vendor, product) }

    /// A One family model Pocket XR knows by its USB product id (not other XREAL glasses merely taken as One family).
    public var knownOne: Bool { family == .one && Self.oneFamily[product] != nil }

    /// Glasses that are offered Steady mode: the Aura and the One series (Pocket XR's SteadyMode.offeredOn). Tested
    /// on the Aura only; on the One series a refusal only ends the change. Other XREAL glasses taken as One family
    /// are left out: their settings are not known.
    public var steadyCapable: Bool { family == .aura || knownOne }

    /// Glasses that can hold Steady mode in 6DoF: the Aura, or the One series with the XREAL Eye (SteadyMode.sixDofOn).
    public var sixDofCapable: Bool { family == .aura || (knownOne && eye) }

    /// Glasses whose 6DoF hold Pocket XR turns on and off itself (Spatial Anchor, 10405): the Aura only. On the One
    /// series with the Eye the user turns 6DoF on in the glasses' own menu (SteadyMode.appAnchor).
    public var appAnchor: Bool { family == .aura }

    /// Head tracking over USB HID: the Air family models whose stream is known (the Air, Air 2, Air 2 Pro, Air 2 Ultra,
    /// XBX A01 and A01+), and VITURE glasses (experimental) other than the Luma Ultra ([posedByMaker]). The Air family
    /// has not been run on a Mac by the project.
    public var hidImu: Bool { (family == .air && Self.airImu[product] != nil) || (family == .viture && !posedByMaker) }

    /// Glasses with no motion stream of their own to read: the Luma Ultra. macOS lists no HID device for it (a tester's
    /// log, December 2026), and VITURE's own software works its pose out on the computer from its cameras and sensors.
    /// Pocket XR takes that pose from a program on this Mac that runs VITURE's software (PoseReader).
    public var posedByMaker: Bool { family == .viture && Self.lumaUltra.contains(product) }

    /// [posedByMaker] for a model's settings key ([key]).
    public static func posedByMaker(key: String?) -> Bool {
        lumaUltra.contains { key == Glasses(name: "", family: .viture, vendor: viture, product: $0).key }
    }

    /// Finds the glasses among [devices], in the Deck's order: the Aura, the One family, the Air family, VITURE, then any
    /// other XREAL device with a network interface (taken as One family, as Pocket XR does).
    public static func detect(_ devices: [UsbDeviceInfo]) -> Glasses? {
        let eye = devices.contains { $0.vendor == xreal && $0.interfaceClasses.contains(0x0E) && !aura.contains($0.product) }
        if let d = devices.first(where: { $0.vendor == xreal && aura.contains($0.product) }) {
            return Glasses(name: "XREAL Aura", family: .aura, vendor: d.vendor, product: d.product)
        }
        if let d = devices.first(where: { $0.vendor == xreal && oneFamily[$0.product] != nil }) {
            return Glasses(name: oneFamily[d.product]!, family: .one, vendor: d.vendor, product: d.product, eye: eye)
        }
        if let d = devices.first(where: { $0.vendor == xreal && airFamily.contains($0.product) }) {
            return Glasses(name: airImu[d.product] ?? (d.name.isEmpty ? "XREAL Air" : d.name), family: .air,
                           vendor: d.vendor, product: d.product)
        }
        let vit = devices.filter { $0.vendor == viture && $0.product != vitureMicrophone }
        if let d = vit.first(where: { isBeastProduct($0.product) })
            ?? vit.first(where: { $0.product == viturePro2 })
            ?? vit.first {
            let name = vitureNames[d.product] ?? (d.name.isEmpty ? "VITURE glasses" : d.name)
            return Glasses(name: name, family: .viture, vendor: d.vendor, product: d.product)
        }
        if let d = devices.first(where: { $0.vendor == xreal && $0.interfaceClasses.contains(0x02) }) {
            return Glasses(name: d.name.isEmpty ? "XREAL glasses" : d.name, family: .one, vendor: d.vendor, product: d.product, eye: eye)
        }
        return nil
    }

    /// The glasses' display among the Mac's screens, by name ("XREAL AURA", "XREAL One", "VITURE ...", "xbx a01+").
    /// "XBX" was added from a tester's XBX A01+ on Windows (November 2026), whose display was named "xbx a01+".
    public static func isGlassesScreenName(_ name: String) -> Bool {
        let n = name.uppercased()
        return n.contains("XREAL") || n.contains("NREAL") || n.contains("VITURE") || n.contains("ROKID")
            || n.contains("RAYNEO") || n.contains("XBX")
    }

    /// Whether a screen's name is the plugged-in glasses' USB product name, ignoring case and spaces at the ends, so
    /// a model whose maker's name Pocket XR does not know is still found. An empty USB name matches nothing.
    public static func isUsbNameScreen(_ name: String, usbName: String) -> Bool {
        let u = usbName.trimmingCharacters(in: .whitespaces)
        return !u.isEmpty && name.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(u) == .orderedSame
    }

    /// The names macOS gives an Air-family pair's display without the maker's name. The first XREAL Air shows as just
    /// "Air" (a tester's MacBook Air, November 2026: Pocket XR 0.5.1 and 0.5.2 never found it, as the name has no
    /// "XREAL"). "Air 2", "Air 2 Pro" and "Air 2 Ultra" are assumed from the model names; untested.
    public static func isAirScreenName(_ name: String) -> Bool {
        let n = name.uppercased().trimmingCharacters(in: .whitespaces)
        return ["AIR", "AIR 2", "AIR 2 PRO", "AIR 2 ULTRA"].contains(n)
    }

    /// Whether a screen is the glasses' display: a maker's name ([isGlassesScreenName]), the plugged-in glasses' USB
    /// product name ([isUsbNameScreen]), or an Air-family name ([isAirScreenName]) while Air-family glasses are on USB,
    /// so a monitor that happens to be called "Air" is not taken for them otherwise. Never the Mac's built-in screen,
    /// and never one of Pocket XR's own floating screens.
    public static func isGlassesScreen(name: String, builtIn: Bool, airOnUsb: Bool, usbName: String = "") -> Bool {
        if builtIn || name.hasPrefix("Pocket XR") { return false }
        return isGlassesScreenName(name) || isUsbNameScreen(name, usbName: usbName) || (airOnUsb && isAirScreenName(name))
    }

    /// The USB product name of the device [glasses] was found from, among [devices]; "" when there is none.
    public static func usbName(of glasses: Glasses?, in devices: [UsbDeviceInfo]) -> String {
        guard let g = glasses else { return "" }
        return devices.first { $0.vendor == g.vendor && $0.product == g.product }?.name ?? ""
    }
}
