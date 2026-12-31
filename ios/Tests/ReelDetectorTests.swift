import XCTest
import RPHCore

final class ReelDetectorTests: XCTestCase {
    private let frameSize = ReelDetector.width * ReelDetector.height

    func testFullScreenCutAfterSettling() {
        var detector = ReelDetector()
        let dark = [UInt8](repeating: 30, count: frameSize)
        let bright = [UInt8](repeating: 205, count: frameSize)
        XCTAssertFalse(detector.ingest(dark, at: 0))
        XCTAssertFalse(detector.ingest(bright, at: 0.15))
        XCTAssertFalse(detector.ingest(bright, at: 0.30))
        XCTAssertTrue(detector.ingest(bright, at: 0.45))
        XCTAssertFalse(detector.ingest(bright, at: 0.60))
    }

    func testVerticalSwipeCountsOnlyAfterSettling() {
        let width = ReelDetector.width
        let height = ReelDetector.height
        let old = (0..<frameSize).map { UInt8(($0 / width * 23 + $0 % width * 7) % 211) }
        let new = [UInt8](repeating: 235, count: frameSize)
        func swipe(_ shift: Int) -> [UInt8] {
            Array(old[(shift * width)...]) + Array(new[..<(shift * width)])
        }
        var detector = ReelDetector()
        let frames = [old, swipe(8), swipe(16), swipe(24), new, new, new]
        XCTAssertEqual(frames.enumerated().map {
            detector.ingest($0.element, at: Double($0.offset) * 0.15)
        }, [false, false, false, false, false, false, true])
        XCTAssertEqual(swipe(24).count, width * height)
    }

    func testStaticFrameWithChromeChangesAndNoiseDoesNotCount() {
        var detector = ReelDetector()
        let frames = (0..<15).map { index in
            (0..<frameSize).map { pixel -> UInt8 in
                if pixel / ReelDetector.width < 7 || pixel % ReelDetector.width >= 26 {
                    return index.isMultiple(of: 2) ? 0 : 255
                }
                return UInt8(100 + (pixel + index) % 9)
            }
        }
        XCTAssertFalse(frames.enumerated().map {
            detector.ingest($0.element, at: Double($0.offset) * 0.15)
        }.contains(true))
    }

    func testDebounceAndDiscontinuity() {
        var detector = ReelDetector()
        let dark = [UInt8](repeating: 30, count: frameSize)
        let bright = [UInt8](repeating: 205, count: frameSize)
        let frames = [dark, bright, bright, bright, dark, dark, dark]
        XCTAssertEqual(frames.enumerated().map {
            detector.ingest($0.element, at: Double($0.offset) * 0.15)
        }, [false, false, false, true, false, false, false])
        XCTAssertFalse(detector.ingest(bright, at: 3))
        XCTAssertFalse(detector.ingest(bright, at: 3.3))
        XCTAssertFalse(detector.ingest(dark, at: 3.45))
        XCTAssertTrue(detector.ingest(dark, at: 3.75))
    }

    func testTransitionReturningToOriginalContentDoesNotCount() {
        var detector = ReelDetector()
        let dark = [UInt8](repeating: 30, count: frameSize)
        let bright = [UInt8](repeating: 205, count: frameSize)
        XCTAssertEqual([dark, bright, dark, dark, dark].enumerated().map {
            detector.ingest($0.element, at: Double($0.offset) * 0.15)
        }, Array(repeating: false, count: 5))
    }

    func testContinuousFramesCountSuccessiveReelsWithoutResetting() {
        var detector = ReelDetector()
        let levels: [UInt8] = [30, 205, 60, 240]
        var count = 0
        for (reel, level) in levels.enumerated() {
            let frame = [UInt8](repeating: level, count: frameSize)
            for sample in 0..<8 {
                let time = Double(reel * 8 + sample) * 0.15
                if detector.ingest(frame, at: time) { count += 1 }
            }
            XCTAssertEqual(count, reel)
        }
    }

    func testNewReelCanKeepMovingAfterTheTransition() {
        var detector = ReelDetector()
        let levels: [UInt8] = [40, 175, 150, 175, 150, 175, 150]
        XCTAssertEqual(levels.enumerated().map { index, level in
            detector.ingest([UInt8](repeating: level, count: frameSize), at: Double(index) * 0.15)
        }, [false, false, false, false, true, false, false])
    }

    func testLargeCutSupersedesOlderUnsettledMotion() {
        var detector = ReelDetector()
        let levels: [UInt8] = [40, 75, 60, 75, 60, 75, 60, 75, 180, 155, 180, 155, 180]
        XCTAssertEqual(levels.enumerated().compactMap { index, level in
            detector.ingest([UInt8](repeating: level, count: frameSize), at: Double(index) * 0.15)
                ? index : nil
        }, [11])
    }

    func testMovingReelReadyDuringCooldownStillCounts() {
        var detector = ReelDetector()
        let levels: [UInt8] = [30, 220, 220, 220, 65, 40, 65, 40, 40, 40, 40]
        XCTAssertEqual(levels.enumerated().compactMap { index, level in
            detector.ingest([UInt8](repeating: level, count: frameSize), at: Double(index) * 0.15)
                ? index : nil
        }, [3, 10])
    }

    func testSlowVerticalSwipeCountsOnlyOnce() {
        var detector = ReelDetector()
        let old = [UInt8](repeating: 15, count: frameSize)
        let new = [UInt8](repeating: 190, count: frameSize)
        let positions = [0, 0] + Array(stride(from: 4, to: ReelDetector.height, by: 4))
            + Array(repeating: ReelDetector.height, count: 6)
        let counts = positions.enumerated().compactMap { index, shift in
            let rows = shift * ReelDetector.width
            let frame = Array(old.dropFirst(rows)) + Array(new.prefix(rows))
            return detector.ingest(frame, at: Double(index) * 0.15) ? index : nil
        }
        XCTAssertEqual(counts.count, 1)
    }

    func testLateSnapBackToOriginalReelDoesNotCount() {
        var detector = ReelDetector()
        let levels: [UInt8] = [40, 100, 115, 100, 115, 100, 40, 40, 40, 40]
        XCTAssertFalse(levels.enumerated().map { index, level in
            detector.ingest([UInt8](repeating: level, count: frameSize), at: Double(index) * 0.15)
        }.contains(true))
    }

    func testReelCountsAfterVerticalPanOutlastsTransitionTimeout() {
        var detector = ReelDetector()
        let width = ReelDetector.width
        let old = [UInt8](repeating: 20, count: frameSize)
        func pan(_ shift: Int) -> [UInt8] {
            (0..<frameSize).map { ((($0 / width + shift) / 4).isMultiple(of: 2)) ? 170 : 190 }
        }
        let new = pan(0)
        let swipe = [16, 32].map { shift in
            Array(old.dropFirst(shift * width)) + Array(new.prefix(shift * width))
        }
        let panning = (0...10).map { pan($0 * 4) }
        let frames = [old] + swipe + panning + Array(repeating: pan(40), count: 3)
        let counts = frames.enumerated().compactMap { index, frame in
            detector.ingest(frame, at: Double(index) * 0.15) ? index : nil
        }
        XCTAssertEqual(counts, [frames.count - 2])
    }

    func testLongCameraPanDoesNotCountAsANewReel() {
        var detector = ReelDetector()
        let pan = (0...33).map { texturedFrame(offset: $0 * 4) }
        let frames = pan + Array(repeating: pan[33], count: 4)
        XCTAssertFalse(frames.enumerated().contains { index, frame in
            detector.ingest(frame, at: Double(index) * 0.15)
        })
    }

    func testSimilarLookingReelAfterLongPanCountsAgainstLatestFrame() {
        let old = [UInt8](repeating: 20, count: frameSize)
        let next = [UInt8](repeating: 24, count: frameSize)
        for panLength in [17, 33] {
            var detector = ReelDetector()
            let pan = (0..<panLength).map { texturedFrame(offset: $0 * 4) }
            let frames = [old] + pan + Array(repeating: next, count: 4)
            let counts = frames.enumerated().compactMap { index, frame in
                detector.ingest(frame, at: Double(index) * 0.15) ? index : nil
            }
            XCTAssertEqual(counts, [frames.count - 2])
        }
    }

    private func texturedFrame(offset: Int) -> [UInt8] {
        (0..<frameSize).map { pixel in
            var value = UInt32(pixel + offset * ReelDetector.width)
            value = ((value >> 16) ^ value) &* 0x045D9F3B
            value = ((value >> 16) ^ value) &* 0x045D9F3B
            return 145 + UInt8(((value >> 16) ^ value) % 96)
        }
    }
}
