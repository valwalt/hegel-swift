import CHegel

/// Explicit overrides over an engine-resolved profile for a Hegel property-test run.
/// Unspecified fields inherit from the enclosing suite and selected profile.
public struct Settings: Sendable {
    @nonexhaustive
    public enum Database: Sendable {
        /// Resets persistence to the engine's default database location.
        case `default`
        /// Disables persistence and reuse of interesting examples.
        case disabled
        /// Stores and reuses interesting examples in the given directory.
        case path(String)
    }

    @nonexhaustive
    public enum Verbosity: UInt32, Sendable {
        case quiet
        case normal
        case verbose
        case debug
    }

    public struct Phases: OptionSet, Sendable {
        public var rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        /// Runs hard-coded explicit examples.
        public static var explicit: Self { Self(rawValue: 1 << 0) }
        /// Replays examples from the failure database.
        public static var reuse: Self { Self(rawValue: 1 << 1) }
        /// Generates fresh test cases.
        public static var generate: Self { Self(rawValue: 1 << 2) }
        /// Guides generation toward observed target scores.
        public static var target: Self { Self(rawValue: 1 << 3) }
        /// Minimizes discovered failures.
        public static var shrink: Self { Self(rawValue: 1 << 4) }
        /// Runs every available phase.
        public static var all: Self {
            [.explicit, .reuse, .generate, .target, .shrink]
        }
    }

    public struct HealthChecks: OptionSet, Sendable {
        public var rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        /// Suppresses the check for too many rejected cases.
        public static var filterTooMuch: Self { Self(rawValue: 1 << 0) }
        /// Suppresses the check for unusually slow test cases.
        public static var tooSlow: Self { Self(rawValue: 1 << 1) }
        /// Suppresses the check for impractically large generated data.
        public static var testCasesTooLarge: Self { Self(rawValue: 1 << 2) }
        /// Suppresses the check for a disproportionately large initial case.
        public static var largeInitialTestCase: Self { Self(rawValue: 1 << 3) }
        /// Suppresses every available health check.
        public static var all: Self {
            [.filterTooMuch, .tooSlow, .testCasesTooLarge, .largeInitialTestCase]
        }
    }

    /// How a run reacts to a test that behaves differently when replayed.
    @nonexhaustive
    public enum NondeterminismStrictness: Sendable {
        /// Confirms each failure by replaying it repeatedly before reporting it.
        case quiet
        /// Handles nondeterminism as `quiet` does, and says so once per run.
        case warn
        /// Fails the run as flaky.
        case error
    }

    /// The source of randomness a run draws from.
    @nonexhaustive
    public enum Backend: Sendable {
        /// Expands one seeded generator, so a run reproduces from its seed.
        case `default`
        /// Takes fresh entropy on every draw: from Antithesis's fuzzer when
        /// running under it, from the operating system otherwise.
        case urandom
    }

    /// An explicit seed policy. Omit it to inherit the engine or suite setting.
    public enum Seed: Sendable, Equatable {
        /// Clears a fixed seed; the engine still honors `derandomize` for unseeded runs.
        case automatic
        case fixed(UInt64)
    }

    /// The engine profile to resolve, or `nil` to inherit the suite's selection.
    /// Without a selection, Hegel resolves `default` using `hegel.toml` and the environment.
    public var profile: String?

    /// The maximum number of valid test cases, or `nil` to inherit.
    public var testCases: UInt64?
    /// The amount of engine diagnostic output, or `nil` to inherit.
    public var verbosity: Verbosity?
    /// An explicit seed policy, or `nil` to inherit.
    public var seed: Seed?
    /// Whether an unseeded run derives a stable seed from the test identifier.
    public var derandomize: Bool?
    /// The location used to persist examples, or `nil` to inherit.
    public var database: Database?
    /// The property-test lifecycle phases to run, or `nil` to inherit.
    public var phases: Phases?
    /// Whether to print event statistics, or `nil` to inherit.
    public var showStatistics: Bool?
    /// Whether to print a copy-pasteable reproduction trait after failure, or `nil` to inherit.
    public var printReproduction: Bool?
    /// Health checks to suppress, or `nil` to inherit. An empty set enables every check.
    public var suppressedHealthChecks: HealthChecks?
    /// Whether to keep searching after a failure for failures elsewhere and
    /// report each, or `nil` to inherit.
    public var reportMultipleFailures: Bool?
    /// Whether to stop generating at the first failure rather than use the
    /// whole test-case budget first, or `nil` to inherit.
    public var stopOnFirstFailure: Bool?
    /// How to react to nondeterministic tests, or `nil` to inherit.
    public var nondeterminismStrictness: NondeterminismStrictness?
    /// The source of randomness, or `nil` to inherit.
    public var backend: Backend?
    /// Whether a test case may make any number of choices, rather than
    /// overrunning at the engine's limit, or `nil` to inherit.
    public var unboundedChoices: Bool?

    public init(
        profile: String? = nil,
        testCases: UInt64? = nil,
        verbosity: Verbosity? = nil,
        seed: Seed? = nil,
        derandomize: Bool? = nil,
        database: Database? = nil,
        phases: Phases? = nil,
        showStatistics: Bool? = nil,
        printReproduction: Bool? = nil,
        suppressedHealthChecks: HealthChecks? = nil,
        reportMultipleFailures: Bool? = nil,
        stopOnFirstFailure: Bool? = nil,
        nondeterminismStrictness: NondeterminismStrictness? = nil,
        backend: Backend? = nil,
        unboundedChoices: Bool? = nil,
    ) {
        self.profile = profile
        self.testCases = testCases
        self.verbosity = verbosity
        self.seed = seed
        self.derandomize = derandomize
        self.database = database
        self.phases = phases
        self.showStatistics = showStatistics
        self.printReproduction = printReproduction
        self.suppressedHealthChecks = suppressedHealthChecks
        self.reportMultipleFailures = reportMultipleFailures
        self.stopOnFirstFailure = stopOnFirstFailure
        self.nondeterminismStrictness = nondeterminismStrictness
        self.backend = backend
        self.unboundedChoices = unboundedChoices
    }

    func merging(_ overrides: Self) -> Self {
        Self(
            profile: overrides.profile ?? profile,
            testCases: overrides.testCases ?? testCases,
            verbosity: overrides.verbosity ?? verbosity,
            seed: overrides.seed ?? seed,
            derandomize: overrides.derandomize ?? derandomize,
            database: overrides.database ?? database,
            phases: overrides.phases ?? phases,
            showStatistics: overrides.showStatistics ?? showStatistics,
            printReproduction: overrides.printReproduction ?? printReproduction,
            suppressedHealthChecks: overrides.suppressedHealthChecks ?? suppressedHealthChecks,
            reportMultipleFailures: overrides.reportMultipleFailures ?? reportMultipleFailures,
            stopOnFirstFailure: overrides.stopOnFirstFailure ?? stopOnFirstFailure,
            nondeterminismStrictness: overrides.nondeterminismStrictness
                ?? nondeterminismStrictness,
            backend: overrides.backend ?? backend,
            unboundedChoices: overrides.unboundedChoices ?? unboundedChoices,
        )
    }
}

// MARK: - Profiles

extension Settings {
    /// Registers a snapshot of `settings`, resolved over their own `profile`,
    /// as the engine profile `name` for the rest of the process, replacing
    /// any earlier registration of that name.
    ///
    /// Settings resolve when a property starts, so a property that selects
    /// the profile sees it once this returns. A `hegel.toml` section for
    /// `name` still applies over the snapshot. Names are ASCII letters,
    /// digits, `-`, and `_`; `base` and `default` are reserved.
    public static func registerProfile(_ name: String, _ settings: Settings) throws {
        let settings = try CSettings(settings, databaseKey: nil)
        try name.withHegelString { name in
            try settings.context.check(
                unsafe hegel_settings_register_profile(
                    settings.context.handle,
                    name,
                    settings.handle,
                )
            )
        }
    }

    /// Selects the profile that properties without a profile of their own
    /// resolve for the rest of the process, or with `nil`, clears an earlier
    /// selection.
    ///
    /// It takes precedence over `HEGEL_DEFAULT_PROFILE` and the `default`
    /// entry in `hegel.toml`. Properties already running are unaffected, and
    /// since tests run in parallel, prefer `hegel.toml` unless the selection
    /// is made before any property starts.
    public static func setDefaultProfile(_ name: String?) throws {
        let context = try Context()
        try (name ?? "").withHegelString { name in
            try context.check(unsafe hegel_set_default_profile(context.handle, name))
        }
    }
}

@safe
package struct CSettings: ~Copyable {
    var context: Context
    package var handle: OpaquePointer

    package init(
        _ settings: Settings,
        databaseKey: String?,
        testLocation: TestLocation? = nil,
    ) throws {
        let context = try Context()
        var handle: OpaquePointer?
        if let profile = settings.profile {
            try profile.withHegelString { profile in
                try context.check(
                    unsafe hegel_settings_new_for_profile(context.handle, profile, &handle)
                )
            }
        } else {
            try context.check(
                unsafe hegel_settings_new(context.handle, &handle)
            )
        }
        guard let handle = unsafe handle else {
            throw HegelError("Hegel returned an empty settings handle.")
        }

        do {
            try context.set(settings.testCases, on: handle) {
                unsafe hegel_settings_set_test_cases($0, $1, $2)
            }
            try context.set(settings.verbosity.map { UInt32($0.cValue.rawValue) }, on: handle) {
                unsafe hegel_settings_set_verbosity($0, $1, $2)
            }
            try context.set(settings.seed, on: handle) { context, handle, seed in
                switch seed {
                case .automatic: unsafe hegel_settings_set_seed(context, handle, 0, false)
                case .fixed(let seed): unsafe hegel_settings_set_seed(context, handle, seed, true)
                }
            }
            try context.set(settings.derandomize, on: handle) {
                unsafe hegel_settings_set_derandomize($0, $1, $2)
            }
            try context.set(settings.phases?.rawValue, on: handle) {
                unsafe hegel_settings_set_phases($0, $1, $2)
            }
            try context.set(settings.suppressedHealthChecks?.rawValue, on: handle) {
                unsafe hegel_settings_set_suppress_health_check($0, $1, $2)
            }
            try context.set(settings.showStatistics, on: handle) {
                unsafe hegel_settings_set_show_statistics($0, $1, $2)
            }
            try context.set(settings.printReproduction, on: handle) {
                unsafe hegel_settings_set_print_blob($0, $1, $2)
            }
            try context.set(settings.reportMultipleFailures, on: handle) {
                unsafe hegel_settings_set_report_multiple_failures($0, $1, $2)
            }
            try context.set(settings.stopOnFirstFailure, on: handle) {
                unsafe hegel_settings_set_stop_on_first_failure($0, $1, $2)
            }
            try context.set(
                settings.nondeterminismStrictness.map { UInt32($0.cValue.rawValue) },
                on: handle,
            ) {
                unsafe hegel_settings_set_nondeterminism_strictness($0, $1, $2)
            }
            try context.set(settings.backend.map { UInt32($0.cValue.rawValue) }, on: handle) {
                unsafe hegel_settings_set_backend($0, $1, $2)
            }
            try context.set(settings.unboundedChoices, on: handle) {
                unsafe hegel_settings_set_unbounded_choices($0, $1, $2)
            }

            if let database = settings.database {
                // A NULL database selects the engine default and an empty one disables it.
                let path: String?
                switch database {
                case .default: path = nil
                case .disabled: path = ""
                case .path(let directory): path = directory
                }
                try path.withHegelStringPointer { path in
                    try context.check(
                        unsafe hegel_settings_set_database(context.handle, handle, path)
                    )
                }
            }
            try databaseKey.withHegelStringPointer { databaseKey in
                try context.check(
                    unsafe hegel_settings_set_database_key(
                        context.handle,
                        handle,
                        databaseKey,
                    )
                )
            }
            if let testLocation {
                try testLocation.file.withHegelString { file in
                    try testLocation.enclosingName.withHegelString { enclosingName in
                        try testLocation.function.withHegelString { function in
                            try context.check(
                                unsafe hegel_settings_set_test_location(
                                    context.handle,
                                    handle,
                                    file,
                                    UInt32(clamping: testLocation.line),
                                    enclosingName,
                                    function,
                                )
                            )
                        }
                    }
                }
            }
        } catch {
            _ = unsafe hegel_settings_free(context.handle, handle)
            throw error
        }

        self.context = consume context
        unsafe self.handle = handle
    }

    func shouldPrintReproduction() throws -> Bool {
        var enabled = false
        try context.check(
            unsafe hegel_settings_get_print_blob(context.handle, handle, &enabled)
        )
        return enabled
    }

    deinit {
        _ = unsafe hegel_settings_free(context.handle, handle)
    }
}

extension Context {
    /// Applies one override to a settings handle, inheriting the profile's
    /// value when the override is nil.
    @safe
    fileprivate func set<Value>(
        _ value: Value?,
        on settings: OpaquePointer,
        _ setter: (OpaquePointer?, OpaquePointer, Value) -> hegel_result_t,
    ) throws {
        guard let value else { return }
        try check(unsafe setter(handle, settings, value))
    }
}

// MARK: - C values

extension Settings.Verbosity {
    var cValue: hegel_verbosity_t {
        switch self {
        case .quiet: HEGEL_VERBOSITY_QUIET
        case .normal: HEGEL_VERBOSITY_NORMAL
        case .verbose: HEGEL_VERBOSITY_VERBOSE
        case .debug: HEGEL_VERBOSITY_DEBUG
        }
    }
}

extension Settings.NondeterminismStrictness {
    var cValue: hegel_nondeterminism_strictness_t {
        switch self {
        case .quiet: HEGEL_NONDETERMINISM_QUIET
        case .warn: HEGEL_NONDETERMINISM_WARN
        case .error: HEGEL_NONDETERMINISM_ERROR
        }
    }
}

extension Settings.Backend {
    var cValue: hegel_backend_t {
        switch self {
        case .default: HEGEL_BACKEND_DEFAULT
        case .urandom: HEGEL_BACKEND_URANDOM
        }
    }
}
