import Foundation

/// Exponential backoff: 2s, 4s, 8s, ... capped at `maxDelay`.
/// Never gives up: a visit is only "done" once the server has it.
struct RetryPolicy: Sendable, Equatable {
    var baseDelay: TimeInterval
    var maxDelay: TimeInterval

    init(baseDelay: TimeInterval = 2, maxDelay: TimeInterval = 300) {
        self.baseDelay = baseDelay
        self.maxDelay = maxDelay
    }

    /// Delay before the next try, after `attempts` failed attempts (1-based).
    func delay(afterAttempts attempts: Int) -> TimeInterval {
        guard attempts > 0 else { return 0 }
        let exponent = min(attempts - 1, 30) // avoid overflow
        return min(baseDelay * pow(2, Double(exponent)), maxDelay)
    }
}
