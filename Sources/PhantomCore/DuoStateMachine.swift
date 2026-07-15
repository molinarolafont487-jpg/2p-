import Foundation

public enum DuoState: Sendable, Equatable {
    case uninitialized
    case localVaultCreated
    case unpaired
    case invitationCreated(id: UUID)
    case invitationClaimed(id: UUID)
    case pairedUnverified(peerKey: String)
    case pairedVerified(peerKey: String)
    case revoked
}

public enum DuoStateError: Error, Sendable, Equatable {
    case invalidTransition
    case seatLimitReached
    case safetyCodeMismatch
}

public struct DuoStateMachine: Sendable {
    public private(set) var state: DuoState = .uninitialized
    public init() {}

    public mutating func createLocalVault() throws {
        guard state == .uninitialized else { throw DuoStateError.invalidTransition }
        state = .localVaultCreated
    }

    public mutating func markReadyForPairing() throws {
        guard state == .localVaultCreated else { throw DuoStateError.invalidTransition }
        state = .unpaired
    }

    public mutating func createInvitation(id: UUID) throws {
        guard state == .unpaired else { throw DuoStateError.invalidTransition }
        state = .invitationCreated(id: id)
    }

    public mutating func claimInvitation(id: UUID) throws {
        guard state == .unpaired else { throw DuoStateError.invalidTransition }
        state = .invitationClaimed(id: id)
    }

    public mutating func establishConnection(peerKey: String) throws {
        switch state {
        case .invitationCreated, .invitationClaimed:
            state = .pairedUnverified(peerKey: peerKey)
        case .pairedUnverified, .pairedVerified:
            throw DuoStateError.seatLimitReached
        default:
            throw DuoStateError.invalidTransition
        }
    }

    public mutating func verifyPeer(observedPeerKey: String) throws {
        guard case let .pairedUnverified(peerKey) = state else {
            throw DuoStateError.invalidTransition
        }
        guard observedPeerKey == peerKey else {
            state = .revoked
            throw DuoStateError.safetyCodeMismatch
        }
        state = .pairedVerified(peerKey: peerKey)
    }

    public mutating func peerKeyChanged(to newPeerKey: String) throws {
        switch state {
        case .pairedVerified, .pairedUnverified:
            state = .pairedUnverified(peerKey: newPeerKey)
        default:
            throw DuoStateError.invalidTransition
        }
    }

    public mutating func revoke() throws {
        guard state != .uninitialized, state != .revoked else {
            throw DuoStateError.invalidTransition
        }
        state = .revoked
    }
}
