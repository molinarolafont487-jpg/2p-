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

        try expectEqual(await real.snapshot().records, [realRecord])
        try expectEqual(await decoy.snapshot().records, [decoyRecord])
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
        let realRecord = VaultRecord(id: UUID(), encryptedPayload: Data([1]))
        let decoyRecord = VaultRecord(id: UUID(), encryptedPayload: Data([2]))
        let real = RepositorySpy(records: [realRecord])
        let decoy = RepositorySpy(records: [decoyRecord])
        let router = VaultRepositoryRouter(realRepository: real, decoyRepository: decoy)
        let attemptedRecord = VaultRecord(id: UUID(), encryptedPayload: Data([255]))

        for state in [VaultAccessState.covered, .authenticating] {
            let saveError = await capturedAsyncError {
                try await router.save(attemptedRecord, accessState: state)
            }
            try expectEqual(
                saveError as? VaultRepositoryRoutingError,
                Optional(VaultRepositoryRoutingError.vaultLocked)
            )

            let recordsError = await capturedAsyncError {
                _ = try await router.records(accessState: state)
            }
            try expectEqual(
                recordsError as? VaultRepositoryRoutingError,
                Optional(VaultRepositoryRoutingError.vaultLocked)
            )
        }

        let realSnapshot = await real.snapshot()
        try expectEqual(realSnapshot.readCallCount, 0)
        try expectEqual(realSnapshot.writeCallCount, 0)
        try expectEqual(realSnapshot.records, [realRecord])

        let decoySnapshot = await decoy.snapshot()
        try expectEqual(decoySnapshot.readCallCount, 0)
        try expectEqual(decoySnapshot.writeCallCount, 0)
        try expectEqual(decoySnapshot.records, [decoyRecord])
    }
]

private struct RepositorySpySnapshot: Equatable {
    let records: [VaultRecord]
    let readCallCount: Int
    let writeCallCount: Int
}

private actor RepositorySpy: VaultRepository {
    private var stored: [VaultRecord]
    private var readCallCount = 0
    private var writeCallCount = 0

    init(records: [VaultRecord] = []) { stored = records }

    func save(_ record: VaultRecord) async {
        writeCallCount += 1
        stored.append(record)
    }

    func records() async -> [VaultRecord] {
        readCallCount += 1
        return stored
    }

    func snapshot() -> RepositorySpySnapshot {
        RepositorySpySnapshot(
            records: stored,
            readCallCount: readCallCount,
            writeCallCount: writeCallCount
        )
    }
}
