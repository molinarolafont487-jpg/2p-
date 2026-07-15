import Foundation
import PhantomCore

let vaultAccessContractTests: [ContractTest] = [
    ContractTest(name: "vault starts covered") {
        try expectEqual(VaultAccessController().state, .covered)
    },
    ContractTest(name: "real PIN unlocks real vault") {
        var controller = VaultAccessController()
        let now = Date(timeIntervalSince1970: 1_000)
        try expectEqual(try controller.beginAuthentication(at: now), .started)
        try expectEqual(
            try controller.completeAuthentication(with: .realPIN, at: now),
            .unlocked(.real)
        )
        try expectEqual(controller.state, .unlocked(.real))
    },
    ContractTest(name: "biometric unlocks real vault") {
        var controller = VaultAccessController()
        let now = Date(timeIntervalSince1970: 1_000)
        _ = try controller.beginAuthentication(at: now)
        try expectEqual(
            try controller.completeAuthentication(with: .biometric, at: now),
            .unlocked(.real)
        )
        try expectEqual(controller.state, .unlocked(.real))
    },
    ContractTest(name: "decoy PIN unlocks decoy vault") {
        var controller = VaultAccessController()
        let now = Date(timeIntervalSince1970: 1_000)
        _ = try controller.beginAuthentication(at: now)
        try expectEqual(
            try controller.completeAuthentication(with: .decoyPIN, at: now),
            .unlocked(.decoy)
        )
        try expectEqual(controller.state, .unlocked(.decoy))
    },
    ContractTest(name: "denial is neutral and covers vault") {
        var controller = VaultAccessController()
        let now = Date(timeIntervalSince1970: 1_000)
        _ = try controller.beginAuthentication(at: now)
        try expectEqual(
            try controller.completeAuthentication(with: .denied, at: now),
            .denied(retryAfter: nil)
        )
        try expectEqual(controller.state, .covered)
    },
    ContractTest(name: "privacy boundary covers all access") {
        let now = Date(timeIntervalSince1970: 1_000)

        var authenticatingController = VaultAccessController()
        _ = try authenticatingController.beginAuthentication(at: now)
        authenticatingController.coverForPrivacyBoundary()
        try expectEqual(authenticatingController.state, .covered)

        var realController = VaultAccessController()
        _ = try realController.beginAuthentication(at: now)
        _ = try realController.completeAuthentication(with: .realPIN, at: now)
        realController.coverForPrivacyBoundary()
        try expectEqual(realController.state, .covered)

        var decoyController = VaultAccessController()
        _ = try decoyController.beginAuthentication(at: now)
        _ = try decoyController.completeAuthentication(with: .decoyPIN, at: now)
        decoyController.coverForPrivacyBoundary()
        try expectEqual(decoyController.state, .covered)
    },
    ContractTest(name: "completion without start is rejected") {
        var controller = VaultAccessController()
        let now = Date(timeIntervalSince1970: 1_000)
        let error = capturedError {
            _ = try controller.completeAuthentication(with: .denied, at: now)
        }
        try expectEqual(
            error as? VaultAccessError,
            Optional(VaultAccessError.invalidTransition)
        )
    }
]
