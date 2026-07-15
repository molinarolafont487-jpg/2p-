public enum PinRuleViolation: Error, Sendable, Equatable {
    case wrongLength
    case nonASCIIDigit
    case pinsMustDiffer
}

public enum PinRules {
    public static func validate(_ pin: String) throws {
        guard pin.count == 6 else { throw PinRuleViolation.wrongLength }
        guard pin.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw PinRuleViolation.nonASCIIDigit
        }
    }

    public static func validateDistinctPair(real: String, decoy: String) throws {
        try validate(real)
        try validate(decoy)
        guard real != decoy else { throw PinRuleViolation.pinsMustDiffer }
    }
}
