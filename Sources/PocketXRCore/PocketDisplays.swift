import Foundation

/// How macOS should arrange the displays in Pocket mode.
///
/// Outside Pocket mode the Mac's own screen stays the desktop at 0,0 and the floating screens sit to its right, laid
/// out as they look in the glasses (DisplayGrid). In Pocket mode the Mac's own screens are no longer a desktop of their
/// own: they mirror the first floating screen, and the floating screens take the desktop from the origin. The glasses'
/// own display still sits corner to corner with the far end, out of the pointer's way.
public enum PocketDisplays {
    public struct Floating: Equatable, Sendable {
        public var id: UInt32
        public var width: Int
        public var height: Int

        public init(id: UInt32, width: Int, height: Int) {
            self.id = id
            self.width = width
            self.height = height
        }
    }

    public struct Placement: Equatable, Sendable {
        public var id: UInt32
        public var x: Int
        public var y: Int

        public init(id: UInt32, x: Int, y: Int) {
            self.id = id
            self.x = x
            self.y = y
        }
    }

    public struct Offset: Equatable, Sendable {
        public var x: Int
        public var y: Int

        public init(x: Int, y: Int) {
            self.x = x
            self.y = y
        }
    }

    public struct Plan: Equatable, Sendable {
        /// Where each floating screen's display goes, in the order of [Floating] given to [plan].
        public var floating: [Placement]
        /// Where the glasses' own display goes, corner to corner with the far end, nil with no glasses display.
        public var glasses: Offset?
        /// The floating screen the Mac's own screens mirror in Pocket mode (the first one), nil outside Pocket mode
        /// or with no floating screen.
        public var mirrorMaster: UInt32?

        public init(floating: [Placement], glasses: Offset?, mirrorMaster: UInt32?) {
            self.floating = floating
            self.glasses = glasses
            self.mirrorMaster = mirrorMaster
        }
    }

    /// The arrangement of [floating] displays, with [panels] where they sit in the Space and [ownWidth] the width of
    /// the Mac's own screen, in points. In Pocket mode [ownWidth] is ignored: the floating screens start at 0,0.
    public static func plan(floating: [Floating], hasGlasses: Bool, panels: [PanelPlacement], pocket: Bool,
                            ownWidth: Int) -> Plan {
        let sizes = floating.map { (width: $0.width, height: $0.height) }
        let grid = DisplayGrid.origins(panels: panels, sizes: sizes)
        let shift = pocket ? 0 : ownWidth
        var out = [Placement]()
        out.reserveCapacity(floating.count)
        var right = shift
        var bottom = 0
        for (i, f) in floating.enumerated() {
            let p = Placement(id: f.id, x: grid[i].x + shift, y: grid[i].y)
            out.append(p)
            right = max(right, p.x + f.width)
            bottom = max(bottom, p.y + f.height)
        }
        return Plan(floating: out, glasses: hasGlasses ? Offset(x: right, y: bottom) : nil,
                    mirrorMaster: pocket ? floating.first?.id : nil)
    }
}
