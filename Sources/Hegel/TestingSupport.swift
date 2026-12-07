import Synchronization
package import Testing

/// One exploration or replay attempt observed by Swift Testing.
package final class _HegelIssueContext: Sendable {
    enum Phase: Sendable {
        case exploring
        case replaying(reproduction: String)
    }

    package struct RecordedIssue: Sendable {
        package var origin: String
        package var description: String
    }

    private struct PrintedOutput {
        var lines: [String] = []
        var isFinished = false
    }

    let phase: Phase
    let owner: _HegelErrorReporter?
    private let fallbackOrigin: String
    private let firstIssue = Mutex<RecordedIssue?>(nil)
    private let printed = Mutex(PrintedOutput())
    private let stateMachineRules = Mutex<[String]?>(nil)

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

    /// Records a line the replayed test case printed.
    func recordPrintedLine(_ line: String) {
        printed.withLock { output in
            guard !output.isFinished else { return }
            output.lines.append(line)
        }
    }

    /// Stops recording printed lines as the test case completes. What libhegel
    /// prints then, the failure's diagnostic, would repeat the issue.
    func finishPrintedOutput() {
        printed.withLock { $0.isFinished = true }
    }

    /// What the replayed test case printed so far: its draws and notes.
    var printedOutput: String {
        printed.withLock { $0.lines.joined(separator: "\n") }
    }

    func beginStateMachine() {
        stateMachineRules.withLock { $0 = [] }
    }

    func recordStateMachineRule(_ name: StaticString) {
        let name = String(describing: name)
        stateMachineRules.withLock { $0?.append(name) }
    }

    var stateMachineRuleTrace: [String]? {
        stateMachineRules.withLock { $0 }
    }
}

/// Dynamically scoped state shared by Hegel's Swift Testing integration.
struct _HegelScope: Sendable {
    var settings: Settings?
    var databaseKey: String?
    var reproduction: String?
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
