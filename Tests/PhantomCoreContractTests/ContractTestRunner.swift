import Darwin
import Foundation

@main
enum ContractTestRunner {
    static func main() async {
        let allTests = vaultAccessContractTests
            + pinRulesAndThrottleContractTests
            + vaultRepositoryContractTests
            + duoStateMachineContractTests
            + contractHarnessContractTests
        let filter = CommandLine.arguments.dropFirst().first
        let tests: [ContractTest]
        do {
            tests = try selectContractTests(allTests, matching: filter)
        } catch {
            print("Contract test selection failed: \(error)")
            exit(EXIT_FAILURE)
        }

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
