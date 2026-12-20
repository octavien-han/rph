import Foundation
import XCTest
import RPHCore

final class PaceTests: XCTestCase {
    func testCalendarCutoffsAndTrackedTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        calendar.firstWeekday = 2
        let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 6, day: 2)))
        var record = TrackingRecord()
        record.start(at: midnight.addingTimeInterval(-60))
        record.heartbeat(at: midnight.addingTimeInterval(-30), detectedReel: true)
        record.heartbeat(at: midnight, detectedReel: true)
        record.heartbeat(at: midnight.addingTimeInterval(60), detectedReel: true)
        let stats = PaceSummary(record: record, now: midnight.addingTimeInterval(90), calendar: calendar)
        XCTAssertEqual(stats.activeSession?.perHour, 72)
        XCTAssertEqual(stats.rolling.perHour, 18)
        XCTAssertEqual(stats.today.perHour, 80)
        XCTAssertEqual(stats.week.perHour, 80)
        XCTAssertEqual(stats.history.count, 7)
        XCTAssertEqual(stats.history[1].pace.count, 1)
        XCTAssertEqual(stats.history[1].pace.perHour, 60)
    }

    func testExpiredSessionAndRecovery() {
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        var record = TrackingRecord()
        record.start(at: start)
        record.heartbeat(at: start.addingTimeInterval(20), detectedReel: true)
        let restart = start.addingTimeInterval(80)
        XCTAssertNil(record.activeSession(at: restart))
        XCTAssertEqual(PaceSummary(record: record, now: restart).today.seconds, 20)
        record.start(at: restart)
        XCTAssertEqual(record.sessions.first?.ended, start.addingTimeInterval(20))
        XCTAssertNotNil(record.activeSession(at: restart))
        record.stop(at: restart.addingTimeInterval(10))
        XCTAssertNil(record.activeSession(at: restart.addingTimeInterval(12)))
    }

    func testCompactRecordRoundTripAndEightDayRetention() throws {
        var base = TrackingRecord()
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        base.start(at: start)
        base.heartbeat(at: start.addingTimeInterval(0.125), detectedReel: true)
        base.stop(at: start.addingTimeInterval(5))
        let restart = start.addingTimeInterval(8 * 86_400 + 10)
        base.start(at: restart)
        base.heartbeat(at: restart.addingTimeInterval(0.375), detectedReel: true)
        let data = try PropertyListEncoder().encode(base)
        let restored = try PropertyListDecoder().decode(TrackingRecord.self, from: data)
        XCTAssertEqual(restored.reels, [restart.addingTimeInterval(0.375)])
        XCTAssertEqual(restored.sessions.count, 1)
        XCTAssertEqual(restored.sessions.first?.started, restart)
        XCTAssertEqual(restored.sessions.first?.lastSeen, restart.addingTimeInterval(0.375))
    }
}
