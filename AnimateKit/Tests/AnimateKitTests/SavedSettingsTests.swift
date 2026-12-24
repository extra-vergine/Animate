import Foundation
import XCTest
@testable import AnimateKit

final class SavedSettingsTests: XCTestCase {
    private func decode(_ json: String) throws -> ExportSettings {
        try JSONDecoder().decode(ExportSettings.self, from: Data(json.utf8))
    }

    func testEverySettingSurvivesSavingAndReading() throws {
        var s = ExportSettings()
        s.duration = 24
        s.frameRate = 60
        s.motionPath = .spiralRise
        s.format = .h264HD
        s.musicURL = URL(fileURLWithPath: "/Music/Été & Co.m4a")
        s.musicFadeOut = 3
        s.background = RGBColor(red: 0.1, green: 0.2, blue: 0.3)
        s.transparentBackground = true
        s.container = .mov
        s.loop = false
        s.showLogo = true
        s.logoURL = URL(fileURLWithPath: "/Logos/Logo.svg")
        s.showCopyright = true
        s.copyrightText = "© Test"
        s.zUp = true

        // A setting added later must be changed here too, or this test would not cover it.
        let standard = Mirror(reflecting: ExportSettings()).children
        for (changed, original) in zip(Mirror(reflecting: s).children, standard) {
            XCTAssertNotEqual("\(changed.value)", "\(original.value)", "\(changed.label ?? "") is not covered")
        }
        XCTAssertEqual(try JSONDecoder().decode(ExportSettings.self, from: JSONEncoder().encode(s)), s)
    }

    func testStandardSettingsSurviveSavingAndReading() throws {
        let s = ExportSettings()
        XCTAssertEqual(try JSONDecoder().decode(ExportSettings.self, from: JSONEncoder().encode(s)), s)
    }

    func testMissingSettingsGetTheirStandardValue() throws {
        var expected = ExportSettings()
        XCTAssertEqual(try decode("{}"), expected)
        expected.duration = 20
        XCTAssertEqual(try decode(#"{"duration": 20}"#), expected)
    }

    func testAnUnknownValueDoesNotLoseTheOthers() throws {
        let s = try decode(#"{"motionPath": "corkscrew", "format": 7, "duration": 20, "loop": false}"#)
        XCTAssertEqual(s.motionPath, .turntable)
        XCTAssertEqual(s.format, .hevc4K)
        XCTAssertEqual(s.duration, 20)
        XCTAssertFalse(s.loop)
    }

    func testValuesOutOfRangeAreCorrected() throws {
        XCTAssertEqual(try decode(#"{"duration": 0}"#).duration, 3)
        XCTAssertEqual(try decode(#"{"duration": 500}"#).duration, 60)
        XCTAssertEqual(try decode(#"{"frameRate": 25}"#).frameRate, 30)
    }
}
