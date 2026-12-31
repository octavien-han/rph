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

    func testHistoryAcrossMidnightDaylightSavingTransition() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Sao_Paulo"))
        let previousMidnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2018, month: 11, day: 3)))
        let todayStart = try XCTUnwrap(calendar.date(from: DateComponents(year: 2018, month: 11, day: 4, hour: 1)))
        let now = todayStart.addingTimeInterval(1_800)
        XCTAssertEqual(calendar.startOfDay(for: now), todayStart)
        XCTAssertEqual(calendar.component(.hour, from: todayStart), 1)

        var record = TrackingRecord()
        let started = previousMidnight.addingTimeInterval(900)
        record.start(at: started)
        record.heartbeat(at: previousMidnight.addingTimeInterval(1_800), detectedReel: true)
        record.heartbeat(at: todayStart, detectedReel: true)
        record.stop(at: now)

        let history = PaceSummary(record: record, now: now, calendar: calendar).history
        XCTAssertEqual(history[0].date, todayStart)
        XCTAssertEqual(history[0].pace.count, 1)
        XCTAssertEqual(history[0].pace.seconds, 1_800)
        XCTAssertEqual(history[1].date, previousMidnight)
        XCTAssertEqual(history[1].pace.count, 1)
        XCTAssertEqual(history[1].pace.seconds, todayStart.timeIntervalSince(started))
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

    func testRecentDetectionsOnlyShowsLatestSessionNewestFirst() {
        var record = TrackingRecord()
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        XCTAssertTrue(record.recentDetections().isEmpty)
        record.start(at: start)
        record.heartbeat(at: start.addingTimeInterval(1), detectedReel: true)
        record.stop(at: start.addingTimeInterval(2))

        let next = start.addingTimeInterval(10)
        let times = [1.0, 4.0, 9.0].map { next.addingTimeInterval($0) }
        record.start(at: next)
        XCTAssertTrue(record.recentDetections().isEmpty)
        for time in times { record.heartbeat(at: time, detectedReel: true) }
        let active = record.recentDetections()
        XCTAssertEqual(active.map(\.timestamp), Array(times.reversed()))
        XCTAssertEqual(active.map(\.gap), [5, 3, nil])

        record.stop(at: next.addingTimeInterval(12))
        let last = record.recentDetections(limit: 2)
        XCTAssertEqual(last.map(\.timestamp), Array(times.suffix(2).reversed()))
        XCTAssertEqual(last.map(\.gap), [5, 3])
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
