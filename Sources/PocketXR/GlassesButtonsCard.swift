import PocketXRCore
import SwiftUI

/// Settings, Glasses: the XBX's own buttons once Pocket XR has them (GlassesButtons). A drawing of the glasses' right
/// arm shows where each button is and lights the one held; under it, what each does now.
struct GlassesButtonsCard: View {
    let shown: GlassesButtonsShown
    let hidTracking: Bool

    var body: some View {
        SettingsCard(String(localized: "The glasses' buttons", comment: "Settings > Glasses: card about the XBX's own buttons, taken by Pocket XR.")) {
            SettingsRow(String(localized: "Buttons on the glasses", comment: "Settings > Glasses > The glasses' buttons: status row."), note: statusNote) {
                SettingsChip(shown.taken ? String(localized: "Pocket XR has them", comment: "Settings > Glasses > The glasses' buttons: status chip, the buttons are taken.") : String(localized: "Not taken yet", comment: "Settings > Glasses > The glasses' buttons: status chip, the buttons are not taken yet."), lit: shown.taken)
            }
            SettingsDivider()
            GlassesArmPicture(held: shown.held, flash: shown.last?.button, presses: shown.presses)
                .frame(height: 132)
                .padding(.horizontal, SettingsMetrics.inset)
                .padding(.vertical, 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(armLabel)
            SettingsDivider()
            jobRow(.x, String(localized: "Tap: recentre. Hold about a second with your head level: set level.", comment: "Settings > Glasses > The glasses' buttons: what the X button does."))
            SettingsDivider()
            jobRow(.up, String(localized: "Brighter: Pocket XR's picture, a step at a time.", comment: "Settings > Glasses > The glasses' buttons: what the + button does."))
            SettingsDivider()
            jobRow(.down, String(localized: "Dimmer: Pocket XR's picture, a step at a time.", comment: "Settings > Glasses > The glasses' buttons: what the − button does."))
            if let last = shown.last {
                SettingsDivider()
                SettingsRow(String(localized: "Last press", comment: "Settings > Glasses > The glasses' buttons: the last button press row."), note: Self.pressWords(last))
            }
        }
    }

    /// The last press in words: "X tapped: recentre".
    private static func pressWords(_ p: GlassesPress) -> String {
        let job: String
        switch p.job {
        case .recentre: job = String(localized: "recentre", comment: "Settings > Glasses > The glasses' buttons: job of a press.")
        case .level: job = String(localized: "set level", comment: "Settings > Glasses > The glasses' buttons: job of a press.")
        case .brighter: job = String(localized: "brighter", comment: "Settings > Glasses > The glasses' buttons: job of a press.")
        case .dimmer: job = String(localized: "dimmer", comment: "Settings > Glasses > The glasses' buttons: job of a press.")
        }
        return String(format: p.long ? String(localized: "%1$@ held: %2$@", comment: "Settings > Glasses > The glasses' buttons: last press, a hold; %1$@ the button, %2$@ what it did.") : String(localized: "%1$@ tapped: %2$@", comment: "Settings > Glasses > The glasses' buttons: last press, a tap; %1$@ the button, %2$@ what it did."), p.button.title, job)
    }

    private var statusNote: String {
        if !hidTracking {
            return String(localized: "Read with Head tracking (USB HID), under Experimental.", comment: "Settings > Glasses > The glasses' buttons: the buttons need the USB HID switch.")
        }
        if shown.taken {
            return String(localized: "Every press comes here until the glasses are unplugged.", comment: "Settings > Glasses > The glasses' buttons: the buttons are taken.")
        }
        return String(localized: "Taken as head tracking starts, until the glasses are unplugged.", comment: "Settings > Glasses > The glasses' buttons: the buttons are not taken yet.")
    }

    private var armLabel: String {
        let held = GlassesButton.allCases.filter { shown.held.contains($0) }.map(\.title)
        let arm = String(localized: "The glasses' right arm: the X button near the hinge, + and − behind it on the lower edge.", comment: "Settings > Glasses > The glasses' buttons: accessibility description of the drawing.")
        return held.isEmpty ? arm : arm + " " + String(format: String(localized: "Held now: %@.", comment: "Settings > Glasses > The glasses' buttons: accessibility, the buttons held now; %@ is their names."), held.joined(separator: ", "))
    }

    private func jobRow(_ b: GlassesButton, _ what: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            GlassesKeyCap(button: b, lit: shown.held.contains(b))
            Text(what)
                .font(Font.lookLine)
                .foregroundColor(Color.lookInk)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if shown.held.contains(b) { SettingsChip(String(localized: "Held", comment: "Settings > Glasses > The glasses' buttons: chip on a button held now."), lit: true) }
        }
        .padding(.horizontal, SettingsMetrics.inset)
        .padding(.vertical, 8)
        .frame(minHeight: SettingsMetrics.row)
    }
}

/// A button's name in a small key, lit while it is held.
struct GlassesKeyCap: View {
    let button: GlassesButton
    let lit: Bool

    var body: some View {
        Text(button.title)
            .font(Font.system(size: 13, weight: .semibold))
            .foregroundColor(lit ? Color.lookPage : Color.lookInk)
            .frame(width: 28, height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(lit ? Color.lookAccent : Color.lookPad))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(lit ? Color.lookAccent : Color.lookRim, lineWidth: 1))
    }
}

/// The glasses' right arm from the outside, the front on the left: the edge of the frame, the hinge, the arm and the
/// piece that bends behind the ear. The buttons sit where an XREAL Air–style arm has them, roughly: X on the side near
/// the hinge, + and − a rocker on the lower edge behind it. Drawn to explain, not to measure.
struct GlassesArmPicture: View {
    let held: Set<GlassesButton>
    /// The button of the last press: it glows for a moment each time [presses] goes up.
    let flash: GlassesButton?
    let presses: Int
    @State private var glow: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Where things are, as fractions of the picture's width and height.
    private static let armBottom = 0.56
    /// The arm's own colour: white at low opacity reads on the dark card.
    private static let body = Color.white
    private static let xAt = CGPoint(x: 0.25, y: 0.45)
    private static let plusAt = 0.44, minusAt = 0.53

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                GlassesArmShape()
                    .fill(LinearGradient(colors: [Self.body.opacity(0.16), Self.body.opacity(0.07)], startPoint: .top, endPoint: .bottom))
                GlassesArmShape()
                    .stroke(Self.body.opacity(0.4), lineWidth: 1.2)
                // The front: the edge of the frame round the lens.
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Self.body.opacity(0.12))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Self.body.opacity(0.4), lineWidth: 1.2))
                    .frame(width: w * 0.06, height: h * 0.78)
                    .position(x: w * 0.05, y: h * 0.45)
                // The hinge.
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Self.body.opacity(0.35))
                    .frame(width: w * 0.035, height: h * 0.16)
                    .position(x: w * 0.1, y: h * 0.45)
                Text(String(localized: "FRONT", comment: "Settings > Glasses > The glasses' buttons: drawing label, the front of the glasses."))
                    .font(Font.system(size: 9, weight: .medium))
                    .foregroundColor(Color.lookInk3)
                    .position(x: w * 0.05, y: h * 0.94)
                Text(String(localized: "EAR", comment: "Settings > Glasses > The glasses' buttons: drawing label, the end of the arm behind the ear."))
                    .font(Font.system(size: 9, weight: .medium))
                    .foregroundColor(Color.lookInk3)
                    .position(x: w * 0.93, y: h * 0.94)

                // X: a round button on the side of the arm.
                button(.x, size: CGSize(width: h * 0.17, height: h * 0.17), round: true)
                    .position(x: w * Self.xAt.x, y: h * Self.xAt.y)
                tag(.x).position(x: w * Self.xAt.x, y: h * 0.14)
                leader(from: CGPoint(x: w * Self.xAt.x, y: h * 0.21), to: CGPoint(x: w * Self.xAt.x, y: h * 0.36))

                // + and −: a rocker along the lower edge.
                button(.up, size: CGSize(width: w * 0.085, height: h * 0.075), round: false)
                    .position(x: w * Self.plusAt, y: h * Self.armBottom + h * 0.03)
                button(.down, size: CGSize(width: w * 0.085, height: h * 0.075), round: false)
                    .position(x: w * Self.minusAt, y: h * Self.armBottom + h * 0.03)
                tag(.up).position(x: w * Self.plusAt, y: h * 0.84)
                tag(.down).position(x: w * Self.minusAt, y: h * 0.84)
                leader(from: CGPoint(x: w * Self.plusAt, y: h * 0.63), to: CGPoint(x: w * Self.plusAt, y: h * 0.77))
                leader(from: CGPoint(x: w * Self.minusAt, y: h * 0.63), to: CGPoint(x: w * Self.minusAt, y: h * 0.77))
            }
        }
        .onChange(of: presses) { _, _ in
            guard !reduceMotion else { return }
            glow = 1
            withAnimation(.easeOut(duration: 0.6)) { glow = 0 }
        }
    }

    private func isLit(_ b: GlassesButton) -> Bool { held.contains(b) }

    private func button(_ b: GlassesButton, size: CGSize, round: Bool) -> some View {
        let lit = isLit(b)
        let flashing = flash == b ? glow : 0
        let shape = RoundedRectangle(cornerRadius: round ? size.height / 2 : 3, style: .continuous)
        return shape
            .fill(lit ? Color.lookAccent : Self.body.opacity(0.32))
            .overlay(shape.strokeBorder(lit ? Color.lookAccent : Self.body.opacity(0.55), lineWidth: 1))
            .overlay(shape.fill(Color.lookAccent.opacity(flashing)))
            .shadow(color: Color.lookAccent.opacity(lit ? 0.7 : flashing * 0.7), radius: lit || flashing > 0 ? 8 : 0)
            .frame(width: size.width, height: size.height)
    }

    private func tag(_ b: GlassesButton) -> some View {
        GlassesKeyCap(button: b, lit: isLit(b))
    }

    private func leader(from a: CGPoint, to b: CGPoint) -> some View {
        Path { p in
            p.move(to: a)
            p.addLine(to: b)
        }
        .stroke(Color.lookInk3, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
    }
}

/// The arm's outline: straight from the hinge, then bending down behind the ear and ending in a rounded tip.
struct GlassesArmShape: Shape {
    func path(in r: CGRect) -> Path {
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var p = Path()
        p.move(to: pt(0.09, 0.36))
        p.addLine(to: pt(0.76, 0.34))
        // Over the ear and down.
        p.addCurve(to: pt(0.95, 0.66), control1: pt(0.86, 0.33), control2: pt(0.93, 0.44))
        p.addQuadCurve(to: pt(0.92, 0.76), control: pt(0.97, 0.76))
        p.addCurve(to: pt(0.76, 0.56), control1: pt(0.89, 0.62), control2: pt(0.84, 0.56))
        p.addLine(to: pt(0.09, 0.55))
        p.closeSubpath()
        return p
    }
}
