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
        case .unlocked(.real):
            return realRepository
        case .unlocked(.decoy):
            return decoyRepository
        case .covered, .authenticating:
            throw VaultRepositoryRoutingError.vaultLocked
        }
    }
}
