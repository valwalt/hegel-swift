import CHegel

/// Overrides of an engine profile. A `nil` field inherits from the enclosing
/// suite and the profile.
public struct Settings: Sendable {
    @nonexhaustive
    public enum Database: Sendable {
        /// The engine's default location, rather than an inherited one.
        case `default`
        case disabled
        /// A directory.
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

        public static var explicit: Self { Self(rawValue: 1 << 0) }
        public static var reuse: Self { Self(rawValue: 1 << 1) }
        public static var generate: Self { Self(rawValue: 1 << 2) }
        public static var target: Self { Self(rawValue: 1 << 3) }
        public static var shrink: Self { Self(rawValue: 1 << 4) }
        public static var all: Self {
            [.explicit, .reuse, .generate, .target, .shrink]
        }
    }

    public struct HealthChecks: OptionSet, Sendable {
        public var rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static var filterTooMuch: Self { Self(rawValue: 1 << 0) }
        public static var tooSlow: Self { Self(rawValue: 1 << 1) }
        public static var testCasesTooLarge: Self { Self(rawValue: 1 << 2) }
        public static var largeInitialTestCase: Self { Self(rawValue: 1 << 3) }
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

    public enum Seed: Sendable, Equatable, ExpressibleByIntegerLiteral {
        /// Clears a fixed seed; the engine still honors `derandomize` for unseeded runs.
        case automatic
        case fixed(UInt64)

        public init(integerLiteral seed: UInt64) {
            self = .fixed(seed)
        }
    }

    public var profile: String?
    public var testCases: Int?
    public var verbosity: Verbosity?
    public var seed: Seed?
    public var derandomize: Bool?
    public var database: Database?
    public var phases: Phases?
    public var showStatistics: Bool?
    public var printReproduction: Bool?
    public var suppressedHealthChecks: HealthChecks?
    public var reportMultipleFailures: Bool?
    public var stopOnFirstFailure: Bool?
    public var nondeterminismStrictness: NondeterminismStrictness?
    public var backend: Backend?
    public var unboundedChoices: Bool?

    public init(
        profile: String? = nil,
        testCases: Int? = nil,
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
    /// A `hegel.toml` section for `name` still applies over the snapshot.
    /// Names are ASCII letters, digits, `-`, and `_`; `base` and `default`
    /// are reserved.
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
    /// entry in `hegel.toml`. Since tests run in parallel, prefer `hegel.toml`
    /// unless this runs before any property starts.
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
                precondition($2 >= 0, "The number of test cases cannot be negative.")
                return unsafe hegel_settings_set_test_cases($0, $1, UInt64($2))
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
