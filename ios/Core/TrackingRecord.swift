import Foundation

public struct TrackingRecord: Codable {
    public struct Session: Codable {
        public let started: Date
        public var ended: Date?
        public var lastSeen: Date

        public var expiry: Date { lastSeen.addingTimeInterval(45) }
    }

    public struct Detection: Identifiable {
        public let id: Int
        public let timestamp: Date
        public let gap: TimeInterval?
    }

    public private(set) var reels: [Date] = []
    public private(set) var sessions: [Session] = []

    public init() {}

    private enum CodingKeys: String, CodingKey { case timestamps, sessions }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let timestamps = try values.decode(Data.self, forKey: .timestamps)
        guard timestamps.count.isMultiple(of: 8) else {
            throw DecodingError.dataCorruptedError(forKey: .timestamps, in: values, debugDescription: "Incomplete timestamp")
        }
        reels = timestamps.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count, by: 8).map { offset in
                let bits = bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
                return Date(timeIntervalSinceReferenceDate: Double(bitPattern: UInt64(littleEndian: bits)))
            }
        }
        sessions = try values.decode([Session].self, forKey: .sessions)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        var timestamps = Data(capacity: reels.count * 8)
        for reel in reels {
            var bits = reel.timeIntervalSinceReferenceDate.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { timestamps.append(contentsOf: $0) }
        }
        try values.encode(timestamps, forKey: .timestamps)
        try values.encode(sessions, forKey: .sessions)
    }

    public func activeSession(at now: Date) -> Session? {
        guard let session = sessions.last, session.ended == nil, now < session.expiry else { return nil }
        return session
    }

    public func recentDetections(limit: Int = 50) -> [Detection] {
        guard limit > 0, let session = sessions.last else { return [] }
        let first = firstIndex { $0 >= session.started }
        let end = session.ended ?? session.lastSeen
        let last = firstIndex { $0 > end }
        guard first < last else { return [] }
        return (max(first, last - limit)..<last).reversed().map { index in
            Detection(
                id: index,
                timestamp: reels[index],
                gap: index > first ? reels[index].timeIntervalSince(reels[index - 1]) : nil
            )
        }
    }

    public mutating func start(at now: Date) {
        if let last = sessions.last, last.ended == nil {
            stop(at: min(now, last.lastSeen))
        }
        sessions.append(Session(started: now, lastSeen: now))
        prune(at: now)
    }

    public mutating func heartbeat(at now: Date, detectedReel: Bool = false) {
        guard let index = sessions.indices.last, sessions[index].ended == nil else { return }
        sessions[index].lastSeen = now
        if detectedReel {
            if let last = reels.last, last > now {
                reels.insert(now, at: firstIndex { $0 > now })
            } else {
                reels.append(now)
            }
        }
        prune(at: now)
    }

    public mutating func stop(at now: Date) {
        guard let index = sessions.indices.last, sessions[index].ended == nil else { return }
        sessions[index].ended = now
        prune(at: now)
    }

    private mutating func prune(at now: Date) {
        let cutoff = now.addingTimeInterval(-8 * 86_400)
        if let first = reels.first, first < cutoff {
            let kept = firstIndex { $0 >= cutoff }
            reels.removeFirst(kept)
        }
        sessions.removeAll { ($0.ended ?? now) < cutoff }
    }

    fileprivate func count(from start: Date, through end: Date, inclusive: Bool = true) -> Int {
        let first = firstIndex { $0 >= start }
        let last = firstIndex { inclusive ? $0 > end : $0 >= end }
        return max(0, last - first)
    }

    private func firstIndex(where includes: (Date) -> Bool) -> Int {
        var low = 0
        var high = reels.count
        while low < high {
            let mid = low + (high - low) / 2
            if includes(reels[mid]) { high = mid } else { low = mid + 1 }
        }
        return low
    }
}

public struct Pace {
    public let count: Int
    public let seconds: TimeInterval

    public var perHour: Double {
        seconds > 0 ? Double(count) * 3_600 / seconds : 0
    }
}

extension TrackingRecord {
    public func activePace(at now: Date) -> Pace? {
        activeSession(at: now).map {
            Pace(count: count(from: $0.started, through: now), seconds: now.timeIntervalSince($0.started))
        }
    }
}

public struct PaceSummary {
    public struct Day: Identifiable {
        public let date: Date
        public let pace: Pace
        public var id: Date { date }
    }

    public let activeSession: Pace?
    public let rolling: Pace
    public let today: Pace
    public let week: Pace
    public let history: [Day]

    public init(record: TrackingRecord, now: Date, calendar: Calendar = .current) {
        func trackedPace(from start: Date, through end: Date, inclusive: Bool = true) -> Pace {
            let seconds = record.sessions.reduce(0.0) { total, session in
                let stopped = session.ended ?? (now >= session.expiry ? session.lastSeen : now)
                return total + max(0, min(end, stopped).timeIntervalSince(max(start, session.started)))
            }
            return Pace(count: record.count(from: start, through: end, inclusive: inclusive), seconds: seconds)
        }

        activeSession = record.activePace(at: now)
        rolling = Pace(count: record.count(from: now.addingTimeInterval(-600), through: now), seconds: 600)
        let dayStart = calendar.startOfDay(for: now)
        today = trackedPace(from: dayStart, through: now)
        week = trackedPace(from: calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? dayStart, through: now)
        history = (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now),
                  let next = calendar.date(byAdding: .day, value: 1 - offset, to: now) else { return nil }
            let start = calendar.startOfDay(for: day)
            let end = calendar.startOfDay(for: next)
            return Day(date: start, pace: trackedPace(from: start, through: min(now, end), inclusive: offset == 0))
        }
    }
}
