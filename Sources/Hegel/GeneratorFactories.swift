// Factories are static members of `Generator`, so they read as leading-dot
// expressions wherever a generator is expected:
//
//     try testCase.draw(.arrays(of: .integers(in: 0...10)))
//
// Integer and floating-point literals in a range default to `Int` and `Double`.
// For another type, give the generator a contextual type
// (`let bytes: some Generator<UInt8> = .integers(in: 200...255)`) or type one bound.

// MARK: - Simple recipes

extension Generator {
    /// Always generates the given value.
    public static func constant<Output>(_ value: Output) -> Self
    where Self == Generators.Constant<Output> {
        .init(
            value: value,
            label: GeneratorLabel("hegel-swift.constant<\(String(describing: Output.self))>"),
        )
    }

    /// Generates one of the supplied values in their stable iteration order.
    public static func sampled<Output>(from values: some BidirectionalCollection<Output>) -> Self
    where Self == Generators.Sampled<Output> {
        let values = Array(values)
        precondition(!values.isEmpty)
        return .init(
            values: values,
            label: GeneratorLabel("hegel-swift.sampled<\(String(describing: Output.self))>"),
        )
    }

    /// Generates one of the supplied values after putting them in a deterministic total order.
    public static func sampled<Output>(
        from values: some Collection<Output>,
        sortedBy areInIncreasingOrder: (Output, Output) -> Bool,
    ) -> Self where Self == Generators.Sampled<Output> {
        .sampled(from: values.sorted(by: areInIncreasingOrder))
    }

    /// Generates one of the supplied values after putting them in a deterministic total order.
    @_disfavoredOverload
    public static func sampled<Output: Comparable>(from values: some Collection<Output>) -> Self
    where Self == Generators.Sampled<Output> {
        .sampled(from: values.sorted())
    }

    /// Returns a generator over the supplied values, or `nil` when they are empty.
    public static func sampledIfPresent<Output>(
        from values: some BidirectionalCollection<Output>
    ) -> Self? where Self == Generators.Sampled<Output> {
        guard !values.isEmpty else { return nil }
        return .sampled(from: values)
    }

    /// Returns a stably ordered generator, or `nil` when no values are supplied.
    public static func sampledIfPresent<Output>(
        from values: some Collection<Output>,
        sortedBy areInIncreasingOrder: (Output, Output) -> Bool,
    ) -> Self? where Self == Generators.Sampled<Output> {
        guard !values.isEmpty else { return nil }
        return .sampled(from: values, sortedBy: areInIncreasingOrder)
    }

    /// Generates one of the type's cases.
    public static func cases<Output: CaseIterable>(_: Output.Type = Output.self) -> Self
    where Self == Generators.Sampled<Output>, Output.AllCases: BidirectionalCollection {
        .sampled(from: Output.allCases)
    }

    /// Generates a value from one of the supplied generators, skipping `nil` ones.
    public static func oneOf<Output>(_ generators: (any Generator<Output>)?...) -> Self
    where Self == Generators.OneOf<Output> {
        .oneOf(generators.compactMap(\.self))
    }

    /// Generates a value from one of the supplied generators.
    public static func oneOf<Output>(_ generators: [any Generator<Output>]) -> Self
    where Self == Generators.OneOf<Output> {
        precondition(!generators.isEmpty)
        return .init(
            generators: generators.map { AnyGenerator($0) },
            label: GeneratorLabel("hegel-swift.oneOf", components: generators.map(\.label)),
        )
    }
}

// MARK: - Numbers

extension Generator {
    /// Generates integers within the given bounds.
    public static func integers<Integer: FixedWidthInteger>(
        in range: some RangeBounds<Integer>
    ) -> Self where Self == Generators.Integers<Integer> {
        let minimum = inclusiveLowerBound(range.lowerEndpoint, default: Integer.min)
        let maximum = inclusiveUpperBound(range.upperEndpoint) ?? Integer.max
        precondition(minimum <= maximum)
        return .init(
            range: minimum...maximum,
            label: GeneratorLabel("hegel-swift.integers<\(String(describing: Integer.self))>"),
        )
    }

    /// Generates integers across the given type's full range.
    public static func integers<Integer: FixedWidthInteger>(_: Integer.Type) -> Self
    where Self == Generators.Integers<Integer> {
        .integers(in: Integer.min...Integer.max)
    }

    /// Generates floating-point values within the given bounds.
    ///
    /// NaN is excluded unless explicitly allowed. Infinity is allowed by default
    /// only when the range has an unbounded endpoint. Subnormal values are allowed
    /// by default. Hegel generates `Float` and `Double` values.
    public static func floats<Floating: BinaryFloatingPoint>(
        in range: some RangeBounds<Floating>,
        allowingNaN: Bool? = nil,
        allowingInfinity: Bool? = nil,
        allowingSubnormal: Bool = true,
    ) -> Self where Self == Generators.Floats<Floating> {
        .init(
            options: FloatingPointOptions(
                in: range,
                allowingNaN: allowingNaN,
                allowingInfinity: allowingInfinity,
                allowingSubnormal: allowingSubnormal,
            ),
            label: GeneratorLabel("hegel-swift.floats<\(String(describing: Floating.self))>"),
        )
    }

    /// Generates floating-point values of the given type.
    ///
    /// The values are finite unless NaN or infinity is explicitly allowed.
    public static func floats<Floating: BinaryFloatingPoint>(
        _: Floating.Type,
        allowingNaN: Bool = false,
        allowingInfinity: Bool = false,
        allowingSubnormal: Bool = true,
    ) -> Self where Self == Generators.Floats<Floating> {
        .floats(
            in: -Floating.infinity...Floating.infinity,
            allowingNaN: allowingNaN,
            allowingInfinity: allowingInfinity,
            allowingSubnormal: allowingSubnormal,
        )
    }
}

extension Generator where Self == Generators.Integers<Int> {
    /// Generates integers across `Int`'s full range.
    public static var integers: Self {
        .integers(Int.self)
    }
}

extension Generator where Self == Generators.Floats<Double> {
    /// Generates finite `Double` values, including subnormal values.
    public static var floats: Self {
        .floats(Double.self)
    }
}

extension Generator where Self == Generators.Booleans {
    /// Generates uniformly distributed booleans.
    public static var booleans: Self {
        .booleans()
    }

    /// Generates booleans that are true with the given probability.
    public static func booleans(probability: Double = 0.5) -> Self {
        precondition((0...1).contains(probability))
        return .init(probability: probability, label: GeneratorLabel("hegel-swift.booleans"))
    }
}

// MARK: - Bytes and text

extension Generator where Self == Generators.Bytes {
    /// Generates byte strings using Hegel's default size budget.
    public static var bytes: Self {
        .bytes(size: ValidatedSizeBounds())
    }

    /// Generates byte strings whose sizes fall within the given bounds.
    public static func bytes(size: some RangeBounds<Int>) -> Self {
        .bytes(size: ValidatedSizeBounds(size))
    }

    private static func bytes(size: ValidatedSizeBounds) -> Self {
        .init(size: size, label: GeneratorLabel("hegel-swift.bytes"))
    }
}

extension Generator where Self == Generators.Strings {
    /// Generates Unicode strings using Hegel's default size budget.
    public static var strings: Self {
        .strings(of: .unicode)
    }

    /// Generates strings of the scalars of `alphabet`, using Hegel's
    /// default size budget.
    public static func strings(of alphabet: Alphabet) -> Self {
        .strings(of: alphabet, size: ValidatedSizeBounds())
    }

    /// Generates strings of the scalars of `alphabet`, whose scalar counts
    /// fall within the given bounds.
    public static func strings(
        of alphabet: Alphabet = .unicode,
        size: some RangeBounds<Int>,
    ) -> Self {
        .strings(of: alphabet, size: ValidatedSizeBounds(size))
    }

    private static func strings(of alphabet: Alphabet, size: ValidatedSizeBounds) -> Self {
        .init(
            specification: Result {
                try StringGeneratorHandle.text(size: size, alphabet: alphabet)
            },
            label: GeneratorLabel("hegel-swift.strings"),
        )
    }

    /// Generates strings that `pattern`, in Python `re` syntax, matches
    /// entirely, drawing only scalars of `alphabet` when given.
    ///
    /// Each string is a single choice, which shrinks within the pattern.
    public static func strings(of alphabet: Alphabet? = nil, matching pattern: String) -> Self {
        .init(
            specification: Result {
                try StringGeneratorHandle.regex(pattern, fullMatch: true, alphabet: alphabet)
            },
            label: GeneratorLabel("hegel-swift.strings.matching"),
        )
    }

    /// Generates strings that contain a match of `pattern`, in Python `re`
    /// syntax, drawing only scalars of `alphabet` when given.
    ///
    /// Each string is a single choice, which shrinks within the pattern.
    public static func strings(
        of alphabet: Alphabet? = nil,
        containingMatchOf pattern: String,
    ) -> Self {
        .init(
            specification: Result {
                try StringGeneratorHandle.regex(pattern, fullMatch: false, alphabet: alphabet)
            },
            label: GeneratorLabel("hegel-swift.strings.containingMatch"),
        )
    }

    /// Generates email addresses such as `alice@example.com`.
    public static var emails: Self {
        .init(
            specification: Result { try StringGeneratorHandle.emails() },
            label: GeneratorLabel("hegel-swift.emails"),
        )
    }

    /// Generates `http` and `https` URLs.
    public static var urls: Self {
        .init(
            specification: Result { try StringGeneratorHandle.urls() },
            label: GeneratorLabel("hegel-swift.urls"),
        )
    }

    /// Generates fully qualified domain names.
    public static var domains: Self {
        .domains(maxLength: 255)
    }

    /// Generates fully qualified domain names of at most `maxLength`
    /// characters, which must be from 4 through 255.
    public static func domains(maxLength: Int) -> Self {
        precondition(
            (4...255).contains(maxLength),
            "A domain's maximum length must be in 4...255.",
        )
        return .init(
            specification: Result { try StringGeneratorHandle.domains(maxLength: maxLength) },
            label: GeneratorLabel("hegel-swift.domains"),
        )
    }
}

extension Generator where Self == Generators.UnicodeScalars {
    /// Generates arbitrary Unicode scalar values.
    public static var unicodeScalars: Self {
        .unicodeScalars(of: .unicode)
    }

    /// Generates scalars of `alphabet`.
    public static func unicodeScalars(of alphabet: Alphabet) -> Self {
        .init(
            specification: Result {
                try StringGeneratorHandle.text(
                    size: ValidatedSizeBounds(minimum: 1, maximum: 1),
                    alphabet: alphabet,
                )
            },
            label: GeneratorLabel("hegel-swift.unicodeScalars"),
        )
    }
}

extension Generator where Self == Generators.Mapped<Generators.UnicodeScalars, Character> {
    /// Generates single-scalar characters.
    public static var characters: Self {
        .characters(of: .unicode)
    }

    /// Generates single-scalar characters of `alphabet`.
    public static func characters(of alphabet: Alphabet) -> Self {
        Generators.UnicodeScalars.unicodeScalars(of: alphabet).map { Character(String($0)) }
    }
}

// MARK: - Collections and products

extension Generator {
    /// Generates arrays whose sizes are chosen by Hegel.
    public static func arrays<Element: Generator>(of element: Element) -> Self
    where Self == Generators.Arrays<Element> {
        .arrays(of: element, size: ValidatedSizeBounds())
    }

    /// Generates arrays whose sizes fall within the given bounds.
    public static func arrays<Element: Generator>(
        of element: Element,
        size: some RangeBounds<Int>,
    ) -> Self where Self == Generators.Arrays<Element> {
        .arrays(of: element, size: ValidatedSizeBounds(size))
    }

    private static func arrays<Element: Generator>(
        of element: Element,
        size: ValidatedSizeBounds,
    ) -> Self where Self == Generators.Arrays<Element> {
        .init(
            element: element,
            size: size,
            label: GeneratorLabel("hegel-swift.arrays", components: [element.label]),
        )
    }

    /// Generates orderings of all the supplied values, which shrink toward
    /// the supplied order.
    public static func permutations<Output>(
        of values: some BidirectionalCollection<Output>
    ) -> Self where Self == Generators.Permutations<Output> {
        .init(
            values: Array(values),
            label: GeneratorLabel(
                "hegel-swift.permutations<\(String(describing: Output.self))>"
            ),
        )
    }

    /// Generates sets whose sizes are chosen by Hegel.
    public static func sets<Element: Generator>(of element: Element) -> Self
    where Self == Generators.Sets<Element> {
        .sets(of: element, size: ValidatedSizeBounds())
    }

    /// Generates sets whose sizes fall within the given bounds.
    public static func sets<Element: Generator>(
        of element: Element,
        size: some RangeBounds<Int>,
    ) -> Self where Self == Generators.Sets<Element> {
        .sets(of: element, size: ValidatedSizeBounds(size))
    }

    private static func sets<Element: Generator>(
        of element: Element,
        size: ValidatedSizeBounds,
    ) -> Self where Self == Generators.Sets<Element> {
        .init(
            element: element,
            size: size,
            label: GeneratorLabel("hegel-swift.sets", components: [element.label]),
        )
    }

    /// Generates dictionaries whose sizes are chosen by Hegel.
    public static func dictionaries<Key: Generator, Element: Generator>(
        keys: Key,
        values: Element,
    ) -> Self where Self == Generators.Dictionaries<Key, Element> {
        .dictionaries(keys: keys, values: values, size: ValidatedSizeBounds())
    }

    /// Generates dictionaries whose sizes fall within the given bounds.
    public static func dictionaries<Key: Generator, Element: Generator>(
        keys: Key,
        values: Element,
        size: some RangeBounds<Int>,
    ) -> Self where Self == Generators.Dictionaries<Key, Element> {
        .dictionaries(keys: keys, values: values, size: ValidatedSizeBounds(size))
    }

    private static func dictionaries<Key: Generator, Element: Generator>(
        keys: Key,
        values: Element,
        size: ValidatedSizeBounds,
    ) -> Self where Self == Generators.Dictionaries<Key, Element> {
        .init(
            keys: keys,
            values: values,
            size: size,
            label: GeneratorLabel(
                "hegel-swift.dictionaries",
                components: [keys.label, values.label],
            ),
        )
    }

    /// Generates a fixed-size inline array.
    public static func inlineArrays<let count: Int, Element: Generator>(of element: Element) -> Self
    where Self == Generators.InlineArrays<count, Element> {
        .init(
            element: element,
            label: GeneratorLabel("hegel-swift.inlineArrays", components: [element.label]),
        )
    }

    /// Generates a fixed-shape tuple from its component generators.
    public static func tuple<each Element: Generator>(_ elements: repeat each Element) -> Self
    where Self == Generators.Tuple<(repeat (each Element).Value), repeat each Element> {
        var components: [GeneratorLabel] = []
        for element in repeat each elements {
            components.append(element.label)
        }
        return .init(
            elements: (repeat each elements),
            label: GeneratorLabel("hegel-swift.tuple", components: components),
            pack: { $0 },
        )
    }
}
