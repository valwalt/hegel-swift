import CHegel

enum TestControl: Error {
    case invalid
    case overrun
}

enum TestStatus {
    case valid
    case invalid
    case overrun
    case interesting(String)
}

/// One linear test case supplied by Hegel.
///
/// A test case can be borrowed for any number of draws. The runner consumes it
/// exactly once when the property finishes.
@safe
public struct TestCase: ~Copyable {
    var context: Context
    var handle: OpaquePointer

    init(handle: OpaquePointer) throws(HegelError) {
        self.context = try Context()
        unsafe self.handle = handle
    }

    deinit {
        _ = unsafe hegel_test_case_free(context.handle, handle)
    }

    /// Draws a value from a generator.
    public func draw<Value>(_ generator: Gen<Value>) throws -> Value {
        try generator.draw(self)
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
        let result = unsafe label.withCString { label in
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
        let result = unsafe label.withCString { label in
            unsafe hegel_event(context.handle, handle, label)
        }
        try context.check(result)
    }

    /// Records a finite numeric observation. A label may be observed repeatedly.
    /// Enable `Settings.showStatistics` to print the distribution summary.
    public func event(_ value: Double, label: String) throws(HegelError) {
        let result = unsafe label.withCString { label in
            unsafe hegel_event_value(context.handle, handle, value, label)
        }
        try context.check(result)
    }

    consuming func complete(_ status: TestStatus) throws {
        let result: hegel_result_t
        switch status {
        case .valid:
            result = unsafe hegel_mark_complete(
                context.handle,
                handle,
                UInt32(HEGEL_STATUS_VALID.rawValue),
                nil,
            )
        case .invalid:
            result = unsafe hegel_mark_complete(
                context.handle,
                handle,
                UInt32(HEGEL_STATUS_INVALID.rawValue),
                nil,
            )
        case .overrun:
            result = unsafe hegel_mark_complete(
                context.handle,
                handle,
                UInt32(HEGEL_STATUS_OVERRUN.rawValue),
                nil,
            )
        case .interesting(let origin):
            result = unsafe origin.withCString { origin in
                unsafe hegel_mark_complete(
                    context.handle,
                    handle,
                    UInt32(HEGEL_STATUS_INTERESTING.rawValue),
                    origin,
                )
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
        let result = unsafe minimum.withUnsafeBufferPointer { minimum in
            unsafe maximum.withUnsafeBufferPointer { maximum in
                unsafe output.withUnsafeMutableBufferPointer { output in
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

    func float(
        minimum: Float,
        maximum: Float,
        allowingNaN: Bool,
        allowingInfinity: Bool,
        allowingSubnormal: Bool,
        excludingMinimum: Bool = false,
        excludingMaximum: Bool = false,
    ) throws -> Float {
        var value = 0.0
        let result = unsafe hegel_generate_float(
            context.handle,
            handle,
            32,
            Double(minimum),
            Double(maximum),
            allowingNaN,
            allowingInfinity,
            excludingMinimum,
            excludingMaximum,
            Double(allowingSubnormal ? Float.leastNonzeroMagnitude : Float.leastNormalMagnitude),
            &value,
        )
        try checkDraw(result)
        return Float(value)
    }

    func float(
        minimum: Double,
        maximum: Double,
        allowingNaN: Bool,
        allowingInfinity: Bool,
        allowingSubnormal: Bool,
        excludingMinimum: Bool = false,
        excludingMaximum: Bool = false,
    ) throws -> Double {
        var value = 0.0
        let result = unsafe hegel_generate_float(
            context.handle,
            handle,
            64,
            minimum,
            maximum,
            allowingNaN,
            allowingInfinity,
            excludingMinimum,
            excludingMaximum,
            allowingSubnormal ? Double.leastNonzeroMagnitude : Double.leastNormalMagnitude,
            &value,
        )
        try checkDraw(result)
        return value
    }

    func bytes(size: ClosedRange<Int>) throws -> [UInt8] {
        var output = unsafe hegel_generate_bytes_result_t(data: nil, len: 0)
        try checkDraw(
            unsafe hegel_generate_bytes(
                context.handle,
                handle,
                UInt64(size.lowerBound),
                UInt64(size.upperBound),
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
        var output = unsafe hegel_generate_string_result_t(data: nil, len: 0)
        try checkDraw(
            unsafe hegel_generate_string(
                context.handle,
                handle,
                generator.handle,
                &output,
            )
        )
        defer {
            _ = unsafe hegel_generate_string_result_free(context.handle, &output)
        }
        let bytes = unsafe UnsafeRawBufferPointer(
            start: output.data,
            count: output.len,
        ).bindMemory(to: UInt8.self)
        return unsafe String(decoding: bytes, as: UTF8.self)
    }

    func filtered<Value>(
        _ generator: Gen<Value>,
        label: GeneratorLabel,
        by predicate: (Value) throws -> Bool,
    ) throws -> Value {
        for _ in 0..<3 {
            try checkDraw(
                unsafe hegel_start_span(
                    context.handle,
                    handle,
                    label.rawValue,
                )
            )
            let value: Value
            let accepted: Bool
            do {
                value = try generator.draw(self)
                accepted = try predicate(value)
            } catch {
                _ = unsafe hegel_stop_span(context.handle, handle, false)
                throw error
            }
            guard accepted else {
                try checkDraw(
                    unsafe hegel_stop_span(context.handle, handle, true)
                )
                continue
            }
            try checkDraw(
                unsafe hegel_stop_span(context.handle, handle, false)
            )
            return value
        }
        throw TestControl.invalid
    }

    func array<Element>(
        of element: Gen<Element>,
        size: ValidatedSizeBounds,
        label: GeneratorLabel,
    ) throws -> [Element] {
        let elementLabel = GeneratorLabel("hegel-swift.arrayElement", components: [element.label])
        return unsafe try withCollection(
            label: label.rawValue,
            size: size,
        ) { collection in
            var elements: [Element] = []
            while unsafe try collectionHasMore(collection) {
                let value = try withSpan(
                    label: elementLabel
                ) {
                    try element.draw(self)
                }
                elements.append(value)
            }
            return elements
        }
    }

    func set<Element>(
        of element: Gen<Element>,
        size: ValidatedSizeBounds,
        label: GeneratorLabel,
    ) throws -> Set<Element> {
        let elementLabel = GeneratorLabel("hegel-swift.setElement", components: [element.label])
        return unsafe try withCollection(
            label: label.rawValue,
            size: size,
        ) { collection in
            var values: Set<Element> = []
            while unsafe try collectionHasMore(collection) {
                let candidate = try withSpan(
                    label: elementLabel
                ) {
                    try element.draw(self)
                }
                guard values.insert(candidate).inserted else {
                    unsafe try reject(collection)
                    continue
                }
            }
            return values
        }
    }

    func dictionary<Key, Value>(
        keys: Gen<Key>,
        values: Gen<Value>,
        size: ValidatedSizeBounds,
        label: GeneratorLabel,
    ) throws -> [Key: Value] {
        let entryLabel = GeneratorLabel(
            "hegel-swift.dictionaryEntry",
            components: [keys.label, values.label],
        )
        return unsafe try withCollection(
            label: label.rawValue,
            size: size,
        ) { collection in
            var dictionary: [Key: Value] = [:]
            while unsafe try collectionHasMore(collection) {
                try checkDraw(
                    unsafe hegel_start_span(
                        context.handle,
                        handle,
                        entryLabel.rawValue,
                    )
                )
                let key: Key
                do {
                    key = try keys.draw(self)
                } catch {
                    _ = unsafe hegel_stop_span(context.handle, handle, false)
                    throw error
                }
                guard dictionary.index(forKey: key) == nil else {
                    do {
                        unsafe try reject(collection)
                    } catch {
                        _ = unsafe hegel_stop_span(context.handle, handle, false)
                        throw error
                    }
                    try checkDraw(
                        unsafe hegel_stop_span(context.handle, handle, true)
                    )
                    continue
                }
                do {
                    dictionary[key] = try values.draw(self)
                } catch {
                    _ = unsafe hegel_stop_span(context.handle, handle, false)
                    throw error
                }
                try checkDraw(
                    unsafe hegel_stop_span(context.handle, handle, false)
                )
            }
            return dictionary
        }
    }

    func withSpan<Result>(
        label: GeneratorLabel,
        _ body: () throws -> Result,
    ) throws -> Result {
        try withSpan(label: label.rawValue, body)
    }

    func withSpan<Result>(
        label: UInt64,
        _ body: () throws -> Result,
    ) throws -> Result {
        try checkDraw(
            unsafe hegel_start_span(context.handle, handle, label)
        )
        let result: Result
        do {
            result = try body()
        } catch {
            _ = unsafe hegel_stop_span(context.handle, handle, false)
            throw error
        }
        try checkDraw(
            unsafe hegel_stop_span(context.handle, handle, false)
        )
        return result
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
        label: UInt64,
        size: ValidatedSizeBounds,
        _ body: (OpaquePointer) throws -> Result,
    ) throws -> Result {
        try withSpan(label: label) {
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
