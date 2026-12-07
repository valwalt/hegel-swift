import Hegel
import Synchronization
import Testing

func generationSettings(testCases: UInt64 = 25) -> Settings {
    Settings(
        testCases: testCases,
        verbosity: .quiet,
        seed: .fixed(0xC0FFEE),
        database: .disabled,
        phases: [.generate],
    )
}

func searchSettings(testCases: UInt64 = 200) -> Settings {
    Settings(
        testCases: testCases,
        verbosity: .quiet,
        seed: .fixed(0xC0FFEE),
        database: .disabled,
    )
}

/// Reports what failing test cases print, at the engine's normal verbosity.
func reportSettings(testCases: UInt64 = 10) -> Settings {
    Settings(
        testCases: testCases,
        seed: .fixed(0xC0FFEE),
        database: .disabled,
    )
}

// MARK: - CapturedIssues

/// Keeps the issues a test expects out of its results, capturing what
/// `extract` finds in each.
///
/// Each test case the trait applies to starts with nothing captured.
final class CapturedIssues<Value: Sendable>: TestTrait, TestScoping {
    private let extract: @Sendable (Issue) -> Value?
    private let captured = Mutex<[Value]>([])

    init(_ extract: @escaping @Sendable (Issue) -> Value?) {
        self.extract = extract
    }

    /// What the expected issues held, in the order they were recorded.
    var values: [Value] {
        captured.withLock { $0 }
    }

    @concurrent
    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @concurrent @Sendable () async throws -> Void,
    ) async throws {
        captured.withLock { $0 = [] }
        let handling = IssueHandlingTrait.compactMapIssues { [self] issue in
            guard let value = extract(issue) else {
                return issue
            }
            captured.withLock { $0.append(value) }
            return nil
        }
        try await handling.provideScope(for: test, testCase: testCase, performing: function)
    }
}

extension CapturedIssues where Value == Issue {
    /// Captures the issues `isExpected` accepts.
    convenience init(where isExpected: @escaping @Sendable (Issue) -> Bool) {
        self.init { isExpected($0) ? $0 : nil }
    }
}

extension Issue {
    /// Whether Hegel annotated the issue with a reproduction, as it does each
    /// issue of a failing test case.
    var hasReproduction: Bool {
        comments.last?.rawValue.hasPrefix("Hegel reproduction: ") == true
    }
}

extension CapturedIssues where Value == [Comment] {
    /// What each captured failing test case printed, without its reproduction.
    var printedOutputs: [String] {
        values.map { $0.dropLast().map(\.rawValue).joined(separator: "\n") }
    }
}
