import Foundation
import PhantomCore

let pinRulesAndThrottleContractTests: [ContractTest] = [
    ContractTest(name: "PIN is six ASCII digits") {
        try PinRules.validate("012345")
        try expectEqual(
            capturedError { try PinRules.validate("12345") } as? PinRuleViolation,
            Optional(PinRuleViolation.wrongLength)
        )
        try expectEqual(
            capturedError { try PinRules.validate("12a456") } as? PinRuleViolation,
            Optional(PinRuleViolation.nonASCIIDigit)
        )
        try expectEqual(
            capturedError { try PinRules.validate("１２３４５６") } as? PinRuleViolation,
            Optional(PinRuleViolation.nonASCIIDigit)
        )
    },
    ContractTest(name: "real and decoy PINs differ") {
        try PinRules.validateDistinctPair(real: "012345", decoy: "543210")
        try expectEqual(
            capturedError {
                try PinRules.validateDistinctPair(real: "012345", decoy: "012345")
            } as? PinRuleViolation,
            Optional(PinRuleViolation.pinsMustDiffer)
        )
    },
    ContractTest(name: "throttle starts fifth and caps sixty") {
        var controller = VaultAccessController()
        let start = Date(timeIntervalSince1970: 10_000)
        for _ in 1...4 {
            _ = try controller.beginAuthentication(at: start)
            try expectEqual(
                try controller.completeAuthentication(with: .denied, at: start),
                .denied(retryAfter: nil)
            )
        }
        _ = try controller.beginAuthentication(at: start)
        try expectEqual(
            try controller.completeAuthentication(with: .denied, at: start),
            .denied(retryAfter: 5)
        )
        try expectEqual(
            try controller.beginAuthentication(at: start.addingTimeInterval(1)),
            .rateLimited(retryAfter: 4)
        )
        try expectEqual(controller.consecutiveFailures, 5)

        let checkpoints: [(TimeInterval, TimeInterval)] = [
            (5, 10), (15, 30), (45, 60), (105, 60)
        ]
        for (offset, delay) in checkpoints {
            let now = start.addingTimeInterval(offset)
            _ = try controller.beginAuthentication(at: now)
            try expectEqual(
                try controller.completeAuthentication(with: .denied, at: now),
                .denied(retryAfter: delay)
            )
        }
    },
    ContractTest(name: "success resets failure budget") {
        var controller = VaultAccessController()
        let now = Date(timeIntervalSince1970: 20_000)
        for _ in 1...4 {
            _ = try controller.beginAuthentication(at: now)
            _ = try controller.completeAuthentication(with: .denied, at: now)
        }
        _ = try controller.beginAuthentication(at: now)
        _ = try controller.completeAuthentication(with: .realPIN, at: now)
        controller.coverForPrivacyBoundary()
        try expectEqual(controller.consecutiveFailures, 0)
    }
]
