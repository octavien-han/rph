public struct ReelDetector {
    public static let width = 32
    public static let height = 64

    private struct Transition {
        let baseline: [UInt8]
        let started: Double
        var settledSince: Double
        var separatedSince: Double
        var hasVerticalMotion: Bool
        var lastVerticalMotion = -Double.infinity
        var waitingForCooldown = false
    }

    private var previous: [UInt8]?
    private var previousTime: Double?
    private var transition: Transition?
    private var ignoringPan = false
    private var lastCount = -Double.infinity

    public init() {}

    public mutating func resetFrames() {
        previous = nil
        previousTime = nil
        transition = nil
        ignoringPan = false
    }

    public mutating func ingest(_ frame: [UInt8], at time: Double) -> Bool {
        guard frame.count == Self.width * Self.height, time.isFinite else { return false }
        if let previousTime, time <= previousTime || time - previousTime > 1 {
            resetFrames()
            lastCount = -Double.infinity
        }
        defer {
            previous = frame
            previousTime = time
        }
        guard let previous else { return false }
        let change = difference(previous, frame, shift: 0)
        let verticalMotion = change > 12 && [-16, -12, -8, -4, 4, 8, 12, 16].contains { shift in
            let shifted = difference(previous, frame, shift: shift)
            return shifted < 16 && shifted < change * 0.55
        }

        if ignoringPan {
            if verticalMotion { return false }
            ignoringPan = false
        }
        if var candidate = transition {
            let age = time - candidate.started
            if age > 2.5 {
                transition = nil
                ignoringPan = verticalMotion
                return false
            }
            let strongSeparation: Double = 65
            let separation = difference(candidate.baseline, frame, shift: 0)
            candidate.hasVerticalMotion = candidate.hasVerticalMotion || verticalMotion
            let threshold: Double = candidate.hasVerticalMotion ? 16 : 23
            if verticalMotion && separation >= threshold { candidate.lastVerticalMotion = time }
            let expired = age > 1.6 && (separation < threshold || time - candidate.lastVerticalMotion > 0.5)
            let superseded = age > 0.65 && change > 55
                && difference(candidate.baseline, previous, shift: 0) < strongSeparation
            if expired || superseded {
                transition = nil
                if separation < threshold { return false }
            } else {
                if change > 10 { candidate.settledSince = time }
                if verticalMotion || separation < strongSeparation || change > min(40, separation * 0.5) {
                    candidate.separatedSince = time
                }
                let settled = time - candidate.settledSince >= 0.24
                let movingButDistinct = time - candidate.separatedSince >= 0.36
                if settled || movingButDistinct {
                    if separation < threshold {
                        transition = nil
                    } else if time - lastCount >= 0.9 {
                        transition = nil
                        lastCount = time
                        return true
                    } else if !settled || candidate.waitingForCooldown {
                        candidate.waitingForCooldown = true
                        transition = candidate
                    } else {
                        transition = nil
                    }
                } else {
                    transition = candidate
                }
                return false
            }
        }
        if change >= 23 || verticalMotion {
            transition = Transition(
                baseline: previous, started: time, settledSince: time, separatedSince: time,
                hasVerticalMotion: verticalMotion
            )
        }
        return false
    }

    private func difference(_ lhs: [UInt8], _ rhs: [UInt8], shift: Int) -> Double {
        // Keep status, tab, and right-side action areas from dominating the signal.
        var sum = 0
        var count = 0
        for y in stride(from: 7, to: 56, by: 2) where (7..<56).contains(y + shift) {
            for x in stride(from: 3, to: 26, by: 2) {
                sum += abs(Int(lhs[y * Self.width + x]) - Int(rhs[(y + shift) * Self.width + x]))
                count += 1
            }
        }
        return Double(sum) / Double(count)
    }
}
