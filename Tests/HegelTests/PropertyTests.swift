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
        private static let capturedIssue = Mutex<Issue?>(nil)

        @Test(
            .compactMapIssues { issue in
                guard issue.comments == minimalIntegerComment else {
                    return issue
                }
                ThrownErrorTests.capturedIssue.withLock { $0 = issue }
                return nil
            },
            .hegel(searchSettings()),
        )
        func `shrinks thrown errors`() throws {
            Self.capturedIssue.withLock { $0 = nil }

            try property { tc in
                let value = try tc.draw(.integers(in: 0...100))
                guard value < 5 else {
                    throw BoundaryFailure(value: value)
                }
            }

            let issue = try #require(Self.capturedIssue.withLock { $0 })
            let failure = try #require(issue.error as? BoundaryFailure)
            #expect(failure.value == 5)
        }
    }

    @Suite
    struct ExpectationTests {
        private static let capturedIssue = Mutex<Issue?>(nil)

        @Test(
            .compactMapIssues { issue in
                guard issue.comments == minimalIntegerComment else {
                    return issue
                }
                ExpectationTests.capturedIssue.withLock { $0 = issue }
                return nil
            },
            .hegel(searchSettings()),
        )
        func `shrinks Swift Testing expectations`() throws {
            Self.capturedIssue.withLock { $0 = nil }

            try property { tc in
                let value = try tc.draw(.integers(in: 0...100))
                #expect(value < 5)
            }

            let issue = try #require(Self.capturedIssue.withLock { $0 })
            #expect(String(describing: issue).contains("< 5"))
        }
    }

    @Test(.hegel.reproducing(minimalIntegerReproduction))
    func `replays an example configured by the trait`() throws {
        try property { tc in
            let value = try tc.draw(.integers(in: 0...100))
            #expect(value == 5)
        }
    }

    @Test(.hegel.reproducing(minimalIntegerReproduction))
    func `reports a rejected replay`() {
        let error = #expect(throws: HegelError.self) {
            try property { tc in
                try tc.assume(false)
            }
        }
        #expect(error?.description == "The reproduced test case was rejected.")
    }

    @Test(.hegel.reproducing(minimalIntegerReproduction))
    func `reports replay draw mismatches`() {
        let error = #expect(throws: HegelError.self) {
            try property { tc in
                _ = try tc.draw(.integers(in: 0...100))
                _ = try tc.draw(.integers(in: 0...100))
            }
        }
        #expect(
            error?.description
                == "The reproduction no longer matches the property's draws."
        )
    }

    @Test(.hegel.reproducing("not-a-reproduction"))
    func `rejects malformed reproductions`() {
        #expect(throws: HegelError.self) {
            try property { _ in }
        }
    }

    @Suite
    struct DatabaseTests {
        private static let capturedIssueCount = Mutex(0)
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
            .compactMapIssues { issue in
                guard issue.comments == minimalIntegerComment else {
                    return issue
                }
                DatabaseTests.capturedIssueCount.withLock { $0 += 1 }
                return nil
            },
            .hegel(DatabaseTests.settings),
        )
        func `reuses persisted counterexamples`() throws {
            try? FileManager.default.removeItem(atPath: Self.path)
            defer {
                try? FileManager.default.removeItem(atPath: Self.path)
            }
            Self.capturedIssueCount.withLock { $0 = 0 }
            Self.propertyCalls.withLock { $0 = 0 }

            try Self.runProperty()
            let explorationCalls = Self.propertyCalls.withLock { $0 }

            Self.propertyCalls.withLock { $0 = 0 }
            try Self.runProperty()
            let reuseCalls = Self.propertyCalls.withLock { $0 }

            #expect(reuseCalls < explorationCalls)
            #expect(Self.capturedIssueCount.withLock { $0 } == 2)
        }
    }
}
