import Synchronization
package import Testing

/// One exploration or replay attempt observed by Swift Testing.
package final class _HegelIssueContext: Sendable {
    enum Phase: Sendable {
        case exploring
        case replaying(FailureReport)
    }

    package struct RecordedIssue: Sendable {
        package var origin: String
        package var description: String
    }

    let phase: Phase
    let owner: _HegelErrorReporter?
    private let fallbackOrigin: String
    private let firstIssue = Mutex<RecordedIssue?>(nil)

    init(
        phase: Phase,
        owner: _HegelErrorReporter?,
        fallbackOrigin: String,
    ) {
        self.phase = phase
        self.owner = owner
        self.fallbackOrigin = fallbackOrigin
    }

    package convenience init(fallbackOrigin: String) {
        self.init(
            phase: .exploring,
            owner: nil,
            fallbackOrigin: fallbackOrigin,
        )
    }

    /// Records an issue and returns whether it was the first for this attempt.
    package func record(_ sourceLocation: SourceLocation?, description: String) -> Bool {
        let origin = sourceLocation.map { "\($0.fileID):\($0.line):\($0.column)" } ?? fallbackOrigin
        return firstIssue.withLock { firstIssue in
            guard firstIssue == nil else { return false }
            firstIssue = RecordedIssue(origin: origin, description: description)
            return true
        }
    }

    package var recordedIssue: RecordedIssue? {
        firstIssue.withLock { $0 }
    }

    var hasRecordedIssue: Bool {
        recordedIssue != nil
    }
}

/// What a run reported of a failure, for the issues its replay records.
struct FailureReport: Sendable {
    /// What the failing test case printed: its draws and notes.
    var output: String
    /// How reliably a nondeterministic failure reproduced.
    var caveat: String?
    /// The blob that replays the failure, or nil when the run reproduced
    /// one it was given.
    var reproduction: String?
}

/// Where a test is defined, which Hegel reports its verdict against when it
/// runs under Antithesis.
package struct TestLocation: Sendable {
    var file: String
    var line: Int
    /// The module and the suites enclosing the test, separated by dots.
    var enclosingName: String
    var function: String

    init(_ test: Test) {
        file = test.sourceLocation.filePath
        line = test.sourceLocation.line
        enclosingName = ([test.id.moduleName] + test.id.nameComponents.dropLast())
            .joined(separator: ".")
        function = test.name
    }
}

/// Dynamically scoped state shared by Hegel's Swift Testing integration.
struct _HegelScope: Sendable {
    var settings: Settings?
    var databaseKey: String?
    var testLocation: TestLocation?
    var reproductions: [String] = []
    var errorReporter: _HegelErrorReporter?
    var issueContext: _HegelIssueContext?

    @TaskLocal
    static var current = Self()
}

/// Turns a minimized error into a native Swift Testing issue.
final class _HegelErrorReporter: Sendable {
    private let report: @Sendable (any Error) -> Void

    init(_ report: @escaping @Sendable (any Error) -> Void) {
        self.report = report
    }

    func callAsFunction(_ error: any Error) {
        report(error)
    }
}
