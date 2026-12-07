import Hegel
import Synchronization
import Testing

@Suite(.serialized)
struct RepeatTests {
    private struct Overdrawn: Error {}

    private actor Tally {
        var total = 0

        func add(_ amount: Int) -> Int {
            total += amount
            return total
        }
    }

    private static let capturedComments = Mutex<[[Comment]]>([])

    private static func capture(_ issue: Issue) -> Issue? {
        let reproduction = issue.comments.last?.rawValue.hasPrefix("Hegel reproduction: ")
        guard reproduction == true else {
            return issue
        }
        capturedComments.withLock { $0.append(issue.comments) }
        return nil
    }

    /// What each captured issue says the failing test case printed.
    private static var printedOutputs: [String] {
        capturedComments.withLock { comments in
            comments.map { $0.dropLast().map(\.rawValue).joined(separator: "\n") }
        }
    }

    /// Two iterations of 10 are the fewest that sum to 20, each reported
    /// under its heading with the draws numbered across iterations.
    private static let minimalLoop = """
        // Repetition #1
          let draw1 = 10
        // Repetition #2
          let draw2 = 10
        """

    @Test(.compactMapIssues(capture), .hegel(reportSettings(testCases: 200)))
    func `shrinks a loop that throws to its fewest iterations`() throws {
        Self.capturedComments.withLock { $0 = [] }

        try property { tc in
            var total = 0
            try tc.repeat { tc in
                total += try tc.draw(.integers(in: 0...10))
                guard total < 20 else {
                    throw Overdrawn()
                }
            }
        }

        #expect(Self.printedOutputs == [Self.minimalLoop])
    }

    @Test(.compactMapIssues(capture), .hegel(reportSettings(testCases: 200)))
    func `shrinks a loop that records an issue to its fewest iterations`() async throws {
        Self.capturedComments.withLock { $0 = [] }

        try await property { tc in
            let tally = Tally()
            try await tc.repeat { tc in
                let total = await tally.add(try tc.draw(.integers(in: 0...10)))
                #expect(total < 20)
            }
        }

        #expect(Self.printedOutputs == [Self.minimalLoop])
    }

    @Test(.hegel(generationSettings(testCases: 3)))
    func `skips iterations that fail an assumption`() throws {
        var continuedAfterRejection = false

        try property { tc in
            var rejected = false
            try tc.repeat { tc in
                continuedAfterRejection = continuedAfterRejection || rejected
                if try tc.draw(.booleans) {
                    rejected = true
                    try tc.reject()
                }
            }
        }

        #expect(continuedAfterRejection)
    }

    @Test(.compactMapIssues(capture), .hegel(reportSettings()))
    func `attributes a worker's output to it`() throws {
        Self.capturedComments.withLock { $0 = [] }

        try property { tc in
            let worker = try tc.clone()
            try worker.setWorker(1)
            _ = try worker.draw(.constant(3))
            throw Overdrawn()
        }

        let output = try #require(Self.printedOutputs.first)
        #expect(output.hasPrefix("[worker 1 +"))
        #expect(output.hasSuffix("ms] let draw1 = 3"))
    }
}
