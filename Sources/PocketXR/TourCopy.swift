import PocketXRCore
import SwiftUI

/// The tour's words, in one place. Plain, short, exact; one idea per step. What is untested is said as untested: only
/// the XREAL Aura has been run on a Mac.
enum TourCopy {
    static var windowTitle: String { String(localized: "Tour of Pocket XR", comment: "Tour window title.") }
    static var skip: String { String(localized: "Skip", comment: "Tour: skip the tour.") }
    static var back: String { String(localized: "Back", comment: "Tour: previous step.") }
    static var next: String { String(localized: "Next", comment: "Tour: next step.") }
    static var finish: String { String(localized: "Done", comment: "Tour: finish the tour.") }
    static var stateDone: String { String(localized: "Done", comment: "Tour checklist: done.") }
    static var stateToDo: String { String(localized: "To do", comment: "Tour checklist: to do.") }
    static var stateOptional: String { String(localized: "Optional", comment: "Tour checklist: optional.") }
    static var on: String { String(localized: "On", comment: "Tour: a switch is on.") }
    static var off: String { String(localized: "Off", comment: "Tour: a switch is off.") }

    static func stepOf(_ step: TourStep) -> String {
        String.localizedStringWithFormat(
            String(localized: "Step %1$lld of %2$lld", comment: "Tour: the step number and total."),
            step.number,
            Tour.count
        )
    }

    /// A shortcut's keys as the menu shows them ("⌃⌥R"), from the app's one list.
    static func keys(_ id: String) -> String {
        Shortcut.all.first(where: { $0.id == id })?.keys ?? ""
    }

    static func title(_ step: TourStep, ready: Bool) -> String {
        switch step {
        case .welcome: return String(localized: "Your Mac, all around you", comment: "Tour step title.")
        case .setup: return String(localized: "Get set up", comment: "Tour step title.")
        case .screens: return String(localized: "Your screens are real displays", comment: "Tour step title.")
        case .look: return String(localized: "Look around", comment: "Tour step title.")
        case .arrange: return String(localized: "Make the Space yours", comment: "Tour step title.")
        case .depth: return String(localized: "3D and Steady mode", comment: "Tour step title.")
        case .menu: return String(localized: "Always in your menu bar", comment: "Tour step title.")
        case .done:
            return ready
                ? String(localized: "You're set", comment: "Tour step title when everything is ready.")
                : String(localized: "Almost there", comment: "Tour step title when something is still to do.")
        }
    }

    /// What each picture shows, for VoiceOver.
    static func picture(_ step: TourStep, connected: Bool, ready: Bool) -> String {
        switch step {
        case .welcome:
            return String(localized: "Picture: glass screens floating in an arc above a small Mac, the middle one lit.", comment: "Tour picture description for VoiceOver.")
        case .setup:
            return connected
                ? String(localized: "Picture: a Mac joined to glasses by a cable, with light running along it.", comment: "Tour picture description for VoiceOver.")
                : String(localized: "Picture: a Mac and glasses, the cable not plugged in yet.", comment: "Tour picture description for VoiceOver.")
        case .screens:
            return String(localized: "Picture: the pointer leaves the right edge of the Mac's screen and is on the first floating screen. Then it carries a window across.", comment: "Tour picture description for VoiceOver.")
        case .look:
            return String(localized: "Picture: the view turns away and the screens slide out of sight. A press on Control, Option and R brings them back in front.", comment: "Tour picture description for VoiceOver.")
        case .arrange:
            return String(localized: "Picture: your screens seen from behind your seat. They grow, come nearer and curve as the controls change.", comment: "Tour picture description for VoiceOver.")
        case .depth:
            return String(localized: "Picture: two pictures, one for each eye, come together into screens at depth. Then the screens line up in a row that holds still.", comment: "Tour picture description for VoiceOver.")
        case .menu:
            return String(localized: "Picture: the menu opens from the glasses icon in the menu bar. Then the cable is unplugged and the windows glide back onto the Mac's screen.", comment: "Tour picture description for VoiceOver.")
        case .done:
            return ready
                ? String(localized: "Picture: your screens around your Mac, and a tick.", comment: "Tour picture description for VoiceOver.")
                : String(localized: "Picture: your screens around your Mac.", comment: "Tour picture description for VoiceOver.")
        }
    }

    // 1. Welcome
    static var welcomeBody: String { String(localized: "Pocket XR puts your Mac's screens in your glasses, as large screens floating around you. They hold their place as you look around, and your keyboard and trackpad work as always.", comment: "Tour: welcome body.") }
    static var welcomeNote: String { String(localized: "This tour takes about two minutes. Skip it any time: it stays in the menu.", comment: "Tour: welcome note.") }

    // 2. Get set up
    static var setupBody: String { String(localized: "Two things are needed; one is optional.", comment: "Tour: setup introduction.") }
    static var glasses: String { String(localized: "Glasses", comment: "Tour: the glasses checklist row.") }
    static var glassesUnplugged: String { String(localized: "Not plugged in yet. Plug them into a USB-C port that carries video. The tour works without them.", comment: "Tour: glasses are not plugged in.") }
    static func glassesConnected(_ name: String) -> String {
        String.localizedStringWithFormat(String(localized: "Connected: %@.", comment: "Tour: the glasses are connected."), name)
    }
    static func glassesDisplay(_ display: String) -> String {
        String.localizedStringWithFormat(String(localized: "macOS sees their display: %@.", comment: "Tour: the glasses' display as macOS sees it."), display)
    }
    static var glassesNoDisplay: String { String(localized: "macOS does not see their display yet. The port or the cable may not carry video.", comment: "Tour: macOS does not see the glasses' display.") }

    /// What is known for these glasses on a Mac.
    static func support(_ support: Tour.Support, name: String) -> String {
        switch support {
        case .tested:
            return String.localizedStringWithFormat(
                String(localized: "%@: works on a Mac, tested by the Pocket XR project.", comment: "Tour: glasses support."),
                name
            )
        case .sameTrackingUntested:
            return String.localizedStringWithFormat(
                String(localized: "%@: uses the same head tracking as the Aura. Not tried on a Mac yet.", comment: "Tour: glasses support."),
                name
            )
        case .experimentalTracking:
            return String.localizedStringWithFormat(
                String(localized: "%@: screens show. Head tracking is an experimental switch in Settings, untested on a Mac.", comment: "Tour: glasses support."),
                name
            )
        case .screensOnly:
            return String.localizedStringWithFormat(
                String(localized: "%@: screens show, without head tracking.", comment: "Tour: glasses support."),
                name
            )
        }
    }

    static var recording: String { String(localized: "Screen Recording", comment: "Tour: Screen Recording permission.") }
    static var recordingAllowed: String { String(localized: "Allowed.", comment: "Tour: Screen Recording is allowed.") }
    static var recordingNotAllowed: String { String(localized: "Not allowed yet.", comment: "Tour: Screen Recording is not allowed yet.") }
    static var recordingWhy: String { String(localized: "Pocket XR captures its own virtual screens to draw them in your glasses. Nothing leaves your Mac.", comment: "Tour: why Screen Recording is needed.") }
    static var recordingReopen: String { String(localized: "macOS asks you to quit and reopen Pocket XR after you allow it.", comment: "Tour: macOS asks to reopen the app.") }
    static var recordingMonthly: String { String(localized: "macOS 15 and later asks again about once a month.", comment: "Tour: macOS asks again periodically.") }
    static var recordingAllow: String { String(localized: "Allow", comment: "Tour: allow Screen Recording.") }
    static var recordingSettings: String { String(localized: "Open System Settings", comment: "Tour: open System Settings.") }
    static var login: String { String(localized: "Open at login", comment: "Tour: open at login.") }
    static var loginLine: String { String(localized: "Pocket XR starts when you log in to your Mac.", comment: "Tour: what Open at login means.") }

    // 3. Your screens are real displays
    static var screensBody: String { String(localized: "macOS sees one to six extra displays, to the right of your own screen. Full screen and Mission Control work on them as on any display.", comment: "Tour: screens body.") }
    static var screensPointer: String { String(localized: "Move the pointer off the right edge of your Mac's screen. It is now on the first floating screen, and a ring in the glasses shows where it landed.", comment: "Tour: moving the pointer to a floating screen.") }
    static var screensDrag: String { String(localized: "Drag a window onto a floating screen.", comment: "Tour: dragging a window.") }
    static var screensCount: String { String(localized: "Change how many screens you have in Settings. It takes effect when Pocket XR opens again.", comment: "Tour: changing the screen count.") }

    // 4. Look around
    static var lookBody: String { String(localized: "Screens stay where they are as you turn your head.", comment: "Tour: look around body.") }
    static func lookRecentre() -> String {
        String.localizedStringWithFormat(
            String(localized: "Lost them, or sitting somewhere new? Recentre brings them back in front of you: press %@, or pick Recentre in the menu.", comment: "Tour: how to recentre; %@ is the shortcut."),
            keys("recentre")
        )
    }
    static func lookTry() -> String {
        String.localizedStringWithFormat(
            String(localized: "Try it: press %@", comment: "Tour: try the recentre shortcut; %@ is the shortcut."),
            keys("recentre")
        )
    }
    static var recentre: String { String(localized: "Recentre", comment: "Tour: recentre.") }

    // 5. Make the Space yours
    static var arrangeBody: String { String(localized: "Drag a control: the screens in your glasses change as you do.", comment: "Tour: arrange body.") }
    static var arrangeSize: String { String(localized: "Size", comment: "Tour: size control.") }
    static var arrangeDistance: String { String(localized: "Distance", comment: "Tour: distance control.") }
    static var arrangeCurve: String { String(localized: "Curve", comment: "Tour: curve control.") }
    static var arrangeLayout: String { String(localized: "Layout", comment: "Tour: layout control.") }
    static var arrangeNote: String { String(localized: "The keys beside each control do the same from anywhere. Or hold Control and Option: moving the pointer carries the screens, scrolling resizes them.", comment: "Tour: arrange note.") }

    static func layoutName(_ layout: ArrangeLayout) -> String {
        // The same names as the menu and Settings, for the two screens a new install has.
        SpaceLayoutText.title(layout, count: 2)
    }

    static func sizeValue(_ degrees: Double) -> String { SettingsFormat.degrees(degrees) }
    static func distanceValue(_ metres: Double) -> String { SettingsFormat.metres(metres) }
    static func curveValue(_ curve: Double) -> String { SettingsFormat.curve(curve) }

    // 6. 3D and Steady mode
    static var depth3D: String { String(localized: "3D", comment: "Tour: 3D.") }
    static var depth3DLine: String { String(localized: "Each eye gets its own picture, so screens sit at real depth.", comment: "Tour: 3D explanation.") }
    static func depth3DNote() -> String {
        String.localizedStringWithFormat(
            String(localized: "Pocket XR switches the glasses to 3D by itself where they allow it; the Aura does. %@ turns it on and off.", comment: "Tour: 3D note; %@ is the shortcut."),
            keys("depth")
        )
    }
    static var steady: String { String(localized: "Steady mode", comment: "Tour: Steady mode.") }
    static func steadyLine() -> String {
        String.localizedStringWithFormat(
            String(localized: "For reading and working: the glasses hold the picture completely still themselves. %@ turns it on and off.", comment: "Tour: Steady mode note; %@ is the shortcut."),
            keys("steady")
        )
    }
    static var steadyNote: String { String(localized: "Works with the XREAL Aura. The One series has not been tried on a Mac yet.", comment: "Tour: Steady mode support.") }

    // 7. Always in your menu bar
    static var menuBody: String { String(localized: "The control panel on your Mac's screen has everything in one place. Close it and the glasses icon in the menu bar opens it again, and holds Recentre, Settings, this tour and Send logs.", comment: "Tour: menu body.") }
    static var menuOpen: String { String(localized: "Click the glasses icon to open the menu.", comment: "Tour: opening the menu.") }
    static var menuQuit: String { String(localized: "\"Quit and put the glasses back\" returns your glasses to normal.", comment: "Tour: quitting restores the glasses.") }
    static var menuUnplug: String { String(localized: "Unplug the glasses and the floating screens go away by themselves. Your windows come back to your Mac's screen.", comment: "Tour: unplugging the glasses.") }

    // 8. You're set
    static var doneReady: String { String(localized: "Your glasses are connected and your screens are showing. Put your glasses on and look up.", comment: "Tour: setup is complete.") }
    static var doneOpen: String { String(localized: "That's the tour. Here is what is still to do:", comment: "Tour: remaining items introduction.") }
    static var doneToSetup: String { String(localized: "Back to setup", comment: "Tour: go back to setup.") }
    static var doneAgain: String { String(localized: "This tour is always in the menu, and in Settings under Help.", comment: "Tour: where to find the tour again.") }
    static var doneShortcuts: String { String(localized: "Settings lists every shortcut.", comment: "Tour: shortcuts are in Settings.") }

    static func remaining(_ item: Tour.Remaining) -> String {
        switch item {
        case .screenRecording:
            return String(localized: "Allow Screen Recording, so Pocket XR can draw your screens.", comment: "Tour: remaining step.")
        case .plugInGlasses:
            return String(localized: "Plug in your glasses.", comment: "Tour: remaining step.")
        case .screensNotShowing:
            return String(localized: "Your glasses are connected, but the screens are not showing on them yet. The menu says where things stand.", comment: "Tour: remaining step.")
        }
    }
}
