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
