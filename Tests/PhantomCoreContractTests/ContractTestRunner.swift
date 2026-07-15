import Darwin
import Foundation

@main
enum ContractTestRunner {
    static func main() async {
        let allTests = vaultAccessContractTests
            + pinRulesAndThrottleContractTests
            + vaultRepositoryContractTests
            + duoStateMachineContractTests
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
