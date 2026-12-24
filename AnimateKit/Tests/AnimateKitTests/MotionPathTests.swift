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

    func testSinglePassRunsTheWholePath() {
        var s = ExportSettings()
        s.loop = false
        for kind in MotionPathKind.allCases {
            s.motionPath = kind
            XCTAssertEqual(s.pathTime(ofFrame: 0), 0, "\(kind)")
            XCTAssertEqual(s.pathTime(ofFrame: s.frameCount - 1), 1, accuracy: 1e-12, "\(kind)")
        }
    }

    func testCyclicLoopRepeatsWithoutARepeatedFrame() {
        let s = ExportSettings()
        XCTAssertTrue(s.loop)
        XCTAssertEqual(s.pathTime(ofFrame: 0), 0)
        XCTAssertLessThan(s.pathTime(ofFrame: s.frameCount - 1), 1)
        XCTAssertEqual(s.pathTime(ofFrame: s.frameCount), 1)
    }

    func testCyclicSinglePassIsEased() {
        var s = ExportSettings()
        s.loop = false
        XCTAssertLessThan(s.pathTime(ofFrame: 1), s.clipFraction(ofFrame: 1) / 2, "starts slowly")
    }

    func testNonCyclicLoopGoesThereAndBack() {
        var s = ExportSettings()
        s.motionPath = .flyOver
        XCTAssertEqual(s.pathTime(atClipFraction: 0), 0)
        XCTAssertEqual(s.pathTime(atClipFraction: 0.5), 1)
        XCTAssertEqual(s.pathTime(atClipFraction: 0.25), s.pathTime(atClipFraction: 0.75), accuracy: 1e-12)
        // The last frame is close to the start, so frame 0 follows smoothly.
        XCTAssertLessThan(s.pathTime(ofFrame: s.frameCount - 1), 0.01)
    }

    func testCyclicPathsEndWhereTheyStart() {
        for kind in MotionPathKind.allCases where kind.isCyclic {
            let a = kind.path.pose(at: 0, fieldOfViewDegrees: 30)
            let b = kind.path.pose(at: 1, fieldOfViewDegrees: 30)
            XCTAssertEqual((a.position - b.position).length, 0, accuracy: 1e-4, "\(kind)")
            XCTAssertEqual(sin(a.modelYaw), sin(b.modelYaw), accuracy: 1e-4, "\(kind)")
        }
    }

    func testNonCyclicPathsMove() {
        for kind in MotionPathKind.allCases where !kind.isCyclic {
            let a = kind.path.pose(at: 0, fieldOfViewDegrees: 30)
            let b = kind.path.pose(at: 1, fieldOfViewDegrees: 30)
            XCTAssertGreaterThan((a.position - b.position).length, 0.5, "\(kind)")
        }
    }

    func testTopDownTiltStartsAbove() {
        let start = TopDownTiltPath().pose(at: 0, fieldOfViewDegrees: 30)
        XCTAssertGreaterThan(start.position.y, 0.99 * start.position.length)
    }

    func testSettingsRoundTripAsJSON() throws {
        var s = ExportSettings()
        s.duration = 12
        s.frameRate = 60
        s.motionPath = .heroReveal
        s.loop = false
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

final class OverlayTests: XCTestCase {
    func testOverlayNeedsSwitchAndContent() {
        var s = ExportSettings()
        XCTAssertFalse(s.hasOverlay)
        s.showLogo = true
        XCTAssertFalse(s.hasOverlay, "no logo file chosen yet")
        s.logoURL = URL(fileURLWithPath: "/tmp/logo.png")
        XCTAssertTrue(s.logoIsShown)
        s.showLogo = false
        s.showCopyright = true
        s.copyrightText = "  "
        XCTAssertFalse(s.hasOverlay, "blank copyright text")
        s.copyrightText = "© 2026 Capricorn Labs"
        XCTAssertTrue(s.copyrightIsShown)
    }

    func testLogoSitsInTheLowerRightAndScalesWithTheFrame() {
        let big = OverlayLayout.logoBox(frameWidth: 3840, frameHeight: 2160, logoAspect: 2)
        let small = OverlayLayout.logoBox(frameWidth: 1920, frameHeight: 1080, logoAspect: 2)
        XCTAssertEqual(big.width, small.width * 2, accuracy: 1e-9)
        XCTAssertEqual(big.width / big.height, 2, accuracy: 1e-9)
        XCTAssertEqual(big.x + big.width, 3840 - 2160 * OverlayLayout.marginFraction, accuracy: 1e-9)
        XCTAssertEqual(big.y, 2160 * OverlayLayout.marginFraction, accuracy: 1e-9)
    }

    func testVeryWideLogoIsLimited() {
        let box = OverlayLayout.logoBox(frameWidth: 1920, frameHeight: 1080, logoAspect: 20)
        XCTAssertEqual(box.width, 1920 * OverlayLayout.logoMaxWidthFraction, accuracy: 1e-9)
        XCTAssertEqual(box.width / box.height, 20, accuracy: 1e-9)
    }
}

final class ContainerTests: XCTestCase {
    func testDefaultIsAnOpaqueMP4() {
        let s = ExportSettings()
        XCTAssertFalse(s.isTransparent)
        XCTAssertEqual(s.effectiveContainer, .mp4)
    }

    func testBitRates() {
        XCTAssertEqual(OutputFormat.hevc4K.bitRate(frameRate: 30), 45_000_000)
        XCTAssertEqual(OutputFormat.hevc4K.bitRate(frameRate: 60), 67_500_000)
        XCTAssertEqual(OutputFormat.h264HD.bitRate(frameRate: 30), 14_000_000)
        XCTAssertEqual(OutputFormat.h264HD.bitRate(frameRate: 60), 21_000_000)
        // 1080p HEVC aims for half the size of 1080p H.264.
        XCTAssertEqual(OutputFormat.hevc1080p.bitRate(frameRate: 30), 7_000_000)
        XCTAssertEqual(OutputFormat.hevc1080p.bitRate(frameRate: 60), 10_500_000)
    }

    func testTransparentHEVCAlwaysGoesIntoAMov() {
        var s = ExportSettings()
        s.container = .mp4
        s.transparentBackground = true
        XCTAssertTrue(s.isTransparent)
        XCTAssertEqual(s.effectiveContainer, .mov)
        s.format = .hevc1080p
        XCTAssertEqual(s.effectiveContainer, .mov)
    }

    func testH264IsNeverTransparent() {
        var s = ExportSettings()
        s.transparentBackground = true
        s.format = .h264HD
        XCTAssertFalse(s.canBeTransparent)
        XCTAssertFalse(s.isTransparent)
        XCTAssertEqual(s.effectiveContainer, .mp4)
        s.container = .mov
        XCTAssertEqual(s.effectiveContainer, .mov)
    }
}
