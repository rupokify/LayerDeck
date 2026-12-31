import XCTest
@testable import LayerDeckKit

final class FormatTests: XCTestCase {
    func testDuration() {
        XCTAssertEqual(Format.duration(20), "<1m")
        XCTAssertEqual(Format.duration(200), "3m")
        XCTAssertEqual(Format.duration(3454), "58m")
        XCTAssertEqual(Format.duration(4320), "1h 12m")
        XCTAssertEqual(Format.duration(7200), "2h")
        XCTAssertEqual(Format.duration(200_000), "2d 7h")
        XCTAssertEqual(Format.duration(nil), "–")
    }

    func testAddress() {
        XCTAssertEqual(Format.address("192.168.1.20:8080")?.absoluteString, "http://192.168.1.20:8080")
        XCTAssertEqual(Format.address("  http://nas.local:8080/ ")?.absoluteString, "http://nas.local:8080")
        XCTAssertEqual(Format.address("https://layerdeck.example.com/#/p/1")?.absoluteString, "https://layerdeck.example.com")
        XCTAssertEqual(Format.address("http://user:pw@host:1/x?y=1")?.absoluteString, "http://host:1")
        XCTAssertNil(Format.address(""))
        XCTAssertNil(Format.address("ftp://host"))
        XCTAssertNil(Format.address("http://"))
    }

    func testTemperatures() {
        XCTAssertEqual(Format.degrees(218.4), "218°")
        XCTAssertEqual(Format.degrees(nil), "–")
        XCTAssertEqual(Format.grams(984.5), "985 g")
    }

    func testCleanName() {
        XCTAssertEqual(cleanName("Gear_housing_live.gcode.3mf"), "Gear_housing_live")
        XCTAssertEqual(cleanName("plain.gcode"), "plain")
        XCTAssertEqual(cleanName("no_extension"), "no_extension")
    }
}

final class DecodingTests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }

    let printing = """
    {"printers":[{"id":1,"name":"Workshop","address":"127.0.0.1:7131","color":"#FF7A2F","record":false,"status":"printing",
     "connected":true,"error":null,"updated":1798542136.98,"progress":41,"filename":"Gear_housing_live.gcode.3mf",
     "job":{"id":"000000","thumb":".thumbs/m1.png","material":"PETG","layer_height":0.2,"est_grams":38.0,"extruded_grams":15.5,
            "est_time":5800.0,"remaining":3454,"eta":1798545591,"started":1798539721.2},
     "layer":120,"total_layers":290,"nozzle":{"temp":218.4,"target":220.0,"power":0.4},"bed":{"temp":60.0,"target":60.0,"power":0.2},
     "last_print":{"id":"000001","name":"Bag_dispenser_6","start":1798535021.2,"group":"success","grams":53.6,"duration":3100.0,"thumb":".thumbs/m6.png","material":"PETG"},
     "spool":null,"import":{"state":"done","pct":100}},
     {"id":2,"name":"Voron","color":"#C94DAB","status":"idle","connected":true}]}
    """

    func testPrintersDecode() throws {
        let r = try decoder().decode(PrintersReply.self, from: Data(printing.utf8))
        XCTAssertEqual(r.printers.count, 2)
        let p = r.printers[0]
        XCTAssertTrue(p.isPrinting)
        XCTAssertEqual(p.progress, 41)
        XCTAssertEqual(p.totalLayers, 290)
        XCTAssertEqual(p.job?.thumb, ".thumbs/m1.png")
        XCTAssertEqual(p.job?.remaining, 3454)
        XCTAssertEqual(p.nozzle?.target, 220)
        XCTAssertEqual(p.lastPrint?.group, "success")
        XCTAssertNil(p.spool)
        XCTAssertFalse(r.printers[1].isPrinting)       // a printer with almost nothing in its card still decodes
    }

    func testLiveAndSpoolDecode() throws {
        let json = """
        {"state":"printing","progress":0.41,"chamber":{"temp":34.0,"target":0.0},"speed_mms":50.0,
         "spool":{"id":1,"name":"Polymaker","material":"PETG","color_name":"Orange","color_hex":"#F2711C","net_g":1000.0,
                  "left_g":984.5,"pct":0.9845,"tone":"ok","need_g":22.5,"short_g":0.0,"printer":{"id":1,"name":"Workshop"}}}
        """
        let l = try decoder().decode(Live.self, from: Data(json.utf8))
        XCTAssertEqual(l.chamber?.temp, 34)
        XCTAssertEqual(l.spool?.leftG, 984.5)
        XCTAssertEqual(l.spool?.title, "Polymaker PETG Orange")
    }

    func testSpoolTitleSkipsAColourCode() {
        let s = SpoolBrief(name: "Qidi Translucent Clear", material: "PETG", colorName: "#E0E0E0")
        XCTAssertEqual(s.title, "Qidi Translucent Clear PETG")
    }
}

final class PhaseTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
        return try d.decode(T.self, from: Data(json.utf8))
    }

    func testLiveWithPhaseStepsAndExtras() throws {
        let live = try decode(Live.self, """
        {"state":"printing","phase":{"main":"print_start","sub":"z_tilt_adjust","step":7,"main_label":"Preparing to print",
         "sub_label":"Leveling the bed (Z tilt)","busy":true,"preparing":true,"text":"Leveling the bed (Z tilt)","known":true},
         "sequence":{"title":"Preparing to print","finished":false,"steps":[{"label":"Homing","step":1,"state":"done"},{"label":"Leveling the bed (Z tilt)","step":7,"state":"active"}]},
         "status":{"klippy":{"state":"ready","message":"Printer is ready"},"filament":[{"name":"fs","detected":true,"enabled":true}],
         "ai":{"foreign_object":{"enabled":true,"sensitivity":"Medium"},"spaghetti":{"enabled":false,"sensitivity":"Medium"},"error":"","count":0},
         "leveling":{"z_tilt_applied":false,"mesh_profile":"kamp"},"fans":[{"name":"cooling fan","speed":0.6}],"lights":[{"name":"caselight","on":true}]}}
        """)
        XCTAssertEqual(live.phase?.line, "Leveling the bed (Z tilt)")
        XCTAssertTrue(live.phase?.isPreparing ?? false)
        XCTAssertEqual(live.sequence?.steps.map(\.isDone), [true, false])
        XCTAssertEqual(live.status?.ai?.foreignObject?.enabled, true)
        XCTAssertEqual(live.status?.leveling?.zTiltApplied, false)
        XCTAssertEqual(live.status?.lights?.first?.on, true)
    }

    func testPrinterWithoutPhaseStillDecodes() throws {
        let p = try decode(Printer.self, #"{"id":1,"name":"Plain","status":"idle"}"#)
        XCTAssertNil(p.phase)
        XCTAssertEqual(PrinterPhase().line, "")
    }

    func testBusyPhaseFallsBackToTheStage() throws {
        let ph = try decode(PrinterPhase.self, #"{"main":"filament_load_6","main_label":"Loading filament","busy":true,"text":"Loading filament"}"#)
        XCTAssertEqual(ph.line, "Loading filament")
        let quiet = try decode(PrinterPhase.self, #"{"main":"ready","main_label":"Ready","busy":false,"text":""}"#)
        XCTAssertEqual(quiet.line, "")
    }

    func testBedMeshGridDecodes() throws {
        let e = try decode(Extras.self, #"{"leveling":{"z_tilt_applied":true,"mesh_profile":"kamp","mesh":[[-0.05,0.0],[0.02,0.09]]}}"#)
        XCTAssertEqual(e.leveling?.mesh?.count, 2)
        XCTAssertEqual(meshRange(e.leveling?.mesh ?? []).hi, 0.09, accuracy: 0.0001)
        XCTAssertEqual(meshRange([[0.01, 0.01]]).hi - meshRange([[0.01, 0.01]]).lo, 0.02, accuracy: 0.0001)   // a flat bed still has a range
    }

    func testWhichFansSpin() throws {
        let e = try decode(Extras.self, #"{"fans":[{"name":"chamber circulation fan","speed":1.0},{"name":"hotend fan","speed":0.0},{"name":"board fan","speed":0.35}]}"#)
        let p = try decode(Printer.self, #"{"id":1,"name":"Q","status":"printing"}"#)
        let f = StatusFacts(printer: p, live: nil, extras: e)
        XCTAssertTrue(f.circFan)
        XCTAssertFalse(f.toolFans)          // the toolhead fans are off, and the board fan doesn't count as one
    }
}

final class UpdateCheckTests: XCTestCase {
    func testVersionOrder() {
        XCTAssertTrue(UpdateCheck.isNewer("1.2.5", than: "1.2.4"))
        XCTAssertTrue(UpdateCheck.isNewer("1.2.10", than: "1.2.9"))      // numbers, not text
        XCTAssertTrue(UpdateCheck.isNewer("1.3", than: "1.2.9"))
        XCTAssertTrue(UpdateCheck.isNewer("2.0.0", than: "1.9.9"))
        XCTAssertFalse(UpdateCheck.isNewer("1.2.4", than: "1.2.4"))
        XCTAssertFalse(UpdateCheck.isNewer("1.2.4", than: "1.2.4.0"))
        XCTAssertFalse(UpdateCheck.isNewer("1.2.3", than: "1.2.4"))
        XCTAssertTrue(UpdateCheck.isNewer("mac-v1.2.5", than: "v1.2.4"))
    }

    private func releases(_ items: [(String, Bool, Bool, String)]) -> Data {
        let arr = items.map { ["tag_name": $0.0, "draft": $0.1, "prerelease": $0.2, "html_url": $0.3] as [String: Any] }
        return try! JSONSerialization.data(withJSONObject: arr)
    }

    func testNewestIsTheHighestMacRelease() {
        let base = "https://github.com/rupokify/LayerDeck/releases/tag/"
        let data = releases([
            ("v2.9.0", false, false, base + "v2.9.0"),                 // the server, not the Mac app
            ("mac-v1.2.9", false, false, base + "mac-v1.2.9"),
            ("mac-v1.2.10", false, false, base + "mac-v1.2.10"),
            ("mac-v1.3.0", true, false, base + "mac-v1.3.0"),          // a draft
            ("mac-v1.4.0", false, true, base + "mac-v1.4.0"),          // a pre-release
        ])
        let u = UpdateCheck.newest(in: data)
        XCTAssertEqual(u?.version, "1.2.10")
        XCTAssertEqual(u?.url.absoluteString, base + "mac-v1.2.10")
    }

    func testOnlyLinksToThisProjectAreAccepted() {
        let data = releases([("mac-v9.9.9", false, false, "https://evil.example.com/download")])
        XCTAssertNil(UpdateCheck.newest(in: data))
        XCTAssertNil(UpdateCheck.newest(in: Data("not json".utf8)))
        XCTAssertNil(UpdateCheck.newest(in: releases([])))
    }

    func testRetryDelay() {
        XCTAssertEqual(UpdateCheck.delay(failures: 0), 24 * 3600)
        XCTAssertEqual(UpdateCheck.delay(failures: 1), 3600)
        XCTAssertEqual(UpdateCheck.delay(failures: 2), 7200)
        XCTAssertEqual(UpdateCheck.delay(failures: 9), 6 * 3600)
    }
}

final class DetailsPanelTests: XCTestCase {
    func testBoardFanIsLeftOut() {
        let fans = ["Fan", "Hotend fan", "Cooling fan", "Auxiliary fan", "Chamber circulation fan", "Chamber fan", "Board fan"]
            .map { Extras.Fan(name: $0, speed: 0.5) }
        let shown = dialFans(fans).map(\.name)
        XCTAssertEqual(shown.count, 6)
        XCTAssertFalse(shown.contains("Board fan"))
        XCTAssertEqual(dialFans([]).count, 0)
    }
}
