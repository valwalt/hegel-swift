import CHegel

extension TestCase {
    /// Runs `body` again and again until the test case ends, for as many
    /// iterations as Hegel chooses.
    ///
    /// It behaves like a loop that only a failure ends, except that Hegel
    /// decides how many iterations run, so a failing loop shrinks to the
    /// fewest. An iteration that fails an assumption is skipped, and the loop
    /// goes on. Any other failure, including a recorded issue, ends the loop
    /// and fails the test case. A failing test case reports what each
    /// iteration drew indented beneath a `// Repetition #N` note, so draw
    /// through the test case `body` receives.
    ///
    ///     try tc.repeat { tc in
    ///         let amount = try tc.draw(.integers(in: 0...10))
    ///         account.deposit(amount)
    ///         #expect(account.balance >= 0)
    ///     }
    ///
    /// It never returns, since the test case ends with the loop.
    public func `repeat`(_ body: (borrowing TestCase) throws -> Void) throws -> Never {
        let loop = try RepeatLoop(in: self)
        var iteration = 0
        while try loop.continues(in: self) {
            iteration += 1
            note("// Repetition #\(iteration)")
            do {
                try body(block(continuingNames: true))
            } catch {
                guard try loop.continues(after: error, in: self) else {
                    throw error
                }
                continue
            }
            guard !hasRecordedIssue else {
                try loop.fail(in: self)
                break
            }
        }
        throw LoopDone()
    }

    /// Runs `body` again and again until the test case ends, for as many
    /// iterations as Hegel chooses.
    ///
    /// See the synchronous `repeat(_:)`.
    public func `repeat`(_ body: (borrowing TestCase) async throws -> Void) async throws -> Never {
        let loop = try RepeatLoop(in: self)
        var iteration = 0
        while try loop.continues(in: self) {
            #if os(WASI)
            // The cooperative executor resumes each iteration on the stack of
            // the last, which a long loop would exhaust.
            await Task.yield()
            #endif
            iteration += 1
            note("// Repetition #\(iteration)")
            do {
                try await body(block(continuingNames: true))
            } catch {
                guard try loop.continues(after: error, in: self) else {
                    throw error
                }
                continue
            }
            guard !hasRecordedIssue else {
                try loop.fail(in: self)
                break
            }
        }
        throw LoopDone()
    }
}

/// Ends a test case from inside a `repeat` loop, as a valid one unless it
/// recorded an issue.
struct LoopDone: Error {}

// MARK: - RepeatLoop

/// A libhegel repeat loop, which decides how many iterations run so that the
/// count shrinks like the size of a collection.
@safe
private struct RepeatLoop: ~Copyable {
    private var rawValue: OpaquePointer

    init(in testCase: borrowing TestCase) throws {
        var loop: OpaquePointer?
        try testCase.checkDraw(
            unsafe hegel_new_repeat(testCase.context.handle, testCase.handle, &loop)
        )
        guard let loop = unsafe loop else {
            throw HegelError("Hegel returned an empty repeat handle.")
        }
        unsafe rawValue = loop
    }

    deinit {
        _ = unsafe hegel_repeat_free(nil, rawValue)
    }

    /// Whether Hegel runs another iteration.
    func continues(in testCase: borrowing TestCase) throws -> Bool {
        var more = false
        try testCase.checkDraw(
            unsafe hegel_repeat_more(testCase.context.handle, testCase.handle, rawValue, &more)
        )
        return more
    }

    /// Whether the loop goes on after an iteration ended with `error`: only
    /// after a failed assumption. A failure marks the iteration as the
    /// failing one first, while the engine's controls and errors pass through.
    func continues(after error: any Error, in testCase: borrowing TestCase) throws -> Bool {
        switch error {
        case TestControl.invalid where !testCase.hasRecordedIssue:
            return true
        case TestControl.overrun, is HegelError, is CancellationError:
            return false
        default:
            try fail(in: testCase)
            return false
        }
    }

    /// Marks the iteration just run as the failing one, which ends the loop.
    func fail(in testCase: borrowing TestCase) throws {
        try testCase.checkDraw(
            unsafe hegel_repeat_failed(testCase.context.handle, testCase.handle, rawValue)
        )
    }
}
