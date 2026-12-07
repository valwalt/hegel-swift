import CHegel
import Synchronization

enum TestControl: Error {
    case invalid
    case overrun
}

enum TestStatus {
    case valid
    case invalid
    case overrun
    case interesting(TestFailure)
}

struct TestFailure {
    /// Identifies the bug: libhegel shrinks failures with equal origins together.
    var origin: String
    /// The failure in one line. Required when the test case wants output.
    var summary: String?
    /// The complete diagnostic. Required when the test case wants detail.
    var detail: String?
}

/// One linear test case supplied by Hegel.
///
/// A test case can be borrowed for any number of draws. The runner consumes it
/// exactly once when the property finishes.
@safe
public struct TestCase: ~Copyable {
    var context: Context
    var handle: OpaquePointer
    /// Whether libhegel uses what this test case prints and its failure summary.
    var wantsOutput: Bool
    /// Whether libhegel uses this test case's complete failure diagnostic.
    var wantsDetail: Bool
    var output: TestCaseOutput

    init(
        handle: OpaquePointer,
        names: DrawNames = DrawNames(),
        nesting: Int = 0,
    ) throws(HegelError) {
        let context = try Context()
        var wantsOutput = false
        var wantsDetail = false
        try context.check(
            unsafe hegel_test_case_wants_output(context.handle, handle, &wantsOutput)
        )
        try context.check(
            unsafe hegel_test_case_wants_detail(context.handle, handle, &wantsDetail)
        )
        var printer = Printer.discarding
        if wantsOutput {
            var printerHandle: OpaquePointer?
            try context.check(
                unsafe hegel_test_case_printer(context.handle, handle, nil, &printerHandle)
            )
            printer = unsafe Printer(handle: printerHandle)
        }
        self.context = consume context
        unsafe self.handle = handle
        self.wantsOutput = wantsOutput
        self.wantsDetail = wantsDetail
        output = TestCaseOutput(printer: printer, names: names, nesting: nesting)
    }

    deinit {
        _ = unsafe hegel_test_case_free(context.handle, handle)
    }

    /// Draws a value and reports it with a failing test case.
    ///
    /// The value prints as `let drawN = value`, numbered per test case, in the
    /// representation the generator prints. A draw made while another value
    /// is drawn, such as inside a generator, is part of that value and is not
    /// reported on its own.
    public func draw<Value>(_ generator: some Generator<Value>) throws -> Value {
        try draw(generator, named: "draw")
    }

    /// Draws a value and reports it under `name`, numbered per call:
    /// `let name1 = value`, `let name2 = value`, and so on.
    public func draw<Value>(
        _ generator: some Generator<Value>,
        named name: String,
    ) throws -> Value {
        precondition(!name.isEmpty, "A reported draw needs a name.")
        guard wantsOutput, output.nesting == 0 else {
            return try drawSilently(generator)
        }
        let name = output.names.next(name)
        output.nesting += 1
        defer { output.nesting -= 1 }
        // A draw that throws, such as one rejected by an assumption, prints nothing.
        let value = try output.printer.speculating { printer -> Value? in
            printer.text("let \(name) = ")
            let value = try draw(generator, printingTo: &printer)
            printer.hardBreak()
            return value
        }
        guard let value else {
            preconditionFailure("A reported draw that returns keeps what it printed.")
        }
        return value
    }

    /// Draws a value without reporting it.
    public func drawSilently<Value>(_ generator: some Generator<Value>) throws -> Value {
        try withSpan(label: generator.label) {
            try generator.draw(in: self)
        }
    }

    /// Draws a value, printing its representation to `printer`.
    ///
    /// A generator built from other generators draws its components through
    /// this, so each prints within the generator's own representation, and its
    /// choices get a span of their own.
    public func draw<Value>(
        _ generator: some Generator<Value>,
        printingTo printer: inout Printer,
    ) throws -> Value {
        try withSpan(label: generator.label) {
            try generator.draw(in: self, printingTo: &printer)
        }
    }

    /// Reports a message with a failing test case, in order with its draws.
    ///
    /// The message is only formatted when Hegel will report it.
    public func note(_ message: @autoclosure () -> String) {
        guard wantsOutput else { return }
        let result = message().withHegelString { message in
            unsafe hegel_note(context.handle, handle, message)
        }
        // A note made after the document was read is dropped, like any late print.
        guard result == HEGEL_OK || result == HEGEL_E_INVALID_HANDLE else {
            preconditionFailure(context.error(for: result).description)
        }
    }

    /// Rejects the current draw when a property precondition is false.
    public func assume(_ condition: @autoclosure () -> Bool) throws {
        guard condition() else {
            throw TestControl.invalid
        }
    }

    /// Rejects the current draw unconditionally, as `assume(false)` does.
    public func reject() throws -> Never {
        throw TestControl.invalid
    }

    /// Guides Hegel toward examples with larger values under a stable label.
    ///
    /// Each label may be targeted once per test case.
    public func target(
        _ value: Double,
        label: StaticString,
    ) throws(HegelError) {
        let label = String(describing: label)
        let result = label.withHegelString { label in
            unsafe hegel_target(
                context.handle,
                handle,
                value,
                label,
            )
        }
        try context.check(result)
    }

    /// Records an observation counted once per generated test case for this label.
    /// Enable `Settings.showStatistics` to print the report.
    public func event(_ label: String) throws(HegelError) {
        let result = label.withHegelString { label in
            unsafe hegel_event(context.handle, handle, label)
        }
        try context.check(result)
    }

    /// Records a finite numeric observation. A label may be observed repeatedly.
    /// Enable `Settings.showStatistics` to print the distribution summary.
    public func event(_ value: Double, label: String) throws(HegelError) {
        let result = label.withHegelString { label in
            unsafe hegel_event_value(context.handle, handle, value, label)
        }
        try context.check(result)
    }

    consuming func complete(_ status: TestStatus) throws {
        let code: hegel_status_t
        let failure: TestFailure?
        switch status {
        case .valid:
            (code, failure) = (HEGEL_STATUS_VALID, nil)
        case .invalid:
            (code, failure) = (HEGEL_STATUS_INVALID, nil)
        case .overrun:
            (code, failure) = (HEGEL_STATUS_OVERRUN, nil)
        case .interesting(let interesting):
            (code, failure) = (HEGEL_STATUS_INTERESTING, interesting)
        }
        // Parenthesized optionals lend NULL for what a passing test case omits.
        let result = (failure?.origin).withHegelStringPointer { origin in
            (failure?.summary).withHegelStringPointer { summary in
                (failure?.detail).withHegelStringPointer { detail in
                    unsafe hegel_mark_complete(
                        context.handle,
                        handle,
                        UInt32(code.rawValue),
                        origin,
                        summary,
                        detail,
                    )
                }
            }
        }
        try context.check(result)
    }

    func integer<Integer: FixedWidthInteger>(
        in range: ClosedRange<Integer>
    ) throws -> Integer {
        let minimum = integerBytes(range.lowerBound)
        let maximum = integerBytes(range.upperBound)
        var output = Array(repeating: UInt8(0), count: max(minimum.count, maximum.count))
        var outputLength = 0
        let result = minimum.withUnsafeBufferPointer { minimum in
            maximum.withUnsafeBufferPointer { maximum in
                output.withUnsafeMutableBufferPointer { output in
                    unsafe hegel_generate_integer_big(
                        context.handle,
                        handle,
                        minimum.baseAddress,
                        minimum.count,
                        maximum.baseAddress,
                        maximum.count,
                        output.baseAddress,
                        output.count,
                        &outputLength,
                    )
                }
            }
        }
        try checkDraw(result)
        var value: Integer = 0
        for (index, byte) in output.prefix(Integer.bitWidth / 8).enumerated() {
            value |= Integer(truncatingIfNeeded: byte) << (index * 8)
        }
        return value
    }

    func boolean(probability: Double) throws -> Bool {
        var value = false
        let result = unsafe hegel_generate_boolean(
            context.handle,
            handle,
            probability,
            false,
            false,
            &value,
        )
        try checkDraw(result)
        return value
    }

    func float<Value: BinaryFloatingPoint>(_ options: FloatingPointOptions<Value>) throws -> Value {
        var value = 0.0
        let result = unsafe hegel_generate_float(
            context.handle,
            handle,
            options.width,
            Double(options.minimum),
            Double(options.maximum),
            options.allowingNaN,
            options.allowingInfinity,
            options.excludingMinimum,
            options.excludingMaximum,
            Double(
                options.allowingSubnormal ? Value.leastNonzeroMagnitude : Value.leastNormalMagnitude
            ),
            &value,
        )
        try checkDraw(result)
        return Value(value)
    }

    func bytes(size: ValidatedSizeBounds) throws -> [UInt8] {
        var output = unsafe hegel_generate_bytes_result_t(data: nil, len: 0)
        try checkDraw(
            unsafe hegel_generate_bytes(
                context.handle,
                handle,
                UInt64(size.minimum),
                size.cTextMaximum,
                &output,
            )
        )
        defer {
            _ = unsafe hegel_generate_bytes_result_free(context.handle, &output)
        }
        return unsafe Array(
            UnsafeBufferPointer(start: output.data, count: output.len)
        )
    }

    func string(using generator: StringGeneratorHandle) throws -> String {
        var output = unsafe hegel_owned_string_t(data: nil, len: 0)
        try checkDraw(
            unsafe hegel_generate_string(
                context.handle,
                handle,
                generator.handle,
                &output,
            )
        )
        defer {
            _ = unsafe hegel_owned_string_free(context.handle, &output)
        }
        return unsafe String(output)
    }

    /// Runs `body` in a span labelled `label`.
    func withSpan<Result>(
        label: GeneratorLabel,
        _ body: () throws -> Result,
    ) throws -> Result {
        try withSpan(label: label, discarding: { _ in false }, body)
    }

    /// Runs one attempt in a span labelled `label`. An attempt that returns
    /// nil was rejected, so its span is discarded for the shrinker to remove.
    func attempt<Result>(
        label: GeneratorLabel,
        _ body: () throws -> Result?,
    ) throws -> Result? {
        try withSpan(label: label, discarding: { $0 == nil }, body)
    }

    private func withSpan<Result>(
        label: GeneratorLabel,
        discarding shouldDiscard: (Result) -> Bool,
        _ body: () throws -> Result,
    ) throws -> Result {
        try startSpan(label: label)
        output.nesting += 1
        defer { output.nesting -= 1 }
        let result: Result
        do {
            result = try body()
        } catch {
            try abandonSpan(after: error)
        }
        try stopSpan(discard: shouldDiscard(result))
        return result
    }

    func startSpan(label: GeneratorLabel) throws {
        try checkDraw(
            unsafe hegel_start_span(context.handle, handle, label.rawValue)
        )
    }

    func stopSpan(discard: Bool) throws {
        try checkDraw(
            unsafe hegel_stop_span(context.handle, handle, discard)
        )
    }

    /// Closes the innermost span while `error` unwinds through it, then rethrows.
    func abandonSpan(after error: any Error) throws -> Never {
        // Retrying a recursion discards every span opened since the recursion began.
        if !(error is RecursionControl) {
            _ = unsafe hegel_stop_span(context.handle, handle, false)
        }
        throw error
    }

    func checkDraw(_ result: hegel_result_t) throws {
        switch result {
        case HEGEL_OK:
            return
        case HEGEL_E_STOP_TEST:
            throw TestControl.overrun
        case HEGEL_E_ASSUME:
            throw TestControl.invalid
        default:
            throw context.error(for: result)
        }
    }

    /// Whether the property attempt running this test case recorded an issue.
    var hasRecordedIssue: Bool {
        _HegelScope.current.issueContext?.hasRecordedIssue == true
    }

    /// A handle that prints beneath this test case's current line, indented,
    /// and draws from this test case's own choices.
    ///
    /// Its reported draws continue this test case's numbering, or with
    /// `continuingNames` false, are numbered afresh.
    func block(continuingNames: Bool) throws -> TestCase {
        var block: OpaquePointer?
        try context.check(
            unsafe hegel_test_case_block(context.handle, handle, 2, &block)
        )
        guard let block = unsafe block else {
            throw HegelError("Hegel returned an empty block handle.")
        }
        do {
            guard continuingNames else {
                return try unsafe TestCase(handle: block)
            }
            return try unsafe TestCase(handle: block, names: output.names, nesting: output.nesting)
        } catch {
            _ = unsafe hegel_test_case_free(context.handle, block)
            throw error
        }
    }

    /// Creates a test-case handle with an independent deterministic choice stream.
    ///
    /// Clones share the test case's outcome and choice budget. Use one clone
    /// per concurrent task, and finish every task before the property returns.
    public func clone() throws(HegelError) -> sending TestCase {
        var clone: OpaquePointer?
        try context.check(
            unsafe hegel_test_case_clone(
                context.handle,
                handle,
                &clone,
            )
        )
        guard let clone = unsafe clone else {
            throw HegelError("Hegel returned an empty test-case clone.")
        }
        do {
            // The C out-parameter obscures that libhegel returned a distinct handle.
            nonisolated(unsafe) let testCase = try unsafe TestCase(
                handle: clone,
                names: output.names,
                nesting: output.nesting,
            )
            return unsafe testCase
        } catch {
            _ = unsafe hegel_test_case_free(context.handle, clone)
            throw error
        }
    }

    /// Attributes what this test case prints from now on to concurrent worker
    /// `index`, so a failure's report reads across the workers of a
    /// concurrent test: each line starts with `[worker N +X.XXXms]`, the
    /// time since the test case started.
    ///
    /// Give each concurrent task a clone with an index of its own. Clones
    /// made afterwards inherit the attribution.
    public func setWorker(_ index: Int) throws(HegelError) {
        precondition(index >= 0, "A worker index cannot be negative.")
        try context.check(
            unsafe hegel_test_case_set_worker(context.handle, handle, Int64(index))
        )
    }
}

private func integerBytes<Integer: FixedWidthInteger>(_ value: Integer) -> [UInt8] {
    precondition(Integer.bitWidth.isMultiple(of: 8))
    var remaining = value
    var bytes: [UInt8] = []
    for _ in 0..<(Integer.bitWidth / 8) {
        bytes.append(UInt8(truncatingIfNeeded: remaining))
        remaining >>= 8
    }
    if !Integer.isSigned {
        bytes.append(0)
    }
    return bytes
}

// MARK: - TestCaseOutput

/// What a test-case handle prints, and what decides it.
final class TestCaseOutput {
    /// The handle's region of the test case's document, or a discarding
    /// printer when libhegel will not use what the test case prints.
    var printer: Printer
    let names: DrawNames
    /// Spans and reported draws in progress on the handle. A draw made while
    /// another is in progress is part of it, and is not reported on its own.
    var nesting: Int

    init(printer: consuming Printer, names: DrawNames, nesting: Int) {
        self.printer = printer
        self.names = names
        self.nesting = nesting
    }
}

/// Numbers the names draws are reported under, across a test case and its
/// clones, so that no two reported draws share a name.
final class DrawNames: Sendable {
    private struct Numbering {
        var calls: [String: Int] = [:]
        var taken: Set<String> = []
    }

    private let numbering = Mutex(Numbering())

    /// Returns the name of the next draw reported under `base`: `base`
    /// followed by the number of draws so far, or by the next number free
    /// when a draw reported under another base already took that name.
    func next(_ base: String) -> String {
        numbering.withLock { numbering in
            let call = numbering.calls[base, default: 0] + 1
            numbering.calls[base] = call
            var number = call
            while !numbering.taken.insert("\(base)\(number)").inserted {
                number += 1
            }
            return "\(base)\(number)"
        }
    }
}
