import Hegel
import Synchronization
import Testing

@Suite
struct StateMachineTests {
    @Test(.hegel(generationSettings()))
    func `always checked invariants observe every intermediate state`() async throws {
        try await property { tc in
            try await tc.run(AlwaysCheckedMachine())
        }
    }

    private struct AlwaysCheckedMachine: StateMachine {
        final class Observation {
            var steps = 0
        }

        var steps = 0
        var observed = Observation()

        static var rules: Rules {
            rule("step") { machine, _ in
                #expect(machine.observed.steps == machine.steps)
                machine.steps += 1
            }
        }

        static var invariants: Invariants {
            invariant("observe", alwaysCheck: true) { machine in
                machine.observed.steps = machine.steps
            }
        }
    }

    @Test(.hegel(generationSettings()))
    func `invariants can draw from the test case`() async throws {
        try await property { tc in
            try await tc.run(ContextInvariantMachine())
        }
    }

    @Suite
    struct RejectedRuleTests {
        private struct Counts {
            var attempts = 0
            var continuations = 0
        }

        private static let counts = Mutex(Counts())

        @Test(.hegel(generationSettings(testCases: 50)))
        func `rejected rules stop executing without failing the run`() async throws {
            Self.counts.withLock { $0 = Counts() }

            try await property { tc in
                try await tc.run(Machine())
            }

            let counts = Self.counts.withLock { $0 }
            #expect(counts.attempts > 0)
            #expect(counts.continuations == 0)
        }

        private struct Machine: StateMachine {
            static var rules: Rules {
                rule("reject") { _, tc in
                    RejectedRuleTests.counts.withLock { $0.attempts += 1 }
                    try tc.assume(false)
                    RejectedRuleTests.counts.withLock { $0.continuations += 1 }
                }
            }
        }
    }

    @Suite
    struct InitialInvariantTests {
        private struct Failure: Error {}

        private static let capturedIssue = Mutex<Issue?>(nil)

        @Test(
            .compactMapIssues { issue in
                guard issue.error is Failure else {
                    return issue
                }
                InitialInvariantTests.capturedIssue.withLock { $0 = issue }
                return nil
            },
            .hegel(reportSettings()),
        )
        func `reports failures from the initial invariant check`() async throws {
            Self.capturedIssue.withLock { $0 = nil }

            try await property { tc in
                try await tc.run(Machine())
            }

            let issue = try #require(Self.capturedIssue.withLock { $0 })
            #expect(
                issue.comments.first == """
                    Checking invariants on the initial state.
                    Invariant fails initially failed:
                    """
            )
        }

        private struct Machine: StateMachine {
            static var rules: Rules {
                rule("unreachable") { _, _ in }
            }

            static var invariants: Invariants {
                invariant("fails initially") { _ in
                    throw Failure()
                }
            }
        }
    }

    @Suite
    struct ShrinkingTests {
        private struct Failure: Error {
            var steps: Int
        }

        private struct CapturedFailure {
            var issue: Issue
            var failure: Failure
        }

        private static let capturedFailure = Mutex<CapturedFailure?>(nil)

        @Test(
            .compactMapIssues { issue in
                guard let failure = issue.error as? Failure else {
                    return issue
                }
                ShrinkingTests.capturedFailure.withLock {
                    $0 = CapturedFailure(issue: issue, failure: failure)
                }
                return nil
            },
            .hegel(reportSettings(testCases: 200)),
        )
        func `shrinks rule sequences and reports each step`() async throws {
            Self.capturedFailure.withLock { $0 = nil }

            try await property { tc in
                try await tc.run(Machine())
            }

            let captured = try #require(Self.capturedFailure.withLock { $0 })
            #expect(captured.failure.steps == 3)
            // Each rule body reports its draws beneath its step, numbered afresh.
            #expect(
                captured.issue.comments.first == """
                    Checking invariants on the initial state.
                    Step 1: increment {
                      let amount1 = 1
                    }
                    Step 2: increment {
                      let amount1 = 1
                    }
                    Step 3: increment {
                      let amount1 = 1
                    }
                    Rule increment failed:
                    """
            )
        }

        private struct Machine: StateMachine {
            var steps = 0

            static var rules: Rules {
                rule("increment") { machine, tc in
                    machine.steps += try tc.draw(.integers(in: 1...1), named: "amount")
                    guard machine.steps < 3 else {
                        throw Failure(steps: machine.steps)
                    }
                }
            }

            static var invariants: Invariants {
                invariant("counts up") { machine in
                    #expect(machine.steps >= 0)
                }
            }
        }
    }

    @Suite
    struct ExpectationTests {
        private static let capturedComments = Mutex<[Comment]?>(nil)

        @Test(
            .compactMapIssues { issue in
                let reproduction = issue.comments.last?.rawValue.hasPrefix("Hegel reproduction: ")
                guard reproduction == true else {
                    return issue
                }
                ExpectationTests.capturedComments.withLock { $0 = issue.comments }
                return nil
            },
            .hegel(reportSettings(testCases: 200)),
        )
        func `reports the whole step an expectation failed in`() async throws {
            Self.capturedComments.withLock { $0 = nil }

            try await property { tc in
                try await tc.run(Machine())
            }

            // The expectation fails before its step ends, yet the report has
            // the step's draws and the lines that close it.
            let comments = try #require(Self.capturedComments.withLock { $0 })
            #expect(
                comments.first == """
                    Step 1: increment {
                      let amount1 = 1
                    }
                    Step 2: increment {
                      let amount1 = 1
                    }
                    Step 3: increment {
                      let amount1 = 1
                    }
                    Rule increment failed:
                    """
            )
        }

        private struct Machine: StateMachine {
            var steps = 0

            static var rules: Rules {
                rule("increment") { machine, tc in
                    machine.steps += try tc.draw(.integers(in: 1...1), named: "amount")
                    #expect(machine.steps < 3)
                }
            }
        }
    }

    #if HegelMacros
    @Test(.hegel(searchSettings()))
    func `macro derives state-machine descriptors`() async throws {
        try await property { tc in
            try await tc.run(MacroPoolMachine())
        }
    }
    #endif
}

private struct ContextInvariantMachine: StateMachine {
    static var rules: Rules {
        rule("no-op") { _, _ in }
    }

    static var invariants: Invariants {
        invariant("draws a value") { _, tc in
            let value = try tc.draw(.integers(in: 1...1))
            #expect(value == 1)
        }
    }
}

#if HegelMacros
@StateMachine
private struct MacroPoolMachine: ~Copyable {
    var expected: [Int] = []
    var values = Pool<Int>()

    @Rule
    mutating func add(tc: borrowing TestCase) throws {
        let value = try tc.draw(.integers(in: 0...10))
        try tc.add(value, to: &values)
        expected.append(value)
    }

    @Rule
    mutating func reuse(tc: borrowing TestCase) throws {
        let value = try tc.draw(from: values)
        #expect(expected.contains(value))
    }

    @Invariant
    func `pool mirrors model`() {
        #expect(values.count == expected.count)
        #expect(values.isEmpty == expected.isEmpty)
    }
}
#endif
