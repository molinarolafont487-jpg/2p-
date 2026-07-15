import Foundation

public enum VaultKind: Sendable, Equatable { case real, decoy }

public enum VaultAccessState: Sendable, Equatable {
    case covered
    case authenticating
    case unlocked(VaultKind)
}

public enum AuthenticationVerdict: Sendable, Equatable {
    case realPIN
    case decoyPIN
    case biometric
    case denied
}

public enum AuthenticationStart: Sendable, Equatable {
    case started
    case rateLimited(retryAfter: TimeInterval)
}

public enum AuthenticationOutcome: Sendable, Equatable {
    case unlocked(VaultKind)
    case denied(retryAfter: TimeInterval?)
}

public enum VaultAccessError: Error, Sendable, Equatable {
    case invalidTransition
}

public struct VaultAccessController: Sendable {
    private static let failureDelays: [TimeInterval] = [5, 10, 30, 60]
    public private(set) var state: VaultAccessState = .covered
    public private(set) var consecutiveFailures = 0
    private var nextAllowedAttemptAt: Date?

    public init() {}

    public mutating func beginAuthentication(at now: Date) throws -> AuthenticationStart {
        guard state == .covered else { throw VaultAccessError.invalidTransition }
        if let nextAllowedAttemptAt, nextAllowedAttemptAt > now {
            return .rateLimited(retryAfter: nextAllowedAttemptAt.timeIntervalSince(now))
        }
        nextAllowedAttemptAt = nil
        state = .authenticating
        return .started
    }

    public mutating func completeAuthentication(
        with verdict: AuthenticationVerdict,
        at now: Date
    ) throws -> AuthenticationOutcome {
        guard state == .authenticating else {
            throw VaultAccessError.invalidTransition
        }
        switch verdict {
        case .realPIN, .biometric:
            resetFailures()
            state = .unlocked(.real)
            return .unlocked(.real)
        case .decoyPIN:
            resetFailures()
            state = .unlocked(.decoy)
            return .unlocked(.decoy)
        case .denied:
            consecutiveFailures += 1
            let delay = failureDelay(for: consecutiveFailures)
            nextAllowedAttemptAt = delay.map { now.addingTimeInterval($0) }
            state = .covered
            return .denied(retryAfter: delay)
        }
    }

    public mutating func coverForPrivacyBoundary() { state = .covered }

    private func failureDelay(for count: Int) -> TimeInterval? {
        guard count >= 5 else { return nil }
        return Self.failureDelays[min(count - 5, Self.failureDelays.count - 1)]
    }

    private mutating func resetFailures() {
        consecutiveFailures = 0
        nextAllowedAttemptAt = nil
    }
}
