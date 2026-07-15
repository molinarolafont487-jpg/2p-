import Foundation
import PhantomCore

let duoStateMachineContractTests: [ContractTest] = [
    ContractTest(name: "duo invitation verifies one peer") {
        var machine = DuoStateMachine()
        let invitation = UUID()
        try machine.createLocalVault()
        try machine.markReadyForPairing()
        try machine.createInvitation(id: invitation)
        try machine.establishConnection(peerKey: "peer-a")
        try expectEqual(machine.state, .pairedUnverified(peerKey: "peer-a"))
        try machine.verifyPeer(observedPeerKey: "peer-a")
        try expectEqual(machine.state, .pairedVerified(peerKey: "peer-a"))
    },
    ContractTest(name: "duo claimed invitation connects") {
        var machine = DuoStateMachine()
        try machine.createLocalVault()
        try machine.markReadyForPairing()
        try machine.claimInvitation(id: UUID())
        try machine.establishConnection(peerKey: "peer-a")
        try expectEqual(machine.state, .pairedUnverified(peerKey: "peer-a"))
    },
    ContractTest(name: "duo mismatch revokes pairing") {
        var machine = try connectedMachine(peerKey: "peer-a")
        let error = capturedError {
            try machine.verifyPeer(observedPeerKey: "peer-b")
        }
        try expectEqual(error as? DuoStateError, Optional(.safetyCodeMismatch))
        try expectEqual(machine.state, .revoked)
    },
    ContractTest(name: "duo rejects third connection") {
        var machine = try connectedMachine(peerKey: "peer-a")

        let unverifiedError = capturedError {
            try machine.establishConnection(peerKey: "peer-b")
        }
        try expectEqual(unverifiedError as? DuoStateError, Optional(.seatLimitReached))
        try expectEqual(machine.state, .pairedUnverified(peerKey: "peer-a"))

        try machine.verifyPeer(observedPeerKey: "peer-a")
        let verifiedError = capturedError {
            try machine.establishConnection(peerKey: "peer-b")
        }
        try expectEqual(verifiedError as? DuoStateError, Optional(.seatLimitReached))
        try expectEqual(machine.state, .pairedVerified(peerKey: "peer-a"))
    },
    ContractTest(name: "duo key change clears verification") {
        var machine = try connectedMachine(peerKey: "peer-a")
        try machine.verifyPeer(observedPeerKey: "peer-a")
        try machine.peerKeyChanged(to: "peer-b")
        try expectEqual(machine.state, .pairedUnverified(peerKey: "peer-b"))
    },
    ContractTest(name: "duo rejects invalid transition") {
        var machine = DuoStateMachine()
        let error = capturedError { try machine.markReadyForPairing() }
        try expectEqual(error as? DuoStateError, Optional(.invalidTransition))
        try expectEqual(machine.state, .uninitialized)

        var verifiedMachine = try connectedMachine(peerKey: "peer-a")
        try verifiedMachine.verifyPeer(observedPeerKey: "peer-a")
        try verifiedMachine.revoke()
        try expectEqual(verifiedMachine.state, .revoked)

        let secondRevokeError = capturedError { try verifiedMachine.revoke() }
        try expectEqual(
            secondRevokeError as? DuoStateError,
            Optional(.invalidTransition)
        )
        try expectEqual(verifiedMachine.state, .revoked)
    }
]

private func connectedMachine(peerKey: String) throws -> DuoStateMachine {
    var machine = DuoStateMachine()
    try machine.createLocalVault()
    try machine.markReadyForPairing()
    try machine.createInvitation(id: UUID())
    try machine.establishConnection(peerKey: peerKey)
    return machine
}
