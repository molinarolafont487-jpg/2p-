let contractHarnessContractTests: [ContractTest] = [
    ContractTest(name: "contract selector returns every test without a filter") {
        let tests = selectorFixtureTests()

        let selected = try selectContractTests(tests, matching: nil)

        try expectEqual(selected.map(\.name), tests.map(\.name))
    },
    ContractTest(name: "contract selector matches case-insensitive substrings") {
        let tests = selectorFixtureTests()

        let selected = try selectContractTests(tests, matching: "LOCK")

        try expectEqual(selected.map(\.name), ["vault rejects locked access"])
    },
    ContractTest(name: "contract selector rejects a filter with no matches") {
        let filter = "__definitely_no_match__"
        let error = capturedError {
            _ = try selectContractTests(selectorFixtureTests(), matching: filter)
        }

        try expectEqual(
            error as? ContractTestSelectionError,
            Optional(ContractTestSelectionError.noTestsMatched(filter))
        )
    }
]

private func selectorFixtureTests() -> [ContractTest] {
    [
        ContractTest(name: "vault rejects locked access") {},
        ContractTest(name: "duo invitation verifies one peer") {}
    ]
}
