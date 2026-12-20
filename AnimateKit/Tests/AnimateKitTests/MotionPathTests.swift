import Foundation
import XCTest
@testable import AnimateKit

final class MotionPathTests: XCTestCase {
    let fov: Float = 30

    func testFramingKeepsTheModelInView() {
        let d = Framing.distance(fieldOfViewDegrees: fov)
        // A unit sphere at distance d spans asin(1/d) = 0.7 × half the field of view.
        XCTAssertEqual(asin(1 / d), radians(fov) / 2 * 0.7, accuracy: 1e-5)
    }

    func testLookAtPointsTheCameraAtTheTarget() {
        let m = Framing.lookAt(position: Vec3(3, 2, 5), target: Vec3(0, 0, 0))
        let forward = -m.back
        XCTAssertEqual(forward.dot(Vec3(-3, -2, -5).normalized), 1, accuracy: 1e-5)
        XCTAssertEqual(m.right.dot(m.up), 0, accuracy: 1e-5)
        XCTAssertEqual(m.right.dot(m.back), 0, accuracy: 1e-5)
        XCTAssertGreaterThan(m.up.y, 0, "the horizon stays level, up is up")
    }

    func testLookAtStraightDownDoesNotBreak() {
        let m = Framing.lookAt(position: Vec3(0, 5, 0), target: .zero)
        XCTAssertEqual(m.right.length, 1, accuracy: 1e-5)
        XCTAssertEqual(m.up.length, 1, accuracy: 1e-5)
    }

    func testEveryPathKeepsItsDistanceAndStaysAboveTheModel() {
        let d = Framing.distance(fieldOfViewDegrees: fov)
        for kind in MotionPathKind.allCases {
            for i in 0...20 {
                let pose = kind.path.pose(at: Double(i) / 20, fieldOfViewDegrees: fov)
                let distance = (pose.position - pose.target).length
                XCTAssertGreaterThan(distance, 0.5 * d, "\(kind) frame \(i) too close")
                XCTAssertLessThan(distance, 1.5 * d, "\(kind) frame \(i) too far")
                XCTAssertGreaterThan(pose.position.y, 0, "\(kind) frame \(i) below the model")
            }
        }
    }

    func testTurntableTurnsOnceAndTheCameraStaysStill() {
        let path = TurntablePath()
        let start = path.pose(at: 0, fieldOfViewDegrees: fov)
        let end = path.pose(at: 1, fieldOfViewDegrees: fov)
        XCTAssertEqual(start.position, end.position)
        XCTAssertEqual(start.modelYaw, 0)
        XCTAssertEqual(end.modelYaw, 2 * .pi, accuracy: 1e-5)
    }

    func testOrbitLoopsAndRises() {
        let path = OrbitPath()
        let start = path.pose(at: 0, fieldOfViewDegrees: fov)
        let mid = path.pose(at: 0.5, fieldOfViewDegrees: fov)
        let end = path.pose(at: 1, fieldOfViewDegrees: fov)
        XCTAssertEqual((start.position - end.position).length, 0, accuracy: 1e-4)
        XCTAssertGreaterThan(mid.position.y, start.position.y)
    }

    func testFlyOverIsEasedAndCrossesTheModel() {
        let path = FlyOverPath()
        let a = path.pose(at: 0, fieldOfViewDegrees: fov).position
        let b = path.pose(at: 0.01, fieldOfViewDegrees: fov).position
        let m1 = path.pose(at: 0.5, fieldOfViewDegrees: fov).position
        let m2 = path.pose(at: 0.51, fieldOfViewDegrees: fov).position
        XCTAssertLessThan((b - a).length, (m2 - m1).length / 10, "starts slowly")
        let end = path.pose(at: 1, fieldOfViewDegrees: fov).position
        XCTAssertLessThan(a.x, 0)
        XCTAssertGreaterThan(end.x, 0)
    }
}

final class ExportSettingsTests: XCTestCase {
    func testDefaultsMatchThePlan() {
        let s = ExportSettings()
        XCTAssertEqual(s.format, .hevc4K)
        XCTAssertEqual(s.frameRate, 30)
        XCTAssertEqual(s.motionPath, .turntable)
        XCTAssertEqual(s.frameCount, 300)
        XCTAssertEqual(s.format.width, 3840)
        XCTAssertEqual(s.format.height, 2160)
    }

    func testTimeRunsFromZeroToOne() {
        var s = ExportSettings()
        s.motionPath = .orbit
        XCTAssertEqual(s.time(ofFrame: 0), 0)
        XCTAssertEqual(s.time(ofFrame: s.frameCount - 1), 1)
    }

    func testTurntableLoopsWithoutARepeatedFrame() {
        let s = ExportSettings()
        XCTAssertEqual(s.time(ofFrame: 0), 0)
        XCTAssertLessThan(s.time(ofFrame: s.frameCount - 1), 1)
        XCTAssertEqual(s.time(ofFrame: s.frameCount), 1)
    }

    func testSettingsRoundTripAsJSON() throws {
        var s = ExportSettings()
        s.duration = 12
        s.frameRate = 60
        s.motionPath = .flyOver
        s.musicURL = URL(fileURLWithPath: "/tmp/track.m4a")
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(ExportSettings.self, from: data), s)
    }

    func testMusicFadeFitsShortClips() {
        XCTAssertEqual(MusicTiming(clipDuration: 10, fade: 1.5), MusicTiming(clipDuration: 10, fade: 1.5))
        XCTAssertEqual(MusicTiming(clipDuration: 10, fade: 1.5).fadeStart, 8.5)
        XCTAssertEqual(MusicTiming(clipDuration: 2, fade: 1.5).fadeDuration, 1)
    }
}
