import Foundation
import Hegel
import Synchronization
import Testing

private struct BoundaryFailure: Error, CustomStringConvertible {
    var value: Int

    var description: String {
        "Expected a value below 5, got \(value)."
    }
}

private let minimalIntegerReproduction = "AAEAAAAACgEAAAAF"
/// Draws 50 and 0 from `integers(in: 0...100)`, as `minimalIntegerReproduction` draws 5.
private let fiftyReproduction = "AAEAAAAACgEAAAAy"
private let zeroReproduction = "AAEAAAAACgEAAAAA"
private var minimalIntegerComment: [Comment] {
    ["Hegel reproduction: \(minimalIntegerReproduction)"]
}

@Suite
struct PropertyTests {
    @Test
    func `issue context preserves its first assertion`() {
        let context = _HegelIssueContext(fallbackOrigin: "property.swift:1")

        #expect(
            context.record(
                SourceLocation(
                    fileID: "Module/First.swift",
                    filePath: "/tmp/First.swift",
                    line: 12,
                    column: 34,
                ),
                description: "first",
            )
        )
        #expect(
            !context.record(
                SourceLocation(
                    fileID: "Module/Second.swift",
                    filePath: "/tmp/Second.swift",
                    line: 56,
                    column: 78,
                ),
                description: "second",
            )
        )
        #expect(context.recordedIssue?.origin == "Module/First.swift:12:34")
        #expect(context.recordedIssue?.description == "first")
    }

    @Test
    func `issue context falls back to the property origin`() {
        let context = _HegelIssueContext(fallbackOrigin: "property.swift:1")

        #expect(context.record(nil, description: "issue"))
        #expect(context.recordedIssue?.origin == "property.swift:1")
    }

    @Test
    func `requires the Hegel trait`() {
        let error = #expect(throws: HegelError.self) {
            try property { _ in }
        }
        #expect(error?.description == "`property` requires the `.hegel` trait.")
    }

    @Test(.hegel(generationSettings(testCases: 3)))
    func `rejects cases that violate assumptions`() throws {
        var attempts = 0
        var accepted: [Int] = []

        try property { tc in
            attempts += 1
            let value = try tc.draw(.integers(in: 0...1))
            try tc.assume(value == 1)
            accepted.append(value)
        }

        #expect(attempts > accepted.count)
        #expect(!accepted.isEmpty)
        #expect(accepted.allSatisfy { $0 == 1 })
    }

    @Test(.hegel(generationSettings(testCases: 1)))
    func `propagates errors thrown by assumptions`() {
        func condition() throws -> Bool {
            throw CancellationError()
        }

        #expect(throws: CancellationError.self) {
            try property { tc in
                try tc.assume(try condition())
            }
        }
    }

    @Suite
    struct RunErrorTests {
        private static let calls = Mutex(0)

        @Test(.hegel(generationSettings()))
        func `reports a failed health check`() {
            let error = #expect(throws: RunError.self) {
                try property { tc in
                    _ = try tc.draw(.integers(in: 0...100))
                    try tc.assume(false)
                }
            }
            #expect(error?.kind == .failedHealthCheck(.filterTooMuch))
        }

        @Test(.hegel(generationSettings()).suppressingHealthChecks(.all))
        func `reports an unsatisfiable property`() {
            let error = #expect(throws: RunError.self) {
                try property { tc in
                    _ = try tc.draw(.integers(in: 0...100))
                    try tc.assume(false)
                }
            }
            #expect(error?.kind == .unsatisfiable)
        }

        @Test(.hegel(reportSettings(testCases: 100)).nondeterminismStrictness(.error))
        func `reports a flaky property under the error strictness`() {
            Self.calls.withLock { $0 = 0 }
            let error = #expect(throws: RunError.self) {
                try property { tc in
                    let value = try tc.draw(.integers(in: 0...100))
                    let call = Self.calls.withLock { calls in
                        calls += 1
                        return calls
                    }
                    #expect(value <= 10 || !call.isMultiple(of: 3))
                }
            }
            #expect(error?.kind == .flaky)
        }
    }

    @Test(.hegel(generationSettings(testCases: 1)))
    func `propagates cancellation`() {
        #expect(throws: CancellationError.self) {
            try property { _ in
                throw CancellationError()
            }
        }
    }

    @Test(.hegel(generationSettings(testCases: 3)))
    func `rejects duplicate targeting labels`() throws {
        try property { tc in
            try tc.target(1, label: "size")
            #expect(throws: HegelError.self) {
                try tc.target(2, label: "size")
            }
        }
    }

    @Suite
    struct ThrownErrorTests {
        private static let issues = CapturedIssues(where: { $0.comments == minimalIntegerComment })

        @Test(ThrownErrorTests.issues, .hegel(searchSettings()))
        func `shrinks thrown errors`() throws {
            try property { tc in
                let value = try tc.draw(.integers(in: 0...100))
                guard value < 5 else {
                    throw BoundaryFailure(value: value)
                }
            }

            let issue = try #require(Self.issues.values.last)
            let failure = try #require(issue.error as? BoundaryFailure)
            #expect(failure.value == 5)
        }
    }

    @Suite
    struct ExpectationTests {
        private static let issues = CapturedIssues(where: { $0.comments == minimalIntegerComment })

        @Test(ExpectationTests.issues, .hegel(searchSettings()))
        func `shrinks Swift Testing expectations`() throws {
            try property { tc in
                let value = try tc.draw(.integers(in: 0...100))
                #expect(value < 5)
            }

            let issue = try #require(Self.issues.values.last)
            #expect(String(describing: issue).contains("< 5"))
        }
    }

    @Test(.hegel.reproducing(minimalIntegerReproduction))
    func `reports a reproduction that no longer fails`() {
        func reproductionError(_ property: (borrowing TestCase) throws -> Void) -> String? {
            let error = #expect(throws: HegelError.self) {
                try Hegel.property(property)
            }
            return error?.description
        }

        let passing = reproductionError { tc in
            let value = try tc.draw(.integers(in: 0...100))
            #expect(value == 5)
        }
        let rejecting = reproductionError { tc in
            try tc.assume(false)
        }
        let diverging = reproductionError { tc in
            _ = try tc.draw(.integers(in: 0...100))
            _ = try tc.draw(.integers(in: 0...100))
            throw BoundaryFailure(value: 0)
        }
        for description in [passing, rejecting, diverging] {
            #expect(description?.hasPrefix("No reproduction failed.") == true)
        }
    }

    @Test(.hegel.reproducing("not-a-reproduction"))
    func `rejects malformed reproductions`() {
        #expect(throws: HegelError.self) {
            try property { _ in }
        }
    }

    @Suite
    struct DatabaseTests {
        private static let issues = CapturedIssues(where: { $0.comments == minimalIntegerComment })
        private static let propertyCalls = Mutex(0)

        private static var path: String {
            FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "hegel-swift-\(ProcessInfo.processInfo.processIdentifier)"
                )
                .path
        }

        private static var settings: Settings {
            var settings = searchSettings()
            settings.database = .path(path)
            return settings
        }

        private static func runProperty() throws {
            try property { tc in
                propertyCalls.withLock { $0 += 1 }
                let value = try tc.draw(.integers(in: 0...100))
                guard value < 5 else {
                    throw BoundaryFailure(value: value)
                }
            }
        }

        @Test(
            .disabled("Hegel's Wasm backend does not support filesystem persistence.") {
                #if os(WASI)
                true
                #else
                false
                #endif
            },
            DatabaseTests.issues,
            .hegel(DatabaseTests.settings),
        )
        func `reuses persisted counterexamples`() throws {
            try? FileManager.default.removeItem(atPath: Self.path)
            defer {
                try? FileManager.default.removeItem(atPath: Self.path)
            }
            Self.propertyCalls.withLock { $0 = 0 }

            try Self.runProperty()
            let explorationCalls = Self.propertyCalls.withLock { $0 }

            Self.propertyCalls.withLock { $0 = 0 }
            try Self.runProperty()
            let reuseCalls = Self.propertyCalls.withLock { $0 }

            #expect(reuseCalls < explorationCalls)
            #expect(Self.issues.values.count == 2)
        }
    }

    @Suite
    struct NondeterminismTests {
        private struct Flake: Error {}

        private static let calls = Mutex(0)
        private static let issues = CapturedIssues(where: { $0.error is HegelError })

        @Test(
            NondeterminismTests.issues,
            .hegel(reportSettings(testCases: 100)),
        )
        func `reports a failure its replay misses from the run's report`() throws {
            Self.calls.withLock { $0 = 0 }

            try property { tc in
                let value = try tc.draw(.integers(in: 0...100))
                // Failing on every third call only, the property may pass
                // the replay that records its issues.
                let call = Self.calls.withLock { calls in
                    calls += 1
                    return calls
                }
                guard value <= 10 || !call.isMultiple(of: 3) else {
                    throw Flake()
                }
            }

            let issue = try #require(Self.issues.values.last)
            let description = try #require((issue.error as? HegelError)?.description)
            #expect(description.hasPrefix("The failure did not recur when replayed"))
            #expect(description.contains("Flake()"))
            let comments = issue.comments.map(\.rawValue)
            #expect(comments.first?.hasPrefix("let draw1 = ") == true)
            #expect(comments.contains { $0.hasPrefix("note: nondeterministic failure") })
            #expect(comments.last?.hasPrefix("Hegel reproduction: ") == true)
        }
    }

    @Suite(.serialized)
    struct ReportTests {
        private struct Failure: Error {}

        /// The comments of failing properties' issues: those annotated with a
        /// reproduction, and the boundary failures of a reproduced property.
        private static let reports = CapturedIssues { issue in
            issue.hasReproduction || issue.error is BoundaryFailure ? issue.comments : nil
        }

        @Test(ReportTests.reports, .hegel(reportSettings()))
        func `annotates an expectation with everything the failing test case printed`() throws {
            try property { tc in
                let value = try tc.draw(.integers(in: 0...100))
                #expect(value < 5)
                tc.note("checked \(value)")
            }

            // The run's report, unlike the replay, has seen the whole test case.
            #expect(Self.reports.printedOutputs == ["let draw1 = 5\nchecked 5"])
        }

        @Test(ReportTests.reports, .hegel.reproducing(minimalIntegerReproduction))
        func `annotates a reproduced failure without its reproduction`() throws {
            try property { tc in
                let value = try tc.draw(.integers(in: 0...100), named: "value")
                tc.note("checking \(value)")
                guard value < 5 else {
                    throw BoundaryFailure(value: value)
                }
            }

            #expect(Self.reports.values == [["let value1 = 5\nchecking 5"]])
        }

        @Test(
            ReportTests.reports,
            .hegel(reportSettings(testCases: 200)).reportMultipleFailures(),
        )
        func `reports each distinct failure with what it printed`() throws {
            try property { tc in
                let value = try tc.draw(.integers(in: 0...100))
                if value > 50 {
                    #expect(value <= 50)
                } else {
                    #expect(value <= 10)
                }
            }

            #expect(Set(Self.reports.printedOutputs) == ["let draw1 = 51", "let draw1 = 11"])
            #expect(Self.reports.printedOutputs.count == 2)
        }

        @Test(
            ReportTests.reports,
            .hegel.reproducing(minimalIntegerReproduction).reproducing(
                fiftyReproduction,
                zeroReproduction,
            ),
        )
        func `replays every reproduction it is given`() throws {
            try property { tc in
                let value = try tc.draw(.integers(in: 0...100), named: "value")
                guard value < 5 else {
                    throw BoundaryFailure(value: value)
                }
            }

            // The reproduction of 0 no longer fails, and is not reported.
            #expect(
                Self.reports.values == [["let value1 = 5"], ["let value1 = 50"]]
            )
        }

        @Test(ReportTests.reports, .hegel(reportSettings(testCases: 100)))
        func `reports an issue recorded before a failed assumption`() throws {
            try property { tc in
                let value = try tc.draw(.integers(in: 0...100))
                #expect(value < 50)
                try tc.assume(value < 50)
            }

            #expect(Self.reports.printedOutputs == ["let draw1 = 50"])
        }

        @Test(ReportTests.reports, .hegel(reportSettings()))
        func `numbers reported draws across clones`() throws {
            try property { tc in
                _ = try tc.draw(.constant(1))
                _ = try tc.draw(.constant(2), named: "count")
                do {
                    let clone = try tc.clone()
                    _ = try clone.draw(.constant(3))
                }
                _ = try tc.draw(.constant(4), named: "count")
                throw Failure()
            }

            #expect(
                Self.reports.printedOutputs == [
                    "let draw1 = 1\nlet count1 = 2\nlet draw2 = 3\nlet count2 = 4"
                ]
            )
        }

        @Test(ReportTests.reports, .hegel(reportSettings()))
        func `reports a value drawn inside a generator as part of it`() throws {
            let sums = Gen { tc in
                try tc.draw(.constant(1)) + tc.draw(.constant(2))
            }

            try property { tc in
                _ = try tc.draw(sums)
                throw Failure()
            }

            #expect(Self.reports.printedOutputs == ["let draw1 = 3"])
        }

        @Test(ReportTests.reports, .hegel(reportSettings()))
        func `reports nothing of a draw that throws`() throws {
            try property { tc in
                _ = try tc.draw(.constant(1))
                _ = try? tc.draw(.tuple(.constant(2), .constant(3).map { _ in throw Failure() }))
                _ = try tc.draw(.constant(4))
                throw Failure()
            }

            // The failed draw took its name before it threw.
            #expect(Self.reports.printedOutputs == ["let draw1 = 1\nlet draw3 = 4"])
        }
    }

    @Test(.hegel(generationSettings(testCases: 3)))
    func `formats notes only when they are reported`() throws {
        var formatted = false
        func message() -> String {
            formatted = true
            return "unreported"
        }

        try property { tc in
            tc.note(message())
        }
        #expect(!formatted)
    }
}
