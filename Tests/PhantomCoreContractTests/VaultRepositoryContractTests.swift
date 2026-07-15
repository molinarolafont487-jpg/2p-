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
