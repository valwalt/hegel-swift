import CHegel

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

    init(handle: OpaquePointer) throws(HegelError) {
        let context = try Context()
        var wantsOutput = false
        var wantsDetail = false
        try context.check(
            unsafe hegel_test_case_wants_output(context.handle, handle, &wantsOutput)
        )
        try context.check(
            unsafe hegel_test_case_wants_detail(context.handle, handle, &wantsDetail)
        )
        self.context = consume context
        unsafe self.handle = handle
        self.wantsOutput = wantsOutput
        self.wantsDetail = wantsDetail
    }

    deinit {
        _ = unsafe hegel_test_case_free(context.handle, handle)
    }

    /// Draws a value from a generator.
    ///
    /// The draw's choices are grouped in a span labelled with the generator's
    /// label, so the shrinker can treat them as a unit.
    public func draw<Value>(_ generator: some Generator<Value>) throws -> Value {
        try drawSilently(generator)
    }

    /// Draws a value from a generator without reporting it.
    ///
    /// A generator built from other generators draws its components through
    /// this, so each component's choices get a span of their own.
    public func drawSilently<Value>(_ generator: some Generator<Value>) throws -> Value {
        try withSpan(label: generator.label) {
            try generator.draw(in: self)
        }
    }

    /// Rejects the current draw when a property precondition is false.
    public func assume(_ condition: @autoclosure () -> Bool) throws {
        guard condition() else {
            throw TestControl.invalid
        }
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

    func filtered<Value>(
        _ generator: some Generator<Value>,
        by predicate: (Value) throws -> Bool,
    ) throws -> Value {
        for _ in 0..<HEGEL_FILTER_ATTEMPTS {
            try startSpan(label: filterAttemptLabel)
            let value: Value
            let accepted: Bool
            do {
                value = try drawSilently(generator)
                accepted = try predicate(value)
            } catch {
                try abandonSpan(after: error)
            }
            // A rejected attempt is discarded so the shrinker can remove its choices.
            try stopSpan(discard: !accepted)
            if accepted {
                return value
            }
        }
        throw TestControl.invalid
    }

    func array<Element>(
        of element: some Generator<Element>,
        size: ValidatedSizeBounds,
    ) throws -> [Element] {
        unsafe try withCollection(size: size) { collection in
            var elements: [Element] = []
            while unsafe try collectionHasMore(collection) {
                elements.append(try drawSilently(element))
            }
            return elements
        }
    }

    func set<Element>(
        of element: some Generator<Element>,
        size: ValidatedSizeBounds,
    ) throws -> Set<Element> {
        unsafe try withCollection(size: size) { collection in
            var values: Set<Element> = []
            while unsafe try collectionHasMore(collection) {
                guard values.insert(try drawSilently(element)).inserted else {
                    unsafe try reject(collection)
                    continue
                }
            }
            return values
        }
    }

    func dictionary<Key, Value>(
        keys: some Generator<Key>,
        values: some Generator<Value>,
        size: ValidatedSizeBounds,
    ) throws -> [Key: Value] {
        unsafe try withCollection(size: size) { collection in
            var dictionary: [Key: Value] = [:]
            while unsafe try collectionHasMore(collection) {
                let key = try drawSilently(keys)
                guard dictionary.index(forKey: key) == nil else {
                    unsafe try reject(collection)
                    continue
                }
                dictionary[key] = try drawSilently(values)
            }
            return dictionary
        }
    }

    private func withSpan<Result>(
        label: GeneratorLabel,
        _ body: () throws -> Result,
    ) throws -> Result {
        try startSpan(label: label)
        let result: Result
        do {
            result = try body()
        } catch {
            try abandonSpan(after: error)
        }
        try stopSpan(discard: false)
        return result
    }

    private func startSpan(label: GeneratorLabel) throws {
        try checkDraw(
            unsafe hegel_start_span(context.handle, handle, label.rawValue)
        )
    }

    private func stopSpan(discard: Bool) throws {
        try checkDraw(
            unsafe hegel_stop_span(context.handle, handle, discard)
        )
    }

    /// Closes the innermost span while `error` unwinds through it, then rethrows.
    private func abandonSpan(after error: any Error) throws -> Never {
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
            nonisolated(unsafe) let testCase = try unsafe TestCase(handle: clone)
            return unsafe testCase
        } catch {
            _ = unsafe hegel_test_case_free(context.handle, clone)
            throw error
        }
    }

    private func withCollection<Result>(
        size: ValidatedSizeBounds,
        _ body: (OpaquePointer) throws -> Result,
    ) throws -> Result {
        var collection: OpaquePointer?
        try checkDraw(
            unsafe hegel_new_collection(
                context.handle,
                handle,
                UInt64(size.minimum),
                size.cMaximum,
                &collection,
            )
        )
        guard let collection = unsafe collection else {
            throw HegelError("Hegel returned an empty collection handle.")
        }
        defer {
            _ = unsafe hegel_collection_free(context.handle, collection)
        }
        return unsafe try body(collection)
    }

    private func collectionHasMore(_ collection: OpaquePointer) throws -> Bool {
        var more = false
        try checkDraw(
            unsafe hegel_collection_more(
                context.handle,
                handle,
                collection,
                &more,
            )
        )
        return more
    }

    private func reject(_ collection: OpaquePointer) throws {
        try checkDraw(
            unsafe hegel_collection_reject(
                context.handle,
                handle,
                collection,
                nil,
            )
        )
    }
}

private let filterAttemptLabel = GeneratorLabel("hegel-swift.filter.attempt")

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
