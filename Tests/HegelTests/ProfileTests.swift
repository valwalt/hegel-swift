import CHegel
import Hegel
import Testing

@Suite
struct ProfileTests {
    @Test
    func `verbosity maps to the engine levels`() throws {
        for (value, expected) in [
            (Settings.Verbosity.normal, HEGEL_VERBOSITY_NORMAL),
            (.quiet, HEGEL_VERBOSITY_QUIET),
            (.verbose, HEGEL_VERBOSITY_VERBOSE),
            (.debug, HEGEL_VERBOSITY_DEBUG),
        ] {
            let settings = try CSettings(
                Settings(profile: "base", verbosity: value),
                databaseKey: "verbosity",
            )
            var actual = HEGEL_VERBOSITY_NORMAL
            try #require(
                unsafe hegel_settings_get_verbosity(nil, settings.handle, &actual) == HEGEL_OK
            )
            #expect(actual == expected)
        }
    }

    @Test
    func `Swift overrides preserve the remaining profile values`() throws {
        // Build the fixture directly through C so Swift's bridge is only on the
        // side under test. Registration leaves every other test's default intact.
        let name = "swift-settings-overlay-test"
        var profile: OpaquePointer?
        let base = "base"
        let created = base.withCString { data in
            unsafe hegel_settings_new_for_profile(
                nil,
                hegel_string_t(data: data, len: base.utf8.count),
                &profile,
            )
        }
        try #require(created == HEGEL_OK)
        let handle = unsafe try #require(profile)
        defer { _ = unsafe hegel_settings_free(nil, handle) }
        try #require(unsafe hegel_settings_set_test_cases(nil, handle, 17) == HEGEL_OK)
        try #require(unsafe hegel_settings_set_seed(nil, handle, 42, true) == HEGEL_OK)
        try #require(
            unsafe hegel_settings_set_phases(nil, handle, UInt32(HEGEL_PHASE_GENERATE.rawValue))
                == HEGEL_OK
        )
        try #require(
            unsafe hegel_settings_set_suppress_health_check(
                nil,
                handle,
                UInt32(HEGEL_HC_TOO_SLOW.rawValue),
            ) == HEGEL_OK
        )
        let registered = name.withCString { data in
            unsafe hegel_settings_register_profile(
                nil,
                hegel_string_t(data: data, len: name.utf8.count),
                handle,
            )
        }
        try #require(registered == HEGEL_OK)

        for (overrides, expectedCount, expectedSeed, expectedChecks) in [
            (
                Settings(profile: name), UInt64(17), UInt64(42) as UInt64?,
                UInt32(HEGEL_HC_TOO_SLOW.rawValue),
            ),
            (
                Settings(
                    profile: name,
                    testCases: 3,
                    seed: .automatic,
                    suppressedHealthChecks: [],
                ), 3, nil, 0,
            ),
        ] {
            let settings = try CSettings(overrides, databaseKey: "overlay")
            var count: UInt64 = 0
            var seed: UInt64 = 0
            var hasSeed = false
            var phases: UInt32 = 0
            var checks: UInt32 = 0
            try #require(
                unsafe hegel_settings_get_test_cases(nil, settings.handle, &count) == HEGEL_OK
            )
            try #require(
                unsafe hegel_settings_get_seed(nil, settings.handle, &seed, &hasSeed) == HEGEL_OK
            )
            try #require(
                unsafe hegel_settings_get_phases(nil, settings.handle, &phases) == HEGEL_OK
            )
            try #require(
                unsafe hegel_settings_get_suppress_health_check(nil, settings.handle, &checks)
                    == HEGEL_OK
            )
            #expect(count == expectedCount)
            #expect((hasSeed ? seed : nil) == expectedSeed)
            #expect(phases == UInt32(HEGEL_PHASE_GENERATE.rawValue))
            #expect(checks == expectedChecks)
        }
    }

    @Test
    func `run policies map to the engine settings`() throws {
        for (strictness, expectedStrictness, backend, expectedBackend, flag) in [
            (
                Settings.NondeterminismStrictness.quiet, HEGEL_NONDETERMINISM_QUIET,
                Settings.Backend.default, HEGEL_BACKEND_DEFAULT, false,
            ),
            (.warn, HEGEL_NONDETERMINISM_WARN, .urandom, HEGEL_BACKEND_URANDOM, true),
            (.error, HEGEL_NONDETERMINISM_ERROR, .default, HEGEL_BACKEND_DEFAULT, true),
        ] {
            let settings = try CSettings(
                Settings(
                    profile: "base",
                    reportMultipleFailures: flag,
                    stopOnFirstFailure: !flag,
                    nondeterminismStrictness: strictness,
                    backend: backend,
                    unboundedChoices: flag,
                ),
                databaseKey: "run-policies",
            )
            var reportsMultiple = !flag
            var stopsOnFirst = flag
            var unbounded = !flag
            var actualStrictness = HEGEL_NONDETERMINISM_QUIET
            var actualBackend = HEGEL_BACKEND_DEFAULT
            try #require(
                unsafe hegel_settings_get_report_multiple_failures(
                    nil,
                    settings.handle,
                    &reportsMultiple,
                ) == HEGEL_OK
            )
            try #require(
                unsafe hegel_settings_get_stop_on_first_failure(
                    nil,
                    settings.handle,
                    &stopsOnFirst,
                )
                    == HEGEL_OK
            )
            try #require(
                unsafe hegel_settings_get_unbounded_choices(nil, settings.handle, &unbounded)
                    == HEGEL_OK
            )
            try #require(
                unsafe hegel_settings_get_nondeterminism_strictness(
                    nil,
                    settings.handle,
                    &actualStrictness,
                ) == HEGEL_OK
            )
            try #require(
                unsafe hegel_settings_get_backend(nil, settings.handle, &actualBackend) == HEGEL_OK
            )
            #expect(reportsMultiple == flag)
            #expect(stopsOnFirst == !flag)
            #expect(unbounded == flag)
            #expect(actualStrictness == expectedStrictness)
            #expect(actualBackend == expectedBackend)
        }
    }

    @Test
    func `registers profiles from Swift settings`() throws {
        let name = "swift-registered-profile-test"
        try Settings.registerProfile(
            name,
            Settings(profile: "base", testCases: 23, seed: .fixed(7)),
        )

        let settings = try CSettings(Settings(profile: name), databaseKey: "registered")
        var count: UInt64 = 0
        var seed: UInt64 = 0
        var hasSeed = false
        try #require(
            unsafe hegel_settings_get_test_cases(nil, settings.handle, &count) == HEGEL_OK
        )
        try #require(
            unsafe hegel_settings_get_seed(nil, settings.handle, &seed, &hasSeed) == HEGEL_OK
        )
        #expect(count == 23)
        #expect(hasSeed && seed == 7)
    }

    @Test
    func `rejects reserved profile names`() {
        #expect(throws: HegelError.self) {
            try Settings.registerProfile("base", Settings())
        }
        #expect(throws: HegelError.self) {
            try Settings.setDefaultProfile("default")
        }
    }
}
