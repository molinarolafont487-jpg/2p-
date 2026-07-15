# PhantomCore CLI Contract Tests Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the first executable Phantom domain slice and verify it without Xcode by running a dependency-free Swift contract-test executable.

**Architecture:** `PhantomCore` is a dependency-free library that accepts classified authentication results and opaque encrypted records; it does not store PINs or implement cryptography. Because this Mac has Swift 6.3 Command Line Tools but neither an importable `XCTest` nor `Testing` module, an executable target named `PhantomCoreContractTests` provides deterministic assertions and a nonzero failure exit. Future iOS adapters consume the public domain APIs after full Xcode installation.

**Tech Stack:** Swift tools 6.0 manifest, Apple Swift 6.3, Foundation, Darwin, Swift Package Manager; iOS 17.0 library platform and macOS 14 contract-test host.

## Global Constraints

- Minimum iOS deployment version is iOS 17.0.
- Verification must use `swift run PhantomCoreContractTests`; the current environment cannot import `XCTest` or `Testing`.
- The contract runner has no third-party dependencies and exits nonzero if any test fails.
- Real and decoy PINs are exactly six ASCII digits and must differ.
- Biometric success unlocks only the real vault; only a decoy-PIN verdict unlocks the decoy vault.
- Authentication failure returns one neutral denial and starts delays on failures 5–8 as `5 / 10 / 30 / 60` seconds, capped at 60 seconds.
- Any privacy boundary immediately returns access state to `covered`.
- Real and decoy repositories are separately injected; covered/authenticating states cannot touch either.
- A relationship has two seats only; connection begins unverified, key change removes verification, and safety-code mismatch revokes pairing.
- Do not add SwiftUI, LocalAuthentication, Keychain, persistence, networking, SimpleX, or cryptographic primitives.
- README must state that this is a local domain prototype with no network, persistence, or production cryptography.
- For each task: write contract tests first, observe the expected compile/test failure, add minimum production code, run focused executable filtering and then the complete executable, and commit.

---

## File Map

- `Package.swift`: library and contract-test executable targets.
- `README.md`: honest scope and verification command.
- `Sources/PhantomCore/VaultAccess.swift`: vault access and throttling.
- `Sources/PhantomCore/PinRules.swift`: transient PIN-format validation.
- `Sources/PhantomCore/VaultRepository.swift`: opaque records and repository routing.
- `Sources/PhantomCore/DuoStateMachine.swift`: pairing and verification rules.
- `Tests/PhantomCoreContractTests/ContractTestSupport.swift`: assertion/error helpers.
- `Tests/PhantomCoreContractTests/ContractTestRunner.swift`: sequential runner, optional name filter, exit status.
- `Tests/PhantomCoreContractTests/*ContractTests.swift`: behavior registrations for each domain component.

### Task 1: Contract Harness and Vault Access State

**Files:**
- Create: `Package.swift`
- Create: `README.md`
- Create: `Sources/PhantomCore/PhantomCore.swift`
- Create: `Sources/PhantomCore/VaultAccess.swift`
- Create: `Tests/PhantomCoreContractTests/ContractTestSupport.swift`
- Create: `Tests/PhantomCoreContractTests/ContractTestRunner.swift`
- Test: `Tests/PhantomCoreContractTests/VaultAccessContractTests.swift`

**Interfaces:**
- Consumes: no earlier task interfaces.
- Produces: `ContractTest`, `expectEqual`, `capturedError`, `capturedAsyncError`, plus `VaultKind`, `VaultAccessState`, `AuthenticationVerdict`, `AuthenticationStart`, `AuthenticationOutcome`, `VaultAccessError`, and `VaultAccessController`.

- [ ] **Step 1: Create manifest, test harness, README, module marker, and failing vault tests**

```swift
// Package.swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PhantomCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PhantomCore", targets: ["PhantomCore"]),
        .executable(
            name: "PhantomCoreContractTests",
            targets: ["PhantomCoreContractTests"]
        )
    ],
    targets: [
        .target(name: "PhantomCore"),
        .executableTarget(
            name: "PhantomCoreContractTests",
            dependencies: ["PhantomCore"],
            path: "Tests/PhantomCoreContractTests"
        )
    ]
)
```

```swift
// Sources/PhantomCore/PhantomCore.swift
// Module marker. Domain types live in focused files.
```

```swift
// Tests/PhantomCoreContractTests/ContractTestSupport.swift
struct ContractTest: Sendable {
    let name: String
    let body: @Sendable () async throws -> Void
}

struct ContractTestFailure: Error, Sendable, CustomStringConvertible {
    let description: String
}

func expectEqual<T: Equatable>(
    _ actual: T,
    _ expected: T,
    file: StaticString = #filePath,
    line: UInt = #line
) throws {
    guard actual == expected else {
        throw ContractTestFailure(
            description: "\(file):\(line) expected \(expected), got \(actual)"
        )
    }
}

func capturedError(_ body: () throws -> Void) -> (any Error)? {
    do {
        try body()
        return nil
    } catch {
        return error
    }
}

func capturedAsyncError(
    _ body: () async throws -> Void
) async -> (any Error)? {
    do {
        try await body()
        return nil
    } catch {
        return error
    }
}
```

```swift
// Tests/PhantomCoreContractTests/ContractTestRunner.swift
import Darwin
import Foundation

@main
enum ContractTestRunner {
    static func main() async {
        let allTests = vaultAccessContractTests
        let filter = CommandLine.arguments.dropFirst().first
        let tests = filter.map { needle in
            allTests.filter { $0.name.localizedCaseInsensitiveContains(needle) }
        } ?? allTests

        var failures = 0
        for test in tests {
            do {
                try await test.body()
                print("PASS \(test.name)")
            } catch {
                failures += 1
                print("FAIL \(test.name): \(error)")
            }
        }

        print("Contract tests: \(tests.count - failures) passed, \(failures) failed")
        if failures > 0 {
            exit(EXIT_FAILURE)
        }
    }
}
```

```swift
// Tests/PhantomCoreContractTests/VaultAccessContractTests.swift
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
    },
    ContractTest(name: "decoy PIN unlocks decoy vault") {
        var controller = VaultAccessController()
        let now = Date(timeIntervalSince1970: 1_000)
        _ = try controller.beginAuthentication(at: now)
        try expectEqual(
            try controller.completeAuthentication(with: .decoyPIN, at: now),
            .unlocked(.decoy)
        )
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
        var controller = VaultAccessController()
        let now = Date(timeIntervalSince1970: 1_000)
        _ = try controller.beginAuthentication(at: now)
        _ = try controller.completeAuthentication(with: .realPIN, at: now)
        controller.coverForPrivacyBoundary()
        try expectEqual(controller.state, .covered)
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
```

````markdown
<!-- README.md -->
# Phantom Private OS

This repository currently contains `PhantomCore`, a local domain prototype for vault-access and two-seat state rules.

It has no network transport, persistence, Keychain integration, user interface, or production cryptography. Passing contract tests do not make it a secure messaging application.

```bash
swift run PhantomCoreContractTests
```
````

- [ ] **Step 2: Verify the correct RED state**

Run:

```bash
swift run PhantomCoreContractTests vault
```

Expected: exit 1 at compile time because `VaultAccessController` and its related types do not exist. An error about a missing test framework is not an acceptable RED result.

- [ ] **Step 3: Add the minimum vault access implementation**

```swift
// Sources/PhantomCore/VaultAccess.swift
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
```

- [ ] **Step 4: Verify GREEN and commit**

Run:

```bash
swift run PhantomCoreContractTests vault
swift run PhantomCoreContractTests
```

Expected: 7 tests pass, 0 fail. Then:

```bash
git add Package.swift README.md Sources/PhantomCore Tests/PhantomCoreContractTests
git commit -m "feat: add vault access domain state"
```

### Task 2: PIN Rules and Attempt Throttling

**Files:**
- Create: `Sources/PhantomCore/PinRules.swift`
- Modify: `Sources/PhantomCore/VaultAccess.swift`
- Modify: `Tests/PhantomCoreContractTests/ContractTestRunner.swift`
- Test: `Tests/PhantomCoreContractTests/PinRulesAndThrottleContractTests.swift`

**Interfaces:**
- Consumes: Task 1 access types and contract harness.
- Produces: `PinRuleViolation`, `PinRules`, `consecutiveFailures`, and deterministic rate limiting.

- [ ] **Step 1: Register and add failing PIN/throttle tests**

Change the runner's first line in `main()` to:

```swift
let allTests = vaultAccessContractTests + pinRulesAndThrottleContractTests
```

```swift
// Tests/PhantomCoreContractTests/PinRulesAndThrottleContractTests.swift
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
```

- [ ] **Step 2: Verify RED**

Run `swift run PhantomCoreContractTests PIN`.

Expected: exit 1 at compile time because `PinRules` and `consecutiveFailures` do not exist.

- [ ] **Step 3: Add PIN rules and throttling**

```swift
// Sources/PhantomCore/PinRules.swift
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
```

Replace `VaultAccessController` with:

```swift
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
```

- [ ] **Step 4: Verify GREEN and commit**

Run:

```bash
swift run PhantomCoreContractTests PIN
swift run PhantomCoreContractTests
```

Expected: 11 tests pass, 0 fail. Commit:

```bash
git add Sources/PhantomCore Tests/PhantomCoreContractTests
git commit -m "feat: validate pins and throttle failures"
```

### Task 3: Real/Decoy Repository Isolation

**Files:**
- Create: `Sources/PhantomCore/VaultRepository.swift`
- Modify: `Tests/PhantomCoreContractTests/ContractTestRunner.swift`
- Test: `Tests/PhantomCoreContractTests/VaultRepositoryContractTests.swift`

**Interfaces:**
- Consumes: `VaultAccessState`, `ContractTest`, `expectEqual`, and `capturedAsyncError`.
- Produces: `VaultRecord`, `VaultRepository`, `VaultRepositoryRoutingError`, and `VaultRepositoryRouter`.

- [ ] **Step 1: Register and add failing repository tests**

Change the runner's test expression to:

```swift
let allTests = vaultAccessContractTests
    + pinRulesAndThrottleContractTests
    + vaultRepositoryContractTests
```

```swift
// Tests/PhantomCoreContractTests/VaultRepositoryContractTests.swift
import Foundation
import PhantomCore

let vaultRepositoryContractTests: [ContractTest] = [
    ContractTest(name: "repository routes real and decoy separately") {
        let real = RepositorySpy()
        let decoy = RepositorySpy()
        let router = VaultRepositoryRouter(realRepository: real, decoyRepository: decoy)
        let realRecord = VaultRecord(id: UUID(), encryptedPayload: Data([1]))
        let decoyRecord = VaultRecord(id: UUID(), encryptedPayload: Data([2]))

        try await router.save(realRecord, accessState: .unlocked(.real))
        try await router.save(decoyRecord, accessState: .unlocked(.decoy))

        try expectEqual(await real.snapshot(), [realRecord])
        try expectEqual(await decoy.snapshot(), [decoyRecord])
    },
    ContractTest(name: "repository reads selected vault only") {
        let realRecord = VaultRecord(id: UUID(), encryptedPayload: Data([10]))
        let decoyRecord = VaultRecord(id: UUID(), encryptedPayload: Data([11]))
        let real = RepositorySpy(records: [realRecord])
        let decoy = RepositorySpy(records: [decoyRecord])
        let router = VaultRepositoryRouter(realRepository: real, decoyRepository: decoy)

        try expectEqual(
            try await router.records(accessState: .unlocked(.real)),
            [realRecord]
        )
        try expectEqual(
            try await router.records(accessState: .unlocked(.decoy)),
            [decoyRecord]
        )
    },
    ContractTest(name: "repository rejects locked access") {
        let real = RepositorySpy()
        let decoy = RepositorySpy()
        let router = VaultRepositoryRouter(realRepository: real, decoyRepository: decoy)
        let record = VaultRecord(id: UUID(), encryptedPayload: Data([255]))

        for state in [VaultAccessState.covered, .authenticating] {
            let error = await capturedAsyncError {
                try await router.save(record, accessState: state)
            }
            try expectEqual(
                error as? VaultRepositoryRoutingError,
                Optional(VaultRepositoryRoutingError.vaultLocked)
            )
        }
        try expectEqual(await real.snapshot(), [])
        try expectEqual(await decoy.snapshot(), [])
    }
]

private actor RepositorySpy: VaultRepository {
    private var stored: [VaultRecord]
    init(records: [VaultRecord] = []) { stored = records }
    func save(_ record: VaultRecord) async { stored.append(record) }
    func records() async -> [VaultRecord] { stored }
    func snapshot() -> [VaultRecord] { stored }
}
```

- [ ] **Step 2: Verify RED**

Run `swift run PhantomCoreContractTests repository`.

Expected: exit 1 at compile time because repository domain types do not exist.

- [ ] **Step 3: Add repository routing implementation**

```swift
// Sources/PhantomCore/VaultRepository.swift
import Foundation

public struct VaultRecord: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let encryptedPayload: Data
    public init(id: UUID, encryptedPayload: Data) {
        self.id = id
        self.encryptedPayload = encryptedPayload
    }
}

public protocol VaultRepository: Sendable {
    func save(_ record: VaultRecord) async throws
    func records() async throws -> [VaultRecord]
}

public enum VaultRepositoryRoutingError: Error, Sendable, Equatable {
    case vaultLocked
}

public struct VaultRepositoryRouter: Sendable {
    private let realRepository: any VaultRepository
    private let decoyRepository: any VaultRepository

    public init(
        realRepository: any VaultRepository,
        decoyRepository: any VaultRepository
    ) {
        self.realRepository = realRepository
        self.decoyRepository = decoyRepository
    }

    public func save(
        _ record: VaultRecord,
        accessState: VaultAccessState
    ) async throws {
        try await repository(for: accessState).save(record)
    }

    public func records(accessState: VaultAccessState) async throws -> [VaultRecord] {
        try await repository(for: accessState).records()
    }

    private func repository(for state: VaultAccessState) throws -> any VaultRepository {
        switch state {
        case .unlocked(.real): return realRepository
        case .unlocked(.decoy): return decoyRepository
        case .covered, .authenticating: throw VaultRepositoryRoutingError.vaultLocked
        }
    }
}
```

- [ ] **Step 4: Verify GREEN and commit**

Run:

```bash
swift run PhantomCoreContractTests repository
swift run PhantomCoreContractTests
```

Expected: 14 tests pass, 0 fail. Commit:

```bash
git add Sources/PhantomCore/VaultRepository.swift Tests/PhantomCoreContractTests
git commit -m "feat: isolate real and decoy repositories"
```

### Task 4: Two-Seat State Machine

**Files:**
- Create: `Sources/PhantomCore/DuoStateMachine.swift`
- Modify: `Tests/PhantomCoreContractTests/ContractTestRunner.swift`
- Test: `Tests/PhantomCoreContractTests/DuoStateMachineContractTests.swift`

**Interfaces:**
- Consumes: contract harness only.
- Produces: `DuoState`, `DuoStateError`, and `DuoStateMachine`.

- [ ] **Step 1: Register and add failing duo tests**

Append `+ duoStateMachineContractTests` to the runner's `allTests` expression.

```swift
// Tests/PhantomCoreContractTests/DuoStateMachineContractTests.swift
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
        try machine.verifyPeer(observedPeerKey: "peer-a")
        let error = capturedError {
            try machine.establishConnection(peerKey: "peer-b")
        }
        try expectEqual(error as? DuoStateError, Optional(.seatLimitReached))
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
```

- [ ] **Step 2: Verify RED**

Run `swift run PhantomCoreContractTests duo`.

Expected: exit 1 at compile time because duo domain types do not exist.

- [ ] **Step 3: Add the two-seat state machine**

```swift
// Sources/PhantomCore/DuoStateMachine.swift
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
```

- [ ] **Step 4: Verify GREEN and commit**

Run:

```bash
swift run PhantomCoreContractTests duo
swift run PhantomCoreContractTests
```

Expected: 20 tests pass, 0 fail. Commit:

```bash
git add Sources/PhantomCore/DuoStateMachine.swift Tests/PhantomCoreContractTests
git commit -m "feat: enforce two-seat pairing state"
```

## Completion Evidence

Run:

```bash
swift --version
swift build
swift run PhantomCoreContractTests
git status --short
```

Expected: compatible Swift 6 compiler; clean build; 20 passed and 0 failed; clean Git status; no source imports UI, authentication, security, database, crypto, or networking frameworks.
