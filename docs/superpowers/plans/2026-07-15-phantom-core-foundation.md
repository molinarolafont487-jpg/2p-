# PhantomCore Domain Foundation Implementation Plan

> Superseded on 2026-07-15 by `2026-07-15-phantom-core-foundation-cli-contract-tests.md` because the installed Command Line Tools provide neither the `XCTest` nor the `Testing` Swift module. Do not execute this version in the current environment.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the first executable, testable Phantom code slice as a pure Swift package containing vault access, real/decoy routing, throttling, and two-seat relationship state machines.

**Architecture:** `PhantomCore` is a dependency-free domain library. It accepts already-classified authentication verdicts and opaque encrypted records, so it neither stores raw PIN secrets nor invents cryptography. iOS UI, Keychain, LocalAuthentication, SimpleX, databases, and relays remain outside this slice and will consume these domain APIs after the full Xcode toolchain is installed.

**Tech Stack:** Swift 6.0 package manifest, Swift 6.3 compiler, Foundation, XCTest; iOS 17.0 library target with macOS 14 test host.

## Global Constraints

- The minimum iOS deployment version is iOS 17.0.
- This slice must run with `swift test` using the installed Command Line Tools; it must not require Xcode, an iOS SDK, a simulator, signing, CocoaPods, Haskell, or SimpleX binaries.
- The real PIN and decoy PIN are exactly six ASCII digits and must differ.
- A biometric success can unlock only the real vault; only a decoy PIN verdict can unlock the decoy vault.
- Authentication failure exposes one neutral denied result and must not reveal whether either vault exists.
- Consecutive failures start throttling at the fifth failure with `5 / 10 / 30 / 60` seconds and remain capped at 60 seconds.
- Any inactive/background privacy boundary or explicit inactivity lock immediately returns access state to `covered`.
- Real and decoy repositories are different injected instances; covered and authenticating states cannot read or write either repository.
- A relationship has exactly two seats. A peer connection is unverified until its peer key is confirmed; key change removes verification; a safety-code mismatch revokes pairing.
- Do not add UI, raw PIN persistence, Keychain access, databases, networking, cryptographic primitives, or SimpleX integration in this plan.
- The package README must say that this is a local domain prototype with no network, persistence, or production cryptography.
- Every behavior change follows red-green-refactor: add a focused test, run it and observe the expected failure, add minimum production code, then run the focused and full suites.

---

## File Map

- `Package.swift`: Swift package products, platforms, and targets.
- `README.md`: truthful scope and local test instructions.
- `Sources/PhantomCore/VaultAccess.swift`: vault access states, authentication verdicts, privacy locking, and attempt throttling.
- `Sources/PhantomCore/PinRules.swift`: six-ASCII-digit and distinct-PIN validation without retaining PIN values.
- `Sources/PhantomCore/VaultRepository.swift`: opaque encrypted record abstraction and real/decoy repository router.
- `Sources/PhantomCore/DuoStateMachine.swift`: two-seat pairing and verification transitions.
- `Tests/PhantomCoreTests/VaultAccessControllerTests.swift`: access and privacy-boundary behavior.
- `Tests/PhantomCoreTests/PinRulesAndThrottleTests.swift`: PIN validation and deterministic throttling.
- `Tests/PhantomCoreTests/VaultRepositoryRouterTests.swift`: locked access rejection and real/decoy isolation.
- `Tests/PhantomCoreTests/DuoStateMachineTests.swift`: pairing, seat limit, verification, mismatch, and key-change behavior.

This is the first of several independently testable implementation slices. Separate plans cover the iOS privacy shell and LocalAuthentication adapter, secure local persistence and Keychain wrapping, pinned SimpleX transport integration, attachment/message lifecycle, and relay plus two-device Alpha verification. None of those subsystems is partially simulated here.

### Task 1: Package Skeleton and Vault Access State Machine

**Files:**
- Create: `Package.swift`
- Create: `README.md`
- Create: `Sources/PhantomCore/PhantomCore.swift`
- Create: `Sources/PhantomCore/VaultAccess.swift`
- Test: `Tests/PhantomCoreTests/VaultAccessControllerTests.swift`

**Interfaces:**
- Consumes: no earlier task interfaces.
- Produces: `VaultKind`, `VaultAccessState`, `AuthenticationVerdict`, `AuthenticationStart`, `AuthenticationOutcome`, `VaultAccessError`, and `VaultAccessController`.

- [ ] **Step 1: Create the manifest, empty module marker, scope README, and failing access tests**

```swift
// Package.swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PhantomCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "PhantomCore", targets: ["PhantomCore"])
    ],
    targets: [
        .target(name: "PhantomCore"),
        .testTarget(name: "PhantomCoreTests", dependencies: ["PhantomCore"])
    ]
)
```

```swift
// Sources/PhantomCore/PhantomCore.swift
// The module marker is intentionally empty. Domain types live in focused files.
```

````markdown
<!-- README.md -->
# Phantom Private OS

This repository currently contains `PhantomCore`, a local domain prototype for vault-access and two-seat state rules.

It has no network transport, persistence, Keychain integration, user interface, or production cryptography. Passing tests do not make it a secure messaging application.

Run the current verification suite with:

```bash
swift test
```
````

```swift
// Tests/PhantomCoreTests/VaultAccessControllerTests.swift
import Foundation
import XCTest
@testable import PhantomCore

final class VaultAccessControllerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000)

    func testStartsCovered() {
        XCTAssertEqual(VaultAccessController().state, .covered)
    }

    func testRealPINAndBiometricUnlockOnlyTheRealVault() throws {
        for verdict in [AuthenticationVerdict.realPIN, .biometric] {
            var controller = VaultAccessController()

            XCTAssertEqual(try controller.beginAuthentication(at: now), .started)
            XCTAssertEqual(
                try controller.completeAuthentication(with: verdict, at: now),
                .unlocked(.real)
            )
            XCTAssertEqual(controller.state, .unlocked(.real))
        }
    }

    func testDecoyPINUnlocksOnlyTheDecoyVault() throws {
        var controller = VaultAccessController()

        XCTAssertEqual(try controller.beginAuthentication(at: now), .started)
        XCTAssertEqual(
            try controller.completeAuthentication(with: .decoyPIN, at: now),
            .unlocked(.decoy)
        )
        XCTAssertEqual(controller.state, .unlocked(.decoy))
    }

    func testDeniedAuthenticationReturnsNeutralResultAndCoversVault() throws {
        var controller = VaultAccessController()

        XCTAssertEqual(try controller.beginAuthentication(at: now), .started)
        XCTAssertEqual(
            try controller.completeAuthentication(with: .denied, at: now),
            .denied(retryAfter: nil)
        )
        XCTAssertEqual(controller.state, .covered)
    }

    func testPrivacyBoundaryCoversAuthenticatingAndUnlockedStates() throws {
        var authenticating = VaultAccessController()
        _ = try authenticating.beginAuthentication(at: now)
        authenticating.coverForPrivacyBoundary()
        XCTAssertEqual(authenticating.state, .covered)

        var unlocked = VaultAccessController()
        _ = try unlocked.beginAuthentication(at: now)
        _ = try unlocked.completeAuthentication(with: .realPIN, at: now)
        unlocked.coverForPrivacyBoundary()
        XCTAssertEqual(unlocked.state, .covered)
    }

    func testCompletingWithoutStartingIsRejected() {
        var controller = VaultAccessController()

        XCTAssertThrowsError(
            try controller.completeAuthentication(with: .denied, at: now)
        ) { error in
            XCTAssertEqual(error as? VaultAccessError, .invalidTransition)
        }
    }
}
```

- [ ] **Step 2: Run the focused tests and verify the red state**

Run:

```bash
swift test --filter VaultAccessControllerTests
```

Expected: compilation fails because `VaultAccessController` and its related types do not exist.

- [ ] **Step 3: Add the minimum vault access implementation**

```swift
// Sources/PhantomCore/VaultAccess.swift
import Foundation

public enum VaultKind: Sendable, Equatable {
    case real
    case decoy
}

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
        guard state == .covered else {
            throw VaultAccessError.invalidTransition
        }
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

- [ ] **Step 4: Verify focused and full green suites**

Run:

```bash
swift test --filter VaultAccessControllerTests
swift test
```

Expected: 6 focused tests pass; the full suite passes with no failures.

- [ ] **Step 5: Commit Task 1**

```bash
git add Package.swift README.md Sources/PhantomCore Tests/PhantomCoreTests/VaultAccessControllerTests.swift
git commit -m "feat: add vault access domain state"
```

### Task 2: PIN Rules and Deterministic Attempt Throttling

**Files:**
- Create: `Sources/PhantomCore/PinRules.swift`
- Modify: `Sources/PhantomCore/VaultAccess.swift`
- Test: `Tests/PhantomCoreTests/PinRulesAndThrottleTests.swift`

**Interfaces:**
- Consumes: `VaultAccessController`, `AuthenticationStart`, `AuthenticationOutcome`, and `AuthenticationVerdict` from Task 1.
- Produces: `PinRuleViolation`, `PinRules.validate(_:)`, `PinRules.validateDistinctPair(real:decoy:)`, `VaultAccessController.consecutiveFailures`, and time-based rate limiting through the existing authentication methods.

- [ ] **Step 1: Add failing PIN and throttle tests**

```swift
// Tests/PhantomCoreTests/PinRulesAndThrottleTests.swift
import Foundation
import XCTest
@testable import PhantomCore

final class PinRulesAndThrottleTests: XCTestCase {
    func testPINMustContainExactlySixASCIIDigits() throws {
        XCTAssertNoThrow(try PinRules.validate("012345"))

        XCTAssertThrowsError(try PinRules.validate("12345")) { error in
            XCTAssertEqual(error as? PinRuleViolation, .wrongLength)
        }
        XCTAssertThrowsError(try PinRules.validate("1234567")) { error in
            XCTAssertEqual(error as? PinRuleViolation, .wrongLength)
        }
        XCTAssertThrowsError(try PinRules.validate("12a456")) { error in
            XCTAssertEqual(error as? PinRuleViolation, .nonASCIIDigit)
        }
        XCTAssertThrowsError(try PinRules.validate("１２３４５６")) { error in
            XCTAssertEqual(error as? PinRuleViolation, .nonASCIIDigit)
        }
    }

    func testRealAndDecoyPINsMustDiffer() throws {
        XCTAssertNoThrow(
            try PinRules.validateDistinctPair(real: "012345", decoy: "543210")
        )

        XCTAssertThrowsError(
            try PinRules.validateDistinctPair(real: "012345", decoy: "012345")
        ) { error in
            XCTAssertEqual(error as? PinRuleViolation, .pinsMustDiffer)
        }
    }

    func testThrottleStartsAtFifthFailureAndCapsAtSixtySeconds() throws {
        var controller = VaultAccessController()
        let start = Date(timeIntervalSince1970: 10_000)

        for _ in 1...4 {
            XCTAssertEqual(try controller.beginAuthentication(at: start), .started)
            XCTAssertEqual(
                try controller.completeAuthentication(with: .denied, at: start),
                .denied(retryAfter: nil)
            )
        }

        XCTAssertEqual(try controller.beginAuthentication(at: start), .started)
        XCTAssertEqual(
            try controller.completeAuthentication(with: .denied, at: start),
            .denied(retryAfter: 5)
        )
        XCTAssertEqual(
            try controller.beginAuthentication(at: start.addingTimeInterval(1)),
            .rateLimited(retryAfter: 4)
        )
        XCTAssertEqual(controller.consecutiveFailures, 5)

        let sixth = start.addingTimeInterval(5)
        XCTAssertEqual(try controller.beginAuthentication(at: sixth), .started)
        XCTAssertEqual(
            try controller.completeAuthentication(with: .denied, at: sixth),
            .denied(retryAfter: 10)
        )

        let seventh = start.addingTimeInterval(15)
        XCTAssertEqual(try controller.beginAuthentication(at: seventh), .started)
        XCTAssertEqual(
            try controller.completeAuthentication(with: .denied, at: seventh),
            .denied(retryAfter: 30)
        )

        let eighth = start.addingTimeInterval(45)
        XCTAssertEqual(try controller.beginAuthentication(at: eighth), .started)
        XCTAssertEqual(
            try controller.completeAuthentication(with: .denied, at: eighth),
            .denied(retryAfter: 60)
        )

        let ninth = start.addingTimeInterval(105)
        XCTAssertEqual(try controller.beginAuthentication(at: ninth), .started)
        XCTAssertEqual(
            try controller.completeAuthentication(with: .denied, at: ninth),
            .denied(retryAfter: 60)
        )
    }

    func testSuccessfulAuthenticationResetsFailureBudget() throws {
        var controller = VaultAccessController()
        let now = Date(timeIntervalSince1970: 20_000)

        for _ in 1...4 {
            _ = try controller.beginAuthentication(at: now)
            _ = try controller.completeAuthentication(with: .denied, at: now)
        }
        _ = try controller.beginAuthentication(at: now)
        _ = try controller.completeAuthentication(with: .realPIN, at: now)
        controller.coverForPrivacyBoundary()

        XCTAssertEqual(controller.consecutiveFailures, 0)
        XCTAssertEqual(try controller.beginAuthentication(at: now), .started)
        XCTAssertEqual(
            try controller.completeAuthentication(with: .denied, at: now),
            .denied(retryAfter: nil)
        )
        XCTAssertEqual(controller.consecutiveFailures, 1)
    }
}
```

- [ ] **Step 2: Run the focused tests and verify the red state**

Run:

```bash
swift test --filter PinRulesAndThrottleTests
```

Expected: compilation fails because `PinRules`, `PinRuleViolation`, and `consecutiveFailures` do not exist.

- [ ] **Step 3: Add PIN validation**

```swift
// Sources/PhantomCore/PinRules.swift
public enum PinRuleViolation: Error, Sendable, Equatable {
    case wrongLength
    case nonASCIIDigit
    case pinsMustDiffer
}

public enum PinRules {
    public static func validate(_ pin: String) throws {
        guard pin.count == 6 else {
            throw PinRuleViolation.wrongLength
        }
        guard pin.utf8.allSatisfy({ byte in
            (48...57).contains(byte)
        }) else {
            throw PinRuleViolation.nonASCIIDigit
        }
    }

    public static func validateDistinctPair(real: String, decoy: String) throws {
        try validate(real)
        try validate(decoy)
        guard real != decoy else {
            throw PinRuleViolation.pinsMustDiffer
        }
    }
}
```

- [ ] **Step 4: Extend vault access with deterministic throttling**

Replace `VaultAccessController` in `Sources/PhantomCore/VaultAccess.swift` with:

```swift
public struct VaultAccessController: Sendable {
    private static let failureDelays: [TimeInterval] = [5, 10, 30, 60]

    public private(set) var state: VaultAccessState = .covered
    public private(set) var consecutiveFailures = 0
    private var nextAllowedAttemptAt: Date?

    public init() {}

    public mutating func beginAuthentication(at now: Date) throws -> AuthenticationStart {
        guard state == .covered else {
            throw VaultAccessError.invalidTransition
        }

        if let nextAllowedAttemptAt, nextAllowedAttemptAt > now {
            return .rateLimited(
                retryAfter: nextAllowedAttemptAt.timeIntervalSince(now)
            )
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

    public mutating func coverForPrivacyBoundary() {
        state = .covered
    }

    private func failureDelay(for count: Int) -> TimeInterval? {
        guard count >= 5 else {
            return nil
        }
        let index = min(count - 5, Self.failureDelays.count - 1)
        return Self.failureDelays[index]
    }

    private mutating func resetFailures() {
        consecutiveFailures = 0
        nextAllowedAttemptAt = nil
    }
}
```

- [ ] **Step 5: Verify focused and full green suites**

Run:

```bash
swift test --filter PinRulesAndThrottleTests
swift test
```

Expected: 4 focused tests pass; all prior tests remain green.

- [ ] **Step 6: Commit Task 2**

```bash
git add Sources/PhantomCore/PinRules.swift Sources/PhantomCore/VaultAccess.swift Tests/PhantomCoreTests/PinRulesAndThrottleTests.swift
git commit -m "feat: validate pins and throttle failures"
```

### Task 3: Real and Decoy Repository Isolation

**Files:**
- Create: `Sources/PhantomCore/VaultRepository.swift`
- Test: `Tests/PhantomCoreTests/VaultRepositoryRouterTests.swift`

**Interfaces:**
- Consumes: `VaultKind` and `VaultAccessState` from Task 1.
- Produces: `VaultRecord`, `VaultRepository`, `VaultRepositoryRoutingError`, and `VaultRepositoryRouter`.

- [ ] **Step 1: Add failing repository routing tests**

```swift
// Tests/PhantomCoreTests/VaultRepositoryRouterTests.swift
import Foundation
import XCTest
@testable import PhantomCore

final class VaultRepositoryRouterTests: XCTestCase {
    func testRealAndDecoyWritesUseDifferentRepositories() async throws {
        let real = RepositorySpy()
        let decoy = RepositorySpy()
        let router = VaultRepositoryRouter(
            realRepository: real,
            decoyRepository: decoy
        )
        let realRecord = VaultRecord(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            encryptedPayload: Data([0x01])
        )
        let decoyRecord = VaultRecord(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
            encryptedPayload: Data([0x02])
        )

        try await router.save(realRecord, accessState: .unlocked(.real))
        try await router.save(decoyRecord, accessState: .unlocked(.decoy))

        let realSnapshot = await real.snapshot()
        let decoySnapshot = await decoy.snapshot()
        XCTAssertEqual(realSnapshot, [realRecord])
        XCTAssertEqual(decoySnapshot, [decoyRecord])
    }

    func testReadsOnlyTheSelectedRepository() async throws {
        let realRecord = VaultRecord(id: UUID(), encryptedPayload: Data([0x0A]))
        let decoyRecord = VaultRecord(id: UUID(), encryptedPayload: Data([0x0B]))
        let real = RepositorySpy(records: [realRecord])
        let decoy = RepositorySpy(records: [decoyRecord])
        let router = VaultRepositoryRouter(
            realRepository: real,
            decoyRepository: decoy
        )

        let realRead = try await router.records(accessState: .unlocked(.real))
        let decoyRead = try await router.records(accessState: .unlocked(.decoy))
        XCTAssertEqual(realRead, [realRecord])
        XCTAssertEqual(decoyRead, [decoyRecord])
    }

    func testCoveredAndAuthenticatingStatesCannotTouchRepositories() async {
        let real = RepositorySpy()
        let decoy = RepositorySpy()
        let router = VaultRepositoryRouter(
            realRepository: real,
            decoyRepository: decoy
        )
        let record = VaultRecord(id: UUID(), encryptedPayload: Data([0xFF]))

        for state in [VaultAccessState.covered, .authenticating] {
            do {
                try await router.save(record, accessState: state)
                XCTFail("Expected locked repository access to fail")
            } catch {
                XCTAssertEqual(error as? VaultRepositoryRoutingError, .vaultLocked)
            }
        }

        let realSnapshot = await real.snapshot()
        let decoySnapshot = await decoy.snapshot()
        XCTAssertEqual(realSnapshot, [])
        XCTAssertEqual(decoySnapshot, [])
    }
}

private actor RepositorySpy: VaultRepository {
    private var storedRecords: [VaultRecord]

    init(records: [VaultRecord] = []) {
        storedRecords = records
    }

    func save(_ record: VaultRecord) {
        storedRecords.append(record)
    }

    func records() -> [VaultRecord] {
        storedRecords
    }

    func snapshot() -> [VaultRecord] {
        storedRecords
    }
}
```

- [ ] **Step 2: Run the focused tests and verify the red state**

Run:

```bash
swift test --filter VaultRepositoryRouterTests
```

Expected: compilation fails because the repository types do not exist.

- [ ] **Step 3: Add opaque records and access-state routing**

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
        let repository = try repository(for: accessState)
        try await repository.save(record)
    }

    public func records(
        accessState: VaultAccessState
    ) async throws -> [VaultRecord] {
        let repository = try repository(for: accessState)
        return try await repository.records()
    }

    private func repository(
        for accessState: VaultAccessState
    ) throws -> any VaultRepository {
        switch accessState {
        case .unlocked(.real):
            return realRepository
        case .unlocked(.decoy):
            return decoyRepository
        case .covered, .authenticating:
            throw VaultRepositoryRoutingError.vaultLocked
        }
    }
}
```

- [ ] **Step 4: Verify focused and full green suites**

Run:

```bash
swift test --filter VaultRepositoryRouterTests
swift test
```

Expected: 3 focused tests pass; all prior tests remain green.

- [ ] **Step 5: Commit Task 3**

```bash
git add Sources/PhantomCore/VaultRepository.swift Tests/PhantomCoreTests/VaultRepositoryRouterTests.swift
git commit -m "feat: isolate real and decoy repositories"
```

### Task 4: Two-Seat Pairing and Verification State Machine

**Files:**
- Create: `Sources/PhantomCore/DuoStateMachine.swift`
- Test: `Tests/PhantomCoreTests/DuoStateMachineTests.swift`

**Interfaces:**
- Consumes: no vault interfaces; this is a separate domain boundary in the same package.
- Produces: `DuoState`, `DuoStateError`, and `DuoStateMachine` transition methods used by a future SimpleX adapter.

- [ ] **Step 1: Add failing two-seat state tests**

```swift
// Tests/PhantomCoreTests/DuoStateMachineTests.swift
import Foundation
import XCTest
@testable import PhantomCore

final class DuoStateMachineTests: XCTestCase {
    private let invitationID = UUID(
        uuidString: "10000000-0000-0000-0000-000000000001"
    )!

    func testInvitationConnectionAndVerificationFlow() throws {
        var machine = DuoStateMachine()

        try machine.createLocalVault()
        try machine.markReadyForPairing()
        try machine.createInvitation(id: invitationID)
        try machine.establishConnection(peerKey: "peer-key-a")
        XCTAssertEqual(machine.state, .pairedUnverified(peerKey: "peer-key-a"))

        try machine.verifyPeer(observedPeerKey: "peer-key-a")
        XCTAssertEqual(machine.state, .pairedVerified(peerKey: "peer-key-a"))
    }

    func testClaimedInvitationCanEstablishConnection() throws {
        var machine = DuoStateMachine()

        try machine.createLocalVault()
        try machine.markReadyForPairing()
        try machine.claimInvitation(id: invitationID)
        try machine.establishConnection(peerKey: "peer-key-a")

        XCTAssertEqual(machine.state, .pairedUnverified(peerKey: "peer-key-a"))
    }

    func testSafetyCodeMismatchRevokesPairing() throws {
        var machine = try connectedMachine(peerKey: "peer-key-a")

        XCTAssertThrowsError(
            try machine.verifyPeer(observedPeerKey: "different-key")
        ) { error in
            XCTAssertEqual(error as? DuoStateError, .safetyCodeMismatch)
        }
        XCTAssertEqual(machine.state, .revoked)
    }

    func testThirdConnectionIsRejectedWithoutChangingVerifiedPair() throws {
        var machine = try connectedMachine(peerKey: "peer-key-a")
        try machine.verifyPeer(observedPeerKey: "peer-key-a")

        XCTAssertThrowsError(
            try machine.establishConnection(peerKey: "peer-key-b")
        ) { error in
            XCTAssertEqual(error as? DuoStateError, .seatLimitReached)
        }
        XCTAssertEqual(machine.state, .pairedVerified(peerKey: "peer-key-a"))
    }

    func testPeerKeyChangeClearsVerification() throws {
        var machine = try connectedMachine(peerKey: "peer-key-a")
        try machine.verifyPeer(observedPeerKey: "peer-key-a")

        try machine.peerKeyChanged(to: "peer-key-b")

        XCTAssertEqual(machine.state, .pairedUnverified(peerKey: "peer-key-b"))
    }

    func testInvalidTransitionIsRejected() {
        var machine = DuoStateMachine()

        XCTAssertThrowsError(try machine.markReadyForPairing()) { error in
            XCTAssertEqual(error as? DuoStateError, .invalidTransition)
        }
        XCTAssertEqual(machine.state, .uninitialized)
    }

    private func connectedMachine(peerKey: String) throws -> DuoStateMachine {
        var machine = DuoStateMachine()
        try machine.createLocalVault()
        try machine.markReadyForPairing()
        try machine.createInvitation(id: invitationID)
        try machine.establishConnection(peerKey: peerKey)
        return machine
    }
}
```

- [ ] **Step 2: Run the focused tests and verify the red state**

Run:

```bash
swift test --filter DuoStateMachineTests
```

Expected: compilation fails because `DuoStateMachine` and related types do not exist.

- [ ] **Step 3: Add the minimum two-seat state machine**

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
        guard state == .uninitialized else {
            throw DuoStateError.invalidTransition
        }
        state = .localVaultCreated
    }

    public mutating func markReadyForPairing() throws {
        guard state == .localVaultCreated else {
            throw DuoStateError.invalidTransition
        }
        state = .unpaired
    }

    public mutating func createInvitation(id: UUID) throws {
        guard state == .unpaired else {
            throw DuoStateError.invalidTransition
        }
        state = .invitationCreated(id: id)
    }

    public mutating func claimInvitation(id: UUID) throws {
        guard state == .unpaired else {
            throw DuoStateError.invalidTransition
        }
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

- [ ] **Step 4: Verify focused and full green suites**

Run:

```bash
swift test --filter DuoStateMachineTests
swift test
```

Expected: 6 focused tests pass; the complete suite has 19 tests and 0 failures.

- [ ] **Step 5: Commit Task 4**

```bash
git add Sources/PhantomCore/DuoStateMachine.swift Tests/PhantomCoreTests/DuoStateMachineTests.swift
git commit -m "feat: enforce two-seat pairing state"
```

## Completion Evidence

Run:

```bash
swift --version
swift test
git status --short
```

Expected:

- Swift reports version 6.3 or a compatible Swift 6 compiler.
- 19 tests execute with 0 failures.
- `git status --short` is empty.
- No source file imports SwiftUI, LocalAuthentication, Security, a database library, or a networking library.
