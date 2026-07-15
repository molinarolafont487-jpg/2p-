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
    public private(set) var state: VaultAccessState = .covered

    public init() {}

    public mutating func beginAuthentication(at _: Date) throws -> AuthenticationStart {
        guard state == .covered else { throw VaultAccessError.invalidTransition }
        state = .authenticating
        return .started
    }

    public mutating func completeAuthentication(
        with verdict: AuthenticationVerdict,
        at _: Date
    ) throws -> AuthenticationOutcome {
        guard state == .authenticating else {
            throw VaultAccessError.invalidTransition
        }
        switch verdict {
        case .realPIN, .biometric:
            state = .unlocked(.real)
            return .unlocked(.real)
        case .decoyPIN:
            state = .unlocked(.decoy)
            return .unlocked(.decoy)
        case .denied:
            state = .covered
            return .denied(retryAfter: nil)
        }
    }

    public mutating func coverForPrivacyBoundary() {
        state = .covered
    }
}
