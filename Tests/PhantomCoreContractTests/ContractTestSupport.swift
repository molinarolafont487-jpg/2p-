struct ContractTest: Sendable {
    let name: String
    let body: @Sendable () async throws -> Void
}

struct ContractTestFailure: Error, Sendable, CustomStringConvertible {
    let description: String
}

enum ContractTestSelectionError: Error, Sendable, Equatable, CustomStringConvertible {
    case noTestsMatched(String)

    var description: String {
        switch self {
        case let .noTestsMatched(filter):
            return "no contract tests matched filter '\(filter)'"
        }
    }
}

func selectContractTests(
    _ tests: [ContractTest],
    matching filter: String?
) throws -> [ContractTest] {
    guard let filter else { return tests }
    let matches = tests.filter {
        $0.name.localizedCaseInsensitiveContains(filter)
    }
    guard !matches.isEmpty else {
        throw ContractTestSelectionError.noTestsMatched(filter)
    }
    return matches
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
