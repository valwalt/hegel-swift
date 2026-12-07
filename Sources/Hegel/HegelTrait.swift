public import Testing

private struct ParameterizedHegelTestError: Error, CustomStringConvertible {
    var description: String {
        "Hegel does not support Swift Testing parameterized tests. Draw arguments from the Hegel test case instead."
    }
}

/// Configures Hegel properties and integrates their failures with Swift Testing.
public struct HegelTrait: TestTrait, SuiteTrait, TestScoping {
    private var settings: Settings?
    private var reproductions: [String] = []

    fileprivate init(settings: Settings? = nil) {
        self.settings = settings
    }

    private var configuredSettings: Settings {
        get { settings ?? Settings() }
        set { settings = newValue }
    }

    public var isRecursive: Bool {
        true
    }

    public func prepare(for test: Test) async throws {
        guard !test.isParameterized else {
            throw ParameterizedHegelTestError()
        }
    }

    public func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @concurrent @Sendable () async throws -> Void,
    ) async throws {
        let errorReporter = _HegelErrorReporter { error in
            Issue.record(error, sourceLocation: test.sourceLocation)
        }
        let issueHandler: IssueHandlingTrait = .compactMapIssues { issue in
            guard issue.isFailure else {
                return issue
            }

            if let context = _HegelScope.current.issueContext {
                // Nested traits see the same issue. Only the scope that owned
                // this property attempt may consume or annotate it.
                guard context.owner === errorReporter else {
                    return issue
                }
                let isFirst = context.record(
                    issue.sourceLocation,
                    description: String(describing: issue),
                )
                switch context.phase {
                case .exploring:
                    return nil
                case .replaying(let report):
                    guard isFirst else {
                        return nil
                    }
                    return issue.withHegelContext(report)
                }
            }

            return issue
        }

        var scope = _HegelScope.current
        if let settings {
            scope.settings = (scope.settings ?? Settings()).merging(settings)
        }
        scope.databaseKey = test.id.description
        scope.testLocation = TestLocation(test)
        // The innermost trait with reproductions replays them.
        scope.reproductions = reproductions.isEmpty ? scope.reproductions : reproductions
        scope.errorReporter = errorReporter
        try await _HegelScope.$current.withValue(scope) {
            try await issueHandler.provideScope(
                for: test,
                testCase: testCase,
                performing: function,
            )
        }
    }
}

extension HegelTrait {
    /// Selects an engine profile, with suite and test overrides applied over it.
    public consuming func profile(_ name: String) -> Self {
        configuredSettings.profile = name
        return self
    }

    /// Prints a copy-pasteable reproduction trait after a failing search.
    public consuming func printReproduction(_ enabled: Bool = true) -> Self {
        configuredSettings.printReproduction = enabled
        return self
    }

    /// Prints recorded event statistics at the end of the run.
    public consuming func showStatistics(_ enabled: Bool = true) -> Self {
        configuredSettings.showStatistics = enabled
        return self
    }

    /// Sets the maximum number of valid test cases.
    public consuming func testCases(_ testCases: UInt64) -> Self {
        configuredSettings.testCases = testCases
        return self
    }

    /// Sets the amount of engine diagnostic output.
    public consuming func verbosity(_ verbosity: Settings.Verbosity) -> Self {
        configuredSettings.verbosity = verbosity
        return self
    }

    /// Sets a fixed seed, or `nil` to choose one at run time.
    public consuming func seed(_ seed: UInt64?) -> Self {
        configuredSettings.seed = seed.map(Settings.Seed.fixed) ?? .automatic
        return self
    }

    /// Controls whether unseeded runs derive stable seeds from test identifiers.
    public consuming func derandomize(_ derandomize: Bool?) -> Self {
        configuredSettings.derandomize = derandomize
        return self
    }

    /// Sets where Hegel persists and reuses interesting examples.
    public consuming func database(_ database: Settings.Database) -> Self {
        configuredSettings.database = database
        return self
    }

    /// Sets the property-test lifecycle phases to run.
    public consuming func phases(_ phases: Settings.Phases) -> Self {
        configuredSettings.phases = phases
        return self
    }

    /// Suppresses the given health checks, or inherits with `nil`.
    public consuming func suppressingHealthChecks(
        _ healthChecks: Settings.HealthChecks?
    ) -> Self {
        configuredSettings.suppressedHealthChecks = healthChecks
        return self
    }

    /// Keeps searching after a failure for failures elsewhere, and reports each.
    public consuming func reportMultipleFailures(_ enabled: Bool = true) -> Self {
        configuredSettings.reportMultipleFailures = enabled
        return self
    }

    /// Stops generating at the first failure, or with `false`, uses the whole
    /// test-case budget before reporting.
    public consuming func stopOnFirstFailure(_ enabled: Bool = true) -> Self {
        configuredSettings.stopOnFirstFailure = enabled
        return self
    }

    /// Sets how a run reacts to a test that behaves differently when replayed.
    public consuming func nondeterminismStrictness(
        _ strictness: Settings.NondeterminismStrictness
    ) -> Self {
        configuredSettings.nondeterminismStrictness = strictness
        return self
    }

    /// Sets the source of randomness.
    public consuming func backend(_ backend: Settings.Backend) -> Self {
        configuredSettings.backend = backend
        return self
    }

    /// Lets a test case make any number of choices.
    public consuming func unboundedChoices(_ enabled: Bool = true) -> Self {
        configuredSettings.unboundedChoices = enabled
        return self
    }

    /// Replays Hegel examples instead of searching for new failures, adding
    /// to the examples this trait already replays.
    public consuming func reproducing(_ reproductions: String...) -> Self {
        self.reproductions += reproductions
        return self
    }
}

extension Trait where Self == HegelTrait {
    /// Integrates Hegel properties with Swift Testing.
    public static var hegel: Self {
        Self()
    }

    /// Integrates Hegel properties with Swift Testing.
    public static func hegel(_ settings: Settings) -> Self {
        Self(settings: settings)
    }
}

extension Issue {
    /// Annotates the replay's first issue with what the run reported of the
    /// failure, as upstream prints it after the failure: what the failing
    /// test case printed, the caveat, and the blob that reproduces it.
    fileprivate consuming func withHegelContext(_ report: FailureReport) -> Self {
        if !report.output.isEmpty {
            comments.append(Comment(rawValue: report.output))
        }
        if let caveat = report.caveat {
            comments.append(Comment(rawValue: "note: \(caveat)"))
        }
        if let reproduction = report.reproduction {
            comments.append("Hegel reproduction: \(reproduction)")
        }
        return self
    }
}
