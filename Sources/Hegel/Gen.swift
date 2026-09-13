/// A value recipe drawn and shrunk by Hegel.
public struct Gen<Value> {
    package var label: GeneratorLabel
    var draw: (borrowing TestCase) throws -> Value

    /// Creates a generator from an imperative sequence of draws.
    ///
    /// The declaration site identifies this recipe to the shrinker. Supply a unique
    /// `name` to share its identity across declaration sites or source rearrangements.
    public init(
        name: String? = nil,
        fileID: StaticString = #fileID,
        line: UInt = #line,
        column: UInt = #column,
        _ draw: @escaping (borrowing TestCase) throws -> Value,
    ) {
        let label = GeneratorLabel(
            "hegel-swift.custom<\(String(describing: Value.self))>:\(name ?? "\(fileID):\(line):\(column)")"
        )
        self.init(label: label) { testCase in
            try testCase.withSpan(label: label) {
                try draw(testCase)
            }
        }
    }

    init(
        label: GeneratorLabel,
        draw: @escaping (borrowing TestCase) throws -> Value,
    ) {
        self.label = label
        self.draw = draw
    }
}

// MARK: - Composition

extension Gen {
    /// Always generates the given value.
    public static func constant(_ value: Value) -> Self {
        Self(
            label: GeneratorLabel("hegel-swift.constant<\(String(describing: Value.self))>")
        ) { _ in value }
    }

    /// Generates one of the supplied values in their stable iteration order.
    public static func sampled(
        from values: some BidirectionalCollection<Value>
    ) -> Self {
        let values = Array(values)
        precondition(!values.isEmpty)
        let label = GeneratorLabel("hegel-swift.sampled<\(String(describing: Value.self))>")
        return Self(label: label) { testCase in
            try testCase.withSpan(label: label) {
                let index = try testCase.integer(in: 0...(values.count - 1))
                return values[index]
            }
        }
    }

    /// Generates one of the supplied values after putting them in a deterministic total order.
    public static func sampled(
        from values: some Collection<Value>,
        sortedBy areInIncreasingOrder: (Value, Value) -> Bool,
    ) -> Self {
        sampled(from: values.sorted(by: areInIncreasingOrder))
    }

    /// Generates one of the supplied values after putting them in a deterministic total order.
    @_disfavoredOverload
    public static func sampled(from values: some Collection<Value>) -> Self
    where Value: Comparable {
        sampled(from: values.sorted())
    }

    /// Returns a generator over the supplied values, or `nil` when they are empty.
    public static func sampledIfPresent(
        from values: some BidirectionalCollection<Value>
    ) -> Self? {
        guard !values.isEmpty else { return nil }
        return sampled(from: values)
    }

    /// Returns a stably ordered generator, or `nil` when no values are supplied.
    public static func sampledIfPresent(
        from values: some Collection<Value>,
        sortedBy areInIncreasingOrder: (Value, Value) -> Bool,
    ) -> Self? {
        guard !values.isEmpty else { return nil }
        return sampled(from: values, sortedBy: areInIncreasingOrder)
    }

    /// Generates a value from one of the supplied generators.
    public static func oneOf(_ generators: Self?...) -> Self {
        oneOf(generators.compactMap(\.self))
    }

    /// Generates a value from one of the supplied generators.
    public static func oneOf(_ generators: [Self]) -> Self {
        precondition(!generators.isEmpty)
        let label = GeneratorLabel("hegel-swift.oneOf", components: generators.map(\.label))
        return Self(label: label) { testCase in
            try testCase.withSpan(label: label) {
                let index = try testCase.integer(in: 0...(generators.count - 1))
                return try generators[index].draw(testCase)
            }
        }
    }

    /// Transforms generated values without changing their choices.
    public func map<NewValue>(
        _ transform: @escaping (Value) throws -> NewValue
    ) -> Gen<NewValue> {
        let label = GeneratorLabel("hegel-swift.map", components: [label])
        return Gen<NewValue>(label: label) { testCase in
            try testCase.withSpan(label: label) {
                try transform(draw(testCase))
            }
        }
    }

    /// Chooses a subsequent generator from the generated value.
    public func flatMap<NewValue>(
        _ transform: @escaping (Value) throws -> Gen<NewValue>
    ) -> Gen<NewValue> {
        let label = GeneratorLabel("hegel-swift.flatMap", components: [label])
        return .init(label: label) { testCase in
            try testCase.withSpan(label: label) {
                let generator = try transform(draw(testCase))
                return try generator.draw(testCase)
            }
        }
    }

    /// Keeps only values accepted by the predicate.
    /// Each draw tries the original generator up to three times before rejecting the test case.
    public func filter(
        _ predicate: @escaping (Value) throws -> Bool
    ) -> Self {
        let label = GeneratorLabel("hegel-swift.filter", components: [label])
        return .init(label: label) { testCase in
            try testCase.filtered(self, label: label, by: predicate)
        }
    }

    /// Generates either no value or a value from this generator.
    public func optional(probabilityOfSome probability: Double = 0.5) -> Gen<Value?> {
        precondition((0...1).contains(probability))
        let label = GeneratorLabel("hegel-swift.optional", components: [label])
        return Gen<Value?>(label: label) { testCase in
            try testCase.withSpan(label: label) {
                guard try testCase.boolean(probability: probability) else {
                    return nil
                }
                return try draw(testCase)
            }
        }
    }
}

extension Gen where Value: CaseIterable, Value.AllCases: BidirectionalCollection {
    /// Generates one of the type's cases.
    public static var cases: Self {
        sampled(from: Value.allCases)
    }
}

// MARK: - Scalar values

extension Gen where Value: FixedWidthInteger {
    /// Generates integers across the type's full range.
    public static var integers: Self {
        integers(in: Value.min...Value.max)
    }

    /// Generates integers of the given type across its full range.
    public static func integers(_: Value.Type) -> Self {
        integers
    }

    /// Generates integers within the given bounds.
    public static func integers(in range: some RangeBounds<Value>) -> Self {
        let minimum = inclusiveLowerBound(range.lowerEndpoint, default: Value.min)
        let maximum = inclusiveUpperBound(range.upperEndpoint) ?? Value.max
        precondition(minimum <= maximum)
        return .init(
            label: GeneratorLabel("hegel-swift.integers<\(String(describing: Value.self))>")
        ) { testCase in
            try testCase.integer(in: minimum...maximum)
        }
    }

    /// Generates integers of the given type within the given bounds.
    public static func integers<Bounds>(
        _: Value.Type,
        in range: Bounds,
    ) -> Self where Bounds: RangeBounds<Value> {
        integers(in: range)
    }
}

extension Gen where Value == Int {
    /// Generates integers across `Int`'s full range.
    public static var integers: Self {
        integers(in: Int.min...Int.max)
    }
}

extension Gen where Value == Bool {
    /// Generates uniformly distributed booleans.
    public static var booleans: Self {
        booleans()
    }

    /// Generates booleans that are true with the given probability.
    public static func booleans(probability: Double = 0.5) -> Self {
        precondition((0...1).contains(probability))
        return Self(
            label: GeneratorLabel("hegel-swift.booleans")
        ) { testCase in
            try testCase.boolean(probability: probability)
        }
    }
}

extension Gen where Value == Float {
    /// Generates finite floating-point values, including subnormal values.
    public static var floats: Self {
        floats()
    }

    /// Generates floating-point values within the given bounds.
    ///
    /// NaN is excluded unless explicitly allowed. Infinity is allowed by default
    /// only when the range has an unbounded endpoint. The default range has both
    /// endpoints, so it produces finite values. Subnormal values are allowed by default.
    public static func floats(
        in range: some RangeBounds<Float> = -.infinity ... .infinity,
        allowingNaN: Bool? = nil,
        allowingInfinity: Bool? = nil,
        allowingSubnormal: Bool = true,
    ) -> Self {
        let lower = range.lowerEndpoint
        let upper = range.upperEndpoint
        let minimum = lower?.value ?? -.infinity
        let maximum = upper?.value ?? .infinity
        precondition(!minimum.isNaN && !maximum.isNaN)
        precondition(minimum <= maximum)
        precondition(
            minimum < maximum
                || (lower?.isInclusive != false && upper?.isInclusive != false)
        )
        return .init(
            label: GeneratorLabel("hegel-swift.floats<\(String(describing: Value.self))>")
        ) { testCase in
            try testCase.float(
                minimum: minimum,
                maximum: maximum,
                allowingNaN: allowingNaN ?? false,
                allowingInfinity: allowingInfinity ?? (lower == nil || upper == nil),
                allowingSubnormal: allowingSubnormal,
                excludingMinimum: lower?.isInclusive == false,
                excludingMaximum: upper?.isInclusive == false,
            )
        }
    }
}

extension Gen where Value == Double {
    /// Generates finite floating-point values, including subnormal values.
    public static var doubles: Self {
        doubles()
    }

    /// Generates floating-point values within the given bounds.
    ///
    /// NaN is excluded unless explicitly allowed. Infinity is allowed by default
    /// only when the range has an unbounded endpoint. The default range has both
    /// endpoints, so it produces finite values. Subnormal values are allowed by default.
    public static func doubles(
        in range: some RangeBounds<Double> = -.infinity ... .infinity,
        allowingNaN: Bool? = nil,
        allowingInfinity: Bool? = nil,
        allowingSubnormal: Bool = true,
    ) -> Self {
        let lower = range.lowerEndpoint
        let upper = range.upperEndpoint
        let minimum = lower?.value ?? -.infinity
        let maximum = upper?.value ?? .infinity
        precondition(!minimum.isNaN && !maximum.isNaN)
        precondition(minimum <= maximum)
        precondition(
            minimum < maximum
                || (lower?.isInclusive != false && upper?.isInclusive != false)
        )
        return .init(
            label: GeneratorLabel("hegel-swift.floats<\(String(describing: Value.self))>")
        ) { testCase in
            try testCase.float(
                minimum: minimum,
                maximum: maximum,
                allowingNaN: allowingNaN ?? false,
                allowingInfinity: allowingInfinity ?? (lower == nil || upper == nil),
                allowingSubnormal: allowingSubnormal,
                excludingMinimum: lower?.isInclusive == false,
                excludingMaximum: upper?.isInclusive == false,
            )
        }
    }
}

extension Gen where Value == [UInt8] {
    /// Generates byte strings using Hegel's default size budget.
    public static var bytes: Self {
        bytes(size: ValidatedSizeBounds())
    }

    /// Generates byte strings whose sizes fall within the given bounds.
    public static func bytes(size: some RangeBounds<Int>) -> Self {
        bytes(size: ValidatedSizeBounds(size))
    }

    private static func bytes(size: ValidatedSizeBounds) -> Self {
        let size = size.resolvedForDirectGeneration()
        return .init(label: GeneratorLabel("hegel-swift.bytes")) { testCase in
            try testCase.bytes(size: size)
        }
    }
}

extension Gen where Value == String {
    /// Generates Unicode strings using Hegel's default size budget.
    public static var strings: Self {
        strings(size: ValidatedSizeBounds())
    }

    /// Generates Unicode strings whose scalar counts fall within the given bounds.
    public static func strings(size: some RangeBounds<Int>) -> Self {
        strings(size: ValidatedSizeBounds(size))
    }

    private static func strings(size: ValidatedSizeBounds) -> Self {
        let size = size.resolvedForDirectGeneration()
        let specification = Result {
            try StringGeneratorHandle.text(size: size)
        }
        return .init(label: GeneratorLabel("hegel-swift.strings")) { testCase in
            try testCase.string(using: specification.get())
        }
    }
}

extension Gen where Value == Unicode.Scalar {
    /// Generates arbitrary Unicode scalar values.
    public static var unicodeScalars: Self {
        let specification = Result {
            try StringGeneratorHandle.text(size: 1...1)
        }
        return .init(label: GeneratorLabel("hegel-swift.unicodeScalars")) { testCase in
            let string = try testCase.string(using: specification.get())
            guard let scalar = string.unicodeScalars.first else {
                throw HegelError("Hegel generated an empty Unicode scalar.")
            }
            return scalar
        }
    }
}

extension Gen where Value == Character {
    /// Generates single-scalar characters.
    public static var characters: Self {
        Gen<Unicode.Scalar>.unicodeScalars.map {
            Character(String($0))
        }
    }
}

// MARK: - Collections and products

extension Gen {
    /// Generates arrays whose sizes are chosen by Hegel.
    public static func arrays<Element>(
        of element: Gen<Element>
    ) -> Self where Value == [Element] {
        arrays(of: element, size: ValidatedSizeBounds())
    }

    /// Generates arrays whose sizes fall within the given bounds.
    public static func arrays<Element>(
        of element: Gen<Element>,
        size: some RangeBounds<Int>,
    ) -> Self where Value == [Element] {
        arrays(of: element, size: ValidatedSizeBounds(size))
    }

    private static func arrays<Element>(
        of element: Gen<Element>,
        size: ValidatedSizeBounds,
    ) -> Self where Value == [Element] {
        let label = GeneratorLabel("hegel-swift.arrays", components: [element.label])
        return .init(label: label) { testCase in
            try testCase.array(of: element, size: size, label: label)
        }
    }

    /// Generates a fixed-size inline array.
    public static func inlineArrays<let count: Int, Element>(
        of element: Gen<Element>
    ) -> Self where Value == [count of Element] {
        let label = GeneratorLabel("hegel-swift.inlineArrays", components: [element.label])
        return .init(label: label) { testCase in
            try testCase.withSpan(label: label) {
                try [count of Element] { _ in
                    try element.draw(testCase)
                }
            }
        }
    }

    /// Generates sets whose sizes are chosen by Hegel.
    public static func sets<Element>(
        of element: Gen<Element>
    ) -> Self where Value == Set<Element> {
        sets(of: element, size: ValidatedSizeBounds())
    }

    /// Generates sets whose sizes fall within the given bounds.
    public static func sets<Element>(
        of element: Gen<Element>,
        size: some RangeBounds<Int>,
    ) -> Self where Value == Set<Element> {
        sets(of: element, size: ValidatedSizeBounds(size))
    }

    private static func sets<Element>(
        of element: Gen<Element>,
        size: ValidatedSizeBounds,
    ) -> Self where Value == Set<Element> {
        let label = GeneratorLabel("hegel-swift.sets", components: [element.label])
        return .init(label: label) { testCase in
            try testCase.set(of: element, size: size, label: label)
        }
    }

    /// Generates dictionaries whose sizes are chosen by Hegel.
    public static func dictionaries<Key, Element>(
        keys: Gen<Key>,
        values: Gen<Element>,
    ) -> Self where Value == [Key: Element] {
        dictionaries(keys: keys, values: values, size: ValidatedSizeBounds())
    }

    /// Generates dictionaries whose sizes fall within the given bounds.
    public static func dictionaries<Key, Element>(
        keys: Gen<Key>,
        values: Gen<Element>,
        size: some RangeBounds<Int>,
    ) -> Self where Value == [Key: Element] {
        dictionaries(
            keys: keys,
            values: values,
            size: ValidatedSizeBounds(size),
        )
    }

    private static func dictionaries<Key, Element>(
        keys: Gen<Key>,
        values: Gen<Element>,
        size: ValidatedSizeBounds,
    ) -> Self where Value == [Key: Element] {
        let label = GeneratorLabel(
            "hegel-swift.dictionaries",
            components: [keys.label, values.label],
        )
        return .init(label: label) { testCase in
            try testCase.dictionary(keys: keys, values: values, size: size, label: label)
        }
    }

    /// Generates a fixed-shape tuple from its component generators.
    public static func tuple<each Element>(
        _ elements: repeat Gen<each Element>
    ) -> Self where Value == (repeat each Element) {
        var components: [GeneratorLabel] = []
        for element in repeat each elements {
            components.append(element.label)
        }
        let label = GeneratorLabel("hegel-swift.tuple", components: components)
        return .init(label: label) { testCase in
            try testCase.withSpan(label: label) {
                (repeat try (each elements).draw(testCase))
            }
        }
    }
}
