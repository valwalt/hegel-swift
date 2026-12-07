import Hegel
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

    private static let reports = CapturedIssues { $0.hasReproduction ? $0.comments : nil }

    /// Two iterations of 10 are the fewest that sum to 20, each reported
    /// under its heading with the draws numbered across iterations.
    private static let minimalLoop = """
        // Repetition #1
          let draw1 = 10
        // Repetition #2
          let draw2 = 10
        """

    @Test(RepeatTests.reports, .hegel(reportSettings(testCases: 200)))
    func `shrinks a loop that throws to its fewest iterations`() throws {
        try property { tc in
            var total = 0
            try tc.repeat { tc in
                total += try tc.draw(.integers(in: 0...10))
                guard total < 20 else {
                    throw Overdrawn()
                }
            }
        }

        #expect(Self.reports.printedOutputs == [Self.minimalLoop])
    }

    @Test(RepeatTests.reports, .hegel(reportSettings(testCases: 200)))
    func `shrinks a loop that records an issue to its fewest iterations`() async throws {
        try await property { tc in
            let tally = Tally()
            try await tc.repeat { tc in
                let total = await tally.add(try tc.draw(.integers(in: 0...10)))
                #expect(total < 20)
            }
        }

        #expect(Self.reports.printedOutputs == [Self.minimalLoop])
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

    @Test(RepeatTests.reports, .hegel(reportSettings()))
    func `attributes a worker's output to it`() throws {
        try property { tc in
            let worker = try tc.clone()
            try worker.setWorker(1)
            _ = try worker.draw(.constant(3))
            throw Overdrawn()
        }

        let output = try #require(Self.reports.printedOutputs.first)
        #expect(output.hasPrefix("[worker 1 +"))
        #expect(output.hasSuffix("ms] let draw1 = 3"))
    }
}
