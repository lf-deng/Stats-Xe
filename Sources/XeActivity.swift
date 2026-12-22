// The AGC counter counts submissions, not execution time or rendered frames.
// Use an independent baseline for each accelerator. Skip resets and long gaps.
struct XeActivity {
    private var baseline: (count: UInt64, uptime: Double)?

    mutating func measure(_ count: UInt64?, at uptime: Double) -> Double? {
        guard let count, uptime.isFinite else {
            baseline = nil
            return nil
        }
        defer { baseline = (count, uptime) }
        guard let old = baseline, count >= old.count else { return nil }
        let elapsed = uptime - old.uptime
        guard elapsed >= 0.05, elapsed <= 120 else { return nil }
        return Double(count - old.count) / elapsed
    }
}
