import CHegel
import Testing

/// A failure a run reported.
struct RunFailure {
    var origin: String
    /// The blob that replays the failure, or nil when the run reproduced
    /// one it was given, or could not confirm a nondeterministic failure.
    var reproduction: String?
    /// What the failing test case printed: its draws and notes.
    var output: String
    /// How reliably a nondeterministic failure reproduced.
    var caveat: String?
    /// The failing test case's own description of its failure.
    var diagnostic: String?
}

enum RunSummary {
    case passed
    case failed([RunFailure])
    case error(RunError)
}

@safe
struct Run: ~Copyable {
    var context: Context
    var handle: OpaquePointer

    /// Starts a run that searches for a failure, or that replays
    /// `reproduction` until a replay fails.
    init(settings: borrowing CSettings, replaying reproduction: String? = nil) throws {
        let context = try Context()
        var handle: OpaquePointer?
        if let reproduction {
            try reproduction.withHegelString { reproduction in
                try context.check(
                    unsafe hegel_run_start_blob(
                        context.handle,
                        settings.handle,
                        reproduction,
                        hegel_output_stderr_callback(),
                        nil,
                        &handle,
                    )
                )
            }
        } else {
            try context.check(
                unsafe hegel_run_start(
                    context.handle,
                    settings.handle,
                    hegel_output_stderr_callback(),
                    nil,
                    &handle,
                )
            )
        }
        guard let handle = unsafe handle else {
            throw HegelError("Hegel returned an empty run handle.")
        }
        self.context = consume context
        unsafe self.handle = handle
    }

    deinit {
        _ = unsafe hegel_run_free(context.handle, handle)
    }

    mutating func next() throws -> TestCase? {
        var handle: OpaquePointer?
        try context.check(
            unsafe hegel_next_test_case(context.handle, self.handle, &handle)
        )
        guard let handle = unsafe handle else {
            return nil
        }
        do {
            return try unsafe TestCase(handle: handle)
        } catch {
            _ = unsafe hegel_test_case_free(context.handle, handle)
            throw error
        }
    }

    func summary() throws -> RunSummary {
        var result: OpaquePointer?
        try context.check(
            unsafe hegel_run_result(context.handle, handle, &result)
        )
        guard let result = unsafe result else {
            throw HegelError("Hegel returned an empty run result.")
        }
        defer {
            _ = unsafe hegel_run_result_free(context.handle, result)
        }

        var status = HEGEL_RUN_STATUS_ERROR
        try context.check(
            unsafe hegel_run_result_status(context.handle, result, &status)
        )
        switch status {
        case HEGEL_RUN_STATUS_PASSED:
            return .passed
        case HEGEL_RUN_STATUS_FAILED:
            return .failed(try unsafe failures(in: result))
        case HEGEL_RUN_STATUS_ERROR:
            return .error(try unsafe error(in: result))
        default:
            throw HegelError("Hegel returned an unknown run status.")
        }
    }

    private func error(in result: OpaquePointer) throws -> RunError {
        var message: UnsafePointer<hegel_string_t>?
        var kind = HEGEL_RUN_ERROR_NONE
        var healthCheck: UInt32 = 0
        try context.check(unsafe hegel_run_result_error(context.handle, result, &message))
        try context.check(
            unsafe hegel_run_result_error_kind(context.handle, result, &kind, &healthCheck)
        )
        let description =
            unsafe message.map { unsafe String($0.pointee) }
            ?? "Hegel ended the run without an error message."
        switch kind {
        case HEGEL_RUN_ERROR_HEALTH_CHECK:
            return RunError(
                .failedHealthCheck(Settings.HealthChecks(rawValue: healthCheck)),
                description: description,
            )
        case HEGEL_RUN_ERROR_FLAKY, HEGEL_RUN_ERROR_NONDETERMINISTIC:
            return RunError(.flaky, description: description)
        case HEGEL_RUN_ERROR_UNSATISFIABLE:
            return RunError(.unsatisfiable, description: description)
        default:
            return RunError(.other, description: description)
        }
    }

    private func failures(in result: OpaquePointer) throws -> [RunFailure] {
        var count = 0
        try context.check(
            unsafe hegel_run_result_failure_count(context.handle, result, &count)
        )
        guard count > 0 else {
            throw HegelError("Hegel reported a failed run without a counterexample.")
        }
        return try (0..<count).map { index in
            try unsafe failure(at: index, in: result)
        }
    }

    private func failure(at index: Int, in result: OpaquePointer) throws -> RunFailure {
        var failure: OpaquePointer?
        try context.check(
            unsafe hegel_run_result_failure(context.handle, result, index, &failure)
        )
        guard let failure = unsafe failure else {
            throw HegelError("Hegel returned an empty failure.")
        }
        defer {
            _ = unsafe hegel_failure_free(context.handle, failure)
        }

        var origin = unsafe hegel_string_t(data: nil, len: 0)
        try context.check(
            unsafe hegel_failure_origin(context.handle, failure, &origin)
        )
        return RunFailure(
            origin: unsafe String(origin),
            reproduction: try unsafe string {
                unsafe hegel_failure_reproduction_blob($0, failure, $1)
            },
            output: try unsafe string { unsafe hegel_failure_output($0, failure, $1) } ?? "",
            caveat: try unsafe string { unsafe hegel_failure_caveat($0, failure, $1) },
            diagnostic: try unsafe string { unsafe hegel_failure_diagnostic($0, failure, $1) },
        )
    }

    /// Reads an optional string the failure lends.
    private func string(
        _ read: (OpaquePointer?, UnsafeMutablePointer<UnsafePointer<hegel_string_t>?>) ->
            hegel_result_t
    ) throws -> String? {
        var string: UnsafePointer<hegel_string_t>?
        try context.check(unsafe read(context.handle, &string))
        return unsafe string.map { unsafe String($0.pointee) }
    }
}

/// Searches for a counterexample to a synchronous throwing Swift Testing property.
///
/// Draw values from the borrowed test case. Swift Testing issues and errors
/// escaping `property` mark that case as interesting. Hegel shrinks the case,
/// then reports the native issue or rethrows the original error from its final
/// replay. Apply the `.hegel` trait to the containing test or suite.
public func property(
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ property: (borrowing TestCase) throws -> Void,
) throws {
    let runner = try PropertyRunner(fileID: fileID, line: line)
    try runner.run(property)
}

/// Searches for a counterexample to an asynchronous throwing Swift Testing property.
///
/// Draw values from the borrowed test case. Swift Testing issues and errors
/// escaping `property` mark that case as interesting. Hegel shrinks the case,
/// then reports the native issue or rethrows the original error from its final
/// replay. Apply the `.hegel` trait to the containing test or suite.
public func property(
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ property: (borrowing TestCase) async throws -> Void,
) async throws {
    let runner = try PropertyRunner(fileID: fileID, line: line)
    try await runner.run(property)
}

/// A failure a run reported, to replay so that Swift Testing records its issues.
private struct Replay {
    var failure: RunFailure
    /// The blob that replays the failure: its own, or the one its run
    /// reproduced. Nil for a nondeterministic failure the run could not confirm.
    var reproduction: String?
}

/// Why a replay did not reproduce the failure the run reported.
private struct ReplayMiss: Error {
    var reason: String
}

private let unconfirmed = """
    Hegel could not confirm the failure well enough to replay it, so the property \
    may be nondeterministic.
    """

#if os(WASI)
@concurrent
private func prepareAttempt() async {}
#endif

@safe
private struct PropertyRunner: ~Copyable {
    var origin: String
    var scope: _HegelScope
    var settings: CSettings

    init(fileID: StaticString, line: UInt) throws {
        let scope = _HegelScope.current
        guard Test.current != nil else {
            throw HegelError("`property` must be called from a Swift Testing test.")
        }
        guard let databaseKey = scope.databaseKey, scope.errorReporter != nil else {
            throw HegelError("`property` requires the `.hegel` trait.")
        }
        let settings = try CSettings(
            scope.settings ?? .init(),
            databaseKey: databaseKey,
            testLocation: scope.testLocation,
        )
        self.origin = "\(fileID):\(line)"
        self.scope = scope
        self.settings = consume settings
    }

    // Swift Testing records an issue the moment it happens, and a run only
    // knows the report of a failure once it ends. So the run explores with
    // issues suppressed, and each failure it reports is replayed once more
    // to record its native issues, annotated with the run's report.

    consuming func run(
        _ property: (borrowing TestCase) throws -> Void
    ) throws {
        var replays: [Replay] = []
        for reproduction in runs {
            var run = try Run(settings: settings, replaying: reproduction)
            while let testCase = try run.next() {
                try attempt().run(consume testCase, property)
            }
            replays += try self.replays(after: run, replaying: reproduction)
        }
        try requireReproduced(replays)
        for replay in replays {
            let attempt = replayAttempt(of: replay.failure)
            guard let reproduction = replay.reproduction else {
                attempt.report(replay.failure, missedBecause: unconfirmed)
                continue
            }
            do {
                try attempt.run(makeReplay(reproduction, settings: settings), property)
            } catch let miss as ReplayMiss {
                attempt.report(replay.failure, missedBecause: miss.reason)
            }
        }
    }

    consuming func run(
        _ property: (borrowing TestCase) async throws -> Void
    ) async throws {
        var replays: [Replay] = []
        for reproduction in runs {
            var run = try Run(settings: settings, replaying: reproduction)
            while let testCase = try run.next() {
                #if os(WASI)
                // Prevent synchronous async completions from growing the Wasm stack.
                await prepareAttempt()
                #endif
                try await attempt().run(consume testCase, property)
            }
            replays += try self.replays(after: run, replaying: reproduction)
        }
        try requireReproduced(replays)
        for replay in replays {
            let attempt = replayAttempt(of: replay.failure)
            guard let reproduction = replay.reproduction else {
                attempt.report(replay.failure, missedBecause: unconfirmed)
                continue
            }
            do {
                try await attempt.run(makeReplay(reproduction, settings: settings), property)
            } catch let miss as ReplayMiss {
                attempt.report(replay.failure, missedBecause: miss.reason)
            }
        }
    }

    /// One search, or one replay of each reproduction the test was given.
    private var runs: [String?] {
        scope.reproductions.isEmpty ? [nil] : scope.reproductions
    }

    /// The failures a run reported, each with the blob that replays it.
    private func replays(
        after run: borrowing Run,
        replaying reproduction: String?,
    ) throws -> [Replay] {
        switch try run.summary() {
        case .passed:
            return []
        case .error(let error):
            throw error
        case .failed(let failures):
            if try settings.shouldPrintReproduction() {
                for case let reproduction? in failures.map(\.reproduction) {
                    print("@Test(.hegel.reproducing(\(String(reflecting: reproduction))))")
                }
            }
            // A failure reproduced from a blob carries none, as the test holds it.
            return failures.map {
                Replay(failure: $0, reproduction: $0.reproduction ?? reproduction)
            }
        }
    }

    private func requireReproduced(_ replays: [Replay]) throws {
        guard scope.reproductions.isEmpty || !replays.isEmpty else {
            throw HegelError(
                """
                No reproduction failed. The failure may have been fixed, or a \
                nondeterministic one may not have recurred within the replay budget. \
                Re-run to retry, or remove `.reproducing` once the failure is fixed.
                """
            )
        }
    }

    private func attempt() -> PropertyAttempt {
        PropertyAttempt(scope: scope, origin: origin, phase: .exploring)
    }

    private func replayAttempt(of failure: RunFailure) -> PropertyAttempt {
        let report = FailureReport(
            output: failure.output,
            caveat: failure.caveat,
            reproduction: failure.reproduction,
        )
        return PropertyAttempt(scope: scope, origin: failure.origin, phase: .replaying(report))
    }
}

private struct PropertyAttempt {
    typealias Phase = _HegelIssueContext.Phase

    var scope: _HegelScope
    var issueContext: _HegelIssueContext
    var origin: String
    var phase: Phase

    init(
        scope: _HegelScope,
        origin: String,
        phase: Phase,
    ) {
        let issueContext = _HegelIssueContext(
            phase: phase,
            owner: scope.errorReporter,
            fallbackOrigin: origin,
        )
        var scope = scope
        scope.issueContext = issueContext
        self.scope = scope
        self.issueContext = issueContext
        self.origin = origin
        self.phase = phase
    }

    func run(
        _ testCase: consuming TestCase,
        _ property: (borrowing TestCase) throws -> Void,
    ) throws {
        let error: (any Error)?
        do {
            try _HegelScope.$current.withValue(scope) {
                try property(testCase)
            }
            error = nil
        } catch let caughtError {
            error = caughtError
        }
        try complete(consume testCase, after: error)
    }

    func run(
        _ testCase: consuming TestCase,
        _ property: (borrowing TestCase) async throws -> Void,
    ) async throws {
        let error: (any Error)?
        do {
            try await _HegelScope.$current.withValue(scope) {
                try await property(testCase)
            }
            error = nil
        } catch let caughtError {
            error = caughtError
        }
        try complete(consume testCase, after: error)
    }

    private func complete(
        _ testCase: consuming TestCase,
        after error: (any Error)?,
    ) throws {
        if let error = error as? CancellationError {
            throw error
        }
        var error = error
        if error is LoopDone {
            error = nil
        } else if case .invalid? = error as? TestControl, issueContext.hasRecordedIssue {
            // An issue recorded before an assumption failed still fails the case.
            error = nil
        }
        switch phase {
        case .exploring:
            let status: TestStatus
            if let control = error as? TestControl {
                switch control {
                case .invalid:
                    status = .invalid
                case .overrun:
                    status = .overrun
                }
            } else if error != nil || issueContext.hasRecordedIssue {
                status = .interesting(failure(of: testCase, after: error))
            } else {
                status = .valid
            }
            try testCase.complete(status)

        case .replaying:
            if let control = error as? TestControl {
                switch control {
                case .invalid:
                    try testCase.complete(.invalid)
                    throw ReplayMiss(
                        reason:
                            "The failure's replay was rejected, so the property may be nondeterministic."
                    )
                case .overrun:
                    try testCase.complete(.overrun)
                    throw ReplayMiss(
                        reason:
                            "The failure's replay drew differently, so the property may be nondeterministic."
                    )
                }
            }
            if let error {
                try testCase.complete(.interesting(failure(of: testCase, after: error)))
                guard !issueContext.hasRecordedIssue else {
                    return
                }
                guard let errorReporter = scope.errorReporter else {
                    throw error
                }
                _HegelScope.$current.withValue(scope) {
                    errorReporter(error)
                }
                return
            }
            if issueContext.hasRecordedIssue {
                try testCase.complete(.interesting(failure(of: testCase, after: nil)))
                return
            }
            try testCase.complete(.valid)
            throw ReplayMiss(
                reason:
                    "The failure did not recur when replayed, so the property may be nondeterministic."
            )
        }
    }

    /// Records a failure no replay recorded, from what the run kept of it.
    func report(_ failure: RunFailure, missedBecause reason: String) {
        let diagnostic = failure.diagnostic ?? "It failed at \(failure.origin)."
        let error = HegelError("\(reason)\n\(diagnostic)")
        _HegelScope.$current.withValue(scope) {
            scope.errorReporter?(error)
        }
    }

    /// Describes a failing attempt, rendering only what libhegel will use.
    private func failure(
        of testCase: borrowing TestCase,
        after error: (any Error)?,
    ) -> TestFailure {
        // The first recorded issue identifies the bug, as it does for Swift Testing.
        let origin: String
        let message: String
        if let issue = issueContext.recordedIssue {
            origin = issue.origin
            message = issue.description
        } else if let error {
            origin = self.origin
            message = "Caught error: \(String(reflecting: error))"
        } else {
            preconditionFailure("A failing attempt records an issue or throws an error.")
        }
        return TestFailure(
            origin: origin,
            summary: testCase.wantsOutput ? summaryLine("\(origin): \(message)") : nil,
            detail: testCase.wantsDetail ? message : nil,
        )
    }
}

/// Cuts a message to its first line, as libhegel requires of a failure summary.
private func summaryLine(_ message: String) -> String {
    let lines = message.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    guard lines.count > 1 else {
        return message
    }
    return "\(lines[0]) …"
}

/// Starts a single replay of a failure the run reported, whose output the
/// run's report already holds.
func makeReplay(_ reproduction: String, settings: borrowing CSettings) throws -> TestCase {
    let context = try Context()
    var handle: OpaquePointer?
    try reproduction.withHegelString { reproduction in
        try context.check(
            unsafe hegel_test_case_from_blob(
                context.handle,
                settings.handle,
                reproduction,
                nil,
                nil,
                &handle,
            )
        )
    }
    guard let handle = unsafe handle else {
        throw HegelError("Hegel returned an empty replay test case.")
    }
    do {
        return try unsafe TestCase(handle: handle)
    } catch {
        _ = unsafe hegel_test_case_free(context.handle, handle)
        throw error
    }
}
