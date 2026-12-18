import Foundation

func pcScreenChecks() {
    // PC helper protocol v2: the shared test vector (pocket-xr's pc-helper/PROTOCOL-V2.md).
    let v2Token = "0123456789abcdef0123456789abcdef"
    check(HelperProtocolV2.tokenId(v2Token) == "3eb1bd439947eb762998e566ccc2e099c791118b2f40579cc4f7da2b5061b7f9", "helper v2: token id")
    check(HelperProtocolV2.sign(token: v2Token, nonce: "00112233445566778899aabbccddeeff", body: "{\"op\":\"status\"}") ==
        "7b5aa916a838a81cbd3415c3357c4dc0a3b964540b6dce70c7ab6ab975b092f8", "helper v2: signature")
    check(HelperProtocolV2.same("ab", "AB") && !HelperProtocolV2.same("ab", "ac") && HelperProtocolV2.nonce().count == 32, "helper v2: compare and nonce")
    // Wake-on-LAN: the MAC as the phone reads it (all zeros is none), and "Wake for network access" from pmset.
    check(WakeInfo.macText([0xA4, 0x83, 0xE7, 0x12, 0x34, 0x56]) == "a4:83:e7:12:34:56", "a MAC address as text")
    check(WakeInfo.macText([0, 0, 0, 0, 0, 0]) == nil && WakeInfo.macText([1, 2, 3]) == nil, "all zeros or short: none")
    // As the Air's own `pmset -g custom` prints it (20 Nov 2026): womp 0 on battery, 1 on the adapter.
    let laptop = "Battery Power:\n Sleep On Power Button 1\n womp                 0\n sleep                1\nAC Power:\n womp                 1\n sleep                1\n"
    check(WakeInfo.networkWake(pmsetCustom: laptop) == .onAdapter, "a laptop: womp under AC Power, not on battery")
    let both = laptop.replacingOccurrences(of: " womp                 0", with: " womp                 1")
    check(WakeInfo.networkWake(pmsetCustom: both) == .on, "a laptop with womp on battery too: on")
    check(WakeInfo.hint(.onAdapter).contains("power adapter"), "the laptop hint says on the adapter")
    let off = laptop.replacingOccurrences(of: "AC Power:\n womp                 1", with: "AC Power:\n womp                 0")
    check(WakeInfo.networkWake(pmsetCustom: off) == .off, "womp 0 on AC: off")
    check(WakeInfo.networkWake(pmsetCustom: "AC Power:\n womp 1\n") == .on, "a desktop: one section")
    check(WakeInfo.networkWake(pmsetCustom: "nothing here") == .unknown, "no womp line: unknown")
    check(WakeInfo.hint(.off).contains("Wake for network access"), "the hint names the setting")
    // Addresses.
    check(PcHostAddress.parse(" 192.168.1.20 ")! == ("192.168.1.20", 47989), "a bare address takes the usual port")
    check(PcHostAddress.parse("192.168.1.20:48989")! == ("192.168.1.20", 48989), "address and port")
    check(PcHostAddress.parse("pc.local:49989")! == ("pc.local", 49989), "a name and port")
    check(PcHostAddress.parse("") == nil && PcHostAddress.parse(":48989") == nil, "no host")
    check(PcHostAddress.parse("pc:0") == nil && PcHostAddress.parse("pc:x") == nil && PcHostAddress.parse("a:1:2") == nil, "bad ports")
    check(PcHost(name: "M", address: "10.0.0.2", port: 47989).moonlightAddress == "10.0.0.2", "the usual port is left out")
    check(PcHostAddress.ports(3) == [47989, 48989, 49989] && PcHostAddress.ports(6).last == 52989, "Apollo ports 1000 apart")

    // Screen 1 as this Mac's own screen (29 Nov 2026).
    check(!SpaceSettings().phoneOwnScreen, "the Mac's own screen is off by default")
    check(HostOwnScreen.uses(index: 1, on: true) && !HostOwnScreen.uses(index: 2, on: true) && !HostOwnScreen.uses(index: 1, on: false),
          "only screen 1 shows the Mac's own screen, and only when turned on")
    let old = try! JSONDecoder().decode(SpaceSettings.self, from: Data("{}".utf8))
    check(!old.phoneOwnScreen, "an older settings file: off")
    var on = SpaceSettings(); on.phoneOwnScreen = true
    let back = try! JSONDecoder().decode(SpaceSettings.self, from: try! JSONEncoder().encode(on))
    check(back.phoneOwnScreen, "kept in the settings file")
    let mbp = HostOwnScreen.content(displayW: 1440, displayH: 900, streamW: 1920, streamH: 1080)
    check(near(mbp.y, 0) && near(mbp.h, 1) && near(mbp.w, 0.9) && near(mbp.x, 0.05), "a 16:10 screen in a 16:9 stream: bars left and right")
    let tall = HostOwnScreen.content(displayW: 1920, displayH: 1080, streamW: 1920, streamH: 1200)
    check(near(tall.x, 0) && near(tall.w, 1) && near(tall.h, 0.9) && near(tall.y, 0.05), "a 16:9 screen in a 16:10 stream: bars above and below")
    let sameShape = HostOwnScreen.content(displayW: 2560, displayH: 1440, streamW: 1920, streamH: 1080)
    check(near(sameShape.x, 0) && near(sameShape.y, 0) && near(sameShape.w, 1) && near(sameShape.h, 1), "the same shape: no bars")
    let none = HostOwnScreen.content(displayW: 0, displayH: 900, streamW: 1920, streamH: 1080)
    check(none.x == 0 && none.y == 0 && none.w == 1 && none.h == 1, "no size: the whole stream")
    let mid = HostOwnScreen.toDisplay(fx: 0.5, fy: 0.5, content: mbp)
    check(near(mid.x, 0.5) && near(mid.y, 0.5), "the middle stays the middle")
    let edge = HostOwnScreen.toDisplay(fx: 0.05, fy: 0, content: mbp)
    check(near(edge.x, 0) && near(edge.y, 0), "the picture's left edge is the screen's")
    let bar = HostOwnScreen.toDisplay(fx: 0.01, fy: 1.2, content: mbp)
    check(near(bar.x, 0) && near(bar.y, 1), "in a bar or past the edge: clamped to the screen")

    // 0.5.15: the phone asks for one of the Mac's own screens per PC screen, external monitors included (#214).
    check(HostOwnScreen.wanted(index: 2, setting: false, asked: "0"), "the phone's Its own: any host")
    check(!HostOwnScreen.wanted(index: 2, setting: false, asked: "1") && !HostOwnScreen.wanted(index: 2, setting: false, asked: nil),
          "a new screen asked, or no flag (plain Moonlight): a new screen")
    check(HostOwnScreen.wanted(index: 1, setting: true, asked: "1"), "the Mac's setting still makes host 1 its own screen")
    let air = HostOwnScreen.Physical(id: 1, builtIn: true, main: false, x: 0, y: 0)
    let hdmi = HostOwnScreen.Physical(id: 7, builtIn: false, main: true, x: 1440, y: 0)
    let usbc = HostOwnScreen.Physical(id: 5, builtIn: false, main: false, x: -1920, y: 0)
    check(HostOwnScreen.ordered([hdmi, usbc, air]) == [1, 7, 5], "built-in first, then the main one, then the rest")
    check(HostOwnScreen.ordered([hdmi, usbc]) == [7, 5], "no built-in (a Mac mini): the main one first")
    let left = HostOwnScreen.Physical(id: 9, builtIn: false, main: false, x: -1920, y: 0)
    let right = HostOwnScreen.Physical(id: 3, builtIn: false, main: false, x: 2560, y: 0)
    check(HostOwnScreen.ordered([right, left, air]) == [1, 9, 3], "the rest left to right")
    check(HostOwnScreen.pick(index: 2, ordered: [1, 7, 5]) == 7 && HostOwnScreen.pick(index: 1, ordered: [1, 7, 5]) == 1, "host N shows the Nth")
    check(HostOwnScreen.pick(index: 3, ordered: [1, 7]) == nil && HostOwnScreen.pick(index: 0, ordered: [1]) == nil, "fewer screens: none, not screen 1 again")
    check(!HostOwnScreen.tooFewText(index: 3, count: 2).contains(":"), "the refusal has no colon")

    // Apps opened from a phone's PC screen go to that screen (29 Nov 2026).
    check(LaunchFollow.follows(sinceInput: 0.4) && LaunchFollow.follows(sinceInput: 8), "an app started just after the phone's click is the phone's")
    check(!LaunchFollow.follows(sinceInput: 8.5) && !LaunchFollow.follows(sinceInput: nil) && !LaunchFollow.follows(sinceInput: -1),
          "long after, never, or a clock oddity: left alone")
    let screen = (x: 1440.0, y: 0.0, w: 1920.0, h: 1080.0)
    let onMain = LaunchFollow.place(window: (x: 100, y: 100, w: 800, h: 600), screen: screen)!
    check(near(onMain.x, 1440 + 560) && near(onMain.y, 240) && near(onMain.w, 800) && near(onMain.h, 600), "a window on the main screen: centred on the PC screen")
    let big = LaunchFollow.place(window: (x: 0, y: 0, w: 2560, h: 1600), screen: screen)!
    check(near(big.w, 1920 * 0.94) && near(big.h, 1080 * 0.94) && near(big.x, 1440 + 1920 * 0.03), "too big: shrunk to fit with a margin")
    check(LaunchFollow.place(window: (x: 1500, y: 50, w: 800, h: 600), screen: screen) == nil, "already on the PC screen: left where it is")
    check(LaunchFollow.place(window: (x: 1200, y: 50, w: 800, h: 600), screen: screen) == nil, "mostly there: left")
    check(LaunchFollow.place(window: (x: 900, y: 50, w: 800, h: 600), screen: screen) != nil, "mostly elsewhere: moved")
    check(LaunchFollow.place(window: (x: 0, y: 0, w: 0, h: 0), screen: screen) == nil, "no size: left")

    // Screens this Mac offers a phone: the hosts to start and stop.
    check(HostOffer.basePorts == [50989, 51989, 52989, 53989, 54989, 55989], "host ports: 50989 and on, 1000 apart, six")
    check(HostOffer.defaultCount == 3 && SpaceSettings().phoneScreens == 3, "three screens offered by default, as before")
    let fresh = HostOffer.plan(running: [], streaming: [], wanted: 3)
    check(fresh.start == [1, 2, 3] && fresh.stop.isEmpty && fresh.waiting.isEmpty, "offer: three hosts start")
    let up = HostOffer.plan(running: [1, 2, 3], streaming: [2], wanted: 6)
    check(up.start == [4, 5, 6] && up.stop.isEmpty, "offer: raised to six, only the new ones start")
    let down = HostOffer.plan(running: [1, 2, 3, 4, 5], streaming: [1, 4], wanted: 2)
    check(down.start.isEmpty && down.stop == [3, 5] && down.waiting == [4], "offer: lowered, an idle host stops, a streaming one waits")
    let after = HostOffer.plan(running: [1, 2, 4], streaming: [1], wanted: 2)
    check(after.stop == [4] && after.waiting.isEmpty, "offer: its stream over, the waiting host stops")
    let same = HostOffer.plan(running: [1, 2, 3], streaming: [], wanted: 3)
    check(same.start.isEmpty && same.stop.isEmpty && same.waiting.isEmpty, "offer: nothing to do")
    check(HostOffer.plan(running: [], streaming: [], wanted: 0).start == [1] && HostOffer.plan(running: [], streaming: [], wanted: 9).start.count == 6,
          "offer: held to 1 to 6")
    check(HostOffer.takesStreams(2, offered: 2) && !HostOffer.takesStreams(3, offered: 2) && !HostOffer.takesStreams(0, offered: 6),
          "offer: a host above the number offered takes no new stream")
    var offerSettings = SpaceSettings()
    offerSettings.phoneScreens = 0
    check(offerSettings.clamped.phoneScreens == 1, "screens for the phone held to at least 1")
    offerSettings.phoneScreens = 8
    check(offerSettings.clamped.phoneScreens == 6, "screens for the phone held to at most 6")
    let oldFile = try? JSONDecoder().decode(SpaceSettings.self, from: Data(#"{"screens": 2}"#.utf8))
    check(oldFile?.phoneScreens == 3, "an older settings file offers three")
    offerSettings.phoneScreens = 5
    let roundTrip = try? JSONDecoder().decode(SpaceSettings.self, from: JSONEncoder().encode(offerSettings))
    check(roundTrip?.phoneScreens == 5, "screens for the phone saved and read back")
    check(PcHost(name: "M", address: "10.0.0.2", port: 48989).moonlightAddress == "10.0.0.2:48989", "another port is given")

    // PCs and their Apollos.
    check(PcScreenPick.pcName("Mike(2)") == "Mike", "mDNS numbering taken off")
    check(PcScreenPick.pcName("MIKE screen 3") == "MIKE", "an instance's own name")
    check(PcScreenPick.pcName("Den") == "Den", "a plain name")
    let mike = [PcHost(name: "Mike(3)", address: "10.0.0.5", port: 49989), PcHost(name: "Mike(2)", address: "10.0.0.5", port: 48989),
                PcHost(name: "Mike", address: "10.0.0.5", port: 47989), PcHost(name: "Den", address: "10.0.0.9", port: 47989),
                PcHost(name: "Mike", address: "10.0.0.5", port: 47989)]
    let pcs = PcScreenPick.byPc(mike)
    check(pcs.count == 2 && pcs[0].name == "Mike" && pcs[1].name == "Den", "grouped by address, named by the main one: \(pcs.map(\.name))")
    check(pcs[0].instances.map(\.port) == [47989, 48989, 49989], "each Apollo once, by port")
    let inst = pcs[0].instances
    check(PcScreenPick.next(of: inst, used: [])?.port == 47989, "the first PC screen takes the main Apollo")
    check(PcScreenPick.next(of: inst, used: ["10.0.0.5"])?.port == 48989, "the second the next one")
    check(PcScreenPick.next(of: inst, used: ["10.0.0.5", "10.0.0.5:48989"])?.port == 49989, "the third the last")
    check(PcScreenPick.next(of: inst, used: ["10.0.0.5", "10.0.0.5:48989", "10.0.0.5:49989"]) == nil, "never two on one Apollo")
    check(PcScreenPick.next(of: inst, used: ["10.0.0.5:48989"])?.port == 47989, "a gap is filled")

    // The PC helper.
    check(PcHelperWire.parseHere("POCKETXR-HERE 1 47610 MIKE-PC\n")! == (47610, "MIKE-PC"), "the helper's answer")
    check(PcHelperWire.parseHere("POCKETXR-HERE 1 47610 Mike's PC")?.name == "Mike's PC", "a name with spaces")
    check(PcHelperWire.parseHere("POCKETXR-HERE 1 x PC") == nil && PcHelperWire.parseHere("HELLO 1 2 3") == nil, "anything else")
    let line = PcHelperWire.request([("op", "apollo-pin"), ("token", "t\"1"), ("pin", "0042"), ("port", 48989)])
    check(line == #"{"op":"apollo-pin","token":"t\"1","pin":"0042","port":48989}"#, "a request line: \(line)")
    let withVirtual = PcHelperWire.request([("port", 48989), ("virtual", true)])
    check(withVirtual == #"{"port":48989,"virtual":true}"#, "a Bool is true, not 1: \(withVirtual)")
    let parsed = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
    check(parsed?["token"] as? String == "t\"1" && parsed?["port"] as? Int == 48989, "it is JSON")

    // Moonlight.
    var g = SystemRandomNumberGenerator()
    let pins = (0..<200).map { _ in MoonlightCommand.pin(using: &g) }
    check(pins.allSatisfy { $0.count == 4 && $0.allSatisfy(\.isNumber) }, "PINs are four digits")
    let h = PcHost(name: "Mike", address: "10.0.0.5", port: 48989)
    check(MoonlightCommand.pair(h, pin: "0042") == ["pair", "10.0.0.5:48989", "--pin", "0042"], "pair")
    let s = MoonlightCommand.stream(h, app: "Virtual Display", width: 1920, height: 1080, fps: 60)
    check(Array(s.prefix(3)) == ["stream", "10.0.0.5:48989", "Virtual Display"], "stream: host, then the app")
    check(s.contains("1920x1080") && s.contains("borderless") && s.contains("--absolute-mouse"), "stream options: \(s)")
    let csv = "Name, ID, HDR Support\n\"Virtual Display\", 123, false\nDesktop, 1, false\nSteam Big Picture, 2, false\n"
    check(MoonlightCommand.appNames(fromList: csv) == ["Virtual Display", "Desktop", "Steam Big Picture"], "apps from a list")
    check(MoonlightCommand.app(fromList: csv) == "Virtual Display", "Apollo's virtual display first")
    check(MoonlightCommand.app(fromList: "Desktop,1\nSteam Big Picture,2") == "Desktop", "then Desktop")
    check(MoonlightCommand.app(fromList: "Steam Big Picture,2") == "Steam Big Picture", "then the first")
    check(MoonlightCommand.app(fromList: "Computer 10.0.0.5 has not been paired. Please open Moonlight to pair before streaming.") == nil, "a message is no app")
}
